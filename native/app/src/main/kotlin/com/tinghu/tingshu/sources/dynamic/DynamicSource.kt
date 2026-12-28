package com.tinghu.tingshu.sources.dynamic

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.SourceContext
import com.tinghu.tingshu.core.TextUtils
import kotlin.math.abs

/**
 * 动态书源需要的 HTTP 取文本能力。默认走 [AppHttpClient.shared]；
 * 单测（不依赖 Android / 真实网络）可以注入假实现。
 */
fun interface DynamicFetcher {
    suspend fun getText(url: String, headers: Map<String, String>): String

    companion object {
        val default: DynamicFetcher = DynamicFetcher { url, headers ->
            AppHttpClient.shared.getText(url, headers)
        }
    }
}

/**
 * 由 JSON 规则驱动的书源，对应 Dart 版 `lib/sources/dynamic/dynamic_source.dart`。
 *
 * 软件本身不带内容，用户可以在「自定义书源」里粘贴一份规则，
 * 由它来描述搜索、目录、详情与音频地址怎么取。
 *
 * @param rule 解析后的规则。
 * @param idPrefix 注册时的 id 前缀：用户自定义规则是 `custom_`，随应用编译的内置规则是
 *   `builtin_`，两条通道互不覆盖（与 Dart 版一致）。
 * @param fetcher 取网页 / 接口文本的实现；默认使用 [AppHttpClient.shared]。
 */
class DynamicSource(
    val rule: SourceRule,
    private val idPrefix: String = "custom_",
    private val fetcher: DynamicFetcher = DynamicFetcher.default,
) : ContentSource {
    /** 加前缀，避免和内置源 id 撞车。 */
    override val id: String get() = "$idPrefix${rule.id}"

    override val name: String get() = rule.name

    override val description: String
        get() = if (rule.description.isEmpty()) "自定义书源（JSON 规则）" else rule.description

    override val group: String get() = rule.group

    override val supportsSearch: Boolean get() = rule.search != null

    override val supportsCatalog: Boolean get() = rule.supportsCatalog

    override val supportsImport: Boolean get() = false

    override val categories: List<String> get() = rule.categories.keys.toList()

    override fun configure(context: SourceContext) {}

    /** 默认浏览器 UA + 规则里的自定义请求头（规则同名头覆盖 UA）。 */
    private val requestHeaders: Map<String, String> = LinkedHashMap<String, String>().apply {
        put("User-Agent", AppHttpClient.USER_AGENT)
        putAll(rule.headers)
    }

    override suspend fun search(keyword: String, page: Int): List<Book> {
        val searchRule = rule.search ?: return emptyList()
        val word = keyword.trim()
        if (word.isEmpty()) return emptyList()
        val vars = linkedMapOf(
            "keyword" to RuleEngine.encodeQueryComponent(word),
            "keyword|raw" to word,
            "page" to page.toString(),
        )
        val url = RuleEngine.absolute(rule.home, RuleEngine.fill(searchRule.url, vars))
        val text = fetcher.getText(url, requestHeaders)
        return booksFrom(text, searchRule, "搜索：$word", vars)
    }

    override suspend fun catalog(category: String, page: Int): List<Book> {
        if (!rule.supportsCatalog || page > 1) return emptyList()
        val categories = rule.categories
        val name = if (categories.containsKey(category)) category else categories.keys.first()
        val path = categories[name] ?: return emptyList()
        val vars = linkedMapOf(
            "category" to RuleEngine.encodeQueryComponent(name),
            "category|raw" to name,
            "page" to page.toString(),
        )
        val url = RuleEngine.absolute(rule.home, RuleEngine.fill(path, vars))
        val text = fetcher.getText(url, requestHeaders)
        // supportsCatalog 已保证 catalog 非空。
        return booksFrom(text, rule.catalog!!, name, vars)
    }

    /** 按规则里的 `where`（路径 + 子串）过滤条目，用于从混合文件列表里挑格式。 */
    private fun filterWhere(items: List<Any?>, path: String, contains: String): List<Any?> {
        if (path.isEmpty() || contains.isEmpty()) return items
        return items.filter { item ->
            if (item !is Map<*, *>) return@filter true
            val value = RuleEngine.path(item, path)
            value?.toString()?.contains(contains) ?: false
        }
    }

    private fun booksFrom(
        text: String,
        listRule: ListRule,
        category: String,
        vars: Map<String, String>,
    ): List<Book> {
        val blocks = filterWhere(
            RuleEngine.items(text, listRule.items),
            listRule.wherePath,
            listRule.whereContains,
        )
        val books = ArrayList<Book>(blocks.size)
        for ((index, block) in blocks.withIndex()) {
            val title = RuleEngine.extract(block, listRule.title, vars) ?: continue
            if (title.trim().isEmpty()) continue
            val extractedId = RuleEngine.extract(block, listRule.id, vars)
            val rawId = if (extractedId != null && extractedId.trim().isNotEmpty()) {
                extractedId.trim()
            } else {
                // Dart 用 title.hashCode.abs() 做兜底 id；两边哈希值不同，只保证本端稳定。
                "${abs(title.hashCode().toLong())}-$index"
            }
            val cover = RuleEngine.extract(block, listRule.cover, vars) ?: ""
            val author = RuleEngine.extract(block, listRule.author, vars) ?: ""
            val description = RuleEngine.extract(block, listRule.description, vars) ?: ""
            books.add(
                Book.create(
                    sourceId = id,
                    rawId = rawId,
                    title = TextUtils.stripHtml(title).trim(),
                    author = TextUtils.stripHtml(author).trim(),
                    coverUrl = RuleEngine.absolute(rule.home, cover),
                    description = TextUtils.stripHtml(description).trim(),
                    category = category,
                    sourceUrl = rule.home,
                )
            )
        }
        return books
    }

    override suspend fun detail(book: Book): Book {
        val detailRule = rule.detail ?: return book
        val vars = linkedMapOf(
            "id" to book.rawId,
            "bookId" to book.rawId,
            "keyword" to RuleEngine.encodeQueryComponent(book.title),
            "keyword|raw" to book.title,
        )
        val url = RuleEngine.absolute(rule.home, RuleEngine.fill(detailRule.url, vars))
        val text = fetcher.getText(url, requestHeaders)

        // 响应能当 JSON 解析就按 JSON 路径取值，否则保留原文给正则 / 字面值使用。
        val decoded: Any? = try {
            RuleEngine.parseJson(text)
        } catch (_: Throwable) {
            text
        }
        /** 详情字段：`$` 走 JSON 路径、`regex:` 走正则、其他按字面值（占位符不替换，同 Dart）。 */
        fun pick(field: String): String? {
            if (field.isEmpty()) return null
            if (field.startsWith("\$")) {
                val value = RuleEngine.path(decoded, field)
                return if (value == null) null else RuleEngine.stringify(value)
            }
            if (field.startsWith("regex:")) return RuleEngine.regex(text, field)
            return field
        }

        val blocks = filterWhere(
            RuleEngine.items(text, detailRule.chapters),
            detailRule.wherePath,
            detailRule.whereContains,
        )
        val strip = if (detailRule.chapterTitleStrip.isEmpty()) {
            null
        } else {
            Regex(detailRule.chapterTitleStrip)
        }
        val chapters = ArrayList<Chapter>(blocks.size)
        for ((index, block) in blocks.withIndex()) {
            val chapterId = RuleEngine.extract(block, detailRule.chapterId, vars) ?: index.toString()
            var chapterTitle =
                RuleEngine.extract(block, detailRule.chapterTitle, vars) ?: "第 ${index + 1} 集"
            if (strip != null) chapterTitle = strip.replace(chapterTitle, "")
            val chapterUrlRaw = RuleEngine.extract(block, detailRule.chapterUrl, vars) ?: ""
            val chapterUrl = if (chapterUrlRaw.isEmpty()) {
                url
            } else {
                RuleEngine.absolute(
                    rule.home,
                    if (detailRule.chapterUrlPrefix.isEmpty()) {
                        chapterUrlRaw
                    } else {
                        // 前缀模板里可用 {id} 指代书本身的 rawId。
                        detailRule.chapterUrlPrefix.replace("{id}", book.rawId) + chapterUrlRaw
                    },
                )
            }
            chapters.add(
                Chapter(
                    id = chapterId,
                    title = TextUtils.stripHtml(chapterTitle).trim(),
                    url = chapterUrl,
                    extra = mapOf("playPage" to chapterUrl),
                )
            )
        }

        return book.copyWith(
            title = pick(detailRule.title) ?: book.title,
            author = pick(detailRule.author) ?: book.author,
            coverUrl = RuleEngine.absolute(rule.home, pick(detailRule.cover) ?: book.coverUrl),
            description = pick(detailRule.description) ?: book.description,
            sourceUrl = url,
            chapters = chapters,
        )
    }

    override suspend fun resolve(book: Book, chapter: Chapter): Playable {
        val playRule = rule.play ?: throw IllegalStateException("这个书源没有配置播放规则")
        val vars = linkedMapOf(
            "id" to book.rawId,
            "bookId" to book.rawId,
            "chapterId" to chapter.id,
            "chapterUrl" to (chapter.url ?: ""),
            "keyword" to RuleEngine.encodeQueryComponent(book.title),
            "keyword|raw" to book.title,
        )
        // audio 规则是只含 {chapterUrl} 的模板：章节地址本身就是音频地址，
        // 不用再请求一次页面（播客 enclosure、IA 直链这类）。
        // 注意：Dart 原版这里写的是 r'\$'（反斜杠 + 美元），语义上是「不以 \$ 开头」，
        // 这里保持相同写法以与 Dart 行为一致。
        val audioRule = playRule.audio
        val directAudio = !audioRule.startsWith("\\\$") &&
            !audioRule.startsWith("regex:") &&
            audioRule.contains("{chapterUrl}")
        var audio: String? = if (directAudio) RuleEngine.fill(audioRule, vars) else null

        val pageUrl = if (directAudio) {
            ""
        } else if (playRule.url.isEmpty()) {
            chapter.url ?: book.sourceUrl
        } else {
            RuleEngine.absolute(rule.home, RuleEngine.fill(playRule.url, vars))
        }
        if (!directAudio && pageUrl.isEmpty()) {
            throw IllegalStateException("没有可请求的播放页地址")
        }

        val text = if (directAudio) {
            ""
        } else {
            fetcher.getText(
                pageUrl,
                LinkedHashMap<String, String>().apply {
                    putAll(requestHeaders)
                    put("Referer", pageUrl)
                },
            )
        }

        if (audioRule.startsWith("\$")) {
            try {
                val value = RuleEngine.path(RuleEngine.parseJson(text), audioRule)
                // 路径落在数组上时取第一个，避免把整个数组拼成地址。
                audio = when (value) {
                    is List<*> -> value.firstOrNull()?.let { RuleEngine.stringify(it) }
                    null -> null
                    else -> RuleEngine.stringify(value)
                }
            } catch (_: Throwable) {
                audio = null
            }
        } else {
            audio = RuleEngine.extract(text, audioRule, vars)
        }
        val picked = audio
        if (picked == null || picked.trim().isEmpty()) {
            throw IllegalStateException("按规则没有取到音频地址，检查 play.audio")
        }
        val url = RuleEngine.absolute(rule.home, picked.trim())
        return Playable(
            kind = PlayableKind.audio,
            url = url,
            headers = LinkedHashMap<String, String>().apply {
                putAll(requestHeaders)
                put("Referer", pageUrl)
            },
            mimeType = when {
                url.contains(".m3u8") -> "application/vnd.apple.mpegurl"
                url.contains(".mp3") -> "audio/mpeg"
                else -> "audio/mp4"
            },
        )
    }
}
