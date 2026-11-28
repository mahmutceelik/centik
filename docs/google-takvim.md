# Google Takvim'i doğrudan bağlama

Çentik, Google Takvim etkinliklerini iki yoldan gösterebilir:

1. **En kolayı (önerilen):** Mac'ine Google hesabını ekle
   *Sistem Ayarları → İnternet Hesapları → Google*. Takvimlerin Apple Takvim'e gelir, Çentik de Takvim izniyle onları gösterir.
2. **Doğrudan bağlantı (deneysel):** Google hesabını Mac'e eklemek istemiyorsan, kendi Google Cloud projenle bağlanabilirsin. Adımlar aşağıda.

## Doğrudan bağlantı için 5 adım

1. [Google Cloud Console](https://console.cloud.google.com/)'da yeni bir proje oluştur.
2. **API'ler ve Hizmetler → Kitaplık**'tan **Google Calendar API**'yi etkinleştir.
3. **OAuth izin ekranı**'nı yapılandır: Kullanıcı türü *Harici*, uygulama adı *Çentik*. **Test kullanıcıları**'na kendi Gmail adresini ekle.
4. **Kimlik bilgileri → Kimlik bilgisi oluştur → OAuth istemci kimliği**, uygulama türü **Masaüstü uygulaması**.
5. Çıkan **İstemci kimliği** ve **İstemci sırrı**'nı Çentik → Ayarlar → *Google Takvim (doğrudan)* bölümüne yapıştır ve **Google ile bağlan**'a bas.

Tarayıcıda Google izin sayfası açılır. "Google bu uygulamayı doğrulamadı" uyarısı görürsen *Gelişmiş → Çentik'e git* de; bu uyarı uygulama kendi projen olduğu için çıkar.

## Gizlilik
- Çentik yalnızca **okuma** izni ister (`calendar.readonly`).
- Bağlantı anahtarı Mac'inin **Anahtar Zinciri**'nde saklanır; hiçbir sunucuya gönderilmez.
- Ayarlar'dan **Bağlantıyı kes** ile istediğin an kaldırabilirsin.
