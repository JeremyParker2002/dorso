# 久坐提醒 V1 接口约定

共享数据类型已冻结在 Sources/Core/SittingModels.swift。各 Agent 不修改该文件，也不修改其他 Agent 负责的文件。

## Agent A：计时核心

新增 Sources/Core/SittingFeature.swift。提供 SittingFeature.State(snapshot: SittingSnapshot)、Action、Effect、静态 reduce(state:action:) -> [Effect]、SittingDisplayState 只读投影。所有可能结算时间的 Action 携带 SittingTime。Action 覆盖上下文、在场、tick、开始休息、结束休息、延迟、关闭提醒、设置变更。Effect 覆盖持久化、界面刷新、提醒显示/隐藏、系统通知投递/撤销、声音。SittingSnapshot.isResting 保存休息暂停状态；reminderAnnounced 记录当前待提醒轮次是否已向用户发出提醒，避免应用重启后重复投递；lastCreditedAt 保存最后有效在场时间，用于长时间停止后的本轮重置。旧版 sitting.json 缺少这些字段时仍可读取。

只有 present 且 context.canCount 且 settings.isEnabled 时累计。单调时钟值不持久化；恢复后从首次有效观察重新开始。unknown/away 暂停。持续观察到 away 达到 `settings.longAwayResetInterval`，或最后有效在场距恢复识别达到此时长时重置本轮；默认 10 分钟，可在设置页调整为 1–180 分钟。不增加主动休息次数，每日统计保留。延迟仅消耗有效在场时间。提醒面板关闭或用户短暂离开时保留待提醒状态。

## Agent B：存储

新增 Sources/Settings/SittingStore.swift。提供 init(fileURL: URL? = nil)、load() throws -> SittingSnapshot、save(_ snapshot: SittingSnapshot) throws。原子写入 Application Support/Dorso/sitting.json。文件不存在时返回默认值，损坏、异常数值或无法读取时抛错且不覆盖原文件；不改现有 Analytics 文件。

## Agent C：界面

独占 Sources/UI/MenuBar.swift、久坐设置界面文件与 Sources/UI/SittingReminderWindow.swift。MenuBarManager 增加 updateSittingStatus(_ status: SittingDisplayState) 及开关、开始或结束休息、延迟、修改间隔回调。SittingReminderWindowController 提供开始休息与延迟回调、show/hide。使用本地 UserNotifications；提示音可关闭。主 Agent 独占所有 AppDelegate 文件。

## 主 Agent

负责摄像头在场事件、AppDelegate 接入、锁屏/休眠事件和个人 fork 的 Bundle ID/更新配置。画面只在内存处理，不保存、不上传。
