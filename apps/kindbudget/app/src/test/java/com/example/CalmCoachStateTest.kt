package com.example

import com.example.coach.ScreenGlanceSnapshot
import com.example.coach.ScreenGlanceStateHolder
import com.example.ui.CoachChatMessage
import com.example.ui.mergeCoachMessages
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class CalmCoachStateTest {
    @Test
    fun listenerEchoDoesNotDuplicatePendingReply() {
        val user = CoachChatMessage(id = "user", isUser = true, text = "Hello", sentAtMillis = 100)
        val pending = CoachChatMessage(id = "reply", isUser = false, text = "Reply", sentAtMillis = 101)
        val saved = pending.copy(isPersisted = true)
        val messages = mergeCoachMessages(listOf(user.copy(isPersisted = true), saved), listOf(user, pending))
        assertEquals(listOf("user", "reply"), messages.map { it.id })
        assertTrue(messages.all { it.isPersisted })
    }

    @Test
    fun pendingTurnsStayVisibleUntilTheSavedListenerArrives() {
        val user = CoachChatMessage(id = "user", isUser = true, text = "Hello", sentAtMillis = 100)
        val pending = CoachChatMessage(id = "reply", isUser = false, text = "Reply", sentAtMillis = 101)
        assertEquals(listOf(user, pending), mergeCoachMessages(emptyList(), listOf(pending, user)))
        assertEquals(listOf(user.copy(isPersisted = true), pending),
            mergeCoachMessages(listOf(user.copy(isPersisted = true)), listOf(user, pending)))
    }

    @Test
    fun sendingAnOldSnapshotDoesNotRemoveANewerAttachment() {
        val holder = ScreenGlanceStateHolder
        try {
            holder.resetAll()
            holder.updateSnapshot(ScreenGlanceSnapshot(id = "first", bitmap = null, ocrText = "A"))
            holder.updateSnapshot(ScreenGlanceSnapshot(id = "second", bitmap = null, ocrText = "B"))
            holder.clearSnapshotIfMatches("first")
            assertEquals("second", holder.latestSnapshot.value?.id)
            holder.clearSnapshotIfMatches(null)
            assertEquals("second", holder.latestSnapshot.value?.id)
            holder.clearSnapshotIfMatches("second")
            assertNull(holder.latestSnapshot.value)
        } finally {
            holder.resetAll()
        }
    }
    @Test
    fun unknownSaveStaysVisibleAndServerAcknowledgementWins() {
        val pending = CoachChatMessage(id = "user", isUser = true, text = "Original",
            sentAtMillis = 100, saveUnconfirmed = true)
        val cached = pending.copy(saveUnconfirmed = false)
        assertEquals(listOf(pending), mergeCoachMessages(listOf(cached), listOf(pending)))
        val confirmed = cached.copy(isPersisted = true)
        assertEquals(listOf(confirmed), mergeCoachMessages(listOf(confirmed), listOf(pending)))
    }

    @Test
    fun sameTimestampHasDeterministicOrdering() {
        val a = CoachChatMessage(id = "a", isUser = true, text = "A", sentAtMillis = 100)
        val b = CoachChatMessage(id = "b", isUser = true, text = "B", sentAtMillis = 100)
        assertEquals(listOf(a, b), mergeCoachMessages(listOf(b), listOf(a)))
    }

}
