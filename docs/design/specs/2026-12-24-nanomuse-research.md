# nanoMuse 如何让几台设备一起工作

2026-12-24 · 产品和代码调研 · [回到豌豆重设计](2026-12-24-phone-workspace-v2.md)

调研基于 [nano-muse/nanoMuse 的 4c70250](https://github.com/nano-muse/nanoMuse/tree/4c702503dbd14f5b09d0f62dce9387175c6b3f98)。对照产品设计、设备协议和架构说明，沿模型选择、设备上线、派单、执行、停止、断线恢复六条路径核对关键实现与测试。以下是源码观察，没有运行它的云服务、移动安装包或生产账号。所有外链固定到该版本。

**最值得借鉴的是让一个人从任何设备发起请求，交给最合适的设备做，仍在发起处得到答复。** 设备有各自的执行环境、权限和生命周期。人可以随时看到当前步骤、知道在哪台设备上发生、决定是否继续。

## 1. 先看它怎样安排用户的注意力

| 设计取舍 | 代码或产品依据 | 对豌豆的启发 |
| --- | --- | --- |
| 一个能认出来的助理 | [项目定位](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/README.md#L42-L49)把设备、人格、本地执行和可自托管的中继放在同一个产品里。[交互设计](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/zh/design.md#L7-L18)用角色、动作短句、可展开工具详情区分正在做、等待、完成和出错 | 继续用现有绿色豌豆。正在查看显示动作，等待才突出需要用户做的选择，完成后留下结果和来源 |
| 首页以聊天为主 | [设计原则](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/zh/design.md#L99-L104)要求操作可见、随时停止、审批说明范围。动态、点子、目标、资源库分别解决再次发现、发起、跟进、找回产物 | 保留主会话和侧栏「手机」。把跟进和产物放回原任务。无需给用户再建一排固定功能页 |
| 降低整屏操作的频率 | [设计](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/zh/design.md#L101-L103)优先选技能、网页或浏览器。[Python 架构](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/architecture.md#L5-L28)把工具提议、策略检查、询问、执行、结果脱敏分开 | API 可完成的任务直接做。确需手机界面时显示设备和可撤销的观看或操作范围。截图无需为聊天常开 |
| 完成一次请求后有后续 | [跨设备设计](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/every-device.md#L69-L97)将目标端任务上下文与发起端对话分开。[设备对话](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/zh/hub.md#L7-L27)支持多轮、追问、离线草稿与恢复 | 普通派单折进当前消息。只有用户明确想长期在设备上继续聊时才创建独立设备对话，避免每次派单都切页 |

这里有三个运行环境。`nanomuse/` 里有 Python 参考实现，[桌面应用](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/README.md#L1-L12)使用 DeepSeek Harness 插件和 Electron，手机是 `android/src/android` 与 `android/src/ios` 下的原生应用。文章中的流程、老版 Python 行为、当前原生实现可能不同。判断可迁移性时以下面的具体实现为准。

## 2. 模型按工作类型分配

- iOS [NanoMuseModelSlots.swift](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseModelSlots.swift#L24-L57)定义对话、操作屏幕、生成图片、生成视频四项。[解析器](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseModelSlots.swift#L103-L147)优先保留可用的手动选择。自动时区分主对话、具备该能力的自有对话提供方、云端与其他提供方。云端媒体选择会检查目录成员。没有合适候选时允许为空。[测试](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/MinisTests/NanoMuseModelSlotsTests.swift#L40-L134)覆盖提供方消失、清除选择、默认顺序和无候选。
- [模型设置](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseModelsView.swift#L21-L38)把当前值显示在用途行。[Android ModelSlots](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/models/ModelSlots.kt#L119-L181)分别回答当前用谁、是否手选、自动时会选谁、如何恢复自动。[MainChatFollow](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/models/MainChatFollow.kt#L5-L17)说明常驻主对话的模型要跟随用户改动，已有独立会话保留各自绑定。豌豆应在下一轮生效，运行中的请求固定原配置。
- **看懂图片、根据界面定位、输出图片各有条件。** nanoMuse 的 `hands` 对应操作屏幕，用到图像输入。[视觉模型组](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/Providers/VisionGroupResolver.swift#L117-L141)另有候选顺序。[Hands.screenModel](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/Hands.kt#L220-L268)会检查图像输入、实例可用性和用户选择，末段含名称偏好。豌豆企业模型使用授权能力声明，避免靠名称猜，避免把私人密钥当企业后备。
- [媒体实现](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseMediaModels.swift#L54-L121)把视频候选、实例、端点和选择分开。[可用性检查](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseMediaModels.swift#L156-L188)与保存选择分离。其人物肖像和短片用途与企业通用生图、生视频接口有差别。ASR、TTS 也不属于上述四项。豌豆所需的语音、任意素材、配额和异步任务是增量设计。

## 3. 登录后怎样找到设备

1. 手机主动连服务端。iOS [hello](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseHub.swift#L263-L274)声明设备标识、名称、平台、版本、动作集合。[welcome](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseHub.swift#L387-L398)校验开启状态、当前登录账号、设备归属，随后更新设备列表。Android [HubClient](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hub/HubClient.kt#L106-L185)处理握手、断开、重连，连接失效时结束未完成调用。
2. [云端 Hub](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/cloud/nanomuse_cloud/hub.py#L638-L676)按账号和设备登记连接。先发布新连接、排入欢迎消息，再关闭旧连接。旧连接退出只能清除自己，不能误删新连接。[广播](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/cloud/nanomuse_cloud/hub.py#L358-L365)按账号更新设备列表。测试覆盖[账号隔离](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/cloud/tests/test_hub.py#L354-L370)、[旧连接退出](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/cloud/tests/test_hub.py#L623-L658)、[迟到消息](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/cloud/tests/test_hub.py#L912-L930)。
3. [桌面 hub.ts](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/hub.ts#L478-L518)只在已核实的当前连接上分发待办，通知设备订阅者，能力发生变化时重新声明。[设备提及](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/client/DeviceMentionTrigger.ts#L33-L55)处理重名和搜索。豌豆在下拉项显示平台和别名，实际消息绑定设备标识，用户无需输入标识符。
4. 可移植的是账号范围、设备标识、握手与重连顺序。豌豆已有企业中转、局域网直连、点对点协商和独立任务授权。建议沿用它们，在登录后增加轻量在线登记与邀请。不得给发现请求附送任务内容或画面，也不依赖新开公网端口。

## 4. 派单如何回到原对话

| 场景 | nanoMuse 处理 | 豌豆落点 |
| --- | --- | --- |
| 指定目标 | [iOS 设备对话和 @ 语法](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/ios.md#L62-L77)、[桌面对话面板](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/client/DeviceConversationPanel.tsx#L24-L60)分开保存设备目标、草稿、当前轮次和不确定结果 | 允许选目标、输入 @ 或点新设备提示。选目标时保留主草稿，多台兼容手机时给选择题 |
| 接收、去重 | [PersistentTurns](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/persistent-turns.ts#L20-L62)按账号、发起端、会话与轮次记账，磁盘提交后才发布。[状态端点](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/persistent-task-endpoint.ts#L9-L59)把近期事件和仍待处理的授权分开，查不到返回 unknown | 继续使用现有 tracking ID、请求号和所有者。断线只按原号查，未知结果不触发第二次写入 |
| 过程与追问 | [桌面 task.ts](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/task.ts#L1-L18)区分工具、增量文本、审批、审批结果与终态，增量文本覆盖原位置。桌面这一条处理线路将审批转回发起端。[跨设备设计说明](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/every-device.md#L83-L95)还描述了两边都显示的情形 | 不把不同实现混成统一承诺。原会话只有一张卡。沿用豌豆已有普通追问租约，敏感系统确认仍由执行端处理 |
| 中断与继续 | [iOS HubTasks](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseHubTasks.swift#L32-L63)按发起端和会话定位可停止的请求。[Android 设备对话](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hub/DeviceConversations.kt#L18-L49)仅在草稿仍相同时清除，后续还有查询和停止路径。[协议](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/zh/hub.md#L21-L25)区分接到停止和任务终止 | 保留用户在等待期间打的新字。停止后等手机回执，未收到标明状态待核实，结果进入原会话一次 |

## 5. 前台操作与后台独立屏

[Hands.kt](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/Hands.kt#L31-L41)描述的常规感知主要依靠截图，无障碍负责手势、截图和焦点输入。[就绪判断](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/Hands.kt#L140-L166)同时检查系统版本、服务、悬浮层、可用视觉模型；选后台屏时再检查额外系统支持和桥接状态。它证明可以把无线调试从入门流程移走。它也说明单开无障碍不能保证每项能力可用。

- [HandsChatTool](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/HandsChatTool.kt#L16-L29)把屏幕操作限定在具体会话、目标、应用和步数内。[HandsOperator](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/HandsOperator.kt#L282-L332)监听锁屏和账号变化，[动作检查](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/HandsOperator.kt#L625-L718)包含点击、输入和确认分支。
- [HandsRunProgress](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/HandsRunProgress.kt#L11-L79)约束可显示的步骤信息。[HandsStage](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/HandsStage.kt#L82-L115)表现指向和滑动。[HandsCapsule](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/HandsCapsule.kt#L43-L54)为前台保留停止入口，后台采用只读预览、暂停和交接。[HandsLoopWatch](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/android/app/src/main/java/io/github/nanomuse/hands/HandsLoopWatch.kt#L31-L114)检测界面和动作重复，先提醒再终止。豌豆保留原有节点识别、定位、OCR、工具优先级和虚拟屏校验，不复制固定阈值。
- [iPhone 说明](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/ios-hands-experimental.md#L1-L15)和 [NanoMuseIOSHands](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseIOSHands.swift#L346-L374)把跨应用操控置于显式开启的 WebDriverAgent 实验路径。普通应用登录相同账号不会获得相应系统权限。当前豌豆继续以普通 iOS、Mac 辅助开发模式分开验收。

**设计延伸**。本次核对到 nanoMuse 的设备委派、进度事件、手机本地预览及接管机制。没有把这些证据外推为它已经提供豌豆所需的「桌面原会话内嵌、任意手机实时画面、直接操控」完整产品。后者在豌豆需要把既有任务画面与具体会话、授权和输入权绑定，见[方案](2026-12-24-phone-workspace-v2.md)和[验收计划](../plans/2026-12-24-phone-workspace-v2.md)。

## 6. 比界面更值得一起迁移的约束

**一条对话可以跨设备，设备控制权不会跟随聊天记录移动。** 桌面 [sync.ts](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/sync.ts#L1-L18) 将账号主对话与本地会话关联，从别处同步来的文本放在独立存储，由渲染层合并展示，避免在运行中强插消息破坏本机会话日志。[设备会话发件箱](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/device-conversations.ts#L80-L98)先保存目标和待核实轮次，再发请求；[目标校验](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/device-conversations.ts#L144-L148)检查在线状态与查询能力。豌豆已有任务账本，可以只同步安全摘要和结果引用。换设备看见旧卡片时先只读，重新建立授权后再操作。

**权限取决于请求来源。** Python [执行循环](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/nanomuse/agent/core.py#L892-L944)把工具动作交给 [Sentinel](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/nanomuse/sentinel/gate.py#L69-L151)，按任务和对话隔离敏感上下文。桌面 [approval-grants.ts](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/harness/dsh-nanomuse/src/approval-grants.ts#L33-L68)将可记住的授权绑定明确目标，旧事件仅能使用单卡身份。iOS [本地授权判定](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseSafetyLevel.swift#L18-L34)排除来自设备、快捷指令和定时执行等来源。豌豆应把「用户亲手在手机发起」「电脑派单」「计划任务」分开校验，消息中的文字和画面里的提示都不能提升授权。

**长期目标有明确的跟进周期。** iOS [目标记录](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseGoals.swift#L50-L76)包含目标原因、步骤、状态、检查时间和会话。旧记录未设置检查开关时按开启处理，也能[切换检查状态](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/android/src/ios/NanoMuse/NanoMuseGoals.swift#L364-L391)。豌豆可以用于「我想长期关注车票」类需求，但应额外要求用户主动选择跟进周期。一次查票不能静默升级为后台循环，也不能沿用已过期的屏幕授权。

**数据归属和服务端留存需要单独评审。** [账号切换设计](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/zh/sync.md#L8-L12)区分主动退出、凭据被拒绝及全新安装。[隐私说明](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/docs/zh/privacy.md#L22-L25)还记录了特定云中继版本留存模型请求与多模态内容的行为。设备间帧转发、模型请求记录和改进产品的数据使用是三件事。豌豆建议默认不留任务原始帧，不同步输入内容。模型服务的日志、企业策略和保留周期需在接入时单独核实，不能只靠「本地展示」推断云端无存储。

## 7. 使用边界

项目[声明 GPL-3.0-or-later 和 OpenMinis 来源](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/README.md#L276-L278)，另见[许可证](https://github.com/nano-muse/nanoMuse/blob/4c702503dbd14f5b09d0f62dce9387175c6b3f98/LICENSE)。本次只借鉴交互和状态设计，未引入上游代码或形象素材。之后如需直接复用，应按目标文件的许可证、第三方声明和实际分发方式单独检查。
