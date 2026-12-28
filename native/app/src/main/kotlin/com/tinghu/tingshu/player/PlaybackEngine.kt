package com.tinghu.tingshu.player

import android.content.Context
import android.media.AudioManager
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Log
import androidx.annotation.OptIn
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.MimeTypes
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.DefaultHttpDataSource
import androidx.media3.datasource.HttpDataSource
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.session.MediaSession
import com.tinghu.tingshu.core.AppHttpClient
import com.tinghu.tingshu.core.PlayableKind
import java.util.concurrent.CountDownLatch
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.roundToInt

/** DASH 模块缺失或媒体源不受支持时抛出，文案直接展示给用户。 */
private class UnsupportedMediaException(message: String, cause: Throwable? = null) : Exception(message, cause)

/**
 * 播放引擎：进程内单例，持有 ExoPlayer 与全部播放状态。
 *
 * - 所有状态变更都在主线程串行执行（从其他线程调用时 post 到主线程；只有 [get] 与 [release]
 *   会在非主线程调用时阻塞等待，保证 ExoPlayer 的线程约束）。
 * - [PlaybackService] 通过 [attachSession] 挂上 MediaSession；[PlayerController] 通过
 *   [get] 直接拿到同一个实例，因此 UI 不需要 MediaController。
 * - 所有回调（[PlayerListener]）都在主线程触发。
 */
@OptIn(UnstableApi::class)
internal class PlaybackEngine private constructor(private val appContext: Context) {

    companion object {
        private const val TAG = "PlaybackEngine"
        private const val DASH_FACTORY_CLASS = "androidx.media3.exoplayer.dash.DashMediaSource\$Factory"
        private const val DASH_UNSUPPORTED_MESSAGE = "当前版本暂不支持 DASH 音频流，请更新应用或切换音源"

        @Volatile
        private var instance: PlaybackEngine? = null
        private val lock = Any()

        /** 获取（必要时在主线程创建）进程内唯一引擎。可在任意线程调用。 */
        fun get(context: Context): PlaybackEngine {
            instance?.let { return it }
            synchronized(lock) {
                instance?.let { return it }
                val app = context.applicationContext ?: context
                val ref = AtomicReference<PlaybackEngine>()
                runOnMainBlocking { ref.set(PlaybackEngine(app)) }
                val created = ref.get()
                instance = created
                return created
            }
        }

        fun clearInstance(engine: PlaybackEngine) {
            synchronized(lock) {
                if (instance === engine) instance = null
            }
        }

        private fun runOnMainBlocking(block: () -> Unit) {
            if (Looper.myLooper() == Looper.getMainLooper()) {
                block()
                return
            }
            val latch = CountDownLatch(1)
            Handler(Looper.getMainLooper()).post {
                try {
                    block()
                } finally {
                    latch.countDown()
                }
            }
            try {
                latch.await()
            } catch (_: InterruptedException) {
                Thread.currentThread().interrupt()
            }
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())

    /** ExoPlayer 实例；服务里的 MediaSession 直接包装它（经 ChapterForwardingPlayer 转发上一章/下一章）。 */
    val player: ExoPlayer = ExoPlayer.Builder(appContext).build()

    @Volatile
    var snapshot: PlayerSnapshot = PlayerSnapshot()
        private set

    private var listener: PlayerListener? = null
    @Volatile
    private var currentRequest: PlaybackRequest? = null
    /** stop() 之后为 true：保留 currentRequest 以便 resume() 续播，但 ExoPlayer 媒体已清空。 */
    private var stopped = false
    private var session: MediaSession? = null
    private var released = false

    // ------------------------------ 用户设置（跨章节保留）
    private var speed = 1f
    private var volume = 1f
    private var skipSilence = false
    private var currentEffect = AudioEffectId.NONE
    private var introMs = 0L
    private var outroMs = 0L

    // ------------------------------ 运行状态
    private var completedHandled = false
    private var errorMessage: String? = null
    private var tickerScheduled = false

    // ------------------------------ 睡眠定时
    private var sleepDeadline: Long? = null
    private var sleepFadeGain = 1f
    private var sleepAtChapterEnd = false

    // ------------------------------ 音效（全部 try/catch，设备不支持时静默降级）
    private var audioSessionId = 0
    private var equalizer: Equalizer? = null
    private var bassBoost: BassBoost? = null
    private var loudnessEnhancer: LoudnessEnhancer? = null

    init {
        try {
            player.setAudioAttributes(AudioAttributes.DEFAULT, /* handleAudioFocus = */ true)
            player.setHandleAudioBecomingNoisy(true)
            player.setWakeMode(C.WAKE_MODE_NETWORK)
            player.setPlaybackSpeed(speed)
            player.setSkipSilenceEnabled(skipSilence)
        } catch (t: Throwable) {
            Log.w(TAG, "init player settings failed", t)
        }
        // 固定一个音频会话 id，供 Equalizer / BassBoost / LoudnessEnhancer 使用。
        audioSessionId = try {
            val am = appContext.getSystemService(Context.AUDIO_SERVICE) as? AudioManager
            val id = am?.generateAudioSessionId() ?: 0
            if (id > 0) player.setAudioSessionId(id)
            id
        } catch (t: Throwable) {
            Log.w(TAG, "generate audio session failed", t)
            0
        }
    }

    // ================================================================ 主线程调度

    private fun onMain(block: () -> Unit) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            block()
        } else {
            mainHandler.post {
                if (!released) block()
            }
        }
    }

    // ================================================================ Player.Listener

    private val playerListener = object : Player.Listener {
        override fun onPlaybackStateChanged(playbackState: Int) {
            if (released) return
            when (playbackState) {
                Player.STATE_ENDED -> completeOnce()
                Player.STATE_READY -> {
                    applyAudioOutput()
                    refresh(emit = true)
                }
                else -> refresh(emit = true)
            }
        }

        override fun onPlayWhenReadyChanged(playWhenReady: Boolean, reason: Int) {
            if (released) return
            refresh(emit = true)
        }

        override fun onIsPlayingChanged(isPlaying: Boolean) {
            if (released) return
            refresh(emit = true)
        }

        override fun onPlayerError(error: PlaybackException) {
            if (released) return
            handlePlayerError(error)
        }
    }

    init {
        // 放在 playerListener 声明之后，确保属性已初始化。
        player.addListener(playerListener)
    }

    // ================================================================ 进度 / 睡眠定时器

    private val progressTicker = object : Runnable {
        override fun run() {
            if (released) {
                tickerScheduled = false
                return
            }
            tickProgress()
            if (!released && snapshot.playing) {
                mainHandler.postDelayed(this, PlayerLogic.PROGRESS_INTERVAL_MS)
            } else {
                tickerScheduled = false
            }
        }
    }

    private val sleepTicker = object : Runnable {
        override fun run() {
            if (released) return
            val deadline = sleepDeadline ?: return
            val remaining = PlayerLogic.sleepRemainingMs(deadline, SystemClock.elapsedRealtime()) ?: return
            if (remaining <= 0L) {
                // 到点：恢复音量并暂停
                sleepDeadline = null
                sleepFadeGain = 1f
                runCatching { player.pause() }
                applyAudioOutput()
                refresh(emit = true)
                return
            }
            val gain = PlayerLogic.sleepFadeGain(remaining)
            if (gain != sleepFadeGain) {
                sleepFadeGain = gain
                applyAudioOutput()
            }
            refresh(emit = true)
            val delay = if (remaining <= PlayerLogic.SLEEP_FADE_WINDOW_MS) 250L else PlayerLogic.SLEEP_TICK_MS
            mainHandler.postDelayed(this, maxOf(100L, minOf(delay, remaining)))
        }
    }

    private fun updateTicker(playing: Boolean) {
        if (released || !playing) {
            if (tickerScheduled) {
                mainHandler.removeCallbacks(progressTicker)
                tickerScheduled = false
            }
            return
        }
        if (!tickerScheduled) {
            tickerScheduled = true
            mainHandler.removeCallbacks(progressTicker)
            mainHandler.postDelayed(progressTicker, PlayerLogic.PROGRESS_INTERVAL_MS)
        }
    }

    private fun tickProgress() {
        val req = currentRequest ?: return
        if (released) return
        if (req.playable.kind == PlayableKind.external) return
        val durationMs = currentDurationMs(req)
        val rawPos = runCatching { player.currentPosition }.getOrDefault(snapshot.positionMs)
        val pos = PlayerLogic.sanitizePosition(rawPos, durationMs)
        if (pos != snapshot.positionMs || durationMs != snapshot.durationMs) {
            snapshot = snapshot.copy(
                positionMs = pos,
                durationMs = durationMs,
                sleepRemainingMs = PlayerLogic.sleepRemainingMs(sleepDeadline, SystemClock.elapsedRealtime()),
            )
        }
        listener?.onProgress(pos, durationMs)
        if (!req.playable.live && outroMs > 0L && !completedHandled &&
            PlayerLogic.shouldCompleteAtOutro(pos, durationMs, outroMs)
        ) {
            completeOnce()
        }
    }

    private fun currentDurationMs(req: PlaybackRequest): Long {
        val d = runCatching { player.duration }.getOrDefault(C.TIME_UNSET)
        return if (d > 0L) d else (req.durationHintMs ?: 0L).coerceAtLeast(0L)
    }

    // ================================================================ 快照

    /**
     * 按 ExoPlayer 的当前状态刷新 [snapshot]。只有内容变化且 [emit] 为 true 时才回调 onSnapshot，
     * 避免对同一个状态重复通知。
     */
    private fun refresh(emit: Boolean) {
        if (released) return
        val req = currentRequest
        val exoState = runCatching { player.playbackState }.getOrDefault(Player.STATE_IDLE)
        val playWhenReady = runCatching { player.playWhenReady }.getOrDefault(false)
        // stopped：调用了 stop() 后媒体已被清理，但保留 currentRequest 以便 resume() 从原位置续播；
        // 此时不再从 ExoPlayer 读取（已清零的）进度，沿用快照里的位置。
        val hasMedia = req != null && !snapshot.external && !stopped
        if (exoState == Player.STATE_READY && hasMedia) errorMessage = null

        val playing = hasMedia && playWhenReady && exoState != Player.STATE_IDLE
        val buffering = hasMedia && playing && exoState == Player.STATE_BUFFERING
        val durationMs = if (hasMedia) currentDurationMs(req!!) else snapshot.durationMs
        val positionMs = if (hasMedia) {
            val raw = runCatching { player.currentPosition }.getOrDefault(snapshot.positionMs)
            PlayerLogic.sanitizePosition(raw, durationMs)
        } else {
            snapshot.positionMs
        }
        val remaining = PlayerLogic.sleepRemainingMs(sleepDeadline, SystemClock.elapsedRealtime())

        val newSnapshot = snapshot.copy(
            playing = playing,
            buffering = buffering,
            positionMs = positionMs,
            durationMs = durationMs,
            speed = speed,
            volume = volume,
            sleepRemainingMs = remaining,
            sleepAtChapterEnd = sleepAtChapterEnd,
            error = errorMessage,
            live = if (req != null) req.playable.live else snapshot.live,
            external = if (req != null) req.playable.kind == PlayableKind.external else snapshot.external,
        )
        val changed = newSnapshot != snapshot
        snapshot = newSnapshot
        updateTicker(playing)
        if (emit && changed) listener?.onSnapshot(newSnapshot)
    }

    // ================================================================ 公开操作（均在主线程执行）

    fun setListener(l: PlayerListener?) {
        runOnMainBlocking {
            if (!released) listener = l
        }
    }

    fun play(request: PlaybackRequest) = onMain {
        if (released) return@onMain
        val playable = request.playable
        // 外部页面：不播放，停止当前播放并回调 UI。
        if (playable.kind == PlayableKind.external) {
            currentRequest = null
            stopped = false
            completedHandled = false
            errorMessage = null
            runCatching { player.stop() }
            runCatching { player.clearMediaItems() }
            updateTicker(false)
            snapshot = PlayerSnapshot(
                bookId = request.bookId,
                sourceId = request.sourceId,
                bookTitle = request.bookTitle,
                coverUrl = request.coverUrl,
                chapterId = request.chapterId,
                chapterTitle = request.chapterTitle,
                playing = false,
                buffering = false,
                positionMs = 0L,
                durationMs = 0L,
                speed = speed,
                volume = volume,
                sleepRemainingMs = PlayerLogic.sleepRemainingMs(sleepDeadline, SystemClock.elapsedRealtime()),
                sleepAtChapterEnd = sleepAtChapterEnd,
                error = null,
                live = playable.live,
                external = true,
            )
            listener?.onSnapshot(snapshot)
            listener?.onExternalOpen(playable.url, playable.headers)
            return@onMain
        }
        if (playable.url.isBlank()) {
            handleLocalError("音频地址为空，无法播放")
            return@onMain
        }

        val introStart = PlayerLogic.initialPlayPositionMs(introMs, request.durationHintMs, playable.live)
        val hintMs = (request.durationHintMs ?: 0L).coerceAtLeast(0L)
        completedHandled = false
        errorMessage = null
        currentRequest = request
        stopped = false
        snapshot = PlayerSnapshot(
            bookId = request.bookId,
            sourceId = request.sourceId,
            bookTitle = request.bookTitle,
            coverUrl = request.coverUrl,
            chapterId = request.chapterId,
            chapterTitle = request.chapterTitle,
            playing = true,
            buffering = true,
            positionMs = introStart,
            durationMs = hintMs,
            speed = speed,
            volume = volume,
            sleepRemainingMs = PlayerLogic.sleepRemainingMs(sleepDeadline, SystemClock.elapsedRealtime()),
            sleepAtChapterEnd = sleepAtChapterEnd,
            error = null,
            live = playable.live,
            external = false,
        )
        updateTicker(true)
        listener?.onSnapshot(snapshot)

        try {
            val mediaSource = buildMediaSource(request)
            runCatching { player.setPlaybackSpeed(speed) }
            runCatching { player.setSkipSilenceEnabled(skipSilence) }
            player.setMediaSource(mediaSource, /* resetPosition = */ true)
            if (introStart > 0L) runCatching { player.seekTo(introStart) }
            player.prepare()
            applyAudioOutput()
            player.play()
        } catch (t: Throwable) {
            val message = if (t is UnsupportedMediaException) {
                t.message ?: DASH_UNSUPPORTED_MESSAGE
            } else {
                PlayerLogic.describePlaybackError(t, null, null, t.message)
            }
            runCatching { player.stop() }
            runCatching { player.clearMediaItems() }
            errorMessage = message
            updateTicker(false)
            snapshot = snapshot.copy(playing = false, buffering = false, error = message)
            listener?.onSnapshot(snapshot)
            listener?.onError(message)
            return@onMain
        }
        refresh(emit = true)
    }

    fun pause() = onMain {
        if (released) return@onMain
        if (currentRequest == null) return@onMain
        runCatching { player.pause() }
        refresh(emit = true)
    }

    fun resume() = onMain {
        if (released) return@onMain
        val req = currentRequest ?: return@onMain
        if (req.playable.kind == PlayableKind.external) return@onMain
        errorMessage = null
        val state = runCatching { player.playbackState }.getOrDefault(Player.STATE_IDLE)
        val rawPos = runCatching { player.currentPosition }.getOrDefault(0L)
        val startPos = PlayerLogic.initialPlayPositionMs(introMs, req.durationHintMs, req.playable.live)
        val fallbackPos = if (stopped) snapshot.positionMs else 0L

        try {
            if (completedHandled || state == Player.STATE_ENDED) {
                completedHandled = false
                stopped = false
                runCatching { player.seekTo(startPos) }
                if (state != Player.STATE_READY && state != Player.STATE_BUFFERING) {
                    runCatching { player.prepare() }
                }
            } else if (state == Player.STATE_IDLE) {
                val hasMedia = runCatching { player.currentMediaItem != null }.getOrDefault(false)
                if (!hasMedia || stopped) {
                    player.setMediaSource(buildMediaSource(req), /* resetPosition = */ false)
                    runCatching { player.setPlaybackSpeed(speed) }
                }
                stopped = false
                val target = when {
                    fallbackPos > 0L -> fallbackPos
                    rawPos > 0L -> rawPos
                    else -> startPos
                }
                if (target > 0L) runCatching { player.seekTo(target) }
                runCatching { player.prepare() }
            }
            stopped = false
            player.play()
        } catch (t: Throwable) {
            handleLocalError(
                if (t is UnsupportedMediaException) t.message ?: DASH_UNSUPPORTED_MESSAGE
                else PlayerLogic.describePlaybackError(t, null, null, t.message),
            )
            return@onMain
        }
        applyAudioOutput()
        refresh(emit = true)
    }

    fun stop() = onMain {
        if (released) return@onMain
        val req = currentRequest
        val lastPosition = if (req != null && !snapshot.external && !stopped) {
            PlayerLogic.sanitizePosition(
                runCatching { player.currentPosition }.getOrDefault(snapshot.positionMs),
                currentDurationMs(req),
            )
        } else {
            snapshot.positionMs
        }
        completedHandled = false
        // 保留 currentRequest：AppController.stop() 之后 UI 再次点播放会调用 resume()，
        // 引擎需要据此重建媒体源并从 lastPosition 续播。
        stopped = true
        errorMessage = null
        sleepDeadline = null
        sleepFadeGain = 1f
        sleepAtChapterEnd = false
        mainHandler.removeCallbacks(sleepTicker)
        runCatching { player.stop() }
        runCatching { player.clearMediaItems() }
        updateTicker(false)
        snapshot = snapshot.copy(
            playing = false,
            buffering = false,
            positionMs = lastPosition,
            live = if (req != null) req.playable.live else snapshot.live,
            external = false,
            error = null,
            sleepRemainingMs = null,
            sleepAtChapterEnd = false,
        )
        applyAudioOutput()
        listener?.onSnapshot(snapshot)
    }

    /** 是否存在可续播的请求（非 external）。供 [PlayerController] 判断是否需要拉起前台服务。 */
    fun canResume(): Boolean {
        val req = currentRequest ?: return false
        return req.playable.kind != PlayableKind.external
    }

    fun seekTo(positionMs: Long) = onMain {
        if (released) return@onMain
        val req = currentRequest ?: return@onMain
        if (req.playable.live || snapshot.external) return@onMain
        seekInternal(positionMs)
    }

    private fun seekInternal(positionMs: Long) {
        val req = currentRequest ?: return
        val dur = currentDurationMs(req)
        val target = PlayerLogic.clampSeekTarget(positionMs, dur)
        completedHandled = false
        runCatching { player.seekTo(target) }
        snapshot = snapshot.copy(positionMs = target)
        refresh(emit = true)
        listener?.onProgress(target, snapshot.durationMs)
    }

    fun seekBy(deltaMs: Long) = onMain {
        if (released) return@onMain
        val req = currentRequest ?: return@onMain
        if (req.playable.live || snapshot.external) return@onMain
        val current = PlayerLogic.sanitizePosition(
            runCatching { player.currentPosition }.getOrDefault(snapshot.positionMs),
            currentDurationMs(req),
        )
        seekInternal(current + deltaMs)
    }

    fun setSpeed(newSpeed: Float) = onMain {
        if (released) return@onMain
        val s = PlayerLogic.clampSpeed(newSpeed)
        speed = s
        runCatching { player.setPlaybackSpeed(s) }
        refresh(emit = true)
    }

    fun setVolume(newVolume: Float) = onMain {
        if (released) return@onMain
        volume = PlayerLogic.clampVolume(newVolume)
        applyAudioOutput()
        refresh(emit = true)
    }

    fun setAudioEffect(effect: String) = onMain {
        if (released) return@onMain
        currentEffect = PlayerLogic.normalizeEffect(effect)
        applyAudioOutput()
    }

    fun setSkipSilence(enabled: Boolean) = onMain {
        if (released) return@onMain
        skipSilence = enabled
        runCatching { player.setSkipSilenceEnabled(enabled) }
    }

    fun setSkipIntroOutro(introMs: Long, outroMs: Long) = onMain {
        if (released) return@onMain
        this.introMs = introMs.coerceAtLeast(0L)
        this.outroMs = outroMs.coerceAtLeast(0L)
    }

    fun setSleepTimer(minutes: Int) = onMain {
        if (released) return@onMain
        mainHandler.removeCallbacks(sleepTicker)
        if (minutes <= 0) {
            sleepDeadline = null
            sleepFadeGain = 1f
            applyAudioOutput()
        } else {
            sleepDeadline = SystemClock.elapsedRealtime() + minutes.toLong() * 60_000L
            sleepFadeGain = 1f
            mainHandler.postDelayed(sleepTicker, PlayerLogic.SLEEP_TICK_MS)
        }
        refresh(emit = true)
    }

    fun setSleepAtChapterEnd(enabled: Boolean) = onMain {
        if (released) return@onMain
        sleepAtChapterEnd = enabled
        refresh(emit = true)
    }

    /** 通知栏/耳机「上一章」：优先交给 AppController；未接管时回到本章开头。 */
    fun onUserPrevious() = onMain {
        if (released) return@onMain
        val handled = listener?.onPreviousChapter() ?: false
        if (!handled) {
            val req = currentRequest ?: return@onMain
            if (!req.playable.live && !snapshot.external) {
                val pos = runCatching { player.currentPosition }.getOrDefault(0L)
                if (pos > 3_000L) seekInternal(0L)
            }
        }
    }

    /** 通知栏/耳机「下一章」：交给 AppController；未接管时不做任何事。 */
    fun onUserNext() = onMain {
        if (released) return@onMain
        listener?.onNextChapter()
    }

    // ================================================================ 完成 / 错误

    private fun completeOnce() {
        if (released) return
        if (currentRequest == null) return
        if (completedHandled) return
        completedHandled = true
        // 「播完当前章暂停」是一次性的：触发后自动清除，下一次仍需重新开启。
        sleepAtChapterEnd = false
        runCatching { player.pause() }
        refresh(emit = true)
        val s = snapshot
        listener?.onProgress(s.positionMs, s.durationMs)
        listener?.onCompleted()
    }

    private fun handlePlayerError(error: PlaybackException) {
        val httpCode = runCatching {
            var c: Throwable? = error
            var depth = 0
            var code: Int? = null
            while (c != null && depth < 12) {
                if (c is HttpDataSource.InvalidResponseCodeException) {
                    code = c.responseCode
                    break
                }
                c = c.cause
                depth++
            }
            code
        }.getOrNull()
        val message = PlayerLogic.describePlaybackError(error, httpCode, error.errorCodeName, error.message)
        errorMessage = message
        runCatching { player.pause() }
        updateTicker(false)
        snapshot = snapshot.copy(playing = false, buffering = false, error = message)
        listener?.onSnapshot(snapshot)
        listener?.onError(message)
    }

    private fun handleLocalError(message: String) {
        errorMessage = message
        completedHandled = false
        currentRequest = null
        stopped = false
        runCatching { player.stop() }
        runCatching { player.clearMediaItems() }
        updateTicker(false)
        snapshot = snapshot.copy(playing = false, buffering = false, error = message)
        listener?.onSnapshot(snapshot)
        listener?.onError(message)
    }

    // ================================================================ 媒体源 / 请求头

    private fun buildMediaSource(request: PlaybackRequest): MediaSource {
        val playable = request.playable
        val url = playable.url.trim()
        if (url.isEmpty()) throw UnsupportedMediaException("音频地址为空，无法播放")

        val headers = playable.headers
        val userAgent = PlayerLogic.resolveUserAgent(
            headers,
            runCatching { AppHttpClient.USER_AGENT }.getOrNull(),
        )
        val cleanHeaders = PlayerLogic.sanitizeHttpHeaders(headers)
        val httpFactory = DefaultHttpDataSource.Factory()
            .setUserAgent(userAgent)
            .setConnectTimeoutMs(15_000)
            .setReadTimeoutMs(20_000)
            .setAllowCrossProtocolRedirects(true)
        if (cleanHeaders.isNotEmpty()) {
            httpFactory.setDefaultRequestProperties(cleanHeaders)
        }
        val dataSourceFactory: androidx.media3.datasource.DataSource.Factory =
            DefaultDataSource.Factory(appContext, httpFactory)

        val metadata = MediaMetadata.Builder()
            .setTitle(request.chapterTitle)
            .setArtist(request.bookTitle)
            .setAlbumTitle(request.bookTitle)
            .apply {
                if (request.coverUrl.isNotBlank()) {
                    runCatching { setArtworkUri(Uri.parse(request.coverUrl)) }
                }
            }
            .build()
        val itemBuilder = MediaItem.Builder()
            .setMediaId(request.chapterId)
            .setUri(Uri.parse(url))
            .setMediaMetadata(metadata)

        val mime: String? = when (playable.kind) {
            PlayableKind.dashAudio -> MimeTypes.APPLICATION_MPD
            PlayableKind.stream -> {
                val given = playable.mimeType?.trim().orEmpty()
                when {
                    given.isNotEmpty() -> given
                    url.substringBefore('?').substringBefore('#').endsWith(".m3u8", ignoreCase = true) ->
                        MimeTypes.APPLICATION_M3U8
                    else -> null
                }
            }
            else -> playable.mimeType?.trim()?.takeIf { it.isNotEmpty() }
        }
        if (!mime.isNullOrEmpty()) itemBuilder.setMimeType(mime)
        if (playable.live) {
            itemBuilder.setLiveConfiguration(MediaItem.LiveConfiguration.Builder().build())
        }
        val item = itemBuilder.build()

        if (playable.kind == PlayableKind.dashAudio) {
            val dashAvailable = runCatching { Class.forName(DASH_FACTORY_CLASS) }.isSuccess
            if (!dashAvailable) throw UnsupportedMediaException(DASH_UNSUPPORTED_MESSAGE)
        }
        return try {
            // DefaultMediaSourceFactory 按 MIME 选择 HLS / DASH / 渐进式媒体源；
            // 每次播放都新建工厂与数据源 → 每个 Playable 的请求头/UA/MIME 互相隔离。
            DefaultMediaSourceFactory(dataSourceFactory).createMediaSource(item)
        } catch (t: Throwable) {
            if (playable.kind == PlayableKind.dashAudio) {
                throw UnsupportedMediaException(DASH_UNSUPPORTED_MESSAGE, t)
            }
            throw t
        }
    }

    // ================================================================ 音量 / 音效

    /**
     * 把「音量倍率 + 音效预设 + 睡眠淡出」应用到 ExoPlayer 音量、Equalizer、BassBoost、
     * LoudnessEnhancer。任何系统音效对象创建/设置失败都静默降级，不影响播放。
     */
    private fun applyAudioOutput() {
        if (released) return
        val gain = sleepFadeGain.coerceIn(0f, 1f)
        val base = PlayerLogic.playerVolume(volume)
        runCatching { player.volume = (base * gain).coerceIn(0f, 1f) }
        val effectiveVolume = volume * gain

        // Equalizer：按预设的参考频点增益插值到设备实际频段。
        try {
            val eq = ensureEqualizer()
            if (eq != null) {
                val count = eq.numberOfBands
                val range = eq.bandLevelRange
                val hasNonZero = PlayerLogic.presetBandGainsDb(currentEffect).any { kotlin.math.abs(it) > 1e-6 }
                if (count > 0 && hasNonZero && range != null && range.size >= 2) {
                    for (i in 0 until count) {
                        val freqHz = eq.getCenterFreq(i.toShort()) / 1000.0
                        val gainDb = PlayerLogic.bandGainAt(currentEffect, freqHz)
                        val level = (gainDb * 100.0).roundToInt()
                            .coerceIn(range[0].toInt(), range[1].toInt())
                            .toShort()
                        eq.setBandLevel(i.toShort(), level)
                    }
                    eq.enabled = true
                } else {
                    eq.enabled = false
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "apply equalizer failed", t)
        }

        // BassBoost：仅 bass 预设开启，强度 700/1000。
        try {
            val bb = ensureBassBoost()
            if (bb != null) {
                if (currentEffect == AudioEffectId.BASS) {
                    // BassBoost 强度范围固定为 0..1000（Android 文档）。
                    bb.setStrength(700.toShort())
                    bb.enabled = true
                } else {
                    bb.enabled = false
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "apply bass boost failed", t)
        }

        // LoudnessEnhancer：音量 > 1 的增益放大（最多 3x ≈ +955mB），以及预设自带的响度补偿。
        try {
            val le = ensureLoudnessEnhancer()
            if (le != null) {
                val target = PlayerLogic.loudnessTargetMillibels(currentEffect, effectiveVolume)
                if (target > 0) {
                    le.setTargetGain(target)
                    le.enabled = true
                } else {
                    le.enabled = false
                }
            }
        } catch (t: Throwable) {
            Log.w(TAG, "apply loudness enhancer failed", t)
        }
    }

    private fun ensureEqualizer(): Equalizer? {
        equalizer?.let { return it }
        val created = try {
            Equalizer(0, audioSessionId)
        } catch (t: Throwable) {
            Log.w(TAG, "create Equalizer failed", t)
            null
        }
        equalizer = created
        return created
    }

    private fun ensureBassBoost(): BassBoost? {
        bassBoost?.let { return it }
        val created = try {
            BassBoost(0, audioSessionId)
        } catch (t: Throwable) {
            Log.w(TAG, "create BassBoost failed", t)
            null
        }
        bassBoost = created
        return created
    }

    private fun ensureLoudnessEnhancer(): LoudnessEnhancer? {
        loudnessEnhancer?.let { return it }
        val created = try {
            LoudnessEnhancer(audioSessionId)
        } catch (t: Throwable) {
            Log.w(TAG, "create LoudnessEnhancer failed", t)
            null
        }
        loudnessEnhancer = created
        return created
    }

    private fun releaseAudioEffects() {
        runCatching { equalizer?.release() }
        runCatching { bassBoost?.release() }
        runCatching { loudnessEnhancer?.release() }
        equalizer = null
        bassBoost = null
        loudnessEnhancer = null
    }

    // ================================================================ MediaSession / 生命周期

    fun attachSession(newSession: MediaSession) = onMain {
        if (released) {
            runCatching { newSession.release() }
            return@onMain
        }
        val old = session
        session = newSession
        if (old != null && old !== newSession) {
            runCatching { old.release() }
        }
    }

    fun detachSession(detaching: MediaSession?) = onMain {
        if (session != null && session === detaching) {
            val s = session
            session = null
            runCatching { s?.release() }
        }
    }

    /**
     * 释放引擎。会阻塞等待主线程执行完毕（可从任意线程调用）。
     * 释放后该实例不可再用，调用方需用 [clearInstance] 清理单例。
     */
    fun release() {
        runOnMainBlocking {
            if (released) return@runOnMainBlocking
            released = true
            mainHandler.removeCallbacksAndMessages(null)
            tickerScheduled = false
            sleepDeadline = null
            currentRequest = null
            listener = null
            val s = session
            session = null
            runCatching { s?.release() }
            releaseAudioEffects()
            runCatching { player.removeListener(playerListener) }
            runCatching { player.release() }
        }
    }
}
