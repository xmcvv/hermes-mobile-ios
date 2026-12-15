# Hermes 手机端 iOS 壳

一个 WKWebView 壳：打开 VPS 上的 Hermes 手机页面（会话列表 / 聊天 / 文件下载）。

- 图标：Hermes 官方图标（`hermes-agent/apps/desktop/assets/icon.png`）
- 入口地址：`WebViewController.homeURL`（默认 `http://192.3.86.37:18095/`）
- 文件下载：`/api/file/<id>` 走 `WKDownload`，下载完成弹出系统分享（存储到文件 / 用其他 App 打开）
- 离线：显示「无法连接」+ 重试按钮；页面内支持下拉刷新

构建：GitHub Actions `ios-unsigned-build.yml`（macos-26 + xcodegen，无签名 IPA）。
