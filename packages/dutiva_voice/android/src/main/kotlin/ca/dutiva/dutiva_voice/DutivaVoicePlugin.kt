package ca.dutiva.dutiva_voice

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.ComponentCallbacks2
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioTimestamp
import android.media.AudioTrack
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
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
import java.io.File
import java.util.concurrent.LinkedBlockingQueue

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
 * `ended` (session), `failed` (session, failure), `spoke` (id: the voice
 * is heard), `word` (id, start), `spoken` (id, finished).
 *
 * - The player plays speech parts (16-bit mono PCM and its sample rate,
 *   never a URL) through an `AudioTrack` in streaming mode: the parts of
 *   a line one after another, lines in the order they were opened. It
 *   reports how much of the playing line has been heard, `playing` (line,
 *   ms), about every 20 ms, and `played` (line, finished) once. Nothing it
 *   plays is written anywhere.
 *
 * `word` is the engine's `onRangeStart`: the voice is about to say the
 * word that begins at `start`, a UTF-16 offset into the text given to
 * `speak`. It exists from API 26, and some engines never send it, so a
 * line can end with no `word` at all (the core then times the lips by
 * pace alone).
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

    private val player = PcmPlayer()

    /** June's files from Google Play ([JunePacks]); made on first use. */
    private var junePacks: JunePacks? = null

    private fun packs(): JunePacks? =
        junePacks ?: context?.let { c ->
            JunePacks(c) { state -> main.post { channel?.invokeMethod("junePack", state) } }
                .also { junePacks = it }
        }

    /**
     * Her voice takes the audio focus while a line is open — the first
     * one asks, the last one to end gives it back, so the member's own
     * audio resumes after a sentence, a stop or the call (never held to
     * engine teardown). A phone call or another app's media takes the
     * floor: every open line then ends unfinished through its own
     * `played`/`spoken` report, the same report a stop sends. A duck
     * (a notification chime, a prompt) does not stop her — the system
     * lowers her for it.
     */
    private var focusRequest: Any? = null
    private val focus = FocusLedger(acquire = ::wantFocus, release = ::abandonFocus)
    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS,
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                focus.lost()
                tts?.stop()
                player.stopAll()
            }
            // AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK: keep playing — since
            // Android 8 the system ducks her for the other sound.
        }
    }

    /**
     * The OS asking for memory back (`onTrimMemory`). On Android 14+ the
     * only levels delivered are `UI_HIDDEN` and `BACKGROUND`, so in
     * practice this fires when the app leaves the screen — releasing
     * June's engine (about a gigabyte loaded) there is the rule the app
     * side writes down: `UI_HIDDEN` is only the window going, so it is
     * the one level not forwarded.
     */
    private val trim = object : ComponentCallbacks2 {
        override fun onConfigurationChanged(newConfig: Configuration) {}

        override fun onLowMemory() {
            send("memoryPressure", mapOf("level" to ComponentCallbacks2.TRIM_MEMORY_COMPLETE))
        }

        override fun onTrimMemory(level: Int) {
            if (level != ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) {
                send("memoryPressure", mapOf("level" to level))
            }
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
        binding.applicationContext.registerComponentCallbacks(trim)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context?.unregisterComponentCallbacks(trim)
        junePacks?.close()
        junePacks = null
        closeEar()
        player.shutdown()
        tts?.shutdown()
        tts = null
        ttsReady = null
        abandonFocus()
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
            "playerOpen" -> {
                player.open(call.argument<Int>("line") ?: 0)
                result.success(null)
            }
            "playerAdd" -> {
                val pcm = call.argument<ByteArray>("pcm")
                val rate = call.argument<Int>("rate") ?: 0
                if (pcm != null) player.add(call.argument<Int>("line") ?: 0, pcm, rate)
                result.success(null)
            }
            "playerComplete" -> {
                player.complete(call.argument<Int>("line") ?: 0)
                result.success(null)
            }
            "playerCancel" -> {
                player.cancel(call.argument<Int>("line") ?: 0)
                result.success(null)
            }
            "playerStop" -> {
                player.stopAll()
                result.success(null)
            }
            "deviceFacts" -> {
                result.success(deviceFacts())
            }
            // June's packs from Google Play (JunePacks).
            "junePacks" -> packs()?.states { main.post { result.success(it) } } ?: result.success(null)
            "juneFetch" -> packs()?.fetch { main.post { result.success(it) } } ?: result.success(null)
            "juneConfirm" ->
                packs()?.confirm(activity?.activity) { main.post { result.success(it) } }
                    ?: result.success(false)
            "juneRemove" -> packs()?.remove { main.post { result.success(it) } } ?: result.success(false)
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
            result.success(
                mapOf("onDevice" to onDevice, "platform" to platform, "voice" to voice, "player" to true),
            )
        }
    }

    /// The facts the core's local-voice check reads (ADR-0004): free RAM
    /// in MB, a 64-bit ABI, power save on, the OS thermal state (0–3,
    /// -1 below API 29). Reported, not decided — the core decides.
    private fun deviceFacts(): Map<String, Any> {
        val ctx = context ?: return mapOf()
        val mem = ActivityManager.MemoryInfo()
        (ctx.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(mem)
        val pm = ctx.getSystemService(Context.POWER_SERVICE) as PowerManager
        val thermal =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) pm.currentThermalStatus else -1
        return mapOf(
            "freeMemMb" to (mem.availMem / (1024 * 1024)).toInt(),
            "abi64" to Build.SUPPORTED_64_BIT_ABIS.isNotEmpty(),
            "powerSaver" to pm.isPowerSaveMode,
            "thermal" to thermal,
            "cpuDotprodFp16" to cpuPinnedFeatures(),
        )
    }

    /// Whether every online core has the instructions the engine build
    /// pins (ADR-0004), for the ABI this process actually runs —
    /// `SUPPORTED_ABIS[0]`: an x86_64 Chromebook or emulator lists
    /// `arm64-v8a` for translation but runs x86_64, so its check is the
    /// x86 one. The rule itself is `CpuFeatures.pinned`, unit-tested on
    /// the JVM.
    private fun cpuPinnedFeatures(): Boolean {
        val text = try {
            File("/proc/cpuinfo").readText()
        } catch (_: Exception) {
            return false
        }
        return CpuFeatures.pinned(CpuFeatures.primaryAbi(Build.SUPPORTED_ABIS.toList()), text)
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

    // ── the audio focus ────────────────────────────────────────────────

    /**
     * Asks for the focus before a sound starts. Refused — a call or an
     * app holding it permanently — the sound does not play: whatever
     * asked ends unfinished through its own report, never over the other
     * app's audio.
     */
    private fun wantFocus(): Boolean {
        val am = context?.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return false
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val req = (focusRequest as? AudioFocusRequest)
                ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                    .setAudioAttributes(
                        AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_MEDIA)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                            .build(),
                    )
                    .setOnAudioFocusChangeListener(focusListener, main)
                    .build()
                    .also { focusRequest = it }
            am.requestAudioFocus(req) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        } else {
            @Suppress("DEPRECATION")
            am.requestAudioFocus(
                focusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT,
            ) == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        }
    }

    private fun abandonFocus() {
        val am = context?.getSystemService(Context.AUDIO_SERVICE) as? AudioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            (focusRequest as? AudioFocusRequest)?.let { am.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            am.abandonAudioFocus(focusListener)
        }
    }

    private inner class Listener(private val id: Int) : RecognitionListener {
        private var heardFinal = false

        override fun onReadyForSpeech(params: Bundle?) {
            if (id == session) send("ready", mapOf("session" to id))
        }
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
                val ok = status == TextToSpeech.SUCCESS
                if (ok) {
                    ttsReady = true
                    tts?.setOnUtteranceProgressListener(Progress())
                } else {
                    // A slow or failed first start (the engine's service can
                    // time out) is not remembered: the next call tries again.
                    tts?.shutdown()
                    tts = null
                    ttsReady = null
                }
                ttsWaiting.toList().forEach { it(ok) }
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
            if (engine == null || voice == null || !focus.opened()) {
                send("spoken", mapOf("id" to id, "finished" to false))
                return@withTts
            }
            engine.voice = voice
            val params = Bundle().apply {
                putString(TextToSpeech.Engine.KEY_PARAM_UTTERANCE_ID, id.toString())
            }
            val queued = engine.speak(text, TextToSpeech.QUEUE_ADD, params, id.toString())
            if (queued != TextToSpeech.SUCCESS) {
                focus.closed()
                send("spoken", mapOf("id" to id, "finished" to false))
            }
        }
    }

    private inner class Progress : UtteranceProgressListener() {
        override fun onStart(utteranceId: String?) {
            utteranceId?.toIntOrNull()?.let { send("spoke", mapOf("id" to it)) }
        }

        /**
         * The word at [start] (UTF-16, in the text given to `speak`) is about
         * to be heard. Called on API 26 and up only (never on 24 and 25), on
         * the engine's thread; [send] posts it to the main thread, in the
         * order the engine calls back. [end] and [frame] are not sent: the
         * app times each word on arrival.
         */
        override fun onRangeStart(utteranceId: String?, start: Int, end: Int, frame: Int) {
            utteranceId?.toIntOrNull()?.let { send("word", mapOf("id" to it, "start" to start)) }
        }

        override fun onDone(utteranceId: String?) {
            utteranceId?.toIntOrNull()?.let {
                focus.closed()
                send("spoken", mapOf("id" to it, "finished" to true))
            }
        }

        override fun onStop(utteranceId: String?, interrupted: Boolean) {
            utteranceId?.toIntOrNull()?.let {
                focus.closed()
                send("spoken", mapOf("id" to it, "finished" to false))
            }
        }

        @Deprecated("Superseded by onError(String, Int); still called on older engines.")
        override fun onError(utteranceId: String?) {
            utteranceId?.toIntOrNull()?.let {
                focus.closed()
                send("spoken", mapOf("id" to it, "finished" to false))
            }
        }

        override fun onError(utteranceId: String?, errorCode: Int) {
            utteranceId?.toIntOrNull()?.let {
                focus.closed()
                send("spoken", mapOf("id" to it, "finished" to false))
            }
        }
    }

    // ── the player ─────────────────────────────────────────────────────

    /** One part of a line: its samples, or the end of the line. */
    private class Part(val pcm: ByteArray, val rate: Int)

    /**
     * One line: its parts, queued as they come, and how far it has been heard.
     * [track], [rate], [written] and [doneMs] change together, under the line's
     * own lock, so a report never mixes an old track's frames with a new one's.
     */
    private class Line(val id: Int) {
        val parts = LinkedBlockingQueue<Part>()

        @Volatile var cancelled = false

        /** The track sounding now, its rate, and the frames written to it. */
        @Volatile var track: AudioTrack? = null
        @Volatile var rate = 0
        @Volatile var written = 0L

        /** Milliseconds of this line on tracks already played out (a part at another rate). */
        @Volatile var doneMs = 0.0

        /** How much of this line was heard, in ms; null before its first track. */
        fun heardMs(frames: (AudioTrack, Int, Long) -> Long): Double? = synchronized(this) {
            val t = track ?: return null
            if (rate <= 0) return null
            doneMs + frames(t, rate, written) * 1000.0 / rate
        }
    }

    /**
     * The PCM player: one writer thread takes the lines in order and writes
     * each part to an `AudioTrack` in streaming mode (a new track when a
     * part's rate differs from the last); the main thread reports how much
     * of the playing line has been heard.
     */
    private inner class PcmPlayer {
        private val lines = LinkedBlockingQueue<Line>()
        private val byId = mutableMapOf<Int, Line>()
        private val end = Part(ByteArray(0), 0)

        @Volatile private var current: Line? = null
        @Volatile private var running = true
        private var writer: Thread? = null
        private var reporting = false

        fun open(id: Int) {
            if (!focus.opened()) {
                send("played", mapOf("line" to id, "finished" to false))
                return
            }
            val line = Line(id)
            synchronized(byId) { byId[id] = line }
            lines.add(line)
            if (writer == null) {
                writer = Thread(::write, "dutiva-player").also {
                    it.isDaemon = true
                    it.start()
                }
            }
            report()
        }

        fun add(id: Int, pcm: ByteArray, rate: Int) {
            if (rate !in 8_000..48_000 || pcm.size < 2) return
            val line = synchronized(byId) { byId[id] } ?: return
            line.parts.add(Part(pcm, rate))
        }

        fun complete(id: Int) {
            synchronized(byId) { byId[id] }?.parts?.add(end)
        }

        fun cancel(id: Int) {
            val line = synchronized(byId) { byId.remove(id) } ?: return
            silence(line)
        }

        fun stopAll() {
            val all = synchronized(byId) { byId.values.toList().also { byId.clear() } }
            all.forEach(::silence)
        }

        fun shutdown() {
            stopAll()
            running = false
            writer?.interrupt()
            writer = null
        }

        /** Stops a line at once: what it has queued is dropped, its track falls silent. */
        private fun silence(line: Line) {
            line.cancelled = true
            line.parts.add(end)
            synchronized(line) { line.track }?.let {
                try {
                    it.pause()
                    it.flush()
                } catch (_: IllegalStateException) {
                    // Already released.
                }
            }
        }

        /** The writer thread: each line in turn, each part in turn. */
        private fun write() {
            while (running) {
                val line = try {
                    lines.take()
                } catch (_: InterruptedException) {
                    return
                }
                current = line
                val finished = try {
                    play(line)
                } catch (_: InterruptedException) {
                    false
                } catch (_: Exception) {
                    false
                }
                synchronized(line) { line.track.also { line.track = null } }?.let { release(it) }
                current = null
                synchronized(byId) { byId.remove(line.id) }
                focus.closed()
                send("played", mapOf("line" to line.id, "finished" to (finished && !line.cancelled)))
            }
        }

        /** Plays one line to its end; false when it was cancelled. */
        private fun play(line: Line): Boolean {
            while (!line.cancelled) {
                val part = line.parts.take()
                if (line.cancelled) return false
                if (part === end) break
                var track = line.track
                if (track == null || part.rate != line.rate) {
                    if (track != null) {
                        drain(line, track)
                        if (line.cancelled) return false
                    }
                    val next = newTrack(part.rate)
                    // The old track's time and the new track go in together.
                    val old = synchronized(line) {
                        val was = line.track
                        if (was != null) line.doneMs += line.written * 1000.0 / line.rate
                        line.track = next
                        line.rate = part.rate
                        line.written = 0
                        was
                    }
                    old?.let { release(it) }
                    track = next
                    track.play()
                }
                // In slices, so a cancel is heard between them.
                val slice = part.rate / 50 * 2
                var at = 0
                while (at < part.pcm.size && !line.cancelled) {
                    val n = minOf(slice, part.pcm.size - at)
                    val wrote = track.write(part.pcm, at, n)
                    if (wrote <= 0) return false
                    at += wrote
                    synchronized(line) { line.written += (wrote / 2).toLong() }
                }
            }
            val track = line.track ?: return !line.cancelled
            drain(line, track)
            return !line.cancelled
        }

        /**
         * Lets what was written play out (`stop` in streaming mode plays the
         * rest): until the track's timestamp says its last frame was heard, or,
         * where it gives none, until the playback head has passed the last
         * frame (the queue is drained) and then the output latency the platform
         * tells (none where unknown). Bounded by what was still to play, that
         * latency and 2 s more.
         */
        private fun drain(line: Line, track: AudioTrack) {
            try {
                track.stop()
            } catch (_: IllegalStateException) {
                return
            }
            val rate = maxOf(line.rate, 1)
            val written = line.written
            val latencyNs = outputLatencyMs(track) * 1_000_000L
            val left = (written - head(track)).coerceAtLeast(0L)
            val budget = System.nanoTime() + left * 1_000_000_000L / rate + latencyNs + 2_000_000_000L
            var drainedAt = 0L
            while (!line.cancelled) {
                val now = System.nanoTime()
                if (now >= budget) return
                val stamped = stampedFrames(track, rate)
                if (stamped != null) {
                    if (stamped >= written) return
                } else if (head(track) >= written) {
                    if (drainedAt == 0L) drainedAt = now
                    if (now - drainedAt >= latencyNs) return
                }
                Thread.sleep(10)
            }
        }

        private fun newTrack(rate: Int): AudioTrack {
            val min = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_16BIT)
            return AudioTrack.Builder()
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build(),
                )
                .setAudioFormat(
                    AudioFormat.Builder()
                        .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                        .setSampleRate(rate)
                        .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                        .build(),
                )
                .setTransferMode(AudioTrack.MODE_STREAM)
                .setBufferSizeInBytes(maxOf(min, rate / 5 * 2))
                .build()
        }

        private fun release(track: AudioTrack) {
            try {
                track.release()
            } catch (_: Exception) {
                // Already released.
            }
        }

        /** Every 20 ms while a line is open: how much of the playing one was heard. */
        private fun report() {
            if (reporting) return
            reporting = true
            main.post(object : Runnable {
                override fun run() {
                    val line = current
                    if (line != null && !line.cancelled) {
                        // The line's track, rate, frames and earlier time, read together.
                        val ms = line.heardMs { t, r, w -> heardFrames(t, r, w) }
                        if (ms != null && ms > 0) send("playing", mapOf("line" to line.id, "ms" to ms))
                    }
                    val open = synchronized(byId) { byId.isNotEmpty() } || current != null
                    if (open && running) {
                        main.postDelayed(this, 20)
                    } else {
                        reporting = false
                    }
                }
            })
        }
    }

    private val timestamp = AudioTimestamp()

    /**
     * The frames of [track] heard so far, at most [written]: from the
     * track's timestamp ([stampedFrames]), else its playback head less the
     * output latency, where the platform tells it.
     */
    private fun heardFrames(track: AudioTrack, rate: Int, written: Long): Long {
        val frames = stampedFrames(track, rate) ?: (head(track) - outputLatencyMs(track) * rate / 1000L)
        return frames.coerceIn(0L, written)
    }

    /**
     * The frames of [track] heard by now from its timestamp (the frame
     * presented at the output at a moment, run on to now), never past its
     * playback head (a stale timestamp runs on while the track waits or has
     * drained); null where the track gives no timestamp.
     */
    private fun stampedFrames(track: AudioTrack, rate: Int): Long? = try {
        synchronized(timestamp) {
            if (track.getTimestamp(timestamp) && timestamp.framePosition > 0) {
                val run = timestamp.framePosition + (System.nanoTime() - timestamp.nanoTime) * rate / 1_000_000_000L
                minOf(run, head(track))
            } else {
                null
            }
        }
    } catch (_: IllegalStateException) {
        null
    }

    /** The frames [track] has played out of its buffer (its playback head). */
    private fun head(track: AudioTrack): Long = try {
        track.playbackHeadPosition.toLong() and 0xffffffffL
    } catch (_: IllegalStateException) {
        0L
    }

    /**
     * The output's latency beyond the track's own buffer, in ms: Android's
     * `getLatency` (not public, so read where it exists) less the buffer,
     * which the playback head has already passed; 0 where it is unknown.
     */
    private fun outputLatencyMs(track: AudioTrack): Long {
        val total = try {
            (latencyMethod?.invoke(track) as? Int)?.toLong() ?: return 0L
        } catch (_: Exception) {
            return 0L
        }
        val buffer = track.bufferSizeInFrames * 1000L / maxOf(track.sampleRate, 1)
        return (total - buffer).coerceAtLeast(0L)
    }

    private val latencyMethod by lazy {
        try {
            AudioTrack::class.java.getMethod("getLatency")
        } catch (_: Exception) {
            null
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
