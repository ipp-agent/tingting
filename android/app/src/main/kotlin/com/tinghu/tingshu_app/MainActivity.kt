package com.tinghu.tingshu_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.ContextCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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
    private var pendingResult: MethodChannel.Result? = null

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
        val notification = builder
            .setContentTitle("拾音听书")
            .setContentText("通知正常，播放时会在这里显示控制卡片")
            .setSmallIcon(applicationInfo.icon)
            .setAutoCancel(true)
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
