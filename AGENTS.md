# Shizuku · 雫 Agent 协作与发布约定

所有在本仓库工作的 Agent（包括 Antigravity、Claude Code、Codex、Cursor 等）在新增、修改功能或发布版本时必须遵守以下约定。

## 1. 工程结构与代码规范

- **工程与模块**：统一通过根目录 `project.yml`（XcodeGen）生成 `Shizuku.xcodeproj`，包含 `Shizuku`（iOS 26+）、`ShizukuTests`（Swift Testing 单元测试）和 `ShizukuUITests`（UI 冒烟测试）。修改源文件增删或构建设置后，同步更新 `project.yml` 并执行 `xcodegen generate`。
- **视觉与交互规范**：
  - 延续 Shiori 的产品风格：顶部大图渐隐、黑白主操作胶囊、玻璃质感卡片、悬浮 Liquid Glass 导航栏与独立搜索按钮。
  - 优先使用 iOS 26+ 原生 Liquid Glass API（`.glassEffect(...)`、`.buttonStyle(.glass)`、`Tab(role: .search)`），不引入第三方 UI 依赖。
  - 所有使用 `.scaledToFill()` 的封面/缩略图必须使用 `CroppedImage`（`GeometryReader` + `.clipped()` + `.contentShape(...)`），避免不可见溢出区域拦截相邻控件点击或污染 VoiceOver 边界。
- **并发与安全**：
  - 严格遵守 Swift 6 并发检查，保持 0 编译警告。
  - Pixiv OAuth 凭证仅保存在 iOS Keychain（`KeychainCredentialStore`），测试环境使用 `InMemoryCredentialStore` 隔离，绝不将真实账号凭证或未获授权的第三方插画提交到仓库。
  - 远程 Pixiv 图片统一通过 `PixivImageLoader` 加载，必须携带 `Referer: https://app-api.pixiv.net/`。

## 2. 双模拟器隔离与 Skydive 真号实网验收约定

- **双模拟器分工**：
  - **自动化测试机**：`iPhone 17 Pro`（UDID `ACA9D507-3D7A-4657-BE8C-5B5B2D54C722`），用于执行 `xcodebuild test`（`ShizukuTests` + `ShizukuUITests`，测试启动带 `-UITesting` 与 `InMemoryCredentialStore`，不污染真实凭据）。
  - **专属真号验证机**：`iPhone 18 Pro`（UDID `5F95ED7D-55E4-490C-B959-F891BF1A8DAD`），长期保留真实 Pixiv 账号的 Keychain 登录态。**禁止**对该模拟器执行 `simctl erase`、`simctl uninstall` 或登出操作；每次验证新代码只需 `xcodebuild build` → `xcrun simctl install` 覆盖安装 → `xcrun simctl launch` 重启即可无缝保留登录态。
- **Skydive 实网验收流程**：
  - 模块完成且 `iPhone 17 Pro` 全量单测/UI 测试通过后，将最新 Debug 包覆盖安装并启动到 `iPhone 18 Pro`，拉起 Xcode `DeviceHub.app`，调用 `skydive-qa run --app "DeviceHub"` 执行有边界的真号实网验收。
  - **安全边界**：默认采用**严格只读**验收（不登出、不修改关注/收藏、不发公开评论、不保存相册，除非用户当轮明确授权可逆写测试），绝不向 Skydive 传递任何账号密码或 Token。
  - 如需检查 Xcode UI 测试失败录屏，先用 `ffmpeg` 抽关键帧 PNG 再看图，避免直接读取原始 QuickTime 变帧率 `.mp4`。

## 3. 版本管理与 IPA 发布规范

版本与发布流程延续 Shiori 的标准（详见 `docs/release.md`）：

- **单一版本源**：版本与构建号统一由根目录 `Shizuku.xcconfig` 管理（`MARKETING_VERSION`、`CURRENT_PROJECT_VERSION`）。
- **版本递增**：每次发布前仅执行一次 `./scripts/bump-shizuku-version.sh patch|minor|major`，提交后再从同一干净提交构建。重复构建不改版本号，不把提交哈希拼进版本号和文件名。
- **打包与校验**：运行 `./scripts/build-ios-ipa.sh "$out"` 生成未签名 `arm64` IPA（`Shizuku-<版本>-iOS.ipa`），并在同一目录生成且验证 `SHA256SUMS.txt`。
- **GitHub Release**：从干净提交构建并推送到 `main` 后，以 `shizuku-v<版本>` 为唯一标签创建正式 Latest Release（标题 `Shizuku v<版本>`），附上 `Shizuku-<版本>-iOS.ipa`、`SHA256SUMS.txt`、中文更新说明、签名状态（未签名，需自行签名侧载）和提交号；核对精确标签并回下载逐字节校验后清理临时目录。
- **AltStore 订阅源**：`altstore` 孤立分支承载 `apps.json` 与 `icon.png`（订阅地址 `https://raw.githubusercontent.com/Astrolithia/Shizuku/altstore/apps.json`），由 `.github/workflows/update-altstore-source.yml` 在每次 Release 发布/编辑/删除时调用 `scripts/update-altstore-source.py` 自动同步。
- 不要提交临时构建产物（`.buildTmp/`、`DerivedData/`、`*.ipa`、`*.xcresult` 等）。
