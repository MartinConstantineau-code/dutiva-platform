package ca.dutiva.dutiva_carry

import android.content.Intent
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

/**
 * Receives text the member shares into the app (ACTION_SEND, text/plain),
 * whether it launched the app or arrived while it was open. It holds one
 * piece of text, in memory only, until the app takes it; nothing is
 * written anywhere. The app shows it in full and keeps nothing unless the
 * member says so (ADR-0002).
 */
class DutivaCarryPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    PluginRegistry.NewIntentListener {
    private var channel: MethodChannel? = null
    private var activity: ActivityPluginBinding? = null
    private var waiting: String? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding
        binding.addOnNewIntentListener(this)
        take(binding.activity.intent)?.let { waiting = it }
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onDetachedFromActivity() {
        activity?.removeOnNewIntentListener(this)
        activity = null
    }

    override fun onNewIntent(intent: Intent): Boolean {
        val text = take(intent) ?: return false
        waiting = text
        channel?.invokeMethod("arrived", null)
        return true
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "take" -> {
                result.success(waiting)
                waiting = null
            }
            else -> result.notImplemented()
        }
    }

    /** The shared text, once: the intent is emptied so a rotation or a
     *  return to the app never offers it again. */
    private fun take(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND) return null
        if (intent.type?.startsWith("text/plain") != true) return null
        val text = intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
        intent.removeExtra(Intent.EXTRA_TEXT)
        intent.action = Intent.ACTION_MAIN
        return text?.take(MAX_CHARS)
    }

    private companion object {
        const val CHANNEL = "ca.dutiva/carry"

        /** Far more than a memory holds (4,000), so the member sees that
         *  it is too long, without holding a whole book in memory. */
        const val MAX_CHARS = 20_000
    }
}
