<img src="docs/simge.png" width="128" align="right">

# Çentik 🇹🇷

MacBook'unun çentiğini (notch) işe yarar bir panele çeviren, **baştan sona Türkçe**, açık kaynak bir macOS uygulaması.

**Beğendiysen ⭐ vererek destek ol** — daha çok kişinin bulmasını sağlar.
Fareyi çentiğe götür → panel açılır. Uzaklaştır → kapanır.

[![▶️ Demo videosunu izle (26 sn)](docs/muzik.png)](https://github.com/mahmutceelik/centik/releases/download/v0.7.0/demo.mp4)

**[▶️ Demo videosunu izle (26 sn)](https://github.com/mahmutceelik/centik/releases/download/v0.7.0/demo.mp4)**

![Kapalı hal: müzik çalarken](docs/kapali.png)
![Kapalı hal: vakte 12 dakika kala](docs/kapali-vakit.png)

| Müzik | Raf |
|---|---|
| ![](docs/muzik.png) | ![](docs/raf.png) |

| Vakit | Piyasa |
|---|---|
| ![](docs/vakit.png) | ![](docs/kur.png) |

| Takvim | Anımsatıcı |
|---|---|
| ![](docs/takvim.png) | ![](docs/animsatici.png) |

| Günün sözü paylaşım görseli |
|---|
| ![](docs/soz-paylasim.png) |

| İlk kurulum | Ayarlar |
|---|---|
| ![](docs/hosgeldin.png) | ![](docs/ayarlar.png) |

## Özellikler (v0.7)
- **Müzik / video:** Spotify, Apple Müzik, Chrome, Safari, YouTube… sistemde ne çalıyorsa (macOS "Şimdi Çalıyor")
- **Canlı etkinlik:** Çalarken kapalı çentikte mini kapak ve rengini kapaktan alan Apple tarzı ses dalgası
- **Raf:** Dosyaları çentiğe sürükle-bırak, sonra istediğin yere sürükleyip çıkar
- **Vakit:** 81 il için Diyanet namaz vakitleri; vakte 15 dk kala kapalı çentikte hatırlatma
- **Piyasa:** Dolar, Euro, Sterlin, Gram/Çeyrek altın, Bitcoin, Ethereum
- **Takvim:** Apple Takvim + Mac'e eklenmiş Google Takvim (izin isteyerek)
- **Anımsatıcı:** Apple Anımsatıcılar, tek tıkla tamamla (izin isteyerek)
- **Günün sözü:** Panelin altında her gün yeni bir söz (365 söz, bir yıl boyunca tekrar yok: atasözleri, Yunus Emre, Marcus Aurelius…); tek tıkla Twitter'da görselli paylaşım
- **Kişiselleştirme:** İlk açılışta bölüm seçimi; Ayarlar'dan sıra, açma/kapama ve arka plan rengi
- **Menü çubuğu:** Ayarlar, girişte başlat, çıkış

## İndir ve kur
1. [Releases](../../releases) sayfasından `Centik-x.y.z.dmg` dosyasını indir, aç.
2. **Çentik**'i **Uygulamalar** klasörüne sürükle.
3. İlk açılışta macOS uyarı verir (uygulama henüz Apple tarafından notarize edilmedi):
   **Sistem Ayarları → Gizlilik ve Güvenlik → "Yine de Aç"**. Bir kez yeterli.

Gereksinim: macOS 14+, Intel ve Apple Silicon (evrensel).

## Derleme
Xcode gerekmez, Command Line Tools yeterli (`xcode-select --install`).

```bash
./install.sh     # derler, /Applications'a kurar ve başlatır
./make-dmg.sh    # dağıtım için build/Centik-<sürüm>.dmg üretir
```

Sadece derlemek için `./build.sh` (çıktı: `build/Çentik.app`).
İlk açılışta Çentik kendini **girişte başlat** listesine ekler; menü çubuğundaki simgeden kapatabilirsin.

Kullanışlı parametreler:
- `--acik` → panel sürekli açık kalır (demo videosu çekerken)
- `--snapshot <klasör>` → her sekmenin PNG görüntüsünü kaydeder

Simgeyi yeniden çizmek için: `swiftc Tools/MakeIcon.swift -o mkicon && ./mkicon icon.png`

## Yol haritası
- [x] **v0.2** Kapalıyken çentiğin yanında mini kapak + ses dalgası animasyonu
- [x] **v0.4** Girişte otomatik başlat, menü çubuğu simgesi
- [x] **v0.3** Namaz vakitleri (şehir seçmeli), sonraki vakte geri sayım
- [x] **v0.5** Takvim, Anımsatıcılar, kripto, kişiselleştirme, her uygulamadan medya
- [ ] **v0.4** Süper Lig skorları canlı etkinliği
- [ ] Pano geçmişi
- [ ] Kişiselleştirilmiş piyasa (kendi döviz/kripto listen)
- [ ] Google Takvim'e doğrudan bağlanma (Google hesabı Mac'e eklenmeden)
- [x] **v0.7** Uygulama simgesi, evrensel (Intel + Apple Silicon) .dmg
- [ ] **v1.0** Apple Developer imzası + notarization (uyarısız kurulum), tanıtım sitesi

## Kod yapısı
| Dosya | Görev |
|---|---|
| `AppDelegate.swift` | Çentik penceresi, fare takibi, açma/kapama |
| `NotchView.swift` | Çentik şekli, sekmeler, sürükle-bırak |
| `Music.swift` | Şimdi Çalıyor (köprü üzerinden), yedek olarak AppleScript |
| `MediaBridge/` | MediaRemote köprüsü (Objective-C dylib + perl başlatıcı) |
| `Agenda.swift` | Takvim ve Anımsatıcılar (EventKit) |
| `Preferences.swift` | Tercihler, Ayarlar ve İlk kurulum pencereleri |
| `Shelf.swift` | Dosya rafı |
| `Prayer.swift` | Namaz vakitleri (Aladhan API, Diyanet yöntemi) |
| `Market.swift` | Döviz & altın (truncgil), kripto (CoinGecko) |
| `StatusMenu.swift` | Menü çubuğu simgesi, girişte başlat |
| `Quotes.swift` | Günün sözü listesi, paylaşım görseli |
| `Snapshot.swift` | Ekran görüntüsü modu |

## Destek ol 💜
Çentik ücretsiz ve açık kaynak. Desteklemenin en kolay yolları:
- ⭐ **Repoya yıldız ver**
- 🐦 **Paylaş:** Twitter'da `#Çentik` etiketiyle; günün sözü paylaşım düğmesi bunu tek tıkla yapar
- 🐛 **Hata bildir / fikir öner:** [Issues](../../issues/new/choose)
- 🧑‍💻 **Katkı ver:** [Katkı rehberi](CONTRIBUTING.md)

## Lisans
[MIT](LICENSE)

## İlham
[Sapphire](https://github.com/cshariq/Sapphire)'dan ilham alındı. Bu proje sıfırdan yazılmıştır, Sapphire kodu içermez.
