package ca.dutiva.dutiva_voice

/**
 * Whether this device's cores have the instructions the engine build
 * pins (ADR-0004), parsed from `/proc/cpuinfo` as a pure function of the
 * ABI and the file's text, so a JVM test can hold the rule.
 *
 * `/proc/cpuinfo` lists the cores the kernel has online — which is the
 * set this thread can be scheduled on. A parked core cannot run the
 * thread, so it cannot fault it while it stays offline; every listed
 * core must carry the flags.
 */
internal object CpuFeatures {

    /** The ABI this process actually runs: the first of
     * `Build.SUPPORTED_ABIS`. (An x86_64 Chromebook's ARM translation
     * lists `arm64-v8a` *after* `x86_64` — `SUPPORTED_64_BIT_ABIS` alone
     * would have sent the check down the arm64 branch and answered
     * false on every such device.)
     */
    fun primaryAbi(abis: List<String>): String = abis.firstOrNull().orEmpty()

    /** One flag set per processor block — `Features` on arm64, `flags`
     * on x86 — lowercased. */
    fun flagSets(cpuinfo: String): List<Set<String>> =
        cpuinfo.lineSequence()
            .filter { it.startsWith("Features", ignoreCase = true) || it.startsWith("flags", ignoreCase = true) }
            .map {
                it.substringAfter(':')
                    .lowercase()
                    .split(Regex("\\s+"))
                    .filter { f -> f.isNotEmpty() }
                    .toSet()
            }
            .toList()

    /** The flags the pinned build needs on [abi]: arm64 needs dotprod
     * (`asimddp`) and FP16 (`asimdhp`); x86_64 needs the v2 baseline —
     * SSE3 (Linux reports it as `pni`), SSSE3, SSE4.1, SSE4.2, POPCNT,
     * CMPXCHG16B and LAHF/SAHF. */
    fun pinnedFlags(abi: String): Set<String> =
        if (abi.startsWith("arm64")) {
            setOf("asimddp", "asimdhp")
        } else {
            setOf("ssse3", "sse4_1", "sse4_2", "popcnt", "cx16", "lahf_lm", "pni")
        }

    /** Every core has the pinned flags for [abi]. An arm64 check accepts
     * `sse3` nowhere; an x86 one accepts `sse3` or `pni` for SSE3. */
    fun pinned(abi: String, cpuinfo: String): Boolean {
        val sets = flagSets(cpuinfo)
        if (sets.isEmpty()) return false
        val need = pinnedFlags(abi)
        return sets.all { flags ->
            if (abi.startsWith("arm64")) {
                flags.containsAll(need)
            } else {
                flags.containsAll(need - "pni") && (flags.contains("pni") || flags.contains("sse3"))
            }
        }
    }
}
