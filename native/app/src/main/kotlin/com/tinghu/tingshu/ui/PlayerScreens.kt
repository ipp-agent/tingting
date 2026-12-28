package com.tinghu.tingshu.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.BookmarkAdd
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.Forward10
import androidx.compose.material.icons.filled.List
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay10
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.filled.Timer
import androidx.compose.material3.AssistChip
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.tinghu.tingshu.AppController
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.player.PlayerSnapshot
import kotlin.math.abs

private val SPEED_OPTIONS = listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f, 2.5f, 3.0f)
private val SLEEP_OPTIONS = listOf(0 to "关闭", 10 to "10 分钟", 15 to "15 分钟", 30 to "30 分钟", 45 to "45 分钟", 60 to "60 分钟")

fun formatSpeed(speed: Float): String {
    val rounded = (speed * 100).toInt() / 100f
    return if (rounded == rounded.toInt().toFloat()) "${rounded.toInt()}.0x" else "${rounded}x"
}

/** 底部迷你播放条。 */
@Composable
fun MiniPlayer(
    snapshot: PlayerSnapshot,
    book: Book?,
    onOpen: () -> Unit,
    onToggle: () -> Unit,
) {
    val duration = snapshot.durationMs
    val progress = if (duration > 0 && !snapshot.live) (snapshot.positionMs.toFloat() / duration).coerceIn(0f, 1f) else 0f
    Surface(
        onClick = onOpen,
        tonalElevation = 3.dp,
        shadowElevation = 8.dp,
    ) {
        Column(Modifier.fillMaxWidth()) {
            LinearProgressIndicator(
                progress = { progress },
                modifier = Modifier.fillMaxWidth().height(2.dp),
            )
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                val coverBook = book ?: Book(
                    id = snapshot.bookId ?: "",
                    sourceId = snapshot.sourceId,
                    rawId = "",
                    title = snapshot.bookTitle,
                    coverUrl = snapshot.coverUrl,
                )
                BookCover(book = coverBook, modifier = Modifier.size(width = 42.dp, height = 54.dp), corner = 6.dp)
                Column(Modifier.weight(1f).padding(horizontal = 10.dp), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                    Text(
                        snapshot.bookTitle.ifBlank { book?.title ?: "" },
                        style = MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.Medium,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        if (snapshot.live) "直播 · ${snapshot.chapterTitle}" else snapshot.chapterTitle,
                        style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                IconButton(onClick = onToggle) {
                    if (snapshot.buffering) {
                        CircularProgressIndicator(modifier = Modifier.size(22.dp), strokeWidth = 2.dp)
                    } else {
                        Icon(
                            if (snapshot.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                            contentDescription = if (snapshot.playing) "暂停" else "播放",
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlayerScreen(
    controller: AppController,
    onBack: () -> Unit,
) {
    val snapshot by controller.playerState.collectAsState()
    val book by controller.currentBook.collectAsState()
    val chapters by controller.currentChapters.collectAsState()
    val settings by controller.settings.state.collectAsState()
    val library by controller.library.state.collectAsState()
    var showSpeed by remember { mutableStateOf(false) }
    var showSleep by remember { mutableStateOf(false) }
    var showChapters by remember { mutableStateOf(false) }
    var dragFraction by remember { mutableStateOf<Float?>(null) }

    val appearance = settings.playerAppearance
    val coverFraction = when (appearance) {
        "album" -> 0.84f
        "minimal" -> 0.44f
        else -> 0.64f
    }
    val duration = snapshot.durationMs.coerceAtLeast(1L)
    val displayPosition = when {
        snapshot.live -> 0L
        dragFraction != null -> (dragFraction!! * duration).toLong()
        else -> snapshot.positionMs.coerceAtLeast(0L)
    }
    val favorite = book?.let { b -> library.favorites.any { it.id == b.id } } ?: false
    val coverBook = book ?: Book(
        id = snapshot.bookId ?: "",
        sourceId = snapshot.sourceId,
        rawId = "",
        title = snapshot.bookTitle,
        coverUrl = snapshot.coverUrl,
    )
    val currentIndex = chapters.indexOfFirst { it.id == snapshot.chapterId }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("正在播放") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回")
                    }
                },
                actions = {
                    IconButton(onClick = { controller.addBookmark() }) {
                        Icon(Icons.Filled.BookmarkAdd, contentDescription = "添加书签")
                    }
                    if (chapters.isNotEmpty()) {
                        IconButton(onClick = { showChapters = true }) {
                            Icon(Icons.Filled.List, contentDescription = "章节列表")
                        }
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.height(8.dp))
            BookCover(
                book = coverBook,
                modifier = Modifier.fillMaxWidth(coverFraction).aspectRatio(0.72f),
                corner = 18.dp,
            )
            Spacer(Modifier.height(20.dp))
            Text(
                snapshot.bookTitle.ifBlank { book?.title ?: "未在播放" },
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Spacer(Modifier.height(4.dp))
            Text(
                if (snapshot.live) "直播 · ${snapshot.chapterTitle}" else snapshot.chapterTitle,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            if (snapshot.error != null) {
                Spacer(Modifier.height(6.dp))
                Text(
                    snapshot.error ?: "",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.error,
                    textAlign = TextAlign.Center,
                )
            }
            Spacer(Modifier.height(14.dp))
            if (snapshot.live) {
                Text(
                    "直播节目没有进度条，正在实时播放",
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            } else {
                Slider(
                    value = (displayPosition.toFloat() / duration).coerceIn(0f, 1f),
                    onValueChange = { dragFraction = it },
                    onValueChangeFinished = {
                        dragFraction?.let { controller.seekTo((it * duration).toLong()) }
                        dragFraction = null
                    },
                    enabled = snapshot.bookId != null && snapshot.durationMs > 0,
                )
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    Text(formatMs(displayPosition), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Text(formatMs(snapshot.durationMs), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            Spacer(Modifier.height(10.dp))
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceEvenly,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                IconButton(onClick = { controller.skipBackward() }, enabled = !snapshot.live) {
                    Icon(Icons.Filled.Replay10, contentDescription = "后退 ${settings.seekStepSeconds} 秒")
                }
                IconButton(onClick = { controller.previousChapter() }, enabled = chapters.size > 1) {
                    Icon(Icons.Filled.SkipPrevious, contentDescription = "上一章")
                }
                Surface(shape = CircleShape, color = MaterialTheme.colorScheme.primary, modifier = Modifier.size(72.dp)) {
                    IconButton(onClick = { controller.togglePlayPause() }, modifier = Modifier.fillMaxSize()) {
                        if (snapshot.buffering) {
                            CircularProgressIndicator(
                                modifier = Modifier.size(28.dp),
                                color = MaterialTheme.colorScheme.onPrimary,
                                strokeWidth = 3.dp,
                            )
                        } else {
                            Icon(
                                if (snapshot.playing) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                                contentDescription = if (snapshot.playing) "暂停" else "播放",
                                tint = MaterialTheme.colorScheme.onPrimary,
                                modifier = Modifier.size(38.dp),
                            )
                        }
                    }
                }
                IconButton(onClick = { controller.nextChapter() }, enabled = chapters.size > 1) {
                    Icon(Icons.Filled.SkipNext, contentDescription = "下一章")
                }
                IconButton(onClick = { controller.skipForward() }, enabled = !snapshot.live) {
                    Icon(Icons.Filled.Forward10, contentDescription = "前进 ${settings.seekStepSeconds} 秒")
                }
            }
            Spacer(Modifier.height(14.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                AssistChip(
                    onClick = { showSpeed = true },
                    label = { Text(formatSpeed(snapshot.speed.let { if (it > 0f) it else settings.speed })) },
                )
                AssistChip(
                    onClick = { showSleep = true },
                    label = {
                        val text = when {
                            snapshot.sleepRemainingMs != null -> "定时 ${formatMs(snapshot.sleepRemainingMs)}"
                            snapshot.sleepAtChapterEnd -> "本章完停止"
                            else -> "定时"
                        }
                        Text(text)
                    },
                    leadingIcon = { Icon(Icons.Filled.Timer, contentDescription = null, modifier = Modifier.size(16.dp)) },
                )
                AssistChip(
                    onClick = { book?.let { controller.toggleFavorite(it) } },
                    enabled = book != null,
                    label = { Text(if (favorite) "已收藏" else "收藏") },
                    leadingIcon = {
                        Icon(
                            if (favorite) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder,
                            contentDescription = null,
                            modifier = Modifier.size(16.dp),
                            tint = if (favorite) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    },
                )
            }
            if (chapters.size > 1 && currentIndex >= 0) {
                Spacer(Modifier.height(6.dp))
                Text(
                    "第 ${currentIndex + 1} / ${chapters.size} 章",
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Spacer(Modifier.height(24.dp))
        }
    }

    if (showSpeed) {
        ModalBottomSheet(onDismissRequest = { showSpeed = false }) {
            Text(
                "播放速度",
                style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp),
            )
            Column(Modifier.padding(bottom = 24.dp)) {
                SPEED_OPTIONS.forEach { option ->
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(
                            selected = abs(snapshot.speed - option) < 0.01f,
                            onClick = {
                                controller.setSpeed(option)
                                showSpeed = false
                            },
                        )
                        Text("${formatSpeed(option)}（全局默认，当前书籍可单独记忆）", style = MaterialTheme.typography.bodyMedium)
                    }
                }
            }
        }
    }

    if (showSleep) {
        ModalBottomSheet(onDismissRequest = { showSleep = false }) {
            Text(
                "睡眠定时",
                style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp),
            )
            Column(Modifier.padding(bottom = 24.dp)) {
                SLEEP_OPTIONS.forEach { (minutes, label) ->
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(
                            selected = if (minutes == 0) snapshot.sleepRemainingMs == null && !snapshot.sleepAtChapterEnd else snapshot.sleepRemainingMs != null && abs(minutes * 60_000L - snapshot.sleepRemainingMs!!) < 65_000L,
                            onClick = {
                                controller.setSleepTimer(minutes)
                                showSleep = false
                            },
                        )
                        Text(label, style = MaterialTheme.typography.bodyMedium)
                    }
                }
                Row(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 6.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text("本章播完后停止", style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                    Switch(
                        checked = snapshot.sleepAtChapterEnd,
                        onCheckedChange = {
                            controller.setSleepAtChapterEnd(it)
                            showSleep = false
                        },
                    )
                }
            }
        }
    }

    if (showChapters) {
        ModalBottomSheet(onDismissRequest = { showChapters = false }) {
            Text(
                "章节（${chapters.size}）",
                style = MaterialTheme.typography.titleMedium,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 10.dp),
            )
            LazyColumn(
                modifier = Modifier.fillMaxWidth().height(420.dp),
                contentPadding = PaddingValues(bottom = 24.dp),
            ) {
                itemsIndexed(chapters, key = { index, chapter -> "${index}_${chapter.id}" }) { index, chapter ->
                    val active = chapter.id == snapshot.chapterId
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        TextButton(
                            onClick = {
                                controller.playChapterAt(index)
                                showChapters = false
                            },
                            modifier = Modifier.weight(1f),
                            contentPadding = PaddingValues(0.dp),
                        ) {
                            Text(
                                "${index + 1}. ${chapter.title}",
                                color = if (active) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
                                fontWeight = if (active) FontWeight.SemiBold else FontWeight.Normal,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        if (chapter.durationMs != null && chapter.durationMs > 0) {
                            Spacer(Modifier.width(8.dp))
                            Text(
                                formatMs(chapter.durationMs),
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            }
        }
    }
}
