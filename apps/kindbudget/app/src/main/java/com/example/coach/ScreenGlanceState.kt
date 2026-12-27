package com.example.coach

import android.graphics.Bitmap
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.UUID

/**
 * Represents a user-consented screen snapshot captured via Android MediaProjection
 * or shared directly to Calm Coach, paired with on-device ML Kit OCR text.
 */
data class ScreenGlanceSnapshot(
    val id: String = UUID.randomUUID().toString(),
    val bitmap: Bitmap?,
    val ocrText: String,
    val sourceLabel: String = "Live Screen Glance",
    val capturedAtMillis: Long = System.currentTimeMillis()
)

/**
 * In-memory reactive bridge between [ScreenGlanceService], Android Share intents,
 * and Calm Coach chat UI. Bitmaps stay strictly in device memory until the user
 * chooses to ask Calm Coach about them or clears the snapshot.
 */
object ScreenGlanceStateHolder {
    private var captureGeneration = 0L
    private var liveSessionGeneration = 0L
    private var liveSessionToken: Long? = null
    private var captureOwner: Long? = null

    private val _isSessionActive = MutableStateFlow(false)
    val isSessionActive: StateFlow<Boolean> = _isSessionActive.asStateFlow()

    private val _isCapturing = MutableStateFlow(false)
    val isCapturing: StateFlow<Boolean> = _isCapturing.asStateFlow()

    private val _latestSnapshot = MutableStateFlow<ScreenGlanceSnapshot?>(null)
    val latestSnapshot: StateFlow<ScreenGlanceSnapshot?> = _latestSnapshot.asStateFlow()

    private val _statusNotice = MutableStateFlow<String?>(null)
    val statusNotice: StateFlow<String?> = _statusNotice.asStateFlow()

    @Synchronized
    fun setSessionActive(active: Boolean) {
        _isSessionActive.value = active
        if (!active) {
            liveSessionToken = null
            captureOwner = null
            ++captureGeneration
            _isCapturing.value = false
            _latestSnapshot.value = null
        }
    }

    @Synchronized
    fun startLiveSession(): Long {
        liveSessionToken?.let { endLiveSession(it) }
        val token = ++liveSessionGeneration
        liveSessionToken = token
        _isSessionActive.value = true
        return token
    }

    @Synchronized
    fun isLiveSession(token: Long?): Boolean = token != null && token == liveSessionToken

    @Synchronized
    fun endLiveSession(token: Long) {
        if (!isLiveSession(token)) return
        liveSessionToken = null
        _isSessionActive.value = false
        if (captureOwner == token) clearSnapshot()
    }

    @Synchronized
    fun invalidateLiveCapture(token: Long) {
        if (isLiveSession(token) && captureOwner == token) clearSnapshot()
    }

    @Synchronized
    fun beginLiveCapture(token: Long): Long? {
        if (!isLiveSession(token)) return null
        val generation = beginCapture()
        captureOwner = token
        return generation
    }

    @Synchronized
    fun failCapture(generation: Long, notice: String) {
        if (!isCurrentCapture(generation)) return
        setStatusNotice(notice)
    }

    @Synchronized
    fun beginCapture(): Long {
        ++captureGeneration
        captureOwner = null
        _latestSnapshot.value = null
        _statusNotice.value = null
        _isCapturing.value = true
        return captureGeneration
    }

    @Synchronized
    fun isCurrentCapture(generation: Long): Boolean = generation == captureGeneration

    @Synchronized
    fun completeCapture(generation: Long, snapshot: ScreenGlanceSnapshot): Boolean {
        if (generation != captureGeneration || !_isCapturing.value) return false
        updateSnapshot(snapshot)
        return true
    }

    @Synchronized
    fun setCapturing(capturing: Boolean) {
        _isCapturing.value = capturing
    }

    @Synchronized
    fun updateSnapshot(snapshot: ScreenGlanceSnapshot) {
        _latestSnapshot.value = snapshot
        _isCapturing.value = false
        _statusNotice.value = null
    }

    @Synchronized
    fun clearSnapshot() {
        ++captureGeneration
        captureOwner = null
        _latestSnapshot.value = null
        _isCapturing.value = false
    }

    fun clearSnapshotIfMatches(snapshotId: String?) {
        if (snapshotId == null) return
        val current = _latestSnapshot.value ?: return
        if (current.id == snapshotId) _latestSnapshot.compareAndSet(current, null)
    }

    fun setStatusNotice(notice: String?) {
        _statusNotice.value = notice
        if (notice != null) {
            _isCapturing.value = false
        }
    }

    @Synchronized
    fun resetAll() {
        ++captureGeneration
        liveSessionToken = null
        captureOwner = null
        _isSessionActive.value = false
        _isCapturing.value = false
        _latestSnapshot.value = null
        _statusNotice.value = null
    }
}
