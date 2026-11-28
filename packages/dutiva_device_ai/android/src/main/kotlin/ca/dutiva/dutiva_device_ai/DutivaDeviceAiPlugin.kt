package ca.dutiva.dutiva_device_ai

import android.content.ComponentCallbacks2
import android.content.Context
import android.content.res.Configuration
import android.os.Handler
import android.os.Looper
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.Message
import com.google.ai.edge.litertlm.MessageCallback
import com.google.ai.edge.litertlm.SamplerConfig
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Generation
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * A model on this phone for an app's assistant (ADR-0018 amended,
 * 2026-11-22): a hand-off, never a server. The app's core builds the turn
 * (rules, context, history, after its crisis check); this plugin runs the
 * engine and streams its words back; the core files the whole reply.
 *
 * - Built in: Gemini Nano through ML Kit's Prompt API (AICore), where the
 *   phone has it. The platform fetches the model on the person's say.
 * - Gemma 4 E2B on LiteRT-LM otherwise ([GemmaFile]: one pinned file,
 *   checked by SHA-256 before use), on the GPU where the phone offers
 *   one, else the CPU. The engine stays open between turns (opening it
 *   takes seconds) and is freed after [IDLE_MS] without one, or when the
 *   OS asks for memory: the model is the phone's biggest guest.
 *
 * Channels: `dutiva_device_ai` (`status`, `prepareBuiltIn`, `gemmaState`,
 * `downloadGemma` {wifiOnly, token, mirror}, `removeGemma`; it calls
 * `gemmaState` back while a download or its check runs), and the event
 * channel `dutiva_device_ai/generate`, one turn per listen ({engine,
 * system, history, prompt, temperature}): its events are the reply's
 * pieces, then the end. Nothing is logged or kept: words pass through.
 */
class DutivaDeviceAiPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private var channel: MethodChannel? = null
    private var events: EventChannel? = null
    private var context: Context? = null
    private var gemma: GemmaFile? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val main = Handler(Looper.getMainLooper())
    private val gemmaLock = Mutex()
    private var engine: Engine? = null
    private var lastUse = 0L
    private var turn: Job? = null
    private var watching = false

    private val trim = object : ComponentCallbacks2 {
        override fun onConfigurationChanged(newConfig: Configuration) {}

        @Deprecated("Deprecated in Android")
        override fun onLowMemory() = release()

        override fun onTrimMemory(level: Int) {
            if (level != ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) release()
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        gemma = GemmaFile(binding.applicationContext)
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also { it.setMethodCallHandler(this) }
        events = EventChannel(binding.binaryMessenger, "$CHANNEL/generate").also { it.setStreamHandler(this) }
        binding.applicationContext.registerComponentCallbacks(trim)
        scope.launch {
            while (true) {
                delay(60_000)
                if (System.currentTimeMillis() - lastUse > IDLE_MS) release()
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context?.unregisterComponentCallbacks(trim)
        channel?.setMethodCallHandler(null)
        events?.setStreamHandler(null)
        channel = null
        events = null
        scope.cancel()
        runCatching { engine?.close() }
        engine = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        scope.launch {
            val answer = runCatching {
                when (call.method) {
                    "status" -> status()
                    "prepareBuiltIn" -> prepareBuiltIn()
                    "warmUp" -> warmUp()
                    "gemmaState" -> gemma?.state()
                    "downloadGemma" -> gemma?.let {
                        it.download(
                            call.argument<Boolean>("wifiOnly") ?: true,
                            call.argument<String>("token"),
                            call.argument<String>("mirror"),
                        )
                        watch()
                        it.state()
                    }
                    "removeGemma" -> gemma?.let {
                        gemmaLock.withLock { closeEngine() }
                        val kept = it.remove()
                        it.state() + mapOf("keptBy" to kept)
                    }
                    "modelsSharing" -> mapOf("sharing" to (gemma?.store?.sharing ?: true))
                    "setModelsSharing" -> gemma?.let {
                        it.store.sharing = call.argument<Boolean>("on") ?: true
                        it.state()
                    }
                    "gemmaApps" -> mapOf("apps" to (gemma?.appsUsing() ?: emptyList<String>()))
                    else -> NOT_IMPLEMENTED
                }
            }
            withContext(Dispatchers.Main) {
                answer.fold(
                    onSuccess = { if (it === NOT_IMPLEMENTED) result.notImplemented() else result.success(it) },
                    onFailure = { result.error("device_ai", it.message ?: it.javaClass.simpleName, null) },
                )
            }
        }
    }

    private suspend fun status(): Map<String, Any> {
        val builtIn = runCatching {
            when (Generation.getClient().checkStatus()) {
                FeatureStatus.AVAILABLE -> "available"
                FeatureStatus.DOWNLOADABLE -> "downloadable"
                FeatureStatus.DOWNLOADING -> "downloading"
                else -> "unavailable"
            }
        }.getOrDefault("unavailable")
        return mapOf(
            "builtIn" to builtIn,
            "builtInName" to if (builtIn == "unavailable") "" else "Gemini Nano",
            // The phone can hold it at all (memory, a 64-bit ABI); room is
            // the download's own check.
            "gemma" to (gemma?.unsupported().let { it == null || it == "room" }),
        )
    }

    /**
     * Loads Gemini Nano into memory ahead of the first turn (AICore's
     * `warmup`), only when it is on the phone; quiet otherwise. The app
     * calls this on opening an assistant and on coming back.
     */
    private suspend fun warmUp(): Any? {
        runCatching {
            val client = Generation.getClient()
            if (client.checkStatus() == FeatureStatus.AVAILABLE) client.warmup()
        }
        return null
    }

    private suspend fun prepareBuiltIn() {
        var failed: Throwable? = null
        Generation.getClient().download().collect { s ->
            if (s is DownloadStatus.DownloadFailed) failed = s.e
        }
        failed?.let { throw it }
    }

    // ── One turn, streamed ────────────────────────────────────────────

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink) {
        val args = arguments as? Map<*, *> ?: return sink.error("device_ai", "bad_request", null)
        val send: (String) -> Unit = { piece -> main.post { sink.success(piece) } }
        turn?.cancel()
        turn = scope.launch {
            val done = runCatching {
                when (args["engine"]) {
                    "gemma" -> gemmaTurn(args, send)
                    else -> builtInTurn(args, send)
                }
            }
            main.post {
                done.fold(
                    onSuccess = { sink.endOfStream() },
                    onFailure = { sink.error(codeOf(it), it.message ?: it.javaClass.simpleName, null) },
                )
            }
        }
    }

    override fun onCancel(arguments: Any?) {
        // Stop: what arrived is the reply. Gemma's engine finishes its
        // reply unheard (LiteRT-LM has no cancel mid-turn).
        turn?.cancel()
        turn = null
    }

    /**
     * Gemini Nano takes one string: the app gives it the turn flattened.
     * AICore asks a busy caller to retry with backoff: up to three tries,
     * waiting what it says (or 1, 2, 4 s), while nothing has been said yet.
     */
    private suspend fun builtInTurn(args: Map<*, *>, send: (String) -> Unit) {
        val system = args["system"] as? String ?: ""
        val prompt = args["prompt"] as? String ?: ""
        var said = false
        var attempt = 0
        while (true) {
            try {
                Generation.getClient().generateContentStream("$system\n\n$prompt").collect { chunk ->
                    val piece = chunk.candidates.firstOrNull()?.text.orEmpty()
                    if (piece.isNotEmpty()) {
                        said = true
                        send(piece)
                    }
                }
                return
            } catch (x: GenAiException) {
                if (said || x.errorCode != GenAiException.ErrorCode.BUSY || attempt >= 3) throw x
                val hinted = runCatching { x.retryDelay.toMillis() }.getOrDefault(0L)
                delay(if (hinted > 0) hinted else 1000L shl attempt)
                attempt++
            }
        }
    }

    /** AICore's refusals by name, so the app can answer each one. */
    private fun codeOf(x: Throwable): String = when ((x as? GenAiException)?.errorCode) {
        GenAiException.ErrorCode.BUSY -> "busy"
        GenAiException.ErrorCode.BACKGROUND_USE_BLOCKED -> "background"
        GenAiException.ErrorCode.PER_APP_BATTERY_USE_QUOTA_EXCEEDED -> "quota"
        else -> "device_ai"
    }

    private suspend fun gemmaTurn(args: Map<*, *>, send: (String) -> Unit) {
        val file = gemma ?: throw IllegalStateException("missing")
        val path = file.modelPath() ?: throw IllegalStateException("missing")
        val history = (args["history"] as? List<*>).orEmpty().mapNotNull { it as? Map<*, *> }.map { m ->
            val text = m["content"] as? String ?: ""
            if (m["role"] == "user") Message.user(text) else Message.model(text)
        }
        val temperature = (args["temperature"] as? Number)?.toDouble() ?: 0.7
        gemmaLock.withLock {
            lastUse = System.currentTimeMillis()
            val e = engine ?: load(path).also { engine = it }
            val config = ConversationConfig(
                systemInstruction = Contents.of(args["system"] as? String ?: ""),
                initialMessages = history,
                samplerConfig = SamplerConfig(topK = 64, topP = 0.95, temperature = temperature),
            )
            e.createConversation(config).use { conversation ->
                val finished = CompletableDeferred<Throwable?>()
                conversation.sendMessageAsync(
                    Contents.of(args["prompt"] as? String ?: ""),
                    object : MessageCallback {
                        override fun onMessage(message: Message) {
                            val piece = message.toString()
                            if (piece.isNotEmpty()) send(piece)
                        }

                        override fun onDone() {
                            finished.complete(null)
                        }

                        override fun onError(throwable: Throwable) {
                            finished.complete(throwable)
                        }
                    },
                )
                val failed = withTimeoutOrNull(TURN_MS) { finished.await() }
                failed?.let { throw it }
            }
            lastUse = System.currentTimeMillis()
        }
    }

    /** The GPU where the phone offers one, else the CPU. */
    private fun load(path: String): Engine {
        for (backend in listOf<() -> Backend>({ Backend.GPU() }, { Backend.CPU() })) {
            try {
                val e = Engine(
                    EngineConfig(modelPath = path, backend = backend(), cacheDir = context?.cacheDir?.path),
                )
                e.initialize()
                return e
            } catch (x: Throwable) {
                // Next backend.
            }
        }
        throw IllegalStateException("cant_start")
    }

    /** Frees the engine unless a reply is running. */
    private fun release() {
        if (gemmaLock.tryLock()) {
            try {
                closeEngine()
            } finally {
                gemmaLock.unlock()
            }
        }
    }

    private fun closeEngine() {
        runCatching { engine?.close() }
        engine = null
    }

    /** Reports Gemma's state every second while a download or its check runs. */
    private fun watch() {
        if (watching) return
        watching = true
        scope.launch {
            while (true) {
                val s = gemma?.state() ?: break
                withContext(Dispatchers.Main) { channel?.invokeMethod("gemmaState", s) }
                if (s["state"] !in setOf("downloading", "waiting", "checking")) break
                delay(1000)
            }
            watching = false
        }
    }

    private companion object {
        const val CHANNEL = "dutiva_device_ai"
        const val IDLE_MS = 5 * 60 * 1000L
        const val TURN_MS = 5 * 60 * 1000L
        val NOT_IMPLEMENTED = Any()
    }
}
