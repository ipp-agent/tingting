package com.tinghu.tingshu.sources.dynamic

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.json.JSONArray
import org.json.JSONObject

/**
 * 自定义书源的规则描述（JSON 文件即一份书源）。
 *
 * 与 Dart 版 `lib/sources/dynamic/source_rule.dart` 字段一一对应：
 * * 每个请求是一条 URL 模板，`{keyword}` / `{id}` / `{category}` 会被替换；
 * * 字段取值支持三种写法：JSON 路径 `$.data.list[*].title`、
 *   正则 `regex:...`、普通字符串（可含占位符）；
 * * 列表项既可以是 JSON 数组，也可以是正则切出来的 HTML 片段。
 *
 * 解析优先走 kotlinx.serialization 的 [JsonObject]：它是保序的 `Map`，
 * 因此 `categories` 等字段的键顺序与源文件一致（Dart `jsonDecode` 同样保序）。
 */
data class SourceRule(
    val id: String,
    val name: String,
    val group: String = "自定义",
    val description: String = "",
    val home: String,
    val headers: Map<String, String> = emptyMap(),
    /** 模块名 → 列表 URL（相对 home 或绝对地址）。 */
    val categories: Map<String, String> = emptyMap(),
    val search: ListRule? = null,
    val catalog: ListRule? = null,
    val detail: DetailRule? = null,
    val play: PlayRule? = null,
) {
    val supportsSearch: Boolean get() = search != null

    val supportsCatalog: Boolean get() = categories.isNotEmpty() && catalog != null

    /** 返回第一条错误信息，null 表示合法。文案与 Dart 版逐字一致。 */
    fun validate(): String? {
        if (id.isEmpty()) return "缺少 id"
        if (!idPattern.matches(id)) return "id 只能包含字母、数字和下划线"
        if (name.isEmpty()) return "缺少 name"
        if (home.isEmpty() || !home.startsWith("http")) return "home 必须是 http(s) 地址"
        if (search == null && (catalog == null || categories.isEmpty())) {
            return "至少要配置 search 或 catalog（catalog 需要 categories）"
        }
        if (search != null && search.items.isEmpty()) return "search.items 不能为空"
        if (catalog != null && catalog.items.isEmpty()) return "catalog.items 不能为空"
        if (detail != null && detail.chapters.isEmpty()) return "detail.chapters 不能为空"
        if (play == null || play.audio.isEmpty()) return "play.audio 不能为空"
        return null
    }

    /** 有序 JSON 结构（字段顺序与 Dart `toJson` 一致）。 */
    internal fun toMap(): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        map["id"] = id
        map["name"] = name
        map["group"] = group
        map["description"] = description
        map["home"] = home
        if (headers.isNotEmpty()) map["headers"] = LinkedHashMap(headers)
        if (categories.isNotEmpty()) map["categories"] = LinkedHashMap(categories)
        search?.let { map["search"] = it.toMap() }
        catalog?.let { map["catalog"] = it.toMap() }
        detail?.let { map["detail"] = it.toMap() }
        play?.let { map["play"] = it.toMap() }
        return map
    }

    fun toJson(): JSONObject = toOrgJson(toMap()) as JSONObject

    /** 两空格缩进的 JSON 文本，对应 Dart 的 `JsonEncoder.withIndent('  ')`。 */
    fun encode(): String = RuleEngine.jsonEncodePretty(toMap())

    companion object {
        /**
         * 解析失败（不是合法 JSON 或顶层不是对象）返回 null；校验另见 [validate]。
         *
         * 使用 kotlinx.serialization 的严格解析：和 Dart `jsonDecode` 一样不接受
         * JSON 之后的尾随内容，同时保留对象字段的插入顺序。
         */
        fun tryParse(text: String): SourceRule? {
            return try {
                val element = Json.parseToJsonElement(text)
                if (element !is JsonObject) return null
                fromJson(element)
            } catch (_: Throwable) {
                null
            }
        }

        /**
         * 保序解析入口（Dart `SourceRule.fromJson` 的等价实现）。
         * 注意：这是 `Map<String, JsonElement>` 重载，与 [JSONObject] 重载互不冲突。
         */
        fun fromJson(json: JsonObject): SourceRule = SourceRule(
            id = dartTextOr(json["id"], "").trim(),
            name = dartTextOr(json["name"], "").trim(),
            group = dartTextOr(json["group"], "自定义").trim(),
            description = dartTextOr(json["description"], "").trim(),
            home = dartTextOr(json["home"], "").trim(),
            headers = orderedStringMap(json["headers"]),
            categories = orderedStringMap(json["categories"]),
            search = (json["search"] as? JsonObject)?.let { ListRule.fromJson(it) },
            catalog = (json["catalog"] as? JsonObject)?.let { ListRule.fromJson(it) },
            detail = (json["detail"] as? JsonObject)?.let { DetailRule.fromJson(it) },
            play = (json["play"] as? JsonObject)?.let { PlayRule.fromJson(it) },
        )

        fun fromJson(json: JSONObject): SourceRule = SourceRule(
            id = json.optString("id", "").trim(),
            name = json.optString("name", "").trim(),
            group = json.optString("group", "自定义").trim(),
            description = json.optString("description", "").trim(),
            home = json.optString("home", "").trim(),
            headers = stringMap(json.opt("headers")),
            categories = stringMap(json.opt("categories")),
            search = json.optJSONObject("search")?.let { ListRule.fromJson(it) },
            catalog = json.optJSONObject("catalog")?.let { ListRule.fromJson(it) },
            detail = json.optJSONObject("detail")?.let { DetailRule.fromJson(it) },
            play = json.optJSONObject("play")?.let { PlayRule.fromJson(it) },
        )

        private val idPattern = Regex("[A-Za-z0-9_]+")

        /**
         * 对应 Dart 的 `stringMap`：只接受 Map，值统一按字符串插值（null → "null"）。
         * 键值顺序保留为解析时的插入顺序。
         */
        private fun stringMap(raw: Any?): Map<String, String> {
            val result = LinkedHashMap<String, String>()
            when (raw) {
                is JSONObject -> {
                    val keys = raw.keys()
                    while (keys.hasNext()) {
                        val key = keys.next()
                        result[key] = raw.opt(key)?.toString() ?: "null"
                    }
                }
                is Map<*, *> -> raw.forEach { (key, value) ->
                    result["$key"] = value?.toString() ?: "null"
                }
            }
            return result
        }
    }
}

/** 搜索 / 分类列表的规则。 */
data class ListRule(
    val url: String,
    val items: String,
    val id: String = "",
    val title: String = "",
    val author: String = "",
    val cover: String = "",
    val description: String = "",
    /** 条目过滤：`$.format` 含 `MP3` 之类的子串匹配，用于 IA 的文件列表挑选。 */
    val wherePath: String = "",
    val whereContains: String = "",
) {
    internal fun toMap(): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        map["url"] = url
        map["items"] = items
        if (id.isNotEmpty()) map["id"] = id
        if (title.isNotEmpty()) map["title"] = title
        if (author.isNotEmpty()) map["author"] = author
        if (cover.isNotEmpty()) map["cover"] = cover
        if (description.isNotEmpty()) map["description"] = description
        if (wherePath.isNotEmpty() || whereContains.isNotEmpty()) {
            map["where"] = linkedMapOf<String, Any?>("path" to wherePath, "contains" to whereContains)
        }
        return map
    }

    fun toJson(): JSONObject = toOrgJson(toMap()) as JSONObject

    companion object {
        fun fromJson(json: JSONObject): ListRule {
            val where = json.optJSONObject("where")
            return ListRule(
                url = json.optString("url", ""),
                items = json.optString("items", ""),
                id = json.optString("id", ""),
                title = json.optString("title", ""),
                author = json.optString("author", ""),
                cover = json.optString("cover", ""),
                description = json.optString("description", ""),
                wherePath = where?.optString("path", "") ?: "",
                whereContains = where?.optString("contains", "") ?: "",
            )
        }

        /** 对应 Dart：子规则字段不做 trim、缺省为空串。 */
        fun fromJson(json: JsonObject): ListRule {
            val where = json["where"] as? JsonObject
            return ListRule(
                url = dartTextOr(json["url"], ""),
                items = dartTextOr(json["items"], ""),
                id = dartTextOr(json["id"], ""),
                title = dartTextOr(json["title"], ""),
                author = dartTextOr(json["author"], ""),
                cover = dartTextOr(json["cover"], ""),
                description = dartTextOr(json["description"], ""),
                wherePath = dartTextOr(where?.get("path"), ""),
                whereContains = dartTextOr(where?.get("contains"), ""),
            )
        }
    }
}

/** 详情页 / 目录的规则。 */
data class DetailRule(
    val url: String,
    val title: String = "",
    val author: String = "",
    val cover: String = "",
    val description: String = "",
    val chapters: String,
    val chapterId: String = "",
    val chapterTitle: String = "",
    val chapterUrl: String = "",
    /** 章节地址前缀，例如 `https://archive.org/download/{id}/`。 */
    val chapterUrlPrefix: String = "",
    /** 章节名后缀清理，正则，例如 `\\.mp3$`。 */
    val chapterTitleStrip: String = "",
    /** 章节条目过滤（同 [ListRule]）：`$.format` 含 `MP3`。 */
    val wherePath: String = "",
    val whereContains: String = "",
) {
    internal fun toMap(): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        map["url"] = url
        if (title.isNotEmpty()) map["title"] = title
        if (author.isNotEmpty()) map["author"] = author
        if (cover.isNotEmpty()) map["cover"] = cover
        if (description.isNotEmpty()) map["description"] = description
        map["chapters"] = chapters
        if (chapterId.isNotEmpty()) map["chapterId"] = chapterId
        if (chapterTitle.isNotEmpty()) map["chapterTitle"] = chapterTitle
        if (chapterUrl.isNotEmpty()) map["chapterUrl"] = chapterUrl
        // Dart 版 toJson 漏掉了下面三个字段，Kotlin 版补上以保证导出 / 同步不丢配置。
        if (chapterUrlPrefix.isNotEmpty()) map["chapterUrlPrefix"] = chapterUrlPrefix
        if (chapterTitleStrip.isNotEmpty()) map["chapterTitleStrip"] = chapterTitleStrip
        if (wherePath.isNotEmpty() || whereContains.isNotEmpty()) {
            map["where"] = linkedMapOf<String, Any?>("path" to wherePath, "contains" to whereContains)
        }
        return map
    }

    fun toJson(): JSONObject = toOrgJson(toMap()) as JSONObject

    companion object {
        fun fromJson(json: JSONObject): DetailRule {
            val where = json.optJSONObject("where")
            return DetailRule(
                url = json.optString("url", ""),
                title = json.optString("title", ""),
                author = json.optString("author", ""),
                cover = json.optString("cover", ""),
                description = json.optString("description", ""),
                chapters = json.optString("chapters", ""),
                chapterId = json.optString("chapterId", ""),
                chapterTitle = json.optString("chapterTitle", ""),
                chapterUrl = json.optString("chapterUrl", ""),
                chapterUrlPrefix = json.optString("chapterUrlPrefix", ""),
                chapterTitleStrip = json.optString("chapterTitleStrip", ""),
                wherePath = where?.optString("path", "") ?: "",
                whereContains = where?.optString("contains", "") ?: "",
            )
        }

        /** 对应 Dart：子规则字段不做 trim、缺省为空串。 */
        fun fromJson(json: JsonObject): DetailRule {
            val where = json["where"] as? JsonObject
            return DetailRule(
                url = dartTextOr(json["url"], ""),
                title = dartTextOr(json["title"], ""),
                author = dartTextOr(json["author"], ""),
                cover = dartTextOr(json["cover"], ""),
                description = dartTextOr(json["description"], ""),
                chapters = dartTextOr(json["chapters"], ""),
                chapterId = dartTextOr(json["chapterId"], ""),
                chapterTitle = dartTextOr(json["chapterTitle"], ""),
                chapterUrl = dartTextOr(json["chapterUrl"], ""),
                chapterUrlPrefix = dartTextOr(json["chapterUrlPrefix"], ""),
                chapterTitleStrip = dartTextOr(json["chapterTitleStrip"], ""),
                wherePath = dartTextOr(where?.get("path"), ""),
                whereContains = dartTextOr(where?.get("contains"), ""),
            )
        }
    }
}

/** 播放规则：请求哪一页、从里面怎么取音频地址。 */
data class PlayRule(
    /** 默认用章节的 url；留空即可。 */
    val url: String = "",
    val audio: String,
) {
    internal fun toMap(): Map<String, Any?> {
        val map = LinkedHashMap<String, Any?>()
        if (url.isNotEmpty()) map["url"] = url
        map["audio"] = audio
        return map
    }

    fun toJson(): JSONObject = toOrgJson(toMap()) as JSONObject

    companion object {
        fun fromJson(json: JSONObject): PlayRule =
            PlayRule(url = json.optString("url", ""), audio = json.optString("audio", ""))

        fun fromJson(json: JsonObject): PlayRule =
            PlayRule(url = dartTextOr(json["url"], ""), audio = dartTextOr(json["audio"], ""))
    }
}

/** 从 JSONObject 解析一份规则（对应 Dart 的 `SourceRule.fromJson`）。 */
fun parseRule(json: JSONObject): SourceRule = SourceRule.fromJson(json)

/** 从 JSON 文本解析一份规则；解析失败返回 null（对应 Dart 的 `SourceRule.tryParse`）。 */
fun parseRule(text: String): SourceRule? = SourceRule.tryParse(text)

// ------------------------------------------------------------------ 内部工具

/**
 * Dart 字符串插值 `'${value}'` 对 JSON 值的等价形式：
 * 字符串取原文、null 是 `"null"`、数组 `[a, b]`、对象 `{k: v}`。
 */
private fun dartInner(element: JsonElement?): String = when (element) {
    null, is JsonNull -> "null"
    is JsonPrimitive -> element.content
    is JsonArray -> element.joinToString(", ", "[", "]") { dartInner(it) }
    is JsonObject -> element.entries.joinToString(", ", "{", "}") { "${it.key}: ${dartInner(it.value)}" }
}

/** 对应 Dart `'${json['key'] ?? fallback}'`：缺省或 null 用 fallback，其余按 [dartInner]。 */
private fun dartTextOr(element: JsonElement?, fallback: String): String =
    if (element == null || element is JsonNull) fallback else dartInner(element)

/** 对应 Dart `stringMap`：仅对象有效，保序，值按 [dartInner] 字符串化。 */
private fun orderedStringMap(raw: JsonElement?): Map<String, String> {
    val result = LinkedHashMap<String, String>()
    if (raw is JsonObject) {
        for ((key, value) in raw) result[key] = dartInner(value)
    }
    return result
}

/** 把有序的普通 Kotlin 结构转成 org.json 对象树（保留给 `toJson()` 使用）。 */
private fun toOrgJson(value: Any?): Any? = when (value) {
    is Map<*, *> -> JSONObject().also { obj ->
        for ((key, item) in value) obj.put(key?.toString() ?: "null", toOrgJson(item))
    }
    is List<*> -> JSONArray().also { arr -> value.forEach { arr.put(toOrgJson(it)) } }
    else -> value
}
