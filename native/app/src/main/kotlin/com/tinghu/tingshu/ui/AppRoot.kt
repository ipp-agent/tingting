package com.tinghu.tingshu.ui

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.List
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import com.tinghu.tingshu.AppController
import com.tinghu.tingshu.AppEvent
import com.tinghu.tingshu.core.Book
import com.tinghu.tingshu.data.LibraryEntry
import kotlinx.coroutines.launch

sealed interface Screen {
    data object Home : Screen
    data class Browse(val sourceId: String) : Screen
    data object Search : Screen
    data class Detail(val book: Book) : Screen
    data object Player : Screen
    data object Library : Screen
    data object Settings : Screen
    data object SourceRepo : Screen
}

private fun isTopLevel(screen: Screen): Boolean =
    screen == Screen.Home || screen == Screen.Search || screen == Screen.Library || screen == Screen.Settings

private fun openExternal(context: Context, url: String) {
    try {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
    } catch (_: Throwable) {
        // 没有浏览器等可处理的应用时静默忽略
    }
}

@Composable
fun AppRoot(controller: AppController, initialImportText: String? = null) {
    val context = LocalContext.current
    val settings by controller.settings.state.collectAsState()
    val snapshot by controller.playerState.collectAsState()
    val currentBook by controller.currentBook.collectAsState()
    var screen by remember { mutableStateOf<Screen>(Screen.Home) }
    val backStack = remember { mutableStateListOf<Screen>() }
    val snackbarHostState = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()

    fun push(next: Screen) {
        backStack.add(screen)
        screen = next
    }

    fun back() {
        screen = if (backStack.isNotEmpty()) backStack.removeAt(backStack.lastIndex) else Screen.Home
    }

    fun switchTab(tab: Screen) {
        backStack.clear()
        screen = tab
    }

    BackHandler(enabled = backStack.isNotEmpty() || screen != Screen.Home) {
        if (backStack.isNotEmpty()) back() else switchTab(Screen.Home)
    }

    LaunchedEffect(controller) {
        controller.events.collect { event ->
            when (event) {
                is AppEvent.Error -> {
                    launch { snackbarHostState.showSnackbar(event.message) }
                }
                is AppEvent.Message -> {
                    launch { snackbarHostState.showSnackbar(event.message) }
                }
                is AppEvent.External -> {
                    openExternal(context, event.url)
                }
            }
        }
    }

    LaunchedEffect(initialImportText) {
        val text = initialImportText?.trim()
        if (!text.isNullOrEmpty()) {
            val book = controller.importLink(text)
            if (book != null) {
                push(Screen.Detail(book))
            } else {
                launch { snackbarHostState.showSnackbar("未能识别分享的链接或文本") }
            }
        }
    }

    TingshuTheme(themeMode = settings.themeMode, seedIndex = settings.themeSeedIndex) {
    Scaffold(
        snackbarHost = { SnackbarHost(snackbarHostState) },
        bottomBar = {
            Column {
                if (screen != Screen.Player && snapshot.bookId != null) {
                    MiniPlayer(
                        snapshot = snapshot,
                        book = currentBook,
                        onOpen = { push(Screen.Player) },
                        onToggle = { controller.togglePlayPause() },
                    )
                }
                if (isTopLevel(screen)) {
                    NavigationBar {
                        NavigationBarItem(
                            selected = screen == Screen.Home,
                            onClick = { switchTab(Screen.Home) },
                            icon = { Icon(Icons.Filled.Home, contentDescription = null) },
                            label = { Text("首页") },
                        )
                        NavigationBarItem(
                            selected = screen == Screen.Search,
                            onClick = { switchTab(Screen.Search) },
                            icon = { Icon(Icons.Filled.Search, contentDescription = null) },
                            label = { Text("搜索") },
                        )
                        NavigationBarItem(
                            selected = screen == Screen.Library,
                            onClick = { switchTab(Screen.Library) },
                            icon = { Icon(Icons.Filled.List, contentDescription = null) },
                            label = { Text("书库") },
                        )
                        NavigationBarItem(
                            selected = screen == Screen.Settings,
                            onClick = { switchTab(Screen.Settings) },
                            icon = { Icon(Icons.Filled.Settings, contentDescription = null) },
                            label = { Text("设置") },
                        )
                    }
                }
            }
        },
    ) { padding ->
            Box(Modifier.fillMaxSize().padding(padding)) {
                when (val current = screen) {
                    Screen.Home -> HomeScreen(
                        controller = controller,
                        onBrowse = { push(Screen.Browse(it)) },
                        onBook = { push(Screen.Detail(it)) },
                        onEntry = { entry ->
                            scope.launch {
                                if (resumeEntry(controller, entry)) push(Screen.Player)
                            }
                        },
                        onManageSources = { push(Screen.SourceRepo) },
                        onSettings = { switchTab(Screen.Settings) },
                    )
                    is Screen.Browse -> BrowseScreen(
                        controller = controller,
                        sourceId = current.sourceId,
                        onBack = { back() },
                        onBook = { push(Screen.Detail(it)) },
                    )
                    Screen.Search -> SearchScreen(
                        controller = controller,
                        onBook = { push(Screen.Detail(it)) },
                    )
                    is Screen.Detail -> BookDetailScreen(
                        controller = controller,
                        initial = current.book,
                        onBack = { back() },
                        onPlay = { book, chapter ->
                            controller.play(book, chapter)
                            push(Screen.Player)
                        },
                    )
                    Screen.Library -> LibraryScreen(
                        controller = controller,
                        onBook = { push(Screen.Detail(it)) },
                        onEntry = { entry ->
                            scope.launch {
                                if (resumeEntry(controller, entry)) push(Screen.Player)
                            }
                        },
                        onOpenPlayer = { push(Screen.Player) },
                    )
                    Screen.Settings -> SettingsScreen(
                        controller = controller,
                        onBack = { back() },
                        onManageSources = { push(Screen.SourceRepo) },
                    )
                    Screen.SourceRepo -> SourceRepoScreen(
                        controller = controller,
                        onBack = { back() },
                    )
                    Screen.Player -> PlayerScreen(
                        controller = controller,
                        onBack = { back() },
                    )
                }
            }
    }
    }
}
