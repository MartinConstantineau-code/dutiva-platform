package com.example.data.sync

import java.io.IOException
import java.net.URLEncoder
import java.security.MessageDigest
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject

internal interface SyncAccessTokenProvider {
    suspend fun accessToken(): String
    suspend fun invalidateToken() {}
}

internal open class SyncTransportException(
    message: String,
    cause: Throwable? = null,
    val statusCode: Int? = null,
) : IllegalStateException(message, cause)

internal class SyncAuthenticationException(message: String) : SyncTransportException(message)

internal class SyncQuotaException(message: String) : SyncTransportException(message)

/**
 * Google Drive object transport. Drive is object storage only: it is not a database, and this
 * transport deliberately reports no compare-and-swap guarantee. Logical object paths are encoded
 * into flat file names below one user-visible vault folder. Uploads use Drive's resumable session
 * protocol so a torn or interrupted upload never becomes a visible object.
 */
internal class GoogleDriveSyncTransport(
    private val accessTokenProvider: SyncAccessTokenProvider,
    private val rootFolderName: String = DEFAULT_ROOT_FOLDER_NAME,
    private val apiBaseUrl: String = "https://www.googleapis.com",
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(60, TimeUnit.SECONDS)
        .writeTimeout(60, TimeUnit.SECONDS)
        .retryOnConnectionFailure(false)
        .build(),
) : SyncObjectTransport {
    override val conditionalWriteScope = ConditionalWriteScope.NONE

    private val baseUrl = apiBaseUrl.removeSuffix("/")
    private val rootMutex = Mutex()
    @Volatile private var rootFolderId: String? = null

    override suspend fun list(prefix: String, cursor: String?, limit: Int): SyncObjectPage = withContext(Dispatchers.IO) {
        require(limit in 1..1000) { "Invalid object list page size" }
        requireValidPathPrefix(prefix)
        val rootId = rootFolderId()
        val query = linkedMapOf(
            "q" to "'${escapeQueryValue(rootId)}' in parents and trashed=false",
            "fields" to FILE_LIST_FIELDS,
            "pageSize" to limit.toString(),
            "spaces" to "drive",
            "corpora" to "user",
            "supportsAllDrives" to "true",
        )
        cursor?.let { query["pageToken"] = it }
        val json = executeJson("GET", "/drive/v3/files", query)
        val files = json.optJSONArray("files") ?: JSONArray()
        val normalizedPrefix = prefix.removeSuffix("/")
        val objects = buildList {
            for (index in 0 until files.length()) {
                val file = parseDriveFile(files.getJSONObject(index)) ?: continue
                if (file.mimeType == FOLDER_MIME_TYPE) continue
                val logicalPath = decodePath(file.name) ?: continue
                if (pathMatchesPrefix(logicalPath, normalizedPrefix)) {
                    add(SyncObjectRef(logicalPath, file.sizeBytes, file.token))
                }
            }
        }.sortedBy { it.path }.take(limit)
        SyncObjectPage(
            objects = objects,
            nextCursor = json.optString("nextPageToken").takeIf { it.isNotEmpty() },
        )
    }

    override suspend fun read(path: String): ByteArray? = withContext(Dispatchers.IO) {
        requireValidObjectPath(path)
        val file = resolveUniqueFile(path) ?: return@withContext null
        download(file.id)
    }

    override suspend fun writeIfAbsent(path: String, bytes: ByteArray): Boolean = withContext(Dispatchers.IO) {
        requireValidObjectPath(path)
        if (resolveUniqueFile(path) != null) return@withContext false
        val rootId = rootFolderId()
        val uploaded = uploadCreate(rootId, encodePath(path), bytes)
        verifyUploadedChecksum(bytes, uploaded)
        ensureNoDistinctDuplicate(path)
        true
    }

    override suspend fun write(path: String, bytes: ByteArray): String = withContext(Dispatchers.IO) {
        requireValidObjectPath(path)
        val existing = resolveUniqueFile(path)
        val uploaded = if (existing == null) {
            uploadCreate(rootFolderId(), encodePath(path), bytes)
        } else {
            uploadUpdate(existing.id, bytes)
        }
        verifyUploadedChecksum(bytes, uploaded)
        ensureNoDistinctDuplicate(path)
        uploaded.token
    }

    override suspend fun writeIfMatch(path: String, expectedToken: String, bytes: ByteArray): SyncWriteResult = withContext(Dispatchers.IO) {
        requireValidObjectPath(path)
        val existing = resolveUniqueFile(path)
        val currentToken = existing?.token ?: "absent"
        if (currentToken != expectedToken) return@withContext SyncWriteResult.Conflict
        val uploaded = if (existing == null) {
            uploadCreate(rootFolderId(), encodePath(path), bytes)
        } else {
            uploadUpdate(existing.id, bytes)
        }
        verifyUploadedChecksum(bytes, uploaded)
        ensureNoDistinctDuplicate(path)
        SyncWriteResult.Written(uploaded.token)
    }

    override suspend fun delete(path: String): Boolean = withContext(Dispatchers.IO) {
        requireValidObjectPath(path)
        val files = listExactPath(path)
        if (files.isEmpty()) return@withContext false
        files.forEach { file -> deleteFile(file.id) }
        true
    }

    private suspend fun rootFolderId(): String {
        rootFolderId?.let { return it }
        return rootMutex.withLock {
            rootFolderId?.let { return@withLock it }
            val query = "name='${escapeQueryValue(rootFolderName)}' and mimeType='$FOLDER_MIME_TYPE' and trashed=false"
            val existing = listFiles(query, FOLDER_FIELDS)
            if (existing.size > 1) throw SyncTransportException("Duplicate Google Drive sync vault folders")
            val resolved = existing.firstOrNull() ?: createFolder(rootFolderName)
            rootFolderId = resolved.id
            resolved.id
        }
    }

    private suspend fun createFolder(name: String): DriveFile {
        val metadata = JSONObject()
            .put("name", name)
            .put("mimeType", FOLDER_MIME_TYPE)
        val json = executeJson("POST", "/drive/v3/files", mapOf("fields" to FILE_METADATA_FIELDS), metadata)
        return parseDriveFile(json) ?: throw SyncTransportException("Google Drive returned invalid folder metadata")
    }

    private suspend fun resolveUniqueFile(path: String): DriveFile? {
        val files = listExactPath(path)
        if (files.isEmpty()) return null
        if (files.size == 1) return files.single()
        val contents = files.map { file -> file to download(file.id) }
        val first = contents.first().second
        if (contents.all { (_, bytes) -> bytes.contentEquals(first) }) return contents.first().first
        throw SyncTransportException("Conflicting duplicate Google Drive sync object")
    }

    private suspend fun ensureNoDistinctDuplicate(path: String) {
        val files = listExactPath(path)
        if (files.size <= 1) return
        val contents = files.map { file -> file.id to download(file.id) }
        val first = contents.first().second
        if (!contents.all { (_, bytes) -> bytes.contentEquals(first) }) {
            throw SyncTransportException("Conflicting duplicate Google Drive sync object")
        }
    }

    private suspend fun listExactPath(path: String): List<DriveFile> {
        val rootId = rootFolderId()
        val encoded = encodePath(path)
        val query = "'${escapeQueryValue(rootId)}' in parents and name='${escapeQueryValue(encoded)}' and trashed=false"
        val fileQuery = "$query and mimeType != '${escapeQueryValue(FOLDER_MIME_TYPE)}'"
        return listFiles(fileQuery, FILE_LIST_FIELDS)
    }

    private suspend fun listFiles(query: String, fields: String): List<DriveFile> {
        val output = mutableListOf<DriveFile>()
        var pageToken: String? = null
        while (true) {
            val parameters = linkedMapOf(
                "q" to query,
                "fields" to fields,
                "pageSize" to "1000",
                "spaces" to "drive",
                "corpora" to "user",
                "supportsAllDrives" to "true",
            )
            pageToken?.let { parameters["pageToken"] = it }
            val json = executeJson("GET", "/drive/v3/files", parameters)
            val files = json.optJSONArray("files") ?: JSONArray()
            for (index in 0 until files.length()) {
                parseDriveFile(files.getJSONObject(index))?.let(output::add)
            }
            pageToken = json.optString("nextPageToken").takeIf { it.isNotEmpty() } ?: break
        }
        return output
    }

    private suspend fun download(fileId: String): ByteArray {
        val response = executeRaw(
            method = "GET",
            path = "/drive/v3/files/${urlEncode(fileId)}",
            query = mapOf("alt" to "media", "supportsAllDrives" to "true"),
        )
        if (response.code == 404) throw SyncTransportException("Google Drive sync object disappeared")
        requireSuccess(response)
        return response.body
    }

    private suspend fun deleteFile(fileId: String) {
        val response = executeRaw(
            method = "DELETE",
            path = "/drive/v3/files/${urlEncode(fileId)}",
            query = mapOf("supportsAllDrives" to "true"),
        )
        if (response.code !in setOf(200, 204, 404)) requireSuccess(response)
    }

    private suspend fun uploadCreate(parentId: String, encodedName: String, bytes: ByteArray): DriveFile {
        val metadata = JSONObject()
            .put("name", encodedName)
            .put("parents", JSONArray().put(parentId))
            .put("mimeType", OBJECT_MIME_TYPE)
        return uploadResumable("POST", "/upload/drive/v3/files", metadata, bytes)
    }

    private suspend fun uploadUpdate(fileId: String, bytes: ByteArray): DriveFile =
        uploadResumable("PATCH", "/upload/drive/v3/files/${urlEncode(fileId)}", JSONObject(), bytes)

    private suspend fun uploadResumable(method: String, path: String, metadata: JSONObject, bytes: ByteArray): DriveFile {
        var restarts = 0
        while (true) {
            try {
                val sessionUri = initiateResumableSession(method, path, metadata, bytes.size)
                return ensureBinaryMetadata(uploadBytes(sessionUri, bytes))
            } catch (failure: IOException) {
                if (++restarts >= 3) throw SyncTransportException("Google Drive upload was interrupted", failure)
            } catch (failure: UploadSessionExpiredException) {
                if (++restarts >= 3) throw SyncTransportException("Google Drive upload session expired", failure)
            } catch (failure: SyncTransportException) {
                if (failure is SyncAuthenticationException || failure is SyncQuotaException || (failure.statusCode ?: 0) !in 500..599) throw failure
                if (++restarts >= 3) throw failure
            }
        }
    }

    private suspend fun ensureBinaryMetadata(file: DriveFile): DriveFile {
        if (file.md5Checksum != null) return file
        val response = executeJson(
            "GET",
            "/drive/v3/files/${urlEncode(file.id)}",
            mapOf("fields" to FILE_METADATA_FIELDS, "supportsAllDrives" to "true"),
        )
        return parseDriveFile(response) ?: throw SyncTransportException("Google Drive returned invalid object metadata")
    }

    private suspend fun initiateResumableSession(method: String, path: String, metadata: JSONObject, size: Int): String {
        val response = executeRaw(
            method = method,
            path = path,
            query = mapOf("uploadType" to "resumable", "supportsAllDrives" to "true", "fields" to FILE_METADATA_FIELDS),
            body = metadata.toString().toByteArray(Charsets.UTF_8),
            contentType = JSON_MEDIA_TYPE,
            extraHeaders = mapOf(
                "X-Upload-Content-Type" to OBJECT_MIME_TYPE,
                "X-Upload-Content-Length" to size.toString(),
            ),
        )
        requireSuccess(response)
        return response.header("Location") ?: throw SyncTransportException("Google Drive did not return an upload session")
    }

    private suspend fun uploadBytes(sessionUri: String, bytes: ByteArray): DriveFile {
        if (bytes.isEmpty()) {
            val response = putChunk(sessionUri, ByteArray(0), "bytes */0")
            if (response.code == 200 || response.code == 201) return parseDriveFile(JSONObject(String(response.body, Charsets.UTF_8)))
                ?: throw SyncTransportException("Google Drive returned invalid object metadata")
            if (response.code == 404) throw UploadSessionExpiredException()
            requireSuccess(response)
            throw SyncTransportException("Google Drive rejected an empty object upload")
        }

        var offset = 0
        var iterations = 0
        while (offset < bytes.size) {
            require(++iterations <= MAX_UPLOAD_ITERATIONS) { "Google Drive upload did not make progress" }
            val endExclusive = minOf(bytes.size, offset + RESUMABLE_CHUNK_BYTES)
            val range = "bytes $offset-${endExclusive - 1}/${bytes.size}"
            val chunk = bytes.copyOfRange(offset, endExclusive)
            val response = try {
                putChunk(sessionUri, chunk, range)
            } catch (failure: IOException) {
                when (val progress = queryUploadProgress(sessionUri, bytes.size)) {
                    is UploadProgress.Complete -> return progress.file
                    is UploadProgress.Incomplete -> {
                        offset = progress.nextOffset
                        continue
                    }
                }
            }
            when (response.code) {
                200, 201 -> return parseDriveFile(JSONObject(String(response.body, Charsets.UTF_8)))
                    ?: throw SyncTransportException("Google Drive returned invalid object metadata")
                308 -> {
                    offset = parseRangeEnd(response.header("Range"))?.plus(1)?.toInt() ?: run {
                        when (val progress = queryUploadProgress(sessionUri, bytes.size)) {
                            is UploadProgress.Complete -> return progress.file
                            is UploadProgress.Incomplete -> progress.nextOffset
                        }
                    }
                }
                404 -> throw UploadSessionExpiredException()
                in 500..599 -> {
                    when (val progress = queryUploadProgress(sessionUri, bytes.size)) {
                        is UploadProgress.Complete -> return progress.file
                        is UploadProgress.Incomplete -> offset = progress.nextOffset
                    }
                }
                else -> requireSuccess(response)
            }
        }
        throw SyncTransportException("Google Drive upload ended without object metadata")
    }

    private suspend fun putChunk(sessionUri: String, bytes: ByteArray, range: String): RawResponse =
        executeRaw(
            method = "PUT",
            absoluteUrl = sessionUri,
            body = bytes,
            contentType = OBJECT_MEDIA_TYPE,
            extraHeaders = mapOf("Content-Range" to range),
        )

    private suspend fun queryUploadProgress(sessionUri: String, size: Int): UploadProgress {
        val response = putChunk(sessionUri, ByteArray(0), "bytes */$size")
        return when (response.code) {
            200, 201 -> UploadProgress.Complete(
                parseDriveFile(JSONObject(String(response.body, Charsets.UTF_8)))
                    ?: throw SyncTransportException("Google Drive returned invalid object metadata")
            )
            308 -> UploadProgress.Incomplete(parseRangeEnd(response.header("Range"))?.plus(1)?.toInt() ?: 0)
            404 -> throw UploadSessionExpiredException()
            else -> {
                requireSuccess(response)
                UploadProgress.Incomplete(0)
            }
        }
    }

    private suspend fun executeJson(method: String, path: String, query: Map<String, String>, body: JSONObject? = null): JSONObject {
        val response = executeRaw(
            method = method,
            path = path,
            query = query,
            body = body?.toString()?.toByteArray(Charsets.UTF_8),
            contentType = JSON_MEDIA_TYPE.takeIf { body != null },
        )
        requireSuccess(response)
        if (response.body.isEmpty()) return JSONObject()
        return JSONObject(String(response.body, Charsets.UTF_8))
    }

    private suspend fun executeRaw(
        method: String,
        path: String? = null,
        absoluteUrl: String? = null,
        query: Map<String, String> = emptyMap(),
        body: ByteArray? = null,
        contentType: okhttp3.MediaType? = null,
        extraHeaders: Map<String, String> = emptyMap(),
    ): RawResponse {
        val url = absoluteUrl ?: buildString {
            append(baseUrl)
            append(requireNotNull(path))
            if (query.isNotEmpty()) {
                append('?')
                append(query.entries.joinToString("&") { (key, value) -> "${urlEncode(key)}=${urlEncode(value)}" })
            }
        }
        var retriedAfterAuthenticationFailure = false
        while (true) {
            val token = accessTokenProvider.accessToken()
            require(token.isNotBlank()) { "Google Drive access token is unavailable" }
            val requestBody = when {
                body == null && method in setOf("POST", "PUT", "PATCH") -> ByteArray(0).toRequestBody(contentType)
                body != null -> body.toRequestBody(contentType)
                else -> null
            }
            val request = Request.Builder()
                .url(url)
                .method(method, requestBody)
                .header("Authorization", "Bearer $token")
                .apply { extraHeaders.forEach { (name, value) -> header(name, value) } }
                .build()
            val raw = client.newCall(request).execute().use { response ->
                RawResponse(response.code, response.body.bytes()) { name -> response.header(name) }
            }
            if (raw.code == 401 && !retriedAfterAuthenticationFailure) {
                retriedAfterAuthenticationFailure = true
                accessTokenProvider.invalidateToken()
                continue
            }
            return raw
        }
    }

    private fun requireSuccess(response: RawResponse) {
        if (response.code in 200..299) return
        val reason = parseErrorReason(response.body)
        val detail = reason?.let { " ($it)" } ?: ""
        val message = "Google Drive request failed with HTTP ${response.code}$detail"
        when {
            response.code == 401 || (response.code == 403 && reason in AUTHENTICATION_REASONS) -> throw SyncAuthenticationException(message)
            response.code == 429 || (response.code == 403 && reason in QUOTA_REASONS) -> throw SyncQuotaException(message)
            else -> throw SyncTransportException(message, statusCode = response.code)
        }
    }

    private fun parseErrorReason(body: ByteArray): String? = runCatching {
        val errors = JSONObject(String(body, Charsets.UTF_8))
            .optJSONObject("error")
            ?.optJSONArray("errors")
        if (errors == null || errors.length() == 0) null else errors.optJSONObject(0)?.optString("reason")?.takeIf { it.isNotBlank() }
    }.getOrNull()

    private fun verifyUploadedChecksum(bytes: ByteArray, file: DriveFile) {
        val checksum = file.md5Checksum ?: throw SyncTransportException("Google Drive did not return an upload checksum")
        val actual = MessageDigest.getInstance("MD5").digest(bytes).joinToString("") { "%02x".format(it.toInt() and 0xff) }
        if (!checksum.equals(actual, ignoreCase = true)) throw SyncTransportException("Google Drive upload checksum mismatch")
    }

    private fun parseDriveFile(json: JSONObject): DriveFile? {
        val id = json.optString("id").takeIf { it.isNotBlank() } ?: return null
        val headRevision = json.optString("headRevisionId").takeIf { it.isNotBlank() }
        val checksum = json.optString("md5Checksum").takeIf { it.isNotBlank() }
        return DriveFile(
            id = id,
            name = json.optString("name"),
            sizeBytes = json.optString("size").toLongOrNull() ?: 0L,
            mimeType = json.optString("mimeType"),
            md5Checksum = checksum,
            token = checksum ?: headRevision?.let { "revision:$it" } ?: "id:$id",
        )
    }

    private fun parseRangeEnd(range: String?): Long? {
        if (range == null) return null
        val match = Regex("bytes=0-(\\d+)").find(range) ?: return null
        return match.groupValues[1].toLongOrNull()
    }

    private fun pathMatchesPrefix(path: String, prefix: String): Boolean =
        prefix.isEmpty() || path == prefix || path.startsWith("$prefix/")

    private fun requireValidObjectPath(path: String) {
        require(path.isNotBlank() && path.length <= 512) { "Invalid sync object path" }
        require(!path.startsWith("/") && !path.contains("\\") && path.split('/').none { it.isEmpty() || it == "." || it == ".." }) {
            "Invalid sync object path"
        }
    }

    private fun requireValidPathPrefix(prefix: String) {
        if (prefix.isEmpty()) return
        requireValidObjectPath(prefix)
    }

    private fun escapeQueryValue(value: String): String =
        value.replace("\\", "\\\\").replace("'", "\\'")

    private fun urlEncode(value: String): String = URLEncoder.encode(value, Charsets.UTF_8.name())

    private data class DriveFile(
        val id: String,
        val name: String,
        val sizeBytes: Long,
        val mimeType: String,
        val md5Checksum: String?,
        val token: String,
    )

    private class RawResponse(
        val code: Int,
        val body: ByteArray,
        private val headerLookup: (String) -> String?,
    ) {
        fun header(name: String): String? = headerLookup(name)
    }

    private sealed interface UploadProgress {
        data class Incomplete(val nextOffset: Int) : UploadProgress
        data class Complete(val file: DriveFile) : UploadProgress
    }

    private class UploadSessionExpiredException : Exception()

    companion object {
        const val DEFAULT_ROOT_FOLDER_NAME = "KindBudget Sync"
        const val DRIVE_FILE_SCOPE = "https://www.googleapis.com/auth/drive.file"
        private const val FOLDER_MIME_TYPE = "application/vnd.google-apps.folder"
        private const val OBJECT_MIME_TYPE = "application/octet-stream"
        private const val FILE_METADATA_FIELDS = "id,name,size,md5Checksum,headRevisionId,mimeType"
        private const val FILE_LIST_FIELDS = "nextPageToken,files(id,name,size,md5Checksum,headRevisionId,mimeType)"
        private const val FOLDER_FIELDS = "nextPageToken,files(id,name,mimeType)"
        private const val RESUMABLE_CHUNK_BYTES = 1024 * 1024
        private const val MAX_UPLOAD_ITERATIONS = 10_000
        private val JSON_MEDIA_TYPE = "application/json; charset=UTF-8".toMediaType()
        private val OBJECT_MEDIA_TYPE = OBJECT_MIME_TYPE.toMediaType()
        private val QUOTA_REASONS = setOf("rateLimitExceeded", "userRateLimitExceeded", "quotaExceeded", "dailyLimitExceeded")
        private val AUTHENTICATION_REASONS = setOf("insufficientPermissions", "userNotAuthorized")

        internal fun encodePath(path: String): String =
            path.split('/').joinToString("%2F") { segment -> encodeSegment(segment) }

        internal fun decodePath(encoded: String): String? {
            val parts = encoded.split("%2F").map { decodeSegment(it) ?: return null }
            val decoded = parts.joinToString("/")
            return if (encodePath(decoded) == encoded) decoded else null
        }

        private fun encodeSegment(segment: String): String {
            val output = StringBuilder()
            segment.toByteArray(Charsets.UTF_8).forEach { byte ->
                val value = byte.toInt() and 0xff
                val char = value.toChar()
                if (char in 'A'..'Z' || char in 'a'..'z' || char in '0'..'9' || char == '.' || char == '_' || char == '-') {
                    output.append(char)
                } else {
                    output.append('%').append("%02X".format(value))
                }
            }
            return output.toString()
        }

        private fun decodeSegment(encoded: String): String? {
            val bytes = mutableListOf<Byte>()
            var index = 0
            while (index < encoded.length) {
                val char = encoded[index]
                if (char == '%') {
                    if (index + 2 >= encoded.length) return null
                    val value = encoded.substring(index + 1, index + 3).toIntOrNull(16) ?: return null
                    bytes.add(value.toByte())
                    index += 3
                } else {
                    if (char.code > 0x7f) return null
                    bytes.add(char.code.toByte())
                    index++
                }
            }
            return String(bytes.toByteArray(), Charsets.UTF_8)
        }
    }
}
