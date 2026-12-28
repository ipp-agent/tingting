package com.tinghu.tingshu.core

import org.json.JSONArray
import org.json.JSONObject

/** 统一的音频/章节播放描述，与 Dart 版 models.dart 字段一一对应。 */
enum class PlayableKind { audio, dashAudio, external, stream }

data class Playable(
    val kind: PlayableKind,
    val url: String,
    val headers: Map<String, String> = emptyMap(),
    val mimeType: String? = null,
    /** 直播流：没有总时长、不能拖动进度，进度也不写进历史记录。 */
    val live: Boolean = false,
    /** 这一集是从本地缓存播放的（播放页据此显示「缓存」标记）。 */
    val cached: Boolean = false,
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("kind", kind.ordinal)
        put("url", url)
        put("headers", JSONObject(headers))
        put("mimeType", mimeType ?: JSONObject.NULL)
        put("live", live)
        put("cached", cached)
    }

    companion object {
        fun fromJson(json: JSONObject): Playable {
            val headersObj = json.optJSONObject("headers")
            val headers = LinkedHashMap<String, String>()
            headersObj?.keys()?.forEach { key -> headers[key] = headersObj.opt(key)?.toString() ?: "" }
            return Playable(
                kind = PlayableKind.entries.getOrElse(json.optInt("kind", 0)) { PlayableKind.audio },
                url = json.optString("url", ""),
                headers = headers,
                mimeType = if (json.isNull("mimeType")) null else json.optString("mimeType", ""),
                live = json.optBoolean("live", false),
                cached = json.optBoolean("cached", false),
            )
        }
    }
}

/** 章节。extra 用来放各数据源解析出来的中间字段（cid、enclosure 等）。 */
data class Chapter(
    val id: String,
    val title: String,
    val url: String? = null,
    val durationMs: Long? = null,
    val extra: Map<String, Any?> = emptyMap(),
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("title", title)
        put("url", url ?: JSONObject.NULL)
        put("durationMs", durationMs ?: JSONObject.NULL)
        put("extra", JsonUtil.toJsonObject(extra))
    }

    companion object {
        fun fromJson(json: JSONObject): Chapter = Chapter(
            id = json.optString("id", ""),
            title = json.optString("title", ""),
            url = if (json.isNull("url")) null else json.optString("url", ""),
            durationMs = if (json.isNull("durationMs")) null else json.optLong("durationMs"),
            extra = JsonUtil.toStringMap(json.optJSONObject("extra")),
        )
    }
}

/** 一本书 / 一个节目 / 一个合集。 */
data class Book(
    val id: String,
    val sourceId: String,
    val rawId: String,
    val title: String,
    val author: String = "",
    val coverUrl: String = "",
    val description: String = "",
    val sourceUrl: String = "",
    val category: String = "",
    val chapters: List<Chapter> = emptyList(),
    val extra: Map<String, Any?> = emptyMap(),
) {
    fun copyWith(
        title: String? = null,
        author: String? = null,
        coverUrl: String? = null,
        description: String? = null,
        sourceUrl: String? = null,
        category: String? = null,
        chapters: List<Chapter>? = null,
        extra: Map<String, Any?>? = null,
    ): Book = copy(
        title = title ?: this.title,
        author = author ?: this.author,
        coverUrl = coverUrl ?: this.coverUrl,
        description = description ?: this.description,
        sourceUrl = sourceUrl ?: this.sourceUrl,
        category = category ?: this.category,
        chapters = chapters ?: this.chapters,
        extra = extra ?: this.extra,
    )

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("sourceId", sourceId)
        put("rawId", rawId)
        put("title", title)
        put("author", author)
        put("coverUrl", coverUrl)
        put("description", description)
        put("sourceUrl", sourceUrl)
        put("category", category)
        put("chapters", JSONArray().apply { chapters.forEach { put(it.toJson()) } })
        put("extra", JsonUtil.toJsonObject(extra))
    }

    companion object {
        fun create(
            sourceId: String,
            rawId: String,
            title: String,
            author: String = "",
            coverUrl: String = "",
            description: String = "",
            sourceUrl: String = "",
            category: String = "",
            chapters: List<Chapter> = emptyList(),
            extra: Map<String, Any?> = emptyMap(),
        ): Book = Book(
            id = "$sourceId:$rawId",
            sourceId = sourceId,
            rawId = rawId,
            title = title,
            author = author,
            coverUrl = coverUrl,
            description = description,
            sourceUrl = sourceUrl,
            category = category,
            chapters = chapters,
            extra = extra,
        )

        fun fromJson(json: JSONObject): Book {
            val arr = json.optJSONArray("chapters") ?: JSONArray()
            val chapters = ArrayList<Chapter>(arr.length())
            for (i in 0 until arr.length()) {
                arr.optJSONObject(i)?.let { chapters.add(Chapter.fromJson(it)) }
            }
            return Book(
                id = json.optString("id", ""),
                sourceId = json.optString("sourceId", ""),
                rawId = json.optString("rawId", ""),
                title = json.optString("title", ""),
                author = json.optString("author", ""),
                coverUrl = json.optString("coverUrl", ""),
                description = json.optString("description", ""),
                sourceUrl = json.optString("sourceUrl", ""),
                category = json.optString("category", ""),
                chapters = chapters,
                extra = JsonUtil.toStringMap(json.optJSONObject("extra")),
            )
        }

        fun decodeList(value: String): List<Book> {
            if (value.isEmpty()) return emptyList()
            return try {
                val arr = JSONArray(value)
                val list = ArrayList<Book>(arr.length())
                for (i in 0 until arr.length()) {
                    arr.optJSONObject(i)?.let { list.add(fromJson(it)) }
                }
                list
            } catch (_: Throwable) {
                emptyList()
            }
        }

        fun encodeList(books: List<Book>): String =
            JSONArray().apply { books.forEach { put(it.toJson()) } }.toString()
    }
}

/** 一个数据源的登录态：Cookie 字符串 + 额外请求头。 */
data class SourceLogin(
    val cookies: String = "",
    val headers: Map<String, String> = emptyMap(),
) {
    val isLoggedIn: Boolean get() = cookies.trim().isNotEmpty()
    val cookieMap: Map<String, String> get() = CookieParser.parse(cookies)

    fun toJson(): JSONObject = JSONObject().apply {
        put("cookies", cookies)
        put("headers", JSONObject(headers))
    }

    companion object {
        fun fromJson(json: JSONObject): SourceLogin {
            val h = LinkedHashMap<String, String>()
            json.optJSONObject("headers")?.let { obj ->
                obj.keys().forEach { k -> h[k] = obj.opt(k)?.toString() ?: "" }
            }
            return SourceLogin(cookies = json.optString("cookies", ""), headers = h)
        }
    }
}

/** Cookie 字符串解析工具（纯函数，便于单元测试）。 */
object CookieParser {
    fun parse(raw: String): Map<String, String> {
        val result = LinkedHashMap<String, String>()
        for (part in raw.split(';')) {
            val index = part.indexOf('=')
            if (index <= 0) continue
            val key = part.substring(0, index).trim()
            val value = part.substring(index + 1).trim()
            if (key.isNotEmpty()) result[key] = value
        }
        return result
    }

    fun stringify(cookies: Map<String, String>): String =
        cookies.entries.joinToString("; ") { "${it.key}=${it.value}" }
}

/** 数据源运行所需的上下文，全部由用户在设置里提供。 */
data class SourceContext(
    val biliSessData: String = "",
    val customFeeds: List<String> = emptyList(),
    val webdavUrl: String = "",
    val webdavUser: String = "",
    val webdavPassword: String = "",
    val localPath: String = "",
    val logins: Map<String, SourceLogin> = emptyMap(),
) {
    fun loginFor(sourceId: String): SourceLogin = logins[sourceId] ?: SourceLogin()

    fun cookieFor(sourceId: String): String {
        val cookies = loginFor(sourceId).cookies
        return if (cookies.isNotEmpty()) cookies else biliSessData
    }

    fun withLogins(values: Map<String, SourceLogin>): SourceContext = copy(logins = values)
}

/** 源在搜索 / 详情 / 解析时抛出，表示「需要登录或登录已过期」。 */
class LoginRequiredException(
    val sourceId: String,
    override val message: String = "登录后才能继续",
) : Exception(message)

/** org.json 与 Kotlin `Map<String, Any?>` 之间的互转小工具。 */
object JsonUtil {
    fun toJsonObject(map: Map<String, Any?>): JSONObject {
        val obj = JSONObject()
        for ((k, v) in map) obj.put(k, toJsonValue(v))
        return obj
    }

    private fun toJsonValue(value: Any?): Any = when (value) {
        null -> JSONObject.NULL
        is Map<*, *> -> {
            val o = JSONObject()
            for ((k, v) in value) o.put(k.toString(), toJsonValue(v))
            o
        }
        is List<*> -> JSONArray().apply { value.forEach { put(toJsonValue(it)) } }
        else -> value
    }

    fun toStringMap(obj: JSONObject?): Map<String, Any?> {
        if (obj == null) return emptyMap()
        val map = LinkedHashMap<String, Any?>()
        obj.keys().forEach { key -> map[key] = fromJsonValue(obj.opt(key)) }
        return map
    }

    fun fromJsonValue(value: Any?): Any? = when (value) {
        null, JSONObject.NULL -> null
        is JSONObject -> toStringMap(value)
        is JSONArray -> {
            val list = ArrayList<Any?>(value.length())
            for (i in 0 until value.length()) list.add(fromJsonValue(value.opt(i)))
            list
        }
        else -> value
    }

    /** 从动态字段里安全取字符串。 */
    fun Map<String, Any?>.str(key: String, fallback: String = ""): String =
        this[key]?.toString() ?: fallback

    fun Map<String, Any?>.int(key: String, fallback: Int? = null): Int? =
        when (val v = this[key]) {
            is Int -> v
            is Number -> v.toInt()
            is String -> v.toIntOrNull() ?: fallback
            else -> fallback
        }
}
