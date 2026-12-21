# 新氧豌豆手机端对话卡片

Android 用 Jetpack Compose，iOS 用 SwiftUI。两端只解释 A2UI 1.0 的移动端组件目录 `urn:iyoung:cards:1`。模型可以使用普通 Markdown，也可以在一段简短说明之后输出一段 `a2ui` 围栏。需要精确输出的代码、配置和普通闲聊应继续使用原来的文本格式。

## 怎样体验

- 「帮我安排一次半小时的产品周会，用多选卡列出周一到周三的三个候选时段。」
- 「用确认卡让我决定是否起草邀请。先别发送。」
- 「用进度卡显示周报的三个步骤，数据汇总和来源核对已完成，摘要还没写。」
- 「请用数据卡比较本周新增客户。自然搜索 62 人，推荐 38 人，其他 20 人。」
- 登录同一企业账号，打开已同步的带附件回复，点文件查看和另存。

比较多项方案时优先用 Markdown 表格，用户可以点行查看详情或引用追问。安排会议时先用 Choice 提供候选时段，选定后再确认。

能否自动产生卡片取决于模型是否遵循输出约定。应用不会把文本里的链接、文件名和任务描述当作可执行指令。进度显示依据收到的事件，不会用定时器模拟进度。

## 消息格式

以下完整回复可用于同时验证进度和数据。实际发送给模型时，使用一层代码围栏。

````text
本周新增客户主要来自自然搜索。

```a2ui
[{"version":"1.0","createSurface":{"surfaceId":"report","catalogId":"urn:iyoung:cards:1"}},{"version":"1.0","updateComponents":{"surfaceId":"report","components":[{"id":"root","component":"Column","children":["progress","data"]},{"id":"progress","component":"Progress","title":"周报整理进度","steps":["汇总本周数据","核对渠道来源","撰写周报摘要"],"completed":1},{"id":"data","component":"Data","title":"本周新增客户","summary":"按来源统计，共 120 人。","unit":" 人","rows":[{"label":"自然搜索","value":62},{"label":"好友推荐","value":38},{"label":"其他渠道","value":20}]}]}},
{"version":"1.0","updateDataModel":{"surfaceId":"report","path":"/progress/completed","value":2}}]
```
````

[两端联调共用的 JSON 示例](../app/src/androidTest/assets/a2ui/examples.json)包含五个独立组件和一个组合示例。客户端将第一个事件识别为 `createSurface`，第二个识别为 `updateComponents`。各事件的 `surfaceId` 必须一致。单卡的 `id` 为 `root`。组合时用 `Column` 作根，`children` 按数组顺序列出紧随其后的子组件 ID。ID 仅支持 1 到 64 位 ASCII 字母、数字、下划线和短横线。

| 组件 | 主要字段 | 行为 |
| --- | --- | --- |
| Choice | `options`、可选 `multiple` | 从 2 至 8 个不同的文字选项中单选或多选 |
| Confirmation | `title`、可选 `summary` | 只提供取消和确认两种回复。按发送后作为普通消息提交，原有敏感操作审批仍须单独进行 |
| Progress | `steps`、`completed` | 1 至 10 步，已完成数量为 0 到总步数间的整数 |
| Data | `rows`、可选 `unit` | 1 至 10 个含 `label` 和 `value` 的数据项，条长对应绝对值，负值用警示色并保留负号 |
| Weather | `temperature`、`low`、`high`、`unit` | 标题注明地点和日期，摘要描述天气。三个温度都需是 −200 到 200 之间的数字，最低温不高于最高温，单位为 °C 或 °F。仅展示已有数据，客户端不会自行查询天气 |
| Delivery | `title`、可选 `summary` | 文件来源仅限该条消息实际携带的附件。无附件时不可下载。带文件的普通助手消息也可使用原生交付卡 |

每张卡都需要标题。最多五张卡，只允许一个决策和一个交付组件。可追加最多 10 个 `updateDataModel` 事件，路径仅限 `/<进度组件 ID>/completed`，数值不可倒退。流式阶段只应用已经完整接收的进度更新。格式错误、超出长度限制、未知组件和额外动作会退回文本显示。

## 回放和同步

现有历史接口通过 `assistant.text` 保存完整围栏，文件仍走企业原件接口，不增加隐含的工具调用或设备路径。用户点击发送后，下一条用户消息包含标题和按选项顺序排列的勾选行。回放时两端仅按紧邻、内容完全匹配的答复还原选中状态。尚未发送的勾选不会同步。旧卡片和 Android 云端历史预览只读，活跃对话最后一条助手回复可以作答。已有草稿或正在生成时不能借卡片发送。

桌面端已有的 `urn:soyoung:wandot:choices:1` 使用工具元数据和私有选项，移动端目录是独立的。旧客户端可能显示原始围栏。此功能不要求数据库迁移。

## 验证

在项目根目录执行 `./ios/Testing/test-simulator.sh` 跑 iOS 本地联调，或者使用 `HIYOUNG_APPEARANCE=dark` 验证深色模式。Android 对应 `MobileSurfaceTest` 和 `MobileCardDeviceTest`。设备测试用临时会话和模拟动作，iOS 联调服务只使用回环地址。
