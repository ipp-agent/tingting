package com.tinghu.tingshu.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.Card
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.tinghu.tingshu.AppController
import com.tinghu.tingshu.data.LibraryEntry
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.data.Bookmark
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private val LIB_TABS = listOf("收藏", "最近", "书签", "统计")

private fun formatListenDuration(ms: Long): String {
    if (ms <= 0) return "0 分钟"
    val totalMinutes = ms / 60_000
    if (totalMinutes < 1) return "不到 1 分钟"
    val hours = totalMinutes / 60
    val minutes = totalMinutes % 60
    return if (hours > 0) "$hours 小时 $minutes 分钟" else "$minutes 分钟"
}

private fun relativeTime(ts: Long): String {
    if (ts <= 0) return ""
    val diff = System.currentTimeMillis() - ts
    return when {
        diff < 60_000 -> "刚刚"
        diff < 3_600_000 -> "${diff / 60_000} 分钟前"
        diff < 86_400_000 -> "${diff / 3_600_000} 小时前"
        diff < 7 * 86_400_000L -> "${diff / 86_400_000} 天前"
        else -> SimpleDateFormat("MM-dd", Locale.US).format(Date(ts))
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LibraryScreen(
    controller: AppController,
    onBook: (Book) -> Unit,
    onEntry: (LibraryEntry) -> Unit,
    onOpenPlayer: () -> Unit,
) {
    val library by controller.library.state.collectAsState()
    var tab by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()

    fun bookOf(bookId: String): Book? =
        library.history.firstOrNull { it.book.id == bookId }?.book
            ?: library.favorites.firstOrNull { it.id == bookId }

    fun playBookmark(bookmark: Bookmark) {
        scope.launch {
            val book = bookOf(bookmark.bookId)
            if (book == null) {
                controller.emitLocal("找不到这本书了")
                return@launch
            }
            if (resumeBookmark(controller, bookmark, book)) onOpenPlayer()
        }
    }

    Scaffold(
        topBar = { TopAppBar(title = { Text("我的书库") }) },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            TabRow(selectedTabIndex = tab) {
                LIB_TABS.forEachIndexed { index, title ->
                    Tab(
                        selected = tab == index,
                        onClick = { tab = index },
                        text = { Text(title) },
                    )
                }
            }
            when (tab) {
                0 -> {
                    if (library.favorites.isEmpty()) {
                        EmptyView("还没有收藏", "在书籍详情页点「收藏」，下次就能在这里快速找到。")
                    } else {
                        LazyVerticalGrid(
                            columns = GridCells.Fixed(3),
                            modifier = Modifier.fillMaxSize(),
                            contentPadding = PaddingValues(12.dp, 12.dp, 12.dp, 120.dp),
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            verticalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            items(library.favorites, key = { it.id }) { book ->
                                BookGridCard(book = book, onClick = { onBook(book) })
                            }
                        }
                    }
                }
                1 -> {
                    if (library.history.isEmpty()) {
                        EmptyView("还没有收听记录", "播放过的书会出现在这里，方便接着听。")
                    } else {
                        LazyColumn(
                            modifier = Modifier.fillMaxSize(),
                            contentPadding = PaddingValues(top = 4.dp, bottom = 120.dp),
                        ) {
                            item {
                                Row(
                                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp),
                                    horizontalArrangement = Arrangement.End,
                                ) {
                                    TextButton(onClick = { controller.library.clearHistory() }) { Text("清空记录") }
                                }
                            }
                            items(library.history, key = { it.book.id }) { entry ->
                                val duration = entry.chapterDurationMs ?: 0L
                                val subtitle = buildString {
                                    if (entry.chapterTitle.isNotBlank()) append(entry.chapterTitle)
                                    if (entry.positionMs > 0) {
                                        if (isNotEmpty()) append(" · ")
                                        append("听到 ${formatMs(entry.positionMs)}")
                                        if (duration > 0) append(" / ${formatMs(duration)}")
                                    }
                                    if (entry.updatedAt > 0) {
                                        if (isNotEmpty()) append(" · ")
                                        append(relativeTime(entry.updatedAt))
                                    }
                                }
                                BookRow(
                                    book = entry.book,
                                    onClick = { onEntry(entry) },
                                    subtitle = subtitle,
                                    trailing = {
                                        IconButton(onClick = { controller.library.removeHistory(entry.book.id) }) {
                                            Icon(Icons.Filled.Delete, contentDescription = "删除记录")
                                        }
                                    },
                                )
                                if (duration > 0) {
                                    LinearProgressIndicator(
                                        progress = { (entry.positionMs.toFloat() / duration).coerceIn(0f, 1f) },
                                        modifier = Modifier.fillMaxWidth().padding(horizontal = 84.dp).height(3.dp),
                                    )
                                }
                            }
                        }
                    }
                }
                2 -> {
                    if (library.bookmarks.isEmpty()) {
                        EmptyView("还没有书签", "播放页右上角可以给当前时间点加书签，记下想回顾的地方。")
                    } else {
                        LazyColumn(
                            modifier = Modifier.fillMaxSize(),
                            contentPadding = PaddingValues(top = 8.dp, bottom = 120.dp),
                        ) {
                            items(library.bookmarks, key = { it.id }) { bookmark ->
                                Card(
                                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 5.dp),
                                ) {
                                    Row(
                                        modifier = Modifier.fillMaxWidth().padding(12.dp),
                                        verticalAlignment = Alignment.CenterVertically,
                                    ) {
                                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                            Text(bookmark.bookTitle.ifBlank { "未知书籍" }, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Medium)
                                            val line = buildString {
                                                if (bookmark.chapterTitle.isNotBlank()) append(bookmark.chapterTitle)
                                                if (bookmark.positionMs > 0) {
                                                    if (isNotEmpty()) append(" · ")
                                                    append(formatMs(bookmark.positionMs))
                                                }
                                            }
                                            if (line.isNotBlank()) {
                                                Text(line, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                            }
                                            if (bookmark.note.isNotBlank()) {
                                                Text(bookmark.note, style = MaterialTheme.typography.bodySmall)
                                            }
                                        }
                                        IconButton(onClick = {
                                            scope.launch {
                                                if (resumeBookmark(controller, bookmark, bookOf(bookmark.bookId))) onOpenPlayer()
                                                else controller.emitLocal("找不到这本书了")
                                            }
                                        }) {
                                            Icon(Icons.Filled.PlayArrow, contentDescription = "从这里播放")
                                        }
                                        IconButton(onClick = { controller.library.removeBookmark(bookmark.id) }) {
                                            Icon(Icons.Filled.Delete, contentDescription = "删除书签")
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                3 -> {
                    val byDay = library.listenByDay
                    val total = byDay.values.sum()
                    val today = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
                    val todayMs = byDay[today] ?: 0L
                    val sortedDays = byDay.entries.sortedByDescending { it.key }.take(14)
                    val maxDay = sortedDays.maxOfOrNull { it.value } ?: 1L
                    LazyColumn(
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(16.dp, 12.dp, 16.dp, 120.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        item {
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Card(modifier = Modifier.weight(1f)) {
                                    Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                        Text("累计收听", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        Text(formatListenDuration(total), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                                    }
                                }
                                Card(modifier = Modifier.weight(1f)) {
                                    Column(Modifier.padding(14.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                        Text("今日收听", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                        Text(formatListenDuration(todayMs), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                                    }
                                }
                            }
                        }
                        if (sortedDays.isEmpty()) {
                            item { EmptyView("还没有收听数据", "开始听书后，这里会按天记录你听了多久。") }
                        } else {
                            item {
                                Text("最近 14 天", style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                            }
                            items(sortedDays, key = { it.key }) { (day, ms) ->
                                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Text(day, style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(1f))
                                        Text(formatListenDuration(ms), style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    }
                                    LinearProgressIndicator(
                                        progress = { (ms.toFloat() / maxDay).coerceIn(0f, 1f) },
                                        modifier = Modifier.fillMaxWidth().height(6.dp),
                                    )
                                }
                            }
                        }
                        item {
                            HorizontalDivider(Modifier.padding(vertical = 6.dp))
                            Text(
                                "累计 ${byDay.size} 天有收听记录",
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
