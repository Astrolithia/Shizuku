# Shizuku · 雫

基于 SwiftUI（iOS 26+ Liquid Glass）构建的第三方 Pixiv 客户端，视觉与交互延续 Shiori 的产品风格。

## 安装与自动更新（iOS）

通过订阅源在 iOS 上安装与自动获取更新（支持 LCSign、AltStore、SideStore、Feather、LiveContainer 等）：

```text
https://raw.githubusercontent.com/Astrolithia/Shizuku/altstore/apps.json
```

也可以在 [GitHub Releases](https://github.com/Astrolithia/Shizuku/releases) 下载未签名 IPA 自行签名侧载（需 iOS 26.0+）。

## 已实现功能

- **Pixiv OAuth 2.0（PKCE S256）登录**：通过 Apple 原生 `ASWebAuthenticationSession` 完成 `pixiv://account/login` 授权回调，支持 Refresh Token 备用登录、iOS Keychain 安全持久化与令牌自动刷新（含并发刷新去重与 OAuth 失效自动重试）
- **发现（Discover）**：登录后接入真实 Pixiv 推荐接口（`/v1/illust/recommended`、`/v1/manga/recommended`、`/v1/illust/new`）与分页加载，未登录时提供离线示例预览
- **排行（Ranking）**：登录后接入 `/v1/illust/ranking`（日榜 `day` / 周榜 `week` / 月榜 `month` / 新人榜 `week_rookie` / 原创榜 `week_original`），支持下拉刷新与无限滚动分页
- **动态与收藏（Activity / Bookmarks）**：登录后接入 `/v2/illust/follow`、`/v1/user/bookmarks/illust`，支持收藏与关注实时同步（失败自动回滚）
- **搜索与作品详情（Search / ArtworkDetail）**：登录后接入热门标签（`/v1/trending-tags/illust`）、关键词搜索（`/v1/search/illust`）、相关作品（`/v2/illust/related`）与带 `Referer` 请求头的远程图片加载缓存

## 项目结构

```text
Shizuku/
├── App/          # 应用入口、依赖装配与根 TabView / NavigationStack
├── Domain/       # Artwork、AuthModels、PixivDTOs、Library 状态与 SampleCatalog
├── Services/     # PKCE、KeychainStore、PixivAuthService、AuthSession、PixivAPIClient、PixivImageLoader
├── Features/     # AccountSheet、DiscoverView、RankingView、CollectionView、SearchView、ArtworkDetail
├── Shared/       # ArtworkGrid、CroppedImage、FullArtworkImage、Avatar 与玻璃控件
└── Resources/    # AppIcon.icon（雫图标）与本地示例图资源（Scenes.xcassets）
ShizukuTests/     # PKCE、OAuth 刷新、真实响应解码与 Library 单元测试
ShizukuUITests/   # 核心交互、持久化与登录弹窗 UI 冒烟测试
project.yml       # XcodeGen 工程描述文件
```

## 构建与测试

使用 Xcode 26+（iOS 26+ 模拟器）：

```bash
# 重新生成 Xcode 工程
xcodegen generate

# 运行单元测试与 UI 冒烟测试
xcodebuild -project Shizuku.xcodeproj -scheme Shizuku \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test
```
