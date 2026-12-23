# PC-07 · iPhone Remote Pairing 复测

本流程只用于已经授权的研发机，与正式 App、Android、模型和企业账号无关。从 ios 目录执行。首次准备设备时需要 Mac、USB、已信任的研发签名、开发者模式、解锁和本机系统确认。手机端重新验证只核实开发者服务及两款测试包，不读屏、不输入、不发消息、不自动挂载 DDI。

## 先看结果

| 证据 | 2026-12-23 实测 | 能说明什么 |
| --- | --- | --- |
| 已配对 USB 连接提供首次配对服务 | 通过 | 研发机能收到非写入式握手响应 |
| 随机接收密钥与无凭据样本传递 | 通过 | 这次启动的手机验证包能解开 Mac 生成的密文 |
| 系统同意后的真实配对和第二条 USB 连接 | 通过 | 同一份新记录重新解析后通过 pair-verify，第二次没有创建或修复配对 |
| 手机接收并调用原生库 | 通过 | 手机收到记录，原生库接受其格式，并建立本机 TCP 连接 |
| 第 5 版覆盖安装、钥匙串读取 | 通过 | 两个测试包构建号均为 5，宿主重启后仍可读取第 4 版保存的记录，本轮未新建配对 |
| 本机 Bonjour 端口识别 | 通过 | 有线复测及拔线手动检查均收到本机 49152 端口声明。来源为 bonjour，端口数值碰巧等于默认值 |
| 本机回环握手 | 未通过 | 设备内 IPv4、IPv6 回环及本机 Wi-Fi IPv4 的无凭据检查都在握手阶段收到连接重置 |
| 手机端配对认证、Lockdown、DDI、两个测试包 | 未通过或未到达 | 手机报告配对未完成，清理确认。Mac 的镜像可用状态不能用来补记本次端上步骤 |
| 脱离 Mac 的手机读屏、点按、滚动、中文输入 | 未验收 | [专用链接协作](../README.md)和 Mac 启动的 XCTest 有独立记录 |

## 第 5 版真机时间线

2026-12-23，北京时间，iOS 26.6，使用现有钥匙串记录。App 只向本机地址发起开发者连接，不使用 Mac 转发。Mac 接线期间运行的诊断和手机拔线期间的报告分开保存、分开核实。

| 时间 | 观察 | 结论 |
| --- | --- | --- |
| 17:43:04.95～17:43:09.77 | 第一次启动停在发现阶段，未选择端口，也未消费配对材料。报告为 unknown | 该次不能判断权限、握手或记录状态。未将其归因为权限拒绝 |
| 17:43:43.57～17:43:48.44 | 重启宿主再测，remembered、received、tunnelReached 为真，portSource 为 bonjour，defaultPort 为真 | 钥匙串可读、Bonjour 和 TCP 成功，认证未通过，清理完成 |
| 17:46:12.21～17:46:39.12 | Mac 的 USB 观察记录断开 26.91 秒。期间未从 Mac 启动 App 或触发验证 | 手机检查在该区间内开始并完成。Wi-Fi 路径可用，以便观察 Bonjour，不属于完全离线测试 |
| 17:46:17.08～17:46:21.91 | 手机选择「仅验证本机配对」，耗时 4.83 秒，供电为电池。仍为本机回环、Bonjour、49152。认证未通过，清理已确认 | 拔线时独立完成了发现与连接尝试。尚未形成有效的手机开发者会话 |

**结论边界**。三次不携带凭据的独立对照都报告 connection reset，说明这三条路径的协议握手在凭据验证前就可能中断。主流程的 pairing 错误会合并握手和凭据校验错误，单凭该错误无法判断记录无效或系统为何重置。未检测到参考实现的本机开发者 VPN 路由，因此尚未验证 10.7.0.1 路线。未安装 VPN、改变网络配置、重复配对、读取其他应用内容或执行输入动作。后续优先使用已有记录，在受信任的本机开发者路由就绪后重测。

离线用例在不发布服务、不连接网络的情况下将合成地址传给同一段端口筛选逻辑。验证非默认端口 54789、重复记录、冲突端口、IPv4/IPv6、其他设备地址、异常长度和服务发现失败。真实手机本轮只公布 49152，未在真机上观察到端口变化。

## 记录仍在手机时

查看当前手机报告不会启动进程。只读取测试宿主自己的固定状态文件。

~~~sh
python3 -B Testing/Standalone/Pairing/usb.py status
~~~

需验证独立认证时，先在已接线的 Mac 上执行第一条命令。拔线并等待两秒，手机端保持 Wi-Fi 开启以验证服务发现，在「豌豆单机」顶部选择「仅验证本机配对」。看到结果再等两秒，接回 USB 并解锁。观察结束后执行第二条命令读取同一次测试。每次开始新的观察会覆盖原 USB 时间窗。

~~~sh
python3 -B Testing/Standalone/lab.py watch --seconds 900
python3 -B Testing/Standalone/Pairing/usb.py status --require-usb-gap
~~~

- usbWindowContainsRun 表示报告时间落在同一次 USB 断开区间，unpluggedCheck 还要求电池供电、重新验证且已清理。unpluggedPairingVerified 需要手机认证成功。unpluggedDeveloperReady 还需确认 Lockdown、DDI 以及两个测试应用。严格检查未就绪返回退出码 3。
- 「开始拔线验证」只做两个自有 App 的协作，不能用该按钮的结果验收 Remote Pairing。

- 「豌豆单机」只在内存里临时保留新记录，最多 30 分钟。应用进程结束、锁屏保护生效或主动清除会结束临时授权。内存中的记录未保存时，不要重装或重启宿主。报告描述当时的结果，不保证记录此刻仍在内存。
- 要在以后重新验证，设备所有者可以在手机选择「记住到这台 iPhone」，再选「仅存入这台 iPhone 的钥匙串」。测试 App 使用独立的非同步钥匙串项，只在本设备解锁后可读。存储与验证结果分开，保存后仍需主动发起操作。
- 选择「仅验证本机配对」。第 5 版会请求本地网络发现权限，用 Bonjour 查找本机公布的 _remotepairing._tcp 服务。只采纳地址与手机本地接口匹配的端口，不向局域网的其他设备发配对记录。若同时得到冲突端口则停止。没有看到声明时，仅使用同一路线近期验证过的端口或固定的 49152，并记录来源。拒绝本地网络权限会影响服务发现。
- 本机路由使用 [LocalDevVPN 默认配置](https://github.com/jkcoxson/LocalDevVPN/blob/7b4ebe74c4/LocalDevVPN/Constants.swift)的 10.7.1.1/32 接口和 10.7.0.1/32 对端，限对应的活动 utun 接口。只有该接口命中时才评估 VPN 地址，其余情况只检查本机回环。接口命中不保证 VPN 已正确配置。若要使用已有的受信任本机开发者 VPN，由机主在手机核实路由后启用，勿在不明 VPN 上尝试。此次未安装或更改网络配置。
- 维护者在[下载说明](https://github.com/jkcoxson/LocalDevVPN/blob/7b4ebe74c4/README.md#download)中说明已下架。曾经下载的用户可检查已购记录。自行构建需要相应的 Apple 开发权限和签名，本轮通配 QA 描述文件不含 Network Extension 权限。
- 要核对拔线配对，按[现场拔线步骤](../README.md)开启 USB 观察，断开 USB，在手机上选择「仅验证本机配对」。首次发现保留 Wi-Fi，验证结束后接线读回。网络中断另行测试。读屏或输入仍需分别选择并确认。若清理未确认、来源不明或验证失败，不发起后续动作。

## 初次配对

已有可用记录时略过本节。先按[研发包准备](../README.md)构建静态库，签名安装双测试包。工具复用同一版本的 Rust 和已固定的 idevice 源码，需要本地 Cargo 缓存。所有命令均不接收私钥、密码、配对原文或 Apple ID。

~~~sh
python3 -B Testing/phone-preflight.py --probe
python3 -B Testing/Standalone/Pairing/build.py
python3 -B Testing/Standalone/Pairing/test_usb.py
uv run --no-project --python 3.14 --with pymobiledevice3==11.82.0 python -B Testing/Standalone/Pairing/usb.py probe
python3 -B Testing/Standalone/Pairing/usb.py transfer
~~~

probe 仅通过 Mac 已配对的 USB 开发者通道检查首次握手。transfer 只传递固定测试样本，未创建新授权。接着在设备所有者同意后单独执行一次真实配对。仅在手机上核实对应的「Mika QA」系统提示，锁屏密码只在手机输入。拒绝或超时会停止，工具不会自动重新申请。

~~~sh
uv run --no-project --python 3.14 --with pymobiledevice3==11.82.0 python -B Testing/Standalone/Pairing/usb.py pair
~~~

[Mac 工具](Host.rs)在内存生成单独的 RP 记录，通过第二条 USB 连接只做验证。记录经同步回调交给 [Apple Security 框架](https://developer.apple.com/documentation/security/using-keys-for-encryption)，加密给本次手机进程生成的一次性接收密钥。Python 只转交公开接收参数和密文，私有临时目录会自动清理。手机从沙盒 tmp 读取密文，解开后删除临时文件。没有导出系统 USB 配对文件，未将明文存入版本库、日志或参数。操作系统、原生框架的临时内存副本不做绝对清零承诺。

## 诊断与清理

- 查看 stage、received、tunnelReached、verified、lockdownReady、ddiMounted、appsConfirmed 和 cleanup。tunnelReached 只表示 TCP 连接，verified 代表端上 pair-verify。清理已确认且所有阶段通过才输出 developerReady。退出码 3 表示某项尚未通过。USB 二次验证状态与手机端状态分开记录。
- 脚本的 recheck 只在报告明确表明凭据已记住时重新启动测试宿主。第 4 版没有写入这个标记，优先在手机上发起。若已通过手机确认保存并更新到第 5 版，先在手机验证一次。没有临时记录时不自动重配。
- 可选的无凭据诊断使用同一设备库。每次只检查 49152，默认地址 127.0.0.1，可显式选择 ::1 或这台 iPhone 自己的 Wi-Fi IPv4 地址。Wi-Fi 对照只绑定本机已分配的私网地址，源地址与目的地址必须相同。没有外部主机参数。先确保测试包构建完成，且没有正在执行的清单任务。下列命令临时替换测试清单，结束时自动恢复，不替换「豌豆单机」。诊断不持有任何配对记录，不执行认证或配对。若中途拔线，重连后先恢复测试清单再做其他操作。

~~~sh
python3 -B Testing/Standalone/Pairing/build.py --service
python3 -B Testing/Standalone/Pairing/service.py
python3 -B Testing/Standalone/Pairing/service.py --ipv6-only
python3 -B Testing/Standalone/Pairing/service.py --self-wifi
~~~

无凭据诊断返回 0 表示握手收到有效响应，6 表示 TCP 连接被重置。该命令的结果不代表认证结果。

- 测试结束后，机主可点「清除本应用的记录」，同时移除该应用的临时记录和专用钥匙串项。它不会撤销系统侧既有信任关系。卸载测试 App 前先清除记录，卸载本身不能保证清除钥匙串。不要删除其他设备或应用的信任记录。
- 正式包由[归档检查](../../check-phone-archive.py)排除配对文件名、诊断入口、服务发现标记和研发组件。重新安装测试包可能结束当前临时会话，必须先核实保存状态。
