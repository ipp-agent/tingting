package com.tinghu.tingshu.sources.dynamic

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.PlayableKind
import kotlinx.coroutines.test.runTest
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 动态规则书源的单测：不依赖 Android API / 真实网络，HTTP 由 [FakeFetcher] 提供。
 * 用例按 Dart 原版 `test/dynamic_source_test.dart` 的 fixture 与语义构造。
 */
class DynamicRulesTest {

    // ---------------------------------------------------------------- fixtures

    private class FakeFetcher(private val routes: Map<String, String>) : DynamicFetcher {
        val requests = ArrayList<Pair<String, Map<String, String>>>()

        override suspend fun getText(url: String, headers: Map<String, String>): String {
            requests.add(url to headers)
            return routes[url] ?: throw AssertionError("unexpected request: $url")
        }
    }

    /** 与 Dart 测试里的 demo_api 规则一致（纯 JSON 接口）。 */
    private fun demoRuleJson(): JSONObject = JSONObject()
        .put("id", "demo_api")
        .put("name", "示例 API")
        .put("home", "https://example.com")
        .put("headers", JSONObject().put("X-Test", "1"))
        .put("categories", JSONObject().put("新闻", "/api/list?cat=news"))
        .put(
            "search", JSONObject()
                .put("url", "/api/search?name={keyword}")
                .put("items", "\$.data[*]")
                .put("id", "\$.id")
                .put("title", "\$.name")
                .put("cover", "\$.cover")
                .put("author", "\$.author")
                .put("description", "\$.tags")
        )
        .put(
            "catalog", JSONObject()
                .put("url", "/api/list?cat={category}")
                .put("items", "\$.data[*]")
                .put("id", "\$.id")
                .put("title", "\$.name")
        )
        .put(
            "detail", JSONObject()
                .put("url", "/api/item/{id}")
                .put("title", "\$[0].name")
                .put("cover", "\$[0].cover")
                .put("description", "\$[0].tags")
                .put("chapters", "\$[0]")
                .put("chapterId", "\$.id")
                .put("chapterTitle", "\$.name")
        )
        .put("play", JSONObject().put("audio", "\$.stream"))

    /** HTML 页面 + 正则取值的规则（覆盖 catalog / detail / play 的 regex 分支）。 */
    private fun htmlRuleJson(): JSONObject = JSONObject()
        .put("id", "html_demo")
        .put("name", "HTML 正则示例")
        .put("home", "https://books.example.com")
        .put("categories", JSONObject().put("玄幻", "/list/1"))
        .put(
            "catalog", JSONObject()
                .put("url", "/list/{category}")
                .put("items", "regex:(<li class=\"item\"[\\s\\S]*?</li>)")
                .put("id", "regex:data-id=\"([^\"]+)\"")
                .put("title", "regex:class=\"name\">([^<]+)<")
                .put("author", "regex:class=\"author\">([^<]+)<")
                .put("cover", "regex:src=\"([^\"]+)\"")
        )
        .put(
            "detail", JSONObject()
                .put("url", "/book/{id}")
                .put("title", "regex:<h1>([^<]+)</h1>")
                .put("chapters", "regex:(<li class=\"chapter\"[\\s\\S]*?</li>)")
                .put("chapterId", "regex:data-cid=\"([^\"]+)\"")
                .put("chapterTitle", "regex:class=\"ctitle\"[^>]*>([^<]+)<")
                .put("chapterUrl", "regex:href=\"([^\"]+)\"")
        )
        .put("play", JSONObject().put("audio", "regex:audioUrl = \"([^\"]+)\""))

    private fun validRule(): SourceRule = SourceRule(
        id = "ok_source",
        name = "名称",
        home = "https://example.com",
        search = ListRule(url = "/s?q={keyword}", items = "\$.data[*]"),
        play = PlayRule(audio = "{chapterUrl}"),
    )

    // ------------------------------------------------------ 内置预设与注册

    @Test
    fun builtinPresetsAllParseValidateAndAreUnique() {
        assertEquals("内置预设数量应与 presets/ 目录一致", 3, BUILTIN_PRESETS.size)

        val rules = BUILTIN_PRESETS.mapIndexed { index, text ->
            val parsed = SourceRule.tryParse(text)
                ?: throw AssertionError("builtin preset #$index should parse")
            assertNull("preset ${parsed.id} invalid: ${parsed.validate()}", parsed.validate())
            assertTrue("id must not be blank", parsed.id.isNotBlank())
            assertTrue("name must not be blank", parsed.name.isNotBlank())
            assertTrue("id must match [A-Za-z0-9_]+", Regex("[A-Za-z0-9_]+").matches(parsed.id))
            assertTrue("home must be http(s)", parsed.home.startsWith("http"))
            assertTrue("group must not be blank", parsed.group.isNotBlank())
            parsed
        }

        assertEquals(rules.size, rules.map { it.id }.toSet().size)
        assertEquals(listOf("radio_browser", "internet_archive", "librivox"), rules.map { it.id })
        assertEquals(
            listOf("presets/radio-browser.json", "presets/internet-archive.json", "presets/librivox.json"),
            BUILTIN_PRESET_FILES,
        )
        // 所有内置预设都支持搜索；IA 与 LibriVox 的播放规则直接指向章节地址本身
        //（直链），Radio Browser 的 audio 是 `$.url_resolved` 路径，需单独请求。
        assertEquals(3, rules.count { it.supportsSearch })
        assertEquals(2, rules.count { it.play?.audio == "{chapterUrl}" })
    }

    @Test
    fun builtinPresetsKeepRuleFieldsAndRoundTrip() {
        val rules = builtinRules()
        assertEquals(3, rules.size)

        val radio = rules.first { it.id == "radio_browser" }
        assertEquals("Radio Browser 网络电台", radio.name)
        assertEquals("预设 · 电台", radio.group)
        assertEquals("https://de1.api.radio-browser.info", radio.home)
        assertEquals(listOf("全部", "新闻", "音乐"), radio.categories.keys.toList())
        // 预设里只有 categories 地址、没有配置 catalog 规则，按 Dart 语义 supportsCatalog 为 false。
        assertFalse("radio_browser 预设没有 catalog 规则", radio.supportsCatalog)
        assertEquals("\$", radio.search!!.items)
        assertEquals("\$.stationuuid", radio.search!!.id)
        assertEquals("\$[0]", radio.detail!!.chapters)
        assertEquals("\$.url_resolved", radio.play!!.audio)

        val ia = rules.first { it.id == "internet_archive" }
        assertEquals("https://archive.org", ia.home)
        assertEquals(listOf("有声书", "老电台", "历史录音"), ia.categories.keys.toList())
        assertEquals("\$.response.docs", ia.search!!.items)
        assertEquals("\$.files[*]", ia.detail!!.chapters)
        assertEquals("\$.format", ia.detail!!.wherePath)
        assertEquals("MP3", ia.detail!!.whereContains)
        assertEquals("https://archive.org/download/{id}/", ia.detail!!.chapterUrlPrefix)
        assertEquals("\\.mp3$", ia.detail!!.chapterTitleStrip)
        assertEquals("{chapterUrl}", ia.play!!.audio)

        val librivox = rules.first { it.id == "librivox" }
        assertEquals("https://librivox.org", librivox.home)
        assertFalse("librivox 没有分类列表", librivox.supportsCatalog)
        assertEquals(emptyMap<String, String>(), librivox.categories)
        assertEquals("\$.books[*]", librivox.search!!.items)
        assertEquals("\$.books[0].sections[*]", librivox.detail!!.chapters)

        // 导出再读入不应丢字段（Dart 版 toJson 遗漏的 where / chapterUrlPrefix /
        // chapterTitleStrip 在 Kotlin 版已补上）。
        for (rule in rules) {
            assertEquals(rule, parseRule(rule.toJson()))
            assertEquals(rule, SourceRule.tryParse(rule.encode()))
        }
        val exported = ia.toJson().getJSONObject("detail")
        assertEquals("\$.format", exported.getJSONObject("where").getString("path"))
        assertEquals("MP3", exported.getJSONObject("where").getString("contains"))
        assertEquals("https://archive.org/download/{id}/", exported.getString("chapterUrlPrefix"))
        assertEquals("\\.mp3$", exported.getString("chapterTitleStrip"))
    }

    @Test
    fun builtinDynamicSourcesUseBuiltinPrefixAndSkipBadPresets() {
        val sources = builtinDynamicSources()
        assertEquals(3, sources.size)
        assertEquals(
            listOf("builtin_radio_browser", "builtin_internet_archive", "builtin_librivox"),
            sources.map { it.id },
        )
        assertEquals(sources.size, sources.map { it.id }.toSet().size)
        for (source in sources) {
            assertTrue(source is DynamicSource)
            assertTrue(source.name.isNotBlank())
            assertTrue(source.group.isNotBlank())
            assertFalse(source.supportsImport)
            assertTrue(source.supportsSearch)
        }
        val ia = sources.first { it.id == "builtin_internet_archive" }
        assertEquals("预设 · 公版有声书", ia.group)
        assertEquals(listOf("有声书", "老电台", "历史录音"), ia.categories)
        assertFalse("internet_archive 预设没有 catalog 规则", ia.supportsCatalog)

        // 坏 JSON、顶层不是对象、以及能解析但校验不过的规则都要被跳过，其余照常返回。
        val brokenJson = "{\"id\": \"broken\", "
        val notAnObject = "[{\"id\": \"array\"}]"
        val invalidRule = "{\"id\": \"bad-id\", \"name\": \"坏规则\", \"home\": \"https://x.example\", " +
            "\"search\": {\"url\": \"/s\", \"items\": \"\$.data[*]\"}, \"play\": {\"audio\": \"\$..\"}}"
        val badPresets = listOf(brokenJson, notAnObject, invalidRule)
        assertEquals(3, builtinRules(BUILTIN_PRESETS + badPresets).size)

        val mixed = builtinDynamicSources(listOf(brokenJson) + BUILTIN_PRESETS + badPresets)
        assertEquals(3, mixed.size)
        assertEquals(sources.map { it.id }, mixed.map { it.id })
        assertEquals(emptyList<ContentSource>(), builtinDynamicSources(listOf(brokenJson, invalidRule)))
        // 全是坏预设时也不能抛异常
        assertEquals(0, builtinRules(listOf(notAnObject, invalidRule)).size)
    }

    // ------------------------------------------------------------- 规则校验

    @Test
    fun validateReportsDartMessages() {
        val base = validRule()
        assertNull(base.validate())

        assertEquals("缺少 id", base.copy(id = "").validate())
        assertEquals("id 只能包含字母、数字和下划线", base.copy(id = "bad-id").validate())
        assertEquals("id 只能包含字母、数字和下划线", base.copy(id = "中文").validate())
        assertEquals("缺少 name", base.copy(name = "").validate())
        assertEquals("home 必须是 http(s) 地址", base.copy(home = "").validate())
        assertEquals("home 必须是 http(s) 地址", base.copy(home = "ftp://example.com").validate())

        val neither = base.copy(search = null)
        assertEquals("至少要配置 search 或 catalog（catalog 需要 categories）", neither.validate())
        // 只有 categories 没有 catalog 也不行
        assertEquals(
            "至少要配置 search 或 catalog（catalog 需要 categories）",
            neither.copy(categories = mapOf("新闻" to "/list")).validate(),
        )
        // 只有 catalog 没有 categories 也不行
        assertEquals(
            "至少要配置 search 或 catalog（catalog 需要 categories）",
            neither.copy(catalog = ListRule(url = "/list/1", items = "\$.data[*]")).validate(),
        )

        assertEquals(
            "search.items 不能为空",
            base.copy(search = ListRule(url = "/s?q={keyword}", items = "")).validate(),
        )
        val catalogOnly = base.copy(
            search = null,
            categories = mapOf("新闻" to "/list?cat=news"),
            catalog = ListRule(url = "{category}", items = ""),
        )
        assertEquals("catalog.items 不能为空", catalogOnly.validate())
        assertNull(catalogOnly.copy(catalog = ListRule(url = "{category}", items = "\$[*]")).validate())
        assertEquals(
            "detail.chapters 不能为空",
            base.copy(detail = DetailRule(url = "/d/{id}", chapters = "")).validate(),
        )
        assertNull(base.copy(detail = DetailRule(url = "/d/{id}", chapters = "\$.chapters[*]")).validate())
        assertEquals("play.audio 不能为空", base.copy(play = null).validate())
        assertEquals("play.audio 不能为空", base.copy(play = PlayRule(audio = "")).validate())
    }

    @Test
    fun parseRuleFailuresAndNonObjectRootsReturnNull() {
        assertNull(SourceRule.tryParse(""))
        assertNull(SourceRule.tryParse("not json"))
        assertNull(SourceRule.tryParse("[1, 2, 3]"))
        assertNull(SourceRule.tryParse("\"text\""))
        assertNull(SourceRule.tryParse("{\"id\":\"x\"} trailing"))
        assertNull(SourceRule.tryParse("{\"id\": \"x\", "))
        assertNull(SourceRule.tryParse("null"))
        assertNull(parseRule("{oops"))

        // 解析成功但没校验：字段取默认值/空串，交由 validate() 报错。
        val empty = parseRule(JSONObject())
        assertEquals("", empty.id)
        assertEquals("自定义", empty.group)
        assertNull(empty.search)
        assertNull(empty.catalog)
        assertNull(empty.detail)
        assertNull(empty.play)
        assertEquals("缺少 id", empty.validate())
        assertFalse(empty.supportsSearch)
        assertFalse(empty.supportsCatalog)
    }

    // ------------------------------------------------------------ RuleEngine

    @Test
    fun fillAndEncodeQueryComponent() {
        val vars = mapOf(
            "keyword" to "a+b",
            "keyword|raw" to "a b",
            "page" to "2",
        )
        assertEquals(
            "https://x.example/s?q=a+b&raw=a b&p=2&keep={unknown}",
            RuleEngine.fill("https://x.example/s?q={keyword}&raw={keywordRaw}&p={page}&keep={unknown}", vars),
        )
        // 没有对应变量时保留占位符（方便发现规则写错）
        assertEquals("/search?q={keyword}", RuleEngine.fill("/search?q={keyword}", emptyMap()))
        assertEquals("no placeholders", RuleEngine.fill("no placeholders", vars))
        // 只有以 Raw 结尾的 key 才走 |raw 变量（对应 Dart 的 keywordRaw / keyword|raw）
        assertEquals("{keywordRaw}", RuleEngine.fill("{keywordRaw}", mapOf("keyword" to "ignored")))
        assertEquals("a b", RuleEngine.fill("{keywordRaw}", mapOf("keyword|raw" to "a b")))
        assertEquals("a+b", RuleEngine.fill("{keyword}", mapOf("keyword" to "a+b", "keyword|raw" to "a b")))

        assertEquals("", RuleEngine.encodeQueryComponent(""))
        assertEquals("a+b", RuleEngine.encodeQueryComponent("a b"))
        assertEquals("a%2Bb", RuleEngine.encodeQueryComponent("a+b"))
        assertEquals("%E6%90%9C%E7%B4%A2%E5%8F%B0", RuleEngine.encodeQueryComponent("搜索台"))
        // Dart `Uri.encodeQueryComponent` 只保留 RFC 3986 unreserved：A-Za-z0-9-._~
        assertEquals("aZ09-_.%21~%2A%27%28%29", RuleEngine.encodeQueryComponent("aZ09-_.!~*'()"))
        assertEquals("%26%3D%25%2F%3F%23", RuleEngine.encodeQueryComponent("&=%/?#"))
        // Dart Uri.encodeQueryComponent 的十六进制为大写
        assertEquals("%E4%B8%AD", RuleEngine.encodeQueryComponent("中"))
    }

    @Test
    fun jsonPathSemantics() {
        val root = RuleEngine.parseJson(
            "{\"data\": {\"list\": [{\"title\": \"A\", \"n\": 1}, {\"title\": \"B\", \"n\": 2}, {\"x\": \"C\"}], " +
                "\"obj\": {\"k\": {\"v\": [10, 20]}, \"empty\": []}, \"name\": \"根\"}}"
        )

        assertEquals(listOf("A", "B"), RuleEngine.path(root, "\$.data.list[*].title"))
        assertEquals("B", RuleEngine.path(root, "\$.data.list[1].title"))
        assertNull(RuleEngine.path(root, "\$.data.list[5].title"))
        assertNull(RuleEngine.path(root, "\$.data.list[5]"))
        assertEquals(10L, RuleEngine.path(root, "\$.data.obj.k.v[0]"))
        assertEquals(listOf(10L, 20L), RuleEngine.path(root, "\$.data.obj.k.v[*]"))
        assertEquals("根", RuleEngine.path(root, "\$.data.name"))
        assertTrue(RuleEngine.path(root, "\$") === root)
        // 列表模式下缺失字段被过滤掉，剩下的仍保持为列表
        assertEquals(listOf("A", "B"), RuleEngine.path(root, "\$.data.list[*].title"))
        assertEquals(emptyList<Any?>(), RuleEngine.path(root, "\$.data.obj.empty[*]"))
        // 不以 $ 开头、路径不存在、下标越界都返回 null
        assertNull(RuleEngine.path(root, "data.list"))
        assertNull(RuleEngine.path(root, ""))
        assertNull(RuleEngine.path(root, "\$.data.missing"))
        assertNull(RuleEngine.path(root, "\$.data.missing.deeper"))
        assertNull(RuleEngine.path(root, "\$.data.list[1].title.nope"))
        // 标量上继续取字段得到 null
        assertNull(RuleEngine.path(root, "\$.data.name.deeper"))
        // 非 JSON 根只能是普通值
        assertNull(RuleEngine.path("plain text", "\$.data"))
        assertNull(RuleEngine.path(null, "\$"))

        // 也接受 org.json 对象
        val obj = JSONObject("{\"a\": {\"b\": [\"x\", \"y\"]}}")
        assertEquals("x", RuleEngine.path(obj, "\$.a.b[0]"))
        assertEquals(listOf("x", "y"), RuleEngine.path(obj, "\$.a.b[*]"))
    }

    @Test
    fun stringifyAndRegex() {
        assertEquals("", RuleEngine.stringify(null))
        assertEquals("", RuleEngine.stringify(JSONObject.NULL))
        assertEquals("abc", RuleEngine.stringify("abc"))
        assertEquals("12", RuleEngine.stringify(12))
        assertEquals("1.5", RuleEngine.stringify(1.5))
        assertEquals("true", RuleEngine.stringify(true))
        assertEquals("[\"标签1\",\"标签2\"]", RuleEngine.stringify(listOf("标签1", "标签2")))
        assertEquals("[1,2]", RuleEngine.stringify(RuleEngine.parseJson("[1, 2]")))
        assertEquals("{\"b\":[true,null],\"a\":1}", RuleEngine.stringify(RuleEngine.parseJson("{\"b\":[true,null],\"a\":1}")))
        assertEquals("{\"a\":\"x\"}", RuleEngine.stringify(JSONObject("{\"a\":\"x\"}")))
        // Dart `stringify` 对 String 原样返回（只有 Map/List 才走 jsonEncode）
        assertEquals("https://x/中文", RuleEngine.stringify("https://x/中文"))
        // 引号、反斜杠、控制字符在容器编码时按 JSON 规则转义；中文与斜杠不转义
        assertEquals("a\"b\\c\nd\te\u0001", RuleEngine.stringify("a\"b\\c\nd\te\u0001"))
        assertEquals(
            "{\"k\":\"a\\\"b\\\\c\\nd\\te\\u0001\"}",
            RuleEngine.stringify(mapOf("k" to "a\"b\\c\nd\te\u0001")),
        )
        assertEquals("{\"u\":\"https://x/中文\"}", RuleEngine.stringify(mapOf("u" to "https://x/中文")))

        // 取第一个匹配；有分组取第 1 组
        assertEquals("/a.mp3", RuleEngine.regex("<audio src=\"/a.mp3\"></audio>", "regex:src=\"([^\"]+)\""))
        assertEquals("42", RuleEngine.regex("id=42 id=43", "regex:id=(\\d+)"))
        assertEquals("123", RuleEngine.regex("ab123cd", "regex:[0-9]+"))
        assertEquals("123", RuleEngine.regex("ab123cd", "[0-9]+"))
        // 多行文本：DOT_MATCHES_ALL 生效，`.` 能跨行
        assertEquals("A\nB", RuleEngine.regex("A\nB", "regex:A.B"))
        assertEquals("A\nB", RuleEngine.regex("A\nB", "regex:(A\\s+B)"))
        // 没有匹配 / 模式为空 / 模式非法 -> null
        assertNull(RuleEngine.regex("abc", "regex:zzz"))
        assertNull(RuleEngine.regex("abc", "regex:"))
        assertNull(RuleEngine.regex("abc", "regex:("))
    }

    @Test
    fun extractRules() {
        val block = mapOf("id" to 7, "name" to " 标题 ", "tags" to listOf("a", "b"), "empty" to "")

        assertEquals(" 标题 ", RuleEngine.extract(block, "\$.name"))
        assertEquals("7", RuleEngine.extract(block, "\$.id"))
        assertEquals("[\"a\",\"b\"]", RuleEngine.extract(block, "\$.tags"))
        assertNull(RuleEngine.extract(block, "\$.missing"))
        assertNull(RuleEngine.extract(block, "\$.name.deeper"))
        // 空规则 / 只含空白 -> null
        assertNull(RuleEngine.extract(block, ""))
        assertNull(RuleEngine.extract(block, "   "))
        // 正则直接作用于 block 的字符串形式（不先做占位符替换）
        assertEquals("12", RuleEngine.extract(mapOf("name" to "第12集"), "regex:第(\\d+)集"))
        assertEquals("b", RuleEngine.extract(block, "regex:b"))
        assertNull(RuleEngine.extract(block, "regex:zzz"))
        // 字面值会做占位符替换；结果为空的字面规则视为取不到
        assertEquals("abc", RuleEngine.extract(block, "{keyword}", mapOf("keyword" to "abc")))
        assertEquals("第3集", RuleEngine.extract(block, "第{page}集", mapOf("page" to "3")))
        assertEquals("literal", RuleEngine.extract(null, "literal"))
        // 未知占位符原样保留，字面规则结果非空 -> 返回原文（Dart 语义）
        assertEquals("{missing}", RuleEngine.extract(block, "{missing}", mapOf("keyword" to "abc")))
        // 正则里的占位符不做替换
        assertNull(RuleEngine.extract(block, "regex:{keyword}", mapOf("keyword" to "x")))
    }

    @Test
    fun itemsFromJsonAndRegex() {
        val json = "{\"data\":[{\"id\":1},{\"id\":2}]}"
        assertEquals(2, RuleEngine.items(json, "\$.data[*]").size)
        assertEquals(2, RuleEngine.items(json, "\$.data").size)
        // 单值会被包装成单元素列表
        assertEquals(listOf(7L), RuleEngine.items("{\"a\":7}", "\$.a"))
        assertEquals(emptyList<Any?>(), RuleEngine.items("{\"a\":7}", "\$.missing"))
        assertEquals(emptyList<Any?>(), RuleEngine.items("{\"a\":7}", "\$.a.b"))
        // 路径缺失 / 不是 JSON / 顶层不是对象或数组
        assertEquals(emptyList<Any?>(), RuleEngine.items("not json", "\$.data[*]"))
        assertEquals(emptyList<Any?>(), RuleEngine.items("", "\$.data[*]"))
        assertEquals(emptyList<Any?>(), RuleEngine.items("[1,2]", "\$.data"))
        assertEquals(emptyList<Any?>(), RuleEngine.items(json, ""))
        assertEquals(emptyList<Any?>(), RuleEngine.items(json, "data"))

        val list = RuleEngine.items(json, "\$.data[*]")
        assertEquals(1L, (list[0] as Map<*, *>)["id"])
        assertEquals(2L, (list[1] as Map<*, *>)["id"])

        val html = "<ul>" +
            "<li class=\"item\" data-id=\"h1\"><a href=\"/book/h1\">书一</a></li>" +
            "<li class=\"item\" data-id=\"h2\"><a href=\"/book/h2\">书二</a></li>" +
            "</ul>"
        val fragments = RuleEngine.items(html, "regex:(<li class=\"item\"[\\s\\S]*?</li>)")
        assertEquals(2, fragments.size)
        assertTrue((fragments[0] as String).contains("data-id=\"h1\""))
        assertTrue((fragments[1] as String).contains("data-id=\"h2\""))
        assertFalse((fragments[0] as String).contains("h2"))
        // 没有分组时取整个匹配
        val ids = RuleEngine.items(html, "regex:data-id=\"([^\"]+)\"")
        assertEquals(listOf("h1", "h2"), ids)
        // 非法正则返回空列表
        assertEquals(emptyList<Any?>(), RuleEngine.items(html, "regex:("))
    }

    @Test
    fun absoluteUrls() {
        assertEquals("", RuleEngine.absolute("https://example.com/a/b", ""))
        assertEquals("", RuleEngine.absolute("https://example.com/a/b", "   "))
        assertEquals("http://other.example/x", RuleEngine.absolute("https://example.com/a/b", "http://other.example/x"))
        assertEquals("https://cdn.example/x.png", RuleEngine.absolute("https://example.com/a/b", "//cdn.example/x.png"))
        assertEquals("https://example.com/media/a.mp3", RuleEngine.absolute("https://example.com/a/b", "/media/a.mp3"))
        assertEquals("https://example.com/a/c.mp3", RuleEngine.absolute("https://example.com/a/b", "c.mp3"))
        assertEquals("https://example.com/api/item/01.mp3", RuleEngine.absolute("https://example.com/api/item/s1", "01.mp3"))
        // 以 / 开头的地址只做 scheme://authority 拼接，不做百分号编码（与 Dart 一致）
        assertEquals("https://example.com/media/a b.mp3", RuleEngine.absolute("https://example.com/a/b", "/media/a b.mp3"))
        assertEquals("http://localhost:8080/z", RuleEngine.absolute("http://localhost:8080/x/y", "/z"))
        // 空白会被 trim
        assertEquals("https://example.com/media/a.mp3", RuleEngine.absolute("https://example.com", " /media/a.mp3 "))
        // home 不是合法 URI：相对地址原样返回
        assertEquals("c.mp3", RuleEngine.absolute("not a uri", "c.mp3"))
        assertEquals("/media/a.mp3", RuleEngine.absolute("", "/media/a.mp3"))

        // 结合 Dart demo fixture：章节地址补全
        assertEquals(
            "https://example.com/download/book1/01.mp3",
            RuleEngine.absolute(
                "https://archive.org",
                "https://example.com/download/book1/" + "01.mp3",
            ),
        )
    }

    // ---------------------------------------------------------- DynamicSource

    @Test
    fun dynamicSourceJsonRuleSearchCatalogDetailResolve() = runTest {
        val rule = parseRule(demoRuleJson())
        assertNull(rule.validate())
        val searchUrl = "https://example.com/api/search?name=%E6%90%9C%E7%B4%A2%E5%8F%B0"
        // catalog 的请求地址取 categories 里登记的值（Dart 语义；catalog.url 不参与请求）
        val catalogUrl = "https://example.com/api/list?cat=news"
        val detailUrl = "https://example.com/api/item/s1"
        val searchBody = """
            {"data": [
              {"id": "s1", "name": "搜索台", "author": "主播", "cover": "/cover/s1.jpg", "tags": "故事"},
              {"id": "s2", "name": " 另一台 ", "author": "", "cover": "https://cdn.example.com/c.png"}
            ]}
        """.trimIndent()
        val catalogBody = """
            {"data": [
              {"id": "c1", "name": "新闻台", "author": "不该出现"}
            ]}
        """.trimIndent()
        val detailBody = """
            [{"id": "s1", "name": "搜索台", "cover": "/cover/s1-big.jpg",
              "tags": ["标签1", "标签2"], "stream": "/media/s1.mp3"}]
        """.trimIndent()
        val fetcher = FakeFetcher(mapOf(searchUrl to searchBody, catalogUrl to catalogBody, detailUrl to detailBody))
        val source = DynamicSource(rule, fetcher = fetcher)

        // ----- 元数据与 id 命名
        assertEquals("custom_demo_api", source.id)
        assertEquals("示例 API", source.name)
        assertEquals("自定义", source.group)
        assertEquals("自定义书源（JSON 规则）", source.description)
        assertEquals(listOf("新闻"), source.categories)
        assertTrue(source.supportsSearch)
        assertTrue(source.supportsCatalog)
        assertFalse(source.supportsImport)

        // ----- search
        val books = source.search("  搜索台  ", 1)
        assertEquals(2, books.size)
        val first = books[0]
        assertEquals("custom_demo_api:s1", first.id)
        assertEquals("custom_demo_api", first.sourceId)
        assertEquals("s1", first.rawId)
        assertEquals("搜索台", first.title)
        assertEquals("主播", first.author)
        assertEquals("https://example.com/cover/s1.jpg", first.coverUrl)
        assertEquals("故事", first.description)
        assertEquals("搜索：搜索台", first.category)
        assertEquals("https://example.com", first.sourceUrl)
        assertTrue(first.chapters.isEmpty())

        val second = books[1]
        assertEquals("custom_demo_api:s2", second.id)
        assertEquals("另一台", second.title)
        assertEquals("", second.author)
        assertEquals("https://cdn.example.com/c.png", second.coverUrl)
        assertEquals("", second.description)

        assertEquals("https://example.com/api/search?name=%E6%90%9C%E7%B4%A2%E5%8F%B0", fetcher.requests[0].first)
        // 默认 UA + 规则自定义头
        assertEquals(AppHttpClient.USER_AGENT, fetcher.requests[0].second["User-Agent"])
        assertEquals("1", fetcher.requests[0].second["X-Test"])

        // 空关键词不发请求
        assertEquals(emptyList<Any>(), source.search("   ", 1))
        assertEquals(1, fetcher.requests.size)

        // ----- catalog：空分类名回退到第一个分类；不存在的分类同样回退
        val catalogBooks = source.catalog("", 1)
        assertEquals(1, catalogBooks.size)
        val news = catalogBooks[0]
        assertEquals("custom_demo_api:c1", news.id)
        assertEquals("c1", news.rawId)
        assertEquals("新闻台", news.title)
        assertEquals("新闻", news.category)
        assertEquals("https://example.com/api/list?cat=news", fetcher.requests[1].first)

        assertEquals(listOf("c1"), source.catalog("不存在", 1).map { it.rawId })
        // page > 1 不发请求
        assertEquals(emptyList<Any>(), source.catalog("新闻", 2))
        assertEquals(3, fetcher.requests.size)

        // ----- detail
        val detailed = source.detail(first)
        assertEquals("搜索台", detailed.title)
        assertEquals("主播", detailed.author)
        assertEquals("https://example.com/cover/s1-big.jpg", detailed.coverUrl)
        // 描述规则落在数组上时转成紧凑 JSON
        assertEquals("[\"标签1\",\"标签2\"]", detailed.description)
        assertEquals(detailUrl, detailed.sourceUrl)
        assertEquals(1, detailed.chapters.size)
        val chapter = detailed.chapters[0]
        assertEquals("s1", chapter.id)
        assertEquals("搜索台", chapter.title)
        assertEquals(detailUrl, chapter.url)
        assertEquals(detailUrl, chapter.extra["playPage"])
        assertEquals(detailUrl, fetcher.requests[3].first)

        // ----- resolve：play.url 为空 -> 请求章节地址；title 路径取第 1 个 stream
        val playable = source.resolve(detailed, chapter)
        assertEquals(PlayableKind.audio, playable.kind)
        assertEquals("https://example.com/media/s1.mp3", playable.url)
        assertEquals("audio/mpeg", playable.mimeType)
        assertFalse(playable.live)
        assertEquals(AppHttpClient.USER_AGENT, playable.headers["User-Agent"])
        assertEquals("1", playable.headers["X-Test"])
        assertEquals(detailUrl, playable.headers["Referer"])
        assertEquals(detailUrl, fetcher.requests[4].first)
        assertEquals(5, fetcher.requests.size)

        // 没有 detail 规则的源：detail 原样返回书
        val noDetail = DynamicSource(rule.copy(detail = null), fetcher = fetcher)
        assertEquals(first, noDetail.detail(first))
        assertEquals(5, fetcher.requests.size)
    }

    @Test
    fun dynamicSourceHtmlRegexRuleCatalogDetailResolve() = runTest {
        val rule = parseRule(htmlRuleJson())
        assertNull(rule.validate())
        // categories 里登记的是 "/list/1"，无占位符，直接拼成绝对地址
        val catalogUrl = "https://books.example.com/list/1"
        val detailUrl = "https://books.example.com/book/h1"
        val playUrl = "https://books.example.com/play/h1/c1"
        val catalogHtml = """
            <ul>
              <li class="item" data-id="h1"><span class="name">天书一</span><span class="author">作者甲</span><img src="/img/h1.jpg"></li>
              <li class="item" data-id="h2"><span class="name">天书二</span><span class="author">作者乙</span><img src="https://cdn.example.com/h2.jpg"></li>
            </ul>
        """.trimIndent()
        val detailHtml = """
            <h1>天书一</h1>
            <ul>
              <li class="chapter" data-cid="c1"><a class="ctitle" href="/play/h1/c1">第一章 初入</a></li>
              <li class="chapter" data-cid="c2"><a class="ctitle" href="https://cdn.example.com/play/h1/c2">第二章 风云</a></li>
            </ul>
        """.trimIndent()
        val playHtml = "<script>var audioUrl = \"https://media.example.com/h1/c1.mp3\";</script>"
        val fetcher = FakeFetcher(mapOf(catalogUrl to catalogHtml, detailUrl to detailHtml, playUrl to playHtml))
        val source = DynamicSource(rule, fetcher = fetcher)

        assertEquals("custom_html_demo", source.id)
        assertTrue(source.supportsCatalog)
        assertEquals(listOf("玄幻"), source.categories)

        // ----- catalog（HTML 正则）
        val books = source.catalog("玄幻", 1)
        assertEquals(2, books.size)
        assertEquals("h1", books[0].rawId)
        assertEquals("天书一", books[0].title)
        assertEquals("作者甲", books[0].author)
        assertEquals("https://books.example.com/img/h1.jpg", books[0].coverUrl)
        assertEquals("玄幻", books[0].category)
        assertEquals("h2", books[1].rawId)
        assertEquals("天书二", books[1].title)
        assertEquals("作者乙", books[1].author)
        assertEquals("https://cdn.example.com/h2.jpg", books[1].coverUrl)
        assertEquals(catalogUrl, fetcher.requests[0].first)

        // ----- detail（HTML 正则）
        val detailed = source.detail(books[0])
        assertEquals("天书一", detailed.title)
        assertEquals("作者甲", detailed.author)
        assertEquals("https://books.example.com/img/h1.jpg", detailed.coverUrl)
        assertEquals(detailUrl, detailed.sourceUrl)
        assertEquals(2, detailed.chapters.size)
        assertEquals("c1", detailed.chapters[0].id)
        assertEquals("第一章 初入", detailed.chapters[0].title)
        assertEquals(playUrl, detailed.chapters[0].url)
        assertEquals("c2", detailed.chapters[1].id)
        assertEquals("第二章 风云", detailed.chapters[1].title)
        assertEquals("https://cdn.example.com/play/h1/c2", detailed.chapters[1].url)
        assertEquals(detailUrl, fetcher.requests[1].first)

        // ----- resolve（HTML 正则）
        val playable = source.resolve(detailed, detailed.chapters[0])
        assertEquals(PlayableKind.audio, playable.kind)
        assertEquals("https://media.example.com/h1/c1.mp3", playable.url)
        assertEquals("audio/mpeg", playable.mimeType)
        assertEquals(playUrl, playable.headers["Referer"])
        assertEquals(AppHttpClient.USER_AGENT, playable.headers["User-Agent"])
        assertEquals(playUrl, fetcher.requests[2].first)
        assertEquals(3, fetcher.requests.size)
    }

    @Test
    fun internetArchivePresetSearchFiltersMp3ChaptersAndStreamsWithoutSecondRequest() = runTest {
        val rule = builtinRules().first { it.id == "internet_archive" }
        // 预设未配置 catalog 规则，只能走 search（Dart `supportsCatalog` 需要 catalog != null）
        assertFalse("internet_archive 预设没有 catalog 规则", rule.supportsCatalog)
        val searchUrl = "https://archive.org/advancedsearch.php?q=%E6%9C%89%E5%A3%B0%E4%B9%A6" +
            "+AND+mediatype%3Aaudio&fl%5B%5D=identifier&fl%5B%5D=title&fl%5B%5D=creator" +
            "&rows=20&output=json"
        val detailUrl = "https://archive.org/metadata/book1"
        val searchBody = """
            {"response": {"docs": [
              {"identifier": "book1", "title": "Book One", "creator": "Author A"},
              {"identifier": "book2", "title": "Book Two"}
            ]}}
        """.trimIndent()
        val detailBody = """
            {"metadata": {"title": "Book One", "creator": "Author A", "description": "好故事"},
             "files": [
               {"name": "__ia_thumb.jpg", "format": "JPEG Thumb", "title": "thumbnail"},
               {"name": "book1_01.mp3", "format": "VBR MP3", "title": "Chapter 1"},
               {"name": "book1_01.ogg", "format": "Ogg Vorbis", "title": "Chapter 1"},
               {"name": "book1_02.mp3", "format": "64Kbps MP3", "title": "Chapter 2"}
             ]}
        """.trimIndent()
        val fetcher = FakeFetcher(mapOf(searchUrl to searchBody, detailUrl to detailBody))
        val source = DynamicSource(rule, idPrefix = "builtin_", fetcher = fetcher)

        assertEquals("builtin_internet_archive", source.id)
        assertFalse(source.supportsCatalog)
        assertTrue(source.supportsSearch)
        assertEquals(listOf("有声书", "老电台", "历史录音"), source.categories)

        // ----- search
        val books = source.search("有声书", 1)
        assertEquals(2, books.size)
        assertEquals("builtin_internet_archive:book1", books[0].id)
        assertEquals("Book One", books[0].title)
        assertEquals("Author A", books[0].author)
        assertEquals("搜索：有声书", books[0].category)
        assertEquals("https://archive.org", books[0].sourceUrl)
        assertEquals("book2", books[1].rawId)
        assertEquals("Book Two", books[1].title)
        assertEquals("", books[1].author)
        assertEquals(searchUrl, fetcher.requests[0].first)

        // ----- detail：where 过滤掉非 MP3，chapterUrlPrefix 补全直链，strip 去掉 .mp3 后缀
        val detailed = source.detail(books[0])
        assertEquals("Book One", detailed.title)
        assertEquals("Author A", detailed.author)
        assertEquals("好故事", detailed.description)
        assertEquals(detailUrl, detailed.sourceUrl)
        assertEquals(2, detailed.chapters.size)

        val first = detailed.chapters[0]
        assertEquals("book1_01.mp3", first.id)
        assertEquals("book1_01", first.title)
        assertEquals("https://archive.org/download/book1/book1_01.mp3", first.url)
        assertEquals(first.url, first.extra["playPage"])

        val second = detailed.chapters[1]
        assertEquals("book1_02.mp3", second.id)
        assertEquals("book1_02", second.title)
        assertEquals("https://archive.org/download/book1/book1_02.mp3", second.url)
        assertEquals(detailUrl, fetcher.requests[1].first)

        // ----- resolve：audio 规则就是 {chapterUrl}，不再请求、直接返回音频直链
        val playable = source.resolve(detailed, first)
        assertEquals(PlayableKind.audio, playable.kind)
        assertEquals("https://archive.org/download/book1/book1_01.mp3", playable.url)
        assertEquals("audio/mpeg", playable.mimeType)
        assertEquals(AppHttpClient.USER_AGENT, playable.headers["User-Agent"])
        assertEquals("只有 search + detail 两次请求", 2, fetcher.requests.size)
    }

    @Test
    fun radioBrowserPresetHandlesRootArrayAndResolvesFromDetailPage() = runTest {
        val rule = builtinRules().first { it.id == "radio_browser" }
        val searchUrl = "https://de1.api.radio-browser.info/json/stations/search?name=%E4%B8%AD%E5%9B%BD%E4%B9%8B%E5%A3%B0&limit=30&hidebroken=true"
        val detailUrl = "https://de1.api.radio-browser.info/json/stations/byuuid/uuid-1"
        val searchBody = """
            [{"stationuuid": "uuid-1", "name": "中国之声", "favicon": "/fav.png",
              "tags": "news,china", "url_resolved": "/stream/1"}]
        """.trimIndent()
        val detailBody = """
            [{"stationuuid": "uuid-1", "name": "中国之声 FM", "favicon": "https://cdn.radio.example/fm.png",
              "tags": "news", "url_resolved": "/stream/live"}]
        """.trimIndent()
        val fetcher = FakeFetcher(mapOf(searchUrl to searchBody, detailUrl to detailBody))
        val source = DynamicSource(rule, idPrefix = "builtin_", fetcher = fetcher)

        assertEquals("builtin_radio_browser", source.id)
        assertEquals(listOf("全部", "新闻", "音乐"), source.categories)
        assertFalse("radio_browser 预设没有 catalog 规则", source.supportsCatalog)

        // ----- search：items 为根数组 "$"
        val books = source.search("中国之声", 1)
        assertEquals(1, books.size)
        val radio = books[0]
        assertEquals("builtin_radio_browser:uuid-1", radio.id)
        assertEquals("uuid-1", radio.rawId)
        assertEquals("中国之声", radio.title)
        assertEquals("", radio.author)
        assertEquals("https://de1.api.radio-browser.info/fav.png", radio.coverUrl)
        assertEquals("news,china", radio.description)
        assertEquals(searchUrl, fetcher.requests[0].first)

        // ----- detail：章节条目就是响应数组的第 0 个元素
        val detailed = source.detail(radio)
        assertEquals("中国之声 FM", detailed.title)
        assertEquals("https://cdn.radio.example/fm.png", detailed.coverUrl)
        assertEquals("news", detailed.description)
        assertEquals(detailUrl, detailed.sourceUrl)
        assertEquals(1, detailed.chapters.size)
        val chapter = detailed.chapters[0]
        assertEquals("uuid-1", chapter.id)
        assertEquals("中国之声 FM", chapter.title)
        assertEquals("detail url", detailUrl, chapter.url)
        assertEquals(detailUrl, fetcher.requests[1].first)

        // ----- resolve：$.url_resolved 落在数组上取第一个，再补成绝对地址
        val playable = source.resolve(detailed, chapter)
        assertEquals(PlayableKind.audio, playable.kind)
        assertEquals("https://de1.api.radio-browser.info/stream/live", playable.url)
        // 直播流 URL 不含 .mp3/.m3u8，按默认 audio/mp4 处理
        assertEquals("audio/mp4", playable.mimeType)
        assertEquals(detailUrl, playable.headers["Referer"])
        assertEquals(3, fetcher.requests.size)
    }

    @Test
    fun dynamicSourceWithoutSearchOrCatalogReturnsEmptyAndReportedCapabilities() = runTest {
        val rule = SourceRule(
            id = "only_catalog",
            name = "只有目录",
            home = "https://example.com",
            categories = mapOf("新闻" to "/list?cat=news"),
            catalog = ListRule(
                url = "{category}",
                items = "\$.data[*]",
                id = "\$.id",
                title = "\$.name",
            ),
            play = PlayRule(audio = "{chapterUrl}"),
        )
        assertNull(rule.validate())
        // catalog 请求地址取 categories 里登记的值（"/list?cat=news"），catalog.url 不参与请求
        val listUrl = "https://example.com/list?cat=news"
        val fetcher = FakeFetcher(mapOf(listUrl to "{\"data\": [{\"id\": \"c1\", \"name\": \"新闻台\"}]}"))
        val source = DynamicSource(rule, fetcher = fetcher)

        assertFalse(source.supportsSearch)
        assertTrue(source.supportsCatalog)
        assertEquals(emptyList<Any>(), source.search("任何关键词", 1))
        assertEquals(0, fetcher.requests.size)

        // catalog 请求地址取 categories 里的值，按 home 做 URI resolve
        val books = source.catalog("新闻", 1)
        assertEquals(1, books.size)
        assertEquals("新闻台", books[0].title)
        assertEquals("新闻", books[0].category)
        assertEquals(listUrl, fetcher.requests[0].first)

        // 没有 catalog 的规则不支持 catalog，且不发请求
        val noCatalog = DynamicSource(rule.copy(categories = emptyMap()), fetcher = fetcher)
        assertFalse(noCatalog.supportsCatalog)
        assertEquals(emptyList<Any>(), noCatalog.catalog("新闻", 1))
        assertEquals(1, fetcher.requests.size)

        // 没有 play 规则的源在 resolve 时抛出明确错误
        val noPlay = DynamicSource(rule.copy(play = null), fetcher = fetcher)
        val book = books[0]
        val chapter = com.tinghu.tingshu.core.Chapter(id = "c1", title = "第一集", url = "https://example.com/book/c1")
        val error = try {
            noPlay.resolve(book, chapter)
            null
        } catch (e: IllegalStateException) {
            e
        }
        assertNotNull(error)
        assertEquals("这个书源没有配置播放规则", error!!.message)

        // 取不到音频地址时抛出明确错误
        val badFetcher = FakeFetcher(mapOf("https://example.com/book/c1" to "<html>no audio here</html>"))
        val badAudio = DynamicSource(
            rule.copy(play = PlayRule(audio = "regex:audioUrl = \"([^\"]+)\"")),
            fetcher = badFetcher,
        )
        val audioError = try {
            badAudio.resolve(book, chapter)
            null
        } catch (e: IllegalStateException) {
            e
        }
        assertNotNull(audioError)
        assertEquals("按规则没有取到音频地址，检查 play.audio", audioError!!.message)
    }
}
