<!-- translated-from: README.md @ b01ffe2f1532 -->
<div align="center">

<img src="../media/logo.png" alt="WanDot" width="88" />

# WanDot

<sub>SoYoung Harness · Android</sub>

**Trợ lý AI sống trong điện thoại của bạn: chỉ cần nói một câu, nó sẽ làm xong việc ở chế độ nền.**

Nó điều khiển ứng dụng, duyệt web, chạy code, tạo ảnh và video, nghe và gọi điện thoại, đọc và ghi dữ liệu trên điện thoại. Nó làm việc trên một màn hình nền ẩn, nên bạn vẫn dùng điện thoại như bình thường.

<sub><a href="#bắt-đầu-trong-ba-bước">Bắt đầu ↓</a> · <a href="../README.en.md">Tài liệu</a></sub>

[English](../../README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Türkçe](README.tr.md) · Tiếng Việt · [Português](README.pt.md) · [Русский](README.ru.md) · [Bahasa Indonesia](README.id.md) · [العربية](README.ar.md) · [فارسی](README.fa.md) · [ئۇيغۇرچە](README.ug.md) · [Uyghurche](README.ug-Latn.md)

<sub>Bản tiếng Việt này được dịch từ README.md tiếng Anh. Nếu thấy chỗ nào nghe chưa tự nhiên hoặc chưa khớp với bản gốc, rất mong bạn góp ý sửa qua một PR.</sub>

</div>

<table>
<tr>
<td align="center" width="20%" valign="top">📱<br/><b>Không chiếm màn hình của bạn</b><br/><sub>Làm việc trên một màn hình nền riêng trong khi bạn dùng điện thoại</sub></td>
<td align="center" width="20%" valign="top">🧩<br/><b>Hoạt động với mọi ứng dụng</b><br/><sub>Đọc màn hình và tìm nút bấm như một con người, không cần tích hợp riêng cho từng ứng dụng</sub></td>
<td align="center" width="20%" valign="top">📲<br/><b>Cài là dùng</b><br/><sub>Một file APK: không cần root, không cần cắm máy tính suốt</sub></td>
<td align="center" width="20%" valign="top">🔒<br/><b>Trò chuyện cục bộ và đồng bộ</b><br/><sub>Chọn từng cuộc trò chuyện cũ</sub></td>
<td align="center" width="20%" valign="top">🧠<br/><b>Càng dùng càng giỏi</b><br/><sub>Ghi nhớ sở thích của bạn và biến những việc đã xong thành kỹ năng</sub></td>
</tr>
</table>

## WanDot làm được gì cho bạn

<p align="center">
  <img src="../media/hiyoung.en.light.png" width="238" alt="WanDot" />
  <img src="../media/hiyoung.en.dark.png" width="238" alt="WanDot" />
</p>

- **Ứng dụng**: "Tóm tắt hôm nay nhóm đã nói những gì"; đặt WanDot làm trợ lý kỹ thuật số mặc định và nhấn giữ nút nguồn để gọi nó kèm màn hình hiện tại <sub>(hoạt động với mọi ứng dụng, không cần root, không cần tích hợp riêng cho từng ứng dụng; đăng nhập, mã xác minh và thanh toán được giao lại cho bạn)</sub>
- **Web**: "Xem mọi người nói gì về cặp tai nghe này và tóm tắt ưu điểm, nhược điểm", "Tải PDF của bài báo này và dịch sang tiếng Việt" <sub>(trình duyệt tích hợp đẳng cấp máy tính để bàn, giữ đăng nhập, tải xuống và tải lên)</sub>
- **Tệp**: "Chép lại bản ghi âm này và biến nó thành biên bản cuộc họp", "Gộp các bảng trong những ảnh chụp màn hình này thành một bảng Excel" <sub>(mỗi cuộc trò chuyện có một sandbox Linux chạy Python, Node và shell)</sub>
- **Sáng tạo**: gửi một tấm ảnh, "đổi phông nền thành bãi biển"; "làm một video 5 giây từ tấm ảnh này" <sub>(ảnh với OpenAI hoặc Gemini, video với Volcengine Ark Seedance hoặc OpenAI, tất cả bằng khóa của riêng bạn)</sub>
- **Cuộc gọi**: "Gọi cho thợ sửa và hỏi mai mấy giờ anh ấy qua sửa máy lạnh được"; sau cuộc gọi, soạn sẵn một tin nhắn tiếp nối <sub>(chế độ Tiêu chuẩn: nhận dạng giọng nói → mô hình chat của bạn → tổng hợp giọng nói, mô hình nào cũng được; hoặc Thời gian thực với OpenAI Realtime, Volcengine Ark Doubao hoặc Google Gemini Live)</sub>
- **Dữ liệu điện thoại**: "Dời cuộc họp ngày mai sang 4 giờ và nhắn tin cho mọi người được mời", "Mã xác minh vừa nãy là gì?", "Bật Không làm phiền và tắt nó lúc 7 giờ sáng mai"
- **Tự động hóa**: "Điểm danh hằng ngày giúp tôi trong mấy ứng dụng mua sắm này, và từ giờ làm vào 8 giờ mỗi ngày", "Báo tôi khi món này giảm hơn 50 đô la"
- **Ứng dụng mini**: "Làm cho tôi một app ghi lại lượng nước uống", "Tuần này tôi uống bao nhiêu nước rồi?" <sub>(công cụ nhỏ WanDot làm ngay trong chat, mỗi cái có dữ liệu và giao diện riêng; tác vụ hẹn giờ và lời nhắc cũng ghi vào được)</sub>

## Gọi nó từ bất cứ đâu

| Từ đâu | Cách dùng |
|---|---|
| **Viên nang nổi** | Trong bất kỳ ứng dụng nào, chạm vào viên nang và chọn **Hỏi về màn hình này** để gửi thứ bạn đang xem: "nên trả lời thế nào?", "lưu mấy địa điểm này"; bạn cũng có thể gõ hoặc nói |
| **Nhấn giữ nút nguồn** | Khi WanDot là trợ lý kỹ thuật số mặc định, nhấn giữ để gọi nó kèm theo màn hình hiện tại |
| **Cuộc gọi điện thoại** | Nghe và gọi điện thay bạn, rồi viết bản tóm tắt và tin nhắn tiếp nối |
| **SoYoung Harness Desktop** | Ghép nối qua mạng nội bộ hoặc tài khoản doanh nghiệp trong [Thiết bị của tôi](../device-link.md). Bạn có thể nhắn tin và cấp quyền riêng để gửi tác vụ cùng tệp đính kèm. Chỉ chia sẻ màn hình qua mạng nội bộ. |

## Bắt đầu trong ba bước

1. Cài đặt APK WanDot do tổ chức của bạn cung cấp.
2. **Kết nối mô hình**: trong Settings › Model (Cài đặt › Mô hình), nhập khóa API, hoặc chỉ cần đăng nhập bằng tài khoản SoYoung Harness, ChatGPT, xAI hoặc OpenRouter ([mô hình và đăng nhập](../models.en.md)). Mô hình được tính phí theo giá của nhà cung cấp; bản thân WanDot miễn phí.
3. **Để điều khiển ứng dụng trên điện thoại**: làm theo trình hướng dẫn "Set up phone control" (Thiết lập điều khiển điện thoại) trong Cài đặt và ghép nối gỡ lỗi không dây trên điện thoại một lần ([hướng dẫn thiết lập](../setup-guide.en.md)). Bỏ qua bước này nếu bạn chỉ muốn trò chuyện, web và tệp.

Sau đó thử nói: "Đặt báo thức lúc 9:40 và 10:00 sáng mai".

## Còn nữa

- **Nói chuyện trong khi nó làm việc**: bổ sung, sửa hoặc dừng bất cứ lúc nào khi tác vụ đang chạy; sau khi dừng, nói "tiếp tục" là nó làm tiếp từ chỗ đã dừng.
- **Tác vụ đã lưu và tác vụ nhiều bước**: lưu những câu bạn hay nói thành mẫu có chỗ trống để điền; nối nhiều bước lại và nó làm lần lượt từng bước.
- **Nhấn giữ để nói**: nhận dạng giọng nói tích hợp của điện thoại, hơn chục nhà cung cấp giọng nói, hoặc một gói giọng nói ngoại tuyến.
- **Mở rộng**: máy chủ MCP (Notion, GitHub và nhiều hơn nữa, có hướng dẫn thiết lập) và plugin; bot Feishu ([Feishu](../feishu.en.md)).
- **Xem từng bước**: xem lại nó đã chạm và gõ gì ở mỗi bước; lượng token dùng theo ngày và theo nhà cung cấp.

Mặc định WanDot chạy ở **chế độ tự chủ** và tự làm hết; tắt nó trong Cài đặt › Điều khiển điện thoại thì WanDot sẽ hỏi bạn trước khi thanh toán, gọi điện, gỡ hoặc đặt lại ứng dụng ([những việc WanDot hỏi trước](../modes.en.md)). Chi tiết từng tính năng có trong [tính năng chi tiết](../features.en.md).

<details>
<summary>Ứng dụng và trang web có sẵn kiến thức sử dụng tích hợp (không có trong danh sách vẫn dùng được)</summary>

Danh sách đầy đủ nằm trong mục [And more](../../README.md#and-more) của README tiếng Anh và tự cập nhật mỗi khi kiến thức tích hợp thay đổi.

</details>

<details>
<summary>Các nhà cung cấp mô hình được hỗ trợ</summary>

Danh sách đầy đủ các nhà cung cấp có sẵn và các loại API mà tùy chọn "Custom" (Tùy chỉnh) kết nối được nằm trong mục [And more](../../README.md#and-more) của README tiếng Anh, tự cập nhật từ mã nguồn.

Bạn cũng có thể bỏ qua khóa và đăng nhập bằng tài khoản ChatGPT (Go / Plus / Pro / Business), xAI / Grok hoặc OpenRouter. Các bước thêm một mô hình, và những điều cần biết về từng cách đăng nhập, nằm trong [mô hình và đăng nhập](../models.en.md).

</details>

## Dùng được trên những điện thoại nào

Trò chuyện, web và tệp chạy được từ Android 10; điều khiển ứng dụng cần Android 12, và **khuyến nghị Android 14+**.

<details>
<summary>Yêu cầu chi tiết</summary>

| | Yêu cầu |
|---|---|
| Trò chuyện, web, tệp | Android 10 trở lên |
| Điều khiển ứng dụng trên điện thoại | Android 12 trở lên; **khuyến nghị Android 14+** (màn hình nền có tiêu điểm riêng, nên không cản trở việc bạn gõ phím trên màn hình chính, và các tác vụ từ những cuộc trò chuyện khác nhau có thể chạy cùng lúc) |
| Sandbox Linux | Thiết bị arm64 |
| Cuộc gọi AI | Phụ thuộc vào âm thanh cuộc gọi của điện thoại; trên một số ít máy, đầu bên kia không nghe được AI |

</details>

## Quyền riêng tư & an toàn

- Mô hình bạn chọn sẽ nhận yêu cầu. SoYoung Harness đồng bộ các cuộc trò chuyện doanh nghiệp mới và tệp đính kèm gốc. Chỉ những cuộc trò chuyện cũ bạn chọn mới được đồng bộ. Khóa API được mã hóa trên điện thoại. Xóa bản sao trên đám mây vẫn giữ lại cuộc trò chuyện cục bộ và tệp lưu riêng.
- Ký ức chỉ giữ những sở thích và cách làm việc mà bạn đã nói rõ, và bạn có thể xem, sửa hoặc xóa chúng; mật khẩu, mã và số thẻ chỉ được lưu khi bạn bảo nó ghi nhớ.
- Tự động điều khiển ứng dụng và trang web của bên thứ ba có thể vi phạm điều khoản dịch vụ của họ, vì vậy hãy tự cân nhắc. Với việc quan trọng, hãy kiểm tra kết quả ([tuyên bố miễn trừ](../disclaimer.en.md)). Các ứng dụng như WeChat có cơ chế kiểm soát rủi ro riêng và có thể hiện cảnh báo bảo mật hoặc hạn chế đăng nhập khi bị điều khiển tự động: hãy giữ tần suất vừa phải và cẩn thận với tài khoản quan trọng.

<details>
<summary><b>Câu hỏi thường gặp</b></summary>

**Gỡ lỗi không dây tự tắt?** Android tắt nó khi bạn đổi Wi-Fi hoặc khởi động lại. Nếu bạn cho phép, WanDot sẽ tự bật lại; nếu vẫn không kết nối được, hãy quay lại "Set up phone control" và ghép nối lại.

**Không tìm thấy gỡ lỗi không dây trên điện thoại?** Một số hệ điều hành điện thoại không có tính năng này. Bạn có thể khởi động trợ lý điện thoại từ máy tính qua USB thay thế; xem [hướng dẫn thiết lập](../setup-guide.en.md).

**Một số màn hình không đọc hoặc chụp được?** Các trang như thanh toán và nhập mật khẩu chặn chụp màn hình, vì vậy WanDot sẽ nhờ bạn tiếp quản ở đó.

**Tôi có thể dùng mô hình chạy trên máy tính của mình không?** Có: chọn "Custom" làm nhà cung cấp và nhập địa chỉ của nó trong mạng nội bộ của bạn.

**Ứng dụng có tiếng Việt không?** Có. Giao diện ứng dụng có tiếng Việt, tiếng Anh, tiếng Ả Rập, tiếng Ba Tư, tiếng Trung giản thể, tiếng Trung phồn thể, tiếng Nhật, tiếng Hàn, tiếng Tây Ban Nha, tiếng Bồ Đào Nha, tiếng Nga, tiếng Indonesia và tiếng Thổ Nhĩ Kỳ, đi theo ngôn ngữ hệ thống và đổi được trong Settings › Language & appearance (Cài đặt › Ngôn ngữ & giao diện). Kiến thức tích hợp về ứng dụng và trang web được viết bằng tiếng Trung, nhưng điều đó không giới hạn bạn: mô hình đọc hiểu tốt, và bạn có thể nói chuyện với WanDot bằng tiếng Việt.

Thêm câu trả lời trong [FAQ](../faq.en.md).

</details>

## Cách hoạt động

Trợ lý điện thoại được khởi động qua gỡ lỗi không dây (chỉ cần ghép nối một lần) và mở ứng dụng trên một màn hình ảo riêng; WanDot đọc cấu trúc giao diện, xem ảnh chụp màn hình khi chừng đó chưa đủ, rồi quyết định chạm vào đâu tiếp theo. Toàn bộ thiết kế nằm trong [ghi chú kiến trúc](../dev/architecture.md).

<details>
<summary>Sơ đồ</summary>

```mermaid
flowchart LR
    you["Điều bạn nói"] --> mobile["WanDot<br/>(trên điện thoại của bạn)"]
    mobile <--> model["Nhà cung cấp mô hình bạn chọn"]
    mobile --> screen["Màn hình nền<br/>trợ lý điện thoại + trợ năng"] --> apps["Ứng dụng trên điện thoại"]
    mobile --> web["Trình duyệt tích hợp"] --> sites["Trang web"]
    mobile --> data["Dữ liệu điện thoại<br/>SMS, lịch, danh bạ…"]
    mobile --> box["Sandbox Linux"]
    mobile --> call["Cuộc gọi<br/>giọng nói thời gian thực"]
```
</details>

## Giấy phép

[Apache-2.0](../../LICENSE) · [NOTICE](../../NOTICE) · [Thành phần bên thứ ba](../../licenses/THIRD_PARTY_NOTICES.md)
