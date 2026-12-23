# Mika 与 dsh-Go 手机操作调研及移植评估

2026-12-22 · 供新氧豌豆研发和产品评审使用 · [逐项实施与验收清单](../plans/2026-12-22-dsh-go-phone-control.md)

**目标是增加 iOS 能力，同时保持 Android 原有执行效果。** iOS 从 PC-04 接入 Swift 原生工具，PC-05 提供公开能力，PC-06～11 在独立研发构建验证。无需先修改 Android 权限、执行器、工具列表或默认模型。保留原有 PC 编号，实施次序按平台依赖决定。

**第一阶段范围已收敛到 Mac 辅助控制。** 已获同意暂缓 iPhone 独立操控，执行优先级见[实施清单](../plans/2026-12-22-dsh-go-phone-control.md#mac-assisted)。连接 Mac 时，桌面对话拥有本轮任务，Mac 经 USB 驱动研发执行器。普通手机配对、投屏、手机系统动作与测试执行器各自授权。第 3、4 节中独立控制的前置条件仅用于后续研究。

当前开发版的 [Mac 辅助执行器](../../../ios/Testing/MacControl/README.md)通过 XCTest 返回当前页面的有限控件快照。可写操作只在自有清单上提供，系统和第三方应用按只读范围隔离。PC-09 的 CoreDevice 只读判断保留，Mac 驱动的 XCTest 任务不需要手机本机 VPN 或单独导入 Remote Pairing。

<a id="android-parity"></a>
## Android 兼容要求

本轮源码审阅基线为 Mika `d8a9c302a`（合入 v0.1.71）。以下约束适用于全部 18 项。后文的 iOS 限制、参考项目行为和可选产品建议都不能覆盖这些约束。验收方法见[Android 对照测试](../plans/2026-12-22-dsh-go-phone-control.md#android-checks)。

| 容易引起退化的改法 | 实施约束 |
| --- | --- |
| 用两端共同支持的动作重建工具表 | 只对齐动作含义和错误分类。Android 保留原工具名、参数、默认值、提示词、图像回传、任务预算及专属工具。新增字段可选，按目标设备和会话协商，旧客户端缺字段时沿用原协议。未知的新增权限不自动授予 |
| 给所有设备套用 iOS 前台、单任务、30 分钟授权和逐步复核 | Android 保留虚拟屏、并发名额、同应用互斥、原有熄屏与唤醒配置、定时及接管行为。iOS 锁屏、过期、断线和只读状态只影响对应 iOS 会话 |
| 为了防误触，每步都额外截图、调用模型或等待 | 优先复用当前观察和按屏事件时钟。只有目标改变、旧定位失效或派发结果不明时才做必要核实。保留未派发时的合法回退，已派发且结果未知的写动作不得重复 |
| 默认新增确认、限制发帖或全局改成只读 | Android 未配置应用规则时直接沿用旧判定。只有用户显式选择的应用和范围才叠加限制，不能放宽旧有来源约束。不得通过升级、账号同步或 iOS 配对下发新默认值 |
| 新模型、前台模式或审核替换现有工作流 | 新能力独立启用，关闭后回到原执行路径。旧任务、已保存技能、原模型及备援链、学习和回放不迁移、不失效。设备协作不得挤占无关本机任务名额 |

**权限基线已更新。** [ApprovalStore](../../../app/src/main/java/com/wangzan101/mika/settings/ApprovalStore.kt) 新装默认自主，升级保留原选择。[ApprovalControl](../../../app/src/main/java/com/wangzan101/mika/settings/ApprovalControl.kt) 对指定来源强制询问。自主开工的任务没有常规确认关卡，途中关掉自主从下个任务生效。询问任务切到自主时后续步骤可生效，强制询问的任务除外。[ConfirmDecision](../../../core/src/main/kotlin/com/wangzan101/mika/core/action/ConfirmDecision.kt) 在自主分支保留对外动作节奏判断并提前放行。因此显式应用限制必须在自主提前返回前生效，未配置时不要再跑第二套审批。登录、付款密码、验证码等本人接管规则保持原样，详见[自主与询问](../../modes.md)。

第一至九节对应原调研顺序。**PC 编号指向实施清单，和章节号相互独立。** 下文描述参考项目已实现的机制、Mika 现有基础及建议补齐的差距。实际进度只在实施清单勾选。

| 调研章节 | 决策重点 | 实施项 |
| --- | --- | --- |
| [1](#research-1) · [2](#research-2) | 保留原生客户端，按能力选择两条 iOS 路线 | PC-04、06、07、09、10 |
| [3](#research-3) · [4](#research-4) | 单独验证脱离电脑运行和后台寿命 | PC-07、10、11 |
| [5](#research-5) · [6](#research-6) | 统一工具语义，授权、读屏和派发各自校验 | PC-01～05、08、09 |
| [7](#research-7) · [8](#research-8) | 复用 Mika 现有工具调用，隔离研发构建 | PC-04～11 |
| [9](#research-9) | 八项产品差异与投入取舍 | PC-01～03、12～18 |

### 调研范围和证据

首轮 Mika 基线为 `5a2fcefb8`，整理时复核到 `d2abfd087`。新增提交涉及 Android 企业登录返回、画中画触控和 iOS 对话内浏览器等。上次补录复核到 `fa0dd81e5`，设备信任、双向任务同步、WebRTC 与局域网模型共享已有实现，见第 9.6 节。dsh-Go 基线为 `9e3c1e2ef990824d5272cf49e04a2ae84faefa9b`。下文外部源码路径从 Mika 根目录指向同级仓库 `../dsh-Go/`，方便用 `git -C ../dsh-Go show 9e3c1e2ef:仓库内路径` 核对。Mika 链接指向当前工作树。

| 维度 | Mika 现状 | dsh-Go 的做法 | 对 Mika 的判断 |
| --- | --- | --- | --- |
| Android 执行 | 后台虚拟屏为主，Android 12 起支持，12/13 可能抢主屏焦点。14+ 一般可并行两项，受内存影响，同一 App 排队 | 无障碍前台操作，Android 14+ 可选后台屏，支持 Shizuku、自连 ADB 等 | 保留后台屏，另验证无需无线调试的前台路径。已有[主屏降级设计](2026-12-17-main-screen-fallback-design.md)仍涉及 Shell |
| 读屏 | 控件树、本机 OCR、可选视觉模型、App 和网站知识 | Android 无障碍和 OCR，iOS 依连接分别提供 OCR 或测试元素 | 保留 Mika 知识库。用同一组任务比较成功率，暂无真机排名 |
| 关键动作 | 默认自主。询问模式主要确认花钱、拨号、重置清空。部分来源强制询问，应用内发帖可能直接执行 | Android 可按应用禁止、每个写动作确认或按普通策略执行。默认识别首次进入、敏感提交等，用户可放宽 | 仅对显式配置的应用叠加限制。纯图标、坐标与回车提交不能只靠文字匹配 |
| iPhone | 原生 SwiftUI、浏览器任务、MCP、设备连接。共享画面限本应用 | 开发者连接和签名测试执行器可尝试跨应用 | 实验价值高，签名、后台、系统版本和发行风险也高 |
| 技能 | 已有示范教学、自学试用、失败停用、路线回放 | 草稿可收下、编辑或拒绝，可比较差异和编辑回放参数 | 重点增补高风险技能审核，避免再建学习引擎 |
| 任务与模型 | 有主模型、看图模型、轻量模型、模型组和子任务 | 可指定快速模型执行手机步骤，提供子代理树、团队状态和远程主机 | 优先实测速度与准确率，再补跨设备任务归属、状态和接管 |
| 其他能力 | Android 已有 Linux 沙箱、手机自检、任务记录及电脑连接 | 独立 Shell 授权、加密回放链接、iOS 可选 Linux、鸿蒙有限系统操作 | 评估授权隔离和可撤销分享。iOS Linux、鸿蒙按真实需求另立项 |

Mika 依据见[功能说明](../../features.md)、[确认规则](../../modes.md)、[现有子任务](../../dev/capabilities.md#子任务)、[设备连接](../../device-link.md)和 [iOS 说明](../../../ios/README.md)。dsh-Go 参见 `../dsh-Go/docs/guide/zh/` 下的 03、04、07、15 章，以及 Android 的 `phone/SafetyGate.kt` 和 `phone/SensitiveWords.kt`。

<a id="research-1"></a>
## 1. iPhone 操作架构与移植范围

~~~text
用户发起任务 → DSH 模型规划 → 手机工具 → Swift 原生桥
                                         ├─ 系统动作 → 原生确认与系统界面
                                         └─ 跨应用请求 → 任务授权与执行路线选择
                                                          ├─ CoreDevice → 截图与 OCR
                                                          └─ XCTest → 签名 Runner 与测试元素
执行结果、可用能力与新画面 → 下一步规划，或交还用户
~~~

模型通过 `../dsh-Go/runtime/ios/phone/plugin.mjs` 发起请求。Swift 的 `../dsh-Go/app/ios/Runner/IOSPhoneBridge.swift` 将开发者操作交给 `../dsh-Go/app/ios/Runner/IOSPhoneRunner.swift`，将普通系统动作分开处理。任务所有者、授权、应用偏好和最近一次画面共同决定能否执行。底层由 Rust 静态库经 C 接口提供设备通信，XCTest 增强还需独立签名的 PhoneRunner。

迁入 Mika 时保留 SwiftUI 对话、模型网关和进度卡。工具只表达用户要完成的动作，原生层决定设备是否支持、谁有权执行以及何时终止。模型不能自行开启开发者连接或变更授权。

<a id="research-2"></a>
## 2. CoreDevice 和 XCTest 如何选择

| 检查点 | CoreDevice 默认路线 | XCTest 增强路线 |
| --- | --- | --- |
| 需要准备 | 端上组件要求 iOS 17+、开发者模式、解锁、Remote Pairing、LocalDevVPN 和可用开发者服务。按需准备开发者磁盘镜像 DDI | 端上运行还需签名安装 PhoneRunner 并开启增强。另有 Mac 启动的测试执行器路线 |
| 读屏 | PNG 截图交给 Apple Vision，OCR 文字框与标号截图不等同于系统控件 | 可利用 XCUIElement 类型、标签、焦点与界面快照，自绘控件仍可能缺失 |
| 操作 | 查询和启动 App。触摸、滚动、键盘输入取决于设备服务。中文可能需要前台剪贴板授权与恢复 | 可尝试测试框架的点按、滚动和输入，须验证具体 App 及系统版本 |
| 失败处理 | 可读但不可点时明确降级。启动进程后核实目标前台，输入回读不确定时停止 | 仅在允许切换且没有派发动作、旧连接清理完成时换路线。新路线重新读屏，不沿用旧编号 |

例如搜索页上有两个“搜索”，一个是输入框提示，另一个是提交按钮。OCR 可以返回两处文字及位置，不能仅凭文字认定哪个可以输入。XCTest 若读到元素类型及焦点，可进一步区分。两条路线都不能确认时，停止并提示用户接管。

- **CoreDevice**。先做应用启动与只读验证，再逐项检查触摸、滚动、键盘、中文粘贴和回读。源码在 `../dsh-Go/app/ios/Runner/IOSPhoneCoreDevice.swift`、`IOSPhoneCoreActions.swift`、`IOSPhoneScreen.swift`。
- **XCTest**。仅在用户开启增强且目标应用策略允许时使用。切换后取新画面。工具执行和焦点检查见 `../dsh-Go/app/ios/PhoneRunner/PhoneRunnerUITests.swift`，画面绑定见 `PhoneRunnerObservation.swift`，端上启动见 `../dsh-Go/app/ios/Runner/IOSPhoneSelfRunner.swift`。
- **选择依据**。如果目标只需要对用户选中的内容做摘要，优先走 PC-05。若项目必须读取其他应用当前界面，再验证 PC-07。PC-09 输入不足时评估 PC-10 的额外签名与维护成本。

<a id="research-3"></a>
## 3. 首次配对与脱离电脑运行

**首次配对、连接就绪、可以读屏、可以输入、脱离电脑连续运行是五个不同的验收结果。** 首次通常用电脑通过 USB 生成 Remote Pairing 记录。普通 USB 信任或 Mika 的桌面配对码无法替代。配对记录可仅驻留内存或存入设备专属钥匙串，需支持清除，禁止进入模型、日志、企业同步和诊断包。dsh-Go 使用第三方固定镜像来源并校验完整性，移植前另核对镜像来源、使用许可与系统适配。

| 场景 | 需要看到的证据 | 结论边界 |
| --- | --- | --- |
| 首次准备 | 开发者模式、解锁、配对记录、VPN 路由、开发者服务、镜像状态逐项显示 | 配对文件存在仍可能无法连接 |
| Mac 辅助运行 | 记录电脑是否仍在启动或维持 XCTest 进程 | 仅记为电脑辅助成功 |
| 专用链接协作 | 从手机手动发起清单任务，核对单次编号、回传、供电状态和实际插拔区间 | 只证明支持约定链接的两个 App 可协作 |
| 端上独立运行 | 断开电脑及其执行器，用手机重新发起任务，在自有测试页核对截图、输入和结果 | 只对该系统、构建、设备及已测动作有效 |
| 故障恢复 | 重启、配对清除、签名失效或系统升级后，能识别不可用原因并停止 | 不自动恢复旧授权或重放旧动作 |

参考 `../dsh-Go/tooling/ios/phone-control/PAIRING-WINDOWS.md`、`../dsh-Go/tooling/ios/phone-self-runner/README.md`、`../dsh-Go/tooling/ios/phone-runner.sh`。已构建[手机独立验证包](../../../ios/Testing/Standalone/README.md)，已有拔线状态下的专用链接回传记录和 [Remote Pairing 二次 USB 认证记录](../../../ios/Testing/Standalone/Pairing/README.md)。独立开发者连接和通用操控仍待真机验收。

<a id="research-4"></a>
## 4. 跨应用后的后台执行

用户在豌豆发起任务，目标 App 切到前台，豌豆需要继续处理截图、请求模型并核实结果。这里有两个独立条件：设备连接仍可用，系统仍允许豌豆运行。任何一项失效都要保存安全的任务进度并暂停后续动作。

- iOS 26 起，dsh-Go 的 `../dsh-Go/app/ios/Runner/ContinuedRun.swift` 申请 BGContinuedProcessingTask。验收分别记录系统未接受、接受后提前终止、正常完成三种结果。较低版本也要明确告诉用户何时需要返回。
- 画中画默认为可选辅助。只有系统实际允许的运行时间有效，不将画中画作为持续运行的承诺，也不依赖无关媒体播放维持后台。
- Android 虚拟屏可把目标 App 放在独立显示区域。iPhone 方案使用主屏，用户切换应用可能改变操作目标。恢复前重新检查会话、前台应用、最新画面和最后一步结果。授权有效期与实际运行时长单独记录。

<a id="research-5"></a>
## 5. 13 个手机工具和跨端能力声明

| 工具名 | 可执行操作及边界 |
| --- | --- |
| apps、open | 列出或打开应用。打开网址走单独的系统确认 |
| screen、collect | 读取当前画面。collect 需要真实滚动，不能把它当作静态读屏，更不能以此默认授权批量采集 |
| tap、tap_xy、scroll、key | 元素、图片坐标、滚动和有限系统按键。执行时复核画面、目标应用、方向和连接能力 |
| type、clipboard | 输入、读写剪贴板。输入和提交分开，敏感字段交还用户。剪贴板有待恢复内容时先由用户处理 |
| intent、notify、handoff | 日历编辑、拨号、短信草稿、系统分享、导航、本地通知与人工接管。返回 App 不代表用户批准 |

以上 13 项来自 `../dsh-Go/runtime/ios/phone/catalog.json`。共享工具说明含 Android 专用参数，iOS 边界以 `descriptions.mjs` 和执行代码为准。iPhone 没有这里的 Android 后台虚拟屏，不承诺锁屏执行或多个 App 同时操作。

13 项只用于 iOS 能力对照。Android 不套用这份白名单。新增 iOS 工具按目标设备动态声明。能读取但不能输入时，模型只获得可用动作和接管入口。每次结果带回实际执行设备、画面编号、目标应用和动作状态。旧对话记录或网页中出现的工具名称不构成授权。

<a id="research-6"></a>
## 6. 授权、凭据、误触与重复执行

- **授权**。部分说明仍写逐次审批。当前 `../dsh-Go/app/ios/Runner/IOSPhoneTaskConsent.swift` 的 approve 在同一有效任务内复用授权，上限 30 分钟。暂停、停止、断开或结束须撤销。普通点按不会每次询问，不能推断有 Android 同款发布审批。
- **凭据**。`IOSPhonePairingStore.swift` 的持久化选项使用仅限本机且要求锁屏密码的钥匙串保护。仅本次使用时不保留旧持久授权。Mika 需要分别验证清除、换账号、诊断导出及剪贴板恢复。
- **画面**。`IOSPhoneScreen.swift` 和 `PhoneRunner/PhoneRunnerObservation.swift` 绑定会话、路线及观察编号。操作前重新核对，页面弹窗、切 App、旋转、授权失效等场景须废弃旧定位。
- **派发**。`IOSPhoneRunner.swift` 区分未派发与结果未知。发送后断线先核实，不在另一条路重复点击。输入、提交、支付不能因超时自动重放。

| 执行器观测到的状态 | 下一步 |
| --- | --- |
| 确认尚未派发 | 清理旧连接后，按策略选择可用路线，重新观察 |
| 已执行且结果已核对 | 更新进度，继续下一步 |
| 明确未产生动作的失败 | 说明原因，满足条件后重新规划 |
| 已派发，回执丢失 | 先只读核实，无法确定就交给用户，不重复提交 |
| 收件人、正文、应用或画面已变化 | 作废旧定位和相关确认，核对后再决定 |
| 用户拒绝、暂停或授权到期 | 停止相关动作，禁止通过其他工具绕开 |

iOS 新流程及 Android 显式启用的关键操作确认模式，建议把普通导航授权和对外发布审批分开。发布确认时展示应用、对象与内容，确认绑定这一次动作。密码、验证码、实际支付交给本人。此为 PC-01、02、08 的目标。

<a id="research-7"></a>
## 7. Mika 现有接入点和限制

| 现有入口 | 建议改动 |
| --- | --- |
| [ChatService.swift](../../../ios/HiYoung/Services/ChatService.swift) 和 [BrowserAgent.swift](../../../ios/HiYoung/Services/BrowserAgent.swift) | 参考本机浏览器工具接入。普通 MCP 当前只在前五轮且未进入浏览器时提供，Responses 分支另处理浏览器。手机任务独立管理预算、取消、恢复及两种模型协议 |
| [ChatActions.swift](../../../ios/HiYoung/Domain/ChatActions.swift)、[ExternalConversation.swift](../../../ios/HiYoung/Domain/ExternalConversation.swift) | 明确任务发起者。本机操控工具不跟随普通 MCP 自动暴露给外部私聊、定时任务或子任务 |
| [DeviceLink.swift](../../../ios/HiYoung/Services/DeviceLink.swift) | 复用设备入口。企业身份、桌面配对、开发者配对、Runner 授权分别存储和撤销 |
| [RiskJudge.kt](../../../core/src/main/kotlin/com/wangzan101/mika/core/action/RiskJudge.kt) 和 [ConfirmDecision.kt](../../../core/src/main/kotlin/com/wangzan101/mika/core/action/ConfirmDecision.kt) | 沿用风险识别，增加可测试的应用与动作策略。Android、iOS 共享动作含义及测试样例，分别原生实现 |
| [手机并发](../../../app/src/main/java/com/wangzan101/mika/task/PhoneSeats.kt)、[技能生成](../../../core/src/main/kotlin/com/wangzan101/mika/core/learn/skills/SkillDrafter.kt)、[经验回放](../../../core/src/main/kotlin/com/wangzan101/mika/core/agent/RouteReplay.kt) | 保留已有调度与学习能力。回放每一步都要经过当前授权和最新应用策略 |

普通任务可能仅打开、搜索、读取就消耗多轮。建议独立管理手机任务步数、时间和费用预算，测试同时覆盖企业和个人模型。浏览器、手机、普通 MCP 的工具名和调用结果应能区分。受信任外部会话当前可按配置获得普通工具，接入时要验证手机权限不会跟随它继承。

<a id="research-8"></a>
## 8. Mika iOS 模块建议与构建隔离

以下为初始职责设计。PC-04、05 当前合并在 PhoneSession、PhoneTools 和现有对话入口，研发测试单独放在 PhoneResearch。当前实现与未验收边界见[实施进度](../plans/2026-12-22-dsh-go-phone-control.md#本次-ios-实施进度)。沿用现有目录和对话卡片，避免引入第二套聊天或设备管理界面。

| 建议位置 | 职责与接口 | 实施项 |
| --- | --- | --- |
| `Domain/PhoneTaskActions` | 将本机用户意图绑定到任务和会话，处理暂停、结束、接管 | PC-04、08 |
| `Services/PhoneControl` 的工具注册与任务协调 | 声明设备能力、解析工具参数、传递观察结果和任务预算。复用 [MCPClient](../../../ios/HiYoung/Services/MCPClient.swift) 的结果表达 | PC-04 |
| 同模块的系统动作、屏幕解析与校验 | 系统分享、导航、日历、Vision OCR，输入前检查目标和画面，区分未派发和结果未知 | PC-05、08、09 |
| 同模块的授权与后台任务 | 管理授权期限、撤销、后台中断和恢复。复用 [LiveTasks](../../../ios/HiYoung/Services/LiveTasks.swift) 的进度展示 | PC-08、11 |
| `Views/PhoneControl` | 在现有设置和对话里按需显示权限、当前设备、已执行步骤、接管和停止 | PC-04、05、08 |
| 独立研发目标 DeveloperConnection 和 AutomationRunner | 单独管理开发者服务、镜像、测试签名、真机校验。公开归档排除相关依赖和权限 | PC-06、07、09、10 |

<a id="research-9"></a>
## 9. 其他八项能力的差距与取舍

把参考项目的优势拆成可验证的产品差异。涉及性能、成功率和用户体验的判断仍需同机同任务对照。下列 PC 编号对应[实施清单](../plans/2026-12-22-dsh-go-phone-control.md)。

### 9.1 Android 前台无障碍模式 · PC-12

dsh-Go 在前台可先使用无障碍服务，后台虚拟屏另行配置。Mika 已有后台屏、主屏接管和主屏降级设计，纯无障碍能否独立完成主要动作仍待验证。建议保留三种使用条件：用户分享内容、无障碍操作主屏、虚拟屏后台操作。用户只需总结截图时无需配置调试服务。

在无线调试关闭、没有 Shell 权限的设备上分别测试打开、阅读、点按、滑动和中文输入。只有部分动作可用就显示具体限制。新增前台模式须由用户主动选择。后台屏失败不得静默切换前台或重放操作。保留原有用户接管和交还流程。

### 9.2 按应用管理权限 · PC-01、02、03

dsh-Go Android 提供“不碰”“每一步都确认”“照常”，另有始终允许名单。Mika 已能识别部分敏感动作，当前应用内发送和发帖可能直接执行。默认沿用设备原有策略。以下限制档仅由用户按应用启用，撤销后恢复原有策略，放宽权限时明确提示影响。

| Mika 候选规则 | 示例与验收重点 |
| --- | --- |
| 禁止操作 | 阻止已知目标启动，意外跳转后停止读取和外发画面 |
| 仅浏览 | 在获准页面允许搜索和展开，拦截点赞、关注、发布及删除。此档为 Mika 新建议 |
| 关键动作确认 | 发送前核对对象和内容，变更后重新确认 |
| 每个写动作确认 | 即使任务有通用授权也须逐次询问 |
| 沿用已有策略 | 新装、升级和未配置应用均按原自主或询问规则执行，保留原接管和来源限制 |

策略在执行点判断，覆盖坐标、回车提交和回放。网页、插件与 Shell 的覆盖范围要单列验证。仅浏览也需符合第三方平台规则。

### 9.3 快速模型执行手机步骤 · PC-13

dsh-Go 可让主模型规划目标、快速模型判断屏幕上的下一步。Mika 已有[模型组](../../../core/src/main/kotlin/com/wangzan101/mika/core/model/ModelGroup.kt)、轻量和视觉模型。建议先沿用现有设置，在同一任务内按输入类型选择模型。复杂画面交给能看图的模型，目标不明时返回主模型，授权始终由本机判断。

对照组保持用户实际模型、视觉模型和备援配置，实验组仅在显式开启时分配普通步骤给快速模型。快速模型不可用时按原路径重新规划未派发动作。固定设备、页面、网络条件和任务集，记录成功率、误触、调用成本、中位及 P95 总耗时，计入等待、重试和切换。不将理论节省比例当作实测收益。

### 9.4 技能审核与可编辑回放 · PC-14

Mika 已支持示范教学、从成功任务自学、试用、停用、版本恢复和路线回放。dsh-Go 值得借鉴的是试用前审核、变更差异和参数可视化。默认保留既有学习、试用及回放。用户开启增强审核后，新生成或修改且涉及企业信息或对外动作的草稿先显示适用应用、步骤、停止条件及具体变化，允许修改、收下或拒绝。拒绝的草稿不生效，旧回放不得复用旧授权。

### 9.5 子代理和团队进度 · PC-16

Mika 的 [SpawnAgent](../../../core/src/main/kotlin/com/wangzan101/mika/core/general/SpawnAgent.kt) 和 [ChildRuns](../../../core/src/main/kotlin/com/wangzan101/mika/core/run/ChildRuns.kt) 已能拆分任务。单个子任务可以借用手机屏，多项并行时以独立网页标签为主。dsh-Go 将父子关系、状态和独立对话展示给用户。

建议在原对话展开任务树。例如调研任务可将已授权的价格、资料、反馈分别整理，再由主任务汇总。显示每项负责人、设备、等待原因和失败结果。验证取消传播、局部失败仍可汇总，以及子任务不能借主任务扩大授权。

### 9.6 远程主机和跨设备执行 · PC-15

dsh-Go 支持选择本机与远程引擎，可接入 SSH、DSHarness Remote 和多种电脑 Agent。Mika 新版[我的设备](../../device-link.md)已支持信任重连、双向任务协作、跨网 WebRTC 数据通道及局域网模型共享。现阶段主要差距在选择执行主机、文件授权和任务恢复。

| 方向 | 当前基础 | 需要验证或补齐 |
| --- | --- | --- |
| 电脑派给手机 | [DeviceTasks](../../../ios/HiYoung/Services/DeviceTasks.swift) 按授权处理任务和文件，任务标识限定当前范围 | 检查授权撤销、重连、重复提交和取消。断开连接不代表任务已经取消 |
| 手机交给电脑 | [PhoneOutbox](../../../ios/HiYoung/Services/PhoneOutbox.swift) 发送用户确认的目标和结果文字快照，支持电脑回传。原文件、会话标识及工具权限不随快照转移 | 先验收已有文字闭环，再单独评估选定文件传输、执行主机确认及结果保存。不能默认读取电脑任意文件 |
| 连接、模型与投屏 | [DevicePeer](../../../ios/HiYoung/Services/DevicePeer.swift) 负责点对点通道。共享模型和投屏仍要求局域网直连。iPhone 仅共享本应用，画面只读 | 跨网连接不自动获得局域网能力，设备信任、任务授权、投屏和开发者配对相互独立 |

### 9.7 会话加密分享和回放 · PC-17

dsh-Go 可选择单条、选段或全文，控制是否包含图片和工具记录，支持加密链接、有效期、撤销与继续对话。Mika 可在已有记录和导出基础上先定义访问范围。企业场景应先验证跨租户拒绝、工具参数脱敏、链接过期和主动撤销。已下载副本不能由链接撤销追回。继续对话只继承获准内容，不能继承设备权限。

### 9.8 iOS 本地 Linux 和 Python · PC-18

dsh-Go 的 NodeMobile 引擎可选配基于 iSH 的 Alpine 环境，安装环境不等于已经装好 Python、git 等工具。Mika Android 的 Linux 沙箱不能直接搬到 iOS。先用同一份获授权的样例文件比较手机本地与电脑处理，记录离线需求、包体、内存、执行时间、维护成本、许可和审核边界。若电脑端已满足需求，保留暂缓结论，不为功能对齐引入新运行时。

**参考入口**。dsh-Go 的 `../dsh-Go/docs/guide/zh/04-phone-control.md` 对应 9.1～9.4，`15-agents.md` 对应 9.5，`03-engine-hosts.md` 对应 9.6 和 9.8，`07-sharing.md` 对应 9.7。以上均是参考版本的功能说明，Mika 验收状态以清单为准。

## 许可、发行和账号风险

**代码许可**。Mika [LICENSE](../../../LICENSE) 为 Apache-2.0。dsh-Go 主体 AGPL-3.0，`../dsh-Go/tooling/ios/phone-self-runner/Cargo.toml` 明确 AGPL-3.0-only。`../dsh-Go/sdk/plugin-kit/LICENSE` 为 MIT，不能延伸到手机组件。上游 idevice 在固定来源记录标为 MIT，仍须独立核对所用版本、补丁和传递依赖。建议按功能需求独立实现，复用前由法务确认组合分发、网络服务和源码提供义务，或取得合适授权。

**发行**。dsh-Go 的 `IOSPhoneCoreActions.swift` 使用 LSApplicationWorkspace，`PhoneRunnerSupport.m` 也依赖非公开运行时类。公开构建只纳入公开能力，如系统分享、用户提供截图、本机 OCR、支持的链接和系统操作。开发者通信与测试 Runner 放独立研究目标，检查公开归档不含这些代码和权限。参见 [Apple 审核指南](https://developer.apple.com/app-store/review/guidelines/) 2.5.1、2.5.2、2.5.4、2.5.14、5.1.2 和[企业计划适用范围](https://developer.apple.com/programs/enterprise/)。企业签名不等于可向外部客户分发。

**账号风险**。两个项目都没有可验证的免封能力，没有证据能按 ADB、虚拟屏或 XCTest 给出封号概率。平台授权与用户授权需分别满足。

- [抖音用户服务协议](https://www.douyin.com/agreements?id=6773906068725565448) 第 5.1 条涉及自动化接入、收集或处理信息，第 7.1 条规定可限制功能直至永久关闭账号。企业机构账号还应优先核对适用的专门协议。仅浏览仍可能涉及自动化访问限制。
- [四川在线对小红书治理公告的报道](https://focus.scol.com.cn/zgsz/202603/83220086.html)涉及纯 AI 托管账号封禁。此为媒体报道，发布前复核平台最新公告。自动发帖、评论、私信引流、批量互动和采集不作为默认产品能力。
- 优先支持用户主动分享指定内容、截图分析及草稿。新增社交平台业务流程建议由本人完成对外互动或使用获准的官方接口。该建议不自动更改 Android 通用执行器的应用权限。按钮确认、操作节奏、真实手机都不能替代平台授权。涉及医疗信息和私信时先最小化数据，向第三方模型发送前说明范围并取得同意。

## 验证记录

在 dsh-Go 基线重跑以下检查，25 + 12 + 39 共 76 项通过。部分原生文件按 `../dsh-Go/.github/workflows/ios-compile.yml` 的 Swift 5、arm64 iOS 17 模拟器配置完成类型检查，出现 5 条警告，涉及 Sendable、主线程隔离及已弃用钥匙串参数。

~~~sh
cd ../dsh-Go
node --test runtime/ios/phone/*.test.mjs runtime/tests/ios-phone-descriptions.test.mjs
python3 -B tooling/ios/test-channel-contract.py
python3 -B tooling/ios/tests/phone-self-runner.test.py
~~~

以上为 2026-12-22 参考项目测试，不计入 Mika 实施验收。

### 2026-12-23 实机复核

在 Mika-ios-phone 独立工作树完成 Rust 1.99.1 的 arm64 iPhone 静态库构建、研发目标链接和真机接口测试。该库仅包含在显式开启的 PhoneResearch Debug 真机包及独立编译的验证宿主里，正常研发构建和公开归档均检查过隔离。公开归档为未签名构建。

| 路线 | 本次实测 | 仍不能认定 |
| --- | --- | --- |
| iPhone Swift/Rust 桥 | 合成记录、无效句柄、启动与释放、版本和许可核对通过 | 真实记录已传入单机验证宿主，独立开发者会话未通过 |
| USB 建立 Remote Pairing | 机主确认后创建专用记录，新 USB 连接用同一记录重新验证成功。手机用临时接收密钥解开密文，原生组件接受记录格式 | USB 二次验证不能代表手机独立认证 |
| 本机 Remote Pairing | 第 5 版覆盖安装后钥匙串仍可读。USB 断开 26.91 秒期间，手机通过 Bonjour 获取 49152，TCP 可达，认证未通过。三条本机路径的无凭据对照均报告连接重置。当前未检出对应开发者 VPN | 未确认本机服务身份，无法判定凭据无效，未到达端上 Lockdown、DDI 或应用查询 |
| Mac 辅助 CoreDevice | 在 iOS 26.6 上通过两个独立测试包、不同随机标识和 1284×2778 PNG 核实跨 App 读屏。显示能力为 0，原生准备返回 9021 | 该组合下为只读，不能认定点按、滚动或中文粘贴已完成 |
| Mac 辅助 XCTest | 新建独立任务验证跨 App 切换、点击、滚动、“你好”输入与回读，另验证敏感框拒绝 | 不能计入 CoreDevice，也不能证明任意第三方 App 均可用 |
| 手机独立实验的连线对照 | 两款独立签名应用通过专用链接完成一次性计算与回传，期间确认短时后台取样。新增手机执行器的固定清单输入流程与清单六位数 OCR 由 Mac 对照运行通过 | 仅用于确认测试环境和流程，不能推断手机独立操控 |
| 手机手动发起的拔线测试 | 16:43 的首次记录显示，断开 USB 的 26.79 秒期间，两款测试应用完成一次求和与回传，后台采样成功。第一次清单供电合并判断未通过，后续增加分阶段采样 | 未验证真实端上配对会话、跨 App 独立读屏、输入或持续后台 |

参考组件检查了 supportedFeatures 字段是否存在，但本机该值为零。只检测服务存在或只读取通用 touch 标记都可能高估能力。建议按实际会话验证决定是否提供动作。因原生连接未通过验收，不自动切换或重放。详见[实施清单](../plans/2026-12-22-dsh-go-phone-control.md)及[复测命令](../../../ios/PhoneResearch/README.md)。
