# 界面与设计系统（Material Design 3）

![发现页](../screenshots/01-discover-light.png)

界面层基于 Material Design 3 的令牌体系构建：色彩、字阶、形状、组件都从一套令牌派生，页面里不出现硬编码色值。数据源、播放、书架、设置存取等业务逻辑与界面解耦，换肤只影响 `lib/ui/`。

## 导航骨架

底部三个 Tab（书源 / 收藏 / 历史）承担内容入口，设置、源管理与正在播放收进侧边抽屉。首页是**书源列表**而不是聚合信息流：点开一个书源后，第二条导航栏展示该数据源自己声明的模块，内容随模块切换。本地音频与 WebDAV 与在线源平级，不设独立的「本地书库」入口。

## 设计原则

1. **一颗种子色生成两套配色**：`ColorScheme.fromSeed` 由 `#2F6B5C` 派生亮 / 暗两套完整色板，深色模式不是简单反色。
2. **先定令牌，再拼界面**：字号、行高、圆角、容器层级先落成常量，页面只引用令牌。
3. **中文排版单独调**：行高 1.45–1.55、字距归零（Roboto 的负字距会让中文发紧）。

## 设计令牌

| 令牌 | 值 | 用法 |
|---|---|---|
| 种子色 | `#2F6B5C` 松石绿 | 沉稳、耐看，适合闭眼长时间听 |
| 主色 primary | 亮 `#006B57` / 暗 `#5DDBBD` | 主按钮、进度、选中态 |
| 主色容器 | 亮 `#97F4DA` / 暗 `#005141` | 封面底色、强调块 |
| 次色容器 | 亮 `#CDE8DE` / 暗 `#334C44` | 标签选中、次级按钮、Tonal 图标按钮 |
| 三级色容器 | 亮 `#C5E7FF` / 暗 `#294A5E` | 封面备选色 |
| surface | 亮 `#F3F8F5` / 暗 `#1A201E` | 页面底色 |
| surface container | primary 叠加 5% / 9% / 13% | 卡片 / 输入框 / 悬浮播放器 |
| 圆角 | 8 / 12 / 16 / 24 / 28 | 标签 / 封面 / 字段 / 卡片 / 播放器与弹窗 |
| 字号 | 34 / 26 / 22 / 20 / 16 / 14 / 12 / 11 | 页面大标题 → 辅助信息 |

## 页面版式

| 页面 | 版式要点 |
|---|---|
| 书源（首页） | 大标题页头 + 抽屉按钮 + 搜索 / 导入按钮 + 按组排列的书源卡片（图标、名称、描述、能力胶囊） |
| 书源内容 | 顶部 AppBar 显示书源名与描述，第二条导航是**该书源自己的模块**，下面是三列封面网格 |
| 电台直播 | 与书源内容页同构，卡片封面带红色 LIVE 角标，副标题显示电台分类 / 码率 |
| 搜索 | 胶囊搜索栏（清空 / 提交按钮内嵌）+ 搜索范围胶囊 + 热门搜索 + 结果卡片 |
| 收藏 | 大标题 + 抽屉按钮 + 三列封面网格 |
| 历史 | 大标题 + 清空按钮 + 带进度条与当前集的横向卡片 |
| 详情 | 品牌色渐变头图 + 居中封面 + 信息胶囊 + 主按钮 + 简介卡片 + 章节列表（当前集高亮） |
| 播放器 | 全屏渐变 + 大封面 + 居中布局 + 主播放键 + 倍速 / 定时 / 收藏胶囊（点击弹 M3 底部面板） |
| 设置 | 分组卡片：外观（跟随系统 / 浅色 / 深色）、播放偏好、数据源开关、B 站 / WebDAV / 本地 / RSS、关于 |
| 底栏 | NavigationBar 三格：书源 / 收藏 / 历史；药丸指示器 + 填充图标 + 常态显示标签 |
| 抽屉 | 分「播放 / 内容 / 工具」三组，顶部是应用标识与书源数 |
| 迷你播放器 | 悬浮圆角卡片 + 封面 + 播放键 + 底部 3dp 进度条 |

## 组件与文件

| 组件 | 位置 | 说明 |
|---|---|---|
| `AppTheme` | `lib/ui/theme.dart` | 色彩、字阶、圆角、全部组件默认样式 |
| `Md3ColorScheme.outlineVariant` | `lib/ui/theme.dart` | Flutter 3.0 缺少该色角色，按 MD3 规则补一个（outline 42% 叠在 surface 上） |
| `CoverImage` | `lib/ui/widgets.dart` | 网络封面 + 无图时按标题首字生成的确定性渐变封面 |
| `BookCard` / `BookTileCard` | `lib/ui/widgets.dart` | 网格卡片 / 列表卡片（可带进度条） |
| `PrimaryButton` / `TonalButton` | `lib/ui/widgets.dart` | M3 filled / tonal 按钮（统一圆角、高度与选中态） |
| `ChoicePill` / `PillTabs` | `lib/ui/widgets.dart` | 筛选标签（选中带对勾）/ 胶囊切换条 |
| `MiniPlayerBar` / `PlayerView` | `lib/ui/player_page.dart` | 纯展示组件，便于截图与设计走查 |
| `BookGridMetrics` | `lib/ui/widgets.dart` | 网格列数 / 行高计算，书源内容页与收藏页共用 |
| `SourceCard` / `SourceGlyph` | `lib/ui/sources_page.dart` | 书源卡片与首字图标（无 logo 时的确定性色块） |
| `AppDrawer` | `lib/ui/app_drawer.dart` | 侧边导航：播放 / 内容 / 工具 |
| `NavDrawerButton` | `lib/ui/widgets.dart` | 大标题左侧的抽屉按钮 |
| `LiveBadge` | `lib/ui/widgets.dart` | 直播角标（红点 +「直播」） |

## 深色模式与字体封面

- **深色模式**：`AppTheme.light()` / `AppTheme.dark()` 共用同一颗种子色，设置里可切换「跟随系统 / 浅色 / 深色」，选择写入 `shared_preferences`。
- **字体封面**：大量公开接口只返回标题、没有封面。`CoverImage` 用标题首字 + 主题容器色生成一张确定性渐变封面，比灰色占位块更像一本书，也省掉了演示用的图片资源。

## Flutter 3.50 适配要点

工程使用 Flutter 3.50.2 / Dart 3.14，界面层涉及以下 API 变化：

| 变化 | 处理 |
|---|---|
| `package:flutter/material.dart` 被 SDK 标记废弃，官方迁到独立包 | 全部 `import` 换成 `package:material_ui/material_ui.dart`，`pubspec.yaml` 声明 `material_ui` |
| `CardTheme` / `TabBarTheme` / `DialogTheme` → `*ThemeData` | `AppTheme` 中改用 `CardThemeData` / `TabBarThemeData` / `DialogThemeData` |
| `Color.withOpacity()` 废弃 | 全量换成 `withValues(alpha: …)` |
| `MaterialState*` → `WidgetState*` | 组件改用 `WidgetStateProperty` / `WidgetState` |
| `ColorScheme.surfaceVariant` 废弃 | 改用 `surfaceContainerHighest` |
| 构造器 `Key? key` + `: super(key: key)` 写法过时 | 统一改成 `super.key` 超级参数 |

## 预览与截图

```bash
# 1. 离线示例数据直接跑界面（不访问任何真实接口）
flutter run -t lib/demo/main.dart

# 2. 重新生成设计截图（写入 screenshots/）
flutter test test/design_preview_test.dart --update-goldens
```

`lib/demo/` 是一个只读的示例数据源：几个虚构的「数据源」、一批书籍、若干收藏与收听记录，以及一个「正在播放」状态，用来把每个界面都摆到有内容的样子。`test/design_preview_test.dart` 用这份数据把 15 个界面渲染成 PNG，并以 golden 方式比对，改样式时不会悄悄改坏版式。

> 截图里的中文字体来自系统 Noto Sans CJK，仓库不放字体文件（体积太大）。找不到字体时（例如 CI），界面退回测试字体、逐像素比对自动跳过，只保留「渲染不报错」的冒烟检查。本地想看真实截图时用 `PREVIEW_FONT_DIR=/path/to/fonts flutter test test/design_preview_test.dart`。
