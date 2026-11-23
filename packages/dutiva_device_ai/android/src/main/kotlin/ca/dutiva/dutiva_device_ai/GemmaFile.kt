package ca.dutiva.dutiva_device_ai

import android.app.ActivityManager
import android.app.DownloadManager
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.StatFs
import java.io.File
import java.security.MessageDigest

/**
 * Gemma 4 E2B on this phone (ADR-0016, ADR-0018): one file, from one pinned
 * Hugging Face revision, downloaded by Android's DownloadManager (it
 * resumes, survives the app closing, and keeps to Wi-Fi when asked),
 * then checked by SHA-256 before anything loads it. A file that fails
 * the check is deleted. Nothing about the member goes with the request.
 *
 * States: `unsupported` (the phone can't run it: memory, ABI or room),
 * `absent`, `downloading`, `waiting` (paused by the system: no Wi-Fi, no
 * network), `checking`, `failed`, `ready`.
 */
class GemmaFile(private val context: Context) {
    // Wellness's earlier `dutiva_mind` kept the file here under these
    // names: a model it downloaded stays usable.
    private val prefs = context.getSharedPreferences("dutiva_mind", Context.MODE_PRIVATE)
    private val downloads = context.getSystemService(DownloadManager::class.java)

    @Volatile private var checking = false

    @Volatile private var lastFailure: String? = null

    private fun dir(): File = File(context.getExternalFilesDir(null) ?: context.filesDir, "mind").apply { mkdirs() }

    /** The checked model, once it passed. */
    fun file(): File = File(dir(), FILE)

    private fun part(): File = File(dir(), "$FILE.part")

    private fun verified(): File = File(dir(), "$FILE.sha256")

    fun ready(): Boolean = file().isFile && verified().isFile && verified().readText().trim() == SHA256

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
     * A file an earlier build downloaded without a check (Invest's, in
     * `files/models/`): moved into place and checked like a new download.
     */
    private fun adopt() {
        val old = File(context.filesDir, "models/$FILE")
        if (!old.isFile || ready() || checking || prefs.getLong(KEY_ID, -1) >= 0) return
        part().delete()
        val moved = runCatching { old.renameTo(part()) || old.copyTo(part(), overwrite = true).let { old.delete() } }
        if (moved.getOrDefault(false)) check()
    }

    fun state(): Map<String, Any?> {
        adopt()
        if (ready()) return describe("ready", SIZE, SIZE)
        val why = unsupported()
        if (why != null) return describe("unsupported", 0, SIZE, why)
        if (checking) return describe("checking", SIZE, SIZE)
        val id = prefs.getLong(KEY_ID, -1)
        if (id < 0) return describe(if (lastFailure != null) "failed" else "absent", 0, SIZE, lastFailure)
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
     * Starts the download: on Wi-Fi only unless [wifiOnly] is false. From
     * [mirror] (an `https` address the app names) when given, else Hugging
     * Face; [token], the person's own Hugging Face access, goes only to
     * Hugging Face. The file is checked against [SHA256] either way.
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

    /** Stops a download, or removes the model, and every file of it. */
    fun remove() {
        val id = prefs.getLong(KEY_ID, -1)
        if (id >= 0) downloads.remove(id)
        forget()
        lastFailure = null
        part().delete()
        file().delete()
        verified().delete()
    }

    private fun forget() = prefs.edit().remove(KEY_ID).apply()

    /** The finished file's SHA-256, off the main thread; renamed into place only if it matches. */
    private fun check() {
        if (checking) return
        checking = true
        Thread {
            try {
                val got = sha256(part())
                forget()
                if (got == SHA256 && part().renameTo(file())) {
                    verified().writeText(SHA256)
                } else {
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

    private fun describe(state: String, done: Long, total: Long, why: String? = null) =
        mapOf("state" to state, "done" to done, "total" to total, "why" to why)

    companion object {
        const val FILE = "gemma-4-E2B-it.litertlm"

        /** The pinned revision of `litert-community/gemma-4-E2B-it-litert-lm` (Apache-2.0, not gated). */
        const val REVISION = "2e12bfd869b2962984f97a1f2a26807316d534cc"
        const val URL = "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/$REVISION/$FILE"
        const val SIZE = 2_588_147_712L
        const val SHA256 = "181938105e0eefd105961417e8da75903eacda102c4fce9ce90f50b97139a63c"
        const val TITLE = "Gemma 4"

        /** Under 6 GB of memory the model and the app crowd each other out. */
        const val MIN_MEMORY = 6L * 1024 * 1024 * 1024 - 512L * 1024 * 1024

        /** Room left over beside the file. */
        const val ROOM = 512L * 1024 * 1024
        private const val KEY_ID = "download"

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
    }
}
