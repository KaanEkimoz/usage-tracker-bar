# Usage Tracker

AI aboneliklerinizi tek yerden izleyen sade bir macOS menü çubuğu uygulaması ve masaüstü widget'ı.

- **Menü çubuğu paneli:** En üstte aylık toplam maliyet (₺). Her araç için bir kart: kalan kullanım, limitin sıfırlanmasına kalan süre, plan, ücret ve yenileme tarihi.
- **Masaüstü widget'ı:** Küçük, orta ve büyük boyutlarda aynı özet.
- **Yenileme hatırlatıcıları:** Yenilemeden N gün önce saat 10:00'da bildirim gelir.
- **Kur:** USD→TRY kuru TCMB'nin günlük kurundan alınır, elle de girilebilir.
- **Menü çubuğu:** Sol tık paneli açar; sağ tık Ayarlar, Yenile ve Çıkış menüsünü gösterir.
- **Dil:** İngilizce ve Türkçe. macOS dilini izler; tarih, saat ve yüzde biçimleri de sistem ayarlarına uyar.

[CodexBar](https://github.com/steipete/CodexBar) (MIT) temel alınmıştır. Sağlayıcıların veri çekme mantığı CodexBar'ın kodundan sadeleştirilerek taşındı.

## Desteklenen araçlar

| Araç | Kaynak | Gerekenler |
|---|---|---|
| Claude | `api.anthropic.com/api/oauth/usage` | Claude Code ile giriş yapılmış olması (Keychain: `Claude Code-credentials`) |
| ChatGPT / Codex | `chatgpt.com/backend-api/wham/usage` | `codex login` (`~/.codex/auth.json`) |
| Gemini | `cloudcode-pa.googleapis.com` kotası | Gemini CLI girişi. Bireysel hesaplarda Google bu kotayı vermiyorsa elle girilir |
| Antigravity | Yerel dil sunucusu (`127.0.0.1`, Connect JSON) | Antigravity'nin açık olması |
| Grok | `cli-chat-proxy.grok.com/v1/billing` | `grok login` ya da Ayarlar'a yapıştırılan token |
| ElevenLabs | `api.elevenlabs.io/v1/user/subscription` | `user_read` izinli API anahtarı (Keychain'de saklanır) |
| Higgsfield | Elle giriş | Kalan kredi ve toplam kredi |
| Meshy | `api.meshy.ai/openapi/v1/balance` | API anahtarı (Keychain'de saklanır); aylık kredi girilirse yüzde de gösterilir |

Otomatik çekilebilen her araç Ayarlar'dan **Elle** moduna da alınabilir.

Ayarlar'daki **Planlar** menüsü, her araç için güncel liste fiyatlarını (Kasım 2026) tek tıkla doldurur; kredili araçlarda aylık kredi de dolar. Fiyatlar ve kaynakları `Shared/PlanPresets.swift` içinde. Türkiye TL fiyatları App Store / Google Play fiyatlarıdır (Meshy hariç, o resmi TL fiyatıdır); Grok fiyatları resmi sayfadan doğrulanamadı.

## Derleme

Gerekenler: Xcode 26+ ve [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
xcodegen generate
xcodebuild -project UsageTracker.xcodeproj -scheme UsageTracker -configuration Release -derivedDataPath build -allowProvisioningUpdates build
cp -R build/Build/Products/Release/UsageTracker.app /Applications/
open /Applications/UsageTracker.app
```

Widget ile uygulama aynı App Group'u (`<TEAM_ID>.com.kaanekimoz.usagetracker`) paylaşır. Başka bir geliştirici hesabıyla derlerken `project.yml` içindeki `DEVELOPMENT_TEAM` ile `Shared/SharedStore.swift` içindeki `groupID` değerini değiştirin.

Widget'ı eklemek için masaüstüne sağ tıklayın, **Widget'ları Düzenle**'yi seçin ve "AI Abonelikleri"ni arayın.

## Yapı

```
App/        Menü çubuğu uygulaması (SwiftUI MenuBarExtra)
  Core/       Durum, kur, bildirimler
  Providers/  Araç başına kullanım verisi çekiciler (CodexBar'dan taşındı)
  UI/         Panel ve ayarlar
Widget/     WidgetKit uzantısı
Shared/     Uygulama ve widget'ın ortak modelleri ve App Group deposu
```

## Gizlilik

Tüm veriler bilgisayarınızda kalır. Uygulama yalnızca araçların kendi API'lerine ve kur kaynağına bağlanır. Codex ve Gemini token'ları yenilendiğinde, CLI'ların çalışmaya devam etmesi için yeni token'lar kendi dosyalarına geri yazılır.
