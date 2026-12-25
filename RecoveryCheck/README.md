# 恢复力（RecoveryCheck）

读取 iPhone 健康 App（Apple Watch Series 8 写入）的数据，每天对比你自己的 28 天基线，给出一句话结论：**今天能不能练、要不要减量、还是该休息**。

- 只读取，不写入健康数据
- 打开 App 才算，不跑后台，不发通知
- 分数只是参考，不是医疗建议

## 它读哪些数据

| 指标 | 用途 | 来源 |
|---|---|---|
| 睡眠（核心/深睡/REM 合计） | 权重 25% | 手表睡眠记录 |
| HRV（SDNN 日均） | 权重 30% | 手表 |
| 静息心率（日均） | 权重 25% | 手表 |
| 呼吸频率（日均） | 权重 8% | 手表睡眠时 |
| 手腕温度（夜间） | 权重 7% | 手表（S8 支持） |
| 血氧（夜间平均） | 权重 5% | 手表（S8 支持） |
| 最大摄氧量 | 只显示，不计分 | 手表/iPhone |
| 锻炼分钟数 | 只用于“近 7 天训练量”提示 | 手表/iPhone |

## 评分逻辑（`Sources/ReadinessCalculator.swift`）

1. 取“昨晚的睡眠 + 昨天的心率/HRV/呼吸/体温/血氧”作为当天状态；基线 = 之前 28 天同一指标的个人均值与标准差。**不跟别人比，只跟自己的基线比。**
2. 每项换算成 0~1 的分：偏离基线越多，分越低。
3. 加权平均 ×100 得到恢复分：**≥70 可以正常练；45~69 降强度/改有氧；<45 建议休息**。
4. 单点否决：睡不足 5 小时，或 HRV 低于基线 30% 以上，即使总分够 70 也降级为“降强度”。
5. 附带一句近 7 天训练量和平时（28 天均值）对比。

想改权重、阈值，直接改 `ReadinessCalculator.compute` 里的 `weight` 和 `if score >= 70` 那几行。

## 目录结构

```
RecoveryCheck/
├─ project.yml                 # XcodeGen 工程描述（不用手写 .xcodeproj）
├─ Sources/
│  ├─ RecoveryCheckApp.swift   # 入口
│  ├─ Models.swift             # 数据结构
│  ├─ HealthStore.swift        # HealthKit 授权 + 查询
│  ├─ ReadinessCalculator.swift# 评分算法
│  ├─ ContentView.swift        # 界面
│  └─ Assets.xcassets          # App 图标
├─ Support/
│  ├─ Info.plist               # 健康权限说明等
│  └─ RecoveryCheck.entitlements  # HealthKit 能力声明
└─ .github/workflows/build.yml # GitHub Actions：无 Mac 云构建 ipa
```

## 一、云构建出 ipa（不需要 Mac）

1. 在 GitHub 新建一个仓库（比如 `recovery-check`，私有公开都行）。
2. 把本文件夹里的**全部内容**推上去（注意 `.github` 目录要一起推）：

   ```bash
   cd RecoveryCheck
   git init
   git add -A
   git commit -m "init"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/recovery-check.git
   git push -u origin main
   ```

3. 打开仓库的 **Actions** → 左侧选 “Build IPA” → **Run workflow**（push 之后也会自动跑）。
4. 等 3~6 分钟变绿，点进这次运行，页面底部 **Artifacts** 下载 `RecoveryCheck-ipa.zip`，解压出 `RecoveryCheck.ipa`。

> 改 Bundle ID：编辑 `project.yml` 里 `PRODUCT_BUNDLE_IDENTIFIER: com.example.recoverycheck`，换成你自己的唯一标识（如 `com.你的名字.recoverycheck`），再 push 一次即可。Bundle ID 冲突是免费签名最常见的一个坑。

## 二、Windows 上用免费 Apple ID 装机（Sideloadly）

准备工作：Windows 装 [Sideloadly](https://sideloadly.io/)，装一下 iTunes（只为 USB 驱动；装不上就用爱思助手装驱动）。iPhone 用数据线连电脑，弹“信任此电脑”点信任。

1. **iPhone 先开开发者模式**：设置 → 隐私与安全性 → 滑到底 → 开发者模式 → 打开 → 重启。*（如果这里没有“开发者模式”这一项，先连着电脑用 Sideloadly 装一次，失败后它就会出现）*
2. 打开 Sideloadly，把 `RecoveryCheck.ipa` 拖进去，Apple account 填你的 Apple ID，点 **Start**。
3. 会弹 Apple 双重认证：手机上是“允许”，电脑上填 6 位验证码。
4. 装完：设置 → 通用 → VPN 与设备管理 → 点你的 Apple ID → **信任**。
5. 回到桌面打开「恢复力」，弹出健康授权页 → 把列出的项目全部打开 → 允许。

## 三、免费签名的三个注意点

- **7 天过期**：到期前用 Sideloadly 重新装一次同一份 ipa 就行（数据不丢）。Sideloadly 有自动续签（Auto Refresh）可以在后台帮你续，但电脑得开着。
- **最多同时装 3 个自签 App**。
- **HealthKit 权限**：免费 Apple ID 的 Personal Team 是支持 HealthKit 的（Apple 官方能力表里有），本工程已把 HealthKit entitlement 写进了签名里。
  - 如果打开 App 后**不弹健康授权页**，或者一启动就闪退（日志有 `Missing com.apple.developer.healthkit`），说明 Sideloadly 生成的描述文件没把 HealthKit 能力带上——免费账号 + 无 Mac 的已知坑。
  - 兜底方案 A：花 99 美元/年开开发者账号，再用 Sideloadly 签同一份 ipa（有效期变 1 年，HealthKit 正常）。
  - 兜底方案 B：不动 HealthKit，改为「快捷指令每天把健康数据写成 JSON → App 读文件」，App 侧不需要任何 entitlement，免费签名 100% 能用（要改代码，可以再找我）。
- 只用自己的 Apple ID 签名，不要用第三方卖的“企业证书”，掉签后要重装，也不安全。

## 四、已知边界

- 数据来自健康 App：手表没戴那晚没睡眠数据，对应项目自动跳过，不会让整张卡报错。
- 手腕温度/血氧在“只戴表睡觉”的夜晚才有值；没有时自动不计权。
- 首次打开如果显示“数据不足”：先在「健康」App 里确认有睡眠、心率记录，并检查 设置 → 健康 → 数据访问权限与设备 → 恢复力。
- 算法是 4 个核心指标（HRV、静息心率、睡眠、呼吸频率）为主 + 2 个辅助指标（手腕温度、血氧）的启发式打分，不是体能/医学模型，身体本身的感觉永远优先。