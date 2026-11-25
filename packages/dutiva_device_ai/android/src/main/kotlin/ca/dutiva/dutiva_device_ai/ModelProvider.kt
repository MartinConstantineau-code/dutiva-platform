package ca.dutiva.dutiva_device_ai

import android.content.ContentProvider
import android.content.ContentValues
import android.content.pm.PackageManager
import android.database.Cursor
import android.net.Uri
import android.os.Binder
import android.os.Bundle
import android.os.ParcelFileDescriptor
import org.json.JSONObject
import java.io.FileNotFoundException

/**
 * Serves this app's held model files to the other Dutiva apps
 * (ADR-0030): read-only, behind the `signature`-level
 * [ModelStore.PERMISSION] every Dutiva app declares, so only a Dutiva
 * app signed with the platform key ever reaches it. The person's
 * sharing switch gates everything: off, the provider refuses.
 *
 * `openFile` on `content://<pkg>.models/file/<sha256>` hands a peer a
 * read-only descriptor; `call` carries the bookkeeping:
 * - `stat` (arg = sha) → {size, mtime}: what a peer needs to trust its
 *   cached verification while those stand.
 * - `use` (arg = sha) → the calling app starts listing the file.
 * - `unuse` (arg = sha) → it stops; the file goes when no installed app
 *   still lists it. Returns {apps: [...]} of the installed keepers.
 * - `apps` (arg = sha) → {apps: [...]}: the installed packages that
 *   list it, for "also used by" lines.
 *
 * Nothing mutable ever crosses: `query`, `insert`, `update` and
 * `delete` refuse. Only pinned public model files are served — never a
 * conversation, key, token, preference or account.
 */
class ModelProvider : ContentProvider() {
    private var store: ModelStore? = null

    override fun onCreate(): Boolean {
        store = context?.let { ModelStore(it) }
        return true
    }

    /**
     * The signature permission is the gate; the known-package list is
     * the belt. `call` is not permission-checked by the framework, so
     * the check runs here; `openFile` gets it too even though the
     * manifest's readPermission already covers it.
     */
    private fun caller(): String {
        val ctx = context ?: throw IllegalStateException("unattached")
        if (ctx.checkCallingPermission(ModelStore.PERMISSION) != PackageManager.PERMISSION_GRANTED) {
            throw SecurityException("not a Dutiva app")
        }
        val pkgs = ctx.packageManager.getPackagesForUid(Binder.getCallingUid()).orEmpty()
        return pkgs.firstOrNull { it in ModelStore.DUTIVA_PACKAGES }
            ?: throw SecurityException("not a Dutiva app")
    }

    private fun shared(): ModelStore =
        (store ?: throw IllegalStateException("unattached")).also {
            if (!it.sharing) throw FileNotFoundException("sharing is off")
        }

    override fun call(method: String, arg: String?, extras: Bundle?): Bundle {
        val who = caller()
        val s = shared()
        return when (method) {
            "stat" -> {
                val st = arg?.let { s.stat(it) } ?: throw FileNotFoundException()
                Bundle().apply {
                    putLong("size", st.optLong("size"))
                    putLong("mtime", st.optLong("mtime"))
                }
            }
            "use" -> {
                arg?.let { s.use(it, who) } ?: throw FileNotFoundException()
                Bundle()
            }
            "unuse" -> {
                val left = arg?.let { s.unuse(it, who) } ?: throw FileNotFoundException()
                Bundle().apply { putStringArrayList("apps", ArrayList(left)) }
            }
            "apps" -> {
                val apps = arg?.let { s.apps(it) } ?: emptyList()
                Bundle().apply { putStringArrayList("apps", ArrayList(apps)) }
            }
            else -> throw IllegalArgumentException("unknown method: $method")
        }
    }

    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        caller()
        if (mode != "r") throw FileNotFoundException("read-only")
        val sha = uri.pathSegments.lastOrNull()?.lowercase()
        if (sha == null || !sha.matches(Regex("[0-9a-f]{64}"))) throw FileNotFoundException()
        val f = shared().held(sha) ?: throw FileNotFoundException()
        return ParcelFileDescriptor.open(f, ParcelFileDescriptor.MODE_READ_ONLY)
    }

    override fun getType(uri: Uri): String? {
        val sha = uri.pathSegments.lastOrNull()
        val s = store?.takeIf { it.sharing } ?: return null
        return if (sha != null && s.held(sha) != null) "application/octet-stream" else null
    }

    // Read-only: nothing is ever written, moved or removed through here.
    override fun query(
        uri: Uri,
        projection: Array<out String>?,
        selection: String?,
        selectionArgs: Array<out String>?,
        sortOrder: String?,
    ): Cursor? = null

    override fun insert(uri: Uri, values: ContentValues?): Uri? = null

    override fun update(
        uri: Uri,
        values: ContentValues?,
        selection: String?,
        selectionArgs: Array<out String>?,
    ): Int = 0

    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?): Int = 0
}
