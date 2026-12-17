package app.alextran.immich.immich2

import java.io.InputStream
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicInteger

/** One manual scan per engine. A late cancellation must never interrupt the next scan. */
internal class FingerprintJob {
  private val active = AtomicInteger()

  fun start(id: Int) = active.set(id)
  fun cancel(id: Int) = active.compareAndSet(id, 0)
  fun running(id: Int) = id != 0 && active.get() == id

  fun checksum(id: Int, stream: InputStream): ByteArray? {
    val digest = MessageDigest.getInstance("SHA-1")
    val buffer = ByteArray(65536)
    while (running(id)) {
      val n = stream.read(buffer)
      if (n < 0) return digest.digest()
      digest.update(buffer, 0, n)
    }
    return null
  }
}
