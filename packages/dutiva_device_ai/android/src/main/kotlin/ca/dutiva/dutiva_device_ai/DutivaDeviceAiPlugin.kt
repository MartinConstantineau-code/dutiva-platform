package ca.dutiva.dutiva_device_ai

import android.content.Context
import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * A model on this phone for an app's assistant (ADR-0015).
 *
 * - Built in: Gemini Nano through ML Kit's Prompt API (AICore), where the
 *   phone has it. The platform fetches the model on the member's say.
 * - Gemma: a `.litertlm` file the app downloaded, run by LiteRT-LM on the
 *   CPU (every phone has one; the GPU backend varies by vendor). The
 *   engine stays open between turns: opening it takes seconds.
 *
 * It holds no rule: the app's core builds every turn and files the reply.
 */
class DutivaDeviceAiPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val gemmaLock = Mutex()
    private var engine: Engine? = null
    private var enginePath: String? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
        closeEngine()
        scope.cancel()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        scope.launch {
            val answer = runCatching {
                when (call.method) {
                    "status" -> status()
                    "prepareBuiltIn" -> prepareBuiltIn()
                    "askBuiltIn" -> askBuiltIn(
                        call.argument<String>("system").orEmpty(),
                        call.argument<String>("prompt").orEmpty(),
                    )
                    "askGemma" -> askGemma(
                        call.argument<String>("path").orEmpty(),
                        call.argument<String>("system").orEmpty(),
                        call.argument<String>("prompt").orEmpty(),
                    )
                    "releaseGemma" -> gemmaLock.withLock { closeEngine() }
                    else -> NOT_IMPLEMENTED
                }
            }
            withContext(Dispatchers.Main) {
                answer.fold(
                    onSuccess = {
                        if (it === NOT_IMPLEMENTED) result.notImplemented() else result.success(it)
                    },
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
            // LiteRT-LM runs on 64-bit phones, the only ones this app ships for.
            "gemma" to android.os.Process.is64Bit(),
        )
    }

    private suspend fun prepareBuiltIn() {
        var failed: Throwable? = null
        Generation.getClient().download().collect { s ->
            if (s is DownloadStatus.DownloadFailed) failed = s.e
        }
        failed?.let { throw it }
    }

    private suspend fun askBuiltIn(system: String, prompt: String): String {
        val response = Generation.getClient().generateContent("$system\n\n$prompt")
        return response.candidates.firstOrNull()?.text.orEmpty()
    }

    private suspend fun askGemma(path: String, system: String, prompt: String): String =
        gemmaLock.withLock {
            val e = openEngine(path)
            val conversation = e.createConversation(
                ConversationConfig(systemInstruction = Contents.of(system)),
            )
            try {
                conversation.sendMessage(prompt).toString()
            } finally {
                conversation.close()
            }
        }

    private fun openEngine(path: String): Engine {
        engine?.let { if (enginePath == path) return it }
        closeEngine()
        val e = Engine(
            EngineConfig(
                modelPath = path,
                backend = Backend.CPU(),
                cacheDir = context?.cacheDir?.path,
            ),
        )
        e.initialize()
        engine = e
        enginePath = path
        return e
    }

    private fun closeEngine() {
        runCatching { engine?.close() }
        engine = null
        enginePath = null
    }

    private companion object {
        const val CHANNEL = "dutiva_device_ai"
        val NOT_IMPLEMENTED = Any()
    }
}
