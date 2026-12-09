# B站播放识别（本地开发功能）

## 同意、范围与权限

默认不采集标题。暂停共享后，在「状态与设置」开启「共享正在播放的 B站视频标题（Safari / Chrome）」并保存；也可显式设置本地 `config.json` 的 `collectBilibiliTitle: true`。旧配置缺少此键时仍为关闭；`collectBrowser: false` 也会完全阻止浏览器采集。

封面是**独立选择，默认关闭**：另行开启「共享 B站视频公开封面」或显式设置 `collectBilibiliCover: true`，且必须同时开启浏览器识别与标题共享。已有标题共享用户升级后不会自动开始共享封面；旧配置缺少封面键时为 false。封面地址会上传到你的网站并供访客看到，可能暴露观看内容；接收端需先支持协议 v1 的可选 `activity.image` 字段，旧的严格接收端可能拒绝该字段。

仅检查**前台 Safari / Google Chrome 的当前活动标签**：HTTPS、主机精确为 `bilibili.com` 或 `www.bilibili.com`，路径精确为 `/video/BV` 加 10 个字母数字（可带尾斜杠）。URL 查询参数不参与标题采集、不返回给 Swift、不上传。站内首页、直播、番剧、AV 路径、其他域名和其他浏览器均不执行页面 JavaScript。

需要两个独立权限，均由用户手动授权，不尝试修改浏览器偏好或绕过系统控制：

1. macOS「系统设置 → 隐私与安全性 → 自动化」允许 Nowcast 控制对应浏览器。
2. 浏览器允许 JavaScript from Apple Events：
   - Safari：设置 → 高级 → 显示网页开发者功能；开发者设置 → 自动化 → **Allow JavaScript from Apple Events**。旧版可能在「开发」菜单。
   - Chrome：View（显示）→ Developer（开发者）→ **Allow JavaScript from Apple Events**。

这是浏览器级能力，不是仅针对 B站或 Nowcast 的站点权限；只在理解并接受其作用后开启。Nowcast 本身仍按上述白名单约束。无需扩展、辅助功能权限、浏览历史访问或 DevTools 远程调试。

官方依据：

- [Apple：Changing Developer settings in Safari on macOS](https://developer.apple.com/documentation/safari-developer-tools/developer-settings)，Automation 下说明此选项允许 AppleScript 在网页执行 JavaScript。
- [Chromium：Information for Third-party Applications on Mac](https://www.chromium.org/developers/applescript/)，说明默认禁用 JavaScript 注入及手动启用菜单路径。
- 本机浏览器 Scripting Definition 也分别提供 `do JavaScript … in tab`（Safari）和 `execute tab javascript …`（Chrome）；采集器使用对应 JXA 调用，不需要扩展。

## 什么算正在播放

页面内部再次验证主机、路径和 `document.visibilityState === 'visible'`，防止查询后导航或切换标签。播放器须存在，`paused`、`ended`、`seeking` 均为 false，`readyState >= 3`，`currentTime > 0`，才读取 B站播放器标题 `h1.video-title` / `h1.video-title-special`。不回退到 `document.title` 或窗口标题。

输出仍为协议 v1 的普通 activity：

```json
{"kind":"video","title":"正在看 · 示例视频","source":"B站"}
```

标题清理控制字符和双向文本控制符、折叠空白，含前缀最多 120 个 UTF-16 单元；网页地址、BV 标识字段和播放进度不上传。采集器和协议测试覆盖 opt-in、域名/路径边界、暂停/结束/跳转/未就绪/隐藏页面、权限失败、字段白名单及长度。

独立同意封面后，仅在上述播放证据成立、标题存在时读取 `meta[property="og:image"]` 的 `content`。无封面同意时不读此 DOM；不回退到网页/窗口标题、网页地址、历史、任意图片或外部接口。只接受 `https://i0.hdslb.com` / `i1.hdslb.com` / `i2.hdslb.com` 的 `/bfs/archive/` 单层图片路径；`//` 形式只补 `https:`。文件名限定 ASCII 字母数字、下划线、连字符，扩展名 jpg/jpeg/png/webp，可附 `@` 加字母数字/下划线的尺寸后缀（支持实际页面的 `.jpg@1200w_630h`）。规范化后最多 512 字节；拒绝账号、端口、查询、片段、转义字符、路径穿越和非白名单/追踪地址。校验在页面与 Swift 两层执行；缺失或无效时省略 `image`，仍可共享已同意的标题。所有非播放活动也省略 `image`。

```json
{"kind":"video","title":"正在看 · 示例视频","source":"B站","image":"https://i2.hdslb.com/bfs/archive/example.jpg@1200w_630h"}
```

普通浏览器约每 3 秒采样；进入视频活动等待 3 秒确认。失去证据后，**下一次有效采样即撤掉视频标题和封面**，不等待普通活动的 15 秒保留窗口。切到别的应用则显示该应用正常活动（未知应用无公开活动），而不是继续公开后台视频。打开 Nowcast 自己的设置也不保留播放标题。未启用、权限拒绝、超时或结构不匹配时退回原有网站/浏览器分类；权限读取失败会显示设置帮助提示。

限制：这是 HTML 媒体元素的当前播放状态，不是对真实内容、可听性或持续帧进度的认证。静音但正在播放也会识别；缓冲、缺失标准播放器元素、自定义播放器或 B站 DOM 改版可能无法识别并回退分类。没有额外远程请求，不查询 B站账号、推荐、历史、视频接口或字幕。用户公开标题仍可能暴露观看偏好，所以必须明确选择开启。

## 本地验证与已知阻碍

标准命令：

```sh
swift test
bash scripts/package.sh native
```

验证时本机 Swift 为 Apple Swift 6.4 / arm64；当前 CommandLineTools 的 ManifestAPI 模块与动态库不一致，以上两个命令均在清单链接阶段报 `Undefined symbols … PackageDescription.Package.__allocating_init`，**不是完整 SwiftPM 测试或 DMG 构建成功**。此外本机没有 XCTest，默认 macOS 27 SDK 的 SwiftUI State 宏插件也缺失。

提供不改系统工具链的可复现旁路：

```sh
bash scripts/test-local.sh
NOWCAST_SDK_PATH=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk bash scripts/build-local.sh
```

- `test-local.sh` 用真实 Swift Testing 编译/运行核心和 Collector，并将原有 7 个 XCTest 测试体通过自动生成的 Swift Testing 断言适配执行（不改原有测试文件）。封面扩展按垂直切片先运行失败测试、再最小实现并运行通过；当前结果为 **21 tests in 1 suite passed**，覆盖 v1 可选字段、nil 省略、配置迁移、双重同意、图片主机/路径/追踪参数/长度边界、暂停/隐藏、DOM 隐私与真实 Collector 配置接线。页面脚本用 JavaScriptCore 执行受控的 DOM / JXA 浏览器夹具；UI 项目是源码接线/文案断言，**不是自动化点击 UI 或真实浏览器视频播放验证**。
- `build-local.sh` 校验固定 Sparkle 2.10.0 官方压缩包 SHA-256，使用现有 macOS 26.5 SDK 直接编译完整 AppKit / SwiftUI 应用和静态核心。输出 `.build/local-native/Nowcast.app`，arm64，ad-hoc 签名，`codesign --verify --deep --strict` 通过。不会安装、启动、发布或生成 DMG；并非已公证分发包。
- 构建/测试脚本生成的依赖、探针和日志都只在被忽略的 `.build/` 中；脚本本身不安装 App、不改用户配置或钥匙串。后续经用户授权的预览安装与接收端部署见下方实测记录。

真实系统探针：

```sh
bash scripts/probe-bilibili.sh --allow-video-title
# 另行明确同意本次读取公开封面：
bash scripts/probe-bilibili.sh --allow-video-title --allow-video-cover
```

封面参数必须与标题参数同时传入；未知参数或缺少标题同意会在编译和浏览器查询前退出。此命令显式同意本次本地读取，留 5 秒手动切至浏览器，再运行真实 Collector / osascript；不读取用户配置、不联网、不导航，且只打印活动类别、是否取得视频标题、是否取得封面和帮助警告，不打印标题或 URL。可重复执行以检查播放 → 暂停 → 切标签 → 后台，以及权限开/关场景。

2026-11-07 实测：前台 Chrome 播放 B站 BV 视频时，真实 Collector 探针返回 `kind: video`、标题存在、封面存在、无权限警告。兼容接收端先部署，再安装预览 App；用户手动开启独立封面共享后，线上移动端卡片已显示真实封面与标题，完成客户端上报 → 接收 → 展示的验收。暂停/隐藏/切换状态的封面撤销与加载失败回退已由自动化测试及本地浏览器验证；线上手动暂停后的封面撤销尚未另行验收。**Safari 仍未进行真实播放验收，不能由 Chrome 的结果推断通过。**
