<div align="center">

<img src="website/assets/poise.png" width="76" alt="Poise 图标">

# Poise

[English](README.md) | **简体中文**

本地优先的跨平台身体记录应用（Android / iOS / Web）。

[官方网站](https://poise.onepeak.cn/) · [在线体验](https://poise.onepeak.cn/demo/?demo=1&lang=zh) · [GitHub Releases](https://github.com/FinnWang-CN/Poise/releases/latest) · [GitCode 国内镜像](https://gitcode.com/FinnWang/Poise/releases)

</div>

**Poise** 用于记录体重、体脂率、BMI 与体成分变化，无需注册账号或上传云端。内置中英文界面，可在 **设置 → 语言 → 中文 / English / 跟随系统** 随时切换；中文模式支持 **kg / 斤** 显示切换，英文模式统一使用 **kg**。

## 界面预览

<table align="center">
  <tr>
    <td align="center"><strong>今日看板</strong></td>
    <td align="center"><strong>饮食记录</strong></td>
    <td align="center"><strong>变化趋势</strong></td>
    <td align="center"><strong>Poise AI</strong></td>
    <td align="center"><strong>个人设置</strong></td>
  </tr>
  <tr>
    <td><img src="website/assets/calendar.webp" width="165" alt="中文今日看板"></td>
    <td><img src="website/assets/food.webp" width="165" alt="中文饮食记录"></td>
    <td><img src="website/assets/trend.webp" width="165" alt="中文变化趋势"></td>
    <td><img src="website/assets/ai.webp" width="165" alt="中文 Poise AI"></td>
    <td><img src="website/assets/settings.webp" width="165" alt="中文个人设置"></td>
  </tr>
</table>

<p align="center">
  深色模式：
  <a href="website/assets/calendar-dark.webp">今日看板</a> ·
  <a href="website/assets/food-dark.webp">饮食记录</a> ·
  <a href="website/assets/trend-dark.webp">变化趋势</a> ·
  <a href="website/assets/ai-dark.webp">Poise AI</a> ·
  <a href="website/assets/settings-dark.webp">个人设置</a>
  &nbsp;|&nbsp;
  更多界面：
  <a href="docs/screenshots/file-import.png">文件导入</a> ·
  <a href="docs/screenshots/editor.png">记录编辑</a> ·
  <a href="docs/screenshots/editor-en-dark.png">深色编辑表单</a>
</p>

<p align="center"><sub>截图均为虚构演示数据。</sub></p>

## 核心功能

### 今日看板、月度日历与 20 项身体详情
- 清晰简洁的 **今日看板**，集成周历条、体重迷你曲线、目标进度条、体脂率卡片与可选热量环。
- 独立 **月度日历** 页面，支持 **体重 / 热量** 双视图切换与平滑定向切月动画（遵循系统减少动画设置）；首页当日记录卡片与月历空日期均支持 **直接添加体重 / 饮食**。
- 点击任意测量卡片即可查看 **20 项身体详情**（体重、BMI、体脂、肌肉、水分、骨量、蛋白质、基础代谢、身体年龄及导入扩展指标）。
- 支持按 **全天 / 早上 / 下午 / 晚上** 筛选当日记录，以及同日多笔记录的手动新增、编辑与删除（禁止保存未来时间）。
- 支持从日历或趋势页进入 **数据对比**，任选两条记录并一键交换左右顺序，对比体重、BMI、体脂率及导入扩展指标（缺失或单位不一致时不计算差值，百分比指标以百分点展示）。

### 可选饮食记录与热量趋势
- 可在 **设置 → 启用饮食记录** 按需开启「饮食」标签，提供热量环、蛋白/碳水/脂肪三大营养素比例条、常用餐与复制昨日功能。
- **AI 拍照 / 文字记餐**：发送前在本地自动压缩餐食图片，支持在 **AI 对话内以卡片形式核对确认保存**；无法可靠判断的微量营养素保留为空（不猜 0）。
- 趋势页支持热量摄入曲线、推算消耗（TDEE）趋势校准，以及 90 天 / 年度饮食热力图。

### 趋势分析、海报分享与导出
- 体重、体脂率、BMI、热量及导入扩展指标折线图，支持 **近 7 / 30 / 90 / 365 天**、目标体重线、区间变化与记录天数统计。
- **趋势海报**：生成适合社交平台分享的近期变化海报。
- **年度身体总结**：提供 **长海报** 与 **3:4 分章短图套卡** 两种形式，支持单张或整套保存至相册、多图分享以及可选 AI 年度寄语。
- **月度日历海报**：重新设计的浅/深独立配色海报，含打卡进度条、月度趋势迷你曲线、可选饮食摘要卡片及可扫描官网二维码。
- **CSV 表格导出**：UTF-8 编码，Excel / WPS 可直接打开，支持导出本月或全部记录。
- 全平台统一采用 **纯矢量翠绿折带 "P" 标志**，应用内、海报、网页图标与启动图标均清晰锐利。

### 多渠道数据接入
- **蓝牙体脂秤直连**：无需绑定厂商云端，直接读取常见蓝牙体脂秤：
  - **Fitdays / 沃莱**（含 `JZ_Fitdays`）
  - **小米**（Mi Scale 1/2、`MIBFS` / `MIBCS`；新款小米 S400 广播加密，暂无法直接明文读取）
  - **轻牛 / Renpho**
  - **云麦**
  - **华为 / 荣耀**（Scale 3 等启用 HiLink 加密握手的型号建议通过系统健康同步）
  - **标准蓝牙 GATT**（`0x181D` 体重 / `0x181B` 体成分）
  - 支持打开 App 前台自动连接已绑定体脂秤并弹出称重动效面板、本地单频 BIA 估算体成分（体脂、肌肉、水分、骨量、基础代谢、身体年龄）、设置页与蓝牙页 **身体档案双向同步**（身高、性别、出生年份），以及蓝牙报文诊断与一键复制。
- **系统健康同步**：Android Health Connect / iOS HealthKit 只读同步体重、体脂率与可选身高，支持来源 ID 去重与前台自动同步，详见 [docs/HEALTH.md](docs/HEALTH.md)。
- **Keep 身体记录**：App 内直连授权（含 `health_query` 权限校验）、凭据加密保存、预览核对后导入每日体重与体脂数据，详见 [docs/KEEP.md](docs/KEEP.md)。
- **Fitdays `.xlsx` 导入**：本地选择表格文件、字段预览、自动去重及扩展身体指标趋势分析，详见 [docs/FILE_IMPORT.md](docs/FILE_IMPORT.md)。

### Poise AI（可选）
- 支持 **Gemini**、**OpenAI (GPT)**、**DeepSeek**、**通义千问** 及自定义 **OpenAI 兼容接口**；API Key 仅加密保存在本机，不进入 JSON 备份。
- 支持结合所选时间范围（7 / 30 / 90 / 365 天）身体摘要进行流式对话。
- 支持在对话内直接渲染数据图表（折线图、双折线图、月均柱状图），可一键保存为 PNG 图片。
- 支持经用户确认后添加 **系统日历日程** 或设置 **系统闹钟**（不支持直写时自动提供 `.ics` 日历文件导出）。
- 可在 **设置 → Poise AI → 底栏显示 AI 入口** 开启底栏 / 宽屏侧边栏常驻入口（位于「趋势」右侧，开启后自动隐藏日历页悬浮球，切换标签保留对话与草稿）。

### 本地优先与界面细节
- 纯本地存储，无强制登录或数据上报。
- 支持带版本校验的 JSON 备份复制导出与粘贴导入，替换前二次确认。
- 支持 **浅色 / 深色 / 跟随系统** 外观、紧凑键盘避让底部表单、320px 窄屏适配，并在设置页末尾提供可选的「赞赏作者」入口。

## 下载与安装

- **Android（8.0+）**：在 [GitHub Releases](https://github.com/FinnWang-CN/Poise/releases/latest) 或 [GitCode 国内镜像](https://gitcode.com/FinnWang/Poise/releases) 下载分架构 APK。主流 64 位设备下载 **`arm64-v8a`**，老旧 32 位设备可选择 **`armeabi-v7a`**。可覆盖安装旧版并保留原有数据（测试签名）。
- **iOS（14.0+）**：由 macOS CI 构建未签名安装包（`unsigned.ipa`），可通过 **Sideloadly / AltStore / SideStore** 或 **TrollStore** 自签安装。免费 Apple ID 签名每 7 天需续签，且不包含 HealthKit 权限。

## 开发、构建与测试

开发与验证环境：**Flutter 3.29.3 / Dart 3.7.2**。

```sh
flutter pub get
flutter run -d chrome
# Android：连接已开启调试的手机或启动模拟器
flutter run -d <device-id>
# iOS：需在 macOS 上配置 Xcode 与 CocoaPods
flutter run -d <ios-device-id>
```

检查、测试与打包：

```sh
flutter analyze
flutter test
flutter build web --release --pwa-strategy=none --no-web-resources-cdn
# 请先按 docs/HEALTH.md 创建本地签名文件 android/testing.keystore
flutter build apk --release --split-per-abi
```

Web 产物需通过 HTTP 服务访问，不可直接双击 `index.html`：

```sh
python3 -m http.server 4173 --directory build/web
```

Web 构建已内置字体与 CanvasKit，不依赖外部 CDN。iOS IPA 需在 macOS + Xcode 环境下构建。

## 数据约定与隐私

- 体重内部统一以 `kg` 保存（10–500），体脂率以百分数保存（大于 0 且小于 100，可为空）。
- 时段划分：早上 `00:00–11:59`、下午 `12:00–17:59`、晚上 `18:00–23:59`。
- 日历与趋势按设备本地日期分组，取每天最后一条记录；缺测日期不补零。
- `BMI = kg / 身高(m)²`，修改身高会实时重算历史 BMI。
- **JSON 备份（`version: 3`）**：包含 `heightCm`、`goalKg`、`unit`、可选 `isMale` 与 `birthYear`、`records`、`healthSamples`、`keepSamples`；兼容导入 `version 1 / 2`。Keep 登录凭据与 AI API Key 不会写入备份；重复 ID、无效数值与未知版本会被拒绝。
- 本地存储基于 `shared_preferences`，卸载或清理应用/浏览器数据可能丢失记录，请定期备份。若读取异常，应用会暂停写入以保护原始数据并提供重试入口。

## 相关文档与官网

- [系统健康接入说明（Health Connect / HealthKit）](docs/HEALTH.md)
- [Keep 接入说明](docs/KEEP.md)
- [Fitdays `.xlsx` 文件导入说明](docs/FILE_IMPORT.md)
- [设计说明](docs/DESIGN.md) · [实施计划](docs/PLAN.md) · [验证记录](docs/VALIDATION.md)

官网源码位于 `website/`（纯静态 HTML / CSS / JavaScript，无需构建），通过 GitHub Pages 部署于 [https://poise.onepeak.cn/](https://poise.onepeak.cn/)，国内发行版镜像托管于 [GitCode（AtomGit）](https://gitcode.com/FinnWang/Poise)。`website/release.json` 保存版本与校验信息并由 CI 自动更新。本地预览：

```sh
python3 -m http.server 8080 --directory website
```

## 第三方组件与许可

- 核心依赖包括 `flutter`、`fl_chart`、`flutter_blue_plus`、`health`、`excel`、`file_picker`、`flutter_secure_storage`、`qr`、`shared_preferences` 与 `http`（许可详情以各自锁定版本的 `LICENSE` 为准）。
- Keep 官方图标仅用于标识数据来源，品牌权利归其所有者，详见 [assets/integrations/README.md](assets/integrations/README.md)。
- 本地字体为 Noto Sans CJK SC 子集，采用 SIL Open Font License，详见 [assets/fonts/LICENSE.txt](assets/fonts/LICENSE.txt)。
