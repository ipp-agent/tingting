# 自定义书源（JSON 规则）

软件本身不带内容：内置书源是编译进去的，自定义书源则是一份 JSON 规则，运行时装进注册表，可以随时新增、编辑、删除、复制。

入口：**设置 → 书源管理 → 自定义书源**。保存后立即出现在书源列表，分组取规则里的 `group`（默认「自定义」）。

## 规则结构

| 字段 | 必填 | 说明 |
|---|---|---|
| `id` | 是 | 唯一标识，只能字母 / 数字 / 下划线；实际源 id 为 `custom_<id>` |
| `name` | 是 | 显示名称 |
| `group` | 否 | 书源页的分组，默认「自定义」 |
| `description` | 否 | 一句话说明 |
| `home` | 是 | 站点根地址，相对链接都基于它补全 |
| `headers` | 否 | 额外请求头，例如 `{"Referer": "https://..."}` |
| `categories` | 否 | 模块名 → 列表 URL，例如 `{"新闻": "/api/list?cat=news"}` |
| `search` | 否 | 搜索规则；与 `catalog` 至少配一个 |
| `catalog` | 否 | 分类列表规则，需要配合 `categories` |
| `detail` | 否 | 详情与目录规则；没有它就只有书名、点进去没有章节 |
| `play` | 是 | 音频地址怎么取 |

`search` / `catalog`：

| 字段 | 说明 |
|---|---|
| `url` | 请求地址模板 |
| `items` | 条目集合：JSON 路径或正则 |
| `id` | 条目标识；留空时用书名哈希兜底 |
| `title` / `author` / `cover` / `description` | 条目字段 |

`detail`：

| 字段 | 说明 |
|---|---|
| `url` | 详情地址模板，可用 `{id}` |
| `title` / `author` / `cover` / `description` | 书籍字段 |
| `chapters` | 章节集合：JSON 路径或正则 |
| `where` | 条目过滤：`{"path": "$.format", "contains": "MP3"}`，用于从混合文件列表挑格式 |
| `chapterId` / `chapterTitle` / `chapterUrl` | 单集字段，`chapterUrl` 留空则用详情页地址 |
| `chapterUrlPrefix` | 章节地址前缀，可用 `{id}` 指代书 rawId（例如 `https://archive.org/download/{id}/`） |
| `chapterTitleStrip` | 章节名后缀清理正则（例如 `\\.mp3$`） |

`play`：

| 字段 | 说明 |
|---|---|
| `url` | 请求哪一页；留空则用章节的 `chapterUrl` |
| `audio` | 音频地址的取值规则（JSON 路径 / 正则 / 字面值）；写成 `{chapterUrl}` 时章节地址本身就是音频地址，不再请求页面 |

## 取值语法

1. **模板**：`{keyword}`（已 URL 编码）、`{keywordRaw}`（原文）、`{id}`、`{category}`、`{page}`、`{chapterId}`、`{chapterUrl}`。
2. **JSON 路径**：`$.data.list[*].title`、`$.data[0].name`、`$`（根）。带 `[*]` 时返回数组。
3. **正则**：`regex:src="([^"]+\.mp3)"`，取第一个匹配的第 1 个分组（没有分组取整段）。
4. **字面值**：其他字符串原样使用，同样会替换占位符。

地址会自动补全：`/a.jpg` → `home` + 路径，`//cdn/a.mp3` → `https://`，`a/b` → 相对 `home` 解析。

## 完整示例（可直接用）

搜索公开电台并直接播放，音源来自 radio-browser：

```json
{
  "id": "sample_radio",
  "name": "示例：radio-browser 电台",
  "group": "自定义",
  "description": "按关键词搜索公开电台，点开直接播放",
  "home": "https://de1.api.radio-browser.info",
  "search": {
    "url": "/json/stations/search?name={keyword}&limit=20&hidebroken=true",
    "items": "$",
    "id": "$.stationuuid",
    "title": "$.name",
    "cover": "$.favicon",
    "description": "$.tags"
  },
  "detail": {
    "url": "/json/stations/byuuid/{id}",
    "title": "$[0].name",
    "cover": "$[0].favicon",
    "description": "$[0].tags",
    "chapters": "$[0]",
    "chapterId": "$.stationuuid",
    "chapterTitle": "$.name"
  },
  "play": { "audio": "$.url_resolved" }
}
```

App 里点「填入示例」也能拿到这份规则。实测：搜索「中国之声」返回 6 条，详情 1 个章节，音频 200 `audio/mpeg`。

## 预设规则包

仓库根目录 `presets/` 存放标准规则文件：它们随应用编译成「源仓库 → 内置内容源（公开接口）」里的内置源（Radio Browser、Internet Archive、LibriVox，默认不启用），同时也是一份份可直接「导入 JSON」的示例。CI 里有测试保证每份规则都能解析、通过校验，且与内置源的 id 不冲突。改规则只需要提交 PR 到这个目录。

## 能做什么、不能做什么

能：

- 接任何**公开** JSON 接口或 HTML 页面（HTML 用 `items` + `regex:` 切块，字段再用正则取值）；
- 给只有分享链接的站点补一个「以 id 拼详情地址」的规则；
- 用 `headers` 带上你自己的 Referer / Cookie（只影响请求，不绕过付费）。

不能：

- 运行时加载 Dart 插件（Android 是 AOT 编译，没有动态加载）；
- 登录、签名、解密类接口——这些不是规则能补的，需要站点自己开放；
- 自动导入分享链接（自定义源只做搜索 / 分类 / 详情 / 播放）。

## 调试建议

1. 先用浏览器或 curl 把 URL 跑通，确认返回的是 JSON 还是 HTML；
2. 路径从根开始写，先 `items` 能看到条数，再补 `title`；
3. 报「按规则没有取到音频地址」时，检查 `play.audio` 是不是落在了数组上（取第一条用 `$[0].url` 或 `$.list[*].url`）；
4. 保存时的校验错误会直接显示在编辑框下方。
