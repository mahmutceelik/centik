import AppKit
import CoreLocation
import MapKit
import SwiftUI

/// Kayıtlı yer (Ev, İş…). Yalnızca bu Mac'te saklanır.
struct SavedPlace: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var address: String
    var lat: Double
    var lon: Double
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

struct PlaceETA: Equatable {
    let minutes: Int
    let km: Double
    let updated: Date
}

/// Konum + kayıtlı yerlere araçla süre (Apple Haritalar, trafik dahil).
/// Konum izni yalnızca kullanıcı "İzin Ver"e bastığında istenir. Adresler ve konum Mac'ten yalnızca
/// Apple'ın adres/rota servislerine gider.
@MainActor
final class PlacesStore: NSObject, ObservableObject, CLLocationManagerDelegate {
    enum Access { case unknown, granted, denied }

    @Published private(set) var access: Access = .unknown
    @Published private(set) var location: CLLocation?
    @Published private(set) var here: String?            // "Kağıthane, İstanbul"
    @Published var places: [SavedPlace] { didSet { save() } }
    @Published private(set) var etas: [UUID: PlaceETA] = [:]
    @Published var status: String?

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var lastETA: Date?
    private var demo = false

    override init() {
        places = (UserDefaults.standard.data(forKey: "places.saved"))
            .flatMap { try? JSONDecoder().decode([SavedPlace].self, from: $0) } ?? []
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        updateAccess(manager.authorizationStatus)
    }

    private func save() {
        guard !demo else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(places), forKey: "places.saved")
    }

    private func updateAccess(_ s: CLAuthorizationStatus) {
        switch s {
        case .authorizedAlways, .authorized: access = .granted
        case .notDetermined: access = .unknown
        default: access = .denied
        }
    }

    func requestAccess() {
        manager.requestWhenInUseAuthorization()
        manager.requestLocation()
    }

    /// Panel açılınca çağrılır: konumu ve süreleri (5 dakikada bir) yeniler
    func refreshIfNeeded() {
        guard !demo, access == .granted else { return }
        if let l = lastETA, Date().timeIntervalSince(l) < 300 { return }
        lastETA = Date()
        manager.requestLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        let s = m.authorizationStatus
        MainActor.assumeIsolated {
            updateAccess(s)
            if access == .granted { manager.requestLocation() }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let loc = locs.last else { return }
        MainActor.assumeIsolated {
            location = loc
            lastETA = Date()
            reverse(loc)
            Task { await updateETAs() }
        }
    }

    nonisolated func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated { if location == nil { status = "Konum alınamadı" } }
    }

    private func reverse(_ loc: CLLocation) {
        geocoder.reverseGeocodeLocation(loc, preferredLocale: Locale(identifier: "tr_TR")) { [weak self] marks, _ in
            guard let p = marks?.first else { return }
            let parts = [p.subLocality ?? p.subAdministrativeArea, p.administrativeArea ?? p.locality].compactMap { $0 }
            let text = parts.isEmpty ? (p.name ?? "") : parts.joined(separator: ", ")
            DispatchQueue.main.async { self?.here = text }
        }
    }

    private func updateETAs() async {
        guard let loc = location else { return }
        for p in places {
            let req = MKDirections.Request()
            req.source = MKMapItem(placemark: MKPlacemark(coordinate: loc.coordinate))
            req.destination = MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate))
            req.transportType = .automobile
            req.departureDate = Date()
            if let eta = try? await MKDirections(request: req).calculateETA() {
                etas[p.id] = PlaceETA(minutes: Int((eta.expectedTravelTime / 60).rounded()), km: eta.distance / 1000, updated: Date())
            }
        }
    }

    // MARK: Yer ekleme

    /// Adresi yazarak kaydet (Apple'ın adres servisiyle koordinata çevrilir)
    func add(name: String, address: String) async {
        let n = name.trimmingCharacters(in: .whitespaces), a = address.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !a.isEmpty else { return }
        status = "Adres aranıyor…"
        guard let mark = try? await geocoder.geocodeAddressString(a, in: nil, preferredLocale: Locale(identifier: "tr_TR")).first,
              let c = mark.location?.coordinate else { status = "Adres bulunamadı, daha ayrıntılı yazmayı dene"; return }
        let found = [mark.name, mark.subLocality, mark.administrativeArea].compactMap { $0 }.joined(separator: ", ")
        places.removeAll { $0.name.lowercased() == n.lowercased() }
        places.append(SavedPlace(name: n, address: found.isEmpty ? a : found, lat: c.latitude, lon: c.longitude))
        status = "\(n) kaydedildi"
        lastETA = nil; refreshIfNeeded()
    }

    /// Şu anki konumu kaydet ("Evdeyim, burayı Ev olarak kaydet")
    func addCurrent(name: String) {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, let loc = location else { status = "Önce konum izni ver"; return }
        places.removeAll { $0.name.lowercased() == n.lowercased() }
        places.append(SavedPlace(name: n, address: here ?? "Şu anki konum", lat: loc.coordinate.latitude, lon: loc.coordinate.longitude))
        status = "\(n) kaydedildi"
        Task { await updateETAs() }
    }

    func remove(_ p: SavedPlace) { places.removeAll { $0.id == p.id }; etas[p.id] = nil }

    func openInMaps(_ p: SavedPlace) {
        let item = MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate))
        item.name = p.name
        item.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }

    /// Ekran görüntüsü modu (gerçek konum/adres göstermez)
    func setDemo(here: String, places: [(SavedPlace, PlaceETA)]) {
        demo = true
        access = .granted; self.here = here
        self.places = places.map(\.0)
        etas = Dictionary(uniqueKeysWithValues: places.map { ($0.0.id, $0.1) })
    }

    static func icon(for name: String) -> String {
        let n = name.lowercased(with: Locale(identifier: "tr_TR"))
        if n.contains("ev") { return "house.fill" }
        if n.contains("iş") || n.contains("is") || n.contains("ofis") { return "briefcase.fill" }
        if n.contains("okul") || n.contains("kampüs") { return "graduationcap.fill" }
        if n.contains("spor") { return "figure.run" }
        return "mappin.circle.fill"
    }
}

// MARK: - Görünümler

struct PlacesWidget: View {
    @ObservedObject var store: PlacesStore

    var body: some View {
        switch store.access {
        case .unknown, .denied:
            HStack(spacing: 14) {
                Image(systemName: "location.circle").font(.system(size: 28)).foregroundStyle(.white.opacity(0.6))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Eve kaç dakika?").font(.system(size: 13, weight: .semibold))
                    Text(store.access == .denied
                         ? "Konum izni kapalı. Sistem Ayarları > Gizlilik > Konum Servisleri'nden Çentik'i aç."
                         : "Konumunu kullanırsak Ev, İş gibi yerlerine araçla kaç dakika olduğunu trafikle birlikte gösteririz. Konumun Mac'inden yalnızca Apple Haritalar'a gider.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button(store.access == .denied ? "Ayarları Aç" : "İzin Ver") {
                    if store.access == .denied {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!)
                    } else { store.requestAccess() }
                }
                .buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(Color.white.opacity(0.16)))
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.white.opacity(0.06)))
            .frame(maxHeight: .infinity)
        case .granted:
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "location.fill").font(.system(size: 11)).foregroundStyle(Color(red: 0.45, green: 0.7, blue: 1))
                    Text("Şu an: ").font(.system(size: 12)).foregroundStyle(.white.opacity(0.55))
                        + Text(store.here ?? "Konum alınıyor…").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Button { PlacesWindow.show() } label: {
                        Label("Yerlerim", systemImage: "plus.circle").font(.system(size: 10, weight: .medium))
                    }
                    .buttonStyle(.plain).foregroundStyle(.white.opacity(0.5))
                }
                if store.places.isEmpty {
                    Button { PlacesWindow.show() } label: {
                        HStack {
                            Image(systemName: "house.fill")
                            Text("Ev adresini ekle, eve kaç dakika olduğunu görelim").font(.system(size: 12, weight: .medium))
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.white.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 8) {
                        ForEach(store.places.prefix(4)) { p in card(p) }
                    }
                }
            }
        }
    }

    private func card(_ p: SavedPlace) -> some View {
        let eta = store.etas[p.id]
        return Button { store.openInMaps(p) } label: {
            HStack(spacing: 10) {
                Image(systemName: PlacesStore.icon(for: p.name)).font(.system(size: 18))
                    .foregroundStyle(Color(red: 0.98, green: 0.8, blue: 0.42))
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text(p.name).font(.system(size: 13, weight: .bold))
                        if let e = eta {
                            Text(Self.duration(e.minutes)).font(.system(size: 15, weight: .semibold).monospacedDigit())
                            Text("araçla").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
                        } else {
                            Text("hesaplanıyor…").font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
                        }
                    }
                    Text(eta.map { "\($0.km.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "tr_TR")))) km · trafik dahil" } ?? p.address)
                        .font(.system(size: 10)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.triangle.turn.up.right.circle").foregroundStyle(.white.opacity(0.4))
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.white.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Apple Haritalar'da yol tarifini aç")
    }

    static func duration(_ m: Int) -> String {
        m < 60 ? "\(m) dk" : (m % 60 == 0 ? "\(m / 60) sa" : "\(m / 60) sa \(m % 60) dk")
    }
}

@MainActor
final class PlaceForm: ObservableObject {
    @Published var name = "Ev"
    @Published var address = ""
}

/// Yerlerim penceresi: adres yazarak ya da şu anki konumu kaydetme
struct PlacesEditor: View {
    @ObservedObject var store: PlacesStore
    @ObservedObject var form = PlaceForm()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Yerlerim").font(.system(size: 20, weight: .bold))
                Text("Ev, İş gibi yerlerini kaydet; çentikte oraya araçla kaç dakika olduğunu gösterelim.").foregroundStyle(.secondary)
            }
            if !store.places.isEmpty {
                VStack(spacing: 0) {
                    ForEach(store.places) { p in
                        HStack {
                            Image(systemName: PlacesStore.icon(for: p.name)).frame(width: 20)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(p.name).font(.system(size: 13, weight: .semibold))
                                Text(p.address).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button(role: .destructive) { store.remove(p) } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        if p != store.places.last { Divider() }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Yeni yer").font(.headline)
                HStack {
                    TextField("Ad (Ev, İş…)", text: $form.name).textFieldStyle(.roundedBorder).frame(width: 130)
                    TextField("Adres (ör. Çamlık Mah., Çekmeköy, İstanbul)", text: $form.address).textFieldStyle(.roundedBorder)
                        .onSubmit { Task { await store.add(name: form.name, address: form.address); form.address = "" } }
                }
                HStack {
                    Button("Adresi kaydet") { Task { await store.add(name: form.name, address: form.address); form.address = "" } }
                        .disabled(form.address.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Şu an buradayım, bunu kaydet") { store.addCurrent(name: form.name) }
                        .disabled(store.location == nil)
                    Spacer()
                    if let s = store.status { Text(s).font(.caption).foregroundStyle(.secondary) }
                }
            }
            Text("Adreslerin yalnızca bu Mac'te saklanır. Süre hesabı için konum ve adres Apple Haritalar'a gönderilir.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(width: 560)
    }
}
