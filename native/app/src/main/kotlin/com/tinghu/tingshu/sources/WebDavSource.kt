package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.HttpResp
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.SourceContext
import com.tinghu.tingshu.core.TextUtils
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Credentials
import java.net.URI

/**
 * 用 WebDAV PROPFIND 把 NAS / 网盘里的音频目录变成书。
 * 对应 Dart 版 `lib/sources/webdav_source.dart`：先尝试 Depth: infinity，
 * 服务器拒绝时退回 Depth: 1 逐目录递归（带深度 / 数量上限与防循环）。
 */
class WebDavSource(
    private val http: AppHttpClient = AppHttpClient.shared,
) : ContentSource {
    @Volatile
    private var context: SourceContext = SourceContext()

    companion object {
        const val recursiveDepthLimit = 8
        const val recursiveEntryLimit = 2000
        const val recursiveDirectoryLimit = 500

        val audioExtensions: Set<String> = AUDIO_EXTENSIONS
    }

    override val group: String get() = "本地与网盘"

    override val isPersonalResource: Boolean get() = true

    override val id: String get() = "webdav"

    override val name: String get() = "WebDAV / NAS"

    override val description: String get() = "用 WebDAV 地址读取自己 NAS 或网盘里的音频，每个目录算一本书。"

    override val supportsSearch: Boolean get() = true

    override val supportsCatalog: Boolean get() = true

    override val supportsImport: Boolean get() = false

    override fun configure(context: SourceContext) {
        this.context = context
    }

    /** Basic 认证头；用户名和密码都为空时不带认证（对应 Dart `_authHeaders`）。 */
    private val authHeaders: Map<String, String>
        get() {
            val user = context.webdavUser
            val password = context.webdavPassword
            if (user.isEmpty() && password.isEmpty()) return emptyMap()
            // okhttp 的 Credentials 内部用 okio Base64，不依赖 Android API 26+ 的 java.util.Base64。
            return mapOf("Authorization" to Credentials.basic(user, password, Charsets.UTF_8))
        }

    /** 账号根目录（规范化成以 `/` 结尾）；地址为空时抛错（对应 Dart StateError）。 */
    private val baseUri: URI
        get() {
            val value = context.webdavUrl.trim()
            if (value.isEmpty()) throw IllegalStateException("WebDAV 地址为空")
            return WebDavPath.asDirectory(WebDavPath.parse(value))
        }

    private suspend fun load(): List<Book> = withContext(Dispatchers.IO) {
        if (context.webdavUrl.trim().isEmpty()) return@withContext emptyList()
        val base = baseUri
        val entries = listEntries(base)
        buildWebDavBooks(entries, base, context.webdavUrl)
    }

    private suspend fun listEntries(base: URI): List<WebDavEntry> {
        val response = propfind(base, "infinity")
        if (isMultiStatus(response.code)) {
            return WebDavXml.parse(response.text(http), base)
        }
        if (!mayRejectInfinity(response.code)) {
            throw Exception("WebDAV 返回 HTTP ${response.code}")
        }
        return listRecursively(base)
    }

    private suspend fun listRecursively(base: URI): List<WebDavEntry> {
        val pending = ArrayList<PendingDirectory>()
        pending.add(PendingDirectory(base, 0))
        val visitedDirectories = HashSet<String>()
        visitedDirectories.add(WebDavPath.resourceKey(base))
        val visitedResources = HashSet<String>()
        val audioEntries = ArrayList<WebDavEntry>()
        var entryCount = 0
        var pendingIndex = 0

        while (pendingIndex < pending.size && entryCount < recursiveEntryLimit) {
            val current = pending[pendingIndex++]
            val response = propfind(current.uri, "1")
            if (!isMultiStatus(response.code)) {
                throw Exception("WebDAV 返回 HTTP ${response.code}")
            }
            val entries = WebDavXml.parse(response.text(http), current.uri)
            for (entry in entries) {
                if (WebDavPath.resourceKey(entry.uri) == WebDavPath.resourceKey(current.uri)) continue
                if (!visitedResources.add(WebDavPath.resourceKey(entry.uri))) continue
                entryCount++
                if (entryCount > recursiveEntryLimit) break
                val segments = WebDavPath.relativeSegments(base, entry.uri)
                if (segments == null || segments.isEmpty()) continue
                if (entry.isCollection) {
                    if (current.depth >= recursiveDepthLimit ||
                        visitedDirectories.size >= recursiveDirectoryLimit
                    ) {
                        continue
                    }
                    val directory = WebDavPath.asDirectory(entry.uri)
                    if (visitedDirectories.add(WebDavPath.resourceKey(directory))) {
                        pending.add(PendingDirectory(directory, current.depth + 1))
                    }
                    continue
                }
                val name = WebDavPath.decodeSegment(segments.last())
                val dot = name.lastIndexOf('.')
                if (dot >= 0 && audioExtensions.contains(name.substring(dot + 1).lowercase())) {
                    audioEntries.add(entry)
                }
            }
        }
        return audioEntries
    }

    private suspend fun propfind(uri: URI, depth: String): HttpResp {
        val headers = LinkedHashMap<String, String>()
        headers.putAll(authHeaders)
        headers["Depth"] = depth
        headers["Content-Type"] = "application/xml; charset=utf-8"
        return http.request("PROPFIND", uri.toString(), extraHeaders = headers)
    }

    /** 保存账号前使用：只有指定根目录的 PROPFIND 成功才返回。 */
    suspend fun testConnection() {
        val response = propfind(baseUri, "0")
        if (!isMultiStatus(response.code)) {
            throw Exception("WebDAV 返回 HTTP ${response.code}")
        }
    }

    override suspend fun catalog(category: String, page: Int): List<Book> = load()

    override suspend fun search(keyword: String, page: Int): List<Book> {
        val query = keyword.trim().lowercase()
        val books = load()
        if (query.isEmpty()) return books
        return books.filter { book ->
            book.title.lowercase().contains(query) ||
                book.chapters.any { chapter -> chapter.title.lowercase().contains(query) }
        }
    }

    override suspend fun resolve(book: Book, chapter: Chapter): Playable {
        val url = chapter.url ?: ""
        if (url.isEmpty()) throw Exception("WebDAV 章节没有地址")
        return Playable(kind = PlayableKind.audio, url = url, headers = authHeaders)
    }
}

private data class PendingDirectory(val uri: URI, val depth: Int)

/**
 * 把 PROPFIND 条目按「真实父目录」分组成书（对应 Dart `WebDavSource._load` 里的分组循环）。
 * 纯函数：不触网、不读 [SourceContext]，便于单测。
 * - 跳过目录条目、非音频扩展名、越出 base 根目录或等于 base 自身的条目；
 * - 没有父目录的音频归到 `.` / 「WebDAV 音频」；
 * - 有声书标题优先用 displayname，否则用解码后的文件名；
 * - 章节按 [TextUtils.naturalCompare] 排序。
 */
internal fun buildWebDavBooks(
    entries: List<WebDavEntry>,
    base: URI,
    sourceUrl: String,
    sourceId: String = "webdav",
): List<Book> {
    val grouped = LinkedHashMap<String, MutableList<Chapter>>()
    val titles = HashMap<String, String>()
    for (entry in entries) {
        if (entry.isCollection) continue
        try {
            val segments = WebDavPath.relativeSegments(base, entry.uri)
            if (segments == null || segments.isEmpty()) continue
            val name = WebDavPath.decodeSegment(segments.last())
            val dot = name.lastIndexOf('.')
            if (dot < 0) continue
            val extension = name.substring(dot + 1).lowercase()
            if (!WebDavSource.audioExtensions.contains(extension)) continue

            val parentSegments = segments.subList(0, segments.size - 1)
            val folderId = if (parentSegments.isEmpty()) "." else parentSegments.joinToString("/")
            val folderName = if (parentSegments.isEmpty()) {
                "WebDAV 音频"
            } else {
                WebDavPath.decodeSegment(parentSegments.last())
            }
            val audioUrl = entry.uri.toString()
            val chapter = Chapter(
                id = audioUrl,
                title = if (entry.displayName.isEmpty()) name else entry.displayName,
                url = audioUrl,
                extra = mapOf(
                    "size" to entry.contentLength,
                    "modified" to entry.lastModified,
                ),
            )
            grouped.getOrPut(folderId) { ArrayList() }.add(chapter)
            titles[folderId] = folderName
        } catch (_: Exception) {
            // 单个 PROPFIND 条目异常时跳过，不影响其他音频。
        }
    }

    return grouped.map { (folderId, chapters) ->
        chapters.sortWith(Comparator { a, b -> TextUtils.naturalCompare(a.title, b.title) })
        Book.create(
            sourceId = sourceId,
            rawId = folderId,
            title = titles[folderId] ?: folderId,
            author = "WebDAV",
            sourceUrl = sourceUrl,
            category = "本地音频",
            chapters = chapters,
        )
    }
}

private fun isMultiStatus(statusCode: Int): Boolean = statusCode == 207 || statusCode == 200

private fun mayRejectInfinity(statusCode: Int): Boolean = statusCode in setOf(
    400, 403, 405, 409, 412, 415, 422, 500, 501,
)
