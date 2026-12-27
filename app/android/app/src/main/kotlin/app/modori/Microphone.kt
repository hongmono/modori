package app.modori

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import kotlin.concurrent.thread

// The microphone as 16-bit mono at 16 kHz, a tenth of a second at a time. It is open exactly
// as long as Dart listens to the channel. The first listener is asked for the permission.
internal class Microphone(private val activity: Activity, messenger: BinaryMessenger) : EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private var asking: EventChannel.EventSink? = null
    private var recording: Recording? = null

    init { EventChannel(messenger, "modori/microphone").setStreamHandler(this) }

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            recording = Recording(sink)
        } else {
            asking = sink
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), CODE)
        }
    }

    override fun onCancel(arguments: Any?) = close()

    fun close() {
        asking = null
        recording?.open = false
        recording = null
    }

    fun onPermission(code: Int, results: IntArray) {
        if (code != CODE) return
        val sink = asking ?: return
        asking = null
        when (results.firstOrNull()) {
            PackageManager.PERMISSION_GRANTED -> recording = Recording(sink)
            PackageManager.PERMISSION_DENIED -> sink.error("denied", null, null)
            // Android drops the question when another one is still open.
            else -> sink.error("unavailable", null, null)
        }
    }

    private inner class Recording(private val sink: EventChannel.EventSink) {
        @Volatile var open = true

        init { thread(name = "microphone") { record() } }

        private fun record() {
            var source: AudioRecord? = null
            try {
                val least = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
                source = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO,
                    AudioFormat.ENCODING_PCM_16BIT, maxOf(least, 4 * PIECE))
                source.startRecording()
                check(source.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                while (open) {
                    val piece = ByteArray(PIECE)
                    val length = source.read(piece, 0, PIECE)
                    check(length > 0)
                    main.post { if (open) sink.success(piece.copyOf(length)) }
                }
            } catch (_: Exception) {
                main.post { if (open) sink.error("unavailable", null, null) }
            } finally {
                source?.release()
            }
        }
    }

    private companion object {
        const val CODE = 17864
        const val RATE = 16000
        const val PIECE = RATE / 10 * 2
    }
}
