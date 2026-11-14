package ca.dutiva.dutiva_voice

/**
 * The audio-focus rule as a pure ledger, so a JVM test can hold it (the
 * acquire/release lambdas are the only Android seams). Her voice asks for
 * the focus on the first open sound — a TTS utterance or a player line —
 * and gives it back when the last one ends: the member's music resumes
 * after a sentence, a stop, or the call, not at engine teardown.
 *
 * Every method is [Synchronized]: the callers are three threads — the
 * main thread ([opened], and [lost] through the focus listener), the TTS
 * binder thread (`onDone`/`onStop`/`onError`) and the player's writer
 * thread ([closed] after `play`). Confining to the main thread was the
 * alternative; it was rejected because [opened] needs its answer
 * synchronously (a refused acquire opens nothing) and the section is a
 * few integer writes, so a monitor is the cheaper correctness — a lost
 * update would hold the focus forever or release it under her voice.
 */
internal class FocusLedger(
    private val acquire: () -> Boolean,
    private val release: () -> Unit,
) {
    /** Sounds still open (an utterance not yet `spoken`, a line not yet `played`). */
    var open = 0
        private set

    private var held = false

    /** Ends still to come for sounds a focus loss already ended: each is
     * ignored once, so a late report can't release a newer sound's hold. */
    private var stale = 0

    /** A sound opened: the first asks for the focus; false when refused. */
    @Synchronized
    fun opened(): Boolean {
        if (open == 0 && !acquire()) return false
        if (open == 0) held = true
        open++
        return true
    }

    /** A sound ended: the last one gives the focus back. */
    @Synchronized
    fun closed() {
        if (stale > 0) {
            stale--
            return
        }
        if (open > 0 && --open == 0 && held) {
            held = false
            release()
        }
    }

    /** The focus was lost (a call, another app's media): the OS already
     * took it — the open sounds end unfinished through their own reports,
     * which are then ignored, not counted again. */
    @Synchronized
    fun lost() {
        stale += open
        open = 0
        held = false
    }
}
