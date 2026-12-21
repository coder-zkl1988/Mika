# 新氧豌豆（WanDot）原生 iPhone 客户端

使用 SwiftUI、Foundation 和 iOS 系统框架实现。支持 iOS 17 及以上版本。项目和测试使用 Xcode 16 的文件夹同步格式，不需要 CocoaPods、Node 或 Android SDK。当前工程在 Xcode 27.3 和 iOS 27.2 模拟器上验证。

## 从 Orca 运行

在项目根目录内执行。以下命令按 Orca 选中的 iPhone 设备标识构建和覆盖安装。请先发送或保存当前草稿，重新启动会清空尚未发送的输入。

```sh
ORCA=/Applications/Orca.app/Contents/Resources/bin/orca
"$ORCA" emulator devices --json
UDID='替换为目标 iPhone 的 UDID'
"$ORCA" emulator attach "$UDID" --focus --json
xcrun simctl bootstatus "$UDID" -b
xcodebuild -project ios/HiYoung.xcodeproj -scheme HiYoung -configuration Debug \
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath ios/build/local build
xcrun simctl install "$UDID" ios/build/local/Build/Products/Debug-iphonesimulator/WanDot.app
xcrun simctl launch --terminate-running-process "$UDID" com.hiyoung.harness.ios
```

也可以打开 `HiYoung.xcodeproj`，选择 `HiYoung` 方案和目标 iPhone，按 ⌘R。真机安装需要在 Xcode 的 Signing & Capabilities 中配置团队与签名。模拟器应用包不能直接安装在手机上。

## 核心流程

- 聊天顶栏分为三组悬浮控件，输入框、侧栏搜索和设置按钮、回复进度使用相同的背景材质。iOS 26 起使用系统玻璃，较早版本使用系统磨砂材质。开启「降低透明度」时改用不透明背景。
- 左上角打开侧栏，进入「登录企业账号」。开发和测试包使用 `https://harness.sy.soyoung.com`，正式包使用 `https://harness.soyoung.com`。企业地址由构建配置指定，登录时无需填写。
- 系统浏览器完成授权。客户端沿用 Harness 的 `dsh-desktop` 授权协议，在本机回环地址接收一次性回调，校验授权编号和状态后换取会话。登录令牌和个人模型密钥保存在本机钥匙串。
- 「模型配置」展示账号授权的模型，支持选择推理强度。未登录时可以配置个人的 Chat Completions 兼容服务，服务地址需包含对应的 API 前缀，例如 `/v1`。
- 在个人模型设置中填写服务地址和模型 ID 后，可选择「推理强度」并保存。也可点输入框上方的推理按钮，选择会立即保存，下一次发送或重新生成时生效。每个服务地址和模型 ID 分别记忆档位，移除个人模型时一起清除。
- 「默认」省略 `reasoning_effort` 参数，「关闭」发送 `none`。最低、低、中、高、极高、最大分别对应 `minimal`、`low`、`medium`、`high`、`xhigh`、`max`。具体支持哪些档位由服务端决定，不支持时请切回「默认」。
- 在消息上左滑可引用全文，长按后点「选择文字」可只引用选中的片段。同一方的多段引文可分别批注、移除；改引另一方会替换当前引文。引用随会话草稿保留，发送后按 Android 兼容的文本格式同步，编辑重发只替换正文。引用中提到的文件不会作为附件上传。
- 普通问答等待时只显示轻量动画，收到正文或卡片后隐藏。处理附件或调用工具超过一秒时，显示当前在做什么。最近一次回复涉及至少两项操作时可点「查看执行过程」查看步骤和耗时，附件处理合计一项，每次工具调用各一项，模型续答和自动重试不增加操作数。停止或失败时只提示一次，并允许重新生成。进度仅保留在内存中，工具参数和原始结果不会写入历史或同步到云端。
- 新企业对话自动参与同步。进入「云端记录」可以手动刷新，或逐条确认上传「仅本机」的旧会话。历史同步只传送可见消息、标题和附件，不包含个人模型密钥、工具调用、内部推理和未发送的草稿。使用企业模型继续本机对话时，请求会携带上下文。
- 同步在进入前台、网络恢复、写入更改和前台定期刷新时运行。设备通过企业服务交换记录。电脑离线时仍可在手机上阅读已同步的记录。相同会话两端同时编辑时，将有未提交修改的一侧保存为单独会话。
- 每个原件上限为 200 MB（209,715,200 字节）。从「文件」或消息点按附件，首次按需下载并校验 SHA-256，之后可离线预览。从预览页的分享菜单可以另存到系统「文件」。发送给模型的文字摘录与缩放图片独立于同步的原件。当前支持 PDF 和文本摘录、视觉模型图片输入，其他格式只向模型提供文件名。
- 「移除云端记录和原件」保留各设备原有的本地会话和手动另存的文件，清理仅来自云端的副本及缓存。离线时保留待提交的删除指令，下次联网同步后服务端才会执行。登录其他账号后，原企业账号的记录和附件不可见。
- 麦克风按钮按需申请录音和语音识别权限。转写后可编辑，手动发送。首版没有后台常驻服务或 Android 的跨应用操作功能。

## 开发验证

在根目录运行集成测试。脚本需要 Xcode、Python 3.9 及以上版本，以及已安装的 iPhone 模拟器运行时。脚本新建一次性模拟器，使用独立应用标识和仅监听回环地址的测试服务，完成后自动退出服务并删除这台临时设备。输出目录包含 XCTest 结果、调试日志和界面截图。

```sh
./ios/Testing/test-simulator.sh
HIYOUNG_APPEARANCE=dark ./ios/Testing/test-simulator.sh
```

联调服务使用合成的企业身份、模型、附件和电脑端记录。HTTP 服务地址仅对 Debug 模拟器的 `127.0.0.1` 开放。直接在 Xcode 中执行测试时，没有提供测试服务的用例会跳过。正式环境仍需用可访问的企业站点和真实账号完成双端验收。

## 目录

| 路径 | 作用 |
| --- | --- |
| `HiYoung/Domain` | 会话、草稿、登录状态、分页同步和冲突处理 |
| `HiYoung/Services` | 企业接口、模型请求、钥匙串、附件、语音识别 |
| `HiYoung/Views` | 品牌、豌豆动画、侧栏、聊天和设置界面 |
| `HiYoung/Assets.xcassets` | 原生图标和矢量字标。在项目根执行 `swift ios/brand.swift` 可从已有设计资源重新生成 |
| `HiYoungTests`、`HiYoungUITests`、`Testing` | 本地测试、端到端测试、临时服务和启动脚本 |
