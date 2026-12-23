<div align="center">

<img src="docs/media/logo.png" alt="WanDot" width="88" />

# WanDot

<sub>SoYoung Harness · Android</sub>

**The AI assistant that lives in your phone: say one sentence, and it gets the job done in the background.**

It operates apps, browses the web, runs code, makes images and videos, answers and places calls, and reads and writes your phone's data. It works on a hidden background screen, so you keep using your phone as usual.

<sub><a href="#get-started-in-three-steps">Get started ↓</a> · <a href="docs/README.en.md">Docs</a></sub>

English · [简体中文](docs/readme/README.zh-CN.md) · [繁體中文](docs/readme/README.zh-Hant.md) · [日本語](docs/readme/README.ja.md) · [한국어](docs/readme/README.ko.md) · [Español](docs/readme/README.es.md) · [Türkçe](docs/readme/README.tr.md) · [Tiếng Việt](docs/readme/README.vi.md) · [Português](docs/readme/README.pt.md) · [Русский](docs/readme/README.ru.md) · [Bahasa Indonesia](docs/readme/README.id.md) · [العربية](docs/readme/README.ar.md) · [فارسی](docs/readme/README.fa.md) · [ئۇيغۇرچە](docs/readme/README.ug.md) · [Uyghurche](docs/readme/README.ug-Latn.md)

</div>

<table>
<tr>
<td align="center" width="20%" valign="top">📱<br/><b>Leaves your screen alone</b><br/><sub>Works on a separate background screen while you use your phone</sub></td>
<td align="center" width="20%" valign="top">🧩<br/><b>Works with any app</b><br/><sub>Reads the screen and finds buttons like a person, no per-app integration</sub></td>
<td align="center" width="20%" valign="top">📲<br/><b>Install and go</b><br/><sub>One APK: no root, no computer kept plugged in</sub></td>
<td align="center" width="20%" valign="top">🔒<br/><b>Local and synced chats</b><br/><sub>Choose older conversations individually</sub></td>
<td align="center" width="20%" valign="top">🧠<br/><b>Gets better with use</b><br/><sub>Remembers your preferences and turns finished tasks into skills</sub></td>
</tr>
</table>

## What it can do for you

<p align="center">
  <img src="docs/media/hiyoung.en.light.png" width="238" alt="WanDot" />
  <img src="docs/media/hiyoung.en.dark.png" width="238" alt="WanDot" />
</p>

- **Apps**: "Sum up what the group chatted about today"; set WanDot as the default digital assistant and long-press the power button to call it with the current screen <sub>(works with any app, no root, no per-app integration; logins, verification codes and payments are handed to you)</sub>
- **Web**: "See what people say about these earbuds and sum up the pros and cons", "Download this paper's PDF and translate it into Chinese" <sub>(a built-in desktop-class browser that stays signed in, downloads and uploads)</sub>
- **Files**: "Transcribe this recording and turn it into meeting notes", "Combine the tables in these screenshots into one Excel sheet" <sub>(each conversation has a Linux sandbox that runs Python, Node and shell)</sub>
- **Create**: send a photo, "change the background to a beach"; "make a 5-second video from this photo" <sub>(images with OpenAI or Gemini, videos with Volcengine Ark Seedance or OpenAI, all on your own key)</sub>
- **Calls**: "Call the repairman and ask what time he can come fix the AC tomorrow"; after a call, draft a follow-up message <sub>(Standard mode: speech recognition → your chat model → speech synthesis, any models; or Realtime with OpenAI Realtime, Volcengine Ark Doubao, or Google Gemini Live)</sub>
- **Phone data**: "Move tomorrow's meeting to 4 and text everyone invited", "What was that verification code just now?", "Turn on Do Not Disturb and turn it off at 7 tomorrow"
- **Automation**: "Do my daily check-ins in these shopping apps, and every day at 8 from now on", "Tell me when this drops by more than $50"
- **Mini apps**: "Make me a water-intake tracker", "How much water did I drink this week?" <sub>(little tools WanDot builds in chat, each with its own data and screen; scheduled tasks and reminders can write into them)</sub>

## Call it from anywhere

| From | How |
|---|---|
| **Floating capsule** | In any app, tap the capsule and pick **Ask about this screen** to send it what you're looking at: "how should I reply?", "save these places"; you can also type or speak |
| **Long-press power** | Once WanDot is the default digital assistant, long-press to call it with the current screen attached |
| **Phone calls** | Answers and places calls for you, then writes up a summary and follow-up messages |
| **SoYoung Harness desktop** | Pair over the local network or through your enterprise account in [My devices](docs/device-link.md). Exchange messages and grant separate permission for tasks and files. Screen sharing is local only. |

## Get started in three steps

1. Install the WanDot APK provided by your organization.
2. Sign in to SoYoung Harness with your enterprise account and choose a model. You can also [configure a personal model](docs/models.en.md).
3. **To operate phone apps**: follow the "Set up phone control" wizard in Settings and pair wireless debugging on the phone once ([setup guide](docs/setup-guide.en.md)). Skip this if you only want chat, web and files.

Then try saying: "Set alarms for 9:40 and 10:00 tomorrow morning".

## And more

- **Talk while it works**: add, correct or stop at any time while a task runs; after a stop, say "continue" and it picks up where it left off.
- **Saved and multi-step tasks**: save things you say often as templates with blanks; chain several steps and it does them in order.
- **Hold to talk**: the phone's built-in recognition, a dozen-plus speech providers, or an offline voice pack.
- **Extensions**: MCP servers (Notion, GitHub and more, with guided setup) and plugins; a Feishu bot ([Feishu](docs/feishu.en.md)).
- **See every step**: replay what it tapped and typed at each step; token usage by day and by provider.

By default WanDot runs in **Autonomous mode** and just does everything; turn it off under Settings › Phone control and WanDot checks with you first before paying, calling, or uninstalling and resetting apps ([what WanDot asks first](docs/modes.en.md)). For the details of each feature, see [features in detail](docs/features.en.md).

<details>
<summary>Apps and websites with built-in usage knowledge (anything not listed still works)</summary>

The names are shown as they appear in the knowledge files.

<!-- generated:knowledge:start -->
<!-- Generated by ./gradlew updateReadme; do not edit by hand -->
| Category | Built in |
|---|---|
| **Apps** | 阿里巴巴, 支付宝, Amazon, Android 设置, 百度, 百家号, 哔哩哔哩, BOSS直聘, ChatGPT, Chrome, 得到, 大众点评, Discord, 抖音, 飞书, GitHub, Gmail, Google Calendar, Google Maps, Instagram, 京东, 即刻, 快手, 领英, 美团, 美团外卖, Netflix, 拼多多, QQ, QQ邮箱, QQ音乐, Reddit, Slack, Spotify, 淘宝, Telegram, TikTok, 今日头条, Uber, Uber Eats, 微信, 微博, WhatsApp, X, 闲鱼, 小黑盒, 小红书, YouTube, 知乎 |
| **Websites** | 铁路12306, 1688, Amazon, 百度搜索, 哔哩哔哩, Google Calendar, 携程旅行, 大众点评, 豆瓣, 抖音, GitHub, Instagram, 京东, Gmail, Google Maps, 美团, 淘宝网, Telegram, 百度贴吧, 百度热搜, 微博, 搜狗微信, WhatsApp, 小红书, 小宇宙, QQ音乐, YouTube, 知乎, BOSS直聘 |
| **How-to skills** | App 自带函数, 改新氧豌豆自己的设置, 把内容整理成文字, 处理 PDF 文档, 查清一件事, 消息与邮件, 做小应用, 写技能 |
<!-- generated:knowledge:end -->

</details>

<details>
<summary>Supported model providers</summary>

<!-- generated:providers:start -->
<!-- Generated by ./gradlew updateReadme; do not edit by hand -->
Presets for DeepSeek, 通义千问, 阿里云百炼 Token Plan, Kimi, 智谱, 智谱 Coding Plan, 硅基流动, 火山方舟, 火山方舟 Coding Plan, 火山方舟 Agent Plan, MiniMax, 阶跃星辰, 腾讯混元, 百度千帆, OpenRouter, OpenCode Go, Anthropic, Gemini, OpenAI, xAI, Mistral, Groq, Cloudflare Workers AI, Ollama, LM Studio and more; for any other provider pick Custom (自定义), which takes any OpenAI-compatible, Anthropic, Gemini or OpenAI Responses endpoint.
<!-- generated:providers:end -->

You can also skip the key and sign in with a ChatGPT (Go / Plus / Pro / Business), xAI / Grok or OpenRouter account. Steps for adding a model, and what to know about each sign-in, are in [models and sign-in](docs/models.en.md).

</details>

## Which phones

Chat, web and files work from Android 10; operating apps needs Android 12, and **Android 14+ is recommended**.

<details>
<summary>Detailed requirements</summary>

| | Requirement |
|---|---|
| Chat, web, files | Android 10 or later |
| Operating phone apps | Android 12 or later; **Android 14+ recommended** (the background screen has its own focus, so it doesn't get in the way of your typing on the main screen, and tasks from different conversations can run at the same time) |
| Linux sandbox | arm64 devices |
| AI calls | Depends on the phone's call audio; on a few models the other side can't hear the AI |

</details>

## Privacy & safety

- Your model receives the requests you send it. SoYoung Harness syncs new enterprise chats and their original attachments. Older chats sync only when you select them. API keys stay encrypted on this phone. Removing a cloud copy keeps original local chats and separately saved files.
- Memory keeps only preferences and ways of doing things you've clearly told it, and you can view, edit or delete them; passwords, codes and card numbers are kept only when you ask it to remember them.
- Operating third-party apps and websites automatically may break their terms of service, so use your own judgment. For anything important, check the results ([disclaimer](docs/disclaimer.en.md)). Apps like WeChat run their own risk controls and may show a security warning or restrict login when operated automatically: keep the pace moderate and be careful with important accounts.

<details>
<summary><b>FAQ</b></summary>

**Wireless debugging turned itself off?** Android turns it off when you change Wi-Fi or restart. With your permission, WanDot turns it back on by itself; if it still can't connect, go back to "Set up phone control" and pair again.

**Can't find wireless debugging on my phone?** Some phone systems leave it out. You can start the phone helper from a computer over USB instead; see the [setup guide](docs/setup-guide.en.md).

**Some screens can't be read or captured?** Pages like payments and password entry block screenshots, so WanDot asks you to take over there.

**Can I use a model running on my own computer?** Yes: pick "Custom" as the provider and enter its address on your local network.

**Is the app in English?** Yes. The app UI comes in English, Arabic, Persian, Simplified Chinese, Traditional Chinese, Japanese, Korean, Spanish, Portuguese, Russian, Indonesian, Turkish and Vietnamese, follows your system language, and can be switched in Settings › Language & appearance. The built-in app and website knowledge is written in Chinese, but that doesn't limit you: the model reads it fine, and you can talk to WanDot in English.

More answers are in the [FAQ](docs/faq.en.md).

</details>

## How it works

The phone helper is started over wireless debugging (pair once) and opens apps on a separate virtual screen; WanDot reads the UI structure, looks at a screenshot when that isn't enough, and decides what to tap next. The full design is in the [architecture notes](docs/dev/architecture.md).

<details>
<summary>Diagram</summary>

```mermaid
flowchart LR
    you["What you say"] --> mobile["WanDot<br/>(on your phone)"]
    mobile <--> model["Model provider you pick"]
    mobile --> screen["Background screen<br/>phone helper + accessibility"] --> apps["Apps on the phone"]
    mobile --> web["Built-in browser"] --> sites["Websites"]
    mobile --> data["Phone data<br/>SMS, calendar, contacts…"]
    mobile --> box["Linux sandbox"]
    mobile --> call["Calls<br/>real-time voice"]
```
</details>

## License

[Apache-2.0](LICENSE) · [NOTICE](NOTICE) · [Third-party components](licenses/THIRD_PARTY_NOTICES.md)
