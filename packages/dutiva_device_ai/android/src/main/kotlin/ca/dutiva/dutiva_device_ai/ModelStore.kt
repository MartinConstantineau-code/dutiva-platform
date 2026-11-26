package ca.dutiva.dutiva_device_ai

import android.content.Context
import android.content.pm.PackageManager
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/**
 * The shared model store's rules on Android (ADR-0030): the files this
 * app holds live content-addressed in `files/models/<sha256>`, beside
 * `manifest.json` (name, revision, size, the packages that list each
 * file) and a `<sha256>.mark` marker. The same rules as the Dart side:
 * only a file on the app's pinned list ever enters; a reader checks the
 * hash, or trusts the marker only while size and mtime stand; a file
 * goes when no installed app lists it. The [sharing] switch is on by
 * default; off, this app neither serves its files nor reads a peer's.
 *
 * Serving to the other Dutiva apps is [ModelProvider]'s job; reading a
 * peer is [GemmaFile]'s. Nothing but a pinned public model file ever
 * sits here: never a conversation, key, token, preference, account or
 * anything derived from a person.
 */
class ModelStore(private val context: Context) {
    private val prefs = context.getSharedPreferences("dutiva_models", Context.MODE_PRIVATE)
    private val dir = File(context.filesDir, "models")

    /** The person's switch: on, this app offers and reads shared files. */
    var sharing: Boolean
        get() = prefs.getBoolean(KEY_SHARING, true)
        set(on) = prefs.edit().putBoolean(KEY_SHARING, on).apply()

    /** The file this app holds under [sha], whether listed or not. */
    fun file(sha: String): File = File(dir, sha)

    private fun manifest(): JSONObject = runCatching {
        JSONObject(File(dir, MANIFEST).readText())
    }.getOrDefault(JSONObject())

    @Synchronized
    private fun writeManifest(m: JSONObject) {
        m.put("version", 1)
        dir.mkdirs()
        val tmp = File(dir, "$MANIFEST.tmp")
        tmp.writeText(m.toString())
        if (!tmp.renameTo(File(dir, MANIFEST))) {
            File(dir, MANIFEST).writeText(m.toString())
        }
        tmp.delete()
    }

    private fun entry(m: JSONObject, sha: String): JSONObject? =
        m.optJSONObject("files")?.optJSONObject(sha)

    /**
     * Whether this app holds a loadable file under [sha]: listed in the
     * manifest (a file kept only for peers isn't this app's to load),
     * and the marker stands while size and mtime do, else the file is
     * hashed again.
     */
    fun ready(sha: String, size: Long): Boolean {
        val f = file(sha)
        if (!f.isFile || f.length() != size || entry(manifest(), sha) == null) return false
        val mark = runCatching { JSONObject(File(dir, "$sha.mark").readText()) }.getOrNull()
        if (mark != null && mark.optLong("size") == f.length() && mark.optLong("mtime") == f.lastModified()) {
            return true
        }
        if (GemmaFile.sha256(f) != sha) return false
        writeMark(sha, f)
        return true
    }

    private fun writeMark(sha: String, f: File) {
        File(dir, "$sha.mark").writeText(
            JSONObject().put("size", f.length()).put("mtime", f.lastModified()).toString(),
        )
    }

    /**
     * [src] enters the store pinned and hashed: returns the held file,
     * or null when its bytes aren't [pin]'s. This app lists it either
     * way (it is a holder whether sharing is on or off — the switch
     * gates serving, not storage).
     */
    @Synchronized
    fun offer(src: File, pin: ModelPin): File? {
        if (GemmaFile.sha256(src) != pin.sha256) return null
        dir.mkdirs()
        val dest = file(pin.sha256)
        if (!dest.exists()) {
            if (!src.renameTo(dest)) {
                src.copyTo(dest, overwrite = true)
            }
        }
        src.delete()
        val m = manifest()
        val files = m.optJSONObject("files") ?: JSONObject().also { m.put("files", it) }
        val e = entry(m, pin.sha256) ?: JSONObject()
            .put("name", pin.name)
            .put("revision", pin.revision)
            .put("file", pin.file)
            .put("size", pin.size)
            .put("apps", JSONArray())
            .also { files.put(pin.sha256, it) }
        val apps = e.optJSONArray("apps") ?: JSONArray().also { e.put("apps", it) }
        if ((0 until apps.length()).none { apps.getString(it) == context.packageName }) {
            apps.put(context.packageName)
        }
        writeManifest(m)
        writeMark(pin.sha256, dest)
        return dest
    }

    /** [pkg] starts listing [sha]. No entry, no record. */
    @Synchronized
    fun use(sha: String, pkg: String) {
        val m = manifest()
        val e = entry(m, sha) ?: return
        if (!file(sha).isFile) return
        val apps = e.optJSONArray("apps") ?: JSONArray().also { e.put("apps", it) }
        if ((0 until apps.length()).none { apps.getString(it) == pkg }) apps.put(pkg)
        writeManifest(m)
    }

    /**
     * [pkg] stops listing [sha]; the file goes when no installed app
     * still lists it. Returns the apps that keep it (installed only).
     */
    @Synchronized
    fun unuse(sha: String, pkg: String): List<String> {
        val m = manifest()
        val files = m.optJSONObject("files") ?: return emptyList()
        val e = entry(m, sha) ?: return emptyList()
        val apps = e.optJSONArray("apps") ?: JSONArray()
        val left = JSONArray()
        for (i in 0 until apps.length()) {
            val a = apps.getString(i)
            if (a != pkg && installed(a)) left.put(a)
        }
        if (left.length() == 0) {
            files.remove(sha)
            file(sha).delete()
            File(dir, "$sha.mark").delete()
        } else {
            e.put("apps", left)
        }
        writeManifest(m)
        return (0 until left.length()).map { left.getString(it) }
    }

    /** The installed packages that list [sha] — the holder included. */
    fun apps(sha: String): List<String> {
        val e = entry(manifest(), sha) ?: return emptyList()
        val apps = e.optJSONArray("apps") ?: return emptyList()
        return (0 until apps.length()).map { apps.getString(it) }.filter { installed(it) }
    }

    /** What a peer needs to trust a cached verification: size and mtime. */
    fun stat(sha: String): JSONObject? {
        val f = file(sha)
        if (!f.isFile || entry(manifest(), sha) == null) return null
        return JSONObject().put("size", f.length()).put("mtime", f.lastModified())
    }

    /** The held file for reading, or null — the provider gates itself. */
    fun held(sha: String): File? {
        val f = file(sha)
        return if (f.isFile && entry(manifest(), sha) != null) f else null
    }

    private fun installed(pkg: String): Boolean = runCatching {
        context.packageManager.getPackageInfo(pkg, 0)
        true
    }.getOrDefault(false)

    companion object {
        /** A Dutiva app's provider authority, given its package. */
        fun authority(pkg: String) = "$pkg.models"

        /** The signature-level permission every Dutiva app carries. */
        const val PERMISSION = "ca.dutiva.models.SHARED"
        private const val MANIFEST = "manifest.json"
        private const val KEY_SHARING = "sharing"

        /**
         * The packages that can hold or read shared models. A new
         * product adds its applicationId here and in each app's
         * `<queries>`; the signature permission is the real gate.
         */
        val DUTIVA_PACKAGES = listOf(
            "ca.dutiva.invest",
            "ca.dutiva.wellness",
            "ca.dutiva.careers",
            "ca.dutiva.hr",
            "ca.dutiva.press",
            "ca.dutiva.ops",
            "ca.dutiva.sentinel",
            "ca.dutiva.library",
        )
    }
}

/** One pinned public model file: the only kind the store ever holds. */
data class ModelPin(val name: String, val revision: String, val file: String, val size: Long, val sha256: String)
