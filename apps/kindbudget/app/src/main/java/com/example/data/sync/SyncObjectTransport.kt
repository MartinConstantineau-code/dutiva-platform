package com.example.data.sync

import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal data class SyncObjectRef(
    val path: String,
    val sizeBytes: Long,
    val token: String,
)

internal data class SyncObjectPage(
    val objects: List<SyncObjectRef>,
    val nextCursor: String?,
)

internal enum class ConditionalWriteScope {
    NONE,
    PROCESS_LOCAL,
    PROVIDER_ENFORCED,
}

internal sealed interface SyncWriteResult {
    data class Written(val token: String) : SyncWriteResult
    data object Conflict : SyncWriteResult
}

/** Provider-independent object-transport contract. Providers must not be treated as databases. */
internal interface SyncObjectTransport {
    val conditionalWriteScope: ConditionalWriteScope

    suspend fun list(prefix: String, cursor: String? = null, limit: Int = 500): SyncObjectPage
    suspend fun read(path: String): ByteArray?
    suspend fun writeIfAbsent(path: String, bytes: ByteArray): Boolean
    suspend fun write(path: String, bytes: ByteArray): String
    suspend fun writeIfMatch(path: String, expectedToken: String, bytes: ByteArray): SyncWriteResult
    suspend fun delete(path: String): Boolean
}

/** Reference local-filesystem transport used by tests and suitable for a user-selected folder. */
internal class LocalFilesystemSyncTransport(private val root: File) : SyncObjectTransport {
    override val conditionalWriteScope = ConditionalWriteScope.PROCESS_LOCAL
    private val mutationLock = Any()

    override suspend fun list(prefix: String, cursor: String?, limit: Int): SyncObjectPage = withContext(Dispatchers.IO) {
        require(limit in 1..1000) { "Invalid object list page size" }
        val normalizedPrefix = prefix.removeSuffix("/")
        val base = if (normalizedPrefix.isEmpty()) canonicalRoot() else fileFor(normalizedPrefix)
        val all = if (!base.exists()) {
            emptyList()
        } else if (base.isFile) {
            listOf(base)
        } else {
            base.walkTopDown().filter { it.isFile }.toList()
        }
        val refs = all.map { refFor(it) }.sortedBy { it.path }
        val start = cursor?.let { marker -> refs.indexOfFirst { it.path > marker }.takeIf { it >= 0 } ?: refs.size } ?: 0
        val page = refs.drop(start).take(limit)
        val next = if (start + page.size < refs.size && page.isNotEmpty()) page.last().path else null
        SyncObjectPage(page, next)
    }

    override suspend fun read(path: String): ByteArray? = withContext(Dispatchers.IO) {
        val file = fileFor(path)
        if (!file.isFile) null else file.readBytes()
    }

    override suspend fun writeIfAbsent(path: String, bytes: ByteArray): Boolean = withContext(Dispatchers.IO) {
        synchronized(mutationLock) {
            val target = fileFor(path)
            if (target.exists()) return@synchronized false
            target.parentFile?.mkdirs()
            val temp = tempFileFor(target)
            try {
                writeBytesDurable(temp, bytes)
                try {
                    Files.createLink(target.toPath(), temp.toPath())
                    true
                } catch (exists: java.nio.file.FileAlreadyExistsException) {
                    false
                } catch (unsupported: UnsupportedOperationException) {
                    moveNewFileIntoPlace(temp, target)
                } catch (denied: java.nio.file.AccessDeniedException) {
                    // Android application storage can reject hard links even though rename(2) is
                    // available. The mutation lock supplies the declared process-local exclusion;
                    // the atomic rename still prevents a torn object from becoming visible.
                    moveNewFileIntoPlace(temp, target)
                } catch (failure: Exception) {
                    if (target.exists()) false else throw IllegalStateException("Filesystem transport does not support atomic write-if-absent.", failure)
                }
            } finally {
                temp.delete()
            }
        }
    }

    override suspend fun write(path: String, bytes: ByteArray): String = withContext(Dispatchers.IO) {
        synchronized(mutationLock) {
            val target = fileFor(path)
            target.parentFile?.mkdirs()
            val temp = tempFileFor(target)
            try {
                writeBytesDurable(temp, bytes)
                moveIntoPlace(temp, target)
            } finally {
                temp.delete()
            }
            tokenFor(target)
        }
    }

    override suspend fun writeIfMatch(path: String, expectedToken: String, bytes: ByteArray): SyncWriteResult = withContext(Dispatchers.IO) {
        synchronized(mutationLock) {
            val target = fileFor(path)
            val current = if (target.isFile) tokenFor(target) else "absent"
            if (current != expectedToken) return@synchronized SyncWriteResult.Conflict
            val written = writeUnlocked(target, bytes)
            SyncWriteResult.Written(written)
        }
    }

    override suspend fun delete(path: String): Boolean = withContext(Dispatchers.IO) {
        synchronized(mutationLock) {
            fileFor(path).delete()
        }
    }

    private fun writeUnlocked(target: File, bytes: ByteArray): String {
        target.parentFile?.mkdirs()
        val temp = tempFileFor(target)
        try {
            writeBytesDurable(temp, bytes)
            moveIntoPlace(temp, target)
        } finally {
            temp.delete()
        }
        return tokenFor(target)
    }

    private fun moveNewFileIntoPlace(temp: File, target: File): Boolean {
        if (target.exists()) return false
        return try {
            Files.move(temp.toPath(), target.toPath(), StandardCopyOption.ATOMIC_MOVE)
            true
        } catch (_: java.nio.file.FileAlreadyExistsException) {
            false
        }
    }

    private fun moveIntoPlace(temp: File, target: File) {
        try {
            Files.move(temp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
        } catch (_: java.nio.file.AtomicMoveNotSupportedException) {
            Files.move(temp.toPath(), target.toPath(), StandardCopyOption.REPLACE_EXISTING)
        }
    }

    private fun writeBytesDurable(file: File, bytes: ByteArray) {
        file.outputStream().use { output ->
            output.write(bytes)
            output.fd.sync()
        }
    }

    private fun refFor(file: File): SyncObjectRef {
        val path = file.relativeTo(canonicalRoot()).invariantSeparatorsPath
        return SyncObjectRef(path, file.length(), tokenFor(file))
    }

    private fun tokenFor(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        file.inputStream().use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val read = input.read(buffer)
                if (read < 0) break
                digest.update(buffer, 0, read)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }

    private fun tempFileFor(target: File): File =
        File(target.parentFile, ".${target.name}.tmp-${System.nanoTime()}")

    private fun canonicalRoot(): File {
        root.mkdirs()
        return root.canonicalFile
    }

    private fun fileFor(path: String): File {
        requireValidRelativePath(path)
        val rootFile = canonicalRoot()
        val file = File(rootFile, path).canonicalFile
        require(file.path.startsWith(rootFile.path + File.separator) || file == rootFile) { "Sync object path escapes the vault root" }
        return file
    }

    private fun requireValidRelativePath(path: String) {
        require(path.isNotBlank() && path.length <= 512) { "Invalid sync object path" }
        require(!path.startsWith("/") && !path.contains("\\") && !path.split('/').any { it.isEmpty() || it == "." || it == ".." }) {
            "Invalid sync object path"
        }
    }
}
