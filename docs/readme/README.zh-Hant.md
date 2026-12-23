<!-- translated-from: README.md @ b01ffe2f1532 -->

<div align="center">

<img src="../media/logo.png" alt="新氧豌豆" width="88" />

# 新氧豌豆

<sub>SoYoung Harness · Android</sub>

**住在你手機裡的 AI 助理：說一句話，它在背景把事情辦好。**

操作 App、上網、跑程式、生成圖片和影片、接打電話、讀寫手機資料都行。它在一塊看不見的背景螢幕上做事，你照樣用你的手機。

<sub><a href="#三步開始">三步開始 ↓</a> · <a href="../README.md">文件</a></sub>

[English](../../README.md) · [简体中文](README.zh-CN.md) · 繁體中文 · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Türkçe](README.tr.md) · [Tiếng Việt](README.vi.md) · [Português](README.pt.md) · [Русский](README.ru.md) · [Bahasa Indonesia](README.id.md) · [العربية](README.ar.md) · [فارسی](README.fa.md) · [ئۇيغۇرچە](README.ug.md) · [Uyghurche](README.ug-Latn.md)

<sub>這份繁體中文版譯自簡體中文版。用詞不夠道地、或內容跟原文對不上的地方，歡迎直接發 PR 修改。</sub>

</div>

<table>
<tr>
<td align="center" width="20%" valign="top">📱<br/><b>不佔用你的螢幕</b><br/><sub>在獨立的背景螢幕上做事，你照常用手機</sub></td>
<td align="center" width="20%" valign="top">🧩<br/><b>什麼 App 都能用</b><br/><sub>像人一樣看畫面、找按鈕，不用逐一適配</sub></td>
<td align="center" width="20%" valign="top">📲<br/><b>裝好就能用</b><br/><sub>一個 APK，不用 Root、不用一直接著電腦</sub></td>
<td align="center" width="20%" valign="top">🔒<br/><b>本機與同步對話</b><br/><sub>舊對話由你逐一選擇</sub></td>
<td align="center" width="20%" valign="top">🧠<br/><b>越用越上手</b><br/><sub>記住偏好，辦成的事變成技能</sub></td>
</tr>
</table>

## 它能幫你辦什麼

<p align="center">
  <img src="../media/hiyoung.zh-CN.light.png" width="238" alt="新氧豌豆" />
  <img src="../media/hiyoung.zh-CN.dark.png" width="238" alt="新氧豌豆" />
</p>

- **操作 App**：「總結一下群組裡今天聊了什麼」；設成預設數位助理後，長按電源鍵也能帶著這個畫面叫它<sub>（什麼 App 都能用，不用 Root、不用每個 App 單獨適配；登入、驗證碼、付款交給你）</sub>
- **上網**：「搜搜大家對這款耳機的評價，總結優缺點」「把這篇論文的 PDF 下載下來，翻成中文」<sub>（內建電腦版瀏覽器，登入過的網站保持登入，能下載、上傳）</sub>
- **檔案**：「把這段錄音轉成文字，整理成會議紀錄」「把這幾張截圖裡的表格彙整成一個 Excel」<sub>（每個對話一個 Linux 沙箱，能跑 Python、Node 和 shell）</sub>
- **生成**：傳一張照片「背景換成海邊」；「用這張照片做一段 5 秒的影片」<sub>（畫圖用 OpenAI 或 Gemini，做影片用火山方舟 Seedance 或 OpenAI，都用你自己的 Key）</sub>
- **電話**：「打給王師傅，問明天幾點能來修冷氣」；接完電話，順手起草一則微信跟進訊息<sub>（標準模式：語音辨識 → 你的聊天模型 → 語音合成，什麼模型都行；也可以用即時模式，OpenAI Realtime、火山方舟豆包或 Google Gemini Live）</sub>
- **手機資料**：「明天的會改到 4 點，傳簡訊告訴與會的人」「剛才那則驗證碼是多少」「開勿擾，明早 7 點關掉」
- **自動化**：「把幾個購物 App 的簽到都做了，以後每天 8 點自動做」「這件降價超過 50 元告訴我」
- **小應用**：「幫我做個喝水紀錄」「這週喝了多少水？」<sub>（新氧豌豆在聊天裡做的小工具，各有自己的資料和介面；定時任務、提醒也能往裡記）</sub>

## 在哪都能叫它

| 從哪 | 怎麼用 |
|---|---|
| **懸浮膠囊** | 在別的 App 裡點一下膠囊，選「問這一屏」，把眼前這個畫面傳給它：「這要怎麼回」「把這幾家都收藏」；也可以直接打字、說話 |
| **長按電源鍵** | 設成預設數位助理後，長按就能叫出來，自動帶上目前這個畫面 |
| **電話** | 幫你接聽、幫你撥打，掛斷後整理摘要和跟進訊息 |
| **SoYoung Harness 桌面版** | 在[我的裝置](../device-link.md)透過區域網路或企業帳號配對。可收發文字，另行授權後可指派任務及傳送任務檔案。螢幕共享僅限區域網路。 |

## 三步開始

1. 安裝組織提供的新氧豌豆 APK。
2. **連上模型**：設定 › 模型，填入一組 API Key，或直接用 SoYoung Harness, ChatGPT、xAI、OpenRouter 帳號登入（[模型與登入](../models.md)）。模型依服務商的價格計費，新氧豌豆本身不收錢。
3. **要它操作 App**：照著設定裡「設定手機操作」的引導，在手機上配對一次無線偵錯（[設定指南](../setup-guide.md)）。只聊天、上網、處理檔案的話可以跳過這一步。

然後說一句試試：「幫我設明天早上 9:40 和 10:00 的鬧鐘」。

## 還有這些

- **邊做邊聊**：任務進行中隨時補充、更正或叫停；停下後說「繼續」，它從停下的地方接著做。
- **常用任務、多步驟任務**：常說的話存成帶空格可填的範本；幾步連在一起的事依序一步步辦。
- **按住說話**：手機內建辨識、十幾家語音服務商，或者不用連網的離線語音包。
- **擴充**：MCP 服務（Notion、GitHub 等照著引導就能接上）和外掛；飛書機器人（[飛書](../feishu.md)）。
- **過程可查**：每一步點了什麼、輸入了什麼都能回看；Token 用量按天、按服務商統計。

預設是**自主模式**，事情直接做完；在 設定 › 手機操作 裡關掉它，付款、打電話、解除安裝或清空 App 會先問你（[哪些事先問你](../modes.md)）。每一項的細節見[功能詳細說明](../features.md)。

<details>
<summary>已經寫好使用知識的 App 和網站（沒寫到的照樣能用）</summary>

完整清單見英文版 README 的 [And more](../../README.md#and-more) 一節，會隨內建知識自動更新。

</details>

<details>
<summary>支援的模型服務商</summary>

內建的服務商預設和「自定義」能接的介面類型，完整清單見英文版 README 的 [And more](../../README.md#and-more) 一節，會隨程式碼自動更新。

也可以不填 Key：用 ChatGPT（Go / Plus / Pro / Business）、xAI / Grok、OpenRouter 帳號登入。新增模型的步驟和各家登入的注意事項見[模型與登入](../models.md)。

</details>

## 能在哪些手機上用

Android 10 起能聊天、上網、處理檔案；操作 App 需要 Android 12，**建議 Android 14+**。

<details>
<summary>詳細需求</summary>

| | 需求 |
|---|---|
| 聊天、上網、檔案 | Android 10 以上 |
| 操作手機 App | Android 12 以上；**建議 Android 14+**（背景螢幕有自己的焦點，不影響你在主螢幕打字；不同對話的任務也能同時進行） |
| Linux 沙箱 | arm64 裝置 |
| AI 接打電話 | 跟機型的通話音訊有關，少數機型對方聽不到聲音 |

</details>

## 隱私與安全

- 你選擇的模型會收到請求。SoYoung Harness 會同步新的企業對話與附件原檔，舊對話由你逐一選擇。 API Key 加密儲存在手機上。移除雲端副本會保留各裝置原有的本機對話和另存的檔案。
- 記憶只記你明確說過的偏好和做法，可以查看、修改、刪除；密碼、驗證碼、卡號只在你要它記時才記。
- 自動操作第三方 App 和網站可能違反它們的使用條款，請自行判斷。重要的事請檢查結果（[免責聲明](../disclaimer.md)）。微信等 App 有自己的風控，被自動操作時可能提示安全風險或限制登入：控制頻率，重要帳號謹慎使用。

<details>
<summary><b>常見問題</b></summary>

**無線偵錯自己關掉了？** Android 在換 Wi-Fi、重新開機後會關掉它。你允許的話，新氧豌豆會自己重新打開；還是連不上，就回到「設定手機操作」重新配對。

**系統裡找不到無線偵錯？** 有的手機系統拿掉了這一項，可以用電腦透過 USB 啟動手機助手，見[設定指南](../setup-guide.md)。

**有的頁面讀不到、截不到？** 付款、輸入密碼這類頁面禁止截圖，新氧豌豆會請你接手。

**能用自己電腦上跑的模型嗎？** 可以，服務商選「自定義」，填區域網路位址即可。

**App 有繁體中文介面嗎？** 有。介面有繁體中文、簡體中文、英文、阿拉伯語、波斯語、日文、韓文、西班牙文、葡萄牙文、俄文、印尼文、土耳其文和越南文，跟隨系統語言，也可以在 設定 › 語言與外觀 裡切換。

更多問答見[常見問題](../faq.md)。

</details>

## 它是怎麼做到的

手機助手透過無線偵錯啟動（配對一次），在一塊獨立的虛擬螢幕上打開 App；新氧豌豆讀取介面結構，看不清楚時再看截圖，決定下一步點哪裡。完整架構見[架構說明](../dev/architecture.md)。

<details>
<summary>架構圖</summary>

```mermaid
flowchart LR
    you["你的一句話"] --> mobile["新氧豌豆<br/>（在你手機上）"]
    mobile <--> model["你選的模型服務商"]
    mobile --> screen["背景螢幕<br/>手機助手 + 無障礙讀屏"] --> apps["手機上的 App"]
    mobile --> web["內建瀏覽器"] --> sites["網站"]
    mobile --> data["手機資料<br/>簡訊、行事曆、聯絡人……"]
    mobile --> box["Linux 沙箱"]
    mobile --> call["電話<br/>即時語音"]
```

</details>

## 授權條款

[Apache-2.0](../../LICENSE) · [NOTICE](../../NOTICE) · [第三方元件](../../licenses/THIRD_PARTY_NOTICES.md)
