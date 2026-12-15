# 術 · iOS（SwiftUI · iOS 27 Liquid Glass）

把「老八_多功能版 1209更新.apk」与「NFC 标签读取器（2.nfc读取软件）.apk」合并成一个原生 iPhone App「術」：地图选点、路线绘制与回放、wloc 式 LocalDevVPN 隧道定位、自然步频与摇晃检测、NFC 读取与跳转校验、历史与设置。界面使用 iOS 26 引入、iOS 27 沿用的 Liquid Glass 材质（SwiftUI `.glassEffect` / `GlassEffectContainer`）。

> 目录里的 `preview.html` 是可点按的界面原型（双击用浏览器打开）；安装包来自本目录的 Xcode 工程。

---

## 一、目录结构

```
laoba-ios/
├─ preview.html                     # 交互式界面原型（浏览器直接打开）
├─ project.yml                      # XcodeGen 工程描述（生成 LaoBa.xcodeproj）
├─ .github/workflows/build-ipa.yml  # 云端 macOS 自动构建未签名 IPA
├─ scripts/make_icon.py             # 由 icon-source.jpg 生成 1024 图标与欢迎页图标（需 Pillow）
├─ scripts/icon-source.jpg          # 图标原图
└─ LaoBa/
   ├─ Info.plist                    # 权限文案、URL 查询白名单、显示名「術」
   ├─ LaoBa.entitlements            # NFC NDEF 读取能力
   ├─ Resources/Assets.xcassets     # AppIcon（1024 不透明）+ AppIconArt（欢迎页）
   ├─ App/                          # LaoBaApp.swift、RootView.swift（悬浮玻璃标签栏）
   ├─ Models/                       # AppModels.swift、AppStore.swift（JSON 落盘）
   ├─ Support/                      # Theme（iOS 27 玻璃组件）、Toast、CoordTransform、Format、
   │                                # MapSearchService、MapProvider（高德/谷歌瓦片）、
   │                                # WeatherService（Open-Meteo）、MotionCadence（摇晃检测 + 自然步频）、
   │                                # WlocController（LocalDevVPN 隧道探测 + UDP 下发）、LocationProvider
   └─ Features/
      ├─ Welcome/                   # 使用协议
      ├─ Map/                       # 地图选点、搜索、坐标输入、收藏、天气胶囊、VPN 横幅
      ├─ Route/                     # 模拟路线（本机回放 / VPN 定位）、路线编辑、路线回放
      ├─ Step/                      # 步频节拍器
      ├─ NFC/                       # CoreNFC 读取 + 解析 + 跳转
      └─ Settings/                  # 单应用定向、地图、速度、记录、关于
```

技术栈：Swift 5 + SwiftUI、MapKit、CoreLocation、CoreNFC、CoreMotion、Network（UDP）、AudioToolbox；无第三方依赖。

---

## 二、拿到 IPA 并安装

### 方式 A：GitHub Actions 云端构建（已配置好）

仓库：<https://github.com/xingyou9/laoba-ios>（`main` 分支即本目录全部内容）。

1. 打开仓库 **Actions** → `Build unsigned IPA` → 最近一次 `main` 推送的构建记录。
2. 等待 macOS 26 云端构建完成（约 3–6 分钟），在页面底部 **Artifacts** 下载 `shu-ipa.zip`，解压得到 `shu.ipa`。
3. **全能签签名安装**：打开全能签 → 导入 `shu.ipa` → 选择自己的证书与描述文件（或个人 Apple ID 签名）→ 签名完成后安装。
   - 首次打开若提示「未受信任的开发者」，到 设置 → 通用 → VPN 与设备管理 信任对应证书。
   - 免费 Apple ID 证书 7 天过期，到期用全能签重新签名即可；App 数据不会因重签丢失。

工作流固定 `runs-on: macos-26`（预装 Xcode 26.x，默认 26.6，支持 iOS 26 SDK 的 `.glassEffect`），并自动切换到镜像内最新 Xcode；构建带 `CODE_SIGNING_ALLOWED=NO`，产出未签名 IPA。仓库根目录推送即可触发，无需手动操作。

如需在自己账号下另建仓库，把本目录内容（包括隐藏目录 `.github`）推到新仓库根目录即可，工作流无需修改。

### 方式 B：有 Mac

```bash
brew install xcodegen
cd laoba-ios
xcodegen generate
open LaoBa.xcodeproj
# Signing & Capabilities 选择自己的 Team，连接 iPhone 运行（⌘R）
```

### 安装到 iPhone（自签）

- **全能签（推荐）**：导入 `shu.ipa`，选择证书签名并安装。
- **Sideloadly / AltStore / SideStore / 爱思助手** 同样可用。
- 首次安装后：设置 → 通用 → VPN 与设备管理 信任证书；iOS 16+ 还需打开「开发者模式」并重启。
- 免费 Apple ID 证书 7 天过期，到期重新签名（AltStore 可自动续签）。
- NFC 读取需要「NFC Tag Reading」能力：用付费 Apple Developer 账号在 App ID 勾选该能力并用对应描述文件重签；未开启时 App 仍可安装使用，NFC 页可手动填写链接与包名完成跳转校验。
- 首次使用定位、运动与健身权限时按系统弹窗允许即可。

---

## 三、功能清单

| 模块 | 功能 |
| --- | --- |
| 地图 | Apple 地图 / 高德 / 谷歌底图切换；标准 / 卫星 / 混合图层；搜索、点选、坐标输入（GPS / BD09）、收藏、复制、传送；右上角天气胶囊（Open-Meteo 实时温度、天气、最高最低、体感、湿度、风速） |
| 模拟路线 · 本机回放 | 地图逐点绘制、撤销、清空、保存；剪贴板导入 JSON / 坐标文本；回放进度、速度切换（步行 / 跑步 / 骑行）、用时与剩余时间、步数估算、暂停 / 重置 / 跟随 |
| 模拟路线 · VPN 定位 | 打开 LocalDevVPN → 6 位配对码配对 → 选择路线与速度 → 开始下发坐标；实时显示 WGS-84 与 GCJ-02 坐标、进度、已走距离、用时、海拔；隧道日志；地图页 VPN 横幅与绿色定位点；状态栏 VPN 标识；完成后写入历史 |
| 步频 | 节拍环 + 触感 + 提示音；100–240 步/分；**可选择「模拟路线」中已保存的路线**：步数按 0.75 m/步换算为沿路线行进距离，路线小地图实时显示已走轨迹、当前位置与进度、剩余距离和预计时间，到达终点自动结束并写入历史；自然波动（随机快慢与偶发停顿）；摇晃检测（CoreMotion 加速度计估算步频）；自动摇摆；步数与距离统计 |
| NFC | CoreNFC 读取 NDEF（URI、文本、`android.com:pkg`），自动填入链接与包名；复制；「模拟 NFC」校验链接与包名后复制并调用系统打开链接；分享 |
| 设置 | 单应用定向（微信 / 钉钉 / 支付宝 / 高德地图 / 运动健康 / 全部应用独立配置档案）；地图来源与样式；步行 / 跑步 / 驾驶速度、海拔、随机偏移；历史记录有效期、常亮、提示音、坐标系 |
| 历史 | 位置传送、路线回放、VPN 定位完成、步频模拟、NFC 读取与跳转，按有效期自动清理 |

数据保存在本机 `Application Support/LaoBa/state.json`。网络请求仅两类：第三方底图瓦片（高德 / 谷歌）与天气（Open-Meteo，免 Key），离线时天气回退为示例数据。

---

## 四、wloc / LocalDevVPN 定位模式（流程演示）

实现位置：`LaoBa/Support/WlocController.swift`、`LaoBa/Features/Route/WlocModeView.swift`，入口在「模拟路线」页顶部的「本机回放 / VPN 定位」分段控件。

当前版本实际实现的内容：

1. **打开 LocalDevVPN**：调用 LocalDevVPN 的真实 URL 指令 `localdevvpn://enable?scheme=shu`（1 秒后回调 `shu://` 回到本 App，已写入 `Info.plist` 的 `LSApplicationQueriesSchemes` 与 `CFBundleURLTypes`）。只有确实能打开 LocalDevVPN 时才把步骤 1 标为完成，否则保留「打开」按钮。
2. **探测隧道**：`NWPathMonitor` 触发刷新，并用 `getifaddrs` 读取接口表，只认 LocalDevVPN 默认网段 `10.7.0.0/16` 上的 `utun*` / `ppp*`，不会把其他个人 VPN 误判为 LocalDevVPN。
3. **配对码**：6 位配对码仅供展示与复制，保存在本机 UserDefaults。
4. **路线回放**：连接后按所选路线与速度沿 `RouteGeometry` 推进，10 Hz 更新 WGS-84 / GCJ-02 坐标、进度、已走距离、用时、海拔，并尝试向 `127.0.0.1:51820` 发送 UDP JSON（`{"type":"location",...}` / `{"type":"stop"}`），同时写入隧道日志、地图页横幅与状态栏 VPN 标识。

边界说明（重要）：

- 该模式是**界面流程与路线回放演示，不会修改 iOS 系统定位，也不会改变其他 App 获取到的位置**。
- LocalDevVPN 本身是 `NEPacketTunnelProvider` 回环隧道（`10.7.1.1 ↔ 10.7.0.1`），用于让 App 访问本机 `remotepairingd` 等系统服务；公开资料中并没有「UDP 51820」或「6 位配对码下发坐标」协议。真正改写系统定位的 wloc 新方案链路是 RPPairing → RemotePairing → RSD/DVT `LocationSimulation`，需要 Network Extension、用户态 TCP 协议栈及对应签名权限，本工程未实现。
- 因此本模式**不能用于校园跑、定位打卡等需要真实系统定位的场景**。

---

## 五、常见问题

1. **Actions 构建失败 / `.glassEffect` 不可用**：runner 的 Xcode 低于 26，改 `runs-on: macos-26` 并确认 `xcodebuild -version` 为 26.x。
2. **Sideloadly 报签名失败**：IPA 本身未签名，需在 Sideloadly 登录 Apple ID 由它签名；免费账号同时最多 3 个 App、7 天过期。
3. **NFC 扫描提示本机不支持**：模拟器无 NFC；或签名未包含 `com.apple.developer.nfc.readersession.formats`；或设备早于 iPhone 6s。
4. **定位按钮无反应**：设置 → 隐私与安全性 → 定位服务 → 術 → 使用 App 期间。
5. **地图加载慢 / 谷歌底图空白**：国内网络访问谷歌瓦片可能失败；Apple 地图偶尔加载慢，切网络重试。
6. **选「百度地图」提示需要 SDK**：百度瓦片为 BD09 私有投影与编号，需接入百度地图 iOS SDK 并在 `AppDelegate` 初始化 AK；当前选百度会提示并切到高德。
7. **天气显示离线示例**：检查能否访问 `api.open-meteo.com`，成功后自动变为实时数据。
8. **摇晃检测无反应**：模拟器无加速度计；真机首次需允许「运动与健身」；手持自然摆动，静止时步频不变。
9. **VPN 定位提示未检测到隧道**：确认 LocalDevVPN 已安装并开启本地 VPN 开关（隧道默认地址 10.7.1.1），回到 App 等步骤 1 打勾后再点「连接隧道」。注意该模式只做流程与路线回放演示，不会改写系统定位。
10. **Xcode 报找不到工程文件**：先执行 `xcodegen generate`。

---

## 七、本次更新记录

- **步频 · 已保存路线**：`StepSimView.swift` 新增「模拟路线」卡片，横向胶囊列出「自由模式」与「模拟路线」里保存的全部路线；选中后显示路线小地图（全程轨迹 + 已走轨迹 + 起点 / 终点 + 当前位置标记）、进度条、已走 / 全程 / 剩余 / 预计时间与实时坐标；步数按每步 0.75 m 推进，到达终点自动停止并记录「步频路线模拟」历史。运行中禁止切换路线，删除路线时自动回退自由模式。`preview.html` 同步实现。
- **修复收藏位置偏移**：`preview.html` 里标注点此前把「水滴 + 名称标签」整列按 `translate(-50%,-100%)` 上移，导致收藏点 / 选点的水滴尖端比真实坐标高约 20 px、标签压住坐标点；现改为零尺寸锚点 + 水滴按对角线精确对齐，实测水滴尖端与点击像素、收藏坐标换算像素完全重合（误差 0 px）。路线编辑器打点、起点 / 终点 / 模拟点徽标、步频路线游标同步使用新锚点。
- **坐标系**：坐标输入新增 GCJ-02（`CoordTransform.toWGS84` 支持 WGS-84 / GCJ-02 / BD-09 三套坐标系互转，`fromWGS84` 反向输出）；设置页默认坐标系同步三选项；收藏列表与选点卡明确标注 WGS-84，`preview.html` 的 BD-09 换算改为标准 BD-09 → GCJ-02 → WGS-84 链路。
- **VPN 定位入口**：`openLocalDevVPN()` 改用 LocalDevVPN 真实指令 `localdevvpn://enable?scheme=shu`，并注册 `shu` URL Scheme 接收回调。
- **构建**：GitHub Actions 改为 `macos-26` runner（Xcode 26.x）；版本号 1.1.0 (2)。
- **iOS 27 液态玻璃界面**：`Theme.swift` 改用 `.glassEffect` 玻璃卡片、浅色清透玻璃胶囊按钮（蓝字、无深蓝实心填充）、玻璃统计卡与胶囊标签；`LiquidBackground` 改为浅色环境光；选中标签页改为蓝色玻璃胶囊；`preview.html` 同步换用 iOS 27 覆盖样式（玻璃材质、胶囊按钮、分段控件、底栏、弹层与顶部渐隐）。
- **wloc / LocalDevVPN 定位**：新增 `WlocController.swift` 与 `WlocModeView.swift`；「模拟路线」页加入「本机回放 / VPN 定位」切换；地图页新增 VPN 横幅与绿色定位点；状态栏新增 VPN 标识；点击横幅可直接跳到 VPN 定位页。
- **文案清理**：移除界面、使用协议、权限说明与 README 中的说明性/免责式提示语句，统一为中性功能描述；「单应用定向」目标应用列表改为「全部应用」，并对旧数据做兼容迁移。
- **界面细节**：滚动页顶部加入渐隐遮罩，内容滚动到状态栏下方时自然淡出；演示原型中本次修复了 wloc 路线取点沿折线插值的问题。

---

## 七、说明

与原 App 内声明一致：本应用用于路线规划与演示，请勿用于违反法律法规或平台规则的用途。


## 八、v1.2.0 更新记录

- **按钮统一为浅色清透玻璃**：路线「开始模拟」、步频「开始模拟」、NFC 扫描/模拟、地图传送/保存、路线编辑保存、欢迎页继续等主按钮全部去掉深蓝实心胶囊，改为浅色玻璃 + 蓝色文字；路线页加号、步频预设/模式、路线选择卡、VPN 路线卡也改为浅色选中态。
- **收藏位置显示修复**：预览页首页标注锚点精确定位到坐标（水滴尖端 = 经纬度像素点，误差 < 0.1px）；原生 App 的在 Apple 地图、高德地图、谷歌地图（标准/卫星/混合）下都会显示收藏位置、选点、模拟点与 VPN 定位标注，第三方瓦片地图拖动/缩放后的区域也会回写，不再出现标注缺失或位置不一致。
- **IPA 文件名改为 `shu.ipa`**：Actions 打包步骤与上传产物同步更名，全能签直接导入 `shu.ipa` 签名安装即可。
- **背景改为纸面雾蓝**：去掉原先三处蓝紫光斑，改为低饱和冷白纸面 + 左上极淡水彩雾蓝，与应用图标的浅蓝水彩质感一致，玻璃卡片层次更干净。
- 版本号 1.2.0 (3)。


## 九、v1.2.1 更新记录

- **NFC 会话保活**：`NFCReaderCoordinator` 强引用 `NFCNDEFReaderSession`，避免 `begin()` 返回后会话被释放导致靠近标签无回调；`didInvalidateWithError` 时清理引用。`preview.html` 的「跳转链接 / 应用包名」输入框此前未写入 `state.nfc`，导致「模拟 NFC」「复制」「分享」读不到输入内容，已补上输入绑定。
- **VPN 定位更严谨**：`openLocalDevVPN()` 仅在确实可打开 LocalDevVPN 时才把步骤 1 置为完成，否则保留「打开」按钮可重试；隧道探测限定 LocalDevVPN 默认网段 `10.7.0.0/16`，不再把任意 utun / 个人 VPN 误判为 LocalDevVPN；日志去掉「配对码校验通过」等不实描述。
- **地图页细节**：地图来源选择「百度地图」时只提示并保留当前来源，不再短暂切到空白瓦片；搜索框占位符缩短为「搜索地点」避免窄屏截断；天气初始地名由「北京 · 当前定位」改为「地图中心」；「回到当前位置」先写入选点名称再移动相机，天气地名不再滞后。
- **摇晃检测**：重新开启时清零上一次的检测值，避免沿用旧步频。
- **界面统一**：VPN 定位页头部图标改为浅蓝底 + 蓝色图标（与 NFC 状态卡一致），去掉最后一处深蓝实心块。
- 版本号 1.2.1 (4)；预览页版本号同步。


## 十、v1.3.0 更新记录

- **账号体系（设置 → 账号）**：支持邮箱 / 手机号 + 密码注册与登录；注册需设置密保问题与答案，忘记密码时通过「找回密码 → 查询密保问题」重置；登录后可修改密码、退出登录。密码与密保答案仅以加盐 SHA-256 摘要保存，不保存明文。
- **GitHub 云端存储（设置 → 云端与后台）**：填写仓库所有者 / 仓库名 / 分支 / Personal Access Token（仅存系统钥匙串，需 Contents 读写权限）后，账号自动同步到仓库 `cloud/accounts.json`；新设备登录本机没有的账号时会自动从云端拉取并校验。`cloud/notice.json` 用于作者下发远程提示框。
- **作者远程控制与后台**：在「云端与后台」可查看云端账号列表（脱敏显示、渠道、注册 / 最近登录时间），编辑并发布提示框（标题、内容、启用开关）；客户端启动或回到前台时自动拉取，新公告以液态玻璃弹窗展示一次。后台仅读写你配置的 GitHub 仓库，不包含越权或静默操作。
- **液态玻璃控件全覆盖**：新增 `glassField` / `glassControl` / `GlassSegmented` / `glassSegmentedFrame`；设置页输入框、开关、步进器、分段选择器，路线编辑 / 模拟、VPN 定位、步频滑块、NFC 输入框、坐标输入分段器、顶部提示条、远程提示弹窗与账号 / 后台的全部按钮、输入框、选择器统一使用 `.glassEffect` 与 `GlassEffectContainer`。
- **边界说明**：微信 / QQ 授权登录需要开放平台 AppID、密钥与服务端换取令牌；支付宝支付需要签约商户与服务端验签；两者均未内置，界面上提供入口并如实提示。wloc / VPN 定位仍为流程演示，不修改系统定位，不能用于校园跑或阳光校园跑；相关反作弊校验请遵守平台规则。
- 版本号 1.3.0 (5)。
