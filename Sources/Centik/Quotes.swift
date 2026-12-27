import AppKit
import SwiftUI

struct Saying: Equatable {
    let text: String
    let author: String
}

/// Günün sözü. Yalnızca kaynağı sağlam sözler: atasözleri, klasik eserlerden doğrulanabilir alıntılar.
/// (İnternette yanlış atfedilen "Mevlana/Einstein sözleri" bilerek yok.)
enum Quotes {
    static let all: [Saying] = Lang.isTurkish
        ? authored + proverbs.map { Saying(text: $0, author: "Atasözü") }
        : englishProverbs.map { Saying(text: $0, author: "Proverb") }

    private static let englishProverbs: [String] = [
        "A stitch in time saves nine.",
        "Actions speak louder than words.",
        "All that glitters is not gold.",
        "Better late than never.",
        "Birds of a feather flock together.",
        "Don't count your chickens before they hatch.",
        "Don't put all your eggs in one basket.",
        "Every cloud has a silver lining.",
        "Fortune favours the bold.",
        "Good things come to those who wait.",
        "Honesty is the best policy.",
        "If it ain't broke, don't fix it.",
        "It's no use crying over spilt milk.",
        "Look before you leap.",
        "Many hands make light work.",
        "Necessity is the mother of invention.",
        "No pain, no gain.",
        "Practice makes perfect.",
        "Rome wasn't built in a day.",
        "Slow and steady wins the race.",
        "Still waters run deep.",
        "Strike while the iron is hot.",
        "The early bird catches the worm.",
        "The proof of the pudding is in the eating.",
        "There's no place like home.",
        "Two heads are better than one.",
        "Two wrongs don't make a right.",
        "Well begun is half done.",
        "When in Rome, do as the Romans do.",
        "Where there's a will, there's a way.",
        "Where there's smoke, there's fire.",
        "You can't judge a book by its cover.",
        "You reap what you sow.",
        "A journey of a thousand miles begins with a single step.",
        "A watched pot never boils.",
        "A friend in need is a friend indeed.",
        "A rolling stone gathers no moss.",
        "Absence makes the heart grow fonder.",
        "All's well that ends well.",
        "An apple a day keeps the doctor away.",
        "Better safe than sorry.",
        "Curiosity killed the cat.",
        "Don't bite off more than you can chew.",
        "Easy come, easy go.",
        "Haste makes waste.",
        "Hope for the best, prepare for the worst.",
        "Laughter is the best medicine.",
        "Let sleeping dogs lie.",
        "Measure twice, cut once.",
        "Never put off till tomorrow what you can do today.",
        "Out of sight, out of mind.",
        "Patience is a virtue.",
        "Prevention is better than cure.",
        "The grass is always greener on the other side.",
        "The pen is mightier than the sword.",
        "Time and tide wait for no man.",
        "Too many cooks spoil the broth.",
        "Variety is the spice of life.",
        "What goes around comes around.",
        "You can't have your cake and eat it.",
        "You can lead a horse to water, but you can't make it drink.",
    ]

    private static let authored: [Saying] = [
        .init(text: "İlim ilim bilmektir, ilim kendin bilmektir. Sen kendini bilmezsen, bu nice okumaktır.", author: "Yunus Emre"),
        .init(text: "Söz ola kese savaşı, söz ola kestire başı.", author: "Yunus Emre"),
        .init(text: "Gelin tanış olalım, işi kolay kılalım; sevelim sevilelim, dünya kimseye kalmaz.", author: "Yunus Emre"),
        .init(text: "Bir kez gönül yıktın ise, bu kıldığın namaz değil.", author: "Yunus Emre"),
        .init(text: "Dinle, bu ney nasıl şikâyet ediyor, ayrılıkları nasıl anlatıyor.", author: "Mevlânâ, Mesnevî"),
        .init(text: "Eline, beline, diline sahip ol.", author: "Hacı Bektaş-ı Velî"),
        .init(text: "Selâm verdim, rüşvet değildir deyü almadılar.", author: "Fuzûlî, Şikâyetnâme"),
        .init(text: "Hayatta en hakiki mürşit ilimdir.", author: "Mustafa Kemal Atatürk"),
        .init(text: "Yurtta sulh, cihanda sulh.", author: "Mustafa Kemal Atatürk"),
        .init(text: "Ömrümüz kısa değil; biz onun çoğunu boşa harcıyoruz.", author: "Seneca"),
        .init(text: "İyi bir insanın nasıl olması gerektiğini tartışmayı bırak, öyle ol.", author: "Marcus Aurelius"),
        .init(text: "Binlerce yıl yaşayacakmışsın gibi yaşama.", author: "Marcus Aurelius"),
        .init(text: "Seni üzen şeyin kendisi değil, ona dair yargındır; onu da şu an değiştirebilirsin.", author: "Marcus Aurelius"),
        .init(text: "İnsanları rahatsız eden şeyler değil, şeyler hakkındaki yargılarıdır.", author: "Epiktetos"),
        .init(text: "Sorgulanmamış bir hayat yaşanmaya değmez.", author: "Sokrates"),
        .init(text: "Aynı nehirde iki kez yıkanılmaz.", author: "Herakleitos"),
        .init(text: "Bildiğini bildiğini, bilmediğini bilmediğini bilmek; işte bilgi budur.", author: "Konfüçyüs"),
        .init(text: "Bin millik yolculuk tek bir adımla başlar.", author: "Lao Tzu"),
        .init(text: "Olmak ya da olmamak, işte bütün mesele bu.", author: "Shakespeare, Hamlet"),
        .init(text: "Bütün dünya bir sahnedir.", author: "Shakespeare, Size Nasıl Geliyorsa"),
        .init(text: "Her şeyden önce: kendine karşı dürüst ol.", author: "Shakespeare, Hamlet"),
        .init(text: "Mutlu aileler birbirine benzer; her mutsuz ailenin mutsuzluğu kendine özgüdür.", author: "Tolstoy, Anna Karenina"),
        .init(text: "Güzellik dünyayı kurtaracak.", author: "Dostoyevski, Budala"),
        .init(text: "Hepimiz çamurun içindeyiz ama bazılarımız yıldızlara bakıyor.", author: "Oscar Wilde"),
        .init(text: "Ayartma dışında her şeye karşı koyabilirim.", author: "Oscar Wilde"),
        .init(text: "Beni öldürmeyen şey güçlendirir.", author: "Nietzsche"),
        .init(text: "Yaşamak için bir nedeni olan, her türlü nasıla katlanabilir.", author: "Nietzsche"),
        .init(text: "İnsanların çoğu sessiz bir umutsuzluk içinde yaşar.", author: "Thoreau, Walden"),
        .init(text: "En iyi, iyinin düşmanıdır.", author: "Voltaire"),
        .init(text: "Vakit nakittir.", author: "Benjamin Franklin"),
        .init(text: "Hayal gücü bilgiden daha önemlidir.", author: "Albert Einstein"),
        .init(text: "Düşünüyorum, öyleyse varım.", author: "Descartes"),
        .init(text: "Kendini bil.", author: "Delfi Tapınağı yazıtı"),
        .init(text: "Ben gelmedim dava için, benim işim sevi için; dostun evi gönüllerdir, gönüller yapmaya geldim.", author: "Yunus Emre"),
        .init(text: "Mal sahibi, mülk sahibi; hani bunun ilk sahibi? Mal da yalan, mülk de yalan; var biraz da sen oyalan.", author: "Yunus Emre"),
        .init(text: "Ete kemiğe büründüm, Yunus diye göründüm.", author: "Yunus Emre"),
        .init(text: "Dağlar ile taşlar ile çağırayım Mevlâm seni.", author: "Yunus Emre"),
        .init(text: "Bâki kalan bu kubbede bir hoş sadâ imiş.", author: "Bâkî"),
        .init(text: "Hoşça bak zâtına kim zübde-i âlemsin sen.", author: "Şeyh Gâlib"),
        .init(text: "Âyinesi iştir kişinin, lâfa bakılmaz.", author: "Ziya Paşa"),
        .init(text: "Aşk derdiyle hoşem, el çek ilâcımdan tabîb.", author: "Fuzûlî"),
        .init(text: "Halk içinde muteber bir nesne yok devlet gibi; olmaya devlet cihanda bir nefes sıhhat gibi.", author: "Kanuni Sultan Süleyman (Muhibbî)"),
        .init(text: "Allah'a dayan, sa'ye sarıl, hikmete râm ol.", author: "Mehmet Âkif Ersoy, Safahat"),
        .init(text: "Üstte gök çökmedikçe, altta yer delinmedikçe, Türk milleti, ilini töreni kim bozabilir?", author: "Bilge Kağan Yazıtı"),
        .init(text: "Muhtaç olduğun kudret, damarlarındaki asil kanda mevcuttur.", author: "Mustafa Kemal Atatürk"),
        .init(text: "Öğretmenler! Yeni nesli sizler yetiştireceksiniz.", author: "Mustafa Kemal Atatürk"),
        .init(text: "Yaşamak bir ağaç gibi tek ve hür ve bir orman gibi kardeşçesine.", author: "Nâzım Hikmet"),
        .init(text: "En güzel deniz, henüz gidilmemiş olanıdır.", author: "Nâzım Hikmet"),
        .init(text: "Bedava yaşıyoruz, bedava; hava bedava, bulut bedava.", author: "Orhan Veli"),
        .init(text: "İstanbul'u dinliyorum, gözlerim kapalı.", author: "Orhan Veli"),
        .init(text: "Ye kürküm ye!", author: "Nasreddin Hoca fıkrası"),
        .init(text: "Dünyanın merkezi tam burası; inanmazsan ölç.", author: "Nasreddin Hoca fıkrası"),
        .init(text: "Bütün insanlar doğaları gereği bilmek ister.", author: "Aristoteles, Metafizik"),
        .init(text: "Bir kırlangıçla bahar gelmez.", author: "Aristoteles, Nikomakhos'a Etik"),
        .init(text: "İnsan, doğası gereği siyasal bir varlıktır.", author: "Aristoteles, Politika"),
        .init(text: "Başlangıç, işin en önemli kısmıdır.", author: "Platon, Devlet"),
        .init(text: "Haksızlık yapmaktansa haksızlığa uğramak yeğdir.", author: "Platon, Gorgias"),
        .init(text: "Hayat kısa, sanat uzun.", author: "Hipokrat"),
        .init(text: "İnsan her şeyin ölçüsüdür.", author: "Protagoras"),
        .init(text: "Ölüm bizim için bir hiçtir: biz varken o yok, o varken biz yokuz.", author: "Epikuros"),
        .init(text: "Gölge etme, başka ihsan istemem.", author: "Diyojen"),
        .init(text: "Ben dünya vatandaşıyım.", author: "Diyojen"),
        .init(text: "Hiçbir şeyde aşırıya kaçma.", author: "Delfi Tapınağı yazıtı"),
        .init(text: "Bazı şeyler elimizdedir, bazıları değildir.", author: "Epiktetos"),
        .init(text: "Öğretirken öğreniriz.", author: "Seneca"),
        .init(text: "Her yerde olan, hiçbir yerde değildir.", author: "Seneca"),
        .init(text: "Hangi limana gideceğini bilmeyene hiçbir rüzgâr yardım etmez.", author: "Seneca"),
        .init(text: "Ruhun, düşüncelerinin rengine boyanır.", author: "Marcus Aurelius"),
        .init(text: "En iyi intikam, ona benzememektir.", author: "Marcus Aurelius"),
        .init(text: "Tarih, hayatın öğretmenidir.", author: "Cicero"),
        .init(text: "Günü yakala.", author: "Horatius"),
        .init(text: "Geldim, gördüm, yendim.", author: "Julius Caesar"),
        .init(text: "Zar atıldı.", author: "Julius Caesar"),
        .init(text: "Bana bir dayanak noktası verin, dünyayı yerinden oynatayım.", author: "Arşimet"),
        .init(text: "Kendine yapılmasını istemediğin şeyi başkasına yapma.", author: "Konfüçyüs"),
        .init(text: "Hata yapıp düzeltmemek, asıl hatadır.", author: "Konfüçyüs"),
        .init(text: "Öğrenip düşünmemek boşunadır; düşünüp öğrenmemek tehlikelidir.", author: "Konfüçyüs"),
        .init(text: "Başkalarını bilen bilgedir; kendini bilen aydınlanmıştır.", author: "Lao Tzu"),
        .init(text: "Dünyada sudan yumuşak bir şey yoktur; ama sert olanı yenmede ondan üstünü de yoktur.", author: "Lao Tzu"),
        .init(text: "Düşmanını tanı, kendini tanı; yüz savaşta bir kez bile yenilmezsin.", author: "Sun Tzu, Savaş Sanatı"),
        .init(text: "En büyük zafer, savaşmadan kazanılandır.", author: "Sun Tzu, Savaş Sanatı"),
        .init(text: "Nefret, nefretle sona ermez; yalnızca sevgiyle sona erer.", author: "Dhammapada"),
        .init(text: "Buraya giren, umudu kapıda bıraksın.", author: "Dante, İlahi Komedya"),
        .init(text: "Söyle bana kiminle gezdiğini, söyleyeyim sana kim olduğunu.", author: "Cervantes, Don Kişot"),
        .init(text: "Kısalık, zekânın ruhudur.", author: "Shakespeare, Hamlet"),
        .init(text: "Sonu iyi biten her şey iyidir.", author: "Shakespeare"),
        .init(text: "Gül, başka bir adla anılsa da yine güzel kokar.", author: "Shakespeare, Romeo ve Juliet"),
        .init(text: "Bilgi güçtür.", author: "Francis Bacon"),
        .init(text: "Bazı kitaplar tadılmalı, bazıları yutulmalı, pek azı çiğnenip sindirilmelidir.", author: "Francis Bacon"),
        .init(text: "İyi bir zihne sahip olmak yetmez; asıl olan onu iyi kullanmaktır.", author: "Descartes"),
        .init(text: "Kalbin, aklın bilmediği nedenleri vardır.", author: "Pascal"),
        .init(text: "İnsan doğanın en zayıf sazlığıdır; ama düşünen bir sazlıktır.", author: "Pascal"),
        .init(text: "Bu mektubu uzun yazdım, çünkü kısa yazmaya vaktim olmadı.", author: "Pascal"),
        .init(text: "Daha ileriyi gördüysem, devlerin omuzlarında durduğum içindir.", author: "Isaac Newton"),
        .init(text: "Ne biliyorum?", author: "Montaigne"),
        .init(text: "Bahçemizi işlemeliyiz.", author: "Voltaire, Candide"),
        .init(text: "İnsan özgür doğar, oysa her yerde zincire vurulmuştur.", author: "Rousseau, Toplum Sözleşmesi"),
        .init(text: "Aklını kullanma cesaretini göster!", author: "Kant"),
        .init(text: "İki şey ruhumu hayranlıkla doldurur: üzerimdeki yıldızlı gökyüzü ve içimdeki ahlak yasası.", author: "Kant"),
        .init(text: "Bilmek yetmez, uygulamak gerekir; istemek yetmez, yapmak gerekir.", author: "Goethe"),
        .init(text: "Erken yatıp erken kalkmak insanı sağlıklı, zengin ve akıllı yapar.", author: "Benjamin Franklin"),
        .init(text: "İnsan istediğini yapabilir ama istediğini isteyemez.", author: "Schopenhauer"),
        .init(text: "Uçuruma uzun süre bakarsan, uçurum da sana bakar.", author: "Nietzsche"),
        .init(text: "Müziksiz hayat bir hata olurdu.", author: "Nietzsche"),
        .init(text: "Zamanların en iyisiydi, zamanların en kötüsüydü.", author: "Dickens, İki Şehrin Hikâyesi"),
        .init(text: "Bütün savaşçıların en güçlüsü şu ikisidir: zaman ve sabır.", author: "Tolstoy, Savaş ve Barış"),
        .init(text: "İnsan her şeye alışan bir varlıktır.", author: "Dostoyevski, Ölüler Evinden Anılar"),
        .init(text: "Kısalık, yeteneğin kız kardeşidir.", author: "Çehov"),
        .init(text: "Basitleştir, basitleştir.", author: "Thoreau, Walden"),
        .init(text: "Aptalca bir tutarlılık, küçük zihinlerin umacısıdır.", author: "Emerson"),
        .init(text: "Tecrübe, insanların hatalarına verdikleri addır.", author: "Oscar Wilde"),
        .init(text: "Yaşamak dünyanın en nadir şeyidir; çoğu insan yalnızca var olur.", author: "Oscar Wilde"),
        .init(text: "Hayat bisiklete binmek gibidir; dengeni korumak için hareket etmelisin.", author: "Albert Einstein"),
        .init(text: "Bir kitap, içimizdeki donmuş denize inen bir balta olmalıdır.", author: "Kafka"),
        .init(text: "Asıl görülmesi gereken gözle görülmez; insan ancak yüreğiyle doğruyu görebilir.", author: "Saint-Exupéry, Küçük Prens"),
        .init(text: "Sevmek, birbirine bakmak değil, birlikte aynı yöne bakmaktır.", author: "Saint-Exupéry"),
        .init(text: "Bütün hayvanlar eşittir ama bazı hayvanlar daha eşittir.", author: "George Orwell, Hayvan Çiftliği"),
        .init(text: "Talih, cesurlardan yanadır.", author: "Terentius"),
        .init(text: "Karakter, insanın kaderidir.", author: "Herakleitos"),
    ]

    private static let proverbs: [String] = [
        "Damlaya damlaya göl olur.", "Sakla samanı, gelir zamanı.", "Bin bilsen de bir bilene danış.",
        "Tatlı dil yılanı deliğinden çıkarır.", "Acele işe şeytan karışır.", "Ağaç yaşken eğilir.",
        "Bir elin nesi var, iki elin sesi var.", "Söz gümüşse sükût altındır.", "Dost acı söyler.",
        "Ak akçe kara gün içindir.", "İşleyen demir ışıldar.", "Sabırla koruk helva olur.",
        "Mum dibine ışık vermez.", "Dereyi görmeden paçaları sıvama.", "Az veren candan, çok veren maldan.",
        "Yalancının mumu yatsıya kadar yanar.", "Bugünün işini yarına bırakma.", "Kervan yolda düzülür.",
        "Ateş düştüğü yeri yakar.", "Görünen köy kılavuz istemez.", "Çok yaşayan bilmez, çok gezen bilir.",
        "Bir musibet bin nasihatten iyidir.", "Dost kara günde belli olur.",
        "Gönül ne kahve ister ne kahvehane; gönül sohbet ister, kahve bahane.",
        "Bir fincan kahvenin kırk yıl hatırı vardır.", "Akıl akıldan üstündür.", "Rüzgâr eken fırtına biçer.",
        "Ne ekersen onu biçersin.", "Hamama giren terler.", "Öfkeyle kalkan zararla oturur.",
        "Her yokuşun bir inişi vardır.", "Gün doğmadan neler doğar.", "Lafla peynir gemisi yürümez.",
        "Emek olmadan yemek olmaz.", "Bilmemek ayıp değil, öğrenmemek ayıp.", "Sağlık varlıktan yeğdir.",
        "Davulun sesi uzaktan hoş gelir.", "Ayağını yorganına göre uzat.", "Taşıma su ile değirmen dönmez.",
        "Komşu komşunun külüne muhtaçtır.", "Gülme komşuna, gelir başına.", "Üzüm üzüme baka baka kararır.",
        "Her işte bir hayır vardır.", "Su uyur, düşman uyumaz.", "Eski dost düşman olmaz.",
        "Keskin sirke küpüne zarar.", "Kaz gelecek yerden tavuk esirgenmez.", "Yuvayı dişi kuş yapar.",
        "Bal tutan parmağını yalar.", "Her kuşun eti yenmez.", "Ağlamayan çocuğa meme vermezler.",
        "Sütten ağzı yanan yoğurdu üfleyerek yer.", "Ummadığın taş baş yarar.", "İyilik eden iyilik bulur.",
        "Isıracak it dişini göstermez.", "Nerede birlik, orada dirlik.",
        "Yavaş yavaş yürüyen yol alır.", "Zaman her şeyin ilacıdır.", "Mart kapıdan baktırır, kazma kürek yaktırır.",
        "Sabreden derviş muradına ermiş.",
        "Ak koyunun kara kuzusu da olur.",
        "Akıl yaşta değil baştadır.",
        "Armut dibine düşer.",
        "Aslan yattığı yerden belli olur.",
        "Az olsun, öz olsun.",
        "Bal bal demekle ağız tatlanmaz.",
        "Balık baştan kokar.",
        "Baş başa vermeyince taş yerinden kalkmaz.",
        "Besle kargayı, oysun gözünü.",
        "Bin işit, bir söyle.",
        "Bir çiçekle yaz olmaz.",
        "Bir deli kuyuya taş atmış, kırk akıllı çıkaramamış.",
        "Bir koltuğa iki karpuz sığmaz.",
        "Boş çuval ayakta durmaz.",
        "Bugünkü tavuk yarınki kazdan iyidir.",
        "Bülbülü altın kafese koymuşlar, \"Ah vatanım!\" demiş.",
        "Can çıkmayınca huy çıkmaz.",
        "Çalma elin kapısını, çalarlar kapını.",
        "Çivi çiviyi söker.",
        "Çok bilen çok yanılır.",
        "Dağ dağa kavuşmaz, insan insana kavuşur.",
        "Damdan düşen halimden bilir.",
        "Demir tavında dövülür.",
        "Denize düşen yılana sarılır.",
        "Derdini söylemeyen derman bulamaz.",
        "Deveye \"Boynun eğri\" demişler, \"Nerem doğru ki?\" demiş.",
        "Doğru söyleyeni dokuz köyden kovarlar.",
        "Dost başa, düşman ayağa bakar.",
        "Ateş olmayan yerden duman çıkmaz.",
        "Dünya bir pencere, her gelen bakar geçer.",
        "El elden üstündür.",
        "Elin ağzı torba değil ki büzesin.",
        "Eski çamlar bardak oldu.",
        "Evdeki hesap çarşıya uymaz.",
        "Fazla mal göz çıkarmaz.",
        "Geç olsun da güç olmasın.",
        "Gönül kimi severse güzel odur.",
        "Güneş balçıkla sıvanmaz.",
        "Gülü seven dikenine katlanır.",
        "Her güzelin bir kusuru vardır.",
        "Her horoz kendi çöplüğünde öter.",
        "Her yiğidin bir yoğurt yiyişi vardır.",
        "Hatasız kul olmaz.",
        "İki cambaz bir ipte oynamaz.",
        "İnsan yedisinde ne ise yetmişinde de odur.",
        "İsteyenin bir yüzü kara, vermeyenin iki yüzü.",
        "İşten artmaz, dişten artar.",
        "İt ürür, kervan yürür.",
        "Kedi uzanamadığı ciğere mundar der.",
        "Kılıç kınını keser.",
        "Kimse \"ayranım ekşi\" demez.",
        "Komşunun tavuğu komşuya kaz görünür.",
        "Korkunun ecele faydası yok.",
        "Kul sıkışmayınca Hızır yetişmez.",
        "Mal canın yongasıdır.",
        "Meyve veren ağacı taşlarlar.",
        "Mızrak çuvala sığmaz.",
        "Minareyi çalan kılıfını hazırlar.",
        "Misafir umduğunu değil, bulduğunu yer.",
        "Ne şiş yansın ne kebap.",
        "Perşembenin gelişi çarşambadan bellidir.",
        "Sabrın sonu selamettir.",
        "Sağ elin verdiğini sol el görmesin.",
        "Sel gider, kum kalır.",
        "Sona kalan dona kalır.",
        "Su testisi su yolunda kırılır.",
        "Tavşan dağa küsmüş, dağın haberi olmamış.",
        "Tencere yuvarlanmış, kapağını bulmuş.",
        "Tok açın halinden bilmez.",
        "Ucuz etin yahnisi yavan olur.",
        "Üzüm ye, bağını sorma.",
        "Yağmur yağarken küpleri doldurmalı.",
        "Yalnız taş duvar olmaz.",
        "Yılanın başı küçükken ezilir.",
        "Zahmetsiz rahmet olmaz.",
        "Zararın neresinden dönülse kârdır.",
        "Atalar sözü, aklın gözü.",
        "Kızım sana söylüyorum, gelinim sen anla.",
        "Bin dost az, bir düşman çok.",
        "Eşek hoşaftan ne anlar?",
        "Ağacı kurt, insanı dert yer.",
        "Aç ayı oynamaz.",
        "Acemi katır kervan bozar.",
        "Akan su yosun tutmaz.",
        "Alma mazlumun ahını, çıkar aheste aheste.",
        "Altın yerde paslanmaz.",
        "Baba malı tez tükenir.",
        "Bakarsan bağ olur, bakmazsan dağ olur.",
        "Beş parmak bir değildir.",
        "Büyük lokma ye, büyük söz söyleme.",
        "Cefayı çeken bilir, sefayı süren ne bilir.",
        "Çok söz yalansız, çok mal haramsız olmaz.",
        "Dertsiz baş bulunmaz.",
        "Dost ile ye, iç; alışveriş etme.",
        "Dünya malı dünyada kalır.",
        "Düşman karınca ise de hor bakma.",
        "Elma dalından uzak düşmez.",
        "Gözden ırak olan gönülden de ırak olur.",
        "Hak yerini bulur.",
        "Hocanın dediğini yap, yaptığını yapma.",
        "İki gönül bir olunca samanlık seyran olur.",
        "Kanaat tükenmez hazinedir.",
        "Kendi düşen ağlamaz.",
        "Kurt kocayınca köpeğin maskarası olur.",
        "Oğlan dayıya, kız halaya çeker.",
        "Yedi kere ölç, bir kere biç.",
        "Para parayı çeker.",
        "Sağır duymaz, uydurur.",
        "Sakınan göze çöp batar.",
        "Su akarken testiyi doldurmalı.",
        "Taş yerinde ağırdır.",
        "Terzi kendi söküğünü dikemez.",
        "Yavuz hırsız ev sahibini bastırır.",
        "Yüz verirsen astarını da ister.",
        "Kuş kanadıyla, insan arkadaşıyla.",
        "Söz bir, Allah bir.",
        "Kılıç yarası iyileşir, dil yarası iyileşmez.",
        "Huylu huyundan vazgeçmez.",
        "Gönül ferman dinlemez.",
        "Dervişin fikri ne ise zikri de odur.",
        "Garip kuşun yuvasını Allah yapar.",
        "Tok evin aç kedisi olmaz.",
        "Arayan Mevlasını da bulur, belasını da.",
        "Her gün bayram değil.",
        "Dost ağlatır, düşman güldürür.",
        "Sabah ola, hayrola.",
        "Her karanlık gecenin bir aydınlık sabahı vardır.",
        "Ana gibi yar olmaz, Bağdat gibi diyar olmaz.",
        "Atın ölümü arpadan olsun.",
        "Cahile söz anlatmak, deveye hendek atlatmaktan güçtür.",
        "Deli deliyi görünce değneğini saklar.",
        "Dilin kemiği yok.",
        "Düşenin dostu olmaz.",
        "Etme bulma dünyası.",
        "Gelen ağam, giden paşam.",
        "Göz görmeyince gönül katlanır.",
        "Güvenme varlığa, düşersin darlığa.",
        "Her şey olacağına varır.",
        "Horozu çok olan köyde sabah geç olur.",
        "İnsanın eti yenmez, derisi giyilmez; tatlı dilinden başka nesi var?",
        "İş bilenin, kılıç kuşananın.",
        "Karga yavrusuna bakmış, \"Benim ak pak yavrum\" demiş.",
        "Kırk yıllık Kani, olur mu Yani?",
        "Kurt dumanlı havayı sever.",
        "Ölmüş eşek kurttan korkmaz.",
        "Söz ağızdan bir kere çıkar.",
        "Vakitsiz öten horozun başını keserler.",
        "Yazın gölge hoş, kışın çuval boş.",
        "Zengin arabasını dağdan aşırır, fakir düz ovada yolunu şaşırır.",
        "Adam adama gerek olur.",
        "Ağlarsa anam ağlar, gerisi yalan ağlar.",
        "Ağaca çıkan keçinin dala bakan oğlağı olur.",
        "Bir dirhem et, bin ayıp örter.",
        "Dağ ne kadar yüce olsa, yol onun üstünden aşar.",
        "Kara gün kararıp kalmaz.",
        "Kimi kimsesi olmayanın Allah'ı vardır.",
        "Komşu hakkı, Tanrı hakkı.",
        "Ateş ile barut bir arada durmaz.",
        "Kör ölür, badem gözlü olur.",
        "Kel ölür, sırma saçlı olur.",
        "İnsan düşe kalka büyür.",
        "Zor oyunu bozar.",
        "El için ağlayan gözden olur.",
        "Cami yıkılmış ama mihrabı yerinde.",
        "Bir ağızdan çıkan bin ağıza yayılır.",
        "Dost dostun aynasıdır.",
        "Yolcu yolunda gerek.",
        "Gün ola, harman ola.",
        "Ne doğrarsan aşına, o gelir kaşığına.",
        "Kaçan balık büyük olur.",
        "Ekmek elden, su gölden.",
        "Kendi gözündeki merteği görmez, elin gözündeki çöpü arar.",
        "Kötü komşu insanı ev sahibi yapar.",
        "Yalancının evi yanmış, kimse inanmamış.",
        "Kuru kaşık ağız yırtar.",
        "Bin ah bir borç ödemez.",
        "Borç yiğidin kamçısıdır.",
        "Anlayana sivrisinek saz, anlamayana davul zurna az.",
        "Ağır ol ki batman gelesin.",
        "Dikensiz gül olmaz.",
        "Su küçüğün, sofra büyüğün.",
        "Başa gelen çekilir.",
        "Ev alma, komşu al.",
        "Kurunun yanında yaş da yanar.",
        "El elin eşeğini türkü çağırarak arar.",
        "İnsan sözünden, hayvan yularından tutulur.",
    ]

    /// 365 söz: her gün değişir; sıra sabit bir karıştırmayla belirlenir (komşu günler benzemesin).
    static func forDay(_ date: Date = Date(), offset: Int = 0) -> Saying {
        let day = Int(date.timeIntervalSince1970 / 86400) + offset
        let n = all.count
        let i = ((day &* 7919) % n + n) % n // 7919 asal: sırayı dağıtır
        return all[i]
    }
}

/// Paylaşım görseli (1200×675, Twitter oranı)
struct QuoteCard: View {
    let quote: Saying
    let background: Color

    var body: some View {
        ZStack {
            LinearGradient(colors: [background, background.opacity(0.85), .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 28) {
                Spacer()
                Text("“").font(.system(size: 140, weight: .bold, design: .serif)).foregroundStyle(.white.opacity(0.22))
                    .frame(height: 70, alignment: .top)
                Text(quote.text)
                    .font(.system(size: quote.text.count > 70 ? 46 : 58, weight: .semibold, design: .serif))
                    .foregroundStyle(.white)
                    .lineSpacing(6)
                    .fixedSize(horizontal: false, vertical: true)
                if !quote.author.isEmpty {
                    Text("— " + quote.author)
                        .font(.system(size: 28, weight: .medium, design: .serif))
                        .foregroundStyle(.white.opacity(0.65))
                }
                Spacer()
                Spacer()
                HStack(spacing: 10) {
                    Image(systemName: "rectangle.topthird.inset.filled")
                    Text(L("Çentik · günün sözü", "Çentik · quote of the day")).fontWeight(.semibold)
                }
                .font(.system(size: 22))
                .foregroundStyle(.white.opacity(0.5))
            }
            .padding(80)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(width: 1200, height: 675)
        .environment(\.colorScheme, .dark)
    }

    @MainActor
    func renderPNG() -> NSImage? {
        let r = ImageRenderer(content: self)
        r.scale = 1
        return r.nsImage
    }
}

@MainActor
final class QuoteStore: ObservableObject {
    @Published private(set) var offset = 0
    @Published var toast: String?

    var current: Saying { Quotes.forDay(offset: offset) }

    func next() { withAnimation(.easeInOut(duration: 0.2)) { offset += 1 } }

    /// Görseli panoya kopyalar ve Twitter paylaşım penceresini açar.
    func share(background: Color) {
        let q = current
        if let img = QuoteCard(quote: q, background: background).renderPNG() {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([img])
        }
        let text = "“\(q.text)” — \(q.author)\n\n#Çentik"
        var c = URLComponents(string: "https://x.com/intent/post")!
        c.queryItems = [.init(name: "text", value: text)]
        if let url = c.url { NSWorkspace.shared.open(url) }
        show(L("Görsel panoda — gönderiye ⌘V ile ekle", "Image copied — add it to your post with ⌘V"))
    }

    private func show(_ msg: String) {
        withAnimation { toast = msg }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            withAnimation { self?.toast = nil }
        }
    }
}

/// Panelin altındaki ince satır
struct QuoteLine: View {
    @ObservedObject var quotes: QuoteStore
    let background: Color

    var body: some View {
        HStack(spacing: 8) {
            if let t = quotes.toast {
                Label(t, systemImage: "checkmark.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.green.opacity(0.9))
            } else {
                Button { quotes.next() } label: {
                    (Text("“\(quotes.current.text)” ").italic()
                     + Text("— \(quotes.current.author)").foregroundColor(.white.opacity(0.4)))
                        .font(.system(size: 11, design: .serif))
                        .foregroundStyle(.white.opacity(0.62))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Günün sözü — sonrakine geçmek için tıkla", "Quote of the day — click for the next one"))
            }
            Spacer(minLength: 0)
            Button { quotes.share(background: background) } label: {
                Image(systemName: "square.and.arrow.up").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.45))
            .help(L("Twitter'da paylaş", "Share on X"))
        }
    }
}
