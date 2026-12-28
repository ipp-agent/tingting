package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.SourceContext

/**
 * 用户自己添加的 RSS 订阅源。
 * 对应 Dart 版 `lib/sources/rss_source.dart`（继承 PodcastSource，仅覆盖订阅列表与筛选逻辑）。
 */
class CustomRssSource(
    http: AppHttpClient = AppHttpClient.shared,
) : PodcastSource(http) {
    @Volatile
    private var context: SourceContext = SourceContext()

    override val id: String get() = "custom_rss"

    override val name: String get() = "自定义 RSS"

    override val description: String get() = "添加任意公开音频 RSS 地址，作为你自己的书源。"

    override val isPersonalResource: Boolean get() = true

    override val supportsImport: Boolean get() = true

    override fun configure(context: SourceContext) {
        this.context = context
    }

    override fun acceptFeed(feedUrl: String): Boolean = true

    private suspend fun all(): List<Book> = booksFromFeeds(context.customFeeds)

    override suspend fun catalog(category: String, page: Int): List<Book> = all()

    override suspend fun search(keyword: String, page: Int): List<Book> {
        val query = keyword.trim().lowercase()
        if (query.isEmpty()) return all()
        val books = all()
        return books.filter { book ->
            book.title.lowercase().contains(query) ||
                book.description.lowercase().contains(query) ||
                book.author.lowercase().contains(query)
        }
    }

    override suspend fun importLink(input: String): Book? {
        // 自定义 RSS 接受 .xml / .rss / 含 feed / 含 rss 的 http(s) 链接（Dart rss_source.dart 的规则）。
        val url = customRssImportUrl(input) ?: return null
        return bookFromFeed(url)
    }
}
