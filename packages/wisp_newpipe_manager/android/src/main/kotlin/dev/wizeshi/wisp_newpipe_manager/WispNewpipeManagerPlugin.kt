package dev.wizeshi.wisp_newpipe_manager

import androidx.annotation.NonNull
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.internal.http.HttpMethod
import org.schabi.newpipe.extractor.MediaFormat
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.stream.StreamInfo
import java.util.concurrent.TimeUnit

private class OkHttpDownloader : Downloader() {
    companion object {
        private const val USER_AGENT =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"
    }

    private val client: OkHttpClient = OkHttpClient.Builder()
        .readTimeout(30, TimeUnit.SECONDS)
        .connectTimeout(15, TimeUnit.SECONDS)
        .build()

    override fun execute(request: Request): Response {
        val httpMethod = request.httpMethod()
        val url = request.url()
        val headers = request.headers()
        val dataToSend = request.dataToSend()

        val requestBody = when {
            dataToSend != null -> dataToSend.toRequestBody(null)
            HttpMethod.requiresRequestBody(httpMethod) -> ByteArray(0).toRequestBody(null)
            else -> null
        }

        val requestBuilder = okhttp3.Request.Builder()
            .method(httpMethod, requestBody)
            .url(url)
            .addHeader("User-Agent", USER_AGENT)

        for ((headerName, headerValueList) in headers) {
            requestBuilder.removeHeader(headerName)
            for (headerValue in headerValueList) {
                requestBuilder.addHeader(headerName, headerValue)
            }
        }

        client.newCall(requestBuilder.build()).execute().use { response ->
            if (response.code == 429) {
                throw ReCaptchaException("reCaptcha Challenge requested", url)
            }
            val responseBodyToReturn = response.body?.string()
            val latestUrl = response.request.url.toString()
            return Response(
                response.code,
                response.message,
                response.headers.toMultimap(),
                responseBodyToReturn,
                latestUrl,
            )
        }
    }
}

/** WispNewpipeManagerPlugin */
class WispNewpipeManagerPlugin : FlutterPlugin, MethodCallHandler {
    companion object {
        private const val CHANNEL_NAME = "dev.wizeshi.wisp/newpipe_android"
        private val initLock = Any()

        @Volatile
        private var initialized = false

        private fun ensureInitialized() {
            if (initialized) return
            synchronized(initLock) {
                if (!initialized) {
                    NewPipe.init(OkHttpDownloader())
                    initialized = true
                }
            }
        }
    }

    private lateinit var channel: MethodChannel
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    override fun onAttachedToEngine(@NonNull flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, CHANNEL_NAME)
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        scope.cancel()
    }

    override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: Result) {
        when (call.method) {
            "getStreamUrl" -> {
                val videoId = call.argument<String>("videoId")
                if (videoId.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENT", "videoId must not be blank", null)
                    return
                }

                scope.launch {
                    try {
                        val bestUrl = withContext(Dispatchers.IO) {
                            ensureInitialized()
                            val streamInfo = StreamInfo.getInfo(
                                ServiceList.YouTube,
                                "https://www.youtube.com/watch?v=$videoId",
                            )
                            val validStreams = streamInfo.audioStreams
                                .filter { it.isUrl && it.content.isNotBlank() }
                                .sortedByDescending { it.averageBitrate }

                            val bestAac = validStreams.firstOrNull { stream ->
                                stream.format == MediaFormat.M4A ||
                                    stream.format?.mimeType?.contains("mp4", ignoreCase = true) == true ||
                                    stream.format?.mimeType?.contains("aac", ignoreCase = true) == true
                            }
                            (bestAac ?: validStreams.firstOrNull())?.content
                        }

                        if (!bestUrl.isNullOrBlank()) {
                            result.success(bestUrl)
                        } else {
                            result.error(
                                "NO_AUDIO_STREAMS",
                                "No audio streams available for $videoId",
                                null,
                            )
                        }
                    } catch (e: Exception) {
                        result.error(
                            "EXTRACTION_FAILED",
                            e.message ?: e.toString(),
                            null,
                        )
                    }
                }
            }

            "getEngineInfo" -> {
                result.success(
                    mapOf(
                        "bundled" to true,
                        "version" to BuildConfig.NEWPIPE_VERSION,
                        "platform" to "android",
                    ),
                )
            }

            else -> result.notImplemented()
        }
    }
}
