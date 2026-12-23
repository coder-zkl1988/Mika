# 新氧豌豆手机与桌面端协作方案审阅意见

2026-12-22 · 审阅意见稿 · 产品、Android、iOS、YoungHarness 桌面端、Young Admin 和测试团队

**审阅对象**：[新氧豌豆手机与桌面端协作技术实现方案](./2026-12-22-phone-desktop-collaboration.md)

**源码核查基线**：Mika d8a9c302a、young-harness a111ba975f2、young-admin 902fe5e0e4（原方案文首记录的 young-admin 基线 a1e1667dec 已落后 1 个提交）。跨仓路径从各自仓库根目录起算；Mika 仓内文件附相对链接。

本文记录针对上述协作方案的三端源码交叉审阅结论，聚焦真实实现冲突、遗漏的底座复用与改造范围错配，供产品拍板和主方案定稿前对照修订。本文不修改业务代码，也不直接替代主方案正文。

## 总体结论与保留项

**大方向成立，但原方案目前还不能直接交给三端拆解排期。** 核查源码后共识别出 12 项需要完善的问题：5 项 P0 级源码冲突或结构性缺口、5 项 P1 级底座漏复用与过度设计、2 项 P2 级体验与契约细节。

建议完整保留原方案的以下设计决策：

- 明确暂缓重造 Skydive，聚焦“设备级任务委派 + 统一原对话卡片 + 按需任务画面”。
- 三条核心不变量（执行自主、交互随源、本机兜底）及第 8.1 节的手机独立执行无退化回归门槛。
- 手机端优先复用现有 `Interaction`、`RunInbox` 与 askId，尽量不侵入 `AgentLoop` 主循环。
- 区分任务访问权、动作执行权与卡片回答权，坚持用户手势授权、禁止模型自批。

## 审阅问题总览

| 编号 | 优先级 | 对应原方案 | 核心问题 | 涉及端 | 建议处理 |
| --- | --- | --- | --- | --- | --- |
| R01 | P0 | 第 2.1.1、3.4 节，C03-B | 跨设备审批与现有审批规则错位（安全反转 + P0 空转） | Android、桌面、产品 | 拍板调整可信桌面策略，或将 C03-B 降为 P1 |
| R02 | P0 | 第 1、2、2.1.1 节，C01/C02 | “日常不进我的设备”与连接生命周期及 taskAccess 归零冲突 | Android、桌面 | 桌面连接抽离为主进程常驻；明确重连后 taskAccess 策略 |
| R03 | P0 | 第 3.4 节，C03-C | “1 秒静默合并转交”在 WebRTC 与云端中转下物理不可达 | Android、桌面、后端 | 分通道设计提示送达，云端改心跳捎带或长轮询并放宽窗口 |
| R04 | P0 | 第 2.3 节，C03-C | 手机端隐藏确认与追问卡片漏列 5 处真实入口 | Android | 统一收口到单一任务级展示判定状态 |
| R05 | P0 | 第 2.3 节，A23 | “多电脑同时派单”与现有单会话连接架构矛盾 | Android、iOS、桌面 | 首版明确单手机单电脑并修订 A23，或单列多会话重构 |
| R06 | P1 | 第 2、3.2、3.4 节 | 漏复用 young-harness 既有豌豆协作底座 | 桌面 | 复用 packages/interaction/ 与 packages/client/ui-wandou/ |
| R07 | P1 | 第 2.1、3.2 节 | 桌面端跨进程事件回传链路留白 | 桌面 | 明确协调器所在进程与 Electron 到 Harness 推送通道 |
| R08 | P1 | 第 3.4 节，C03-B/C03-C | 交互权协议在 P0 过度设计，且修改重审与屏幕模型冲突 | Android、桌面 | 续租并入心跳并收敛路径；修改重审移入 P1 并回主循环 |
| R09 | P1 | 第 2、3.3、3.4 节 | young-admin 白名单定位纠偏及手机锁屏高频场景缺失 | 后端、Android、桌面 | 修正路径白名单归属；补充 waiting_unlock 卡片态 |
| R10 | P1 | 第 7、8 节 | iOS 真实能力差距未在 P0 验收门槛中显式切割 | iOS、测试 | 区分 Android 完整能力与 iOS 首版基础闭环 |
| R11 | P2 | 第 3.4 节 | 原对话卡片操作可能触发重复 OS 模态弹窗 | 桌面 | 卡片手势即授权，不再二次弹出系统确认框 |
| R12 | P2 | 第 2.1.2、3.1 节 | 能力协商与来源引用缺少向下兼容字段放置契约 | Android、桌面 | 协商进 desk.access，绑定引用放 desk.request 外层信封 |

---

## 一、P0 级结构性缺口

### R01：审批卡片与 Mika 现有审批规则错位（安全反转 + P0 空转）

**源码依据**：

- [Approval.kt](../../../core/src/main/kotlin/com/wangzan101/mika/core/action/Approval.kt#L66-L77)：`ApprovalPolicy.decide` 对非机主任务（即桌面派单的 `RunOrigin.Mcp`）在第 71 行仅拦截工具显式声明要问的动作（ask 不为空）以及 `ActionRisk.Irreversible`；其余风险等级直接放行（Allow）。
- [RiskJudge.kt](../../../core/src/main/kotlin/com/wangzan101/mika/core/action/RiskJudge.kt#L29-L46)：屏幕上命中的 send（发微信等消息）和 submit 被归为 `ActionRisk.External` 且 payment 为 false（第 32、42 行）。
- [RequestConfirmation.kt](../../../core/src/main/kotlin/com/wangzan101/mika/core/general/RequestConfirmation.kt#L66-L68) 与 [ConfirmDecision.kt](../../../core/src/main/kotlin/com/wangzan101/mika/core/action/ConfirmDecision.kt#L125)：屏幕侧发起确认目前只覆盖花钱动作；不花钱的发送、提交不会进入确认流程。
- [UserExchange.kt](../../../core/src/main/kotlin/com/wangzan101/mika/core/agent/UserExchange.kt#L238-L244)：付款及少数声明了 ask 的动作（拨号、清空或卸载应用、保存媒体文件等），对非机主来源会在进入等待之前直接拒绝（Deny），不会调用 publish 生成等待卡片。

**问题分析**：

1. **安全反转（原稿误判现状）**：当前桌面派单让手机“给张三发微信”，手机端实际既不会拒绝、也不会弹出确认卡，而是直接放行发送。这与原方案“当前 MCP 会拒绝发送或不可逆动作”的隐含前提相反。
2. **P0 空转（方案自相矛盾）**：当前真正会进入 `WaitingConfirmation` 的动作（花钱下单与声明 ask 的少数工具操作）在 `RunOrigin.Mcp` 下全部被直接拒绝。原稿末次修订保留 `RunOrigin.Mcp` 不变、并将生产审批白名单保持为空、仅用合成等待验证，导致列为 **P0 的 C03-B**（多条新增审批接口及修改重审流程）上线后在真实场景中几乎不会被触发。

**建议修订**：明确二选一，避免带空壳排期：

- **选项 A（首版先做追问闭环）**：将 C03-B（单步审批与修改重审）降级为 P1，P0 聚焦 `WaitingInput`（普通追问与选择题卡片）及原对话续办的完整落地；同步在安全说明中如实标注当前 `ActionRisk.External` 在 MCP 下的放行现状，避免团队误以为已默认拦截发消息。
- **选项 B（首版真实开启受限桌面审批）**：明确写出针对可信桌面来源的 `ApprovalPolicy` 变更（例如：对 `ActionRisk.External` 改为 Ask，并按白名单允许指定声明 ask 的动作经可信桌面确认；付款、删除、卸载仍保留拒绝或仅手机处理），补齐执行前核验与独立安全评审。

---

### R02：“日常不进我的设备”漏掉连接生命周期解耦与 taskAccess 状态

**源码依据**：

- young-harness 的 apps/desktop/src/main.ts（第 1428～1469 行）与 apps/desktop/src/phone-window.ts（第 57～92 行）：PhoneLink、PhoneAgent 与 PhoneTrust 全部绑定在“我的设备”面板 PhoneSurface 上，只有在用户打开设备面板触发 createDevice() 后才会启动局域网广播、免码重连和云端设备列表刷新。
- young-harness 的 apps/desktop/src/phone-link.ts（第 59 行）：WebRTC 信令与数据通道组件依赖 PhoneSurface 的渲染进程转发。
- [DeviceLink.kt](../../../app/src/main/java/com/wangzan101/mika/device/DeviceLink.kt#L60-L68) 与第 346 行：手机端 taskAccess 是纯内存布尔值，每次断开或进程重启都会重置为 false；[TrustedDesktop.kt](../../../app/src/main/java/com/wangzan101/mika/device/TrustedDesktop.kt) 目前只保存免码重连凭据，不持久化任务授权。

**问题分析**：

- 若不解耦连接层，用户在重启桌面端后直接打开豌豆主对话派单，主进程里根本没有活跃的设备连接或已注册手机，必须先手动点进“我的设备”。
- 即使可信电脑完成免码重连，用户仍需拿起手机手动重新打开“允许这台电脑执行手机任务”，与“正常情况下无需拿起手机”的产品预期冲突。

**建议修订**：

- 在 C01/C02 中明确：将 PhoneLink 与 PhoneAgent 从 PhoneSurface 抽离为桌面主进程常驻后台管理器（同步明确后台 WebRTC 宿主承载方式），PhoneSurface 降级为管理与排查视图。
- 明确已信任电脑重连后的 taskAccess 产品策略：是按可信设备持久化记住（同时保留随时撤销入口），还是每次重连必须回手机重新开启；若选择记住，需同步设计凭据撤权、换号和企业策略变更时的清理规则。

---

### R03：“1 秒静默合并转交”在 WebRTC 和企业云端中转下物理不可达

**源码依据**：

- 局域网 LAN：[DeviceLink.kt](../../../app/src/main/java/com/wangzan101/mika/device/DeviceLink.kt#L330-L334) 可通过现有 WebSocket 长连接主动发送 wandot.task.v1 提示。
- WebRTC 点对点：[DevicePeer.kt](../../../app/src/main/java/com/wangzan101/mika/device/DevicePeer.kt#L45-L50) 目前仅在收到桌面 data 帧后调用 sendPeer(reply) 被动应答，没有手机主动发帧接口。
- 企业云端中转：young-admin 的 src/backend/bisheng/dsh/api/endpoints/mobile.py（第 226～283 行）与 young-harness 的 apps/desktop/src/phone-link.ts（第 446～473 行）是纯“桌面 HTTP POST rpc → 手机返回响应”模型，不存在手机到桌面的主动推送通道。桌面 tick() 默认约每 2 秒轮询一次 check，且 [DeviceProtocol.kt](../../../app/src/main/java/com/wangzan101/mika/device/DeviceProtocol.kt#L48-L50) 的 check 回包不携带等待提示。
- [RemoteTaskApi.kt](../../../core/src/main/kotlin/com/wangzan101/mika/core/remote/RemoteTaskApi.kt#L141-L148)：Android 远程接口已实现 /tasks/{id}/wait 长轮询端点，但桌面尚未接入，[DeviceTasks.kt](../../../app/src/main/java/com/wangzan101/mika/device/DeviceTasks.kt#L11-L12) 的白名单也未放行该路径。

**问题分析**：在 WebRTC 与云端中转场景下，原方案要求的“1 秒内完成提示送达、原界面渲染与回执确认，否则回退手机弹窗”几乎必然超时失败，导致跨网场景退化为频繁在手机端弹出提示。

**建议修订**：按通道拆解提示机制与时限预算：

- **局域网 LAN**：复用主动推送通道发送轻量待处理提示，保留短静默窗口。
- **WebRTC 点对点**：在 [DevicePeer.kt](../../../app/src/main/java/com/wangzan101/mika/device/DevicePeer.kt) 与桌面 phone-link.ts 补齐手机主动发帧与帧类型白名单。
- **企业云端中转**：在 check 心跳回包中捎带待处理交互摘要，并在有活跃任务时适当缩短查询间隔，或评估受控放行 /tasks/{id}/wait 长轮询；同时实测并放宽云端首帧静默窗口，不强行复用 LAN 的 1 秒阈值。

---

### R04：手机端隐藏确认与追问卡片的接入点漏列 5 处真实入口

**源码依据**：原方案第 2.3 节仅列出 [ChatReduce.kt](../../../app/src/main/java/com/wangzan101/mika/chat/ui/ChatReduce.kt)、[TaskNotifications.kt](../../../app/src/main/java/com/wangzan101/mika/task/TaskNotifications.kt) 和 [ConfirmationNotifier.kt](../../../app/src/main/java/com/wangzan101/mika/task/ConfirmationNotifier.kt)。经全局检索 `WaitingInput` 与 `WaitingConfirmation`，至少还遗漏以下 5 处入口：

1. **全局悬浮胶囊与展开卡片**（最显眼，会变橙色并直接弹出问答/确认按钮）：[CapsuleModel.kt](../../../app/src/main/java/com/wangzan101/mika/capsule/CapsuleModel.kt#L412-L413)、[CapsuleCardModel.kt](../../../app/src/main/java/com/wangzan101/mika/capsule/CapsuleCardModel.kt#L179-L186)。
2. **常驻进度通知本身内嵌的回复动作**（独立于 attentionNotification）：[TaskNotifications.kt](../../../app/src/main/java/com/wangzan101/mika/task/TaskNotifications.kt#L102-L105)。
3. **内置浏览器底部自动弹开的半屏提问面板**：[PageAskModel.kt](../../../app/src/main/java/com/wangzan101/mika/browser/PageAskModel.kt#L32-L45)、[BrowserPageAsk.kt](../../../app/src/main/java/com/wangzan101/mika/browser/ui/BrowserPageAsk.kt#L233)。
4. **Android 16 实时更新芯片**：[TaskChip.kt](../../../app/src/main/java/com/wangzan101/mika/task/TaskChip.kt#L18-L19)。
5. **口袋与锁屏触发策略**：[LockTriggerPolicy.kt](../../../app/src/main/java/com/wangzan101/mika/pocket/LockTriggerPolicy.kt#L10)。

**建议修订**：在任务运行状态中收口出单一展示判定（例如“当前等待是否已由桌面接管并抑制本机弹窗”），上述 8 处入口统一消费同一判定结果。隐藏重复弹窗时，仍保留系统要求的前台进度通知、“在本机处理”入口和紧急停止按钮。

---

### R05：“多电脑同时派单（A23）”与现有单会话架构矛盾

**源码依据**：

- [DeviceLink.kt](../../../app/src/main/java/com/wangzan101/mika/device/DeviceLink.kt#L56) 的 session 为单实例；第 239 行在已有会话连接时，对第二台电脑的接入请求直接返回 busy。
- [DeviceLink.swift](../../../ios/HiYoung/Services/DeviceLink.swift) 同样采用单桌面会话模型。

**问题分析**：原方案第 2.3 节和验收用例 A23 要求“电脑 A、B 分别派单并同时在线，A 离线只恢复 A，B 不受影响”，这在当前单会话连接层无法直接成立。

**建议修订**：二选一写清：

- 若首版维持“**单台手机同时只连一台电脑，单台电脑可连多台手机**”，将 A23 修订为：电脑 A 派单后断开 → 电脑 B 连接后无法读取或作答 A 的任务，且手机本地任务与定时任务并行不受干扰。
- 若业务确实要求单手机并发连接多台电脑，必须在 C01 中单独列出 Android/iOS 连接层重构为多会话管理的研发成本与验收范围。

---

## 二、P1 级架构复用与过度设计项

### R06：漏复用 young-harness 既有豌豆协作底座

**源码依据**：

- young-harness 的 packages/interaction/（参见 packages/interaction/README.zh.md）已具备成熟的人机协作平面：ctx.approval（一次性允许/拒绝，默认拒绝且模型不可自批）、ctx.userQuestions（带校验的问题 schema 与应答器）以及 ctx.actionCards（回复下方操作卡片）。
- young-harness 的 packages/client/ui-wandou/src/ 已具备持久任务账本与待办聚合：work.ts 中的 WorkJournal 与 StorageDomain、交付物投影；outbox.ts 中带 checkpointDigest 摘要防篡改、撤销与过期的 Outbox；conversations.ts（第 10～18 行）直接依据会话状态 pendingInteraction.kind（approval / question）驱动侧栏红点与待办列表。

**问题分析**：原方案第 3.2 节倾向于在 Electron 主进程另起炉灶新建事务型本地记录与自定义卡片，容易形成两套互不打通的任务账本、审批流和未读提醒体系。

**建议修订**：将手机子任务建模为豌豆既有 WorkJournal 中的一种执行端类型，追问与授权卡片优先映射进既有 pendingInteraction、user-questions、user-approval 或 action-cards 平面，直接复用侧栏提醒、未读聚合与会话切换提示。

---

### R07：桌面端跨进程通信链路留白

**源码依据**：

- young-harness 的 packages/enterprise/desktop-enterprise/src/index.js（第 179～181 行）与 phone-tasks.js 运行在 Harness 进程，通过回环 HTTP 调用 Electron 主进程 apps/desktop/src/enterprise/credential-broker.ts（第 130～137 行）的 /v1/paired-phone 端点。
- 当前该链路为纯单向请求-响应，没有从 Electron 主进程向 Harness 原会话推送状态变更、待处理交互或续办事件的通道。

**建议修订**：在方案中补一张桌面内部进程边界图，明确二选一：

- **推荐**：协作协调器放在 Harness 豌豆插件进程（直接复用 WorkJournal 与原会话续办），Electron 主进程专注于常驻 PhoneLink 通道代理，并通过 broker 新增受鉴权事件流（如 SSE）向上推送变化提示。
- **备选**：协调器放在 Electron 主进程，则需完整设计主进程与 Harness 会话存储、待办聚合及续办投递的双向协议与重启恢复机制。

---

### R08：交互权协议在 P0 过度设计，且与并发配额及屏幕执行模型冲突

**源码依据**：

- young-harness 的 apps/desktop/src/phone-requests.ts（第 11 行）与 [DeviceLink.kt](../../../app/src/main/java/com/wangzan101/mika/device/DeviceLink.kt#L287) 将全通道在途请求上限硬限制为 4 个。
- 原方案第 3.4 节一次规划了大量新路径，并引入“每 3 秒独立续租一次、最长 10 秒租期、两阶段候选代次提交”。在多任务并行或文件分块传输时，叠加后台轮询极易触发 429，在云端中转下还会放大 young-admin 与 Redis 流量。
- 针对屏幕操作，“修改后重审”并非审批层能原子构造的新请求：当 Agent 停留在第三方 App 发送前界面时，修改接收人或正文需要 Agent 回到输入框清理重打后再重新申报。

**建议修订**：

- **合并续租**：去掉独立的 3 秒续租 RPC，将其合并进现有连接心跳（局域网 WebSocket ping 与约 9 秒失联判定、云端 check 心跳）以及显式的 release/reclaim 事件中。
- **收敛路径**：P0 优先收敛为 claim（含渲染回执）、release、answer 等核心路径；将单步审批与修改重审放入 P1。
- **修正“修改后重审”语义**：明确其本质是返回给 `AgentLoop` 的一种带修改意见的拒绝结果（由模型重新操作界面并发起新一轮等待确认），而不是审批层原地重建确认对象。

---

### R09：young-admin 改造落点纠偏与手机锁屏高频场景缺失

**源码依据**：

- young-admin 的 src/backend/bisheng/dsh/api/endpoints/mobile.py（第 226～256 行）与 src/backend/bisheng/dsh/domain/schemas/mobile.py（第 70～77 行）：云端仅校验 method 与外层 payload 为字典后即透传 wandot.device.v1，**并不拦截或维护内部 desk.request 路径白名单**。
- 真正的路径与帧类型白名单位于手机端 [DeviceTasks.kt](../../../app/src/main/java/com/wangzan101/mika/device/DeviceTasks.kt#L11-L12)、[DevicePeer.kt](../../../app/src/main/java/com/wangzan101/mika/device/DevicePeer.kt#L47) 以及桌面端 apps/desktop/src/phone-link.ts（第 175 行）。

**建议修订**：

- 修正原方案多处“扩展 young-admin 内部消息路径白名单”的表述，将白名单改造职责准确落到 Android、iOS 与桌面端；young-admin 重点关注中转超时、限流、日志脱敏及必要的心跳载荷容量。
- 补充真实高频场景——**手机锁屏/熄屏**：电脑派单时手机通常息屏锁定，未开启自动解锁时任务会进入等待解锁状态（waiting_unlock）。桌面原对话卡片需明确区分“请解锁手机屏幕”与“等待确认/人工接管”，避免用户只看到模糊的“在手机上处理”。

---

### R10：iOS 真实能力差距未在 P0 验收门槛中显式切割

**源码依据**：[DeviceTasks.swift](../../../ios/HiYoung/Services/DeviceTasks.swift#L102-L132) 中 iOS 端并无 `AgentLoop`、`Interaction`、askId、`ConfirmationGate` 或持久回执，当前实现是调用 answerExternal 并从回复文本卡片解析 decision，回答追问时直接重新发起 launch()。

**问题分析**：原方案第 8 节上线门槛要求“P0 的全部适用用例按 Android 和 iPhone 分别记录”，若不提前切割范围，iOS 会因缺少底层机制而在 P0 验收阶段成为卡点。

**建议修订**：在 P0 范围与验收表中显式区分：

- **Android**：实现完整交互路由、渲染回执、本机提示抑制（含 R04 全部入口）、文件核验回传与持久回执恢复。
- **iOS**：首版仅验收基础派单、主对话普通追问与文字结果回传，不强制要求 askId 级独占隐藏、单步审批协议及跨重启恢复；明确在能力声明中向桌面如实上报并降级展示。

---

## 三、P2 级产品体验与协议契约细节

### R11：消除原对话受信任卡片上的重复 OS 模态弹窗

**源码依据**：young-harness 的 apps/desktop/src/phone-agent.ts（第 76～82 行）与 apps/desktop/src/phone-window.ts（第 72～80 行）目前对 answer、steer、cancel 每次都会调用 dialog.showMessageBox 弹出系统模态框。

**建议修订**：在原方案中明确区分触发来源：用户在原对话受信任卡片上亲手点击选项、取消或审批按钮即构成用户手势授权，不再二次弹系统模态框；仅当模型自主调用 run、save、steer 等动作时保留显式确认弹窗。

### R12：补齐向下兼容的能力协商与字段放置契约

**源码依据**：[RemoteTaskApi.kt](../../../core/src/main/kotlin/com/wangzan101/mika/core/remote/RemoteTaskApi.kt#L119) 对 POST tasks 请求体执行严格字段白名单校验（仅允许 goal、conversation、attachments、request_id）。

**建议修订**：明确不污染现有 `RemoteTaskApi` 请求体——新增协议能力协商统一放在 desk.access 帧字段中（与现有 tasks、rtc 并列）；桌面派单时的不透明界面绑定引用放在 desk.request 外层信封，由 [DeviceTasks.kt](../../../app/src/main/java/com/wangzan101/mika/device/DeviceTasks.kt) 消费并登记，避免向普通 MCP HTTP 暴露桌面绑定概念，同时天然兼容旧版本客户端。

---

## 四、待拍板的 3 项关键产品决策

在修订主方案并进入三端排期前，建议优先明确以下决策：

| 决策项 | 选项 | 影响与取舍 | 推荐方向 |
| --- | --- | --- | --- |
| P0 审批范围 | A：P0 只做普通追问与续办，C03-B 移至 P1<br>B：P0 同步调整可信桌面 `ApprovalPolicy`，开放白名单动作 | A 交付快且无空转协议；B 可直接落地“发消息/拨号”桌面授权但需安全评审 | 推荐 A（先跑通真机闭环，再单独评审审批策略） |
| 可信电脑重连后的 taskAccess | A：按可信设备持久化记住（支持随时撤销）<br>B：每次断开重连均需在手机重新打开开关 | A 真正实现日常不碰手机；B 安全边界更保守但体验割裂 | 推荐 A（限定已信任设备 + 同账号作用域 + 显式开关可随时收回） |
| 单手机多电脑边界 | A：首版保持单手机同时连一台电脑、单电脑连多台手机<br>B：支持单手机同时并发连接多台电脑 | A 复用现有会话模型；B 需在 C01 重构 Android/iOS 连接层 | 推荐 A（并同步修订 A23） |

### 拍板后的主方案修订顺序

1. 按上述决策更新主方案第 2.1.2、2.3、3.2、3.4 节与第 7 节优先级表（将 R01～R05 的约束写进对应研发项）。
2. 补充桌面进程边界图、分通道提示送达时限表、Android 全部提示入口清单与 iOS P0 范围说明。
3. 修订验收用例 A23（多电脑边界）及新增桌面常驻重连、锁屏等待、心跳续租与卡片免二次弹窗用例，更新 young-admin 基线提交号至 902fe5e0e4。
4. 复跑文档一致性校验与三端基线测试后，正式拆解开发排期。
