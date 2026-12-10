# 版本记录

## 1.2.0 — 2026-12-10

**新增数据源**

- 新增 3 个网页音频源：好看听书网（`tongdianhua.com`）、酷书网（`tingvip.com`）、全民听书（`qmtsw.com`）。三者同为 MacCMS 模板，新增 `lib/sources/maccms_source.dart` 做通用解析：分类列表、章节目录、播放页音频直链、详情 / 播放链接导入
- 列表页按 `<li>` 条目配对书名与封面，优先取详情链接的 `title` 属性，避免被「完结，262集」之类的状态文案或截断标题污染
- 搜索被 WAF 拦截的站点自动隐藏搜索入口，只保留分类浏览；音频直链播放时携带 `Referer` 头
- 新增 `test/maccms_source_test.dart`（12 个解析回归用例）

## 1.1.0 — 2026-12-09

**工具链**

- Flutter 3.0.5 → 3.50.2，Android 构建脚本迁移到 Gradle Kotlin DSL（AGP 9.3.1 / Gradle 9.5 / JDK 21），`material.dart` 迁移到官方 `material_ui` 包
- 界面按 Material Design 3 重做，详见 [docs/design.md](docs/design.md)
- 仅保留 Android 平台，发布流程精简为单个通用 APK

**播放**

- 后台播放：通知栏 / 锁屏控制
- 自动连播下一集（可关）；重启后恢复上次倍速；播放按钮显示缓冲状态

**进度与书架**

- 历史记录只存章节 id / 标题 / 时长，不再每次写盘都序列化整份目录
- 落盘 10s 节流、UI 通知 2s 节流；兼容 1.0.x 旧数据

**搜索与数据源**

- 聚合结果按 `book.id` 跨源去重并按标题相关度排序；单源失败不再整页报错，页面提示失败源并支持重试
- 中文 RSS 乱码修复：按 BOM → Content-Type → XML / meta 声明探测字符集，GBK / GB2312 订阅源不再乱码
- 播客 / 自定义 RSS 单 feed 失败跳过；分享文案自动抽链接；b23.tv 短链解析
- B 站单 P cid 类型修复、播放请求不再携带 `SESSDATA`；WebDAV 文件路径与同名目录修复；天然排序（第 2 集在第 10 集前）；Atom feed 支持；本地目录遍历容错

**修复**

- 暂停时在播放页点收藏，心形按钮立即更新

## 1.0.0 — 2026-12-09

首个版本：插件化数据源（哔哩哔哩 / 红果短剧 / 播客 RSS / WebDAV / 本地音频），书架、播放与 GitHub Actions 自动发布。
