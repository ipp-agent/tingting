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
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.Link
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.AssistChip
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.ScrollableTabRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.tinghu.tingshu.AppController
import com.tinghu.tingshu.CatalogOutcome
import com.tinghu.tingshu.SourceError
import com.tinghu.tingshu.data.LibraryEntry
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.core.Chapter
import com.tinghu.tingshu.core.ContentSource
import com.tinghu.tingshu.core.SourceCategoryGroup
import com.tinghu.tingshu.data.Bookmark
import kotlinx.coroutines.launch

/** 从历史/书签恢复播放：先补全章节，再定位到对应章节。 */
suspend fun resumeEntry(controller: AppController, entry: LibraryEntry): Boolean {
    return try {
        val book = controller.openBook(entry.book)
        val chapter = book.chapters.firstOrNull { it.id == entry.chapterId } ?: book.chapters.firstOrNull()
        if (chapter == null) {
            controller.emitLocal("这本书没有章节")
            return false
        }
        controller.play(book, chapter, entry.positionMs)
        true
    } catch (t: Throwable) {
        controller.emitLocal("打开失败：${t.message ?: t.javaClass.simpleName}")
        false
    }
}

suspend fun resumeBookmark(controller: AppController, bookmark: Bookmark, book: Book?): Boolean {
    if (book == null) return false
    return resumeEntry(
        controller,
        LibraryEntry(
            book = book,
            chapterId = bookmark.chapterId,
            chapterTitle = bookmark.chapterTitle,
            positionMs = bookmark.positionMs,
        ),
    )
}

// ------------------------------------------------------------------ 首页

@Composable
fun HomeScreen(
    controller: AppController,
    onBrowse: (String) -> Unit,
    onBook: (Book) -> Unit,
    onEntry: (LibraryEntry) -> Unit,
    onManageSources: () -> Unit,
    onSettings: () -> Unit,
) {
    val sources by controller.enabledSources.collectAsState()
    val library by controller.library.state.collectAsState()
    val scope = rememberCoroutineScope()

    LazyColumn(
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(bottom = 120.dp),
    ) {
        item {
            Row(
                modifier = Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 16.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text("拾音听书", style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
                    Text(
                        "已启用 ${sources.size} 个数据源",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                IconButton(onClick = onSettings) {
                    Icon(Icons.Filled.Settings, contentDescription = "设置")
                }
            }
        }
        val recent = library.history.firstOrNull()
        if (recent != null) {
            item {
                Card(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 10.dp),
                    shape = RoundedCornerShape(16.dp),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        BookCover(book = recent.book, modifier = Modifier.size(width = 52.dp, height = 68.dp))
                        Column(
                            modifier = Modifier.weight(1f).padding(horizontal = 12.dp),
                            verticalArrangement = Arrangement.spacedBy(2.dp),
                        ) {
                            Text("继续收听", style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
                            Text(
                                recent.book.title,
                                style = MaterialTheme.typography.titleMedium,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                listOf(
                                    recent.chapterTitle,
                                    formatMs(recent.positionMs).takeIf { recent.positionMs > 0 } ?: "",
                                ).filter { it.isNotBlank() }.joinToString(" · "),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                        Button(
                            onClick = { onEntry(recent) },
                            contentPadding = PaddingValues(horizontal = 14.dp, vertical = 8.dp),
                        ) {
                            Icon(Icons.Filled.PlayArrow, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(4.dp))
                            Text("续播")
                        }
                    }
                }
            }
        }
        item {
            Row(
                modifier = Modifier.fillMaxWidth().padding(start = 20.dp, end = 16.dp, top = 10.dp, bottom = 4.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("数据源", style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, modifier = Modifier.weight(1f))
                TextButton(onClick = onManageSources) { Text("书源管理") }
            }
        }
        if (sources.isEmpty()) {
            item {
                Column(
                    modifier = Modifier.fillMaxWidth().padding(24.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    EmptyView("还没有启用数据源", "到「书源管理」里开启在线源，或添加自己的 RSS 订阅 / 本地文件")
                    OutlinedButton(onClick = onManageSources) { Text("去添加书源") }
                }
            }
        }
        items(sources, key = { it.id }) { source ->
            SourceCard(source = source, onClick = { onBrowse(source.id) })
        }
        item { Spacer(Modifier.height(12.dp)) }
    }
}

@Composable
private fun SourceCard(source: ContentSource, onClick: () -> Unit) {
    Card(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 5.dp),
        shape = RoundedCornerShape(14.dp),
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceContainerLow),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(source.name, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                if (source.description.isNotBlank()) {
                    Text(
                        source.description,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                val hint = when {
                    source.supportsCatalog -> "可浏览目录"
                    source.supportsSearch -> "支持搜索"
                    source.supportsImport -> "支持链接导入"
                    else -> ""
                }
                if (hint.isNotBlank()) {
                    Text(hint, style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
                }
            }
            if (source.supportsCatalog) {
                Icon(Icons.Filled.PlayArrow, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
    }
}

// ------------------------------------------------------------------ 分类浏览

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BrowseScreen(
    controller: AppController,
    sourceId: String,
    onBack: () -> Unit,
    onBook: (Book) -> Unit,
) {
    val source = controller.sourceOf(sourceId)
    var groups by remember(sourceId) { mutableStateOf<List<SourceCategoryGroup>>(emptyList()) }
    var groupIndex by remember(sourceId) { mutableIntStateOf(0) }
    var tabIndex by remember(sourceId) { mutableIntStateOf(0) }
    var books by remember(sourceId) { mutableStateOf<List<Book>>(emptyList()) }
    var errors by remember(sourceId) { mutableStateOf<List<String>>(emptyList()) }
    var loading by remember(sourceId) { mutableStateOf(false) }
    var page by remember(sourceId) { mutableIntStateOf(1) }
    val scope = rememberCoroutineScope()

    LaunchedEffect(sourceId) {
        if (source == null) return@LaunchedEffect
        try {
            groups = source.categoryGroups()
        } catch (_: Throwable) {
            groups = emptyList()
        }
        if (groups.isEmpty()) {
            groups = listOf(SourceCategoryGroup(tabs = listOf()))
        }
    }

    val activeGroup = groups.getOrNull(groupIndex)
    val activeTab = activeGroup?.tabs?.getOrNull(tabIndex)

    LaunchedEffect(sourceId, groupIndex, tabIndex) {
        if (source == null || groups.isEmpty()) return@LaunchedEffect
        loading = true
        errors = emptyList()
        page = 1
        val outcome = try {
            controller.catalog(sourceId, activeTab?.value ?: "", 1)
        } catch (t: Throwable) {
            CatalogOutcome(errors = listOf(SourceError(sourceId, source.name, t.message ?: "加载失败")))
        }
        books = outcome.books
        errors = outcome.errors.map { "${it.sourceName}：${it.message}" }
        loading = false
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Column {
                        Text(source?.name ?: "浏览", maxLines = 1, overflow = TextOverflow.Ellipsis)
                        if (source?.description?.isNotBlank() == true) {
                            Text(
                                source.description,
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "返回")
                    }
                },
            )
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            if (groups.size > 1) {
                ScrollableTabRow(selectedTabIndex = groupIndex.coerceIn(0, groups.size - 1), edgePadding = 12.dp) {
                    groups.forEachIndexed { index, group ->
                        Tab(
                            selected = groupIndex == index,
                            onClick = { groupIndex = index; tabIndex = 0 },
                            text = { Text(group.title.ifBlank { "全部" }) },
                        )
                    }
                }
            }
            val tabs = activeGroup?.tabs ?: emptyList()
            if (tabs.isNotEmpty()) {
                ScrollableTabRow(selectedTabIndex = tabIndex.coerceIn(0, tabs.size - 1), edgePadding = 12.dp) {
                    tabs.forEachIndexed { index, tab ->
                        Tab(
                            selected = tabIndex == index,
                            onClick = { tabIndex = index },
                            text = { Text(tab.title) },
                        )
                    }
                }
            }
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(12.dp, 8.dp, 12.dp, 120.dp),
            ) {
                if (errors.isNotEmpty()) {
                    item {
                        Text(
                            errors.joinToString("\n") { "加载失败：$it" },
                            color = MaterialTheme.colorScheme.error,
                            style = MaterialTheme.typography.bodySmall,
                            modifier = Modifier.padding(8.dp),
                        )
                    }
                }
                if (loading && books.isEmpty()) {
                    item { LoadingView() }
                }
                if (!loading && books.isEmpty() && errors.isEmpty()) {
                    item {
                        EmptyView(
                            title = "这里还没有内容",
                            hint = if (activeTab == null) "这个数据源没有可浏览的目录，试试搜索。" else "换一个分类试试。",
                        )
                    }
                }
                items(books, key = { it.id }) { book ->
                    BookRow(book = book, onClick = { onBook(book) }, sourceLabel = source?.name)
                }
                if (books.isNotEmpty()) {
                    item {
                        Row(Modifier.fillMaxWidth().padding(8.dp), horizontalArrangement = Arrangement.Center) {
                            if (loading) {
                                LoadingView()
                            } else {
                                OutlinedButton(onClick = {
                                    loading = true
                                    scope.launch {
                                        val next = page + 1
                                        val outcome = try {
                                            controller.catalog(sourceId, activeTab?.value ?: "", next)
                                        } catch (t: Throwable) {
                                            CatalogOutcome(errors = listOf(SourceError(sourceId, source?.name ?: "", t.message ?: "加载失败")))
                                        }
                                        if (outcome.books.isEmpty()) {
                                            controller.emitLocal("没有更多了")
                                        } else {
                                            page = next
                                            books = books + outcome.books
                                        }
                                        errors = errors + outcome.errors.map { "${it.sourceName}：${it.message}" }
                                        loading = false
                                    }
                                }) { Text("加载更多") }
                            }
                        }
                    }
                }
            }
        }
    }
}

// ------------------------------------------------------------------ 搜索

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SearchScreen(
    controller: AppController,
    onBook: (Book) -> Unit,
    onStartPreload: () -> Unit = {},
) {
    val enabled by controller.enabledSources.collectAsState()
    var query by remember { mutableStateOf("") }
    var sourceFilter by remember { mutableStateOf<String?>(null) }
    var results by remember { mutableStateOf<List<Book>>(emptyList()) }
    var errors by remember { mutableStateOf<List<String>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var searched by remember { mutableStateOf(false) }
    var showImport by remember { mutableStateOf(false) }
    var importText by remember { mutableStateOf("") }
    var importing by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()

    fun doSearch() {
        val keyword = query.trim()
        if (keyword.isEmpty() || loading) return
        loading = true
        searched = true
        scope.launch {
            val outcome = controller.search(keyword, sourceFilter)
            results = outcome.books
            errors = outcome.errors.map { "${it.sourceName}：${it.message}" }
            loading = false
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("搜索") },
                actions = {
                    IconButton(onClick = { showImport = true }) {
                        Icon(Icons.Filled.Link, contentDescription = "导入链接")
                    }
                },
            )
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding)) {
            OutlinedTextField(
                value = query,
                onValueChange = { query = it },
                modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp),
                placeholder = { Text("书名 / 作者 / 关键词") },
                singleLine = true,
                leadingIcon = { Icon(Icons.Filled.Search, contentDescription = null) },
                trailingIcon = {
                    if (query.isNotEmpty()) {
                        IconButton(onClick = { query = ""; results = emptyList(); searched = false }) {
                            Icon(Icons.Filled.Close, contentDescription = "清空")
                        }
                    }
                },
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
                keyboardActions = KeyboardActions(onSearch = { doSearch() }),
            )
            Row(
                modifier = Modifier.fillMaxWidth().padding(horizontal = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                FilterChip(
                    selected = sourceFilter == null,
                    onClick = { sourceFilter = null },
                    label = { Text("全部源") },
                )
            }
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(top = 6.dp, bottom = 120.dp),
            ) {
                item {
                    Column(Modifier.fillMaxWidth().padding(horizontal = 12.dp)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            enabled.forEach { source ->
                                FilterChip(
                                    selected = sourceFilter == source.id,
                                    onClick = { sourceFilter = if (sourceFilter == source.id) null else source.id },
                                    label = { Text(source.name, maxLines = 1) },
                                )
                            }
                        }
                    }
                }
                if (loading) item { LoadingView() }
                if (errors.isNotEmpty() && !loading) {
                    item {
                        Text(
                            "以下源搜索失败：" + errors.joinToString("；"),
                            color = MaterialTheme.colorScheme.error,
                            style = MaterialTheme.typography.bodySmall,
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
                        )
                    }
                }
                if (results.isNotEmpty()) {
                    item {
                        Text(
                            "共 ${results.size} 条结果",
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(start = 16.dp, top = 6.dp),
                        )
                    }
                }
                items(results, key = { it.id }) { book ->
                    BookRow(
                        book = book,
                        onClick = { onBook(book) },
                        sourceLabel = controller.sourceOf(book.sourceId)?.name ?: book.sourceId,
                    )
                }
                if (searched && !loading && results.isEmpty() && errors.isEmpty()) {
                    item { EmptyView("没有找到相关书籍", "换个关键词，或者开启更多数据源。") }
                }
                if (!searched) {
                    item {
                        EmptyView("输入关键词开始搜索", "搜索会同时在所有已启用的数据源里查找并合并结果。")
                    }
                }
            }
        }
    }

    if (showImport) {
        AlertDialog(
            onDismissRequest = { if (!importing) showImport = false },
            title = { Text("导入链接 / 分享文本") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("粘贴书籍页链接或 App 分享出来的文本，会自动尝试匹配已启用的数据源。", style = MaterialTheme.typography.bodySmall)
                    OutlinedTextField(
                        value = importText,
                        onValueChange = { importText = it },
                        modifier = Modifier.fillMaxWidth(),
                        placeholder = { Text("https://…") },
                        maxLines = 4,
                    )
                }
            },
            confirmButton = {
                TextButton(
                    enabled = importText.isNotBlank() && !importing,
                    onClick = {
                        importing = true
                        scope.launch {
                            val book = controller.importLink(importText)
                            importing = false
                            if (book != null) {
                                showImport = false
                                importText = ""
                                onBook(book)
                            } else {
                                controller.emitLocal("没有数据源能识别这个链接")
                            }
                        }
                    },
                ) { Text(if (importing) "识别中…" else "导入") }
            },
            dismissButton = {
                TextButton(onClick = { showImport = false }, enabled = !importing) { Text("取消") }
            },
        )
    }
}

// ------------------------------------------------------------------ 书籍详情

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun BookDetailScreen(
    controller: AppController,
    initial: Book,
    onBack: () -> Unit,
    onPlay: (Book, Chapter) -> Unit,
) {
    val library by controller.library.state.collectAsState()
    val player by controller.playerState.collectAsState()
    var book by remember(initial.id) { mutableStateOf(initial) }
    var loading by remember(initial.id) { mutableStateOf(initial.chapters.isEmpty()) }
    var error by remember(initial.id) { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    val favorite = library.favorites.any { it.id == book.id }
    val entry = library.history.firstOrNull { it.book.id == book.id }
    val sourceName = controller.sourceOf(book.sourceId)?.name ?: book.sourceId

    LaunchedEffect(initial.id) {
        if (initial.chapters.isNotEmpty()) {
            loading = false
            return@LaunchedEffect
        }
        loading = true
        error = null
        try {
            book = controller.openBook(initial)
        } catch (t: Throwable) {
            error = t.message ?: "加载详情失败"
        }
        loading = false
    }

    val resumeChapter: Chapter? = remember(book, entry) {
        book.chapters.firstOrNull { it.id == entry?.chapterId } ?: book.chapters.firstOrNull()
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(book.title, maxLines = 1, overflow = TextOverflow.Ellipsis) },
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
            contentPadding = PaddingValues(bottom = 120.dp),
        ) {
            item {
                Column(
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Row(verticalAlignment = Alignment.Top) {
                        BookCover(book = book, modifier = Modifier.size(width = 108.dp, height = 148.dp), corner = 12.dp)
                        Column(
                            modifier = Modifier.weight(1f).padding(start = 16.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Text(book.title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                            if (book.author.isNotBlank()) {
                                Text(book.author, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            Text("来源：$sourceName", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            if (book.category.isNotBlank()) {
                                Text(book.category, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                            if (loading) {
                                Spacer(Modifier.height(6.dp))
                                LoadingView()
                            }
                        }
                    }
                    if (error != null) {
                        Text("加载失败：$error", color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                    }
                    if (book.description.isNotBlank()) {
                        Text(
                            book.description.trim(),
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 6,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Button(
                            onClick = {
                                val chapter = resumeChapter
                                if (chapter != null) onPlay(book, chapter) else controller.emitLocal("还没有可播放的章节")
                            },
                            enabled = resumeChapter != null,
                            modifier = Modifier.weight(1f),
                        ) {
                            Icon(Icons.Filled.PlayArrow, contentDescription = null)
                            Spacer(Modifier.width(4.dp))
                            Text(if (entry != null && entry.positionMs > 0) "继续收听" else "播放第一集")
                        }
                        OutlinedButton(onClick = { controller.toggleFavorite(book) }) {
                            Icon(if (favorite) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder, contentDescription = null, tint = if (favorite) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
                            Spacer(Modifier.width(4.dp))
                            Text(if (favorite) "已收藏" else "收藏")
                        }
                    }
                    HorizontalDivider()
                    Text(
                        "章节（${book.chapters.size}）",
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.SemiBold,
                    )
                }
            }
            itemsIndexed(book.chapters, key = { index, chapter -> "${index}_${chapter.id}" }) { index, chapter ->
                val isCurrent = player.chapterId == chapter.id && player.bookId == book.id
                val savedPos = library.chapterProgress[book.id]?.get(chapter.id) ?: 0L
                Surface(
                    onClick = { onPlay(book, chapter) },
                    color = if (isCurrent) MaterialTheme.colorScheme.primaryContainer.copy(alpha = 0.55f) else androidx.compose.ui.graphics.Color.Transparent,
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 11.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            "${index + 1}",
                            style = MaterialTheme.typography.labelMedium,
                            color = if (isCurrent) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.width(30.dp),
                        )
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                chapter.title,
                                style = MaterialTheme.typography.bodyMedium,
                                fontWeight = if (isCurrent) FontWeight.SemiBold else FontWeight.Normal,
                                color = if (isCurrent) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                            )
                            if (savedPos > 0 && !isCurrent) {
                                Text(
                                    "上次听到 ${formatMs(savedPos)}",
                                    style = MaterialTheme.typography.labelSmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                        if (chapter.durationMs != null && chapter.durationMs > 0) {
                            Text(
                                formatMs(chapter.durationMs),
                                style = MaterialTheme.typography.labelSmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        if (isCurrent) {
                            Spacer(Modifier.width(6.dp))
                            Icon(
                                Icons.Filled.PlayArrow,
                                contentDescription = "正在播放",
                                tint = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.size(18.dp),
                            )
                        }
                    }
                }
            }
            if (!loading && book.chapters.isEmpty() && error == null) {
                item { EmptyView("没有章节", "这个数据源没有返回可播放的章节。") }
            }
        }
    }
}

// ------------------------------------------------------------------ 书源管理

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SourceRepoScreen(
    controller: AppController,
    onBack: () -> Unit,
) {
    val all by controller.allSources.collectAsState()
    val settings by controller.settings.state.collectAsState()
    val scope = rememberCoroutineScope()
    var showFeedDialog by remember { mutableStateOf(false) }
    var feedText by remember { mutableStateOf("") }
    var loginSource by remember { mutableStateOf<ContentSource?>(null) }
    var loginCookieText by remember { mutableStateOf("") }
    var webdavUrl by remember(settings.webdavUrl) { mutableStateOf(settings.webdavUrl) }
    var webdavUser by remember(settings.webdavUser) { mutableStateOf(settings.webdavUser) }
    var webdavPassword by remember(settings.webdavPassword) { mutableStateOf(settings.webdavPassword) }
    var localPath by remember(settings.localPath) { mutableStateOf(settings.localPath) }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("书源管理") },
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
            contentPadding = PaddingValues(bottom = 120.dp),
        ) {
            item {
                Text(
                    "开启需要的数据源。应用不内置内容，所有内容来自你添加的网站、订阅和本地文件。",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                )
            }
            val groups = all.groupBy { it.group }
            groups.forEach { (groupName, list) ->
                item(key = "header_$groupName") {
                    Text(
                        groupName,
                        style = MaterialTheme.typography.titleSmall,
                        fontWeight = FontWeight.SemiBold,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(start = 16.dp, top = 14.dp, bottom = 4.dp),
                    )
                }
                items(list, key = { it.id }) { source ->
                    val enabled = settings.addedSources.contains(source.id)
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(source.name, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                            if (source.description.isNotBlank()) {
                                Text(
                                    source.description,
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            if (source.needsLogin) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    val loggedIn = settings.logins[source.id]?.isLoggedIn == true
                                    Text(
                                        if (loggedIn) "已配置登录信息" else "需要登录（可点击右侧「登录」）",
                                        style = MaterialTheme.typography.labelSmall,
                                        color = if (loggedIn) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.error,
                                    )
                                }
                            }
                        }
                        if (source.needsLogin) {
                            TextButton(onClick = {
                                loginSource = source
                                loginCookieText = settings.logins[source.id]?.cookies ?: ""
                            }) { Text("登录") }
                        }
                        Switch(
                            checked = enabled,
                            onCheckedChange = { controller.toggleSource(source.id) },
                        )
                    }
                }
            }
            item(key = "personal") {
                HorizontalDivider(Modifier.padding(vertical = 8.dp))
                Text(
                    "个人资源配置",
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = FontWeight.SemiBold,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier.padding(start = 16.dp, bottom = 4.dp),
                )
            }
            // 自定义 RSS 订阅
            item(key = "feeds") {
                Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text("自定义 RSS 订阅", style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                            Text("把喜欢的播客/有声节目 RSS 地址加进来，搜索与浏览时都会出现。", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        TextButton(onClick = { feedText = ""; showFeedDialog = true }) {
                            Icon(Icons.Filled.Add, contentDescription = null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(2.dp))
                            Text("添加")
                        }
                    }
                    settings.customFeeds.forEach { url ->
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(url, style = MaterialTheme.typography.bodySmall, modifier = Modifier.weight(1f), maxLines = 2, overflow = TextOverflow.Ellipsis)
                            IconButton(onClick = {
                                controller.settings.setCustomFeeds(settings.customFeeds - url)
                                controller.emitLocal("已移除订阅")
                            }) {
                                Icon(Icons.Filled.Delete, contentDescription = "删除", modifier = Modifier.size(18.dp))
                            }
                        }
                    }
                    if (settings.customFeeds.isEmpty()) {
                        Text("还没有添加订阅地址", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
            // WebDAV
            item(key = "webdav") {
                Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("WebDAV 有声书目录", style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                    Text("指向存放音频文件的 WebDAV 目录地址。", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    OutlinedTextField(value = webdavUrl, onValueChange = { webdavUrl = it }, modifier = Modifier.fillMaxWidth(), placeholder = { Text("https://example.com/dav/有声书") }, singleLine = true, label = { Text("地址") })
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        OutlinedTextField(value = webdavUser, onValueChange = { webdavUser = it }, modifier = Modifier.weight(1f), placeholder = { Text("用户名") }, singleLine = true, label = { Text("用户名") })
                        OutlinedTextField(value = webdavPassword, onValueChange = { webdavPassword = it }, modifier = Modifier.weight(1f), placeholder = { Text("密码") }, singleLine = true, label = { Text("密码") }, visualTransformation = PasswordVisualTransformation())
                    }
                    Row(horizontalArrangement = Arrangement.End, modifier = Modifier.fillMaxWidth()) {
                        TextButton(onClick = {
                            controller.settings.setWebdav(webdavUrl, webdavUser, webdavPassword)
                            controller.emitLocal("WebDAV 配置已保存")
                        }) { Text("保存") }
                    }
                }
            }
            // 本地目录
            item(key = "local") {
                Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text("本地文件夹", style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.Medium)
                    Text("填写应用能访问到的目录绝对路径（如 /storage/emulated/0/Audiobooks），用于从本机音频直接播放。", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    OutlinedTextField(value = localPath, onValueChange = { localPath = it }, modifier = Modifier.fillMaxWidth(), placeholder = { Text("/storage/emulated/0/Audiobooks") }, singleLine = true, label = { Text("目录路径") })
                    Row(horizontalArrangement = Arrangement.End, modifier = Modifier.fillMaxWidth()) {
                        TextButton(onClick = {
                            controller.settings.setLocalPath(localPath)
                            controller.emitLocal("本地目录已保存")
                        }) { Text("保存") }
                    }
                }
            }
        }
    }

    if (showFeedDialog) {
        AlertDialog(
            onDismissRequest = { showFeedDialog = false },
            title = { Text("添加 RSS 订阅") },
            text = {
                OutlinedTextField(
                    value = feedText,
                    onValueChange = { feedText = it },
                    modifier = Modifier.fillMaxWidth(),
                    placeholder = { Text("https://example.com/feed.xml") },
                    singleLine = true,
                )
            },
            confirmButton = {
                TextButton(
                    enabled = feedText.trim().isNotEmpty(),
                    onClick = {
                        val url = feedText.trim()
                        if (!url.startsWith("http://") && !url.startsWith("https://")) {
                            controller.emitLocal("请输入以 http(s):// 开头的 RSS 地址")
                            return@TextButton
                        }
                        if (settings.customFeeds.contains(url)) {
                            controller.emitLocal("这个订阅已经在列表里了")
                        } else {
                            controller.settings.setCustomFeeds(settings.customFeeds + url)
                            controller.emitLocal("已添加订阅，启用「自定义 RSS 订阅」后即可搜索")
                        }
                        showFeedDialog = false
                    },
                ) { Text("添加") }
            },
            dismissButton = { TextButton(onClick = { showFeedDialog = false }) { Text("取消") } },
        )
    }

    loginSource?.let { source ->
        AlertDialog(
            onDismissRequest = { loginSource = null },
            title = { Text("登录 ${source.name}") },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("1. 在浏览器打开登录页并完成登录；2. 复制 Cookie（如 SESSDATA=…; bili_jct=…）粘贴到下方。", style = MaterialTheme.typography.bodySmall)
                    OutlinedButton(onClick = { controller.openUrl(source.loginUrl) }) {
                        Icon(Icons.Filled.Link, contentDescription = null, modifier = Modifier.size(16.dp))
                        Spacer(Modifier.width(4.dp))
                        Text("打开登录页")
                    }
                    OutlinedTextField(
                        value = loginCookieText,
                        onValueChange = { loginCookieText = it },
                        modifier = Modifier.fillMaxWidth(),
                        placeholder = { Text("粘贴 Cookie") },
                        maxLines = 4,
                    )
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    if (loginCookieText.isBlank()) {
                        controller.settings.clearLogin(source.id)
                        controller.emitLocal("已清除登录信息")
                    } else {
                        controller.settings.saveLogin(source.id, loginCookieText.trim())
                        controller.emitLocal("登录信息已保存")
                    }
                    loginSource = null
                }) { Text("保存") }
            },
            dismissButton = { TextButton(onClick = { loginSource = null }) { Text("取消") } },
        )
    }
}

private fun Modifier.size18() = this
