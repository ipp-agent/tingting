package com.tinghu.tingshu.core

/**
 * 文本 / 时长 / URL 工具（Dart 版 `lib/services/text_utils.dart` 的 Kotlin 移植）。
 * 纯函数，全部可在 JVM 单测里验证。
 */
object TextUtils {
    private val urlPattern = Regex("""https?://[^\s<>"】）)]+""")
    private val trailingUrlPunctuation =
        Regex("""[。，、；：！？,.;:!?)\]}>】）》」』'"`]+$""")
    private val tagPattern = Regex("<[^>]+>")
    private val whitespacePattern = Regex("\\s+")
    private val entityPattern = Regex(
        """&#(?:[xX]([0-9a-fA-F]+)|([0-9]+));""" +
            """|&(amp|lt|gt|quot|apos|nbsp|hellip|mdash|ndash|copy|reg|trade|""" +
            """times|divide|laquo|raquo|middot|rsquo|lsquo|ldquo|rdquo|bull|deg);""",
    )

    private val namedEntities = mapOf(
        "amp" to "&", "lt" to "<", "gt" to ">", "quot" to "\"", "apos" to "'",
        "nbsp" to " ", "hellip" to "…", "mdash" to "—", "ndash" to "–",
        "copy" to "©", "reg" to "®", "trade" to "™", "times" to "×",
        "divide" to "÷", "laquo" to "«", "raquo" to "»", "middot" to "·",
        "rsquo" to "’", "lsquo" to "‘", "ldquo" to "“", "rdquo" to "”",
        "bull" to "•", "deg" to "°",
    )

    /** 从分享文案里抽取第一个 http(s) 链接，并做 host 非空校验。 */
    fun extractUrl(text: String): String? {
        val match = urlPattern.find(text) ?: return null
        var value = match.value.replace(trailingUrlPunctuation, "")
        if (value.isEmpty()) return null
        val uri = try {
            java.net.URI(value)
        } catch (_: Throwable) {
            return null
        }
        val scheme = uri.scheme?.lowercase() ?: return null
        if (scheme != "http" && scheme != "https") return null
        if (uri.host.isNullOrEmpty()) return null
        return value
    }

    private val mediaExtension = Regex("\\.(?:mp3|m4a|aac|wma|ogg|oga|flac|opus|wav|mp4)$", RegexOption.IGNORE_CASE)

    private val chineseDigits = mapOf(
        '零' to 0, '〇' to 0, '一' to 1, '二' to 2, '两' to 2, '三' to 3, '四' to 4,
        '五' to 5, '六' to 6, '七' to 7, '八' to 8, '九' to 9,
    )
    private val chineseUnits = mapOf('十' to 10, '百' to 100, '千' to 1000, '万' to 10000, '亿' to 100000000)

    private data class NumberToken(val value: Int, val end: Int)

    /** 自然排序：支持阿拉伯/全角/中文数字及「上中下」分集，忽略大小写和音频后缀。 */
    fun naturalCompare(a: String, b: String): Int {
        val left = a.lowercase().replace(mediaExtension, "")
        val right = b.lowercase().replace(mediaExtension, "")
        var i = 0
        var j = 0
        while (i < left.length && j < right.length) {
            val ln = numberAt(left, i)
            val rn = numberAt(right, j)
            if (ln != null && rn != null) {
                val c = ln.value.compareTo(rn.value)
                if (c != 0) return c
                i = ln.end
                j = rn.end
                continue
            }
            val lp = partNumberAt(left, i)
            val rp = partNumberAt(right, j)
            if (lp != null && rp != null) {
                val c = lp.compareTo(rp)
                if (c != 0) return c
                i++
                j++
                continue
            }
            val lc = left[i]
            val rc = right[j]
            if (lc != rc) return lc.code.compareTo(rc.code)
            i++
            j++
        }
        val remaining = (left.length - i).compareTo(right.length - j)
        return if (remaining != 0) remaining else a.compareTo(b)
    }

    private fun numberAt(value: String, start: Int): NumberToken? {
        val first = value[start]
        if (isAsciiDigit(first.code) || isFullwidthDigit(first)) {
            var end = start
            var number = 0L
            while (end < value.length) {
                val d = arabicDigit(value[end]) ?: break
                number = number * 10 + d
                end++
            }
            return NumberToken(number.toInt(), end)
        }
        if (!chineseDigits.containsKey(first)) return null
        var end = start
        var hasUnit = false
        while (end < value.length) {
            val ch = value[end]
            if (chineseDigits.containsKey(ch)) {
                end++
            } else if (chineseUnits.containsKey(ch)) {
                hasUnit = true
                end++
            } else {
                break
            }
        }
        val raw = value.substring(start, end)
        if (!hasUnit) {
            var digits = 0
            for (ch in raw) digits = digits * 10 + chineseDigits.getValue(ch)
            return NumberToken(digits, end)
        }
        var total = 0
        var section = 0
        var number = 0
        for (ch in raw) {
            val digit = chineseDigits[ch]
            if (digit != null) {
                number = digit
                continue
            }
            val unit = chineseUnits.getValue(ch)
            if (unit < 10000) {
                section += (if (number == 0) 1 else number) * unit
            } else {
                total += (section + number) * unit
                section = 0
            }
            number = 0
        }
        return NumberToken(total + section + number, end)
    }

    private val partBoundary = Regex("[\\s\\-_—–（）()【】\\[\\]集部卷册季]")

    private fun partNumberAt(value: String, index: Int): Int? {
        val rank = when (value[index]) {
            '上' -> 1
            '中' -> 2
            '下' -> 3
            else -> return null
        }
        val next = if (index + 1 < value.length) value[index + 1] else null
        if (next != null && !partBoundary.containsMatchIn(next.toString())) return null
        return rank
    }

    private fun arabicDigit(ch: Char): Int? {
        if (isAsciiDigit(ch.code)) return ch.code - 0x30
        if (isFullwidthDigit(ch)) return ch.code - 0xFF10
        return null
    }

    private fun isAsciiDigit(code: Int) = code in 0x30..0x39
    private fun isFullwidthDigit(ch: Char) = ch.code in 0xFF10..0xFF19

    fun stripHtml(input: String): String {
        if (input.isEmpty()) return ""
        val decoded = entityPattern.replace(input) { match ->
            val named = match.groupValues[3]
            if (named.isNotEmpty()) {
                return@replace namedEntities[named] ?: match.value
            }
            val hex = match.groupValues[1]
            val decimal = match.groupValues[2]
            val raw = if (hex.isNotEmpty()) hex else decimal
            if (raw.isEmpty()) return@replace match.value
            val code = raw.toIntOrNull(if (hex.isNotEmpty()) 16 else 10)
            if (code == null || code <= 0 || code > 0x10FFFF) return@replace match.value
            if (code in 0xD800..0xDFFF) return@replace match.value
            String(Character.toChars(code))
        }
        return decoded.replace(tagPattern, "").replace(whitespacePattern, " ").trim()
    }

    fun fixUrl(value: String): String {
        val url = value.trim()
        return if (url.startsWith("//")) "https:$url" else url
    }

    /** 毫秒时长 → `mm:ss` / `hh:mm:ss`（null 或负数返回空串）。 */
    fun formatDuration(durationMs: Long?): String {
        if (durationMs == null || durationMs < 0) return ""
        val totalSeconds = durationMs / 1000
        val hours = totalSeconds / 3600
        val minutes = (totalSeconds % 3600) / 60
        val seconds = totalSeconds % 60
        return if (hours > 0) {
            "%02d:%02d:%02d".format(hours, minutes, seconds)
        } else {
            "%02d:%02d".format(minutes, seconds)
        }
    }

    /** `mm:ss` / `hh:mm:ss` → 毫秒；解析失败返回 null。 */
    fun parseDuration(value: String): Long? {
        val parts = value.trim().split(':')
        if (parts.isEmpty() || parts.size > 3) return null
        var total = 0L
        for (part in parts) {
            val seconds = part.trim().toLongOrNull() ?: return null
            total = total * 60 + seconds
        }
        return total * 1000
    }
}
