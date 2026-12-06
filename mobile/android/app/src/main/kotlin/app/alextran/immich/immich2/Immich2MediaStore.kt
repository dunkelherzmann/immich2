package app.alextran.immich.immich2

// Immich²: Server → phone. Keeps a downloaded copy's taken date in the phone's gallery (docs/design/two-way-sync.md §4).
//
// MediaProvider re-scans a file when its writer closes it, and its scanner takes an image's DATE_TAKEN only from the
// file's EXIF, so the date photo_manager puts in at insert is wiped for a photo without an EXIF date (and apps can't
// write DATE_TAKEN afterwards). Where DATE_TAKEN is empty, galleries and upstream's local sync use the file's modified
// date: this sets it to the taken date and re-scans the file. The file's bytes are not touched.

import android.content.ContentUris
import android.content.Context
import android.media.MediaScannerConnection
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File
import kotlin.coroutines.resume

class Immich2MediaStore(private val ctx: Context) : MethodChannel.MethodCallHandler {
  companion object {
    private const val CHANNEL = "immich2/media_store"
    private const val SCAN_TIMEOUT_MS = 30_000L

    fun setUp(messenger: BinaryMessenger, ctx: Context) {
      MethodChannel(messenger, CHANNEL).setMethodCallHandler(Immich2MediaStore(ctx.applicationContext))
    }
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "keepTakenDate" -> {
        val id = call.argument<String>("id")?.toLongOrNull()
        val isVideo = call.argument<Boolean>("isVideo") ?: false
        val takenAtMs = call.argument<Number>("takenAtMs")?.toLong()
        if (id == null || takenAtMs == null) {
          result.error("BAD_ARGS", "id and takenAtMs are needed", null)
          return
        }
        CoroutineScope(Dispatchers.IO).launch {
          val kept = runCatching { keepTakenDate(id, isVideo, takenAtMs) }.getOrDefault(false)
          withContext(Dispatchers.Main) { result.success(kept) }
        }
      }
      else -> result.notImplemented()
    }
  }

  /** True when the gallery now dates the copy [id] at [takenAtMs] (from the file's own date, or its modified date). */
  private suspend fun keepTakenDate(id: Long, isVideo: Boolean, takenAtMs: Long): Boolean {
    val collection = if (isVideo) MediaStore.Video.Media.EXTERNAL_CONTENT_URI else MediaStore.Images.Media.EXTERNAL_CONTENT_URI
    val uri = ContentUris.withAppendedId(collection, id)
    @Suppress("DEPRECATION") val path = query(uri, MediaStore.MediaColumns.DATA)?.first ?: return false
    val file = File(path)
    if (!file.setLastModified(takenAtMs)) {
      return false
    }
    val scanned = withTimeoutOrNull(SCAN_TIMEOUT_MS) {
      suspendCancellableCoroutine { cont ->
        MediaScannerConnection.scanFile(ctx, arrayOf(path), null) { _, _ -> if (cont.isActive) cont.resume(Unit) }
      }
    }
    if (scanned == null) {
      return false
    }
    val (_, dateTaken, dateModified) = query(uri, MediaStore.MediaColumns.DATA) ?: return false
    return (dateTaken ?: 0) > 0 || dateModified == takenAtMs / 1000
  }

  /** The row's [column], DATE_TAKEN (ms) and DATE_MODIFIED (s), or null when the row is gone. */
  private fun query(uri: android.net.Uri, column: String): Triple<String, Long?, Long?>? {
    val projection = arrayOf(column, MediaStore.MediaColumns.DATE_TAKEN, MediaStore.MediaColumns.DATE_MODIFIED)
    ctx.contentResolver.query(uri, projection, null, null, null)?.use { c ->
      if (!c.moveToFirst()) {
        return null
      }
      val value = c.getString(0) ?: return null
      return Triple(value, if (c.isNull(1)) null else c.getLong(1), if (c.isNull(2)) null else c.getLong(2))
    }
    return null
  }
}
