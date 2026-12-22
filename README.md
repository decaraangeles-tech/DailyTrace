# 每日足迹 (DailyTrace) iOS v2.9.0

严格按照安卓版 **每日足迹 v2.9.0 (`每日足迹-v2.9.0.apk`)** 1:1 移植的原生 iOS 版本（SwiftUI + SwiftData + MapKit + CoreLocation + CoreMotion，支持 iOS 17.0+）。界面设计、配色体系、交互逻辑、文案与核心算法保持与安卓 v2.9.0 完全一致。

## 核心功能与 1:1 对齐清单

- **首页 365 天日期卡片轮播 (`HomeScreen`)**
  - 背景模糊轨迹预览地图 + 四段式氛围暗幕
  - 顶部持续记录状态胶囊（`持续记录中` / `开启定位`）、日历选择器、设置入口
  - 365 天水平滑动卡片（含今天/昨天/前天、星期、步数、当日总里程、足迹状态圆点）
  - 后台权限待完善引导条
- **地图与轨迹详情 (`MapScreen`)**
  - **高德定制编辑风底图 + 2×2 Quad-Retina 地名标注层**：完整移植 `remapEditorialPalette` 深浅双色像素重映射、地名标注去饱和提亮与暗色反相滤镜、WGS-84 ↔ GCJ-02 精确坐标纠偏、离线磁盘缓存
  - **活动识别与分色轨迹**：步行（绿）、跑步（橙）、骑行（蓝）5 边滑窗识别与短抖动平滑；右上角活动模式竖排胶囊与浮动统计卡片（步数、距离、历时、配速、均速）
  - **底部双卡片**：总里程 + 历时 + 停留切换胶囊、今日/当日步数 + 步行距离卡片（点击高亮步行轨迹）
  - **停留点自动识别与重命名**：质心聚合、离点宽限期、自动逆地理（CLGeocoder + Nominatim + BigDataCloud）、弹窗改名/备注/记住为常用地点
  - **轨迹测距 & 海拔测高**：沿轨迹投影吸附、两点沿轨/直线距离、SRTM30m + Open-Meteo + Open-Elevation 并发查询海拔高度差（支持 `地形海拔 ⇄ GPS海拔` 切换）
  - **右侧 5 键工具栏**：轨迹测距、海拔测高、切换地名、全览轨迹、回到当前位置
- **后台持续记录 (`LocationTrackingService`)**
  - CoreLocation `allowsBackgroundLocationUpdates` + `pausesLocationUpdatesAutomatically = false` + 显著位置变化唤醒
  - 静止/移动自适应采样、漂移/跳点过滤、18° 拐弯加密打点
  - CoreMotion `CMPedometer` 实时步数与步频采集
- **设置与跨平台备份 (`SettingsScreen`)**
  - 后台运行 5 项守护状态折叠面板 + 开机自动恢复记录开关
  - 停留打点时长（5/10/15/20/30 分）与聚合半径（30/45/60/80/100m）分段选择
  - 外观：6 套原版强调色（荧光青柠 / 鲜活薄荷 / 冰川电蓝 / 炫彩琥珀 / 元气珊瑚 / 迷雾电紫）+ 自定义 9 色彩虹色相条 + 深色模式
  - 常用地点管理、GPX 1.1 导出、与安卓 v2.9.0 100% 互通的 JSON 完整备份（合并/覆盖恢复）与 Google 云端硬盘分享/恢复（通过系统「文件」App）

## 构建 IPA 方法

### 方式一：无需 Mac，使用 GitHub Actions 免费云端打包（推荐）

1. 在 GitHub 上新建一个仓库（公开或私有均可），将本项目根目录下的全部文件上传至仓库 `main` 分支。
2. 推送后会自动触发 `.github/workflows/build-ipa.yml`（也可以在 GitHub 仓库的 **Actions** 页手动点击 **Run workflow**）。
3. 等待约 2～4 分钟构建完成后，在本次运行页面的 **Artifacts** 区域下载 `DailyTrace-v2.9.0-unsigned-ipa`，解压即得 `DailyTrace-v2.9.0-unsigned.ipa`。
4. 使用 **AltStore / SideStore / Sideloadly / 爱思助手 / 巨魔商店 (TrollStore)** 安装到 iPhone 即可。

### 方式二：在 Mac 上用 Xcode 本地编译真机运行

```bash
brew install xcodegen
xcodegen generate
open DailyTrace.xcodeproj
```

在 Xcode 中选择您的 Apple ID 开发团队（Signing & Capabilities -> Team），连接 iPhone 后点击 Run 即可直接安装。
