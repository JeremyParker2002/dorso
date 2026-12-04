# 久坐提醒产品的离开判定对比

2026-11-18 查阅产品维护者的说明与代码。不同产品检测的是不同信号，数值不能直接等同于“人离开座位”。

| 产品 | 离开或闲置后的规则 | 默认值与可调性 |
| --- | --- | --- |
| Stretchly | 用电脑闲置时间识别自然休息；闲置后暂停休息提醒，返回活动时恢复。 | 默认闲置 5 分钟；可修改 `naturalBreaksInactivityResetTime`。[说明](https://github.com/hovancik/stretchly/blob/trunk/README.md#default-behavior)、[默认配置](https://github.com/hovancik/stretchly/blob/trunk/app/utils/defaultSettings.js) |
| BreakTimer | 可选 Smart Breaks：检测到足够长的电脑闲置后，把它当作一次休息并重置下次提醒倒计时。 | 默认启用，阈值 5 分钟，设置界面可调整，也可选择是否通知。[说明](https://github.com/tom-james-watson/breaktimer-app/blob/master/README.md)、[默认配置](https://github.com/tom-james-watson/breaktimer-app/blob/master/app/types/settings.ts)、[设置界面](https://github.com/tom-james-watson/breaktimer-app/blob/master/app/renderer/components/settings/smart-breaks-card.tsx) |
| Workrave | 计时器支持设置闲置多久后自动重置。 | 代码明确支持可配置的 `reset_time`；此次未核实其当前产品默认值。[计时器实现](https://github.com/rcaelers/workrave/blob/main/libs/core/src/Timer.cc) |

Dorso 使用摄像头对人体或人脸的在场估计；上述产品主要依据电脑输入闲置。用户可能在座位上阅读而没有输入，也可能离开座位但画面中有别人，因此两种信号各有误判。Dorso 的选择是：识别中断后暂停计时；达到可配置的离开时长才重置本轮；休息中连续确认离开至少 1 分钟后返回，另按用户选择自动结束休息。用户当前将重置阈值设为 10 分钟。
