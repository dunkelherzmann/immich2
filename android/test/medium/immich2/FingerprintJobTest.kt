package app.alextran.immich.immich2

import java.io.InputStream
import java.security.MessageDigest
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit.SECONDS

// Standalone JVM test. Compile with FingerprintJob.kt and run FingerprintJobTestKt.
fun main() {
  val worker = Executors.newSingleThreadExecutor()
  val reading = CountDownLatch(1)
  val resume = CountDownLatch(1)
  val job = FingerprintJob()
  try {
    job.start(1)
    val video = object : InputStream() {
      override fun read(): Int = error("Expected buffered reads")
      override fun read(buffer: ByteArray): Int {
        check(reading.count == 1L) { "Continued reading after cancellation" }
        reading.countDown()
        check(resume.await(5, SECONDS))
        return buffer.size
      }
    }
    val first = worker.submit<ByteArray?> { job.checksum(1, video) }
    check(reading.await(5, SECONDS))
    check(job.cancel(1))
    check(!job.running(1))
    job.start(2)
    check(!job.cancel(1))
    val bytes = ByteArray(150000) { it.toByte() }
    val next = worker.submit<ByteArray?> { job.checksum(2, bytes.inputStream()) }
    resume.countDown()
    check(first.get(5, SECONDS) == null)
    check(MessageDigest.getInstance("SHA-1").digest(bytes).contentEquals(next.get(5, SECONDS)))
  } finally {
    worker.shutdownNow()
  }
}
