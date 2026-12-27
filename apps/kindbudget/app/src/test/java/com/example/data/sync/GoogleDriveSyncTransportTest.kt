package com.example.data.sync

import android.content.Context
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import com.example.data.local.LocalDocumentWrite
import com.example.data.local.LocalFinanceCollections
import com.example.data.local.LocalFinanceDatabase
import com.example.data.local.LocalFinanceStore
import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import java.io.ByteArrayOutputStream
import java.net.InetSocketAddress
import java.net.URLDecoder
import java.security.MessageDigest
import java.util.UUID
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.test.runTest
import org.json.JSONArray
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner

@RunWith(RobolectricTestRunner::class)
class GoogleDriveSyncTransportTest {
  private lateinit var context: Context
  private lateinit var server: FakeDriveServer
  private lateinit var transport: GoogleDriveSyncTransport
  private val databases = mutableListOf<LocalFinanceDatabase>()

  @Before
  fun setUp() {
    context = ApplicationProvider.getApplicationContext()
    server = FakeDriveServer()
    transport = GoogleDriveSyncTransport(
      accessTokenProvider = server.tokenProvider,
      apiBaseUrl = server.baseUrl,
    )
  }

  @After
  fun tearDown() {
    databases.forEach { it.close() }
    server.close()
  }

  @Test
  fun `objects round trip through resumable uploads and logical path listing`() = runTest {
    val first = "dosync/1\n".toByteArray()
    assertTrue(transport.writeIfAbsent("protocol.txt", first))
    assertFalse(transport.writeIfAbsent("protocol.txt", first))
    assertTrue(transport.read("protocol.txt")!!.contentEquals(first))

    val headPath = "epochs/1/heads/device-one.head"
    val head = "encrypted-head-v1".toByteArray()
    val firstToken = transport.write(headPath, head)
    assertTrue(transport.read(headPath)!!.contentEquals(head))
    val updated = "encrypted-head-v2".toByteArray()
    val secondToken = transport.write(headPath, updated)
    assertTrue(secondToken != firstToken)
    assertTrue(transport.read(headPath)!!.contentEquals(updated))

    val page = transport.list("epochs/1/heads")
    assertEquals(listOf(headPath), page.objects.map { it.path })
    assertNull(page.nextCursor)
    assertTrue(transport.delete(headPath))
    assertNull(transport.read(headPath))
  }

  @Test
  fun `large object upload uses resumable chunks without a torn visible object`() = runTest {
    val bytes = ByteArray(1024 * 1024 + 257) { index -> (index % 251).toByte() }
    transport.write("epochs/1/batches/large.op", bytes)

    assertTrue(transport.read("epochs/1/batches/large.op")!!.contentEquals(bytes))
    assertTrue(server.contentRanges.any { it == "bytes 0-1048575/1048833" })
    assertTrue(server.contentRanges.any { it == "bytes 1048576-1048832/1048833" })
  }

  @Test
  fun `server side partial upload is queried and resumed`() = runTest {
    server.failFirstLargeChunkWith500 = true
    val bytes = ByteArray(1024 * 1024 + 100) { index -> (index % 17).toByte() }

    transport.write("epochs/1/batches/partial.op", bytes)

    assertTrue(transport.read("epochs/1/batches/partial.op")!!.contentEquals(bytes))
    assertTrue(server.contentRanges.any { it == "bytes */" + bytes.size })
  }

  @Test
  fun `interrupted upload connection is queried and resumed`() = runTest {
    server.closeFirstLargeChunkWithoutResponse = true
    val bytes = ByteArray(1024 * 1024 + 100) { index -> (index % 19).toByte() }

    transport.write("epochs/1/batches/interrupted.op", bytes)

    assertTrue(transport.read("epochs/1/batches/interrupted.op")!!.contentEquals(bytes))
    assertTrue(server.contentRanges.any { it == "bytes */" + bytes.size })
  }

  @Test
  fun `expired access token is invalidated once and retried`() = runTest {
    server.rejectExpiredToken = true

    assertTrue(transport.writeIfAbsent("protocol.txt", "dosync/1\n".toByteArray()))

    assertEquals(1, server.tokenProvider.invalidations)
    assertTrue(server.sawExpiredToken)
    assertTrue(server.sawFreshToken)
  }

  @Test
  fun `persistent authorization failure surfaces as authentication failure`() = runTest {
    server.alwaysRejectAuthorization = true

    try {
      transport.list("")
      fail("Expected authentication failure")
    } catch (_: SyncAuthenticationException) {
    }
  }

  @Test
  fun `provider quota failure is distinguished from ordinary sync failure`() = runTest {
    server.forceQuotaError = true

    try {
      transport.list("")
      fail("Expected quota failure")
    } catch (_: SyncQuotaException) {
    }
  }

  @Test
  fun `conflicting duplicate object contents fail closed`() = runTest {
    assertTrue(transport.writeIfAbsent("keys/vault.key", "first".toByteArray()))
    server.duplicateObject("keys/vault.key", "different".toByteArray())

    try {
      transport.read("keys/vault.key")
      fail("Expected duplicate conflict failure")
    } catch (_: SyncTransportException) {
    }
  }

  @Test
  fun `list paging uses provider cursors`() = runTest {
    transport.write("a.op", "a".toByteArray())
    transport.write("b.op", "b".toByteArray())
    transport.write("c.op", "c".toByteArray())

    val first = transport.list("", limit = 2)
    assertEquals(2, first.objects.size)
    assertNotNull(first.nextCursor)
    val second = transport.list("", cursor = first.nextCursor, limit = 2)
    assertEquals(1, second.objects.size)
    assertNull(second.nextCursor)
    assertEquals(setOf("a.op", "b.op", "c.op"), (first.objects + second.objects).map { it.path }.toSet())
  }

  @Test
  fun `dosync engine synchronizes through drive adapter without exposing plaintext`() = runTest {
    val owner = "local_0123456789abcdef0123456789abcdef"
    val vault = DosyncVaultBootstrap.createOrUnlockVaultIdentity(transport, "drive pairing passphrase".toCharArray())
    val storeA = store()
    val storeB = store()
    val engineA = testDosyncEngine(storeA, transport, vault.vaultKey, "device-a-drive", vault.ownerId)
    val engineB = testDosyncEngine(storeB, transport, vault.vaultKey, "device-b-drive", vault.ownerId)
    val payload = JSONObject()
      .put("payloadVersion", 2)
      .put("id", "budget1")
      .put("userId", owner)
      .put("name", "Groceries")
      .toString()
    storeA.upsert(
      owner,
      listOf(LocalDocumentWrite(LocalFinanceCollections.BUDGETS, "budget1", JSONObject(payload))),
      nowMillis = 1000L,
    )

    val published = engineA.publish(owner)
    val pulled = engineB.pull(owner)

    assertNotNull(published)
    assertEquals(1, pulled.applied)
    val document = storeB.observeDocuments(owner, LocalFinanceCollections.BUDGETS).first().single()
    assertEquals("Groceries", JSONObject(document.payloadJson).getString("name"))
    assertFalse(server.anySyncObjectContains("Groceries"))
  }

  @Test
  fun `transport explicitly does not claim provider compare and swap`() {
    assertEquals(ConditionalWriteScope.NONE, transport.conditionalWriteScope)
  }

  private fun store(): LocalFinanceStore {
    val database = Room.inMemoryDatabaseBuilder(context, LocalFinanceDatabase::class.java)
      .allowMainThreadQueries()
      .build()
    databases.add(database)
    return LocalFinanceStore(database)
  }

  private class TestTokenProvider : SyncAccessTokenProvider {
    var invalidations = 0
    private var calls = 0
    override suspend fun accessToken(): String {
      calls++
      return if (calls == 1) "expired-token" else "fresh-token"
    }

    override suspend fun invalidateToken() {
      invalidations++
    }
  }

  private class FakeDriveServer {
    private val http = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
    val baseUrl: String = "http://127.0.0.1:${http.address.port}"
    val tokenProvider = TestTokenProvider()
    val contentRanges = mutableListOf<String>()
    var failFirstLargeChunkWith500 = false
    var closeFirstLargeChunkWithoutResponse = false
    var rejectExpiredToken = false
    var alwaysRejectAuthorization = false
    var forceQuotaError = false
    var sawExpiredToken = false
    var sawFreshToken = false

    private val files = mutableMapOf<String, StoredFile>()
    private val sessions = mutableMapOf<String, UploadSession>()
    private var nextId = 1

    init {
      http.createContext("/") { exchange ->
        try {
          handle(exchange)
        } catch (failure: Exception) {
          respondJson(exchange, 500, errorJson("backendError"))
        } finally {
          exchange.close()
        }
      }
      http.start()
    }

    fun close() = http.stop(0)

    fun anySyncObjectContains(text: String): Boolean = files.values.any { file ->
      file.mimeType == "application/octet-stream" && file.bytes.toString(Charsets.UTF_8).contains(text)
    }

    fun duplicateObject(path: String, bytes: ByteArray) {
      val parent = rootFolderId()!!
      val encoded = GoogleDriveSyncTransport.encodePath(path)
      val id = newId()
      files[id] = StoredFile(id, encoded, parent, "application/octet-stream", bytes, 1)
    }

    private fun handle(exchange: HttpExchange) {
      val path = exchange.requestURI.rawPath
      val method = exchange.requestMethod
      val authorization = exchange.requestHeaders.getFirst("Authorization")
      if (alwaysRejectAuthorization || (rejectExpiredToken && authorization == "Bearer expired-token")) {
        if (authorization == "Bearer expired-token") sawExpiredToken = true
        respondJson(exchange, 401, errorJson("authError"))
        return
      }
      if (authorization == "Bearer fresh-token") sawFreshToken = true
      if (forceQuotaError) {
        respondJson(exchange, 403, errorJson("quotaExceeded"))
        return
      }

      when {
        method == "GET" && path == "/drive/v3/files" -> handleList(exchange)
        method == "POST" && path == "/drive/v3/files" -> handleCreateFolder(exchange)
        method == "POST" && path == "/upload/drive/v3/files" -> handleInitiateCreate(exchange)
        method == "PATCH" && path.startsWith("/upload/drive/v3/files/") -> handleInitiateUpdate(exchange, path.removePrefix("/upload/drive/v3/files/"))
        method == "PUT" && path.startsWith("/upload/session/") -> handleUploadChunk(exchange, path.removePrefix("/upload/session/"))
        method == "GET" && path.startsWith("/drive/v3/files/") -> handleDownload(exchange, path.removePrefix("/drive/v3/files/"))
        method == "DELETE" && path.startsWith("/drive/v3/files/") -> handleDelete(exchange, path.removePrefix("/drive/v3/files/"))
        else -> respondJson(exchange, 404, errorJson("notFound"))
      }
    }

    private fun handleList(exchange: HttpExchange) {
      val parameters = queryParameters(exchange)
      val query = parameters["q"] ?: ""
      val parent = Regex("'([^']+)' in parents").find(query)?.groupValues?.get(1)
      val exactName = Regex("name='([^']+)'").find(query)?.groupValues?.get(1)
      val wantsFolders = query.contains("mimeType='application/vnd.google-apps.folder'")
      val wantsFiles = query.contains("mimeType != 'application/vnd.google-apps.folder'")
      val matches = files.values
        .filter { file -> parent == null || file.parentId == parent }
        .filter { file -> exactName == null || file.name == exactName }
        .filter { file -> if (wantsFolders) file.mimeType == "application/vnd.google-apps.folder" else true }
        .filter { file -> if (wantsFiles) file.mimeType != "application/vnd.google-apps.folder" else true }
        .sortedBy { it.id }
      val pageSize = parameters["pageSize"]?.toIntOrNull() ?: 1000
      val offset = parameters["pageToken"]?.toIntOrNull() ?: 0
      val page = matches.drop(offset).take(pageSize)
      val next = if (offset + page.size < matches.size) (offset + page.size).toString() else null
      val json = JSONObject()
      if (next != null) json.put("nextPageToken", next)
      json.put("files", JSONArray().apply {
        page.forEach { file -> put(file.metadataJson()) }
      })
      respondJson(exchange, 200, json)
    }

    private fun handleCreateFolder(exchange: HttpExchange) {
      val metadata = JSONObject(exchange.requestBody.readBytes().toString(Charsets.UTF_8))
      val id = newId()
      val file = StoredFile(id, metadata.getString("name"), null, metadata.getString("mimeType"), ByteArray(0), 1)
      files[id] = file
      respondJson(exchange, 200, file.metadataJson())
    }

    private fun handleInitiateCreate(exchange: HttpExchange) {
      val metadata = JSONObject(exchange.requestBody.readBytes().toString(Charsets.UTF_8))
      val id = UUID.randomUUID().toString()
      sessions[id] = UploadSession(metadata = metadata)
      respondEmpty(exchange, 200, mapOf("Location" to "$baseUrl/upload/session/$id"))
    }

    private fun handleInitiateUpdate(exchange: HttpExchange, fileId: String) {
      exchange.requestBody.readBytes()
      val id = UUID.randomUUID().toString()
      sessions[id] = UploadSession(targetFileId = fileId)
      respondEmpty(exchange, 200, mapOf("Location" to "$baseUrl/upload/session/$id"))
    }

    private fun handleUploadChunk(exchange: HttpExchange, sessionId: String) {
      val session = sessions[sessionId] ?: run {
        respondJson(exchange, 404, errorJson("notFound"))
        return
      }
      val range = exchange.requestHeaders.getFirst("Content-Range") ?: ""
      contentRanges.add(range)
      val body = exchange.requestBody.readBytes()
      if (range.startsWith("bytes */")) {
        val completedFileId = session.completedFileId
        if (completedFileId != null) {
          respondJson(exchange, 200, files.getValue(completedFileId).metadataJson())
        } else {
          respondResumeIncomplete(exchange, session)
        }
        return
      }
      val match = Regex("bytes (\\d+)-(\\d+)/(\\d+)").find(range) ?: run {
        respondJson(exchange, 400, errorJson("badRequest"))
        return
      }
      val start = match.groupValues[1].toInt()
      val end = match.groupValues[2].toInt()
      val total = match.groupValues[3].toInt()
      session.totalBytes = total
      if (start != session.received.size()) {
        respondResumeIncomplete(exchange, session)
        return
      }
      session.received.write(body)
      if (failFirstLargeChunkWith500 && total > 1024 * 1024 && start == 0) {
        failFirstLargeChunkWith500 = false
        respondJson(exchange, 500, errorJson("backendError"))
        return
      }
      if (closeFirstLargeChunkWithoutResponse && total > 1024 * 1024 && start == 0) {
        closeFirstLargeChunkWithoutResponse = false
        return
      }
      if (end + 1 >= total) {
        val file = completeUpload(session)
        session.completedFileId = file.id
        respondJson(exchange, if (session.targetFileId == null) 201 else 200, file.metadataJson())
      } else {
        respondResumeIncomplete(exchange, session)
      }
    }

    private fun respondResumeIncomplete(exchange: HttpExchange, session: UploadSession) {
      val headers = if (session.received.size() == 0) {
        emptyMap()
      } else {
        mapOf("Range" to "bytes=0-${session.received.size() - 1}")
      }
      respondEmpty(exchange, 308, headers)
    }

    private fun completeUpload(session: UploadSession): StoredFile {
      val bytes = session.received.toByteArray()
      val target = session.targetFileId?.let(files::get)
      return if (target != null) {
        val updated = target.copy(bytes = bytes, headRevision = target.headRevision + 1)
        files[target.id] = updated
        updated
      } else {
        val metadata = session.metadata!!
        val parent = metadata.getJSONArray("parents").getString(0)
        val id = newId()
        val file = StoredFile(id, metadata.getString("name"), parent, "application/octet-stream", bytes, 1)
        files[id] = file
        file
      }
    }

    private fun handleDownload(exchange: HttpExchange, fileId: String) {
      val file = files[fileId] ?: run {
        respondJson(exchange, 404, errorJson("notFound"))
        return
      }
      exchange.responseHeaders.add("Content-Type", "application/octet-stream")
      exchange.sendResponseHeaders(200, file.bytes.size.toLong())
      exchange.responseBody.write(file.bytes)
    }

    private fun handleDelete(exchange: HttpExchange, fileId: String) {
      files.remove(fileId)
      respondEmpty(exchange, 204, emptyMap())
    }

    private fun rootFolderId(): String? = files.values.firstOrNull {
      it.mimeType == "application/vnd.google-apps.folder" && it.name == GoogleDriveSyncTransport.DEFAULT_ROOT_FOLDER_NAME
    }?.id

    private fun queryParameters(exchange: HttpExchange): Map<String, String> =
      (exchange.requestURI.rawQuery ?: "").split('&')
        .filter { it.isNotBlank() }
        .associate { part ->
          val pieces = part.split('=', limit = 2)
          val decode = { value: String -> URLDecoder.decode(value, Charsets.UTF_8.name()) }
          decode(pieces[0]) to decode(pieces.getOrElse(1) { "" })
        }

    private fun errorJson(reason: String): JSONObject = JSONObject()
      .put("error", JSONObject().put("errors", JSONArray().put(JSONObject().put("reason", reason))))

    private fun respondJson(exchange: HttpExchange, status: Int, json: JSONObject) {
      val bytes = json.toString().toByteArray(Charsets.UTF_8)
      exchange.responseHeaders.add("Content-Type", "application/json; charset=UTF-8")
      exchange.sendResponseHeaders(status, bytes.size.toLong())
      exchange.responseBody.write(bytes)
    }

    private fun respondEmpty(exchange: HttpExchange, status: Int, headers: Map<String, String>) {
      headers.forEach { (name, value) -> exchange.responseHeaders.add(name, value) }
      exchange.sendResponseHeaders(status, -1)
    }

    private fun newId(): String = "file-${nextId++}"

    private data class StoredFile(
      val id: String,
      val name: String,
      val parentId: String?,
      val mimeType: String,
      val bytes: ByteArray,
      val headRevision: Long,
    ) {
      fun metadataJson(): JSONObject {
        val json = JSONObject()
          .put("id", id)
          .put("name", name)
          .put("mimeType", mimeType)
          .put("size", bytes.size.toString())
          .put("headRevisionId", headRevision.toString())
        if (mimeType != "application/vnd.google-apps.folder") {
          json.put("md5Checksum", md5(bytes))
        }
        return json
      }
    }

    private data class UploadSession(
      val metadata: JSONObject? = null,
      val targetFileId: String? = null,
      val received: ByteArrayOutputStream = ByteArrayOutputStream(),
      var totalBytes: Int = 0,
      var completedFileId: String? = null,
    )

    private companion object {
      fun md5(bytes: ByteArray): String =
        MessageDigest.getInstance("MD5").digest(bytes).joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }
  }
}
