# Katkı Rehberi

Çentik'e katkı vermek istediğin için teşekkürler! 🙌

## Nasıl katkı verebilirsin?
- 🐛 **Hata bildir:** [Yeni bir issue aç](../../issues/new/choose) ve "Hata bildirimi" şablonunu doldur.
- 💡 **Özellik öner:** Aynı yerden "Özellik isteği" şablonunu kullan.
- 📜 **Günün sözü:** Yanlış atfedilmiş bir söz mü gördün, ya da eklenmesini istediğin bir söz mü var? "Söz düzeltme/öneri" şablonunu kullan. Lütfen **kaynak** ekle: listede yalnızca kime ait olduğu doğrulanabilen sözler var.
- 🧑‍💻 **Kod gönder:** Repoyu fork'la, bir dal aç, değişikliğini yap ve pull request gönder.

## Geliştirme ortamı
Xcode gerekmez; Command Line Tools yeterli:
```bash
xcode-select --install
./install.sh          # derle, /Applications'a kur, başlat
```
Arayüz değişikliklerini ekran izni olmadan kontrol etmek için:
```bash
build/Çentik.app/Contents/MacOS/Centik --snapshot /tmp/goruntuler
```

## Kurallar
- Arayüz metinleri iki dilde yazılır: `L("Bugün", "Today")`. İngilizceyi `--dil en --snapshot <klasör>` ile kontrol et.
- `@State` gibi SwiftUI makroları Command Line Tools ile derlenmiyor; durum için `ObservableObject` kullan.
- Yeni bir veri kaynağı (API) ekliyorsan ücretsiz ve anahtarsız olmasına dikkat et.
- Pull request'te ne değiştiğini ve nasıl test ettiğini kısaca yaz; arayüz değiştiyse ekran görüntüsü ekle.
