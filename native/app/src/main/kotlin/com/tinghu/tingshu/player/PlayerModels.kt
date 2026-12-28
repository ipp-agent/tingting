package com.tinghu.tingshu.player

import com.tinghu.tingshu.core.Playable

/**
 * 一次播放请求。由 AppController 构造，PlayerController.play 消费。
 *
 * 每个请求自带 headers（Referer / Cookie / User-Agent 等），播放引擎按请求构造独立的
 * MediaSource，因此切章、切源时不会复用上一章的请求头或 MIME 类型。
 */
data class PlaybackRequest(
    val bookId: String,
    val sourceId: String,
    val bookTitle: String,
    val coverUrl: String = "",
    val chapterId: String,
    val chapterTitle: String,
    val playable: Playable,
    val durationHintMs: Long? = null,
)

/**
 * 播放器不可变状态快照。
 *
 * - [sleepRemainingMs]：倒计时睡眠剩余毫秒；null 表示未开启（按章结束暂停不在这里计时）。
 * - [sleepAtChapterEnd]：是否开启了「播完本章暂停」。
 * - [error]：最近一次播放失败的文案（中文可读）；开始新的播放或恢复成功后被清空。
 * - [volume]：setVolume 传入的请求值（0..3），实际 ExoPlayer 音量 = min(volume, 1)，
 *   超过 1 的部分通过 LoudnessEnhancer 做增益放大。
 * - [playing]：用户意图上的「正在播放」：play()/resume() 之后即为 true（即使还在缓冲），
 *   暂停、出错或播完为 false；[buffering] 单独表示是否在缓冲。
 */
data class PlayerSnapshot(
    val bookId: String? = null,
    val sourceId: String = "",
    val bookTitle: String = "",
    val coverUrl: String = "",
    val chapterId: String? = null,
    val chapterTitle: String = "",
    val playing: Boolean = false,
    val buffering: Boolean = false,
    val positionMs: Long = 0,
    val durationMs: Long = 0,
    val speed: Float = 1f,
    val volume: Float = 1f,
    val sleepRemainingMs: Long? = null,
    val sleepAtChapterEnd: Boolean = false,
    val error: String? = null,
    val live: Boolean = false,
    val external: Boolean = false,
)

/**
 * 播放回调。除 [onProgress] 外都在主线程回调。
 */
interface PlayerListener {
    /** 播放/暂停/缓冲/切章/速率/音量/定时等状态变化。不会为每次进度刷新而调用。 */
    fun onSnapshot(snapshot: PlayerSnapshot)

    /** 进度刷新，约每 250ms 一次（播放中）。 */
    fun onProgress(positionMs: Long, durationMs: Long)

    /** 当前章自然播完，或到达「跳过片尾」的结尾边界（此时播放器已暂停）。是否连播由 AppController 决定。 */
    fun onCompleted()

    /** 播放失败，中文可读文案。 */
    fun onError(message: String)

    /** kind == external 时回调，由 UI 打开外部页面；控制器不会播放。 */
    fun onExternalOpen(url: String, headers: Map<String, String>)

    /**
     * 通知栏 / 锁屏 / 耳机「上一章」。返回 true 表示已处理（AppController 切章），
     * 返回 false 时回退到播放器默认行为。默认不处理。
     */
    fun onPreviousChapter(): Boolean = false

    /**
     * 通知栏 / 锁屏 / 耳机「下一章」。返回 true 表示已处理（AppController 切章），
     * 返回 false 时回退到播放器默认行为。默认不处理。
     */
    fun onNextChapter(): Boolean = false
}
