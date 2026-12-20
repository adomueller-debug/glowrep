import Foundation

// Übungserkennung (Phase 4). Reine Rechnung ohne Apple-Frameworks, JS-Spiegel: tests/exercise.js.
//
// 1. Merkmale eines Satzes (Lage des Unterarms, Drehung, Beschleunigung, Takt). Sie hängen nicht davon
//    ab, wie die Uhr ums Handgelenk gedreht ist; nur die Richtung zur Hand (x) zählt.
// 2. Allgemeines Modell (ExerciseModel.swift, trainiert auf Microsoft RecoFit, 94 Personen):
//    erkennt 25 Bewegungsarten („Familien“, z. B. Curl, Drücken über Kopf, Kniebeuge).
//    Neue Person: 82 % richtig; Auswahl unter 6 Übungen aus dem Plan: 93 %.
// 3. Eigene Beispiele: Jeder gespeicherte Satz merkt sich seine Merkmale. Danach erkennt die Uhr
//    auch Übungen, die das Modell nicht kennt (z. B. Maschinen), und lernt die eigene Ausführung.

enum ExerciseClassifier {

    // MARK: Familien -> celado-Übungen

    /// Übungen je Bewegungsart; die erste ist die Standard-Übung, wenn eine neue hinzukommt
    static let families: [String: [String]] = [
        "curl": ["curl", "hammer", "bbcurl", "ezcurl", "cablecurl", "preacher", "inclinecurl", "conccurl", "spidercurl", "ropehammer", "revcurl", "zottman", "dbpreacher", "bayesian", "curlmach"],
        "ohpress": ["dbohp", "seatdbohp", "bbohp", "smithohp", "shouldermach", "arnold", "pushpress", "landmine"],
        "chestpress": ["dbbench", "incline", "bbbench", "bbincline", "smithincline", "smithbench", "chestpress", "inclinemach", "declinebench", "dbdecline", "floorpress", "squeezepress", "closebench", "cablepress"],
        "pushup": ["pushup", "kneepush", "inclinepush", "declinepush", "diamondpush", "pikepush"],
        "latraise": ["latraise", "seatlatraise", "cablelat", "latraisemach", "frontraise", "cablefront", "platefront"],
        "rearfly": ["reardelt", "reversefly", "cablerear", "facepull", "ytw", "dbfly", "pecdeck", "cablefly"],
        "tricext": ["dbohext", "ohext"],
        "skull": ["dbskull", "skull"],
        "kickback": ["trikick", "cablekick", "pushdown", "ropepush", "onearmpush", "trimach"],
        "row": ["dbrow", "csrow", "bbrow", "sealrow", "ugbbrow", "pendlay", "meadows", "tbarrow", "rowmach", "seatedrow", "wideseatedrow", "cablerow1", "highrow", "invrow", "ringrow"],
        "pulldown": ["latpull", "latclose", "latpullmach", "latpullug", "latpullmid", "singlelatpull", "pullup", "chinup", "assistpull", "neutralpull", "straightarm"],
        "squat": ["gobletsq", "lbsquat", "sumosq", "frontsquat", "smithsquat", "airsquat", "boxsquat", "bss", "splitsquat", "cossack", "pistol"],
        "wallball": ["thruster"],
        "jumpsquat": ["jumpsq", "boxjump"],
        "lunge": ["fwdlunge", "lunge", "walklunge", "bblunge", "curtsy", "latlunge", "stepup"],
        "deadlift": ["rdl", "deadlift", "trapdl", "sumodl", "stiffdl", "kbdl", "rackpull", "slrdl", "goodmorning", "dbrdl"],
        "kbswing": ["kbswing"],
        "situp": ["situp", "abmach", "cablecrunch"],
        "crunch": ["crunch", "revcrunch", "bicycle"],
        "vup": ["vup", "legraise", "toestobar"],
        "russian": ["russian", "landminerot", "woodchop"],
        "dip": ["dips", "assistdip", "benchdip", "dipmach"],
    ]

    /// Name und Art der Standard-Übung je Familie (wie in der App), damit die Uhr sie sofort anzeigen kann
    static let defaults: [String: (name: String, type: String)] = [
        "curl": ("Bizeps-Curl", "w"), "hammer": ("Hammer-Curl", "w"),
        "dbohp": ("KH-Schulterdrücken stehend", "w"), "dbbench": ("Kurzhantel-Bankdrücken", "w"),
        "pushup": ("Liegestütze", "bw"), "latraise": ("Seitheben", "w"), "reardelt": ("Vorgebeugtes Seitheben", "w"),
        "dbohext": ("Trizepsdrücken über Kopf Kurzhantel", "w"), "dbskull": ("French Press Kurzhantel", "w"),
        "trikick": ("Trizeps-Kickbacks Kurzhantel", "w"), "dbrow": ("Einarmiges KH-Rudern", "w"), "latpull": ("Latzug", "w"),
        "gobletsq": ("Goblet Squat", "w"), "thruster": ("Thruster Kurzhantel", "w"), "jumpsq": ("Sprungkniebeuge", "bw"),
        "fwdlunge": ("Ausfallschritt vorwärts", "w"), "rdl": ("Rumänisches Kreuzheben", "w"), "kbswing": ("Kettlebell Swing", "w"),
        "situp": ("Sit-ups", "bw"), "crunch": ("Crunches", "bw"), "vup": ("V-Ups", "bw"), "russian": ("Russian Twist", "w"),
        "dips": ("Dips", "bw"),
    ]

    private static let familyOf: [String: String] = {
        var m: [String: String] = [:]
        for (f, ids) in families { for id in ids where m[id] == nil { m[id] = f } }
        return m
    }()

    static func family(of ex: String) -> String? { familyOf[ex] }

    // MARK: Merkmale

    /// Merkmale eines Satzes (Samples à 50 Hz). xSign: +1, wenn x zur Hand zeigt, sonst -1. nil wenn unter 2 s.
    static func features(_ seg: ArraySlice<MotionSample>, xSign xs: Double) -> [Double]? {
        let n = seg.count / 5
        guard n >= 20 else { return nil }
        var X = Array(repeating: Array(repeating: 0.0, count: n), count: 9)
        var i = seg.startIndex
        for k in 0..<n {
            for s in seg[i..<(i + 5)] {
                X[0][k] += s.ax / 5; X[1][k] += s.ay / 5; X[2][k] += s.az / 5
                X[3][k] += s.rx / 5; X[4][k] += s.ry / 5; X[5][k] += s.rz / 5
                X[6][k] += s.gx / 5; X[7][k] += s.gy / 5; X[8][k] += s.gz / 5
            }
            i += 5
        }
        let ax = X[0].map { $0 * xs }, ay = X[1], az = X[2], rxs = X[3]
        let ry = X[4].map { $0 * xs }, rz = X[5].map { $0 * xs }
        let gx = X[6].map { $0 * xs }, gy = X[7], gz = X[8]
        let gyz = (0..<n).map { (gy[$0] * gy[$0] + gz[$0] * gz[$0]).squareRoot() }
        let ayz = (0..<n).map { (ay[$0] * ay[$0] + az[$0] * az[$0]).squareRoot() }
        // Schleifen statt langer Closures: sonst "unable to type-check ... in reasonable time"
        var am = [Double](repeating: 0, count: n)
        for k in 0..<n {
            let x: Double = ax[k] * ax[k], y: Double = ay[k] * ay[k], z: Double = az[k] * az[k]
            am[k] = (x + y + z).squareRoot()
        }
        let rx = rxs.map { abs($0) }
        let ryz = (0..<n).map { (ry[$0] * ry[$0] + rz[$0] * rz[$0]).squareRoot() }

        // Hauptrichtung der Lageänderung
        let G = [gx, gy, gz], m = G.map { mean($0) }
        var C = Array(repeating: Array(repeating: 0.0, count: 3), count: 3)
        for k in 0..<n { for a in 0..<3 { for b in 0..<3 { C[a][b] += (G[a][k] - m[a]) * (G[b][k] - m[b]) } } }
        let (vals, vecs) = eig3(C)
        let v0 = vecs[0], sv = vals.map { $0.squareRoot() }
        // aufgeteilt, sonst bricht der Compiler auf langsameren Macs mit "unable to type-check" ab
        var proj = [Double](repeating: 0, count: n)
        for k in 0..<n {
            var acc = 0.0
            for a in 0..<3 { acc += (G[a][k] - m[a]) * v0[a] }
            proj[k] = acc
        }
        let p = SetDetector.smooth(proj, 3)
        let lo = 10, hi = min(80, n / 2)
        var L = 20, rh = 0.0
        if hi > lo {
            var best = -Double.infinity
            for lag in lo..<hi { let r = SetDetector.autocorr(p, lag); if r > best { best = r; L = lag } }
            rh = best
        }
        var av = [Double](repeating: 0, count: n)
        for k in 0..<n {
            let x: Double = ax[k] * gx[k], y: Double = ay[k] * gy[k], z: Double = az[k] * gz[k]
            av[k] = x + y + z
        }
        let amM = mean(am), rxM = mean(rx), ryzM = mean(ryz)
        // in Teilen aufgebaut (gleiche Reihenfolge wie ExerciseModel), damit der Compiler nicht abbricht
        let sdGx: Double = std(gx), sdAv: Double = std(av), sdRx: Double = std(rx)
        let cGxAv: Double = sdGx > 1e-6 && sdAv > 1e-6 ? corr(gx, av) : 0
        let cGxRx: Double = sdGx > 1e-6 && sdRx > 1e-6 ? corr(gx, rx) : 0
        let p10: Double = pct(gx, 10), p90: Double = pct(gx, 90)
        let rxShare: Double = rxM / (rxM + ryzM + 1e-6)
        let svSum: Double = sv[0] + sv[1] + sv[2] + 1e-9
        let avAbs: Double = mean(av.map { abs($0) }) / (amM + 1e-6)
        var f: [Double] = []
        f += [mean(gx), sdGx, p10, p90, mean(gyz), std(gyz)]
        f += [mean(ax.map { abs($0) }), std(ax), mean(ayz), std(ayz), amM, std(am), pct(am, 90)]
        f += [rxM, ryzM, rxShare, std(rxs)]
        f += [abs(v0[0]), sv[0] / svSum, Double(L) / 10, rh, sdAv, avAbs]
        f += [cGxAv, cGxRx, p90 - p10]
        return f.map { $0.isFinite ? $0 : 0 }
    }

    // MARK: Modell

    /// Wahrscheinlichkeit je Familie
    static func classify(_ f: [Double]) -> [String: Double] {
        guard f.count == ExerciseModel.mean.count else { return [:] }
        let z = standardize(f)
        let s = ExerciseModel.coef.indices.map { c in
            ExerciseModel.intercept[c] + zip(ExerciseModel.coef[c], z).reduce(0.0) { $0 + $1.0 * $1.1 }
        }
        let mx = s.max() ?? 0
        let e = s.map { Foundation.exp($0 - mx) }
        let sum = e.reduce(0, +)
        var out: [String: Double] = [:]
        for (i, c) in ExerciseModel.classes.enumerated() { out[c] = e[i] / sum }
        return out
    }

    static func standardize(_ f: [Double]) -> [Double] {
        f.indices.map { (f[$0] - ExerciseModel.mean[$0]) / max(ExerciseModel.scale[$0], 1e-9) }
    }

    // MARK: Eigene Beispiele (lernt mit jedem gespeicherten Satz)

    // v2 (2026-12-20): die alten Beispiele stammten aus Sätzen, die die Uhr ohne Bestätigung selbst eingetragen hatte,
    // oft mit falscher Übung (Maschinen-Training von Jonas). Neu anfangen, gelernt wird nur noch aus bestätigten Sätzen.
    private static let examplesKey = "glowrep.watch.examples2"
    private static let namesKey = "glowrep.watch.exnames"
    static let maxPerExercise = 20

    static func examples() -> [String: [[Double]]] {
        (UserDefaults.standard.dictionary(forKey: examplesKey) as? [String: [[Double]]]) ?? [:]
    }

    /// Name und Art einer selbst trainierten Übung (für Übungen, die nicht im Plan stehen)
    static func knownName(_ ex: String) -> (name: String, type: String)? {
        if let a = (UserDefaults.standard.dictionary(forKey: namesKey) as? [String: [String]])?[ex], a.count == 2 { return (a[0], a[1]) }
        return defaults[ex]
    }

    static func learn(_ f: [Double], ex: String, name: String, type: String) {
        guard f.count == ExerciseModel.mean.count else { return }
        var all = examples()
        var list = all[ex] ?? []
        list.append(f)
        if list.count > maxPerExercise { list.removeFirst(list.count - maxPerExercise) }
        all[ex] = list
        UserDefaults.standard.set(all, forKey: examplesKey)
        var names = (UserDefaults.standard.dictionary(forKey: namesKey) as? [String: [String]]) ?? [:]
        names[ex] = [name, type]
        UserDefaults.standard.set(names, forKey: namesKey)
    }

    /// Falsch gelernt (Satz zurückgenommen): letztes Beispiel dieser Übung wieder entfernen
    static func forgetLast(ex: String) {
        var all = examples()
        guard var list = all[ex], !list.isEmpty else { return }
        list.removeLast()
        all[ex] = list.isEmpty ? nil : list
        UserDefaults.standard.set(all, forKey: examplesKey)
    }

    /// Anteil der 5 ähnlichsten eigenen Sätze je Übung (nur Übungen mit mindestens 2 Beispielen)
    static func personal(_ f: [Double]) -> [String: Double] {
        let z = standardize(f)
        var dist: [(ex: String, d: Double)] = []
        for (ex, list) in examples() where list.count >= 2 {
            for e in list where e.count == z.count {
                let ze = standardize(e)
                dist.append((ex, zip(z, ze).reduce(0.0) { $0 + ($1.0 - $1.1) * ($1.0 - $1.1) }.squareRoot()))
            }
        }
        guard !dist.isEmpty else { return [:] }
        let k = Array(dist.sorted { $0.d < $1.d }.prefix(5))
        // Weit weg von allen eigenen Beispielen: nichts sagen
        guard let nearest = k.first, nearest.d < Double(z.count).squareRoot() * 0.9 else { return [:] }
        var out: [String: Double] = [:]
        for e in k { out[e.ex, default: 0] += 1 / Double(k.count) }
        return out
    }

    // MARK: Entscheidung

    enum Decision: Equatable {
        case keep
        case switchTo(String)                        // Übung aus dem Plan (WatchItem.id)
        case add(ex: String, name: String, type: String) // neue Übung zum Training hinzufügen
    }

    struct Candidate { let id: String; let ex: String; let open: Bool }

    /// Welche Übung macht man gerade? candidates: Übungen des Trainings, current: die gerade gewählte.
    /// pref: vom iPhone, welche Übung man je Familie sonst macht (z. B. "curl" -> "ezcurl").
    static func decide(_ f: [Double], candidates: [Candidate], current: String?, pref: [String: (ex: String, name: String, type: String)] = [:]) -> Decision {
        let p = classify(f), own = personal(f)
        func score(_ ex: String) -> Double {
            let model = family(of: ex).flatMap { p[$0] } ?? 0
            return max(model, own[ex] ?? 0)
        }
        let open = candidates.filter { $0.open }
        let cur = open.first { $0.id == current }
        let curScore = cur.map { score($0.ex) + 0.15 } ?? 0
        if let best = open.max(by: { score($0.ex) < score($1.ex) }), best.id != current {
            let s = score(best.ex)
            if s >= 0.4 && s - curScore >= 0.2 { return .switchTo(best.id) }
        }
        // Passt etwas aus dem Training? Dann nichts Neues hinzufügen.
        let bestInTraining = candidates.map { score($0.ex) }.max() ?? 0
        if bestInTraining >= 0.2 || curScore >= 0.35 { return .keep }
        let empty = candidates.isEmpty
        // Eigene Übung, die nicht im Training ist
        if let top = own.max(by: { $0.value < $1.value }), top.value >= 0.6,
           !candidates.contains(where: { $0.ex == top.key }), let k = knownName(top.key) {
            return .add(ex: top.key, name: k.name, type: k.type)
        }
        // Allgemeines Modell: sicher genug und die Familie hat eine passende Übung
        guard let top = p.max(by: { $0.value < $1.value }), top.value >= (empty ? 0.4 : 0.55) else { return .keep }
        let fam = top.key
        if let pr = pref[fam], !candidates.contains(where: { $0.ex == pr.ex }) { return .add(ex: pr.ex, name: pr.name, type: pr.type) }
        guard let ex = families[fam]?.first, let d = defaults[ex], !candidates.contains(where: { $0.ex == ex }) else { return .keep }
        return .add(ex: ex, name: d.name, type: d.type)
    }

    // MARK: Hilfen

    private static func mean(_ a: [Double]) -> Double { SetDetector.mean(a) }
    private static func std(_ a: [Double]) -> Double { SetDetector.sd(a) }

    /// Perzentil mit linearer Interpolation (wie numpy)
    private static func pct(_ a: [Double], _ q: Double) -> Double {
        let s = a.sorted(), k = Double(s.count - 1) * q / 100
        let f = Int(k), c = min(s.count - 1, f + 1)
        return s[f] + (s[c] - s[f]) * (k - Double(f))
    }

    private static func corr(_ a: [Double], _ b: [Double]) -> Double {
        let ma = mean(a), mb = mean(b)
        var n = 0.0, da = 0.0, db = 0.0
        for i in a.indices { n += (a[i] - ma) * (b[i] - mb); da += (a[i] - ma) * (a[i] - ma); db += (b[i] - mb) * (b[i] - mb) }
        return da > 0 && db > 0 ? n / (da * db).squareRoot() : 0
    }

    /// Eigenwerte (absteigend) und Eigenvektoren einer symmetrischen 3x3-Matrix (Jacobi-Verfahren)
    private static func eig3(_ m: [[Double]]) -> ([Double], [[Double]]) {
        var a = m
        var v: [[Double]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        for _ in 0..<50 {
            var off = 0.0
            for p in 0..<3 { for q in (p + 1)..<3 { off += a[p][q] * a[p][q] } }
            if off < 1e-18 { break }
            for p in 0..<3 {
                for q in (p + 1)..<3 {
                    if abs(a[p][q]) < 1e-30 { continue }
                    let th = (a[q][q] - a[p][p]) / (2 * a[p][q])
                    let sg: Double = th < 0 ? -1 : 1
                    let t = sg / (abs(th) + (th * th + 1).squareRoot())
                    let c = 1 / (t * t + 1).squareRoot(), s = t * c
                    for k in 0..<3 { let akp = a[k][p], akq = a[k][q]; a[k][p] = c * akp - s * akq; a[k][q] = s * akp + c * akq }
                    for k in 0..<3 { let apk = a[p][k], aqk = a[q][k]; a[p][k] = c * apk - s * aqk; a[q][k] = s * apk + c * aqk }
                    for k in 0..<3 { let vkp = v[k][p], vkq = v[k][q]; v[k][p] = c * vkp - s * vkq; v[k][q] = s * vkp + c * vkq }
                }
            }
        }
        let idx = [0, 1, 2].sorted { a[$0][$0] > a[$1][$1] }
        return (idx.map { max(0, a[$0][$0]) }, idx.map { [v[0][$0], v[1][$0], v[2][$0]] })
    }
}
