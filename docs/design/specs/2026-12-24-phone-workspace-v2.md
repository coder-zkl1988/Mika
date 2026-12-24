# 豌豆手机协作 V2 · 登录即发现，派单留在原会话

2026-12-24 · 产品与技术设计稿，供评审 · [交互原型](../prototypes/2026-12-24-phone-workspace.html) · [nanoMuse 代码调研](2026-12-24-nanomuse-research.md) · [分期与验收](../plans/2026-12-24-phone-workspace-v2.md)

**用户只需要做三个决定。用哪台手机，交给它做什么，愿意让电脑看到或操作到哪一步。** 企业账号负责带入模型和找设备。授权过的手机收到请求后，在当前会话显示进度、问题、可用画面和结果。电脑不切到新对话，不另开手机窗口。手机始终有停止入口。

这版修订[原协作方案](2026-12-22-phone-desktop-collaboration.md)的入口、授权、模型和画面设计。继续沿用 C01–C09 的任务归属、普通追问、回执、文件校验和 USB 隔离。以下「建议」「新增」均为待实施行为。原型只用本地模拟数据。

## 1. 先走一遍用户路径

**首次登录。** 手机上打开豌豆，登录企业账号，看到一行「已按企业设置配置模型」和「这台手机已对你的同账号设备可见」。电脑侧栏「手机」出现一个新设备提示，主窗口顶部显示「发现你的 Pixel 9 · 仅你可见　连接　稍后」。不必在手机里找开关、找二维码。点「稍后」只收起提示，设备仍在侧栏。

**首次连接。** 点「连接」，手机在应用内显示「你的 MacBook 请求连接」。只需在手机确认一次，显示电脑名、所属环境、短校验信息、请求的权限和过期时间。默认「仅连接」，也可勾选「允许本次派单」。未选择时可等第一次派单再授予。桌面发起的明确点击可作为桌面确认意图，必须绑定本次邀请与目标，不能替代旧配对流程所需的确认。没有登录、企业策略禁用发现或仅局域网时，保留扫码入口。

**日常使用。** 用户在当前会话说「用手机查一下周五去杭州的高铁，选两班上午出发的」。仅有一台已授权、符合要求且在当前会话有明确选择的设备时直接带入。首次、多台可用或目标不清时，显示设备选择。只有一个合适目标时提供单击确认。卡片回显「Pixel 9 · 前台操作 · 只查询」。手机前台操作会占用屏幕，执行前说明并取得本次同意。查票示例禁止进入下单、支付或提交页面。

**跟进与完成。** 手机回传「正在筛选上午出发的车次」，原消息下出现一张任务卡。已授权本任务画面时，卡内自动展开小手机。无画面权限时显示步骤和「申请查看」。用户点「放大」将同一画面移到右侧，可边看边聊。手机若问「从哪里出发」，卡片就地给出选项。结束时收起画面，卡片留下两班车次、来源和可核实的完成状态。用户接着说「把第二班记到行程里」时，作为新指令另行评估写入权限。

### 原型里的四条体验路径

原型从一笔已获授权的 Android 示例任务开始，所有操作只改变页面里的模拟状态。输入框键入 @ 可选设备，点选时保留草稿。使用以下顺序即可核对关键交互。

1. 点上方「连接」，在模拟的手机确认处先选「仅连接」，观察设备只能申请派单权限。点「镜像豌豆应用」查看 iPhone 的应用内范围，点「模拟切到后台」结束。侧栏选择 Pixel 9 的「手机镜像」则会看到不同的整机只读授权。
2. 若已结束独立镜像，先点「展开画面」。如模拟过锁屏，先模拟重连，再申请查看。在查票卡点「放大 → 申请接管 → 允许本次接管」，点右侧第二个车次，然后「交还手机 → 继续执行 → 放回会话」。点「演示下一步」回答车站，点「演示完成」查看回填。已接管时没有自动操作。
3. 完成或停止后点「试用前台模式」，观察手机前台同意和步骤视图。点「模拟断线」后只允许核对原任务，不能使用过期画面。
4. 在「模型与服务」中把主模型从企业通用切到企业图文，看图从独立视觉服务切为跟随主模型。可模拟企业开通视频服务，观察其他用途保持原设置。

## 2. 哪些已经有，哪些还缺

本轮核对了实际 GitLab 版本。当前工作目录的 Mika `773509b19` 比核对的远端少 17 条提交，桌面本地 `3198a174913` 少 3 条。下表以含近期修复的版本为准，不推断安装包或线上后端版本。

| 范围 | 已有证据 | 增量 |
| --- | --- | --- |
| Mika `7d7bcfa55` | [Android 连接](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/app/src/main/java/com/wangzan101/mika/device/DeviceLink.kt#L134-L205)有受信任恢复，[iOS 设备任务](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/ios/HiYoung/Services/DeviceTasks.swift#L140-L195)有独立任务和受限终态回执 | 新设备登录后能被发现。分离前台与增强执行，增加任务画面协商 |
| Young Harness `8b2c9fa7cab` | [工作区持有 PhoneHost](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/apps/desktop/src/phone-host.ts#L75-L135)，[PhoneSurface](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/apps/desktop/src/phone-surface.ts#L1-L46)是主窗口内的隔离子视图。[PhoneTaskCard](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/packages/client/ui-wandou/src/client/PhoneTaskCard.tsx#L21-L86)能在原会话承接普通追问 | 将连接弹层的主路径移到侧栏和消息卡，补主动发现、画面、接管及统一停止。避免再建一个任务系统 |
| Young Admin `test 7b4330c465` | [模型目录](https://gitlab.sy.soyoung.com/zongkelong/young-admin/-/blob/7b4330c465f4bb78f4942ddd9fa36a9fff52b9c1/src/backend/bisheng/dsh/domain/services/model.py#L201-L253)、[AI 工具服务](https://gitlab.sy.soyoung.com/zongkelong/young-admin/-/blob/7b4330c465f4bb78f4942ddd9fa36a9fff52b9c1/src/backend/bisheng/dsh/domain/services/ai_tools.py#L196-L258)、[移动中转](https://gitlab.sy.soyoung.com/zongkelong/young-admin/-/blob/7b4330c465f4bb78f4942ddd9fa36a9fff52b9c1/src/backend/bisheng/dsh/api/endpoints/mobile.py#L138-L154)已有分工 | 补用途默认值、媒体任务路由及只可发现的设备登记，复用租户/用户检查和已有中转 |
| 现场状态 | [P0 回归记录](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/docs/design/acceptance/2026-12-24-phone-desktop-p0-regression.md#L1-L26)有 10 轮受控贯通，iPhone 回执和 USB 有独立用例。真实跨网尚未放行 | 同一环境、同一租户、同一账号、两张独立网络和真实安装包仍需验收。不能以模拟器、USB 或连接状态替代 |

## 3. 登录后的模型分工

### 为什么要区分主模型与看图模型

iOS [Account.swift](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/ios/HiYoung/Domain/Account.swift#L92-L121)保留有效的 `modelID`，无效时取目录第一条。[ModelChoice](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/ios/HiYoung/Domain/Records.swift#L333-L351)与 [HarnessAPI](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/ios/HiYoung/Services/HarnessAPI.swift#L264-L299)识别图像输入和推理强度，没有单独的视觉选择，也没有完整保留工具能力。普通聊天只有目标模型支持图片、且本轮确实包含附件时才发送图像数据。纯文本模型遇到一般图片会收到「仅提供附件名」提示，见 [ChatService](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/ios/HiYoung/Services/ChatService.swift#L138-L190)。消息渠道还可能直接拒绝图片。用户需要提前知道实际可用的看图路径。

Android [HarnessModels.kt](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/app/src/main/java/com/wangzan101/mika/enterprise/HarnessModels.kt#L17-L56)已有主模型、视觉选择和模型组校验，首次缺主模型时会挑支持工具的候选。保留现有模型组、手选、明确关闭、推理等级和视觉回退。企业登录不覆盖个人配置。局域网临时借用的[电脑模型](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/ios/HiYoung/Services/DesktopModels.swift#L19-L42)仍受本次授权限制，不纳入企业自动选择。

### 设置只展示有用的决定

对话标题只显示当前主模型。点开是「对话模型」和一行「看图 · 跟随主模型」或「看图 · 企业视觉」。点「按用途管理」进入手机设置。每行显示实际名称、来源、自动或手动、当前状态。选项先列企业可用项，再列个人环境可用项，不跨账号混排。企业强制项说明来源。没有能力的入口可解释原因，发消息时不会引导反复登录。

| 用途 | 自动解析 | 不满足时 |
| --- | --- | --- |
| 主模型 | 沿用获授权的有效选择，按企业对话默认值和稳定优先级补齐。需要工具的任务额外要求 `tools`，纯聊天允许纯文本 | 缺工具时给兼容选项，不在后台替用户换主模型 |
| 看图 | 用户固定选择优先。自动时主模型支持图像就复用，否则选获准的企业视觉默认项。能力优先读取 `input_modalities`，缺失才读 `capabilities.vision` | 发送前提示「当前没有可看图的模型」，可选用明确的本机文字识别、移除图片或取消。OCR 只返回文字 |
| 屏幕操作 | 在「看图」详情单列「可用于屏幕操作」。需要能处理界面图像、可靠定位、兼容对应执行器和获准使用屏幕数据 | 没有合适模型时保留节点路径或请求人接手。禁止把能识图当作能点击，禁止把屏幕授权当作模型上传授权 |
| 生图、视频 | 各自读取管理员授权的生成服务、支持的输入和额度，独立存储，主模型的图片输入能力与此无关 | 未接入显示「企业未提供」，不放进对话模型列表。任务超时用原编号查询 |
| 语音识别 ASR、朗读 TTS | 优先绑定已授权、已开启的企业服务。识别文件、实时识别、朗读按接口区别处理。可保留「使用系统服务」 | 不自动录音或朗读，不改变已有关闭选择。系统识别可能使用网络，不保证离线 |

**自动选择的规则。** 先做账号有效性、企业强制策略、用户可见范围、协议和终端能力过滤。用户明确关闭则保持关闭。手选仍有效则保留；手选被撤权显示「需重选」，涉及跨提供方、费用或数据边界改变时先让用户确认。其余空位使用上表规则，同级优先上次有效自动值，随后按管理端排序和稳定 ID。明确的管理员强制策略可限制可选范围，但不会自动打开麦克风、分享屏幕或开始收费操作。断网和空目录分别处理，不用网络错误清除偏好。登录、换组织、回到前台、权限变更和目录刷新触发重算，响应须匹配登录代次。缓存按环境、租户、账号隔离，只存引用和选择来源。

**一次带图消息只走一条解释得清的路径。** 纯看图问答可把当轮必要文字和图片发给获准视觉模型，标注「本轮由企业视觉回答」。需要后续推理或工具时，视觉模型只做带来源的结构化观察，主模型继续规划，观察文本标为不可信输入。提取失败保留草稿。临时看图不改会话主模型。显示将使用的服务、会额外发出的数据和可能的二次计费；超出已同意范围事前确认。任何回退都不得静默改用个人密钥、未经批准的云端或另一个账号。

### 服务端边界

1. 保持 `GET /api/v1/dsh/models` 的对话目录兼容。补读 [ChatCapabilities.tools](https://gitlab.sy.soyoung.com/zongkelong/young-admin/-/blob/7b4330c465f4bb78f4942ddd9fa36a9fff52b9c1/src/backend/bisheng/dsh/domain/schemas/chat.py#L16-L46) 和图像模态。目录排序不能表达所有用途。新增建议接口 `GET /api/v1/dsh/model-routes`，按能力返回 `revision / role / routeId / kind / modelRef / priority / enabled / source / reason / constraints`。`kind` 区分对话模型、工具服务和媒体任务。每次实际调用重新做授权、额度、输入格式和租户核查，不下发供应商密钥。
2. 对语音先读 [`/dsh/ai-tools/capabilities`](https://gitlab.sy.soyoung.com/zongkelong/young-admin/-/blob/7b4330c465f4bb78f4942ddd9fa36a9fff52b9c1/src/backend/bisheng/dsh/api/endpoints/ai_tools.py#L42-L83) 的 `configured`、操作开关和个人偏好。现有 ASR 接口接受受限单声道 16 kHz、16 位 WAV，最长 120 秒；TTS 返回 PCM，详见[输入校验](https://gitlab.sy.soyoung.com/zongkelong/young-admin/-/blob/7b4330c465f4bb78f4942ddd9fa36a9fff52b9c1/src/backend/bisheng/dsh/domain/services/ai_tools.py#L80-L105)。移动端应先验证令牌适用性、格式和隐私授权。iOS [听写](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/ios/HiYoung/Services/Dictation.swift#L41-L68)目前用系统 Speech。既有企业工具和平台通用 ASR/TTS 模型 ID 是两套配置，需由服务端桥接，不能仅凭有模型就假定接口可用。
3. [当前模型类型](https://gitlab.sy.soyoung.com/zongkelong/young-admin/-/blob/7b4330c465f4bb78f4942ddd9fa36a9fff52b9c1/src/backend/bisheng/llm/domain/const.py#L31-L43)与[发现逻辑](https://gitlab.sy.soyoung.com/zongkelong/young-admin/-/blob/7b4330c465f4bb78f4942ddd9fa36a9fff52b9c1/src/backend/bisheng/llm/domain/services/model_discovery.py#L136-L165)将常见生图、视频输出排除在当前导入路径外。先核实企业是否另有已授权媒体服务，优先复用；若无，再补生成服务目录和创建、状态、取消、受权下载接口。请求号幂等，异步显示等待、生成、可取回、失败、结果待核实，卡片回到发起会话。模型可选与端到端可用分别验收。

## 4. Android 不再用无线调试挡住首次使用

**通讯与执行分开。** 局域网连接、账号中转、派单、追问、回执和普通文件传输不需要 ADB，也不需要无障碍。无障碍服务本身没有企业网络连接能力。当前 [RunPhoneStage.connectPhone](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/app/src/main/java/com/wangzan101/mika/task/RunPhoneStage.kt#L122-L170)先取共享 shell，失败会请求打开设置，再等无障碍，最后准备按需创建的虚拟屏。把设置页面删掉仍会在执行时失败。

| 场景 | 给用户的默认路径 | 所需能力 |
| --- | --- | --- |
| 对话、网页、任务收发 | 登录即用，设备连接单独确认 | 网络与对应任务权限，不调用手机助手 |
| 当前手机屏幕操作，新增 | 默认提供「在手机前台执行」，首次具体任务才引导开启无障碍 | 手机解锁、用户在场、目标 App 许可、可用节点或获准画面、点击/滑动/文本动作可验证。会占用当前屏幕 |
| 后台独立屏、原有并发、隔离输入、静音、部分系统能力 | 「后台执行」沿用当前增强通道，已配置用户保留原模式 | 现有助手、无障碍和设备支持。无线调试是启动或恢复助手的途径之一，已有可用通道不重复引导 |
| 只看整机画面 | 用户在手机端单独允许系统录屏 | [MirrorService](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/app/src/main/java/com/wangzan101/mika/device/MirrorService.kt#L18-L51)使用 MediaProjection，当前只读、无音频，授权与操控无关 |

[无障碍手势和主屏截图](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/app/src/main/java/com/wangzan101/mika/cap/phone/a11y/ScreenAccessibility.kt#L239-L341)可复用。新增前台执行适配器，只做明确目标的节点读取、手势、滚动、系统返回及可编辑控件输入。先校验窗口、所属包和用户范围，再执行一步并核对结果。首次启动受系统限制、无节点的画布、受保护页面、输入法拒绝、应用拦截、安全输入框都可能失败。提示用户接手或主动切换增强模式，不把「手势已发出」算作业务成功。锁屏、人在手机上操作、目标跑出范围、无障碍断开时立即停发动作。前台设备独占一个操作权，已有后台席位不减少。

[手机助手说明](../../dev/capabilities.md)记载助手启动后不依赖调试持续开启，手机重启、应用升级或助手退出时可能重新需要启动通道。用户反馈「每次安装都要打开」符合启动或恢复流程的可能表现，未取得该手机安装日志，不能认定具体原因。首启不弹调试引导，不自动替用户改开发者设置。真正申请后台能力前先检查存活助手和已有恢复方式，缺什么只提示什么。已有增强任务中断时不自动改成前台操作，避免动到用户正在用的 App。

## 5. 同一企业账号，打开应用就能发现

**为什么现在要手动开。** [Android](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/app/src/main/java/com/wangzan101/mika/device/DeviceLink.kt#L134-L205)只在特定记忆恢复条件或手动启用后启动连接；[iOS](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/ios/HiYoung/Services/DeviceLink.swift#L197-L237)将发现、接入和中转放在 `enable` 下。桌面 [restorePhones](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/apps/desktop/src/main.ts#L1461-L1474)只恢复已保存的连接位，[PhoneLink.discover](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/apps/desktop/src/phone-link.ts#L472-L499)已有同账号候选列表。现有 `/mobile/desktops` 虽然名字是电脑，手机也能注册其中。当前列表主要提供标识、显示名和在线状态，缺少可信设备类型、跨会话稳定身份和只发现状态。

### 拆开四个决定

| 手机端可见设置 | 默认行为 | 能做什么 |
| --- | --- | --- |
| 同账号设备可发现 | 新登录且企业允许时开启，首次可见告知，允许随时关闭。历史明确关闭的设备保持关闭 | 只展示名称、平台、最近在线和可申请的能力。离线保留最近状态，过期清理。不会启用摄像头、读取屏幕或接收任意 RPC |
| 允许这台电脑连接 | 电脑点连接，手机一次确认，可拒绝或忽略 | 建立经过验证的设备关系。跨网连接需要单独同意相应路由，拒绝后不降级偷连 |
| 允许派单 | 仅本次，或在已支持的可信设备上由用户选择记住 | 受限任务、进度、普通追问与回执。Android 原有记忆[仅对身份匹配、受信局域网恢复](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/app/src/main/java/com/wangzan101/mika/device/DesktopTaskGrant.kt#L1-L14)有效。iPhone、跨网、USB 不借用这份授权 |
| 分享任务画面、允许接管 | 按任务和画面源授权，观看与输入分别确认 | 结束、锁屏、撤销、换源或失去归属时清屏并撤输入。关闭发现默认同时取消未决邀请，提供「断开并撤销」明确收回现有授权 |

**企业登录成功后**，手机以当前会话登记仅可发现的设备记录，使用按环境和账号隔离的应用安装标识。服务端从认证主体派生租户与用户，按归属验证设备绑定，区分稳定设备标识、连接代次和本次邀请。不要使用硬件序列号、名称、IP 或当前连接号来标识长期设备。已有 [bind / attach / desktops / rpc](https://gitlab.sy.soyoung.com/zongkelong/young-admin/-/blob/7b4330c465f4bb78f4942ddd9fa36a9fff52b9c1/src/backend/bisheng/dsh/domain/services/mobile_access.py#L84-L159) 可复用身份与中转设施，旧版 `bind` 可能改变连接归属，因此发现接口不能直接把来路不明的 ID 交给旧绑定逻辑覆盖。优先新增只接受登记、心跳和邀请的轻量入口；手机接受后才启用原连接协商。

**桌面登录成功后**，工作区持有一个账号设备列表订阅，与是否曾打开「手机」无关。拉快照后接收增量，缺号或重连则重拉；无推送时可见窗口低频轮询，有退避。建议首版前台 20 秒心跳、60 秒失效，复用当前服务端在线超时。在线以服务端可达连接为准，iOS 被挂起时显示「已发现 · 请打开手机上的豌豆」，不承诺永远在线。仅首次发现时提示，重连、网络切换和改名更新原条目。出现第二台电脑时沿用单手机单活动电脑约束，换电脑需手机确认并先释放旧授权。

**发现、握手与权限分别记录。** `可见 → 邀请中 → 已连接 → 可派单` 是用户能看到的主路径。任务执行、观看和接管是独立状态。离线未送达的邀请有短有效期，过期不自动重发。邀请只含经核验的设备信息、有效期及请求范围。接受时重验双方登录、环境、租户、账号、设备、邀请编号和连接代次。登出、换租户、设备遗失或被管理员移除时，立刻停止订阅与操作、清理本地缓存并作废授权。旧连接退出不得抹掉重连后的新记录。账号相同但测试与正式环境不同，不互相展示。

## 6. 主窗口中的手机与任务画面

### 侧栏「手机」负责选设备

沿用现有 [PhoneEntry](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/packages/client/ui-wandou/src/client/PhoneControls.tsx#L31-L47)，从「连接手机」改成「手机」。展开后就地显示设备名、是否需要确认、正在执行的任务、是否可看屏。选设备在同一工作区查看能力与当次授权，点「带入对话」给现有输入框增加设备标记，保留草稿。已有任务优先提供「回到任务」。无设备时显示同账号发现说明和「扫码连接其他设备」。宽度不够时在主窗口内切换视图，保留一键返回。

**理解目标和授予权限分开。** [桌面意图识别](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/packages/client/ui-wandou/src/personal-request.ts#L93-L106)已让部分明确指向手机的请求绕开桌面个人清单，见[正反例](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/packages/client/ui-wandou/tests/personal-request.host.spec.ts#L80-L101)。新入口将用户点选的设备作为结构化目标，不能靠对话中的设备名或某段工具输出授权。用户明确说「不要用手机」时取消本轮设备目标。若点选和文本相冲突，在发送前只问一句「这次用电脑，还是用 Pixel 9？」。选择目标后仍检查授权和执行范围。

### 原会话负责派单、跟随和接手

| 时刻 | 卡片显示 | 操作和限制 |
| --- | --- | --- |
| 发送前 | 设备、任务摘要、前台或后台、将共享的内容 | 对缺少授权的目标给一次明确选择。若沿用 [PhoneHost](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/apps/desktop/src/phone-host.ts#L97-L117) 的本机确认，先将确认迁入受信任的原生桥与卡片，缺少同等校验时保留原保护 |
| 已受理 | 目标、步骤、经过时间、停止。卡内可见手机轮廓 | 收到手机执行事件才写「执行中」。不假造百分比。画面未授权时用文字和「申请查看」，没有来源时不画虚构手机内容 |
| 有画面 | 默认小窗，标明「任务屏」「浏览器」「手机主屏」或「豌豆应用内」及更新时间 | 获权后自动展开。点放大移到当前主窗口右侧。窄屏改为卡内大图。原位收起、换会话后停止采集订阅，任务继续 |
| 需要回答 | 同一张卡给选项、自由补充及「在手机上回答」 | 复用原有可见性、焦点、版本和租约。普通追问与风险审批分开，受保护操作留在手机 |
| 人工接手 | 「申请接管 → 电脑控制中 → 交还手机」 | 仅对声明可交互的任务画面显示。手机确认、执行器暂停并回执后才可输入。归还后重新观察，点「继续」才恢复 |
| 结束或失败 | 卡内显示核实过的结果、文件、未完成项、失败原因 | 清屏、释放输入。结果只回原会话一次。已请求停止但未确认时显示「等待手机确认」。投屏断开不能推断任务结束 |

**同一任务只有一个画面订阅者和一个输入权持有者。** 桌面保持 [PhoneHost](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/apps/desktop/src/phone-host.ts) 与窗口显示解耦。原会话 [PhoneTaskCard](https://gitlab.sy.soyoung.com/fe/young-harness/-/blob/8b2c9fa7cabd520d45ce7f26fe477b383402235d/packages/client/ui-wandou/src/client/PhoneTaskCard.tsx) 只保存展示状态，卡片和右侧栏共用一份工作区画面会话。主进程验证来源与用户操作，渲染层只拿受限帧和动作接口。避免直接把现有 [Electron WebContentsView](https://www.electronjs.org/docs/latest/api/web-contents-view) 叠到可滚动消息上，以免遮挡审批、下拉菜单或聊天内容。旧连接弹层保留为兼容入口，主路径不打开它。草稿、滚动锚点、原有消息位置和音视频任务不随视图转移而重置。

### 当前能看到的范围

**独立镜像入口。** 侧栏点已连接手机，选「手机镜像」或「镜像豌豆应用」，在同一窗口显示手机上的确认请求。只读镜像不绑定其他任务的输入权，也不挤入原会话历史。正在接管时先暂停并释放输入，再显示另一个来源。切换到别的手机、离开镜像、锁屏、断开或 iPhone 切到后台时销毁镜像帧。返回原会话只恢复仍获准的任务状态。

| 画面来源 | 现有边界 | V2 建议 |
| --- | --- | --- |
| Android 任务虚拟屏 | [TaskViewSource](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/app/src/main/java/com/wangzan101/mika/device/TaskViewSource.kt#L44-L90)区分任务画面与人工输入，已有任务、屏幕、锁状态检查 | 首选展示，允许按任务申请控制。不能用另一任务或整机画面顶替 |
| Android 内置浏览器 | 当前任务画面源可见，`canControl` 对 Web 为假 | 只读，继续用文字补充需求 |
| Android 整机与新前台执行 | 系统录屏需本人同意，现有普通连接走局域网只读 | 明示「整台手机屏幕可能包含其他内容」。另行授权才共享。默认只给步骤，人工操作回手机进行 |
| iOS 普通应用 | [DeviceLink](https://gitlab.sy.soyoung.com/zongkelong/iyoung/-/blob/7d7bcfa552a5f16ab2c5b9aff9279c515fe44943/ios/HiYoung/Services/DeviceLink.swift#L548-L606)使用 ReplayKit 分享当前 App，要求已有直连，不转音频 | 标明「仅豌豆内」，切后台时清屏。可委派应用内任务，不能承诺操作任意第三方 App |
| Mac 辅助 iPhone | [专用研发通道](../../../ios/Testing/MacControl/README.md)由桌面逐步决策，独立执行器和一次性授权 | 研发版明确选择、独立标识，仅展示真实开放的能力。正式版不启用，不引入 VPN 或脱离 Mac 的跨应用假设 |

跨网先交付步骤和回执。既有 Android 专项分享与桌面向手机分享能力需逐方向核验。只有手机来源、接收端、任务、路由和权限全部绑定的画面才可显示。没有合适通道时显示「当前连接仅支持步骤跟踪」，不得绕过限制改走模型图片接口或长期保存截图。连续帧、验证码、密钥、输入正文不进普通会话、日志或同步记录。

## 7. 发布顺序

首批一起交付同账号发现、现有普通派单迁入主会话、步骤跟踪，以及主模型和看图自动补位。Android 前台执行和企业语音可独立灰度。任务画面先只读、再接管。生图和视频各自在企业接口、计费及回执就绪后启用。**首次使用不要求无线调试，已有增强执行保持原路径**，二者必须分别验收。具体代码改动、失败处理、原型演示和放行条件见[执行清单](../plans/2026-12-24-phone-workspace-v2.md)。
