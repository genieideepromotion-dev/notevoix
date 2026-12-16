package PKG

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.ByteOrder
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "notevoix/decodeur")
            .setMethodCallHandler { call, result ->
                if (call.method == "decoder") {
                    val chemin = call.argument<String>("chemin")
                    val maxSec = call.argument<Int>("maxSec") ?: 120
                    val ui = Handler(Looper.getMainLooper())
                    executor.execute {
                        try {
                            val r = decoder(chemin!!, maxSec)
                            ui.post { result.success(r) }
                        } catch (e: Exception) {
                            ui.post { result.error("decodage", e.message, null) }
                        }
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    // Décode la première piste audio (MP3, AAC, vidéo MP4...) en PCM 16 bits mono.
    private fun decoder(chemin: String, maxSec: Int): Map<String, Any> {
        val ex = MediaExtractor()
        ex.setDataSource(chemin)
        var piste = -1
        var format: MediaFormat? = null
        for (i in 0 until ex.trackCount) {
            val f = ex.getTrackFormat(i)
            val mime = f.getString(MediaFormat.KEY_MIME) ?: ""
            if (mime.startsWith("audio/")) {
                piste = i
                format = f
                break
            }
        }
        if (piste < 0 || format == null) {
            ex.release()
            throw Exception("Aucune piste audio")
        }
        val fmt: MediaFormat = format
        ex.selectTrack(piste)
        val codec = MediaCodec.createDecoderByType(fmt.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(fmt, null, null, 0)
        codec.start()
        val info = MediaCodec.BufferInfo()
        var sr = fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        var canaux = fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        val sortie = ByteArrayOutputStream()
        var finEntree = false
        var fin = false
        var echantillons = 0L
        while (!fin) {
            if (!finEntree) {
                val i = codec.dequeueInputBuffer(10000)
                if (i >= 0) {
                    val buf = codec.getInputBuffer(i)!!
                    val n = ex.readSampleData(buf, 0)
                    if (n < 0) {
                        codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        finEntree = true
                    } else {
                        codec.queueInputBuffer(i, 0, n, ex.sampleTime, 0)
                        ex.advance()
                    }
                }
            }
            val o = codec.dequeueOutputBuffer(info, 10000)
            if (o >= 0) {
                val buf = codec.getOutputBuffer(o)!!
                buf.position(info.offset)
                buf.limit(info.offset + info.size)
                val s = buf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                val total = s.remaining()
                var k = 0
                while (k + canaux <= total) {
                    var somme = 0
                    for (c in 0 until canaux) {
                        somme += s.get(k + c).toInt()
                    }
                    val m = somme / canaux
                    sortie.write(m and 0xFF)
                    sortie.write((m shr 8) and 0xFF)
                    k += canaux
                    echantillons++
                }
                codec.releaseOutputBuffer(o, false)
                if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) fin = true
                if (echantillons >= sr.toLong() * maxSec) fin = true
            } else if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                val nf = codec.outputFormat
                sr = nf.getInteger(MediaFormat.KEY_SAMPLE_RATE)
                canaux = nf.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
            }
        }
        codec.stop()
        codec.release()
        ex.release()
        return mapOf("pcm" to sortie.toByteArray(), "sr" to sr)
    }
}
