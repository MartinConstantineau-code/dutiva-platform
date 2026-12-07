package ca.dutiva.dutiva_device_ai

import android.content.Context
import android.net.Uri
import android.os.ParcelFileDescriptor
import java.io.File

/**
 * Generic pinned public model files in Android's shared store (ADR-0030).
 * Gemma keeps its richer DownloadManager lifecycle in [GemmaFile]; small
 * model packages managed from Dart use these verified file operations.
 */
class SharedFiles(private val context: Context) {
    val store = ModelStore(context)
    private val peers = mutableMapOf<String, SharedModel>()

    fun localDir(): String = File(context.filesDir, "models-local").apply { mkdirs() }.absolutePath

    fun file(pin: ModelPin): String? {
        if (!store.sharing) return null
        if (store.ready(pin.sha256, pin.size)) {
            store.use(pin.sha256, context.packageName)
            return store.file(pin.sha256).absolutePath
        }
        return peer(pin)?.path
    }

    fun offer(pin: ModelPin, path: String): String? {
        if (!store.sharing) return null
        val offered = store.offer(File(path), pin) ?: return null
        store.use(pin.sha256, context.packageName)
        return offered.absolutePath
    }

    fun use(pin: ModelPin) {
        peers[pin.sha256]?.let { usePeer(it.holder, pin.sha256) } ?: store.use(pin.sha256, context.packageName)
    }

    fun unuse(pin: ModelPin): List<String> {
        val left = store.unuse(pin.sha256, context.packageName).toMutableSet()
        peers.remove(pin.sha256)?.let { s ->
            left += peerUnuse(s.holder, pin.sha256)
            runCatching { s.fd.close() }
        }
        return (left - context.packageName).toList()
    }

    fun apps(pin: ModelPin): List<String> {
        if (store.ready(pin.sha256, pin.size)) return store.apps(pin.sha256) - context.packageName
        val s = peers[pin.sha256] ?: return emptyList()
        return peerApps(s.holder, pin.sha256) - context.packageName
    }

    /** A peer's copy, hashed in this process before use and kept open so
     * `/proc/self/fd/N` remains readable for as long as the process uses it. */
    private fun peer(pin: ModelPin): SharedModel? {
        peers[pin.sha256]?.let { s ->
            if (s.fd.fileDescriptor.valid()) return s
            runCatching { s.fd.close() }
            peers.remove(pin.sha256)
        }
        for (pkg in ModelStore.DUTIVA_PACKAGES) {
            if (pkg == context.packageName) continue
            val st = statPeer(pkg, pin.sha256) ?: continue
            if (st != pin.size) continue
            val fd = openPeer(pkg, pin.sha256) ?: continue
            if (GemmaFile.sha256fd(fd) == pin.sha256) {
                usePeer(pkg, pin.sha256)
                val shared = SharedModel(pkg, fd, "/proc/self/fd/${fd.fd}")
                peers[pin.sha256] = shared
                return shared
            }
            runCatching { fd.close() }
        }
        return null
    }

    private fun callPeer(pkg: String, method: String, sha: String) = runCatching {
        context.contentResolver.call(ModelStore.authority(pkg), method, sha, null)
    }.getOrNull()

    private fun statPeer(pkg: String, sha: String): Long? {
        val size = callPeer(pkg, "stat", sha)?.getLong("size", -1) ?: -1
        return if (size < 0) null else size
    }

    private fun openPeer(pkg: String, sha: String): ParcelFileDescriptor? = runCatching {
        context.contentResolver.openFileDescriptor(
            Uri.parse("content://${ModelStore.authority(pkg)}/file/$sha"),
            "r",
        )
    }.getOrNull()

    private fun usePeer(pkg: String, sha: String) = callPeer(pkg, "use", sha)

    private fun peerUnuse(pkg: String, sha: String): List<String> =
        callPeer(pkg, "unuse", sha)?.getStringArrayList("apps")?.toList() ?: emptyList()

    private fun peerApps(pkg: String, sha: String): List<String> =
        callPeer(pkg, "apps", sha)?.getStringArrayList("apps")?.toList() ?: emptyList()

    private class SharedModel(val holder: String, val fd: ParcelFileDescriptor, val path: String)
}
