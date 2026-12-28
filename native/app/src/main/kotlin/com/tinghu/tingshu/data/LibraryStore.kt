package com.tinghu.tingshu.data

import android.content.Context
import android.content.SharedPreferences
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** 最近收听记录：书本快照（不含章节）+ 当前章节与进度。 */
data class LibraryEntry(
    val book: Book,
    val chapterId: String? = null,
    val chapterTitle: String = "",
    val chapterDurationMs: Long? = null,
    val positionMs: Long = 0,
    val updatedAt: Long = 0,
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("book", book.toJson())
        put("chapterId", chapterId ?: JSONObject.NULL)
        put("chapterTitle", chapterTitle)
        put("chapterDurationMs", chapterDurationMs ?: 0L)
        put("positionMs", positionMs)
        put("updatedAt", updatedAt)
    }

    companion object {
        fun fromJson(json: JSONObject): LibraryEntry? {
            val bookJson = json.optJSONObject("book") ?: return null
            val book = Book.fromJson(bookJson)
            val chapterId = if (json.isNull("chapterId")) null else json.optString("chapterId", "")
            val chapterTitle = json.optString("chapterTitle", "")
            val duration = if (json.isNull("chapterDurationMs")) null else json.optLong("chapterDurationMs", 0L)
            return LibraryEntry(
                book = book,
                chapterId = chapterId,
                chapterTitle = chapterTitle.ifEmpty {
                    book.chapters.firstOrNull { it.id == chapterId }?.title ?: ""
                },
                chapterDurationMs = duration?.takeIf { it > 0 },
                positionMs = json.optLong("positionMs", 0L),
                updatedAt = json.optLong("updatedAt", 0L),
            )
        }
    }
}

data class Bookmark(
    val id: String = UUID.randomUUID().toString(),
    val bookId: String,
    val bookTitle: String,
    val chapterId: String = "",
    val chapterTitle: String = "",
    val positionMs: Long = 0,
    val note: String = "",
    val createdAt: Long = System.currentTimeMillis(),
) {
    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("bookId", bookId)
        put("bookTitle", bookTitle)
        put("chapterId", chapterId)
        put("chapterTitle", chapterTitle)
        put("positionMs", positionMs)
        put("note", note)
        put("createdAt", createdAt)
    }

    companion object {
        fun fromJson(json: JSONObject): Bookmark = Bookmark(
            id = json.optString("id", UUID.randomUUID().toString()),
            bookId = json.optString("bookId", ""),
            bookTitle = json.optString("bookTitle", ""),
            chapterId = json.optString("chapterId", ""),
            chapterTitle = json.optString("chapterTitle", ""),
            positionMs = json.optLong("positionMs", 0L),
            note = json.optString("note", ""),
            createdAt = json.optLong("createdAt", 0L),
        )
    }
}

data class LibraryState(
    val favorites: List<Book> = emptyList(),
    /** 按 updatedAt 倒序。 */
    val history: List<LibraryEntry> = emptyList(),
    /** 按 createdAt 倒序。 */
    val bookmarks: List<Bookmark> = emptyList(),
    /** bookId -> chapterId -> positionMs。 */
    val chapterProgress: Map<String, Map<String, Long>> = emptyMap(),
    /** "yyyy-MM-dd" -> 当天收听毫秒数。 */
    val listenByDay: Map<String, Long> = emptyMap(),
)

/**
 * 书库存储：收藏、最近收听、书签、分章进度、收听统计。
 * 落盘 `tingshu_native_library`，首次启动时从 Flutter 版 SharedPreferences 迁移。
 */
class LibraryStore(context: Context) {
    private val appContext = context.applicationContext
    private val prefs: SharedPreferences =
        appContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    private val _state = MutableStateFlow(load())
    val state: StateFlow<LibraryState> = _state.asStateFlow()

    val value: LibraryState get() = _state.value

    fun isFavorite(bookId: String): Boolean = _state.value.favorites.any { it.id == bookId }

    fun entryFor(bookId: String): LibraryEntry? = _state.value.history.firstOrNull { it.book.id == bookId }

    fun chapterPosition(bookId: String, chapterId: String): Long =
        _state.value.chapterProgress[bookId]?.get(chapterId) ?: 0L

    fun toggleFavorite(book: Book): Boolean {
        val current = _state.value
        val existing = current.favorites.any { it.id == book.id }
        val next = if (existing) {
            current.favorites.filter { it.id != book.id }
        } else {
            current.favorites + book.copy(chapters = emptyList()).let { snapshot ->
                // 保留已缓存的书本字段（封面/作者/描述），不存章节列表
                snapshot
            }
        }
        commit(current.copy(favorites = next))
        return !existing
    }

    fun removeFavorite(bookId: String) {
        val current = _state.value
        if (current.favorites.none { it.id == bookId }) return
        commit(current.copy(favorites = current.favorites.filter { it.id != bookId }))
    }

    /**
     * 记录当前收听位置：更新最近收听、书本快照与分章进度。
     * @param chapters 提供章节标题/时长回填（可选）。
     */
    fun saveProgress(
        book: Book,
        chapter: Chapter?,
        chapterId: String,
        positionMs: Long,
        chapterDurationMs: Long? = null,
        chapters: List<Chapter> = emptyList(),
    ) {
        val current = _state.value
        val chapterTitle = chapter?.title
            ?: book.chapters.firstOrNull { it.id == chapterId }?.title
            ?: chapters.firstOrNull { it.id == chapterId }?.title
            ?: entryFor(book.id)?.chapterTitle
            ?: ""
        val duration = chapterDurationMs?.takeIf { it > 0 }
            ?: chapter?.durationMs
            ?: book.chapters.firstOrNull { it.id == chapterId }?.durationMs
            ?: chapters.firstOrNull { it.id == chapterId }?.durationMs
            ?: entryFor(book.id)?.takeIf { it.chapterId == chapterId }?.chapterDurationMs
        val snapshot = book.copy(chapters = emptyList())
        val entry = LibraryEntry(
            book = snapshot,
            chapterId = chapterId,
            chapterTitle = chapterTitle,
            chapterDurationMs = duration,
            positionMs = positionMs.coerceAtLeast(0),
            updatedAt = System.currentTimeMillis(),
        )
        val history = (listOf(entry) + current.history.filter { it.book.id != book.id }).take(MAX_HISTORY)
        val progress = current.chapterProgress[book.id].orEmpty().toMutableMap()
        progress[chapterId] = entry.positionMs
        val chapterProgress = current.chapterProgress + (book.id to progress.toMap())
        commit(current.copy(history = history, chapterProgress = chapterProgress))
    }

    fun removeHistory(bookId: String) {
        val current = _state.value
        if (current.history.none { it.book.id == bookId }) return
        commit(current.copy(history = current.history.filter { it.book.id != bookId }))
    }

    fun clearHistory() {
        val current = _state.value
        if (current.history.isEmpty()) return
        commit(current.copy(history = emptyList()))
    }

    fun addBookmark(bookmark: Bookmark) {
        val current = _state.value
        commit(current.copy(bookmarks = (listOf(bookmark) + current.bookmarks).distinctBy { it.id }))
    }

    fun removeBookmark(id: String) {
        val current = _state.value
        if (current.bookmarks.none { it.id == id }) return
        commit(current.copy(bookmarks = current.bookmarks.filter { it.id != id }))
    }

    /** 累计收听时长（毫秒），按本地日期归档。 */
    fun addListeningMs(deltaMs: Long) {
        if (deltaMs <= 0) return
        val current = _state.value
        val day = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US).format(java.util.Date())
        val next = current.listenByDay.toMutableMap()
        next[day] = (next[day] ?: 0L) + deltaMs
        commit(current.copy(listenByDay = next))
    }

    private fun commit(next: LibraryState) {
        _state.value = next
        prefs.edit().putString(KEY_STATE, encode(next)).apply()
    }

    private fun load(): LibraryState {
        val raw = prefs.getString(KEY_STATE, null)
        if (!raw.isNullOrBlank()) {
            return try {
                decode(JSONObject(raw))
            } catch (_: Throwable) {
                LibraryState()
            }
        }
        val migrated = migrateFromFlutter()
        if (migrated != null) {
            prefs.edit().putString(KEY_STATE, encode(migrated)).apply()
            return migrated
        }
        return LibraryState()
    }

    private fun migrateFromFlutter(): LibraryState? {
        val flutter: SharedPreferences = try {
            appContext.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        } catch (_: Throwable) {
            return null
        }
        if (flutter.all.isEmpty()) return null
        fun str(key: String): String? = flutter.all["flutter.$key"] as? String

        val favorites = ArrayList<Book>()
        try {
            val raw = str("favorites_v1")
            if (!raw.isNullOrBlank()) {
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { favorites.add(Book.fromJson(it)) }
            }
        } catch (_: Throwable) {
        }

        val history = ArrayList<LibraryEntry>()
        try {
            val raw = str("history_v1")
            if (!raw.isNullOrBlank()) {
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { LibraryEntry.fromJson(it)?.let { e -> history.add(e) } }
            }
        } catch (_: Throwable) {
        }

        val bookmarks = ArrayList<Bookmark>()
        try {
            val raw = str("bookmarks_v1")
            if (!raw.isNullOrBlank()) {
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { bookmarks.add(Bookmark.fromJson(it)) }
            }
        } catch (_: Throwable) {
        }

        val chapterProgress = LinkedHashMap<String, Map<String, Long>>()
        try {
            val raw = str("chapter_progress_v1")
            if (!raw.isNullOrBlank()) {
                val root = JSONObject(raw)
                root.keys().forEach { bookId ->
                    val chapters = root.optJSONObject(bookId) ?: return@forEach
                    val map = LinkedHashMap<String, Long>()
                    chapters.keys().forEach { cid ->
                        val node = chapters.optJSONObject(cid)
                        val pos = when {
                            node != null -> node.optLong("positionMs", node.optLong("position", 0L))
                            else -> chapters.optLong(cid, 0L)
                        }
                        map[cid] = pos
                    }
                    chapterProgress[bookId] = map
                }
            }
        } catch (_: Throwable) {
        }

        if (favorites.isEmpty() && history.isEmpty() && bookmarks.isEmpty() && chapterProgress.isEmpty()) return null
        return LibraryState(
            favorites = favorites,
            history = history.sortedByDescending { it.updatedAt },
            bookmarks = bookmarks.sortedByDescending { it.createdAt },
            chapterProgress = chapterProgress,
        )
    }

    companion object {
        private const val PREFS_NAME = "tingshu_native_library"
        private const val KEY_STATE = "state_v1"
        const val MAX_HISTORY = 80

        fun encode(s: LibraryState): String = JSONObject().apply {
            put("favorites", JSONArray().apply { s.favorites.forEach { put(it.toJson()) } })
            put("history", JSONArray().apply { s.history.forEach { put(it.toJson()) } })
            put("bookmarks", JSONArray().apply { s.bookmarks.forEach { put(it.toJson()) } })
            put("chapterProgress", JSONObject().apply {
                s.chapterProgress.forEach { (bookId, chapters) ->
                    put(bookId, JSONObject().apply { chapters.forEach { (cid, pos) -> put(cid, pos) } })
                }
            })
            put("listenByDay", JSONObject().apply { s.listenByDay.forEach { (day, ms) -> put(day, ms) } })
        }.toString()

        fun decode(obj: JSONObject): LibraryState {
            val favorites = ArrayList<Book>()
            obj.optJSONArray("favorites")?.let { arr ->
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { favorites.add(Book.fromJson(it)) }
            }
            val history = ArrayList<LibraryEntry>()
            obj.optJSONArray("history")?.let { arr ->
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { LibraryEntry.fromJson(it)?.let { e -> history.add(e) } }
            }
            val bookmarks = ArrayList<Bookmark>()
            obj.optJSONArray("bookmarks")?.let { arr ->
                for (i in 0 until arr.length()) arr.optJSONObject(i)?.let { bookmarks.add(Bookmark.fromJson(it)) }
            }
            val chapterProgress = LinkedHashMap<String, Map<String, Long>>()
            obj.optJSONObject("chapterProgress")?.let { root ->
                root.keys().forEach { bookId ->
                    val chapters = root.optJSONObject(bookId) ?: return@forEach
                    val map = LinkedHashMap<String, Long>()
                    chapters.keys().forEach { cid -> map[cid] = chapters.optLong(cid, 0L) }
                    chapterProgress[bookId] = map
                }
            }
            val listenByDay = LinkedHashMap<String, Long>()
            obj.optJSONObject("listenByDay")?.let { root ->
                root.keys().forEach { day -> listenByDay[day] = root.optLong(day, 0L) }
            }
            return LibraryState(
                favorites = favorites,
                history = history.sortedByDescending { it.updatedAt },
                bookmarks = bookmarks.sortedByDescending { it.createdAt },
                chapterProgress = chapterProgress,
                listenByDay = listenByDay,
            )
        }
    }
}
