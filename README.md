# 莫比乌斯环

基于 `rikkahub/rikkahub` 与 `MiaoWuNYA/rikkahub-sillytavern-android` 整合构建的 Android 自动化部署工程。

## 目录结构

- `.github/workflows/build-mobius-unified.yml`：GitHub Actions 自动构建、签名并发布到 Releases 的工作流
- `deploy-mobius-unified.sh`：Termux / ADB 移动端一体化部署与工作区初始化脚本
- `mobius-icon.png`：黑白单次扭转莫比乌斯环桌面图标（512×512 PNG）

## 直接放到 GitHub 自动产出 APK 的步骤

1. 在 GitHub 新建一个仓库（Public 或 Private 均可）。
2. 将本压缩包解压后的全部文件（注意保留隐藏目录 `.github/workflows/`）上传或 `git push` 到仓库默认分支（`main`）。
3. 打开仓库顶部的 **Actions** 标签页，等待工作流自动执行完成（也可点击 `Build 莫比乌斯环 Unified APK` -> `Run workflow` 手动触发）。
4. 构建完成后，直接在仓库右侧 **Releases** 页面下载已签名的 `mobius-unified-release.apk` 安装到手机（GitHub Releases 单文件支持最大 2GB，不受普通 git 仓库 100MB 限制）。

## 移动端工作区初始化

安装 APK 后，可在手机 Termux 中运行 `bash deploy-mobius-unified.sh --strategy release-bridge`，自动在 `/sdcard/MobiusUnified` 初始化 SillyTavern 角色卡/世界书目录与 Proot / MCP 桥接服务。
