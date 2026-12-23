# iPhone 研发验证与公开包隔离

本目录属于 PhoneResearch UI 测试目标。[单机实验](../Testing/Standalone/README.md)另行编译只读桥和一次性回执代码。手机独立实验限研发测试包。Mac 辅助模式另含经机主确认的应用只读路径。正式 HiYoung 应用没有反向依赖，也不会启动 Runner。Mac 上运行成功的 UI 测试不构成手机独立操作的证据。

## 第一阶段 · Mac 辅助模式

请先看 [Mac 辅助 iPhone 的准备、授权和真机验收](../Testing/MacControl/README.md)。MIKA_MAC_USB 只对 PhoneResearch 的 Debug 真机目标生效，包名使用独立 macusb 后缀。开启此模式时关闭 MIKA_COREDEVICE，使用系统 XCTest 和仅 Mac 本地运行的 Python 适配器。执行器没有网络监听端口，不依赖下文独立运行实验的第三方库。可写范围为测试清单。系统计算器及机主已打开的授权页面限只读。下文的 Rust、VPN 和手机端自举属于独立实验。

## 来源与分发记录

| 组件 | 版本与来源 | 许可和补丁 | 使用范围 |
| --- | --- | --- | --- |
| 本机工具、提案审核、测试代码 | Mika 工作树，基线 d8a9c302a，独立 Swift 实现 | 沿用本仓库许可，无第三方补丁 | HiYoung 中只包含公开系统动作 |
| SwiftUI、Vision、PhotosUI、EventKitUI、UIKit | Apple 系统框架，Xcode 27.3，部署目标 iOS 17+ | 按 Apple SDK 条款使用，不重新分发 SDK | 模型输入需用户确认。日历通过系统编辑器，无需读取日历库 |
| PhoneResearch、XCTest | 独立 UI 测试目标及 Xcode 测试运行器 | Apple 测试框架，无第三方补丁 | 限授权研发设备，独立测试签名，SKIP_INSTALL，禁止随产品分发 |
| dsh-Go 原生库 | 9e3c1e2ef，idevice 3854a5df，Rust 1.99.1 | AGPL-3.0-only，含固定上游补丁。上游 idevice 的 MIT 许可不覆盖整套组件 | 仅启用开关的 PhoneResearch Debug 真机测试包及手工编译的单机研发宿主。禁止随正式包分发，另行分发前核对许可义务 |
| Mac 侧 CoreDevice 验证 | pymobiledevice3 11.82.0、Pillow 13.0.0、Apple Vision、同版本 idevice | 开发机本地工具，相关源码和许可清单与 iPhone 交付物分开 | 不进入 HiYoung 应用或 Android |

## 在隔离环境执行

从 ios 目录运行。模拟器使用空白测试设备和单独包名。不要在个人账号、有真实草稿或业务数据的设备运行 UI 测试。系统编辑器测试要求模拟器能访问本仓库的本地测试服务，使用系统取消按钮，不发送、不写入日历。

~~~sh
python3 Testing/phone-preflight.py --probe
# 下一条仅在有空白测试模拟器时执行。SIMULATOR_ID 为该模拟器的标识。
xcodebuild -project HiYoung.xcodeproj -scheme PhoneResearch -configuration Debug \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -parallel-testing-enabled NO \
  -derivedDataPath "$PWD/build/research" HIYOUNG_BUNDLE_SUFFIX=.phoneqa \
  -only-testing:PhoneResearch/PhoneResearchTests/testReadAndEditOwnDraftWithoutSending \
  -only-testing:PhoneResearch/PhoneResearchTests/testChineseDraftAndCancel test
~~~

不带参数时预检仅读取 Xcode 设备清单。开发者隧道按需建立，清单的 disconnected 可能是空闲状态。加 --probe 后只对已配对的实体 iPhone 查询当前锁屏状态、开发者模式和 DDI 服务是否可用。不会创建新配对、输出标识或保存原始清单。预检不验证开发者 App 信任、端上 Remote Pairing、读屏、输入或脱离电脑运行。

### 在授权的实体测试机上复测

从 ios 目录执行。使用隔离包名，不能省略 HIYOUNG_BUNDLE_SUFFIX。下面的空权限文件仅用于没有推送能力的开发测试描述文件，不改动正式包的推送设置。设备和团队标识仅从本机环境读取，不要写入仓库。仅在目标测试包没有用户数据时执行。

~~~sh
python3 -B Testing/test_phone_preflight.py
python3 Testing/phone-preflight.py --probe
mkdir -p build/physical
python3 -c 'import plistlib,pathlib; pathlib.Path("build/physical/Empty.entitlements").write_bytes(plistlib.dumps({}))'
xcodebuild -project HiYoung.xcodeproj -scheme PhoneResearch -configuration Debug \
  -destination "platform=iOS,id=$DEVICE_ID" -derivedDataPath "$PWD/build/physical/dd" \
  -parallel-testing-enabled NO DEVELOPMENT_TEAM="$TEAM_ID" \
  CODE_SIGN_ENTITLEMENTS=build/physical/Empty.entitlements HIYOUNG_BUNDLE_SUFFIX=.phoneqa \
  -only-testing:PhoneResearch/PhoneResearchTests/testReadAndEditOwnDraftWithoutSending \
  -only-testing:PhoneResearch/PhoneResearchTests/testChineseDraftAndCancel test
~~~

若 Xcode 提示 Developer App Certificate is not trusted，先在 iPhone「设置 → 通用 → VPN 与设备管理 → 开发者 App」核对开发者账号，由设备所有者确认信任。不能用重新配对代替信任。启动成功后，第一项只读取测试输入框的截图并用 Vision 匹配随机编号，第二项核实中文输入、修改和取消后回读。两个测试均不发送消息，不代表端上独立运行。

### 显示“无法验证 App，需要互联网连接”

设备连接和应用在线验证是两条独立链路。Xcode 的“证书不受信任”可能同时涵盖在线授权未完成。若 iOS 返回 0xe8008026，先核对应用的签名和描述文件，再确认手机能直连 [Apple 的验证服务](https://developer.apple.com/help/account/provisioning-profiles/provisioning-profile-updates/)（ppq.apple.com，TCP 443）。Mac 能访问不能证明手机可访问。

本次测试中，手机的 online-auth-agent 经 Wi-Fi 代理连接被拒绝，网络错误为 -1004，底层错误为 61，连接在 TLS 握手前失败。可保留 USB，临时改用可联网的蜂窝数据或无需代理的 Wi-Fi，在手机上重新验证开发者 App。若代理由组织管理，请联系管理员恢复该代理并允许 Apple 验证服务。不要删除证书、移除管理配置或重置设备。验证后仍需实际运行测试包和测试 Runner。

需要验证完整模拟器流程时，另开终端从 ios 目录运行以下命令。先启动 fixture 并保留进程，复制其输出的本机地址，结束后用 Ctrl+C 停止。

~~~sh
python3 Testing/harness_fixture.py
~~~

~~~sh
export TEST_RUNNER_HIYOUNG_TEST_ORIGIN="http://127.0.0.1:$FIXTURE_PORT"
xcrun simctl spawn "$SIMULATOR_ID" launchctl setenv HIYOUNG_TEST_ORIGIN "$TEST_RUNNER_HIYOUNG_TEST_ORIGIN"
xcodebuild -project HiYoung.xcodeproj -scheme PhoneResearch -configuration Debug \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" -parallel-testing-enabled NO \
  -derivedDataPath "$PWD/build/research" HIYOUNG_BUNDLE_SUFFIX=.editorqa test
~~~

真机验证需在 Xcode 选择团队获准的开发签名和独立测试包名。先确认硬件与系统版本、USB 信任、开发者模式和连接。分别记录 Mac 辅助、端上独立、读屏、操作、中文回读、断线及清除凭据的结果。未测试项不得用模拟器结果替代。

## PC-09 编译与复测

2026-12-23 在 iOS 26.6 实机、Xcode 27.3 上，**Mac 辅助 CoreDevice 可以跨 App 读屏，当前交互显示链路不可用**。独立的 XCTest 对照可点击、滚动并输入中文。两者都没有证明脱离 Mac 后可以运行。

### 1. 构建 iPhone 研发组件

从 ios 目录执行。需要同级 dsh-Go 工作树的固定组件版本，或给准备脚本传入 --dsh-root。脚本用 rustup which 定位工具，不依赖默认 stable 的状态或 Homebrew 的 rustc。首次联网下载需要完整的 Cargo 元数据；已有缓存时可加 --offline。可用 --archive 指定经过固定 SHA-256 校验的上游归档。

~~~sh
rustup toolchain install 1.99.1 --profile minimal --no-self-update
rustup target add --toolchain 1.99.1 aarch64-apple-ios
rustup target list --installed --toolchain 1.99.1
python3 -B Testing/prepare-phone-core.py
(cd build/PhoneCore && shasum -a 256 --check CHECKSUMS.sha256)
~~~

[准备脚本](../Testing/prepare-phone-core.py) 校验组件版本、上游归档、补丁、架构和六个导出符号，按 iOS 17.0 构建，暂存于 build/PhoneCore。不要将静态库、头文件、配对信息、签名描述文件或设备日志提交到仓库。依赖清单、许可和源版本由测试目标的构建阶段核验并装入 PhoneCoreNotices。

### 2. 真机执行 Swift 与 Rust 接口测试

沿用前文授权设备与独立测试签名，使用已创建的 build/physical/Empty.entitlements。开关默认关闭，只对 PhoneResearch 的 Debug 真机配置生效。以下四项测试使用无效输入和临时合成数据，包括原生线程启动与释放、旧句柄拒绝及版本和许可核对，不读取真实配对材料。

~~~sh
xcodebuild -project HiYoung.xcodeproj -scheme PhoneResearch -configuration Debug \
  -destination "platform=iOS,id=$DEVICE_ID" -derivedDataPath "$PWD/build/pc09/derived" \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_ENTITLEMENTS=build/physical/Empty.entitlements \
  HIYOUNG_BUNDLE_SUFFIX=.phoneqa MIKA_COREDEVICE=YES -parallel-testing-enabled NO \
  -only-testing:PhoneResearch/CoreDeviceProbeTests test
~~~

[Swift 桥](CoreDeviceProbe.swift) 只开放只读请求，配对缓冲区由调用方显式提供，不会从系统或环境自动提取。沿用设备发来的原生帧编号。Mac 的 USB 配对和开发证书不等同于已导入 Remote Pairing。研发宿主已用真实记录调用端上桥，默认回环握手未通过，尚未进入可读屏的开发者会话。

### 3. 独立的 Mac 辅助 CoreDevice 读屏

使用测试专用手机，保持解锁。已安装的 .phoneqa 开发包需要通配开发描述文件。下列安装步骤仅覆盖 .pc09origin 和 .pc09fixture 两个无账号测试 App，测试结束后可删除。使用新会话重启这两个测试 App，不要在测试中切换应用。测试用的是 macOS 的已配对开发者隧道，不创建新的配对或 VPN。

~~~sh
python3 -B Testing/PC09/build-host.py
python3 -B Testing/PC09/install-fixture.py
python3 Testing/phone-preflight.py --probe
uv run --no-project --python 3.14 --with pymobiledevice3==11.82.0 --with Pillow==13.0.0 \
  python -B Testing/PC09/test_verify.py
uv run --no-project --python 3.14 --with pymobiledevice3==11.82.0 --with Pillow==13.0.0 \
  python -B Testing/PC09/verify.py
~~~

[验证脚本](../Testing/PC09/verify.py) 用 CoreDevice AppService 查询两个标识并分别启动，ScreenCaptureService 各取一张新 PNG，Mac 的 Vision 在内存中匹配每个 App 不同的随机编号。没有读写其他 App 的私有容器。只对读取做有限重试。截图、应用列表、OCR 原文不会写入报告。

默认仅验证读屏。明确授权测试手势后，可在最后一条命令的 verify.py 后加 --exercise。若显示服务的 supportedFeatures 为 0 或客户端不支持当前系统，返回 READ_ONLY、退出码 3，不进入交互会话。其他错误返回非零并停止。支持时才在独占会话中核实按钮点击、滚动和输入框焦点；该脚本不输入正文、不访问剪贴板。协商时申请系统显示服务所需媒体通道，不读取系统音频，不保存媒体。只停止本轮会话的标识符，清理失败须人工核实。即使成功也不能据此认定中英文输入通过。

### 4. PC-10 独立对照

重新开始独立样例，不能用来自动补做 CoreDevice 的上一次动作。两个测试 App 需预先安装。对照只通过 XCTest 运行，测试包虽链接静态库，这两项不调用 CoreDevice 操作。

~~~sh
xcodebuild -project HiYoung.xcodeproj -scheme PhoneResearch -configuration Debug \
  -destination "platform=iOS,id=$DEVICE_ID" -derivedDataPath "$PWD/build/pc09/derived" \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGN_ENTITLEMENTS=build/physical/Empty.entitlements \
  HIYOUNG_BUNDLE_SUFFIX=.phoneqa MIKA_COREDEVICE=YES -parallel-testing-enabled NO \
  -only-testing:PhoneResearch/FixtureControlTests test
~~~

[对照测试](FixtureControlTests.swift) 检查旧目标、前台标识、敏感框拦截和点击次数。滚动须让第一行离开可操作区域，输入“你好”后须同时得到页面 MATCH 状态和输入框精确回读。目标失去前台会立即作废标识。没有发送、发布或付款操作。

## PC-07 / PC-10 / PC-11 手机独立验证

参照[拔线验证步骤](../Testing/Standalone/README.md)。实验 App 有独立包名，代码位于 Testing/Standalone，不加入公开目标。仅使用本地端点，读屏与输入分别从手机确认，配对材料按单次调用读取，执行器只对预先定义的自有清单执行固定操作。执行器未被手机取用时不能依据其安装状态判断可用。

2026-12-23，iOS 26.6 的连线对照显示约 2.25 秒完成清单往返，在后台约 0.82 秒时仍可取样。新签名的 PhoneResearch 真机复测 6 项通过，含 4 项桥接测试、清单点击滚动与中文回读对照、清单六位数截图识别对照。以上对照均由 Mac 发起。

2026-12-23 16:43 的真机拔线测试由手机手动发起。USB 断开 26.79 秒，手机在其中完成 2.25 秒的清单回传，后台第 0.80 秒有响应。清单端首次供电合并判断未通过。第 3 版已将打开、激活、回传三次电源读数分开，在前台开始计算，另行监测 Wi‑Fi 路径。手机独立开发者会话、拔线读屏、点击、滚动和中文输入仍待验收。

2026-12-23 的 [Remote Pairing 实验](../Testing/Standalone/Pairing/README.md)完成了系统确认、真实记录二次 USB 验证与加密交付。手机默认回环只能建立 TCP 连接，独立的无凭据协议握手也未通过。研发宿主只在设备所有者明确选择后保存到本机钥匙串。本次创建了新的研发配对，未移除既有信任，未安装 VPN 或改动网络配置。

第 5 版已覆盖安装。确认两款 App 的构建号均为 5，机主选择保存的钥匙串记录在重启后仍可读。17:46 拔线 26.91 秒，在手机上完成 4.83 秒的重新验证。Bonjour 命中了本机公布的 49152，TCP 可达，认证未通过。另用无凭据诊断分别检查本机 IPv4 回环、IPv6 回环、Wi-Fi 地址，均在握手阶段收到连接重置，已恢复标准清单。使用[严格检查](../Testing/Standalone/Pairing/README.md)区分断开 USB、认证、开发者服务就绪三个结果。

## 检查公开归档

~~~sh
xcodebuild -project HiYoung.xcodeproj -scheme HiYoung -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$PWD/build/Public.xcarchive" \
  CODE_SIGNING_ALLOWED=NO archive
python3 Testing/check-phone-archive.py build/Public.xcarchive --unsigned
~~~

未签名检查覆盖产品内容、测试包和已知研发符号。正式签名后使用实际归档路径重跑，去掉 --unsigned，检查签名及敏感 entitlement。该检查不能证明苹果审核通过，也不能替代人工复核新增依赖和权限。
