package ca.dutiva.dutiva_device_ai

import android.app.ActivityManager
import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.StatFs
import android.system.Os
import android.system.OsConstants
import org.json.JSONObject
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest

/**
 * Gemma 4 E2B on this phone (ADR-0016, ADR-0018), in the shared store
 * (ADR-0030): one pinned file, checked by SHA-256 before anything loads
 * it. This app holds its copy in its own `files/models/`; when another
 * installed Dutiva app already holds it and the person's switch is on,
 * this app opens it through that app's [ModelProvider], checks the hash
 * itself, and reads it in place — no second download, no copy. The
 * holder is named in its manifest until nobody installed lists the
 * file; then it goes.
 *
 * Downloads still come from one pinned Hugging Face revision by
 * Android's DownloadManager (it resumes, survives the app closing, and
 * keeps to Wi-Fi when asked), checked before the file enters the store.
 * A file that fails is deleted; a peer that fails is skipped and the
 * app falls back to its own download on the person's say. Nothing about
 * the member goes with any request.
 *
 * States: `unsupported` (the phone can't run it: memory, ABI or room),
 * `absent`, `downloading`, `waiting` (paused by the system: no Wi-Fi,
 * no network), `checking`, `failed`, `ready`.
 */
class GemmaFile(private val context: Context) {
    // Wellness's earlier `dutiva_mind` kept the file here under these
    // names: a model it downloaded stays usable.
    private val prefs = context.getSharedPreferences("dutiva_mind", Context.MODE_PRIVATE)
    private val downloads = context.getSystemService(DownloadManager::class.java)
    val store = ModelStore(context)

    @Volatile private var checking = false

    @Volatile private var lastFailure: String? = null

    /** The shared copy this process reads, once verified. */
    @Volatile private var shared: SharedModel? = null

    /** When the peer scan last ran empty; it retries after 30 s. */
    @Volatile private var sharedTriedAt = 0L

    /** The download's staging ground; held files live in the store. */
    private fun dir(): File = File(context.getExternalFilesDir(null) ?: context.filesDir, "mind").apply { mkdirs() }

    /** The checked model this app holds, once it passed. */
    fun file(): File = store.file(SHA256)

    private fun part(): File = File(dir(), "$FILE.part")

    private fun heldReady(): Boolean = store.ready(SHA256, SIZE)

    /** Ready to load: this app's own verified copy, or a peer's. */
    fun ready(): Boolean = heldReady() || sharedReady() != null

    /**
     * What the engine opens: the held file's path, or `/proc/self/fd/N`
     * for a peer's file (the descriptor stays open for the process's
     * life — the engine may map it at any point of a turn).
     */
    fun modelPath(): String? = when {
        heldReady() -> file().path
        else -> sharedReady()?.path
    }

    /** Why this phone can't run it, or null. */
    fun unsupported(): String? {
        val mem = ActivityManager.MemoryInfo()
        context.getSystemService(ActivityManager::class.java).getMemoryInfo(mem)
        if (mem.totalMem < MIN_MEMORY) return "memory"
        if (Build.SUPPORTED_64_BIT_ABIS.none { it == "arm64-v8a" || it == "x86_64" }) return "abi"
        if (!ready() && StatFs(dir().path).availableBytes < SIZE + ROOM) return "room"
        return null
    }

    /**
     * Files an earlier build left, moved into place and checked like a
     * new download: Invest's `files/models/<name>` (named, before the
     * store made the dir content-addressed) and Wellness's
     * `mind/<name>` with its `.sha256` note.
     */
    private fun adopt() {
        if (ready() || checking || prefs.getLong(KEY_ID, -1) >= 0) return
        val old = File(context.filesDir, "models/$FILE")
        val named = File(dir(), FILE)
        val source = when {
            old.isFile && old.name != SHA256 -> old
            named.isFile -> named
            else -> return
        }
        part().delete()
        val moved = runCatching { source.renameTo(part()) || source.copyTo(part(), overwrite = true).let { source.delete() } }
        File(dir(), "$FILE.sha256").delete()
        if (moved.getOrDefault(false)) check()
    }

    fun state(): Map<String, Any?> {
        adopt()
        if (heldReady()) return describe("ready", SIZE, SIZE)
        if (sharedReady() != null) return describe("ready", SIZE, SIZE)
        val why = unsupported()
        if (why != null) return describe("unsupported", 0, SIZE, why)
        if (checking) return describe("checking", SIZE, SIZE)
        val id = prefs.getLong(KEY_ID, -1)
        if (id < 0) {
            // A staged file with no download behind it (left by a crash,
            // or put there by a repair tool) is checked like a finished
            // one before the app asks the person to download.
            if (part().isFile) {
                check()
                return describe("checking", SIZE, SIZE)
            }
            return describe(if (lastFailure != null) "failed" else "absent", 0, SIZE, lastFailure)
        }
        downloads.query(DownloadManager.Query().setFilterById(id)).use { c ->
            if (!c.moveToFirst()) {
                forget()
                return describe("absent", 0, SIZE)
            }
            val status = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
            val done = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
            return when (status) {
                DownloadManager.STATUS_SUCCESSFUL -> {
                    check()
                    describe("checking", SIZE, SIZE)
                }
                DownloadManager.STATUS_FAILED -> {
                    val reason = c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_REASON))
                    forget()
                    part().delete()
                    lastFailure = "download_$reason"
                    describe("failed", 0, SIZE, lastFailure)
                }
                DownloadManager.STATUS_PAUSED -> describe("waiting", done, SIZE)
                else -> describe("downloading", done, SIZE)
            }
        }
    }

    /**
     * Starts the download: on Wi-Fi only unless [wifiOnly] is false —
     * and never when a copy already serves (this app's or a peer's).
     * From [mirror] (an `https` address the app names) when given, else
     * Hugging Face; [token], the person's own Hugging Face access, goes
     * only to Hugging Face. The file is checked against [SHA256] either
     * way.
     */
    fun download(wifiOnly: Boolean, token: String?, mirror: String?) {
        if (ready() || prefs.getLong(KEY_ID, -1) >= 0) return
        lastFailure = null
        part().delete()
        val url = if (mirror != null && mirror.startsWith("https://")) "${mirror.trimEnd('/')}/$FILE" else URL
        val request =
            DownloadManager.Request(Uri.parse(url))
                .setTitle(TITLE)
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
                .setDestinationUri(Uri.fromFile(part()))
                .setAllowedOverMetered(!wifiOnly)
                .setAllowedOverRoaming(false)
        if (!token.isNullOrBlank() && Uri.parse(url).host == "huggingface.co") {
            request.addRequestHeader("Authorization", "Bearer ${token.trim()}")
        }
        prefs.edit().putLong(KEY_ID, downloads.enqueue(request)).apply()
    }

    /**
     * Stops a download, or stops listing the model: this app's own
     * listing goes, and when it consumed a peer's file it unlists there
     * too — the holder removes the file when no installed app is left.
     * Returns the installed packages still listing it, for "the file
     * stays until you remove it there".
     */
    fun remove(): List<String> {
        val id = prefs.getLong(KEY_ID, -1)
        if (id >= 0) downloads.remove(id)
        forget()
        lastFailure = null
        part().delete()
        File(dir(), FILE).delete()
        File(dir(), "$FILE.sha256").delete()
        val left = store.unuse(SHA256, context.packageName).toMutableSet()
        shared?.let { s -> left += peerUnuse(s.holder, SHA256); runCatching { s.fd.close() } }
        shared = null
        sharedTriedAt = 0
        prefs.edit().remove(KEY_SHARED).apply()
        return (left - context.packageName).toList()
    }

    /**
     * The other installed apps that list the file — for "also used by"
     * lines. From this app's manifest when it holds, from the holder's
     * when it reads a peer's.
     */
    fun appsUsing(): List<String> {
        if (heldReady()) return store.apps(SHA256) - context.packageName
        val s = shared ?: return emptyList()
        return peerApps(s.holder, SHA256) - context.packageName
    }

    private fun forget() = prefs.edit().remove(KEY_ID).apply()

    /** The finished file's SHA-256, off the main thread; it enters the store only if it matches. */
    private fun check() {
        if (checking) return
        checking = true
        Thread {
            try {
                forget()
                if (store.offer(part(), PIN) == null) {
                    part().delete()
                    lastFailure = "checksum"
                }
            } catch (e: Exception) {
                part().delete()
                lastFailure = "checksum"
            } finally {
                checking = false
            }
        }.start()
    }

    // ── Reading a peer's copy ───────────────────────────────────────

    /**
     * A peer's copy, verified this process's way: the descriptor is
     * hashed once and kept open, and re-verified by stat while the
     * holder's size and mtime stand (the app's own marker, kept across
     * launches in prefs). A peer that refuses, stalls or mismatches is
     * skipped — the app falls back to its own download.
     */
    private fun sharedReady(): SharedModel? {
        if (!store.sharing) return null
        shared?.let { s ->
            val st = statPeer(s.holder, SHA256)
            if (st != null && st.size == s.size && st.mtime == s.mtime) {
                if (!s.fd.fileDescriptor.valid()) {
                    runCatching { s.fd.close() }
                    shared = null
                } else {
                    return s
                }
            } else {
                runCatching { s.fd.close() }
                shared = null
                prefs.edit().remove(KEY_SHARED).apply()
            }
        }
        if (System.currentTimeMillis() - sharedTriedAt < 30_000) return null
        sharedTriedAt = System.currentTimeMillis()
        // The marker from last launch: same holder, same size and mtime —
        // open and go, no 2.6 GB rehash.
        val marked = runCatching {
            JSONObject(prefs.getString(KEY_SHARED, "") ?: "").let {
                Triple(it.getString("holder"), it.getLong("size"), it.getLong("mtime"))
            }
        }.getOrNull()
        for (pkg in ModelStore.DUTIVA_PACKAGES) {
            if (pkg == context.packageName) continue
            val st = statPeer(pkg, SHA256) ?: continue
            if (st.size != SIZE) continue
            val fd = openPeer(pkg, SHA256) ?: continue
            if (marked != null && marked.first == pkg && marked.second == st.size && marked.third == st.mtime) {
                usePeer(pkg, SHA256)
                shared = SharedModel(pkg, fd, "/proc/self/fd/${fd.fd}", st.size, st.mtime)
                return shared
            }
            val got = sha256fd(fd)
            if (got == SHA256) {
                usePeer(pkg, SHA256)
                prefs.edit().putString(
                    KEY_SHARED,
                    JSONObject().put("holder", pkg).put("size", st.size).put("mtime", st.mtime).toString(),
                ).apply()
                shared = SharedModel(pkg, fd, "/proc/self/fd/${fd.fd}", st.size, st.mtime)
                return shared
            }
            runCatching { fd.close() }
        }
        return null
    }

    private fun callPeer(pkg: String, method: String, sha: String) = runCatching {
        context.contentResolver.call(ModelStore.authority(pkg), method, sha, null)
    }.getOrNull()

    private fun statPeer(pkg: String, sha: String): SharedStat? {
        val b = callPeer(pkg, "stat", sha) ?: return null
        val size = b.getLong("size", -1)
        return if (size < 0) null else SharedStat(size, b.getLong("mtime", -1))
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

    private fun describe(state: String, done: Long, total: Long, why: String? = null) =
        mapOf(
            "state" to state,
            "done" to done,
            "total" to total,
            "why" to why,
            "sharing" to store.sharing,
            "apps" to appsUsing(),
            "held" to heldReady(),
        )

    private class SharedStat(val size: Long, val mtime: Long)

    private class SharedModel(val holder: String, val fd: ParcelFileDescriptor, val path: String, val size: Long, val mtime: Long)

    companion object {
        const val FILE = "gemma-4-E2B-it.litertlm"

        /** The pinned revision of `litert-community/gemma-4-E2B-it-litert-lm` (Apache-2.0, not gated). */
        const val REVISION = "2e12bfd869b2962984f97a1f2a26807316d534cc"
        const val URL = "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/$REVISION/$FILE"
        const val SIZE = 2_588_147_712L
        const val SHA256 = "181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c"
        const val TITLE = "Gemma 4"
        val PIN = ModelPin("Gemma 4 E2B", REVISION, FILE, SIZE, SHA256)

        /** Under 6 GB of memory the model and the app crowd each other out. */
        const val MIN_MEMORY = 6L * 1024 * 1024 * 1024 - 512L * 1024 * 1024

        /** Room left over beside the file. */
        const val ROOM = 512L * 1024 * 1024
        private const val KEY_ID = "download"
        private const val KEY_SHARED = "shared"

        fun sha256(f: File): String {
            val digest = MessageDigest.getInstance("SHA-256")
            f.inputStream().buffered(1 shl 20).use { input ->
                val buf = ByteArray(1 shl 20)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    digest.update(buf, 0, n)
                }
            }
            return digest.digest().joinToString("") { "%02x".format(it) }
        }

        /**
         * The descriptor's bytes' SHA-256, read through a dup so [pfd]
         * stays open; its position is rewound for the engine after.
         */
        fun sha256fd(pfd: ParcelFileDescriptor): String {
            val digest = MessageDigest.getInstance("SHA-256")
            ParcelFileDescriptor.dup(pfd.fileDescriptor).use { dup ->
                ParcelFileDescriptor.AutoCloseInputStream(dup).buffered(1 shl 20).use { input ->
                    val buf = ByteArray(1 shl 20)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        digest.update(buf, 0, n)
                    }
                }
            }
            Os.lseek(pfd.fileDescriptor, 0, OsConstants.SEEK_SET)
            return digest.digest().joinToString("") { "%02x".format(it) }
        }
    }
}
