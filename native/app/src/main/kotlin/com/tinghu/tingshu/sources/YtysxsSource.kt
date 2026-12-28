package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.TextUtils
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element
import java.net.URI

/**
 * 悦听有声书：WordPress 主题列表页 + AudioIgniter 音频列表。
 *
 * 书籍 = 一篇 WordPress 文章，章节来自详情页里每个播放器的公开曲目接口
 * `https://www.ytysxs.com/?audioigniter_playlist_id=<id>`。
 * 站内搜索会要求人机验证，因此不提供搜索，只做分类浏览与链接导入。
 */
class YtysxsSource(
    private val http: AppHttpClient = AppHttpClient.shared,
) : ContentSource {
    override val id: String = "ytysxs"
    override val name: String = "悦听有声书"
    override val description: String = "悦听有声书的公开书库，按分类浏览；站内搜索需人机验证，不支持搜索。"
    override val supportsSearch: Boolean = false
    override val supportsCatalog: Boolean = true
    override val supportsImport: Boolean = true
    override val categories: List<String> get() = CATEGORY_SLUGS.keys.toList()

    override suspend fun catalog(category: String, page: Int): List<Book> {
        val name = category.trim()
        if (name.isNotEmpty() && !CATEGORY_SLUGS.containsKey(name)) {
            throw IllegalStateException("悦听有声书没有这个分类：$name")
        }
        val body = http.getText(ytysxsListUrl(CATEGORY_SLUGS[name] ?: "", page))
        val document = ytysxsDocument(body, "分类页")
        val books = ytysxsBooks(document, name)
        if (books.isEmpty()) {
            throw IllegalStateException("悦听有声书页面结构已变化：$name 分类下没有解析到书目")
        }
        return books
    }

    override suspend fun detail(book: Book): Book {
        val url = if (book.sourceUrl.isNotEmpty()) book.sourceUrl else "${HOST}/${book.rawId}.html"
        val body = http.getText(ytysxsValidUri(url))
        val document = ytysxsDocument(body, "详情页")

        val playlists = ytysxsPlaylists(document)
        val pages = ArrayList<Pair<String, JSONArray>>()
        for (playlist in playlists.take(MAX_PLAYLISTS)) {
            pages.add(playlist to http.getJsonList(ytysxsValidUri(playlist)))
        }
        val chapters = ytysxsCollectChapters(pages)
        if (chapters.isEmpty()) {
            throw IllegalStateException("悦听有声书详情页没有解析到章节：${book.title}")
        }

        val meta = ytysxsMeta(document)
        return book.copyWith(
            title = meta.title.ifEmpty { book.title },
            author = book.author,
            coverUrl = meta.coverUrl,
            description = meta.description,
            category = meta.category.ifEmpty { book.category },
            chapters = chapters,
        )
    }

    override suspend fun resolve(book: Book, chapter: Chapter): Playable {
        val raw = chapter.extra["audio"]?.toString() ?: chapter.url ?: ""
        val url = TextUtils.fixUrl(raw)
        if (url.isEmpty()) throw IllegalStateException("该章节没有可播放的音频地址")
        return Playable(
            kind = PlayableKind.audio,
            url = url,
            headers = linkedMapOf(
                "Referer" to "$HOST/",
                "User-Agent" to AppHttpClient.USER_AGENT,
            ),
            mimeType = "audio/mpeg",
        )
    }

    override suspend fun importLink(input: String): Book? {
        val url = TextUtils.extractUrl(input) ?: return null
        val rawId = ytysxsBookId(url) ?: return null
        if (!url.contains("ytysxs.com")) return null
        return detail(
            Book.create(
                sourceId = id,
                rawId = rawId,
                title = "悦听有声书 $rawId",
                sourceUrl = url,
            ),
        )
    }

    companion object {
        internal const val HOST = "https://www.ytysxs.com"

        /** 详情页最多展开多少个播放器，避免异常页面触发大量请求。 */
        internal const val MAX_PLAYLISTS = 20

        internal val CATEGORY_SLUGS: Map<String, String> = linkedMapOf(
            "仙俠" to "xianxia",
            "玄幻" to "xuanhuan",
            "歷史" to "lishi",
            "言情" to "yanqing",
            "都市" to "dushi",
            "靈異" to "kbly",
            "科幻" to "kehuan",
        )
    }
}

internal fun ytysxsListUrl(slug: String, page: Int): String {
    val base = if (slug.isEmpty()) "/" else "/$slug/"
    val path = if (page > 1) "${base}page/$page/" else base
    return "${YtysxsSource.HOST}$path"
}

internal fun ytysxsBookId(url: String): String? =
    Regex("/(\\d+)\\.html").find(url)?.groupValues?.get(1)

internal fun ytysxsAbsoluteUrl(href: String): String = when {
    href.startsWith("http") -> href
    href.startsWith("//") -> "https:$href"
    href.startsWith("/") -> "${YtysxsSource.HOST}$href"
    else -> "${YtysxsSource.HOST}/$href"
}

/** 校验后的最终请求地址（保持 fixUrl 之后的原值），无效时抛出与 Dart 一致的异常。 */
internal fun ytysxsValidUri(value: String): String {
    val fixed = TextUtils.fixUrl(value)
    val uri = try {
        URI(fixed)
    } catch (_: Throwable) {
        null
    }
    if (uri == null || uri.scheme.isNullOrEmpty() || uri.host.isNullOrEmpty()) {
        throw IllegalStateException("悦听有声书地址无效：$value")
    }
    return fixed
}

private fun ytysxsDocument(body: String, what: String): Document {
    if (body.trim().isEmpty()) {
        throw IllegalStateException("悦听有声书${what}返回了空页面")
    }
    return Jsoup.parse(body)
}

/** CSS `[rel~="category"]` 的按词匹配（jsoup 的 `~=` 是正则，语义不同）。 */
private fun ytysxsCategoryLink(root: Element): Element? =
    root.select("a[rel]").firstOrNull { anchor ->
        anchor.attr("rel").split(Regex("\\s+")).any { it == "category" }
    }

private fun ytysxsAttrOrNull(element: Element?, name: String): String? =
    if (element != null && element.hasAttr(name)) element.attr(name) else null

/** 封面可能写在 `<img>` 上，也可能只写在懒加载容器的 `data-src` 上。 */
private fun ytysxsImageUrl(article: Element, image: Element?): String {
    val raw = (
        ytysxsAttrOrNull(image, "data-src")
            ?: ytysxsAttrOrNull(image, "data-original")
            ?: ytysxsAttrOrNull(image, "src")
            ?: article.selectFirst("[data-src]")?.let { if (it.hasAttr("data-src")) it.attr("data-src") else null }
            ?: ""
        ).trim()
    return TextUtils.fixUrl(raw)
}

internal fun ytysxsBooks(document: Document, category: String): List<Book> {
    val books = ArrayList<Book>()
    val seen = HashSet<String>()
    for (article in document.select("article")) {
        val link = article.selectFirst(".grid-title a[href]")
            ?: article.selectFirst("h2 a[href]")
            ?: article.selectFirst("a[href]")
            ?: continue
        val href = ytysxsAbsoluteUrl(link.attr("href"))
        val rawId = ytysxsBookId(href) ?: continue
        if (!seen.add(rawId)) continue
        val image = article.selectFirst("img")
        val tag = ytysxsCategoryLink(article)
        val time = article.selectFirst("time")
        val tagText = tag?.text()?.trim() ?: ""
        books.add(
            Book.create(
                sourceId = "ytysxs",
                rawId = rawId,
                title = link.text().trim(),
                coverUrl = ytysxsImageUrl(article, image),
                description = "",
                sourceUrl = href,
                category = if (tagText.isNotEmpty()) tagText else category,
                extra = mapOf("updated" to (time?.attr("datetime") ?: "")),
            ),
        )
    }
    return books
}

internal fun parseYtysxsBooks(html: String, category: String = ""): List<Book> =
    ytysxsBooks(Jsoup.parse(html), category)

internal fun ytysxsPlaylists(document: Document): List<String> {
    val playlists = ArrayList<String>()
    for (node in document.select("[data-tracks-url]")) {
        val value = node.attr("data-tracks-url").trim()
        if (value.isEmpty() || playlists.contains(value)) continue
        playlists.add(value)
    }
    return playlists
}

internal fun parseYtysxsPlaylists(html: String): List<String> =
    ytysxsPlaylists(Jsoup.parse(html))

internal data class YtysxsDetailMeta(
    val title: String,
    val category: String,
    val coverUrl: String,
    val description: String,
)

private fun ytysxsMetaContent(document: Document, attr: String, name: String): String {
    val node = document.selectFirst("meta[$attr=\"$name\"]") ?: return ""
    return TextUtils.fixUrl(node.attr("content").trim())
}

internal fun ytysxsMeta(document: Document): YtysxsDetailMeta = YtysxsDetailMeta(
    title = document.selectFirst("h1.entry-title")?.text()?.trim() ?: "",
    category = ytysxsCategoryLink(document)?.text()?.trim() ?: "",
    coverUrl = ytysxsMetaContent(document, "property", "og:image"),
    description = ytysxsMetaContent(document, "name", "description"),
)

internal fun parseYtysxsDetailMeta(html: String): YtysxsDetailMeta =
    ytysxsMeta(Jsoup.parse(html))

private fun ytysxsJsonText(obj: JSONObject, key: String): String {
    val value = obj.opt(key)
    return if (value == null || value == JSONObject.NULL) "" else value.toString().trim()
}

/**
 * 合并多个播放器接口返回的曲目：按 `audio` 去重、跳过空地址，
 * 章节标题为空时回退到原始 `audio`，最后按标题自然排序。
 */
internal fun ytysxsCollectChapters(pages: List<Pair<String, JSONArray>>): List<Chapter> {
    val chapters = ArrayList<Chapter>()
    val seen = HashSet<String>()
    for ((playlist, tracks) in pages) {
        for (index in 0 until tracks.length()) {
            val raw = tracks.optJSONObject(index) ?: continue
            val audio = ytysxsJsonText(raw, "audio")
            if (audio.isEmpty() || !seen.add(audio)) continue
            val title = ytysxsJsonText(raw, "title")
            chapters.add(
                Chapter(
                    id = audio,
                    title = title.ifEmpty { audio },
                    url = TextUtils.fixUrl(audio),
                    extra = mapOf(
                        "artist" to ytysxsJsonText(raw, "subtitle"),
                        "cover" to TextUtils.fixUrl(ytysxsJsonText(raw, "cover")),
                        "playlist" to playlist,
                    ),
                ),
            )
        }
    }
    return chapters.sortedWith(Comparator { a, b -> TextUtils.naturalCompare(a.title, b.title) })
}

internal fun parseYtysxsTracks(json: String, playlist: String = ""): List<Chapter> =
    ytysxsCollectChapters(listOf(playlist to JSONArray(json)))
