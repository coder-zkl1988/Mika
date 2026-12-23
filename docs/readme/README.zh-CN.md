<!-- translated-from: README.md @ b01ffe2f1532 -->

<div align="center">

<img src="../media/logo.png" alt="新氧豌豆" width="88" />

# 新氧豌豆

<sub>SoYoung Harness · Android</sub>

**住在你手机里的 AI 助手：说一句，它在后台把事办完。**

操作 App、上网、跑代码、生成图片视频、接打电话、读写手机数据都行。它在一块看不见的后台屏上干活，你的手机照常用。

<sub><a href="#三步开始">三步开始 ↓</a> · <a href="../README.md">文档</a></sub>

[English](../../README.md) · 简体中文 · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Türkçe](README.tr.md) · [Tiếng Việt](README.vi.md) · [Português](README.pt.md) · [Русский](README.ru.md) · [Bahasa Indonesia](README.id.md) · [العربية](README.ar.md) · [فارسی](README.fa.md) · [ئۇيغۇرچە](README.ug.md) · [Uyghurche](README.ug-Latn.md)

</div>

<table>
<tr>
<td align="center" width="20%" valign="top">📱<br/><b>不占你的屏幕</b><br/><sub>在单独的后台屏上干活，你照常用手机</sub></td>
<td align="center" width="20%" valign="top">🧩<br/><b>什么 App 都能用</b><br/><sub>像人一样看屏幕、找按钮，不用逐个适配</sub></td>
<td align="center" width="20%" valign="top">📲<br/><b>装上就能用</b><br/><sub>一个 APK，不用 Root、不用一直连电脑</sub></td>
<td align="center" width="20%" valign="top">🔒<br/><b>本地与同步对话</b><br/><sub>旧对话由你逐条选择</sub></td>
<td align="center" width="20%" valign="top">🧠<br/><b>越用越顺手</b><br/><sub>记住偏好，办成的事变成技能</sub></td>
</tr>
</table>

## 它能替你办什么

<p align="center">
  <img src="../media/hiyoung.zh-CN.light.png" width="238" alt="新氧豌豆" />
  <img src="../media/hiyoung.zh-CN.dark.png" width="238" alt="新氧豌豆" />
</p>

- **操作 App**：「总结一下群里今天聊了啥」；设成默认数字助理后，长按电源键也能带着这一屏叫它<sub>（什么 App 都能用，不用 Root、不用逐个适配；登录、验证码、付款交给你）</sub>
- **上网**：「搜搜大家对这款耳机的评价，总结优缺点」「把这篇论文的 PDF 下下来，翻成中文」<sub>（内置电脑版浏览器，登录过的网站保持登录，能下载上传）</sub>
- **文件**：「把这段录音转成文字，整理成会议纪要」「把这几张截图里的表格汇总成一个 Excel」<sub>（每个对话一个 Linux 沙箱，能跑 Python、Node 和 shell）</sub>
- **生成**：发一张照片「背景换成海边」；「用这张照片做一段 5 秒的视频」<sub>（画图用 OpenAI 或 Gemini，做视频用火山方舟 Seedance 或 OpenAI，都用你自己的 Key）</sub>
- **电话**：「打给王师傅，问明天几点能来修空调」；接完电话，顺手起草一条微信跟进消息<sub>（标准模式：语音识别 → 你的聊天模型 → 语音合成，什么模型都行；也可以用实时模式，OpenAI Realtime、火山方舟豆包或 Google Gemini Live）</sub>
- **手机数据**：「明天的会改到 4 点，短信告诉参会的人」「刚才那条验证码是多少」「开勿扰，明早 7 点关掉」
- **自动化**：「把淘宝、京东、支付宝的签到都做了，以后每天 8 点自动做」「这件降价超过 50 块告诉我」
- **小应用**：「给我做个喝水记录」「这周喝了多少水？」<sub>（新氧豌豆在聊天里做的小工具，各有自己的数据和界面；定时任务、提醒也能往里记）</sub>

## 在哪都能叫它

| 从哪 | 怎么用 |
|---|---|
| **悬浮胶囊** | 在别的 App 里点一下胶囊，选「问这一屏」，把眼前这一屏发给它：「这个怎么回」「把这几家都收藏」；也可以直接打字、说话 |
| **长按电源键** | 设成默认数字助理后，长按就叫出来，自动带上当前这一屏 |
| **电话** | 替你接听、替你拨打，挂断后整理摘要和跟进消息 |
| **SoYoung Harness 桌面端** | 在[我的设备](../device-link.md)中通过局域网或企业账号配对。可收发文字，单独授权后可派发任务和传送任务文件。投屏仅限局域网。 |

## 三步开始

1. 安装组织分发的新氧豌豆安卓安装包。
2. 使用企业账号登录 SoYoung Harness，选择组织配置的模型。也可在设置中[添加个人模型](../models.md)。
3. **要它操作 App**：跟着设置里的「设置手机操作」向导，在手机上配对一次无线调试（[设置指南](../setup-guide.md)）。只聊天、上网、处理文件可以跳过这步。

然后试试说：「帮我订明早 9:40 和 10:00 的闹钟」。

## 还有这些

- **边办边聊**：任务进行中随时补充、更正或叫停；停下后说「继续」，它从停下的地方接着做。
- **常用任务、多步骤任务**：常说的话存成带填空的模板；几步连着的事按顺序一步步办。
- **按住说话**：手机自带识别、十几家语音服务商，或者不联网的离线语音包。
- **扩展**：MCP 服务（Notion、GitHub 等跟着引导就能接入）和插件；飞书机器人（[飞书](../feishu.md)）。
- **过程可查**：每一步点了什么、输入了什么都能回看；Token 用量按天、按服务商统计。

默认是**自主模式**，事情直接做完；在 设置 › 手机操作 里关掉它，付款、打电话、卸载或清空 App 会先问你（[哪些事先问你](../modes.md)）。每一项的细节见[功能详细说明](../features.md)。

<details>
<summary>已经写了使用知识的 App 和网站（没写到的照样能用）</summary>

<!-- generated:knowledge:start -->
<!-- 这一段由 ./gradlew updateReadme 生成，不要手改 -->
| 类别 | 内置 |
|---|---|
| **App** | 阿里巴巴、支付宝、Amazon、Android 设置、百度、百家号、哔哩哔哩、BOSS直聘、ChatGPT、Chrome、得到、大众点评、Discord、抖音、飞书、GitHub、Gmail、Google Calendar、Google Maps、Instagram、京东、即刻、快手、领英、美团、美团外卖、Netflix、拼多多、QQ、QQ邮箱、QQ音乐、Reddit、Slack、Spotify、淘宝、Telegram、TikTok、今日头条、Uber、Uber Eats、微信、微博、WhatsApp、X、闲鱼、小黑盒、小红书、YouTube、知乎 |
| **网站** | 铁路12306、1688、Amazon、百度搜索、哔哩哔哩、Google Calendar、携程旅行、大众点评、豆瓣、抖音、GitHub、Instagram、京东、Gmail、Google Maps、美团、淘宝网、Telegram、百度贴吧、百度热搜、微博、搜狗微信、WhatsApp、小红书、小宇宙、QQ音乐、YouTube、知乎、BOSS直聘 |
| **通用做法**（技能） | App 自带函数、改新氧豌豆自己的设置、把内容整理成文字、处理 PDF 文档、查清一件事、消息与邮件、做小应用、写技能 |
<!-- generated:knowledge:end -->

</details>

<details>
<summary>支持的模型服务商</summary>

<!-- generated:providers:start -->
<!-- 这一段由 ./gradlew updateReadme 生成，不要手改 -->
内置 DeepSeek、通义千问、阿里云百炼 Token Plan、Kimi、智谱、智谱 Coding Plan、硅基流动、火山方舟、火山方舟 Coding Plan、火山方舟 Agent Plan、MiniMax、阶跃星辰、腾讯混元、百度千帆、OpenRouter、OpenCode Go、Anthropic、Gemini、OpenAI、xAI、Mistral、Groq、Cloudflare Workers AI、Ollama、LM Studio 等服务商预设；其他服务商选「自定义」，OpenAI 兼容、Anthropic、Gemini、OpenAI Responses 接口都能接。
<!-- generated:providers:end -->

</details>

## 能在哪些手机上用

安卓 10 起能聊天、上网、处理文件；操作 App 要安卓 12，**推荐安卓 14+**。

<details>
<summary>详细要求</summary>

| | 要求 |
|---|---|
| 聊天、上网、文件 | 安卓 10 及以上 |
| 操作手机 App | 安卓 12 及以上；**推荐安卓 14+**（后台屏有自己的焦点，不影响你在主屏打字；不同对话的任务也能同时进行） |
| Linux 沙箱 | arm64 设备 |
| AI 接打电话 | 和机型的通话音频有关，个别机型对方听不到声音 |

</details>

## 隐私与安全

- 你选择的模型会收到请求。SoYoung Harness 会同步新企业对话及附件原件，旧对话由你逐条选择。API Key 加密保存在手机上。移除云端副本会保留各端原有的本地对话和另存的文件。
- 记忆只记你明确说过的偏好和做法，可以查看、修改、删除；密码、验证码、卡号只在你让它记时才记。
- 自动操作第三方 App 和网站可能违反它们的用户协议，请自行判断。重要的事请检查结果（[免责声明](../disclaimer.md)）。微信等 App 有自己的风控，被自动操作时可能提示安全风险或限制登录：控制频率，重要账号谨慎使用。

<details>
<summary><b>常见问题</b></summary>

**无线调试自己关掉了？** 安卓在换 Wi-Fi、重启后会关掉它。你允许的话，新氧豌豆会自己重新打开；还是连不上，就回到「设置手机操作」重新配对。

**系统里找不到无线调试？** 有的手机系统去掉了这一项，可以用电脑经 USB 启动手机助手，见[设置指南](../setup-guide.md)。

**能用自己电脑上跑的模型吗？** 可以，服务商选「自定义」，填局域网地址。

更多问答见[常见问题](../faq.md)。

</details>

## 它是怎么做到的

手机助手经无线调试启动（配对一次），在一块单独的虚拟屏上打开 App；新氧豌豆读界面结构、看不清时再看图，决定下一步点哪。完整结构见[架构说明](../dev/architecture.md)。

<details>
<summary>结构图</summary>

```mermaid
flowchart LR
    you["你的一句话"] --> mobile["新氧豌豆<br/>（在你手机上）"]
    mobile <--> model["你选的模型服务商"]
    mobile --> screen["后台屏<br/>手机助手 + 无障碍读屏"] --> apps["手机上的 App"]
    mobile --> web["内置浏览器"] --> sites["网站"]
    mobile --> data["手机数据<br/>短信、日历、联系人……"]
    mobile --> box["Linux 沙箱"]
    mobile --> call["电话<br/>实时语音"]
```

</details>

## 许可证

[Apache-2.0](../../LICENSE) · [NOTICE](../../NOTICE) · [第三方组件](../../licenses/THIRD_PARTY_NOTICES.md)
