package dev.wizeshi.wisp_innertubex_manager

import android.content.Context
import android.util.Log
import androidx.annotation.NonNull
import com.metrolist.innertubex.InnerTube
import com.metrolist.innertubex.cipher.PlayerConfigRepository
import com.metrolist.innertubex.cipher.RemotePlayerConfigStore
import com.metrolist.innertubex.cipher.YouTubeCipherService
import com.metrolist.innertubex.extraction.AudioQuality
import com.metrolist.innertubex.extraction.ContentHints
import com.metrolist.innertubex.extraction.InnerTubeExtractor
import com.metrolist.innertubex.extraction.YtConfigParserImpl
import com.metrolist.innertubex.models.YouTubeClient
import com.metrolist.innertubex.models.YouTubeLocale
import com.metrolist.innertubex.models.response.AccountMenuResponse
import com.metrolist.innertubex.models.response.AccountsListResponse
import com.metrolist.innertubex.models.response.PlayerResponse
import java.util.Locale
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.ktor.client.*
import io.ktor.client.call.*
import io.ktor.client.engine.okhttp.*
import io.ktor.client.plugins.contentnegotiation.*
import io.ktor.client.statement.*
import io.ktor.serialization.kotlinx.json.*
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.*
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

/** WispInnertubexManagerPlugin */
class WispInnertubexManagerPlugin : FlutterPlugin, MethodCallHandler {
    companion object {
        private const val TAG = "WispInnertubexPlugin"

        init {
            try {
                System.setProperty("java.net.preferIPv6Addresses", "true")
            } catch (_: Exception) {}
        }
    }

    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    private var httpClientInitialized = false
    private val httpClient by lazy {
        httpClientInitialized = true
        HttpClient(OkHttp) {
            engine {
                config {
                    connectTimeout(15, TimeUnit.SECONDS)
                    readTimeout(30, TimeUnit.SECONDS)
                    callTimeout(45, TimeUnit.SECONDS)
                }
            }
            install(ContentNegotiation) {
                json(Json {
                    ignoreUnknownKeys = true
                    isLenient = true
                })
            }
        }
    }

    private var innerTubeInitialized = false
    private val innerTube by lazy {
        innerTubeInitialized = true
        InnerTube(httpClient).also {
            it.locale = resolveSafeYouTubeLocale()
        }
    }
    private val configStore by lazy {
        RemotePlayerConfigStore(httpClient, PlayerConfigRepository.disabled())
    }
    private var cipherServiceInitialized = false
    private val cipherService by lazy {
        cipherServiceInitialized = true
        YouTubeCipherService(httpClient, configStore)
    }
    private val extractor by lazy {
        InnerTubeExtractor(
            configParser = YtConfigParserImpl(
                httpClient = httpClient,
                innerTube = innerTube,
                remotePlayerConfigStore = configStore,
                cipherService = cipherService
            ),
            cipherService = cipherService,
            innerTube = innerTube,
        )
    }

    private val jsonParser = Json {
        ignoreUnknownKeys = true
        isLenient = true
    }

    private val sessionCookies = ConcurrentHashMap<String, String>()
    private var cachedDisplayName: String? = null

    private fun resolveSafeYouTubeLocale(): YouTubeLocale {
        val locale = Locale.getDefault()
        val rawGl = locale.country.uppercase(Locale.ROOT)
        val gl = if (rawGl.length == 2 && rawGl.all { it in 'A'..'Z' } && rawGl != "CN") rawGl else "US"
        val rawLang = locale.language.lowercase(Locale.ROOT)
        val hl = when {
            rawLang == "zh" && (gl == "TW" || gl == "HK") -> "zh-$gl"
            rawLang == "zh" -> "zh-TW"
            rawLang == "pt" && (gl == "BR" || gl == "PT") -> "pt-$gl"
            rawLang == "en" && (gl == "GB" || gl == "IN" || gl == "AU") -> "en-$gl"
            rawLang == "fr" && gl == "CA" -> "fr-CA"
            rawLang == "iw" -> "he"
            rawLang == "in" -> "id"
            rawLang.length in 2..3 && rawLang.all { it in 'a'..'z' } -> rawLang
            else -> "en"
        }
        Log.d(
            TAG,
            "Resolved YouTubeLocale(gl=$gl, hl=$hl) from system locale tag=${locale.toLanguageTag()} country=${locale.country}"
        )
        return YouTubeLocale(gl = gl, hl = hl)
    }

    private suspend fun fetchAccountDisplayName(): String? {
        try {
            var resp = innerTube.accountMenu(YouTubeClient.WEB_REMIX)
            var rawText = resp.bodyAsText()
            if (resp.status.value == 400) {
                val activeLocale = innerTube.locale
                Log.w(
                    TAG,
                    "accountMenu returned HTTP 400 for locale=${activeLocale.gl}/${activeLocale.hl}: ${rawText.take(300)}"
                )
                val fallbackLocale = YouTubeLocale(gl = "US", hl = "en")
                if (activeLocale != fallbackLocale) {
                    innerTube.locale = fallbackLocale
                    resp = innerTube.accountMenu(YouTubeClient.WEB_REMIX)
                    rawText = resp.bodyAsText()
                }
            }
            if (resp.status.value !in 200..299) {
                Log.w(TAG, "accountMenu returned HTTP ${resp.status.value}: ${rawText.take(300)}")
            } else {
                val parsed = runCatching {
                    jsonParser.decodeFromString(AccountMenuResponse.serializer(), rawText)
                }.onFailure { e ->
                    Log.w(TAG, "AccountMenuResponse typed decode failed: ${e.message}")
                }.getOrNull()
                val header = parsed?.actions?.firstOrNull()?.openPopupAction?.popup?.multiPageMenuRenderer?.header
                val info = header?.activeAccountHeaderRenderer?.toAccountInfo()
                val typedName = info?.name?.takeIf { it.isNotBlank() }
                    ?: info?.channelHandle?.takeIf { it.isNotBlank() }
                if (!typedName.isNullOrBlank()) return typedName

                val fallbackName = runCatching {
                    extractAccountNameFromJson(jsonParser.parseToJsonElement(rawText), preferSelected = false)
                }.getOrNull()
                if (!fallbackName.isNullOrBlank()) return fallbackName
                Log.w(TAG, "accountMenu returned no active account name (bodyLen=${rawText.length})")
            }
        } catch (e: Exception) {
            Log.w(TAG, "accountMenu failed: ${e.message}", e)
        }

        try {
            val listResp = innerTube.accountsList(YouTubeClient.WEB_REMIX)
            val rawText = listResp.bodyAsText()
            if (listResp.status.value !in 200..299) {
                Log.w(TAG, "accountsList returned HTTP ${listResp.status.value}: ${rawText.take(300)}")
            } else {
                val accounts = runCatching {
                    jsonParser.decodeFromString(AccountsListResponse.serializer(), rawText).extractAccounts()
                }.onFailure { e ->
                    Log.w(TAG, "AccountsListResponse typed decode failed: ${e.message}")
                }.getOrNull().orEmpty()
                val sel = accounts.firstOrNull { it.isSelected } ?: accounts.firstOrNull()
                val typedName = sel?.name?.takeIf { it.isNotBlank() }
                    ?: sel?.displayName?.takeIf { it.isNotBlank() }
                    ?: sel?.channelHandle?.takeIf { it.isNotBlank() }
                if (!typedName.isNullOrBlank()) return typedName

                val fallbackName = runCatching {
                    extractAccountNameFromJson(jsonParser.parseToJsonElement(rawText), preferSelected = true)
                }.getOrNull()
                if (!fallbackName.isNullOrBlank()) return fallbackName
                val activeLocale = innerTube.locale
                Log.w(
                    TAG,
                    "accountsList returned no account name (locale=${activeLocale.gl}/${activeLocale.hl}, bodyLen=${rawText.length}): ${rawText.take(300)}"
                )
            }
        } catch (e: Exception) {
            Log.w(TAG, "accountsList failed: ${e.message}", e)
        }

        return null
    }

    private fun extractAccountNameFromJson(element: JsonElement, preferSelected: Boolean): String? {
        var headerName: String? = null
        var firstItemName: String? = null
        var selectedItemName: String? = null

        fun visit(node: JsonElement) {
            when (node) {
                is JsonObject -> {
                    node["activeAccountHeaderRenderer"]?.jsonObject?.let { header ->
                        if (headerName == null) {
                            headerName = extractRunsText(header["accountName"])
                                ?: extractRunsText(header["channelHandle"])
                        }
                    }
                    node["accountItemRenderer"]?.jsonObject?.let { item ->
                        val name = extractRunsText(item["accountName"])
                            ?: extractRunsText(item["channelHandle"])
                        if (!name.isNullOrBlank()) {
                            if (firstItemName == null) {
                                firstItemName = name
                            }
                            if (item["isSelected"]?.jsonPrimitive?.booleanOrNull == true && selectedItemName == null) {
                                selectedItemName = name
                            }
                        }
                    }
                    for (value in node.values) {
                        visit(value)
                    }
                }
                is JsonArray -> {
                    for (child in node) {
                        visit(child)
                    }
                }
                else -> {}
            }
        }

        visit(element)
        return if (preferSelected) {
            selectedItemName ?: firstItemName ?: headerName
        } else {
            headerName ?: selectedItemName ?: firstItemName
        }
    }

    override fun onAttachedToEngine(@NonNull flutterPluginBinding: FlutterPlugin.FlutterPluginBinding) {
        context = flutterPluginBinding.applicationContext
        channel = MethodChannel(flutterPluginBinding.binaryMessenger, "dev.wizeshi.wisp/innertubex_android")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(@NonNull binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        if (!cipherServiceInitialized && !innerTubeInitialized && !httpClientInitialized) {
            scope.cancel()
            return
        }
        scope.launch(Dispatchers.IO) {
            if (cipherServiceInitialized) runCatching { cipherService.dispose() }
            if (innerTubeInitialized) runCatching { innerTube.close() }
            if (httpClientInitialized) runCatching { httpClient.close() }
            scope.cancel()
        }
    }

    override fun onMethodCall(@NonNull call: MethodCall, @NonNull result: Result) {
        when (call.method) {
            "resolveStream" -> {
                val videoId = call.argument<String>("videoId")
                if (videoId.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENT", "videoId must not be blank", null)
                    return
                }
                val qualityParam = call.argument<String>("quality")?.trim()?.uppercase()
                val audioQuality = when (qualityParam) {
                    null, "" -> AudioQuality.HIGH
                    "HIGH" -> AudioQuality.HIGH
                    "LOW" -> AudioQuality.LOW
                    "AUTO", "MEDIUM" -> AudioQuality.AUTO
                    "MP4" -> AudioQuality.MP4
                    else -> {
                        result.error("INVALID_ARGUMENT", "Invalid quality: $qualityParam", null)
                        return
                    }
                }
                val clientOverride = call.argument<String>("client")?.trim()?.takeIf { it.isNotEmpty() }
                val allowProgressive = call.argument<Boolean>("allowProgressive") ?: true

                scope.launch {
                    try {
                        val streamResult = withContext(Dispatchers.IO) {
                            // Android returns direct/HLS/progressive URLs over MethodChannel (no local SABR HTTP proxy).
                            val hints = ContentHints(
                                wantVideo = false,
                                playbackClientOverrideId = clientOverride
                            ).withStreamCapabilities(
                                allowHls = true,
                                allowSabr = false,
                                allowBoundedRange = true,
                                allowProgressive = allowProgressive
                            )
                            val stream = extractor.extract(
                                videoId = videoId,
                                hints = hints,
                                audioQuality = audioQuality,
                            )

                            if (stream != null && stream.audioUrl.isNotBlank()) {
                                val effectiveMimeType = stream.mimeType
                                val isProgressive = effectiveMimeType?.startsWith("video/", ignoreCase = true) == true ||
                                    stream.itag == 18
                                val isOpus = effectiveMimeType?.contains("webm", ignoreCase = true) == true ||
                                    effectiveMimeType?.contains("opus", ignoreCase = true) == true
                                val format = when {
                                    isOpus -> "opus"
                                    isProgressive -> "mp4"
                                    else -> "m4a"
                                }
                                val bitrate = (stream.bitrate ?: 160000) / 1000
                                mapOf(
                                    "videoId" to videoId,
                                    "resolvedVideoId" to stream.videoId.takeIf { it != videoId },
                                    "url" to stream.audioUrl,
                                    "format" to format,
                                    "bitrate" to bitrate,
                                    "isSabr" to false,
                                    "mimeType" to effectiveMimeType,
                                    "itag" to stream.itag,
                                    "isProgressive" to isProgressive,
                                    "headers" to stream.headers,
                                    "contentLengthBytes" to stream.contentLengthBytes,
                                    "expiresAtEpochMs" to stream.expiresAt?.toEpochMilliseconds()
                                )
                            } else {
                                null
                            }
                        }
                        if (streamResult != null) {
                            result.success(streamResult)
                        } else {
                            result.error("RESOLVE_FAILED", "Stream unavailable for $videoId", null)
                        }
                    } catch (e: Exception) {
                        result.error("RESOLVE_FAILED", e.message, null)
                    }
                }
            }

            "search" -> {
                val query = call.argument<String>("query") ?: ""
                val type = call.argument<String>("type")
                val limit = call.argument<Int>("limit") ?: 20
                scope.launch {
                    try {
                        val searchResults = withContext(Dispatchers.IO) {
                            val response = innerTube.search(
                                client = YouTubeClient.WEB_REMIX,
                                query = query,
                                setLogin = innerTube.hasSapCookieAuth()
                            )
                            val jsonBody = jsonParser.parseToJsonElement(response.bodyAsText())
                            val allItems = mutableListOf<Map<String, Any?>>()
                            collectSearchResultItems(jsonBody, allItems)

                            var filtered = if (!type.isNullOrBlank()) {
                                val target = type.lowercase()
                                allItems.filter { (it["type"] as? String)?.lowercase() == target }
                            } else {
                                allItems
                            }

                            if (filtered.isEmpty() && allItems.isNotEmpty()) {
                                filtered = allItems
                            }

                            filtered.take(limit)
                        }
                        result.success(searchResults)
                    } catch (e: Exception) {
                        result.error("SEARCH_FAILED", e.message, null)
                    }
                }
            }

            "getTrackDetails" -> {
                val videoId = call.argument<String>("videoId")
                if (videoId.isNullOrBlank()) {
                    result.error("INVALID_ARGUMENT", "videoId must not be blank", null)
                    return
                }
                scope.launch {
                    try {
                        val track = withContext(Dispatchers.IO) {
                            val res = innerTube.player(YouTubeClient.WEB, videoId)
                            val player = res.body<PlayerResponse>()
                            val details = player.videoDetails
                            val title = details?.title ?: "Unknown Title"
                            val author = details?.author ?: "Unknown Artist"
                            val authorId = details?.channelId
                            val lengthSec = details?.lengthSeconds?.toLongOrNull() ?: 0L
                            val thumbUrl = details?.thumbnail?.thumbnails?.lastOrNull()?.url
                                ?: "https://i.ytimg.com/vi/$videoId/hqdefault.jpg"

                            mapOf(
                                "videoId" to videoId,
                                "title" to title,
                                "author" to author,
                                "authorId" to authorId,
                                "durationSeconds" to lengthSec,
                                "thumbnailUrl" to thumbUrl,
                                "hasLyrics" to true,
                                "isSabrAvailable" to false
                            )
                        }
                        result.success(track)
                    } catch (e: Exception) {
                        result.error("TRACK_FAILED", e.message, null)
                    }
                }
            }

            "getAlbumDetails" -> {
                val browseId = call.argument<String>("browseId") ?: ""
                scope.launch {
                    try {
                        val album = withContext(Dispatchers.IO) {
                            val response = innerTube.browse(
                                client = YouTubeClient.WEB_REMIX,
                                browseId = browseId,
                                setLogin = innerTube.hasSapCookieAuth()
                            )
                            val jsonBody = jsonParser.parseToJsonElement(response.bodyAsText())
                            val header = findHeaderRenderer(jsonBody)

                            val title = extractRunsText(header?.get("title")) ?: "Unknown Album"
                            val artist = extractRunsText(header?.get("straplineTextOne") ?: header?.get("subtitle")) ?: "Unknown Artist"
                            val artistId = header?.get("straplineTextOne")?.jsonObject?.get("runs")?.jsonArray?.getOrNull(0)
                                ?.jsonObject?.get("navigationEndpoint")?.jsonObject?.get("browseEndpoint")?.jsonObject?.get("browseId")?.jsonPrimitive?.contentOrNull
                            val subtitleText = extractRunsText(header?.get("subtitle"))
                            val year = subtitleText?.split("•", "·", " ")?.firstOrNull { it.trim().length == 4 && it.trim().all { c -> c.isDigit() } }?.trim()
                            val thumbUrl = extractThumbnailUrl(header?.get("thumbnail")) ?: "https://i.ytimg.com/vi/$browseId/hqdefault.jpg"

                            val rawItems = mutableListOf<Map<String, Any?>>()
                            collectSearchResultItems(jsonBody, rawItems)
                            val trackItems = rawItems.filter { it["type"] == "track" }

                            val tracks = trackItems.mapIndexed { idx, it ->
                                mapOf(
                                    "videoId" to (it["id"] ?: "${browseId}_t${idx + 1}"),
                                    "title" to (it["title"] ?: "Track ${idx + 1}"),
                                    "artist" to (it["artist"] ?: artist),
                                    "durationSeconds" to (it["durationSeconds"] ?: 0L),
                                    "index" to (idx + 1)
                                )
                            }

                            mapOf(
                                "browseId" to browseId,
                                "title" to title,
                                "artist" to artist,
                                "artistId" to artistId,
                                "year" to year,
                                "thumbnailUrl" to thumbUrl,
                                "trackCount" to tracks.size,
                                "tracks" to tracks
                            )
                        }
                        result.success(album)
                    } catch (e: Exception) {
                        result.error("ALBUM_FAILED", e.message, null)
                    }
                }
            }

            "getArtistDetails" -> {
                val browseId = call.argument<String>("browseId") ?: ""
                scope.launch {
                    try {
                        val artist = withContext(Dispatchers.IO) {
                            val response = innerTube.browse(
                                client = YouTubeClient.WEB_REMIX,
                                browseId = browseId,
                                setLogin = innerTube.hasSapCookieAuth()
                            )
                            val jsonBody = jsonParser.parseToJsonElement(response.bodyAsText())
                            val header = findHeaderRenderer(jsonBody)

                            val name = extractRunsText(header?.get("title")) ?: "Artist"
                            val avatarUrl = extractThumbnailUrl(header?.get("thumbnail")) ?: "https://i.ytimg.com/vi/$browseId/hqdefault.jpg"

                            var bio: String? = null
                            if (jsonBody is JsonObject) {
                                fun findDescription(e: JsonElement): String? {
                                    if (e is JsonObject) {
                                        if (e.containsKey("musicDescriptionShelfRenderer")) {
                                            return extractRunsText(e["musicDescriptionShelfRenderer"]?.jsonObject?.get("description"))
                                        }
                                        for (v in e.values) {
                                            val desc = findDescription(v)
                                            if (desc != null) return desc
                                        }
                                    } else if (e is JsonArray) {
                                        for (v in e) {
                                            val desc = findDescription(v)
                                            if (desc != null) return desc
                                        }
                                    }
                                    return null
                                }
                                bio = findDescription(jsonBody)
                            }

                            val allItems = mutableListOf<Map<String, Any?>>()
                            collectSearchResultItems(jsonBody, allItems)

                            val topTracks = allItems.filter { it["type"] == "track" }
                            val albums = allItems.filter { it["type"] == "album" }

                            mapOf(
                                "browseId" to browseId,
                                "name" to name,
                                "bio" to bio,
                                "avatarUrl" to avatarUrl,
                                "topTracks" to topTracks,
                                "albums" to albums,
                                "singles" to emptyList<Map<String, Any?>>()
                            )
                        }
                        result.success(artist)
                    } catch (e: Exception) {
                        result.error("ARTIST_FAILED", e.message, null)
                    }
                }
            }

            "getPlaylistDetails" -> {
                val browseId = call.argument<String>("browseId") ?: ""
                scope.launch {
                    try {
                        val playlist = withContext(Dispatchers.IO) {
                            val targetBrowseId = if (browseId.startsWith("PL")) "VL$browseId" else browseId
                            var response = innerTube.browse(
                                client = YouTubeClient.WEB_REMIX,
                                browseId = targetBrowseId,
                                setLogin = innerTube.hasSapCookieAuth()
                            )
                            var jsonBody = jsonParser.parseToJsonElement(response.bodyAsText())
                            var header = findHeaderRenderer(jsonBody)

                            if (header == null) {
                                response = innerTube.browse(
                                    client = YouTubeClient.WEB,
                                    browseId = targetBrowseId,
                                    setLogin = innerTube.hasSapCookieAuth()
                                )
                                jsonBody = jsonParser.parseToJsonElement(response.bodyAsText())
                                header = findHeaderRenderer(jsonBody)
                            }

                            val title = extractRunsText(header?.get("title")) ?: "Playlist"
                            val author = extractRunsText(header?.get("subtitle") ?: header?.get("ownerText")) ?: "YouTube"
                            val description = extractRunsText(header?.get("description"))
                            val thumbUrl = extractThumbnailUrl(header?.get("thumbnail")) ?: "https://i.ytimg.com/vi/$browseId/hqdefault.jpg"

                            val allItems = mutableListOf<Map<String, Any?>>()
                            collectSearchResultItems(jsonBody, allItems)
                            val tracks = allItems.filter { it["type"] == "track" }

                            mapOf(
                                "browseId" to browseId,
                                "title" to title,
                                "author" to author,
                                "description" to description,
                                "trackCount" to tracks.size,
                                "thumbnailUrl" to thumbUrl,
                                "tracks" to tracks
                            )
                        }
                        result.success(playlist)
                    } catch (e: Exception) {
                        result.error("PLAYLIST_FAILED", e.message, null)
                    }
                }
            }

            "updateSessionCookies" -> {
                val cookies = call.argument<Map<String, String>>("cookies") ?: emptyMap()
                val delegatedSessionId = call.argument<String>("delegatedSessionId")
                val visitorData = call.argument<String>("visitorData")
                val dataSyncId = call.argument<String>("dataSyncId")
                val authUser = call.argument<String>("authUser") ?: "0"
                val useLoginForBrowse = call.argument<Boolean>("useLoginForBrowse") ?: true
                scope.launch {
                    try {
                        sessionCookies.clear()
                        sessionCookies.putAll(cookies)

                        val cookieStr = cookies.entries
                            .joinToString("; ") { "${it.key}=${it.value}" }
                            .ifBlank { null }
                        innerTube.replaceSession(
                            cookie = cookieStr,
                            visitorData = visitorData,
                            dataSyncId = dataSyncId,
                            authUser = authUser,
                            useLoginForBrowse = useLoginForBrowse,
                            delegatedSessionId = delegatedSessionId
                        )

                        val snapshot = innerTube.sessionSnapshot()
                        val hasAuth = innerTube.hasSapCookieAuth(snapshot) ||
                            cookies.containsKey("SAPISID") ||
                            cookies.containsKey("LOGIN_INFO")
                        val realName = if (hasAuth) {
                            withContext(Dispatchers.IO) { fetchAccountDisplayName() }
                        } else null
                        if (hasAuth && realName.isNullOrBlank()) {
                            val cookieKeys = cookies.keys.sorted().joinToString(",")
                            Log.w(
                                TAG,
                                "Authenticated session resolved no display name; cookieKeys=[$cookieKeys], " +
                                    "hasSapCookieAuth=${innerTube.hasSapCookieAuth(snapshot)}, " +
                                    "sapisidPresent=${!snapshot.sapisid.isNullOrBlank()}, " +
                                    "locale=${snapshot.locale.gl}/${snapshot.locale.hl}"
                            )
                        }
                        cachedDisplayName = realName
                        val hasBrand = !snapshot.delegatedSessionId.isNullOrBlank()

                        result.success(
                            mapOf(
                                "authenticated" to hasAuth,
                                "isLoggedIn" to hasAuth,
                                "userDisplayName" to if (hasAuth) (cachedDisplayName ?: "YouTube Music User") else null,
                                "accountName" to if (hasAuth) (cachedDisplayName ?: "YouTube Music User") else null,
                                "userId" to cookies["SAPISID"]?.hashCode()?.toString(),
                                "delegatedSessionId" to snapshot.delegatedSessionId,
                                "hasBrandAccount" to hasBrand
                            )
                        )
                    } catch (e: Exception) {
                        result.error("AUTH_FAILED", e.message, null)
                    }
                }
            }

            "getAuthStatus" -> {
                val snapshot = innerTube.sessionSnapshot()
                val hasAuth = innerTube.hasSapCookieAuth(snapshot) ||
                    sessionCookies.containsKey("SAPISID") ||
                    sessionCookies.containsKey("LOGIN_INFO")
                val hasBrand = !snapshot.delegatedSessionId.isNullOrBlank()
                if (hasAuth && cachedDisplayName.isNullOrBlank()) {
                    scope.launch {
                        val fetched = try {
                            withContext(Dispatchers.IO) { fetchAccountDisplayName() }
                        } catch (e: Exception) {
                            Log.w(TAG, "getAuthStatus fetchAccountDisplayName failed: ${e.message}")
                            null
                        }
                        if (!fetched.isNullOrBlank()) {
                            cachedDisplayName = fetched
                        }
                        result.success(
                            mapOf(
                                "authenticated" to true,
                                "isLoggedIn" to true,
                                "userDisplayName" to (cachedDisplayName ?: "YouTube Music User"),
                                "accountName" to (cachedDisplayName ?: "YouTube Music User"),
                                "userId" to sessionCookies["SAPISID"]?.hashCode()?.toString(),
                                "delegatedSessionId" to snapshot.delegatedSessionId,
                                "hasBrandAccount" to hasBrand
                            )
                        )
                    }
                } else {
                    result.success(
                        mapOf(
                            "authenticated" to hasAuth,
                            "isLoggedIn" to hasAuth,
                            "userDisplayName" to if (hasAuth) (cachedDisplayName ?: "YouTube Music User") else null,
                            "accountName" to if (hasAuth) (cachedDisplayName ?: "YouTube Music User") else null,
                            "userId" to sessionCookies["SAPISID"]?.hashCode()?.toString(),
                            "delegatedSessionId" to snapshot.delegatedSessionId,
                            "hasBrandAccount" to hasBrand
                        )
                    )
                }
            }

            "clearSession" -> {
                sessionCookies.clear()
                innerTube.replaceSession(
                    cookie = null,
                    visitorData = null,
                    dataSyncId = null,
                    authUser = "0",
                    useLoginForBrowse = false,
                    delegatedSessionId = null
                )
                cachedDisplayName = null
                result.success(
                    mapOf(
                        "authenticated" to false,
                        "isLoggedIn" to false,
                        "userDisplayName" to null,
                        "accountName" to null,
                        "userId" to null,
                        "delegatedSessionId" to null,
                        "hasBrandAccount" to false
                    )
                )
            }

            "getLikedTracks" -> {
                scope.launch {
                    try {
                        val tracks = withContext(Dispatchers.IO) {
                            val response = innerTube.browse(
                                client = YouTubeClient.WEB_REMIX,
                                browseId = "FEmusic_liked_videos",
                                setLogin = true
                            )
                            val jsonBody = jsonParser.parseToJsonElement(response.bodyAsText())
                            val allItems = mutableListOf<Map<String, Any?>>()
                            collectSearchResultItems(jsonBody, allItems)
                            allItems.filter { it["type"] == "track" }
                        }
                        result.success(tracks)
                    } catch (e: Exception) {
                        result.error("LIKED_TRACKS_FAILED", e.message, null)
                    }
                }
            }

            "getEngineInfo" -> {
                result.success(
                    mapOf(
                        "bundled" to true,
                        "metrolistVersion" to BuildConfig.INNERTUBEX_VERSION,
                        "platform" to "android"
                    )
                )
            }

            else -> result.notImplemented()
        }
    }

    private fun extractRunsText(element: JsonElement?): String? {
        if (element == null) return null
        if (element is JsonPrimitive) return element.contentOrNull
        if (element is JsonObject) {
            val runs = element["runs"]?.jsonArray
            if (runs != null) {
                return runs.mapNotNull { it.jsonObject["text"]?.jsonPrimitive?.contentOrNull }
                    .joinToString("")
                    .trim()
                    .ifEmpty { null }
            }
            val simpleText = element["simpleText"]?.jsonPrimitive?.contentOrNull
            if (simpleText != null) return simpleText
        }
        return null
    }

    private fun extractThumbnailUrl(element: JsonElement?): String? {
        if (element == null) return null
        val obj = if (element is JsonObject) element else return null
        val thumbs = obj["thumbnails"]?.jsonArray
            ?: obj["musicThumbnailRenderer"]?.jsonObject?.get("thumbnail")?.jsonObject?.get("thumbnails")?.jsonArray
            ?: obj["thumbnail"]?.jsonObject?.get("thumbnails")?.jsonArray
            ?: obj["croppedSquareThumbnailRenderer"]?.jsonObject?.get("thumbnail")?.jsonObject?.get("thumbnails")?.jsonArray
        return thumbs?.lastOrNull()?.jsonObject?.get("url")?.jsonPrimitive?.contentOrNull
    }

    private fun parseDurationSeconds(text: String?): Long? {
        if (text.isNullOrBlank()) return null
        val parts = text.trim().split(":")
        return when (parts.size) {
            1 -> parts[0].toLongOrNull()
            2 -> {
                val m = parts[0].toLongOrNull() ?: return null
                val s = parts[1].toLongOrNull() ?: return null
                m * 60 + s
            }
            3 -> {
                val h = parts[0].toLongOrNull() ?: return null
                val m = parts[1].toLongOrNull() ?: return null
                val s = parts[2].toLongOrNull() ?: return null
                h * 3600 + m * 60 + s
            }
            else -> null
        }
    }

    private fun parseResponsiveListItem(itemObj: JsonObject): Map<String, Any?>? {
        val r = itemObj["musicResponsiveListItemRenderer"]?.jsonObject ?: itemObj
        val flexCols = r["flexColumns"]?.jsonArray ?: return null
        if (flexCols.isEmpty()) return null

        val col0Text = flexCols.getOrNull(0)?.jsonObject?.get("musicResponsiveListItemFlexColumnRenderer")?.jsonObject?.get("text")
        val title = extractRunsText(col0Text) ?: return null

        val col1Text = flexCols.getOrNull(1)?.jsonObject?.get("musicResponsiveListItemFlexColumnRenderer")?.jsonObject?.get("text")
        val col1Runs = col1Text?.jsonObject?.get("runs")?.jsonArray

        var itemType = "track"
        var artist: String? = null
        var album: String? = null

        if (col1Runs != null && col1Runs.isNotEmpty()) {
            val nonBulletRuns = col1Runs.mapNotNull { it.jsonObject["text"]?.jsonPrimitive?.contentOrNull?.trim() }
                .filter { it.isNotEmpty() && it != "•" && it != "·" && it != " - " }

            if (nonBulletRuns.isNotEmpty()) {
                val first = nonBulletRuns[0].lowercase()
                if (first == "artist") {
                    itemType = "artist"
                    artist = title
                } else if (first == "album" || first == "ep" || first == "single") {
                    itemType = "album"
                    artist = nonBulletRuns.getOrNull(1)
                } else if (first == "playlist") {
                    itemType = "playlist"
                    artist = nonBulletRuns.getOrNull(1)
                } else if (first == "song" || first == "video") {
                    itemType = "track"
                    artist = nonBulletRuns.getOrNull(1)
                    album = nonBulletRuns.getOrNull(2)
                } else {
                    artist = nonBulletRuns[0]
                    album = nonBulletRuns.getOrNull(1)
                }
            }
        }

        val fixedCols = r["fixedColumns"]?.jsonArray
        val durationText = extractRunsText(fixedCols?.getOrNull(0)?.jsonObject?.get("musicResponsiveListItemFixedColumnRenderer")?.jsonObject?.get("text"))
            ?: col1Runs?.mapNotNull { it.jsonObject["text"]?.jsonPrimitive?.contentOrNull }?.lastOrNull { it.contains(":") }
        val durationSec = parseDurationSeconds(durationText)

        val thumbUrl = extractThumbnailUrl(r["thumbnail"])

        val nav = r["navigationEndpoint"]?.jsonObject
        val watchNav = nav?.get("watchEndpoint")?.jsonObject
        val playBtnNav = r["overlay"]?.jsonObject?.get("musicItemThumbnailOverlayRenderer")?.jsonObject
            ?.get("content")?.jsonObject?.get("musicPlayButtonRenderer")?.jsonObject
            ?.get("playNavigationEndpoint")?.jsonObject?.get("watchEndpoint")?.jsonObject

        val videoId = r["playlistItemData"]?.jsonObject?.get("videoId")?.jsonPrimitive?.contentOrNull
            ?: playBtnNav?.get("videoId")?.jsonPrimitive?.contentOrNull
            ?: watchNav?.get("videoId")?.jsonPrimitive?.contentOrNull

        val browseId = nav?.get("browseEndpoint")?.jsonObject?.get("browseId")?.jsonPrimitive?.contentOrNull

        val id = if (itemType == "track") (videoId ?: browseId) else (browseId ?: videoId)
        if (id.isNullOrBlank()) return null

        return mapOf(
            "id" to id,
            "title" to title,
            "artist" to artist,
            "album" to album,
            "durationSeconds" to durationSec,
            "thumbnailUrl" to thumbUrl,
            "type" to itemType
        )
    }

    private fun parseTwoRowItem(itemObj: JsonObject): Map<String, Any?>? {
        val r = itemObj["musicTwoRowItemRenderer"]?.jsonObject ?: itemObj
        val title = extractRunsText(r["title"]) ?: return null
        val subtitle = extractRunsText(r["subtitle"])
        val thumbUrl = extractThumbnailUrl(r["thumbnailRenderer"])

        val nav = r["navigationEndpoint"]?.jsonObject
        val browseId = nav?.get("browseEndpoint")?.jsonObject?.get("browseId")?.jsonPrimitive?.contentOrNull
        val videoId = nav?.get("watchEndpoint")?.jsonObject?.get("videoId")?.jsonPrimitive?.contentOrNull

        var itemType = "album"
        val subLower = subtitle?.lowercase() ?: ""
        if (subLower.contains("artist")) {
            itemType = "artist"
        } else if (subLower.contains("playlist")) {
            itemType = "playlist"
        } else if (subLower.contains("single") || subLower.contains("ep") || subLower.contains("album")) {
            itemType = "album"
        } else if (subLower.contains("song")) {
            itemType = "track"
        } else if (browseId?.startsWith("UC") == true) {
            itemType = "artist"
        } else if (browseId?.startsWith("MPRE") == true) {
            itemType = "album"
        } else if (browseId?.startsWith("VL") == true) {
            itemType = "playlist"
        }

        val id = browseId ?: videoId ?: return null

        return mapOf(
            "id" to id,
            "title" to title,
            "artist" to subtitle,
            "album" to null,
            "durationSeconds" to null,
            "thumbnailUrl" to thumbUrl,
            "type" to itemType
        )
    }

    private fun collectSearchResultItems(element: JsonElement, items: MutableList<Map<String, Any?>>) {
        when (element) {
            is JsonObject -> {
                if (element.containsKey("musicResponsiveListItemRenderer")) {
                    parseResponsiveListItem(element)?.let { items.add(it) }
                    return
                }
                if (element.containsKey("musicTwoRowItemRenderer")) {
                    parseTwoRowItem(element)?.let { items.add(it) }
                    return
                }
                for (value in element.values) {
                    collectSearchResultItems(value, items)
                }
            }
            is JsonArray -> {
                for (item in element) {
                    collectSearchResultItems(item, items)
                }
            }
            else -> {}
        }
    }

    private fun findHeaderRenderer(element: JsonElement): JsonObject? {
        if (element is JsonObject) {
            if (element.containsKey("musicResponsiveHeaderRenderer")) return element["musicResponsiveHeaderRenderer"]?.jsonObject
            if (element.containsKey("musicDetailHeaderRenderer")) return element["musicDetailHeaderRenderer"]?.jsonObject
            if (element.containsKey("musicImmersiveHeaderRenderer")) return element["musicImmersiveHeaderRenderer"]?.jsonObject
            if (element.containsKey("musicVisualHeaderRenderer")) return element["musicVisualHeaderRenderer"]?.jsonObject
            if (element.containsKey("musicHeaderRenderer")) return element["musicHeaderRenderer"]?.jsonObject
            if (element.containsKey("musicEditablePlaylistDetailHeaderRenderer")) return element["musicEditablePlaylistDetailHeaderRenderer"]?.jsonObject
            for (value in element.values) {
                val found = findHeaderRenderer(value)
                if (found != null) return found
            }
        } else if (element is JsonArray) {
            for (item in element) {
                val found = findHeaderRenderer(item)
                if (found != null) return found
            }
        }
        return null
    }
}
