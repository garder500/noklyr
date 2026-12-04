package com.noklyr.noklyr

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import android.net.Uri
import com.google.android.gms.tasks.Task
import com.google.mlkit.nl.entityextraction.DateTimeEntity
import com.google.mlkit.nl.entityextraction.Entity
import com.google.mlkit.nl.entityextraction.EntityExtraction
import com.google.mlkit.nl.entityextraction.EntityExtractionParams
import com.google.mlkit.nl.entityextraction.EntityExtractorOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine

/**
 * On-device ML Kit Vision & NLP utilities (100% local on Android):
 * - OCR (Text Recognition)
 * - QR & Barcode Scanning
 * - Entity Extraction (dates, URLs, emails, phone numbers, IBANs, addresses)
 * - QR Code PNG generation (ZXing)
 */
class MlKitNativeBridge(private val context: Context) {

    suspend fun ocrFromFile(filePath: String): Map<String, Any?> {
        val file = File(filePath)
        val image = InputImage.fromFilePath(context, Uri.fromFile(file))
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        try {
            val visionText = recognizer.process(image).awaitTask()
            val blocks = visionText.textBlocks.map { it.text }
            return mapOf(
                "text" to visionText.text,
                "blocks" to blocks,
            )
        } finally {
            recognizer.close()
        }
    }

    suspend fun scanBarcodeFromFile(filePath: String): List<Map<String, Any?>> {
        val file = File(filePath)
        val image = InputImage.fromFilePath(context, Uri.fromFile(file))
        val scanner = BarcodeScanning.getClient()
        try {
            val barcodes = scanner.process(image).awaitTask()
            return barcodes.mapNotNull { b ->
                val raw = b.rawValue ?: b.displayValue ?: return@mapNotNull null
                mapOf(
                    "rawValue" to raw,
                    "displayValue" to (b.displayValue ?: raw),
                    "format" to b.format,
                    "valueType" to b.valueType,
                )
            }
        } finally {
            scanner.close()
        }
    }

    suspend fun extractEntities(text: String): List<Map<String, Any?>> {
        val extractor = EntityExtraction.getClient(
            EntityExtractorOptions.Builder(EntityExtractorOptions.ENGLISH).build(),
        )
        try {
            extractor.downloadModelIfNeeded().awaitTask()
            val params = EntityExtractionParams.Builder(text).build()
            val annotations = extractor.annotate(params).awaitTask()
            val results = mutableListOf<Map<String, Any?>>()
            for (ann in annotations) {
                for (entity in ann.entities) {
                    val typeName = when (entity.type) {
                        Entity.TYPE_DATE_TIME -> "date_time"
                        Entity.TYPE_URL -> "url"
                        Entity.TYPE_EMAIL -> "email"
                        Entity.TYPE_PHONE -> "phone"
                        Entity.TYPE_ADDRESS -> "address"
                        Entity.TYPE_IBAN -> "iban"
                        Entity.TYPE_MONEY -> "money"
                        Entity.TYPE_FLIGHT_NUMBER -> "flight"
                        Entity.TYPE_TRACKING_NUMBER -> "tracking"
                        Entity.TYPE_PAYMENT_CARD -> "payment_card"
                        else -> "entity"
                    }
                    val ts = (entity as? DateTimeEntity)?.timestampMillis
                    results.add(
                        mapOf(
                            "type" to typeName,
                            "text" to ann.annotatedText,
                            "timestampMs" to ts,
                        ),
                    )
                }
            }
            return results
        } finally {
            extractor.close()
        }
    }

    fun generateQrPng(content: String, size: Int = 512): ByteArray {
        val clamped = size.coerceIn(128, 1024)
        val hints = mapOf(EncodeHintType.MARGIN to 1)
        val bitMatrix = QRCodeWriter().encode(content, BarcodeFormat.QR_CODE, clamped, clamped, hints)
        val bmp = Bitmap.createBitmap(clamped, clamped, Bitmap.Config.ARGB_8888)
        for (x in 0 until clamped) {
            for (y in 0 until clamped) {
                bmp.setPixel(x, y, if (bitMatrix.get(x, y)) Color.BLACK else Color.WHITE)
            }
        }
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        bmp.recycle()
        return out.toByteArray()
    }

    private suspend fun <T> Task<T>.awaitTask(): T =
        suspendCancellableCoroutine { cont ->
            addOnSuccessListener { v -> if (cont.isActive) cont.resume(v) }
            addOnFailureListener { e -> if (cont.isActive) cont.resumeWithException(e) }
            addOnCanceledListener { if (cont.isActive) cont.cancel() }
        }
}
