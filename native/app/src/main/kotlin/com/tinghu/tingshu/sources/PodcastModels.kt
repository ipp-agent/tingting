package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.TextUtils
import org.json.JSONArray
import org.json.JSONObject
import org.w3c.dom.Document
import org.w3c.dom.Element
import org.w3c.dom.Node
import org.xml.sax.ErrorHandler
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.SAXParseException
import java.io.IOException
import java.io.StringReader
import javax.xml.XMLConstants
import javax.xml.parsers.DocumentBuilderFactory

/** 本地音频 / WebDAV 共用的音频扩展名集合（与 Dart 版两个源里的常量一致）。 */
internal val AUDIO_EXTENSIONS: Set<String> = setOf(
    "mp3", "m4a", "aac", "wma", "ogg", "oga", "flac", "opus", "wav", "mp4",
)

/** XML 解析失败（对应 Dart xml 包抛出的 FormatException）。 */
internal class PodcastXmlException(message: String) : Exception(message)

/** RSS/Atom 解析失败（对应 Dart 版 `FormatException('RSS/Atom 解析失败：...')`）。 */
internal class RssParseException(message: String) : Exception(message)

/**
 * 极简 XML DOM 工具：RSS/Atom 与 WebDAV PROPFIND 都按「本地名」匹配元素和属性，
 * 以兼容 `itunes:duration`、`d:response`、默认命名空间等写法。
 *
 * 只用 `javax.xml.parsers`（JDK 与 Android 都内置），不引入新依赖。
 */
internal object PodcastXml {
    fun parse(raw: String): Document {
        val factory = DocumentBuilderFactory.newInstance()
        factory.isNamespaceAware = true
        factory.isExpandEntityReferences = false
        // 不加载外部实体 / DTD，避免 XXE；个别平台不支持某些 feature/attribute 时忽略。
        trySetFeature(factory, "http://xml.org/sax/features/external-general-entities", false)
        trySetFeature(factory, "http://xml.org/sax/features/external-parameter-entities", false)
        trySetFeature(factory, "http://apache.org/xml/features/nonvalidating/load-external-dtd", false)
        trySetFeature(factory, XMLConstants.FEATURE_SECURE_PROCESSING, true)
        // Android 的 javax.xml.XMLConstants 没有这两个常量，直接使用 JAXP 属性名字符串。
        try { factory.setAttribute("http://javax.xml.XMLConstants/property/accessExternalDTD", "") } catch (_: Throwable) {}
        try { factory.setAttribute("http://javax.xml.XMLConstants/property/accessExternalSchema", "") } catch (_: Throwable) {}

        val builder = try {
            factory.newDocumentBuilder()
        } catch (e: Exception) {
            throw PodcastXmlException(e.message ?: "XML 解析器不可用")
        }
        builder.setEntityResolver { _, _ -> InputSource(StringReader("")) }
        builder.setErrorHandler(object : ErrorHandler {
            override fun warning(exception: SAXParseException) {}
            override fun error(exception: SAXParseException) { throw exception }
            override fun fatalError(exception: SAXParseException) { throw exception }
        })
        return try {
            builder.parse(InputSource(StringReader(raw)))
        } catch (e: SAXException) {
            throw PodcastXmlException(e.message ?: "XML 解析失败")
        } catch (e: IOException) {
            throw PodcastXmlException(e.message ?: "XML 解析失败")
        }
    }

    private fun trySetFeature(factory: DocumentBuilderFactory, name: String, value: Boolean) {
        try {
            factory.setFeature(name, value)
        } catch (_: Throwable) {
            // Android 上并非所有 JAXP feature 都受支持
        }
    }

    /** 元素的本地名（去掉命名空间前缀）；没有本地名时退回 nodeName。 */
    fun localName(node: Node): String {
        val local = node.localName
        if (!local.isNullOrEmpty()) return local
        val name = node.nodeName ?: ""
        val index = name.indexOf(':')
        return if (index >= 0) name.substring(index + 1) else name
    }

    /** 直接子元素（文档顺序）。 */
    fun children(el: Element): List<Element> {
        val result = ArrayList<Element>()
        var node = el.firstChild
        while (node != null) {
            if (node is Element) result.add(node)
            node = node.nextSibling
        }
        return result
    }

    /** 本地名等于 [localName] 的直接子元素。 */
    fun childElements(el: Element, localName: String): List<Element> =
        children(el).filter { localName(it) == localName }

    fun firstChild(el: Element, localName: String): Element? =
        children(el).firstOrNull { localName(it) == localName }

    /** 第一个同名子元素的 innerText.trim()（对应 Dart `_childText`）。 */
    fun childText(el: Element, localName: String): String =
        firstChild(el, localName)?.textContent?.trim() ?: ""

    /** 按给定的本地名顺序，返回第一个非空子元素文本（对应 Dart `_firstText`）。 */
    fun firstText(el: Element, localNames: List<String>): String {
        for (name in localNames) {
            val value = childText(el, name)
            if (value.isNotEmpty()) return value
        }
        return ""
    }

    /** 按本地名取属性值（忽略命名空间前缀），不存在返回 null。 */
    fun attribute(el: Element, localName: String): String? {
        val attributes = el.attributes ?: return null
        for (i in 0 until attributes.length) {
            val attr = attributes.item(i)
            if (localName(attr) == localName) return attr.nodeValue
        }
        return null
    }

    /** 自身 + 所有后代元素（文档顺序）。 */
    fun selfAndDescendants(el: Element): List<Element> {
        val result = ArrayList<Element>()
        fun visit(current: Element) {
            result.add(current)
            for (child in children(current)) visit(child)
        }
        visit(el)
        return result
    }

    /** 所有后代元素（不含自身），文档顺序。 */
    fun descendants(el: Element): List<Element> = selfAndDescendants(el).drop(1)

    /** 第一个同名后代元素（不含自身）。 */
    fun firstDescendant(el: Element, localName: String): Element? =
        descendants(el).firstOrNull { localName(it) == localName }

    /** 第一个同名后代元素的 innerText.trim()，找不到返回空串（对应 Dart `_text`）。 */
    fun firstDescendantText(el: Element, localName: String): String =
        firstDescendant(el, localName)?.textContent?.trim() ?: ""
}

/** RSS/Atom 中的一集（与 Dart 版 `RssEpisode` 字段一致）。duration 是「秒」字符串或空串。 */
data class RssEpisode(
    val id: String,
    val title: String,
    val link: String,
    val enclosure: String,
    val description: String,
    val duration: String,
    val pubDate: String,
)

/** 解析后的 feed（与 Dart 版 `RssFeed` 字段一致）。 */
data class RssFeed(
    val title: String,
    val description: String,
    val link: String,
    val image: String,
    val feedUrl: String,
    val episodes: List<RssEpisode>,
)

/**
 * Dart 版 `TextUtils.parseDuration` 的语义：把 `mm:ss` / `hh:mm:ss` 解析成「总秒数」字符串，
 * 任意一段不是整数就返回空串。与 Kotlin `TextUtils.parseDuration`（返回毫秒 Long?）不同，故单独保留。
 */
internal fun normalizeRssDuration(value: String): String {
    val parts = value.trim().split(':')
    if (parts.isEmpty() || parts.size > 3) return ""
    var total = 0L
    for (part in parts) {
        val seconds = part.trim().toLongOrNull() ?: return ""
        total = total * 60 + seconds
    }
    return total.toString()
}

/**
 * 解析 RSS 2.0 或 Atom feed，`lib/services/rss.dart` 的 Kotlin 移植。
 * 解析失败抛出 [RssParseException]，消息以「RSS/Atom 解析失败：」开头。
 */
internal fun parseRssFeed(raw: String, feedUrl: String, fallbackTitle: String = ""): RssFeed {
    val document = try {
        PodcastXml.parse(raw)
    } catch (e: PodcastXmlException) {
        throw RssParseException("RSS/Atom 解析失败：${e.message ?: ""}")
    }
    val root = document.documentElement ?: throw RssParseException("RSS/Atom 解析失败：缺少根节点")
    val isAtom = PodcastXml.localName(root).lowercase() == "feed"
    val channel = if (isAtom) root else (PodcastXml.firstChild(root, "channel") ?: root)

    val feedTitle = PodcastXml.firstText(channel, listOf("title"))
    val title = if (feedTitle.isEmpty()) fallbackTitle else feedTitle
    val description = TextUtils.stripHtml(
        PodcastXml.firstText(channel, listOf("description", "subtitle")),
    )
    var channelLink = PodcastXml.childText(channel, "link")
    if (channelLink.isEmpty()) channelLink = linkHref(channel) ?: ""
    val link = TextUtils.fixUrl(channelLink)

    var image = ""
    val imageElement = PodcastXml.firstChild(channel, "image")
    if (imageElement != null) {
        image = TextUtils.fixUrl(PodcastXml.childText(imageElement, "url"))
    }
    if (image.isEmpty()) {
        val imageHref = PodcastXml.firstChild(channel, "image")?.let { PodcastXml.attribute(it, "href") }
        image = TextUtils.fixUrl(imageHref ?: PodcastXml.firstText(channel, listOf("logo", "icon")))
    }

    val episodeElements = if (isAtom) {
        PodcastXml.childElements(channel, "entry")
    } else {
        PodcastXml.childElements(channel, "item")
    }
    val episodes = episodeElements.map { item ->
        val enclosure = PodcastXml.firstChild(item, "enclosure")
        var enclosureUrl = if (enclosure == null) "" else TextUtils.fixUrl(PodcastXml.attribute(enclosure, "url") ?: "")
        var episodeLink = TextUtils.fixUrl(PodcastXml.childText(item, "link"))
        if (enclosureUrl.isEmpty() || episodeLink.isEmpty()) {
            var enclosureHref: String? = null
            var alternateHref: String? = null
            for (linkElement in PodcastXml.childElements(item, "link")) {
                val href = PodcastXml.attribute(linkElement, "href") ?: ""
                if (href.isEmpty()) continue
                val rel = (PodcastXml.attribute(linkElement, "rel") ?: "").lowercase()
                if (rel == "enclosure") {
                    if (enclosureHref == null) enclosureHref = href
                } else if (rel.isEmpty() || rel == "alternate") {
                    if (alternateHref == null) alternateHref = href
                }
            }
            if (enclosureUrl.isEmpty() && enclosureHref != null) {
                enclosureUrl = TextUtils.fixUrl(enclosureHref)
            }
            if (episodeLink.isEmpty() && alternateHref != null) {
                episodeLink = TextUtils.fixUrl(alternateHref)
            }
        }
        val guid = PodcastXml.firstText(item, listOf("guid", "id"))
        val rawDuration = PodcastXml.childText(item, "duration")
        val duration = if (rawDuration.isEmpty()) "" else normalizeRssDuration(rawDuration)
        RssEpisode(
            id = if (guid.isNotEmpty()) guid else if (enclosureUrl.isNotEmpty()) enclosureUrl else episodeLink,
            title = TextUtils.stripHtml(PodcastXml.childText(item, "title")),
            link = episodeLink,
            enclosure = enclosureUrl,
            description = TextUtils.stripHtml(
                PodcastXml.firstText(item, listOf("description", "summary", "content")),
            ),
            duration = duration,
            pubDate = PodcastXml.firstText(item, listOf("pubDate", "published", "updated")),
        )
    }

    return RssFeed(
        title = TextUtils.stripHtml(title),
        description = description,
        link = link,
        image = TextUtils.fixUrl(image),
        feedUrl = feedUrl,
        episodes = episodes,
    )
}

/** 读取 `<link href="...">`，优先 rel 为空或 alternate（对应 Dart `_linkHref`）。 */
private fun linkHref(parent: Element): String? {
    var fallback: String? = null
    for (link in PodcastXml.childElements(parent, "link")) {
        val href = PodcastXml.attribute(link, "href") ?: ""
        if (href.isEmpty()) continue
        val rel = (PodcastXml.attribute(link, "rel") ?: "").lowercase()
        if (rel.isEmpty() || rel == "alternate") return href
        if (fallback == null) fallback = href
    }
    return fallback
}

/** Dart 里 JSON 值 `?.toString()` 的等价写法：`JSONArray` 按 Dart List 的 `[a, b]` 形式输出。 */
internal fun dartValueText(value: Any?): String = when (value) {
    null, JSONObject.NULL -> "null"
    is String -> value
    is JSONArray -> dartListText(value)
    else -> value.toString()
}

private fun dartListText(array: JSONArray): String {
    val parts = ArrayList<String>(array.length())
    for (i in 0 until array.length()) parts.add(dartValueText(array.opt(i)))
    return parts.joinToString(separator = ", ", prefix = "[", postfix = "]")
}

/** `item['key'] ?? ''` 再转字符串；缺失或 JSON null 都当空串。 */
internal fun jsonText(obj: JSONObject, key: String): String {
    if (!obj.has(key) || obj.isNull(key)) return ""
    return dartValueText(obj.opt(key))
}

/** `item['key'] ?? next` 场景：缺失或 JSON null 返回 null，否则返回字符串形式。 */
internal fun jsonFieldText(obj: JSONObject, key: String): String? {
    if (!obj.has(key) || obj.isNull(key)) return null
    return dartValueText(obj.opt(key))
}

/**
 * 解析 iTunes Search API 返回的 `{"results": [...]}` 为播客书列表。
 * 纯函数，便于单元测试；`acceptFeed` 对应 Dart 的 `acceptFeed(rawId)` 过滤。
 */
internal fun parsePodcastSearch(
    json: JSONObject,
    sourceId: String = "podcast",
    acceptFeed: (String) -> Boolean = { true },
): List<Book> {
    val results = json.opt("results") as? JSONArray ?: return emptyList()
    val books = ArrayList<Book>()
    for (i in 0 until results.length()) {
        val item = results.opt(i) as? JSONObject ?: continue
        val feedUrl = jsonText(item, "feedUrl")
        val cover = jsonFieldText(item, "artworkUrl600")
            ?: jsonFieldText(item, "artworkUrl100")
            ?: ""
        val title = jsonFieldText(item, "collectionName")
            ?: jsonFieldText(item, "trackName")
            ?: ""
        val author = jsonText(item, "artistName")
        val description = jsonFieldText(item, "genres") ?: ""
        val sourceUrl = jsonFieldText(item, "collectionViewUrl") ?: feedUrl
        if (feedUrl.isEmpty() || !acceptFeed(feedUrl)) continue
        books.add(
            Book.create(
                sourceId = sourceId,
                rawId = feedUrl,
                title = title,
                author = author,
                coverUrl = TextUtils.fixUrl(cover),
                description = description,
                sourceUrl = sourceUrl,
                category = "播客",
                extra = mapOf("feedUrl" to feedUrl),
            ),
        )
    }
    return books
}

/** 把解析好的 [RssFeed] 转成 Book（对应 Dart `PodcastSource.bookFromFeed` 的字段映射）。 */
internal fun podcastBookFromFeed(feed: RssFeed, feedUrl: String, sourceId: String = "podcast"): Book {
    val chapters = feed.episodes.map { episode ->
        Chapter(
            id = if (episode.id.isEmpty()) episode.enclosure else episode.id,
            title = episode.title,
            url = if (episode.enclosure.isEmpty()) episode.link else episode.enclosure,
            durationMs = if (episode.duration.isEmpty()) {
                null
            } else {
                (episode.duration.toLongOrNull() ?: 0L) * 1000L
            },
            extra = mapOf(
                "enclosure" to episode.enclosure,
                "link" to episode.link,
                "description" to episode.description,
                "pubDate" to episode.pubDate,
            ),
        )
    }
    return Book.create(
        sourceId = sourceId,
        rawId = feedUrl,
        title = feed.title,
        author = feed.link,
        coverUrl = feed.image,
        description = feed.description,
        sourceUrl = if (feed.link.isEmpty()) feedUrl else feed.link,
        category = "播客",
        chapters = chapters,
        extra = mapOf("feedUrl" to feedUrl),
    )
}

/** 播客章节播放地址：enclosure → chapter.url → extra['url']，空串视为缺失并 trim。 */
internal fun podcastResolveUrl(chapter: Chapter): String? {
    val candidates = listOf(
        chapter.extra["enclosure"]?.toString() ?: "",
        chapter.url ?: "",
        chapter.extra["url"]?.toString() ?: "",
    )
    return candidates.asSequence().map { it.trim() }.firstOrNull { it.isNotEmpty() }
}

/** 播客源 `importLink` 的 URL 判定：只接受 .xml 或以 feed 结尾的链接。 */
internal fun podcastImportUrl(input: String): String? {
    val url = TextUtils.extractUrl(input) ?: return null
    val lower = url.lowercase()
    if (!(lower.endsWith(".xml") || lower.contains("feed"))) return null
    return url
}

/** 自定义 RSS 源 `importLink` 的 URL 判定：http(s) 且以 .xml/.rss 结尾或包含 feed/rss。 */
internal fun customRssImportUrl(input: String): String? {
    val url = TextUtils.extractUrl(input) ?: return null
    val uri = try {
        java.net.URI(url)
    } catch (_: Exception) {
        return null
    }
    val scheme = uri.scheme?.lowercase()
    if (scheme != "http" && scheme != "https") return null
    val lower = url.lowercase()
    if (!(lower.endsWith(".xml") ||
            lower.endsWith(".rss") ||
            lower.contains("feed") ||
            lower.contains("rss"))
    ) {
        return null
    }
    return url
}
