# 久坐提醒模块接口

## 计时与状态

`Sources/Core/SittingFeature.swift` 是独立状态机。`reduce(state:action:)` 接收带 `SittingTime` 的上下文、在场、定时、休息、延迟、设置和事件动作，返回保存、刷新界面、面板、通知与声音等效果。`Sources/Core/SittingModels.swift` 定义设置、快照、每日统计和界面只读状态。

仅在功能开启、摄像头上下文可计时且连续识别为 `present` 时累计有效在场时间。`unknown` 和 `away` 暂停；短暂离开后保留本轮累计。已显示到期提醒且未点击开始休息时，连续确认离开满 5 分钟才记一次自动休息。休息模式下，手动结束不足 1 分钟不记休息；自动结束需要先确认离开至少 1 分钟，再在常用位置稳定识别到有人 60 秒。位置和人体识别都不能证明身份或真实坐姿。

## 摄像头与应用接入

`Sources/Detectors/CameraPostureDetector.swift` 从摄像头帧生成姿势与在场观察；`PresenceDetector.swift` 将观察稳定化为 `present`、`unknown`、`away`。`Sources/AppDelegate/AppDelegate+Sitting.swift` 负责上下文、定时器、状态机效果和持久化。坐姿提醒不替代原有的 `TrackingFeature` 与姿势警告。

摄像头帧只在内存中处理。处理频率由检测档位决定：均衡档 4 帧/秒，性能档 2 帧/秒；姿势不对时最多提高到 4 帧/秒。灵敏档保持 10 帧/秒。修改频率后须复测离座、返回、姿势警告和 CPU；构建成功不等于性能或识别验收通过。

## 存储与界面

`Sources/Settings/SittingStore.swift` 在 `~/Library/Application Support/Dorso/sitting.json` 原子保存快照；损坏或异常数据会报错并暂停久坐提醒，不覆盖原文件。`reminderAnnounced` 防止重启后重复投递，`lastCreditedAt` 用于长时间中断后的重置。旧快照缺少新增字段仍可读取；历史累计不能反推开始时间或事件次数。

`Sources/UI/MenuBar.swift` 和 `Sources/UI/Settings/SettingsView+Sitting.swift` 展示当前轮次及今日统计；`Sources/UI/SittingReminderWindow.swift` 展示到期、休息及返回面板；`Sources/UI/SittingHistoryView.swift` 展示按日合并的时段与明细。姿势提醒次数与屏幕开始模糊次数分别计数，模糊可能由姿势、离开或久坐提醒触发。
