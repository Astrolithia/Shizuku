# Shizuku 版本、打包与发布

## 版本规则

应用名为 **Shizuku（雫）**，Bundle ID 为 `com.astrolithia.Shizuku`，版本与构建号统一由根目录 `Shizuku.xcconfig` 管理，图标源文件为 `Shizuku/Resources/AppIcon.icon`。

准备下一版时，按变更影响选择一项，**每次发布仅执行一次**，提交版本配置后从同一干净提交构建：

- `./scripts/bump-shizuku-version.sh patch`：兼容修复及优化，例如 `0.2.1`。
- `./scripts/bump-shizuku-version.sh minor`：向后兼容的新功能，例如 `0.3.0`。
- `./scripts/bump-shizuku-version.sh major`：不兼容变更，例如 `1.0.0`。

构建号随以上操作自动加 1。重复构建不改版本号，不把提交哈希拼进版本号和文件名。

## 构建无签名 iOS IPA

在安装 Xcode 26+ 的 macOS 上运行：

```sh
out=$(mktemp -d)
./scripts/build-ios-ipa.sh "$out"
(cd "$out" && shasum -a 256 Shizuku-*-iOS.ipa > SHA256SUMS.txt && shasum -a 256 -c SHA256SUMS.txt)
```

不传目录时默认输出到 `~/Downloads`。已有同名异内容文件时脚本自动停止，避免误覆盖；测试构建请使用独立临时目录。产物为 `arm64`、iOS 26+、未签名 IPA，需自行签名侧载（如 AltStore / SideStore / TrollStore / 开发者签名）。

## 发布 GitHub Release

从干净提交构建并推送代码到 `main` 后：

1. 以 `shizuku-v<版本>` 为唯一标签（例如 `shizuku-v0.2.0`）在 `Astrolithia/Shizuku` 创建正式 Latest Release，标题 `Shizuku v<版本>`。
2. 附上 `Shizuku-<版本>-iOS.ipa` 与 `SHA256SUMS.txt`。
3. Release 说明需包含：中文更新说明、签名状态（未签名，需自行签名侧载）和对应提交号。
4. 核对远端标签指向构建提交，回下载 IPA 与 `SHA256SUMS.txt` 做逐字节 / SHA256 校验，确认无误后清理临时目录。
5. 发布正式 Release 后，`.github/workflows/update-altstore-source.yml` 会自动更新 `altstore` 分支的 `apps.json`，订阅源地址：

```text
https://raw.githubusercontent.com/Astrolithia/Shizuku/altstore/apps.json
```
