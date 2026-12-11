<div align="center">
  <img src="docs/images/logo.png" width="112" alt="Usage Tracker logosu">
  <h1>Usage Tracker</h1>
  <p>AI kotalarını, abonelik maliyetlerini ve yenileme tarihlerini macOS menü çubuğundan takip et.</p>
  <p><strong>macOS 14+</strong> · Türkçe ve İngilizce</p>
  <p><strong><a href="https://github.com/KaanEkimoz/usage-tracker-bar/releases/latest/download/UsageTracker.dmg">Usage Tracker’ı İndir</a></strong></p>
  <p><a href="#ekran-görüntüleri">Ekran görüntüleri</a> · <a href="#desteklenen-araçlar">Desteklenen araçlar</a> · <a href="#kurulum">Kurulum</a></p>
</div>

## Ekran görüntüleri

<div align="center">
  <img src="docs/images/panel-light.png" width="330" alt="Açık temada aylık maliyet, kullanım kotaları, sıfırlanma saatleri ve yenileme tarihleri">
  <img src="docs/images/panel-dark.png" width="330" alt="Koyu temada aylık maliyet, kullanım kotaları, sıfırlanma saatleri ve yenileme tarihleri">
</div>

<p align="center"><em>Menü çubuğu paneli, açık ve koyu tema</em></p>

<div align="center">
  <img src="docs/images/widget.png" width="420" alt="Masaüstü widget’ında aylık toplam, kullanım halkaları ve sıradaki yenileme">
</div>

<p align="center"><em>Orta boy masaüstü widget’ı</em></p>

<div align="center">
  <img src="docs/images/settings.png" width="680" alt="Ayarlar ekranında araç listesi, abonelik planı, ücret, yenileme tarihi ve kullanım kaynağı">
</div>

<p align="center"><em>Abonelik ayarları · Tüm görüntüler örnek verilerle oluşturuldu.</em></p>

## Özellikler

- **Kotalar ve sıfırlanma saatleri.** Panel kullanım yüzdesini, limitin ne zaman sıfırlanacağını ve kredili araçlarda kalan bakiyeyi gösterir. Desteklenen araçlar otomatik yenilenir. Ayarlar’dan elle giriş de yapılabilir.
- **Aylık toplam TL.** TL ve USD abonelikleri tek toplamda gör. Yıllık planlar aylık karşılıklarıyla hesaba katılır. USD kuru TCMB’den alınır veya elle girilebilir.
- **Yenileme hatırlatıcıları.** Planı, ücreti ve faturalama tarihini kaydet. Yenilemeden kaç gün önce bildirim alacağını Genel ayarlarından seç.
- **Masaüstü widget’ı.** Küçük, orta ve büyük boylarda aylık toplamı, kullanım durumunu ve sıradaki yenilemeyi gör.
- **Sağ tık kısayolları.** Ayarları ve takip edilen araçların hesap sayfalarını aç, girişte açılmayı yönet, güncellemeleri denetle veya sorun bildir.

## Desteklenen araçlar

| Araç | Kullanım kaynağı |
| --- | --- |
| Claude | Claude Code oturumu |
| ChatGPT / Codex | Codex CLI oturumu (`codex login`) |
| GitHub Copilot | GitHub CLI oturumu (`gh auth login`) veya Ayarlar’dan GitHub ile giriş |
| Gemini | Gemini CLI oturumu. Hesap kota verisi sunmuyorsa elle giriş |
| Antigravity | Açık olan Antigravity uygulamasının yerel dil sunucusu |
| Grok | Ayarlar’dan xAI ile giriş, Grok CLI oturumu veya elle eklenen token |
| ElevenLabs | `user_read` izinli API anahtarı |
| Higgsfield | Elle kredi girişi |
| Meshy | API anahtarıyla kredi bakiyesi. Aylık limit girildiğinde kullanım yüzdesi |
| Google Flow | Elle kredi girişi |

Ayarlar’daki **Planlar** menüsü planı, fiyatı ve varsa kredi limitini doldurur. Ödediğin tutarı sonradan düzenleyebilirsin. Liste fiyatlarının tarih ve kaynakları [plan tanımlarında](Shared/PlanPresets.swift) yer alır.

## Kurulum

1. [En son DMG’yi indir](https://github.com/KaanEkimoz/usage-tracker-bar/releases/latest/download/UsageTracker.dmg). GitHub’da depoya erişimi olan hesabınla oturum açman gerekir.
2. DMG’yi aç, Usage Tracker’ı **Uygulamalar** klasörüne sürükle ve aç. Developer ID ile imzalanmış ve Apple tarafından onaylanmış paket, Apple Silicon ve Intel Mac’ler için tek bir DMG olarak sunulur.
3. Menü çubuğundaki simgeye tıkla. **Ayarlar**’dan takip edeceğin araçları ve abonelik bilgilerini gir.
4. Widget için masaüstüne sağ tıkla, **Widget’ları Düzenle**’yi seç ve **AI Abonelikleri**’ni ara.

### Güncellemeler

Menü çubuğu simgesine sağ tıklayıp **Güncellemeleri Denetle…** seçeneğini kullan. Yeni sürüm varsa Sparkle penceresinden indirip kurabilir ve uygulamayı yeniden açabilirsin. Sparkle, imzalı güncelleme kaynağını ve DMG’yi doğrular.

Özel depoya uygulama içinden erişmek için GitHub CLI’da `gh auth login` ile depoya erişimi olan hesabı kullan. **v0.1.0** kullanıyorsan Sparkle’a geçmek için güncel DMG’yi bir kez indirip Uygulamalar klasörüne taşı.

### Kaynaktan derleme

Derlemek için Xcode 26+ ve [XcodeGen](https://github.com/yonaskolb/XcodeGen) gerekir.

```bash
brew install xcodegen
Scripts/build.sh release
open build/Build/Products/Release
```

Kendi Apple geliştirici hesabınla derlerken [proje ayarlarındaki](project.yml) `DEVELOPMENT_TEAM` değerini ve [ortak depodaki](Shared/SharedStore.swift) App Group tanımını hesabına göre güncelle. Uygulama ile widget aynı App Group’u kullanır.

### DMG oluşturma

`Scripts/make-dmg.sh` yerel test paketini oluşturur. Dağıtım paketi için aynı Apple ekibine ait Developer ID Application sertifikası ve Anahtar Zinciri’nde kayıtlı bir `notarytool` profiliyle `NOTARY_PROFILE=profil-adı Scripts/make-dmg.sh` çalıştır. Çıktılar `build/dmg/` klasörüne yazılır.

### Sürüm yayımlama

1. `project.yml` içindeki sürümü ve yapı numarasını artır.
2. `NOTARY_PROFILE=profil-adı Scripts/make-dmg.sh` ile dağıtım DMG’lerini hazırla.
3. `Scripts/make-appcast.sh <sürüm> <sürüm-notları.md>` ile imzalı `appcast.xml` oluştur. Bu adım, Anahtar Zinciri’ndeki `UsageTracker` Sparkle anahtarını kullanır.
4. `v<sürüm>` etiketli GitHub sürümüne `appcast.xml`, `UsageTracker-<sürüm>.dmg` ve `UsageTracker.dmg` dosyalarını ekle. Son sürümü ve uygulama içinden güncelleme akışını doğrula.

### Kaldırma

Varsa masaüstü widget’ını kaldır ve **Ayarlar → Genel** bölümünden oturum açınca başlatmayı kapat. Usage Tracker’dan çık, ardından uygulamayı **Uygulamalar** klasöründen Çöp Kutusu’na taşı.

## Destek

**Ayarlar → Genel → Destek** bölümünden sorun bildirebilir veya özellik önerebilirsiniz. GitHub’da düzenlenebilir bir taslak açılır. **Tanı Bilgilerini Kopyala** uygulama sürümünü, macOS sürümünü ve arayüz dilini yerel panoya kopyalar.

## Gizlilik ve lisans

Abonelik bilgileri Mac’inde saklanır. Ayarlar’dan eklenen API anahtarları ve token’lar macOS Anahtar Zinciri’ne kaydedilir. Otomatik takip için ilgili sağlayıcılara, döviz kuru için TCMB’ye bağlanılır.

Usage Tracker, [CodexBar](https://github.com/steipete/CodexBar) temel alınarak geliştirildi. Kaynak kodu [MIT lisansıyla](LICENSE) dağıtılır. Ürün adları ve marka logoları ilgili sahiplerine aittir.
