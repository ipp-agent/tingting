package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.TextUtils
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element
import java.net.URI

/**
 * 评书随身听：Z-BlogPHP 站点，书目按「演员」分栏。
 *
 * 书目 = `/<演员>-<书名>.html`，章节来自分卷页里 APlayer 初始化脚本的
 * `audio` 数组（`name` / `artist` / `url`）。音频走 `audio.psmp3.com`，
 * 播放时需要桌面站点 Referer。站内搜索被 Cloudflare 人机验证拦截，不提供搜索。
 */
class Psmp3Source(
    private val http: AppHttpClient = AppHttpClient.shared,
) : ContentSource {
    override val id: String = "psmp3"
    override val name: String = "评书随身听"
    override val description: String = "评书随身听（单田芳、袁阔成等）公开书目，按演员浏览；不支持站内搜索。"
    override val supportsSearch: Boolean = false
    override val supportsCatalog: Boolean = true
    override val supportsImport: Boolean = true
    override val categories: List<String> get() = ARTIST_SLUGS.keys.toList()

    override suspend fun catalog(category: String, page: Int): List<Book> {
        val name = category.trim()
        val slug = ARTIST_SLUGS[name]
        if (name.isNotEmpty() && slug == null) {
            throw IllegalStateException("评书随身听没有这个分类：$name")
        }
        if (slug == null) {
            // 无分类时取首页「最近更新」，从每集的分栏链接里反推书目。
            val body = http.getText(if (page > 1) "$HOST/page/$page.html" else "$HOST/")
            val document = psmp3Document(body, "首页")
            val books = psmp3IndexBooks(document)
            if (books.isEmpty()) throw IllegalStateException("评书随身听首页结构已变化：没有解析到书目")
            return books
        }
        val body = http.getText(if (page > 1) "$HOST/$slug/$page.html" else "$HOST/$slug.html")
        val document = psmp3Document(body, "分类页")
        val books = psmp3NavBooks(document)
        if (books.isEmpty()) throw IllegalStateException("评书随身听「$name」下没有解析到书目")
        return books
    }

    override suspend fun detail(book: Book): Book {
        val slug = book.extra["slug"]?.toString() ?: book.rawId
        val url = if (book.sourceUrl.isNotEmpty()) book.sourceUrl else "$HOST/$slug.html"
        val body = http.getText(psmp3ValidUri(url))
        val document = psmp3Document(body, "详情页")

        val parts = psmp3Parts(document, slug)
        val pages = ArrayList<Psmp3PartPage>()
        for (part in parts.take(MAX_PARTS)) {
            pages.add(Psmp3PartPage(part, http.getText(psmp3ValidUri(part))))
        }
        val chapters = buildPsmp3Chapters(pages)
        if (chapters.isEmpty()) {
            throw IllegalStateException("评书随身听详情页没有解析到章节：${book.title}")
        }

        val meta = psmp3Meta(document)
        return book.copyWith(
            title = meta.title.ifEmpty { book.title },
            description = meta.description,
            chapters = chapters,
            extra = book.extra + mapOf(
                "slug" to slug,
                "parts" to parts.size,
            ),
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
        val slug = psmp3ImportSlug(input) ?: return null
        return detail(
            Book.create(
                sourceId = id,
                rawId = slug,
                title = slug,
                author = psmp3ArtistOf(slug),
                sourceUrl = "$HOST/$slug.html",
                extra = mapOf("slug" to slug),
            ),
        )
    }

    companion object {
        internal const val HOST = "https://www.psmp3.com"

        /** 一个书目按回数分卷，每卷一张 APlayer 列表；上限避免异常页面狂发请求。 */
        internal const val MAX_PARTS = 12

        internal val ARTIST_SLUGS: Map<String, String> = linkedMapOf(
            "单田芳" to "stf",
            "袁阔成" to "ykc",
            "田连元" to "tly",
            "刘兰芳" to "llf",
            "连丽如" to "llr",
            "张少佐" to "zsz",
            "田战义" to "tzy",
        )

        internal val BOOK_PATH: Regex = Regex("^/([a-z]+)-([a-z0-9]+)\\.html\$")
        internal val PART_PATH: Regex = Regex("^/([a-z]+-[a-z0-9]+)/([a-z0-9-]+)\\.html\$")
        internal val OBJECT_PATTERN: Regex = Regex("\\{[^{}]*\\}")
        internal val NAME_PATTERN: Regex = Regex("""name\s*:\s*["']([^"']*)["']""")
        internal val ARTIST_PATTERN: Regex = Regex("""artist\s*:\s*["']([^"']*)["']""")
        internal val URL_PATTERN: Regex = Regex("""url\s*:\s*["']([^"']*)["']""")
    }
}

internal data class Psmp3Track(
    val name: String,
    val artist: String,
    val url: String,
)

internal data class Psmp3PartPage(
    val url: String,
    val html: String,
)

internal data class Psmp3DetailMeta(
    val title: String,
    val description: String,
)

internal fun psmp3ArtistOf(rawId: String): String {
    val prefix = rawId.split('-').first()
    for ((artist, slug) in Psmp3Source.ARTIST_SLUGS) {
        if (slug == prefix) return artist
    }
    return ""
}

internal fun psmp3AbsoluteUrl(href: String): String = when {
    href.startsWith("http") -> href
    href.startsWith("//") -> "https:$href"
    href.startsWith("/") -> "${Psmp3Source.HOST}$href"
    else -> "${Psmp3Source.HOST}/$href"
}

/** 取 URL 的 path 部分，拒绝站外链接。 */
internal fun psmp3PathOf(url: String): String? {
    val uri = try {
        URI(TextUtils.fixUrl(url))
    } catch (_: Throwable) {
        return null
    }
    val host = uri.host
    if (host.isNullOrEmpty()) return null
    if (!host.lowercase().endsWith("psmp3.com")) return null
    return uri.path ?: ""
}

internal fun psmp3ValidUri(value: String): String {
    val fixed = TextUtils.fixUrl(value)
    val uri = try {
        URI(fixed)
    } catch (_: Throwable) {
        null
    }
    if (uri == null || uri.scheme.isNullOrEmpty() || uri.host.isNullOrEmpty()) {
        throw IllegalStateException("评书随身听地址无效：$value")
    }
    return fixed
}

private fun psmp3Document(body: String, what: String): Document {
    if (body.trim().isEmpty()) {
        throw IllegalStateException("评书随身听${what}返回了空页面")
    }
    return Jsoup.parse(body)
}

private fun psmp3Book(anchor: Element, title: String): Book? {
    val href = psmp3AbsoluteUrl(anchor.attr("href"))
    val path = psmp3PathOf(href) ?: return null
    val match = Psmp3Source.BOOK_PATH.find(path) ?: return null
    val rawId = "${match.groupValues[1]}-${match.groupValues[2]}"
    val artist = psmp3ArtistOf(rawId)
    return Book.create(
        sourceId = "psmp3",
        rawId = rawId,
        title = title.ifEmpty { rawId },
        author = artist,
        sourceUrl = href,
        category = artist,
        extra = mapOf("slug" to rawId),
    )
}

/** 首页每集条目里带一条书目链接（`div.fenli > a`），去重后即书目列表。 */
internal fun psmp3IndexBooks(document: Document): List<Book> {
    val books = ArrayList<Book>()
    val seen = HashSet<String>()
    for (anchor in document.select(".fenli a[href]")) {
        val book = psmp3Book(anchor, anchor.text().trim()) ?: continue
        if (!seen.add(book.rawId)) continue
        books.add(book)
    }
    return books
}

internal fun parsePsmp3IndexBooks(html: String): List<Book> =
    psmp3IndexBooks(Jsoup.parse(html))

/** 分类页顶部导航列出该演员的全部书目。 */
private fun psmp3NavBooks(document: Document): List<Book> {
    val books = ArrayList<Book>()
    val seen = HashSet<String>()
    for (anchor in document.select(".list-nav a[href]")) {
        val title = anchor.attr("title").trim()
        val book = psmp3Book(anchor, title) ?: continue
        if (!seen.add(book.rawId)) continue
        books.add(book)
    }
    return books
}

internal fun parsePsmp3NavBooks(html: String): List<Book> =
    psmp3NavBooks(Jsoup.parse(html))

/** 详情页 `h2 a[href]` 中指向当前书目的分卷地址（保持顺序、按完整 URL 去重）。 */
internal fun psmp3Parts(document: Document, slug: String): List<String> {
    val parts = ArrayList<String>()
    for (anchor in document.select("h2 a[href]")) {
        val href = psmp3AbsoluteUrl(anchor.attr("href"))
        val path = psmp3PathOf(href) ?: continue
        val match = Psmp3Source.PART_PATH.find(path) ?: continue
        if (match.groupValues[1] != slug) continue
        if (parts.contains(href)) continue
        parts.add(href)
    }
    return parts
}

internal fun parsePsmp3Parts(html: String, slug: String): List<String> =
    psmp3Parts(Jsoup.parse(html), slug)

/** 从分卷页的 APlayer 初始化脚本里取曲目，`audio: [{name, artist, url}]`。 */
internal fun psmp3Tracks(page: String): List<Psmp3Track> {
    val tracks = ArrayList<Psmp3Track>()
    var cursor = 0
    while (true) {
        val start = page.indexOf("new APlayer(", cursor)
        if (start < 0) break
        val end = page.indexOf("</script>", start)
        val block = page.substring(start, if (end < 0) page.length else end)
        cursor = if (end < 0) page.length else end
        val listStart = block.indexOf("audio")
        val region = if (listStart < 0) block else block.substring(listStart)
        for (match in Psmp3Source.OBJECT_PATTERN.findAll(region)) {
            val item = match.value
            val url = TextUtils.fixUrl(Psmp3Source.URL_PATTERN.find(item)?.groupValues?.get(1) ?: "")
            if (url.isEmpty()) continue
            tracks.add(
                Psmp3Track(
                    name = (Psmp3Source.NAME_PATTERN.find(item)?.groupValues?.get(1) ?: "").trim(),
                    artist = (Psmp3Source.ARTIST_PATTERN.find(item)?.groupValues?.get(1) ?: "").trim(),
                    url = url,
                ),
            )
        }
    }
    return tracks
}

/** 合并各分卷的曲目：按音频地址去重，标题为空回退到音频地址，最后按标题自然排序。 */
internal fun buildPsmp3Chapters(pages: List<Psmp3PartPage>): List<Chapter> {
    val chapters = ArrayList<Chapter>()
    val seen = HashSet<String>()
    for (page in pages) {
        for (track in psmp3Tracks(page.html)) {
            if (track.url.isEmpty() || !seen.add(track.url)) continue
            chapters.add(
                Chapter(
                    id = track.url,
                    title = track.name.ifEmpty { track.url },
                    url = track.url,
                    extra = mapOf(
                        "artist" to track.artist,
                        "part" to page.url,
                    ),
                ),
            )
        }
    }
    return chapters.sortedWith(Comparator { a, b -> TextUtils.naturalCompare(a.title, b.title) })
}

internal fun psmp3Meta(document: Document): Psmp3DetailMeta = Psmp3DetailMeta(
    title = document.selectFirst(".sitemap a:last-child")?.text()?.trim() ?: "",
    description = document.selectFirst("meta[name=\"description\"]")?.attr("content")?.trim() ?: "",
)

internal fun parsePsmp3DetailMeta(html: String): Psmp3DetailMeta =
    psmp3Meta(Jsoup.parse(html))

/** 从分享文案中识别书目 slug：书目页取 `演员-书名`，分卷页取路径第一段。 */
internal fun psmp3ImportSlug(input: String): String? {
    val url = TextUtils.extractUrl(input) ?: return null
    if (!url.contains("psmp3.com")) return null
    val path = psmp3PathOf(url) ?: return null
    val book = Psmp3Source.BOOK_PATH.find(path)
    if (book != null) return "${book.groupValues[1]}-${book.groupValues[2]}"
    val part = Psmp3Source.PART_PATH.find(path) ?: return null
    return part.groupValues[1]
}
