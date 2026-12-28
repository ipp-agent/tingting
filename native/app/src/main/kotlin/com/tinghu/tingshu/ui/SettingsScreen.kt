package com.tinghu.tingshu.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.tinghu.tingshu.AppController

private val SETTING_SPEEDS = listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f, 2.5f, 3.0f)
private val SEEK_STEPS = listOf(5, 10, 15, 30, 60)
private val AUDIO_EFFECTS = listOf(
    "standard" to "原声",
    "voice" to "人声增强",
    "bass" to "低音增强",
    "treble" to "高音增强",
    "night" to "夜间",
)
private val PLAYER_APPEARANCES = listOf(
    "classic" to "经典",
    "album" to "大图",
    "minimal" to "极简",
)
private val NOTIFICATION_LAYOUTS = listOf(
    "default" to "默认",
    "compact" to "紧凑",
)
private val CACHE_LIMITS = listOf(128, 256, 512, 1024)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsScreen(
    controller: AppController,
    onBack: () -> Unit,
    onManageSources: () -> Unit,
) {
    val settings by controller.settings.state.collectAsState()
    val allSources by controller.allSources.collectAsState()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("设置") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回")
                    }
                },
            )
        },
    ) { padding ->
        LazyColumn(
            modifier = Modifier.fillMaxSize().padding(padding),
            contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 120.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            // ---------------------------------------------------------------- 外观
            item {
                SectionCard(title = "外观") {
                    Text("主题模式", style = MaterialTheme.typography.bodyMedium)
                    ChipRow(
                        options = listOf("system" to "跟随系统", "light" to "浅色", "dark" to "深色"),
                        selected = settings.themeMode,
                        onSelect = { controller.settings.setThemeMode(it) },
                    )
                    Spacer(Modifier.height(8.dp))
                    Text("主题色", style = MaterialTheme.typography.bodyMedium)
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                        horizontalArrangement = Arrangement.spacedBy(14.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        ThemeSeeds.forEachIndexed { index, (_, color) ->
                            val selected = settings.themeSeedIndex == index
                            androidx.compose.foundation.layout.Box(
                                modifier = Modifier
                                    .size(32.dp)
                                    .clip(CircleShape)
                                    .background(color)
                                    .border(
                                        width = if (selected) 3.dp else 0.dp,
                                        color = if (selected) MaterialTheme.colorScheme.onSurface else Color.Transparent,
                                        shape = CircleShape,
                                    )
                                    .clickable { controller.settings.setThemeSeedIndex(index) },
                            )
                        }
                    }
                }
            }

            // ---------------------------------------------------------------- 播放
            item {
                SectionCard(title = "播放偏好") {
                    Text("默认语速", style = MaterialTheme.typography.bodyMedium)
                    ChipRow(
                        options = SETTING_SPEEDS.map { it to formatSpeed(it) },
                        selected = settings.speed,
                        onSelect = { controller.settings.setSpeed(it) },
                    )
                    Spacer(Modifier.height(8.dp))
                    SwitchRow(
                        title = "自动连播下一章",
                        subtitle = "一章播完后自动播放下一章",
                        checked = settings.autoPlayNext,
                        onChange = { controller.settings.setAutoPlayNext(it) },
                    )
                    SwitchRow(
                        title = "跳过静音",
                        subtitle = "自动跳过章节中的静音片段（部分格式支持）",
                        checked = settings.skipSilence,
                        onChange = { controller.settings.setSkipSilence(it) },
                    )
                    Spacer(Modifier.height(8.dp))
                    Text("快退 / 快进步长", style = MaterialTheme.typography.bodyMedium)
                    ChipRow(
                        options = SEEK_STEPS.map { it to "${it} 秒" },
                        selected = settings.seekStepSeconds,
                        onSelect = { controller.settings.setSeekStepSeconds(it) },
                    )
                    Spacer(Modifier.height(8.dp))
                    Text("音效", style = MaterialTheme.typography.bodyMedium)
                    ChipRow(
                        options = AUDIO_EFFECTS,
                        selected = settings.audioEffect,
                        onSelect = { controller.settings.setAudioEffect(it) },
                    )
                    Spacer(Modifier.height(8.dp))
                    Text("播放页外观", style = MaterialTheme.typography.bodyMedium)
                    ChipRow(
                        options = PLAYER_APPEARANCES,
                        selected = settings.playerAppearance,
                        onSelect = { controller.settings.setPlayerAppearance(it) },
                    )
                    Spacer(Modifier.height(8.dp))
                    Text("通知栏样式", style = MaterialTheme.typography.bodyMedium)
                    ChipRow(
                        options = NOTIFICATION_LAYOUTS,
                        selected = settings.notificationLayout,
                        onSelect = { controller.settings.setNotificationLayout(it) },
                    )
                }
            }

            // ---------------------------------------------------------------- 数据源
            item {
                Card(
                    onClick = onManageSources,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text("书源管理", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                            Text(
                                "已启用 ${settings.addedSources.count { id -> allSources.any { it.id == id } }} / ${allSources.size} 个数据源 · 自定义 RSS、WebDAV、本地目录",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, contentDescription = null)
                    }
                }
            }

            // ---------------------------------------------------------------- 缓存
            item {
                SectionCard(title = "缓存") {
                    SwitchRow(
                        title = "自动缓存当前章节",
                        subtitle = "播放时把音频缓存到本机，回听更快",
                        checked = settings.autoCache,
                        onChange = { controller.settings.setAutoCache(it) },
                    )
                    Spacer(Modifier.height(8.dp))
                    Text("缓存空间上限", style = MaterialTheme.typography.bodyMedium)
                    ChipRow(
                        options = CACHE_LIMITS.map { it to "$it MB" },
                        selected = settings.cacheLimitMb,
                        onSelect = { controller.settings.setCacheLimitMb(it) },
                    )
                }
            }

            // ---------------------------------------------------------------- 关于
            item {
                SectionCard(title = "关于") {
                    Text(
                        "拾音听书 · 原生版 v2.0.0",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.SemiBold,
                    )
                    Text(
                        "自用听书 App，Kotlin + Jetpack Compose + Media3 原生重写版。",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "数据全部保存在本机；首次启动时会自动迁移 Flutter 版的书库、设置与收听记录。应用不内置任何音频内容。",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
        }
    }
}

@Composable
private fun SectionCard(title: String, content: @Composable () -> Unit) {
    Card(modifier = Modifier.fillMaxWidth()) {
        Column(Modifier.fillMaxWidth().padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(
                title,
                style = MaterialTheme.typography.titleSmall,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.primary,
            )
            HorizontalDivider(Modifier.padding(vertical = 6.dp))
            content()
        }
    }
}

@Composable
private fun <T> ChipRow(
    options: List<Pair<T, String>>,
    selected: T,
    onSelect: (T) -> Unit,
) {
    Column(
        modifier = Modifier.fillMaxWidth().padding(top = 4.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        options.chunked(4).forEach { chunk ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                chunk.forEach { (value, label) ->
                    FilterChip(
                        selected = selected == value,
                        onClick = { onSelect(value) },
                        label = { Text(label) },
                    )
                }
            }
        }
    }
}

@Composable
private fun SwitchRow(
    title: String,
    subtitle: String,
    checked: Boolean,
    onChange: (Boolean) -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f).padding(end = 8.dp)) {
            Text(title, style = MaterialTheme.typography.bodyMedium)
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Switch(checked = checked, onCheckedChange = onChange)
    }
}
