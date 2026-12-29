package com.tinghu.tingshu_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

/**
 * 播放通知依赖两条链路：
 * 1) 清单里声明 POST_NOTIFICATIONS（Android 13+ 必须）；
 * 2) 运行时向用户申请，否则通知会被系统直接吞掉。
 *
 * 这里用一个很小的 MethodChannel 暴露「查询 / 申请 / 跳设置」三个方法，
 * 避免为一个权限引入整套 permission_handler。
 */
class MainActivity : AudioServiceActivity() {

    private val channelName = "com.tinghu.tingshu_app/notifications"
    private val permissionRequestCode = 4101
    private val TEST_CHANNEL_ID = "com.tinghu.tingshu_app.audio"
    private val TEST_NOTIFICATION_ID = 9001
    private val sharedFileChannelName = "com.tinghu.tingshu_app/shared_files"
    private var pendingResult: MethodChannel.Result? = null
    private var sharedFileChannel: MethodChannel? = null
    private var pendingSharedFile: String? = null

    companion object {
        // 测试通知按钮的广播 action：点按钮仅模拟媒体按键，验证通知交互样式。
        private const val ACTION_TEST_PREVIOUS = "com.tinghu.tingshu_app.TEST_PREVIOUS"
        private const val ACTION_TEST_PLAY_PAUSE = "com.tinghu.tingshu_app.TEST_PLAY_PAUSE"
        private const val ACTION_TEST_NEXT = "com.tinghu.tingshu_app.TEST_NEXT"
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "areEnabled" -> result.success(areNotificationsEnabled())
                    "request" -> requestNotificationPermission(result)
                    "openSettings" -> {
                        openNotificationSettings()
                        result.success(null)
                    }
                    "showTest" -> result.success(showTestNotification())
                    else -> result.notImplemented()
                }
            }

        pendingSharedFile = extractSharedFile(intent)
        sharedFileChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            sharedFileChannelName,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeInitialSharedFile" -> {
                        result.success(pendingSharedFile)
                        pendingSharedFile = null
                    }
                    "cacheSharedFile" -> {
                        val uri = call.argument<String>("uri")
                        if (uri.isNullOrBlank()) {
                            result.error("invalid_uri", "文件地址为空", null)
                        } else {
                            Thread {
                                try {
                                    val cached = cacheSharedFile(uri)
                                    runOnUiThread { result.success(cached) }
                                } catch (error: Exception) {
                                    runOnUiThread {
                                        result.error(
                                            "import_failed",
                                            error.message ?: "无法读取分享文件",
                                            null,
                                        )
                                    }
                                }
                            }.start()
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val shared = extractSharedFile(intent) ?: return
        if (sharedFileChannel == null) {
            pendingSharedFile = shared
        } else {
            sharedFileChannel?.invokeMethod("sharedFile", shared)
        }
    }

    /** 接收测试通知的媒体按钮广播。 */
    private val testActionReceiver = object : android.content.BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            when (intent.action) {
                ACTION_TEST_PREVIOUS, ACTION_TEST_PLAY_PAUSE, ACTION_TEST_NEXT -> {
                    androidx.core.app.NotificationManagerCompat.from(context)
                        .cancel(TEST_NOTIFICATION_ID)
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        val filter = android.content.IntentFilter().apply {
            addAction(ACTION_TEST_PREVIOUS)
            addAction(ACTION_TEST_PLAY_PAUSE)
            addAction(ACTION_TEST_NEXT)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(testActionReceiver, filter, RECEIVER_NOT_EXPORTED)
        } else {
            registerReceiver(testActionReceiver, filter)
        }
    }

    override fun onStop() {
        super.onStop()
        runCatching { unregisterReceiver(testActionReceiver) }
    }

    override fun onDestroy() {
        runCatching { unregisterReceiver(testActionReceiver) }
        super.onDestroy()
    }

    private fun extractSharedFile(source: Intent?): String? {
        val uri = when (source?.action) {
            Intent.ACTION_VIEW -> source.data
            Intent.ACTION_SEND -> {
                @Suppress("DEPRECATION")
                source.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            }
            else -> null
        } ?: return null
        if (uri.scheme != "content" && uri.scheme != "file") return null
        if (uri.scheme == "content") {
            try {
                contentResolver.takePersistableUriPermission(
                    uri,
                    Intent.FLAG_GRANT_READ_URI_PERMISSION,
                )
            } catch (_: SecurityException) {
                // 临时授权也允许本次导入，复制后不再依赖原 URI。
            }
        }
        return uri.toString()
    }

    private fun cacheSharedFile(uriText: String): Map<String, String> {
        val uri = Uri.parse(uriText)
        val displayName = queryDisplayName(uri)
            ?.replace(Regex("[\\\\/:*?\"<>|]"), "_")
            ?.takeIf { it.isNotBlank() }
            ?: "shared-file"
        val directory = File(cacheDir, "shared_imports").apply { mkdirs() }
        val target = File(directory, "${UUID.randomUUID()}-$displayName")
        val input = if (uri.scheme == "file") {
            File(uri.path ?: throw IllegalArgumentException("文件路径为空")).inputStream()
        } else {
            contentResolver.openInputStream(uri)
                ?: throw IllegalArgumentException("系统无法打开这个文件")
        }
        input.use { source ->
            FileOutputStream(target).use { output -> source.copyTo(output) }
        }
        return mapOf("path" to target.absolutePath, "name" to displayName)
    }

    private fun queryDisplayName(uri: Uri): String? {
        if (uri.scheme == "file") return uri.lastPathSegment
        val cursor = contentResolver.query(
            uri,
            arrayOf(OpenableColumns.DISPLAY_NAME),
            null,
            null,
            null,
        ) ?: return null
        cursor.use {
            if (!it.moveToFirst()) return null
            val index = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            return if (index >= 0) it.getString(index) else null
        }
    }

    private fun areNotificationsEnabled(): Boolean {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return manager.areNotificationsEnabled()
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(areNotificationsEnabled())
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this,
            android.Manifest.permission.POST_NOTIFICATIONS,
        ) == PackageManager.PERMISSION_GRANTED
        if (granted) {
            result.success(true)
            return
        }
        if (pendingResult != null) {
            // 已有一次申请在等结果，避免重复弹窗。
            result.success(false)
            return
        }
        pendingResult = result
        requestPermissions(
            arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
            permissionRequestCode,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == permissionRequestCode) {
            pendingResult?.success(areNotificationsEnabled())
            pendingResult = null
        }
    }

    /** 发一条测试通知：用来区分"权限 / 渠道被关"与"播放服务没起来"。 */
    private fun showTestNotification(): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(
                this,
                android.Manifest.permission.POST_NOTIFICATIONS,
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                TEST_CHANNEL_ID,
                "播放控制",
                NotificationManager.IMPORTANCE_LOW,
            )
            manager.createNotificationChannel(channel)
            Notification.Builder(this, TEST_CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        // 带上一首 / 暂停 / 下一首控制按钮的测试通知，验证通知栏交互样式。
        // 测试态没有真实音源：点任意按钮只关掉通知；真实播放时同样式由
        // just_audio_background 接管，三个按钮会真正控制播放。
        val flags = android.app.PendingIntent.FLAG_IMMUTABLE
        fun testAction(action: String, requestCode: Int) =
            android.app.PendingIntent.getBroadcast(
                this,
                requestCode,
                android.content.Intent(action).setPackage(packageName),
                flags,
            )
        val notification = builder
            .setContentTitle("拾音听书 · 测试")
            .setContentText("通知正常，播放时会在这里显示控制卡片")
            .setSmallIcon(applicationInfo.icon)
            .setAutoCancel(true)
            .addAction(0, "上一首", testAction(ACTION_TEST_PREVIOUS, 1))
            .addAction(
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    android.R.drawable.ic_media_pause
                } else {
                    0
                },
                "暂停",
                testAction(ACTION_TEST_PLAY_PAUSE, 2),
            )
            .addAction(0, "下一首", testAction(ACTION_TEST_NEXT, 3))
            .setStyle(
                Notification.MediaStyle().setShowActionsInCompactView(0, 1, 2),
            )
            .build()
        manager.notify(TEST_NOTIFICATION_ID, notification)
        return true
    }

    private fun openNotificationSettings() {
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(
                Settings.EXTRA_APP_PACKAGE,
                packageName,
            )
        } else {
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).setData(
                Uri.parse("package:$packageName"),
            )
        }
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        startActivity(intent)
    }
}
