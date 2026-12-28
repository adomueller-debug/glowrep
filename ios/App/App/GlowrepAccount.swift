import SwiftUI

// Konto freiwillig (Jonas 2026-12-25): Angebot auf Home nach dem dritten Training und das Blatt „Sichern und mitnehmen“.
// Anmelden, Zusammenlegen und Umziehen rechnet index.html (GB.join, GB.joinPick, GB_MOVE).

extension GlowrepEngine {
    /// Etwas in der Web-App aufrufen, das erst später antwortet (Promise). evaluate() kann das nicht.
    func call(_ expression: String) async -> [String: Any]? {
        guard let web = bridge?.webView else { return nil }
        let out: Any? = try? await web.callAsyncJavaScript("return await (\(expression));", arguments: [:], in: nil, contentWorld: .page)
        return out as? [String: Any]
    }
}

// MARK: - Angebot auf Home (A3)

struct AccountOffer: View {
    let open: () -> Void
    let later: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Willst du deine Trainings zusätzlich sichern?").font(.headline)
            Text("Mit einem Konto sind sie auch da, wenn das iPhone weg ist.").font(.subheadline).foregroundStyle(Glow.sub)
            Button("Konto anlegen", action: open).buttonStyle(SoftButtonStyle()).padding(.top, 10)
            Button("Nein danke", action: later).buttonStyle(PlainLinkStyle())
        }
        .fixedSize(horizontal: false, vertical: true)
        .modifier(TileBack())
    }
}

// Lädt selbst, ob gefragt werden soll. Den bleibenden Weg gibt es in den Einstellungen unter „Daten und Sicherung“.
struct AccountOfferHost: View {
    let quiet: Bool      // Home fragt gerade etwas anderes oder ein Training läuft
    @EnvironmentObject var engine: GlowrepEngine
    @State private var show = false
    @State private var sheet = false

    var body: some View {
        VStack(spacing: 0) {
            if show, !quiet {
                AccountOffer(open: { sheet = true }, later: {
                    withAnimation(GlowMotion.swap) { show = false }
                    engine.saveProfile("S.profile.askAcc=1")
                })
                .transition(.opacity)
            }
        }
        .task(id: "\(engine.ready)|\(engine.dataRev)") {
            guard engine.ready else { return }
            show = await engine.json("!!(window.GB_OFFER&&GB_OFFER())") as? Bool ?? false
        }
        .sheet(isPresented: $sheet) { AccountSheet().environmentObject(engine) }
    }
}

// MARK: - Blatt „Sichern und mitnehmen“ (A4, A6)

struct AccountSheet: View {
    struct Choice {
        let here: Int
        let there: Int
        let planHere: String
        let planThere: String
    }
    enum Field { case mail, password }

    @EnvironmentObject var engine: GlowrepEngine
    @Environment(\.dismiss) private var dismiss
    @State var login = false
    @State private var mail = ""
    @State private var password = ""
    @State private var pain = false
    @State private var busy = false
    @State private var note: String?
    @State private var choice: Choice?
    @State private var plan = "konto"
    @State private var done = false
    @FocusState private var focus: Field?

    private var ready: Bool { mail.contains("@") && password.count >= (login ? 1 : 6) && !busy }

    // Grauer Knopf nie ohne Grund
    private var missing: String? {
        let m: String = mail.trimmingCharacters(in: .whitespacesAndNewlines)
        if !m.isEmpty, !m.contains("@"), focus != .mail { return "In deiner E-Mail fehlt das @." }
        if !login, !password.isEmpty, password.count < 6 { return "Dein Passwort braucht mindestens 6 Zeichen." }
        return nil
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                SettingsPage {
                    if let choice { merge(choice) } else { form }
                }
                // iPhone SE: beide Felder über die Tastatur holen, nicht nur das angetippte
                .task(id: focus) {
                    guard focus != nil else { return }
                    try? await Task.sleep(for: .milliseconds(350))
                    if !Task.isCancelled { withAnimation(GlowMotion.swap) { proxy.scrollTo("fields", anchor: .center) } }
                }
            }
            .toolbar { SheetClose { close() } }
            .modifier(KeyboardDone())
        }
        .overlay(alignment: .bottom) { ToastView(edge: .bottom).padding(.bottom, 24) }
        .interactiveDismissDisabled(busy)
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.success, trigger: done)
        // Weggewischt bei zwei Ständen: nichts ist geändert, die Anmeldung verfällt
        .onDisappear { if !done { engine.js("GB.joinCancel()") } }
    }

    // MARK: Konto anlegen oder anmelden

    @ViewBuilder private var form: some View {
        if login {
            PageSay(fact: "Willkommen zurück.", meaning: "Deine Trainings von hier kommen mit ins Konto.")
        } else {
            PageSay(fact: "Sichern und mitnehmen.", meaning: "Das Konto ist freiwillig und kostenlos.")
            LineCard {
                LineRow(title: "Jeder Satz sofort gesichert", sub: "Auch ohne iPhone-Backup", symbol: "checkmark.icloud")
                RowLine()
                LineRow(title: "Auf einem zweiten Gerät", sub: "Oder im Browser", symbol: "macbook.and.iphone")
                RowLine()
                LineRow(title: "Kalender-Link für andere", sub: "Zum Beispiel für die Familie", symbol: "calendar")
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            fields
            if let missing { SmallPrint(missing) }
        }
        .id("fields")
        if !login {
            HomeSectionTitle(text: "Was ins Konto geht").padding(.top, 8)
            LineCard {
                LineRow(title: "Trainings, Plan und Ziele", sub: "Gehört immer dazu", symbol: "dumbbell")
                RowLine()
                SwitchRow(title: "Beschwerden und Schmerz", sub: "Du entscheidest", symbol: "cross", on: $pain)
                RowLine()
                LineRow(title: "Puls und Gewicht aus Health", sub: "Bleiben auf dem iPhone", symbol: "heart")
            }
        }
        if let note {
            Text(note).font(.subheadline).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6)
        }
        Button { Task { await send() } } label: {
            HStack(spacing: 8) {
                if busy { ProgressView() }
                Text(login ? "Anmelden" : "Konto anlegen")
            }
        }
        .buttonStyle(NowPrimaryStyle()).disabled(!ready).opacity(ready ? 1 : 0.5).padding(.top, 4)
        VStack(spacing: 0) {
            Button(login ? "Neu hier? Konto anlegen" : "Ich habe schon ein Konto") {
                withAnimation(GlowMotion.swap) { login.toggle(); note = nil }
            }
            .buttonStyle(PlainLinkStyle())
            if login { Button("Passwort vergessen") { Task { await forgot() } }.buttonStyle(PlainLinkStyle()) }
        }
        .disabled(busy)
        if !login {
            Link(destination: URL(string: "https://adomueller-debug.github.io/glowrep/datenschutz.html")!) {
                SmallPrint("Mit dem Anlegen stimmst du dem Datenschutz zu. Tippe hier, um ihn zu lesen.").multilineTextAlignment(.leading)
            }
        }
    }

    private var fields: some View {
        LineCard {
            TextField("E-Mail", text: $mail)
                .textContentType(login ? .username : .emailAddress).keyboardType(.emailAddress)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($focus, equals: .mail).submitLabel(.next).onSubmit { focus = .password }
                .frame(minHeight: 56)
            RowLine()
            SecureField(login ? "Passwort" : "Passwort, mindestens 6 Zeichen", text: $password)
                .textContentType(login ? .password : .newPassword)
                .focused($focus, equals: .password).submitLabel(.go).onSubmit { if ready { Task { await send() } } }
                .frame(minHeight: 56)
        }
        .padding(.top, 4)
    }

    private func send() async {
        focus = nil
        busy = true
        note = nil
        let address: String = mail.trimmingCharacters(in: .whitespacesAndNewlines)
        let kind: String = login ? "login" : "new"
        // Beim Anmelden gilt, was im Konto schon eingestellt ist
        let share: String = "{pain:\(!login && pain ? 1 : 0)}"
        let r = await engine.call("GB.join(\(jsString(kind)),\(jsString(address)),\(jsString(password)),\(share))")
        busy = false
        if let a = r?["ask"] as? [String: Any] {
            let c = Choice(here: (a["here"] as? NSNumber)?.intValue ?? 0, there: (a["there"] as? NSNumber)?.intValue ?? 0,
                           planHere: a["planHere"] as? String ?? "", planThere: a["planThere"] as? String ?? "")
            withAnimation(GlowMotion.swap) { choice = c }
        } else {
            finish(r)
        }
    }

    private func finish(_ r: [String: Any]?) {
        if r?["ok"] != nil {
            done = true
            dismiss()
        } else {
            note = r?["msg"] as? String ?? "Das hat nicht geklappt. Prüfe deine Verbindung und versuch es noch einmal."
        }
    }

    private func forgot() async {
        let address: String = mail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@") else { note = "Trag oben zuerst deine E-Mail ein."; return }
        busy = true
        let r = await engine.call("GB.forgot(\(jsString(address)))")
        busy = false
        note = r?["msg"] as? String ?? "Das hat nicht geklappt. Prüfe deine Verbindung."
    }

    private func close() {
        guard !busy else { return }
        dismiss()
    }

    // MARK: Zwei Stände zusammenlegen

    @ViewBuilder private func merge(_ c: Choice) -> some View {
        PageSay(fact: "Du hast zwei Stände.", meaning: "Deine Trainings lassen sich zusammenlegen, keins geht verloren.")
        HomeTileRow {
            ValueTile(value: "\(c.here)", label: (c.here == 1 ? "Training" : "Trainings") + " auf diesem iPhone")
            ValueTile(value: "\(c.there)", label: (c.there == 1 ? "Training" : "Trainings") + " in deinem Konto")
        }
        HomeSectionTitle(text: "Welcher Plan gilt weiter?").padding(.top, 8)
        TileGrid {
            planTile("konto", "Aus dem Konto", c.planThere, "macbook.and.iphone")
            planTile("iphone", "Vom iPhone", c.planHere, "iphone")
        }
        .sensoryFeedback(.selection, trigger: plan)
        if let note { Text(note).font(.subheadline).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 6) }
        Button { Task { await join() } } label: {
            HStack(spacing: 8) {
                if busy { ProgressView() }
                Text("Zusammenlegen")
            }
        }
        .buttonStyle(NowPrimaryStyle()).disabled(busy).padding(.top, 4)
        Button("Abbrechen") { close() }.buttonStyle(PlainLinkStyle()).disabled(busy)
    }

    private func planTile(_ key: String, _ title: String, _ sub: String, _ symbol: String) -> some View {
        Button { plan = key } label: {
            PictureTile(title: title, sub: sub, height: 96, selected: plan == key) {
                Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(Glow.ink)
            }
        }
        .buttonStyle(TilePress())
        .accessibilityAddTraits(plan == key ? .isSelected : [])
    }

    private func join() async {
        busy = true
        note = nil
        let r = await engine.call("GB.joinPick(\(jsString(plan)))")
        busy = false
        finish(r)
    }
}
