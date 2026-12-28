package com.tinghu.tingshu.sources.dynamic

import com.tinghu.tingshu.core.ContentSource

/**
 * 随应用编译的内置动态书源（由 Dart 原版 presets 目录下的 JSON 文件原样嵌入）。
 *
 * 生成方式：把 presets 目录下的 JSON 完整内容转成 Kotlin 原始字符串，只把 `$` 写成 `${'$'}`
 * 以免被当成模板；规则文本本身与 Dart 版逐字节一致。新增预设时按 [BUILTIN_PRESET_FILES] 的顺序追加。
 */
object BuiltinPresets {
    /** 内置预设的 rule id 前缀：与用户自定义规则的 `custom_` 互不覆盖。 */
    const val ID_PREFIX: String = "builtin_"

    const val PRESET_RADIO_BROWSER: String = """
{
  "id": "radio_browser",
  "name": "Radio Browser 网络电台",
  "group": "预设 · 电台",
  "description": "全球网络电台（含中文台），搜索 + 点开即听，直播流",
  "home": "https://de1.api.radio-browser.info",
  "categories": {
    "全部": "/json/stations/search?limit=50&hidebroken=true&order=clickcount&reverse=true&countrycode=CN",
    "新闻": "/json/stations/search?limit=50&hidebroken=true&order=clickcount&reverse=true&countrycode=CN&tag=news",
    "音乐": "/json/stations/search?limit=50&hidebroken=true&order=clickcount&reverse=true&countrycode=CN&tag=music"
  },
  "search": {
    "url": "/json/stations/search?name={keyword}&limit=30&hidebroken=true",
    "items": "${'$'}",
    "id": "${'$'}.stationuuid",
    "title": "${'$'}.name",
    "cover": "${'$'}.favicon",
    "description": "${'$'}.tags"
  },
  "detail": {
    "url": "/json/stations/byuuid/{id}",
    "title": "${'$'}[0].name",
    "cover": "${'$'}[0].favicon",
    "description": "${'$'}[0].tags",
    "chapters": "${'$'}[0]",
    "chapterId": "${'$'}.stationuuid",
    "chapterTitle": "${'$'}.name"
  },
  "play": { "audio": "${'$'}.url_resolved" }
}
"""

    const val PRESET_INTERNET_ARCHIVE: String = """
{
  "id": "internet_archive",
  "name": "Internet Archive 公版馆藏",
  "group": "预设 · 公版有声书",
  "description": "LibriVox 有声书 / 老电台 / 历史录音，MP3 直链可缓存",
  "home": "https://archive.org",
  "categories": {
    "有声书": "/advancedsearch.php?q=collection%3Alibrivoxaudio&fl%5B%5D=identifier&fl%5B%5D=title&fl%5B%5D=creator&rows=20&output=json",
    "老电台": "/advancedsearch.php?q=mediatype%3Aaudio+AND+subject%3A%22Old+Time+Radio%22&fl%5B%5D=identifier&fl%5B%5D=title&fl%5B%5D=creator&rows=20&output=json",
    "历史录音": "/advancedsearch.php?q=mediatype%3Aaudio+AND+collection%3Aaudio_music&fl%5B%5D=identifier&fl%5B%5D=title&fl%5B%5D=creator&rows=20&output=json"
  },
  "search": {
    "url": "/advancedsearch.php?q={keyword}+AND+mediatype%3Aaudio&fl%5B%5D=identifier&fl%5B%5D=title&fl%5B%5D=creator&rows=20&output=json",
    "items": "${'$'}.response.docs",
    "id": "${'$'}.identifier",
    "title": "${'$'}.title",
    "author": "${'$'}.creator"
  },
  "detail": {
    "url": "/metadata/{id}",
    "title": "${'$'}.metadata.title",
    "author": "${'$'}.metadata.creator",
    "description": "${'$'}.metadata.description",
    "chapters": "${'$'}.files[*]",
    "where": { "path": "${'$'}.format", "contains": "MP3" },
    "chapterId": "${'$'}.name",
    "chapterTitle": "${'$'}.name",
    "chapterUrl": "${'$'}.name",
    "chapterTitleStrip": "\\.mp3${'$'}",
    "chapterUrlPrefix": "https://archive.org/download/{id}/"
  },
  "play": { "audio": "{chapterUrl}" }
}
"""

    const val PRESET_LIBRIVOX: String = """
{
  "id": "librivox",
  "name": "LibriVox 公版有声书",
  "group": "预设 · 公版有声书",
  "description": "志愿者朗读的公版有声书；公开目录搜索，分章 MP3 直连",
  "home": "https://librivox.org",
  "search": {
    "url": "/api/feed/audiobooks/?title={keyword}&format=json&extended=1&coverart=1&limit=20",
    "items": "${'$'}.books[*]",
    "id": "${'$'}.id",
    "title": "${'$'}.title",
    "cover": "${'$'}.coverart_thumbnail",
    "description": "${'$'}.description"
  },
  "detail": {
    "url": "/api/feed/audiobooks/?id={id}&format=json&extended=1&coverart=1",
    "title": "${'$'}.books[0].title",
    "cover": "${'$'}.books[0].coverart_thumbnail",
    "description": "${'$'}.books[0].description",
    "chapters": "${'$'}.books[0].sections[*]",
    "chapterId": "${'$'}.section_number",
    "chapterTitle": "${'$'}.title",
    "chapterUrl": "${'$'}.listen_url"
  },
  "play": {
    "audio": "{chapterUrl}"
  }
}
"""

    /** 内置预设对应的 Dart 原版文件（顺序即 [BUILTIN_PRESETS] 的顺序）。 */
    val FILES: List<String> = listOf(
        "presets/radio-browser.json",
        "presets/internet-archive.json",
        "presets/librivox.json",
    )

    /** 内置预设 JSON 原文，按 Dart 版 [radio-browser, internet-archive, librivox] 注册顺序排列。 */
    val ALL: List<String> = listOf(
        PRESET_RADIO_BROWSER,
        PRESET_INTERNET_ARCHIVE,
        PRESET_LIBRIVOX,
    )
}

/** 内置预设 JSON 原文（完整内容），顺序与 Dart 版内置书源注册顺序一致。 */
val BUILTIN_PRESETS: List<String> get() = BuiltinPresets.ALL

/** 内置预设对应的 Dart 原版文件路径。 */
val BUILTIN_PRESET_FILES: List<String> get() = BuiltinPresets.FILES

/**
 * 解析内置预设。与 Dart `loadBuiltinRules` 的容错一致：单份 JSON 解析失败或校验不通过
 * 时跳过该份预设，不影响其余预设。
 */
fun builtinRules(presets: List<String> = BUILTIN_PRESETS): List<SourceRule> =
    presets.mapNotNull { text ->
        val rule = SourceRule.tryParse(text) ?: return@mapNotNull null
        if (rule.validate() != null) null else rule
    }

/**
 * 构造所有内置预设的动态书源，id 为 `builtin_<ruleId>`（如 `builtin_radio_browser`），
 * 与 Dart 的 `DynamicSource(rule, idPrefix: "builtin_")` 一致。坏预设会被跳过。
 */
fun builtinDynamicSources(presets: List<String> = BUILTIN_PRESETS): List<ContentSource> =
    builtinRules(presets).map { DynamicSource(it, idPrefix = BuiltinPresets.ID_PREFIX) }
