package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.SourceCategoryGroup
import com.tinghu.tingshu.core.SourceCategoryTab
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/**
 * 悦听有声书、评书随身听、听听FM 三个公开源的纯解析与契约单元测试。
 *
 * 所有 fixture 都是字符串常量，不访问网络、不依赖 Android API。
 */
class YtysxsPsmp3TingtingfmTest {

    private fun expectFailure(block: () -> Unit): Throwable {
        try {
            block()
        } catch (t: Throwable) {
            return t
        }
        throw AssertionError("应当抛出异常，但正常返回了")
    }

    private fun categoryGroupsOf(source: ContentSource): List<SourceCategoryGroup> =
        runBlocking { source.categoryGroups() }

    // ------------------------------------------------------------------
    // 契约：三个源的元数据与分类
    // ------------------------------------------------------------------

    @Test
    fun ytysxsSourceMetadataAndCategoryGroups() {
        val source: ContentSource = YtysxsSource()
        assertEquals("ytysxs", source.id)
        assertEquals("悦听有声书", source.name)
        assertEquals("悦听有声书的公开书库，按分类浏览；站内搜索需人机验证，不支持搜索。", source.description)
        assertEquals("在线内容", source.group)
        assertFalse(source.supportsSearch)
        assertTrue(source.supportsCatalog)
        assertTrue(source.supportsImport)
        assertEquals(listOf("仙俠", "玄幻", "歷史", "言情", "都市", "靈異", "科幻"), source.categories)

        val groups = categoryGroupsOf(source)
        assertEquals(1, groups.size)
        assertEquals("", groups[0].title)
        assertEquals(source.categories, groups[0].tabs.map { it.value })
        assertEquals(source.categories, groups[0].tabs.map { it.title })
        assertEquals(SourceCategoryTab("仙俠", "仙俠"), groups[0].tabs.first())
    }

    @Test
    fun psmp3SourceMetadataAndCategoryGroups() {
        val source: ContentSource = Psmp3Source()
        assertEquals("psmp3", source.id)
        assertEquals("评书随身听", source.name)
        assertEquals("评书随身听（单田芳、袁阔成等）公开书目，按演员浏览；不支持站内搜索。", source.description)
        assertEquals("在线内容", source.group)
        assertFalse(source.supportsSearch)
        assertTrue(source.supportsCatalog)
        assertTrue(source.supportsImport)
        assertEquals(
            listOf("单田芳", "袁阔成", "田连元", "刘兰芳", "连丽如", "张少佐", "田战义"),
            source.categories,
        )

        val groups = categoryGroupsOf(source)
        assertEquals(1, groups.size)
        assertEquals("", groups[0].title)
        assertEquals(7, groups[0].tabs.size)
        assertEquals("单田芳", groups[0].tabs[0].value)

        assertEquals("单田芳", psmp3ArtistOf("stf-styy"))
        assertEquals("袁阔成", psmp3ArtistOf("ykc"))
        assertEquals("", psmp3ArtistOf("zzz-some-book"))
        assertEquals("", psmp3ArtistOf(""))
    }

    @Test
    fun tingtingFmSourceMetadataAndCategoryGroups() {
        val source: ContentSource = TingTingFmSource()
        assertEquals("tingtingfm", source.id)
        assertEquals("听听FM", source.name)
        assertEquals("电台直播", source.group)
        assertEquals(
            "北京广播电台直播与节目回听。电台页列出今天、昨天已有音频的节目，单个节目只列最新一页（约 20 期）。",
            source.description,
        )
        assertTrue(source.supportsSearch)
        assertTrue(source.supportsCatalog)
        assertFalse(source.supportsImport)
        assertEquals(listOf("北京电台", "广播节目"), source.categories)
        assertEquals(listOf("北京电台", "广播节目"), listOf(TingTingFmSource.radioCategory, TingTingFmSource.programCategory))

        val groups = categoryGroupsOf(source)
        assertEquals(1, groups.size)
        assertEquals("", groups[0].title)
        assertEquals(
            listOf(SourceCategoryTab("北京电台", "北京电台"), SourceCategoryTab("广播节目", "广播节目")),
            groups[0].tabs,
        )
    }

    @Test
    fun tingtingFmClientIdLooksLikeWebH5Client() {
        val clientId = TingTingFmSource.newClientId()
        assertTrue(clientId.startsWith("h5_"))
        assertEquals(35, clientId.length)
        assertTrue(Regex("h5_[0-9a-f]{32}").matches(clientId))
        assertTrue(clientId != TingTingFmSource.newClientId())
    }

    // ------------------------------------------------------------------
    // 悦听有声书
    // ------------------------------------------------------------------

    @Test
    fun ytysxsUrlsAndBookIds() {
        assertEquals("https://www.ytysxs.com/", ytysxsListUrl("", 1))
        assertEquals("https://www.ytysxs.com/page/2/", ytysxsListUrl("", 2))
        assertEquals("https://www.ytysxs.com/xianxia/", ytysxsListUrl("xianxia", 1))
        assertEquals("https://www.ytysxs.com/xianxia/page/3/", ytysxsListUrl("xianxia", 3))

        assertEquals("123", ytysxsBookId("/archives/123.html"))
        assertEquals("999", ytysxsBookId("https://www.ytysxs.com/archives/999.html"))
        assertNull(ytysxsBookId("/archives/not-a-book.html"))
        assertNull(ytysxsBookId("https://www.ytysxs.com/about"))

        assertEquals("https://cdn.example.com/a.jpg", ytysxsAbsoluteUrl("//cdn.example.com/a.jpg"))
        assertEquals("https://www.ytysxs.com/archives/1.html", ytysxsAbsoluteUrl("/archives/1.html"))
        assertEquals("https://www.ytysxs.com/archives/1.html", ytysxsAbsoluteUrl("archives/1.html"))
        assertEquals("https://other.example.com/x", ytysxsAbsoluteUrl("https://other.example.com/x"))

        val error = expectFailure { ytysxsValidUri("not a url") }
        assertEquals("悦听有声书地址无效：not a url", error.message)
        assertEquals("https://www.ytysxs.com/a.html", ytysxsValidUri(" https://www.ytysxs.com/a.html "))
    }

    @Test
    fun ytysxsBookListParsesArticlesAndDeduplicates() {
        val html = """
            <html><body>
              <article class="post">
                <h2 class="grid-title"><a href="/archives/101.html">三体 第一部</a></h2>
                <a href="/archives/101.html"><img data-src="//img.example.com/101.jpg" src="/placeholder.png"></a>
                <a href="/category/xianxia/" rel="foo category bar">科幻</a>
                <time datetime="2024-05-01T10:00:00+08:00">2024-05-01</time>
              </article>
              <article>
                <h2><a href="https://www.ytysxs.com/archives/102.html"> 第二本 </a></h2>
                <img src="/covers/102.jpg">
                <time>昨天</time>
              </article>
              <article>
                <a href="/archives/102.html">重复的条目</a>
                <img data-original="https://cdn.example.com/dup.jpg">
              </article>
              <article>
                <a href="/archives/not-a-book.html">不是书</a>
              </article>
              <article>
                <a href="/archives/103.html">第三本</a>
              </article>
              <article>
                <div data-src="//img.example.com/104.jpg"></div>
                <a href="archives/104.html">第四本</a>
              </article>
            </body></html>
        """.trimIndent()

        val books = parseYtysxsBooks(html, "玄幻")
        assertEquals(listOf("ytysxs:101", "ytysxs:102", "ytysxs:103", "ytysxs:104"), books.map { it.id })
        assertEquals(listOf("101", "102", "103", "104"), books.map { it.rawId })
        assertTrue(books.all { it.sourceId == "ytysxs" })
        assertTrue(books.all { it.description.isEmpty() })

        val first = books[0]
        assertEquals("三体 第一部", first.title)
        assertEquals("https://www.ytysxs.com/archives/101.html", first.sourceUrl)
        assertEquals("https://img.example.com/101.jpg", first.coverUrl)
        assertEquals("科幻", first.category)
        assertEquals("2024-05-01T10:00:00+08:00", first.extra["updated"])

        val second = books[1]
        assertEquals("第二本", second.title)
        // Dart 版只用 TextUtils.fixUrl（仅处理 // 协议相对地址），/ 开头的站内相对路径原样保留。
        assertEquals("/covers/102.jpg", second.coverUrl)
        assertEquals("玄幻", second.category)
        assertEquals("", second.extra["updated"])

        val third = books[2]
        assertEquals("第三本", third.title)
        assertEquals("", third.coverUrl)
        assertEquals("玄幻", third.category)
        assertEquals("", third.extra["updated"])

        val fourth = books[3]
        assertEquals("第四本", fourth.title)
        assertEquals("https://img.example.com/104.jpg", fourth.coverUrl)
        assertEquals("https://www.ytysxs.com/archives/104.html", fourth.sourceUrl)
    }

    @Test
    fun ytysxsMetaParsesDetailMetadata() {
        val html = """
            <html><head>
              <meta property="og:image" content="//cdn.example.com/cover.jpg">
              <meta name="description" content="  一本好书  ">
            </head><body>
              <h1 class="entry-title"> 三体（全集） </h1>
              <a rel="tag category" href="/category/kehuan"> 科幻 </a>
            </body></html>
        """.trimIndent()

        val meta = parseYtysxsDetailMeta(html)
        assertEquals("三体（全集）", meta.title)
        assertEquals("科幻", meta.category)
        assertEquals("https://cdn.example.com/cover.jpg", meta.coverUrl)
        assertEquals("一本好书", meta.description)

        val empty = parseYtysxsDetailMeta("<html><body><h1 class=\"other\">x</h1></body></html>")
        assertEquals("", empty.title)
        assertEquals("", empty.category)
        assertEquals("", empty.coverUrl)
        assertEquals("", empty.description)
    }

    @Test
    fun ytysxsPlaylistsTrimAndDeduplicate() {
        val html = """
            <div data-tracks-url=" https://www.ytysxs.com/?audioigniter_playlist_id=11 "></div>
            <div data-tracks-url=""></div>
            <div data-tracks-url="https://www.ytysxs.com/?audioigniter_playlist_id=11"></div>
            <div data-tracks-url="//www.ytysxs.com/?audioigniter_playlist_id=12"></div>
        """.trimIndent()

        assertEquals(
            listOf(
                "https://www.ytysxs.com/?audioigniter_playlist_id=11",
                "//www.ytysxs.com/?audioigniter_playlist_id=12",
            ),
            parseYtysxsPlaylists(html),
        )
    }

    @Test
    fun ytysxsTracksMergeDeduplicateAndSortNaturally() {
        val json = """
            [
              {"title":"第10集 终章","audio":"//media.example.com/10.mp3","subtitle":"播音甲","cover":"//img.example.com/10.jpg"},
              {"title":"","audio":"//media.example.com/empty-title.mp3"},
              {"title":"坏数据","audio":""},
              "not-an-object",
              {"title":"第2集 开始","audio":"https://media.example.com/2.mp3"},
              {"title":"第1集 开篇","audio":"https://media.example.com/1.mp3","subtitle":null},
              {"title":"重复","audio":"https://media.example.com/2.mp3"}
            ]
        """.trimIndent()
        val playlist = "https://www.ytysxs.com/?audioigniter_playlist_id=11"

        val chapters = parseYtysxsTracks(json, playlist)
        assertEquals(4, chapters.size)

        val t1 = chapters.indexOfFirst { it.title == "第1集 开篇" }
        val t2 = chapters.indexOfFirst { it.title == "第2集 开始" }
        val t10 = chapters.indexOfFirst { it.title == "第10集 终章" }
        assertTrue(t1 in 0 until t2)
        assertTrue(t2 in 0 until t10)

        val first = chapters[t1]
        assertEquals("https://media.example.com/1.mp3", first.id)
        assertEquals("https://media.example.com/1.mp3", first.url)
        assertEquals("", first.extra["artist"])
        assertEquals("", first.extra["cover"])
        assertEquals(playlist, first.extra["playlist"])

        val tenth = chapters[t10]
        // id 与空标题回退保留原始 audio；只有 url / cover 做了 fixUrl。
        assertEquals("//media.example.com/10.mp3", tenth.id)
        assertEquals("https://media.example.com/10.mp3", tenth.url)
        assertEquals("播音甲", tenth.extra["artist"])
        assertEquals("https://img.example.com/10.jpg", tenth.extra["cover"])
        assertEquals(playlist, tenth.extra["playlist"])

        val fallback = chapters.first { it.id == "//media.example.com/empty-title.mp3" }
        assertEquals("//media.example.com/empty-title.mp3", fallback.title)
        assertEquals("https://media.example.com/empty-title.mp3", fallback.url)

        assertEquals(1, chapters.count { it.url == "https://media.example.com/2.mp3" })
    }

    @Test
    fun ytysxsCollectChaptersMergesMultiplePlaylistsInOrder() {
        val first = JSONArray("""[{"title":"甲","audio":"https://media.example.com/1.mp3"}]""")
        val second = JSONArray(
            """[
                {"title":"甲的重复项","audio":"https://media.example.com/1.mp3"},
                {"title":"乙","audio":"https://media.example.com/2.mp3"}
            ]""",
        )

        val chapters = ytysxsCollectChapters(listOf("p1" to first, "p2" to second))
        assertEquals(2, chapters.size)
        val one = chapters.first { it.id == "https://media.example.com/1.mp3" }
        assertEquals("甲", one.title)
        assertEquals("p1", one.extra["playlist"])
        val two = chapters.first { it.id == "https://media.example.com/2.mp3" }
        assertEquals("乙", two.title)
        assertEquals("p2", two.extra["playlist"])
    }

    @Test
    fun ytysxsResolveBuildsPlayableFromChapter() {
        val source = YtysxsSource()
        val book = Book.create(sourceId = "ytysxs", rawId = "101", title = "书")
        val chapter = Chapter(
            id = "a",
            title = "第一章",
            url = "https://fallback.example.com/fallback.mp3",
            extra = mapOf("audio" to "//media.example.com/a.mp3"),
        )

        val playable = runBlocking { source.resolve(book, chapter) }
        assertEquals(PlayableKind.audio, playable.kind)
        assertEquals("https://media.example.com/a.mp3", playable.url)
        assertEquals("audio/mpeg", playable.mimeType)
        assertFalse(playable.live)
        assertFalse(playable.cached)
        assertEquals("https://www.ytysxs.com/", playable.headers["Referer"])
        assertEquals(AppHttpClient.USER_AGENT, playable.headers["User-Agent"])
        assertEquals(listOf("Referer", "User-Agent"), playable.headers.keys.toList())

        // extra.audio 为空串时不回退 chapter.url（与 Dart 的 ?? 语义一致）。
        val blocked = expectFailure {
            runBlocking {
                source.resolve(book, Chapter(id = "b", title = "第二章", url = "https://fallback.example.com/2.mp3", extra = mapOf("audio" to "")))
            }
        }
        assertEquals("该章节没有可播放的音频地址", blocked.message)

        val fallback = runBlocking {
            source.resolve(book, Chapter(id = "c", title = "第三章", url = "//media.example.com/c.mp3"))
        }
        assertEquals("https://media.example.com/c.mp3", fallback.url)

        val empty = expectFailure {
            runBlocking { source.resolve(book, Chapter(id = "d", title = "第四章")) }
        }
        assertEquals("该章节没有可播放的音频地址", empty.message)
    }

    @Test
    fun ytysxsCatalogRejectsUnknownCategoryBeforeRequest() {
        val error = expectFailure { runBlocking { YtysxsSource().catalog(" 不存在 ", 1) } }
        assertEquals("悦听有声书没有这个分类：不存在", error.message)
    }

    // ------------------------------------------------------------------
    // 评书随身听
    // ------------------------------------------------------------------

    @Test
    fun psmp3IndexBooksParsesAndSkipsInvalidLinks() {
        val html = """
            <html><body>
              <div class="fenli"><a href="/stf-styy.html"> 隋唐演义 </a></div>
              <div class="fenli"><a href="https://www.psmp3.com/stf-styy.html">重复</a></div>
              <div class="fenli"><a href="/stf-123.html"></a></div>
              <div class="fenli"><a href="https://www.psmp3.com/ykc-sgyy.html#top">三国演义</a></div>
              <div class="fenli"><a href="https://evil.example.com/stf-fake.html">站外</a></div>
              <div class="fenli"><a href="/stf/sui-tang-1.html">分卷不是书</a></div>
              <div class="fenli"><a>没有链接</a></div>
              <div class="fenli"><a href="//www.psmp3.com/zzz-abc.html">未知演员</a></div>
            </body></html>
        """.trimIndent()

        val books = parsePsmp3IndexBooks(html)
        assertEquals(
            listOf("psmp3:stf-styy", "psmp3:stf-123", "psmp3:ykc-sgyy", "psmp3:zzz-abc"),
            books.map { it.id },
        )

        val first = books[0]
        assertEquals("隋唐演义", first.title)
        assertEquals("单田芳", first.author)
        assertEquals("单田芳", first.category)
        assertEquals("https://www.psmp3.com/stf-styy.html", first.sourceUrl)
        assertEquals("stf-styy", first.extra["slug"])

        val second = books[1]
        assertEquals("stf-123", second.title)
        assertEquals("单田芳", second.author)
        assertEquals("单田芳", second.category)
        assertEquals("https://www.psmp3.com/stf-123.html", second.sourceUrl)

        val third = books[2]
        assertEquals("三国演义", third.title)
        assertEquals("袁阔成", third.author)
        assertEquals("https://www.psmp3.com/ykc-sgyy.html#top", third.sourceUrl)
        assertEquals("ykc-sgyy", third.rawId)

        val fourth = books[3]
        assertEquals("未知演员", fourth.title)
        assertEquals("", fourth.author)
        assertEquals("", fourth.category)
    }

    @Test
    fun psmp3NavBooksUsesTitleAttribute() {
        val html = """
            <div class="list-nav">
              <a href="/stf-styy.html" title=" 隋唐演义 ">隋唐演义 第1回</a>
              <a href="/stf-styy.html" title="重复">重复</a>
              <a href="/stf-lsxx.html" title="">明英烈</a>
              <a href="/ykc-sgyy.html" title="三国演义">三国</a>
              <a href="https://www.psmp3.com/stf/page/2.html" title="页码">2</a>
            </div>
        """.trimIndent()

        val books = parsePsmp3NavBooks(html)
        assertEquals(listOf("stf-styy", "stf-lsxx", "ykc-sgyy"), books.map { it.rawId })
        assertEquals(listOf("隋唐演义", "stf-lsxx", "三国演义"), books.map { it.title })
        assertEquals(listOf("单田芳", "单田芳", "袁阔成"), books.map { it.author })
    }

    @Test
    fun psmp3PartsFiltersCurrentBook() {
        val html = """
            <h2><a href="/stf-styy/001.html"> 第001回 </a></h2>
            <h2><a href="https://www.psmp3.com/stf-styy/002.html"> 第002回 </a></h2>
            <h2><a href="/stf-styy/001.html"> 重复卷 </a></h2>
            <h2><a href="/stf-lsxx/001.html">别的书</a></h2>
            <h2><a href="https://evil.example.com/stf-styy/003.html">站外</a></h2>
            <h2><a href="/stf-styy/004">无扩展名</a></h2>
            <a href="/stf-styy/005.html">不在 h2 里</a>
        """.trimIndent()

        assertEquals(
            listOf(
                "https://www.psmp3.com/stf-styy/001.html",
                "https://www.psmp3.com/stf-styy/002.html",
            ),
            parsePsmp3Parts(html, "stf-styy"),
        )
        assertEquals(emptyList<String>(), parsePsmp3Parts(html, "ykc-sgyy"))
    }

    @Test
    fun psmp3TracksParsesAPlayerScripts() {
        val page = """
            <html><body>
            <script>
            var unrelated = { name: "不要", artist: "x", url: "https://media.psmp3.com/not-track.mp3" };
            new APlayer({
              container: document.getElementById('aplayer1'),
              audio: [
                { name: '第001回', artist: '单田芳', url: 'https://media.psmp3.com/stf/001.mp3' },
                {
                  name: "第002回",
                  artist: "单田芳",
                  url: "//media.psmp3.com/stf/002.mp3"
                },
                { name: '没地址', artist: '单田芳' },
                { name: '空地址', artist: '单田芳', url: '' },
                { name: '空艺人', url: 'https://media.psmp3.com/stf/003.mp3' }
              ]
            });
            </script>
            <script>
            var other = 1;
            new APlayer({ container: null, audio: [{ name: "第004回", url: "https://media.psmp3.com/stf/004.mp3", artist: "袁阔成" }] });
            </script>
            </body></html>
        """.trimIndent()

        val tracks = psmp3Tracks(page)
        assertEquals(
            listOf(
                Psmp3Track("第001回", "单田芳", "https://media.psmp3.com/stf/001.mp3"),
                Psmp3Track("第002回", "单田芳", "https://media.psmp3.com/stf/002.mp3"),
                Psmp3Track("空艺人", "", "https://media.psmp3.com/stf/003.mp3"),
                Psmp3Track("第004回", "袁阔成", "https://media.psmp3.com/stf/004.mp3"),
            ),
            tracks,
        )
        assertTrue(tracks.none { it.url.contains("not-track") })
    }

    @Test
    fun psmp3ChaptersMergePartsDeduplicateAndSort() {
        val part1 = """
            <script>new APlayer({container: x, audio: [
              {name:'第10回 终章',artist:'单田芳',url:'https://media.psmp3.com/a/10.mp3'},
              {name:'第2回 继续',artist:'单田芳',url:'https://media.psmp3.com/a/2.mp3'},
              {name:'第1回 开篇',artist:'单田芳',url:'https://media.psmp3.com/a/1.mp3'}
            ]});</script>
        """.trimIndent()
        val part2 = """
            <script>new APlayer({container: x, audio: [
              {name:'第3回 新章',artist:'单田芳',url:'https://media.psmp3.com/a/3.mp3'},
              {name:'重复卷',artist:'单田芳',url:'https://media.psmp3.com/a/1.mp3'},
              {artist:'单田芳',url:'https://media.psmp3.com/a/fallback.mp3'}
            ]});</script>
        """.trimIndent()
        val part1Url = "https://www.psmp3.com/stf-styy/001.html"
        val part2Url = "https://www.psmp3.com/stf-styy/002.html"

        val chapters = buildPsmp3Chapters(listOf(Psmp3PartPage(part1Url, part1), Psmp3PartPage(part2Url, part2)))
        assertEquals(5, chapters.size)
        assertEquals(chapters.size, chapters.map { it.id }.toSet().size)

        val byId = chapters.associateBy { it.id }
        val first = byId.getValue("https://media.psmp3.com/a/1.mp3")
        assertEquals("第1回 开篇", first.title)
        assertEquals("https://media.psmp3.com/a/1.mp3", first.url)
        assertEquals("单田芳", first.extra["artist"])
        assertEquals(part1Url, first.extra["part"])
        assertEquals(1, chapters.count { it.id == "https://media.psmp3.com/a/1.mp3" })

        val third = byId.getValue("https://media.psmp3.com/a/3.mp3")
        assertEquals("第3回 新章", third.title)
        assertEquals(part2Url, third.extra["part"])

        val fallback = byId.getValue("https://media.psmp3.com/a/fallback.mp3")
        assertEquals("https://media.psmp3.com/a/fallback.mp3", fallback.title)
        assertEquals("单田芳", fallback.extra["artist"])
        assertEquals(part2Url, fallback.extra["part"])

        val titleOrder = chapters.map { it.title }.filter { it.startsWith("第") }
        assertEquals(listOf("第1回 开篇", "第2回 继续", "第3回 新章", "第10回 终章"), titleOrder)
        val order = titleOrder.map { chapters.indexOfFirst { chapter -> chapter.title == it } }
        assertEquals(order.sorted(), order)
    }

    @Test
    fun psmp3MetaParsesSitemapAndDescription() {
        val html = """
            <html><head>
              <meta name="description" content=" 单田芳评书《隋唐演义》，共100回。 ">
            </head><body>
              <div class="sitemap">
                <a href="/">首页</a>
                <a href="/stf.html">单田芳</a>
                <a href="/stf-styy.html">隋唐演义</a>
              </div>
            </body></html>
        """.trimIndent()

        val meta = parsePsmp3DetailMeta(html)
        assertEquals("隋唐演义", meta.title)
        assertEquals("单田芳评书《隋唐演义》，共100回。", meta.description)

        val empty = parsePsmp3DetailMeta("<html><body></body></html>")
        assertEquals("", empty.title)
        assertEquals("", empty.description)
    }

    @Test
    fun psmp3PathsAndImportSlug() {
        assertEquals("/stf-styy.html", psmp3PathOf("https://www.psmp3.com/stf-styy.html"))
        assertEquals("/ykc-sgyy.html", psmp3PathOf("http://psmp3.com/ykc-sgyy.html"))
        assertEquals("/stf-styy/001.html", psmp3PathOf("//www.psmp3.com/stf-styy/001.html"))
        assertNull(psmp3PathOf("https://evil.example.com/stf-styy.html"))
        assertNull(psmp3PathOf("not a url"))
        assertNull(psmp3PathOf(""))

        val invalid = expectFailure { psmp3ValidUri("not a url") }
        assertEquals("评书随身听地址无效：not a url", invalid.message)

        assertEquals("stf-styy", psmp3ImportSlug("分享 https://www.psmp3.com/stf-styy.html 给你"))
        assertEquals("stf-styy", psmp3ImportSlug("https://www.psmp3.com/stf-styy/001.html"))
        assertNull(psmp3ImportSlug("https://example.com/stf-styy.html"))
        assertNull(psmp3ImportSlug("没有链接"))
        assertNull(psmp3ImportSlug("https://www.psmp3.com/"))
        assertNull(psmp3ImportSlug("https://www.psmp3.com/stf.html"))
    }

    @Test
    fun psmp3ResolveBuildsPlayableWithSiteReferer() {
        val source = Psmp3Source()
        val book = Book.create(sourceId = "psmp3", rawId = "stf-styy", title = "隋唐演义")
        val chapter = Chapter(
            id = "c1",
            title = "第1回",
            url = "https://fallback.example.com/1.mp3",
            extra = mapOf("audio" to "https://media.example.com/stf/1.mp3"),
        )

        val playable = runBlocking { source.resolve(book, chapter) }
        assertEquals(PlayableKind.audio, playable.kind)
        assertEquals("https://media.example.com/stf/1.mp3", playable.url)
        assertEquals("audio/mpeg", playable.mimeType)
        assertFalse(playable.live)
        assertEquals("https://www.psmp3.com/", playable.headers["Referer"])
        assertEquals(AppHttpClient.USER_AGENT, playable.headers["User-Agent"])
        assertEquals(listOf("Referer", "User-Agent"), playable.headers.keys.toList())

        val fallback = runBlocking {
            source.resolve(book, Chapter(id = "c2", title = "第2回", url = "//media.example.com/stf/2.mp3"))
        }
        assertEquals("https://media.example.com/stf/2.mp3", fallback.url)

        val empty = expectFailure {
            runBlocking { source.resolve(book, Chapter(id = "c3", title = "第3回")) }
        }
        assertEquals("该章节没有可播放的音频地址", empty.message)
    }

    @Test
    fun psmp3CatalogRejectsUnknownCategoryBeforeRequest() {
        val error = expectFailure { runBlocking { Psmp3Source().catalog("不存在", 1) } }
        assertEquals("评书随身听没有这个分类：不存在", error.message)
    }

    // ------------------------------------------------------------------
    // 听听FM：签名与基础工具
    // ------------------------------------------------------------------

    @Test
    fun tingtingFmSignatureMatchesWebAlgorithm() {
        assertEquals("a%20b%21%27%28%29%2A~%E4%B8%AD", ttfmEncode("a b!'()*~中"))
        assertEquals("", ttfmEncode(""))
        assertEquals("h5_6.6.3.4", ttfmEncode("h5_6.6.3.4"))
        assertEquals("900150983cd24fb0d6963f7d28e17f72", ttfmMd5Hex("abc"))

        val data = linkedMapOf(
            "version" to "h5_6.6.3.4",
            "client" to "h5_testclient",
            "keyword" to "新闻 联播",
            "type" to "3",
        )
        assertEquals(
            "client=h5_testclient&keyword=%E6%96%B0%E9%97%BB%20%E8%81%94%E6%92%AD&type=3&version=h5_6.6.3.4" +
                "&api_sign=8db523e8a6fc12b2fb7e28336be48eed",
            ttfmSignedQuery(data, "1Ftjv0bfpVmqbE38"),
        )
    }

    @Test
    fun tingtingFmTextAndIntConversions() {
        assertEquals("", ttfmText(null))
        assertEquals("", ttfmText(JSONObject.NULL))
        assertEquals("abc", ttfmText("  abc "))
        assertEquals("123", ttfmText(123))
        assertEquals("true", ttfmText(true))

        assertEquals(0, ttfmInt(null))
        assertEquals(0, ttfmInt(JSONObject.NULL))
        assertEquals(7, ttfmInt(" 7 "))
        assertEquals(3, ttfmInt(3L))
        assertEquals(0, ttfmInt("not-a-number"))

        assertNull(ttfmUnwrap(JSONObject.NULL))
        assertNull(ttfmUnwrap(null))
        val obj = JSONObject().put("a", 1)
        assertEquals(obj, ttfmUnwrap(obj))
    }

    @Test
    fun tingtingFmBeijingDayUsesChinaTime() {
        assertEquals("2026-01-02", ttfmBeijingDay(Instant.parse("2026-01-01T16:00:00Z").toEpochMilli()))
        assertEquals("2026-01-02", ttfmBeijingDay(Instant.parse("2026-01-01T16:30:00Z").toEpochMilli()))
        assertEquals("2026-01-01", ttfmBeijingDay(Instant.parse("2026-01-01T15:59:59Z").toEpochMilli()))
        assertEquals("2026-01-01", ttfmBeijingDay(Instant.parse("2025-12-31T16:00:00Z").toEpochMilli()))
        assertEquals("2025-12-31", ttfmBeijingDay(Instant.parse("2025-12-31T15:59:59Z").toEpochMilli()))
    }

    @Test
    fun tingtingFmChapterHelpers() {
        val live = ttfmLiveChapter("101")
        assertEquals("live:101", live.id)
        assertEquals("直播", live.title)
        assertEquals("ttfm:live:101", live.url)
        assertEquals(true, live.extra["live"])
        assertEquals("101", live.extra["radioId"])

        val audio = ttfmAudioChapter(
            JSONObject("""{"h_audio_id":701,"audio_name":"20250102期: 早新闻","s_time":"07:30"}"""),
            "2025-01-02",
        )
        assertEquals("audio:701", audio.id)
        assertEquals("2025-01-02 07:30 早新闻", audio.title)
        assertEquals("ttfm:audio:701", audio.url)
        assertEquals(false, audio.extra["live"])
        assertEquals("701", audio.extra["audioId"])
        assertEquals("2025-01-02", audio.extra["broadcastDate"])

        // 双引号里的音频名和半角/全角冒号的前缀都能去掉；没有 s_time 时只拼日期。
        val fullWidth = ttfmAudioChapter(
            JSONObject("""{"h_audio_id":"702","audio_name":"20250102期：午间新闻","s_time":""}"""),
            "2025-01-02",
        )
        assertEquals("2025-01-02 午间新闻", fullWidth.title)

        val bare = ttfmAudioChapter(JSONObject("""{"h_audio_id":"703","audio_name":"无前缀节目"}"""))
        assertEquals("audio:703", bare.id)
        assertEquals("无前缀节目", bare.title)
        assertEquals("", bare.extra["broadcastDate"])
    }

    @Test
    fun tingtingFmSplitRefHandlesRadioAndProgram() {
        assertEquals("radio" to "101", ttfmSplitRef("radio:101"))
        assertEquals("program" to "abc", ttfmSplitRef("program:abc"))
        assertEquals("radio" to "a:b", ttfmSplitRef("radio:a:b"))

        for (bad in listOf("", "radio", ":101", "radio:")) {
            val error = expectFailure { ttfmSplitRef(bad) }
            assertEquals("无法识别的听听FM书籍地址：$bad", error.message)
        }
    }

    // ------------------------------------------------------------------
    // 听听FM：电台、搜索、节目
    // ------------------------------------------------------------------

    @Test
    fun tingtingFmRadiosParseHomepageData() {
        val data = JSONObject(
            """{
              "bj_radio": [
                {"content":"101","radio_name":"北京新闻广播","fm":"FM 94.5","file_url":"https://img.example.com/101.jpg","program_name":"早间新闻"},
                {"h_radio_id":"102","name":"北京交通广播","fm":"FM 103.9","file_url":"","list_cover":"//img.example.com/102.jpg"},
                {"content":"103","radio_name":"北京音乐广播","fm":"FM 97.4","cover":"https://img.example.com/103.jpg","program_name":""},
                "not-an-object",
                {"h_radio_id":"104","name":"无封面电台"}
              ]
            }""",
        )

        val books = ttfmRadiosFromData(data)
        assertEquals(listOf("tingtingfm:radio:101", "tingtingfm:radio:102", "tingtingfm:radio:103", "tingtingfm:radio:104"), books.map { it.id })
        assertTrue(books.all { it.sourceId == "tingtingfm" })
        assertTrue(books.all { it.category == "北京电台" })
        assertTrue(books.all { it.sourceUrl == "https://mobile.tingtingfm.com/" })

        val first = books[0]
        assertEquals("radio:101", first.rawId)
        assertEquals("北京新闻广播", first.title)
        assertEquals("FM 94.5", first.author)
        assertEquals("https://img.example.com/101.jpg", first.coverUrl)
        assertEquals("正在播：早间新闻", first.description)
        assertEquals(1, first.chapters.size)
        assertEquals("live:101", first.chapters[0].id)
        assertEquals("直播", first.chapters[0].title)
        assertEquals("ttfm:live:101", first.chapters[0].url)
        assertEquals(true, first.chapters[0].extra["live"])
        assertEquals("101", first.chapters[0].extra["radioId"])

        val second = books[1]
        assertEquals("北京交通广播", second.title)
        assertEquals("//img.example.com/102.jpg", second.coverUrl)
        assertEquals("电台直播，可回听网页节目单里已播完的节目。", second.description)

        val third = books[2]
        assertEquals("https://img.example.com/103.jpg", third.coverUrl)
        assertEquals("电台直播，可回听网页节目单里已播完的节目。", third.description)

        val fourth = books[3]
        assertEquals("", fourth.author)
        assertEquals("", fourth.coverUrl)
        assertEquals("电台直播，可回听网页节目单里已播完的节目。", fourth.description)
    }

    @Test
    fun tingtingFmRadiosRejectMalformedData() {
        val incomplete = expectFailure {
            ttfmRadiosFromData(JSONObject("""{"bj_radio":[{"content":"","radio_name":"缺编号"}]}"""))
        }
        assertEquals("听听FM 返回的电台数据不完整", incomplete.message)

        val missingTitle = expectFailure {
            ttfmRadiosFromData(JSONObject("""{"bj_radio":[{"content":"101","radio_name":""}]}"""))
        }
        assertEquals("听听FM 返回的电台数据不完整", missingTitle.message)

        for (bad in listOf(null, JSONObject("{}"), JSONArray("[]"), JSONObject("""{"bj_radio":{}}"""))) {
            val error = expectFailure { ttfmRadiosFromData(bad) }
            assertEquals("听听FM 首页接口返回结构异常", error.message)
        }
    }

    @Test
    fun tingtingFmSearchParsesRadiosAndProgramsWithDeduplication() {
        val radioData = JSONObject(
            """{"list":[
              {"data":{"id":201,"title":"北京新闻广播","sub_title":"FM 100.6","cover":"https://img.example.com/201.jpg"}},
              {"data":{"id":"201","title":"重复电台"}},
              {"data":{"id":"","title":"无编号"}},
              {"data":{"id":202,"title":""}},
              {"data":{"id":203,"title":"无封面"}},
              {"foo":"bar"},
              "not-an-object"
            ]}""",
        )
        val seen = HashSet<String>()
        val radios = ttfmSearchRows(radioData, "3", seen)
        assertEquals(listOf("radio:201", "radio:203"), radios.map { it.rawId })
        assertEquals(listOf("tingtingfm:radio:201", "tingtingfm:radio:203"), radios.map { it.id })

        val first = radios[0]
        assertEquals("北京新闻广播", first.title)
        assertEquals("FM 100.6", first.author)
        assertEquals("https://img.example.com/201.jpg", first.coverUrl)
        assertEquals("电台直播与节目单回听", first.description)
        assertEquals("北京电台", first.category)
        assertEquals("https://mobile.tingtingfm.com/", first.sourceUrl)
        assertEquals(listOf("live:201"), first.chapters.map { it.id })
        assertEquals(true, first.chapters[0].extra["live"])
        assertEquals("201", first.chapters[0].extra["radioId"])

        val second = radios[1]
        assertEquals("无封面", second.title)
        assertEquals("", second.author)
        assertEquals("", second.coverUrl)
        assertEquals(listOf("live:203"), second.chapters.map { it.id })

        val programData = JSONObject(
            """{"list":[
              {"data":{"id":"301","title":"评书联播","sub_title":"单田芳","cover":"https://img.example.com/301.jpg"}},
              {"data":{"id":"301","title":"重复节目"}}
            ]}""",
        )
        val programs = ttfmSearchRows(programData, "4", seen)
        assertEquals(1, programs.size)
        val program = programs[0]
        assertEquals("program:301", program.rawId)
        assertEquals("评书联播", program.title)
        assertEquals("单田芳", program.author)
        assertEquals("https://img.example.com/301.jpg", program.coverUrl)
        assertEquals("节目历史回听", program.description)
        assertEquals("广播节目", program.category)
        assertTrue(program.chapters.isEmpty())

        // 同一个 seen 集合跨页/跨类型共享：再次传入相同数据时被去重。
        assertTrue(ttfmSearchRows(radioData, "3", seen).isEmpty())
        assertTrue(ttfmSearchRows(programData, "4", seen).isEmpty())

        for (bad in listOf(null, JSONObject("{}"), JSONObject("""{"list":{}}"""))) {
            val error = expectFailure { ttfmSearchRows(bad, "3") }
            assertEquals("听听FM 搜索接口返回结构异常", error.message)
        }
    }

    @Test
    fun tingtingFmRadioDetailListsTodayAndYesterdayAudio() {
        val book = Book.create(
            sourceId = "tingtingfm",
            rawId = "radio:101",
            title = "旧标题",
            author = "旧作者",
            coverUrl = "https://img.example.com/old.jpg",
            category = "北京电台",
            extra = mapOf("keep" to "yes"),
        )
        val data = JSONObject(
            """{
              "info": {"name":"北京新闻广播","fm":"FM 94.5","list_cover":"https://img.example.com/radio-list.jpg","cover":"https://img.example.com/radio-cover.jpg"},
              "list": {
                "today": [
                  {"h_audio_id":"5003","audio_name":"20260102期：晚报","s_time":"18:00","play_url":"https://media.example.com/5003.mp3"},
                  {"h_audio_id":"5001","audio_name":"20260102期：早报","s_time":"07:30","play_url":"https://media.example.com/5001.mp3"},
                  {"h_audio_id":"5002","audio_name":"预告","s_time":"08:00","play_url":""},
                  {"h_audio_id":"0","audio_name":"无编号","s_time":"09:00","play_url":"https://media.example.com/0.mp3"},
                  {"h_audio_id":"5004","audio_name":"","title":"午间新闻","s_time":"12:00","play_url":"https://media.example.com/5004.mp3"},
                  {"h_audio_id":"5001","audio_name":"重复音频","s_time":"19:00","play_url":"https://media.example.com/dup.mp3"}
                ],
                "yesterday": [
                  {"h_audio_id":"4001","audio_name":"20260101期: 昨日早报","s_time":"07:00","play_url":"https://media.example.com/4001.mp3"},
                  "not-an-object"
                ]
              }
            }""",
        )
        val nowMs = Instant.parse("2026-01-01T16:30:00Z").toEpochMilli()

        val updated = ttfmRadioDetail(book, "101", data, nowMs)
        assertEquals("北京新闻广播", updated.title)
        assertEquals("FM 94.5", updated.author)
        assertEquals("https://img.example.com/radio-list.jpg", updated.coverUrl)
        assertEquals(
            "电台直播；下面是今天和昨天网页节目单里已经播完、可以回听的节目。更多历史节目请搜索节目名称。",
            updated.description,
        )
        assertEquals("北京电台", updated.category)
        assertEquals("yes", updated.extra["keep"])
        assertEquals(
            listOf("live:101", "audio:5001", "audio:5004", "audio:5003", "audio:4001"),
            updated.chapters.map { it.id },
        )

        val live = updated.chapters[0]
        assertEquals(true, live.extra["live"])
        assertEquals("101", live.extra["radioId"])

        val early = updated.chapters[1]
        assertEquals("2026-01-02 07:30 早报", early.title)
        assertEquals("ttfm:audio:5001", early.url)
        assertEquals(false, early.extra["live"])
        assertEquals("5001", early.extra["audioId"])
        assertEquals("2026-01-02", early.extra["broadcastDate"])

        assertEquals("2026-01-02 12:00 午间新闻", updated.chapters[2].title)
        assertEquals("2026-01-02 18:00 晚报", updated.chapters[3].title)

        val yesterday = updated.chapters[4]
        assertEquals("2026-01-01 07:00 昨日早报", yesterday.title)
        assertEquals("2026-01-01", yesterday.extra["broadcastDate"])
        assertEquals(false, yesterday.extra["live"])
    }

    @Test
    fun tingtingFmRadioDetailFallsBackToBookFields() {
        val book = Book.create(
            sourceId = "tingtingfm",
            rawId = "radio:101",
            title = "旧标题",
            author = "旧作者",
            coverUrl = "https://img.example.com/old.jpg",
            category = "北京电台",
        )
        val data = JSONObject("""{"info":{"name":"","fm":"","list_cover":"","cover":""}}""")
        val updated = ttfmRadioDetail(book, "101", data, Instant.parse("2026-01-01T16:30:00Z").toEpochMilli())
        assertEquals("旧标题", updated.title)
        assertEquals("旧作者", updated.author)
        assertEquals("https://img.example.com/old.jpg", updated.coverUrl)
        assertEquals(listOf("live:101"), updated.chapters.map { it.id })

        // list 不是对象时忽略节目单，只保留直播。
        val withArray = ttfmRadioDetail(
            book,
            "101",
            JSONObject("""{"info":{"name":"电台"},"list":[]}"""),
            Instant.parse("2026-01-01T16:30:00Z").toEpochMilli(),
        )
        assertEquals(listOf("live:101"), withArray.chapters.map { it.id })

        for (bad in listOf(null, JSONObject("{}"), JSONObject("""{"info":null}"""))) {
            val error = expectFailure { ttfmRadioDetail(book, "101", bad, 0L) }
            assertEquals("听听FM 没有返回这个电台的信息", error.message)
        }
    }

    @Test
    fun tingtingFmProgramDetailParsesAnchorsAndChapters() {
        val original = Book.create(
            sourceId = "tingtingfm",
            rawId = "program:301",
            title = "旧节目名",
            author = "旧主播",
            coverUrl = "https://img.example.com/old-program.jpg",
            description = "旧简介",
            sourceUrl = "https://mobile.tingtingfm.com/v3/program/301",
            category = "广播节目",
            extra = mapOf("origin" to "search"),
        )
        val info = JSONObject(
            """{"title":"评书联播","anchor":["单田芳","","袁阔成"],"cover":"https://img.example.com/program.jpg","description":"经典评书","belong_radio":"北京新闻广播"}""",
        )
        val page = JSONArray(
            """[
              {"h_audio_id":"701","audio_name":"20250102期: 第1期 开篇","s_time":"08:00"},
              {"h_audio_id":"", "audio_name":"无编号"},
              {"h_audio_id":"702","title":"第2期 继续","audio_name":"","s_time":"08:30"},
              {"h_audio_id":703,"audio_name":"第3期 结束","s_time":""}
            ]""",
        )

        val updated = ttfmProgramDetail(original, info, page)
        assertEquals("评书联播", updated.title)
        assertEquals("单田芳 · 袁阔成", updated.author)
        assertEquals("https://img.example.com/program.jpg", updated.coverUrl)
        assertEquals("经典评书", updated.description)
        assertEquals("广播节目", updated.category)
        assertEquals(mapOf("origin" to "search", "belongRadio" to "北京新闻广播"), updated.extra)

        assertEquals(listOf("audio:701", "audio:702", "audio:703"), updated.chapters.map { it.id })
        assertEquals("08:00 第1期 开篇", updated.chapters[0].title)
        assertEquals("", updated.chapters[0].extra["broadcastDate"])
        assertEquals(false, updated.chapters[0].extra["live"])
        assertEquals("701", updated.chapters[0].extra["audioId"])
        assertEquals("08:30 第2期 继续", updated.chapters[1].title)
        assertEquals("第3期 结束", updated.chapters[2].title)
        assertEquals("703", updated.chapters[2].extra["audioId"])
        assertTrue(updated.chapters.all { it.extra["broadcastDate"] == "" })
    }

    @Test
    fun tingtingFmProgramDetailFallsBackAndValidatesStructure() {
        val original = Book.create(
            sourceId = "tingtingfm",
            rawId = "program:301",
            title = "旧节目名",
            author = "旧主播",
            coverUrl = "https://img.example.com/old-program.jpg",
            description = "旧简介",
            category = "广播节目",
            extra = mapOf("origin" to "search"),
        )
        val info = JSONObject("""{"title":"","anchor":[],"cover":"","description":""}""")
        val updated = ttfmProgramDetail(original, info, JSONArray())
        assertEquals("旧节目名", updated.title)
        assertEquals("旧主播", updated.author)
        assertEquals("https://img.example.com/old-program.jpg", updated.coverUrl)
        assertEquals("旧简介", updated.description)
        assertTrue(updated.chapters.isEmpty())
        assertEquals(mapOf("origin" to "search", "belongRadio" to ""), updated.extra)

        val noTitle = expectFailure { ttfmProgramDetail(original, null, JSONArray()) }
        assertEquals("听听FM 没有返回这个节目的信息", noTitle.message)
        val noTitle2 = expectFailure { ttfmProgramDetail(original, "not-an-object", JSONArray()) }
        assertEquals("听听FM 没有返回这个节目的信息", noTitle2.message)
        for (badPage in listOf(null, JSONObject("{}"), "not-an-array")) {
            val error = expectFailure { ttfmProgramDetail(original, info, badPage) }
            assertEquals("听听FM 节目目录格式不正确", error.message)
        }
    }

    @Test
    fun tingtingFmProgramsFromHtmlParsesCardsAndSkipsAlbums() {
        val html = """
            <html><body>
              <div class="card">
                <h4 class="card-title"><a href="/program/abc123"> 北京新闻 </a></h4>
                <img src="//img.example.com/abc.jpg">
                <p class="card-description"> 早间新闻节目 </p>
              </div>
              <div class="card">
                <h4 class="card-title"><a href="https://mobile.tingtingfm.com/program/def456">城市广播</a></h4>
                <img src="https://img.example.com/def.jpg">
              </div>
              <div class="card">
                <h4 class="card-title"><a href="/v3/album/999">播客专辑</a></h4>
              </div>
              <div class="card">
                <h4 class="card-title"><a href="/program/empty"></a></h4>
              </div>
              <div class="card">
                <h4 class="card-title"><a href="/program/xyz789">无图节目</a></h4>
                <p class="card-description"></p>
              </div>
            </body></html>
        """.trimIndent()

        val books = ttfmProgramsFromHtml(html)
        assertEquals(
            listOf("tingtingfm:program:abc123", "tingtingfm:program:def456", "tingtingfm:program:xyz789"),
            books.map { it.id },
        )
        val first = books[0]
        assertEquals("北京新闻", first.title)
        assertEquals("北京广播电视台", first.author)
        assertEquals("//img.example.com/abc.jpg", first.coverUrl)
        assertEquals("早间新闻节目", first.description)
        assertEquals("/program/abc123", first.sourceUrl)
        assertEquals("广播节目", first.category)
        assertTrue(first.chapters.isEmpty())

        val second = books[1]
        assertEquals("城市广播", second.title)
        assertEquals("https://img.example.com/def.jpg", second.coverUrl)
        assertEquals("", second.description)
        assertEquals("https://mobile.tingtingfm.com/program/def456", second.sourceUrl)

        val third = books[2]
        assertEquals("无图节目", third.title)
        assertEquals("", third.coverUrl)
        assertEquals("", third.description)

        val error = expectFailure { ttfmProgramsFromHtml("<html><body><div class='other'>没有卡片</div></body></html>") }
        assertEquals("听听FM 节目页面结构变化，找不到节目列表", error.message)
    }

    // ------------------------------------------------------------------
    // 听听FM：播放地址解析
    // ------------------------------------------------------------------

    @Test
    fun tingtingFmLivePlayablePrefersHlsThenMp3() {
        val both = JSONObject(
            """{"info":{"play_urls":{"hls":"https://media.example.com/live/101.m3u8","mp3":"https://media.example.com/live/101.mp3"}}}""",
        )
        val hls = ttfmLivePlayable(both)
        assertEquals(PlayableKind.audio, hls.kind)
        assertEquals("https://media.example.com/live/101.m3u8", hls.url)
        assertTrue(hls.live)
        assertFalse(hls.cached)
        assertEquals("application/vnd.apple.mpegurl", hls.mimeType)
        assertEquals(listOf("Referer", "X-Media-Type"), hls.headers.keys.toList())
        assertEquals("https://mobile.tingtingfm.com/", hls.headers["Referer"])
        assertEquals("hls", hls.headers["X-Media-Type"])

        val mp3Only = JSONObject(
            """{"info":{"play_urls":{"hls":"","mp3":"https://media.example.com/live/102.mp3"}}}""",
        )
        val mp3 = ttfmLivePlayable(mp3Only)
        assertEquals(PlayableKind.audio, mp3.kind)
        assertEquals("https://media.example.com/live/102.mp3", mp3.url)
        assertTrue(mp3.live)
        assertNull(mp3.mimeType)
        assertEquals(mapOf("Referer" to "https://mobile.tingtingfm.com/"), mp3.headers)

        val noPlayUrls = JSONObject("""{"info":{"name":"无流"}}""")
        for (bad in listOf(null, JSONObject("{}"), JSONObject("""{"info":null}"""), JSONObject("""{"info":{"play_urls":null}}"""), noPlayUrls, JSONObject("""{"info":{"play_urls":{"hls":"ftp://x/1.m3u8","mp3":""}}}"""))) {
            val error = expectFailure { ttfmLivePlayable(bad) }
            assertEquals("听听FM 暂未提供这个电台的直播地址", error.message)
        }
    }

    @Test
    fun tingtingFmAudioPlayableSelectsMatchingAudio() {
        val data = JSONObject(
            """{"info":{"is_free":1,"is_buy":0},"list":[
              {"h_audio_id":"999","play_url":"https://media.example.com/other.mp3"},
              {"h_audio_id":"701","play_url":"https://media.example.com/701.mp3"},
              {"h_audio_id":"701","play_url":"https://media.example.com/701-second.mp3"},
              {"h_audio_id":"702","play_url":"ftp://not-http"}
            ]}""",
        )
        val playable = ttfmAudioPlayable("701", data)
        assertEquals(PlayableKind.audio, playable.kind)
        assertEquals("https://media.example.com/701.mp3", playable.url)
        assertFalse(playable.live)
        assertNull(playable.mimeType)
        assertEquals(mapOf("Referer" to "https://mobile.tingtingfm.com/"), playable.headers)
    }

    @Test
    fun tingtingFmAudioPlayableRejectsPaidAndMissingAudio() {
        val paid = JSONObject(
            """{"info":{"is_free":0,"is_buy":0},"list":[{"h_audio_id":"701","play_url":"https://media.example.com/701.mp3"}]}""",
        )
        val paidError = expectFailure { ttfmAudioPlayable("701", paid) }
        assertEquals("这期节目需要在听听FM登录或购买后收听", paidError.message)

        val paidStringFlag = JSONObject(
            """{"info":{"is_free":"0"},"list":[{"h_audio_id":"701","play_url":"https://media.example.com/701.mp3"}]}""",
        )
        val paidStringError = expectFailure { ttfmAudioPlayable("701", paidStringFlag) }
        assertEquals("这期节目需要在听听FM登录或购买后收听", paidStringError.message)

        val bought = JSONObject(
            """{"info":{"is_free":0,"is_buy":1},"list":[{"h_audio_id":"701","play_url":"https://media.example.com/701.mp3"}]}""",
        )
        assertEquals("https://media.example.com/701.mp3", ttfmAudioPlayable("701", bought).url)

        val missing = JSONObject(
            """{"info":{"is_free":1},"list":[{"h_audio_id":"999","play_url":"https://media.example.com/other.mp3"}]}""",
        )
        val missingError = expectFailure { ttfmAudioPlayable("701", missing) }
        assertEquals("听听FM 没有返回这一期的播放地址，可能已下架", missingError.message)

        val relative = JSONObject(
            """{"info":{"is_free":1},"list":[{"h_audio_id":"701","play_url":"/relative.mp3"}]}""",
        )
        val relativeError = expectFailure { ttfmAudioPlayable("701", relative) }
        assertEquals("听听FM 没有返回这一期的播放地址，可能已下架", relativeError.message)

        for (bad in listOf(null, JSONObject("{}"), JSONObject("""{"info":{"is_free":1},"list":{}}"""))) {
            val error = expectFailure { ttfmAudioPlayable("701", bad) }
            assertEquals("听听FM 播放接口返回结构异常", error.message)
        }
    }

    // ------------------------------------------------------------------
    // 请求前的参数校验（不联网）
    // ------------------------------------------------------------------

    @Test
    fun sourcesValidateCategoryAndQueryBeforeRequesting() {
        val ttfmCategory = expectFailure { runBlocking { TingTingFmSource().catalog("不存在", 1) } }
        assertEquals("听听FM 没有这个分类：不存在", ttfmCategory.message)

        val ttfmSearch = expectFailure { runBlocking { TingTingFmSource().search("   ", 1) } }
        assertEquals("请输入要搜索的电台或节目名称", ttfmSearch.message)

        // 搜索只取第一页，后续页直接返回空列表，不发起请求。
        assertEquals(emptyList<Book>(), runBlocking { TingTingFmSource().search("新闻", 2) })

        // 没有可用音频编号 / 电台编号时，resolve 在请求前就失败。
        val source = TingTingFmSource()
        val book = Book.create(sourceId = "tingtingfm", rawId = "program:1", title = "节目")
        val noAudio = expectFailure {
            runBlocking { source.resolve(book, Chapter(id = "c", title = "章节")) }
        }
        assertEquals("这期节目没有记录音频编号", noAudio.message)
        val noRadio = expectFailure {
            runBlocking {
                source.resolve(book, Chapter(id = "live:c", title = "直播", extra = mapOf("live" to true)))
            }
        }
        assertEquals("这条直播没有记录电台编号", noRadio.message)
    }

    @Test
    fun importLinksRejectUnsupportedInput() {
        runBlocking {
            assertNull(YtysxsSource().importLink("没有链接"))
            assertNull(YtysxsSource().importLink("https://example.com/archives/123.html"))
            assertNull(Psmp3Source().importLink("没有链接"))
            assertNull(Psmp3Source().importLink("https://example.com/stf-styy.html"))
        }
    }
}
