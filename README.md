# 听书 · Tingshu

一个**插件化数据源**的听书 App。应用本身不内置任何内容,所有节目都通过可插拔的数据源加载——你想听什么,由你配置的数据源决定。

技术栈:Flutter(Dart),目前仅支持 Android。

## 数据源

| 数据源 | 说明 | 状态 |
|---|---|---|
| 哔哩哔哩 | 通过公开 `view` / `playurl` 接口解析投稿视频的音频流;支持 WBI 签名、分 P、搜索 | 已实现 |
| 红果短剧 | 解析公开分享链接中的 `series_id` / `chapter_id`,跳转到官方页面播放 | 已实现(合规降级,不解密、不绕过 VIP) |
| 喜马拉雅 | 用公开搜索 / 专辑详情接口做搜索、分类与章节目录;播放跳官方 sound 页 | ✅ 已实现(端到端验证:搜索 20 条、目录 30 集) |
| 酷我畅听 | 用公开 `tingshu.kuwo.cn` 搜索接口发现有声专辑;播放跳官方页 | ✅ 已实现(端到端验证:搜索 20 条) |
| 蜻蜓FM | 解析网页端 SSR JSON(`window.__initStores`)做搜索/专辑目录;免费节目播放公开音频,付费跳官方页 | ✅ 已实现(实测:搜索 20 条、目录 30 集) |
| 猫耳FM | 用公开 `dramaapi` 搜索/分集接口;免费音轨播放公开 HLS,付费跳官方页 | ✅ 已实现(实测:搜索 30 条、目录 25 集) |
| 网易云音乐电台 | 用公开搜索接口 `type=1009` 发现主播电台/有声书;节目列表需私有加密,播放跳官方页 | ✅ 已实现(实测:搜索 30 条) |
| LibriVox 公共有声书 | 官方 `api/feed/audiobooks` 接口,公共领域英文有声书,可直接播放 MP3 | ✅ 已实现(实测:搜索/分段均可用) |
| 播客搜索 | Apple / iTunes 公开播客目录 + RSS | 已实现 |
| 喜马拉雅公开 RSS | 仅接入创作者主动公开的 RSS feed | 已实现 |
| 小宇宙播客 | 读取 `feed.xyzfm.space` 公开 RSS | 已实现 |
| 自定义 RSS | 粘贴任意公开音频 RSS 即可订阅 | 已实现 |
| WebDAV / NAS | 将 WebDAV 目录中的每个文件夹当作一本书 | 已实现 |
| 本地音频 | 将本机目录当作书架(移动端受系统权限限制) | 已实现 |

> 数据源设计与书源站点清单参考了开源项目 [yougeyouge90/tingshu](https://github.com/yougeyouge90/tingshu)(「我的听书」)。该项目的书源是 Java/Kotlin 编译的 jar 包,Flutter 无法直接加载,且多数第三方站点现已要求登录或已失活;因此这里只移植其中**当前仍可用的公开 JSON 接口**(喜马拉雅、酷我、蜻蜓FM、猫耳FM 等),播放统一走官方页面,不做任何解密或绕过。

## 功能

- 多源聚合搜索与发现
- 书籍详情与章节目录
- 在线播放、倍速、定时关闭
- 书签式进度续播
- 收藏书架与最近播放
- 数据源开关
- 链接导入(分享链接 / RSS / WebDAV / 喜马拉雅专辑)
- 播客与 RSS 配置
- 发现页按分类浏览(有声小说 / 相声评书 / 历史 / 人文等)

## 界面

界面已按 **Material Design 3** 重做：种子色 `#2F6B5C` 生成亮/暗两套配色，
表格化的设计令牌、组件清单与 11 张界面截图见 [README-MD3.md](README-MD3.md)。

```bash
# 用离线示例数据直接看界面（不访问任何真实接口）
flutter run -t lib/demo/main.dart
```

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
- `flutter test`:10 个用例(红果链接×2、WBI 签名、喜马拉雅搜索/目录、酷我搜索、蜻蜓FM/猫耳FM/LibriVox/网易云电台解析;新增 4 个源的解析逻辑已用等价用例跑通)
- 端到端真实接口:`flutter test tools/e2e_check.dart`(需网络,故放在 tools 下不进默认测试套件)— 喜马拉雅/酷我/蜻蜓FM/猫耳FM/LibriVox/网易云电台均已验证
- `flutter build bundle --debug --target-platform android-arm64`:成功

## 新增数据源的实验结果(2026-12 实测)

调研参考仓库后逐一实测各站点,结论如下:

| 站点 | 实测结果 | 处理 |
|---|---|---|
| 喜马拉雅 `revision/search` + `revision/album` | ✅ 可用,无需登录 | 已接入(搜索/分类/目录) |
| 酷我 `tingshu.kuwo.cn` 搜索 | ✅ 可用;曲目列表接口已 404 | 接入搜索,播放跳官方页 |
| 懒人听书 `m.lrts.me/ajax` | ❌ 返回"需要登录" | 未接入 |
| 喜马拉雅 `revision/play/v1/audio` | ❌ 播放接口已失效 | 播放改跳官方页 |
| 订阅源域名 `s3-us-east-1.ossfiles.com` | ❌ DNS 无法解析 | 未接入 |
| 其余 30+ 站点 | 多数需 WebView / 登录 / 已失活 | 未接入 |

音频播放这一环,喜马拉雅/酷我/蜻蜓FM/网易云都选择**跳转官方页面**而非内嵌直链,这是为了尊重版权与登录态——不破解、不绕过 VIP。要获得完整内嵌播放体验,正道是接入平台官方授权 API。

## 2026-12 第二轮全网听书源实测

再次按参考仓库与公开资料逐一探测,结论如下:

| 站点 | 实测结果 | 处理 |
|---|---|---|
| 蜻蜓FM `m.qtfm.cn/search/all/{kw}/` | ✅ 网页 SSR JSON 可用;专辑页含节目列表;节目页含免费 `audioUrl` | 已接入(搜索/目录/免费播放) |
| 猫耳FM `dramaapi/search` / `getdrama` / `getsound` | ✅ 可用;免费音轨返回公开 HLS | 已接入(搜索/目录/免费播放) |
| LibriVox `api/feed/audiobooks` | ✅ `q` 关键词搜索 + `extended=1` 分段/MP3 均可用;音频托管在 archive.org,部分网络环境可能不可达 | 已接入(搜索/目录/直接播放) |
| 网易云音乐 `api/search/get/web?type=1009` | ✅ 搜索可用;节目列表接口需 `weapi` 加密 | 接入搜索,播放跳官方页 |
| 懒人听书 `m.lrts.me/ajax` | ❌ `apiStatus=485`「需要登录」 | 未接入 |
| 荔枝FM | ❌ 新版 Next.js,旧 `/api/search` 返回 404,未找到公开 JSON | 未接入 |
| 搜狗听书 `as.sogou.com/ting/pages/*` | ❌ `querylist` 已 405/返回应用页,接口下线 | 未接入 |
| 听书宝 / 海洋听书 / 有声小说吧 / 56听书 | ❌ 502 或域名失效 | 未接入 |
| 天方听书 / 5ips / 中国评书网 | ❌ 403 / 域名停放或跳转 | 未接入 |
| 听中国 `tingchina.com` | ❌ 域名疑似被劫持到体育站,内容不可信 | 未接入 |
| 云听 `radio.cn` | ❌ 纯前端页面,未发现公开 JSON 接口 | 未接入 |
| Internet Archive `advancedsearch` | ❌ 本环境请求不可达(TLS/网络) | 未接入 |
