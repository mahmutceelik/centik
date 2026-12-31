import AppKit
import CryptoKit
import Foundation
import Network
import Security
import SwiftUI

/// Google Takvim'e doğrudan bağlantı (Mac'e Google hesabı eklemeden).
/// OAuth 2.0 "masaüstü uygulaması" akışı: tarayıcıda izin → 127.0.0.1'e yönlendirme → PKCE ile token.
/// İstemci kimliği/sırrı kullanıcının kendi Google Cloud projesinden gelir; koda gömülmez.
@MainActor
final class GoogleCalendar: ObservableObject {
    static let shared = GoogleCalendar()

    @Published var clientID: String { didSet { UserDefaults.standard.set(clientID, forKey: "google.clientID") } }
    @Published var clientSecret: String { didSet { Keychain.set(clientSecret, for: "clientSecret") } }
    @Published private(set) var connected: Bool
    @Published private(set) var status: String?
    @Published private(set) var events: [AgendaStore.Event] = []

    private var accessToken: String?
    private var accessExpiry = Date.distantPast
    private var listener: NWListener?

    private init() {
        clientID = UserDefaults.standard.string(forKey: "google.clientID") ?? ""
        clientSecret = Keychain.get("clientSecret") ?? ""
        connected = Keychain.get("refreshToken") != nil
    }

    // MARK: Bağlanma

    func connect() {
        guard !clientID.isEmpty, !clientSecret.isEmpty else {
            status = L("Önce istemci kimliği ve sırrını gir", "Enter the client ID and secret first"); return
        }
        let verifier = Self.randomString(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let state = Self.randomString(16)

        do {
            let l = try NWListener(using: .tcp, on: .any)
            listener = l
            l.newConnectionHandler = { [weak self] conn in
                conn.start(queue: .main)
                conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { data, _, _, _ in
                    let req = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    let ok = req.contains("code=")
                    let html = ok ? L("<h2>Çentik Google Takvim'e bağlandı ✅</h2><p>Bu sekmeyi kapatabilirsin.</p>", "<h2>Çentik is connected to Google Calendar ✅</h2><p>You can close this tab.</p>")
                                  : L("<h2>Bağlantı tamamlanamadı</h2>", "<h2>Couldn't connect</h2>")
                    let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n<html><body style='font-family:-apple-system;text-align:center;padding-top:80px'>\(html)</body></html>"
                    conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
                    MainActor.assumeIsolated { self?.handleRedirect(req, verifier: verifier, state: state) }
                }
            }
            l.stateUpdateHandler = { [weak self] st in
                guard case .ready = st, let port = l.port?.rawValue else { return }
                MainActor.assumeIsolated { self?.openConsent(port: port, challenge: challenge, state: state) }
            }
            l.start(queue: .main)
            status = L("Tarayıcıda Google izni bekleniyor…", "Waiting for Google permission in your browser…")
        } catch {
            status = L("Yerel bağlantı açılamadı: \(error.localizedDescription)", "Couldn't open the local connection: \(error.localizedDescription)")
        }
    }

    private var redirectURI = ""

    private func openConsent(port: UInt16, challenge: String, state: String) {
        redirectURI = "http://127.0.0.1:\(port)"
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            .init(name: "client_id", value: clientID),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: "https://www.googleapis.com/auth/calendar.readonly"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
            .init(name: "state", value: state),
        ]
        NSWorkspace.shared.open(c.url!)
    }

    private func handleRedirect(_ request: String, verifier: String, state: String) {
        listener?.cancel(); listener = nil
        // "GET /?state=...&code=... HTTP/1.1"
        guard let line = request.split(separator: "\r\n").first,
              let path = line.split(separator: " ").dropFirst().first,
              let comps = URLComponents(string: "http://x" + path),
              let code = comps.queryItems?.first(where: { $0.name == "code" })?.value,
              comps.queryItems?.first(where: { $0.name == "state" })?.value == state else {
            status = L("İzin verilmedi ya da iptal edildi", "Permission was declined or cancelled"); return
        }
        Task {
            let body = [
                "code": code, "client_id": clientID, "client_secret": clientSecret,
                "redirect_uri": redirectURI, "grant_type": "authorization_code", "code_verifier": verifier,
            ]
            guard let json = await tokenRequest(body), let refreshToken = json["refresh_token"] as? String else {
                status = L("Token alınamadı. İstemci kimliği/sırrını kontrol et.", "Couldn't get a token. Check the client ID and secret."); return
            }
            Keychain.set(refreshToken, for: "refreshToken")
            apply(json)
            connected = true
            status = L("Bağlandı", "Connected")
            await refresh()
        }
    }

    func disconnect() {
        Keychain.delete("refreshToken")
        accessToken = nil; connected = false; events = []; status = L("Bağlantı kesildi", "Disconnected")
    }

    // MARK: Token

    private func tokenRequest(_ params: [String: String]) async -> [String: Any]? {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = params.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" }
            .joined(separator: "&").data(using: .utf8)
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    private func apply(_ json: [String: Any]) {
        accessToken = json["access_token"] as? String
        accessExpiry = Date().addingTimeInterval(((json["expires_in"] as? NSNumber)?.doubleValue ?? 3600) - 60)
    }

    private func validToken() async -> String? {
        if let t = accessToken, Date() < accessExpiry { return t }
        guard let refresh = Keychain.get("refreshToken") else { return nil }
        guard let json = await tokenRequest(["client_id": clientID, "client_secret": clientSecret,
                                             "refresh_token": refresh, "grant_type": "refresh_token"]),
              json["access_token"] != nil else {
            status = L("Oturum yenilenemedi, yeniden bağlan", "Couldn't renew the session, please reconnect"); return nil
        }
        apply(json)
        return accessToken
    }

    // MARK: Etkinlikler

    private func get(_ url: URL, token: String) async -> [String: Any]? {
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }

    /// Bugün ve yarının etkinlikleri (görünür tüm takvimlerden)
    func refresh() async {
        guard connected, let token = await validToken() else { return }
        guard let list = await get(URL(string: "https://www.googleapis.com/calendar/v3/users/me/calendarList")!, token: token),
              let cals = list["items"] as? [[String: Any]] else { return }
        let cal = Calendar.current
        let start = cal.startOfDay(for: Date()), end = cal.date(byAdding: .day, value: 2, to: start)!
        let iso = ISO8601DateFormatter()
        let dayFmt = DateFormatter(); dayFmt.dateFormat = "yyyy-MM-dd"
        var out: [AgendaStore.Event] = []
        for c in cals where (c["selected"] as? Bool) ?? true {
            guard let id = (c["id"] as? String)?.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { continue }
            var u = URLComponents(string: "https://www.googleapis.com/calendar/v3/calendars/\(id)/events")!
            u.queryItems = [.init(name: "timeMin", value: iso.string(from: start)), .init(name: "timeMax", value: iso.string(from: end)),
                            .init(name: "singleEvents", value: "true"), .init(name: "orderBy", value: "startTime")]
            guard let res = await get(u.url!, token: token), let items = res["items"] as? [[String: Any]] else { continue }
            let color = Color(hex: ((c["backgroundColor"] as? String) ?? "#4285F4").replacingOccurrences(of: "#", with: ""))
            for e in items {
                let s = e["start"] as? [String: String] ?? [:], en = e["end"] as? [String: String] ?? [:]
                let allDay = s["date"] != nil
                guard let sd = s["dateTime"].flatMap(iso.date) ?? s["date"].flatMap(dayFmt.date),
                      let ed = en["dateTime"].flatMap(iso.date) ?? en["date"].flatMap(dayFmt.date) else { continue }
                out.append(.init(id: "g-" + ((e["id"] as? String) ?? UUID().uuidString), title: (e["summary"] as? String) ?? L("(Başlıksız)", "(Untitled)"),
                                 start: sd, end: ed, allDay: allDay, color: color,
                                 calendar: ((c["summary"] as? String) ?? "Google") + " (Google)"))
            }
        }
        events = out
    }

    private static func randomString(_ n: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<n).map { _ in chars.randomElement()! })
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Anahtar Zinciri'nde küçük değerler (token, istemci sırrı)
enum Keychain {
    private static let service = "app.centik.google"

    static func set(_ value: String, for key: String) {
        delete(key)
        guard !value.isEmpty else { return }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecValueData as String: Data(value.utf8)]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}

/// Ayarlar'daki Google Takvim bölümü
struct GoogleCalendarSettings: View {
    @ObservedObject var google: GoogleCalendar

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Google Takvim (doğrudan)", "Google Calendar (direct)")).font(.headline)
                Text(L("DENEYSEL", "EXPERIMENTAL")).font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(Capsule().fill(Color.orange.opacity(0.25)))
            }
            if google.connected {
                HStack {
                    Label(L("Bağlı", "Connected"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                    Spacer()
                    Button(L("Bağlantıyı kes", "Disconnect")) { google.disconnect() }
                }
            } else {
                Text(L("Google hesabını Mac'e eklemeden bağlanmak için kendi Google Cloud projenden bir \"Masaüstü uygulaması\" OAuth istemcisi oluştur ve bilgilerini gir.", "To connect without adding your Google account to this Mac, create a \"Desktop app\" OAuth client in your own Google Cloud project and enter its details."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                TextField(L("İstemci kimliği (…apps.googleusercontent.com)", "Client ID (…apps.googleusercontent.com)"), text: $google.clientID)
                    .textFieldStyle(.roundedBorder)
                SecureField(L("İstemci sırrı", "Client secret"), text: $google.clientSecret)
                    .textFieldStyle(.roundedBorder)
                HStack {
                    Button(L("Google ile bağlan", "Connect with Google")) { google.connect() }
                        .disabled(google.clientID.isEmpty || google.clientSecret.isEmpty)
                    Button(L("Nasıl yapılır?", "How does this work?")) {
                        NSWorkspace.shared.open(URL(string: "https://github.com/mahmutceelik/centik/blob/main/docs/google-takvim.md")!)
                    }
                    .buttonStyle(.link)
                }
            }
            if let s = google.status { Text(s).font(.caption).foregroundStyle(.secondary) }
        }
    }
}
