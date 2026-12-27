package com.example.coach

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.PixelFormat
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.media.ImageReader
import android.media.projection.MediaProjection
import android.media.projection.MediaProjectionManager
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.IBinder
import android.os.SystemClock
import android.content.res.Configuration
import android.os.Looper
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.graphics.createBitmap
import androidx.core.graphics.scale
import com.example.MainActivity
import com.example.R
import com.example.data.local.CurrentAccountOwner
import com.example.ai.OnDeviceReceiptOcr
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.max

/**
 * Play-policy-compliant, user-consented Live Screen Glance foreground service using
 * Android's official [MediaProjection] API (no AccessibilityService, no system overlay).
 *
 * While active, a calm persistent notification lets the user tap "Glance & Ask Coach"
 * from any other app (shopping cart, checkout, banking app) to run private on-device OCR
 * and bring a downscaled screen snapshot straight into Calm Coach chat.
 */
class ScreenGlanceService : Service() {

    private val serviceScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var mediaProjection: MediaProjection? = null
    private var virtualDisplay: VirtualDisplay? = null
    private var imageReader: ImageReader? = null
    private var captureThread: HandlerThread? = null
    private var captureHandler: Handler? = null
    private var captureJob: Job? = null
    @Volatile private var sessionGeneration = 0L

    private val frameLock = Any()
    private var rollingBitmap: Bitmap? = null
    private var rollingFrameGeneration: Long = -1L
    private var lastFrameStoredMillis: Long = 0L

    private var projectionCallback: MediaProjection.Callback? = null
    private var liveToken: Long? = null
    private var sessionUserId: String? = null

    private fun currentSession(): Boolean = sessionUserId != null &&
        CurrentAccountOwner.currentOwnerId(this) == sessionUserId &&
        ScreenGlanceStateHolder.isLiveSession(liveToken)

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                val resultCode = intent.getIntExtra(EXTRA_RESULT_CODE, Activity.RESULT_CANCELED)
                val resultData = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(EXTRA_RESULT_DATA, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(EXTRA_RESULT_DATA)
                }
                val requestedUser = intent.getStringExtra(EXTRA_OWNER_UID)
                if (resultCode == Activity.RESULT_OK && resultData != null && requestedUser != null &&
                    requestedUser == CurrentAccountOwner.currentOwnerId(this)) {
                    startProjectionSession(resultCode, resultData, requestedUser)
                } else {
                    ScreenGlanceStateHolder.setStatusNotice(getString(R.string.coach_screen_start_failed))
                    stopSelf()
                }
            }

            ACTION_CAPTURE_AND_OPEN -> {
                captureLatestFrame(openCoachAfter = true)
            }

            ACTION_CAPTURE_IN_APP -> {
                captureLatestFrame(openCoachAfter = false)
            }

            ACTION_STOP -> {
                stopSessionAndSelf()
            }
        }
        return START_NOT_STICKY
    }

    private fun startProjectionSession(resultCode: Int, resultData: Intent, userId: String) {
        try {
            ensureNotificationChannel()
            val notification = buildPersistentNotification()
            // Android 14+ REQUIRES startForeground with FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
            // BEFORE calling MediaProjectionManager.getMediaProjection().
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROJECTION
                )
            } else {
                startForeground(NOTIFICATION_ID, notification)
            }

            releaseProjectionResources()
            liveToken?.let(ScreenGlanceStateHolder::endLiveSession)
            liveToken = null
            sessionUserId = userId

            val manager = getSystemService(Context.MEDIA_PROJECTION_SERVICE) as? MediaProjectionManager
            val projection = manager?.getMediaProjection(resultCode, resultData)
            if (projection == null) {
                ScreenGlanceStateHolder.setStatusNotice(getString(R.string.coach_screen_start_failed))
                stopSessionAndSelf()
                return
            }

            mediaProjection = projection
            val thread = HandlerThread("KindBudgetScreenGlance").apply { start() }
            val handler = Handler(thread.looper)
            captureThread = thread
            captureHandler = handler

            // Android 14+ REQUIRES registering a callback BEFORE createVirtualDisplay()
            val callback = object : MediaProjection.Callback() {
                override fun onStop() {
                    if (mediaProjection === projection) stopSessionAndSelf()
                }
                override fun onCapturedContentResize(width: Int, height: Int) {
                    if (mediaProjection === projection && currentSession()) resizeCapture(width, height)
                }
            }
            projectionCallback = callback
            projection.registerCallback(callback, Handler(Looper.getMainLooper()))

            val metrics = resources.displayMetrics
            val (width, height) = captureSize(metrics.widthPixels, metrics.heightPixels)
            val densityDpi = metrics.densityDpi.coerceAtLeast(1)
            val reader = createCaptureReader(width, height, handler)
            imageReader = reader

            val display = projection.createVirtualDisplay(
                "KindBudgetScreenGlance",
                width,
                height,
                densityDpi,
                DisplayManager.VIRTUAL_DISPLAY_FLAG_AUTO_MIRROR,
                reader.surface,
                null,
                handler
            )

            virtualDisplay = display
            liveToken = ScreenGlanceStateHolder.startLiveSession()
        } catch (e: Exception) {
            Log.e(TAG, "Failed to start Live Screen Glance", e)
            ScreenGlanceStateHolder.setStatusNotice(getString(R.string.coach_screen_start_failed))
            stopSessionAndSelf()
        }
    }

    private fun captureSize(rawWidth: Int, rawHeight: Int): Pair<Int, Int> {
        val w = rawWidth.coerceAtLeast(1)
        val h = rawHeight.coerceAtLeast(1)
        val scale = minOf(1f, MAX_CAPTURE_DIM.toFloat() / max(w, h))
        return (w * scale).toInt().coerceAtLeast(1) to (h * scale).toInt().coerceAtLeast(1)
    }

    private fun createCaptureReader(width: Int, height: Int, handler: Handler): ImageReader {
            val reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 2)
            val frameGeneration = sessionGeneration
            reader.setOnImageAvailableListener({ ir ->
                val image = runCatching { ir.acquireLatestImage() }.getOrNull() ?: return@setOnImageAvailableListener
                try {
                    if (frameGeneration != sessionGeneration) return@setOnImageAvailableListener
                    val now = SystemClock.elapsedRealtime()
                    // Throttle copying to at most once every 1.2s to keep CPU & battery whisper-quiet
                    val shouldStore = synchronized(frameLock) {
                        rollingBitmap == null || (now - lastFrameStoredMillis) >= FRAME_THROTTLE_MS
                    }
                    if (!shouldStore) return@setOnImageAvailableListener

                    val plane = image.planes.firstOrNull() ?: return@setOnImageAvailableListener
                    val buffer = plane.buffer ?: return@setOnImageAvailableListener
                    val pixelStride = plane.pixelStride
                    val rowStride = plane.rowStride
                    val rowPadding = rowStride - pixelStride * width
                    val paddedWidth = width + if (pixelStride > 0) rowPadding / pixelStride else 0
                    if (paddedWidth <= 0) return@setOnImageAvailableListener

                    val padded = createBitmap(paddedWidth, height, Bitmap.Config.ARGB_8888)
                    val cropped = try {
                        padded.copyPixelsFromBuffer(buffer)
                        if (paddedWidth != width) Bitmap.createBitmap(padded, 0, 0, width, height).also { padded.recycle() } else padded
                    } catch (e: Exception) {
                        padded.recycle()
                        throw e
                    }

                    synchronized(frameLock) {
                        if (frameGeneration != sessionGeneration) {
                            cropped.recycle()
                        } else {
                            val old = rollingBitmap
                            rollingBitmap = cropped
                            rollingFrameGeneration = frameGeneration
                            lastFrameStoredMillis = now
                            old?.recycle()
                        }
                    }
                } catch (e: Exception) {
                    Log.w(TAG, "Skipped screen frame read", e)
                } finally {
                    runQuietly { image.close() }
                }
            }, handler)

        return reader
    }

    private fun resizeCapture(rawWidth: Int, rawHeight: Int) {
        val display = virtualDisplay ?: return
        val handler = captureHandler ?: return
        val old = imageReader ?: return
        if (rawWidth <= 0 || rawHeight <= 0) return
        val (width, height) = captureSize(rawWidth, rawHeight)
        if (width == old.width && height == old.height) return
        ++sessionGeneration
        captureJob?.cancel()
        captureJob = null
        liveToken?.let(ScreenGlanceStateHolder::invalidateLiveCapture)
        synchronized(frameLock) {
            rollingBitmap?.recycle()
            rollingBitmap = null
            rollingFrameGeneration = -1L
            lastFrameStoredMillis = 0
        }
        var replacement: ImageReader? = null
        try {
            val newReader = createCaptureReader(width, height, handler)
            replacement = newReader
            display.resize(width, height, resources.displayMetrics.densityDpi.coerceAtLeast(1))
            display.setSurface(newReader.surface)
            imageReader = newReader
            replacement = null
            runQuietly { old.setOnImageAvailableListener(null, null) }
            runQuietly { old.close() }
            // Withdraw the old snapshot-ready notification, so it cannot be mistaken for the new view.
            (getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)
                ?.notify(NOTIFICATION_ID, buildPersistentNotification())
            if (!ScreenGlanceStateHolder.isCapturing.value && ScreenGlanceStateHolder.latestSnapshot.value == null)
                ScreenGlanceStateHolder.setStatusNotice(getString(R.string.coach_screen_resized))
        } catch (e: Exception) {
            replacement?.close()
            Log.w(TAG, "Screen capture resize failed", e)
            stopSessionAndSelf()
            ScreenGlanceStateHolder.setStatusNotice(getString(R.string.coach_screen_rotated))
        }
    }

    private fun captureLatestFrame(openCoachAfter: Boolean) {
        if (mediaProjection == null || !currentSession() || !notificationsAvailable(this)) {
            stopSessionAndSelf()
            return
        }
        if (captureJob?.isActive == true) return
        val generation = sessionGeneration
        val captureGeneration = ScreenGlanceStateHolder.beginLiveCapture(liveToken ?: return) ?: return
        (getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager)
            ?.notify(NOTIFICATION_ID, buildPersistentNotification())
        captureJob = serviceScope.launch {
            var ownedBitmap: Bitmap? = null
            try {
                // Stop polling as soon as the first valid frame arrives. The former
                // return@repeat continued looping, leaking copies and risking a null result.
                for (attempt in 0 until 12) {
                    ownedBitmap = copyRollingFrameSafe(generation)
                    if (ownedBitmap != null) break
                    if (attempt < 11) delay(200L)
                }
                val captured = ownedBitmap
                val capturedAt = System.currentTimeMillis()
                if (captured == null) {
                    withContext(Dispatchers.Main) {
                        if (generation == sessionGeneration && currentSession() && ScreenGlanceStateHolder.isCurrentCapture(captureGeneration)) {
                            ScreenGlanceStateHolder.failCapture(captureGeneration, getString(R.string.coach_screen_wait))
                        }
                    }
                    return@launch
                }
                val downscaled = scaleDownIfNeeded(captured, MAX_COACH_BITMAP_DIM)
                if (downscaled !== captured) captured.recycle()
                ownedBitmap = downscaled

                val ocrText = try {
                    OnDeviceReceiptOcr.recognizeFromBitmap(downscaled).extractedText
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    ""
                }

                currentCoroutineContext().ensureActive()
                withContext(Dispatchers.Main) {
                    if (generation == sessionGeneration && currentSession() && !notificationsAvailable(this@ScreenGlanceService)) {
                        stopSessionAndSelf()
                        return@withContext
                    }
                    if (generation == sessionGeneration && mediaProjection != null && currentSession() &&
                        notificationsAvailable(this@ScreenGlanceService) && ScreenGlanceStateHolder.isCurrentCapture(captureGeneration)) {
                        val accepted = ScreenGlanceStateHolder.completeCapture(captureGeneration,
                            ScreenGlanceSnapshot(
                                bitmap = downscaled,
                                ocrText = ocrText.take(4000),
                                sourceLabel = "Live Screen Glance",
                                capturedAtMillis = capturedAt
                            )
                        )
                        if (!accepted) return@withContext
                        ownedBitmap = null // Ownership transferred to the visible attachment.
                        if (openCoachAfter) {
                            // A notification service cannot reliably start an Activity in the background.
                            // Offer an explicit Activity PendingIntent instead of a notification trampoline.
                            val notifications = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                                notifications?.notify(NOTIFICATION_ID, buildPersistentNotification(snapshotReady = true))
                            }
                        }
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                withContext(Dispatchers.Main) {
                    if (generation == sessionGeneration && currentSession() && ScreenGlanceStateHolder.isCurrentCapture(captureGeneration)) {
                        ScreenGlanceStateHolder.failCapture(captureGeneration, getString(R.string.coach_screen_capture_failed))
                    }
                }
            } finally {
                ownedBitmap?.recycle()
            }
        }
    }

    private fun copyRollingFrameSafe(expectedGeneration: Long): Bitmap? = synchronized(frameLock) {
        val current = rollingBitmap ?: return null
        // Android's VirtualDisplay only delivers new frames when pixels change, so a valid frame
        // from the active session generation remains current even while viewing a static page.
        if (current.isRecycled || rollingFrameGeneration != expectedGeneration) return null
        current.copy(Bitmap.Config.ARGB_8888, false)
    }

    private fun scaleDownIfNeeded(bitmap: Bitmap, maxDim: Int): Bitmap {
        val longest = max(bitmap.width, bitmap.height)
        if (longest <= maxDim) return bitmap
        val ratio = maxDim.toFloat() / longest.toFloat()
        return bitmap.scale(
            (bitmap.width * ratio).toInt().coerceAtLeast(1),
            (bitmap.height * ratio).toInt().coerceAtLeast(1)
        )
    }

    private fun ensureNotificationChannel() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (nm.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(
                CHANNEL_ID,
                getString(R.string.coach_notification_channel_name),
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = getString(R.string.coach_notification_channel_description)
                setShowBadge(false)
            }
            nm.createNotificationChannel(channel)
        }
    }

    private fun buildPersistentNotification(snapshotReady: Boolean = false): Notification {
        val captureIntent = Intent(this, ScreenGlanceService::class.java).apply {
            action = ACTION_CAPTURE_AND_OPEN
        }
        val capturePending = PendingIntent.getService(
            this,
            5101,
            captureIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val stopIntent = Intent(this, ScreenGlanceService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            5102,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_OPEN_COACH_WITH_SCREEN, true)
        }
        val openPending = PendingIntent.getActivity(
            this, 5103, openIntent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val builder = NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(getString(if (snapshotReady) R.string.coach_notification_snapshot_ready else R.string.coach_screen_active))
            .setContentText(getString(if (snapshotReady) R.string.coach_notification_snapshot_text else R.string.coach_notification_capture_text))
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setContentIntent(openPending)
        if (snapshotReady) builder.addAction(0, getString(R.string.coach_notification_open), openPending)
        return builder
            .addAction(0, getString(R.string.coach_capture_screen), capturePending)
            .addAction(0, getString(R.string.coach_notification_stop), stopPending)
            .build()
    }

    private fun releaseProjectionResources() {
        ++sessionGeneration
        captureJob?.cancel()
        captureJob = null
        runQuietly { virtualDisplay?.release() }
        virtualDisplay = null

        runQuietly { imageReader?.setOnImageAvailableListener(null, null) }
        runQuietly { imageReader?.close() }
        imageReader = null

        val oldProjection = mediaProjection
        mediaProjection = null
        projectionCallback?.let { callback -> runQuietly { oldProjection?.unregisterCallback(callback) } }
        projectionCallback = null
        runQuietly { oldProjection?.stop() }

        synchronized(frameLock) {
            rollingBitmap?.recycle()
            rollingBitmap = null
            rollingFrameGeneration = -1L
            lastFrameStoredMillis = 0L
        }

        runQuietly { captureThread?.quitSafely() }
        captureThread = null
        captureHandler = null
    }

    private inline fun runQuietly(block: () -> Unit) {
        try {
            block()
        } catch (_: Exception) {
            // Best-effort cleanup of projection / image resources.
        }
    }

    private fun stopSessionAndSelf() {
        releaseProjectionResources()
        liveToken?.let(ScreenGlanceStateHolder::endLiveSession)
        liveToken = null
        sessionUserId = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        // Newer MediaProjection reports actual selected-window dimensions via its callback.
        if (mediaProjection != null && Build.VERSION.SDK_INT < Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            val metrics = resources.displayMetrics
            resizeCapture(metrics.widthPixels, metrics.heightPixels)
        }
    }

    override fun onDestroy() {
        releaseProjectionResources()
        liveToken?.let(ScreenGlanceStateHolder::endLiveSession)
        liveToken = null
        sessionUserId = null
        serviceScope.cancel()
        super.onDestroy()
    }

    companion object {
        private const val TAG = "ScreenGlanceService"
        private const val CHANNEL_ID = "kindbudget_screen_glance"
        private const val NOTIFICATION_ID = 5100
        private const val MAX_CAPTURE_DIM = 960
        private const val MAX_COACH_BITMAP_DIM = 720
        private const val FRAME_THROTTLE_MS = 1_200L

        const val ACTION_START = "com.example.coach.ACTION_START_SCREEN_GLANCE"
        const val ACTION_CAPTURE_AND_OPEN = "com.example.coach.ACTION_CAPTURE_AND_OPEN_COACH"
        const val ACTION_CAPTURE_IN_APP = "com.example.coach.ACTION_CAPTURE_IN_APP"
        const val ACTION_STOP = "com.example.coach.ACTION_STOP_SCREEN_GLANCE"

        private const val EXTRA_OWNER_UID = "extra_owner_uid"
        const val EXTRA_RESULT_CODE = "extra_projection_result_code"
        const val EXTRA_RESULT_DATA = "extra_projection_result_data"
        const val EXTRA_OPEN_COACH_WITH_SCREEN = "extra_open_coach_with_screen"

        fun notificationsAvailable(context: Context): Boolean {
            if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
            val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            return manager?.getNotificationChannel(CHANNEL_ID)?.importance != NotificationManager.IMPORTANCE_NONE
        }

        fun start(context: Context, resultCode: Int, resultData: Intent) {
            check(notificationsAvailable(context)) { "Screen sharing requires notifications." }
            val owner = checkNotNull(CurrentAccountOwner.currentOwnerId(context)) { "Choose an account before starting Screen Glance." }
            val intent = Intent(context, ScreenGlanceService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_OWNER_UID, owner)
                putExtra(EXTRA_RESULT_CODE, resultCode)
                putExtra(EXTRA_RESULT_DATA, resultData)
            }
            context.startForegroundService(intent)
        }

        fun captureNow(context: Context, openCoachAfter: Boolean = false) {
            val intent = Intent(context, ScreenGlanceService::class.java).apply {
                action = if (openCoachAfter) ACTION_CAPTURE_AND_OPEN else ACTION_CAPTURE_IN_APP
            }
            context.startService(intent)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, ScreenGlanceService::class.java))
        }
    }
}
