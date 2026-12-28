package com.tinghu.tingshu.player

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Intent
import android.util.Log
import androidx.annotation.OptIn
import androidx.core.app.NotificationCompat
import androidx.media3.common.ForwardingPlayer
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.tinghu.tingshu.MainActivity

/**
 * 前台播放服务（MediaSessionService）。
 *
 * - 持有进程内唯一的 [PlaybackEngine] 的 ExoPlayer，并用 MediaSession 对外暴露（通知栏 /
 *   锁屏 / 蓝牙耳机 / 系统媒体面板）；[onGetSession] 返回该 MediaSession。
 * - 媒体通知由 Media3 的 [DefaultMediaNotificationProvider] 自动维护（标题=章名、副标题=书名、
 *   封面=MediaMetadata.artworkUri、按钮=上一章/播放暂停/下一章，上一章/下一章经
 *   [ChapterForwardingPlayer] 转发给 [PlayerListener.onPreviousChapter] /
 *   [PlayerListener.onNextChapter]，由 AppController 切章）。
 * - 点击通知通过 `setSessionActivity`（FLAG_IMMUTABLE）回到 [MainActivity]。
 * - `ACTION_START` 时先 `startForeground` 一条占位通知，满足 startForegroundService 的 5 秒约定，
 *   随后由 Media3 在播放期间换成带控制按钮的媒体通知。
 *
 * 播放状态本身保存在 [PlaybackEngine] 单例里，因此 Activity 退出、服务被系统回收后重建时
 * 播放进度和设置不会丢失。
 */
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {

    private var engine: PlaybackEngine? = null
    private var session: MediaSession? = null
    private var sessionPlayer: ChapterForwardingPlayer? = null

    override fun onCreate() {
        super.onCreate()
        val eng = PlaybackEngine.get(applicationContext)
        engine = eng

        val forwarding = ChapterForwardingPlayer(eng.player, eng)
        sessionPlayer = forwarding

        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val sessionActivity = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val s = MediaSession.Builder(this, forwarding)
            .setId(SESSION_ID)
            .setSessionActivity(sessionActivity)
            .setCallback(sessionCallback)
            .build()
        session = s
        eng.attachSession(s)
        try {
            setMediaNotificationProvider(DefaultMediaNotificationProvider(this))
        } catch (t: Throwable) {
            Log.w(TAG, "setMediaNotificationProvider failed", t)
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val result = try {
            super.onStartCommand(intent, flags, startId)
        } catch (t: Throwable) {
            Log.w(TAG, "super.onStartCommand failed", t)
            START_STICKY
        }
        when (intent?.action) {
            ACTION_START -> enterForeground()
            ACTION_PAUSE -> engine?.pause()
            ACTION_RESUME -> engine?.resume()
            ACTION_PREV -> engine?.onUserPrevious()
            ACTION_NEXT -> engine?.onUserNext()
            ACTION_STOP -> {
                engine?.stop()
                stopForegroundCompat()
                stopSelf()
            }
        }
        return result
    }

    override fun onDestroy() {
        val s = session
        session = null
        sessionPlayer = null
        engine?.detachSession(s)
        // 注意：ChapterForwardingPlayer.release() 会转发到 ExoPlayer.release()，
        // 因此这里不能调用它；ExoPlayer 的生命周期只由 PlaybackEngine.release() 管理。
        super.onDestroy()
    }

    // ------------------------------------------------------------ 前台通知

    private fun enterForeground() {
        try {
            startForeground(NOTIFICATION_ID, buildPlaceholderNotification())
        } catch (t: Throwable) {
            Log.w(TAG, "startForeground failed", t)
        }
    }

    private fun stopForegroundCompat() {
        try {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } catch (t: Throwable) {
            Log.w(TAG, "stopForeground failed", t)
        }
    }

    /**
     * 占位通知：ACTION_START 后到 Media3 媒体通知接管前的过渡（也用于暂停状态下的前台保活）。
     * 与 Media3 默认通知共用 channel `default_channel_id` 和 id 1001，避免出现两条通知。
     */
    private fun buildPlaceholderNotification(): Notification {
        val nm = getSystemService(NotificationManager::class.java)
        if (nm != null && nm.getNotificationChannel(CHANNEL_ID) == null) {
            val channel = NotificationChannel(CHANNEL_ID, "播放控制", NotificationManager.IMPORTANCE_LOW)
            channel.description = "听书播放控制与进度"
            channel.setShowBadge(false)
            nm.createNotificationChannel(channel)
        }
        val snap = engine?.snapshot ?: PlayerSnapshot()
        val title = snap.bookTitle.ifBlank { "拾音听书" }
        val text = snap.chapterTitle.ifBlank { "准备播放" }
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val contentIntent = PendingIntent.getActivity(
            this,
            1,
            launchIntent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        // 通知小图标必须是纯 alpha 的白色图标：优先用 Media3 自带的小图标资源（随依赖打包），
        // 不能用 applicationInfo.icon（可能是自适应启动图标，部分 ROM 会崩溃或显示异常）。
        val media3Icon = resources.getIdentifier(
            "media3_notification_small_icon", "drawable", packageName,
        )
        val smallIcon = if (media3Icon != 0) media3Icon else android.R.drawable.ic_media_play
        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(smallIcon)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(contentIntent)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setSilent(true)
            .setShowWhen(false)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .build()
    }

    // ------------------------------------------------------------ MediaSession 回调

    private val sessionCallback = object : MediaSession.Callback {
        override fun onConnect(
            session: MediaSession,
            controller: MediaSession.ControllerInfo,
        ): MediaSession.ConnectionResult {
            return MediaSession.ConnectionResult.AcceptedResultBuilder(session).build()
        }
    }

    /**
     * 让 MediaSession 认为「上一章 / 下一章」命令始终可用，并把这两个动作转给引擎
     * （引擎会调用 [PlayerListener.onPreviousChapter] / [PlayerListener.onNextChapter]，
     * 由 AppController 切章）。通知栏、锁屏、耳机按键都会走这里。
     */
    private class ChapterForwardingPlayer(
        player: Player,
        private val engine: PlaybackEngine,
    ) : ForwardingPlayer(player) {
        override fun getAvailableCommands(): Player.Commands =
            super.getAvailableCommands().buildUpon()
                .add(Player.COMMAND_SEEK_TO_PREVIOUS)
                .add(Player.COMMAND_SEEK_TO_NEXT)
                .build()

        override fun seekToPrevious() {
            engine.onUserPrevious()
        }

        override fun seekToNext() {
            engine.onUserNext()
        }

        override fun seekToPreviousMediaItem() {
            engine.onUserPrevious()
        }

        override fun seekToNextMediaItem() {
            engine.onUserNext()
        }
    }

    companion object {
        private const val TAG = "PlaybackService"

        /** 拉起前台服务并显示通知。 */
        const val ACTION_START = "com.tinghu.tingshu.player.action.START"
        const val ACTION_PAUSE = "com.tinghu.tingshu.player.action.PAUSE"
        const val ACTION_RESUME = "com.tinghu.tingshu.player.action.RESUME"
        const val ACTION_PREV = "com.tinghu.tingshu.player.action.PREV"
        const val ACTION_NEXT = "com.tinghu.tingshu.player.action.NEXT"
        const val ACTION_STOP = "com.tinghu.tingshu.player.action.STOP"

        /** 与 Media3 DefaultMediaNotificationProvider 的默认通知 id / channel id 保持一致。 */
        const val NOTIFICATION_ID = 1001
        const val CHANNEL_ID = "default_channel_id"
        const val SESSION_ID = "tingshu_playback"

        /** 供 UI 在需要时直接发送服务指令（例如通知栏不可用时的兜底）。 */
        fun intentFor(context: android.content.Context, action: String): Intent =
            Intent(action).setComponent(ComponentName(context, PlaybackService::class.java))
    }
}
