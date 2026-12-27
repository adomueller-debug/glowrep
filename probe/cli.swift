import AVFoundation
import Vision
// cli <video> <kind> <out.json> <side|slant|lying>
let a = CommandLine.arguments, kind = FormKind(rawValue: a[2])!
let asset = AVURLAsset(url: URL(fileURLWithPath: a[1]))
let view: FormView = a[4] == "lying" ? .lying : a[4] == "slant" ? .slant : a[4] == "front" ? .front : .side
let sem = DispatchSemaphore(value: 0)
Task {
    let track = try await asset.loadTracks(withMediaType: .video)[0], reader = try AVAssetReader(asset: asset)
    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange])
    reader.add(out); reader.startReading()
    let rq = VNDetectHumanBodyPoseRequest()
    var l: [FormSample] = [], ratio = 0.5625, near: FormPose?, n = 0, eye = FormEye(lying: view == .lying)
    let t0 = Date()
    while let b = out.copyNextSampleBuffer() {
        guard let px = CMSampleBufferGetImageBuffer(b) else { continue }
        n += 1; ratio = FormVision.ratio(px)
        if let q = FormPick.choose(eye.read(px, rq), near: near) { near = q; l.append(FormSample(t: CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(b)), q: q)) }
    }
    print(a[1], "Bilder", n, "mit Person", l.count, "ms/Bild", Int(Date().timeIntervalSince(t0) * 1000) / max(1, n), "Punkte im Mittel", l.isEmpty ? 0 : l.map { $0.q.p.count }.reduce(0, +) / l.count)
    var g = FormGate(view), states: [FormSetup] = []
    for s in l { let e = g.add(s.q, at: s.t); if states.last != e { states.append(e) } }
    let w: [Double] = l.compactMap { x in guard let a = x.q.p[.lSho], let b = x.q.p[.rSho], let t = x.q.trunk, t > 0 else { return nil }; return abs(a.x - b.x) / t }
    print("Schulterbreite", w.count, String(format: "%.2f", FormMath.median(w)), "Neigung", l.stride(20).compactMap { x in x.q.sho.flatMap { s in x.q.hip.map { Int(FormMath.tilt($0, s)) } } })
    let sm0 = FormMath.polish(l); print("Werte", sm0.stride(8).compactMap { x in FormSide(x.q, left: true, front: kind == .press).flatMap { FormCounter.value($0, kind).map { Int($0) } } })
    if kind == .press { print("Streckung", sm0.stride(8).compactMap { x in FormSide(x.q, left: true, front: true)?.stretch.map { Int($0) } }) }
    print("Aufstellen", states.prefix(10))
    let left = FormSide.left(l.map(\.q)), s = FormSet(id: "2026-12-27T18:00:00", ex: "gobletsq", name: "Goblet Squat", kind: kind, kg: 24, reps: FormCounter.all(l, kind, left: left), left: left)
    var live = FormCounter(kind, left: left), sm = FormSmooth(); for x in l { _ = live.add(sm.add(x.q), at: x.t) }
    print("live", live.reps.count, "danach", s.reps.count, s.say)
    for r in s.reps { print(r.n, String(format: "%.2f-%.2f-%.2f Anteil %.2f runter %.1f", r.start, r.turn, r.end, r.share, r.lower), r.faults) }
    try JSONEncoder().encode(FormTrack(l: FormMath.polish(l), ratio: ratio)).write(to: URL(fileURLWithPath: a[3]))
    sem.signal()
}
sem.wait()

extension Array { func stride(_ n: Int) -> [Element] { enumerated().filter { $0.offset % n == 0 }.map(\.element) } }
