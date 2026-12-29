# 拾音听书 · Tingshu

> 一款**插件化数据源**的 Android 听书应用。应用本身不附带任何内容，听什么由你启用的数据源决定。

[![Build & Release](https://github.com/ipp-agent/tingting/actions/workflows/build.yml/badge.svg)](https://github.com/ipp-agent/tingting/actions/workflows/build.yml)
![Flutter](https://img.shields.io/badge/Flutter-3.50-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.14-0175C2?logo=dart&logoColor=white)
![Platform](https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white)

<table>
  <tr>
    <td align="center"><img src="screenshots/01-sources-light.png" width="210" alt="书源"></td>
    <td align="center"><img src="screenshots/06-source-browse.png" width="210" alt="书源内容"></td>
    <td align="center"><img src="screenshots/14-player-live.png" width="210" alt="直播播放器"></td>
    <td align="center"><img src="screenshots/13-radio.png" width="210" alt="电台直播"></td>
  </tr>
  <tr>
    <td align="center">书源</td>
    <td align="center">书源内容</td>
    <td align="center">直播播放器</td>
    <td align="center">电台直播</td>
  </tr>
</table>

## 简介

拾音听书把「内容」和「客户端」拆成两层：客户端只负责发现、目录、播放、书架这些通用能力，所有书籍和音频都由实现了 `ContentSource` 接口的数据源提供。新增一个站点，只需要写一个数据源类并在注册表里加一行，界面和播放链路都不用改。

> **本仓库是 Flutter 版**。同一应用的 **Kotlin 原生版**（Kotlin + Jetpack Compose + Media3，共用包名 `com.tinghu.tingshu_app`，可覆盖安装并自动迁移本版数据）已独立为另一个仓库：[ipp-agent/tingting-native](https://github.com/ipp-agent/tingting-native)。本仓库从 2026-12-28 起不再包含原生代码；此前 `native-v1.16.0` 标签与 Release 仍保留，作为迁移记录。

**应用出厂不启用任何书源**：所有内容源都要在「源仓库」里勾选或导入（首页空态有入口，抽屉 → 源仓库），随时可移除。仓库里内置的是**实现**，不是内容；`presets/` 里的规则既是**可导入的示例**，也随应用编译成**三份内置公开源**（Radio Browser、Internet Archive、LibriVox，默认同样不启用），都不构成默认可用内容。

源仓库入口：

| 入口 | 说明 |
|---|---|
| 导入 JSON | 把一份完整的规则 JSON 复制到剪贴板，点按钮粘贴进编辑器确认保存 |
| 从 URL 导入 | 填规则 JSON 的链接（例如 `presets/` 的 raw 链接、自建托管），拉回后进编辑器确认 |
| 手动编辑 | 空白编辑器自己写 |
| 我的书源 | 已添加的规则，随时编辑 / 删除 / 复制 |
| 内置实现 | 公开站点源、内置规则源（Radio Browser / Internet Archive / LibriVox）、本地目录、WebDAV、SMB，勾选后启用|
| ZIP / JS 插件 | 导入包含 `manifest.json` 与 JS 脚本的插件包，由内置 QuickJS 引擎执行 |

三类书源：

| 类型 | 说明 | 例子 |
|---|---|---|
| JSON 规则源 | 用 URL 模板 / JSON 路径 / 正则描述公开接口，纯数据、可导入可编辑，**改规则不用重新编译** | `presets/` 里的内置三份公开源、自己写的规则 |
| 代码源 | 需要特殊解析或流式读取，纯数据表达不了，因此是编译进应用的实现，**默认不启用** | 央视、云听、听听FM、念音 / 有听、悦听、评书随身听|
| 自有资源 | 用户自己的存储 / 订阅 | WebDAV / NAS、SMB、本地目录、自己的 RSS|

「出厂不带源」指的是**不带任何可用内容**：应用里没有任何默认开启的内容源，内置实现只是可选项，全部要你在源仓库里手动勾选。

音频都在应用内直连播放，支持倍速、定时、后台与续播。默认书源列表不再包含需要账号登录的高级源。

`presets/` 目录里的每份 JSON 都是标准自定义书源规则，一份两用：既随应用编译成「源仓库 → 内置内容源（公开接口）」里的内置源（Radio Browser、Internet Archive、LibriVox，**默认不启用**，勾选后才出现），也可以复制内容「导入 JSON」或用 raw 链接「从 URL 导入」当示例改。规则字段见 [docs/custom-sources.md](docs/custom-sources.md)。

## 导航结构

```
书源（首页）
├── 书源列表：公开站点源 / 自有资源
│   └── 进入某个书源 → 二级导航 = 该书源的模块（分类）→ 内容网格 → 详情 → 播放
├── 搜索：顶栏进入，可跨源聚合，也可只在某个书源内搜
├── 收藏
├── 历史
└── 抽屉：正在播放 / 继续收听 / 书签 / 听书统计 / 源仓库 / 缓存管理 / 内容与扩展 / 设置 / 关于
```

界面参考了同类应用「我的听书」的骨架（底栏 + 抽屉 + 书源优先），但去掉了它那个写死的「本地书库」入口：本地音频与 WebDAV 在这里只是两个普通书源，选中哪个书源，二级导航就换成那个书源自己的模块。

## 功能

**书源**

- 应用本身只是空壳：书源全部从「源仓库」添加（分组列出每个源的能力），不想要随时移除
- 已添加的书源在首页按组排列；跳转型源（只能去官方页播放的）一律不收录
- 书源页支持按名称 / 说明筛选与 1–5 列网格切换；源卡片显示评分、热度、含广告与登录状态，并保留搜索与链接导入入口
- 点进一个书源，导航换成**这个源自己的模块**；支持「一级频道 + 二级分类筛选」，下面的内容跟着选择走，换源就换一套目录
- 本地音频、WebDAV 也是书源，没有单独的「本地书库」入口
- 电台是其中一组书源（电台直播）：新闻 / 音乐 / 交通 / 文艺 / 娱乐 / 资讯 六个模块，卡片带 LIVE 角标，点一下直接开播
- 多源聚合搜索：并发查询所有已启用数据源，按 `book.id` 去重，再按标题 / 作者相关度排序
- 也可以关闭聚合搜索只查首个已启用源，或开启精确搜索只保留书名 / 作者包含完整关键词的结果
- 搜索页记录最近 20 条关键词（点击重用、单条删除、一键清空），支持列表 / 表格布局切换
- 也可以在单个书源内搜索；单源失败不拖垮整页，页面提示是哪几个源不可用并支持重试

**播放**

- 在线播放、0.5×–3.0× 自由倍速（滑杆任意调）、1–720 分钟自定义定时关闭
- 待播放列表：播放页一键展开整本目录，点任意一集直接切，可开关自动连播
- 缓存：可勾选任意集提前下载；自动缓存默认开启（当前集 + 后续 N 集，N 可设 1–20），播放时优先命中本地文件
- 缓存上限可设（512 MB–4 GB / 不限），超出后按最久远的缓存逐条清理；「缓存管理」可看占用、按书删除或一键清空
- 播放页右上角「更多」是菜单，不会一点就跳出 App；播放来源用「在线 / 缓存」标记
- **电台直播**：直播流没有总时长，播放页显示「直播中 · 不支持拖动进度」，不显示进度条与倍速；直播不计入收听历史
- 通知权限：首次启动自动申请 Android 13+ 的通知授权，设置页有状态与一键跳转系统设置
- 后台播放：通知栏与锁屏控制（`just_audio_background` + `audio_service`）
- 自动连播：一集播完自动进入同书下一集，可在设置里关闭
- 进度续播：章节级书签，重启后从上次位置继续；倍速同样会被记住
- 恢复播放时可设后退秒数（0–60 秒）；设置页可开关播放时屏幕常亮、锁屏 / 通知封面、显示播放模式按钮与定时关闭后完全停止服务
- 播放页「更多」提供书籍简介、搜索当前书籍、添加位置书签、缓存设置与字幕 / 歌词字号；顶栏可一键添加位置书签，音量弹层支持 ±0.2 微调

**收藏与历史**

- 收藏独立成页，历史记录带进度条、剩余时长与当前集，可单条滑动删除或一键清空
- 收藏支持按默认顺序 / 书名 / 作者 / 播放进度排序、重命名当前分类、剪贴板导出与导入；可设置点击收藏直接开始播放
- 详情页章节目录支持 1–3 列布局、已下载标记与一键删除本书缓存
- 进度落盘节流（10s 写盘、2s 通知 UI），暂停或切集时立即落盘，避免杀进程丢进度
- 历史记录只保存章节 id / 标题 / 时长，不为每集序列化整份目录

**收听与个性化**

- 每本书独立的倍速、音量、循环模式（顺序 / 单集 / 列表）与片头片尾跳过
- 睡眠定时：按分钟、当前集结束、N 集结束，结束前 10 秒渐弱
- 静音跳过；快进 / 快退步长 15 / 30 / 60 秒可设
- 书签：任意位置添加，一键跳回该位置继续播
- 音效：标准 / 人声 / 低音 / 高音 / 夜间 5 种预设（**仅 Android**，依赖 `just_audio` 的 Equalizer 与 LoudnessEnhancer，其他平台优雅降级为原声）
- 播放器外观：经典 / 沉浸 / 黑胶 / 极简 / 文稿 5 种，黑胶随真实播放状态旋转
- 通知栏语义：默认 / 有声书（快退快进）/ 章节（上一集下一集）三档偏好
- 听书统计：书籍排行、24 小时分布、星期分布、连续打卡、12 周热力图，可导出 / 导入 JSON

**电子书与朗读**

- 导入 TXT / EPUB / PDF（文本型）/ MOBI / AZW / AZW3
- 系统 TTS 分段朗读，可调语速与音色，朗读位置与阅读进度联动
- 明确不支持：DRM 加密书、扫描版 PDF、缺少支持的 KF8 / HUFF-CDIC 压缩

**文稿**

- 导入 SRT / WebVTT / LRC，读取 MP3 内嵌 USLT / SYLT 与 FLAC `LYRICS`
- 播放页可打开章节文稿，点任意一行跳转播放位置；文稿与歌词字号支持小 / 中 / 大三档
- 可选接 OpenAI 兼容接口做远程转写（自己填地址与密钥，不内置任何服务商）

**扩展与同步**

- ZIP / JS 插件：导入插件包，内置 QuickJS 引擎执行，映射搜索 / 目录 / 详情 / 播放
- ShunSources 5.7：导入后适配哔哩哔哩、喜马拉雅、听中国、懒人听书、网易云播客、百家讲坛、书音 FM、博看有声、云图有声、酷我畅听、听友听书、新闻联播、央视直播、央视听音、心理 FM、念音网、有听网、乐听吧、米听书、囧贼听书网、一夜幻听、单田芳评书网、听书网、电台网、声音巴士、Apple 播客、云听、全球电台、听听 FM、悦听有声书和评书随身听；合集里的其他源脚本暂未适配
- 云同步：走 WebDAV 同步收藏、历史、逐集进度、书签与自定义规则，记录级合并 + 删除墓碑，避免多端互相覆盖
- MCP：本机 `127.0.0.1` 服务，可被外部 AI 工具调用搜索、播放、书源测试等工具
- Android 外部分享：从其他应用「分享」音频或电子书文件过来可直接导入

**其他**

- 链接导入：粘贴分享文案即可，自动从文本里抽取链接（支持播客与 RSS）
- 书源开关：关掉的源不再出现在书源列表、搜索与导入里
- 网络：可自定义请求 User-Agent（留空使用内置浏览器 UA）
- 启动时自动打开指定页面（书源 / 收藏 / 历史 / 正在播放）
- 封面：可指定本地默认封面图片、强制所有书籍使用默认封面，并一键清除封面缓存
- Material 3 主题：跟随系统 / 浅色 / 深色，7 种种子色可换
- 离线演示模式：不联网也能把界面完整走一遍

## 数据源

应用出厂**不启用任何内容源**。下面这些是编译进应用的实现，都需要在「源仓库」里勾选后才会出现在书源列表、搜索与导入里。

**公开站点源（无需登录）**

| 源 | 目录 / 搜索 | 播放 | 已知限制 |
|---|---|---|---|
| 播客（Apple 目录） | 公开搜索接口 + 精选订阅 | RSS 里的 `enclosure` 直链 | 搜索结果不带章节，点开才拉 RSS |
| 悦听有声书 | 7 个分类 + 分页 | 带 Referer 直链 | 站内搜索有人机验证，故不支持搜索；支持链接导入 |
| 一夜幻听 | 首页目录 + 站内搜索 | 播放页音频地址 | 搜索可能要求验证码；应用内暂不支持人工验证 |
| 博看有声 | 图书 / 专辑分类与搜索 | 章节音频直链 | 目录访问依赖公开 API 可用性 |
| 云图有声 | 52 个图书分类 + 搜索 | 章节音频直链 | 目录与音频接口可能变动 |
| 酷我畅听 | 搜索、分类与专辑章节 | 获取临时播放地址后直连 | 付费内容可能无法播放 |
| 书音FM | 站内搜索、链接导入与章节 | MD5 签名 API 获取音频 | 无目录页；付费或受限章节可能无法播放 |
| 懒人听书 | 搜索、链接导入与章节 | 免费章节由接口返回直链 | 付费章节登录暂未适配 |
| 网易云播客 | 热门 / 18 个分类 / 搜索 | 公开节目 API 直连 | 会员或付费节目登录暂未适配 |
| 百家讲坛 | 2009 年至今的年度分类 | CCTV HLS 节目流 | 不支持搜索；每期单独列为节目 |
| 听中国 | 最近上架 + 站内搜索 | 页面公开直链 | 部分章节需要播放页嗅探，当前不支持 |
| 听友听书 | 搜索与推荐目录 | 临时音频地址 | 服务端接口可能迁移 |
| 新闻联播 | 日期 / 月份目录、关键字搜索 | CCTV HLS 节目流 | 2015 年前节目可能不完整 |
| 评书随身听 | 7 位评书演员 + 分卷合并 | 带 Referer 直链 | 无搜索；音频 CDN 对部分网络返回 403 |
| 单田芳评书网 | 4 位评书演员分类 | 章节页音频直链 | 无搜索；目录随站点改版可能失效 |
| 听书网 | 11 个分类 + 搜索 | 章节页公开音频直链 | 个别章节失效或使用站内转接时无法播放 |
| 电台网 | 32 个地区 + 19 个节目类型 | 直播地址（含 HLS） | 首次搜索需抓取地区列表；部分电台地址失效 |
| 声音巴士 | 推荐 / 最新 / 最热节目分类 | 播放页音频地址 | 无搜索；播放链接依赖站点重定向 |
| 央视直播 | 20 个频道 + 当日节目单 | HLS 纯音频流，`live` 不可拖动 | 无关键字搜索（本地按名称过滤） |
| 云听（央广） | 32 个地区电台 | 直播 + 央广最近 7 天回听 | 官方无搜索接口，靠遍历地区，较慢 |
| 听听FM | 北京 7 个电台 + 广播节目 | 直播 + 节目回听 | 节目只取第一页 |
| 念音网 / 有听网 | 搜索 + 10 个分类 | 站点公开播放接口 + 直链 | 部分书需会员，会返回明确提示 |
| Radio Browser 网络电台 | 3 个分类（全部 / 新闻 / 音乐，限中国区）+ 关键字搜索 | 直播流直连（`url_resolved`），`live` 不可拖动 | JSON 规则源；依赖社区公共镜像 `de1.api.radio-browser.info` 的可用性，镜像不可用时源报错 |
| Internet Archive 公版馆藏 | 3 个分类（有声书 / 老电台 / 历史录音）+ 关键字搜索 | 只取 `format` 含 MP3 的文件，`download/{id}/` 直链可缓存 | JSON 规则源；非 MP3 文件（FLAC / OGG 等）不列出 |
| LibriVox 公版有声书 | 公开目录按书名搜索，详情展开章节 | 章节 MP3 直连；文件通常托管在 Internet Archive | JSON 规则源；仅收录 LibriVox 公版朗读，目录或音频托管网络不可达时无法使用 |

站点接口会变动，**改版或风控升级属正常现象**；失效时源返回可读错误，不会静默吞成空结果。

**插件适配的账号源**

| 源 | 目录 / 搜索 | 登录与播放 |
|---|---|---|
| 哔哩哔哩 | 「推荐」下按有声小说、广播剧、评书、相声等关键词浏览公开内容；「我的」下读取自己的收藏夹与订阅合集 | 公开内容免登录；账号目录在书源页或源仓库登录自己的 B 站账号后读取。播放只取音频轨 |
| 喜马拉雅 | 有声书、广播剧、相声评书、儿童、历史、人文、戏曲、情感生活 8 个频道，以及站点返回的二级分类 | 公开目录与免费内容免登录；会员 / 已购内容只使用本人账号权限，不绕过付费限制 |

两者通过导入 ShunSources 5.7 插件包启用，源 id 分别为 `shun_bilibili` 与 `shun_ximalaya`；登录入口使用当前源 id 保存 Cookie，不与旧源混用。

**自有资源**

| 源 | 说明 |
|---|---|
| 本地音频 / 多目录 | 可添加多个根目录，各自启停，读封面与文件夹图 |
| WebDAV / 多账号 | 标准 MKCOL / PROPFIND / GET，支持多账号与根目录隔离 |
| SMB | SMB 1.0 / 2.0 / 2.1，range 流式播放，不整本下载 |
| 自己的 RSS | 用 JSON 规则或 RSS 直连自己的订阅 |

- 移动端访问本地目录受 Android 分区存储限制；跨设备听书更推荐 WebDAV。

## 界面

界面按 Material Design 3 实现：以 `#2F6B5C`（墨绿）为默认种子色，另有 6 种种子色可换，亮 / 暗两套配色都由种子色生成，页面里不出现硬编码色值。色板、字阶、圆角、组件清单与界面截图见 [docs/design.md](docs/design.md)。

不联网看界面（使用离线示例数据，不访问任何真实接口）：

```bash
flutter run -t lib/demo/main.dart
```

## 快速开始

不想自己编译，可以直接到 [Releases](https://github.com/ipp-agent/tingting/releases) 下载最新 APK 安装（Android）。

**环境要求**

| 依赖 | 版本 |
|---|---|
| Flutter | ≥ 3.50（Dart ≥ 3.14） |
| JDK | 21 |
| Android SDK | compileSdk 36 |

**运行**

```bash
git clone https://github.com/ipp-agent/tingting.git
cd tingting
flutter pub get
flutter run
```

**打包**

```bash
# 按 ABI 拆分的 release APK（推荐，单个包约 20 MB）
flutter build apk --release --split-per-abi

# 通用包（三份引擎都带上，约 54 MB，仅用于分发不便区分的场景）
flutter build apk --release
```

## 构建与发布

CI 配置见 [.github/workflows/build.yml](.github/workflows/build.yml)，在 push / PR / 手动触发时依次执行：

1. `dart format --output=none --set-exit-if-changed lib test`
2. `flutter analyze`（开启 strict-casts / strict-inference / strict-raw-types）
3. `flutter test --coverage`
4. `flutter build apk --release --split-per-abi`（按 ABI 拆分，另加 `--split-debug-info` 剥离调试符号）
5. 上传 `Tingshu-<version>-arm64-v8a.apk` / `-armeabi-v7a` / `-x86_64` 三个产物，保留 90 天

打 `v*` 标签时额外发布 GitHub Release，并用 `apksigner` 校验产物不是 debug 签名。版本号取自 `pubspec.yaml`，打标签时以标签为准。

## 项目结构

```
lib/
├── main.dart                # 入口：初始化后台播放 → 构建 AppController
├── app.dart                 # MaterialApp、主题、首页壳、LoginGate
├── app_info.dart            # 应用名与版本号
├── models.dart              # Book / Chapter / Playable / SourceContext / SourceLogin
├── sources/                 # 内容源实现（全部默认不启用）
│   ├── source.dart          # ContentSource 契约（含登录源扩展点）
│   ├── registry.dart        # 注册表：列出可选实现，是否启用由用户决定
│   ├── dynamic/             # JSON 规则源：规则模型、求值引擎、动态源
│   ├── plugins/             # ZIP/JS 插件：包解析、QuickJS 适配、宿主 API
│   ├── bilibili_source.dart / ximalaya_source.dart / ximalaya_crypto.dart
│   ├── cctv_source.dart / cnradio_source.dart / tingtingfm_source.dart    # 直播与电台
│   ├── podcast_source.dart / ytysxs_source.dart / psmp3_source.dart       # 播客与听书站
│   ├── cms_audio_source.dart                                              # 念音 / 有听
│   ├── local_source.dart / multi_local_source.dart                        # 本地目录
│   ├── webdav_source.dart / multi_webdav_source.dart / smb_source.dart    # 网盘与 NAS
│   └── rss_source.dart / custom_radio_source.dart
├── services/                # 状态、平台能力与集成
│   ├── app_controller.dart  # 聚合查询、播放调度、登录回环、自动连播、统计累计
│   ├── player_service.dart  # just_audio 封装：倍速、定时、音效、进度、错误上报
│   ├── library_store.dart   # 收藏 / 历史 / 逐集进度 / 书签（含云同步快照）
│   ├── settings_store.dart  # 偏好、数据源开关、每本书的播放设置
│   ├── listening_stats_store.dart        # 听书统计与 JSON 导入导出
│   ├── transcript_service.dart           # SRT / VTT / LRC / 内嵌歌词解析
│   ├── cloud_sync_service.dart / app_sync_coordinator.dart  # WebDAV 云同步
│   ├── mcp_server.dart / app_mcp_service.dart               # 本机 MCP 服务
│   ├── plugin_store.dart / plugin_source_manager.dart       # 插件持久化与装载
│   ├── smb_account_store.dart / storage_account_store.dart  # SMB / 多 WebDAV 账号
│   ├── radio_store.dart / local_folder_store.dart           # 自定义电台 / 本地多目录
│   ├── audio_cache.dart / custom_source_store.dart / login_store.dart
│   ├── http_client.dart / rss.dart / text_utils.dart
│   └── shared_file_service.dart / notification_permission.dart / background_audio.dart
├── ebook/                   # 电子书解析（TXT / EPUB / PDF / MOBI）、书架、TTS
├── ui/                      # 书源 / 搜索 / 详情 / 播放器 / 统计 / 电子书 / 文稿 /
│                            # 插件 / 账号 / 云同步 / MCP / 设置；home_page 管底栏与抽屉
└── demo/                    # 离线演示入口与示例数据
presets/                     # JSON 规则：随应用编译成三份内置公开源，也可作导入示例
docs/                        # 自定义书源字段、设计规范、站点调研
test/                        # 单元与渲染测试
```

**一次播放请求的流转**

```
UI ──► AppController.play(book, chapter)
         │
         ├─ SourceRegistry.get(book.sourceId)  →  ContentSource
         ├─ source.resolve(book, chapter)      →  Playable
         │    └─ 若抛 LoginRequiredException：
         │         └─ 弹出应用内 WebView 登录页 → 保存 Cookie/签名 → 自动重试本步
         └─ PlayerService.play(...)            →  just_audio
                                                  └─ audio / HLS：应用内播放
```

设置、收藏与历史、播放器都是 `ChangeNotifier`，由 `AppController` 汇聚后通知界面，没有引入额外的状态管理依赖。

## 自定义书源

内置源之外，可以在「设置 → 书源管理 → 自定义书源」里用一份 JSON 规则接入任意公开接口 / 网页，支持新增、编辑、删除、复制、从剪贴板导入，保存后立即出现在书源列表。

规则的字段、取值语法（模板 / JSON 路径 / 正则）与可运行示例见 [docs/custom-sources.md](docs/custom-sources.md)。

## 新增数据源

实现 `ContentSource` 即可，界面与播放链路无需改动：

```dart
class MySource extends ContentSource {
  @override
  String get id => 'my_source';

  @override
  String get name => '我的数据源';

  @override
  String get description => '一句话说明这个源提供什么内容。';

  @override
  bool get supportsSearch => true;

  @override
  bool get supportsCatalog => false;

  @override
  bool get supportsImport => false;

  @override
  Future<List<Book>> search(String keyword, {int page = 1}) async {
    // 返回 Book.create(sourceId: id, rawId: ..., title: ...)
  }

  @override
  Future<Playable> resolve(Book book, Chapter chapter) async {
    return Playable(kind: PlayableKind.audio, url: 'https://…/a.mp3');
  }
}
```

然后在 `lib/sources/registry.dart` 的列表里加一个实例。`supportsSearch` / `supportsCatalog` / `supportsImport` 决定界面是否为该源显示搜索框、分类和导入入口。需要账号的源再覆写 `needsLogin` / `loginUrl` / `loginCookieKeys`，并在遇到登录失效时抛 `LoginRequiredException`，即可复用应用内登录页与自动重试回环。

各站点的可用性调研结论（哪些接口还活着、哪些需要登录、哪些已下线）整理在 [docs/source-research.md](docs/source-research.md)，加新源前可以先看一眼，避免重复踩坑。

## 测试

```bash
flutter analyze   # 应为 No issues found
flutter test      # 343 个用例
```

| 范围 | 文件 | 覆盖内容 |
|---|---|---|
| 核心逻辑 | `core_logic_test` | 链接抽取、自然排序、HTML 实体、GBK / GB2312 探测、历史落盘兼容 |
| 播放 | `playback_features_test`、`audio_effects_test` | 倍速与夹取、睡眠四种模式、片头片尾、音效预设与夹取、通知语义、五种外观渲染 |
| 书库 | `library_features_test`、`listening_stats_test` | 收藏 / 历史 / 逐集进度 / 书签、统计聚合、连续打卡、热力图、JSON 往返 |
| 规则与插件 | `dynamic_source_test`、`presets_test`、`plugin_package_test`、`js_plugin_source_test` | 模板 / JSON 路径 / 正则、presets 合法性、ZIP 路径穿越防护、JS 映射 |
| 站点源 | `podcast_source_test`、`html_sources_test`、`live_sources_test`、`cms_audio_source_test`、`login_sources_test` | 各站解析、请求头、直播标记、登录态与错误路径 |
| 存储与同步 | `services_test`、`audio_cache_test`、`cloud_sync_test`、`app_sync_coordinator_test`、`multi_webdav_test`、`smb_source_test`、`multi_local_test`、`custom_radio_test`、`parity_features_test` | 缓存与断点、合并与墓碑、多账号隔离、SMB range 流、补齐设置项与收藏导入 |
| 其他 | `ebook_test`、`transcript_test`、`app_mcp_service_test`、`mcp_server_test`、`shared_file_service_test` | 电子书解析、字幕格式、MCP 工具与鉴权、外部分享导入 |
| 界面 | `home_navigation_test`、`design_preview_test` | 底栏、抽屉、源切换模块、导入型源、截图渲染 |

站点源的测试全部使用固定样本与假 HTTP 客户端，**不联网**；真实接口的可用性无法被单元测试保证。

## 已知限制

- 仅支持 Android；后台播放与通知栏控制依赖 Android 媒体会话，其他平台未适配。
- 音效（均衡器 / 响度增强）只在 Android 生效，其他平台自动回退原声，选择仍会保存。
- 通知栏的按钮布局偏好只写进媒体会话元数据，**实际按钮由 `just_audio_background` 与系统决定**，应用无法强制替换。
- 站点源依赖各站模板与签名：云听接口有 WAF 限流（按出口 IP）、评书随身听的音频 CDN 对部分网络返回 403、悦听有声书的站内搜索走人机验证。这类源随时可能失效，失效时返回可读错误。
- 「听中国」（`m.i275.com`）已整站改版下线，对应源已移除，不再维护。
- 网页解析类数据源依赖站点结构，站点改版后需要同步更新解析规则。
- 移动端本地音频受分区存储限制，能读到哪些目录取决于系统授权。
- SMB 实现最高协商到 **SMB 2.1**，未支持 SMB 3.x。
- 商业网盘（百度网盘 / 夸克 / 阿里云盘 / 115 / 迅雷）没有适配器，只有标准 WebDAV；别把两者混为一谈。
- 离线语音识别未内置：现成的 Flutter 封装多为 GPL，接入会改变本项目的发布义务；当前可用的是字幕 / 内嵌歌词与用户自配的远程转写。
- 抖音源未实现：其播放接口需要 `a_bogus` 等反爬签名，属于绕过风控，不做。
- 云同步的 WebDAV 账号密码与其他账号配置保存在 SharedPreferences 中，明文存储，请勿在共享设备上使用。
- 第三方源的内容可用性不受本项目控制。

## 合规与免责

本项目只调用**公开接口、公开 RSS**，以及用户自己的存储内容（WebDAV、SMB、本地文件）。不破解 DRM、不绕过会员与付费限制。

默认源列表不注册哔哩哔哩和喜马拉雅；导入 ShunSources 5.7 插件包后，可启用由本项目独立实现的公开目录、账号登录与音频播放适配。

所有内容版权归原平台与创作者所有。第三方客户端通常不被各平台服务条款认可，**使用风险由使用者自行承担**；请仅将本项目用于个人学习与研究，不要用于分发或商业用途。

## 致谢

- 数据源设计与站点清单参考了 [yougeyouge90/tingshu](https://github.com/yougeyouge90/tingshu)（「我的听书」）。原项目书源是编译后的 Java / Kotlin 包，Flutter 无法直接加载，因此这里只移植了仍可用的公开 JSON 接口，并重写了播放层。
- 播放与后台控制基于 [just_audio](https://github.com/ryanheise/just_audio) 与 [audio_service](https://github.com/ryanheise/audio_service)。

## License

本项目代码采用 MIT 许可证；第三方依赖与各数据源内容的版权归各自所有者所有。

## 版本记录

见 [CHANGELOG.md](CHANGELOG.md)。
