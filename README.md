# 梅梅影院

基于 Flutter 开发的影视聚合客户端,内置媒体播放器、直播电视、DLNA 投屏,并提供多套主题。

> 📱 **平台说明**:目前仅在 **Android** 上完整测试。项目为 Flutter 跨平台工程,
> 其他平台(iOS、Windows、macOS、Linux、Web)尚未测试,不保证可用。😄😄
> 项目诞生源自于多年前的心口开河，哈哈 VibeCoding  have fun

> ⚠️ **本项目需要配合后端 [meimei-movie](https://github.com/qinyuanqiblog/meimei-movie) 使用。**

当前版本:**v1.0.0**

## 项目截图

| 首页 | 详情页 | 排行 |
| :---: | :---: | :---: |
| <img src="readmeDoc/首页.jpg" width="220" /> | <img src="readmeDoc/详情页.jpg" width="220" /> | <img src="readmeDoc/排行.jpg" width="220" /> |

| 我的 | 看电视 |
| :---: | :---: |
| <img src="readmeDoc/我的.jpg" width="220" /> | <img src="readmeDoc/电视.jpg" width="220" /> |

## 功能特性

- **首页**:顶部推荐轮播、继续观看、高分剧集、经典电影、经典栏目、二次元等分区推荐
- **排行榜**:按分类切换榜单,展示排名、评分、地区和类型
- **影片详情**:顶部内嵌播放器,显示评分、地区、类型、年份和更新进度
  - 选集:网格选集,支持正序/倒序
  - 多线路:一键切换播放线路
  - 投屏、收藏、分享
- **搜索与发现**:关键词搜索、搜索历史、专题列表与专题详情
- **播放器**
  - 基于 `media_kit`,带 HLS 广告过滤
  - 硬件加速等播放设置
  - 断点续播、跳过片头片尾标记
  - DLNA 投屏
- **看电视**:央视、卫视、地方台、电影等免费直播
  - 多个直播源合并为统一频道列表,按分类浏览(最近看过、我的收藏、央视、卫视、地方等)
  - 后台自动检测频道可用性,优先使用可播放线路,失效线路自动切换
  - 支持频道搜索(含拼音和首字母)
  - 支持全屏观看和画面比例切换
- **我的**:观看记录、继续观看、我的收藏、播放设置
- **主题**:清新暖阳、暗夜流光、清爽海洋三套主题
- **自适应布局**:适配手机、平板、桌面和 TV 遥控器焦点操作

## 下载

前往 [Releases](https://github.com/qinyuanqiblog/meimei-flutter/releases) 下载最新版本。
大多数手机请选择 `arm64-v8a` 的安装包。

> 📌 **关于签名**:当前版本的 release 安装包使用 **debug 签名**,可以正常安装和使用。
> 但后续版本如果更换了签名,将无法覆盖安装,需要先卸载旧版本(会清除本地观看记录和收藏)。

## 配合 meimei-movie 使用

客户端的影片数据来自后端 [meimei-movie](https://github.com/qinyuanqiblog/meimei-movie),
请先按该仓库说明启动后端,再通过 `API_BASE` 指定后端地址:

```bash
flutter run --dart-define=API_BASE=http://<后端地址>:3000
```

## 技术栈

| 类别 | 方案 |
| --- | --- |
| 框架 | Flutter (Dart SDK ^3.14) |
| 路由 | go_router |
| 状态管理 | provider |
| 网络 | dio |
| 本地存储 | shared_preferences |
| 图片缓存 | cached_network_image |
| 播放器 | media_kit / media_kit_video |
| 投屏 | dlna_dart |

## 项目结构

```
lib/
├─ core/       # 主题、网络、设备、自适应布局
├─ data/       # 接口、数据模型、IPTV 直播源
├─ features/   # 首页、排行、详情、搜索、播放器、直播、我的等页面
├─ router/     # 路由配置
├─ state/      # 观看记录、收藏、主题、播放设置等状态
└─ widgets/    # 通用组件
```

## 运行

```bash
flutter pub get
flutter run --dart-define=API_BASE=http://<后端地址>:3000
```

## 打包

```bash
# 按 ABI 拆分
flutter build apk --split-per-abi --dart-define=API_BASE=http://<后端地址>:3000

# 仅 arm64
flutter build apk --target-platform android-arm64 --dart-define=API_BASE=http://<后端地址>:3000
```

## 自动发布 Release

仓库已配置 GitHub Actions(`.github/workflows/release.yml`),推送以 `v` 开头的 tag 后会自动构建 APK 并发布到 Releases 页面:

```bash
git tag v1.0.0
git push origin v1.0.0
```

可选:在仓库 **Settings → Secrets and variables → Actions** 中添加 `API_BASE`(后端地址,例如 `http://<后端地址>:3000`),
打包时会自动注入,无需把地址写进代码。未配置时使用 `lib/core/config/app_config.dart` 中的默认地址。

## 免责声明

本项目仅供学习交流使用,请勿用于商业用途。应用内内容均来自第三方公开资源,与本项目无关。
