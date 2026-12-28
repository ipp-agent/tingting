package com.tinghu.tingshu.core

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import okhttp3.Call
import okhttp3.Headers
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.nio.charset.Charset
import java.util.concurrent.TimeUnit

/** 一次 HTTP 响应；正文保留原始字节，由 AppHttpClient.decodeBody 按字符集解码。 */
class HttpResp(
    val code: Int,
    val bodyBytes: ByteArray,
    val contentType: String?,
    val headers: Headers,
) {
    val isSuccessful: Boolean get() = code in 200..299

    fun text(client: AppHttpClient = AppHttpClient.shared): String =
        client.decodeBody(bodyBytes, contentType)
}

/**
 * 统一的 HTTP 访问层（Dart 版 `lib/services/http_client.dart` 的 Kotlin 移植）：
 * 浏览器 UA、超时、5xx/网络异常重试、字符集探测解码。
 */
class AppHttpClient(
    private val client: OkHttpClient = defaultClient(),
    private val maxAttempts: Int = 3,
) {
    companion object {
        const val USER_AGENT =
            "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36"

        val shared: AppHttpClient by lazy { AppHttpClient() }

        private fun defaultClient(): OkHttpClient = OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(25, TimeUnit.SECONDS)
            .writeTimeout(25, TimeUnit.SECONDS)
            .followRedirects(true)
            .followSslRedirects(true)
            .retryOnConnectionFailure(true)
            .build()

        private val charsetPattern = Regex("charset\\s*=\\s*\"?([\\w-]+)", RegexOption.IGNORE_CASE)
        private val xmlEncodingPattern =
            Regex("<\\?xml[^>]*encoding\\s*=\\s*[\"']([\\w-]+)", RegexOption.IGNORE_CASE)
        private val metaCharsetPattern =
            Regex("<meta[^>]*charset\\s*=\\s*[\"']?([\\w-]+)", RegexOption.IGNORE_CASE)

        fun charsetFromContentType(contentType: String?): String? =
            contentType?.let { charsetPattern.find(it)?.groupValues?.get(1) }

        /** 从文档前 2KB 里找 `encoding="gbk"` / `<meta charset="gbk">` 声明。 */
        fun charsetFromMarkup(bytes: ByteArray): String? {
            val limit = minOf(bytes.size, 2048)
            val head = String(bytes, 0, limit, Charsets.ISO_8859_1)
            return xmlEncodingPattern.find(head)?.groupValues?.get(1)
                ?: metaCharsetPattern.find(head)?.groupValues?.get(1)
        }

        private fun bomCharset(bytes: ByteArray): String? {
            if (bytes.size >= 3 && bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()) {
                return "utf-8"
            }
            if (bytes.size >= 2 && bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte()) return "utf-16le"
            if (bytes.size >= 2 && bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte()) return "utf-16be"
            return null
        }

        private fun normalizeCharset(charset: String): String = when (charset.trim().lowercase()) {
            "gb2312", "gbk", "gb18030", "x-gbk" -> "gbk"
            "utf8" -> "utf-8"
            "big5", "big5-hkscs" -> "big5"
            else -> charset.trim().lowercase()
        }

        internal fun charsetCandidates(bytes: ByteArray, contentType: String?): List<String> {
            val candidates = LinkedHashSet<String>()
            bomCharset(bytes)?.let { candidates.add(it) }
            charsetFromContentType(contentType)?.let { candidates.add(it) }
            charsetFromMarkup(bytes)?.let { candidates.add(it) }
            candidates.add("utf-8")
            return candidates.toList()
        }
    }

    fun headers(extraHeaders: Map<String, String> = emptyMap()): Map<String, String> {
        val result = LinkedHashMap<String, String>()
        result["User-Agent"] = USER_AGENT
        result["Accept"] = "application/json, text/plain, */*"
        result.putAll(extraHeaders)
        return result
    }

    suspend fun get(
        url: String,
        extraHeaders: Map<String, String> = emptyMap(),
        timeoutMs: Long = 20_000,
    ): HttpResp = request("GET", url, extraHeaders = extraHeaders, timeoutMs = timeoutMs)

    suspend fun post(
        url: String,
        body: String = "",
        extraHeaders: Map<String, String> = emptyMap(),
        timeoutMs: Long = 20_000,
    ): HttpResp = request("POST", url, extraHeaders = extraHeaders, body = body, timeoutMs = timeoutMs)

    suspend fun request(
        method: String,
        url: String,
        extraHeaders: Map<String, String> = emptyMap(),
        body: String? = null,
        timeoutMs: Long = 20_000,
    ): HttpResp {
        var lastError: Throwable? = null
        for (attempt in 1..maxAttempts) {
            try {
                val resp = executeOnce(method, url, extraHeaders, body, timeoutMs)
                if (resp.code >= 500) {
                    lastError = IllegalStateException("HTTP ${resp.code}")
                } else {
                    return resp
                }
            } catch (e: IOException) {
                lastError = e
            }
            if (attempt < maxAttempts) delay(300L * attempt)
        }
        throw IOException("网络请求失败，已重试 $maxAttempts 次：$lastError", lastError)
    }

    private suspend fun executeOnce(
        method: String,
        url: String,
        extraHeaders: Map<String, String>,
        body: String?,
        timeoutMs: Long,
    ): HttpResp = withContext(Dispatchers.IO) {
        val builder = Request.Builder().url(url)
        headers(extraHeaders).forEach { (k, v) -> builder.header(k, v) }
        val requestBody = when {
            body != null && body.isNotEmpty() -> body.toRequestBody(null)
            method == "POST" || method == "PUT" -> "".toRequestBody(null)
            else -> null
        }
        builder.method(method.uppercase(), requestBody)
        client.newCall(builder.build()).execute().use { response ->
            HttpResp(
                code = response.code,
                bodyBytes = response.body?.bytes() ?: ByteArray(0),
                contentType = response.header("Content-Type"),
                headers = response.headers,
            )
        }
    }

    /** 打开流式响应（音频缓存 / SMB 之外的在线流用），调用方负责 close。 */
    fun open(url: String, extraHeaders: Map<String, String> = emptyMap()): Call {
        val builder = Request.Builder().url(url)
        headers(extraHeaders).forEach { (k, v) -> builder.header(k, v) }
        return client.newCall(builder.build())
    }

    /** 释放底层连接池（共享实例在进程生命周期内不需要释放）。 */
    fun close() {
        client.dispatcher.executorService.shutdown()
        client.connectionPool.evictAll()
    }

    suspend fun getText(url: String, extraHeaders: Map<String, String> = emptyMap()): String {
        val resp = get(url, extraHeaders)
        if (!resp.isSuccessful) throw IOException("HTTP ${resp.code}: ${hostOf(url)}")
        return decodeBody(resp.bodyBytes, resp.contentType)
    }

    suspend fun getJson(url: String, extraHeaders: Map<String, String> = emptyMap()): JSONObject {
        val resp = get(url, extraHeaders)
        if (!resp.isSuccessful) throw IOException("HTTP ${resp.code}: ${hostOf(url)}")
        val text = decodeBody(resp.bodyBytes, resp.contentType)
        val decoded = JSONObject(text)
        return decoded
    }

    suspend fun getJsonList(url: String, extraHeaders: Map<String, String> = emptyMap()): JSONArray {
        val resp = get(url, extraHeaders)
        if (!resp.isSuccessful) throw IOException("HTTP ${resp.code}: ${hostOf(url)}")
        val text = decodeBody(resp.bodyBytes, resp.contentType)
        return JSONArray(text)
    }

    suspend fun getJsonOrNull(url: String, extraHeaders: Map<String, String> = emptyMap()): Any? {
        val resp = get(url, extraHeaders)
        if (!resp.isSuccessful) throw IOException("HTTP ${resp.code}: ${hostOf(url)}")
        val text = decodeBody(resp.bodyBytes, resp.contentType).trim()
        return if (text.startsWith("[")) JSONArray(text) else JSONObject(text)
    }

    /**
     * 把响应字节解码成文本：BOM → header charset → 文档内声明 → 严格 UTF-8 → GBK 等兜底。
     */
    fun decodeBody(bytes: ByteArray, contentType: String? = null): String {
        for (charset in charsetCandidates(bytes, contentType)) {
            val normalized = normalizeCharset(charset)
            if (normalized == "utf-8") {
                val decoder = Charsets.UTF_8.newDecoder()
                try {
                    val text = decoder.decode(java.nio.ByteBuffer.wrap(bytes)).toString()
                    if (text.isNotEmpty() || bytes.isEmpty()) return text
                } catch (_: Throwable) {
                    // 严格 UTF-8 解码失败，继续尝试下一个候选
                }
                continue
            }
            try {
                val javaCharset = Charset.forName(normalized)
                val text = String(bytes, javaCharset)
                if (text.isNotEmpty()) return text
            } catch (_: Throwable) {
                // 平台不支持该字符集时继续尝试下一个候选
            }
        }
        return Utf8Lenient.decode(bytes)
    }

    private fun hostOf(url: String): String =
        try {
            java.net.URI(url).host ?: url
        } catch (_: Throwable) {
            url
        }

    private object Utf8Lenient {
        fun decode(bytes: ByteArray): String = String(bytes, Charsets.UTF_8)
    }
}

/** 构造带 Referer / Cookie 的请求头小工具。 */
fun sourceHeaders(referer: String? = null, cookie: String? = null, extra: Map<String, String> = emptyMap()): Map<String, String> {
    val result = LinkedHashMap<String, String>()
    if (!referer.isNullOrBlank()) result["Referer"] = referer
    if (!cookie.isNullOrBlank()) result["Cookie"] = cookie
    result.putAll(extra)
    return result
}
