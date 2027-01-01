import AppKit
import Foundation
import SwiftUI

struct Quote: Identifiable {
    let id: String       // "fx:USD", "crypto:bitcoin", "stock:THYAO.IS"
    let name: String
    let price: Double
    let change: Double   // yüzde
    var symbol = "₺"
    var subtitle: String?
    var date = Date()    // verinin kaynaktaki tarihi; kaynak vermiyorsa alındığı an

    /// Yarım saatten eski veri güncelmiş gibi gösterilmez
    func isStale(at now: Date) -> Bool { now.timeIntervalSince(date) > 1800 }
}

/// Piyasa listesinde seçilebilecek bir varlık
struct Asset: Identifiable, Hashable {
    enum Kind: String { case fx, gold, crypto, stock }
    let kind: Kind
    let code: String     // USD, GRA, bitcoin, THYAO.IS
    let name: String
    var id: String { "\(kind.rawValue):\(code)" }

    static func parse(_ id: String) -> Asset? {
        let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let k = Kind(rawValue: parts[0]) else { return nil }
        return Catalog.all.first { $0.id == id } ?? Asset(kind: k, code: parts[1], name: Catalog.displayName(parts[1]))
    }
}

enum Catalog {
    static let fx: [Asset] = [("USD", L("Dolar", "US Dollar")), ("EUR", "Euro"), ("GBP", L("Sterlin", "Pound")), ("CHF", L("İsviçre Frangı", "Swiss Franc")),
                              ("JPY", L("Japon Yeni", "Japanese Yen")), ("SAR", L("Suudi Riyali", "Saudi Riyal")), ("AED", L("BAE Dirhemi", "UAE Dirham")),
                              ("RUB", "Ruble"), ("CNY", "Yuan"), ("AZN", "Manat")]
        .map { Asset(kind: .fx, code: $0.0, name: $0.1) }
    static let gold: [Asset] = [("GRA", L("Gram Altın", "Gold (gram)")), ("CEYREKALTIN", L("Çeyrek Altın", "Quarter Gold")), ("YARIMALTIN", L("Yarım Altın", "Half Gold")),
                                ("TAMALTIN", L("Tam Altın", "Full Gold")), ("CUMHURIYETALTINI", L("Cumhuriyet Altını", "Republic Gold"))]
        .map { Asset(kind: .gold, code: $0.0, name: $0.1) }
    static let crypto: [Asset] = [("bitcoin", "Bitcoin"), ("ethereum", "Ethereum"), ("solana", "Solana"),
                                  ("ripple", "XRP"), ("binancecoin", "BNB"), ("dogecoin", "Dogecoin"),
                                  ("cardano", "Cardano"), ("avalanche-2", "Avalanche"), ("tether", "Tether")]
        .map { Asset(kind: .crypto, code: $0.0, name: $0.1) }
    static let stocks: [Asset] = [("XU100.IS", "BIST 100"), ("THYAO.IS", "THY"), ("ASELS.IS", "Aselsan"),
                                  ("BIMAS.IS", "BİM"), ("GARAN.IS", "Garanti"), ("AKBNK.IS", "Akbank"),
                                  ("KCHOL.IS", "Koç Holding"), ("TUPRS.IS", "Tüpraş"), ("EREGL.IS", "Ereğli"),
                                  ("AAPL", "Apple"), ("NVDA", "Nvidia"), ("TSLA", "Tesla"), ("MSFT", "Microsoft"),
                                  ("GOOGL", "Alphabet"), ("AMZN", "Amazon")]
        .map { Asset(kind: .stock, code: $0.0, name: $0.1) }
    static let all = fx + gold + crypto + stocks
    static let defaults = ["fx:USD", "fx:EUR", "fx:GBP", "gold:GRA", "gold:CEYREKALTIN", "crypto:bitcoin", "crypto:ethereum"]

    static func displayName(_ code: String) -> String {
        code.replacingOccurrences(of: ".IS", with: "")
    }
}

/// Döviz & altın: finans.truncgil.com · Kripto: CoinGecko · Hisse: Yahoo Finance (hepsi anahtarsız)
@MainActor
final class MarketStore: ObservableObject {
    @Published var all: [Quote] = []
    @Published var error: String?
    /// Hiç alınamayan varlıkların adları (eldeki son değeri de yok)
    @Published var missing: [String] = []
    private var lastFetch: Date?
    private let session: URLSession

    /// Önbelleksiz: truncgil v4 yanıtı "10 yıl sakla" diyordu, URLSession da haftalarca eski kuru veriyordu
    nonisolated static let liveSession: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.urlCache = nil
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    init(session: URLSession = MarketStore.liveSession) { self.session = session }

    func refreshIfNeeded() {
        if let lastFetch, Date().timeIntervalSince(lastFetch) < 300 { return }
        Task { await fetch() }
    }

    func reset() { lastFetch = nil; Task { await fetch() } }

    /// Tanıtım videosu için örnek veri (canlı kaynağa bağlı kalmaz)
    func setDemo(_ quotes: [Quote]) { all = quotes; error = nil; missing = []; lastFetch = Date() }

    func fetch() async {
        lastFetch = Date()
        let assets = Preferences.shared.marketItems.compactMap(Asset.parse)
        async let fx = fetchFX(assets.filter { $0.kind == .fx || $0.kind == .gold })
        async let cr = fetchCrypto(assets.filter { $0.kind == .crypto })
        async let st = fetchStocks(assets.filter { $0.kind == .stock })
        let (f, c, s) = await (fx, cr, st)
        let fresh = Dictionary((f + c + s).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let held = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Gelmeyen ya da eldekinden eski gelen varlıkta son iyi değer kalır; kullanıcının sırası korunur
        let ordered = assets.compactMap { a -> Quote? in
            guard let n = fresh[a.id] else { return held[a.id] }
            if let h = held[a.id], h.date > n.date { return h }
            return n
        }
        all = ordered
        missing = assets.filter { a in !ordered.contains { $0.id == a.id } }.map(\.name)
        error = ordered.isEmpty && !assets.isEmpty ? L("Veriler alınamadı", "Couldn't load data") : nil
        if fresh.isEmpty && !assets.isEmpty {
            lastFetch = nil
        } else if assets.contains(where: { $0.kind != .stock && fresh[$0.id] == nil }) {
            lastFetch = Date().addingTimeInterval(-240) // bir bölümü eksik: 5 değil 1 dakika sonra yeniden dene
        }
    }

    private func fetchFX(_ assets: [Asset]) async -> [Quote] {
        guard !assets.isEmpty,
              let (data, resp) = try? await session.data(from: URL(string: "https://finans.truncgil.com/api/v1/rates?symbols=\(assets.map(\.code).joined(separator: ","))")!),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return [] }
        return Self.parseFX(data, assets)
    }

    /// Boş, yarım ya da tarihi okunamayan yanıtta boş liste döner
    nonisolated static func parseFX(_ data: Data, _ assets: [Asset], now: Date = Date()) -> [Quote] {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(identifier: "Europe/Istanbul")
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let stamp = (json["meta"] as? [String: Any])?["updated_at"] as? String, let date = df.date(from: stamp),
              let rates = json["data"] as? [String: Any] else { return [] }
        return assets.compactMap { a in
            guard let d = rates[a.code] as? [String: Any], var s = (d["selling"] as? NSNumber)?.doubleValue, s > 0 else { return nil }
            // Kaynak yeni 100 kat küçük veriyor (1 JPY ≈ ₺0,32 iken 0,0032); düzeltirse dokunma
            if a.code == "JPY" && s < 0.03 { s *= 100 }
            return Quote(id: a.id, name: a.name, price: s, change: (d["change"] as? NSNumber)?.doubleValue ?? 0, date: min(date, now))
        }
    }

    private func fetchCrypto(_ assets: [Asset]) async -> [Quote] {
        guard !assets.isEmpty else { return [] }
        let ids = assets.map(\.code).joined(separator: ",")
        guard let (data, _) = try? await session.data(from: URL(string: "https://api.coingecko.com/api/v3/simple/price?ids=\(ids)&vs_currencies=usd,try&include_24hr_change=true")!),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Double]] else { return [] }
        return assets.compactMap { a in
            guard let c = json[a.code], let usd = c["usd"] else { return nil }
            return Quote(id: a.id, name: a.name, price: usd, change: c["usd_24h_change"] ?? 0, symbol: "$",
                         subtitle: c["try"].map { "₺" + Self.compact($0) })
        }
    }

    private func fetchStocks(_ assets: [Asset]) async -> [Quote] {
        let session = session
        return await withTaskGroup(of: Quote?.self) { group in
            for a in assets {
                group.addTask {
                    let sym = a.code.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? a.code
                    var req = URLRequest(url: URL(string: "https://query1.finance.yahoo.com/v8/finance/chart/\(sym)?range=1d&interval=1d")!)
                    req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
                    guard let (data, _) = try? await session.data(for: req),
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let meta = (((json["chart"] as? [String: Any])?["result"] as? [[String: Any]])?.first)?["meta"] as? [String: Any],
                          let price = (meta["regularMarketPrice"] as? NSNumber)?.doubleValue else { return nil }
                    let prev = (meta["chartPreviousClose"] as? NSNumber)?.doubleValue ?? price
                    let cur = meta["currency"] as? String ?? "USD"
                    let symbol = cur == "TRY" ? "₺" : cur == "USD" ? "$" : cur == "EUR" ? "€" : cur + " "
                    return Quote(id: a.id, name: a.name, price: price, change: prev == 0 ? 0 : (price - prev) / prev * 100, symbol: symbol)
                }
            }
            var out: [Quote] = []
            for await q in group { if let q { out.append(q) } }
            return out
        }
    }

    /// 3035031 → "3,04 Mn"
    nonisolated static func compact(_ v: Double) -> String {
        let tr = Lang.locale
        if v >= 1_000_000 { return (v / 1_000_000).formatted(.number.precision(.fractionLength(2)).locale(tr)) + L(" Mn", " M") }
        return v.formatted(.number.precision(.fractionLength(0)).locale(tr))
    }
}

struct MarketWidget: View {
    @ObservedObject var market: MarketStore
    var scrolls = true
    private let tr = Lang.locale

    var body: some View {
        // Panel açık kalsa da eskiyen veri dakikası dolunca işaretlensin
        TimelineView(.everyMinute) { _ in content(now: Date()) }
    }

    @ViewBuilder
    private func content(now: Date) -> some View {
        if market.all.isEmpty {
            VStack(spacing: 8) {
                Text(market.error ?? (Preferences.shared.marketItems.isEmpty ? L("Listen boş", "Your list is empty") : L("Yükleniyor…", "Loading…")))
                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                if !market.missing.isEmpty {
                    Text(names(market.missing)).font(.system(size: 10)).foregroundStyle(.orange.opacity(0.9)).lineLimit(1)
                }
                if Preferences.shared.marketItems.isEmpty { editButton }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                if scrolls && market.all.count > 8 {
                    ScrollView(showsIndicators: false) { grid(now) }
                } else { grid(now) }
                let status = status(now)
                HStack {
                    Text(status.text).font(.system(size: 9)).lineLimit(1)
                        .foregroundStyle(status.warn ? Color.orange.opacity(0.9) : .white.opacity(0.35))
                    Spacer()
                    editButton
                }
            }
        }
    }

    /// En eski verinin tarihi; eski ya da eksik varlık varsa adıyla birlikte
    private func status(_ now: Date) -> (text: String, warn: Bool) {
        var parts: [String] = []
        let stale = market.all.filter { $0.isStale(at: now) }
        if let d = stale.map(\.date).min() {
            parts.append(L("Eski veri: ", "Outdated: ") + names(stale.map(\.name)) + " · "
                         + d.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(tr)))
        }
        if !market.missing.isEmpty { parts.append(L("Alınamadı: ", "Couldn't load: ") + names(market.missing)) }
        if !parts.isEmpty { return (parts.joined(separator: "  ·  "), true) }
        guard let d = market.all.map(\.date).min() else { return ("", false) }
        let t = d.formatted(.dateTime.hour().minute().locale(tr))
        return (L("Son güncelleme: \(t)", "Updated \(t)"), false)
    }

    private func names(_ n: [String]) -> String {
        n.prefix(3).joined(separator: ", ") + (n.count > 3 ? " +\(n.count - 3)" : "")
    }

    private var editButton: some View {
        Button { MarketPickerWindow.show() } label: {
            Label(L("Listeyi düzenle", "Edit list"), systemImage: "slider.horizontal.3").font(.system(size: 10, weight: .medium))
        }
        .buttonStyle(.plain).foregroundStyle(.white.opacity(0.5))
    }

    private func grid(_ now: Date) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(market.all) { q in card(q, now) }
        }
    }

    private func card(_ q: Quote, _ now: Date) -> some View {
        let up = q.change >= 0
        let digits = q.price >= 1000 ? 0 : q.price < 1 ? 4 : 2
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(q.name).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                Spacer(minLength: 0)
                Label(L("%", "") + abs(q.change).formatted(.number.precision(.fractionLength(2)).locale(tr)) + L("", "%"),
                      systemImage: up ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(up ? .green : .red)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(q.symbol + q.price.formatted(.number.precision(.fractionLength(digits)).locale(tr)))
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let sub = q.subtitle {
                    Text(sub).font(.system(size: 9)).foregroundStyle(.white.opacity(0.4)).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 9).padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.07)))
        .opacity(q.isStale(at: now) ? 0.55 : 1)
    }
}

// MARK: - Liste düzenleme

@MainActor
final class SymbolInput: ObservableObject {
    @Published var text = ""
}

struct MarketPickerView: View {
    @ObservedObject var prefs: Preferences
    @ObservedObject var input = SymbolInput()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Piyasa listem", "My market list")).font(.system(size: 20, weight: .bold))
                Text(L("Çentikte görmek istediklerini seç. Seçtiğin sırayla görünür.", "Choose what to show in the notch. Items appear in the order you pick them.")).foregroundStyle(.secondary)
            }
            group(L("Döviz", "Currencies"), Catalog.fx)
            group(L("Altın", "Gold"), Catalog.gold)
            group(L("Kripto", "Crypto"), Catalog.crypto)
            group(L("Hisse senetleri", "Stocks"), Catalog.stocks + custom)
            HStack {
                TextField(L("Başka bir hisse sembolü (ör. SASA.IS, META)", "Another stock symbol (e.g. META, SASA.IS)"), text: $input.text)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(addSymbol)
                Button(L("Ekle", "Add"), action: addSymbol).disabled(input.text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text(L("Borsa İstanbul hisseleri için sonuna .IS ekle. TradingView ve Apple Borsa izleme listelerini dışarıya açmadığı için listeni buradan kurman gerekiyor.", "Add .IS to Borsa Istanbul symbols. TradingView and Apple Stocks don't share their watchlists, so you build your list here."))
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: 600)
    }

    /// Katalogda olmayan, kullanıcının eklediği semboller
    private var custom: [Asset] {
        prefs.marketItems.compactMap(Asset.parse).filter { $0.kind == .stock && !Catalog.stocks.contains($0) }
    }

    private func addSymbol() {
        let s = input.text.trimmingCharacters(in: .whitespaces).uppercased()
        guard !s.isEmpty else { return }
        let id = "stock:\(s)"
        if !prefs.marketItems.contains(id) { prefs.marketItems.append(id) }
        input.text = ""
    }

    private func group(_ title: String, _ assets: [Asset]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            FlowLayout(spacing: 6) {
                ForEach(assets) { a in
                    let on = prefs.marketItems.contains(a.id)
                    Button {
                        if on { prefs.marketItems.removeAll { $0 == a.id } } else { prefs.marketItems.append(a.id) }
                    } label: {
                        HStack(spacing: 4) {
                            if on { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                            Text(a.name).font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(on ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06)))
                        .overlay(Capsule().strokeBorder(on ? Color.accentColor : .clear))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

/// Satır sonunda alta geçen basit yerleşim
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 600
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxW, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return CGSize(width: maxW, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
}
