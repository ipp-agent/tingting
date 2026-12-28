package com.tinghu.tingshu.player

import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.core.content.ContextCompat
import com.tinghu.tingshu.core.PlayableKind

/**
 * 播放控制器：UI / AppController 唯一的播放入口，无需 MediaController 即可直接控制。
 *
 * 它只是进程内单例 [PlaybackEngine] 的薄封装：
 * - 非 external 的 [play] 会先通过 `startForegroundService` 拉起前台 [PlaybackService]
 *   （持有 MediaSession 与媒体通知），再把请求交给引擎；Activity 退出后播放继续。
 * - 所有状态变更都在主线程同步执行（主线程调用立即生效；其他线程调用会 post 到主线程）。
 * - 回调通过 [setListener] 设置；同一时刻只有一个监听者。
 * - 用完后调用 [release] 释放引擎、音效对象与前台服务。
 *
 * @param context 任意 Context（内部取 applicationContext）。
 * @param listener 可选的初始监听者，等价于构造后立即调用 [setListener]。
 */
class PlayerController(
    context: Context,
    listener: PlayerListener? = null,
) {
    private val appContext: Context = context.applicationContext ?: context
    private val engine: PlaybackEngine = PlaybackEngine.get(appContext)

    init {
        if (listener != null) engine.setListener(listener)
    }

    // ------------------------------------------------------------ 监听

    fun setListener(listener: PlayerListener?) {
        engine.setListener(listener)
    }

    // ------------------------------------------------------------ 播放控制

    fun play(request: PlaybackRequest) {
        if (request.playable.kind != PlayableKind.external) {
            ensureServiceStarted()
        }
        engine.play(request)
    }

    fun pause() {
        engine.pause()
    }

    fun resume() {
        // 没有可续播的请求时不要拉起前台服务，避免留下一条永远不会被媒体通知替换的占位通知。
        if (engine.canResume()) ensureServiceStarted()
        engine.resume()
    }

    fun stop() {
        engine.stop()
    }

    fun seekTo(positionMs: Long) {
        engine.seekTo(positionMs)
    }

    fun seekBy(deltaMs: Long) {
        engine.seekBy(deltaMs)
    }

    // ------------------------------------------------------------ 设置

    fun setSpeed(speed: Float) {
        engine.setSpeed(speed)
    }

    /** 0..1 直接作为 ExoPlayer 音量；大于 1 的部分用 LoudnessEnhancer 增益放大（最大 3x）。 */
    fun setVolume(volume: Float) {
        engine.setVolume(volume)
    }

    /** "none" | "bass" | "clarity" | "vocal" | "night"；也兼容设置页的 standard / voice / treble。 */
    fun setAudioEffect(effect: String) {
        engine.setAudioEffect(effect)
    }

    fun setSkipSilence(enabled: Boolean) {
        engine.setSkipSilence(enabled)
    }

    /** 开始播放时跳过片头 [introMs]；播到「总时长 - outroMs」时自动暂停并回调 onCompleted。 */
    fun setSkipIntroOutro(introMs: Long, outroMs: Long) {
        engine.setSkipIntroOutro(introMs, outroMs)
    }

    /** 睡眠定时（分钟）；0 关闭。到点自动暂停，最后 10 秒音量淡出。 */
    fun setSleepTimer(minutes: Int) {
        engine.setSleepTimer(minutes)
    }

    /** 播完当前章暂停（一次性：触发后自动复位）。 */
    fun setSleepAtChapterEnd(enabled: Boolean) {
        engine.setSleepAtChapterEnd(enabled)
    }

    // ------------------------------------------------------------ 快照 / 释放

    /** 当前不可变快照；可在任意线程读取（@Volatile）。 */
    fun snapshot(): PlayerSnapshot = engine.snapshot

    /**
     * 释放播放器与前台服务。调用后该控制器不可再用；AppController 退出时调用。
     */
    fun release() {
        val inst = engine
        inst.release()
        PlaybackEngine.clearInstance(inst)
        try {
            appContext.stopService(Intent(appContext, PlaybackService::class.java))
        } catch (t: Throwable) {
            Log.w(TAG, "stopService failed", t)
        }
    }

    private fun ensureServiceStarted() {
        try {
            val intent = Intent(appContext, PlaybackService::class.java).setAction(PlaybackService.ACTION_START)
            ContextCompat.startForegroundService(appContext, intent)
        } catch (t: Throwable) {
            // 后台启动前台服务受系统限制时只影响通知栏/保活，进程内播放仍可继续（应用在前台时）。
            Log.w(TAG, "startForegroundService failed", t)
        }
    }

    private companion object {
        const val TAG = "PlayerController"
    }
}
