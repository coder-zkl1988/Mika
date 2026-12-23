# iPhone 拔线验证（PC-07、PC-10、PC-11）

这套验证只用于授权研发机。它用两个开发签名 App 和一个测试执行器区分三种能力。正式豌豆、Android 和服务端均不依赖这里的代码。脚本在 ios 目录运行。

| 手机上选择的操作 | 需要的准备 | 成功证据 | 不能据此判定 |
| --- | --- | --- | --- |
| 开始拔线验证 | 已装「豌豆单机」与「单机清单」，不用网络、配对文件或测试执行器 | 手机手动发起，发起端进入后台。清单收到一次性编号并计算，45 秒内返回。系统报告的来源、编号、求和结果及两端供电状态通过检查 | 自动读取或操控不支持专用链接的应用 |
| 开发者诊断 → 用本机配对记录验证读屏 | 另需本机有效 Remote Pairing、可达开发者服务及已就绪的 DDI | 真实端上 CoreDevice 会话查到两个包。清单单独生成新六位数，后台只取一次画面，Vision 只保留对应标识。清单回传前已识别，回传后精确匹配且会话关闭 | 点击、滚动、输入或持续后台运行 |
| 开发者诊断 → 验证清单点击、滚动和输入 | 同上，另需本次签名安装的 PhoneResearch 执行器和设备允许 UI 自动化 | 固定执行器检查发起页本轮标识，在清单验证一次点击、第一行滚出视图、输入框焦点、“你好”精确回读和发起页恢复。主程序核对本轮加密回执与关闭事件 | CoreDevice HID 输入、控制任意应用、账号安全或长期稳定性 |

## 真实开发者连接

首次建立信任、USB 二次验证、端上认证以及出现问题后的处理，请见 [Remote Pairing 专项说明](Pairing/README.md)。需要更新验证宿主时，先确认现有临时记录已由机主选择保存或不再需要。普通链接协作始终不需要配对记录。

## 研发准备

1. 参照[研发说明](../../PhoneResearch/README.md)准备固定的 arm64 静态库、许可文件、签名 .phoneqa 包及专用测试机。只用对应测试机的通配开发描述文件。脚本不替换正式应用，不重置配对，不安装 VPN，不自动生成或导出任何配对记录。
2. 在 ios 目录运行下面的命令。安装只覆盖两个自有测试包 .pc11start 和 .pc11board。验证结束前保留这两款应用，否则容器里的最近一次报告也会被删除。

~~~sh
python3 -B Testing/phone-preflight.py --probe
python3 -B Testing/Standalone/test_lab.py
python3 -B Testing/Standalone/lab.py install
python3 -B Testing/Standalone/lab.py control
~~~

安装会重新编译两个 App，执行 Swift 协议校验，核验原生库和许可文件摘要。它复用 build/pc09/derived 下的 QA 通配描述文件及系统钥匙串签名。只做编译时将 install 换为 build。control 由 Mac 发起，手机通过专用链接往返。第一次启动如遇 iOS 联网提示，请由设备所有者按意愿选择。普通协作不依赖对外联网。超时后先读 read-control 看结果，脚本不会重发操作。

3. 若需要输入对照，先装两款测试包，再用下列真机命令构建和安装执行器。该对照将结束两个测试进程，请勿在手机手动验证期间运行。不要把 Team、设备号或签名详情写入文档。命令使用研发说明中同一套本机环境变量。

~~~sh
xcodebuild -project HiYoung.xcodeproj -scheme PhoneResearch -configuration Debug \
  -destination "platform=iOS,id=$DEVICE_ID" -derivedDataPath "$PWD/build/pc11/signed" \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_ENTITLEMENTS=build/physical/Empty.entitlements \
  HIYOUNG_BUNDLE_SUFFIX=.phoneqa MIKA_COREDEVICE=YES -parallel-testing-enabled NO \
  -only-testing:PhoneResearch/CoreDeviceProbeTests \
  -only-testing:PhoneResearch/PhoneRunnerUITests/testConnectedBoardControl \
  -only-testing:PhoneResearch/PhoneRunnerUITests/testConnectedMarkerControl test
~~~

连线的读屏对照以 XCTest 获取清单图片，复用[标记识别](../../PhoneResearch/BoardMarker.swift)，与清单无障碍标签的六位数对照。此项不使用真实端上 CoreDevice 连接。连线输入对照和手机发起走不同入口。连线对照没有资格写入手机的手动输入报告。只在手机主动选择输入时，通过本机 Rust 组件指定 PhoneRunnerUITests/testServe。入口只执行一次固定测试，不提供远程命令接口，也不开放自定义目标、任意文本、网络监听或业务操作。两条路线都要检查前台、清单随机编号、非敏感输入框以及点击和输入结果。目标变化时停止。操作结果未知时先核实，不跨路线重放。

## 现场拔线

1. 结束 Xcode 的调试和 UI 测试，保持手机解锁。为排除 Wi‑Fi 调试，在 iPhone 设置中临时关闭 Wi‑Fi。首次开发者证书验证应在此之前完成。短时后台取样使用 [UIApplication 后台任务](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time)，到期或结束后立即归还。不要为了这个测试移除管理配置或其他授权。
2. 建议先在 Mac 启动以下观察。它只在开始时识别测试机，随后只读 Mac 的 USB 设备树，记录插拔时间与布尔状态。它不会向手机发送启动或交互指令。每次新的观察会覆盖上次 USB 时间窗。手机和 Mac 的时间需要一致。

~~~sh
python3 -B Testing/Standalone/lab.py watch --seconds 600
~~~

3. 拔掉数据线，离开无线充电器。等待两秒，在手机桌面打开「豌豆单机」，确保供电显示为「电池」。要排除 Wi‑Fi 调试，请确认「Wi-Fi 路径」显示为「不可用」。验证 Bonjour 端口发现时改用[仅验证本机配对的步骤](Pairing/README.md)，保留 Wi-Fi，分开记录。需要验证冷启动时先从应用切换器退出两款测试 App，再从手机打开。不要点开「单机清单」代替发起，也不要把连线对照的历史结果当作本次结果。
4. 先点「开始拔线验证」。等待自动返回并看到结果。若另做读屏或输入，按表格逐项从手机单独确认。只在无私人数据的测试环境操作，保持清单在前台直到自动返回。不要将配对文件发给他人、模型或聊天工具。未经专门授权，不生成新信任关系。可在手机选择「使用已接收的本机记录」，也可单次选择由设备所有者提供的本地文件，避免云盘、剪贴板和同步目录。每次读屏与输入都需重新选择并确认，脚本不接收配对文件路径或凭据参数。
5. 显示最终结果后再等两秒，再接回 USB，保持解锁。按实际做过的项目读回报告。完成后可恢复原 Wi‑Fi 状态。

~~~sh
python3 -B Testing/Standalone/lab.py read-manual --require-usb-gap
python3 -B Testing/Standalone/lab.py read-screen --require-usb-gap
python3 -B Testing/Standalone/lab.py read-input --require-usb-gap
~~~

## 结果解释

- 报告只从「豌豆单机」开发包自己的容器读回。每类只保留最近一轮，临时副本在读取后删除。字段只输出允许的状态、布尔值、时间和统计信息。首版试验数据必须额外指定 --legacy，绝不自动回退到旧报告。
- manualUnpowered 表示手机手动执行且取样时未接电源。usbWindowContainsRun 单独判断本轮起止时间是否完整落在 Mac 观察到的同一次 USB 断开区间。usbGapMatched 还要求手动任务往返完成、供电检查通过。电池状态单独不能证明 USB 已断开。wifiPathAtStart 和 wifiPathAtReturn 从系统的 Wi‑Fi 路径监视器读取，只记录能否使用该接口，不输出 IP 地址或发送探测请求。仅凭接口有地址不能判断是否正在通过 Wi‑Fi 调试。若未开观察，仍可去掉 --require-usb-gap 查看本机报告，并单独记录证据缺口。
- 第 3 版将清单收到链接时的供电读数 onOpen 和恢复前台后的 active、回传之前的 beforeReply 分开。onOpen 可能发生在应用恢复之前，此时只作诊断。进入前台后固定等待 250 毫秒，再首次采样并开始计算。两次正式采样均须显示电池供电，期间如检测到外接供电或未知状态，interrupted 为真，本次不通过。旧版合并读数无法反推单个采样值，不能事后推定为通过。
- backgroundGranted 记录短时后台任务是否获得有效标识。backgroundSample 表示进入后台后实际执行到采样点的秒数。它不是系统承诺的后台时长，不证明已实现 iOS 26 持续任务、长期运行、锁屏后执行或进程重启恢复。
- screenConfirmed 只对真实截图标识核验并完成关闭的场景成立。inputConfirmed 只对手机发起、执行器返回当前任务完成回执且清理确认的场景成立。退出码 3 代表未通过指定条件。报告缺失、时间窗口不匹配、配对校验失败及未确认清理都不应算成功。
- 第 5 版支持在「仅验证本机配对」时通过 Bonjour 核实手机公布的端口。读屏与输入使用同一路线最近验证过的端口，未核实时使用默认的 49152。仅在检测到受支持的本机隧道接口时选择 10.7.0.1，否则只尝试 127.0.0.1。端口可达不代表服务身份已确认。相同 Wi‑Fi 上其他设备不能作为目标。开发者连接未就绪时不自动挂载 DDI，不更换路线，也不使用 Mac 的 USB 信任代替 Remote Pairing。
- 出错时只展示已知原因。record 表示所选本地文件未能读取，pairing 表示配对未就绪，tunnel 表示开发者隧道未接通，ddi 表示镜像或服务未就绪，runner 要核对签名与安装。session、receipt 或 cleanup 提示会话、回执或清理未确认，请先核实手机当前状态。不能按失败自动重放输入。
- [研发宿主](Controller.swift)、[读屏](ReadSample.swift)、[XCTest 启动](InputSample.swift)、[固定执行器](../../PhoneResearch/PhoneRunnerUITests.swift)与[报告校验](lab.py)独立于正式应用。测试完成后可以删除两个测试 App 与测试执行器。公开归档需再运行[隔离检查](../check-phone-archive.py)。
