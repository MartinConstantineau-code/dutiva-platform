package ca.dutiva.dutiva_voice

import android.app.Activity
import android.content.Context
import com.google.android.play.core.assetpacks.AssetPackException
import com.google.android.play.core.assetpacks.AssetPackManager
import com.google.android.play.core.assetpacks.AssetPackManagerFactory
import com.google.android.play.core.assetpacks.AssetPackState
import com.google.android.play.core.assetpacks.AssetPackStateUpdateListener
import com.google.android.play.core.assetpacks.AssetPackStates
import com.google.android.play.core.assetpacks.model.AssetPackStatus
import java.io.File

/**
 * June's files from Google Play (ADR-0004, how June's files reach a
 * phone): two on-demand asset packs, `june_model` (config, weights,
 * tokenizer) and `june_voice` (her voice state). The engine never
 * downloads; Play does, and this hands the app where the files landed.
 * The engine still checks every file's SHA-256 before it loads.
 *
 * One state for both packs, the first that applies:
 * `unavailable` (not installed from Play: no packs to ask for),
 * `failed`, `wifi` (waiting for Wi-Fi; the member may allow mobile data),
 * `confirm` (Play wants the member's go-ahead), `downloading`, `ready`
 * (both on the device, with each file's path), else `absent`.
 */
class JunePacks(context: Context, private val send: (Map<String, Any?>) -> Unit) {
    private val manager: AssetPackManager = AssetPackManagerFactory.getInstance(context)
    private var listening = false

    private val listener = AssetPackStateUpdateListener { _ ->
        // One pack moved: report both, as one state.
        states { send(it) }
    }

    /** Both packs' state now. */
    fun states(done: (Map<String, Any?>) -> Unit) {
        manager.getPackStates(PACKS)
            .addOnSuccessListener { done(describe(it)) }
            .addOnFailureListener { done(unavailable(it)) }
    }

    /** Asks Play for both packs; progress comes as `junePack` events. */
    fun fetch(done: (Map<String, Any?>) -> Unit) {
        if (!listening) {
            manager.registerListener(listener)
            listening = true
        }
        manager.fetch(PACKS)
            .addOnSuccessListener { done(describe(it)) }
            .addOnFailureListener { done(unavailable(it)) }
    }

    /**
     * Play's own dialog: the member allows the download on mobile data,
     * or confirms one Play holds. True when it was shown.
     */
    @Suppress("DEPRECATION")
    fun confirm(activity: Activity?, done: (Boolean) -> Unit) {
        if (activity == null) return done(false)
        manager.showConfirmationDialog(activity)
            .addOnSuccessListener { done(true) }
            .addOnFailureListener { done(false) }
    }

    /** Removes both packs (the member's Remove). */
    fun remove(done: (Boolean) -> Unit) {
        var left = PACKS.size
        var ok = true
        for (pack in PACKS) {
            manager.removePack(pack)
                .addOnFailureListener { ok = false }
                .addOnCompleteListener {
                    left -= 1
                    if (left == 0) done(ok)
                }
        }
    }

    fun close() {
        if (listening) manager.unregisterListener(listener)
        listening = false
    }

    private fun describe(states: AssetPackStates): Map<String, Any?> {
        val packs = PACKS.map { states.packStates()[it] }
        val statuses = packs.map { it?.status() ?: AssetPackStatus.UNKNOWN }
        val state = state(statuses)
        val paths = if (state == "ready") paths() else null
        return mapOf(
            "state" to (if (state == "ready" && paths == null) "absent" else state),
            "total" to states.totalBytes(),
            "done" to packs.sumOf { it?.bytesDownloaded() ?: 0L },
            "paths" to paths,
            "error" to packs.firstNotNullOfOrNull { p -> p?.errorCode()?.takeIf { it != 0 } },
        )
    }

    /** Where each file landed, once both packs are on the device. */
    private fun paths(): Map<String, String>? {
        val out = mutableMapOf<String, String>()
        for ((pack, files) in FILES) {
            val dir = manager.getPackLocation(pack)?.assetsPath() ?: return null
            for (f in files) {
                val file = File(dir, f)
                if (!file.isFile) return null
                out[f] = file.absolutePath
            }
        }
        return out
    }

    private fun unavailable(e: Exception): Map<String, Any?> =
        mapOf(
            "state" to "unavailable",
            "total" to 0L,
            "done" to 0L,
            "paths" to null,
            "error" to (e as? AssetPackException)?.errorCode,
        )

    companion object {
        val FILES =
            mapOf(
                "june_model" to listOf("config.json", "model.safetensors", "tokenizer.json"),
                "june_voice" to listOf("june-pocket.safetensors"),
            )
        val PACKS = FILES.keys.toList()

        /** Both packs' statuses as one state (see the class). */
        fun state(statuses: List<Int>): String =
            when {
                statuses.any { it == AssetPackStatus.FAILED } -> "failed"
                statuses.any { it == AssetPackStatus.WAITING_FOR_WIFI } -> "wifi"
                statuses.any { it == AssetPackStatus.REQUIRES_USER_CONFIRMATION } -> "confirm"
                statuses.all { it == AssetPackStatus.COMPLETED } -> "ready"
                statuses.any {
                    it == AssetPackStatus.PENDING ||
                        it == AssetPackStatus.DOWNLOADING ||
                        it == AssetPackStatus.TRANSFERRING
                } -> "downloading"
                else -> "absent"
            }
    }
}
