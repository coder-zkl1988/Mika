<!-- translated-from: README.md @ b01ffe2f1532 -->
<div align="center">

<img src="../media/logo.png" alt="WanDot" width="88" />

# WanDot

<sub>SoYoung Harness · Android</sub>

**Telefonunda yaşayan yapay zekâ asistanı: tek bir cümle söyle, işi arka planda halletsin.**

Uygulamaları kullanır, web'de gezinir, kod çalıştırır, görsel ve video üretir, aramaları yanıtlar ve arama yapar, telefonundaki verileri okur ve yazar. İşi gizli bir arka plan ekranında yapar, böylece sen telefonunu her zamanki gibi kullanmaya devam edersin.

<sub><a href="#üç-adımda-başla">Hemen başla ↓</a> · <a href="../README.en.md">Belgeler</a></sub>

[English](../../README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · Türkçe · [Tiếng Việt](README.vi.md) · [Português](README.pt.md) · [Русский](README.ru.md) · [Bahasa Indonesia](README.id.md) · [العربية](README.ar.md) · [فارسی](README.fa.md) · [ئۇيغۇرچە](README.ug.md) · [Uyghurche](README.ug-Latn.md)

</div>

<table>
<tr>
<td align="center" width="20%" valign="top">📱<br/><b>Ekranına dokunmaz</b><br/><sub>Sen telefonunu kullanırken ayrı bir arka plan ekranında çalışır</sub></td>
<td align="center" width="20%" valign="top">🧩<br/><b>Her uygulamayla çalışır</b><br/><sub>Ekranı okur ve butonları bir insan gibi bulur, uygulama başına entegrasyon gerekmez</sub></td>
<td align="center" width="20%" valign="top">📲<br/><b>Kur ve kullan</b><br/><sub>Tek bir APK: root yok, sürekli takılı duran bir bilgisayar yok</sub></td>
<td align="center" width="20%" valign="top">🔒<br/><b>Yerel ve eşitlenen sohbetler</b><br/><sub>Eski sohbetleri tek tek seçin</sub></td>
<td align="center" width="20%" valign="top">🧠<br/><b>Kullandıkça gelişir</b><br/><sub>Tercihlerini hatırlar ve bitirdiği görevleri becerilere (skill) dönüştürür</sub></td>
</tr>
</table>

## Senin için neler yapabilir

<p align="center">
  <img src="../media/hiyoung.en.light.png" width="238" alt="WanDot" />
  <img src="../media/hiyoung.en.dark.png" width="238" alt="WanDot" />
</p>

- **Uygulamalar**: "Grupta bugün neler konuşulduğunu özetle"; WanDot'yı varsayılan dijital asistan yap ve o anki ekranla çağırmak için güç düğmesine uzun bas <sub>(her uygulamayla çalışır, root ve uygulama başına entegrasyon gerekmez; girişler, doğrulama kodları ve ödemeler sana bırakılır)</sub>
- **Web**: "İnsanların bu kulaklıklar hakkında ne dediğine bak, artılarını ve eksilerini özetle", "Bu makalenin PDF'ini indir ve Türkçeye çevir" <sub>(yerleşik, masaüstü sınıfı bir tarayıcı: oturumunu açık tutar, indirir ve yükler)</sub>
- **Dosyalar**: "Bu kaydı yazıya dök ve toplantı notuna çevir", "Bu ekran görüntülerindeki tabloları tek bir Excel tablosunda birleştir" <sub>(her sohbetin Python, Node ve shell çalıştıran bir Linux sandbox'ı var)</sub>
- **Üret**: bir fotoğraf gönder, "arka planı bir plajla değiştir"; "bu fotoğraftan 5 saniyelik bir video yap" <sub>(görseller OpenAI veya Gemini ile, videolar Volcengine Ark Seedance veya OpenAI ile, hepsi kendi anahtarınla)</sub>
- **Aramalar**: "Tamirciyi ara ve yarın klimayı tamire saat kaçta gelebileceğini sor"; bir aramadan sonra takip mesajı taslağı hazırla <sub>(Standart modda konuşma tanıma → sohbet modeliniz → konuşma sentezi, istediğiniz modellerle; ya da OpenAI Realtime, Volcengine Ark Doubao veya Google Gemini Live ile Gerçek zamanlı mod)</sub>
- **Telefon verileri**: "Yarınki toplantıyı 4'e al ve davet edilen herkese mesaj at", "Az önceki doğrulama kodu neydi?", "Rahatsız Etmeyin'i aç ve yarın 7'de kapat"
- **Otomasyon**: "Bu alışveriş uygulamalarında günlük girişlerimi yap, bundan sonra da her gün 8'de", "Bunun fiyatı 50 dolardan fazla düşünce bana haber ver"
- **Mini uygulamalar**: "Bana su içme takipçisi yap", "Bu hafta ne kadar su içtim?" <sub>(WanDot'nın sohbette yaptığı küçük araçlar; her birinin kendi verisi ve ekranı var, zamanlanmış görevler ve hatırlatıcılar da bunlara kayıt ekleyebilir)</sub>

## Her yerden çağır

| Nereden | Nasıl |
|---|---|
| **Yüzen kapsül** | Herhangi bir uygulamada kapsüle dokun ve baktığın şeyi göndermek için **Bu ekran hakkında sor**'u seç: "nasıl cevap vereyim?", "bu yerleri kaydet"; yazarak ya da konuşarak da kullanabilirsin |
| **Güç düğmesine uzun basma** | WanDot varsayılan dijital asistan olduğunda, uzun basınca o anki ekran ekli olarak çağrılır |
| **Telefon aramaları** | Senin yerine aramaları yanıtlar ve arama yapar, sonra bir özet ve takip mesajları yazar |
| **SoYoung Harness Desktop** | [Cihazlarım](../device-link.md) bölümünden yerel ağ veya kurumsal hesap üzerinden eşleştirin. Mesajlaşabilir ve ayrıca izin vererek görev ve dosya gönderebilirsiniz. Ekran paylaşımı yalnızca yerel ağda çalışır. |

## Üç adımda başla

1. Kurumunuzun sağladığı WanDot APK dosyasını kurun.
2. **Bir model bağla**: Settings › Model (Ayarlar › Model) bölümünde bir API anahtarı gir ya da bir SoYoung Harness, ChatGPT, xAI veya OpenRouter hesabıyla giriş yap ([modeller ve giriş](../models.en.md)). Modeller sağlayıcının fiyatlarıyla ücretlendirilir; WanDot'nın kendisi ücretsizdir.
3. **Telefon uygulamalarını kullandırmak için**: Ayarlar'daki "Set up phone control" (Telefon kontrolünü kur) sihirbazını izle ve telefonda kablosuz hata ayıklamayı (wireless debugging) bir kez eşleştir ([kurulum rehberi](../setup-guide.en.md)). Yalnızca sohbet, web ve dosyalar istiyorsan bu adımı atla.

Sonra şunu söylemeyi dene: "Yarın sabah 9:40 ve 10:00 için alarm kur".

## Dahası

- **Çalışırken konuş**: görev sürerken istediğin an ekleme yap, düzelt ya da durdur; durdurduktan sonra "devam et" dersen kaldığı yerden sürdürür.
- **Kayıtlı ve çok adımlı görevler**: sık söylediğin şeyleri boşlukları olan şablonlar olarak kaydet; birkaç adımı zincirle, sırayla yapsın.
- **Basılı tutup konuş**: telefonun yerleşik konuşma tanıması, bir düzineden fazla konuşma sağlayıcısı ya da çevrimdışı bir ses paketi.
- **Genişletmeler**: MCP sunucuları (Notion, GitHub ve daha fazlası, rehberli kurulumla) ve eklentiler; bir Feishu botu ([Feishu](../feishu.en.md)).
- **Her adımı gör**: her adımda neye dokunduğunu ve ne yazdığını yeniden oynat; güne ve sağlayıcıya göre token kullanımı.

WanDot varsayılan olarak **otonom modda** çalışır ve her şeyi doğrudan yapar; Ayarlar › Telefon kontrolü'nden kapatırsan ödeme, arama, uygulama kaldırma veya sıfırlamadan önce sana sorar ([WanDot'nın önce sorduğu şeyler](../modes.en.md)). Her özelliğin ayrıntıları için [ayrıntılı özelliklere](../features.en.md) bak.

<details>
<summary>Yerleşik kullanım bilgisi olan uygulamalar ve web siteleri (listede olmayanlar da çalışır)</summary>

Tam liste, İngilizce README'deki [And more](../../README.md#and-more) bölümünde ve yerleşik bilgiyle birlikte otomatik olarak güncelleniyor.

</details>

<details>
<summary>Desteklenen model sağlayıcıları</summary>

Yerleşik sağlayıcı ön ayarlarının ve "Custom" (Özel) ile bağlanabilen API türlerinin tam listesi İngilizce README'deki [And more](../../README.md#and-more) bölümünde ve kodla birlikte otomatik olarak güncelleniyor.

Anahtar kullanmadan bir ChatGPT (Go / Plus / Pro / Business), xAI / Grok veya OpenRouter hesabıyla da giriş yapabilirsin. Model ekleme adımları ve her girişle ilgili bilinmesi gerekenler [modeller ve giriş](../models.en.md) sayfasında.

</details>

## Hangi telefonlar

Sohbet, web ve dosyalar Android 10'dan itibaren çalışır; uygulamaları kullanmak için Android 12 gerekir ve **Android 14+ önerilir**.

<details>
<summary>Ayrıntılı gereksinimler</summary>

| | Gereksinim |
|---|---|
| Sohbet, web, dosyalar | Android 10 veya üzeri |
| Telefon uygulamalarını kullanma | Android 12 veya üzeri; **Android 14+ önerilir** (arka plan ekranının kendi odağı olduğu için ana ekranda yazmana engel olmaz ve farklı sohbetlerdeki görevler aynı anda çalışabilir) |
| Linux sandbox | arm64 cihazlar |
| AI aramaları | Telefonun arama sesine bağlıdır; birkaç modelde karşı taraf yapay zekâyı duyamaz |

</details>

## Gizlilik ve güvenlik

- İstekler seçtiğiniz modele iletilir. SoYoung Harness yeni kurumsal sohbetleri ve eklerin asıllarını eşitler. Eski sohbetlerden yalnızca seçtikleriniz eşitlenir. API anahtarları telefonda şifreli saklanır. Bulut kopyasını sildiğinizde yerel sohbetler ve ayrı kaydettiğiniz dosyalar kalır.
- Hafıza yalnızca açıkça söylediğin tercihleri ve iş yapma biçimlerini tutar; bunları görebilir, düzenleyebilir ya da silebilirsin. Şifreler, kodlar ve kart numaraları yalnızca hatırlamasını istediğinde saklanır.
- Üçüncü taraf uygulamaları ve web sitelerini otomatik olarak kullanmak onların kullanım koşullarına aykırı olabilir, bu yüzden kendi muhakemeni kullan. Önemli işler için sonuçları kontrol et ([sorumluluk reddi](../disclaimer.en.md)). WeChat gibi uygulamaların kendi risk denetimleri vardır; otomatik kullanıldıklarında güvenlik uyarısı gösterebilir veya girişi kısıtlayabilirler: hızı makul tut ve önemli hesaplarda dikkatli ol.

<details>
<summary><b>SSS</b></summary>

**Kablosuz hata ayıklama kendiliğinden mi kapandı?** Android, Wi-Fi değiştirdiğinde ya da telefonu yeniden başlattığında onu kapatır. İzin verirsen WanDot onu kendisi yeniden açar; yine de bağlanamazsa "Set up phone control" bölümüne dönüp tekrar eşleştir.

**Telefonumda kablosuz hata ayıklamayı bulamıyorum?** Bazı telefon sistemlerinde bu özellik yoktur. Telefon yardımcısını bunun yerine USB ile bir bilgisayardan başlatabilirsin; bkz. [kurulum rehberi](../setup-guide.en.md).

**Bazı ekranlar okunamıyor ya da görüntüsü alınamıyor mu?** Ödeme ve şifre girişi gibi sayfalar ekran görüntüsünü engeller, bu yüzden WanDot orada işi sana bırakır.

**Kendi bilgisayarımda çalışan bir modeli kullanabilir miyim?** Evet: sağlayıcı olarak "Custom" seç ve yerel ağındaki adresini gir.

**Uygulama Türkçe mi?** Evet. Uygulama arayüzü Türkçe, İngilizce, Arapça, Farsça, Basitleştirilmiş Çince, Geleneksel Çince, Japonca, Korece, İspanyolca, Portekizce, Rusça, Endonezce ve Vietnamca dillerinde; sistem dilini izler ve Settings › Language & appearance (Ayarlar › Dil ve görünüm) bölümünden değiştirilebilir. Yerleşik uygulama ve web sitesi bilgisi Çince yazılmış, ama bu seni sınırlamaz: model onu rahatça okur ve sen WanDot ile Türkçe konuşabilirsin.

Daha fazla cevap [SSS](../faq.en.md) sayfasında.

</details>

## Nasıl çalışır

Telefon yardımcısı kablosuz hata ayıklama üzerinden başlatılır (bir kez eşleştirmek yeter) ve uygulamaları ayrı bir sanal ekranda açar; WanDot arayüz yapısını okur, bu yetmediğinde bir ekran görüntüsüne bakar ve sonra neye dokunacağına karar verir. Tasarımın tamamı [mimari notlarında](../dev/architecture.md).

<details>
<summary>Diyagram</summary>

```mermaid
flowchart LR
    you["Söylediğin şey"] --> mobile["WanDot<br/>(telefonunda)"]
    mobile <--> model["Seçtiğin model sağlayıcısı"]
    mobile --> screen["Arka plan ekranı<br/>telefon yardımcısı + erişilebilirlik"] --> apps["Telefondaki uygulamalar"]
    mobile --> web["Yerleşik tarayıcı"] --> sites["Web siteleri"]
    mobile --> data["Telefon verileri<br/>SMS, takvim, kişiler…"]
    mobile --> box["Linux sandbox"]
    mobile --> call["Aramalar<br/>gerçek zamanlı ses"]
```
</details>

## Lisans

[Apache-2.0](../../LICENSE) · [NOTICE](../../NOTICE) · [Üçüncü taraf bileşenler](../../licenses/THIRD_PARTY_NOTICES.md)
