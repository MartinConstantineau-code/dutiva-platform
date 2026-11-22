package ca.dutiva.dutiva_mind

import android.content.ComponentCallbacks2
import android.content.Context
import android.content.res.Configuration
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Mira's mind on the phone (ADR-0015), over one channel,
 * `ca.dutiva/mind`:
 *
 * - `state` → the model's state ([PhoneModel]); `download` {wifiOnly};
 *   `remove` (stops the server, deletes every file).
 * - `start` → {url, token, model}: the phone's model server listening on
 *   127.0.0.1 (null until the model is ready). The app hands these to the
 *   core's local-model settings once; the token stays the same run to run.
 * - events: `mindState` while a download or its check runs.
 *
 * The OS asking for memory back frees the loaded model (the server keeps
 * listening and loads it again on the next request).
 */
class DutivaMindPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private var channel: MethodChannel? = null
    private var context: Context? = null
    private var model: PhoneModel? = null
    private var server: MindServer? = null
    private val main = Handler(Looper.getMainLooper())
    private var watching = false

    private val trim = object : ComponentCallbacks2 {
        override fun onConfigurationChanged(newConfig: Configuration) {}

        override fun onLowMemory() {
            server?.release()
        }

        override fun onTrimMemory(level: Int) {
            if (level != ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) server?.release()
        }
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        model = PhoneModel(binding.applicationContext)
        channel = MethodChannel(binding.binaryMessenger, "ca.dutiva/mind").also { it.setMethodCallHandler(this) }
        binding.applicationContext.registerComponentCallbacks(trim)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context?.unregisterComponentCallbacks(trim)
        server?.stop()
        server = null
        channel?.setMethodCallHandler(null)
        channel = null
        context = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val m = model ?: return result.success(null)
        when (call.method) {
            "state" -> background(result) { m.state() }
            "download" -> background(result) {
                m.download(call.argument<Boolean>("wifiOnly") ?: true)
                watch()
                m.state()
            }
            "remove" -> background(result) {
                server?.stop()
                server = null
                m.remove()
                m.state()
            }
            "start" -> background(result) { start(m) }
            else -> result.notImplemented()
        }
    }

    private fun start(m: PhoneModel): Map<String, Any?>? {
        if (!m.ready()) return null
        val c = context ?: return null
        val prefs = c.getSharedPreferences("dutiva_mind", Context.MODE_PRIVATE)
        val token = prefs.getString("token", null) ?: MindServer.newToken().also {
            prefs.edit().putString("token", it).apply()
        }
        val s = server ?: MindServer(m.file(), c.cacheDir, token).also { server = it }
        val port = s.start()
        return mapOf("url" to "http://127.0.0.1:$port", "token" to token, "model" to PhoneModel.MODEL)
    }

    /** Reports the state every second while a download or its check runs. */
    private fun watch() {
        if (watching) return
        watching = true
        val tick = object : Runnable {
            override fun run() {
                val m = model ?: return run { watching = false }
                Thread {
                    val s = m.state()
                    main.post {
                        channel?.invokeMethod("mindState", s)
                        if (s["state"] in setOf("downloading", "waiting", "checking")) {
                            main.postDelayed(this, 1000)
                        } else {
                            watching = false
                        }
                    }
                }.start()
            }
        }
        main.post(tick)
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        Thread {
            val out = try {
                work()
            } catch (e: Exception) {
                null
            }
            main.post { result.success(out) }
        }.start()
    }
}
