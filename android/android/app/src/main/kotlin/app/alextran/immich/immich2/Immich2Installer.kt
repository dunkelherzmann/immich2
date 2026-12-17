package app.alextran.immich.immich2

// Immich²: updating itself (SPECIFICATION.md, "Updating itself"). Reads an APK's package and signing certificates (and
// the running app's), which the Dart side compares before anything is installed, and hands a checked APK to Android's
// PackageInstaller. Android then asks the user: the first time to allow installs from Immich²
// (REQUEST_INSTALL_PACKAGES), and every time to install the update.

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.security.MessageDigest

class Immich2Installer(private val ctx: Context) : MethodChannel.MethodCallHandler {
  companion object {
    private const val CHANNEL = "immich2/installer"
    private const val ACTION = "com.dnklhrzmnn.immich2.INSTALL_STATUS"

    /** The install Android hasn't answered yet; a new one replaces it. */
    private var waiting: MethodChannel.Result? = null
    private var receiver: BroadcastReceiver? = null

    fun setUp(messenger: BinaryMessenger, ctx: Context) {
      MethodChannel(messenger, CHANNEL).setMethodCallHandler(Immich2Installer(ctx.applicationContext))
    }
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "inspect" -> {
        val path = call.argument<String>("path") ?: return result.error("BAD_ARGS", "path is needed", null)
        background(result) { identity(archiveInfo(path)) }
      }
      "self" -> background(result) { identity(ownInfo()) }
      "install" -> {
        val path = call.argument<String>("path") ?: return result.error("BAD_ARGS", "path is needed", null)
        install(File(path), result)
      }
      else -> result.notImplemented()
    }
  }

  private fun background(result: MethodChannel.Result, work: () -> Any?) {
    CoroutineScope(Dispatchers.IO).launch {
      val answer = runCatching(work)
      withContext(Dispatchers.Main) {
        answer.fold({ result.success(it) }, { result.error("FAILED", it.message, null) })
      }
    }
  }

  @Suppress("DEPRECATION")
  private fun archiveInfo(path: String): PackageInfo? {
    val pm = ctx.packageManager
    val signing = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
      pm.getPackageArchiveInfo(path, PackageManager.GET_SIGNING_CERTIFICATES)
    } else {
      null
    }
    // Some Android versions read no signing info from an archive: the old flag reads its certificates too.
    return signing?.takeIf { it.signingInfo != null } ?: pm.getPackageArchiveInfo(path, PackageManager.GET_SIGNATURES)
  }

  @Suppress("DEPRECATION")
  private fun ownInfo(): PackageInfo {
    val pm = ctx.packageManager
    return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
      pm.getPackageInfo(ctx.packageName, PackageManager.GET_SIGNING_CERTIFICATES)
    } else {
      pm.getPackageInfo(ctx.packageName, PackageManager.GET_SIGNATURES)
    }
  }

  /** The package and the SHA-256 of each current signer's certificate; an unreadable APK has neither. */
  @Suppress("DEPRECATION")
  private fun identity(info: PackageInfo?): Map<String, Any> {
    if (info == null) return mapOf("package" to "", "certificates" to emptyList<String>())
    val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && info.signingInfo != null) {
      info.signingInfo!!.apkContentsSigners
    } else {
      info.signatures
    }
    val sha = MessageDigest.getInstance("SHA-256")
    val certificates = signatures.orEmpty().map { s -> sha.digest(s.toByteArray()).joinToString("") { "%02x".format(it) } }
    return mapOf("package" to (info.packageName ?: ""), "certificates" to certificates)
  }

  @SuppressLint("UnspecifiedRegisterReceiverFlag")
  private fun install(apk: File, result: MethodChannel.Result) {
    waiting?.success(mapOf("status" to "failed", "message" to "Replaced by a newer install"))
    waiting = result
    if (receiver == null) {
      val r = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) = onStatus(intent)
      }
      ContextCompat.registerReceiver(ctx, r, IntentFilter(ACTION), ContextCompat.RECEIVER_NOT_EXPORTED)
      receiver = r
    }
    CoroutineScope(Dispatchers.IO).launch {
      val failure = runCatching {
        val installer = ctx.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
          setAppPackageName(ctx.packageName)
          setSize(apk.length())
        }
        val id = installer.createSession(params)
        installer.openSession(id).use { session ->
          apk.inputStream().use { input ->
            session.openWrite("update.apk", 0, apk.length()).use { out ->
              input.copyTo(out)
              session.fsync(out)
            }
          }
          val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0)
          val status = Intent(ACTION).setPackage(ctx.packageName)
          session.commit(PendingIntent.getBroadcast(ctx, id, status, flags).intentSender)
        }
      }.exceptionOrNull()
      if (failure != null) {
        withContext(Dispatchers.Main) { answer(mapOf("status" to "failed", "message" to (failure.message ?: "$failure"))) }
      }
    }
  }

  private fun onStatus(intent: Intent) {
    when (val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)) {
      PackageInstaller.STATUS_PENDING_USER_ACTION -> {
        @Suppress("DEPRECATION")
        val confirm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
          intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
        } else {
          intent.getParcelableExtra(Intent.EXTRA_INTENT)
        }
        if (confirm == null) {
          answer(mapOf("status" to "failed", "message" to "Android asked nothing"))
        } else {
          ctx.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
      }
      PackageInstaller.STATUS_SUCCESS -> answer(mapOf("status" to "installed"))
      PackageInstaller.STATUS_FAILURE_ABORTED -> answer(mapOf("status" to "cancelled"))
      else -> answer(
        mapOf(
          "status" to "failed",
          "message" to (intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: "Android status $status"),
        ),
      )
    }
  }

  private fun answer(value: Map<String, Any>) {
    val r = waiting ?: return
    waiting = null
    r.success(value)
  }
}
