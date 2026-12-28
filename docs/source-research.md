# 数据源调研记录

记录各听书站点 / 接口的逐站探测结论，包括不能接入的原因。加新数据源前可以先查一遍，避免重复踩坑。

调研时间为 2026-12，站点与接口随时可能变化，结论仅代表当时的状态。

## 参考项目

数据源设计与站点清单参考 [yougeyouge90/tingshu](https://github.com/yougeyouge90/tingshu)（「我的听书」）。该项目书源是 Java / Kotlin 编译的 jar 包，Flutter 无法直接加载，且多数第三方站点现已要求登录或失活，因此只移植了当时仍可用的公开 JSON 接口。

## 一、平台公开接口

| 站点 | 探测结果 | 处理 |
|---|---|---|
| 喜马拉雅 `revision/search` + `revision/album` | 可用，无需登录 | 已接入（搜索 / 分类 / 目录） |
| 酷我 `tingshu.kuwo.cn` 搜索 | 可用；曲目列表接口已 404 | 接入搜索，播放跳官方页 |
| 懒人听书 `m.lrts.me/ajax` | 返回「需要登录」（`apiStatus=485`） | 未接入 |
| 喜马拉雅 `revision/play/v1/audio` | 播放接口已失效 | 播放改跳官方页 |
| 订阅源域名 `s3-us-east-1.ossfiles.com` | DNS 无法解析 | 未接入 |
| 其余 30+ 站点 | 多数需 WebView / 登录 / 已失活 | 未接入 |

喜马拉雅、酷我、蜻蜓FM、网易云都选择**跳转官方页面**而非内嵌直链，以尊重版权与登录态：不破解、不绕过 VIP。要获得完整内嵌播放体验，正道是接入平台官方授权 API。

## 二、第二轮全网探测

| 站点 | 探测结果 | 处理 |
|---|---|---|
| 蜻蜓FM `m.qtfm.cn/search/all/{kw}/` | 网页 SSR JSON 可用；专辑页含节目列表；节目页含免费 `audioUrl` | 已接入（搜索 / 目录 / 免费播放） |
| 猫耳FM `dramaapi/search` / `getdrama` / `getsound` | 可用；免费音轨返回公开 HLS | 已接入（搜索 / 目录 / 免费播放） |
| LibriVox `api/feed/audiobooks` | `title` / `id` 查询 + `extended=1` 返回章节及 `listen_url`；公开项目用同一 API 检索目录、章节 MP3。此前探测可用；本次执行环境 DNS 无法解析 `librivox.org`，未能重做实时请求 | 已接入为 JSON 预设（搜索 / 章节 / 直接播放）；音频通常托管在 archive.org |
| 网易云音乐 `api/search/get/web?type=1009` | 搜索可用；节目列表接口需 `weapi` 加密 | 接入搜索，播放跳官方页 |
| 懒人听书 `m.lrts.me/ajax` | `apiStatus=485`「需要登录」 | 未接入 |
| 荔枝FM | 新版 Next.js，旧 `/api/search` 返回 404，未找到公开 JSON | 未接入 |
| 搜狗听书 `as.sogou.com/ting/pages/*` | `querylist` 已 405 / 返回应用页，接口下线 | 未接入 |
| 听书宝 / 海洋听书 / 有声小说吧 / 56听书 | 502 或域名失效 | 未接入 |
| 天方听书 / 5ips / 中国评书网 | 403 / 域名停放或跳转 | 未接入 |
| 听中国 `tingchina.com` | 域名疑似被劫持到体育站，内容不可信 | 未接入 |
| 云听 `radio.cn` | 纯前端页面，未发现公开 JSON 接口 | 未接入 |
| Internet Archive `advancedsearch` | 本环境请求不可达（TLS / 网络） | 未接入 |

## 三、MacCMS 模板站

这类站点共用一套模板：搜索 `GET /search.php?searchword=`、详情 `/detail/{id}.html`、播放 `/play/{id}-0-{n}.html`，播放页由 dmplayer 注入 `.m4a` 直链。站点之间只有 URL 前缀和分类编号不同，因此用一个可配置数据源实现。

| 站点 | 探测结果 | 处理 |
|---|---|---|
| 好看听书网 `tongdianhua.com` | 分类页 36 本 / 页、搜索可用、详情页给出分集播放页、播放页可提取 CDN `.m4a` 直链 | 已接入（分类 / 搜索 / 目录 / 内嵌播放） |
| 酷书网 `tingvip.com` | 分类页 36 本 / 页、详情与播放页结构同上、音频直链可播；站内搜索被「系统安全验证」WAF 拦截 | 已接入（分类 / 目录 / 内嵌播放，无搜索） |
| 全民听书 `qmtsw.com` | 分类页 16 本 / 页（含 217 集长篇）、播放页音频直链可播；站内搜索同样被 WAF 拦截，页面响应较慢 | 已接入（分类 / 目录 / 内嵌播放，无搜索） |
| 书音阁 `shuyinge.com` | 有声书资源分享站，音频以「夸克网盘打包下载」形式提供，无在线流式地址 | 未接入 |
| 爱书典 `ishudian.com` | 实为文字小说阅读站（`/mp3/**` 也是小说阅读页），无音频 | 未接入 |
| 小鱼速读 `xysudu.com` | 凡科建站的索引页，条目全部指向 B 站视频，站内无自有音频 | 未接入（后续可考虑做「外部打开」索引源） |

> 这三个可播放站点均为转载公开内容的第三方网页源，音频直链多托管在喜马拉雅 CDN。仅供个人学习研究，请遵守站点条款与版权要求。

## 四、2026-12 追加站点

| 站点 | 探测结果 | 处理 |
|---|---|---|
| 听书网 `m.tingshuwang.cc` | EmpireCMS 模板：分类页 10 本 / 页、搜索 `/plus/search.php?q=` 可用、详情页 408 集目录、单集页 `videourl` 给出 mp3（HEAD 200，`audio/mpeg`）；封面与音频只在 `www` 主站 | 已接入（搜索 / 分类 / 目录 / 内嵌播放） |
| `m.tingsm.com` | Cloudflare 520（源站返回未知错误），多次重试与更换 UA / 协议均失败 | 未接入，待站点恢复后复查 |
| `85ting.com` | 502，直连 IP 并带 Host 头同样 502（源站不可用或限制访问） | 未接入 |
| `ainaicha.com` | 502，同上 | 未接入 |
| `ting456.com` | 实为「笔趣阁」模板的文字小说站（`/book/d4495631.html` 之类），全站无音频地址 | 未接入 |
| `tingshuwang.com.cn` | SEO 落地页，书名是《巷口说书人》这类虚构条目，无真实书籍与音频 | 未接入 |

## 五、公开项目与来源致谢

- [LibriVox](https://github.com/LibriVox/librivox-catalog)：官方目录/API 项目；书目及志愿者朗读内容来自 LibriVox，适用其公版内容说明。
- [MattsApps/YonderPod](https://github.com/MattsApps/YonderPod)：参考其对 LibriVox `extended=1`、书目字段、封面和 RSS 地址的 API 使用方式。
- [tungnt76/lumen](https://github.com/tungnt76/lumen)：参考其对 `sections`、`section_number`、`title`、`listen_url` 字段的解析，确认章节音频字段。
- [yougeyouge90/tingshu](https://github.com/yougeyouge90/tingshu)：此前站点清单与书源架构调研的参考项目。

本项目新增的 LibriVox 规则只描述公开目录 API，不复制以上项目代码。在线探测需要从可访问外网的环境进行；本次执行环境对上述音源站点 DNS 解析失败，因此以已有探测记录和公开项目中的 API 调用作为依据，并通过模拟响应验证规则映射。书目属于公版不代表任意版本、封面或托管文件都可不受限制地再分发，请遵守 LibriVox、Internet Archive 及具体条目的权利说明。
