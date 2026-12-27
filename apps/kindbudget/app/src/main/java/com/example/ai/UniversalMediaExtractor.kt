package com.example.ai

import androidx.core.graphics.get
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.provider.OpenableColumns
import android.util.Log
import com.example.finance.CanadianDocumentRecognition
import com.example.finance.CanadianDocumentType
import androidx.core.graphics.createBitmap
import androidx.core.graphics.scale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.BufferedReader
import java.io.InputStreamReader
import kotlin.coroutines.coroutineContext
import kotlin.math.abs
import kotlin.math.max

enum class DropMediaKind(val label: String) {
    SCREENSHOT_OR_PHOTO("Photo / Screenshot"),
    SCREEN_RECORDING("Screen Recording"),
    PDF_DOCUMENT("PDF Statement"),
    CSV_OR_TEXT_FILE("Spreadsheet / Document"),
    PASTED_TEXT("Text / Message")
}

data class ExtractedSourceChunk(
    val displayName: String,
    val kind: DropMediaKind,
    val extractedText: String,
    val pageOrFrameCount: Int
)

data class UniversalDropPayload(
    val sources: List<ExtractedSourceChunk>,
    val combinedText: String,
    val visualBitmaps: List<Bitmap>
) {
    fun detectedCanadianDocuments(): List<CanadianDocumentType> =
        (sources.flatMap { CanadianDocumentRecognition.detect(it.extractedText, it.displayName) } +
            CanadianDocumentRecognition.detect(combinedText)).distinct()

    /** Only short explicitly pasted notes can use opt-in auto-apply. Every file, share,
     * multiline note or visual import gets a human review even when OCR misses a tax form. */
    fun canAutoApplyShortPastedNote(): Boolean {
        val source = sources.singleOrNull() ?: return false
        val text = source.extractedText.trim()
        return visualBitmaps.isEmpty() && source.kind == DropMediaKind.PASTED_TEXT &&
            source.displayName == "Pasted Note" && text.length in 1..300 &&
            !text.contains('\n') && !text.contains('\r') && detectedCanadianDocuments().isEmpty()
    }

    val summaryLabel: String
        get() = when {
            sources.isEmpty() -> "Dropped content"
            sources.size == 1 -> sources.first().displayName
            else -> "${sources.size} items (${sources.joinToString(", ") { it.kind.label }.take(48)})"
        }
}

/**
 * Zero-permission, on-device multimodal extractor for KindBudget Smart Drop.
 * Supports:
 * - Images / Screenshots / Receipts (ML Kit OCR + scaled bitmap)
 * - Screen Recordings / Videos (MediaMetadataRetriever smart keyframe sampler + near-duplicate skipping + ML Kit OCR)
 * - PDF Statements / Bills (Android PdfRenderer + ML Kit OCR + rendered page bitmaps)
 * - CSV / TSV / TXT / OFX / QIF bank exports (direct UTF-8 stream reader)
 * - Pasted or shared text (SMS bank alerts, emails, notes)
 */
object UniversalMediaExtractor {
    private const val TAG = "UniversalMediaExtractor"
    const val MAX_SHARED_URIS = 8
    private const val MAX_TOTAL_BITMAPS = 6
    private const val MAX_VIDEO_KEYFRAMES = 6
    private const val MAX_PDF_PAGES = 5
    private const val MAX_TEXT_CHARS_PER_FILE = 32_000
    private const val MAX_COMBINED_TEXT_CHARS = 48_000

    suspend fun extractFromUris(
        context: Context,
        uris: List<Uri>,
        extraSharedText: String? = null,
        onStepUpdate: (String) -> Unit = {}
    ): UniversalDropPayload = withContext(Dispatchers.IO) {
        val sources = mutableListOf<ExtractedSourceChunk>()
        val bitmaps = mutableListOf<Bitmap>()
        val textSections = mutableListOf<String>()

        val cleanSharedText = extraSharedText?.trim().orEmpty()
        if (cleanSharedText.isNotEmpty()) {
            sources.add(
                ExtractedSourceChunk(
                    displayName = "Shared Text",
                    kind = DropMediaKind.PASTED_TEXT,
                    extractedText = cleanSharedText.take(MAX_TEXT_CHARS_PER_FILE),
                    pageOrFrameCount = 1
                )
            )
            textSections.add("[Source: Shared Text]\n${cleanSharedText.take(MAX_TEXT_CHARS_PER_FILE)}")
        }

        require(uris.size <= MAX_SHARED_URIS) { "Smart Drop supports at most $MAX_SHARED_URIS files at once." }
        val limitedUris = uris
        limitedUris.forEachIndexed { index, uri ->
            coroutineContext.ensureActive()
            val name = queryDisplayName(context, uri) ?: "Item ${index + 1}"
            val mime = resolveMimeType(context, uri, name)
            val prefix = if (limitedUris.size > 1) "(${index + 1}/${limitedUris.size}) " else ""

            when {
                mime.startsWith("video/") -> {
                    onStepUpdate("${prefix}Sampling key frames from screen recording...")
                    val extracted = extractFromVideo(
                        context = context,
                        uri = uri,
                        displayName = name,
                        remainingBitmapBudget = (MAX_TOTAL_BITMAPS - bitmaps.size).coerceAtLeast(0),
                        onStepUpdate = { sub -> onStepUpdate("$prefix$sub") }
                    )
                    sources.add(extracted.first)
                    bitmaps.addAll(extracted.second)
                    if (extracted.first.extractedText.isNotBlank()) {
                        textSections.add(
                            "[Source: Screen Recording \"$name\" (${extracted.first.pageOrFrameCount} key frames)]\n" +
                                extracted.first.extractedText
                        )
                    } else {
                        textSections.add(
                            "[Source: Screen Recording \"$name\" (${extracted.first.pageOrFrameCount} key frames attached visually)]"
                        )
                    }
                }

                mime == "application/pdf" || name.lowercase().endsWith(".pdf") -> {
                    onStepUpdate("${prefix}Reading PDF pages on-device...")
                    val extracted = extractFromPdf(
                        context = context,
                        uri = uri,
                        displayName = name,
                        remainingBitmapBudget = (MAX_TOTAL_BITMAPS - bitmaps.size).coerceAtLeast(0)
                    )
                    sources.add(extracted.first)
                    bitmaps.addAll(extracted.second)
                    if (extracted.first.extractedText.isNotBlank()) {
                        textSections.add(
                            "[Source: PDF \"$name\" (${extracted.first.pageOrFrameCount} pages)]\n" +
                                extracted.first.extractedText
                        )
                    } else {
                        textSections.add(
                            "[Source: PDF \"$name\" (${extracted.first.pageOrFrameCount} pages attached visually)]"
                        )
                    }
                }

                isTextOrSpreadsheet(mime, name) -> {
                    onStepUpdate("${prefix}Reading spreadsheet or document...")
                    val rawText = readTextFromUri(context, uri).take(MAX_TEXT_CHARS_PER_FILE)
                    sources.add(
                        ExtractedSourceChunk(
                            displayName = name,
                            kind = DropMediaKind.CSV_OR_TEXT_FILE,
                            extractedText = rawText,
                            pageOrFrameCount = 1
                        )
                    )
                    if (rawText.isNotBlank()) {
                        textSections.add("[Source: Document \"$name\"]\n$rawText")
                    }
                }

                mime.startsWith("image/") || isImageExtension(name) -> {
                    onStepUpdate("${prefix}Scanning screenshot privately on-device...")
                    val ocr = OnDeviceReceiptOcr.recognizeFromUri(context, uri)
                    sources.add(
                        ExtractedSourceChunk(
                            displayName = name,
                            kind = DropMediaKind.SCREENSHOT_OR_PHOTO,
                            extractedText = ocr.extractedText,
                            pageOrFrameCount = 1
                        )
                    )
                    if (bitmaps.size < MAX_TOTAL_BITMAPS) {
                        bitmaps.add(scaleBitmap(ocr.scaledBitmap, maxDim = 1024))
                    }
                    textSections.add(
                        if (ocr.extractedText.isNotBlank()) {
                            "[Source: Image \"$name\"]\n${ocr.extractedText}"
                        } else {
                            "[Source: Image \"$name\" (attached visually)]"
                        }
                    )
                }

                else -> {
                    // Graceful fallback: try reading as text first, then image OCR
                    onStepUpdate("${prefix}Inspecting \"$name\"...")
                    val fallbackText = runCatching { readTextFromUri(context, uri) }.getOrDefault("")
                    if (fallbackText.isNotBlank() && isMostlyReadableText(fallbackText)) {
                        val trimmed = fallbackText.take(MAX_TEXT_CHARS_PER_FILE)
                        sources.add(
                            ExtractedSourceChunk(
                                displayName = name,
                                kind = DropMediaKind.CSV_OR_TEXT_FILE,
                                extractedText = trimmed,
                                pageOrFrameCount = 1
                            )
                        )
                        textSections.add("[Source: File \"$name\"]\n$trimmed")
                    } else {
                        val ocr = runCatching { OnDeviceReceiptOcr.recognizeFromUri(context, uri) }.getOrNull()
                        if (ocr != null) {
                            sources.add(
                                ExtractedSourceChunk(
                                    displayName = name,
                                    kind = DropMediaKind.SCREENSHOT_OR_PHOTO,
                                    extractedText = ocr.extractedText,
                                    pageOrFrameCount = 1
                                )
                            )
                            if (bitmaps.size < MAX_TOTAL_BITMAPS) {
                                bitmaps.add(scaleBitmap(ocr.scaledBitmap, maxDim = 1024))
                            }
                            textSections.add("[Source: Image \"$name\"]\n${ocr.extractedText}")
                        }
                    }
                }
            }
        }

        val combined = textSections.joinToString("\n\n").take(MAX_COMBINED_TEXT_CHARS)
        if (combined.isBlank() && bitmaps.isEmpty()) {
            throw IllegalArgumentException(
                "Couldn't read any financial text or images from that file. Try a screenshot, screen recording, PDF, or CSV."
            )
        }
        UniversalDropPayload(
            sources = sources,
            combinedText = combined,
            visualBitmaps = bitmaps.take(MAX_TOTAL_BITMAPS)
        )
    }

    suspend fun extractFromBitmap(
        bitmap: Bitmap,
        displayName: String = "Camera Snap",
        onStepUpdate: (String) -> Unit = {}
    ): UniversalDropPayload = withContext(Dispatchers.IO) {
        onStepUpdate("Reading photo text privately on-device...")
        val ocr = OnDeviceReceiptOcr.recognizeFromBitmap(bitmap)
        val scaled = scaleBitmap(ocr.scaledBitmap, maxDim = 1024)
        val chunk = ExtractedSourceChunk(
            displayName = displayName,
            kind = DropMediaKind.SCREENSHOT_OR_PHOTO,
            extractedText = ocr.extractedText,
            pageOrFrameCount = 1
        )
        val combined = if (ocr.extractedText.isNotBlank()) {
            "[Source: $displayName]\n${ocr.extractedText}"
        } else {
            "[Source: $displayName (attached visually)]"
        }
        UniversalDropPayload(
            sources = listOf(chunk),
            combinedText = combined,
            visualBitmaps = listOf(scaled)
        )
    }

    fun extractFromPlainText(rawText: String, displayName: String = "Pasted Note"): UniversalDropPayload {
        val clean = rawText.trim().take(MAX_TEXT_CHARS_PER_FILE)
        require(clean.isNotEmpty()) { "Paste or type a bank alert, receipt, or bill summary first." }
        return UniversalDropPayload(
            sources = listOf(
                ExtractedSourceChunk(
                    displayName = displayName,
                    kind = DropMediaKind.PASTED_TEXT,
                    extractedText = clean,
                    pageOrFrameCount = 1
                )
            ),
            combinedText = "[Source: $displayName]\n$clean",
            visualBitmaps = emptyList()
        )
    }

    private suspend fun extractFromVideo(
        context: Context,
        uri: Uri,
        displayName: String,
        remainingBitmapBudget: Int,
        onStepUpdate: (String) -> Unit
    ): Pair<ExtractedSourceChunk, List<Bitmap>> {
        val retriever = MediaMetadataRetriever()
        val chosenBitmaps = mutableListOf<Bitmap>()
        val frameOcrTexts = mutableListOf<String>()
        var sampledDistinctFrames = 0

        try {
            retriever.setDataSource(context, uri)
            val durationMs = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull()
                ?.coerceAtLeast(0L) ?: 0L

            // Sample up to 10 candidate timestamps across the video so scrolling screen recordings
            // capture each screen, then deduplicate visually similar frames down to MAX_VIDEO_KEYFRAMES.
            val candidateCount = when {
                durationMs <= 1_500L -> 2
                durationMs <= 6_000L -> 5
                durationMs <= 20_000L -> 8
                else -> 11
            }
            val timestampsUs = if (durationMs <= 500L) {
                listOf(0L)
            } else {
                (0 until candidateCount).map { i ->
                    val frac = (i + 0.35) / candidateCount.toDouble()
                    (durationMs * frac * 1000.0).toLong().coerceIn(0L, durationMs * 1000L)
                }.distinct()
            }

            var lastThumb: Bitmap? = null
            var lastOcrNorm = ""

            for ((idx, timeUs) in timestampsUs.withIndex()) {
                coroutineContext.ensureActive()
                if (sampledDistinctFrames >= MAX_VIDEO_KEYFRAMES) break
                val rawFrame = runCatching {
                    retriever.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                }.getOrNull() ?: continue

                val thumb = scaleBitmap(rawFrame, maxDim = 48)
                val isDuplicateFrame = lastThumb != null && isVisuallySimilar(lastThumb, thumb)
                if (isDuplicateFrame) {
                    if (rawFrame !== thumb) rawFrame.recycle()
                    thumb.recycle()
                    continue
                }

                lastThumb?.recycle()
                lastThumb = thumb

                sampledDistinctFrames++
                onStepUpdate("Reading screen recording frame $sampledDistinctFrames...")
                val scaled = scaleBitmap(rawFrame, maxDim = 1024)
                if (rawFrame !== scaled) rawFrame.recycle()

                val ocr = runCatching { OnDeviceReceiptOcr.recognizeFromBitmap(scaled) }.getOrNull()
                val frameText = ocr?.extractedText.orEmpty()
                val normalized = frameText.lowercase().replace(Regex("\\s+"), " ").trim()
                if (frameText.isNotBlank() && normalized != lastOcrNorm) {
                    lastOcrNorm = normalized
                    val sec = timeUs / 1_000_000L
                    frameOcrTexts.add("--- Frame $sampledDistinctFrames (${sec}s) ---\n$frameText")
                }

                if (chosenBitmaps.size < remainingBitmapBudget) {
                    chosenBitmaps.add(scaled)
                } else {
                    scaled.recycle()
                }
            }
            lastThumb?.recycle()
        } catch (e: Exception) {
            Log.w(TAG, "Video keyframe extraction failed for $displayName", e)
        } finally {
            try { retriever.release() } catch (_: Exception) {}
        }

        val combinedOcr = frameOcrTexts.joinToString("\n\n").take(MAX_TEXT_CHARS_PER_FILE)
        return ExtractedSourceChunk(
            displayName = displayName,
            kind = DropMediaKind.SCREEN_RECORDING,
            extractedText = combinedOcr,
            pageOrFrameCount = max(sampledDistinctFrames, chosenBitmaps.size)
        ) to chosenBitmaps
    }

    private suspend fun extractFromPdf(
        context: Context,
        uri: Uri,
        displayName: String,
        remainingBitmapBudget: Int
    ): Pair<ExtractedSourceChunk, List<Bitmap>> {
        val pageBitmaps = mutableListOf<Bitmap>()
        val pageTexts = mutableListOf<String>()
        var renderedPages = 0

        val pfd = context.contentResolver.openFileDescriptor(uri, "r")
            ?: throw IllegalArgumentException("Couldn't open PDF \"$displayName\".")

        pfd.use { descriptor ->
            PdfRenderer(descriptor).use { renderer ->
                val pagesToRead = renderer.pageCount.coerceAtMost(MAX_PDF_PAGES)
                for (i in 0 until pagesToRead) {
                    coroutineContext.ensureActive()
                    renderer.openPage(i).use { page ->
                        // Render at crisp resolution (~1150px wide) on white canvas for accurate OCR + Vision
                        val targetWidth = 1150
                        val scaleFactor = targetWidth.toFloat() / page.width.coerceAtLeast(1).toFloat()
                        val targetHeight = (page.height * scaleFactor).toInt().coerceIn(200, 1800)
                        val bmp = createBitmap(targetWidth, targetHeight, Bitmap.Config.ARGB_8888)
                        val canvas = Canvas(bmp)
                        canvas.drawColor(Color.WHITE)
                        page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)

                        renderedPages++
                        val ocr = runCatching { OnDeviceReceiptOcr.recognizeFromBitmap(bmp) }.getOrNull()
                        val text = ocr?.extractedText.orEmpty()
                        if (text.isNotBlank()) {
                            pageTexts.add("--- Page ${i + 1} ---\n$text")
                        }
                        if (pageBitmaps.size < remainingBitmapBudget) {
                            pageBitmaps.add(scaleBitmap(bmp, maxDim = 1024))
                        }
                        bmp.recycle()
                    }
                }
            }
        }

        val combinedText = pageTexts.joinToString("\n\n").take(MAX_TEXT_CHARS_PER_FILE)
        return ExtractedSourceChunk(
            displayName = displayName,
            kind = DropMediaKind.PDF_DOCUMENT,
            extractedText = combinedText,
            pageOrFrameCount = renderedPages
        ) to pageBitmaps
    }

    private fun readTextFromUri(context: Context, uri: Uri): String {
        val sb = StringBuilder()
        context.contentResolver.openInputStream(uri)?.use { stream ->
            BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { reader ->
                val buf = CharArray(4096)
                while (sb.length < MAX_TEXT_CHARS_PER_FILE) {
                    val read = reader.read(buf)
                    if (read <= 0) break
                    sb.append(buf, 0, read)
                }
            }
        }
        return sb.toString().trim()
    }

    internal fun queryDisplayName(context: Context, uri: Uri): String? {
        return runCatching {
            context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) cursor.getString(idx) else null
                    } else null
                }
        }.getOrNull()?.takeIf { it.isNotBlank() }
    }

    private fun resolveMimeType(context: Context, uri: Uri, name: String): String {
        val fromResolver = runCatching { context.contentResolver.getType(uri) }.getOrNull().orEmpty().lowercase()
        if (fromResolver.isNotBlank() && fromResolver != "application/octet-stream") {
            return fromResolver
        }
        val lower = name.lowercase()
        return when {
            lower.endsWith(".pdf") -> "application/pdf"
            lower.endsWith(".csv") -> "text/csv"
            lower.endsWith(".tsv") || lower.endsWith(".txt") || lower.endsWith(".ofx") || lower.endsWith(".qif") -> "text/plain"
            lower.endsWith(".mp4") || lower.endsWith(".mkv") || lower.endsWith(".webm") || lower.endsWith(".mov") -> "video/mp4"
            lower.endsWith(".png") || lower.endsWith(".jpg") || lower.endsWith(".jpeg") || lower.endsWith(".webp") || lower.endsWith(".heic") -> "image/jpeg"
            else -> fromResolver
        }
    }

    private fun isTextOrSpreadsheet(mime: String, name: String): Boolean {
        val lower = name.lowercase()
        return mime.startsWith("text/") ||
            mime.contains("csv") ||
            mime.contains("excel") ||
            mime.contains("spreadsheet") ||
            lower.endsWith(".csv") ||
            lower.endsWith(".tsv") ||
            lower.endsWith(".txt") ||
            lower.endsWith(".ofx") ||
            lower.endsWith(".qif")
    }

    private fun isImageExtension(name: String): Boolean {
        val lower = name.lowercase()
        return lower.endsWith(".png") ||
            lower.endsWith(".jpg") ||
            lower.endsWith(".jpeg") ||
            lower.endsWith(".webp") ||
            lower.endsWith(".heic")
    }

    private fun isMostlyReadableText(sample: String): Boolean {
        val preview = sample.take(400)
        if (preview.isEmpty()) return false
        val printable = preview.count { it == '\n' || it == '\r' || it == '\t' || it.code in 32..126 }
        return printable.toFloat() / preview.length.toFloat() > 0.85f
    }

    private fun isVisuallySimilar(a: Bitmap, b: Bitmap): Boolean {
        val w = minOf(a.width, b.width)
        val h = minOf(a.height, b.height)
        if (w <= 0 || h <= 0) return false
        var totalDiff = 0L
        var samples = 0
        val stepX = max(1, w / 16)
        val stepY = max(1, h / 16)
        var y = 0
        while (y < h) {
            var x = 0
            while (x < w) {
                val p1 = a[x, y]
                val p2 = b[x, y]
                val dr = abs(Color.red(p1) - Color.red(p2))
                val dg = abs(Color.green(p1) - Color.green(p2))
                val db = abs(Color.blue(p1) - Color.blue(p2))
                totalDiff += (dr + dg + db)
                samples++
                x += stepX
            }
            y += stepY
        }
        if (samples == 0) return false
        val avgChannelDiff = totalDiff.toFloat() / (samples * 3f)
        return avgChannelDiff < 8.5f
    }

    private fun scaleBitmap(bitmap: Bitmap, maxDim: Int): Bitmap {
        val w = bitmap.width
        val h = bitmap.height
        val longest = max(w, h)
        if (longest <= maxDim) {
            // Always return an independently owned copy. Video/PDF pipelines recycle their
            // source frames immediately after scaling, so reusing the source object here can
            // leave retained visual frames pointing at recycled bitmaps.
            return createBitmap(w, h, Bitmap.Config.ARGB_8888).also { copy ->
                Canvas(copy).drawBitmap(bitmap, 0f, 0f, null)
            }
        }
        val ratio = maxDim.toFloat() / longest.toFloat()
        val newW = (w * ratio).toInt().coerceAtLeast(1)
        val newH = (h * ratio).toInt().coerceAtLeast(1)
        return bitmap.scale(newW, newH)
    }
}
