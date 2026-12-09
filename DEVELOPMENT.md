# 开发交接 · 2026-09-15

## 2026-11-17 本地预览增量

- 增加 KOReader 阅读状态插件：临时快照、可选封面、休眠清空、唤醒启动发送器；主机中转和桥接实现保留在仓库外。
- Mac 活动优先，只有没有可上报 Mac 活动时才采用近期 Kindle 状态；音乐保持独立。封面变化不重置活动计时。
- 增加可选书封面和 Music 封面采集、384px JPEG 缩略图、内容引用缓存及独立上传；接收端需先支持 `docs/artwork.md` 契约。
- 本机仍受 SwiftPM `PackageDescription` 链接问题影响。使用 macOS 15.2 SDK 直接编译应用和签名检查通过；14 个核心测试方法通过独立断言运行器执行，这不等于 `swift test` / XCTest 通过，也未证明标准 DMG 打包成功。
- KOReader v2026.03 的真实开书、休眠清除、书封面传输，以及 Music 封面提取已验证；长期续航、长时断网和多设备冲突仍需持续验证。

## 当前状态

这是第一份可继续开发的源码快照，还不是经过真实使用验证的发行版。

- Mac 源码：菜单栏、设置窗口、前台应用映射、浏览器域名识别、Music 后台采集、Keychain、登录启动。
- 数据规则：应用/域名白名单；首次识别与清空等待 3 秒，已识别活动之间切换等待 15 秒，短暂返回保留原计时；独立 activity/music、60 秒心跳。
- 通用接入：协议 v1 与接收端行为约束已独立成文档；站点实现不属于本仓库。
- 工程化：Copilot 仓库/路径指引、PR 模板、统一版本源、通用 DMG 验证和 tag 自动 Release workflow 已加入。
- 产品资源：应用图标母版与可重复生成的 `.icns` 流程已加入，打包产物会写入 `CFBundleIconFile`。
- 应用内更新：菜单栏与设置窗口可调用 Sparkle；更新包和 appcast 使用独立 Ed25519 密钥校验，默认不后台检查。
- 正式分发：tag workflow 已接入 Developer ID、notarytool、staple 与 Gatekeeper 验证；无凭据时发布附带明确说明的 ad-hoc 签名、未公证 Release。
- 打包：远端 macOS runner 已通过 `swift test`、universal DMG 构建、双架构、签名、版本元数据、DMG 和校验和验证。
- 仓库不保存真实接收端或上报密钥；协议已在仓库外完成一次真实端到端接入验证。
- `v0.1.0` 已跑通 tag 与 GitHub Release，但产物是 ad-hoc 签名；没有 Apple 会员期间，`v0.1.1` 作为在 notes 中明确说明的 ad-hoc 签名、未公证 Release 发布。

## 已验证

- Mac 核心模块通过直接 `swiftc` 编译。
- GitHub macOS runner 上的 XCTest 与 universal 应用/DMG 完整构建通过。
- `VERSION`、tag 对应关系、shell 语法、plist、workflow YAML 和仓库隐私扫描通过。
- Actions 使用完整 commit SHA，PR 构建保持只读权限，写权限只存在于 tag release job。

## 尚未完成的验证

- 本机 CommandLineTools 的 Swift PackageDescription 模块/动态库不一致，`swift test` 在清单链接阶段失败；远端完整 Xcode 环境不受影响。
- 真实浏览器与 Music Automation 权限、休眠/锁屏、网络恢复、登录启动和安装后的权限归属仍需验证。
- Developer ID 签名、公证和 staple 流程尚未用真实凭据完成第一次运行；本机目前只有开发证书。
- Sparkle 集成尚未通过首次 tag 发布和旧版本到新版本的真实升级验证。

## 下一步优先事项

1. 审查 Monitor：错误重试增加退避；暂停后清空失败继续重试；设置窗口在前台时 Music 仍更新。
2. 完善锁屏行为，并验证睡眠、会话切换和唤醒后的状态清理。
3. 测试浏览器 JXA、Music 后台/暂停/退出，以及 Automation 拒绝后的降级提示。
4. 配置 GitHub 的 Developer ID 与 notarization secrets，用 `v0.1.1` 完成第一次正式签名发布。
5. 在一台没有开发证书的 Mac 上下载 DMG，验证 Gatekeeper、菜单栏、设置、Keychain、登录启动和权限归属。

## 仓库边界

本仓库只保存 macOS 客户端、公开协议、接收端契约、测试和发布工具。任何真实网站的 API 实现、数据库迁移、页面组件、环境变量清单、部署说明、域名、账号和运行数据都保留在对应网站自己的仓库中，不复制到 Nowcast。
