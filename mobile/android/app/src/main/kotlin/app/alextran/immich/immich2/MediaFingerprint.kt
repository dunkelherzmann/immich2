package app.alextran.immich.immich2

import android.content.ContentUris
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.ImageDecoder
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import com.bumptech.glide.Glide
import com.bumptech.glide.load.engine.DiskCacheStrategy
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.nio.ByteBuffer

/** Read-only samples for manual comparison. No identifiers, images or results are persisted. */
object MediaFingerprint {
  private const val SIDE = 16
  private const val BLOCK = 8
  private const val SIZE = SIDE * BLOCK

  fun setUp(messenger: BinaryMessenger, context: Context) {
    // Keep cancellation on the platform thread, outside the serial decoder queue.
    val job = FingerprintJob()
    MethodChannel(messenger, "immich2/fingerprint/control").setMethodCallHandler { call, result ->
      val id = call.arguments as Int
      when (call.method) {
        "start" -> job.start(id)
        "cancel" -> job.cancel(id)
        else -> return@setMethodCallHandler result.notImplemented()
      }
      result.success(null)
    }
    // Flutter's default background queue is serial, so only one decoder is active at a time.
    val queue = messenger.makeBackgroundTaskQueue()
    MethodChannel(messenger, "immich2/fingerprint", StandardMethodCodec.INSTANCE, queue)
      .setMethodCallHandler { call, result ->
        if (call.method != "sample" && call.method != "checksum") {
          result.notImplemented()
        } else {
          val frames = try {
            val id = requireNotNull(call.argument<Int>("job"))
            when {
              !job.running(id) -> null
              call.method == "checksum" -> checksum(context, call, job, id)
              else -> sample(context, call, job, id)
            }
          } catch (_: Exception) {
            // Access revoked, stale index, corrupt media or unsupported codec.
            null
          } catch (_: OutOfMemoryError) {
            null
          }
          result.success(frames)
        }
      }
  }

  // Missing index hashes must not start or cancel the shared backup hashing job.
  private fun checksum(context: Context, call: MethodCall, job: FingerprintJob, jobId: Int): String? {
    val id = call.argument<String>("id")?.toLongOrNull()?.takeIf { it > 0 } ?: return null
    val collection = if (call.argument<Boolean>("video") == true) MediaStore.Video.Media.EXTERNAL_CONTENT_URI
                     else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
    val uri = ContentUris.withAppendedId(collection, id)
    val original = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) MediaStore.setRequireOriginal(uri) else uri
    val digest = context.contentResolver.openInputStream(original)?.use { job.checksum(jobId, it) } ?: return null
    return android.util.Base64.encodeToString(digest, android.util.Base64.NO_WRAP)
  }

  private fun sample(context: Context, call: MethodCall, job: FingerprintJob, jobId: Int): List<ByteArray>? {
    val bytes = call.argument<ByteArray>("bytes")
    if (bytes != null) {
      if (bytes.isEmpty() || bytes.size > 8 * 1024 * 1024) return null
      return listOf(photo(context, null, bytes))
    }
    val id = call.argument<String>("id")?.toLongOrNull()?.takeIf { it > 0 } ?: return null
    if (call.argument<Boolean>("video") == true) {
      return video(context, ContentUris.withAppendedId(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, id), job, jobId)
    }
    val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, id)
    return listOf(photo(context, uri, null))
  }

  private fun photo(context: Context, uri: Uri?, bytes: ByteArray?): ByteArray {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
      val source = if (bytes != null) ImageDecoder.createSource(ByteBuffer.wrap(bytes))
                   else ImageDecoder.createSource(context.contentResolver, requireNotNull(uri))
      val bitmap = ImageDecoder.decodeBitmap(source) { decoder, _, _ ->
        decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        decoder.setTargetSize(SIZE, SIZE)
      }
      return try { raster(bitmap) } finally { bitmap.recycle() }
    }

    // Android 8: use the app's image loader to apply EXIF orientation before comparison.
    val loader = Glide.with(context)
    val request = loader.asBitmap().load(bytes ?: requireNotNull(uri))
      .diskCacheStrategy(DiskCacheStrategy.NONE).skipMemoryCache(true)
      .disallowHardwareConfig().fitCenter().submit(SIZE, SIZE)
    return try { raster(request.get()) } finally { loader.clear(request) }
  }

  private fun video(context: Context, uri: Uri, job: FingerprintJob, jobId: Int): List<ByteArray>? {
    val decoder = MediaMetadataRetriever()
    try {
      decoder.setDataSource(context, uri)
      val ms = decoder.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
        ?.toLongOrNull()?.takeIf { it in 1..Long.MAX_VALUE / 1000 } ?: return null
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O_MR1) {
        // API 26 can only decode full frames. Skip clips beyond a 4K frame budget.
        val w = decoder.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull() ?: return null
        val h = decoder.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull() ?: return null
        if (w <= 0 || h <= 0 || w.toLong() * h > 4096L * 2160) return null
      }
      return listOf(0, 15, 50, 85).map { percent ->
        if (!job.running(jobId)) return null
        val us = ms * 10 * percent
        val frame = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
          decoder.getScaledFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST, SIZE, SIZE)
        } else {
          decoder.getFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST)
        } ?: return null
        try { raster(frame) } finally { frame.recycle() }
      }
    } finally {
      decoder.release()
    }
  }

  // Normalize the whole frame without cropping, then average blocks to reduce resampling noise.
  private fun raster(bitmap: Bitmap): ByteArray {
    val pixels = IntArray(SIZE * SIZE)
    val square = Bitmap.createScaledBitmap(bitmap, SIZE, SIZE, true)
    try {
      square.getPixels(pixels, 0, SIZE, 0, 0, SIZE, SIZE)
    } finally {
      if (square !== bitmap) square.recycle()
    }
    return ByteArray(SIDE * SIDE) { index ->
      val start = (index / SIDE * SIZE + index % SIDE) * BLOCK
      var sum = 0
      for (y in 0 until BLOCK) {
        for (x in 0 until BLOCK) {
          val rgb = pixels[start + y * SIZE + x]
          sum += 77 * Color.red(rgb) + 150 * Color.green(rgb) + 29 * Color.blue(rgb)
        }
      }
      (sum / (256 * BLOCK * BLOCK)).toByte()
    }
  }
}
