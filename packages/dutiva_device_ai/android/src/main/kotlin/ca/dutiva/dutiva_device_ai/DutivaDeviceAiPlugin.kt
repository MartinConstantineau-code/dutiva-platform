package ca.dutiva.dutiva_device_ai

import android.content.ComponentCallbacks2
import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.content.res.Configuration
import android.os.Handler
import android.os.Looper
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.Conversation
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.Message
import com.google.ai.edge.litertlm.MessageCallback
import com.google.ai.edge.litertlm.SamplerConfig
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Feature
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.PromptPrefix
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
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
 * Nearly instant when it can be (ADR-0018, amended 2026-11-28): most of a
 * turn's wait is the model reading. Gemini Nano is given the instructions
 * as a prompt prefix, which AICore keeps read between turns where the
 * phone offers it; Gemma keeps the last reply's conversation open, and a
 * next turn that starts with exactly what it has read sends only its new
 * words.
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
    private var sharedFiles: SharedFiles? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val main = Handler(Looper.getMainLooper())
    private val gemmaLock = Mutex()
    private var engine: Engine? = null
    private var lastUse = 0L
    private var turn: Job? = null

    /** The last reply's conversation, kept for the next turn ([Kept]). */
    private var kept: Kept? = null

    /** The conversation answering now, so a stop can stop it. */
    @Volatile private var answering: Conversation? = null

    /** Whether Gemini Nano here keeps a prompt prefix read (asked once). */
    private var prefixCache: Boolean? = null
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
        sharedFiles = SharedFiles(binding.applicationContext)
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
        dropKept()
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
                    "modelLocalDir" -> sharedFiles?.localDir()
                    "onUnmeteredNetwork" -> onUnmeteredNetwork()
                    "sharedModelFile" -> pin(call)?.let { sharedFiles?.file(it) }
                    "sharedModelOffer" -> pin(call)?.let { p ->
                        call.argument<String>("path")?.let { sharedFiles?.offer(p, it) }
                    }
                    "sharedModelUse" -> pin(call)?.let {
                        sharedFiles?.use(it)
                        null
                    }
                    "sharedModelUnuse" -> pin(call)?.let {
                        mapOf("apps" to (sharedFiles?.unuse(it) ?: emptyList<String>()))
                    }
                    "sharedModelApps" -> pin(call)?.let {
                        mapOf("apps" to (sharedFiles?.apps(it) ?: emptyList<String>()))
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



    private fun onUnmeteredNetwork(): Boolean {
        val ctx = context ?: return true
        val cm = ctx.getSystemService(ConnectivityManager::class.java) ?: return true
        val caps = cm.getNetworkCapabilities(cm.activeNetwork) ?: return false
        return caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
    }

    private fun pin(call: MethodCall): ModelPin? {
        val sha = call.argument<String>("sha256") ?: return null
        val size = call.argument<Number>("size")?.toLong() ?: return null
        return ModelPin(
            call.argument<String>("name") ?: "model",
            call.argument<String>("revision") ?: "main",
            call.argument<String>("file") ?: sha,
            size,
            sha,
        )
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
        // Stop: what arrived is the reply; Gemma stops writing too.
        runCatching { answering?.cancelProcess() }
        turn?.cancel()
        turn = null
    }

    /**
     * Gemini Nano takes one string: the app gives it the turn flattened.
     * The instructions go first, as a prompt prefix where the phone keeps
     * one read between calls (ML Kit's implicit prefix cache), so a turn
     * reads only the conversation and the words; the text is the same
     * either way. AICore asks a busy caller to retry with backoff: up to
     * three tries, waiting what it says (or 1, 2, 4 s), while nothing has
     * been said yet.
     */
    private suspend fun builtInTurn(args: Map<*, *>, send: (String) -> Unit) {
        val system = args["system"] as? String ?: ""
        val prompt = args["prompt"] as? String ?: ""
        val client = Generation.getClient()
        val cached = system.isNotEmpty() && (prefixCache
            ?: runCatching { Feature.PREFIX_CACHING in client.getAvailableFeatures() }.getOrDefault(false).also { prefixCache = it })
        val request = if (cached) {
            generateContentRequest(TextPart(prompt)) { promptPrefix = PromptPrefix("$system\n\n") }
        } else {
            generateContentRequest(TextPart("$system\n\n$prompt")) {}
        }
        var said = false
        var attempt = 0
        while (true) {
            try {
                client.generateContentStream(request).collect { chunk ->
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

    /**
     * The conversation of the last reply: [key] its instructions and
     * temperature, [talk] what it has read and said, line by line.
     */
    private class Kept(val key: String, val talk: List<Pair<String, String>>, val conversation: Conversation)

    private fun dropKept() {
        kept?.let { runCatching { it.conversation.close() } }
        kept = null
    }

    private fun sameTalk(a: List<Pair<String, String>>, b: List<Pair<String, String>>) =
        a.size == b.size && a.indices.all { a[it].first == b[it].first && a[it].second.trim() == b[it].second.trim() }

    /**
     * Gemma's reply: the kept conversation when it has read all but the
     * words, else one of the turn's own. A kept one past [KEEP_TOKENS], a
     * stopped reply or a failed one is closed; a kept one that fails
     * before a word is said is tried once more from the start.
     */
    private suspend fun gemmaTurn(args: Map<*, *>, send: (String) -> Unit) {
        val file = gemma ?: throw IllegalStateException("missing")
        val path = file.modelPath() ?: throw IllegalStateException("missing")
        val system = args["system"] as? String ?: ""
        val prompt = args["prompt"] as? String ?: ""
        val earlier = (args["history"] as? List<*>).orEmpty().mapNotNull { it as? Map<*, *> }.map { m ->
            (if (m["role"] == "user") "user" else "assistant") to (m["content"] as? String ?: "")
        }
        val temperature = (args["temperature"] as? Number)?.toDouble() ?: 0.7
        val key = "$temperature\u0000$system"
        gemmaLock.withLock {
            lastUse = System.currentTimeMillis()
            val e = engine ?: load(path).also { engine = it }
            var attempt = 0
            while (true) {
                val reuse = kept?.takeIf { it.key == key && sameTalk(it.talk, earlier) && it.conversation.isAlive }
                val conversation = if (reuse != null) {
                    kept = null
                    reuse.conversation
                } else {
                    dropKept()
                    e.createConversation(
                        ConversationConfig(
                            systemInstruction = Contents.of(system),
                            initialMessages = earlier.map { (role, text) ->
                                if (role == "user") Message.user(text) else Message.model(text)
                            },
                            samplerConfig = SamplerConfig(topK = 64, topP = 0.95, temperature = temperature),
                        ),
                    )
                }
                val said = StringBuilder()
                val finished = CompletableDeferred<Throwable?>()
                answering = conversation
                val outcome = try {
                    conversation.sendMessageAsync(
                        Contents.of(prompt),
                        object : MessageCallback {
                            override fun onMessage(message: Message) {
                                val piece = message.toString()
                                if (piece.isNotEmpty()) {
                                    said.append(piece)
                                    send(piece)
                                }
                            }

                            override fun onDone() {
                                finished.complete(null)
                            }

                            override fun onError(throwable: Throwable) {
                                finished.complete(throwable)
                            }
                        },
                    )
                    withTimeoutOrNull(TURN_MS) { finished.await() ?: DONE }
                } catch (x: Throwable) {
                    // Stopped (the coroutine cancelled) or refused: not kept.
                    answering = null
                    runCatching { conversation.cancelProcess() }
                    runCatching { conversation.close() }
                    throw x
                }
                answering = null
                lastUse = System.currentTimeMillis()
                when {
                    outcome === DONE -> {
                        if (runCatching { conversation.getTokenCount() }.getOrDefault(0) < KEEP_TOKENS) {
                            kept = Kept(key, earlier + ("user" to prompt) + ("assistant" to said.toString()), conversation)
                        } else {
                            runCatching { conversation.close() }
                        }
                        return
                    }
                    outcome == null -> {
                        // Out of time: what arrived is the reply.
                        runCatching { conversation.cancelProcess() }
                        runCatching { conversation.close() }
                        return
                    }
                    else -> {
                        runCatching { conversation.close() }
                        if (reuse != null && said.isEmpty() && attempt == 0) {
                            attempt++
                            continue
                        }
                        throw outcome as Throwable
                    }
                }
            }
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
        dropKept()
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

        /** A kept conversation longer than this is closed, well short of the model's room. */
        const val KEEP_TOKENS = 3000
        val DONE = Any()
        val NOT_IMPLEMENTED = Any()
    }
}
