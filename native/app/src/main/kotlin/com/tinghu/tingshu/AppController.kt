package com.tinghu.tingshu

import android.content.Context
import android.os.SystemClock
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.LoginRequiredException
import com.tinghu.tingshu.core.PlayableKind
import com.tinghu.tingshu.core.SourceRegistry
import com.tinghu.tingshu.data.BookPlaybackConfig
import com.tinghu.tingshu.data.Bookmark
import com.tinghu.tingshu.data.LibraryStore
import com.tinghu.tingshu.data.SettingsState
import com.tinghu.tingshu.data.SettingsStore
import com.tinghu.tingshu.player.PlaybackRequest
import com.tinghu.tingshu.player.PlayerController
import com.tinghu.tingshu.player.PlayerListener
import com.tinghu.tingshu.player.PlayerSnapshot
import com.tinghu.tingshu.sources.dynamic.builtinDynamicSources
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** 某个源在搜索 / 目录查询中的失败信息。 */
data class SourceError(val sourceId: String, val sourceName: String, val message: String)

data class SearchOutcome(
    val books: List<Book> = emptyList(),
    val errors: List<SourceError> = emptyList(),
)

data class CatalogOutcome(
    val books: List<Book> = emptyList(),
    val errors: List<SourceError> = emptyList(),
)

sealed interface AppEvent {
    data class Error(val message: String) : AppEvent
    data class Message(val message: String) : AppEvent
    data class External(val url: String, val headers: Map<String, String>) : AppEvent
}

/**
 * 应用业务控制器：数据源管理、聚合搜索、书籍详情、播放控制、进度保存与自动连播。
 * 界面只依赖这个类与 [SettingsStore]/[LibraryStore] 的 StateFlow。
 */
class AppController(context: Context) {
    val appContext: Context = context.applicationContext
    val settings = SettingsStore(appContext)
    val library = LibraryStore(appContext)
    val registry = SourceRegistry()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val player = PlayerController(appContext)

    private val _playerState = MutableStateFlow(PlayerSnapshot())
    val playerState: StateFlow<PlayerSnapshot> = _playerState.asStateFlow()

    private val _currentBook = MutableStateFlow<Book?>(null)
    val currentBook: StateFlow<Book?> = _currentBook.asStateFlow()

    private val _currentChapters = MutableStateFlow<List<Chapter>>(emptyList())
    val currentChapters: StateFlow<List<Chapter>> = _currentChapters.asStateFlow()

    private val _allSources = MutableStateFlow<List<ContentSource>>(emptyList())
    val allSources: StateFlow<List<ContentSource>> = _allSources.asStateFlow()

    private val _enabledSources = MutableStateFlow<List<ContentSource>>(emptyList())
    val enabledSources: StateFlow<List<ContentSource>> = _enabledSources.asStateFlow()

    private val _events = MutableSharedFlow<AppEvent>(extraBufferCapacity = 32)
    val events: SharedFlow<AppEvent> = _events.asSharedFlow()

    @Volatile
    private var sleepAtChapterEnd = false

    @Volatile
    private var loadingChapter = false

    private var lastSavedProgressAt = 0L
    private var pendingListenMs = 0L
    private var lastListenTickAt = SystemClock.elapsedRealtime()

    init {
        try {
            val builtin = builtinDynamicSources()
            if (builtin.isNotEmpty()) registry.replaceByPrefix("builtin_", builtin)
        } catch (_: Throwable) {
            // 动态规则源加载失败不影响内置源
        }
        registry.configure(settings.value.sourceContext())
        refreshSources()

        scope.launch {
            settings.state.drop(1).collect { s ->
                registry.configure(s.sourceContext())
                refreshSources()
                applyPlayerSettings(s)
            }
        }

        player.setListener(object : PlayerListener {
            override fun onSnapshot(snapshot: PlayerSnapshot) {
                val previous = _playerState.value
                _playerState.value = snapshot
                if (previous.playing && !snapshot.playing) {
                    // 暂停 / 缓冲 / 播完时立即落盘一次进度
                    saveProgressNow()
                    flushListenTime()
                }
            }

            override fun onProgress(positionMs: Long, durationMs: Long) {
                val current = _playerState.value
                _playerState.value = current.copy(
                    positionMs = positionMs.coerceAtLeast(0),
                    durationMs = if (durationMs > 0) durationMs else current.durationMs,
                )
                if (_playerState.value.playing) {
                    accumulateListenTime()
                    val now = SystemClock.elapsedRealtime()
                    if (now - lastSavedProgressAt >= PROGRESS_SAVE_INTERVAL_MS) {
                        lastSavedProgressAt = now
                        saveProgressNow()
                    }
                }
            }

            override fun onCompleted() {
                handleCompleted()
            }

            override fun onError(message: String) {
                emit(AppEvent.Error(message))
            }

            override fun onExternalOpen(url: String, headers: Map<String, String>) {
                emit(AppEvent.External(url, headers))
            }

            override fun onPreviousChapter(): Boolean {
                previousChapter()
                return true
            }

            override fun onNextChapter(): Boolean {
                nextChapter()
                return true
            }
        })

        applyPlayerSettings(settings.value)
    }

    // ---------------------------------------------------------------- 数据源

    private fun refreshSources() {
        val all = registry.sources
        _allSources.value = all
        _enabledSources.value = settings.value.addedSources.mapNotNull { id -> all.firstOrNull { it.id == id } }
    }

    fun sourceOf(id: String): ContentSource? = registry[id]

    fun isSourceEnabled(id: String): Boolean = settings.value.addedSources.contains(id)

    fun toggleSource(sourceId: String) {
        settings.toggleSource(sourceId)
    }

    fun setEnabledSources(ids: List<String>) {
        settings.setAddedSources(ids)
    }

    /** 开启所有默认在线源之外没什么意义，这里只做全部关闭。 */
    fun clearSources() = setEnabledSources(emptyList())

    // ---------------------------------------------------------------- 搜索 / 目录

    private fun targetSources(sourceId: String?): List<ContentSource> {
        if (sourceId != null) return listOfNotNull(registry[sourceId])
        return _enabledSources.value
    }

    suspend fun search(keyword: String, sourceId: String? = null): SearchOutcome {
        val query = keyword.trim()
        if (query.isEmpty()) return SearchOutcome()
        val targets = targetSources(sourceId)
        if (targets.isEmpty()) {
            return SearchOutcome(errors = listOf(SourceError("", "", "还没有启用的数据源，请先到「书源」里添加")))
        }
        val pairs = coroutineScope {
            targets.map { source ->
                async(Dispatchers.IO) {
                    try {
                        source.search(query) to null
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Throwable) {
                        emptyList<Book>() to SourceError(source.id, source.name, friendlyMessage(e))
                    }
                }
            }.awaitAll()
        }
        val books = ArrayList<Book>()
        val errors = ArrayList<SourceError>()
        for ((list, error) in pairs) {
            if (error != null) errors.add(error)
            books.addAll(list)
        }
        return SearchOutcome(books = rankAndDedupe(books, query), errors = errors)
    }

    suspend fun catalog(sourceId: String, category: String = "", page: Int = 1): CatalogOutcome {
        val source = registry[sourceId] ?: return CatalogOutcome(errors = listOf(SourceError(sourceId, sourceId, "找不到数据源")))
        return try {
            val list = withContext(Dispatchers.IO) { source.catalog(category, page) }
            CatalogOutcome(books = list, errors = emptyList())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            CatalogOutcome(errors = listOf(SourceError(source.id, source.name, friendlyMessage(e))))
        }
    }

    /** 打开一本书：拉取详情与章节（已包含章节时直接返回）。 */
    suspend fun openBook(book: Book): Book {
        if (book.chapters.isNotEmpty()) return book
        val source = registry[book.sourceId] ?: throw IllegalStateException("找不到数据源：${book.sourceId}")
        val detailed = withContext(Dispatchers.IO) { source.detail(book) }
        return detailed
    }

    /** 从粘贴的分享文本/链接尝试导入。 */
    suspend fun importLink(input: String): Book? {
        val text = input.trim()
        if (text.isEmpty()) return null
        val targets = _enabledSources.value.filter { it.supportsImport } + _enabledSources.value.filterNot { it.supportsImport }
        for (source in targets) {
            try {
                val book = withContext(Dispatchers.IO) { source.importLink(text) }
                if (book != null) return book
            } catch (e: CancellationException) {
                throw e
            } catch (_: Throwable) {
            }
        }
        return null
    }

    // ---------------------------------------------------------------- 播放

    val hasPlayback: Boolean get() = _playerState.value.bookId != null

    fun play(book: Book, chapter: Chapter, startPositionMs: Long? = null) {
        scope.launch { playInternal(book, chapter, startPositionMs) }
    }

    private suspend fun playInternal(book: Book, chapter: Chapter, startPositionMs: Long? = null) {
        if (loadingChapter) return
        loadingChapter = true
        try {
            // 切章前先把上一章进度落盘
            saveProgressNow()
            val source = registry[book.sourceId]
            if (source == null) {
                emit(AppEvent.Error("找不到数据源：${book.sourceId}"))
                return
            }
            val playable = try {
                withContext(Dispatchers.IO) { source.resolve(book, chapter) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: LoginRequiredException) {
                emit(AppEvent.Error("${source.name}需要登录：${e.message}"))
                return
            } catch (e: Throwable) {
                emit(AppEvent.Error("解析播放地址失败：${friendlyMessage(e)}"))
                return
            }
            if (playable.kind == PlayableKind.external) {
                emit(AppEvent.External(playable.url, playable.headers))
                return
            }
            if (playable.url.isBlank()) {
                emit(AppEvent.Error("这一集没有可用的播放地址"))
                return
            }

            _currentBook.value = book
            _currentChapters.value = book.chapters
            val config = settings.value.bookPlayback[book.id] ?: BookPlaybackConfig()
            applyPlayerSettings(settings.value, book.id)

            lastSavedProgressAt = SystemClock.elapsedRealtime()
            player.play(
                PlaybackRequest(
                    bookId = book.id,
                    sourceId = book.sourceId,
                    bookTitle = book.title,
                    coverUrl = book.coverUrl,
                    chapterId = chapter.id,
                    chapterTitle = chapter.title,
                    playable = playable,
                    durationHintMs = chapter.durationMs,
                ),
            )
            val resumeFrom = startPositionMs
                ?: library.entryFor(book.id)?.takeIf { it.chapterId == chapter.id }?.positionMs
                ?: 0L
            if (resumeFrom > 0 && !playable.live) {
                player.seekTo(resumeFrom)
            }
            lastListenTickAt = SystemClock.elapsedRealtime()
        } finally {
            loadingChapter = false
        }
    }

    private fun handleCompleted() {
        val book = _currentBook.value ?: return
        val snapshot = _playerState.value
        val chapters = _currentChapters.value
        // 记录本章听完：位置归零（或写为本章时长），避免下次又跳回末尾
        val finished = chapters.firstOrNull { it.id == snapshot.chapterId }
        if (finished != null) {
            library.saveProgress(book, finished, finished.id, 0L, snapshot.durationMs.takeIf { it > 0 }, chapters)
        }
        if (sleepAtChapterEnd) {
            sleepAtChapterEnd = false
            player.setSleepAtChapterEnd(false)
            player.pause()
            emit(AppEvent.Message("已播完本章，定时暂停"))
            return
        }
        if (!settings.value.autoPlayNext) return
        val index = chapters.indexOfFirst { it.id == snapshot.chapterId }
        val next = chapters.getOrNull(index + 1) ?: return
        scope.launch { playInternal(book, next) }
    }

    fun togglePlayPause() {
        val snapshot = _playerState.value
        if (snapshot.bookId == null) return
        if (snapshot.playing) player.pause() else player.resume()
    }

    fun pause() = player.pause()
    fun resume() = player.resume()
    fun stop() {
        saveProgressNow()
        flushListenTime()
        player.stop()
    }

    fun seekTo(positionMs: Long) {
        if (_playerState.value.live) return
        player.seekTo(positionMs.coerceAtLeast(0))
    }

    fun seekBy(deltaMs: Long) {
        if (_playerState.value.live) return
        player.seekBy(deltaMs)
    }

    fun skipForward() = seekBy(settings.value.seekStepSeconds * 1000L)
    fun skipBackward() = seekBy(-settings.value.seekStepSeconds * 1000L)

    fun nextChapter() {
        val snapshot = _playerState.value
        val book = _currentBook.value ?: return
        val chapters = _currentChapters.value
        val index = chapters.indexOfFirst { it.id == snapshot.chapterId }
        val next = chapters.getOrNull(index + 1) ?: return
        scope.launch { playInternal(book, next, startPositionMs = 0L) }
    }

    fun previousChapter() {
        val snapshot = _playerState.value
        val book = _currentBook.value ?: return
        val chapters = _currentChapters.value
        val index = chapters.indexOfFirst { it.id == snapshot.chapterId }
        val prev = chapters.getOrNull(index - 1) ?: return
        scope.launch { playInternal(book, prev, startPositionMs = 0L) }
    }

    fun playChapterAt(index: Int) {
        val book = _currentBook.value ?: return
        val chapters = _currentChapters.value
        val chapter = chapters.getOrNull(index) ?: return
        scope.launch { playInternal(book, chapter) }
    }

    // ---------------------------------------------------------------- 播放设置

    fun setSpeed(speed: Float) {
        settings.setSpeed(speed)
        player.setSpeed(speed)
    }

    fun setBookSpeed(bookId: String, speed: Float) {
        settings.setBookSpeed(bookId, speed)
        if (_currentBook.value?.id == bookId) player.setSpeed(speed)
    }

    fun setBookVolume(bookId: String, volume: Float) {
        settings.setBookVolume(bookId, volume)
        if (_currentBook.value?.id == bookId) player.setVolume(volume)
    }

    fun setBookSkip(bookId: String, introSeconds: Int, outroSeconds: Int) {
        settings.setBookSkip(bookId, introSeconds, outroSeconds)
        if (_currentBook.value?.id == bookId) {
            player.setSkipIntroOutro(introSeconds * 1000L, outroSeconds * 1000L)
        }
    }

    fun setSleepTimer(minutes: Int) {
        sleepAtChapterEnd = false
        player.setSleepAtChapterEnd(false)
        player.setSleepTimer(minutes)
    }

    fun setSleepAtChapterEnd(enabled: Boolean) {
        sleepAtChapterEnd = enabled
        if (enabled) player.setSleepTimer(0)
        player.setSleepAtChapterEnd(enabled)
    }

    fun addBookmark(note: String = "") {
        val snapshot = _playerState.value
        val book = _currentBook.value ?: return
        val chapterId = snapshot.chapterId ?: return
        library.addBookmark(
            Bookmark(
                bookId = book.id,
                bookTitle = book.title,
                chapterId = chapterId,
                chapterTitle = snapshot.chapterTitle,
                positionMs = snapshot.positionMs,
                note = note,
            ),
        )
        emit(AppEvent.Message("已添加书签"))
    }

    fun openSourceUrlFromExternal(book: Book) {
        // 外部源（external）书：交给界面打开 sourceUrl；这里保留方法以便未来扩展
    }

    /** 供界面层提示一条消息（如配置已保存、参数不合法等）。 */
    fun emitLocal(message: String) {
        emit(AppEvent.Message(message))
    }

    /** 让界面在浏览器中打开一个地址（登录页、外部播放页等）。 */
    fun openUrl(url: String) {
        if (url.isBlank()) return
        emit(AppEvent.External(url, emptyMap()))
    }

    fun toggleFavorite(book: Book): Boolean {
        val added = library.toggleFavorite(book)
        emit(AppEvent.Message(if (added) "已收藏" else "已取消收藏"))
        return added
    }

    private fun applyPlayerSettings(s: SettingsState, bookId: String? = null) {
        val id = bookId ?: _currentBook.value?.id
        val config = id?.let { s.bookPlayback[it] }
        player.setSpeed(config?.speed ?: s.speed)
        player.setVolume(config?.volume ?: 1f)
        player.setSkipSilence(s.skipSilence)
        player.setAudioEffect(s.audioEffect)
        player.setSkipIntroOutro(
            (config?.skipIntroSeconds ?: 0) * 1000L,
            (config?.skipOutroSeconds ?: 0) * 1000L,
        )
    }

    // ---------------------------------------------------------------- 进度与统计

    private fun accumulateListenTime() {
        val now = SystemClock.elapsedRealtime()
        val delta = now - lastListenTickAt
        lastListenTickAt = now
        if (delta in 0..5000) pendingListenMs += delta
        if (pendingListenMs >= 30_000) flushListenTime()
    }

    private fun flushListenTime() {
        if (pendingListenMs > 0) {
            library.addListeningMs(pendingListenMs)
            pendingListenMs = 0
        }
    }

    private fun saveProgressNow() {
        val snapshot = _playerState.value
        val bookId = snapshot.bookId ?: return
        if (snapshot.chapterId == null) return
        val book = _currentBook.value?.takeIf { it.id == bookId }
            ?: library.entryFor(bookId)?.book
            ?: return
        val chapters = _currentChapters.value.takeIf { book.id == _currentBook.value?.id } ?: book.chapters
        val chapter = chapters.firstOrNull { it.id == snapshot.chapterId }
        library.saveProgress(
            book = book,
            chapter = chapter,
            chapterId = snapshot.chapterId,
            positionMs = if (snapshot.live) 0L else snapshot.positionMs,
            chapterDurationMs = snapshot.durationMs.takeIf { it > 0 },
            chapters = chapters,
        )
    }

    private fun emit(event: AppEvent) {
        _events.tryEmit(event)
    }

    private fun friendlyMessage(e: Throwable): String {
        val raw = e.message?.trim().orEmpty()
        return when {
            raw.isNotEmpty() -> raw
            e is java.net.UnknownHostException -> "网络不可用，请检查连接"
            e is java.net.SocketTimeoutException -> "请求超时，请稍后重试"
            else -> e.javaClass.simpleName
        }
    }

    private fun rankAndDedupe(books: List<Book>, query: String): List<Book> {
        val q = query.lowercase()
        val seen = HashSet<String>()
        val result = ArrayList<Book>(books.size)
        for (book in books) {
            if (!seen.add(book.id)) continue
            result.add(book)
        }
        return result.sortedWith(
            compareBy<Book>(
                { book ->
                    val title = book.title.lowercase()
                    when {
                        title == q -> 0
                        title.startsWith(q) -> 1
                        title.contains(q) -> 2
                        else -> 3
                    }
                },
                { it.title.length },
                { it.title.lowercase() },
            ),
        )
    }

    fun shutdown() {
        saveProgressNow()
        flushListenTime()
        player.release()
    }

    companion object {
        private const val PROGRESS_SAVE_INTERVAL_MS = 10_000L
    }
}
