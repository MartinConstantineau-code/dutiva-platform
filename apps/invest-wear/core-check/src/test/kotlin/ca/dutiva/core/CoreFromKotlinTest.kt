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
        DutivaCore.preview().use { core ->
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
        DutivaCore.wellnessPreview().use { core ->
            assertTrue(core.accounts().isEmpty())
            val all = core.memories()
            assertEquals(6, all.size)
            assertEquals(1, all.count { !it.confirmed })
            assertEquals(1, core.memoriesDueForReview().size)
            assertFailsWith<DutivaException.SignedOut> { core.sync() }
        }
    }

    @Test
    fun `a check-in lands on the device with its rules`() {
        DutivaCore.wellnessPreview().use { core ->
            val saved = core.saveCheckin("2026-11-11", 2u, null, "  A slow start.  ")
            assertEquals(2u.toUByte(), saved.mood)
            assertNull(saved.energy)
            assertEquals("A slow start.", saved.note)
            assertTrue(saved.pendingSync)
            assertEquals(2u.toUByte(), core.checkin("2026-11-11")?.mood)
            assertEquals(1, core.recentCheckins().size)
            assertFailsWith<DutivaException.InvalidCheckin> {
                core.saveCheckin("2026-11-11", 6u, null, null)
            }
            assertFailsWith<DutivaException.InvalidCheckin> {
                core.saveCheckin("2026-11-11", null, null, " ")
            }
        }
        // Invest has no check-ins.
        DutivaCore.preview().use { core ->
            assertFailsWith<DutivaException.InvalidCheckin> {
                core.saveCheckin("2026-11-11", 3u, null, null)
            }
        }
    }

    @Test
    fun `Mira needs a signed-in Wellness member and a message in words`() {
        val listener = object : MiraListener {
            override fun onEvent(event: MiraEvent): Boolean = true
        }
        DutivaCore.wellnessPreview().use { core ->
            assertFailsWith<DutivaException.SignedOut> { core.miraThread() }
            assertFailsWith<DutivaException.InvalidMessage> {
                core.miraSend("t1", "   ", "en", listener)
            }
        }
        DutivaCore.preview().use { core ->
            assertFailsWith<DutivaException.InvalidMessage> { core.miraThread() }
        }
    }

    @Test
    fun `live updates, edits and the Knowledge Centre are Wellness's, for a signed-in member`() {
        val listener = object : LiveListener {
            override fun onEvent(event: LiveEvent): Boolean = false
        }
        DutivaCore.wellnessPreview().use { core ->
            assertFailsWith<DutivaException.SignedOut> { core.liveWatch("space", "s1", listener) }
            assertFailsWith<DutivaException.InvalidPost> { core.liveWatch("space", "s1;x", listener) }
            assertFailsWith<DutivaException.InvalidPost> { core.editPost("c1", "   ") }
            assertFailsWith<DutivaException.InvalidPost> { core.appeal("thing", "c1", null) }
            assertFailsWith<DutivaException.SignedOut> { core.knowledgeTopics() }
        }
        DutivaCore.preview().use { core ->
            assertFailsWith<DutivaException.InvalidPost> { core.liveWatch("member", null, listener) }
            assertFailsWith<DutivaException.InvalidPractice> { core.knowledgeTopics() }
        }
    }

    @Test
    fun `gentle checks, the pulse and Mira's conversations come from the core`() {
        val g = guideGentleChecks("I should rest, and I take my meds", "move")
        assertEquals("I’d like to rest, and I take my meds", g.kinder)
        assertTrue(g.namesLabel)
        val link = guideSuggestLink("Some box breathing", listOf(), listOf(), listOf("box"), listOf("Box breathing"))
        assertEquals("exercise", link?.linkType)
        DutivaCore.wellnessPreview().use { core ->
            assertFailsWith<DutivaException.SignedOut> { core.communityPulse() }
            assertFailsWith<DutivaException.SignedOut> { core.miraThreads() }
            assertFailsWith<DutivaException.InvalidMessage> { core.miraFeedback("m1", "love") }
            assertFalse(core.hideBots())
            val walk = core.addHabit("Walk")
            core.setHabitDone(walk, "2026-11-11", true)
            assertTrue(core.habits("2026-11-11").single().done)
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
                val speak = call.replyDelta(send.id, "Hi there. ").single()
                assertEquals("speak" to "Hi there.", speak.action to speak.text)
            }
            val sign = core.addGuideLine("s5", "sign", "Short with people", null)
            val note = core.addGuideLine("s1", null, "Mornings", null)
            assertFailsWith<DutivaException.InvalidGuide> { core.pairGuideLine(note, sign) }
            core.setGuideLineLink(note, "read", "sleep-hygiene")
            assertEquals("sleep-hygiene", core.guide().lines.first { it.id == note }.linkRef)
        }
        DutivaCore.preview().use { core ->
            assertFailsWith<DutivaException.InvalidPost> { core.communityPulse() }
        }
    }

    @Test
    fun `the field guide keeps its rules`() {
        DutivaCore.wellnessPreview().use { core ->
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
        DutivaCore.wellnessPreview().use { core ->
            assertFailsWith<DutivaException.SignedOut> { core.exercises() }
            assertFailsWith<DutivaException.SignedOut> { core.spaces() }
            assertFailsWith<DutivaException.InvalidPost> { core.post("s1", null, "   ", null) }
        }
        DutivaCore.preview().use { core ->
            assertFailsWith<DutivaException.InvalidPractice> { core.paths() }
        }
    }

    @Test
    fun `refusals arrive as typed Kotlin exceptions`() {
        DutivaCore.preview().use { core ->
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
        DutivaCore.preview().use { core ->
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
            DutivaCore.open(path, key, "https://example.invalid", "anon").use { core ->
                assertEquals(emptyList(), core.accounts())
                assertNull(core.lastSyncAt())
            }
            val header = File(path).inputStream().use { it.readNBytes(16) }
            assertFalse(header.contentEquals("SQLite format 3\u0000".toByteArray()), "no plaintext header")

            val wrong = key.copyOf().also { it[0] = 99 }
            assertFailsWith<DutivaException.StoreLocked> {
                DutivaCore.open(path, wrong, "https://example.invalid", "anon")
            }
            assertFailsWith<DutivaException.StoreLocked> {
                DutivaCore.open(path, ByteArray(16), "https://example.invalid", "anon")
            }
            // The right key still opens it.
            DutivaCore.open(path, key, "https://example.invalid", "anon").close()
        } finally {
            dir.deleteRecursively()
        }
    }

    @Test
    fun `one core serves many threads`() {
        DutivaCore.preview().use { core ->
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
    fun `the version is the core's`() {
        assertEquals("0.1.0", coreVersion())
    }
}
