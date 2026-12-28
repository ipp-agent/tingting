package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.TextUtils
import kotlinx.coroutines.CancellationException
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/**
 * 央视直播（tv.cctv.com/live）：每个频道是一本书，书里只有一集「直播」。
 *
 * 只播央视网页播放器给出的纯音频 HLS 轨（取流接口 JSON 里的
 * `hls_url.hls6`），不下载视频画面。版权原因不让播时接口返回
 * `play == "0"`，此时把央视给的提示原样抛给用户。
 *
 * 对应 Dart 版 `lib/sources/cctv_source.dart`。
 */
class CctvSource(
    private val httpClient: AppHttpClient = AppHttpClient.shared,
) : ContentSource {
    override val id: String get() = ID
    override val name: String get() = NAME
    override val description: String
        get() = "央视各频道的电视直播，只播声音（纯音频流）。部分时段因版权限制不能播放。"
    override val group: String get() = "电台直播"
    override val supportsSearch: Boolean get() = true
    override val supportsCatalog: Boolean get() = true
    override val supportsImport: Boolean get() = false
    override val categories: List<String> get() = listOf("央视频道")

    /** 节目单只是附加信息：取不到时返回 null，频道列表照常可用。 */
    private suspend fun guide(codes: List<String>): JSONObject? {
        if (codes.isEmpty()) return null
        val day = beijingDay(System.currentTimeMillis())
        val url = "$EPG_API?serviceId=shiyi&d=$day&c=${codes.joinToString(",")}"
        return try {
            httpClient.getJson(url, mapOf("Referer" to SITE))
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    override suspend fun catalog(category: String, page: Int): List<Book> {
        val codes = CHANNELS.map { it.first }
        val guide = guide(codes)
        return codes.map { code -> bookFor(code, entryOf(guide, code)) }
    }

    override suspend fun search(keyword: String, page: Int): List<Book> {
        val codes = matchChannels(keyword, page)
        if (codes.isEmpty()) return emptyList()
        val guide = guide(codes)
        return codes.map { code -> bookFor(code, entryOf(guide, code)) }
    }

    override suspend fun detail(book: Book): Book {
        val code = codeOf(book, null)
        val guide = guide(listOf(code))
        return book.copyWith(
            description = describe(entryOf(guide, code), System.currentTimeMillis() / 1000),
            chapters = listOf(liveChapter(code)),
        )
    }

    override suspend fun resolve(book: Book, chapter: Chapter): Playable {
        val code = codeOf(book, chapter)
        val url = "$LIVE_API?channel=$CHANNEL_PREFIX$code&client=html5"
        val text = httpClient.getText(url, mapOf("Referer" to SITE))
        val data = payload(text)
        return playableFrom(data)
    }

    companion object {
        const val ID = "cctv_live"
        const val NAME = "央视直播"

        /** 央视直播页。 */
        const val SITE = "https://tv.cctv.com/live/"

        /** 网页播放器取流接口：返回一段脚本，`html5VideoData` 里包着 JSON。 */
        const val LIVE_API = "https://vdn.live.cntv.cn/api2/liveHtml5.do"

        /** 央视公开节目单接口，`serviceId=shiyi` 是网页版使用的固定值。 */
        const val EPG_API = "https://api.cntv.cn/epg/epginfo3"

        /** 取流接口的频道参数格式（频道编号拼在后面，如 `pa://cctv_p2p_hdcctv1`）。 */
        const val CHANNEL_PREFIX = "pa://cctv_p2p_hd"

        private const val BEIJING_ZONE = "GMT+8"

        /** 频道编号与名称，与央视直播页上的频道列表一致。 */
        val CHANNELS: List<Pair<String, String>> = listOf(
            "cctv1" to "CCTV-1 综合",
            "cctv2" to "CCTV-2 财经",
            "cctv3" to "CCTV-3 综艺",
            "cctv4" to "CCTV-4 中文国际（亚）",
            "cctveurope" to "CCTV-4 中文国际（欧）",
            "cctvamerica" to "CCTV-4 中文国际（美）",
            "cctv5" to "CCTV-5 体育",
            "cctv5plus" to "CCTV-5+ 体育赛事",
            "cctv6" to "CCTV-6 电影",
            "cctv7" to "CCTV-7 国防军事",
            "cctv8" to "CCTV-8 电视剧",
            "cctvjilu" to "CCTV-9 纪录",
            "cctv10" to "CCTV-10 科教",
            "cctv11" to "CCTV-11 戏曲",
            "cctv12" to "CCTV-12 社会与法",
            "cctv13" to "CCTV-13 新闻",
            "cctvchild" to "CCTV-14 少儿",
            "cctv15" to "CCTV-15 音乐",
            "cctv16" to "CCTV-16 奥林匹克",
            "cctv17" to "CCTV-17 农业农村",
        )

        private val whitespace = Regex("\\s+")
        private val liveCodePattern = Regex("^cctv-live:([a-z0-9]+)$")
        private val payloadPattern = Regex("html5VideoData\\s*=\\s*'([\\s\\S]*?)';")

        /** Dart 的 `'${value ?? ''}'`：JSON null / 缺失都当空串。 */
        internal fun text(value: Any?): String =
            if (value == null || value == JSONObject.NULL) "" else value.toString()

        /** Dart 的 `int.tryParse('$value') ?? 0`，用 Long 避免毫秒时间戳溢出。 */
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

        /** 按频道编号取名称，编号不认识时抛异常而不是静默返回空书。 */
        internal fun channelOf(code: String): Pair<String, String> {
            for (channel in CHANNELS) {
                if (channel.first == code) return channel
            }
            throw Exception("没有这个央视频道：$code")
        }

        internal fun liveChapter(code: String): Chapter = Chapter(
            id = "cctv-live:$code",
            title = "直播",
            url = "cctv-live:$code",
            extra = linkedMapOf("live" to true, "channel" to code),
        )

        internal fun bookFor(code: String, entry: JSONObject?): Book {
            val (channelCode, channelName) = channelOf(code)
            val now = text(entry?.opt("isLive")).trim()
            return Book.create(
                sourceId = ID,
                rawId = channelCode,
                title = channelName,
                author = "央视",
                coverUrl = "",
                description = if (now.isEmpty()) "电视直播（纯音频）" else "正在播：$now",
                sourceUrl = "$SITE$channelCode",
                category = "央视频道",
                chapters = listOf(liveChapter(channelCode)),
                extra = linkedMapOf("channel" to channelCode),
            )
        }

        /** 频道编号：优先取书籍 extra，其次从章节 extra / 章节 id 里解析。 */
        internal fun codeOf(book: Book, chapter: Chapter?): String {
            val fromExtra = book.extra["channel"]?.toString() ?: ""
            if (fromExtra.isNotEmpty()) return fromExtra
            val raw = chapter?.extra?.get("channel")?.toString() ?: ""
            if (raw.isNotEmpty()) return raw
            val url = chapter?.url ?: ""
            val match = liveCodePattern.find(url)
            if (match != null) return match.groupValues[1]
            throw Exception("无法识别的央视频道：${book.title}")
        }

        private fun beijingCalendar(epochMillis: Long): Calendar {
            val calendar = Calendar.getInstance(TimeZone.getTimeZone(BEIJING_ZONE), Locale.US)
            calendar.timeInMillis = epochMillis
            return calendar
        }

        /** 当天日期（北京时间 `yyyyMMdd`），节目单按北京时间排。 */
        internal fun beijingDay(epochMillis: Long): String {
            val calendar = beijingCalendar(epochMillis)
            return String.format(
                Locale.US,
                "%04d%02d%02d",
                calendar.get(Calendar.YEAR),
                calendar.get(Calendar.MONTH) + 1,
                calendar.get(Calendar.DAY_OF_MONTH),
            )
        }

        /** 秒级时间戳转北京时间 `HH:mm`。 */
        internal fun beijingHm(seconds: Long): String {
            if (seconds <= 0) return ""
            val calendar = beijingCalendar(seconds * 1000L)
            return String.format(
                Locale.US,
                "%02d:%02d",
                calendar.get(Calendar.HOUR_OF_DAY),
                calendar.get(Calendar.MINUTE),
            )
        }

        internal fun entryOf(guide: JSONObject?, code: String): JSONObject? =
            guide?.optJSONObject(code)

        internal fun describe(entry: JSONObject?, nowSeconds: Long): String {
            if (entry == null) return "电视直播（纯音频）。节目单暂时取不到。"
            val buffer = StringBuilder()
            val current = text(entry.opt("isLive")).trim()
            if (current.isNotEmpty()) buffer.append("正在播：").append(current).append('\n')
            val programs = entry.opt("program")
            if (programs is JSONArray && programs.length() > 0) {
                buffer.append("今天的节目（北京时间）：").append('\n')
                for (index in 0 until programs.length()) {
                    val item = programs.opt(index) as? JSONObject ?: continue
                    val start = asLong(item.opt("st"))
                    val end = asLong(item.opt("et"))
                    val on = start <= nowSeconds && nowSeconds < end
                    buffer.append(if (on) "▶" else " ").append(' ')
                        .append(beijingHm(start)).append(' ')
                        .append(text(item.opt("t"))).append('\n')
                }
            }
            val result = buffer.toString().trim()
            return if (result.isEmpty()) "电视直播（纯音频）。" else result
        }

        /** 在固定频道表里按名字 / 编号找；空关键字或 page > 1 返回空。 */
        internal fun matchChannels(keyword: String, page: Int): List<String> {
            val query = keyword.replace(whitespace, "").lowercase()
            if (query.isEmpty()) return emptyList()
            val codes = ArrayList<String>()
            for ((code, name) in CHANNELS) {
                val flat = name.replace(whitespace, "").lowercase()
                if (flat.contains(query) || code.contains(query) || flat.contains("cctv-$query")) {
                    codes.add(code)
                }
            }
            if (codes.isEmpty() || page > 1) return emptyList()
            return codes
        }

        /**
         * 取流接口返回 `var html5VideoData = '{...}';getHtml5VideoData(...)`，
         * 也可能直接是 JSON，两种都接受。
         */
        internal fun payload(text: String): JSONObject {
            val raw = (payloadPattern.find(text)?.groupValues?.get(1) ?: text)
                .replace("\uFEFF", "")
                .trim()
            return try {
                JSONObject(raw)
            } catch (_: Exception) {
                throw Exception("央视直播接口返回了无法识别的数据")
            }
        }

        internal fun playableFrom(data: JSONObject): Playable {
            if (text(data.opt("play")) == "0") {
                val tip = text(data.opt("tip_msg")).trim()
                throw Exception(if (tip.isEmpty()) "央视这个时段暂不提供该频道的直播" else tip)
            }
            val hls = data.opt("hls_url")
            val rawStream = if (hls is JSONObject) text(hls.opt("hls6")) else ""
            val stream = TextUtils.fixUrl(rawStream)
            val parsed = try {
                java.net.URI(stream)
            } catch (_: Exception) {
                null
            }
            val scheme = parsed?.scheme?.lowercase()
            if (parsed == null || (scheme != "http" && scheme != "https")) {
                throw Exception("央视没有给出这个频道的音频流")
            }
            return Playable(
                kind = PlayableKind.audio,
                url = stream,
                headers = linkedMapOf("X-Media-Type" to "hls", "Referer" to SITE),
                mimeType = "application/vnd.apple.mpegurl",
                live = true,
            )
        }
    }
}
