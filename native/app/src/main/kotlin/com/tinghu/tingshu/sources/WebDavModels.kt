package com.tinghu.tingshu.sources

import java.io.ByteArrayOutputStream
import java.net.URI

/** PROPFIND 响应中的一条资源记录（对应 Dart 版 `WebDavEntry`）。 */
data class WebDavEntry(
    val uri: URI,
    val displayName: String,
    val contentLength: String,
    val lastModified: String,
    val isCollection: Boolean,
)

/**
 * WebDAV URI 和路径处理（Dart 版 `WebDavPath` 的移植）。
 * 与 Dart `Uri.path` 一致，所有路径比较都使用编码后的 URI path（`URI.rawPath`），显示时才解码。
 */
object WebDavPath {
    private const val HEX = "0123456789ABCDEF"

    /** 去掉末尾所有 `/`。 */
    fun normalize(path: String): String {
        var value = path
        while (value.endsWith("/")) value = value.substring(0, value.length - 1)
        return value
    }

    /** 保证 URI 的 path 以 `/` 结尾（保留 query / fragment 原样）。 */
    fun asDirectory(uri: URI): URI {
        val rawPath = uri.rawPath ?: ""
        if (rawPath.isEmpty() || rawPath.endsWith("/")) return uri
        val builder = StringBuilder()
        uri.scheme?.let { builder.append(it).append(':') }
        uri.rawAuthority?.let { builder.append("//").append(it) }
        builder.append(rawPath).append('/')
        uri.rawQuery?.let { builder.append('?').append(it) }
        uri.rawFragment?.let { builder.append('#').append(it) }
        return URI(builder.toString())
    }

    /** 把账号根目录拼到 WebDAV 服务地址下；前导斜杠不会跳到站点根目录。 */
    fun resolveRoot(base: URI, rootPath: String): URI {
        val rootBase = asDirectory(base)
        val relative = rootPath.trim().split('/').filter { it.isNotEmpty() }.joinToString("/")
        if (relative.isEmpty()) return rootBase
        return asDirectory(resolve(rootBase, "$relative/"))
    }

    /** 返回 entry 相对 base 的片段（编码态，未解码）；越出账号根目录时返回 null。 */
    fun relativeSegments(base: URI, entry: URI): List<String>? {
        if (base.scheme?.lowercase() != entry.scheme?.lowercase()) return null
        if (base.host?.lowercase() != entry.host?.lowercase()) return null
        if (effectivePort(base) != effectivePort(entry)) return null
        val basePath = normalize(base.rawPath ?: "")
        val entryPath = normalize(entry.rawPath ?: "")
        if (entryPath == basePath) return emptyList()
        val prefix = if (basePath.isEmpty()) "/" else "$basePath/"
        if (!entryPath.startsWith(prefix)) return null
        return entryPath.substring(prefix.length).split('/').filter { it.isNotEmpty() }
    }

    /** 资源键：小写 scheme/host、显式端口、去掉末尾 `/` 的编码 path。 */
    fun resourceKey(uri: URI): String {
        val port = if (hasExplicitPort(uri)) ":${uri.port}" else ""
        return "${uri.scheme?.lowercase() ?: ""}://${uri.host?.lowercase() ?: ""}$port" +
            normalize(uri.rawPath ?: "")
    }

    /** 对单个 path 片段做 percent-decoding（`+` 不转空格）；非法转义时原样返回。 */
    fun decodeSegment(value: String): String {
        if (!value.contains('%')) return value
        return try {
            percentDecode(value)
        } catch (_: IllegalArgumentException) {
            value
        }
    }

    /** 宽容解析 WebDAV 地址（与 Dart `Uri.parse` 一样容忍空格 / 中文）。 */
    fun parse(value: String): URI {
        val text = value.trim()
        return try {
            URI(encodeReference(text))
        } catch (e: Exception) {
            throw IllegalArgumentException("无效的 WebDAV 地址：$value", e)
        }
    }

    /** `base.resolve(href)` 的宽容版：href 含未编码空格 / 中文时先做 percent-encoding。 */
    fun resolve(base: URI, reference: String): URI {
        return try {
            base.resolve(reference)
        } catch (_: IllegalArgumentException) {
            base.resolve(encodeReference(reference))
        }
    }

    /** 把 URI 引用里不允许出现的字符（空格、非 ASCII、`"<>\\^`{|}` 等）编码，保留已有 `%XX`。 */
    fun encodeReference(value: String): String {
        val builder = StringBuilder(value.length + 8)
        var i = 0
        while (i < value.length) {
            val ch = value[i]
            when {
                ch == '%' -> {
                    val isEscaped = i + 2 < value.length && isHex(value[i + 1]) && isHex(value[i + 2])
                    if (isEscaped) {
                        builder.append(ch)
                        i++
                    } else {
                        builder.append("%25")
                        i++
                    }
                }
                ch.code in 0x21..0x7E && ch !in "\"<>\\^`{|}" -> {
                    builder.append(ch)
                    i++
                }
                else -> {
                    val end = if (Character.isHighSurrogate(ch) && i + 1 < value.length) i + 2 else i + 1
                    appendPercentEncoded(builder, value.substring(i, end))
                    i = end
                }
            }
        }
        return builder.toString()
    }

    private fun appendPercentEncoded(builder: StringBuilder, text: String) {
        for (byte in text.toByteArray(Charsets.UTF_8)) {
            val value = byte.toInt() and 0xFF
            builder.append('%').append(HEX[value shr 4]).append(HEX[value and 0x0F])
        }
    }

    private fun isHex(ch: Char): Boolean =
        ch in '0'..'9' || ch in 'a'..'f' || ch in 'A'..'F'

    private fun percentDecode(value: String): String {
        val result = StringBuilder(value.length)
        val bytes = ByteArrayOutputStream()
        fun flushBytes() {
            if (bytes.size() > 0) {
                result.append(String(bytes.toByteArray(), Charsets.UTF_8))
                bytes.reset()
            }
        }
        var i = 0
        while (i < value.length) {
            val ch = value[i]
            if (ch == '%') {
                if (i + 2 >= value.length) throw IllegalArgumentException("不完整的 percent-encoding")
                val hi = Character.digit(value[i + 1], 16)
                val lo = Character.digit(value[i + 2], 16)
                if (hi < 0 || lo < 0) throw IllegalArgumentException("非法的 percent-encoding")
                bytes.write((hi shl 4) or lo)
                i += 3
            } else {
                flushBytes()
                result.append(ch)
                i++
            }
        }
        flushBytes()
        return result.toString()
    }

    private fun hasExplicitPort(uri: URI): Boolean = uri.port != -1

    private fun effectivePort(uri: URI): Int {
        val port = uri.port
        if (port != -1) return port
        return when (uri.scheme?.lowercase()) {
            "http" -> 80
            "https" -> 443
            else -> -1
        }
    }
}

/** 可复用的 WebDAV XML（PROPFIND multistatus）解析器，不依赖账号或 UI 状态。 */
object WebDavXml {
    /**
     * 解析 207/200 响应体。单个 `<response>` 损坏时跳过，不影响同目录中的其他资源。
     * XML 整体无法解析时抛出带中文说明的异常（对应 Dart `WebDavXml.parse`）。
     */
    fun parse(body: String, base: URI): List<WebDavEntry> {
        val document = try {
            PodcastXml.parse(body)
        } catch (e: PodcastXmlException) {
            throw Exception("WebDAV 返回的 XML 无法解析：${e.message ?: ""}")
        }
        val root = document.documentElement ?: return emptyList()
        val entries = ArrayList<WebDavEntry>()
        for (node in PodcastXml.selfAndDescendants(root)) {
            if (PodcastXml.localName(node) != "response") continue
            try {
                val href = PodcastXml.firstDescendantText(node, "href")
                if (href.isEmpty()) continue
                // href 已是合法 URI 引用，不能先 decodeFull，否则 # ? % 会被误解析。
                val uri = WebDavPath.resolve(base, href)
                val isCollection = href.endsWith("/") ||
                    PodcastXml.descendants(node).any { PodcastXml.localName(it) == "collection" }
                entries.add(
                    WebDavEntry(
                        uri = uri,
                        displayName = PodcastXml.firstDescendantText(node, "displayname"),
                        contentLength = PodcastXml.firstDescendantText(node, "getcontentlength"),
                        lastModified = PodcastXml.firstDescendantText(node, "getlastmodified"),
                        isCollection = isCollection,
                    ),
                )
            } catch (_: Exception) {
                // 单条响应损坏时跳过，不影响同目录中的其他资源。
            }
        }
        return entries
    }
}
