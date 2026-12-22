# 免责声明与数据隐私

简体中文 | [English](disclaimer.en.md)

## Beta 说明

- 这是早期公开测试版，功能和界面还在快速变化，升级时可能有不兼容的改动。
- 目前主要在一台安卓 14 手机上测试过。别的安卓版本、别的手机上可能遇到没见过的问题，欢迎[反馈](../.github/CONTRIBUTING.zh-CN.md#报告问题)。
- WanDot 会替你操作第三方 App 和网站，请先读下面的免责声明。

## 免责声明

- 用自动化方式操作第三方 App 和网站，可能违反它们的用户协议，有被限制功能、封号的风险。请自行判断、自担风险。
- 你同意的动作（以及自主模式下 WanDot 替你做的动作）由你负责。重要的事请关掉自主模式，并检查结果（见[自主与询问](modes.md)）。
- 这是 Beta 软件，按「原样」提供，不做任何担保（详见 [LICENSE](../LICENSE)）。

## 数据与隐私

- 选择模型服务商后，请求中的文本、所需屏幕内容和截图会发给该服务商。企业模型请求通过 SoYoung Harness 企业服务处理。
- 使用企业账号时，新的企业对话和逐条选择的旧会话会同步标题、可见问答和附件原件。企业服务按账号保存同步副本。个人历史同步不包含系统提示、工具执行日志、后台任务、模型推理过程或登录凭据。详见[模型与登录](models.md)。
- 企业登录凭据、同步队列和同步缓存不随备份迁移。移除云端副本会在同步成功后删除云端记录和原件，各设备随后清理同步缓存。各端原有的本地会话和自行另存的文件会保留。
- 默认构建未配置更新源。发布方配置更新源后，安装更新前会校验应用标识、版本和签名。
- 内置浏览器访问的是你让它去的网站；沙箱默认联网，不需要时可在设置里关闭。

## 许可证与第三方组件

WanDot 以 [Apache License 2.0](../LICENSE) 发布，版权声明见 [NOTICE](../NOTICE)。

第三方组件保留各自的许可证，见 [THIRD_PARTY_NOTICES.md](../licenses/THIRD_PARTY_NOTICES.md)。其中：APK 里带有 PRoot（GPL-2.0-or-later，静态链接 talloc，LGPL-3.0-or-later）编译成的独立可执行程序 `libproot.so`、`libproot_loader.so`，WanDot 只以子进程方式运行它们；源码地址与校验值在 [`tools/sandbox/sources.lock`](../tools/sandbox/sources.lock)，补丁在 `tools/sandbox/patches/`，可以用 `tools/sandbox/build-native.sh` 重新编译。沙箱的运行环境（Alpine Linux 3.22 的最小根文件系统和软件包）随 APK 发布，发布时附带对应源码包，做法见 [`tools/sandbox/README.md`](../tools/sandbox/README.md)。
