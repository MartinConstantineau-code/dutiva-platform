package ca.dutiva.dutiva_mind

import com.google.ai.edge.litertlm.Backend
import com.google.ai.edge.litertlm.Contents
import com.google.ai.edge.litertlm.ConversationConfig
import com.google.ai.edge.litertlm.Engine
import com.google.ai.edge.litertlm.EngineConfig
import com.google.ai.edge.litertlm.Message
import com.google.ai.edge.litertlm.MessageCallback
import com.google.ai.edge.litertlm.SamplerConfig
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.SecureRandom
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * The phone's model, answering the core's local-model calls (ADR-0012's
 * contract, ADR-0015) on 127.0.0.1 only:
 *
 *   GET  /v1/models            → the one model
 *   POST /v1/chat/completions  → {model, messages, stream, temperature}
 *                                streamed as `data:` lines, or whole
 *
 * Every request needs the bearer token (other apps on the phone can reach
 * localhost; they can't guess the token). One reply at a time. The engine
 * loads on the first request (up to about 10 s) and is released after
 * [IDLE_MS] without one, or when the OS asks for memory: the model is the
 * phone's biggest guest. Nothing is logged or kept: words pass through.
 */
class MindServer(private val model: File, private val cacheDir: File, val token: String) {
    private var socket: ServerSocket? = null
    private val pool = Executors.newCachedThreadPool()
    private val lock = Object()
    private var engine: Engine? = null
    private var lastUse = 0L
    private val idle = Executors.newSingleThreadScheduledExecutor()

    val port: Int get() = socket?.localPort ?: -1

    /** Listens on [PORT] (or the next free port); returns the port. */
    fun start(): Int {
        socket?.let { return it.localPort }
        val loopback = InetAddress.getByName("127.0.0.1")
        var s: ServerSocket? = null
        for (p in PORT until PORT + 10) {
            s = try {
                ServerSocket(p, 8, loopback)
            } catch (e: Exception) {
                null
            }
            if (s != null) break
        }
        val server = s ?: ServerSocket(0, 8, loopback)
        socket = server
        pool.execute {
            while (!server.isClosed) {
                val client = try {
                    server.accept()
                } catch (e: Exception) {
                    break
                }
                pool.execute { serve(client) }
            }
        }
        idle.scheduleWithFixedDelay({ releaseIfIdle() }, 1, 1, TimeUnit.MINUTES)
        return server.localPort
    }

    fun stop() {
        socket?.close()
        socket = null
        release()
    }

    /** Frees the engine now unless a reply is running. */
    fun release() {
        synchronized(lock) {
            engine?.close()
            engine = null
        }
    }

    private fun releaseIfIdle() {
        if (System.currentTimeMillis() - lastUse > IDLE_MS) release()
    }

    private fun serve(client: Socket) {
        client.use { c ->
            c.soTimeout = 15_000
            val input = BufferedInputStream(c.getInputStream())
            val out = c.getOutputStream()
            val request = readRequest(input) ?: return
            if (request.headers["authorization"] != "Bearer $token") {
                return respond(out, 401, JSONObject().put("error", "unauthorized"))
            }
            when {
                request.method == "GET" && request.path == "/v1/models" ->
                    respond(
                        out,
                        200,
                        JSONObject()
                            .put("object", "list")
                            .put("data", JSONArray().put(JSONObject().put("id", PhoneModel.MODEL).put("object", "model"))),
                    )
                request.method == "POST" && request.path == "/v1/chat/completions" -> {
                    c.soTimeout = 0
                    chat(JSONObject(request.body), out)
                }
                else -> respond(out, 404, JSONObject().put("error", "not_found"))
            }
        }
    }

    private fun chat(body: JSONObject, out: OutputStream) {
        val turn = try {
            Turn.from(body)
        } catch (e: Exception) {
            return respond(out, 400, JSONObject().put("error", "bad_request"))
        }
        if (turn.model != PhoneModel.MODEL) return respond(out, 404, JSONObject().put("error", "model_not_found"))
        synchronized(lock) {
            lastUse = System.currentTimeMillis()
            val e = try {
                engine ?: load().also { engine = it }
            } catch (x: Throwable) {
                return respond(out, 503, JSONObject().put("error", "model_unavailable"))
            }
            val config =
                ConversationConfig(
                    systemInstruction = Contents.of(turn.system),
                    initialMessages = turn.history.map { (role, text) ->
                        if (role == "user") Message.user(text) else Message.model(text)
                    },
                    samplerConfig = SamplerConfig(topK = 64, topP = 0.95, temperature = turn.temperature),
                )
            e.createConversation(config).use { conversation ->
                if (!turn.stream) {
                    val reply = conversation.sendMessage(turn.message).toString()
                    respond(
                        out,
                        200,
                        JSONObject().put(
                            "choices",
                            JSONArray().put(
                                JSONObject().put("message", JSONObject().put("role", "assistant").put("content", reply)),
                            ),
                        ),
                    )
                } else {
                    out.write(
                        "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n"
                            .toByteArray(),
                    )
                    out.flush()
                    val done = CountDownLatch(1)
                    conversation.sendMessageAsync(
                        Contents.of(turn.message),
                        object : MessageCallback {
                            override fun onMessage(message: Message) {
                                val piece = message.toString()
                                if (piece.isEmpty()) return
                                try {
                                    out.write(sse(piece))
                                    out.flush()
                                } catch (x: Exception) {
                                    // The core stopped reading (Stop): the
                                    // reply runs out unheard.
                                }
                            }

                            override fun onDone() = done.countDown()

                            override fun onError(throwable: Throwable) = done.countDown()
                        },
                    )
                    done.await(5, TimeUnit.MINUTES)
                    try {
                        out.write("data: [DONE]\n\n".toByteArray())
                        out.flush()
                    } catch (x: Exception) {
                        // Gone already.
                    }
                }
            }
            lastUse = System.currentTimeMillis()
        }
    }

    /** The GPU where the phone offers one, else the CPU. */
    private fun load(): Engine {
        for (backend in listOf<() -> Backend>({ Backend.GPU() }, { Backend.CPU() })) {
            try {
                val e = Engine(EngineConfig(modelPath = model.path, backend = backend(), cacheDir = cacheDir.path))
                e.initialize()
                return e
            } catch (x: Throwable) {
                // Next backend.
            }
        }
        throw IllegalStateException("no backend")
    }

    /** One chat request: the system words, the history, the new message. */
    data class Turn(
        val model: String,
        val system: String,
        val history: List<Pair<String, String>>,
        val message: String,
        val stream: Boolean,
        val temperature: Double,
    ) {
        companion object {
            fun from(body: JSONObject): Turn {
                val messages = body.getJSONArray("messages")
                val system = StringBuilder()
                val rest = mutableListOf<Pair<String, String>>()
                for (i in 0 until messages.length()) {
                    val m = messages.getJSONObject(i)
                    val role = m.getString("role")
                    val text = m.optString("content")
                    if (role == "system") {
                        if (system.isNotEmpty()) system.append("\n\n")
                        system.append(text)
                    } else {
                        rest += (if (role == "user") "user" else "model") to text
                    }
                }
                require(rest.isNotEmpty() && rest.last().first == "user")
                return Turn(
                    model = body.optString("model", PhoneModel.MODEL),
                    system = system.toString(),
                    history = rest.dropLast(1),
                    message = rest.last().second,
                    stream = body.optBoolean("stream", false),
                    temperature = body.optDouble("temperature", 0.7),
                )
            }
        }
    }

    class Request(val method: String, val path: String, val headers: Map<String, String>, val body: String)

    companion object {
        /** Where it listens first: an unassigned port, loopback only. */
        const val PORT = 47_321
        const val IDLE_MS = 5 * 60 * 1000L

        fun newToken(): String {
            val bytes = ByteArray(24)
            SecureRandom().nextBytes(bytes)
            return bytes.joinToString("") { "%02x".format(it) }
        }

        fun sse(piece: String): ByteArray {
            val chunk =
                JSONObject().put(
                    "choices",
                    JSONArray().put(JSONObject().put("delta", JSONObject().put("content", piece))),
                )
            return "data: $chunk\n\n".toByteArray()
        }

        /** A request line, headers (names lower-cased), and a Content-Length body. */
        fun readRequest(input: InputStream): Request? {
            fun line(): String? {
                val sb = StringBuilder()
                while (true) {
                    val b = input.read()
                    if (b < 0) return if (sb.isEmpty()) null else sb.toString()
                    if (b == '\n'.code) return sb.toString().trimEnd('\r')
                    sb.append(b.toChar())
                    if (sb.length > 8192) return null
                }
            }
            val first = line()?.split(' ') ?: return null
            if (first.size < 2) return null
            val headers = mutableMapOf<String, String>()
            while (true) {
                val h = line() ?: return null
                if (h.isEmpty()) break
                val i = h.indexOf(':')
                if (i > 0) headers[h.substring(0, i).trim().lowercase()] = h.substring(i + 1).trim()
            }
            val length = headers["content-length"]?.toIntOrNull() ?: 0
            if (length > MAX_BODY) return null
            val body = ByteArray(length)
            var read = 0
            while (read < length) {
                val n = input.read(body, read, length - read)
                if (n < 0) return null
                read += n
            }
            return Request(first[0], first[1].substringBefore('?'), headers, String(body, Charsets.UTF_8))
        }

        private const val MAX_BODY = 4 * 1024 * 1024

        fun respond(out: OutputStream, status: Int, body: JSONObject) {
            val bytes = body.toString().toByteArray()
            val reason = when (status) {
                200 -> "OK"
                400 -> "Bad Request"
                401 -> "Unauthorized"
                404 -> "Not Found"
                else -> "Service Unavailable"
            }
            out.write(
                "HTTP/1.1 $status $reason\r\nContent-Type: application/json\r\nContent-Length: ${bytes.size}\r\nConnection: close\r\n\r\n"
                    .toByteArray(),
            )
            out.write(bytes)
            out.flush()
        }
    }
}
