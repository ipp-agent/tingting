# 听书 · Tingshu

一个**插件化数据源**的听书 App。应用本身不内置任何内容,所有节目都通过可插拔的数据源加载——你想听什么,由你配置的数据源决定。

技术栈:Flutter(Dart),支持 Android / iOS / Web / 桌面端。

## 数据源

| 数据源 | 说明 | 状态 |
|---|---|---|
| 哔哩哔哩 | 通过公开 `view` / `playurl` 接口解析投稿视频的音频流;支持 WBI 签名、分 P、搜索 | 已实现 |
| 红果短剧 | 解析公开分享链接中的 `series_id` / `chapter_id`,跳转到官方页面播放 | 已实现(合规降级,不解密、不绕过 VIP) |
| 播客搜索 | Apple / iTunes 公开播客目录 + RSS | 已实现 |
| 喜马拉雅公开 RSS | 仅接入创作者主动公开的 RSS feed | 已实现 |
| 小宇宙播客 | 读取 `feed.xyzfm.space` 公开 RSS | 已实现 |
| 自定义 RSS | 粘贴任意公开音频 RSS 即可订阅 | 已实现 |
| WebDAV / NAS | 将 WebDAV 目录中的每个文件夹当作一本书 | 已实现 |
| 本地音频 | 将本机目录当作书架(移动端受系统权限限制) | 已实现 |

## 功能

- 多源聚合搜索与发现
- 书籍详情与章节目录
- 在线播放、倍速、定时关闭
- 书签式进度续播
- 收藏书架与最近播放
- 数据源开关
- 链接导入(分享链接 / RSS / WebDAV)
- 播客与 RSS 配置

## 运行

需要 Flutter SDK(3.x):

```bash
flutter pub get
flutter run
```

打包 Android:

```bash
flutter build apk --release
```

## 合规说明

本项目只调用公开接口、公开 RSS 和用户自己拥有访问权限的内容,不破解、不绕过 DRM 或会员限制。请遵守各平台的服务条款,仅用于个人学习研究。

## 验证

- `flutter analyze`:No issues found
- `flutter test`:3/3 通过
- `flutter build bundle --debug --target-platform android-arm64`:成功
