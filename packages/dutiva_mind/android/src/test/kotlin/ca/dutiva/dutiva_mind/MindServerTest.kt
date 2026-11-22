package ca.dutiva.dutiva_mind

import org.json.JSONObject
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows

class MindServerTest {
    private fun read(raw: String) = MindServer.readRequest(raw.byteInputStream())

    @Test
    fun readsTheCoresRequest() {
        val body = """{"model":"gemma-4-e2b","messages":[]}"""
        val r = read(
            "POST /v1/chat/completions?x=1 HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer abc\r\n" +
                "Content-Length: ${body.length}\r\n\r\n$body",
        )!!
        assertEquals("POST", r.method)
        assertEquals("/v1/chat/completions", r.path)
        assertEquals("Bearer abc", r.headers["authorization"])
        assertEquals(body, r.body)
    }

    @Test
    fun refusesWhatIsntARequest() {
        assertNull(read(""))
        assertNull(read("GARBAGE\r\n"))
        assertNull(read("POST / HTTP/1.1\r\nContent-Length: 99999999\r\n\r\n"))
    }

    @Test
    fun aTurnIsTheSystemWordsTheHistoryAndTheNewMessage() {
        val t = MindServer.Turn.from(
            JSONObject(
                """{"model":"gemma-4-e2b","stream":true,"temperature":0.7,"messages":[
                  {"role":"system","content":"You are Mira."},
                  {"role":"user","content":"Hi"},
                  {"role":"assistant","content":"Hello."},
                  {"role":"user","content":"I slept badly"}]}""",
            ),
        )
        assertEquals("You are Mira.", t.system)
        assertEquals(listOf("user" to "Hi", "model" to "Hello."), t.history)
        assertEquals("I slept badly", t.message)
        assertTrue(t.stream)
        assertEquals(0.7, t.temperature)
    }

    @Test
    fun aTurnMustEndWithTheMembersMessage() {
        assertThrows<IllegalArgumentException> {
            MindServer.Turn.from(
                JSONObject("""{"messages":[{"role":"user","content":"Hi"},{"role":"assistant","content":"Hey"}]}"""),
            )
        }
    }

    @Test
    fun streamedPiecesAreWhatTheCoreReads() {
        val line = String(MindServer.sse("Noted."))
        assertTrue(line.startsWith("data: ") && line.endsWith("\n\n"))
        val v = JSONObject(line.removePrefix("data: ").trim())
        assertEquals("Noted.", v.getJSONArray("choices").getJSONObject(0).getJSONObject("delta").getString("content"))
    }

    @Test
    fun theTokenIsLongAndFresh() {
        val a = MindServer.newToken()
        assertEquals(48, a.length)
        assertTrue(a != MindServer.newToken())
    }
}
