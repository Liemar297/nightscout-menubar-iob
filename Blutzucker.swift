// Blood glucose + IOB in the macOS menu bar, read from Nightscout (iAPS, Trio, AndroidAPS, Loop).
// Shows value, trend arrow and IOB next to the clock and refreshes every minute.
// URL + token are stored in the keychain; enter them under "Settings …" (opens on first launch).
// Optional unattended setup: put {"url": "...", "token": "..."} into
// ~/Library/Application Support/Blutzucker/einrichtung.json – the app imports it into the keychain and deletes it.
// mg/dl or mmol/l, IOB in the menu bar can be switched off. German UI on German Macs, English otherwise.

import AppKit
import Security
import ServiceManagement

// Sprache: Deutsch auf deutschen Macs, sonst Englisch.
let deutsch = Locale.preferredLanguages.first?.lowercased().hasPrefix("de") ?? false
func t(_ de: String, _ en: String) -> String { deutsch ? de : en }
func zahl(_ s: String) -> String { deutsch ? s.replacingOccurrences(of: ".", with: ",") : s }

// MARK: - Zugang im Schlüsselbund

struct Zugang: Codable {
    var url: String
    var token: String
}

enum Schluesselbund {
    static let dienst = "de.marleen.blutzucker"
    static let konto = "nightscout"

    static func laden() -> Zugang? {
        let abfrage: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: dienst,
            kSecAttrAccount as String: konto,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var ergebnis: AnyObject?
        guard SecItemCopyMatching(abfrage as CFDictionary, &ergebnis) == errSecSuccess,
              let daten = ergebnis as? Data else { return nil }
        return try? JSONDecoder().decode(Zugang.self, from: daten)
    }

    @discardableResult
    static func speichern(_ z: Zugang) -> Bool {
        guard let daten = try? JSONEncoder().encode(z) else { return false }
        let schluessel: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: dienst,
            kSecAttrAccount as String: konto,
        ]
        SecItemDelete(schluessel as CFDictionary)
        var neu = schluessel
        neu[kSecValueData as String] = daten
        neu[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(neu as CFDictionary, nil) == errSecSuccess
    }

    /// Übernimmt die einmalige Einrichtungsdatei in den Schlüsselbund und löscht sie.
    static func einrichtungUebernehmen() {
        let fm = FileManager.default
        let datei = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Blutzucker/einrichtung.json")
        guard let daten = try? Data(contentsOf: datei) else { return }
        if let z = try? JSONDecoder().decode(Zugang.self, from: daten), speichern(z) {
            try? fm.removeItem(at: datei)
        }
    }
}

// MARK: - Nightscout

struct Messung {
    var wert: Int
    var richtung: String
    var zeit: Date
}

enum Nightscout {
    static func abfragen(_ z: Zugang, pfad: String, parameter: [String: String]) async throws -> Any {
        let basis = z.url.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard var teile = URLComponents(string: basis + pfad) else { throw URLError(.badURL) }
        var q = parameter.map { URLQueryItem(name: $0.key, value: $0.value) }
        if !z.token.isEmpty { q.append(URLQueryItem(name: "token", value: z.token)) }
        teile.queryItems = q
        guard let url = teile.url else { throw URLError(.badURL) }
        var anfrage = URLRequest(url: url, timeoutInterval: 20)
        anfrage.setValue("application/json", forHTTPHeaderField: "Accept")
        let (daten, antwort) = try await URLSession.shared.data(for: anfrage)
        if let h = antwort as? HTTPURLResponse, !(200..<300).contains(h.statusCode) {
            throw NSError(domain: "Nightscout", code: h.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: t("Nightscout antwortet mit Fehler \(h.statusCode)", "Nightscout returned error \(h.statusCode)")])
        }
        return try JSONSerialization.jsonObject(with: daten)
    }

    static func letzteMessung(_ z: Zugang) async throws -> Messung? {
        let liste = try await abfragen(z, pfad: "/api/v1/entries/sgv.json", parameter: ["count": "1"]) as? [[String: Any]]
        guard let e = liste?.first, let sgv = (e["sgv"] as? NSNumber)?.intValue,
              let ms = (e["date"] as? NSNumber)?.doubleValue else { return nil }
        return Messung(wert: sgv, richtung: e["direction"] as? String ?? "",
                       zeit: Date(timeIntervalSince1970: ms / 1000))
    }

    /// IOB/COB aus dem neuesten devicestatus: iAPS, Trio, AndroidAPS unter openaps, Loop unter loop.
    static func iobCob(_ z: Zugang) async -> (Double?, Double?) {
        guard let liste = try? await abfragen(z, pfad: "/api/v1/devicestatus.json", parameter: ["count": "1"]) as? [[String: Any]],
              let status = liste.first else { return (nil, nil) }
        func num(_ d: [String: Any]?, _ k: String) -> Double? { (d?[k] as? NSNumber)?.doubleValue }
        if let openaps = status["openaps"] as? [String: Any] {
            let iob = num(openaps["iob"] as? [String: Any], "iob")
            let cob = num(openaps["suggested"] as? [String: Any], "COB") ?? num(openaps["enacted"] as? [String: Any], "COB")
            return (iob, cob)
        }
        if let loop = status["loop"] as? [String: Any] {
            return (num(loop["iob"] as? [String: Any], "iob"), num(loop["cob"] as? [String: Any], "cob"))
        }
        return (nil, nil)
    }
}

let pfeile: [String: String] = [
    "DoubleUp": "⇈", "SingleUp": "↑", "FortyFiveUp": "↗", "Flat": "→",
    "FortyFiveDown": "↘", "SingleDown": "↓", "DoubleDown": "⇊",
]

// MARK: - Menüleiste

final class App: NSObject, NSApplicationDelegate {
    let eintrag = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let menue = NSMenu()
    let zeileZeit = NSMenuItem(title: t("Noch keine Messung", "No reading yet"), action: nil, keyEquivalent: "")
    let zeileIob = NSMenuItem(title: "IOB: –", action: nil, keyEquivalent: "")
    let zeileCob = NSMenuItem(title: "COB: –", action: nil, keyEquivalent: "")
    let zeileAutostart = NSMenuItem(title: t("Beim Anmelden starten", "Open at login"), action: #selector(autostartUmschalten), keyEquivalent: "")
    var letzte: Messung?
    var letzterIob: Double?
    var timer: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        Schluesselbund.einrichtungUebernehmen()

        for z in [zeileZeit, zeileIob, zeileCob] { z.isEnabled = false; menue.addItem(z) }
        menue.addItem(.separator())
        let jetzt = NSMenuItem(title: t("Jetzt aktualisieren", "Refresh now"), action: #selector(aktualisierenKlick), keyEquivalent: "r")
        jetzt.target = self
        menue.addItem(jetzt)
        let einst = NSMenuItem(title: t("Einstellungen …", "Settings …"), action: #selector(einstellungen), keyEquivalent: ",")
        einst.target = self
        menue.addItem(einst)
        zeileAutostart.target = self
        menue.addItem(zeileAutostart)
        menue.addItem(.separator())
        menue.addItem(NSMenuItem(title: t("Beenden", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        eintrag.menu = menue
        anzeigen("BZ …", farbe: nil)

        // Beim ersten Start automatisch als Anmeldeobjekt eintragen.
        let schonGefragt = "autostartEingerichtet"
        if !UserDefaults.standard.bool(forKey: schonGefragt) {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: schonGefragt)
        }
        autostartAnzeigen()

        UserDefaults.standard.register(defaults: ["einheit": "mg/dl", "iobZeigen": true])
        if Schluesselbund.laden() == nil {
            DispatchQueue.main.async { self.einstellungen() }
        }
        aktualisieren()
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.aktualisieren() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        // Nach dem Aufwachen aus dem Ruhezustand sofort neu laden.
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(aktualisierenKlick),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
    }

    func anzeigen(_ text: String, farbe: NSColor?) {
        guard let knopf = eintrag.button else { return }
        var attr: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 0, weight: .medium)]
        if let f = farbe { attr[.foregroundColor] = f }
        knopf.attributedTitle = NSAttributedString(string: text, attributes: attr)
    }

    @objc func aktualisierenKlick() { aktualisieren() }

    var mmol: Bool { UserDefaults.standard.string(forKey: "einheit") == "mmol/l" }

    func wertText(_ mgdl: Int) -> String {
        guard mmol else { return "\(mgdl)" }
        return zahl(String(format: "%.1f", Double(mgdl) / 18.0182))
    }

    @objc func einstellungen() {
        let alt = Schluesselbund.laden()
        let breite: CGFloat = 340
        func feld(_ f: NSTextField, _ platzhalter: String) -> NSTextField {
            f.placeholderString = platzhalter
            f.translatesAutoresizingMaskIntoConstraints = false
            f.widthAnchor.constraint(equalToConstant: breite).isActive = true
            return f
        }
        let url = feld(NSTextField(string: alt?.url ?? ""), "https://my-nightscout.example.com")
        let token = feld(NSSecureTextField(string: alt?.token ?? ""), t("Token mit Leserecht (z. B. readable-…)", "Token with read access (e.g. readable-…)"))
        let einheit = NSPopUpButton()
        einheit.addItems(withTitles: ["mg/dl", "mmol/l"])
        einheit.selectItem(withTitle: mmol ? "mmol/l" : "mg/dl")
        let iob = NSButton(checkboxWithTitle: t("IOB in der Menüleiste zeigen", "Show IOB in the menu bar"), target: nil, action: nil)
        iob.state = UserDefaults.standard.bool(forKey: "iobZeigen") ? .on : .off
        let stapel = NSStackView(views: [
            NSTextField(labelWithString: t("Nightscout-Adresse", "Nightscout URL")), url,
            NSTextField(labelWithString: t("Zugangs-Token (leer lassen, wenn keiner nötig ist)", "Access token (leave empty if not needed)")), token,
            NSTextField(labelWithString: t("Einheit", "Unit")), einheit, iob,
        ])
        stapel.orientation = .vertical
        stapel.alignment = .leading
        stapel.spacing = 6
        stapel.frame = NSRect(x: 0, y: 0, width: breite, height: 230)

        let fenster = NSAlert()
        fenster.messageText = t("Blutzucker – Einstellungen", "Blood Glucose – Settings")
        fenster.informativeText = t("Der Zugang wird nur im Schlüsselbund dieses Macs gespeichert.", "Your access details are stored only in this Mac's keychain.")
        fenster.accessoryView = stapel
        fenster.addButton(withTitle: t("Speichern", "Save"))
        fenster.addButton(withTitle: t("Abbrechen", "Cancel"))
        NSApp.activate(ignoringOtherApps: true)
        fenster.window.initialFirstResponder = url
        guard fenster.runModal() == .alertFirstButtonReturn else { return }

        var adresse = url.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if !adresse.isEmpty && !adresse.lowercased().hasPrefix("http") { adresse = "https://" + adresse }
        if !adresse.isEmpty {
            Schluesselbund.speichern(Zugang(url: adresse,
                                            token: token.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        UserDefaults.standard.set(einheit.titleOfSelectedItem ?? "mg/dl", forKey: "einheit")
        UserDefaults.standard.set(iob.state == .on, forKey: "iobZeigen")
        letzte = nil
        aktualisieren()
    }

    func aktualisieren() {
        guard let z = Schluesselbund.laden() else {
            anzeigen("BZ ?", farbe: .systemOrange)
            zeileZeit.title = t("Kein Zugang – bitte unter „Einstellungen …“ eintragen", "Not set up – open “Settings …”")
            return
        }
        Task { @MainActor in
            do {
                if let m = try await Nightscout.letzteMessung(z) { letzte = m }
                let (iob, cob) = await Nightscout.iobCob(z)
                letzterIob = iob
                zeileIob.title = iob.map { zahl(String(format: "IOB: %.2f ", $0)) + t("IE", "U") } ?? "IOB: –"
                zeileCob.title = cob.map { String(format: "COB: %.0f g", $0) } ?? "COB: –"
                darstellen(fehler: nil)
            } catch {
                darstellen(fehler: error.localizedDescription)
            }
        }
    }

    func darstellen(fehler: String?) {
        guard let m = letzte else {
            anzeigen("BZ ?", farbe: .systemOrange)
            zeileZeit.title = fehler.map { t("Fehler: ", "Error: ") + $0 } ?? t("Keine Messung gefunden", "No reading found")
            return
        }
        let alterMin = Int(Date().timeIntervalSince(m.zeit) / 60)
        let veraltet = alterMin >= 15
        let pfeil = pfeile[m.richtung] ?? ""
        var titel = pfeil.isEmpty ? wertText(m.wert) : "\(wertText(m.wert)) \(pfeil)"
        if let iob = letzterIob, UserDefaults.standard.bool(forKey: "iobZeigen") {
            titel += zahl(String(format: "  %.1f ", iob)) + t("IE", "U")
        }
        anzeigen(titel, farbe: veraltet ? .systemOrange : nil)
        let uhr = DateFormatter()
        uhr.dateFormat = "HH:mm"
        var text = t("Messung: \(uhr.string(from: m.zeit)) Uhr (vor \(max(alterMin, 0)) Min.)", "Reading: \(uhr.string(from: m.zeit)) (\(max(alterMin, 0)) min ago)")
        if veraltet { text += t(" – veraltet", " – stale") }
        if let f = fehler { text += t(" – Verbindung: ", " – connection: ") + f }
        zeileZeit.title = text
    }

    @objc func autostartUmschalten() {
        if SMAppService.mainApp.status == .enabled {
            try? SMAppService.mainApp.unregister()
        } else {
            try? SMAppService.mainApp.register()
        }
        autostartAnzeigen()
    }

    func autostartAnzeigen() {
        zeileAutostart.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
