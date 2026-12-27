package com.example.ai

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.core.graphics.scale
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlin.math.max

data class OnDeviceOcrResult(
    val extractedText: String,
    val scaledBitmap: Bitmap
)

/**
 * 100% On-Device receipt text extraction powered by Google ML Kit Text Recognition.
 * Runs privately and offline on every Android device (API 21+) before optional structured parsing.
 */
object OnDeviceReceiptOcr {

    suspend fun recognizeFromUri(context: Context, uri: Uri): OnDeviceOcrResult = withContext(Dispatchers.IO) {
        val bitmap = decodeScaledBitmap(context, uri, maxDim = 1280)
            ?: throw IllegalArgumentException("Couldn't open that receipt image. Please try another photo.")
        recognizeFromBitmap(bitmap)
    }

    suspend fun recognizeFromBitmap(bitmap: Bitmap): OnDeviceOcrResult = withContext(Dispatchers.IO) {
        val scaled = scaleBitmapIfNeeded(bitmap, maxDim = 1280)
        val inputImage = InputImage.fromBitmap(scaled, 0)
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        try {
            val visionText = recognizer.process(inputImage).await()
            OnDeviceOcrResult(
                extractedText = visionText.text.trim(),
                scaledBitmap = scaled
            )
        } finally {
            recognizer.close()
        }
    }

    private fun decodeScaledBitmap(context: Context, uri: Uri, maxDim: Int): Bitmap? {
        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(uri)?.use { stream ->
            BitmapFactory.decodeStream(stream, null, boundsOpts)
        }
        val origW = boundsOpts.outWidth
        val origH = boundsOpts.outHeight
        if (origW <= 0 || origH <= 0) return null

        var sampleSize = 1
        while (max(origW / sampleSize, origH / sampleSize) > maxDim * 2) {
            sampleSize *= 2
        }
        val decodeOpts = BitmapFactory.Options().apply { inSampleSize = sampleSize }
        val decoded = context.contentResolver.openInputStream(uri)?.use { stream ->
            BitmapFactory.decodeStream(stream, null, decodeOpts)
        } ?: return null

        return scaleBitmapIfNeeded(decoded, maxDim).also { scaled ->
            if (scaled !== decoded) decoded.recycle()
        }
    }

    private fun scaleBitmapIfNeeded(bitmap: Bitmap, maxDim: Int): Bitmap {
        val w = bitmap.width
        val h = bitmap.height
        val longest = max(w, h)
        if (longest <= maxDim) return bitmap
        val ratio = maxDim.toFloat() / longest.toFloat()
        val newW = (w * ratio).toInt().coerceAtLeast(1)
        val newH = (h * ratio).toInt().coerceAtLeast(1)
        return bitmap.scale(newW, newH)
    }
}
