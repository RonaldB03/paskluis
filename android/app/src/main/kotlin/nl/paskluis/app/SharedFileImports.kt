package nl.paskluis.app

import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.ImageDecoder
import android.graphics.pdf.PdfRenderer
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.Process
import android.provider.OpenableColumns
import android.util.AtomicFile
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.barcode.BarcodeScanner
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

internal object SharedFileImports {
    private const val maxFiles = 12
    private const val maxPages = 48
    private const val maxBytes = 48L * 1024 * 1024
    private const val imageEdge = 2400
    private val worker = Executors.newSingleThreadExecutor()
    private val jobId = Regex("^[0-9a-fA-F-]{36}$")
    private val datePattern = Regex(
        """\b(?:20\d{2}-\d{2}-\d{2}|\d{1,2}[-./]\d{1,2}[-./]20\d{2}|\d{1,2}\s+(?:jan(?:uari|uary)?|feb(?:ruari|ruary)?|maart|march|apr(?:il)?|mei|may|jun(?:i|e)?|jul(?:i|y)?|aug(?:ustus|ust)?|sep(?:t(?:ember)?)?|okt(?:ober)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?\s+20\d{2})\b""",
        RegexOption.IGNORE_CASE,
    )
    private val seatPattern = Regex(
        """\b(?:stoel|seat|plaats)\s*[:#]?\s*[A-Z]?\d{1,4}[A-Z]?\b""",
        RegexOption.IGNORE_CASE,
    )
    private val genericLine = Regex(
        """\b(?:tickets?|e-ticket|pdf|order|bestelling|bestelnummer|reservation|reservering|barcode|qr-code|stoel|seat|ingang)\b|^(?:concert|evenement|event)$""",
        RegexOption.IGNORE_CASE,
    )

    private fun inbox(context: Context) = File(context.noBackupFilesDir, "shared-import")

    fun pending(context: Context): List<String> = inbox(context).listFiles()
        .orEmpty()
        .filter { it.extension == "json" && jobId.matches(it.nameWithoutExtension) }
        .sortedBy { it.lastModified() }
        .mapNotNull { runCatching { it.readText() }.getOrNull() }

    fun remove(context: Context, id: String): Boolean {
        if (!jobId.matches(id)) return false
        val file = File(inbox(context), "$id.json")
        AtomicFile(file).delete()
        return !file.exists()
    }

    @Suppress("DEPRECATION")
    fun accept(context: Context, intent: Intent, onReady: () -> Unit): Boolean {
        if (intent.action != Intent.ACTION_SEND && intent.action != Intent.ACTION_SEND_MULTIPLE) {
            return false
        }
        val uris = linkedSetOf<Uri>()
        try {
            intent.clipData?.let { clip ->
                for (index in 0 until minOf(clip.itemCount, maxFiles + 1)) {
                    clip.getItemAt(index).uri?.let(uris::add)
                }
            }
            if (intent.action == Intent.ACTION_SEND_MULTIPLE) {
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
                    .orEmpty().take(maxFiles + 1).forEach(uris::add)
            } else {
                intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)?.let(uris::add)
            }
        } catch (_: RuntimeException) {
            // A malformed share payload must not crash app startup.
        }
        val type = intent.type
        worker.execute {
            val id = UUID.randomUUID().toString()
            val draft = try {
                analyze(context, id, uris.toList(), type)
            } catch (_: Exception) {
                JSONObject().put("id", id).put("readFailed", true)
            }
            runCatching { write(context, id, draft) }
            onReady()
        }
        return true
    }

    private fun write(context: Context, id: String, data: JSONObject) {
        val folder = inbox(context)
        folder.mkdirs()
        val file = AtomicFile(File(folder, "$id.json"))
        val stream = file.startWrite()
        try {
            stream.write(data.toString().toByteArray(Charsets.UTF_8))
            file.finishWrite(stream)
        } catch (error: Exception) {
            file.failWrite(stream)
            throw error
        }
    }

    private class Draft {
        val codes = linkedMapOf<Pair<String, String>, JSONObject>()
        var fileName = ""
        var name = ""
        var date = ""
        var pages = 0
        var incomplete = false
    }

    private fun analyze(context: Context, id: String, uris: List<Uri>, intentType: String?): JSONObject {
        val draft = Draft()
        draft.incomplete = uris.size > maxFiles
        val options = BarcodeScannerOptions.Builder()
            .setBarcodeFormats(
                Barcode.FORMAT_QR_CODE, Barcode.FORMAT_CODE_128, Barcode.FORMAT_CODE_39,
                Barcode.FORMAT_CODE_93, Barcode.FORMAT_CODABAR, Barcode.FORMAT_EAN_13,
                Barcode.FORMAT_EAN_8, Barcode.FORMAT_UPC_A, Barcode.FORMAT_UPC_E, Barcode.FORMAT_ITF,
            )
            .build()
        BarcodeScanning.getClient(options).use { scanner ->
            TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS).use { recognizer ->
                for (uri in uris.take(maxFiles)) {
                    if (draft.pages >= maxPages) {
                        draft.incomplete = true
                        break
                    }
                    try {
                        require(uri.scheme == "content")
                        require(context.checkUriPermission(
                            uri, Process.myPid(), Process.myUid(), Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        ) == PackageManager.PERMISSION_GRANTED)
                        val type = context.contentResolver.getType(uri) ?: intentType
                        val display = displayName(context, uri)
                        val isPdf = type == "application/pdf" ||
                            display.endsWith(".pdf", ignoreCase = true)
                        require(isPdf || type?.startsWith("image/") == true)
                        if (draft.fileName.isEmpty()) draft.fileName = display
                        val temporary = File.createTempFile("shared-import-", ".tmp", context.cacheDir)
                        try {
                            copy(context, uri, temporary)
                            if (isPdf) {
                                readPdf(temporary, scanner, recognizer, draft)
                            } else {
                                readImage(temporary, context, scanner, recognizer, draft)
                            }
                        } finally {
                            temporary.delete()
                        }
                    } catch (_: Exception) {
                        draft.incomplete = true
                    }
                }
            }
        }
        val title = draft.name.ifBlank { draft.fileName.substringBeforeLast('.') }
        return JSONObject()
            .put("id", id)
            .put("fileName", draft.fileName)
            .put("name", title)
            .put("date", draft.date)
            .put("codes", JSONArray(draft.codes.values.toList()))
            .put("incomplete", draft.incomplete)
            .put("readFailed", draft.pages == 0)
    }

    private fun displayName(context: Context, uri: Uri): String {
        return context.contentResolver.query(
            uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null,
        )?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0)?.take(120) else null
        }.orEmpty()
    }

    private fun copy(context: Context, uri: Uri, destination: File) {
        val stream = context.contentResolver.openInputStream(uri)
            ?: error("No readable share stream")
        stream.use { input ->
            destination.outputStream().use { output ->
                val buffer = ByteArray(32 * 1024)
                var total = 0L
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    total += count
                    require(total <= maxBytes)
                    output.write(buffer, 0, count)
                }
            }
        }
    }

    private fun readPdf(file: File, scanner: BarcodeScanner, recognizer: TextRecognizer, draft: Draft) {
        val descriptor = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
        val renderer = try {
            PdfRenderer(descriptor)
        } catch (error: Exception) {
            descriptor.close()
            throw error
        }
        renderer.use { pdf ->
            val count = minOf(pdf.pageCount, maxPages - draft.pages)
            if (count < pdf.pageCount) draft.incomplete = true
            for (index in 0 until count) {
                try {
                    pdf.openPage(index).use { page ->
                        val scale = imageEdge.toDouble() / max(page.width, page.height)
                        val bitmap = Bitmap.createBitmap(
                            max(1, (page.width * scale).roundToInt()),
                            max(1, (page.height * scale).roundToInt()),
                            Bitmap.Config.ARGB_8888,
                        )
                        try {
                            bitmap.eraseColor(Color.WHITE)
                            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            scan(InputImage.fromBitmap(bitmap, 0), index + 1, scanner, recognizer, draft)
                        } finally {
                            bitmap.recycle()
                        }
                    }
                } catch (_: Exception) {
                    draft.incomplete = true
                }
            }
        }
    }

    private fun readImage(
        file: File,
        context: Context,
        scanner: BarcodeScanner,
        recognizer: TextRecognizer,
        draft: Draft,
    ) {
        if (Build.VERSION.SDK_INT < 28) {
            val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(file.path, size)
            require(size.outWidth > 0 && size.outHeight > 0)
            require(size.outWidth.toLong() * size.outHeight <= 30_000_000)
            scan(InputImage.fromFilePath(context, Uri.fromFile(file)), 0, scanner, recognizer, draft)
            return
        }
        val bitmap = ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
            val scale = minOf(1.0, imageEdge.toDouble() / max(info.size.width, info.size.height))
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            decoder.setTargetSize(
                max(1, (info.size.width * scale).roundToInt()),
                max(1, (info.size.height * scale).roundToInt()),
            )
        }
        try {
            scan(InputImage.fromBitmap(bitmap, 0), 0, scanner, recognizer, draft)
        } finally {
            bitmap.recycle()
        }
    }

    private fun scan(
        image: InputImage,
        page: Int,
        scanner: BarcodeScanner,
        recognizer: TextRecognizer,
        draft: Draft,
    ) {
        val detected = Tasks.await(scanner.process(image))
            .sortedWith(compareBy({ it.boundingBox?.top ?: 0 }, { it.boundingBox?.left ?: 0 }))
        draft.pages++
        val text = runCatching {
            Tasks.await(recognizer.process(image)).text
        }.getOrDefault("")
        if (draft.date.isEmpty()) draft.date = datePattern.find(text)?.value.orEmpty()
        if (draft.name.isEmpty()) {
            draft.name = text.lineSequence().map(String::trim).firstOrNull {
                it.length in 3..65 && it.any(Char::isLetter) &&
                    !genericLine.containsMatchIn(it) && !datePattern.containsMatchIn(it)
            }.orEmpty()
        }
        val seat = if (detected.size == 1) seatPattern.find(text)?.value.orEmpty() else ""
        for (code in detected) {
            val value = code.rawValue?.takeIf { it.isNotBlank() } ?: continue
            val format = when (code.format) {
                Barcode.FORMAT_QR_CODE -> "qr"
                Barcode.FORMAT_EAN_13 -> "ean13"
                Barcode.FORMAT_EAN_8 -> "ean8"
                Barcode.FORMAT_UPC_A -> "upca"
                Barcode.FORMAT_UPC_E -> "upce"
                Barcode.FORMAT_CODE_39 -> "code39"
                Barcode.FORMAT_CODE_93 -> "code93"
                Barcode.FORMAT_CODABAR -> "codabar"
                Barcode.FORMAT_ITF -> "itf"
                else -> "code128"
            }
            draft.codes.putIfAbsent(
                format to value,
                JSONObject().put("value", value).put("format", format).put("page", page).put("seat", seat),
            )
        }
    }
}
