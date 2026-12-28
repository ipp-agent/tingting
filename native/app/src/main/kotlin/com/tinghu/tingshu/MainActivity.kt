package com.tinghu.tingshu

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.core.content.ContextCompat
import com.tinghu.tingshu.ui.AppRoot

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            RequestNotificationPermissionIfNeeded()
            val sharedText = rememberSharedText()
            AppRoot(AppGraph.controller, initialImportText = sharedText)
        }
    }

    /** 处理其他应用「分享」过来的链接/文本；消费一次后清掉，避免重组时重复导入。 */
    @Composable
    private fun rememberSharedText(): String? {
        val current = intent
        val text = remember {
            if (current?.action == Intent.ACTION_SEND) current.getStringExtra(Intent.EXTRA_TEXT)?.trim() else null
        }
        LaunchedEffect(Unit) {
            if (text != null) current?.action = null
        }
        return text
    }

    /** Android 13+ 通知栏播放控制需要运行时通知权限（未授权时静默跳过）。 */
    @Composable
    private fun RequestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        val launcher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { }
        LaunchedEffect(Unit) {
            val granted = ContextCompat.checkSelfPermission(this@MainActivity, Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            if (!granted) launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
    }
}
