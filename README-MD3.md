# 界面设计说明 · Material Design 3

这次改动只重做**界面层**：色彩、字阶、形状、组件全部回到 Material 3 的令牌体系；
数据源、播放、书架、设置存取等业务逻辑一行未改。

![发现页](screenshots/01-discover-light.png)

## 一、为什么这样改

原来的界面是 Material 2 的写法：`primarySwatch: Colors.teal` + 顶部 teal 色 AppBar +
`ListTile` 铺满，颜色散落在各个文件里，深色模式、圆角、层级都没有统一说法。

M3 的思路正好相反：**先定令牌，再拼界面**。所以这次只做三件事：

1. 用一颗种子色生成亮 / 暗两套完整配色（`ColorScheme.fromSeed`），页面里不再出现硬编码色值；
2. 用 5 级字阶 + 4 级圆角 + 3 层中性容器色（surface container）建立层级；
3. 把 M3 的组件语义落到 Flutter 组件上：NavigationBar、Chip、Card、Slider、BottomSheet、Dialog。

## 二、设计令牌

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

字阶针对中文做了微调：行高 1.45–1.55、字距 0（Roboto 的负字距会让中文发紧）。

## 三、界面改造要点

| 界面 | 改造前 | 改造后（M3） |
|---|---|---|
| 发现 | teal AppBar + 竖排列表 | 大标题页头 + 数据源 ChoiceChip + 分类胶囊 + 三列封面网格 + 「继续收听」卡片 |
| 搜索 | AppBar + 输入框 + 列表 | 胶囊搜索栏（清空 / 提交按钮内嵌）+ 热门搜索 + 已接入源清单 + 结果卡片 |
| 书架 | TabBar + ListTile | 大标题 + 双 Tab + 收藏网格 / 最近播放卡片（进度条 + 剩余时间） |
| 详情 | 小封面 + 文字列表 | 品牌色渐变头图 + 居中封面 + 信息胶囊 + 主按钮 + 简介卡片 + 章节列表（当前集高亮） |
| 播放器 | 小封面 + Slider + 下拉框 | 全屏渐变 + 大封面 + 居中布局 + 主播放键 + 倍速 / 定时 / 收藏胶囊（点击弹 M3 底部面板） |
| 设置 | 分区 + 输入框 | 分组卡片：外观（跟随系统 / 浅色 / 深色）、数据源开关、B 站 / WebDAV / 本地 / RSS、关于 |
| 底栏 | BottomNavigationBar | NavigationBar（药丸指示器 + 填充图标 + 常态显示标签） |
| 迷你播放器 | 顶部 1px 线 + ListTile | 悬浮圆角卡片 + 封面 + 播放键 + 底部 3dp 进度条 |

## 四、组件与文件

| 组件 | 位置 | 说明 |
|---|---|---|
| `AppTheme` | `lib/ui/theme.dart` | 色彩、字阶、圆角、全部组件默认样式 |
| `Md3ColorScheme.outlineVariant` | `lib/ui/theme.dart` | Flutter 3.0 缺少该色角色，按 MD3 规则补一个（outline 42% 叠在 surface 上） |
| `CoverImage` | `lib/ui/widgets.dart` | 网络封面 + 无图时按标题首字生成的确定性渐变封面 |
| `BookCard` / `BookTileCard` | `lib/ui/widgets.dart` | 网格卡片 / 列表卡片（可带进度条） |
| `PrimaryButton` / `TonalButton` | `lib/ui/widgets.dart` | M3 filled / tonal 按钮（3.0 无 FilledButton，用 ElevatedButton + ButtonStyle 实现） |
| `ChoicePill` / `PillTabs` | `lib/ui/widgets.dart` | 筛选标签（选中带对勾）/ 胶囊切换条 |
| `MiniPlayerBar` / `PlayerView` | `lib/ui/player_page.dart` | 纯展示组件，便于截图与设计走查 |
| `BookGridMetrics` | `lib/ui/widgets.dart` | 网格列数 / 行高计算，发现页与收藏页共用 |

## 五、新增的两个能力

- **深色模式**：`AppTheme.light()` / `AppTheme.dark()` 走同一套种子色，设置里可切换「跟随系统 / 浅色 / 深色」，写入 `shared_preferences`。
- **字体封面**：大量公开接口只返回标题没有封面。`CoverImage` 用标题首字 + 主题容器色生成一张确定性渐变封面，比灰色占位块更像一本书，也不用为演示准备图片资源。

## 六、Flutter 3.50 的适配说明

工程已从 Flutter 3.0.5 / Dart 2.17 升级到 Flutter 3.50.2 / Dart 3.14,界面层随 SDK 迁移做了这些调整:

| 变化 | 处理 |
|---|---|
| `package:flutter/material.dart` 被 SDK 标记废弃,官方迁到独立包 | 全部 `import` 换成 `package:material_ui/material_ui.dart`,并在 `pubspec.yaml` 声明 `material_ui: ^1.13.0` |
| `CardTheme` / `TabBarTheme` / `DialogTheme` → `*ThemeData` | `AppTheme` 中三处改用 `CardThemeData` / `TabBarThemeData` / `DialogThemeData` |
| `Color.withOpacity()` 废弃 | 全量换成 `withValues(alpha: …)`,避免精度损失 |
| `MaterialState*` → `WidgetState*` | 组件 `WidgetStateProperty` / `WidgetState` 迁移 |
| `ColorScheme.surfaceVariant` 废弃 | 改用 `surfaceContainerHighest` |
| 构造器 `Key? key` + `: super(key: key)` 写法过时 | 统一改成 `super.key` 超级参数 |
| `FilledButton` / `SegmentedButton` / `SearchBar` 早已可用 | 仍保留自建的 `PrimaryButton` / `TonalButton` / `PillTabs`,因为需要统一的圆角、高度与选中态,直接用 SDK 组件会和设计令牌对不上 |

## 七、怎么看到这些界面

```bash
# 1. 离线示例数据直接跑界面（不访问任何真实接口）
flutter run -t lib/demo/main.dart

# 2. 重新生成设计截图（会写入 screenshots/）
flutter test test/design_preview_test.dart --update-goldens
```

`lib/demo/` 里是一个只读的示例数据源：6 个「数据源」、10 本书、若干收藏与收听记录，
以及一个「正在播放」的状态，用来把每个界面都摆到有内容的样子。
`test/design_preview_test.dart` 用这份数据把 11 个界面渲染成 PNG，
金标对比（golden test）保证以后改样式时不会悄悄把版式改坏。

> 截图里的中文字体来自系统 Noto Sans CJK，仓库里不放字体文件（体积太大）。
> 找不到字体时（例如 CI），界面会退回测试字体、逐像素比对自动跳过，
> 只保留「渲染不报错」的冒烟检查；本地想看真实截图时用
> `PREVIEW_FONT_DIR=/path/to/fonts flutter test test/design_preview_test.dart`。

## 八、验证

| 项目 | 结果 |
|---|---|
| `flutter analyze` | No issues found |
| `flutter test` | 32 个用例全部通过（10 个数据源解析 + 11 个核心逻辑回归 + 11 张界面截图） |
| `flutter build apk --release` | 由 GitHub Actions 每次 push 构建并上传 artifact |

## 九、改动文件

| 文件 | 说明 |
|---|---|
| `lib/ui/theme.dart` | 新增：M3 设计系统 |
| `lib/ui/widgets.dart` | 重写：卡片、封面、按钮、标签、空态等 |
| `lib/ui/home_page.dart` | 重写：NavigationBar + 迷你播放器 |
| `lib/ui/discover_page.dart` | 重写：发现页 |
| `lib/ui/search_page.dart` | 重写：搜索页 |
| `lib/ui/library_page.dart` | 重写：书架页（收藏网格 / 播放记录） |
| `lib/ui/book_detail_page.dart` | 重写：详情页 |
| `lib/ui/player_page.dart` | 重写：播放器 + 迷你播放器 |
| `lib/ui/settings_page.dart` | 重写：设置页（新增外观分组） |
| `lib/ui/import_dialog.dart` | 重写：导入弹窗 |
| `lib/app.dart` | 改为亮 / 暗双主题 + ThemeMode |
| `lib/services/settings_store.dart` | 新增 `themeMode` 持久化 |
| `lib/services/app_controller.dart` | 新增 `AppController.preview`（演示/截图注入） |
| `lib/services/player_service.dart` | 新增 `loadPreviewState`（预览播放态） |
| `lib/demo/*` | 新增：离线示例数据与演示入口 |
| `test/design_preview_test.dart` | 新增：11 个界面的截图测试 |
