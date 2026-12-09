# Dorso 个人 Fork：隐私说明

更新日期：2026-12-09。本说明针对本仓库的 `feature/sitting-reminder` 个人开发版本；[上游 Dorso](https://github.com/tldev/dorso) 的正式发行版应以其自身说明为准。

## 摄像头与 AirPods

- 摄像头帧在 Mac 本机内存中由 Apple Vision 处理，用于姿势与在场估计；本功能不保存照片或视频，也不上传画面。
- 兼容 AirPods 的运动数据用于原有姿势检测；此 fork 的久坐计时不使用 AirPods 判断在场。
- 人体或人脸识别不能确认身份、是否坐在座位上或真实坐姿。

## 本地数据

- 久坐设置、每日有效在场时长与时间段、确认离开和休息记录、姿势提醒及屏幕开始模糊的次数保存在 `~/Library/Application Support/Dorso/sitting.json`。
- 原有姿势设置和统计也保存在本机。应用不会为久坐功能创建在线账户或向远端服务上传这些记录。
- 久坐数据目录和文件分别设置为仅当前 macOS 账户可访问的权限；同一账户运行的其他程序仍可能读取。此开发包没有启用 App Sandbox。
- 删除 `.app` 不会自动清除本地记录。如需删除久坐记录，可在退出 Dorso 后自行删除上述 `sitting.json`；这样会丢失已保存的久坐统计和设置。

## 网络与发布状态

个人构建不包含上游的 Sparkle 自动更新组件，也未配置本 fork 的在线同步服务。一次运行时的网络抽查不能证明任何环境下都绝不会连接网络。本版本使用 ad hoc 本地签名，尚未通过 Developer ID 签名、公证或完整实机验收。

如需反馈本 fork 的隐私问题，请在[此仓库的 Issues](https://github.com/JeremyParker2002/dorso/issues)提出；上游问题请联系上游项目。
