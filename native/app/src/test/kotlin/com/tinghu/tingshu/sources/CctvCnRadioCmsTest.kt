package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.PlayableKind
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 央视直播、云听电台、念音/有听这三个源的纯解析逻辑测试（不访问网络、不依赖 Android API）。
 *
 * fixture 里的时间戳均按北京时间手工算好：
 * 1700000000 秒 = 2023-11-15 06:13:20，1700003600 = 07:13:20，1700007200 = 08:13:20。
 */
class CctvCnRadioCmsTest {

    private val client = AppHttpClient()

    // ---------------------------------------------------------------- 央视直播

    @Test
    fun cctvSourcePropertiesAndChannelTable() {
        val source = CctvSource(client)
        assertEquals("cctv_live", source.id)
        assertEquals("央视直播", source.name)
        assertEquals("电台直播", source.group)
        assertTrue(source.supportsSearch)
        assertTrue(source.supportsCatalog)
        assertFalse(source.supportsImport)
        assertFalse(source.isPersonalResource)
        assertEquals(listOf("央视频道"), source.categories)
        assertEquals(
            "央视各频道的电视直播，只播声音（纯音频流）。部分时段因版权限制不能播放。",
            source.description,
        )

        val channels = CctvSource.CHANNELS
        assertEquals(20, channels.size)
        assertEquals(20, channels.map { it.first }.toSet().size)
        assertEquals("cctv1" to "CCTV-1 综合", channels.first())
        assertEquals("cctv17" to "CCTV-17 农业农村", channels.last())
        assertEquals("cctv5plus" to "CCTV-5+ 体育赛事", channels[7])
        assertEquals("cctvjilu" to "CCTV-9 纪录", channels[11])
        assertEquals("cctvchild" to "CCTV-14 少儿", channels[16])
        assertTrue(channels.all { it.second.startsWith("CCTV-") })
        assertEquals("cctv1" to "CCTV-1 综合", CctvSource.channelOf("cctv1"))
        val error = assertThrows(Exception::class.java) { CctvSource.channelOf("cctv99") }
        assertEquals("没有这个央视频道：cctv99", error.message)
    }

    @Test
    fun cctvChannelSearchMatchingAndPaging() {
        assertEquals(
            listOf("cctv1"),
            CctvSource.matchChannels("CCTV-1", 1).let { codes ->
                // "CCTV-1" 也会命中 CCTV-10..17 的前缀，这里只断言 CCTV-1 在最前
                codes.take(1)
            },
        )
        assertEquals(listOf("cctv1", "cctv10", "cctv11", "cctv12", "cctv13", "cctvchild", "cctv15", "cctv16", "cctv17"), CctvSource.matchChannels("cctv-1", 1))
        assertEquals(listOf("cctv5", "cctv5plus"), CctvSource.matchChannels("CCTV-5", 1))
        assertEquals(listOf("cctv5", "cctv5plus"), CctvSource.matchChannels(" 体育 ", 1))
        assertEquals(listOf("cctv1"), CctvSource.matchChannels("综合", 1))
        assertEquals(listOf("cctvjilu"), CctvSource.matchChannels("JILU", 1))
        assertEquals(listOf("cctv5plus"), CctvSource.matchChannels("cctv5plus", 1))
        // 汉字之间夹空格也能找到
        assertEquals(listOf("cctv13"), CctvSource.matchChannels("新 闻", 1))
        assertEquals(20, CctvSource.matchChannels("cctv", 1).size)
        // 空关键字 / 无结果 / 翻页越界
        assertEquals(emptyList<String>(), CctvSource.matchChannels("", 1))
        assertEquals(emptyList<String>(), CctvSource.matchChannels("   ", 1))
        assertEquals(emptyList<String>(), CctvSource.matchChannels("不存在的频道", 1))
        assertEquals(emptyList<String>(), CctvSource.matchChannels("cctv", 2))
        assertEquals(emptyList<String>(), CctvSource.matchChannels("", 0))
    }

    @Test
    fun cctvBookAndChapterModel() {
        val guided = CctvSource.bookFor("cctv5plus", JSONObject().put("isLive", " 体育新闻 "))
        assertEquals("cctv_live:cctv5plus", guided.id)
        assertEquals("cctv_live", guided.sourceId)
        assertEquals("cctv5plus", guided.rawId)
        assertEquals("CCTV-5+ 体育赛事", guided.title)
        assertEquals("央视", guided.author)
        assertEquals("", guided.coverUrl)
        assertEquals("正在播：体育新闻", guided.description)
        assertEquals("https://tv.cctv.com/live/cctv5plus", guided.sourceUrl)
        assertEquals("央视频道", guided.category)
        assertEquals(1, guided.chapters.size)
        val live = guided.chapters[0]
        assertEquals("cctv-live:cctv5plus", live.id)
        assertEquals("直播", live.title)
        assertEquals("cctv-live:cctv5plus", live.url)
        assertEquals(true, live.extra["live"])
        assertEquals("cctv5plus", live.extra["channel"])
        assertEquals("cctv5plus", guided.extra["channel"])

        val plain = CctvSource.bookFor("cctv1", null)
        assertEquals("电视直播（纯音频）", plain.description)
        assertEquals("cctv1", plain.chapters[0].extra["channel"])
        // isLive 是空串时也当没有节目
        assertEquals("电视直播（纯音频）", CctvSource.bookFor("cctv2", JSONObject().put("isLive", "   ")).description)
    }

    @Test
    fun cctvChannelCodeFromBookChapterOrUrl() {
        val bare = Book(id = "cctv_live:x", sourceId = "cctv_live", rawId = "x", title = "测试频道")
        // 书籍 extra 优先
        val withBookExtra = bare.copy(extra = mapOf("channel" to "cctv3"))
        assertEquals("cctv3", CctvSource.codeOf(withBookExtra, CctvSource.liveChapter("cctv1")))
        // 其次章节 extra
        assertEquals("cctv1", CctvSource.codeOf(bare, CctvSource.liveChapter("cctv1")))
        // 再从章节 url 解析
        val urlOnly = Chapter(id = "x", title = "直播", url = "cctv-live:cctv5plus")
        assertEquals("cctv5plus", CctvSource.codeOf(bare, urlOnly))
        val urlChapterWithoutExtra = Chapter(id = "cctv-live:cctv7", title = "直播", url = "cctv-live:cctv7")
        assertEquals("cctv7", CctvSource.codeOf(bare, urlChapterWithoutExtra))
        // 章节 extra 里非法值不认，继续走 url；都认不出才抛错
        val badExtra = Chapter(id = "x", title = "直播", url = "cctv-live:cctv9".replace("cctv9", "cctvjilu"), extra = mapOf("channel" to ""))
        assertEquals("cctvjilu", CctvSource.codeOf(bare, badExtra))
        val unknown = assertThrows(Exception::class.java) {
            CctvSource.codeOf(bare, Chapter(id = "x", title = "直播", url = "https://tv.cctv.com/live/"))
        }
        assertEquals("无法识别的央视频道：测试频道", unknown.message)
        assertEquals("无法识别的央视频道：测试频道", assertThrows(Exception::class.java) { CctvSource.codeOf(bare, null) }.message)
    }

    @Test
    fun cctvBeijingTimeHelpers() {
        // 2024-01-01 00:00:00 北京时间 = 2023-12-31 16:00 UTC
        assertEquals("20240101", CctvSource.beijingDay(1704038400000L))
        assertEquals("20231231", CctvSource.beijingDay(1704038399999L))
        assertEquals("20231115", CctvSource.beijingDay(1700000000000L))
        // 2024-01-01 20:00 北京时间
        assertEquals("20240101", CctvSource.beijingDay(1704110400000L))
        assertEquals("06:13", CctvSource.beijingHm(1700000000L))
        assertEquals("07:13", CctvSource.beijingHm(1700003600L))
        assertEquals("08:13", CctvSource.beijingHm(1700007200L))
        assertEquals("", CctvSource.beijingHm(0L))
        assertEquals("", CctvSource.beijingHm(-5L))
    }

    @Test
    fun cctvProgramGuideDescription() {
        assertEquals("电视直播（纯音频）。节目单暂时取不到。", CctvSource.describe(null, 1700000000L))

        val programs = JSONArray()
            .put(JSONObject().put("st", 1700000000L).put("et", 1700003600L).put("t", "新闻直播间"))
            .put(JSONObject().put("st", 1700003600L).put("et", 1700007200L).put("t", "朝闻天下"))
        val entry = JSONObject().put("isLive", " 新闻直播间 ").put("program", programs)

        // 06:13 正在播第一档：第一档带 ▶
        assertEquals(
            "正在播：新闻直播间\n今天的节目（北京时间）：\n▶ 06:13 新闻直播间\n  07:13 朝闻天下",
            CctvSource.describe(entry, 1700000000L),
        )
        // 07:13 整点时第一档恰好结束（et 不包含），第二档开始
        assertEquals(
            "正在播：新闻直播间\n今天的节目（北京时间）：\n  06:13 新闻直播间\n▶ 07:13 朝闻天下",
            CctvSource.describe(entry, 1700003600L),
        )
        // 没有正在播的节目时不要「正在播：」那一行
        val noLive = JSONObject().put("program", programs)
        assertEquals(
            "今天的节目（北京时间）：\n▶ 06:13 新闻直播间\n  07:13 朝闻天下",
            CctvSource.describe(noLive, 1700000000L),
        )
        // 空节目单 → 兜底文案
        assertEquals(
            "电视直播（纯音频）。",
            CctvSource.describe(JSONObject().put("program", JSONArray()), 1700000000L),
        )
        // 节目缺 t 字段时标题当空串，不抛异常
        val incomplete = JSONObject().put(
            "program",
            JSONArray().put(JSONObject().put("st", 1700000000L).put("et", 1700003600L)),
        )
        assertEquals("今天的节目（北京时间）：\n▶ 06:13", CctvSource.describe(incomplete, 1700000000L))
        // entry 里 program 不是数组时忽略
        assertEquals("电视直播（纯音频）。", CctvSource.describe(JSONObject().put("program", "oops"), 1700000000L))
    }

    @Test
    fun cctvStreamPayloadParsing() {
        // 真实接口：一段 JS 里用单引号包着 JSON，可能带 BOM 与换行
        val wrapped = "\uFEFF" + "var html5VideoData = '{\n" +
            "\"play\":\"1\",\n" +
            "\"hls_url\":{\"hls6\":\"//hls.example.com/live/cctv1.m3u8\"}\n" +
            "}';getHtml5VideoData('pa://cctv_p2p_hdcctv1');"
        val data = CctvSource.payload(wrapped)
        assertEquals("1", data.optString("play"))
        assertEquals("//hls.example.com/live/cctv1.m3u8", data.getJSONObject("hls_url").getString("hls6"))

        // 直接是 JSON 也接受
        val direct = CctvSource.payload("{\"play\":\"1\",\"hls_url\":{\"hls6\":\"http://hls.example.com/cctv2.m3u8\"}}")
        assertEquals("1", direct.optString("play"))

        // 取不到 JSON → 统一报错文案
        assertEquals(
            "央视直播接口返回了无法识别的数据",
            assertThrows(Exception::class.java) { CctvSource.payload("<html>error</html>") }.message,
        )
        assertEquals(
            "央视直播接口返回了无法识别的数据",
            assertThrows(Exception::class.java) { CctvSource.payload("var html5VideoData = '{oops}';") }.message,
        )
    }

    @Test
    fun cctvPlayableSuccessAndErrors() {
        val ok = JSONObject(
            "{\"play\":\"1\",\"hls_url\":{\"hls6\":\"//hls.example.com/live/cctv1.m3u8\"},\"hls_url2\":{\"hls6\":\"http://not-used\"}}",
        )
        val playable = CctvSource.playableFrom(ok)
        // 协议相对地址补成 https；只取 hls_url.hls6
        assertEquals("https://hls.example.com/live/cctv1.m3u8", playable.url)
        assertEquals(PlayableKind.audio, playable.kind)
        assertTrue(playable.live)
        assertEquals("application/vnd.apple.mpegurl", playable.mimeType)
        assertEquals("hls", playable.headers["X-Media-Type"])
        assertEquals("https://tv.cctv.com/live/", playable.headers["Referer"])
        assertEquals(2, playable.headers.size)

        // https 直链保持原样
        val https = CctvSource.playableFrom(
            JSONObject("{\"play\":\"1\",\"hls_url\":{\"hls6\":\"https://hls.example.com/live/cctv2.m3u8\"}}"),
        )
        assertEquals("https://hls.example.com/live/cctv2.m3u8", https.url)

        // play == "0"：把央视给的版权/时段提示原样抛给用户
        val blocked = JSONObject("{\"play\":\"0\",\"tip_msg\":\" 该频道因版权限制暂时无法播放 \"}")
        assertEquals(
            "该频道因版权限制暂时无法播放",
            assertThrows(Exception::class.java) { CctvSource.playableFrom(blocked) }.message,
        )
        // play == "0" 且没有提示 → 默认文案
        assertEquals(
            "央视这个时段暂不提供该频道的直播",
            assertThrows(Exception::class.java) { CctvSource.playableFrom(JSONObject("{\"play\":\"0\"}")) }.message,
        )
        // 播放正常但没有可用的 http(s) 流
        assertEquals(
            "央视没有给出这个频道的音频流",
            assertThrows(Exception::class.java) { CctvSource.playableFrom(JSONObject("{\"play\":\"1\"}")) }.message,
        )
        assertEquals(
            "央视没有给出这个频道的音频流",
            assertThrows(Exception::class.java) {
                CctvSource.playableFrom(JSONObject("{\"play\":\"1\",\"hls_url\":\"bad\"}"))
            }.message,
        )
        assertEquals(
            "央视没有给出这个频道的音频流",
            assertThrows(Exception::class.java) {
                CctvSource.playableFrom(JSONObject("{\"play\":\"1\",\"hls_url\":{\"hls6\":\"rtmp://live.example.com/cctv1\"}}"))
            }.message,
        )
    }

    // ---------------------------------------------------------------- 云听电台

    @Test
    fun cnRadioSourcePropertiesAndProvinces() {
        val source = CnRadioSource(client)
        assertEquals("cnradio", source.id)
        assertEquals("云听电台", source.name)
        assertEquals("电台直播", source.group)
        assertTrue(source.supportsSearch)
        assertTrue(source.supportsCatalog)
        assertFalse(source.supportsImport)
        assertFalse(source.isPersonalResource)
        assertEquals(
            "央广「云听」的广播电台直播：中国之声、经济之声和各省市电台，央广频道可回听最近 7 天节目。",
            source.description,
        )

        val provinces = CnRadioSource.PROVINCES
        assertEquals(32, provinces.size)
        assertEquals("央广", provinces.keys.first())
        assertEquals(0, provinces["央广"])
        assertEquals(110000, provinces["北京"])
        assertEquals(340000, provinces["安徽"])
        assertEquals(660000, provinces["新疆兵团"])
        assertEquals("浙江", provinces.keys.last())
        assertEquals(provinces.keys.toList(), source.categories)
        assertEquals(7, CnRadioSource.REPLAY_DAYS)

        assertEquals("央广", CnRadioSource.provinceName(0))
        assertEquals("安徽", CnRadioSource.provinceName(340000))
        assertEquals("浙江", CnRadioSource.provinceName(330000))
        assertEquals("广播", CnRadioSource.provinceName(999999))
    }

    @Test
    fun cnRadioSignatureAndSignedUrl() {
        assertEquals("D41D8CD98F00B204E9800998ECF8427E", CnRadioSource.md5HexUpper(""))
        assertEquals("B24F7DB627A3FFF02E2EE981127FCE88", CnRadioSource.buildSign(
            mapOf("categoryId" to "0", "provinceCode" to "340000"),
            "1700000000000",
        ))
        // 参数顺序不影响签名（内部按字符串排序）
        assertEquals(
            "B24F7DB627A3FFF02E2EE981127FCE88",
            CnRadioSource.buildSign(
                linkedMapOf("provinceCode" to "340000", "categoryId" to "0"),
                "1700000000000",
                CnRadioSource.SIGN_KEY,
            ),
        )
        assertEquals(
            "D9EC670A27D70119E794B2D8FFCD5292",
            CnRadioSource.buildSign(
                mapOf("broadcastId" to "123", "date" to "2023-11-15"),
                "1700000000000",
            ),
        )
        // 空值参数也参与签名（前后顺序：provinceCode 在 timestamp 之前）
        assertEquals(
            "28EFEC15F5945D36E071F1B020CFC4E7",
            CnRadioSource.buildSign(mapOf("provinceCode" to ""), "1700000000000"),
        )
        assertEquals(
            "https://ytmsout.radio.cn/web/appBroadcast/list?categoryId=0&provinceCode=340000&timestamp=1700000000000",
            CnRadioSource.buildSignedUrl(
                "/web/appBroadcast/list",
                mapOf("provinceCode" to "340000", "categoryId" to "0"),
                "1700000000000",
            ),
        )
        assertEquals(
            "https://ytmsout.radio.cn/web/appProgram/listByDate?broadcastId=123&date=2023-11-15&timestamp=1700000000000",
            CnRadioSource.buildSignedUrl(
                "/web/appProgram/listByDate",
                mapOf("date" to "2023-11-15", "broadcastId" to "123"),
                "1700000000000",
            ),
        )
    }

    @Test
    fun cnRadioStationJsonToBook() {
        val station = JSONObject()
            .put("contentId", " 123456 ")
            .put("title", " 中国之声 ")
            .put("image", "https://img.example.com/radio.png")
            .put("subtitle", "倾听中国的声音")
        val book = CnRadioSource.bookFromStation(station, 0)
        assertEquals("cnradio:123456", book.id)
        assertEquals("cnradio", book.sourceId)
        assertEquals("123456", book.rawId)
        assertEquals("中国之声", book.title)
        assertEquals("广播电台", book.author)
        assertEquals("https://img.example.com/radio.png", book.coverUrl)
        assertEquals("倾听中国的声音", book.description)
        assertEquals("https://www.radio.cn/", book.sourceUrl)
        assertEquals("央广", book.category)
        assertEquals(mapOf("provinceCode" to 0), book.extra)
        assertEquals(1, book.chapters.size)
        val live = book.chapters[0]
        assertEquals("123456:live", live.id)
        assertEquals("直播", live.title)
        assertEquals("cnradio-live:123456", live.url)
        assertEquals(true, live.extra["live"])

        // 缺 subtitle/image 时用空串；category 看省份代码
        val beijing = CnRadioSource.bookFromStation(JSONObject().put("contentId", "9").put("title", "北京新闻广播"), 110000)
        assertEquals("北京", beijing.category)
        assertEquals("", beijing.coverUrl)
        assertEquals("", beijing.description)
        assertEquals(mapOf("provinceCode" to 110000), beijing.extra)

        // 不完整的数据直接报错，而不是生成空书名
        assertEquals(
            "云听返回的电台数据不完整",
            assertThrows(Exception::class.java) {
                CnRadioSource.bookFromStation(JSONObject().put("contentId", "1"), 0)
            }.message,
        )
        assertEquals(
            "云听返回的电台数据不完整",
            assertThrows(Exception::class.java) {
                CnRadioSource.bookFromStation(JSONObject().put("title", "缺编号"), 0)
            }.message,
        )
    }

    @Test
    fun cnRadioSearchWordsAndFilter() {
        assertEquals(listOf("中国", "之声"), CnRadioSource.parseSearchWords(" 中国  之声 "))
        assertEquals(listOf("cctv", "新闻"), CnRadioSource.parseSearchWords("CCTV 新闻"))
        assertEquals(emptyList<String>(), CnRadioSource.parseSearchWords("   "))
        assertEquals(listOf("经济"), CnRadioSource.parseSearchWords("经济"))

        fun station(title: String) = Book(id = "cnradio:$title", sourceId = "cnradio", rawId = title, title = title)
        val all = listOf(
            station("中国之声"),
            station("经济之声"),
            station("北京新闻广播"),
            station("中国交通广播"),
            station("China Radio"),
        )
        // 所有词都必须命中（AND），忽略大小写
        assertEquals(
            listOf("中国之声", "中国交通广播"),
            CnRadioSource.filterStations(all, listOf("中国")).map { it.title },
        )
        assertEquals(
            listOf("中国之声"),
            CnRadioSource.filterStations(all, listOf("中国", "之声")).map { it.title },
        )
        assertEquals(
            listOf("北京新闻广播"),
            CnRadioSource.filterStations(all, listOf("新闻")).map { it.title },
        )
        assertEquals(
            listOf("China Radio"),
            CnRadioSource.filterStations(all, listOf("radio")).map { it.title },
        )
        assertEquals(emptyList<Book>(), CnRadioSource.filterStations(all, listOf("不存在")))
        assertEquals(emptyList<Book>(), CnRadioSource.filterStations(all, emptyList()))

        // 最多返回 60 条
        val many = (1..80).map { station("电台$it") }
        val limited = CnRadioSource.filterStations(many, listOf("电台"))
        assertEquals(60, limited.size)
        assertEquals("电台1", limited.first().title)
    }

    @Test
    fun cnRadioBeijingDayAndTimeHelpers() {
        // 2024-01-01 00:00 北京时间起算新的一天
        assertEquals("2023-12-31", CnRadioSource.dayString(1704038399999L))
        assertEquals("2024-01-01", CnRadioSource.dayString(1704038400000L))
        // 2024-01-01 20:00 北京时间仍是当天；到 2024-01-02 00:00 才跨天
        assertEquals("2024-01-01", CnRadioSource.dayString(1704110399999L))
        assertEquals("2024-01-01", CnRadioSource.dayString(1704110400000L))
        assertEquals("2024-01-01", CnRadioSource.dayString(1704124799999L))
        assertEquals("2024-01-02", CnRadioSource.dayString(1704124800000L))

        // Dart asInt：大整数不能截成 Int；字符串数字容错；非法 → 0
        assertEquals(1700000000000L, CnRadioSource.asLong(1700000000000L))
        assertEquals(1700000000000L, CnRadioSource.asLong(" 1700000000000 "))
        assertEquals(0L, CnRadioSource.asLong("abc"))
        assertEquals(0L, CnRadioSource.asLong(null))
        assertEquals(0L, CnRadioSource.asLong(JSONObject.NULL))
        assertEquals(1L, CnRadioSource.asLong(1))
        assertEquals("", CnRadioSource.asText(null))
        assertEquals("", CnRadioSource.asText(JSONObject.NULL))
        assertEquals("x", CnRadioSource.asText(" x "))
    }

    @Test
    fun cnRadioReplayChapterFilteringSortingAndTitles() {
        // 当前时间与节目 startTime/endTime 同单位（秒）：2023-11-15 08:13:20 北京时间
        val now = 1700007200L
        fun program(
            id: String,
            name: String,
            start: Long,
            end: Long,
            high: String = "",
            low: String = "",
            enable: Int = 1,
        ) = JSONObject()
            .put("id", id)
            .put("programName", name)
            .put("startTime", start)
            .put("endTime", end)
            .put("playUrlHigh", high)
            .put("playUrlLow", low)
            .put("enableStatus", enable)

        val p1 = program("p1", "新闻和报纸摘要", 1699999200L, 1700001000L, high = "http://cdn.example.com/p1.mp3")
        val p1Duplicate = program("p1", "重播", 1699999200L, 1700001000L, high = "http://cdn.example.com/dup.mp3")
        val p2 = program("p2", "早间新闻", 1700001000L, 1700002800L, low = "http://cdn.example.com/p2-low.mp3")
        val p3 = program("p3", "直播中节目", 1700002800L, 1700010000L, high = "http://cdn.example.com/p3.mp3")
        val p4 = program("p4", "已停用节目", 1700000000L, 1700001000L, high = "http://cdn.example.com/p4.mp3", enable = 0)
        val p5 = program("p5", "无地址节目", 1700000000L, 1700001000L)
        // 故意打乱顺序，结果必须按 startTime 升序
        val input = listOf(p2, p1, p3, p1Duplicate, p4, p5)

        // 08:13:20 时：p1(06:30 结束)、p2(07:00 结束) 已播完；p3 要到 09:00 才结束，
        // 必须被「未播完过滤」排除（按 lead 决策修正了 Dart 原版毫秒/秒混用的 bug）。
        val seen = LinkedHashSet<String>()
        val chapters = CnRadioSource.replayChaptersForDay(input, "2023-11-15", now, seen)

        assertEquals(listOf("p1", "p2"), chapters.map { it.id })
        assertEquals("11月15日 06:00 新闻和报纸摘要", chapters[0].title)
        assertEquals("11月15日 06:30 早间新闻", chapters[1].title)
        assertEquals("http://cdn.example.com/p1.mp3", chapters[0].url)
        // playUrlHigh 为空时退回 playUrlLow
        assertEquals("http://cdn.example.com/p2-low.mp3", chapters[1].url)
        // start/end 是秒，durationMs 换算成毫秒：1800 秒 → 1_800_000 ms
        assertEquals(1_800_000L, chapters[0].durationMs)
        assertEquals(1_800_000L, chapters[1].durationMs)
        assertEquals(false, chapters[0].extra["live"])
        assertEquals("2023-11-15", chapters[0].extra["broadcastDate"])
        assertEquals(1699999200L, chapters[0].extra["startTime"])

        // 已出现过的 id 记在 seen 里，第二天再遇到同 id 不会重复
        assertTrue(seen.contains("p1"))
        assertTrue(seen.contains("p2"))
        assertFalse(seen.contains("p3"))
        val nextDay = listOf(program("p1", "重播", 1699999200L, 1700001000L, high = "http://cdn.example.com/next.mp3"))
        assertEquals(emptyList<Chapter>(), CnRadioSource.replayChaptersForDay(nextDay, "2023-11-14", now, seen))
        assertEquals(setOf("p1", "p2"), seen)

        // 更早的时刻（06:38:20）：只有 06:30 结束的 p1 已播完
        val filtered = CnRadioSource.replayChaptersForDay(input, "2023-11-15", 1700001500L, LinkedHashSet())
        assertEquals(listOf("p1"), filtered.map { it.id })

        // 到 09:00:00 整点：p3 的 endTime == now（含边界）才入选，时长 7200 秒 → 7_200_000 ms
        val finished = CnRadioSource.replayChaptersForDay(input, "2023-11-15", 1700010000L, LinkedHashSet())
        assertEquals(listOf("p1", "p2", "p3"), finished.map { it.id })
        assertEquals("11月15日 07:00 直播中节目", finished[2].title)
        assertEquals("http://cdn.example.com/p3.mp3", finished[2].url)
        assertEquals(7_200_000L, finished[2].durationMs)

        // 没有节目 / 全部未播完 → 空
        assertEquals(emptyList<Chapter>(), CnRadioSource.replayChaptersForDay(emptyList(), "2023-11-15", now, LinkedHashSet()))

        // startTime 缺失（0）的节目标题只用节目名
        val noStart = program("p9", "整点新闻", 0L, 0L, high = "http://cdn.example.com/p9.mp3")
        val noStartChapters = CnRadioSource.replayChaptersForDay(listOf(noStart), "2023-11-15", now, LinkedHashSet())
        assertEquals(listOf("整点新闻"), noStartChapters.map { it.title })
        // end <= start 时没有时长
        assertNull(noStartChapters[0].durationMs)

        // enableStatus 可能是字符串 "0"
        val disabledString = program("p10", "停用", 1699999200L, 1700001000L, high = "http://cdn.example.com/p10.mp3", enable = 0)
            .put("enableStatus", "0")
        assertEquals(
            emptyList<Chapter>(),
            CnRadioSource.replayChaptersForDay(listOf(disabledString), "2023-11-15", now, LinkedHashSet()),
        )
        // 缺失 id 的节目跳过，但不会影响其他节目
        val noId = program("", "无编号", 1699999200L, 1700001000L, high = "http://cdn.example.com/no-id.mp3")
        val mixed = CnRadioSource.replayChaptersForDay(listOf(noId, p2), "2023-11-15", now, LinkedHashSet())
        assertEquals(listOf("p2"), mixed.map { it.id })
    }

    @Test
    fun cnRadioTitleAndLiveUrlPriority() {
        // 1700000000 秒 = 06:13（北京时间），分钟带前导零
        val morning = JSONObject().put("programName", "新闻直播间").put("startTime", 1700000000L)
        assertEquals("11月15日 06:13 新闻直播间", CnRadioSource.titleOf(morning))
        val zero = JSONObject().put("programName", "整点新闻").put("startTime", 0L)
        assertEquals("整点新闻", CnRadioSource.titleOf(zero))
        val blank = JSONObject().put("programName", " ").put("startTime", 0L)
        assertEquals("", CnRadioSource.titleOf(blank))

        // playUrlHigh / playUrlLow 选择
        assertEquals(
            "http://high.example.com/a.mp3",
            CnRadioSource.playUrlOf(JSONObject().put("playUrlHigh", "http://high.example.com/a.mp3").put("playUrlLow", "http://low.example.com/a.mp3")),
        )
        assertEquals(
            "http://low.example.com/a.mp3",
            CnRadioSource.playUrlOf(JSONObject().put("playUrlHigh", "  ").put("playUrlLow", " http://low.example.com/a.mp3 ")),
        )
        assertEquals("", CnRadioSource.playUrlOf(JSONObject()))

        // 直播地址优先级：mp3PlayUrlHigh > playUrlMulti > mp3PlayUrlLow > playUrlLow
        val full = JSONObject()
            .put("mp3PlayUrlHigh", "https://high.example.com/live.m3u8")
            .put("playUrlMulti", "https://multi.example.com/live.m3u8")
            .put("mp3PlayUrlLow", "https://low.example.com/live.m3u8")
            .put("playUrlLow", "https://lowest.example.com/live.m3u8")
        assertEquals("https://high.example.com/live.m3u8", CnRadioSource.liveUrlOf(full))

        // 高码率不是 http(s) 时继续往后找（Dart 只判断 startsWith('http')）
        val skipHigh = JSONObject()
            .put("mp3PlayUrlHigh", "rtmp://high.example.com/live")
            .put("playUrlMulti", " https://multi.example.com/live.m3u8 ")
            .put("mp3PlayUrlLow", "https://low.example.com/live.m3u8")
            .put("playUrlLow", "https://lowest.example.com/live.m3u8")
        assertEquals("https://multi.example.com/live.m3u8", CnRadioSource.liveUrlOf(skipHigh))

        val skipTwo = JSONObject()
            .put("mp3PlayUrlHigh", "")
            .put("mp3PlayUrlLow", "https://low.example.com/live.m3u8")
            .put("playUrlLow", "https://lowest.example.com/live.m3u8")
        assertEquals("https://low.example.com/live.m3u8", CnRadioSource.liveUrlOf(skipTwo))

        val lowestOnly = JSONObject().put("playUrlLow", "http://lowest.example.com/live.mp3")
        assertEquals("http://lowest.example.com/live.mp3", CnRadioSource.liveUrlOf(lowestOnly))

        assertNull(CnRadioSource.liveUrlOf(JSONObject().put("mp3PlayUrlHigh", "ftp://x").put("playUrlLow", "")))
        assertNull(CnRadioSource.liveUrlOf(JSONObject()))
    }

    // ---------------------------------------------------------------- 念音 / 有听（同一套 CMS）

    @Test
    fun cmsSourceProperties() {
        val nianYin = NianYinSource(client)
        assertEquals("nianyin", nianYin.id)
        assertEquals("念音网", nianYin.name)
        assertEquals("在线内容", nianYin.group)
        assertEquals(
            "念音听书网的有声小说、评书、相声小品等；部分内容需要会员，个别集的音频已下架。",
            nianYin.description,
        )
        assertTrue(nianYin.supportsSearch)
        assertTrue(nianYin.supportsCatalog)
        assertTrue(nianYin.supportsImport)
        assertFalse(nianYin.isPersonalResource)
        assertEquals("https://www.nianyin.com/", nianYin.site)

        val youTing = YouTingSource(client)
        assertEquals("youting", youTing.id)
        assertEquals("有听网", youTing.name)
        assertEquals("在线内容", youTing.group)
        assertEquals(
            "有听网的有声小说、评书、相声小品等；部分内容需要会员，个别集的音频已下架。",
            youTing.description,
        )
        assertTrue(youTing.supportsSearch)
        assertTrue(youTing.supportsCatalog)
        assertTrue(youTing.supportsImport)
        assertEquals("https://www.ting15.com/", youTing.site)

        val expectedCategories = listOf(
            "武侠玄幻", "恐怖灵异", "推理悬疑", "都市言情", "家庭伦理",
            "官场职场", "经典评书", "曲艺戏曲", "相声小品", "助眠音频",
        )
        assertEquals(expectedCategories, nianYin.categories)
        assertEquals(expectedCategories, youTing.categories)
        assertEquals("wuxiaxuanhuan/", CmsAudioSource.CATEGORY_PATHS["武侠玄幻"])
        assertEquals("wenxuemingzhu/", CmsAudioSource.CATEGORY_PATHS["官场职场"])
        assertEquals("yinyue/", CmsAudioSource.CATEGORY_PATHS["助眠音频"])
    }

    @Test
    fun cmsDesktopAndMobileListParsing() {
        val source = NianYinSource(client)
        val page = "https://www.nianyin.com/wuxiaxuanhuan/"

        // 电脑版模板：.category-list > li
        val desktopHtml = """
            <html><body>
            <div class="category-list">
              <ul>
                <li>
                  <div class="img"><img src="//img.example.com/cover1.jpg" /></div>
                  <div class="info">
                    <h4><a href="/wuxiaxuanhuan/1770.html"> 斗破苍穹 </a></h4>
                    <p>作者：天蚕土豆</p>
                    <p>播音：玄音</p>
                    <p>状态：已完成</p>
                    <p>时间：2024-01-02 10:00</p>
                  </div>
                </li>
                <li>
                  <div class="img"><img src="https://img.example.com/cover2.jpg" /></div>
                  <div class="info">
                    <h4><a href="https://www.nianyin.com/kongbulingyi/2000.html">盗墓笔记</a></h4>
                    <p>作者：南派三叔</p>
                    <p>播音:周建龙</p>
                    <p>状态：连载中</p>
                    <p>类别：悬疑</p>
                  </div>
                </li>
                <li>
                  <div class="img"><img src="//img.example.com/no-title.jpg" /></div>
                  <div class="info">
                    <h4><a href="/wuxiaxuanhuan/9999.html">   </a></h4>
                    <p>作者：无名</p>
                  </div>
                </li>
              </ul>
            </div>
            </body></html>
        """.trimIndent()
        val books = source.parseBooks(Jsoup.parse(desktopHtml), page, withStatus = true)
        assertEquals(2, books.size)

        val first = books[0]
        assertEquals("nianyin:https://www.nianyin.com/wuxiaxuanhuan/1770.html", first.id)
        assertEquals("nianyin", first.sourceId)
        assertEquals("https://www.nianyin.com/wuxiaxuanhuan/1770.html", first.rawId)
        assertEquals("斗破苍穹", first.title)
        assertEquals("天蚕土豆", first.author)
        assertEquals("https://img.example.com/cover1.jpg", first.coverUrl)
        assertEquals("播音：玄音 · 已完成", first.description)
        assertEquals("https://www.nianyin.com/wuxiaxuanhuan/1770.html", first.sourceUrl)
        assertEquals("", first.category)
        assertEquals("玄音", first.extra["artist"])
        assertEquals("2024-01-02 10:00", first.extra["updatedAt"])

        val second = books[1]
        assertEquals("盗墓笔记", second.title)
        assertEquals("南派三叔", second.author)
        assertEquals("https://img.example.com/cover2.jpg", second.coverUrl)
        assertEquals("播音：周建龙 · 连载中", second.description)
        assertEquals("悬疑", second.category)
        assertEquals("https://www.nianyin.com/kongbulingyi/2000.html", second.sourceUrl)
        assertEquals("周建龙", second.extra["artist"])
        assertEquals("", second.extra["updatedAt"])

        // 搜索页 withStatus=false：状态不写进简介
        val searchBooks = source.parseBooks(Jsoup.parse(desktopHtml), page, withStatus = false)
        assertEquals("播音：玄音", searchBooks[0].description)
        assertEquals("播音：周建龙", searchBooks[1].description)
        assertEquals("玄音", searchBooks[0].extra["artist"])

        // 手机版模板：.clist > a > dl
        val mobileHtml = """
            <html><body>
            <div class="clist">
              <a href="/dushiyanqing/3000.html">
                <dl>
                  <dt><img src="//img.example.com/m1.jpg"></dt>
                  <dd>
                    <h3>何以笙箫默</h3>
                    <p>作者：顾漫</p>
                    <p>播音：雅音</p>
                    <p>状态：已完成</p>
                    <p>类别：言情</p>
                  </dd>
                </dl>
              </a>
              <a href="/dushiyanqing/3001.html">
                <dl>
                  <dt><img src="//img.example.com/m2.jpg"></dt>
                  <dd>
                    <h2>微微一笑很倾城</h2>
                    <p>作者：顾漫</p>
                    <p>播音：雅音</p>
                  </dd>
                </dl>
              </a>
              <a href="/dushiyanqing/3002.html">
                <dl><dt></dt><dd><p>作者：缺标题</p></dd></dl>
              </a>
            </div>
            </body></html>
        """.trimIndent()
        val mobilePage = "https://www.ting15.com/dushiyanqing/"
        val youTing = YouTingSource(client)
        val mobile = youTing.parseBooks(Jsoup.parse(mobileHtml), mobilePage, withStatus = true)
        assertEquals(2, mobile.size)
        assertEquals("youting:https://www.ting15.com/dushiyanqing/3000.html", mobile[0].id)
        assertEquals("何以笙箫默", mobile[0].title)
        assertEquals("https://www.ting15.com/dushiyanqing/3000.html", mobile[0].rawId)
        assertEquals("https://img.example.com/m1.jpg", mobile[0].coverUrl)
        assertEquals("播音：雅音 · 已完成", mobile[0].description)
        assertEquals("言情", mobile[0].category)
        assertEquals("顾漫", mobile[0].author)
        assertEquals("雅音", mobile[0].extra["artist"])
        assertEquals("微微一笑很倾城", mobile[1].title)
        assertEquals("播音：雅音", mobile[1].description)
        assertEquals("", mobile[1].category)

        // 两种模板都没有 → 明确报错并带上名称与页码
        val broken = Jsoup.parse("<html><body><div class=\"other\">x</div></body></html>")
        val error = assertThrows(Exception::class.java) { source.parseBooks(broken, page, withStatus = true) }
        assertEquals("念音网 的页面结构变化，找不到书籍列表：$page", error.message)
        val mobileError = assertThrows(Exception::class.java) {
            youTing.parseBooks(Jsoup.parse("<html><body></body></html>"), mobilePage, withStatus = false)
        }
        assertEquals("有听网 的页面结构变化，找不到书籍列表：$mobilePage", mobileError.message)
    }

    @Test
    fun cmsBookDetailParsing() {
        val source = NianYinSource(client)
        val pageUrl = "https://www.nianyin.com/wuxiaxuanhuan/1770.html"
        val detailHtml = """
            <html><body>
            <div class="bookinfo">
              <div class="book">
                <div class="bimg"><img src="//img.example.com/detail.jpg"></div>
              </div>
            </div>
            <h1>斗破苍穹有声小说</h1>
            <div class="intro"><p> 这里是简介。 </p></div>
            <div class="plist">
              <ul>
                <li><a href="/wuxiaxuanhuan/1770/0-1.html"> 第1集 </a></li>
                <li><a href="0-2.html">第2集</a></li>
                <li><a href="/wuxiaxuanhuan/1770/0-3.html">   </a></li>
              </ul>
            </div>
            </body></html>
        """.trimIndent()
        val original = Book.create(
            sourceId = "nianyin",
            rawId = pageUrl,
            title = "斗破苍穹",
            author = "天蚕土豆",
            coverUrl = "https://img.example.com/old.jpg",
            description = "旧简介",
            sourceUrl = pageUrl,
            category = "武侠玄幻",
        )
        val updated = source.applyDetail(original, Jsoup.parse(detailHtml), pageUrl)
        assertEquals("斗破苍穹", updated.title)
        assertEquals("这里是简介。", updated.description)
        assertEquals("https://img.example.com/detail.jpg", updated.coverUrl)
        assertEquals(2, updated.chapters.size)
        assertEquals("https://www.nianyin.com/wuxiaxuanhuan/1770/0-1.html", updated.chapters[0].id)
        assertEquals("第1集", updated.chapters[0].title)
        assertEquals("https://www.nianyin.com/wuxiaxuanhuan/1770/0-1.html", updated.chapters[0].url)
        // 相对地址相对书籍页所在目录解析
        assertEquals("https://www.nianyin.com/wuxiaxuanhuan/0-2.html", updated.chapters[1].url)
        assertEquals(updated.chapters[1].url, updated.chapters[1].id)
        assertEquals("第2集", updated.chapters[1].title)
        // 不相关的字段保持原样
        assertEquals(original.id, updated.id)
        assertEquals("天蚕土豆", updated.author)
        assertEquals("武侠玄幻", updated.category)

        // 简介 / 封面 / 标题缺失时保留原值，只有章节是必须的
        val sparse = source.applyDetail(
            original,
            Jsoup.parse("<html><body><h1>斗破苍穹</h1><div class=\"plist\"><ul><li><a href=\"/a/1.html\">第1集</a></li></ul></div></body></html>"),
            pageUrl,
        )
        assertEquals("斗破苍穹", sparse.title)
        assertEquals("旧简介", sparse.description)
        assertEquals("https://img.example.com/old.jpg", sparse.coverUrl)
        assertEquals(1, sparse.chapters.size)
        assertEquals("https://www.nianyin.com/a/1.html", sparse.chapters[0].url)

        // 没有章节列表 → 报错
        val noChapters = assertThrows(Exception::class.java) {
            source.applyDetail(original, Jsoup.parse("<html><body><h1>斗破苍穹</h1></body></html>"), pageUrl)
        }
        assertEquals("念音网 的书籍页结构变化，找不到章节列表", noChapters.message)
        // 章节链接都存在但标题全空 → 等同于没有章节
        val emptyTitles = assertThrows(Exception::class.java) {
            source.applyDetail(
                original,
                Jsoup.parse("<div class=\"plist\"><ul><li><a href=\"/a/1.html\"> </a></li></ul></div>"),
                pageUrl,
            )
        }
        assertEquals("念音网 的书籍页结构变化，找不到章节列表", emptyTitles.message)
    }

    @Test
    fun cmsUrlsFieldsAndEncoding() {
        val source = NianYinSource(client)

        // 搜索地址固定格式；空格走 %20，中文走 UTF-8 百分号编码
        assertEquals(
            "https://www.nianyin.com/?s=ting-search-wd-%E6%96%97%E7%A0%B4%20%E8%8B%8D%E7%A9%B9-p-1.html",
            source.searchUri("斗破 苍穹", 1),
        )
        assertEquals(
            "https://www.nianyin.com/?s=ting-search-wd-abc-p-3.html",
            source.searchUri("abc", 3),
        )
        // page < 1 归一成 1
        assertEquals(source.searchUri("abc", 1), source.searchUri("abc", 0))
        assertEquals(source.searchUri("abc", 1), source.searchUri("abc", -5))

        // Dart Uri.encodeComponent：只有 RFC 3986 unreserved 保留
        assertEquals("a%20b%2Fc%3Fd%3De%26f%2Bg", CmsAudioSource.encodeComponent("a b/c?d=e&f+g"))
        assertEquals("a-b_c.d!e~f*g'h(i)", CmsAudioSource.encodeComponent("a-b_c.d!e~f*g'h(i)"))
        assertEquals("%E5%BF%B5%E9%9F%B3", CmsAudioSource.encodeComponent("念音"))

        // 分类地址：第一页是目录本身，后面是 indexN.html
        assertEquals("https://www.nianyin.com/wuxiaxuanhuan/", source.categoryUri("wuxiaxuanhuan/", 1))
        assertEquals("https://www.nianyin.com/wuxiaxuanhuan/", source.categoryUri("wuxiaxuanhuan/", 0))
        assertEquals("https://www.nianyin.com/wuxiaxuanhuan/index2.html", source.categoryUri("wuxiaxuanhuan/", 2))
        assertEquals("https://www.nianyin.com/yinyue/index3.html", source.categoryUri("yinyue/", 3))

        // 相对地址解析（含协议相对、上跳、空格/中文百分号编码）
        assertEquals(
            "https://www.nianyin.com/wuxiaxuanhuan/1770.html",
            CmsAudioSource.resolveUrl("https://www.nianyin.com/wuxiaxuanhuan/", "/wuxiaxuanhuan/1770.html"),
        )
        assertEquals(
            "https://img.example.com/x.jpg",
            CmsAudioSource.resolveUrl("https://www.nianyin.com/wuxiaxuanhuan/", "//img.example.com/x.jpg"),
        )
        assertEquals(
            "https://www.nianyin.com/a/1.html",
            CmsAudioSource.resolveUrl("https://www.nianyin.com/wuxiaxuanhuan/index2.html", "../a/1.html"),
        )
        assertEquals(
            "https://www.nianyin.com/a%20b/1.html",
            CmsAudioSource.resolveUrl("https://www.nianyin.com/", "/a b/1.html"),
        )
        assertEquals(
            "https://www.nianyin.com/%E6%AD%A6%E4%BE%A0%E7%8E%84%E5%B9%BB/1.html",
            CmsAudioSource.resolveUrl("https://www.nianyin.com/", "/武侠玄幻/1.html"),
        )
        assertEquals("", CmsAudioSource.resolveUrl("https://www.nianyin.com/", "   "))

        // 音频直链改写：代理地址改成静态域名，其余不动
        assertEquals(
            "https://oss-links.guoguo.org.cn/uploads/12345.mp3",
            CmsAudioSource.directAudioUrl("http://cloud.guoguo.org.cn/nyts.php?uid=12345.mp3"),
        )
        assertEquals(
            "https://oss-links.guoguo.org.cn/uploads/abc.mp3",
            CmsAudioSource.directAudioUrl("https://cloud.guoguo.org.cn/nyts.php?uid=abc.mp3"),
        )
        assertEquals(
            "https://cdn.example.com/other.mp3",
            CmsAudioSource.directAudioUrl("https://cdn.example.com/other.mp3"),
        )

        // 播放页路径 → (书号, 集号)
        assertEquals("1770" to "1", CmsAudioSource.parsePlayPath("/wuxiaxuanhuan/1770/0-1.html"))
        assertEquals("1770" to "12", CmsAudioSource.parsePlayPath("/武侠玄幻/1770/0-12.html"))
        assertEquals("3000" to "9", CmsAudioSource.parsePlayPath("/dushiyanqing/3000/3-9.html"))
        assertNull(CmsAudioSource.parsePlayPath("/wuxiaxuanhuan/1770.html"))
        assertNull(CmsAudioSource.parsePlayPath("/wuxiaxuanhuan/1770/0-1.htm"))
        assertNull(CmsAudioSource.parsePlayPath(""))
    }

    @Test
    fun cmsFieldsAndLabelParsing() {
        val doc = Jsoup.parse(
            """
            <div class="item">
              <div class="info">
                <p>作者：天蚕土豆</p>
                <p>播音:玄音</p>
                <p> 状态 ： 已完结 </p>
                <p>无冒号</p>
                <p>：空键</p>
                <p>   </p>
                <span>类别：悬疑</span>
                <p>时间： 2024-01-02 </p>
              </div>
            </div>
            """.trimIndent(),
        )
        val fields = CmsAudioSource.fieldsOf(doc.selectFirst(".item")!!)
        assertEquals(
            mapOf(
                "作者" to "天蚕土豆",
                "播音" to "玄音",
                "状态" to "已完结",
                "时间" to "2024-01-02",
            ),
            fields,
        )
        assertEquals("天蚕土豆", CmsAudioSource.stripLabel("作者：天蚕土豆"))
        assertEquals("天蚕", CmsAudioSource.stripLabel("作者: 天蚕"))
        assertEquals("无标签", CmsAudioSource.stripLabel(" 无标签 "))
        // 全角冒号优先于半角（与 Dart indexOf 顺序一致）
        assertEquals("b:c", CmsAudioSource.stripLabel("a：b:c"))

        // bookFrom 对空链接 / 空标题返回 null
        assertNull(sourceBookFrom("", "书名"))
        assertNull(sourceBookFrom("/a/1.html", ""))
        assertNotNull(sourceBookFrom("/a/1.html", "书名"))
    }

    private fun sourceBookFrom(href: String, title: String): Book? =
        NianYinSource(client).bookFrom(
            href = href,
            title = title,
            fields = mapOf("作者" to "作者甲", "播音" to "播音乙", "状态" to "已完成", "时间" to "2024-01-02", "类别" to "悬疑"),
            cover = "//img.example.com/c.jpg",
            page = "https://www.nianyin.com/wuxiaxuanhuan/",
            withStatus = true,
        )

    @Test
    fun cmsPlayApiResponseParsing() {
        val source = NianYinSource(client)
        val site = "https://www.nianyin.com/"

        // 正常：ourl 优先；音频带本站 Referer
        val ok = JSONObject(
            """{"status":1,"ourl":"http://audio.example.com/a.mp3","url":"http://audio.example.com/b.mp3"}""",
        )
        val playable = CmsAudioSource.audioPlayable(ok, "念音网", site)
        assertEquals("http://audio.example.com/a.mp3", playable.url)
        assertEquals(PlayableKind.audio, playable.kind)
        assertFalse(playable.live)
        assertEquals("https://www.nianyin.com/", playable.headers["Referer"])
        assertEquals(1, playable.headers.size)
        assertNull(playable.mimeType)

        // 代理地址被改写成静态直链
        val proxied = CmsAudioSource.audioPlayable(
            JSONObject("""{"status":1,"ourl":"http://cloud.guoguo.org.cn/nyts.php?uid=777/a.mp3"}"""),
            "念音网",
            site,
        )
        assertEquals("https://oss-links.guoguo.org.cn/uploads/777/a.mp3", proxied.url)

        // ourl 缺失/非 http 时退回 url
        assertEquals(
            "http://cdn.example.com/x.m4a",
            CmsAudioSource.audioPlayable(
                JSONObject("""{"status":1,"ourl":"","url":"http://cdn.example.com/x.m4a"}"""),
                "念音网",
                site,
            ).url,
        )
        assertEquals(
            "http://cdn.example.com/y.m4a",
            CmsAudioSource.audioPlayable(
                JSONObject("""{"status":1,"ourl":"not-a-url","url":" http://cdn.example.com/y.m4a "}"""),
                "念音网",
                site,
            ).url,
        )

        // 地址为空：status == -1 是已下架，其他是「可能需要会员」
        assertEquals(
            "念音网 上这一集已经不存在或已下架",
            assertThrows(Exception::class.java) {
                CmsAudioSource.audioPlayable(JSONObject("""{"status":-1,"ourl":"","url":""}"""), "念音网", site)
            }.message,
        )
        assertEquals(
            "念音网 上这一集已经不存在或已下架",
            assertThrows(Exception::class.java) {
                CmsAudioSource.audioPlayable(JSONObject("""{"status":"-1"}"""), "念音网", site)
            }.message,
        )
        assertEquals(
            "念音网 没有给出这一集的音频地址，可能需要会员",
            assertThrows(Exception::class.java) {
                CmsAudioSource.audioPlayable(JSONObject("""{"status":1,"ourl":"","url":""}"""), "念音网", site)
            }.message,
        )
        assertEquals(
            "念音网 没有给出这一集的音频地址，可能需要会员",
            assertThrows(Exception::class.java) {
                CmsAudioSource.audioPlayable(JSONObject("{}"), "念音网", site)
            }.message,
        )
        // url 存在但不是 http 开头也算没有地址
        assertEquals(
            "念音网 没有给出这一集的音频地址，可能需要会员",
            assertThrows(Exception::class.java) {
                CmsAudioSource.audioPlayable(JSONObject("""{"status":1,"url":"ftp://audio.example.com/a.mp3"}"""), "念音网", site)
            }.message,
        )

        // resolve 得到的响应正文再解析（非 JSON → 统一文案）
        assertEquals(
            "http://audio.example.com/a.mp3",
            source.audioFromResponse("""{"status":1,"url":"http://audio.example.com/a.mp3"}""").url,
        )
        assertEquals(
            "念音网 的播放接口返回了无法识别的数据",
            assertThrows(Exception::class.java) { source.audioFromResponse("<html>403</html>") }.message,
        )
        assertEquals(
            "有听网 的播放接口返回了无法识别的数据",
            assertThrows(Exception::class.java) { YouTingSource(client).audioFromResponse("") }.message,
        )
    }
}
