package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import org.json.JSONArray
import org.json.JSONObject
import org.jsoup.Jsoup
import java.security.MessageDigest
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/**
 * 听听FM（北京广播电视台）：电台直播、网页节目单回听、节目历史回听。
 *
 * 接口来自 mobile.tingtingfm.com 的公开 H5 页面，不需要登录；
 * 不包含付费专辑与主播直播。
 */
class TingTingFmSource(
    private val http: AppHttpClient = AppHttpClient.shared,
    clientId: String? = null,
) : ContentSource {
    private val clientId: String = clientId ?: newClientId()

    override val id: String = "tingtingfm"
    override val name: String = "听听FM"
    override val description: String =
        "北京广播电台直播与节目回听。电台页列出今天、昨天已有音频的节目，单个节目只列最新一页（约 20 期）。"
    override val group: String = "电台直播"
    override val supportsSearch: Boolean = true
    override val supportsCatalog: Boolean = true
    override val supportsImport: Boolean = false
    override val categories: List<String> = listOf(radioCategory, programCategory)

    companion object {
        /** 网页 H5 站点，同时用作音频请求的 Referer。 */
        const val site = "https://mobile.tingtingfm.com"

        /** 公开 H5 接口域名。 */
        const val api = "https://api-v3.tingtingfm.com"

        /** H5 页面里写死的接口版本号。 */
        const val apiVersion = "h5_6.6.3.4"

        /** H5 页面里公开的接口签名密钥（页面上以字符码混淆存储，这里是等价的明文值）。 */
        const val signKey = "1Ftjv0bfpVmqbE38"

        const val radioCategory = "北京电台"
        const val programCategory = "广播节目"

        internal fun newClientId(): String {
            val random = kotlin.random.Random
            val buffer = StringBuilder("h5_")
            repeat(32) { buffer.append(random.nextInt(16).toString(16)) }
            return buffer.toString()
        }
    }

    /**
     * 接口调用：参数按名字排序后拼 `_` 与公开密钥做 MD5（小写），作为 `api_sign`。
     */
    private suspend fun call(path: String, params: Map<String, String>): Any? {
        val data = LinkedHashMap<String, String>()
        data["version"] = apiVersion
        data["client"] = clientId
        data.putAll(params)
        val url = "$api$path?${ttfmSignedQuery(data, signKey)}"
        val response = http.post(
            url,
            extraHeaders = mapOf("Referer" to "$site/", "Origin" to site),
        )
        if (response.code !in 200..299) {
            throw IllegalStateException("听听FM 接口返回 HTTP ${response.code}")
        }
        val body = http.decodeBody(response.bodyBytes, response.contentType)
        val decoded = try {
            JSONObject(body)
        } catch (_: Throwable) {
            throw IllegalStateException("听听FM 返回了无法识别的数据")
        }
        if (!decoded.has("errno") || decoded.isNull("errno")) {
            throw IllegalStateException("听听FM 返回了无法识别的数据")
        }
        val errno = ttfmInt(decoded.opt("errno"))
        if (errno != 0) {
            val message = ttfmText(decoded.opt("error"))
            throw IllegalStateException("听听FM：" + if (message.isEmpty()) "接口错误 $errno" else message)
        }
        return ttfmUnwrap(decoded.opt("data"))
    }

    private suspend fun radioDetail(book: Book, radioId: String): Book {
        val data = call("/broadcast/get_radio_programs", mapOf("h_radio_id" to radioId))
        return ttfmRadioDetail(book, radioId, data)
    }

    private suspend fun programDetail(book: Book, programId: String): Book {
        val data = call("/broadcast/get_program_v3_8", mapOf("h_program_id" to programId))
        if (data !is JSONObject) throw IllegalStateException("听听FM 没有返回这个节目的信息")
        val info = data.opt("info")
        if (info !is JSONObject) throw IllegalStateException("听听FM 没有返回这个节目的信息")
        val page = call("/broadcast/get_program_audio_list", mapOf("h_program_id" to programId))
        if (page !is JSONArray) throw IllegalStateException("听听FM 节目目录格式不正确")
        return ttfmProgramDetail(book, info, page)
    }

    private suspend fun radios(): List<Book> {
        val data = call("/recommend/index_v3_6", emptyMap())
        return ttfmRadiosFromData(data)
    }

    /**
     * 节目目录是网页列表（`/sitemap/index.html`、`index_2.html`…），
     * 页面里的 `/v3/album/` 是播客专辑，不在本源的支持范围内，跳过。
     */
    private suspend fun programs(page: Int): List<Book> {
        val current = if (page < 1) 1 else page
        val path = if (current == 1) "/sitemap/index.html" else "/sitemap/index_$current.html"
        val html = http.getText("$site$path", extraHeaders = mapOf("Referer" to "$site/"))
        return ttfmProgramsFromHtml(html)
    }

    override suspend fun catalog(category: String, page: Int): List<Book> {
        val name = category.trim()
        if (name.isEmpty() || name == radioCategory) return radios()
        if (name == programCategory) return programs(page)
        throw IllegalStateException("听听FM 没有这个分类：$name")
    }

    override suspend fun search(keyword: String, page: Int): List<Book> {
        val word = keyword.trim()
        if (word.isEmpty()) throw IllegalStateException("请输入要搜索的电台或节目名称")
        if (page > 1) return emptyList()
        val books = ArrayList<Book>()
        val seen = HashSet<String>()
        for (type in listOf("3", "4")) {
            val data = call("/search/search_row_v4", mapOf("keyword" to word, "type" to type))
            books.addAll(ttfmSearchRows(data, type, seen))
        }
        return books
    }

    override suspend fun detail(book: Book): Book {
        val (type, target) = ttfmSplitRef(book.rawId)
        return when (type) {
            "radio" -> radioDetail(book, target)
            "program" -> programDetail(book, target)
            else -> throw IllegalStateException("无法识别的听听FM书籍地址：${book.rawId}")
        }
    }

    override suspend fun resolve(book: Book, chapter: Chapter): Playable {
        if (chapter.extra["live"] == true) {
            val radioId = ttfmText(chapter.extra["radioId"])
            if (radioId.isEmpty()) throw IllegalStateException("这条直播没有记录电台编号")
            val data = call("/broadcast/get_radio_programs", mapOf("h_radio_id" to radioId))
            return ttfmLivePlayable(data)
        }
        val audioId = ttfmText(chapter.extra["audioId"])
        if (audioId.isEmpty()) throw IllegalStateException("这期节目没有记录音频编号")
        // 播放地址带 auth_key 时效签名，每次播放现取，不把它当作章节标识保存。
        val data = call(
            "/albumaudio/play_audio",
            linkedMapOf(
                "type" to "2",
                "sort" to "-1",
                "audio_id" to audioId,
            ),
        )
        return ttfmAudioPlayable(audioId, data)
    }
}

// ---------------------------------------------------------------------------
// 纯解析工具（internal，供 JVM 单元测试直接验证）
// ---------------------------------------------------------------------------

internal fun ttfmUnwrap(value: Any?): Any? =
    if (value == null || value == JSONObject.NULL) null else value

internal fun ttfmText(value: Any?): String =
    if (value == null || value == JSONObject.NULL) "" else value.toString().trim()

internal fun ttfmInt(value: Any?): Int = when (value) {
    is Number -> value.toInt()
    else -> value?.toString()?.trim()?.toIntOrNull() ?: 0
}

/** 与网页一致：先按组件编码，再把 `!'()*` 也转义，保证签名用的字符串一致。 */
internal fun ttfmEncode(value: String): String {
    val builder = StringBuilder()
    for (byte in value.toByteArray(Charsets.UTF_8)) {
        val code = byte.toInt() and 0xFF
        val ch = code.toChar()
        if (ch in 'A'..'Z' || ch in 'a'..'z' || ch in '0'..'9' || ch == '-' || ch == '_' || ch == '.' || ch == '~') {
            builder.append(ch)
        } else {
            builder.append('%')
            builder.append(code.toString(16).uppercase(Locale.US).padStart(2, '0'))
        }
    }
    return builder.toString()
}

internal fun ttfmMd5Hex(value: String): String {
    val digest = MessageDigest.getInstance("MD5").digest(value.toByteArray(Charsets.UTF_8))
    val hex = "0123456789abcdef"
    val builder = StringBuilder(digest.size * 2)
    for (byte in digest) {
        val v = byte.toInt() and 0xFF
        builder.append(hex[v ushr 4])
        builder.append(hex[v and 0x0F])
    }
    return builder.toString()
}

/** 生成 `key=encoded` 按整串排序、拼接后加 `_密钥` 做 MD5 的完整查询串（含 `api_sign`）。 */
internal fun ttfmSignedQuery(data: Map<String, String>, signKey: String): String {
    val pairs = data.entries.map { "${it.key}=${ttfmEncode(it.value)}" }.sorted()
    val joined = pairs.joinToString("&")
    val sign = ttfmMd5Hex("${joined}_$signKey")
    return "$joined&api_sign=$sign"
}

internal fun ttfmBeijingDay(timeMs: Long): String {
    val calendar = Calendar.getInstance(TimeZone.getTimeZone("UTC"), Locale.US)
    calendar.timeInMillis = timeMs + 8L * 60 * 60 * 1000
    return "%04d-%02d-%02d".format(
        Locale.US,
        calendar.get(Calendar.YEAR),
        calendar.get(Calendar.MONTH) + 1,
        calendar.get(Calendar.DAY_OF_MONTH),
    )
}

internal fun ttfmLiveChapter(radioId: String): Chapter = Chapter(
    id = "live:$radioId",
    title = "直播",
    url = "ttfm:live:$radioId",
    extra = mapOf("live" to true, "radioId" to radioId),
)

internal fun ttfmAudioChapter(item: JSONObject, day: String = ""): Chapter {
    val audioId = ttfmText(item.opt("h_audio_id"))
    var title = ttfmText(item.opt("audio_name"))
    if (title.isEmpty()) title = ttfmText(item.opt("title"))
    title = title.replaceFirst(Regex("^\\d{8}期[：:]?\\s*"), "")
    val startTime = ttfmText(item.opt("s_time"))
    val prefix = listOf(day, startTime).filter { it.isNotEmpty() }.joinToString(" ")
    return Chapter(
        id = "audio:$audioId",
        title = if (prefix.isEmpty()) title else "$prefix $title",
        url = "ttfm:audio:$audioId",
        extra = mapOf(
            "live" to false,
            "audioId" to audioId,
            "broadcastDate" to day,
        ),
    )
}

internal fun ttfmRadioBook(radio: JSONObject): Book {
    val radioId = ttfmText(radio.opt("content")).ifEmpty { ttfmText(radio.opt("h_radio_id")) }
    val title = ttfmText(radio.opt("radio_name")).ifEmpty { ttfmText(radio.opt("name")) }
    if (radioId.isEmpty() || title.isEmpty()) {
        throw IllegalStateException("听听FM 返回的电台数据不完整")
    }
    val cover = listOf("file_url", "list_cover", "cover")
        .map { ttfmText(radio.opt(it)) }
        .firstOrNull { it.isNotEmpty() }
        ?: ""
    val program = ttfmText(radio.opt("program_name"))
    return Book.create(
        sourceId = "tingtingfm",
        rawId = "radio:$radioId",
        title = title,
        author = ttfmText(radio.opt("fm")),
        coverUrl = cover,
        description = if (program.isEmpty()) "电台直播，可回听网页节目单里已播完的节目。" else "正在播：$program",
        sourceUrl = "https://mobile.tingtingfm.com/",
        category = TingTingFmSource.radioCategory,
        chapters = listOf(ttfmLiveChapter(radioId)),
    )
}

internal fun ttfmRadiosFromData(data: Any?): List<Book> {
    if (data !is JSONObject) throw IllegalStateException("听听FM 首页接口返回结构异常")
    val radios = data.opt("bj_radio")
    if (radios !is JSONArray) throw IllegalStateException("听听FM 首页接口返回结构异常")
    val books = ArrayList<Book>()
    for (index in 0 until radios.length()) {
        val radio = radios.opt(index) as? JSONObject ?: continue
        books.add(ttfmRadioBook(radio))
    }
    return books
}

internal fun ttfmSearchRows(
    data: Any?,
    type: String,
    seen: MutableSet<String> = HashSet(),
): List<Book> {
    if (data !is JSONObject) throw IllegalStateException("听听FM 搜索接口返回结构异常")
    val list = data.opt("list")
    if (list !is JSONArray) throw IllegalStateException("听听FM 搜索接口返回结构异常")
    val books = ArrayList<Book>()
    for (index in 0 until list.length()) {
        val row = list.opt(index) as? JSONObject ?: continue
        val rowData = row.opt("data") as? JSONObject ?: continue
        val target = ttfmText(rowData.opt("id"))
        val title = ttfmText(rowData.opt("title"))
        if (target.isEmpty() || title.isEmpty()) continue
        val isRadio = type == "3"
        val rawId = (if (isRadio) "radio" else "program") + ":" + target
        if (!seen.add(rawId)) continue
        books.add(
            Book.create(
                sourceId = "tingtingfm",
                rawId = rawId,
                title = title,
                author = ttfmText(rowData.opt("sub_title")),
                coverUrl = ttfmText(rowData.opt("cover")),
                description = if (isRadio) "电台直播与节目单回听" else "节目历史回听",
                sourceUrl = "https://mobile.tingtingfm.com/",
                category = if (isRadio) TingTingFmSource.radioCategory else TingTingFmSource.programCategory,
                chapters = if (isRadio) listOf(ttfmLiveChapter(target)) else emptyList(),
            ),
        )
    }
    return books
}

internal fun ttfmRadioDetail(
    book: Book,
    radioId: String,
    data: Any?,
    nowMs: Long = System.currentTimeMillis(),
): Book {
    if (data !is JSONObject) throw IllegalStateException("听听FM 没有返回这个电台的信息")
    val info = data.opt("info")
    if (info !is JSONObject) throw IllegalStateException("听听FM 没有返回这个电台的信息")

    val chapters = ArrayList<Chapter>()
    chapters.add(ttfmLiveChapter(radioId))
    val seen = HashSet<String>()
    seen.add("live:$radioId")
    val list = data.opt("list")
    for (bucket in listOf("today", "yesterday")) {
        val raw = if (list is JSONObject) list.opt(bucket) else null
        if (raw !is JSONArray) continue
        val day = ttfmBeijingDay(nowMs - if (bucket == "today") 0L else 86_400_000L)
        // 只列已有回听音频的已播节目，预告没有音频，不当作回听。
        val items = ArrayList<JSONObject>()
        for (index in 0 until raw.length()) {
            val item = raw.opt(index) as? JSONObject ?: continue
            val audioId = ttfmText(item.opt("h_audio_id"))
            if (audioId.isNotEmpty() && audioId != "0" && ttfmText(item.opt("play_url")).isNotEmpty()) {
                items.add(item)
            }
        }
        items.sortWith(Comparator { a, b ->
            ttfmText(a.opt("s_time")).compareTo(ttfmText(b.opt("s_time")))
        })
        for (item in items) {
            val chapter = ttfmAudioChapter(item, day)
            if (seen.add(chapter.id)) chapters.add(chapter)
        }
    }

    val cover = listOf(
        ttfmText(info.opt("list_cover")),
        ttfmText(info.opt("cover")),
        book.coverUrl,
    ).firstOrNull { it.isNotEmpty() } ?: ""
    val name = ttfmText(info.opt("name"))
    val fm = ttfmText(info.opt("fm"))
    return book.copyWith(
        title = name.ifEmpty { book.title },
        author = fm.ifEmpty { book.author },
        coverUrl = cover,
        description = "电台直播；下面是今天和昨天网页节目单里已经播完、可以回听的节目。更多历史节目请搜索节目名称。",
        chapters = chapters,
    )
}

internal fun ttfmProgramDetail(book: Book, info: Any?, page: Any?): Book {
    if (info !is JSONObject) throw IllegalStateException("听听FM 没有返回这个节目的信息")
    if (page !is JSONArray) throw IllegalStateException("听听FM 节目目录格式不正确")

    val chapters = ArrayList<Chapter>()
    for (index in 0 until page.length()) {
        val item = page.opt(index) as? JSONObject ?: continue
        if (ttfmText(item.opt("h_audio_id")).isEmpty()) continue
        chapters.add(ttfmAudioChapter(item))
    }

    val anchors = ArrayList<String>()
    val anchorValue = info.opt("anchor")
    if (anchorValue is JSONArray) {
        for (index in 0 until anchorValue.length()) {
            val value = ttfmText(anchorValue.opt(index))
            if (value.isNotEmpty()) anchors.add(value)
        }
    }

    val title = ttfmText(info.opt("title"))
    val cover = ttfmText(info.opt("cover"))
    val description = ttfmText(info.opt("description"))
    return book.copyWith(
        title = title.ifEmpty { book.title },
        author = if (anchors.isEmpty()) book.author else anchors.joinToString(" · "),
        coverUrl = if (cover.isEmpty()) book.coverUrl else cover,
        description = if (description.isEmpty()) book.description else description,
        chapters = chapters,
        extra = book.extra + mapOf("belongRadio" to ttfmText(info.opt("belong_radio"))),
    )
}

internal fun ttfmProgramsFromHtml(html: String): List<Book> {
    val document = Jsoup.parse(html)
    val cards = document.select(".card")
    if (cards.isEmpty()) {
        throw IllegalStateException("听听FM 节目页面结构变化，找不到节目列表")
    }
    val books = ArrayList<Book>()
    val programPattern = Regex("/program/([A-Za-z0-9]+)")
    for (card in cards) {
        val link = card.selectFirst(".card-title a")
        val href = link?.attr("href") ?: ""
        val match = programPattern.find(href) ?: continue
        val title = link?.text()?.trim() ?: ""
        if (title.isEmpty()) continue
        books.add(
            Book.create(
                sourceId = "tingtingfm",
                rawId = "program:${match.groupValues[1]}",
                title = title,
                author = "北京广播电视台",
                coverUrl = card.selectFirst("img")?.attr("src") ?: "",
                description = card.selectFirst(".card-description")?.text()?.trim() ?: "",
                sourceUrl = href,
                category = TingTingFmSource.programCategory,
            ),
        )
    }
    return books
}

internal fun ttfmSplitRef(rawId: String): Pair<String, String> {
    val index = rawId.indexOf(':')
    if (index <= 0 || index == rawId.length - 1) {
        throw IllegalStateException("无法识别的听听FM书籍地址：$rawId")
    }
    return rawId.substring(0, index) to rawId.substring(index + 1)
}

internal fun ttfmLivePlayable(data: Any?): Playable {
    val info = (data as? JSONObject)?.opt("info")
    val urls = (info as? JSONObject)?.opt("play_urls")
    if (urls !is JSONObject) throw IllegalStateException("听听FM 暂未提供这个电台的直播地址")
    val hls = ttfmText(urls.opt("hls"))
    if (hls.startsWith("http")) {
        return Playable(
            kind = PlayableKind.audio,
            url = hls,
            live = true,
            headers = linkedMapOf(
                "Referer" to "${TingTingFmSource.site}/",
                "X-Media-Type" to "hls",
            ),
            mimeType = "application/vnd.apple.mpegurl",
        )
    }
    val mp3 = ttfmText(urls.opt("mp3"))
    if (mp3.startsWith("http")) {
        return Playable(
            kind = PlayableKind.audio,
            url = mp3,
            live = true,
            headers = mapOf("Referer" to "${TingTingFmSource.site}/"),
        )
    }
    throw IllegalStateException("听听FM 暂未提供这个电台的直播地址")
}

internal fun ttfmAudioPlayable(audioId: String, data: Any?): Playable {
    if (data !is JSONObject) throw IllegalStateException("听听FM 播放接口返回结构异常")
    val info = data.opt("info")
    if (info is JSONObject && ttfmInt(info.opt("is_free")) == 0 && ttfmInt(info.opt("is_buy")) != 1) {
        throw IllegalStateException("这期节目需要在听听FM登录或购买后收听")
    }
    val list = data.opt("list")
    if (list !is JSONArray) throw IllegalStateException("听听FM 播放接口返回结构异常")
    for (index in 0 until list.length()) {
        val item = list.opt(index) as? JSONObject ?: continue
        if (ttfmText(item.opt("h_audio_id")) != audioId) continue
        val url = ttfmText(item.opt("play_url"))
        if (url.startsWith("http")) {
            return Playable(
                kind = PlayableKind.audio,
                url = url,
                headers = mapOf("Referer" to "${TingTingFmSource.site}/"),
            )
        }
    }
    throw IllegalStateException("听听FM 没有返回这一期的播放地址，可能已下架")
}
