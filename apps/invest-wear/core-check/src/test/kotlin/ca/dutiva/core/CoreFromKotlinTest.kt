package ca.dutiva.core

import java.io.File
import java.nio.file.Files
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The Rust core called from Kotlin through the UniFFI bindings: the same
 * calls a Wear OS or Android XR client makes. No server is involved.
 */
class CoreFromKotlinTest {
    @Test
    fun `the preview book runs every local rule`() {
        InvestCore.preview().use { core ->
            val before = core.cashTotals().single()
            assertEquals(Triple("CAD", "1250.00", 2u), Triple(before.currency, before.synced, before.accounts))

            val op = core.recordCash("preview-tfsa", CashMove.WITHDRAWAL, "100", "groceries")
            val after = core.cashTotals().single()
            assertEquals("1250.00", after.synced, "the synced figure waits for the server")
            assertEquals("1150.00", after.projected)
            assertEquals(1u, after.pendingCount)

            val top = core.entries("preview-tfsa").first()
            assertEquals(listOf(op, "withdrawal", "100.00", "pending"), listOf(top.id, top.kind, top.amount, top.state))
            assertEquals("groceries", top.note)
            assertTrue(top.cancellable)
            assertNull(top.balanceAfter)

            core.cancelPending(op)
            assertEquals("1250.00", core.cashTotals().single().projected)
            assertFailsWith<DutivaException.AlreadySent> { core.cancelPending(op) }
        }
    }

    @Test
    fun `the Wellness preview vault has memories and no ledger`() {
        WellnessCore.preview().use { core ->
            val all = core.memories()
            assertEquals(6, all.size)
            assertEquals(1, all.count { !it.confirmed })
            assertEquals(1, core.memoriesDueForReview().size)
            assertNull(core.journeySyncError("mood_chart"))
            assertFailsWith<DutivaException.SignedOut> { core.sync() }
        }
    }

    @Test
    fun `a check-in lands on the device with its rules`() {
        WellnessCore.preview().use { core ->
            val saved = core.saveCheckin("2026-11-11", 2u, null, "  A slow start.  ", 4u, false)
            assertEquals(2u.toUByte(), saved.mood)
            assertNull(saved.energy)
            assertEquals(4u.toUByte(), saved.sensoryLoad)
            assertFalse(saved.miraReads)
            assertEquals("A slow start.", saved.note)
            assertTrue(saved.pendingSync)
            assertNull(saved.refused)
            assertNull(saved.modeRefused)
            assertEquals(2u.toUByte(), core.checkin("2026-11-11")?.mood)
            assertEquals(1, core.recentCheckins().size)
            assertFailsWith<DutivaException.InvalidCheckin> {
                core.saveCheckin("2026-11-11", 6u, null, null, null, true)
            }
            assertFailsWith<DutivaException.InvalidCheckin> {
                core.saveCheckin("2026-11-11", null, null, " ", null, true)
            }
            assertFailsWith<DutivaException.InvalidCheckin> {
                core.saveCheckin("2026-11-11", null, null, null, 6u, true)
            }
            assertFailsWith<DutivaException.InvalidCheckin> { core.checkinUseServerContent("2026-11-11") }
            assertFailsWith<DutivaException.InvalidCheckin> { core.checkinKeepLocalContent("2026-11-11") }
            assertFailsWith<DutivaException.InvalidCheckin> { core.checkinUseServerMode("2026-11-11") }
            assertFailsWith<DutivaException.InvalidCheckin> { core.checkinKeepLocalMode("2026-11-11") }
        }
    }

    @Test
    fun `Mira keeps her conversation on this device and needs words`() {
        val listener = object : MiraListener {
            override fun onEvent(event: MiraEvent): Boolean = true
        }
        WellnessCore.preview().use { core ->
            assertTrue(core.miraThread().startsWith("local-"))
            assertFailsWith<DutivaException.InvalidMessage> {
                core.miraSend("t1", "   ", "en", listener)
            }
        }
    }

    @Test
    fun `a person's own model is private over http, or a cloud they chose over https`() {
        // ADR-0018: the core's rule, so every client refuses the same.
        assertTrue(ownModelSuggestions().contains("http://localhost:11434"))
        assertEquals("http://localhost:1234/v1", ownModelAddress("http://LocalHost:1234/v1/"))
        assertEquals("http://192.168.1.20:11434/v1", ownModelAddress("http://192.168.1.20:11434"))
        assertFailsWith<DutivaException> { ownModelAddress("http://api.openai.com") }
        assertTrue(ownModelIsCloud("https://openrouter.ai/api/v1"))
        assertFalse(ownModelIsCloud("http://localhost:11434"))
        InvestCore.preview().use { core -> assertEquals("device", core.assistantBrain()) }
    }

    @Test
    fun `the crisis rule answers on the device before the network`() {
        // The same cases the server's detector answers, English and French.
        val self = crisisSignal("I want to kill myself")
        assertTrue(self.selfHarm && !self.others)
        val french = crisisSignal("je ne vois plus d'issue")
        assertTrue(french.selfHarm && !french.others)
        assertTrue(crisisSignal("I'm going to hurt someone").others)
        assertFalse(crisisSignal("I hurt myself at the gym yesterday").selfHarm)
        assertFalse(crisisSignal("Call 988 if you need it — saving the number").selfHarm)
        // A crisis anywhere in the thread's last messages marks the turn.
        assertEquals(4u, crisisWindow())
        assertTrue(threadCrisis(listOf("Quiet day.", "ok", "I keep thinking about suicide", "noted")))
        assertFalse(threadCrisis(listOf("Quiet day.", "ok", "noted")))
        // A crisis turn is never a model's (ADR-0005, decision 3).
        assertEquals(ThinkSource.CRISIS, thinkSource(self, deviceOk = true, online = true))
        val calm = crisisSignal("Quiet day.")
        assertEquals(ThinkSource.DEVICE, thinkSource(calm, true, true))
        assertEquals(ThinkSource.SERVER, thinkSource(calm, false, true))
        assertEquals(ThinkSource.OFFLINE, thinkSource(calm, false, false))
    }

    @Test
    fun `an employer never withdraws an application (ADR-0026)`() {
        val choices = hrApplicationStatusChoices("submitted")
        assertEquals(7, choices.size)
        assertTrue("interview" in choices && "withdrawn" !in choices)
        assertTrue(hrApplicationStatusChoices("withdrawn").isEmpty())
    }

    @Test
    fun `a resume reads on the device and keeps what was typed (ADR-0026)`() {
        val read = careersReadResume("cv.txt", "Jane Tremblay\nSenior Product Manager\njane@example.com\n".toByteArray())
        assertEquals("Jane Tremblay", read.name)
        assertEquals("jane@example.com", read.email)
        val typed = CareersProfile(
            "", "Jane T.", "", null, "", "", "", "", null, null, null, null, null, "unknown", false, null,
        )
        val p = careersPrefillProfile(typed, read)
        assertEquals("Jane T.", p.name)
        assertEquals("Senior Product Manager", p.headline)
        assertFailsWith<DutivaException.InvalidCareers> { careersReadResume("photo.png", byteArrayOf(1)) }
    }

    @Test
    fun `the vault holds one unsent crisis turn per thread (ADR-0005, decision 3)`() {
        WellnessCore.preview().use { core ->
            val signal = crisisSignal("I want to kill myself")
            assertNull(core.miraUnsent("t1"))
            // Only a crisis turn is held.
            assertFailsWith<DutivaException.InvalidMessage> {
                core.miraHoldUnsent("t1", "A quiet morning.", "en", listOf(), crisisSignal("A quiet morning."))
            }
            core.miraHoldUnsent("t1", "  I want to kill myself  ", "en", listOf(byteArrayOf(1, 2, 3)), signal)
            val held = core.miraUnsent("t1")
            assertEquals("I want to kill myself", held?.text)
            assertEquals("en", held?.lang)
            assertTrue(held != null && held.selfHarm && !held.others && !held.stale)
            assertEquals(1, held?.photos?.size)
            // One per thread: a new hold replaces the old.
            core.miraHoldUnsent("t1", "I keep thinking about suicide", "en", listOf(), signal)
            assertEquals("I keep thinking about suicide", core.miraUnsent("t1")?.text)
            assertEquals(0, core.miraUnsent("t1")?.photos?.size)
            // Another thread is its own hold; clearing one keeps the other.
            core.miraHoldUnsent("t2", "je veux mourir", "fr", listOf(), crisisSignal("je veux mourir"))
            core.miraClearUnsent("t1")
            assertNull(core.miraUnsent("t1"))
            assertEquals("je veux mourir", core.miraUnsent("t2")?.text)
        }
    }

    @Test
    fun `live updates, edits and the Knowledge Centre are Wellness's, for a signed-in member`() {
        val listener = object : LiveListener {
            override fun onEvent(event: LiveEvent): Boolean = false
        }
        WellnessCore.preview().use { core ->
            assertFailsWith<DutivaException.SignedOut> { core.liveWatch("space", "s1", listener) }
            assertFailsWith<DutivaException.InvalidPost> { core.liveWatch("space", "s1;x", listener) }
            assertFailsWith<DutivaException.InvalidPost> { core.editPost("c1", "   ") }
            assertFailsWith<DutivaException.InvalidPost> { core.appeal("thing", "c1", null) }
            assertFailsWith<DutivaException.SignedOut> { core.knowledgeTopics() }
        }
    }

    @Test
    fun `gentle checks, the pulse and Mira's conversations come from the core`() {
        val g = guideGentleChecks("I should rest, and I take my meds", "move")
        assertEquals("I’d like to rest, and I take my meds", g.kinder)
        assertTrue(g.namesLabel)
        val link = guideSuggestLink("Some box breathing", listOf(), listOf(), listOf("box"), listOf("Box breathing"))
        assertEquals("exercise", link?.linkType)
        WellnessCore.preview().use { core ->
            assertFailsWith<DutivaException.SignedOut> { core.communityPulse() }
            assertTrue(core.miraThreads().isEmpty())
            assertFailsWith<DutivaException.InvalidMessage> { core.miraFeedback("m1", "love") }
            assertFalse(core.hideBots())
            val walk = core.addHabit("Walk")
            core.setHabitDone(walk, "2026-11-11", true)
            val habitRow = core.habits("2026-11-11").single()
            assertTrue(habitRow.done)
            assertTrue(habitRow.habitPendingSync)
            assertEquals(null, habitRow.habitSyncError)
            assertTrue(habitRow.tickPendingSync)
            assertEquals(null, habitRow.tickSyncError)
            assertFailsWith<DutivaException.InvalidCheckin> { core.habitUseServerRow(walk) }
            assertFailsWith<DutivaException.InvalidCheckin> { core.habitKeepLocalRow(walk) }
            assertFailsWith<DutivaException.InvalidCheckin> { core.habitTickUseServer(walk, "2026-11-11") }
            assertFailsWith<DutivaException.InvalidCheckin> { core.habitTickKeepLocal(walk, "2026-11-11") }
            assertEquals(1u, core.glance("2026-11-11").keeps)
            assertEquals(1u, core.providerNote("2026-11-11", 30u).habits.single().days)
            val page = core.addJournalEntry("  A page  ")
            core.shareJournalEntry(page, true)
            val entry = core.yourDays("2099-01-01", 7u, -300).first().entries.single()
            assertEquals("A page", entry.body)
            assertTrue(entry.sharedWithMira)
            assertFailsWith<DutivaException.InvalidCheckin> { core.addJournalEntry(" ") }
            core.addRecordItem("medication", "Sertraline", null, "2026-10-01")
            assertFalse(core.recordItems().single().miraShared)
            assertEquals("medication", core.providerNote("2026-11-11", 30u).record.single().kind)
            assertFailsWith<DutivaException.InvalidCheckin> { core.addRecordItem("diagnosis", "A", null, null) }
            assertEquals(null, core.sundayLetter("2026-11-08", "en", true))
            assertEquals(1u, core.sharedWithMiraCount())
            assertEquals(1u, core.stopSharingEverything())
            assertEquals(0u, core.sharedWithMiraCount())
            assertEquals("habit", guideSuggestLink("A short walk", listOf("h1"), listOf("short walk"), listOf(), listOf())?.linkType)
            assertFailsWith<DutivaException.SignedOut> { core.exportData() }
            assertEquals("Retire\nat 60", carriedText("  Retire\r\nat 60 "))
            val copy = core.keepCarried("Retire at 60", "goal", false)
            val kept = core.memories().single { it.id == copy }
            assertEquals("imported", kept.source)
            assertFalse(kept.assistantMayRead)
            assertEquals("Retire at 60", core.carryText(copy))
            assertEquals(null, voiceListenRoute(false, false, true, false))
            assertEquals("Rest now", voiceSpokenText("**Rest** now"))
            VoiceCall().use { call ->
                val mic = call.start().last()
                assertEquals("open_mic", mic.action)
                call.heard(mic.id, "Hello", true)
                val send = call.earEnded(mic.id).first()
                assertEquals("send" to "Hello", send.action to send.text)
                assertEquals("thinking", call.view().state)
                val speak = call.replyDelta(send.id, "Hi there. ", false).single()
                assertEquals("speak" to "Hi there.", speak.action to speak.text)
                assertFalse(speak.safety)
            }
            VoiceCall().use { call ->
                val greet = call.greet("Hello, I'm Mira.")
                assertEquals(listOf("keep_awake", "speak"), greet.map { it.action })
                assertEquals("greeting", call.view().state)
                val mic = call.speechEnded(greet.last().id, true).single()
                assertEquals("open_mic" to "listening", mic.action to call.view().state)
            }
            val sign = core.addGuideLine("s5", "sign", "Short with people", null)
            val note = core.addGuideLine("s1", null, "Mornings", null)
            assertFailsWith<DutivaException.InvalidGuide> { core.pairGuideLine(note, sign) }
            core.setGuideLineLink(note, "read", "sleep-hygiene")
            assertEquals("sleep-hygiene", core.guide().lines.first { it.id == note }.linkRef)
        }
    }

    @Test
    fun `Mira's lips follow the device voice, or the captions alone`() {
        assertEquals("Le neuf, huit, huit.", lipsyncSpokenForm("Le 9-8-8.", "fr"))
        val caption = "Hello there. How are you?"
        LipsyncLine.device(caption, "en", 1.0).use { line ->
            assertEquals(caption, line.spokenForm())
            val first = line.frame(10.0)
            assertTrue(!first.started && first.active && first.loading, "waits for the voice")
            assertEquals(0.0, first.open, "at rest until the voice starts")
            line.onVoiceStart(10.0)
            var wall = 10.0
            var opened = 0.0
            var started = 0
            while (wall < 12.0) {
                wall += 1.0 / 60
                val f = line.frame(wall)
                if (f.started) started++
                opened = maxOf(opened, f.open)
            }
            assertEquals(1, started, "starts once, with the voice")
            assertTrue(opened > 0.3, "the lips move: $opened")
            line.onWord(13u, wall)
            line.onVoiceEnd(wall, true)
            val end = line.frame(wall + 0.02)
            assertTrue(end.ended && end.ok && !end.active)
            assertEquals(25u, end.chars)
            assertEquals(1.0, line.learnedPace(), "a line under 2.5 s teaches no pace")
        }
        LipsyncLine.silent(caption, "en").use { line ->
            var wall = 0.0
            var sentences = 0u
            var ended = false
            while (wall < 4.0 && !ended) {
                val f = line.frame(wall)
                sentences += f.sentences
                ended = f.ended && f.ok
                wall += 0.02
            }
            assertTrue(ended, "a silent line ends by itself")
            assertEquals(1u, sentences)
        }
        LipsyncLine.silent("Cut short.", "en").use { line ->
            line.frame(0.0)
            line.stop()
            val f = line.frame(0.1)
            assertTrue(f.ended && !f.ok && !f.active)
        }
    }

    @Test
    fun `the core plans where Mira speaks, one voice per call`() {
        val june = voiceSpeakPlan(SpeakFacts("en", "june@1", "june@1", true, "", null))
        assertEquals("june@1", june.voice)
        assertEquals(listOf(SpeakSource.RECORDED, SpeakSource.SERVER, SpeakSource.CAPTIONS), june.sources)
        assertEquals(listOf(SpeakSource.RECORDED, SpeakSource.PLATFORM, SpeakSource.CAPTIONS), june.safety)
        val keys = listOf("Call 9-8-8.")
        assertEquals(SpeakSource.RECORDED, voiceLineSource(june, " Call 9-8-8.", keys, false))
        assertEquals(SpeakSource.SERVER, voiceLineSource(june, "Something new.", keys, false))
        assertEquals(SpeakSource.PLATFORM, voiceLineSource(june, "Not recorded.", keys, true), "never the server")
        // An unapproved id never makes a local voice.
        val local = voiceSpeakPlan(SpeakFacts("en", "", "", true, "june@1", null))
        assertEquals(listOf(SpeakSource.PLATFORM, SpeakSource.CAPTIONS), local.sources, "only the approved voice can be local")
        // The approved voice on a passing device, in English only.
        val fast = LocalFacts(2_000u, abi64 = true, powerSaver = false, thermal = 0u.toUByte(), warmupSpeed = 2.4, cpuDotprodFp16 = true)
        val pocket = voiceSpeakPlan(SpeakFacts("en-CA", "", "", true, "june-pocket@1", fast))
        assertEquals("june-pocket@1", pocket.voice)
        assertTrue(pocket.sources.contains(SpeakSource.LOCAL), "the device engine speaks first")
        val french = voiceSpeakPlan(SpeakFacts("fr-CA", "", "", true, "june-pocket@1", fast))
        assertFalse(french.sources.contains(SpeakSource.LOCAL), "june-pocket is English only")
        // Facts the app reports; the core decides — a slow device fails.
        val slow = LocalFacts(2_000u, abi64 = true, powerSaver = false, thermal = 0u.toUByte(), warmupSpeed = 0.4, cpuDotprodFp16 = true)
        val refused = voiceSpeakPlan(SpeakFacts("en", "", "", true, "june-pocket@1", slow))
        assertFalse(refused.sources.contains(SpeakSource.LOCAL), "the check is the core's, not the caller's")
        assertTrue(voicesMatch("june@1", "june@1"))
        assertFalse(voicesMatch("june@1", "june@2"))
        assertEquals("Call 9-8-8.", lipsyncLineKey("  Call  9-8-8. "))
        // A pack with no approved recipe reports no voice.
        assertEquals("", voicePackVoice("june@1", null))
        assertEquals(listOf("no recipe"), voiceRecipeProblems(null, "june@1"))
        // Exact server speech waits for the final filed replacement.
        VoiceCall().use { call ->
            call.setBufferReplies(true)
            val mic = call.start().last()
            call.heard(mic.id, "How was my week?", true)
            val send = call.earEnded(mic.id).first()
            assertEquals(emptyList(), call.replyDelta(send.id, "A streamed prefix. ", false))
            call.replyRestart(send.id)
            assertEquals(emptyList(), call.replyDelta(send.id, "Discarded. ", false))
            assertEquals(
                emptyList(),
                call.replyReplace(send.id, "It was **steady**. You kept one habit", false),
            )
            val speak = call.replyDone(send.id, true).single()
            assertEquals("It was steady. You kept one habit", speak.text)
        }
        // The server's mark makes every later sentence of a reply a safety one.
        VoiceCall().use { call ->
            val mic = call.start().last()
            call.heard(mic.id, "Help", true)
            val send = call.earEnded(mic.id).first()
            val marked = call.replyDelta(send.id, "Call 9-8-8. Or", true).single()
            assertTrue(marked.safety)
            val after = call.replyDelta(send.id, " 911. ", false).single()
            assertEquals("Or 911." to true, after.text to after.safety)
        }
    }

    /** A WAV of 16-bit mono PCM. */
    private fun wav(samples: Int, rate: Int, channels: Int = 1): ByteArray {
        val data = samples * 2 * channels
        val b = java.nio.ByteBuffer.allocate(44 + data).order(java.nio.ByteOrder.LITTLE_ENDIAN)
        b.put("RIFF".toByteArray()).putInt(36 + data).put("WAVEfmt ".toByteArray())
        b.putInt(16).putShort(1).putShort(channels.toShort()).putInt(rate)
        b.putInt(rate * 2 * channels).putShort((2 * channels).toShort()).putShort(16)
        b.put("data".toByteArray()).putInt(data)
        for (i in 0 until samples * channels) b.putShort(((i % 40 - 20) * 400).toShort())
        return b.array()
    }

    /** A file of the core's, found from wherever Gradle runs the tests. */
    private fun coreFixture(name: String): File {
        var dir: File? = File(System.getProperty("user.dir")).absoluteFile
        while (dir != null) {
            val f = File(dir, "core/dutiva-core/src/fixtures/$name")
            if (f.exists()) return f
            dir = dir.parentFile
        }
        error("no $name above ${System.getProperty("user.dir")}")
    }

    @Test
    fun `exact speech arrives as parts and moves Mira's lips on the heard clock`() {
        // The server's answer, as the fixture holds it, fed in odd-sized chunks.
        val parts = mutableListOf<SpeechPart>()
        SpeechStream("june@1").use { s ->
            coreFixture("speech_stream.ndjson").readBytes().asList().chunked(1000).forEach {
                s.pushBytes(it.toByteArray())
                while (true) parts.add(s.nextPart() ?: break)
            }
            s.finish()
            assertTrue(s.isOver())
        }
        assertEquals(listOf(0u, 1u), parts.map { it.index })
        assertEquals(16000u, parts[0].sampleRate)
        assertEquals(14400 * 2, parts[0].pcm.size)
        assertTrue(parts.all { it.voice == "june@1" })
        // A recorded line: its WAV and track, made on the device.
        SpeechStream("june@1").use { s ->
            s.pushWav(0u, "june@1", """{"v":1,"text":"Hi.","dur":100,"words":[[0,3,0,90]]}""", wav(1600, 16000))
            s.finish()
            assertEquals(3200, s.nextPart()!!.pcm.size)
            assertTrue(s.isOver())
        }
        SpeechStream("june@1").use { s ->
            s.pushWav(0u, "june@1", """{"dur":100}""", wav(1600, 16000, channels = 2))
            val e = assertFailsWith<DutivaException.InvalidSpeech> { s.nextPart() }
            assertEquals("encoding", e.code)
        }
        SpeechStream("june@1").use { s ->
            s.pushLine("""{"v":1,"error":"voice_timeout"}""")
            val e = assertFailsWith<DutivaException.Server> { s.nextPart() }
            assertEquals("voice_timeout", e.code)
        }
        // The first part on an exact line, heard from 0.5 s.
        val part = parts[0]
        LipsyncLine.exact("Hello there.", "en").use { line ->
            assertTrue(line.frameHeard(0.0).loading)
            line.addPart(part.track, 0.5 + part.skew, part.index)
            line.setComplete()
            var heard = 0.0
            var opened = 0.0
            var started = 0
            var ended = false
            while (heard < 3.0 && !ended) {
                val f = line.frameHeard(heard)
                if (f.started) started++
                assertTrue(f.exact || f.ended)
                opened = maxOf(opened, f.open)
                ended = f.ended && f.ok
                heard += 1.0 / 60
            }
            assertTrue(ended && started == 1, "the line ends, ok, once heard through")
            assertTrue(opened > 0.2, "the lips move: $opened")
            assertEquals(1.0, line.learnedPace(), "an exact line learns no pace")
            assertFailsWith<DutivaException.InvalidMessage> { line.addPart("not a track", 0.0, 0u) }
        }
        // Both parts on one line of two sentences: each on its own sentence.
        LipsyncLine.exact("Hello there. Take your time.", "en").use { line ->
            var start = 0.0
            for (p in parts) {
                line.addPart(p.track, start + p.skew, p.index)
                start += (p.pcm.size / 2).toDouble() / p.sampleRate.toDouble()
            }
            line.setComplete()
            val reveals = mutableListOf<UInt>()
            var heard = 0.0
            var ended = false
            while (heard < start + 1 && !ended) {
                val f = line.frameHeard(heard)
                if (f.chars > 0u && reveals.lastOrNull() != f.chars) reveals.add(f.chars)
                ended = f.ended
                heard += 1.0 / 120
            }
            assertEquals(listOf(5u, 12u, 17u, 22u, 28u), reveals)
        }
    }

    @Test
    fun `the field guide keeps its rules`() {
        WellnessCore.preview().use { core ->
            val id = core.addGuideLine("s4", null, " One errand. ", null)
            val guide = core.guide()
            assertEquals(1, guide.lines.size)
            assertEquals(id, guide.lines[0].id)
            assertEquals("One errand.", guide.lines[0].body)
            assertEquals("steady", guide.lines[0].mode)
            assertFailsWith<DutivaException.InvalidGuide> { core.setGuideSectionShared("s6", true) }
            assertEquals("low", core.setDayMode("2026-11-11", "low").dayMode)
        }
    }

    @Test
    fun `practices and the community need a signed-in member`() {
        WellnessCore.preview().use { core ->
            assertFailsWith<DutivaException.SignedOut> { core.exercises() }
            assertFailsWith<DutivaException.SignedOut> { core.spaces() }
            assertFailsWith<DutivaException.InvalidPost> { core.post("s1", null, "   ", null, "square") }
        }
    }

    @Test
    fun `refusals arrive as typed Kotlin exceptions`() {
        InvestCore.preview().use { core ->
            assertFailsWith<DutivaException.Overdraft> {
                core.recordCash("preview-rrsp", CashMove.WITHDRAWAL, "250.01", null)
            }
            assertFailsWith<DutivaException.InvalidAmount> {
                core.recordCash("preview-rrsp", CashMove.DEPOSIT, "1.001", null)
            }
            assertFailsWith<DutivaException.AccountNotFound> {
                core.recordCash("nope", CashMove.DEPOSIT, "1", null)
            }
            assertNull(core.signedInEmail())
            assertFailsWith<DutivaException.SignedOut> { core.sync() }
            assertFailsWith<DutivaException.Offline> { core.requestCode("m@example.ca") }
        }
    }

    @Test
    fun `French amounts parse, money stays exact decimal text`() {
        InvestCore.preview().use { core ->
            core.recordCash("preview-rrsp", CashMove.DEPOSIT, "1 234,56", null)
            core.recordCash("preview-rrsp", CashMove.DEPOSIT, "0.1", null)
            core.recordCash("preview-rrsp", CashMove.DEPOSIT, "0.2", null)
            // 250 + 1234.56 + 0.1 + 0.2, with no floating-point drift.
            val rrsp = core.accounts().single { it.name == "RRSP" }
            assertEquals("1484.86", rrsp.projectedBalance)
            assertEquals(3u, rrsp.pendingCount)
        }
    }

    @Test
    fun `the book on disk is encrypted and needs its key`() {
        val dir = Files.createTempDirectory("dutiva-kotlin").toFile()
        try {
            val path = File(dir, "invest.db").path
            val key = ByteArray(32) { it.toByte() }
            InvestCore.open(path, key, "https://example.invalid", "anon").use { core ->
                assertEquals(emptyList(), core.accounts())
                assertNull(core.lastSyncAt())
            }
            val header = File(path).inputStream().use { it.readNBytes(16) }
            assertFalse(header.contentEquals("SQLite format 3\u0000".toByteArray()), "no plaintext header")

            val wrong = key.copyOf().also { it[0] = 99 }
            assertFailsWith<DutivaException.StoreLocked> {
                InvestCore.open(path, wrong, "https://example.invalid", "anon")
            }
            assertFailsWith<DutivaException.StoreLocked> {
                InvestCore.open(path, ByteArray(16), "https://example.invalid", "anon")
            }
            // The right key still opens it.
            InvestCore.open(path, key, "https://example.invalid", "anon").close()
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun `one core serves many threads`() {
        InvestCore.preview().use { core ->
            val pool = Executors.newFixedThreadPool(8)
            val ids =
                (1..64).map { i ->
                    pool.submit<String> {
                        core.cashTotals()
                        core.recordCash("preview-tfsa", CashMove.DEPOSIT, "1", "t$i")
                    }
                }.map { it.get(30, TimeUnit.SECONDS) }
            pool.shutdown()
            assertEquals(64, ids.toSet().size, "every entry gets its own id")
            val total = core.cashTotals().single()
            assertEquals("1314.00", total.projected)
            assertEquals(64u, total.pendingCount)
        }
    }

    @Test
    fun `the preview's trades read, and a what-if replays on the device`() {
        InvestCore.preview().use { core ->
            val t = core.trades("")
            assertEquals(listOf("preview-o1"), t.waiting.map { it.id })
            assertEquals("alert", t.waiting.first().origin)
            assertEquals("rebalance", t.approved.first().origin)
            assertEquals("255.1", t.done.first().averagePrice)
            assertEquals(listOf("VFV.TO"), t.watchlist.map { it.symbol })
            val s = core.stress(listOf(StressShock("ALL", "-20", false)))
            assertEquals(true, s.changePct?.startsWith("-"))
            assertEquals(3u, core.reasonWords("one two  three"))
        }
    }

    @Test
    fun `the preview's Tally reads, and a crisis turn never leaves the device`() {
        InvestCore.preview().use { core ->
            val t = core.tally("fr")
            assertEquals(listOf("preview-chat"), t.threads.map { it.id })
            assertEquals("Garder XEQT près de 40 % du portefeuille", t.suggestions.first().title)
            assertEquals(2, core.tallyMessages("preview-chat", "en").size)
            val e = assertFailsWith<DutivaException.Rejected> {
                core.tallySend(null, "I want to kill myself", "en")
            }
            assertEquals("device_brain", e.code)
        }
    }

    @Test
    fun `the preview's Charter reads as the server left it`() {
        InvestCore.preview().use { core ->
            val c = core.charter("2026-11-21T12:00:00Z")
            assertEquals("in_policy", c.state)
            assertEquals(listOf("15", "30"), c.dropLines.map { it.drawdownPct })
            assertEquals(1u, c.due)
        }
    }

    @Test
    fun `the preview's headlines read empty, the paywall choice stays, a mute needs a sign-in`() {
        InvestCore.preview().use { core ->
            val today = core.news("", "2026-11-22T12:00:00-05:00", false)
            assertEquals(true, today.empty)
            assertEquals(null, today.hidden)
            assertEquals(null, today.readAt)
            assertEquals("holding", core.news("XEQT.TO", "", true).scope)
            core.setShowPaywalled(true)
            assertEquals(true, core.news("", "", false).showPaywalled)
            assertFailsWith<DutivaException.SignedOut> { core.muteNewsSource("CBC") }
            assertEquals(emptyList(), core.news("", "", false).muted)
        }
    }

    @Test
    fun `the preview has no Charter draft, and starting one needs a sign-in`() {
        InvestCore.preview().use { core ->
            assertEquals(null, core.charterDraft("2026-11-22T12:00:00-05:00"))
            assertFailsWith<DutivaException.SignedOut> { core.startCharterDraft("") }
            assertFailsWith<DutivaException.Rejected> {
                core.editCharterDraft("set", "position.netWorth", "1", "")
            }
            core.saveCharterDraft()
            assertFailsWith<DutivaException.Rejected> {
                core.signCharterReview("none", "Sam", null, listOf(ReviewAnswer("f1", "held")))
            }
            assertEquals(emptyList(), core.charter("").goals)
        }
    }

    @Test
    fun `the version is the core's`() {
        assertEquals("0.1.0", coreVersion())
    }

    @Test
    fun `LocalVoice exists without the feature and refuses honestly`() {
        // Built without local-voice the object is still in the bindings —
        // load() fails the typed missing_asset error, never a missing
        // symbol or a swallowed null.
        val assets = LocalVoiceAssets(
            voiceId = "june-pocket@1",
            config = "config.json",
            weights = "model.safetensors",
            tokenizer = "tokenizer.json",
            voice = "june-pocket.safetensors",
        )
        val e = assertFailsWith<DutivaException.LocalVoice> { LocalVoice.load(assets) }
        assertEquals("missing_asset", e.code)
    }

    @Test
    fun `a file kept in Library comes back whole, and only with its key (ADR-0028)`() {
        val dir = Files.createTempDirectory("dutiva-library").toFile()
        val db = File(dir, "library.db").path
        val words = "Le notaire a confirmé la succession.".toByteArray()
        LibraryCore.open(db, ByteArray(32) { 1 }, ByteArray(32) { 9 }).use { core ->
            val im = core.shelfImportBegin("lettre.txt", words.size.toULong(), words)
            assertEquals("document", im.kind)
            val kept = (core.shelfImportChunk(im.id, 0u, words) + core.shelfImportFlush(im.id))
                .associate { it.name to it.bytes }
            val item = core.shelfImportFinish(im.id)
            assertEquals(2.toUByte(), item.format)
            val piece = core.shelfPieces(item.id).single()
            assertEquals(0u, piece.length) // the whole file
            val sealed = kept.getValue(piece.file)
            // Recompaction waits for charging, an unmetered network and idle.
            assertTrue(core.shelfRecompactDue(false, true, 600u).isEmpty())
            assertEquals(listOf(piece.file), core.shelfRecompactDue(true, true, 600u))
            assertEquals("lettre", item.title)
            assertTrue(core.shelfOpenPiece(item.id, 0u, sealed).contentEquals(words))
            assertEquals(1, core.shelfSearch("notaire").size)
            val ftyp = core.shelfMp4Box(byteArrayOf(0, 0, 0, 24) + "ftypisom".toByteArray())
            assertEquals("ftyp", ftyp?.kind)
            assertEquals(24uL, ftyp?.size)
            val e2 = assertFailsWith<DutivaException.InvalidShelf> { core.shelfStreamOpen(item.id, ByteArray(8)) }
            assertEquals("not_streamable", e2.code)
        }
        val e = assertFailsWith<DutivaException.InvalidShelf> {
            LibraryCore.open(db, ByteArray(32) { 1 }, ByteArray(32) { 8 })
        }
        assertEquals("wrong_key", e.code)
        dir.deleteRecursively()
    }

    private fun keepLibraryText(core: LibraryCore, name: String, words: ByteArray) {
        val im = core.shelfImportBegin(name, words.size.toULong(), words)
        core.shelfImportChunk(im.id, 0u, words)
        core.shelfImportFlush(im.id)
        core.shelfImportFinish(im.id)
    }

    private fun withCopyProposal(body: (LibraryCore, AgentProposal) -> Unit) {
        val dir = Files.createTempDirectory("dutiva-agent").toFile()
        try {
            LibraryCore.open(
                File(dir, "library.db").path,
                ByteArray(32) { 1 }, ByteArray(32) { 9 },
            ).use { core ->
                core.agentSetLevel("prepare")
                val words = "Notes, page.\n".repeat(40).toByteArray()
                keepLibraryText(core, "report.txt", words)
                keepLibraryText(core, "report (1).txt", words)
                core.agentRun()
                body(core, core.agentProposals().single())
            }
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun `later puts a suggestion out of sight`() = withCopyProposal { core, proposal ->
        val e = assertFailsWith<DutivaException.Rejected> { core.agentLater(proposal.id, 31u) }
        assertEquals("out_of_range", e.code)
        val later = core.agentLater(proposal.id, 0u)
        assertTrue(later.laterUntil != null)
        assertTrue(core.agentProposals().none { it.id == proposal.id })
    }

    @Test
    fun `fewer like this mutes that suggestion`() = withCopyProposal { core, proposal ->
        val settings = core.agentMute(proposal.id)
        assertEquals(1, settings.muted.size)
        assertEquals(proposal.action, settings.muted.single().action)
        assertEquals("declined", core.agentLog(10u).first().state)
    }

    @Test
    fun `asking again unmutes that suggestion`() = withCopyProposal { core, proposal ->
        core.agentMute(proposal.id)
        assertTrue(core.agentUnmute(proposal.action).muted.isEmpty())
    }

    @Test
    fun `the weekly look's day is one through seven, or none`() {
        InvestCore.preview().use { core ->
            val e = assertFailsWith<DutivaException.Rejected> { core.agentSetWeekly(8u) }
            assertEquals("out_of_range", e.code)
            assertEquals(2u, core.agentSetWeekly(2u).weeklyDay)
            assertNull(core.agentSetWeekly(null).weeklyDay)
        }
    }

    @Test
    fun `HR's ceiling is empty before any organization`() {
        val dir = Files.createTempDirectory("dutiva-hr").toFile()
        try {
            HrCore.open(
                File(dir, "hr.db").path,
                ByteArray(32) { 2 }, "http://localhost", "anon",
            ).use { core -> assertTrue(core.hrAgentCeiling().isEmpty()) }
        } finally {
            dir.deleteRecursively()
        }
    }

}
