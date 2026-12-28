package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/**
 * 云听（央广）全国广播电台：每个电台是一本书。
 *
 * 第一集是「直播」（`live: true`，不能拖动、不记进度）；央广的全国频道
 * 还能回听最近几天已经播完的节目，那些是普通音频，可以拖动。
 *
 * 对应 Dart 版 `lib/sources/cnradio_source.dart`。
 */
class CnRadioSource(
    private val httpClient: AppHttpClient = AppHttpClient.shared,
) : ContentSource {
    @Volatile
    private var stationCache: List<Book>? = null

    @Volatile
    private var replayableIds: Set<String>? = null

    override val id: String get() = ID
    override val name: String get() = NAME
    override val description: String
        get() = "央广「云听」的广播电台直播：中国之声、经济之声和各省市电台，央广频道可回听最近 7 天节目。"
    override val group: String get() = "电台直播"
    override val supportsSearch: Boolean get() = true
    override val supportsCatalog: Boolean get() = true
    override val supportsImport: Boolean get() = false
    override val categories: List<String> get() = PROVINCES.keys.toList()

    /**
     * 带签名的接口调用。参数按名字排序后拼上 timestamp 与公开密钥做 MD5。
     * 对应 Dart `_request`（那里并没有 AES 等额外加密，只有这个公开的 MD5 签名）。
     */
    private suspend fun request(path: String, params: Map<String, String>): JSONObject {
        val timestamp = System.currentTimeMillis().toString()
        val sign = buildSign(params, timestamp)
        val url = buildSignedUrl(path, params, timestamp)
        val json = httpClient.getJson(
            url,
            extraHeaders = linkedMapOf(
                "equipmentId" to "0000",
                "platformCode" to "WEB",
                "timestamp" to timestamp,
                "sign" to sign,
                "Content-Type" to "application/json",
            ),
        )
        val code = asLong(json.opt("code"))
        if (code != 0L) {
            val message = asText(json.opt("message"))
            throw Exception("云听：${if (message.isEmpty()) "接口返回错误 $code" else message}")
        }
        return json
    }

    private suspend fun list(
        path: String,
        params: Map<String, String>,
        label: String,
    ): List<JSONObject> {
        val json = request(path, params)
        val data = json.opt("data")
        if (data !is JSONArray) throw Exception("云听「$label」接口返回结构异常")
        val result = ArrayList<JSONObject>(data.length())
        for (index in 0 until data.length()) {
            (data.opt(index) as? JSONObject)?.let { result.add(it) }
        }
        return result
    }

    /** 某个地区的电台列表。 */
    private suspend fun stations(provinceCode: Int): List<JSONObject> = list(
        "/web/appBroadcast/list",
        linkedMapOf("categoryId" to "0", "provinceCode" to provinceCode.toString()),
        "电台列表",
    )

    /** 接口没有搜索：把各地区的电台都取一遍，在本地按名字找。 */
    private suspend fun allStations(): List<Book> {
        val cached = stationCache
        if (!cached.isNullOrEmpty()) return cached
        val codes = PROVINCES.values.toList()
        val books = ArrayList<Book>()
        var failed = 0
        var start = 0
        while (start < codes.size) {
            val end = minOf(start + BATCH_SIZE, codes.size)
            // 每批 6 个地区并发请求，等价于 Dart 的 Future.wait。
            val results: List<List<Book>?> = coroutineScope {
                codes.subList(start, end).map { code ->
                    async {
                        try {
                            stations(code).map { station -> bookFromStation(station, code) }
                        } catch (e: CancellationException) {
                            throw e
                        } catch (_: Exception) {
                            null
                        }
                    }
                }.awaitAll()
            }
            for (result in results) {
                if (result == null) {
                    failed++
                    continue
                }
                books.addAll(result)
            }
            start += BATCH_SIZE
        }
        if (books.isEmpty()) {
            throw Exception("云听电台目录取不到（$failed 个地区请求全部失败）")
        }
        stationCache = books
        return books
    }

    /** 能回听的电台编号（央广的全国频道）。一次运行内只问一次。 */
    private suspend fun replayable(): Set<String> {
        replayableIds?.let { return it }
        val list = list(
            "/web/appBroadcast/listenbackList",
            linkedMapOf("provinceCode" to ""),
            "可回听电台",
        )
        val ids = list
            .map { asText(it.opt("id")) }
            .filter { it.isNotEmpty() }
            .toSet()
        replayableIds = ids
        return ids
    }

    /** 最近几天已播完的节目，新的一天在前，同一天按时间先后。 */
    private suspend fun replays(contentId: String): List<Chapter> {
        val chapters = ArrayList<Chapter>()
        val seen = LinkedHashSet<String>()
        // 节目 startTime / endTime 的单位是秒，因此这里也统一用秒比较，
        // 让「未播完过滤」（endTime <= now）真正生效（Dart 原版误用毫秒导致恒为真）。
        val now = System.currentTimeMillis() / 1000L
        for (index in 0 until REPLAY_DAYS) {
            val date = dayString(System.currentTimeMillis() - index * DAY_MS)
            val list = list(
                "/web/appProgram/listByDate",
                linkedMapOf("broadcastId" to contentId, "date" to date),
                "回听节目",
            )
            chapters.addAll(replayChaptersForDay(list, date, now, seen))
        }
        return chapters
    }

    override suspend fun catalog(category: String, page: Int): List<Book> {
        val name = category.trim()
        val code = if (name.isEmpty()) PROVINCES["央广"] else PROVINCES[name]
        if (code == null) throw Exception("云听没有这个地区：$name")
        return stations(code).map { station -> bookFromStation(station, code) }
    }

    override suspend fun search(keyword: String, page: Int): List<Book> {
        val words = parseSearchWords(keyword)
        if (words.isEmpty() || page > 1) return emptyList()
        val all = allStations()
        return filterStations(all, words)
    }

    override suspend fun detail(book: Book): Book {
        val chapters = ArrayList<Chapter>()
        chapters.add(liveChapter(book.rawId))
        var description = book.description
        try {
            val replayable = replayable()
            if (replayable.contains(book.rawId)) {
                chapters.addAll(replays(book.rawId))
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // 回听是附加能力：取不到时直播照常可听，只在简介里说明。
            description = "$description\n（最近的回听节目暂时取不到）".trim()
        }
        return book.copyWith(chapters = chapters, description = description)
    }

    override suspend fun resolve(book: Book, chapter: Chapter): Playable {
        val live = chapter.extra["live"] == true
        if (!live) {
            val value = chapter.url ?: ""
            val uri = try {
                java.net.URI(value)
            } catch (_: Exception) {
                null
            }
            val scheme = uri?.scheme?.lowercase()
            if (uri == null || (scheme != "http" && scheme != "https")) {
                throw Exception("这条回听节目没有可播放的地址")
            }
            return Playable(kind = PlayableKind.audio, url = uri.toString())
        }
        // 直播地址带时效，每次播放都到电台所在地区现取。
        val provinceCode = asLong(book.extra["provinceCode"]).toInt()
        val stations = stations(provinceCode)
        val found = stations.firstOrNull { asText(it.opt("contentId")) == book.rawId }
            ?: throw Exception("云听里已经找不到这个电台：${book.title}")
        val url = liveUrlOf(found)
            ?: throw Exception("这个电台暂时没有直播信号")
        return Playable(kind = PlayableKind.audio, url = url, live = true)
    }

    companion object {
        const val ID = "cnradio"
        const val NAME = "云听电台"

        /** 云听公开 H5 接口域名。 */
        const val API = "https://ytmsout.radio.cn"

        /**
         * 云听网页版接口的公开签名密钥：参数按名字排序后与 timestamp、该密钥
         * 拼在一起做 MD5（大写），作为 `sign` 请求头。这是网页 H5 里公开的值。
         */
        const val SIGN_KEY = "f0fc4c668392f9f9a447e48584c214ee"

        /** 回听列出最近几天播完的节目。 */
        const val REPLAY_DAYS = 7

        private const val BATCH_SIZE = 6
        private const val DAY_MS = 86_400_000L
        private const val BEIJING_ZONE = "GMT+8"
        private const val HEX = "0123456789ABCDEF"

        private val whitespace = Regex("\\s+")

        /** 地区列表（名称 → 省份代码），取自云听公开的省份接口；`央广` 是代码 0。 */
        val PROVINCES: Map<String, Int> = linkedMapOf(
            "央广" to 0,
            "安徽" to 340000,
            "北京" to 110000,
            "重庆" to 500000,
            "福建" to 350000,
            "甘肃" to 620000,
            "广东" to 440000,
            "广西" to 450000,
            "贵州" to 520000,
            "海南" to 460000,
            "河北" to 130000,
            "河南" to 410000,
            "黑龙江" to 230000,
            "湖北" to 420000,
            "湖南" to 430000,
            "吉林" to 220000,
            "江苏" to 320000,
            "江西" to 360000,
            "辽宁" to 210000,
            "内蒙古" to 150000,
            "宁夏" to 640000,
            "青海" to 630000,
            "山东" to 370000,
            "山西" to 140000,
            "陕西" to 610000,
            "上海" to 310000,
            "四川" to 510000,
            "西藏" to 540000,
            "新疆" to 650000,
            "新疆兵团" to 660000,
            "云南" to 530000,
            "浙江" to 330000,
        )

        private val liveKeys = listOf(
            "mp3PlayUrlHigh",
            "playUrlMulti",
            "mp3PlayUrlLow",
            "playUrlLow",
        )

        internal fun asText(value: Any?): String =
            if (value == null || value == JSONObject.NULL) "" else value.toString().trim()

        /** Dart 的 `asInt`：用 Long 承载毫秒时间戳，避免 32 位溢出。 */
        internal fun asLong(value: Any?): Long = when (value) {
            is Long -> value
            is Int -> value.toLong()
            is Short -> value.toLong()
            is Byte -> value.toLong()
            is Number -> value.toLong()
            is String -> value.trim().toLongOrNull() ?: 0L
            null, JSONObject.NULL -> 0L
            else -> value.toString().trim().toLongOrNull() ?: 0L
        }

        /** 带签名的接口调用所需的 MD5（大写）签名，纯函数便于单测。 */
        internal fun buildSign(
            params: Map<String, String>,
            timestamp: String,
            key: String = SIGN_KEY,
        ): String {
            val pairs = params.entries.map { "${it.key}=${it.value}" }.sorted()
            val signSource = (pairs + listOf("timestamp=$timestamp", "key=$key")).joinToString("&")
            return md5HexUpper(signSource)
        }

        internal fun buildSignedUrl(
            path: String,
            params: Map<String, String>,
            timestamp: String,
        ): String {
            val pairs = params.entries.map { "${it.key}=${it.value}" }.sorted()
            return API + path + "?" + (pairs + "timestamp=$timestamp").joinToString("&")
        }

        internal fun md5HexUpper(text: String): String {
            val digest = MessageDigest.getInstance("MD5").digest(text.toByteArray(Charsets.UTF_8))
            val builder = StringBuilder(digest.size * 2)
            for (byte in digest) {
                val value = byte.toInt() and 0xFF
                builder.append(HEX[value ushr 4]).append(HEX[value and 0x0F])
            }
            return builder.toString()
        }

        internal fun provinceName(code: Int): String {
            for ((name, value) in PROVINCES) {
                if (value == code) return name
            }
            return "广播"
        }

        internal fun bookFromStation(station: JSONObject, provinceCode: Int): Book {
            val contentId = asText(station.opt("contentId"))
            val title = asText(station.opt("title"))
            if (contentId.isEmpty() || title.isEmpty()) {
                throw Exception("云听返回的电台数据不完整")
            }
            return Book.create(
                sourceId = ID,
                rawId = contentId,
                title = title,
                author = "广播电台",
                coverUrl = asText(station.opt("image")),
                description = asText(station.opt("subtitle")),
                sourceUrl = "https://www.radio.cn/",
                category = provinceName(provinceCode),
                chapters = listOf(liveChapter(contentId)),
                extra = linkedMapOf("provinceCode" to provinceCode),
            )
        }

        internal fun liveChapter(contentId: String): Chapter = Chapter(
            id = "$contentId:live",
            title = "直播",
            url = "cnradio-live:$contentId",
            extra = linkedMapOf("live" to true),
        )

        internal fun parseSearchWords(keyword: String): List<String> =
            keyword.lowercase().split(whitespace).filter { it.isNotEmpty() }

        /** 本地按书名匹配：所有词都要命中，最多 60 条。 */
        internal fun filterStations(all: List<Book>, words: List<String>): List<Book> {
            if (words.isEmpty()) return emptyList()
            return all.filter { book ->
                val title = book.title.lowercase()
                words.all { title.contains(it) }
            }.take(60)
        }

        private fun beijingCalendar(epochMillis: Long): Calendar {
            val calendar = Calendar.getInstance(TimeZone.getTimeZone(BEIJING_ZONE), Locale.US)
            calendar.timeInMillis = epochMillis
            return calendar
        }

        /** 北京时间 `yyyy-MM-dd`。 */
        internal fun dayString(epochMillis: Long): String {
            val calendar = beijingCalendar(epochMillis)
            return String.format(
                Locale.US,
                "%04d-%02d-%02d",
                calendar.get(Calendar.YEAR),
                calendar.get(Calendar.MONTH) + 1,
                calendar.get(Calendar.DAY_OF_MONTH),
            )
        }

        /** 节目时间按北京时间展示，不跟随设备时区。 */
        internal fun titleOf(program: JSONObject): String {
            val start = asLong(program.opt("startTime"))
            if (start <= 0) return asText(program.opt("programName"))
            val calendar = beijingCalendar(start * 1000L)
            val name = asText(program.opt("programName"))
            return "${calendar.get(Calendar.MONTH) + 1}月${calendar.get(Calendar.DAY_OF_MONTH)}日 " +
                String.format(
                    Locale.US,
                    "%02d:%02d",
                    calendar.get(Calendar.HOUR_OF_DAY),
                    calendar.get(Calendar.MINUTE),
                ) + " $name"
        }

        internal fun playUrlOf(program: JSONObject): String {
            val high = asText(program.opt("playUrlHigh"))
            return if (high.isEmpty()) asText(program.opt("playUrlLow")) else high
        }

        /**
         * 把某一天的节目 JSON 过滤、排序后转成回听章节：
         * 有地址、`enableStatus != 0` 且已播完（endTime <= now），按 startTime 升序；
         * 已出现过的 id（`seen`）跳过。
         *
         * @param nowSeconds 当前 Unix 时间（秒），与节目的 `endTime` 单位一致。
         */
        internal fun replayChaptersForDay(
            programs: List<JSONObject>,
            date: String,
            nowSeconds: Long,
            seen: MutableSet<String>,
        ): List<Chapter> {
            val playable = programs
                .filter { program ->
                    playUrlOf(program).isNotEmpty() &&
                        asLong(program.opt("enableStatus")) != 0L &&
                        asLong(program.opt("endTime")) <= nowSeconds
                }
                .sortedBy { asLong(it.opt("startTime")) }
            val chapters = ArrayList<Chapter>()
            for (program in playable) {
                val chapterId = asText(program.opt("id"))
                if (chapterId.isEmpty() || !seen.add(chapterId)) continue
                val start = asLong(program.opt("startTime"))
                val end = asLong(program.opt("endTime"))
                chapters.add(
                    Chapter(
                        id = chapterId,
                        title = titleOf(program),
                        url = playUrlOf(program),
                        // start/end 是秒，时长统一换算成毫秒（Dart 原版直接 end - start 当毫秒，少 1000 倍）。
                        durationMs = if (end > start) (end - start) * 1000L else null,
                        extra = linkedMapOf(
                            "live" to false,
                            "broadcastDate" to date,
                            "startTime" to start,
                        ),
                    ),
                )
            }
            return chapters
        }

        /** 直播源优先级与会话 Dart 一致；只接受 http(s) 开头的地址。 */
        internal fun liveUrlOf(station: JSONObject): String? {
            for (key in liveKeys) {
                val url = asText(station.opt(key))
                if (url.startsWith("http")) return url
            }
            return null
        }
    }
}
