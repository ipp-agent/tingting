package com.tinghu.tingshu.sources

import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.Playable
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.SourceContext
import com.tinghu.tingshu.core.TextUtils
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException

/**
 * 把本机目录当作书架：一级子目录是一本书，里面每个音频是一章。
 * 注意：手机端能否访问某个路径取决于系统权限。
 * 对应 Dart 版 `lib/sources/local_source.dart`。
 */
class LocalSource : ContentSource {
    @Volatile
    private var context: SourceContext = SourceContext()

    companion object {
        val audioExtensions: Set<String> = AUDIO_EXTENSIONS
    }

    override val group: String get() = "本地与网盘"

    override val isPersonalResource: Boolean get() = true

    override val id: String get() = "local"

    override val name: String get() = "本地音频"

    override val description: String get() = "指定一个本机目录，按文件夹把音频组织成书。"

    override val supportsSearch: Boolean get() = true

    override val supportsCatalog: Boolean get() = true

    override val supportsImport: Boolean get() = false

    override fun configure(context: SourceContext) {
        this.context = context
    }

    /** 对应 Dart `_load`：目录不可读 / 不存在时返回空书架，而不是把异常抛给上层。 */
    private fun loadSync(): List<Book> {
        val path = context.localPath.trim()
        if (path.isEmpty()) return emptyList()
        val root = File(path)
        if (!root.exists()) return emptyList()
        val files = try {
            collectRegularFiles(root)
        } catch (_: IOException) {
            return emptyList()
        } catch (_: SecurityException) {
            return emptyList()
        }
        return buildLocalBooks(root, files)
    }

    /**
     * 递归列出目录下的普通文件，不跟随符号链接（等价 Dart `root.list(recursive: true, followLinks: false)`）。
     * 任一目录无法读取时抛出 [IOException]（由上层转成空书架）。
     */
    private fun collectRegularFiles(root: File): List<File> {
        val result = ArrayList<File>()
        val rootAbsolute = root.absoluteFile
        val rootCanonical = rootAbsolute.canonicalPath
        val rootAbsolutePath = rootAbsolute.path

        fun isSymlink(child: File): Boolean {
            return try {
                val absolute = child.absoluteFile
                var relative = absolute.path.removePrefix(rootAbsolutePath)
                // 去掉前导分隔符，确保 File(parent, child) 按相对路径拼接（Unix 下以 / 开头会被当成绝对路径）。
                while (relative.startsWith("/") || relative.startsWith("\\")) {
                    relative = relative.substring(1)
                }
                // 用「规范根目录 + 相对路径」拼出期望路径，与真实规范路径比较；
                // 相等说明路径中没有（相对根目录的）符号链接。根目录本身是符号链接（如 /sdcard）不影响。
                val expected = File(rootCanonical, relative).path
                absolute.canonicalPath != expected
            } catch (_: IOException) {
                false
            } catch (_: SecurityException) {
                false
            }
        }

        fun visit(directory: File) {
            val children = directory.listFiles() ?: throw IOException("无法读取目录：${directory.path}")
            for (child in children) {
                if (isSymlink(child)) continue
                val absolute = child.absoluteFile
                if (absolute.isDirectory) {
                    visit(absolute)
                } else if (absolute.isFile) {
                    result.add(child)
                }
            }
        }

        visit(rootAbsolute)
        return result
    }

    override suspend fun catalog(category: String, page: Int): List<Book> =
        withContext(Dispatchers.IO) { loadSync() }

    override suspend fun search(keyword: String, page: Int): List<Book> =
        withContext(Dispatchers.IO) {
            val query = keyword.trim().lowercase()
            val books = loadSync()
            if (query.isEmpty()) {
                books
            } else {
                books.filter { book ->
                    book.title.lowercase().contains(query) ||
                        book.chapters.any { chapter -> chapter.title.lowercase().contains(query) }
                }
            }
        }

    override suspend fun resolve(book: Book, chapter: Chapter): Playable {
        val path = chapter.extra["path"]?.toString() ?: ""
        val url = chapter.url ?: (if (path.isEmpty()) "" else localFileUri(path))
        if (url.isEmpty()) throw Exception("本地章节没有地址")
        return Playable(kind = PlayableKind.audio, url = url)
    }
}

/** Java `File.toURI()` 给的是 `file:/...`，这里统一成 Dart `Uri.file` 的 `file:///...`。 */
internal fun localFileUri(path: String): String {
    val raw = File(path).toURI().toString()
    return when {
        raw.startsWith("file:///") -> raw
        raw.startsWith("file:/") -> "file:///" + raw.substring("file:/".length)
        else -> raw
    }
}

/** 目录 URI：保证以 `/` 结尾（对应 Dart `Uri.directory`）。 */
internal fun localDirectoryUri(path: String): String {
    val uri = localFileUri(path)
    return if (uri.endsWith("/")) uri else "$uri/"
}

/**
 * 将目录下（已递归收集的）文件按一级子目录分组成书。纯路径逻辑，便于单测：
 * - 只保留 [LocalSource.audioExtensions] 中的扩展名（大小写不敏感）；
 * - 根目录下的音频归到「本地音频」；
 * - 每本书的章节按 [TextUtils.naturalCompare] 排序。
 */
internal fun buildLocalBooks(root: File, files: List<File>, sourceId: String = "local"): List<Book> {
    val grouped = LinkedHashMap<String, MutableList<Chapter>>()
    for (file in files) {
        val name = file.name
        val dot = name.lastIndexOf('.')
        if (dot < 0) continue
        val extension = name.substring(dot + 1).lowercase()
        if (!LocalSource.audioExtensions.contains(extension)) continue

        var relative = file.path.replaceFirst(root.path, "")
        relative = relative.replace('\\', '/')
        while (relative.startsWith("/")) relative = relative.substring(1)
        val parts = relative.split('/').filter { it.isNotEmpty() }
        val folder = if (parts.size > 1) parts.first() else "本地音频"
        val chapter = Chapter(
            id = file.path,
            title = name,
            url = localFileUri(file.path),
            extra = mapOf("path" to file.path),
        )
        grouped.getOrPut(folder) { ArrayList() }.add(chapter)
    }

    return grouped.map { (folder, chapters) ->
        chapters.sortWith(Comparator { a, b -> TextUtils.naturalCompare(a.title, b.title) })
        Book.create(
            sourceId = sourceId,
            rawId = folder,
            title = folder,
            author = "本地文件",
            sourceUrl = localDirectoryUri(root.path),
            category = "本地音频",
            chapters = chapters,
        )
    }
}
