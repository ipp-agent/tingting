package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.SourceContext
import kotlinx.coroutines.runBlocking
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.net.URI
import java.nio.file.Files

/**
 * PodcastSource / CustomRssSource / LocalSource / WebDavSource 的纯解析逻辑单测。
 * 只依赖 JVM + org.json + coroutines，不使用 android.* API。
 */
class PodcastRssLocalWebdavTest {

    // ------------------------------------------------------------------ RSS / Atom

    @Test
    fun rss2FeedParsesChannelEpisodesAndDuration() {
        val feed = parseRssFeed(RSS_XML, "https://feed.example.com/story.xml")

        assertEquals("夜航故事", feed.title)
        assertEquals("每期一个故事", feed.description)
        assertEquals("https://example.com/podcast", feed.link)
        assertEquals("https://example.com/cover.jpg", feed.image)
        assertEquals("https://feed.example.com/story.xml", feed.feedUrl)

        assertEquals(2, feed.episodes.size)
        val first = feed.episodes[0]
        assertEquals("ep-1", first.id)
        assertEquals("第 1 集 & 开端", first.title)
        assertEquals("https://cdn.example.com/1.mp3", first.enclosure)
        assertEquals("", first.link)
        assertEquals("第一期简介", first.description)
        assertEquals("65", first.duration)
        assertEquals("Mon, 01 Jan 2026 00:00:00 GMT", first.pubDate)

        // 没有 guid / enclosure 的条目：id 退回 link，duration 非法时为空串。
        val second = feed.episodes[1]
        assertEquals("https://example.com/ep2", second.id)
        assertEquals("第 2 集 发展", second.title)
        assertEquals("", second.enclosure)
        assertEquals("https://example.com/ep2", second.link)
        assertEquals("", second.duration)
        assertEquals("", second.pubDate)
    }

    @Test
    fun atomFeedParsesHrefLinksLogoAndEnclosure() {
        val feed = parseRssFeed(ATOM_XML, "https://atom.example.com/feed.xml")

        assertEquals("深夜电台", feed.title)
        assertEquals("用声音陪你入睡", feed.description)
        // 优先 rel=alternate，而不是排在前面的 rel=self。
        assertEquals("https://atom.example.com/", feed.link)
        assertEquals("https://atom.example.com/logo.png", feed.image)
        assertEquals(2, feed.episodes.size)

        val first = feed.episodes[0]
        assertEquals("tag:example.com,2026:1", first.id)
        assertEquals("第 1 期", first.title)
        assertEquals("https://cdn.example.com/a.mp3", first.enclosure)
        assertEquals("https://atom.example.com/1", first.link)
        assertEquals("摘要 加粗", first.description)
        assertEquals("2026-01-01T00:00:00Z", first.pubDate)
        assertEquals("", first.duration)

        // 没有 <id>：id 退回 enclosure；协议相对地址补全为 https。
        val second = feed.episodes[1]
        assertEquals("https://cdn.example.com/b.m4a", second.id)
        assertEquals("https://cdn.example.com/b.m4a", second.enclosure)
        assertEquals("https://atom.example.com/2", second.link)
        assertEquals("正文", second.description)
        assertEquals("第 2 期", second.title)
    }

    @Test
    fun malformedOrEmptyXmlThrowsReadableErrors() {
        val rssError = expectThrows<RssParseException> {
            parseRssFeed("<rss><channel><title>x", "https://feed.example.com/broken.xml")
        }
        assertTrue(rssError.message!!.contains("RSS/Atom 解析失败"))

        expectThrows<RssParseException> {
            parseRssFeed("", "https://feed.example.com/empty.xml")
        }

        val base = URI("https://nas.example/dav/")
        val webdavError = expectThrows<Exception> {
            WebDavXml.parse("<d:multistatus xmlns:d=\"DAV:\"><d:response>", base)
        }
        assertTrue(webdavError.message!!.contains("WebDAV 返回的 XML 无法解析"))
    }

    @Test
    fun rssDurationNormalizationUsesClockFormat() {
        assertEquals("65", normalizeRssDuration("01:05"))
        assertEquals("3723", normalizeRssDuration(" 1:02:03 "))
        assertEquals("42", normalizeRssDuration("42"))
        assertEquals("", normalizeRssDuration("bad"))
        assertEquals("", normalizeRssDuration("1:2:3:4"))
    }

    // ------------------------------------------------------------ 播客搜索 / RSS 转换

    @Test
    fun itunesSearchJsonMapsBooksAndFiltersEntries() {
        val json = JSONObject(ITUNES_JSON)
        val books = parsePodcastSearch(json)

        assertEquals(2, books.size)
        val first = books[0]
        assertEquals("podcast:https://feed.example.com/story.xml", first.id)
        assertEquals("podcast", first.sourceId)
        assertEquals("https://feed.example.com/story.xml", first.rawId)
        assertEquals("故事FM", first.title)
        assertEquals("寇爱哲", first.author)
        assertEquals("https://img.example.com/story-600.jpg", first.coverUrl)
        // genres 按 Dart List.toString 形式落在 description。
        assertEquals("[Podcast, 故事]", first.description)
        assertEquals("https://podcasts.apple.com/cn/podcast/id1", first.sourceUrl)
        assertEquals("播客", first.category)
        assertTrue(first.chapters.isEmpty())
        assertEquals("https://feed.example.com/story.xml", first.extra["feedUrl"])

        // collectionName 缺失时用 trackName；artworkUrl600 缺失时用 artworkUrl100；协议相对封面补 https。
        val second = books[1]
        assertEquals("夜间飞行", second.title)
        assertEquals("主播", second.author)
        assertEquals("https://img.example.com/night.jpg", second.coverUrl)
        assertEquals("https://feed.example.com/night.xml", second.sourceUrl)
        assertEquals("[Podcast]", second.description)
        assertEquals("https://feed.example.com/night.xml", second.extra["feedUrl"])

        // 没有 feedUrl 的条目被跳过；results 缺失时返回空列表。
        assertTrue(books.none { it.rawId.isEmpty() })
        assertTrue(parsePodcastSearch(JSONObject("""{"resultCount":0}""")).isEmpty())
        assertTrue(parsePodcastSearch(JSONObject("""{"results":[]}""")).isEmpty())

        // acceptFeed 过滤与 sourceId 透传。
        val filtered = parsePodcastSearch(json, sourceId = "custom_rss") { it.contains("night") }
        assertEquals(1, filtered.size)
        assertEquals("custom_rss:https://feed.example.com/night.xml", filtered.single().id)
    }

    @Test
    fun podcastBookFromFeedBuildsChaptersAndResolveFallbacks() {
        val feed = parseRssFeed(RSS_XML, "https://feed.example.com/story.xml")
        val book = podcastBookFromFeed(feed, "https://feed.example.com/story.xml")

        assertEquals("podcast:https://feed.example.com/story.xml", book.id)
        assertEquals("https://feed.example.com/story.xml", book.rawId)
        assertEquals("夜航故事", book.title)
        assertEquals("https://example.com/podcast", book.author)
        assertEquals("https://example.com/cover.jpg", book.coverUrl)
        assertEquals("每期一个故事", book.description)
        assertEquals("https://example.com/podcast", book.sourceUrl)
        assertEquals("播客", book.category)
        assertEquals("https://feed.example.com/story.xml", book.extra["feedUrl"])
        assertEquals(2, book.chapters.size)

        val first = book.chapters[0]
        assertEquals("ep-1", first.id)
        assertEquals("第 1 集 & 开端", first.title)
        assertEquals("https://cdn.example.com/1.mp3", first.url)
        assertEquals(65000L, first.durationMs)
        assertEquals("https://cdn.example.com/1.mp3", first.extra["enclosure"])
        assertEquals("", first.extra["link"])
        assertEquals("第一期简介", first.extra["description"])
        assertEquals("Mon, 01 Jan 2026 00:00:00 GMT", first.extra["pubDate"])

        // 没有 enclosure 的条目回退到 link；没有时长（或时长非法）时 durationMs 为 null。
        val second = book.chapters[1]
        assertEquals("https://example.com/ep2", second.id)
        assertEquals("https://example.com/ep2", second.url)
        assertNull(second.durationMs)

        // 自定义 RSS 继承 bookFromFeed，但 sourceId 应使用 custom_rss。
        val customBook = podcastBookFromFeed(feed, "https://feed.example.com/story.xml", sourceId = "custom_rss")
        assertEquals("custom_rss:https://feed.example.com/story.xml", customBook.id)

        // resolve 候选顺序：extra['enclosure'] → chapter.url → extra['url']，空串视为缺失。
        assertEquals(
            "https://cdn.example.com/1.mp3",
            podcastResolveUrl(
                Chapter(id = "a", title = "a", url = "https://example.com/link", extra = mapOf("enclosure" to " https://cdn.example.com/1.mp3 ")),
            ),
        )
        assertEquals(
            "https://example.com/ep2",
            podcastResolveUrl(
                Chapter(id = "b", title = "b", url = "https://example.com/ep2", extra = mapOf("enclosure" to "")),
            ),
        )
        assertEquals(
            "//cdn.example.com/fallback.mp3",
            podcastResolveUrl(
                Chapter(id = "c", title = "c", extra = mapOf("enclosure" to "", "url" to " //cdn.example.com/fallback.mp3 ")),
            ),
        )
        assertNull(podcastResolveUrl(Chapter(id = "d", title = "d", extra = mapOf("enclosure" to "", "link" to ""))))
        assertNull(podcastResolveUrl(Chapter(id = "e", title = "e")))
    }

    @Test
    fun importLinkRulesAndSourceMetadata() {
        // 播客源：只接受 .xml 结尾或包含 feed。
        assertEquals("https://example.com/feed.xml", podcastImportUrl("听听这个 https://example.com/feed.xml 很好看"))
        assertEquals("https://example.com/my-feed", podcastImportUrl("https://example.com/my-feed"))
        assertNull(podcastImportUrl("https://example.com/show.rss"))
        assertNull(podcastImportUrl("https://example.com/show.mp3"))
        assertNull(podcastImportUrl("没有链接"))

        // 自定义 RSS：http(s) 且以 .xml/.rss 结尾或包含 feed/rss。
        assertEquals("https://example.com/show.rss", customRssImportUrl("https://example.com/show.rss"))
        assertEquals("https://example.com/rss/show", customRssImportUrl("https://example.com/rss/show"))
        assertEquals("http://example.com/feed", customRssImportUrl("http://example.com/feed"))
        assertNull(customRssImportUrl("ftp://example.com/feed.xml"))
        assertNull(customRssImportUrl("https://example.com/show.mp3"))

        val podcast: ContentSource = PodcastSource()
        assertEquals("podcast", podcast.id)
        assertEquals("播客搜索", podcast.name)
        assertEquals("播客与订阅", podcast.group)
        assertEquals(listOf("中文播客", "有声书", "人文", "故事"), podcast.categories)
        assertTrue(podcast.supportsSearch && podcast.supportsCatalog && podcast.supportsImport)
        assertFalse(podcast.needsLogin)
        assertFalse(podcast.isPersonalResource)
        assertTrue(PodcastSource.featuredFeeds.size == 4)
        assertTrue(PodcastSource.featuredFeeds.contains("http://www.ximalaya.com/album/53368855.xml"))

        val custom: ContentSource = CustomRssSource()
        assertEquals("custom_rss", custom.id)
        assertEquals("自定义 RSS", custom.name)
        assertEquals("添加任意公开音频 RSS 地址，作为你自己的书源。", custom.description)
        assertEquals("播客与订阅", custom.group)
        assertTrue(custom.isPersonalResource)
        assertTrue(custom.supportsSearch && custom.supportsCatalog && custom.supportsImport)
        assertEquals(listOf("中文播客", "有声书", "人文", "故事"), custom.categories)

        runBlocking {
            // 空关键词直接返回全部（空订阅列表 => 空结果，不触网）；非空关键词也只过滤不触网。
            assertTrue(custom.search("   ").isEmpty())
            assertTrue(custom.search("故事").isEmpty())
            assertTrue(custom.catalog("", 1).isEmpty())
            assertTrue(podcast.search("   ").isEmpty())
        }
    }

    // ------------------------------------------------------------------ 本地源

    @Test
    fun localBooksGroupByFolderFilterExtensionsAndSortNaturally() {
        val root = File(System.getProperty("java.io.tmpdir"), "tingting-local-build-${System.nanoTime()}")
        val files = listOf(
            File(root, "root.mp3"),
            File(root, "Book A/Chapter 10.mp3"),
            File(root, "Book A/Chapter 2.mp3"),
            File(root, "Book A/Chapter 1.MP3"),
            File(root, "Book A/cover.jpg"),
            File(root, "Book A/noext"),
            File(root, "Book A/readme.txt"),
            File(root, "Book B/01.FLAC"),
            File(root, "Book B/02.opus"),
            File(root, "Book B/03.wav"),
            File(root, "Book B/04.mp4"),
            File(root, "Book C/a.m4a"),
            File(root, "Book C/b.aac"),
            File(root, "Book C/c.wma"),
            File(root, "Book C/d.ogg"),
            File(root, "Book C/e.oga"),
        )

        val books = buildLocalBooks(root, files)
        assertEquals(listOf("本地音频", "Book A", "Book B", "Book C"), books.map { it.rawId })

        val rootBook = books[0]
        assertEquals("本地音频", rootBook.title)
        assertEquals("本地文件", rootBook.author)
        assertEquals("本地音频", rootBook.category)
        assertEquals("", rootBook.coverUrl)
        assertEquals("local", rootBook.sourceId)
        assertEquals("local:本地音频", rootBook.id)
        assertEquals(1, rootBook.chapters.size)
        assertEquals("root.mp3", rootBook.chapters.single().title)
        assertTrue(rootBook.sourceUrl.startsWith("file:///"))
        assertTrue(rootBook.sourceUrl.endsWith("/"))
        assertNull(rootBook.chapters.single().durationMs)

        val bookA = books[1]
        assertEquals(listOf("Chapter 1.MP3", "Chapter 2.mp3", "Chapter 10.mp3"), bookA.chapters.map { it.title })
        val chapter = bookA.chapters.first()
        val chapterFile = File(root, "Book A/Chapter 1.MP3")
        assertEquals(chapterFile.path, chapter.id)
        assertEquals(chapterFile.path, chapter.extra["path"])
        assertTrue(chapter.url!!.startsWith("file:///"))
        assertTrue(chapter.url!!.endsWith("Chapter%201.MP3"))

        assertEquals(4, books[2].chapters.size)
        assertEquals(5, books[3].chapters.size)
    }

    @Test
    fun localSourceCatalogSearchAndResolveUseFilesystem() {
        val dir = Files.createTempDirectory("tingting-local-source-").toFile()
        try {
            File(dir, "root.mp3").writeText("x")
            File(dir, "Book A/01 开篇.mp3").apply { parentFile?.mkdirs(); writeText("x") }
            File(dir, "Book A/02 续篇.MP3").writeText("x")
            File(dir, "Book A/cover.jpg").writeText("x")
            File(dir, "Book B").mkdirs()
            File(dir, "Book B/10.flac").writeText("x")
            File(dir, "Book B/notes.txt").writeText("x")

            val source: ContentSource = LocalSource().also { it.configure(SourceContext(localPath = dir.path)) }
            runBlocking {
                val books = source.catalog()
                assertEquals(setOf("本地音频", "Book A", "Book B"), books.map { it.rawId }.toSet())
                val bookA = books.single { it.rawId == "Book A" }
                assertEquals(listOf("01 开篇.mp3", "02 续篇.MP3"), bookA.chapters.map { it.title })
                assertEquals("本地文件", bookA.author)
                assertEquals("本地音频", bookA.category)
                assertTrue(bookA.sourceUrl.startsWith("file:///"))
                assertTrue(bookA.sourceUrl.endsWith("/"))

                // 搜索：关键词同时匹配书名与章节标题，空白关键词返回全部。
                assertEquals(listOf("Book A"), source.search("续篇").map { it.rawId })
                assertEquals(listOf("Book B"), source.search("book b").map { it.rawId })
                assertEquals(3, source.search("  ").size)
                assertTrue(source.search("不存在的关键词").isEmpty())

                // resolve：返回 file URI，不设置时长/mime。
                val chapter = bookA.chapters.first()
                val playable = source.resolve(bookA, chapter)
                assertEquals(PlayableKind.audio, playable.kind)
                assertEquals(chapter.url, playable.url)
                assertTrue(playable.url.startsWith("file:///"))
                assertNull(playable.mimeType)
                assertTrue(playable.headers.isEmpty())
            }

            assertEquals("local", source.id)
            assertEquals("本地与网盘", source.group)
            assertTrue(source.isPersonalResource)
            assertTrue(source.supportsSearch && source.supportsCatalog)
            assertFalse(source.supportsImport)
            assertFalse(source.needsLogin)
            assertEquals(10, LocalSource.audioExtensions.size)

            // 未配置 / 目录不存在时返回空书架。
            runBlocking {
                val empty = LocalSource()
                empty.configure(SourceContext(localPath = "   "))
                assertTrue(empty.catalog("", 1).isEmpty())
                empty.configure(SourceContext(localPath = File(dir, "no-such-dir").path))
                assertTrue(empty.catalog("", 1).isEmpty())
            }
        } finally {
            dir.deleteRecursively()
        }
    }

    // ------------------------------------------------------------------ WebDAV

    @Test
    fun webdavXmlParsesEntriesFieldsAndEncodedUris() {
        val base = URI("https://nas.example/dav/")
        val entries = WebDavXml.parse(WEBDAV_ENTRIES_XML, base)

        assertEquals(3, entries.size)

        val root = entries[0]
        assertEquals("https://nas.example/dav/", root.uri.toString())
        assertTrue(root.isCollection)
        assertEquals("", root.displayName)
        assertEquals("", root.contentLength)

        val album = entries[1]
        assertEquals("https://nas.example/dav/Album/", album.uri.toString())
        assertTrue(album.isCollection)
        assertEquals("专辑 A", album.displayName)

        val file = entries[2]
        assertEquals(
            "https://nas.example/dav/Album/01%20%E5%BC%80%E7%AF%87.mp3",
            file.uri.toString(),
        )
        assertFalse(file.isCollection)
        assertEquals("第一集", file.displayName)
        assertEquals("12345", file.contentLength)
        assertEquals("Tue, 06 Jan 2026 00:00:00 GMT", file.lastModified)

        // 单条空 href 被跳过；未编码空格 / 中文的 href 也要能解析。
        val lenient = WebDavXml.parse(
            """<d:multistatus xmlns:d="DAV:"><d:response><d:href>/dav/中文 文件夹/a b.mp3</d:href></d:response></d:multistatus>""",
            base,
        )
        assertEquals(1, lenient.size)
        assertEquals("https://nas.example/dav/%E4%B8%AD%E6%96%87%20%E6%96%87%E4%BB%B6%E5%A4%B9/a%20b.mp3", lenient.single().uri.toString())
    }

    @Test
    fun webdavPathUtilitiesResolveRootAndEncodedPaths() {
        assertEquals("/dav/Album", WebDavPath.normalize("/dav/Album///"))
        assertEquals("", WebDavPath.normalize("/"))
        assertEquals("", WebDavPath.normalize(""))

        val base = URI("https://nas.example/dav")
        assertEquals("https://nas.example/dav/", WebDavPath.asDirectory(base).toString())
        val baseDir = URI("https://nas.example/dav/")
        assertEquals("https://nas.example/dav/", WebDavPath.asDirectory(baseDir).toString())

        // 前导斜杠不会跳到站点根目录；空根目录保持 base。
        assertEquals(
            "https://nas.example/dav/Library/Audio/",
            WebDavPath.resolveRoot(base, "/Library/Audio/").toString(),
        )
        assertEquals("https://nas.example/dav/", WebDavPath.resolveRoot(base, "   ").toString())
        assertEquals(
            "https://nas.example/dav/%E6%88%91%E7%9A%84%20%E9%9F%B3%E9%A2%91/",
            WebDavPath.resolveRoot(baseDir, "我的 音频").toString(),
        )
        assertEquals(
            "https://nas.example/dav/",
            WebDavPath.resolveRoot(URI("https://nas.example/dav"), "///").toString(),
        )

        val root = URI("https://nas.example/dav/")
        val encoded = URI("https://nas.example/dav/Album/01%20%E5%BC%80.mp3")
        // 以编码态返回片段，显示时再 decode。
        assertEquals(listOf("Album", "01%20%E5%BC%80.mp3"), WebDavPath.relativeSegments(root, encoded))
        assertEquals(emptyList<String>(), WebDavPath.relativeSegments(root, root))
        assertEquals(emptyList<String>(), WebDavPath.relativeSegments(URI("https://nas.example/dav"), URI("https://nas.example/dav/")))
        assertNull(WebDavPath.relativeSegments(root, URI("https://other.example/dav/a.mp3")))
        assertNull(WebDavPath.relativeSegments(root, URI("https://nas.example/other/a.mp3")))
        // 默认端口与显式默认端口视为同一端口。
        assertEquals(
            listOf("a.mp3"),
            WebDavPath.relativeSegments(root, URI("https://nas.example:443/dav/a.mp3")),
        )
        assertNull(WebDavPath.relativeSegments(root, URI("http://nas.example/dav/a.mp3")))

        assertEquals("https://nas.example/dav", WebDavPath.resourceKey(URI("HTTPS://NAS.example/dav/")))
        assertEquals("https://nas.example:8443/dav/Album", WebDavPath.resourceKey(URI("https://nas.example:8443/dav/Album/")))
        assertEquals("http://nas.example/dav", WebDavPath.resourceKey(URI("http://nas.example/dav")))

        assertEquals("01 开.mp3", WebDavPath.decodeSegment("01%20%E5%BC%80.mp3"))
        assertEquals("a+b", WebDavPath.decodeSegment("a+b"))
        assertEquals("中文.mp3", WebDavPath.decodeSegment("中文.mp3"))
        assertEquals("plain.mp3", WebDavPath.decodeSegment("plain.mp3"))
        // 非法转义时原样返回，不抛异常。
        assertEquals("bad%zz.mp3", WebDavPath.decodeSegment("bad%zz.mp3"))
        assertEquals("tail%", WebDavPath.decodeSegment("tail%"))

        assertEquals("a%20b/%E4%B8%AD%E6%96%87/100%25", WebDavPath.encodeReference("a b/中文/100%"))
    }

    @Test
    fun webdavBooksGroupByRealParentAndResolveAddsBasicAuth() {
        val base = URI("https://nas.example/dav/")
        val entries = WebDavXml.parse(WEBDAV_TREE_XML, base)
        val books = buildWebDavBooks(entries, base, "https://nas.example/dav")

        assertEquals(listOf(".", "Book", "Book/Nested"), books.map { it.rawId })

        val rootBook = books[0]
        assertEquals("WebDAV 音频", rootBook.title)
        assertEquals("WebDAV", rootBook.author)
        assertEquals("webdav", rootBook.sourceId)
        assertEquals("webdav:.", rootBook.id)
        assertEquals("本地音频", rootBook.category)
        assertEquals("https://nas.example/dav", rootBook.sourceUrl)
        assertEquals(listOf("主题曲"), rootBook.chapters.map { it.title })
        assertEquals("https://nas.example/dav/root.mp3", rootBook.chapters.single().url)
        assertEquals("100", rootBook.chapters.single().extra["size"])
        assertEquals("Mon, 05 Jan 2026 00:00:00 GMT", rootBook.chapters.single().extra["modified"])

        val book = books[1]
        assertEquals("Book", book.title)
        // displayname 优先于文件名；按自然顺序排序；cover.jpg 被过滤。
        assertEquals(listOf("第一集", "第二集"), book.chapters.map { it.title })
        assertEquals(
            listOf("https://nas.example/dav/Book/01.mp3", "https://nas.example/dav/Book/02.mp3"),
            book.chapters.map { it.id },
        )
        assertEquals("123", book.chapters.first().extra["size"])

        // 嵌套目录按真实父目录分组，folderId 保留编码态的父片段串。
        val nested = books[2]
        assertEquals("Book/Nested", nested.rawId)
        assertEquals("Nested", nested.title)
        assertEquals(listOf("第二集", "第十集"), nested.chapters.map { it.title })
        assertEquals("https://nas.example/dav/Book/Nested/10.mp3", nested.chapters.last().url)

        // 越出 base 的 /other/outside.mp3 与 base 自身都不成书。
        assertTrue(books.none { it.chapters.any { c -> c.url!!.contains("outside") } })

        // resolve：带 Basic 认证头；没有配置用户名密码时不带 Authorization。
        val configured = WebDavSource()
        configured.configure(
            SourceContext(webdavUrl = "https://nas.example/dav", webdavUser = "reader", webdavPassword = "secret"),
        )
        val anonymous = WebDavSource()
        anonymous.configure(SourceContext(webdavUrl = "https://nas.example/dav"))
        runBlocking {
            val playable = configured.resolve(book, book.chapters.first())
            assertEquals(PlayableKind.audio, playable.kind)
            assertEquals("https://nas.example/dav/Book/01.mp3", playable.url)
            assertEquals("Basic cmVhZGVyOnNlY3JldA==", playable.headers["Authorization"])
            assertNull(playable.mimeType)

            val anonPlayable = anonymous.resolve(book, book.chapters.first())
            assertTrue(anonPlayable.headers.isEmpty())

            var missing: Exception? = null
            try {
                configured.resolve(book, Chapter(id = "x", title = "x"))
            } catch (e: Exception) {
                missing = e
            }
            assertNotNull(missing)
            assertTrue(missing!!.message!!.contains("WebDAV 章节没有地址"))
        }

        val source: ContentSource = configured
        assertEquals("webdav", source.id)
        assertEquals("WebDAV / NAS", source.name)
        assertEquals("本地与网盘", source.group)
        assertTrue(source.isPersonalResource)
        assertTrue(source.supportsSearch && source.supportsCatalog)
        assertFalse(source.supportsImport)
        assertFalse(source.needsLogin)
        assertEquals(8, WebDavSource.recursiveDepthLimit)
        assertEquals(2000, WebDavSource.recursiveEntryLimit)
        assertEquals(500, WebDavSource.recursiveDirectoryLimit)
        assertEquals(10, WebDavSource.audioExtensions.size)
    }

    // ------------------------------------------------------------------ 辅助

    private inline fun <reified T : Throwable> expectThrows(block: () -> Unit): T {
        try {
            block()
        } catch (e: Throwable) {
            if (e is T) return e
            throw e
        }
        throw AssertionError("期望抛出 ${T::class.java.simpleName}，但没有抛出异常")
    }

    companion object {
        private val RSS_XML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
              <channel>
                <title>夜航故事</title>
                <link>https://example.com/podcast</link>
                <description><![CDATA[<p>每期一个故事</p>]]></description>
                <image><url>//example.com/cover.jpg</url></image>
                <item>
                  <title>第 1 集 &amp; 开端</title>
                  <guid>ep-1</guid>
                  <enclosure url="https://cdn.example.com/1.mp3" type="audio/mpeg" length="1"/>
                  <itunes:duration>01:05</itunes:duration>
                  <description><![CDATA[<b>第一期</b>简介]]></description>
                  <pubDate>Mon, 01 Jan 2026 00:00:00 GMT</pubDate>
                </item>
                <item>
                  <title>第 2 集 发展</title>
                  <link>https://example.com/ep2</link>
                  <itunes:duration>bad</itunes:duration>
                </item>
              </channel>
            </rss>
        """.trimIndent()

        private val ATOM_XML = """
            <?xml version="1.0" encoding="utf-8"?>
            <feed xmlns="http://www.w3.org/2005/Atom">
              <title>深夜电台</title>
              <subtitle>用声音陪你入睡</subtitle>
              <link rel="self" href="https://atom.example.com/feed.xml"/>
              <link rel="alternate" href="https://atom.example.com/"/>
              <logo>https://atom.example.com/logo.png</logo>
              <entry>
                <title>第 1 期</title>
                <id>tag:example.com,2026:1</id>
                <link rel="enclosure" href="https://cdn.example.com/a.mp3" type="audio/mpeg"/>
                <link rel="alternate" href="https://atom.example.com/1"/>
                <summary>摘要 &lt;b&gt;加粗&lt;/b&gt;</summary>
                <published>2026-01-01T00:00:00Z</published>
              </entry>
              <entry>
                <title>第 2 期</title>
                <link href="https://atom.example.com/2"/>
                <link rel="enclosure" href="//cdn.example.com/b.m4a"/>
                <content type="html">&lt;p&gt;正文&lt;/p&gt;</content>
              </entry>
            </feed>
        """.trimIndent()

        private val ITUNES_JSON = """
            {
              "resultCount": 3,
              "results": [
                {
                  "collectionName": "故事FM",
                  "artistName": "寇爱哲",
                  "feedUrl": "https://feed.example.com/story.xml",
                  "artworkUrl600": "https://img.example.com/story-600.jpg",
                  "artworkUrl100": "https://img.example.com/story-100.jpg",
                  "genres": ["Podcast", "故事"],
                  "collectionViewUrl": "https://podcasts.apple.com/cn/podcast/id1"
                },
                {
                  "collectionName": "无 feed 的条目",
                  "artistName": "某人",
                  "feedUrl": "",
                  "genres": ["Podcast"]
                },
                {
                  "trackName": "夜间飞行",
                  "artistName": "主播",
                  "feedUrl": "https://feed.example.com/night.xml",
                  "artworkUrl600": "//img.example.com/night.jpg",
                  "genres": ["Podcast"]
                }
              ]
            }
        """.trimIndent()

        private val WEBDAV_ENTRIES_XML = """
            <?xml version="1.0" encoding="utf-8"?>
            <d:multistatus xmlns:d="DAV:">
              <d:response>
                <d:href>/dav/</d:href>
                <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/Album/</d:href>
                <d:propstat><d:prop><d:displayname>专辑 A</d:displayname><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/Album/01%20%E5%BC%80%E7%AF%87.mp3</d:href>
                <d:propstat><d:prop>
                  <d:displayname>第一集</d:displayname>
                  <d:resourcetype/>
                  <d:getcontentlength>12345</d:getcontentlength>
                  <d:getlastmodified>Tue, 06 Jan 2026 00:00:00 GMT</d:getlastmodified>
                </d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href></d:href>
              </d:response>
            </d:multistatus>
        """.trimIndent()

        private val WEBDAV_TREE_XML = """
            <?xml version="1.0" encoding="utf-8"?>
            <d:multistatus xmlns:d="DAV:">
              <d:response>
                <d:href>/dav/</d:href>
                <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/root.mp3</d:href>
                <d:propstat><d:prop><d:displayname>主题曲</d:displayname><d:resourcetype/><d:getcontentlength>100</d:getcontentlength><d:getlastmodified>Mon, 05 Jan 2026 00:00:00 GMT</d:getlastmodified></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/Book/</d:href>
                <d:propstat><d:prop><d:displayname>Book</d:displayname><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/Book/01.mp3</d:href>
                <d:propstat><d:prop><d:displayname>第一集</d:displayname><d:resourcetype/><d:getcontentlength>123</d:getcontentlength><d:getlastmodified>Tue, 06 Jan 2026 00:00:00 GMT</d:getlastmodified></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/Book/02.mp3</d:href>
                <d:propstat><d:prop><d:displayname>第二集</d:displayname><d:resourcetype/><d:getcontentlength>456</d:getcontentlength></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/Book/cover.jpg</d:href>
                <d:propstat><d:prop><d:displayname>封面</d:displayname><d:resourcetype/></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/Book/Nested/</d:href>
                <d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/Book/Nested/02.mp3</d:href>
                <d:propstat><d:prop><d:displayname>第二集</d:displayname><d:resourcetype/></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/dav/Book/Nested/10.mp3</d:href>
                <d:propstat><d:prop><d:displayname>第十集</d:displayname><d:resourcetype/></d:prop></d:propstat>
              </d:response>
              <d:response>
                <d:href>/other/outside.mp3</d:href>
                <d:propstat><d:prop><d:resourcetype/></d:prop></d:propstat>
              </d:response>
            </d:multistatus>
        """.trimIndent()
    }
}
