package ca.dutiva.dutiva_voice

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Mira's ear and voice on Android (ADR-0003).
 *
 * - The ear listens for one phrase at a time, opened by the member's tap.
 *   On the device, it is Android's on-device recognizer
 *   (`createOnDeviceSpeechRecognizer`), which never sends audio away;
 *   the platform's own recognizer, which may, is used only when the app
 *   says the member consented. Nothing is recorded or stored here.
 * - The voice says text with a voice installed on the device; voices that
 *   need the network are never chosen.
 *
 * Signals go back over the channel: `heard` (session, text, final),
 * `ended` (session), `failed` (session, failure), `spoke` (id, started),
 * `spoken` (id, finished).
 */
class DutivaVoicePlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    PluginRegistry.RequestPermissionsResultListener {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var activity: ActivityPluginBinding? = null
    private val main = Handler(Looper.getMainLooper())

    private var recognizer: SpeechRecognizer? = null
    private var session = 0
    private var micAnswer: MethodChannel.Result? = null

    private var tts: TextToSpeech? = null
    private var ttsReady: Boolean? = null
    private val ttsWaiting = mutableListOf<(Boolean) -> Unit>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        closeEar()
        tts?.shutdown()
        tts = null
        ttsReady = null
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onDetachedFromActivity() {
        activity?.removeRequestPermissionsResultListener(this)
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "caps" -> caps(call.argument<String>("lang") ?: "en", result)
            "askMic" -> askMic(result)
            "listen" -> {
                listen(
                    call.argument<Int>("session") ?: 0,
                    call.argument<String>("lang") ?: "en",
                    call.argument<Boolean>("onDevice") ?: true,
                )
                result.success(null)
            }
            "stopListening" -> {
                recognizer?.stopListening()
                result.success(null)
            }
            "cancelListening" -> {
                closeEar()
                result.success(null)
            }
            "speak" -> {
                speak(
                    call.argument<Int>("id") ?: 0,
                    call.argument<String>("text") ?: "",
                    call.argument<String>("lang") ?: "en",
                )
                result.success(null)
            }
            "stopSpeaking" -> {
                tts?.stop()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    // ── what this device can do ────────────────────────────────────────

    private fun caps(lang: String, result: MethodChannel.Result) {
        val ctx = context ?: return result.success(mapOf<String, Boolean>())
        val onDevice = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SpeechRecognizer.isOnDeviceRecognitionAvailable(ctx)
        val platform = SpeechRecognizer.isRecognitionAvailable(ctx)
        withTts { ready ->
            val voice = ready && localVoice(lang) != null
            result.success(mapOf("onDevice" to onDevice, "platform" to platform, "voice" to voice))
        }
    }

    // ── the microphone ─────────────────────────────────────────────────

    private fun askMic(result: MethodChannel.Result) {
        val ctx = context ?: return result.success(false)
        if (ctx.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            return result.success(true)
        }
        val act: Activity = activity?.activity ?: return result.success(false)
        micAnswer?.success(false)
        micAnswer = result
        act.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MIC_REQUEST)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != MIC_REQUEST) return false
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        micAnswer?.success(granted)
        micAnswer = null
        return true
    }

    // ── the ear ────────────────────────────────────────────────────────

    private fun listen(id: Int, lang: String, onDevice: Boolean) {
        val ctx = context ?: return failed(id, "unavailable")
        closeEar()
        session = id
        val rec = try {
            if (onDevice) {
                if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return failed(id, "unavailable")
                SpeechRecognizer.createOnDeviceSpeechRecognizer(ctx)
            } else {
                SpeechRecognizer.createSpeechRecognizer(ctx)
            }
        } catch (_: Exception) {
            return failed(id, "unavailable")
        }
        recognizer = rec
        rec.setRecognitionListener(Listener(id))
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, tag(lang))
            putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
            if (onDevice) putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        }
        try {
            rec.startListening(intent)
        } catch (_: Exception) {
            closeEar()
            failed(id, "unavailable")
        }
    }

    private fun closeEar() {
        recognizer?.let {
            it.cancel()
            it.destroy()
        }
        recognizer = null
    }

    private fun failed(id: Int, failure: String) =
        send("failed", mapOf("session" to id, "failure" to failure))

    private inner class Listener(private val id: Int) : RecognitionListener {
        private var heardFinal = false

        override fun onReadyForSpeech(params: Bundle?) {}
        override fun onBeginningOfSpeech() {}
        override fun onRmsChanged(rmsdB: Float) {}
        override fun onBufferReceived(buffer: ByteArray?) {}
        override fun onEndOfSpeech() {}
        override fun onEvent(eventType: Int, params: Bundle?) {}

        override fun onPartialResults(partialResults: Bundle?) {
            val text = first(partialResults) ?: return
            if (id == session) send("heard", mapOf("session" to id, "text" to text, "final" to false))
        }

        override fun onResults(results: Bundle?) {
            if (id != session) return
            first(results)?.let {
                heardFinal = true
                send("heard", mapOf("session" to id, "text" to it, "final" to true))
            }
            send("ended", mapOf("session" to id))
            closeEar()
        }

        override fun onError(error: Int) {
            if (id != session) return
            closeEar()
            when (error) {
                // Nothing said: an ending with nothing heard, not a fault.
                SpeechRecognizer.ERROR_NO_MATCH -> send("ended", mapOf("session" to id))
                SpeechRecognizer.ERROR_SPEECH_TIMEOUT -> failed(id, "no-speech")
                SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> failed(id, "denied")
                SpeechRecognizer.ERROR_CLIENT -> send("ended", mapOf("session" to id))
                else -> failed(id, "unavailable")
            }
        }

        private fun first(bundle: Bundle?): String? =
            bundle?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                ?.firstOrNull()?.trim()?.takeIf { it.isNotEmpty() }
    }

    // ── the voice ──────────────────────────────────────────────────────

    /** Runs `then` once the engine is up (or failed to start). */
    private fun withTts(then: (Boolean) -> Unit) {
        val ctx = context ?: return then(false)
        ttsReady?.let { return then(it) }
        ttsWaiting.add(then)
        if (tts != null) return
        tts = TextToSpeech(ctx) { status ->
            main.post {
                ttsReady = status == TextToSpeech.SUCCESS
                if (ttsReady == true) tts?.setOnUtteranceProgressListener(Progress())
                ttsWaiting.toList().forEach { it(ttsReady == true) }
                ttsWaiting.clear()
            }
        }
    }

    /** A voice for the language that lives on the device: the member's
     *  country first (CA), then any; never one that needs the network. */
    private fun localVoice(lang: String): Voice? {
        val voices = try {
            tts?.voices
        } catch (_: Exception) {
            null
        } ?: return null
        val local = voices.filter {
            it.locale.language == lang &&
                !it.isNetworkConnectionRequired &&
                !it.features.contains(TextToSpeech.Engine.KEY_FEATURE_NETWORK_SYNTHESIS)
        }
        return local.sortedWith(
            compareByDescending<Voice> { it.locale.country == "CA" }.thenByDescending { it.quality },
        ).firstOrNull()
    }

    private fun speak(id: Int, text: String, lang: String) {
        withTts { ready ->
            val engine = tts
            val voice = if (ready) localVoice(lang) else null
            if (engine == null || voice == null) {
                send("spoken", mapOf("id" to id, "finished" to false))
                return@withTts
            }
            engine.voice = voice
            val params = Bundle().apply {
                putString(TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID, id.toString())
            }
            val queued = engine.speak(text, TextToSpeech.QUEUE_ADD, params, id.toString())
            if (queued != TextToSpeech.SUCCESS) send("spoken", mapOf("id" to id, "finished" to false))
        }
    }

    private inner class Progress : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) {
            utteranceId?.toIntOrNull()?.let { send("spoke", mapOf("id" to it)) }
        }

        override fun onDone(utteranceId: String?) {
            utteranceId?.toIntOrNull()?.let { send("spoken", mapOf("id" to it, "finished" to true)) }
        }

        override fun onStop(utteranceId: String?, interrupted: Boolean) {
            utteranceId?.toIntOrNull()?.let { send("spoken", mapOf("id" to it, "finished" to false)) }
        }

        @Deprecated("Superseded by onError(String, Int); still called on older engines.")
        override fun onError(utteranceId: String?) {
            utteranceId?.toIntOrNull()?.let { send("spoken", mapOf("id" to it, "finished" to false)) }
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            utteranceId?.toIntOrNull()?.let { send("spoken", mapOf("id" to it, "finished" to false)) }
        }
    }

    // ── signals ────────────────────────────────────────────────────────

    private fun send(method: String, args: Map<String, Any>) {
        main.post { channel?.invokeMethod(method, args) }
    }

    private fun tag(lang: String): String = if (lang == "fr") "fr-CA" else "en-CA"

    private companion object {
        const val CHANNEL = "ca.dutiva/voice"
        const val MIC_REQUEST = 0x766f
    }
}
