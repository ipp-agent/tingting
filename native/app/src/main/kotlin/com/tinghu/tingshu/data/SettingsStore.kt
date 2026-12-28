package com.tinghu.tingshu.data

import android.content.Context
import android.content.SharedPreferences
import com.tinghu.tingshu.core.SourceContext
import com.tinghu.tingshu.core.SourceLogin
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONArray
import org.json.JSONObject

/** 每本书独立的播放设置（对应 Dart 版 book_playback_v1 的精简版）。 */
data class BookPlaybackConfig(
    val speed: Float? = null,
    val volume: Float = 1f,
    val skipIntroSeconds: Int = 0,
    val skipOutroSeconds: Int = 0,
)

/** 全部应用设置。音频效果取值：standard / voice / bass / treble / night。 */
data class SettingsState(
    val speed: Float = 1f,
    val themeMode: String = "system",
    val themeSeedIndex: Int = 0,
    val autoPlayNext: Boolean = true,
    val seekStepSeconds: Int = 10,
    val skipSilence: Boolean = false,
    val audioEffect: String = "standard",
    val playerAppearance: String = "classic",
    val notificationLayout: String = "default",
    val autoCache: Boolean = false,
    val cacheLimitMb: Int = 512,
    /** 用户在「源仓库」里启用的数据源 id。 */
    val addedSources: List<String> = emptyList(),
    val customFeeds: List<String> = emptyList(),
    val webdavUrl: String = "",
    val webdavUser: String = "",
    val webdavPassword: String = "",
    val localPath: String = "",
    val biliSessData: String = "",
    val logins: Map<String, SourceLogin> = emptyMap(),
    val bookPlayback: Map<String, BookPlaybackConfig> = emptyMap(),
) {
    fun sourceContext(): SourceContext = SourceContext(
        biliSessData = biliSessData,
        customFeeds = customFeeds,
        webdavUrl = webdavUrl,
        webdavUser = webdavUser,
        webdavPassword = webdavPassword,
        localPath = localPath,
        logins = logins,
    )
}

/**
 * 设置存储：单一 JSON blob 落盘（`tingshu_native_settings`），
 * 首次启动时从 Flutter 版 SharedPreferences（FlutterSharedPreferences）做一次兼容迁移。
 */
class SettingsStore(context: Context) {
    private val appContext = context.applicationContext
    private val prefs: SharedPreferences =
        appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private val _state = MutableStateFlow(load())
    val state: StateFlow<SettingsState> = _state.asStateFlow()

    val value: SettingsState get() = _state.value

    fun update(transform: (SettingsState) -> SettingsState) {
        val next = transform(_state.value)
        if (next == _state.value) return
        _state.value = next
        persist(next)
    }

    fun setSpeed(speed: Float) = update { it.copy(speed = speed.coerceIn(0.5f, 3.0f)) }

    fun setThemeMode(mode: String) = update { it.copy(themeMode = mode) }
    fun setThemeSeedIndex(index: Int) = update { it.copy(themeSeedIndex = index.coerceIn(0, 6)) }
    fun setAutoPlayNext(enabled: Boolean) = update { it.copy(autoPlayNext = enabled) }
    fun setSeekStepSeconds(seconds: Int) = update { it.copy(seekStepSeconds = seconds.coerceIn(5, 120)) }
    fun setSkipSilence(enabled: Boolean) = update { it.copy(skipSilence = enabled) }
    fun setAudioEffect(effect: String) =
        update { it.copy(audioEffect = AUDIO_EFFECTS.getOrDefault(effect, "standard")) }

    fun setPlayerAppearance(value: String) = update { it.copy(playerAppearance = value) }
    fun setNotificationLayout(value: String) = update { it.copy(notificationLayout = value) }
    fun setAutoCache(enabled: Boolean) = update { it.copy(autoCache = enabled) }
    fun setCacheLimitMb(mb: Int) = update { it.copy(cacheLimitMb = mb.coerceIn(64, 8192)) }

    fun toggleSource(sourceId: String) = update { s ->
        val next = if (sourceId in s.addedSources) s.addedSources - sourceId else s.addedSources + sourceId
        s.copy(addedSources = next)
    }

    fun setAddedSources(ids: List<String>) = update { it.copy(addedSources = ids.distinct()) }

    fun setCustomFeeds(feeds: List<String>) = update { it.copy(customFeeds = feeds) }
    fun setWebdav(url: String, user: String, password: String) =
        update { it.copy(webdavUrl = url.trim(), webdavUser = user.trim(), webdavPassword = password) }

    fun setLocalPath(path: String) = update { it.copy(localPath = path.trim()) }
    fun setBiliSessData(value: String) = update { it.copy(biliSessData = value.trim()) }

    fun saveLogin(sourceId: String, cookies: String, headers: Map<String, String> = emptyMap()) =
        update { it.copy(logins = it.logins + (sourceId to SourceLogin(cookies, headers))) }

    fun clearLogin(sourceId: String) = update { it.copy(logins = it.logins - sourceId) }

    fun setBookSpeed(bookId: String, speed: Float) = updateBook(bookId) { it.copy(speed = speed.coerceIn(0.5f, 3f)) }
    fun setBookVolume(bookId: String, volume: Float) = updateBook(bookId) { it.copy(volume = volume.coerceIn(0f, 1f)) }
    fun setBookSkip(bookId: String, introSeconds: Int, outroSeconds: Int) = updateBook(bookId) {
        it.copy(skipIntroSeconds = introSeconds.coerceIn(0, 600), skipOutroSeconds = outroSeconds.coerceIn(0, 600))
    }

    fun resetBookConfig(bookId: String) = update { it.copy(bookPlayback = it.bookPlayback - bookId) }

    private fun updateBook(bookId: String, transform: (BookPlaybackConfig) -> BookPlaybackConfig) =
        update { s ->
            val current = s.bookPlayback[bookId] ?: BookPlaybackConfig()
            s.copy(bookPlayback = s.bookPlayback + (bookId to transform(current)))
        }

    private fun persist(state: SettingsState) {
        prefs.edit().putString(KEY_STATE, encode(state)).apply()
    }

    private fun load(): SettingsState {
        val raw = prefs.getString(KEY_STATE, null)
        if (!raw.isNullOrBlank()) {
            return try {
                decode(JSONObject(raw))
            } catch (_: Throwable) {
                SettingsState()
            }
        }
        val migrated = migrateFromFlutter()
        if (migrated != null) {
            persist(migrated)
            return migrated
        }
        return SettingsState()
    }

    /** 从 Flutter 版 SharedPreferences 迁移（尽力而为，逐字段容错）。 */
    private fun migrateFromFlutter(): SettingsState? {
        val flutter: SharedPreferences = try {
            appContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        } catch (_: Throwable) {
            return null
        }
        if (flutter.all.isEmpty()) return null
        fun str(key: String): String? = flutter.all["flutter.$key"] as? String
        fun bool(key: String): Boolean? = flutter.all["flutter.$key"] as? Boolean
        fun int(key: String): Int? = (flutter.all["flutter.$key"] as? Number)?.toInt()
        fun float(key: String): Float? = (flutter.all["flutter.$key"] as? Number)?.toFloat()

        val feeds = try {
            JSONArray(str("custom_feeds") ?: "[]").let { arr -> List(arr.length()) { arr.optString(it) } }.filter { it.isNotBlank() }
        } catch (_: Throwable) {
            emptyList()
        }
        val added = try {
            JSONArray(str("added_sources_v1") ?: "[]").let { arr -> List(arr.length()) { arr.optString(it) } }.filter { it.isNotBlank() }
        } catch (_: Throwable) {
            emptyList()
        }
        val bookPlayback = LinkedHashMap<String, BookPlaybackConfig>()
        try {
            val raw = str("book_playback_v1")
            if (!raw.isNullOrBlank()) {
                val obj = JSONObject(raw)
                obj.keys().forEach { id ->
                    val item = obj.optJSONObject(id) ?: return@forEach
                    bookPlayback[id] = BookPlaybackConfig(
                        speed = if (item.has("speed")) item.optDouble("speed").toFloat() else null,
                        volume = item.optDouble("volume", 1.0).toFloat(),
                        skipIntroSeconds = item.optInt("skipIntroSeconds", 0),
                        skipOutroSeconds = item.optInt("skipOutroSeconds", 0),
                    )
                }
            }
        } catch (_: Throwable) {
        }

        val base = SettingsState()
        return SettingsState(
            speed = float("playback_speed") ?: base.speed,
            themeMode = str("theme_mode") ?: base.themeMode,
            themeSeedIndex = int("theme_seed_index") ?: base.themeSeedIndex,
            autoPlayNext = bool("auto_play_next") ?: base.autoPlayNext,
            seekStepSeconds = int("seek_step_seconds") ?: base.seekStepSeconds,
            skipSilence = bool("skip_silence") ?: base.skipSilence,
            audioEffect = AUDIO_EFFECTS.getOrDefault(str("audio_effect"), "standard"),
            playerAppearance = str("player_appearance") ?: base.playerAppearance,
            notificationLayout = str("notification_layout") ?: base.notificationLayout,
            autoCache = bool("auto_cache") ?: base.autoCache,
            cacheLimitMb = int("cache_limit_mb") ?: base.cacheLimitMb,
            addedSources = added,
            customFeeds = feeds,
            webdavUrl = str("webdav_url") ?: "",
            webdavUser = str("webdav_user") ?: "",
            webdavPassword = str("webdav_password") ?: "",
            localPath = str("local_path") ?: "",
            biliSessData = str("bili_sessdata") ?: "",
            bookPlayback = bookPlayback,
        )
    }

    companion object {
        private const val PREFS_NAME = "tingshu_native_settings"
        private const val KEY_STATE = "state_v1"

        val AUDIO_EFFECTS: Map<String, String> = linkedMapOf(
            "standard" to "标准",
            "voice" to "人声增强",
            "bass" to "低音增强",
            "treble" to "高音增强",
            "night" to "夜间模式",
        )

        fun encode(s: SettingsState): String = JSONObject().apply {
            put("speed", s.speed.toDouble())
            put("themeMode", s.themeMode)
            put("themeSeedIndex", s.themeSeedIndex)
            put("autoPlayNext", s.autoPlayNext)
            put("seekStepSeconds", s.seekStepSeconds)
            put("skipSilence", s.skipSilence)
            put("audioEffect", s.audioEffect)
            put("playerAppearance", s.playerAppearance)
            put("notificationLayout", s.notificationLayout)
            put("autoCache", s.autoCache)
            put("cacheLimitMb", s.cacheLimitMb)
            put("addedSources", JSONArray(s.addedSources))
            put("customFeeds", JSONArray(s.customFeeds))
            put("webdavUrl", s.webdavUrl)
            put("webdavUser", s.webdavUser)
            put("webdavPassword", s.webdavPassword)
            put("localPath", s.localPath)
            put("biliSessData", s.biliSessData)
            put("logins", JSONObject().apply { s.logins.forEach { (k, v) -> put(k, v.toJson()) } })
            put("bookPlayback", JSONObject().apply {
                s.bookPlayback.forEach { (id, cfg) ->
                    put(id, JSONObject().apply {
                        if (cfg.speed != null) put("speed", cfg.speed.toDouble())
                        put("volume", cfg.volume.toDouble())
                        put("skipIntroSeconds", cfg.skipIntroSeconds)
                        put("skipOutroSeconds", cfg.skipOutroSeconds)
                    })
                }
            })
        }.toString()

        fun decode(obj: JSONObject): SettingsState {
            val logins = LinkedHashMap<String, SourceLogin>()
            obj.optJSONObject("logins")?.let { o ->
                o.keys().forEach { k -> o.optJSONObject(k)?.let { logins[k] = SourceLogin.fromJson(it) } }
            }
            val bookPlayback = LinkedHashMap<String, BookPlaybackConfig>()
            obj.optJSONObject("bookPlayback")?.let { o ->
                o.keys().forEach { id ->
                    val item = o.optJSONObject(id) ?: return@forEach
                    bookPlayback[id] = BookPlaybackConfig(
                        speed = if (item.has("speed")) item.optDouble("speed").toFloat() else null,
                        volume = item.optDouble("volume", 1.0).toFloat(),
                        skipIntroSeconds = item.optInt("skipIntroSeconds", 0),
                        skipOutroSeconds = item.optInt("skipOutroSeconds", 0),
                    )
                }
            }
            fun stringList(name: String): List<String> {
                val arr = obj.optJSONArray(name) ?: return emptyList()
                return List(arr.length()) { arr.optString(it) }.filter { it.isNotBlank() }
            }
            val base = SettingsState()
            return SettingsState(
                speed = obj.optDouble("speed", base.speed.toDouble()).toFloat(),
                themeMode = obj.optString("themeMode", base.themeMode),
                themeSeedIndex = obj.optInt("themeSeedIndex", base.themeSeedIndex),
                autoPlayNext = obj.optBoolean("autoPlayNext", base.autoPlayNext),
                seekStepSeconds = obj.optInt("seekStepSeconds", base.seekStepSeconds),
                skipSilence = obj.optBoolean("skipSilence", base.skipSilence),
                audioEffect = AUDIO_EFFECTS.getOrDefault(obj.optString("audioEffect", "standard"), "standard"),
                playerAppearance = obj.optString("playerAppearance", base.playerAppearance),
                notificationLayout = obj.optString("notificationLayout", base.notificationLayout),
                autoCache = obj.optBoolean("autoCache", base.autoCache),
                cacheLimitMb = obj.optInt("cacheLimitMb", base.cacheLimitMb),
                addedSources = stringList("addedSources"),
                customFeeds = stringList("customFeeds"),
                webdavUrl = obj.optString("webdavUrl", ""),
                webdavUser = obj.optString("webdavUser", ""),
                webdavPassword = obj.optString("webdavPassword", ""),
                localPath = obj.optString("localPath", ""),
                biliSessData = obj.optString("biliSessData", ""),
                logins = logins,
                bookPlayback = bookPlayback,
            )
        }
    }
}
