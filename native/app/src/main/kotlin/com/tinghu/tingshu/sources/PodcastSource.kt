package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.TextUtils
import kotlinx.coroutines.CancellationException
import okhttp3.HttpUrl.Companion.toHttpUrl

/**
 * 通过 Apple/iTunes 公开播客目录搜索节目，再读取创作者公开的 RSS。
 * 对应 Dart 版 `lib/sources/podcast_source.dart`。
 *
 * 保持 open：`CustomRssSource` 在 Dart 里继承它，复用 feed 加载与播放地址解析。
 */
open class PodcastSource(
    private val http: AppHttpClient = AppHttpClient.shared,
) : ContentSource {
    companion object {
        val featuredFeeds: List<String> = listOf(
            "https://feed.xyzfm.space/yqmvctflkkxt", // 打鱼晒网
            "https://feed.xyzfm.space/n8jjqkwx3dgc", // 嗑嗑科学
            "https://feed.xyzfm.space/rajqtlugb7pm", // 我们侃片
            "http://www.ximalaya.com/album/53368855.xml", // 睡前听书（公开 RSS）
        )
    }

    override val group: String get() = "播客与订阅"

    override val id: String get() = "podcast"

    override val name: String get() = "播客搜索"

    override val description: String get() = "基于 Apple 公开播客目录 + RSS，创作者主动公开的内容。"

    override val supportsSearch: Boolean get() = true

    override val supportsCatalog: Boolean get() = true

    override val supportsImport: Boolean get() = true

    override val categories: List<String> get() = listOf("中文播客", "有声书", "人文", "故事")

    open fun acceptFeed(feedUrl: String): Boolean = true

    open suspend fun searchItunes(keyword: String, page: Int = 1): List<Book> {
        val term = keyword.trim()
        if (term.isEmpty()) return emptyList()
        // 与 Dart `Uri.https('itunes.apple.com', '/search', {...})` 相同的查询参数。
        val url = "https://itunes.apple.com/search".toHttpUrl().newBuilder()
            .addQueryParameter("term", term)
            .addQueryParameter("country", "cn")
            .addQueryParameter("media", "podcast")
            .addQueryParameter("entity", "podcast")
            .addQueryParameter("limit", "20")
            .build()
        val json = http.getJson(url.toString())
        return parsePodcastSearch(json, sourceId = id) { acceptFeed(it) }
    }

    override suspend fun search(keyword: String, page: Int): List<Book> =
        searchItunes(keyword, page)

    override suspend fun catalog(category: String, page: Int): List<Book> {
        val urls = featuredFeeds.filter { acceptFeed(it) }
        val cat = category.trim()
        if (cat.isNotEmpty() && cat != "中文播客") {
            val searched = search(category, page)
            if (searched.isNotEmpty()) return searched
        }
        return booksFromFeeds(urls)
    }

    /**
     * 逐个 feed 容错加载：坏 feed（404 / 解析失败）跳过，其余照常返回。
     * 只有全部 feed 都失败时才抛出最后一个错误，便于上层提示「源不可用」。
     */
    open suspend fun booksFromFeeds(feedUrls: List<String>): List<Book> {
        val books = ArrayList<Book>()
        var lastError: Throwable? = null
        for (feedUrl in feedUrls) {
            try {
                books.add(bookFromFeed(feedUrl))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                lastError = e
            }
        }
        val error = lastError
        if (books.isEmpty() && error != null) throw error
        return books
    }

    open suspend fun bookFromFeed(feedUrl: String): Book {
        val raw = http.getText(feedUrl)
        val feed = try {
            parseRssFeed(raw, feedUrl)
        } catch (e: RssParseException) {
            throw Exception("播客 RSS 解析失败（$feedUrl）：${e.message}")
        }
        return podcastBookFromFeed(feed, feedUrl, sourceId = id)
    }

    override suspend fun detail(book: Book): Book {
        // extra['feedUrl'] 缺失或为 null 时回退到 rawId；空串仍按空串请求（与 Dart 一致）。
        val feedUrl = book.extra["feedUrl"]?.toString() ?: book.rawId
        if (book.chapters.isNotEmpty()) return book
        return bookFromFeed(feedUrl)
    }

    override suspend fun resolve(book: Book, chapter: Chapter): Playable {
        // extra['enclosure'] 可能是空串，空串要当作缺失继续回退。
        val url = podcastResolveUrl(chapter)
            ?: throw Exception("该章节没有可播放的音频地址：RSS 里 enclosure/link 均为空")
        return Playable(
            kind = PlayableKind.audio,
            url = TextUtils.fixUrl(url),
            mimeType = "audio/mpeg",
        )
    }

    override suspend fun importLink(input: String): Book? {
        val url = podcastImportUrl(input) ?: return null
        return bookFromFeed(url)
    }
}
