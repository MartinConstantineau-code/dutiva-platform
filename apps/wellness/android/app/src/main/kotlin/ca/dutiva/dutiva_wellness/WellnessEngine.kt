package ca.dutiva.dutiva_wellness

import android.app.Activity
import android.content.Context
import io.flutter.embedding.android.FlutterFragment
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * One Flutter engine for the app and Mira's bubble. Both windows show the
 * same Dart app, so there is one vault, one Mira conversation and one app
 * lock: a second engine would open the encrypted database a second time.
 *
 * An engine draws in one activity at a time. When the other window takes
 * it (the bubble opens over the app, or the app comes back), the one left
 * behind is told ([WellnessFragment]) and rebuilds itself when it is next
 * shown; the Dart side keeps its state throughout.
 */
object WellnessEngine {
    const val ID = "wellness"
    private const val CHANNEL = "ca.dutiva.wellness/bubble"

    private var channel: MethodChannel? = null

    /** The window drawing now; the channel's calls that need one use it. */
    var activity: Activity? = null

    fun ensure(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ID)?.let { return it }
        // Plugins register themselves (the engine's default); the default
        // entrypoint runs once, here, since a cached engine is never
        // started by the window that shows it.
        val engine = FlutterEngine(context.applicationContext)
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        val ch = MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
        ch.setMethodCallHandler { call, result ->
            val app = context.applicationContext
            when (call.method) {
                "state" -> result.success(MiraBubble.state(app))
                "float" -> {
                    val act = activity
                    if (act != null && MiraBubble.needsPermission(app)) {
                        // Android 13+: the member says yes once; they tap
                        // the menu item again afterwards.
                        act.requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 17)
                        result.success("permission")
                    } else {
                        val ok = MiraBubble.float(
                            app,
                            name = call.argument<String>("name") ?: "Mira",
                            you = call.argument<String>("you") ?: "",
                            line = call.argument<String>("line") ?: "",
                            channelName = call.argument<String>("channel") ?: "Mira",
                            avatar = call.argument<ByteArray>("avatar"),
                        )
                        result.success(if (ok) "floating" else "refused")
                    }
                }
                "close" -> {
                    MiraBubble.close(app)
                    (activity as? MiraBubbleActivity)?.finish()
                    result.success(null)
                }
                "settings" -> {
                    val act = activity
                    if (act != null) act.startActivity(MiraBubble.settingsIntent(app))
                    result.success(act != null)
                }
                else -> result.notImplemented()
            }
        }
        channel = ch
        FlutterEngineCache.getInstance().put(ID, engine)
        return engine
    }

    /** Tells the Dart side which window it is drawing in: "app" or "bubble". */
    fun showing(activity: Activity, surface: String) {
        this.activity = activity
        channel?.invokeMethod("surface", surface)
    }
}

/** The app's fragment: notices when the other window takes the engine. */
class WellnessFragment : FlutterFragment() {
    var evicted = false
        private set

    override fun detachFromFlutterEngine() {
        evicted = true
        super.detachFromFlutterEngine()
    }
}

/** Shared by the app's window and the bubble's. */
abstract class WellnessActivity : FlutterFragmentActivity() {
    abstract val surface: String

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        WellnessEngine.ensure(this)
        super.onCreate(savedInstanceState)
    }

    override fun getCachedEngineId(): String = WellnessEngine.ID

    override fun createFlutterFragment(): FlutterFragment =
        FlutterFragment.CachedEngineFragmentBuilder(WellnessFragment::class.java, WellnessEngine.ID)
            .renderMode(renderMode)
            // Opaque, as the app's windows are.
            .transparencyMode(io.flutter.embedding.android.TransparencyMode.opaque)
            .shouldAttachEngineToActivity(shouldAttachEngineToActivity())
            .destroyEngineWithFragment(false)
            .build()

    override fun onResume() {
        super.onResume()
        val fragment = supportFragmentManager.fragments.filterIsInstance<WellnessFragment>().firstOrNull()
        if (fragment?.evicted == true) {
            // The other window had the engine: take it back by rebuilding.
            recreate()
            return
        }
        WellnessEngine.showing(this, surface)
    }
}
