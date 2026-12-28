package com.tinghu.tingshu.core

/** 目录中的一个可选项；value 原样传给 ContentSource.catalog。 */
data class SourceCategoryTab(val title: String, val value: String)

/** 一组目录选项，对应浏览页的一级频道和二级筛选。 */
data class SourceCategoryGroup(
    val title: String = "",
    val tabs: List<SourceCategoryTab>,
)

/**
 * 所有数据源的契约。应用本身不内置任何音频内容，与 Dart 版 `lib/sources/source.dart` 对应。
 */
interface ContentSource {
    val id: String
    val name: String
    val description: String

    /** 书源页的分组标签。默认归到「在线内容」，本地 / 订阅类各自覆盖。 */
    val group: String get() = "在线内容"

    /** 标记依赖用户自己的订阅、文件或存储配置的数据源。 */
    val isPersonalResource: Boolean get() = false

    val supportsSearch: Boolean get() = false
    val supportsCatalog: Boolean get() = false
    val supportsImport: Boolean get() = false
    val categories: List<String> get() = emptyList()

    /** 两级目录。旧源默认只有一个无标题分组，分类字符串保持不变。 */
    suspend fun categoryGroups(): List<SourceCategoryGroup> {
        if (categories.isEmpty()) return emptyList()
        return listOf(
            SourceCategoryGroup(tabs = categories.map { SourceCategoryTab(title = it, value = it) }),
        )
    }

    val needsLogin: Boolean get() = false
    val loginUrl: String get() = ""
    val loginCookieKeys: List<String> get() = emptyList()
    val signatureHeader: String get() = ""

    fun configure(context: SourceContext) {}

    suspend fun search(keyword: String, page: Int = 1): List<Book> = emptyList()

    suspend fun catalog(category: String = "", page: Int = 1): List<Book> = emptyList()

    suspend fun detail(book: Book): Book = book

    suspend fun resolve(book: Book, chapter: Chapter): Playable =
        throw UnsupportedOperationException("${name} 暂不支持播放解析")

    /** 从用户粘贴的分享文本 / 链接中导入一本书。 */
    suspend fun importLink(input: String): Book? = null
}

/** 数据源注册表，对应 Dart 版 `lib/sources/registry.dart`。 */
class SourceRegistry(sources: List<ContentSource>? = null) {
    private val _sources: MutableList<ContentSource> = ArrayList(sources ?: defaultSources())
    private var context: SourceContext? = null

    val sources: List<ContentSource> get() = _sources.toList()

    /** 注册一个独立实现；同 id 时替换旧实例。 */
    fun register(source: ContentSource) {
        _sources.removeAll { it.id == source.id }
        context?.let { source.configure(it) }
        _sources.add(source)
    }

    /** 用一组新实例替换某个前缀的源（自定义书源 / 动态规则源用）。 */
    fun replaceByPrefix(prefix: String, items: List<ContentSource>) {
        _sources.removeAll { it.id.startsWith(prefix) }
        context?.let { ctx -> items.forEach { it.configure(ctx) } }
        _sources.addAll(items)
    }

    fun configure(ctx: SourceContext) {
        context = ctx
        _sources.forEach { it.configure(ctx) }
    }

    operator fun get(id: String): ContentSource? = _sources.firstOrNull { it.id == id }
}

/**
 * 默认注册的数据源实现集合。
 *
 * 与 Dart 版注册表一致：只列出可添加的实现，应用不会默认启用任何源。
 * 每个实现都在 `sources` 包里；新增实现只需在这里加一行。
 */
fun defaultSources(): List<ContentSource> = listOf(
    com.tinghu.tingshu.sources.CustomRssSource(),
    com.tinghu.tingshu.sources.PodcastSource(),
    com.tinghu.tingshu.sources.YtysxsSource(),
    com.tinghu.tingshu.sources.Psmp3Source(),
    com.tinghu.tingshu.sources.NianYinSource(),
    com.tinghu.tingshu.sources.YouTingSource(),
    com.tinghu.tingshu.sources.CctvSource(),
    com.tinghu.tingshu.sources.CnRadioSource(),
    com.tinghu.tingshu.sources.TingTingFmSource(),
    com.tinghu.tingshu.sources.WebDavSource(),
    com.tinghu.tingshu.sources.LocalSource(),
)
