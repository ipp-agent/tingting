package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.TextUtils
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.json.JSONObject
import org.jsoup.Jsoup
import org.jsoup.nodes.Document
import org.jsoup.nodes.Element

/**
 * 念音网、有听网这类同一套 CMS 程序的中文听书站。
 *
 * 列表页与书籍页都是 HTML（搜索参数形如 `?s=ting-search-wd-关键词-p-页码.html`）；
 * 音频文件放在独立域名上，播放时要带本站 Referer。播放页自己不带音频地址，
 * 由站点的公开播放接口 `?s=api-getneoplay` 按「书号 + 集号」给出。
 *
 * 对应 Dart 版 `lib/sources/cms_audio_source.dart`。
 */
abstract class CmsAudioSource(
    /** 站点根地址，必须以 `/` 结尾。 */
    val site: String,
    private val httpClient: AppHttpClient = AppHttpClient.shared,
) : ContentSource {
    override val supportsSearch: Boolean get() = true
    override val supportsCatalog: Boolean get() = true
    override val supportsImport: Boolean get() = true
    override val categories: List<String> get() = CATEGORY_PATHS.keys.toList()

    private suspend fun document(url: String, referer: String = ""): Document {
        val html = httpClient.getText(
            url,
            if (referer.isNotEmpty()) linkedMapOf("Referer" to referer) else emptyMap(),
        )
        return Jsoup.parse(html)
    }

    /** 列表页解析：电脑版 `.category-list` 优先，其次手机版 `.clist`。 */
    internal fun parseBooks(doc: Document, page: String, withStatus: Boolean): List<Book> {
        val desktop = doc.selectFirst(".category-list")
        if (desktop != null) {
            val books = ArrayList<Book>()
            for (item in desktop.select("li")) {
                val link = item.selectFirst(".info h4 a") ?: continue
                val book = bookFrom(
                    href = link.attr("href"),
                    title = link.text().trim(),
                    fields = fieldsOf(item),
                    cover = item.selectFirst(".img img")?.attr("src") ?: "",
                    page = page,
                    withStatus = withStatus,
                )
                if (book != null) books.add(book)
            }
            return books
        }
        // 同一套内容站点还有手机版模板（`m.ting15.com` 下同样的分类路径），
        // 列表是 `.clist > a > dl`，标题在 `dd h3`、字段在 `dd p`、封面在 `dt img`。
        val mobile = doc.selectFirst(".clist")
        if (mobile != null) {
            val books = ArrayList<Book>()
            for (item in mobile.select("a")) {
                val heading = item.selectFirst("dd h3") ?: item.selectFirst("dd h2") ?: continue
                val book = bookFrom(
                    href = item.attr("href"),
                    title = heading.text().trim(),
                    fields = fieldsOf(item, "dd p"),
                    cover = item.selectFirst("dt img")?.attr("src") ?: "",
                    page = page,
                    withStatus = withStatus,
                )
                if (book != null) books.add(book)
            }
            return books
        }
        throw Exception("$name 的页面结构变化，找不到书籍列表：$page")
    }

    /** 把一条列表记录转成 [Book]；链接或书名缺失时返回 null（跳过这条）。 */
    internal fun bookFrom(
        href: String,
        title: String,
        fields: Map<String, String>,
        cover: String,
        page: String,
        withStatus: Boolean,
    ): Book? {
        if (href.isEmpty() || title.isEmpty()) return null
        val url = resolveUrl(page, href)
        val artist = fields["播音"] ?: ""
        val status = if (withStatus) fields["状态"] ?: "" else ""
        val description = buildList {
            if (artist.isNotEmpty()) add("播音：$artist")
            if (status.isNotEmpty()) add(status)
        }.joinToString(" · ")
        return Book.create(
            sourceId = id,
            rawId = url,
            title = title,
            author = fields["作者"] ?: "",
            coverUrl = TextUtils.fixUrl(cover),
            description = description,
            sourceUrl = url,
            category = fields["类别"] ?: "",
            extra = linkedMapOf(
                "artist" to artist,
                "updatedAt" to (fields["时间"] ?: ""),
            ),
        )
    }

    /** 搜索页固定格式：`?s=ting-search-wd-关键词-p-页码.html`。 */
    internal fun searchUri(keyword: String, page: Int): String =
        "$site?s=ting-search-wd-${encodeComponent(keyword)}-p-${if (page < 1) 1 else page}.html"

    /** 分类页第一页是目录本身，从第二页起是 `index2.html`、`index3.html`…… */
    internal fun categoryUri(path: String, page: Int): String =
        if (page <= 1) "$site$path" else "$site${path}index$page.html"

    override suspend fun search(keyword: String, page: Int): List<Book> {
        val word = keyword.trim()
        if (word.isEmpty()) throw Exception("请输入要搜索的书名或作者")
        val uri = searchUri(word, page)
        val doc = document(uri, referer = site)
        return parseBooks(doc, uri, withStatus = false)
    }

    override suspend fun catalog(category: String, page: Int): List<Book> {
        val name = category.trim()
        val path = if (name.isEmpty()) {
            CATEGORY_PATHS.values.first()
        } else {
            CATEGORY_PATHS[name] ?: ""
        }
        if (path.isEmpty()) throw Exception("没有这个分类：$name")
        val uri = categoryUri(path, page)
        val doc = document(uri, referer = site)
        return parseBooks(doc, uri, withStatus = true)
    }

    override suspend fun detail(book: Book): Book {
        val url = if (book.sourceUrl.isEmpty()) book.rawId else book.sourceUrl
        val doc = document(url, referer = site)
        return applyDetail(book, doc, url)
    }

    /** 书籍页解析：章节列表、简介、封面、去掉站点后缀的标题。 */
    internal fun applyDetail(book: Book, doc: Document, pageUrl: String): Book {
        val chapters = ArrayList<Chapter>()
        for (link in doc.select(".plist li a")) {
            val href = resolveUrl(pageUrl, link.attr("href"))
            val title = link.text().trim()
            if (href.isEmpty() || title.isEmpty()) continue
            chapters.add(Chapter(id = href, title = title, url = href))
        }
        if (chapters.isEmpty()) {
            throw Exception("$name 的书籍页结构变化，找不到章节列表")
        }
        val intro = doc.selectFirst(".intro p")?.text()?.trim() ?: ""
        // 封面在 `.bookinfo .book .bimg img`（电脑版 / 手机版同一个类名）；
        // 旧的 `.pic img` 已经不存在，留着当兜底。
        val cover = firstAttr(doc, listOf(".book .bimg img", ".bimg img", ".pic img"), "src")
        // 书籍页标题带着站点后缀，去掉「有声小说」这类尾巴。
        val heading = (doc.selectFirst("h1")?.text() ?: "")
            .replaceFirst(Regex("有声小说$"), "")
            .trim()
        return book.copyWith(
            title = if (heading.isEmpty()) book.title else heading,
            chapters = chapters,
            description = if (intro.isEmpty()) book.description else intro,
            coverUrl = if (cover.isEmpty()) book.coverUrl else TextUtils.fixUrl(cover),
        )
    }

    override suspend fun importLink(input: String): Book? {
        val value = TextUtils.extractUrl(input) ?: return null
        val uri = try {
            java.net.URI(value)
        } catch (_: Exception) {
            return null
        }
        val siteHost = try {
            java.net.URI(site).host
        } catch (_: Exception) {
            null
        }
        if (uri.host.isNullOrEmpty() || siteHost.isNullOrEmpty() ||
            !uri.host.equals(siteHost, ignoreCase = true)
        ) {
            return null
        }
        // 只认书籍页：/<本站分类>/<书号>.html
        val match = Regex("^/([a-z]+)/(\\d+)\\.html$").find(uri.path ?: "") ?: return null
        val slug = "${match.groupValues[1]}/"
        if (slug !in CATEGORY_PATHS.values) return null
        val book = Book.create(
            sourceId = id,
            rawId = value,
            title = match.groupValues[2],
            sourceUrl = value,
        )
        return detail(book)
    }

    override suspend fun resolve(book: Book, chapter: Chapter): Playable {
        val pageUrl = chapter.url ?: ""
        val page = try {
            java.net.URI(pageUrl)
        } catch (_: Exception) {
            null
        }
        if (page == null || page.host.isNullOrEmpty()) {
            throw Exception("这条章节没有可播放的页面地址")
        }
        var ref = parsePlayPath(page.path ?: "")
        if (ref == null) {
            // 地址不是标准格式时，退回读播放页自己的 meta（`_b` 书号 / `_cp` 集号）。
            val doc = document(pageUrl, referer = book.sourceUrl)
            val bookId = meta(doc, "_b")
            val pageNo = meta(doc, "_cp")
            if (bookId.isEmpty() || pageNo.isEmpty()) {
                throw Exception("无法从 $name 的播放页识别章节编号")
            }
            ref = bookId to pageNo
        }
        val (bookId, pageNo) = ref
        val api = "$site?s=api-getneoplay"
        val response = httpClient.request(
            "POST",
            api,
            extraHeaders = linkedMapOf(
                "Referer" to pageUrl,
                "Content-Type" to "application/x-www-form-urlencoded",
            ),
            body = "bookId=$bookId&isPay=0&page=$pageNo",
        )
        if (response.code < 200 || response.code >= 300) {
            throw Exception("$name 的播放接口返回 HTTP ${response.code}")
        }
        val body = httpClient.decodeBody(response.bodyBytes, response.contentType)
            .replace("\uFEFF", "")
            .trim()
        return audioFromResponse(body)
    }

    /** 播放接口响应正文 → Playable（含错误提示分支）。 */
    internal fun audioFromResponse(body: String): Playable {
        val decoded: JSONObject = try {
            JSONObject(body)
        } catch (_: Exception) {
            throw Exception("$name 的播放接口返回了无法识别的数据")
        }
        return audioPlayable(decoded, name, site)
    }

    companion object {
        /** 分类名称 → 站内路径，与站点导航一致。 */
        val CATEGORY_PATHS: Map<String, String> = linkedMapOf(
            "武侠玄幻" to "wuxiaxuanhuan/",
            "恐怖灵异" to "kongbulingyi/",
            "推理悬疑" to "tuilixuanyi/",
            "都市言情" to "dushiyanqing/",
            "家庭伦理" to "jiatinglunli/",
            "官场职场" to "wenxuemingzhu/",
            "经典评书" to "jingdianpingshu/",
            "曲艺戏曲" to "quyixiqu/",
            "相声小品" to "xiangshengxiaopin/",
            "助眠音频" to "yinyue/",
        )

        /**
         * 站点把音频目录代理在自己的域名下（`cloud.guoguo.org.cn/nyts.php?uid=`），
         * 该地址会 302 到静态域名，这里直接改写成静态直链。
         */
        private val proxyPattern = Regex("^https?://cloud\\.guoguo\\.org\\.cn/nyts\\.php\\?uid=")

        private val playPathPattern = Regex("/(\\d+)/(\\d+)-(\\d+)\\.html$")
        private const val UNRESERVED = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()"
        private const val HEX = "0123456789ABCDEF"

        fun directAudioUrl(url: String): String =
            url.replaceFirst(proxyPattern, "https://oss-links.guoguo.org.cn/uploads/")

        /** Dart `Uri.encodeComponent` 的等价实现（空格为 `%20`，非 ASCII 走 UTF-8）。 */
        internal fun encodeComponent(value: String): String {
            val bytes = value.toByteArray(Charsets.UTF_8)
            val builder = StringBuilder(bytes.size * 3)
            for (byte in bytes) {
                val code = byte.toInt() and 0xFF
                val ch = code.toChar()
                if (code < 128 && UNRESERVED.indexOf(ch) >= 0) {
                    builder.append(ch)
                } else {
                    builder.append('%')
                    builder.append(HEX[code ushr 4])
                    builder.append(HEX[code and 0x0F])
                }
            }
            return builder.toString()
        }

        /**
         * Dart `base.resolve(href).toString()` 的等价实现：用 OkHttp 的 HttpUrl 解析，
         * 它和 Dart 一样会对路径里的空格 / 非 ASCII 做 UTF-8 百分号编码；
         * 非 http(s) 的引用退回 java.net.URI。
         */
        internal fun resolveUrl(base: String, href: String): String {
            val value = href.trim()
            if (value.isEmpty()) return ""
            val httpBase = try {
                base.toHttpUrlOrNull()
            } catch (_: Exception) {
                null
            }
            if (httpBase != null) {
                try {
                    httpBase.resolve(value)?.let { return it.toString() }
                } catch (_: Exception) {
                    // 落到 java.net.URI 兜底
                }
            }
            return try {
                java.net.URI(base).resolve(value).toString()
            } catch (_: Exception) {
                value
            }
        }

        internal fun stripLabel(text: String): String {
            val index = text.indexOf('：')
            if (index >= 0) return text.substring(index + 1).trim()
            val half = text.indexOf(':')
            if (half >= 0) return text.substring(half + 1).trim()
            return text.trim()
        }

        /** 书籍条目里的「作者：」「播音：」「状态：」等行。 */
        internal fun fieldsOf(item: Element, selector: String = ".info p"): Map<String, String> {
            val result = LinkedHashMap<String, String>()
            for (p in item.select(selector)) {
                val text = p.text().trim()
                if (text.isEmpty()) continue
                val index = if (text.contains('：')) text.indexOf('：') else text.indexOf(':')
                if (index <= 0) continue
                val key = text.substring(0, index).trim()
                if (key.isEmpty()) continue
                result[key] = stripLabel(text)
            }
            return result
        }

        /** 从播放页地址里取「书号 / 集号」：`/武侠玄幻/1770/0-1.html` → ("1770", "1")。 */
        internal fun parsePlayPath(path: String): Pair<String, String>? {
            val match = playPathPattern.find(path) ?: return null
            return match.groupValues[1] to match.groupValues[3]
        }

        internal fun firstAttr(doc: Document, selectors: List<String>, name: String): String {
            for (selector in selectors) {
                val value = doc.selectFirst(selector)?.attr(name)?.trim() ?: ""
                if (value.isNotEmpty()) return value
            }
            return ""
        }

        internal fun meta(doc: Document, name: String): String =
            doc.selectFirst("meta[name=\"$name\"]")?.attr("content")?.trim() ?: ""

        /** Dart `'${value ?? ''}'`：JSON null / 缺失都当空串。 */
        internal fun jsonText(value: Any?): String =
            if (value == null || value == JSONObject.NULL) "" else value.toString()

        /**
         * 播放接口 JSON → Playable：状态码 `-1` 表示已下架；优先 `ourl` 再 `url`，
         * 只接受 http(s) 开头的地址。
         */
        internal fun audioPlayable(decoded: JSONObject, name: String, site: String): Playable {
            val statusValue = decoded.opt("status")
            val status = if (statusValue is Int) {
                statusValue
            } else {
                jsonText(statusValue).trim().toIntOrNull() ?: 0
            }
            val candidates = listOf(
                jsonText(decoded.opt("ourl")).trim(),
                jsonText(decoded.opt("url")).trim(),
            )
            val audio = candidates.firstOrNull { it.startsWith("http") } ?: ""
            if (audio.isEmpty()) {
                if (status == -1) {
                    throw Exception("$name 上这一集已经不存在或已下架")
                }
                throw Exception("$name 没有给出这一集的音频地址，可能需要会员")
            }
            return Playable(
                kind = PlayableKind.audio,
                url = directAudioUrl(audio),
                headers = linkedMapOf("Referer" to site),
            )
        }
    }
}

/** 念音听书网。 */
class NianYinSource(httpClient: AppHttpClient = AppHttpClient.shared) :
    CmsAudioSource("https://www.nianyin.com/", httpClient) {
    override val id: String get() = "nianyin"
    override val name: String get() = "念音网"
    override val description: String
        get() = "念音听书网的有声小说、评书、相声小品等；部分内容需要会员，个别集的音频已下架。"
}

/** 有听网（与念音网同一套网站程序）。 */
class YouTingSource(httpClient: AppHttpClient = AppHttpClient.shared) :
    CmsAudioSource("https://www.ting15.com/", httpClient) {
    override val id: String get() = "youting"
    override val name: String get() = "有听网"
    override val description: String
        get() = "有听网的有声小说、评书、相声小品等；部分内容需要会员，个别集的音频已下架。"
}
