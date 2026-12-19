# Neapu Music Mobile (Flutter)

跨平台移动端（Android & iOS）离线优先音乐播放器，对应服务端 `music-server`。

## 核心功能

- **离线优先架构**：本地 SQLite（`sqflite`）持久化曲库与歌单；前台每 15 秒静默轮询同步；离线自动降级为只读，仅播放已下载曲目并禁用编辑操作。
- **服务端移除对账与本地归档**：服务端移除已下载曲目时弹窗决策删除缓存或归入「本地归档」；归档曲目支持离线播放及联网后重新上传回服务端（含封面与歌词）。
- **并发缓存下载**：最多 2 路并发流式下载，实时进度与取消，音频/封面均执行 SHA-256 校验，自动补齐音频扩展名以兼容 Android ExoPlayer 与 iOS AVPlayer，并自动清理孤儿封面。
- **后台播放与歌词**：基于 `just_audio` + `audio_service` + `audio_session`，支持通知栏/锁屏/蓝牙媒体控制、列表循环/单曲循环/随机播放、「播完本首停止」、双语 LRC 歌词解析与同步滚动、点击歌词行跳转、在线搜索（lrclib.net）及手动编辑。
- **体验增强**：
  - 支持「跟随系统 / 浅色 / 深色」Editorial 主题切换并持久化。
  - 歌单详情页支持拖拽把手（`ReorderableListView`）与箭头微调曲目顺序。
  - Android 17 本地网络权限（`ACCESS_LOCAL_NETWORK`）与 Android 13+ 通知权限原生桥接，以及 iOS `Info.plist` 后台音频与局域网权限声明。

## 开发与验证

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

## Android Release 打包与签名

包名保持 `com.neapu.music`，与原 `music-android` 共享签名机制，支持覆盖安装。

1. 复制 `keystore.properties.example` 为 `keystore.properties`（已 gitignore）填入签名信息，或通过环境变量 `NEAPU_KEYSTORE_PATH` / `NEAPU_KEYSTORE_PASSWORD` / `NEAPU_KEY_ALIAS` / `NEAPU_KEY_PASSWORD` 提供。
2. 运行一键发布脚本：

```powershell
.\scripts\build-release.ps1
```

产物将输出至 `dist/neapu-music-v<version>-release.apk` 与 `.sha256` 校验文件。

## 一键构建 Release 并安装到真机（macOS）

已提供跨平台一键部署脚本 `scripts/deploy-release.sh`，可自动识别所有已连接的 Android / iOS 手机与平板（含无线调试设备），按平台各构建一次 Release 包并依次安装启动（iOS 首次安装新设备时支持自动注册描述文件）：

```bash
# 交互式选择要安装的手机/平板（支持多选，回车安装全部）
./scripts/deploy-release.sh

# 跳过交互，一键构建并安装到所有已连接的手机/平板
./scripts/deploy-release.sh --all

# 仅查看当前检测到的物理设备
./scripts/deploy-release.sh --list

# 仅部署到指定平台或设备
./scripts/deploy-release.sh --ios
./scripts/deploy-release.sh --android
./scripts/deploy-release.sh -d iPad -d TB522FU

# 构建前先运行 analyze + test / 或跳过构建直接重装
./scripts/deploy-release.sh --check
./scripts/deploy-release.sh --skip-build
```

## iOS 构建说明

iOS 工程已配置 `UIBackgroundModes: audio`、`NSLocalNetworkUsageDescription`、`NSAppTransportSecurity`（允许局域网 HTTP）与 `NSPhotoLibraryUsageDescription`，可在 macOS + Xcode 环境下执行：

```bash
flutter pub get
flutter build ios --release
```
