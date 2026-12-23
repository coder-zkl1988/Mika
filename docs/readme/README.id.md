<!-- translated-from: README.md @ b01ffe2f1532 -->
<div align="center">

<img src="../media/logo.png" alt="WanDot" width="88" />

# WanDot

<sub>SoYoung Harness · Android</sub>

**Asisten AI yang tinggal di ponsel Anda: cukup ucapkan satu kalimat, dan pekerjaannya selesai di latar belakang.**

WanDot mengoperasikan aplikasi, menjelajah web, menjalankan kode, membuat gambar dan video, menerima dan melakukan panggilan, serta membaca dan menulis data ponsel Anda. WanDot bekerja di layar latar belakang yang tersembunyi, jadi Anda tetap bisa memakai ponsel seperti biasa.

<sub><a href="#mulai-dalam-tiga-langkah">Mulai ↓</a> · <a href="../README.en.md">Dokumentasi</a></sub>

[English](../../README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Türkçe](README.tr.md) · [Tiếng Việt](README.vi.md) · [Português](README.pt.md) · [Русский](README.ru.md) · Bahasa Indonesia · [العربية](README.ar.md) · [فارسی](README.fa.md) · [ئۇيغۇرچە](README.ug.md) · [Uyghurche](README.ug-Latn.md)

<sub>Versi ini diterjemahkan dari README bahasa Inggris. Jika ada bagian yang terasa janggal atau tidak sesuai dengan aslinya, PR perbaikan sangat diterima.</sub>

</div>

<table>
<tr>
<td align="center" width="20%" valign="top">📱<br/><b>Tidak mengganggu layar Anda</b><br/><sub>Bekerja di layar latar belakang terpisah sementara Anda memakai ponsel</sub></td>
<td align="center" width="20%" valign="top">🧩<br/><b>Bisa dengan aplikasi apa pun</b><br/><sub>Membaca layar dan mencari tombol seperti manusia, tanpa integrasi khusus per aplikasi</sub></td>
<td align="center" width="20%" valign="top">📲<br/><b>Pasang langsung pakai</b><br/><sub>Satu APK: tanpa root, tanpa komputer yang harus terus tersambung</sub></td>
<td align="center" width="20%" valign="top">🔒<br/><b>Chat lokal dan tersinkron</b><br/><sub>Pilih chat lama satu per satu</sub></td>
<td align="center" width="20%" valign="top">🧠<br/><b>Makin pintar seiring dipakai</b><br/><sub>Mengingat preferensi Anda dan mengubah tugas yang selesai menjadi keterampilan</sub></td>
</tr>
</table>

## Apa yang bisa WanDot lakukan untuk Anda

<p align="center">
  <img src="../media/hiyoung.en.light.png" width="238" alt="WanDot" />
  <img src="../media/hiyoung.en.dark.png" width="238" alt="WanDot" />
</p>

- **Aplikasi**: "Rangkum apa saja yang dibahas grup hari ini"; jadikan WanDot asisten digital default, lalu tekan lama tombol daya untuk memanggilnya beserta layar saat ini <sub>(bisa dengan aplikasi apa pun, tanpa root dan tanpa integrasi khusus per aplikasi; login, kode verifikasi, dan pembayaran diserahkan kepada Anda)</sub>
- **Web**: "Lihat apa kata orang tentang earbud ini dan rangkum kelebihan dan kekurangannya", "Unduh PDF makalah ini dan terjemahkan ke bahasa Indonesia" <sub>(peramban bawaan kelas desktop yang tetap masuk, bisa mengunduh dan mengunggah)</sub>
- **File**: "Transkripsikan rekaman ini dan jadikan notulen rapat", "Gabungkan tabel di tangkapan layar ini menjadi satu lembar Excel" <sub>(setiap obrolan punya sandbox Linux yang menjalankan Python, Node, dan shell)</sub>
- **Kreasi**: kirim foto, "ganti latar belakangnya jadi pantai"; "buat video 5 detik dari foto ini" <sub>(gambar dengan OpenAI atau Gemini, video dengan Volcengine Ark Seedance atau OpenAI, semuanya memakai kunci Anda sendiri)</sub>
- **Panggilan**: "Telepon tukang servis dan tanyakan jam berapa dia bisa datang memperbaiki AC besok"; setelah panggilan, susun pesan tindak lanjut <sub>(mode Standar: pengenalan suara → model chat Anda → sintesis suara, model apa pun bisa; atau Waktu nyata dengan OpenAI Realtime, Volcengine Ark Doubao atau Google Gemini Live)</sub>
- **Data ponsel**: "Pindahkan rapat besok ke jam 4 dan kirim SMS ke semua yang diundang", "Kode verifikasi barusan berapa?", "Nyalakan Jangan Ganggu dan matikan besok jam 7"
- **Otomatisasi**: "Lakukan check-in harian saya di aplikasi belanja ini, dan mulai sekarang setiap hari jam 8", "Beri tahu saya kalau harga barang ini turun lebih dari Rp500.000"
- **Aplikasi mini**: "Buatkan pencatat minum air", "Berapa banyak air yang saya minum minggu ini?" <sub>(alat kecil yang dibuat WanDot di chat, masing-masing dengan data dan tampilannya sendiri; tugas terjadwal dan pengingat juga bisa mencatat ke dalamnya)</sub>

## Panggil dari mana saja

| Dari | Caranya |
|---|---|
| **Kapsul mengambang** | Di aplikasi apa pun, ketuk kapsul lalu pilih **Tanya tentang layar ini** untuk mengirim apa yang sedang Anda lihat: "sebaiknya saya balas apa?", "simpan tempat-tempat ini"; Anda juga bisa mengetik atau berbicara |
| **Tekan lama tombol daya** | Setelah WanDot menjadi asisten digital default, tekan lama untuk memanggilnya beserta layar saat ini |
| **Panggilan telepon** | Menerima dan melakukan panggilan untuk Anda, lalu menulis ringkasan dan pesan tindak lanjut |
| **SoYoung Harness Desktop** | Pasangkan melalui jaringan lokal atau akun perusahaan di [Perangkat saya](../device-link.md). Bertukar pesan dan berikan izin terpisah untuk mengirim tugas beserta berkasnya. Berbagi layar hanya tersedia di jaringan lokal. |

## Mulai dalam tiga langkah

1. Instal APK WanDot yang disediakan oleh organisasi Anda.
2. **Hubungkan model**: di Pengaturan › Model, masukkan kunci API, atau cukup masuk dengan akun SoYoung Harness, ChatGPT, xAI, atau OpenRouter ([model dan cara masuk](../models.en.md)). Model ditagih sesuai harga penyedianya; WanDot sendiri gratis.
3. **Untuk mengoperasikan aplikasi di ponsel**: ikuti panduan "Siapkan kontrol ponsel" di Pengaturan dan pasangkan debugging nirkabel di ponsel sekali saja ([panduan penyiapan](../setup-guide.en.md)). Lewati langkah ini jika Anda hanya butuh obrolan, web, dan file.

Lalu coba ucapkan: "Pasang alarm jam 9.40 dan 10.00 besok pagi".

## Dan lainnya

- **Bicara sambil WanDot bekerja**: tambahkan, koreksi, atau hentikan kapan saja selama tugas berjalan; setelah dihentikan, ucapkan "lanjutkan" dan WanDot melanjutkan dari titik terakhir.
- **Tugas tersimpan dan multi-langkah**: simpan hal yang sering Anda ucapkan sebagai templat dengan bagian kosong; rangkai beberapa langkah dan WanDot mengerjakannya berurutan.
- **Tahan untuk bicara**: pengenalan suara bawaan ponsel, belasan penyedia layanan suara, atau paket suara offline.
- **Ekstensi**: server MCP (Notion, GitHub, dan lainnya, dengan penyiapan terpandu) dan plugin; bot Feishu ([Feishu](../feishu.en.md)).
- **Lihat setiap langkah**: putar ulang apa yang diketuk dan diketik di setiap langkah; penggunaan token per hari dan per penyedia.

Secara bawaan WanDot berjalan dalam **mode otonom** dan langsung mengerjakan semuanya; matikan di Pengaturan › Kontrol ponsel agar WanDot bertanya dulu sebelum membayar, menelepon, atau mencopot dan mereset aplikasi ([apa yang WanDot tanyakan dulu](../modes.en.md)). Detail setiap fitur ada di [fitur secara rinci](../features.en.md).

<details>
<summary>Aplikasi dan situs web dengan pengetahuan penggunaan bawaan (yang tidak tercantum tetap bisa dipakai)</summary>

Daftar lengkapnya ada di bagian [And more](../../README.md#and-more) README bahasa Inggris dan diperbarui otomatis setiap kali pengetahuan bawaan berubah.

</details>

<details>
<summary>Penyedia model yang didukung</summary>

Daftar lengkap penyedia bawaan, serta jenis API yang bisa dihubungkan lewat opsi "Kustom" (Custom), ada di bagian [And more](../../README.md#and-more) README bahasa Inggris dan diperbarui otomatis dari kode sumber.

Anda juga bisa tidak memakai kunci dan masuk dengan akun ChatGPT (Go / Plus / Pro / Business), xAI / Grok, atau OpenRouter. Langkah menambahkan model, dan hal yang perlu diketahui tentang setiap cara masuk, ada di [model dan cara masuk](../models.en.md).

</details>

## Ponsel apa saja

Obrolan, web, dan file berjalan mulai Android 10; mengoperasikan aplikasi butuh Android 12, dan **disarankan Android 14+**.

<details>
<summary>Persyaratan rinci</summary>

| | Persyaratan |
|---|---|
| Obrolan, web, file | Android 10 atau lebih baru |
| Mengoperasikan aplikasi ponsel | Android 12 atau lebih baru; **disarankan Android 14+** (layar latar belakang punya fokus sendiri, jadi tidak mengganggu ketikan Anda di layar utama, dan tugas dari obrolan yang berbeda bisa berjalan bersamaan) |
| Sandbox Linux | Perangkat arm64 |
| Panggilan AI | Bergantung pada audio panggilan ponsel; di beberapa model, lawan bicara tidak bisa mendengar AI |

</details>

## Privasi & keamanan

- Model pilihan menerima permintaan Anda. SoYoung Harness menyinkronkan chat perusahaan baru dan berkas lampiran asli. Chat lama disinkronkan hanya jika dipilih. Kunci API dienkripsi di ponsel. Menghapus salinan cloud mempertahankan chat lokal dan berkas yang disimpan terpisah.
- Memori hanya menyimpan preferensi dan cara kerja yang sudah Anda sampaikan dengan jelas, dan Anda bisa melihat, mengubah, atau menghapusnya; kata sandi, kode, dan nomor kartu hanya disimpan jika Anda memintanya untuk diingat.
- Mengoperasikan aplikasi dan situs web pihak ketiga secara otomatis bisa melanggar ketentuan layanan mereka, jadi gunakan pertimbangan Anda sendiri. Untuk hal penting, periksa hasilnya ([penafian](../disclaimer.en.md)). Aplikasi seperti WeChat punya kontrol risiko sendiri dan bisa menampilkan peringatan keamanan atau membatasi login saat dioperasikan otomatis: jaga frekuensinya dan berhati-hatilah dengan akun penting.

<details>
<summary><b>Tanya jawab</b></summary>

**Debugging nirkabel mati sendiri?** Android mematikannya saat Anda ganti Wi-Fi atau memulai ulang ponsel. Dengan izin Anda, WanDot menyalakannya kembali sendiri; jika tetap tidak tersambung, kembali ke "Siapkan kontrol ponsel" dan pasangkan lagi.

**Tidak menemukan debugging nirkabel di ponsel?** Beberapa sistem ponsel tidak menyertakannya. Sebagai gantinya, Anda bisa memulai pembantu ponsel dari komputer lewat USB; lihat [panduan penyiapan](../setup-guide.en.md).

**Ada layar yang tidak bisa dibaca atau ditangkap?** Halaman seperti pembayaran dan isian kata sandi memblokir tangkapan layar, jadi di sana WanDot meminta Anda mengambil alih.

**Bisakah saya memakai model yang berjalan di komputer sendiri?** Bisa: pilih "Kustom" (Custom) sebagai penyedia dan masukkan alamatnya di jaringan lokal Anda.

**Apakah aplikasinya tersedia dalam bahasa Indonesia?** Ya. Antarmuka aplikasi tersedia dalam bahasa Indonesia, Inggris, Arab, Persia, Tionghoa Sederhana, Tionghoa Tradisional, Jepang, Korea, Spanyol, Portugis, Rusia, Turki, dan Vietnam, mengikuti bahasa sistem, dan bisa diganti di Pengaturan › Bahasa & tampilan. Pengetahuan bawaan tentang aplikasi dan situs web ditulis dalam bahasa Tionghoa, tetapi itu tidak membatasi Anda: model bisa membacanya dengan baik, dan Anda bisa berbicara dengan WanDot dalam bahasa Indonesia.

Jawaban lainnya ada di [FAQ](../faq.en.md).

</details>

## Cara kerjanya

Pembantu ponsel dijalankan lewat debugging nirkabel (cukup dipasangkan sekali) dan membuka aplikasi di layar virtual terpisah; WanDot membaca struktur antarmuka, melihat tangkapan layar jika itu belum cukup, lalu memutuskan apa yang diketuk berikutnya. Desain lengkapnya ada di [catatan arsitektur](../dev/architecture.md).

<details>
<summary>Diagram</summary>

```mermaid
flowchart LR
    you["Yang Anda ucapkan"] --> mobile["WanDot<br/>(di ponsel Anda)"]
    mobile <--> model["Penyedia model pilihan Anda"]
    mobile --> screen["Layar latar belakang<br/>pembantu ponsel + aksesibilitas"] --> apps["Aplikasi di ponsel"]
    mobile --> web["Peramban bawaan"] --> sites["Situs web"]
    mobile --> data["Data ponsel<br/>SMS, kalender, kontak…"]
    mobile --> box["Sandbox Linux"]
    mobile --> call["Panggilan<br/>suara real-time"]
```
</details>

## Lisensi

[Apache-2.0](../../LICENSE) · [NOTICE](../../NOTICE) · [Komponen pihak ketiga](../../licenses/THIRD_PARTY_NOTICES.md)
