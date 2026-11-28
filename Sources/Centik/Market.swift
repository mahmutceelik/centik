import Foundation
import SwiftUI

struct Quote: Identifiable {
    let id: String       // API anahtarı
    let name: String
    let price: Double
    let change: Double   // yüzde
    var symbol = "₺"
    var subtitle: String? // ör. kriptonun TL karşılığı
}

/// Döviz & altın: finans.truncgil.com · Kripto: CoinGecko (ikisi de ücretsiz, anahtarsız)
/// İleride: kullanıcı kendi listesini seçebilecek (kişiselleştirilmiş piyasa).
@MainActor
final class MarketStore: ObservableObject {
    @Published var quotes: [Quote] = []
    @Published var crypto: [Quote] = []
    @Published var updated: Date?
    @Published var error: String?
    private var lastFetch: Date?

    private let wanted: [(String, String)] = [
        ("USD", "Dolar"), ("EUR", "Euro"), ("GBP", "Sterlin"),
        ("GRA", "Gram Altın"), ("CEYREKALTIN", "Çeyrek Altın"),
    ]
    private let coins: [(String, String)] = [("bitcoin", "Bitcoin"), ("ethereum", "Ethereum")]

    var all: [Quote] { quotes + crypto }

    func refreshIfNeeded() {
        if let lastFetch, Date().timeIntervalSince(lastFetch) < 300 { return }
        Task { await fetch() }
    }

    func fetch() async {
        lastFetch = Date()
        async let fx = fetchFX()
        async let cr = fetchCrypto()
        let (f, c) = await (fx, cr)
        if let f { quotes = f }
        if let c { crypto = c }
        if f == nil && c == nil {
            error = "Veriler alınamadı"
            lastFetch = nil
        } else {
            error = nil
            updated = Date()
        }
    }

    private func fetchFX() async -> [Quote]? {
        let url = URL(string: "https://finans.truncgil.com/v4/today.json")!
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return wanted.compactMap { key, name in
            guard let d = json[key] as? [String: Any],
                  let s = (d["Selling"] as? NSNumber)?.doubleValue else { return nil }
            return Quote(id: key, name: name, price: s, change: (d["Change"] as? NSNumber)?.doubleValue ?? 0)
        }
    }

    private func fetchCrypto() async -> [Quote]? {
        let ids = coins.map(\.0).joined(separator: ",")
        let url = URL(string: "https://api.coingecko.com/api/v3/simple/price?ids=\(ids)&vs_currencies=usd,try&include_24hr_change=true")!
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Double]] else { return nil }
        return coins.compactMap { id, name in
            guard let c = json[id], let usd = c["usd"] else { return nil }
            let tl = c["try"].map { "₺" + Self.compact($0) }
            return Quote(id: id, name: name, price: usd, change: c["usd_24h_change"] ?? 0, symbol: "$", subtitle: tl)
        }
    }

    /// 3035031 → "3,04 Mn"
    static func compact(_ v: Double) -> String {
        let tr = Locale(identifier: "tr_TR")
        if v >= 1_000_000 { return (v / 1_000_000).formatted(.number.precision(.fractionLength(2)).locale(tr)) + " Mn" }
        return v.formatted(.number.precision(.fractionLength(0)).locale(tr))
    }
}

struct MarketWidget: View {
    @ObservedObject var market: MarketStore
    private let tr = Locale(identifier: "tr_TR")

    var body: some View {
        if market.all.isEmpty {
            Text(market.error ?? "Yükleniyor…")
                .font(.system(size: 13)).foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                    ForEach(market.all) { q in card(q) }
                }
                if let u = market.updated {
                    Text("Son güncelleme: \(u.formatted(.dateTime.hour().minute().locale(tr)))")
                        .font(.system(size: 9)).foregroundStyle(.white.opacity(0.35))
                }
            }
        }
    }

    private func card(_ q: Quote) -> some View {
        let up = q.change >= 0
        let digits = q.symbol == "$" && q.price > 1000 ? 0 : 2
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(q.name).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.6))
                Spacer(minLength: 0)
                Label("%" + abs(q.change).formatted(.number.precision(.fractionLength(2)).locale(tr)),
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
    }
}
