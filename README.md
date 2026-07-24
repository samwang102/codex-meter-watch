# Codex Meter for Apple Watch

一个用于快速查看 Codex 额度的 Apple Watch MVP：

- Watch App 按账户实际返回的限额窗口，显示剩余百分比和重置时间。
- iPhone App 负责录入 Mac 中继地址，并通过 WatchConnectivity 同步设置。
- WidgetKit 表盘组件显示当前主要窗口的剩余额度。
- Mac 中继只调用本机 Codex 的只读 `account/rateLimits/read`，不会把 ChatGPT
  登录令牌复制到 iPhone 或 Apple Watch。

## 架构

```text
本机 Codex 登录
      │ app-server（只读额度）
      ▼
Mac relay :8787 ──局域网 + Bearer Token──▶ iPhone / Apple Watch
                                               │
                                               └──▶ 表盘 Widget
```

## 1. 启动 Mac 中继

确认 Mac 上的 Codex 已登录，然后运行：

```bash
python3 relay/codex_meter_relay.py
```

终端会显示一个局域网地址和令牌。第一次运行会把随机令牌保存为
`~/.codex-meter-token`（权限为 `0600`）。可先做一次只读检查：

```bash
python3 relay/codex_meter_relay.py --once
```

## 2. 生成并打开 Xcode 工程

本仓库使用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 保持工程文件可审查：

```bash
brew install xcodegen
cd CodexMeter
xcodegen generate
open CodexMeter.xcodeproj
```

在 Xcode 中完成以下配置：

1. 给三个 Target 选择自己的 Apple Developer Team。
2. 将 `com.example` Bundle ID 前缀改成自己的反向域名。
3. 将两个 entitlements 和 `MeterConstants.appGroup` 中的
   `group.com.example.CodexMeter` 一并改成自己的 App Group，并在 Signing &
   Capabilities 中启用。
4. 选择 iPhone + 配对 Apple Watch 运行。

最终构建和签名需要安装带 watchOS SDK 的完整 Xcode；仅安装 Command Line Tools
无法构建 Apple Watch Target。

## 3. 配置 App

1. iPhone 与 Mac 接入同一局域网。
2. 在 iPhone App 填入中继显示的 `http://电脑名.local:8787` 和令牌；`.local`
   地址可使用系统的本地网络 ATS 例外，优先于数字 IP。
3. 点“测试连接”，成功后点“保存并同步到 Apple Watch”。
4. 打开 Watch App；前台每 60 秒自动更新，也可下拉刷新。不同套餐可能只返回
   一个周窗口，也可能同时返回 5 小时与周窗口，界面会自动命名。
5. 在表盘编辑界面加入 “Codex 额度”组件。系统会按 WidgetKit 时间线刷新，
   打开 App 会主动要求组件重载。

## 安全边界

- 不要把 `8787` 端口直接暴露到公网。
- Bearer Token 保护的是本地中继，不是 OpenAI API Key。
- Apple Watch 只能拿到百分比、重置时间、套餐类型和可选积分余额。
- 个人 ChatGPT/Codex 套餐目前没有公开的“剩余额度”REST API；这个 MVP 依赖本机
  Codex app-server 的实验性协议，Codex 升级后协议可能需要跟着调整。

## 验证

```bash
python3 -m unittest relay/test_relay.py
python3 relay/codex_meter_relay.py --once
```
