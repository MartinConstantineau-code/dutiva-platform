package ca.dutiva.dutiva_voice

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

/**
 * The audio-focus ledger (F1): the focus is held while a sound is open
 * and given back when the last one ends — never kept to engine teardown.
 */
class FocusLedgerTest {

    private class Calls {
        var acquires = 0
        var releases = 0
        var grant = true
    }

    private fun ledger(calls: Calls) = FocusLedger(
        acquire = {
            calls.acquires++
            calls.grant
        },
        release = { calls.releases++ },
    )

    @Test
    fun `the first open asks, the last close releases`() {
        val c = Calls()
        val f = ledger(c)
        assertTrue(f.opened())
        assertEquals(1, c.acquires)
        assertEquals(0, c.releases)
        f.closed()
        assertEquals(1, c.releases, "no open sound left: the focus goes back")
    }

    @Test
    fun `the focus is asked once and released once per group`() {
        val c = Calls()
        val f = ledger(c)
        f.opened()
        f.opened()
        f.opened()
        assertEquals(1, c.acquires, "later lines do not re-ask")
        f.closed()
        f.closed()
        assertEquals(0, c.releases, "a sound is still open")
        f.closed()
        assertEquals(1, c.releases)
        // The next line asks again.
        f.opened()
        assertEquals(2, c.acquires)
        f.closed()
        assertEquals(2, c.releases)
    }

    @Test
    fun `a refused request leaves nothing open`() {
        val c = Calls().apply { grant = false }
        val f = ledger(c)
        assertFalse(f.opened(), "refused focus: the sound does not play")
        assertEquals(0, f.open)
        f.closed()
        assertEquals(0, c.releases, "nothing was held")
    }

    @Test
    fun `closing what never opened releases nothing`() {
        val c = Calls()
        val f = ledger(c)
        f.closed()
        f.closed()
        assertEquals(0, c.releases)
    }

    @Test
    fun `a focus loss ignores the pre-loss ends, never a new hold`() {
        val c = Calls()
        val f = ledger(c)
        f.opened()
        f.opened()
        assertEquals(1, c.acquires)
        f.lost() // the OS took the floor: the two ends still come in
        f.closed() // stale: ignored
        // A new line opens before the other stale end arrives.
        f.opened()
        assertEquals(2, c.acquires, "the new sound asks for the focus back")
        f.closed() // the second stale end: ignored
        assertEquals(0, c.releases, "the new sound's hold is not released by a stale end")
        f.closed() // the new sound's own end
        assertEquals(1, c.releases)
    }

    @Test
    fun `opens and closes from many threads end balanced`() {
        // The ledger is touched by three threads in production — main
        // (opened, lost), the TTS binder (closed), the player writer
        // (closed). Unsynchronized counters lose updates: the focus then
        // stays held after her last sound, or releases mid-sentence.
        val acquires = java.util.concurrent.atomic.AtomicInteger()
        val releases = java.util.concurrent.atomic.AtomicInteger()
        val f = FocusLedger(
            acquire = {
                acquires.incrementAndGet()
                true
            },
            release = { releases.incrementAndGet() },
        )
        val threads = List(8) {
            kotlin.concurrent.thread {
                repeat(2_000) {
                    if (f.opened()) f.closed()
                }
            }
        }
        threads.forEach(Thread::join)
        assertEquals(0, f.open, "every opened sound reported its end")
        assertEquals(
            acquires.get(),
            releases.get(),
            "every acquire is released exactly once",
        )
    }

    @Test
    fun `a loss racing opens and closes still leaves nothing held`() {
        val acquires = java.util.concurrent.atomic.AtomicInteger()
        val releases = java.util.concurrent.atomic.AtomicInteger()
        val f = FocusLedger(
            acquire = {
                acquires.incrementAndGet()
                true
            },
            release = { releases.incrementAndGet() },
        )
        val threads = List(8) {
            kotlin.concurrent.thread {
                repeat(2_000) {
                    if (f.opened()) f.closed()
                }
            }
        }
        val loser = kotlin.concurrent.thread {
            repeat(500) { f.lost() }
        }
        (threads + loser).forEach(Thread::join)
        // After the storm, ends still owed to a loss are stale — what is
        // left open is real; a last open/close pair must balance.
        while (f.open > 0) f.closed()
        f.lost()
        assertEquals(0, f.open)
        assertTrue(
            releases.get() <= acquires.get(),
            "releases ${releases.get()} can never exceed acquires ${acquires.get()}",
        )
    }
}

/**
 * The CPU gate (F4): the ABI the process runs as picks the flag set,
 * and every online core must have it. Samples are real `/proc/cpuinfo`
 * excerpts, cut to the lines the parser reads.
 */
class CpuFeaturesTest {

    private val armFeatures =
        "fp asimd evtstrm aes pmull sha1 sha2 crc32 atomics fphp asimdhp " +
            "cpuid asimdrdm jscvt fcma lrcpc dcpop sha3 sm3 sm4 asimddp sha512 " +
            "asimdfhm dit uscat ilrcpc flagm"

    private val x86Flags =
        "fpu vme de pse tsc msr pae mce cx8 apic sep mtrr pge mca cmov pat " +
            "pse36 clflush mmx fxsr sse sse2 ht syscall nx rdtscp lm " +
            "constant_tsc rep_good nopl pni pclmulqdq ssse3 cx16 sse4_1 " +
            "sse4_2 movbe popcnt aes xsave avx f16c rdrand lahf_lm abm"

    private fun armCores(flags: String, n: Int) = buildString {
        for (i in 0 until n) {
            append("processor\t: $i\nBogoMIPS\t: 38.40\nFeatures\t: $flags\n\n")
        }
    }

    private fun x86Cores(flags: String, n: Int) = buildString {
        for (i in 0 until n) {
            append("processor\t: $i\nvendor_id\t: GenuineIntel\nflags\t\t: $flags\n\n")
        }
    }

    @Test
    fun `the process ABI picks the flag set, not any listed ABI`() {
        // An x86_64 Chromebook lists arm64-v8a for app translation —
        // under the old SUPPORTED_64_BIT_ABIS rule the arm64 branch ran
        // on x86 flags and answered false on every such device.
        val abis = listOf("x86_64", "arm64-v8a")
        assertEquals("x86_64", CpuFeatures.primaryAbi(abis))
        val cpuinfo = x86Cores(x86Flags, 4)
        assertTrue(CpuFeatures.pinned(CpuFeatures.primaryAbi(abis), cpuinfo))
    }

    @Test
    fun `arm64 needs dotprod and fp16 on every core`() {
        assertTrue(CpuFeatures.pinned("arm64-v8a", armCores(armFeatures, 8)))
        assertFalse(
            CpuFeatures.pinned("arm64-v8a", armCores(armFeatures.replace(" asimddp", ""), 8)),
            "no dotprod",
        )
        assertFalse(
            CpuFeatures.pinned("arm64-v8a", armCores(armFeatures.replace(" asimdhp", ""), 8)),
            "no fp16",
        )
    }

    @Test
    fun `one weak core in a big little mix refuses`() {
        val weak = armFeatures.replace(" asimdhp", "")
        val cpuinfo = armCores(armFeatures, 4) + armCores(weak, 4)
        assertFalse(
            CpuFeatures.pinned("arm64-v8a", cpuinfo),
            "a migrated thread would fault on the weak core",
        )
    }

    @Test
    fun `x86-64 needs the whole v2 baseline`() {
        assertTrue(CpuFeatures.pinned("x86_64", x86Cores(x86Flags, 4)))
        // SSE3 shows as `sse3` on some kernels instead of `pni`.
        assertTrue(CpuFeatures.pinned("x86_64", x86Cores(x86Flags.replace("pni", "sse3"), 4)))
        for (flag in listOf("ssse3", "sse4_1", "sse4_2", "popcnt", "cx16", "lahf_lm", "pni")) {
            assertFalse(
                CpuFeatures.pinned("x86_64", x86Cores(x86Flags.replace(flag, "xxx"), 4)),
                "missing $flag",
            )
        }
    }

    @Test
    fun `no flag lines means no engine`() {
        assertFalse(CpuFeatures.pinned("arm64-v8a", "processor\t: 0\nBogoMIPS\t: 38.40\n"))
        assertFalse(CpuFeatures.pinned("x86_64", ""))
        assertEquals("", CpuFeatures.primaryAbi(emptyList()))
    }
}
