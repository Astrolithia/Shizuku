# Shizuku · 雫 开发路线图

开发策略：**Phase 1 按模块补齐功能 → Phase 2 集中性能与体验优化**。每个模块完成后补充单元测试与 UI 冒烟测试，验收通过后按 [release.md](release.md) 规范迭代发版。

---

## 已完成基础（v0.1.0 – v0.2.0）

- [x] **M0 · 架构骨架与 Pixiv 认证闭环**
  - SwiftUI（iOS 26+ Liquid Glass）五标签骨架与蓝滴「雫」图标
  - Pixiv OAuth 2.0（PKCE S256 + `ASWebAuthenticationSession` + Refresh Token 备用登录 + Keychain 持久化 + 并发刷新去重 + 401/OAuth 失效自动重试）
  - 真实推荐流（插画 / 漫画 / 新作）、5 种基础排行榜、动态、收藏、基础搜索、相关作品与带 `Referer` 的图片缓存
  - 遵循 Shiori 规范的版本配置（`Shizuku.xcconfig`）、无签名 IPA 打包脚本与 GitHub Release 流程

---

## Phase 1：按模块补齐核心功能

### M1 · 作品详情与媒体闭环（已完成 · v0.3.0）
- [x] 多图作品浏览（解析 `meta_pages`，多页展示与页码指示）
- [x] 原图全屏查看器（双指缩放、双击放大、拖拽移动、多页滑动、下滑关闭）
- [x] 作品完整元信息（HTML 简介富文本渲染、分辨率/浏览/收藏/AI/分级标识、ID 复制与系统分享）
- [x] 原图下载保存到系统相册（单图保存与多图批量保存，`NSPhotoLibraryAddUsageDescription`）
- [x] Ugoira 动图播放（`/v1/ugoira/metadata`、纯 Swift ZIP 解包、按帧延迟播放与暂停/进度控制）

### M2 · 画师主页与社交闭环（已完成）
- [x] 画师主页（`/v1/user/detail`、`/v1/user/illusts`：封面、简介、关注/私密关注、插画/漫画切换、关注与粉丝列表）
- [x] 评论系统（`/v3/illust/comments`、楼中楼回复、发表与回复评论）
- [x] 收藏增强（公开/私密收藏切换、收藏标签编辑 `/v2/illust/bookmark/detail`、收藏页按可见性与标签筛选）

### M3 · 搜索增强与排行榜补全（已完成）
- [x] 搜索自动补全（`/v2/search/autocomplete`）
- [x] 搜索高级筛选（匹配目标、排序、时间范围、AI 过滤、热门预览 `/v1/search/popular-preview/illust`）
- [x] 用户搜索（`/v1/search/user`）与作品 / 画师 ID 直达
- [x] 排行榜补全（历史日期选择、男女向 / AI / R-18 榜单模式）

### M4 · 发现页特辑与推荐画师（已完成）
- [x] Pixivision 特辑（`/v1/spotlight/articles` 列表与站内文章阅读，支持跳转作品/画师）
- [x] 推荐画师页（`/v1/user/recommended`）与按标签推荐

### M5 · 漫画系列与小说模块（已完成）
- [x] 漫画系列目录（`/v1/illust/series`）与追更列表（`/v1/watchlist/manga`）
- [x] 小说流（推荐 / 排行 / 关注 / 收藏 / 搜索）与站内分章阅读器（排版、进度、插图、系列目录）

### M6 · 设置中心、本地记录与内容过滤（已完成）
- [x] 设置中心（外观明暗、强调色、图片画质档位、缓存大小统计与清理、多账号切换）
- [x] 浏览历史与下载任务管理
- [x] 内容分级与本地屏蔽（R-18 / R-18G / AI 显示/模糊/隐藏策略；本地屏蔽标签、画师、单作品）

### M7 · 扩展能力（按需选配）
- [ ] 网络设置（自定义反代 / 图片域名替换 / 连通性诊断）
- [ ] SauceNAO 以图搜图
- [ ] 作品标题 / 简介 / 评论 / 小说翻译（优先系统 Translation 框架）
- [ ] 数据备份导入导出（兼容 pixez）

---

## Phase 2：集中性能与体验优化

- [ ] 图片下采样与列表预加载治理、磁盘/内存缓存 LRU 调优、大图内存峰值控制
- [ ] 对齐 Shiori 的液态玻璃细节（`GlassEffectContainer`）、过渡动效与深色模式对比度精修
- [ ] 多端（iPadOS / macOS）自适应布局与 Dynamic Type / VoiceOver / Reduce Motion 全面审计
- [ ] 端到端测试完善与 AltStore 源自动更新（按需）
