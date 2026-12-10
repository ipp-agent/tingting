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

**应用出厂不带任何书源**：全部书源在「源仓库」里自行添加（首页空态有入口，设置 → 书源 → 源仓库），随时可移除。仓库里可添加的源覆盖三类：

| 来源类型 | 说明 | 例子 |
|---|---|---|
| 公开接口 | 平台对外的搜索 / 详情 / 播放接口 | 哔哩哔哩、喜马拉雅、蜻蜓FM、猫耳FM、酷我畅听 |
| 标准订阅 | 播客 RSS / Atom（兼容中文字符集） | Apple 播客目录、小宇宙、喜马拉雅公开 RSS、自定义 RSS |
| 自有资源 | 用户自己的存储 | WebDAV / NAS、本地音频目录 |

音频最终怎么播，同样由数据源决定，共有三种形态：

- **直链播放**：返回可播放的音频或 HLS 地址，在应用内播放，支持倍速、定时、后台与续播；
- **跳转官方页**：需要登录或付费的内容交给官方 App / 浏览器打开，应用内不解密、不绕过限制；
- **本地资源**：直接读取本机目录或 WebDAV 上的文件。

## 导航结构

```
书源（首页）
├── 书源列表：在线内容 / 电台直播 / 播客与订阅 / 网页听书 / 本地与网盘
│   └── 进入某个书源 → 二级导航 = 该书源的模块（分类）→ 内容网格 → 详情 → 播放
├── 搜索：顶栏进入，可跨源聚合，也可只在某个书源内搜
├── 收藏
├── 历史
└── 抽屉：正在播放 / 继续收听 / 书源 / 收藏 / 历史 / 源管理 / 设置 / 关于
```

界面参考了同类应用「我的听书」的骨架（底栏 + 抽屉 + 书源优先），但去掉了它那个写死的「本地书库」入口：本地音频与 WebDAV 在这里只是两个普通书源，选中哪个书源，二级导航就换成那个书源自己的模块。

## 功能

**书源**

- 应用本身只是空壳：书源全部从「源仓库」添加（分组列出每个源的能力），不想要随时移除
- 已添加的书源在首页按组排列；跳转型源（只能去官方页播放的）一律不收录
- 点进一个书源，第二条导航栏换成**这个源自己的模块**（分类），下面的内容跟着模块走；换源就换一套模块
- 本地音频、WebDAV 也是书源，没有单独的「本地书库」入口
- 电台是其中一组书源（电台直播）：新闻 / 音乐 / 交通 / 文艺 / 娱乐 / 资讯 六个模块，卡片带 LIVE 角标，点一下直接开播
- 多源聚合搜索：并发查询所有已启用数据源，按 `book.id` 去重，再按标题 / 作者相关度排序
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

**收藏与历史**

- 收藏独立成页，历史记录带进度条、剩余时长与当前集，可单条滑动删除或一键清空
- 进度落盘节流（10s 写盘、2s 通知 UI），暂停或切集时立即落盘，避免杀进程丢进度
- 历史记录只保存章节 id / 标题 / 时长，不为每集序列化整份目录

**其他**

- 链接导入：粘贴分享文案即可，自动从文本里抽取链接（支持 B 站短链、喜马拉雅专辑、播客与 RSS）
- 书源开关：关掉的源不再出现在书源列表、搜索与导入里
- Material 3 主题：跟随系统 / 浅色 / 深色
- 离线演示模式：不联网也能把界面完整走一遍

## 数据源

| 可添加的源 | 接入方式 | 能力 | 播放 |
|---|---|---|---|
| Internet Archive | `advancedsearch.php` + `metadata` 公开 API（MP3 直链） | 搜索 · 3 个模块 · 目录 | mp3 直链 |
| 电台直播 | radio-browser 公开目录（中国区，按点击量排序） | 搜索 · 6 个分类 · 直播 | 直播流直连 |
| 哔哩哔哩 | 公开 `view` / `playurl` 接口，WBI 签名 | 搜索 · 分类 · 分 P · 链接导入 | 音频流直链 |
| 蜻蜓FM | 网页端 SSR JSON（`window.__initStores`） | 搜索 · 分类 · 目录 · 链接导入 | 免费节目直链，付费跳官方页 |
| 猫耳FM | 公开 `dramaapi` 搜索 / 分集接口 | 搜索 · 分类 · 目录 | 免费音轨 HLS |
| LibriVox | 官方 `api/feed/audiobooks` | 搜索 · 分类 · 目录 | MP3 直链 |
| Apple 播客目录 | iTunes 公开目录 + 节目 RSS | 搜索 · 分类 · 链接导入 | RSS 音频直链 |
| 小宇宙播客 | `feed.xyzfm.space` 公开 RSS | 订阅目录 | RSS 音频直链 |
| 喜马拉雅公开 RSS | 创作者公开的 `.xml` feed | 订阅目录 | RSS 音频直链 |
| 自定义 RSS | 任意公开音频 RSS | 订阅 · 链接导入 | RSS 音频直链 |
| 好看听书网 | MacCMS 网页解析（`tongdianhua.com`） | 搜索 · 分类 · 目录 · 链接导入 | m4a 直链 |
| 酷书网 | MacCMS 网页解析（`tingvip.com`） | 分类 · 目录 · 链接导入 | m4a 直链 |
| 全民听书 | MacCMS 网页解析（`qmtsw.com`） | 分类 · 目录 · 链接导入 | m4a 直链 |
| 听书网 | EmpireCMS 网页解析（`m.tingshuwang.cc`） | 搜索 · 分类 · 目录 · 链接导入 | mp3 直链 |
| WebDAV / NAS | WebDAV `PROPFIND`，每个目录一本书 | 目录 | 直链 |
| 本地音频 | 扫描本机目录，每个文件夹一本书 | 目录 | 本地文件 |

几点说明：

- 三个 MacCMS 站共用一套模板，因此由**一个可配置数据源**（`lib/sources/maccms_source.dart`）实现，站点差异只体现在 URL 前缀与分类编号上。酷书网、全民听书的站内搜索被 WAF 拦截，只提供分类浏览，应用会自动隐藏搜索入口。
- 听书网是 EmpireCMS 模板，路径与 MacCMS 不同（`/book/{拼音}/` + `/book/{拼音}/{id}.html`，音频在 `videourl` 配置里），单独实现在 `lib/sources/tingshuwang_source.dart`。它的章节列表是从新到旧排的，解析后按 id 升序重排，避免整本书倒着播。
- 哔哩哔哩可在设置里填自己的 `SESSDATA`，用于读取自己账号已有的清晰度；不填也能正常使用公开内容。
- 移动端访问本地目录受 Android 分区存储与权限限制，能读到哪些目录取决于系统授权；跨设备听书更推荐 WebDAV。
- 网页解析类数据源转载公开内容、音频多托管于各平台 CDN，**站点改版或下线属正常现象**；解析失败时该源返回空结果而不是抛异常，应用会提示不可用。

## 界面

界面按 Material Design 3 实现：以 `#2F6B5C` 为种子色生成亮 / 暗两套配色，页面里不出现硬编码色值。色板、字阶、圆角、组件清单与 15 张界面截图见 [docs/design.md](docs/design.md)。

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

签名密钥通过组织 secrets 注入，release job 需要以下四项：

| Secret | 用途 |
|---|---|
| `KEYSTORE_BASE64` | keystore 文件的 base64 |
| `KEYSTORE_PASSWORD` | keystore 密码 |
| `KEY_ALIAS` | 私钥别名 |
| `KEY_PASSWORD` | 私钥密码 |

PR 与 fork 没有签名密钥时自动回退 debug 签名，保证编译验证仍能进行；tag 构建若读不到密钥会直接失败，避免把 debug 包发出去。

## 项目结构

```
lib/
├── main.dart               # 入口：初始化后台播放 → 构建 AppController
├── app.dart                # MaterialApp、主题模式、首页壳
├── app_info.dart           # 应用名与版本号
├── models.dart             # Book / Chapter / Playable / SourceContext
├── sources/
│   ├── source.dart         # ContentSource 契约（唯一的扩展点）
│   ├── dynamic/            # 自定义书源：规则模型、求值引擎、动态源
│   ├── registry.dart       # 数据源注册表
│   ├── bilibili_source.dart / ximalaya_source.dart / qtfm_source.dart …
│   └── maccms_source.dart  # MacCMS 模板站通用实现（3 个站点共用）
├── services/
│   ├── app_controller.dart # 聚合查询、去重排序、播放调度、自动连播
│   ├── player_service.dart # just_audio 封装：倍速、定时、进度、错误上报
│   ├── library_store.dart  # 收藏与历史，节流落盘
│   ├── settings_store.dart # 偏好与数据源开关（SharedPreferences）
│   ├── audio_cache.dart    # 音频缓存：下载、索引、清理
│   ├── custom_source_store.dart  # 自定义书源持久化
│   ├── notification_permission.dart  # 通知权限（MethodChannel）
│   ├── http_client.dart    # 统一 UA、超时重试、GBK/GB2312 解码
│   ├── wbi.dart            # 哔哩哔哩 WBI 签名
│   ├── rss.dart            # RSS 2.0 / Atom 解析
│   └── text_utils.dart     # 链接抽取、自然排序、HTML 实体
├── ui/                     # 书源 / 书源内容 / 搜索 / 收藏 / 历史 / 设置 / 详情 / 播放器
│                           # home_page 管底栏与抽屉，sources_page 是首页书源列表
└── demo/                   # 离线演示入口与示例数据
test/                       # 单元与渲染测试
tools/e2e_check.dart        # 真实接口端到端检查（不进默认测试套件）
```

**一次播放请求的流转**

```
UI ──► AppController.play(book, chapter)
         │
         ├─ SourceRegistry.get(book.sourceId)  →  ContentSource
         ├─ source.resolve(book, chapter)      →  Playable
         └─ PlayerService.play(...)            →  just_audio
                                                  ├─ audio / HLS：应用内播放
                                                  └─ external：交给 url_launcher 打开官方页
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

然后在 `lib/sources/registry.dart` 的列表里加一个实例。`supportsSearch` / `supportsCatalog` / `supportsImport` 决定界面是否为该源显示搜索框、分类和导入入口；`resolve` 返回 `PlayableKind.external` 表示交给官方页面播放。

各站点的可用性调研结论（哪些接口还活着、哪些需要登录、哪些已下线）整理在 [docs/source-research.md](docs/source-research.md)，加新源前可以先看一眼，避免重复踩坑。

## 测试

```bash
flutter analyze   # 应为 No issues found
flutter test      # 96 个用例
```

| 文件 | 用例数 | 覆盖内容 |
|---|---|---|
| `test/widget_test.dart` | 8 | 数据源解析：WBI 签名、喜马拉雅、酷我、蜻蜓FM、猫耳FM、LibriVox、网易云电台 |
| `test/core_logic_test.dart` | 11 | 链接抽取、自然排序、HTML 实体、GBK/GB2312 探测、历史记录落盘与旧格式兼容 |
| `test/maccms_source_test.dart` | 12 | MacCMS 列表 / 目录 / 音频直链 / 链接导入，三个站点通用 |
| `test/tingshuwang_source_test.dart` | 9 | 听书网列表 / 章节排序 / 音频直链 / 链接导入 |
| `test/archive_source_test.dart` | 3 | Internet Archive：搜索解析、MP3 挑选与时长解析 |
| `test/dynamic_source_test.dart` | 12 | 规则模板 / JSON 路径 / 正则、动态源搜索与播放、存储增删改 |
| `test/services_test.dart` | 12 | 切集竞态、并发导入、倍速夹取、HTTP 重试与空 body、收藏快照、坏记录容错、并发缓存、自动缓存窗口、上限清理 |
| `test/audio_cache_test.dart` | 6 | 下载、断点文件、直播/HLS 跳过、删除与清空、索引持久化、体积格式化 |
| `test/radio_source_test.dart` | 7 | 电台条目解析、直播章节、缺字段跳过、live 标记序列化 |
| `test/home_navigation_test.dart` | 5 | 底栏三格、书源切换模块、抽屉入口、导入型书源的模块、待播放列表 |
| `test/design_preview_test.dart` | 14 | 界面渲染与截图（含电台页、直播播放器） |

连真实接口的端到端检查需要网络，因此单独放在 `tools/` 下，不参与 CI 与默认测试：

```bash
flutter test tools/e2e_check.dart
```

## 已知限制

- 仅支持 Android；后台播放与通知栏控制依赖 Android 媒体会话，其他平台未适配。
- 部分平台只提供加密或需登录的播放接口，这些源只能「搜索 + 跳官方页」，无法内嵌播放。
- 网页解析类数据源依赖站点模板，站点改版后需要同步更新解析规则。
- 移动端本地音频受分区存储限制，能读到哪些目录取决于系统授权。
- 第三方源的内容可用性不受本项目控制。

## 合规与免责

本项目只调用**公开接口、公开 RSS**，以及用户自己拥有访问权限的内容（WebDAV、本地文件），不破解 DRM、不绕过会员与付费限制。需要登录或付费的内容一律跳转官方页面。

所有内容版权归原平台与创作者所有。请遵守各平台服务条款，仅将本项目用于个人学习与研究，不要用于分发或商业用途。

## 致谢

- 数据源设计与站点清单参考了 [yougeyouge90/tingshu](https://github.com/yougeyouge90/tingshu)（「我的听书」）。原项目书源是编译后的 Java / Kotlin 包，Flutter 无法直接加载，因此这里只移植了仍可用的公开 JSON 接口，并重写了播放层。
- 播放与后台控制基于 [just_audio](https://github.com/ryanheise/just_audio) 与 [audio_service](https://github.com/ryanheise/audio_service)。

## 版本记录

见 [CHANGELOG.md](CHANGELOG.md)。
