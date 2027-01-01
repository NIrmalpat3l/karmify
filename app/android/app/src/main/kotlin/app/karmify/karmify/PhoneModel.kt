package app.karmify.karmify

import com.google.mlkit.genai.common.DownloadStatus
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.common.GenAiException
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.GenerativeModel
import com.google.mlkit.genai.prompt.TextPart
import com.google.mlkit.genai.prompt.generateContentRequest
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * karmify/ai: Gemini Nano, the AI model built into newer phones. It runs on the
 * phone, so payments aren't sent anywhere. Phones without it answer "none" and
 * Karmify goes by your past payments alone.
 */
class PhoneModel(messenger: BinaryMessenger) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private var model: GenerativeModel? = null
    private val channel = MethodChannel(messenger, "karmify/ai")

    private fun model() = model ?: Generation.getClient().also { model = it }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> scope.launch { result.success(status()) }
                "download" -> scope.launch { result.success(download()) }
                "ask" -> scope.launch { ask(call.argument<String>("prompt") ?: "", call.argument<Int>("tokens") ?: 64, result) }
                else -> result.notImplemented()
            }
        }
    }

    private suspend fun status(): String = try {
        when (model().checkStatus()) {
            FeatureStatus.AVAILABLE -> "ready"
            FeatureStatus.DOWNLOADABLE -> "download"
            FeatureStatus.DOWNLOADING -> "downloading"
            else -> "none"
        }
    } catch (e: CancellationException) { throw e } catch (e: Throwable) { "none" }

    /** True once the model is there. Android keeps one copy for all apps. */
    private suspend fun download(): Boolean = try {
        var done = false
        model().download().collect {
            when (it) {
                is DownloadStatus.DownloadProgress -> channel.invokeMethod("progress", it.totalBytesDownloaded)
                DownloadStatus.DownloadCompleted -> done = true
                else -> {}
            }
        }
        done
    } catch (e: CancellationException) { throw e } catch (e: Throwable) { false }

    private suspend fun ask(prompt: String, tokens: Int, result: MethodChannel.Result) {
        try {
            val r = model().generateContent(generateContentRequest(TextPart(prompt)) {
                temperature = 0f
                topK = 1
                candidateCount = 1
                maxOutputTokens = tokens
            })
            result.success(r.candidates.firstOrNull()?.text)
        } catch (e: CancellationException) {
            throw e
        } catch (e: GenAiException) {
            result.error("AI", "${e.errorCode}", null)
        } catch (e: Throwable) {
            result.error("AI", e.javaClass.simpleName, null)
        }
    }

    fun close() {
        scope.cancel()
        channel.setMethodCallHandler(null)
        try { model?.close() } catch (e: Throwable) {}
        model = null
    }
}
