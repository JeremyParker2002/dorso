# Dorso：姿势与久坐提醒（个人 Fork）

这是基于 [tldev/dorso](https://github.com/tldev/dorso) 的个人 macOS 版本。原项目使用摄像头或兼容 AirPods 的运动传感器检测姿势，在驼背时模糊屏幕；这个 fork 的 [`feature/sitting-reminder` 分支](https://github.com/JeremyParker2002/dorso/tree/feature/sitting-reminder)在保留原有功能的基础上，增加了**久坐提醒、休息计时和每日在场记录**。默认 `main` 分支仍是上游基础版本。

> **项目状态：**供个人使用的开发版本。尚未制作经过 Developer ID 签名和公证的安装包，也未完成完整的实机验收。上游 Dorso 的 App Store、Homebrew 和 Release 下载不包含这里新增的久坐功能。

This is a personal fork of [Dorso](https://github.com/tldev/dorso) with camera-based sitting reminders, break tracking, and a readable daily presence history. It is currently a local development build, not an official release.

## 这个 fork 增加了什么

- **有效在场计时：**仅在摄像头跟踪可用且稳定识别到人体或人脸时累计。识别中断、离开、锁屏或暂停跟踪时停止累计；默认累计 45 分钟后提醒。
- **休息提醒：**弹出面板、可选提示音，以及可选的到期屏幕模糊。可开始休息或延迟 5／10 分钟；休息面板显示建议 5 分钟倒计时。
- **离座处理：**短暂离开只暂停本轮计时，返回后继续。到期提醒后未点“开始休息”而连续确认离开满 5 分钟，可自动记一次休息。手动休息可结束；符合稳定离开和返回条件时也可自动结束。摄像头无法确认是否本人或是否真的坐下。
- **每日记录：**查看有效在场的时段与累计时长、确认离开和休息时间、姿势提醒次数、屏幕开始模糊次数，以及今日首段可确认的开始时间。旧数据没有时间段时不会反推开始时刻。
- **昨日回顾：**每天早晨第一次弹出久坐提醒时，显示昨日累计在场、最长连续记录和提醒次数，并建议今天在提醒后起身活动约 5 分钟。

原有姿势检测、屏幕模糊、菜单栏控制、多显示器支持和 AirPods 跟踪代码保留。**久坐计时目前只在摄像头模式工作**；AirPods 模式无法判断是否在电脑前，会暂停久坐计时。具体操作、规则和未完成的验收见[久坐提醒使用与验收记录](https://github.com/JeremyParker2002/dorso/blob/feature/sitting-reminder/docs/SITTING_REMINDER.md)。

## 使用边界

摄像头识别的是画面中的人体或人脸，不能证明识别到的是使用者，也不能证明人在座位上或姿势正确。因此“在场时间”是估计的**在电脑前时间**，不是精确坐姿或健康诊断。遮挡、逆光、其他人进入画面或摄像头中断都可能造成误判。

摄像头画面只在本机内存中处理，不保存或上传。久坐统计和设置保存在 `~/Library/Application Support/Dorso/sitting.json`；删除应用本身不会自动删除这份本地数据。更多说明见[隐私说明](https://github.com/JeremyParker2002/dorso/blob/feature/sitting-reminder/PRIVACY.md)。

## 从源码构建个人版

需要 macOS 13 或更新版本、Xcode 或 Xcode Command Line Tools。以下命令构建供本机测试的应用：

```bash
git clone https://github.com/JeremyParker2002/dorso.git
cd dorso
git switch feature/sitting-reminder
DORSO_BUILD_DIR=/tmp/dorso-dev-build ./build.sh --dev
open /tmp/dorso-dev-build/Dorso.app
```

开发包使用本地 ad hoc 签名，Bundle ID 为 `com.jeremyparker2002.dorso`，不包含上游的自动更新组件。它没有经过 Developer ID 签名、公证或 App Sandbox 验证；系统通知在当前临时签名下也未通过实机授权测试。请勿将此构建视为已发布的安装包。

项目测试可运行 `swift test`。本 fork 的功能与实现约定见 [AGENTS.md](https://github.com/JeremyParker2002/dorso/blob/feature/sitting-reminder/AGENTS.md) 和[模块接口](https://github.com/JeremyParker2002/dorso/blob/feature/sitting-reminder/docs/SITTING_REMINDER_INTERFACE.md)。

## 与上游的关系

此仓库是个人 fork，新增的久坐功能不代表上游 Dorso 的官方计划、质量保证或支持承诺。原项目、原有功能和历史版本说明请见 [tldev/dorso](https://github.com/tldev/dorso)；本 fork 的改动见 [CHANGELOG.md](https://github.com/JeremyParker2002/dorso/blob/feature/sitting-reminder/CHANGELOG.md)。本项目沿用 [MIT License](LICENSE)。
