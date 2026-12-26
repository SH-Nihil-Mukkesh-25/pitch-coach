package com.pitchcoachai.app

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.media.MediaPlayer
import android.net.Uri
import android.provider.OpenableColumns
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.Locale
import java.util.zip.ZipInputStream
import kotlin.concurrent.thread

/** Opens a PDF, speaks a sentence and plays a recording with what Android already has, so no plugins are needed. */
class MainActivity : FlutterActivity() {
    private var picking: MethodChannel.Result? = null
    private var speaking: MethodChannel.Result? = null
    private var voice: TextToSpeech? = null
    private var player: MediaPlayer? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pitch_coach").setMethodCallHandler { call, result ->
            when (call.method) {
                "pickDeck" -> {
                    picking?.success(null)
                    picking = result
                    startActivityForResult(
                        Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/pdf"),
                        PICK,
                    )
                }
                "pickResume" -> {
                    picking?.success(null)
                    picking = result
                    startActivityForResult(
                        Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("*/*")
                            .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/pdf", WORD, "text/plain")),
                        PICK_RESUME,
                    )
                }
                "speak" -> say(call.arguments as String, result)
                "hush" -> { voice?.stop(); spoken(); result.success(null) }
                "play" -> {
                    stopPlayer()
                    try {
                        player = MediaPlayer().apply {
                            setDataSource(call.argument<String>("path")!!)
                            prepare()
                            seekTo(call.argument<Int>("from") ?: 0)
                            setOnCompletionListener { stopPlayer() }
                            start()
                        }
                        result.success(null)
                    } catch (e: Exception) {
                        stopPlayer()
                        result.error("play", "The recording could not be played.", null)
                    }
                }
                "stop" -> { stopPlayer(); result.success(null) }
                "position" -> result.success(player?.currentPosition)
                "awake" -> {
                    if (call.arguments as Boolean) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun stopPlayer() {
        player?.release()
        player = null
    }

    private fun spoken() {
        speaking?.success(null)
        speaking = null
    }

    private fun say(text: String, result: MethodChannel.Result) {
        spoken()
        speaking = result
        val ready = voice
        if (ready != null) {
            if (ready.speak(text, TextToSpeech.QUEUE_FLUSH, null, "judge") != TextToSpeech.SUCCESS) spoken()
            return
        }
        voice = TextToSpeech(this) { status ->
            // The callback can arrive on another thread.
            runOnUiThread {
                val v = voice
                if (status != TextToSpeech.SUCCESS || v == null) {
                    spoken()
                } else {
                    v.language = Locale.US
                    v.setSpeechRate(1.05f)
                    v.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                        override fun onStart(id: String?) {}
                        override fun onDone(id: String?) { runOnUiThread { spoken() } }
                        @Deprecated("Deprecated in Java")
                        override fun onError(id: String?) { runOnUiThread { spoken() } }
                    })
                    if (v.speak(text, TextToSpeech.QUEUE_FLUSH, null, "judge") != TextToSpeech.SUCCESS) spoken()
                }
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != PICK && requestCode != PICK_RESUME) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val answer = picking ?: return
        picking = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            answer.success(null)
            return
        }
        if (requestCode == PICK_RESUME) {
            thread {
                try {
                    val read = resume(uri)
                    runOnUiThread { answer.success(read) }
                } catch (e: Exception) {
                    runOnUiThread { answer.error("resume", "That file could not be read. Try a PDF, or paste the text instead.", null) }
                }
            }
            return
        }
        thread {
            try {
                val deck = mapOf("name" to nameOf(uri), "slides" to pages(uri))
                runOnUiThread { answer.success(deck) }
            } catch (e: TooLong) {
                runOnUiThread { answer.error("deck", "That deck has ${e.pages} slides. $MAX_SLIDES is the most this can review.", null) }
            } catch (e: Exception) {
                runOnUiThread { answer.error("deck", "That does not open as a PDF. In PowerPoint or Google Slides, use Download as PDF.", null) }
            }
        }
    }

    private class TooLong(val pages: Int) : Exception()

    private fun nameOf(uri: Uri): String =
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) it.getString(0)?.removeSuffix(".pdf") else null
        } ?: "Your slides"

    /** Word and text files give their words. A PDF gives pictures of its pages, because Android cannot read its text. */
    private fun resume(uri: Uri): Map<String, Any> {
        val name = nameOf(uri)
        return when (contentResolver.getType(uri)) {
            WORD -> mapOf("name" to name, "text" to word(uri))
            "text/plain" -> mapOf("name" to name, "text" to contentResolver.openInputStream(uri)!!.use { it.readBytes().decodeToString() })
            else -> mapOf("name" to name, "pages" to pages(uri, 1500f, 4))
        }
    }

    /** A .docx is a zip file with one XML file inside that holds the words. */
    private fun word(uri: Uri): String {
        ZipInputStream(contentResolver.openInputStream(uri)!!).use { zip ->
            var entry = zip.nextEntry
            while (entry != null) {
                if (entry.name == "word/document.xml") {
                    return zip.readBytes().decodeToString()
                        .replace("</w:p>", "\n").replace(Regex("<w:(tab|br)\\b[^>]*/>"), " ").replace(Regex("<[^>]+>"), "")
                        .replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&apos;", "'").replace("&amp;", "&")
                }
                entry = zip.nextEntry
            }
        }
        throw IllegalArgumentException("no words")
    }

    /** With [first], only that many pages are drawn. Without it, a long deck is refused. */
    private fun pages(uri: Uri, side: Float = 960f, first: Int? = null): List<ByteArray> =
        contentResolver.openFileDescriptor(uri, "r")!!.use { file ->
            PdfRenderer(file).use { pdf ->
                if (first == null && pdf.pageCount > MAX_SLIDES) throw TooLong(pdf.pageCount)
                (0 until minOf(pdf.pageCount, first ?: pdf.pageCount)).map { i ->
                    pdf.openPage(i).use { page ->
                        val scale = side / maxOf(page.width, page.height)
                        val bitmap = Bitmap.createBitmap((page.width * scale).toInt(), (page.height * scale).toInt(), Bitmap.Config.ARGB_8888)
                        bitmap.eraseColor(Color.WHITE)
                        page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                        ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.JPEG, 80, it); bitmap.recycle() }.toByteArray()
                    }
                }
            }
        }

    override fun onDestroy() {
        voice?.shutdown()
        stopPlayer()
        super.onDestroy()
    }

    private companion object {
        const val PICK = 71
        const val PICK_RESUME = 72
        const val WORD = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        const val MAX_SLIDES = 20
    }
}
