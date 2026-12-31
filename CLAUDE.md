# Shizuku 项目指引

请先阅读并严格遵守根目录的 [AGENTS.md](AGENTS.md)。

核心要点速览：
- **工程管理**：使用根目录 `project.yml` + `xcodegen generate` 维护 `Shizuku.xcodeproj`，版本统一在 `Shizuku.xcconfig` 中管理。
- **测试要求**：每次提交前在 iOS 26+ 模拟器运行 `ShizukuTests` 与 `ShizukuUITests`，保持 0 失败与 0 Swift 编译警告。
- **打包与发布**：按 `docs/release.md` 与 `AGENTS.md` 执行 `./scripts/bump-shizuku-version.sh`、`./scripts/build-ios-ipa.sh` 并以 `shizuku-v<版本>` 发布无签名 IPA 及 `SHA256SUMS.txt` 到 GitHub Release。
