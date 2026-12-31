# Shizuku · 雫

基于 SwiftUI（iOS 26+ Liquid Glass）构建的第三方 Pixiv 客户端骨架工程，视觉与交互延续 Shiori 的产品风格。

## 当前阶段

当前为 **离线预览骨架（v0.1.0）**，用于跑通核心界面、导航结构与本地状态持久化，尚未接入 Pixiv 账号与线上接口：

- **发现（Discover）**：顶部今日推荐大图渐隐、缩略图切换、分类筛选胶囊与 2/3 列玻璃作品网格
- **排行（Ranking）**：日榜 / 周榜 / 月榜 / 新人榜 / 原创榜切换、榜首大卡与双列排名网格
- **动态（Activity）**：展示已关注画师的本地示例作品
- **收藏（Bookmarks）**：展示本机收藏的作品列表（通过 `UserDefaults` 持久化）
- **搜索（Search）**：独立悬浮搜索标签页，支持最近搜索、热门标签、推荐画师与关键词 / ID 过滤
- **作品详情（ArtworkDetail）**：大图全屏查看、收藏、关注画师、标签跳转与相关作品推荐

## 项目结构

```text
Shizuku/
├── App/          # 应用入口与根 TabView / NavigationStack 骨架
├── Domain/       # Artwork、RankingPeriod、ArtworkCatalog 协议、Library 状态与 SampleCatalog
├── Features/     # 发现、排行、动态/收藏、搜索、作品详情视图
├── Shared/       # 作品网格卡片与通用玻璃控件
└── Resources/    # AppIcon.icon（雫图标）与本地示例图资源（Scenes.xcassets）
ShizukuUITests/   # 核心交互与持久化 UI 冒烟测试
project.yml       # XcodeGen 工程描述文件
```

## 构建与测试

使用 Xcode 26+（iOS 26+ 模拟器）：

```bash
# 如修改了 project.yml，重新生成工程
xcodegen generate

# 构建并运行 UI 冒烟测试
xcodebuild -project Shizuku.xcodeproj -scheme Shizuku \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  test
```
