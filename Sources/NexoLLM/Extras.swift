import AppKit
import Network

// MARK: - Network

/// Live connectivity. NexoLLM works fully offline; only downloads, updates and Web Lookup need it.
final class NetworkMonitor: ObservableObject {
    static let shared = NetworkMonitor()
    @Published private(set) var isOnline = true
    private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            DispatchQueue.main.async { if self?.isOnline != online { self?.isOnline = online } }
        }
        monitor.start(queue: DispatchQueue(label: "nexollm.network"))
    }
}

// MARK: - Menu bar icon

/// Borderless minimalist monochrome stencil for the macOS menu bar (Tailscale / Voissaint / Passwords style).
enum MenuBarIcon {
    enum State: Hashable { case active, smartScreen, paused, off, loading, reading, readingScreen, error }

    static let pointSize: CGFloat = 20
    private static let designScale: CGFloat = 1.20
    private static var cache: [State: NSImage] = [:]

    private struct DotSpec {
        let x: CGFloat
        let y: CGFloat
        let alpha: CGFloat
        let col: Int
    }

    private static let dots: [DotSpec] = {
        let shift = CGFloat(2.25 * tan(15.0 * Double.pi / 180.0))
        return [
            DotSpec(x: 8.50 + shift, y: 11.25, alpha: 0.94, col: 0),
            DotSpec(x: 11.65 + shift, y: 11.25, alpha: 0.56, col: 1),
            DotSpec(x: 14.80 + shift, y: 11.25, alpha: 0.28, col: 2),
            DotSpec(x: 8.50 - shift, y: 6.75, alpha: 0.70, col: 0),
            DotSpec(x: 11.65 - shift, y: 6.75, alpha: 0.36, col: 1)
        ]
    }()

    private static func lerp(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
    private static func easeOutCubic(_ t: CGFloat) -> CGFloat {
        let u = 1 - min(max(t, 0), 1)
        return 1 - u * u * u
    }

    private static func makeTemplateImage(_ draw: @escaping () -> Void) -> NSImage {
        let s = pointSize
        let img = NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            NSGraphicsContext.saveGraphicsState()
            let xform = NSAffineTransform()
            xform.translateX(by: s / 2, yBy: s / 2)
            xform.scale(by: designScale)
            xform.translateX(by: -9.0, yBy: -9.0)
            xform.concat()
            draw()
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = Brand.name
        return img
    }

    private static func tiltedCapsule(center: NSPoint, width: CGFloat, height: CGFloat, angle: CGFloat = 0, alpha: CGFloat = 1) {
        guard alpha > 0.005 else { return }
        NSGraphicsContext.saveGraphicsState()
        let xform = NSAffineTransform()
        xform.translateX(by: center.x, yBy: center.y)
        if angle != 0 { xform.rotate(byDegrees: -angle) }
        xform.concat()
        NSColor.black.withAlphaComponent(alpha).setFill()
        let r = NSRect(x: -width / 2, y: -height / 2, width: width, height: height)
        NSBezierPath(roundedRect: r, xRadius: width / 2, yRadius: width / 2).fill()
        NSGraphicsContext.restoreGraphicsState()
    }

    private static func dot(_ x: CGFloat, _ y: CGFloat, _ d: CGFloat, _ alpha: CGFloat = 1) {
        guard alpha > 0.005, d > 0.05 else { return }
        NSColor.black.withAlphaComponent(alpha).setFill()
        NSBezierPath(ovalIn: NSRect(x: x - d / 2, y: y - d / 2, width: d, height: d)).fill()
    }

    private static func drawCoreMark(alpha: CGFloat = 1) {
        tiltedCapsule(center: NSPoint(x: 4.65, y: 9.0), width: 2.05, height: 11.4, angle: 15, alpha: alpha)
        for d in dots { dot(d.x, d.y, 2.30, alpha * d.alpha) }
    }

    private static func drawViewfinder(inset: CGFloat = 0, dotDiameter: CGFloat = 3.1, alphaScale: CGFloat = 1) {
        guard alphaScale > 0.005 else { return }
        let b = NSBezierPath()
        let lo = 3.2 + inset, hi = 14.8 - inset
        for (x0, y0, x1, y1, x2, y2) in [
            (lo, 11.3, lo, hi, 6.3, hi), (11.7, hi, hi, hi, hi, 11.3),
            (lo, 6.7, lo, lo, 6.3, lo), (11.7, lo, hi, lo, hi, 6.7)
        ] as [(CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat)] {
            b.move(to: NSPoint(x: x0, y: y0)); b.line(to: NSPoint(x: x1, y: y1)); b.line(to: NSPoint(x: x2, y: y2))
        }
        NSColor.black.withAlphaComponent(alphaScale).setStroke()
        b.lineWidth = 1.55; b.lineCapStyle = .round; b.lineJoinStyle = .round; b.stroke()
        dot(9.0, 9.0, dotDiameter, alphaScale)
    }

    private static func drawState(_ state: State, alphaScale: CGFloat = 1) {
        guard alphaScale > 0.005 else { return }
        switch state {
        case .active:
            drawCoreMark(alpha: alphaScale)
        case .smartScreen:
            drawCoreMark(alpha: alphaScale)
            dot(15.2, 14.35, 2.55, alphaScale)
        case .paused:
            tiltedCapsule(center: NSPoint(x: 6.6, y: 9.0), width: 2.2, height: 10.2, alpha: 0.92 * alphaScale)
            tiltedCapsule(center: NSPoint(x: 11.4, y: 9.0), width: 2.2, height: 10.2, alpha: 0.45 * alphaScale)
        case .off:
            drawCoreMark(alpha: 0.30 * alphaScale)
        case .loading:
            for (x, a) in [(4.8, 0.95), (9.0, 0.60), (13.2, 0.32)] as [(CGFloat, CGFloat)] { dot(x, 9.0, 2.6, a * alphaScale) }
        case .reading:
            for (x, h, a) in [(3.9, 5.0, 0.58), (7.3, 11.0, 0.96), (10.7, 8.2, 0.86), (14.1, 4.4, 0.52)] as [(CGFloat, CGFloat, CGFloat)] {
                tiltedCapsule(center: NSPoint(x: x, y: 9.0), width: 1.85, height: h, alpha: a * alphaScale)
            }
        case .readingScreen:
            drawViewfinder(alphaScale: alphaScale)
        case .error:
            tiltedCapsule(center: NSPoint(x: 9.0, y: 11.3), width: 2.2, height: 7.2, alpha: alphaScale)
            dot(9.0, 4.7, 2.4, alphaScale)
        }
    }

    static func image(for state: State) -> NSImage {
        if let img = cache[state] { return img }
        let img = makeTemplateImage { drawState(state) }
        cache[state] = img
        return img
    }

    /// Interpolates smoothly between two steady states (0...1), morphing geometry for active/pause/wake.
    static func transitionImage(from: State, to: State, progress rawT: CGFloat) -> NSImage {
        let clamped = min(max(rawT, 0), 1)
        if clamped <= 0.001 { return image(for: from) }
        if clamped >= 0.999 { return image(for: to) }
        let t = easeOutCubic(clamped)
        let isCore: (State) -> Bool = { $0 == .active || $0 == .smartScreen }

        return makeTemplateImage {
            if (isCore(from) && to == .paused) || (from == .paused && isCore(to)) {
                let p = to == .paused ? t : (1 - t)
                tiltedCapsule(center: NSPoint(x: lerp(4.65, 6.6, p), y: 9.0),
                              width: lerp(2.05, 2.2, p),
                              height: lerp(11.4, 10.2, p),
                              angle: lerp(15, 0, p),
                              alpha: lerp(1.0, 0.92, p))
                let dotFade = max(0, 1 - p * 1.45)
                if dotFade > 0.01 {
                    let size = lerp(2.30, 1.45, p)
                    for d in dots { dot(lerp(d.x, 11.4, p), lerp(d.y, 9.0, p), size, d.alpha * dotFade) }
                }
                let barGrow = max(0, (p - 0.12) / 0.88)
                if barGrow > 0.01 {
                    tiltedCapsule(center: NSPoint(x: 11.4, y: 9.0),
                                  width: lerp(1.65, 2.2, barGrow),
                                  height: lerp(4.0, 10.2, barGrow),
                                  angle: lerp(15, 0, barGrow),
                                  alpha: 0.45 * barGrow)
                }
                if from == .smartScreen || to == .smartScreen {
                    let smartP = 1 - p
                    dot(lerp(13.5, 15.2, smartP), lerp(11.8, 14.35, smartP), lerp(0.8, 2.55, smartP), smartP)
                }
            } else if isCore(from) && isCore(to) {
                drawCoreMark(alpha: 1.0)
                let smartT = to == .smartScreen ? t : (1 - t)
                dot(15.2, 14.35, lerp(0.6, 2.55, smartT), smartT)
            } else if (from == .off && isCore(to)) || (isCore(from) && to == .off) || (from == .loading && isCore(to)) {
                if from == .loading {
                    drawState(.loading, alphaScale: max(0, 1 - clamped / 0.4))
                }
                let w = to == .off ? (1 - t) : t
                let minA: CGFloat = from == .loading ? 0.0 : 0.30
                let cT = min(1, w / 0.55)
                tiltedCapsule(center: NSPoint(x: 4.65, y: 9.0),
                              width: lerp(minA > 0 ? 1.95 : 1.35, 2.05, cT),
                              height: lerp(minA > 0 ? 10.5 : 5.6, 11.4, cT),
                              angle: 15,
                              alpha: lerp(minA, 1.0, cT))
                for d in dots {
                    let colT = min(1, max(0, (w - CGFloat(d.col) * 0.14) / 0.58))
                    dot(d.x, d.y, lerp(minA > 0 ? 1.95 : 1.15, 2.30, colT), lerp(minA * d.alpha, d.alpha, colT))
                }
                if to == .smartScreen || from == .smartScreen {
                    let sT = min(1, max(0, (w - 0.35) / 0.65))
                    dot(15.2, 14.35, lerp(0.8, 2.55, sT), sT)
                }
            } else {
                drawState(from, alphaScale: 1 - t)
                drawState(to, alphaScale: t)
            }
        }
    }

    /// Crisp left-to-right spring nudge & luminance ripple when a suggestion is accepted via Tab.
    static func acceptPulseImage(for state: State, progress rawT: CGFloat) -> NSImage {
        let p = min(max(rawT, 0), 1)
        guard (state == .active || state == .smartScreen), p > 0.001, p < 0.999 else { return image(for: state) }
        return makeTemplateImage {
            let cursorNudge = 0.52 * sin(.pi * p) * (1 - 0.5 * p)
            tiltedCapsule(center: NSPoint(x: 4.65 + cursorNudge, y: 9.0), width: 2.05, height: 11.4, angle: 15, alpha: 1.0)
            let peaks: [CGFloat] = [0.22, 0.50, 0.78]
            for d in dots {
                let dist = abs(p - peaks[d.col]) / 0.34
                let w = dist < 1 ? 0.5 * (1 + cos(.pi * dist)) : 0
                dot(d.x, d.y, 2.30 + 0.48 * w, min(1.0, d.alpha + (1.0 - d.alpha) * 0.75 * w))
            }
            if state == .smartScreen { dot(15.2, 14.35, 2.55, 1.0) }
        }
    }

    /// Subtle periodic animation frame for active ongoing work (loading model, OCR capture, live mic).
    static func animatedImage(for state: State, phase: CGFloat, level: CGFloat = 0) -> NSImage {
        switch state {
        case .loading:
            let xs: [CGFloat] = [4.8, 9.0, 13.2]
            return makeTemplateImage {
                for (i, x) in xs.enumerated() {
                    let s = sin(phase - CGFloat(i) * 1.15)
                    let wave = 0.5 + 0.5 * s
                    dot(x, 9.0 + 0.68 * s, 2.15 + 0.58 * wave, 0.28 + 0.68 * wave)
                }
            }
        case .readingScreen:
            return makeTemplateImage {
                let b = 0.5 + 0.5 * sin(phase)
                drawViewfinder(inset: 0.68 * b, dotDiameter: 2.6 + 0.75 * b, alphaScale: 0.85 + 0.15 * b)
            }
        case .reading:
            let clamped = min(max(level, 0), 1)
            return makeTemplateImage {
                let specs: [(x: CGFloat, baseH: CGFloat, baseA: CGFloat)] = [
                    (3.9, 4.8, 0.58), (7.3, 9.2, 0.96), (10.7, 7.2, 0.86), (14.1, 4.2, 0.52)
                ]
                for (i, spec) in specs.enumerated() {
                    let osc = 0.5 + 0.5 * sin(phase * 1.4 + CGFloat(i) * 1.35)
                    let h = min(12.8, max(3.8, spec.baseH + (1.2 + clamped * 4.0) * (osc - 0.35)))
                    let a = min(1.0, spec.baseA + clamped * 0.25 * osc)
                    tiltedCapsule(center: NSPoint(x: spec.x, y: 9.0), width: 1.85, height: h, alpha: a)
                }
            }
        default:
            return image(for: state)
        }
    }
}

/// Drives fluid, zero-idle menu bar micro-animations directly on NSStatusBarButton (no SwiftUI idle cost).
@MainActor
final class MenuBarAnimator {
    private weak var button: NSStatusBarButton?
    private(set) var currentState: MenuBarIcon.State?
    private var timer: Timer?
    private var phase: CGFloat = 0
    private var smoothedLevel: CGFloat = 0

    var isAnimating: Bool { timer != nil }

    nonisolated init() {}

    static func isLooping(_ state: MenuBarIcon.State) -> Bool {
        state == .loading || state == .reading || state == .readingScreen
    }

    func attach(_ button: NSStatusBarButton?) {
        if button == nil {
            stop()
            self.button = nil
            currentState = nil
            return
        }
        self.button = button
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func setState(_ state: MenuBarIcon.State, dimmed: Bool,
                  reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        button?.appearsDisabled = dimmed
        if reduceMotion || currentState == nil {
            let first = currentState == nil
            currentState = state
            if !reduceMotion && first && Self.isLooping(state) {
                startLoop(for: state)
            } else {
                stop()
                button?.image = MenuBarIcon.image(for: state)
            }
            return
        }
        guard let old = currentState, old != state else {
            if Self.isLooping(state) {
                if timer == nil { startLoop(for: state) }
            } else if timer == nil {
                button?.image = MenuBarIcon.image(for: state)
            }
            return
        }
        currentState = state
        if Self.isLooping(state) {
            startLoop(for: state)
        } else {
            runSteps(interval: 0.0275, target: state) { MenuBarIcon.transitionImage(from: old, to: state, progress: $0) }
        }
    }

    func pulseAccept(reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion) {
        guard let state = currentState, (state == .active || state == .smartScreen), !reduceMotion else { return }
        runSteps(interval: 0.03, target: state) { MenuBarIcon.acceptPulseImage(for: state, progress: $0) }
    }

    private func runSteps(interval: TimeInterval, target: MenuBarIcon.State, render: @escaping (CGFloat) -> NSImage) {
        stop()
        guard button != nil else { return }
        var step = 0
        let total = 8
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.currentState == target else {
                    self?.stop()
                    return
                }
                step += 1
                if step >= total {
                    self.stop()
                    self.button?.image = MenuBarIcon.image(for: target)
                } else {
                    self.button?.image = render(CGFloat(step) / CGFloat(total))
                }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func startLoop(for state: MenuBarIcon.State) {
        stop()
        guard button != nil else { return }
        let interval: TimeInterval = state == .readingScreen ? (1.0 / 15.0) : (1.0 / 12.0)
        smoothedLevel = CGFloat(AudioContext.shared.meterLevel)
        button?.image = MenuBarIcon.animatedImage(for: state, phase: phase, level: smoothedLevel)
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let cur = self.currentState, cur == state else {
                    self?.stop()
                    return
                }
                self.phase += 0.34
                if self.phase > .pi * 200 { self.phase.formTruncatingRemainder(dividingBy: .pi * 2) }
                if cur == .reading {
                    let live = CGFloat(AudioContext.shared.meterLevel)
                    self.smoothedLevel = self.smoothedLevel * 0.55 + live * 0.45
                }
                self.button?.image = MenuBarIcon.animatedImage(for: cur, phase: self.phase, level: self.smoothedLevel)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
}

// MARK: - Crash reporter

/// Local only: a crash (signal, uncaught exception) or an unexpected exit is shown as a report on the next
/// launch. Nothing is ever sent anywhere.
final class CrashReporter: ObservableObject {
    static let shared = CrashReporter()
    @Published var pendingReport: String?

    private let sentinelURL = AppPaths.support.appendingPathComponent("session.sentinel")
    private let reportURL = AppPaths.support.appendingPathComponent("crash-report.txt")
    private static var reportPath = ""
    private var termSource: DispatchSourceSignal?

    func install() {
        let args = CommandLine.arguments
        guard !args.contains("--render-ui"), !args.contains("--selftest") else { return }
        let fm = FileManager.default
        let previous = SecureFile.read(sentinelURL).flatMap { String(data: $0, encoding: .utf8) }
        let cause = SecureFile.read(reportURL).flatMap { String(data: $0, encoding: .utf8) }
            ?? previous.map { _ in "Unexpected exit: no error was recorded (the system may have stopped the app)." }
        if let cause { pendingReport = Self.report(cause: cause, previous: previous ?? "") }
        try? fm.removeItem(at: reportURL)
        Self.reportPath = reportURL.path
        note(engine: "Starting…")

        NSSetUncaughtExceptionHandler { e in
            CrashReporter.write("Uncaught exception: \(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackSymbols.joined(separator: "\n"))
        }
        for sig in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP] {
            signal(sig) { s in
                CrashReporter.write("Signal \(s) (\(String(cString: strsignal(s))))\n" + Thread.callStackSymbols.joined(separator: "\n"))
                signal(s, SIG_DFL)
                raise(s)
            }
        }
        // `kill` / `pkill`: quit normally (saves data, no false crash report).
        signal(SIGTERM, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        src.setEventHandler { NSApp.terminate(nil) }
        src.resume()
        termSource = src
    }

    /// Records the session as running (with the engine state, for the next report if this one ends badly).
    func note(engine: String) {
        guard !Self.reportPath.isEmpty else { return }
        let text = "\(Brand.name) \(Brand.version) (\(Brand.build)) · started \(Date())\nEngine: \(engine)\n"
        SecureFile.write(Data(text.utf8), to: sentinelURL)
    }

    func markCleanExit() { try? FileManager.default.removeItem(at: sentinelURL) }

    func dismiss() {
        pendingReport = nil
        try? FileManager.default.removeItem(at: reportURL)
    }

    private static func write(_ text: String) {
        guard !reportPath.isEmpty else { return }
        FileManager.default.createFile(atPath: reportPath, contents: Data(text.utf8), attributes: [.posixPermissions: 0o600])
    }

    private static func report(cause: String, previous: String) -> String {
        let log = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/\(Brand.name).log")
        let tail = (SecureFile.read(log).flatMap { String(data: $0, encoding: .utf8) } ?? "")
            .split(separator: "\n").suffix(25).map { Log.redact(String($0)) }.joined(separator: "\n")
        return """
        \(Brand.name) crash report · \(Date())
        \(Brand.name) \(Brand.version) (\(Brand.build))
        \(HardwareProfile.current.summary)
        macOS \(ProcessInfo.processInfo.operatingSystemVersionString)

        Previous session:
        \(previous.trimmingCharacters(in: .whitespacesAndNewlines))

        What happened:
        \(cause)

        Last log lines:
        \(tail)
        """
    }
}

// MARK: - Web lookup

/// Full online web search + fast AI summary ("sunto veloce"): searches organic web results, Wikipedia,
/// Wiktionary (including idioms/phrases) and live news — always summarizing in the app's selected language.
enum WebLookup {
    /// The only hosts Web Lookup talks to (see PRIVACY.md).
    static func isLookupHost(_ host: String) -> Bool {
        let roots = ["wikipedia.org", "wiktionary.org", "wikiquote.org"]
        if roots.contains(where: { host.hasSuffix("." + $0) }) { return true }
        return ["api.duckduckgo.com", "news.google.com"].contains(host)
    }

    struct SourceItem: Identifiable { let id = UUID(); let title: String; let source: String; let url: URL }
    struct WebSnippet { let title: String; let snippet: String; let source: String; let url: URL }
    struct ResultCard {
        let query: String
        let isDefinition: Bool
        let summary: String
        let bullets: [String]
        let bulletTitle: String
        let sources: [SourceItem]
    }

    private static let prefixes = ["do you know what happened", "sai cosa è successo", "sai cos'è successo", "sai cos’è successo",
                                   "cosa è successo", "cos'è successo", "cos’è successo", "what happened", "che succede",
                                   "search for", "look up", "cerca"]

    /// The subject of a question: quotes and conversational openings removed.
    static func cleanQuery(_ raw: String) -> String {
        var q = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”«»")))
        if let p = prefixes.first(where: { q.lowercased().hasPrefix($0) }) { q = String(q.dropFirst(p.count)) }
        return q.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",:")))
    }

    /// True only when the query explicitly asks a question or requests current news/events (NOT idioms or multi-word concepts).
    static func isQuestionOrNews(_ raw: String) -> Bool {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.contains("?") { return true }
        let words = q.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        let cues: Set<String> = [
            "chi", "cosa", "cos", "come", "quando", "perché", "perche", "dove", "quale", "quali", "quanto", "quanti",
            "oggi", "ieri", "domani", "notizie", "prezzi", "aumenteranno", "succede", "successo", "ultime", "cronaca",
            "what", "why", "how", "when", "where", "who", "which", "will", "did", "does", "news", "today", "price", "prices", "latest"
        ]
        return words.contains { cues.contains($0) }
    }

    /// Significant content words (>= 3 letters, plus 2-letter uppercase acronyms like AI/UE/OS) used to filter out
    /// unrelated news/wiki hits. Stopwords, question words and conversational verbs never appear in headlines.
    static func contentWords(in text: String) -> [String] {
        let stop: Set<String> = [
            "avere", "essere", "fare", "dire", "sono", "della", "delle", "dello", "degli", "nella", "nelle", "nello",
            "sulla", "sulle", "dopo", "prima", "come", "quando", "dove", "perché", "perche", "cosa", "quale", "quali",
            "questo", "questa", "questi", "queste", "quello", "quella", "anche", "tutto", "tutti", "molto", "senza",
            "dalla", "dalle", "dallo", "dagli", "alla", "alle", "allo", "agli", "parte", "stato", "stata", "stati", "state",
            "stanno", "fatto", "fanno", "vuol", "vuole", "significa", "significato", "sapere", "dimmi", "spiegami",
            "succede", "succedendo", "successo", "succedere", "accade", "accadendo", "accaduto", "ultime", "notizie", "oggi",
            "sta", "per", "con", "che", "chi", "del", "dei", "nel", "sul", "tra", "fra", "una", "uno", "gli", "non", "piu", "più",
            "with", "from", "that", "this", "what", "when", "where", "which", "will", "have", "about", "there", "their",
            "happening", "happened", "happen", "means", "meaning", "tell", "latest", "news", "does", "explain", "today",
            "the", "and", "for", "are", "was", "not", "you", "can", "has", "had", "how", "why", "who", "did", "all", "out", "its",
            "que", "las", "los", "por", "les", "des", "une", "est", "der", "die", "das", "und", "ein", "com", "uma"
        ]
        let acronyms: Set<String> = ["AI", "UE", "US", "UK", "OS", "IP", "TV", "UI", "UX", "ML", "IT", "EU", "VR", "AR"]
        return text
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .compactMap { raw -> String? in
                let s = String(raw)
                if s.count == 2, s == s.uppercased(), acronyms.contains(s) { return s.lowercased() }
                let low = s.lowercased()
                return low.count >= 3 && !stop.contains(low) ? low : nil
            }
    }

    /// The query with obvious typos fixed ("coaa sta succednedo in palestina?" → "cosa sta succedendo in palestina"),
    /// without mangling brand names, acronyms or technical terms ("meetnixi", "nexollm", "swiftui").
    static func normalizedSearchQuery(_ raw: String) -> String {
        let q = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "?!.")))
        var out = ""
        var word = ""
        func fixWord(_ w: String) -> String? {
            let check = { () -> String? in
                guard let fix = Spelling.correction(for: w, context: q),
                      fix.lowercased() != w.lowercased() else { return nil }
                let maxDist = w.count >= 6 ? 2 : 1
                let dist = Spelling.editDistance(Array(w.lowercased()), Array(fix.lowercased()))
                guard dist <= maxDist, abs(fix.count - w.count) <= 1 else { return nil }
                return fix
            }
            return Thread.isMainThread ? check() : DispatchQueue.main.sync(execute: check)
        }
        func flush() {
            guard !word.isEmpty else { return }
            let allLowerLetters = word.allSatisfy { $0.isLetter && $0.isLowercase }
            if word.count >= 4, allLowerLetters, let fix = fixWord(word) {
                out += fix
            } else {
                out += word
            }
            word = ""
        }
        for ch in q {
            if ch.isLetter || ch.isNumber || ch == "'" || ch == "’" { word.append(ch) } else { flush(); out.append(ch) }
        }
        flush()
        return out
    }

    /// True only when a non-question query actually looks like an idiom or proverb (not a proper-noun topic,
    /// brand or technical search like "teorema di Pitagora" or "Apple M4 chip").
    static func isIdiomQuery(_ terms: String, isQA: Bool) -> Bool {
        if isQA { return false }
        if idiomMeaning(terms) != nil { return true }
        let words = terms.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        guard (3...7).contains(words.count), !terms.contains(where: \.isNumber) else { return false }
        if words.dropFirst().contains(where: { $0.first?.isUppercase == true }) { return false }
        let leads: Set<String> = [
            "avere", "essere", "fare", "prendere", "tagliare", "menare", "cadere", "gettare", "salvare", "rompere",
            "volere", "tenere", "stare", "andare", "dare", "mettere", "portare", "non", "in", "col", "con",
            "break", "bite", "hit", "spill", "cost", "let", "kick", "pull", "piece", "under", "beat", "burn", "cut", "jump"
        ]
        return leads.contains(words[0].lowercased())
    }

    /// Language of the generated summary: follows clear query language, otherwise prefers the app language
    /// for short brand/tech lookups ("SwiftUI", "CUDA", "MeetNixi").
    static func summaryLanguage(for query: String, appLanguage: String = Settings.shared.prefs.exampleLanguage.iso) -> String {
        if let m = Spelling.markerLanguage(of: query) { return m }
        let words = query.split(whereSeparator: \.isWhitespace)
        if words.count <= 2 {
            let hasProperOrAcronym = words.contains { w in w.contains(where: \.isUppercase) || w.contains(where: \.isNumber) }
            if hasProperOrAcronym { return appLanguage }
        }
        let dom = Spelling.dominantLanguageCode(of: query)
        return ["it", "en", "es", "fr", "de", "pt"].contains(dom) ? dom : appLanguage
    }

    /// Cleans a raw AI summary: trims outer quotes/labels and keeps up to two readable sentences without
    /// stripping quotes inside the answer.
    static func cleanAISummary(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let lines = raw.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }
        var text = lines.prefix(2).joined(separator: " ")
        for prefix in ["Summary:", "Riassunto:", "Risposta:", "Answer:", "Sunto:"] {
            if text.lowercased().hasPrefix(prefix.lowercased()) {
                text = String(text.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        if let r = text.range(of: #"^(summary|riassunto|risposta)\s+in\s+[a-zà-ü]+\s*(?:\([^)]*\))?\s*:\s*"#,
                              options: [.regularExpression, .caseInsensitive]) {
            text = String(text[r.upperBound...])
        }
        text = text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "“”«»")))
        if text.hasPrefix("\"") { text.removeFirst() }
        if text.hasSuffix("\""), text.filter({ $0 == "\"" }).count % 2 == 1 { text.removeLast() }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// ISO code ("it", "en", "es", "fr", "de", "pt") of the query, independent of the app UI language.
    static func queryLanguage(_ query: String) -> String {
        if let m = Spelling.markerLanguage(of: query) { return m }
        let dom = Spelling.dominantLanguageCode(of: query)
        return ["it", "en", "es", "fr", "de", "pt"].contains(dom) ? dom : "en"
    }

    private static let lookupSession: URLSession = SecureNet.session(timeout: 8) {
        WebLookup.isLookupHost($0.host?.lowercased() ?? "")
    }

    private static let languageMeta: [String: (name: String, newsHL: String, newsGL: String, newsCEID: String, accept: String)] = [
        "it": ("ITALIANO", "it", "IT", "IT:it", "it-IT,it;q=0.9,en;q=0.8"),
        "en": ("ENGLISH", "en-US", "US", "US:en", "en-US,en;q=0.9"),
        "es": ("ESPAÑOL", "es", "ES", "ES:es", "es-ES,es;q=0.9,en;q=0.8"),
        "fr": ("FRANÇAIS", "fr", "FR", "FR:fr", "fr-FR,fr;q=0.9,en;q=0.8"),
        "de": ("DEUTSCH", "de", "DE", "DE:de", "de-DE,de;q=0.9,en;q=0.8"),
        "pt": ("PORTUGUÊS", "pt-PT", "PT", "PT:pt-150", "pt-PT,pt;q=0.9,en;q=0.8"),
    ]

    /// True when a news headline actually shares key terms with the user's query (prevents random sports/politics hits).
    /// Questions/news need one key term (typos fixed); phrases and idioms need two.
    static func isRelevantNewsItem(title: String, forQuery query: String) -> Bool {
        let normalized = normalizedSearchQuery(query)
        let keys = contentWords(in: normalized)
        guard !keys.isEmpty else { return true }
        let lowerTitle = title.lowercased()
        let matched = keys.filter { mentions(lowerTitle, $0) }.count
        let isQA = isQuestionOrNews(query) || isQuestionOrNews(normalized)
        let required = isQA ? 1 : (keys.count >= 2 ? 2 : 1)
        return matched >= required
    }

    /// The last sentence or question of a draft.
    static func lastSentence(_ text: String) -> String {
        String(text.suffix(300)).components(separatedBy: CharacterSet(charactersIn: ".!\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }.last { !$0.isEmpty } ?? ""
    }

    private static let queryAllowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))

    /// Identifies the app to Wikimedia and Google News, as their API etiquette asks (no browser impersonation).
    static var userAgent: String { "\(Brand.name)/\(Brand.version) (\(Brand.website.absoluteString))" }

    /// Common idioms with their figurative meaning, in the idiom's own language: an instant, offline, exact answer.
    /// Keys are full phrases; they are matched on their `phraseCore` (verb and articles at the start removed).
    static let idioms: [String: String] = [
        "avere il coltello dalla parte del manico": "Essere in una posizione di vantaggio o di forza: avere il controllo della situazione e il potere di decidere.",
        "avere il coltello fra i denti": "Affrontare qualcosa con grande grinta e determinazione, pronti a lottare fino in fondo.",
        "avere il coltello tra i denti": "Affrontare qualcosa con grande grinta e determinazione, pronti a lottare fino in fondo.",
        "avere l'acqua alla gola": "Essere in grave difficoltà, soprattutto per mancanza di tempo o di denaro.",
        "volere la botte piena e la moglie ubriaca": "Voler ottenere due vantaggi che si escludono a vicenda.",
        "can che abbaia non morde": "Chi minaccia molto a parole di solito non passa ai fatti.",
        "in bocca al lupo": "Augurio di buona fortuna prima di una prova; si risponde «crepi» (o «viva il lupo»).",
        "piove sul bagnato": "Le disgrazie (o le fortune) capitano proprio a chi ne ha già avute.",
        "prendere due piccioni con una fava": "Ottenere due risultati con un'unica azione.",
        "rompere il ghiaccio": "Superare l'imbarazzo iniziale e avviare una conversazione o un rapporto.",
        "essere al verde": "Non avere più soldi.",
        "costare un occhio della testa": "Costare moltissimo.",
        "avere le mani in pasta": "Essere coinvolti in un affare o conoscere bene un ambiente, spesso con una certa influenza.",
        "fare orecchie da mercante": "Fingere di non sentire o di non capire per non dover rispondere o agire.",
        "tagliare la testa al toro": "Prendere una decisione netta per chiudere definitivamente una questione.",
        "menare il can per l'aia": "Tirarla per le lunghe, evitando di arrivare al punto.",
        "avere la coda di paglia": "Sentirsi in colpa e reagire in modo sospettoso o permaloso.",
        "non avere peli sulla lingua": "Dire apertamente ciò che si pensa, senza timori né riguardi.",
        "cadere dalle nuvole": "Essere sorpresi da qualcosa di cui non si sapeva nulla.",
        "avere un diavolo per capello": "Essere molto arrabbiati o nervosi.",
        "prendere lucciole per lanterne": "Fraintendere, scambiare una cosa per un'altra.",
        "gettare la spugna": "Arrendersi, rinunciare a continuare.",
        "salvare capra e cavoli": "Risolvere una situazione salvaguardando due interessi opposti.",
        "break the ice": "To make people feel relaxed at the start of a conversation or meeting.",
        "piece of cake": "Something very easy to do.",
        "under the weather": "Feeling slightly ill.",
        "spill the beans": "To reveal a secret.",
        "bite the bullet": "To force yourself to do something unpleasant that can't be avoided.",
        "hit the nail on the head": "To describe exactly what is causing a situation or problem.",
        "cost an arm and a leg": "To be very expensive.",
        "let the cat out of the bag": "To reveal a secret by mistake.",
        "the ball is in your court": "It's your turn to take action or make a decision.",
    ]

    /// The distinctive part of a phrase: leading verbs in the infinitive, negations and articles removed
    /// ("avere il coltello fra i denti" → "coltello fra i denti"), so "tenere/avere il coltello…" and
    /// "col coltello…" all meet on the same words.
    static func phraseCore(_ phrase: String) -> String {
        let droppable: Set<String> = ["non", "il", "lo", "la", "i", "gli", "le", "l", "un", "una", "uno", "col", "con", "coi",
                                      "to", "the", "a", "an", "ha", "hai", "ho", "hanno", "avere", "essere", "tenere", "fare"]
        var words = phrase.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .split(whereSeparator: { !$0.isLetter && $0 != "'" })
            .flatMap { w -> [String] in
                // "l'acqua" → "l", "acqua"
                let parts = w.split(separator: "'").map(String.init)
                return parts.count == 2 && parts[0].count <= 2 ? parts : [String(w)]
            }
        while let first = words.first, words.count > 1,
              droppable.contains(first) || (first.count >= 5 && ["are", "ere", "ire"].contains(where: { first.hasSuffix($0) })) {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }

    /// Meaning of a known idiom contained in `query` (conjugated forms included: "ha il coltello dalla parte del manico").
    static func idiomMeaning(_ query: String) -> String? {
        let q = phraseCore(query)
        guard q.split(separator: " ").count >= 1 else { return nil }
        for (phrase, meaning) in idioms {
            let core = phraseCore(phrase)
            if core.contains(" ") {
                if (" " + q + " ").contains(" " + core + " ") { return meaning }
            } else if q == core, let verb = phrase.split(separator: " ").first,
                      query.lowercased().split(separator: " ").contains(verb) {
                // One-word core ("rompere il ghiaccio" → "ghiaccio"): the verb must be there too, or "ghiaccio" alone would match.
                return meaning
            }
        }
        return nil
    }

    /// True when `text` mentions `key` or a word sharing its stem ("palestina" → "palestinese", "palestinesi").
    static func mentions(_ text: String, _ key: String) -> Bool {
        let stem = key.count >= 7 ? String(key.prefix(key.count - 2)) : key
        return text.contains(stem)
    }

    /// The sentence of `text` that contains `core` ("…coi denti. Col coltello fra i denti - Con grande tenacia. …").
    static func focusedSentence(_ text: String, on core: String) -> String? {
        guard !core.isEmpty, let r = text.range(of: core, options: [.caseInsensitive, .diacriticInsensitive]) else { return nil }
        let head = text[..<r.lowerBound]
        let start = [". ", "? ", "! ", ") ", "» "].compactMap { head.range(of: $0, options: .backwards)?.upperBound }.max() ?? text.startIndex
        let tail = text[r.upperBound...]
        let end = [". ", "? ", "! ", " [", "..."].compactMap { tail.range(of: $0)?.lowerBound }.min() ?? text.endIndex
        let out = text[start..<end].trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "[]…")))
        return out.isEmpty ? nil : (out.hasSuffix(".") ? out : out + ".")
    }

    /// A real sentence using the idiom: not a fragment, a bibliography line or a book title ("Henri Barbusse, Il coltello fra i denti, Casa ed.").
    static func isUsageExample(_ s: String, core: String) -> Bool {
        guard s.count >= 25, s.count <= 240, s.first?.isUppercase == true else { return false }
        let words = s.split(separator: " ")
        let capitalized = words.dropFirst().filter { $0.first?.isUppercase == true }.count
        if Double(capitalized) / Double(max(1, words.count - 1)) > 0.3 { return false }
        if let r = s.range(of: core, options: .caseInsensitive), r.lowerBound > s.startIndex {
            let before = s[..<r.lowerBound].split(separator: " ").last.map(String.init) ?? ""
            if before.first?.isUppercase == true, s[..<r.lowerBound].count > before.count + 1 { return false }   // mid-sentence title
        }
        return true
    }

    /// Encyclopedia text without maintenance banners, disambiguation notes and emptied parentheses
    /// ("(in arabo …?, , nel dialetto locale )").
    static func cleanEncyclopedia(_ text: String) -> String {
        let banners = ["disambiguazione", "rimanda qui", "se stai cercando", "questa voce", "prospettiva storica",
                       "may refer to", "redirects here", "this article"]
        let noParens = text.replacingOccurrences(of: "\\s*\\([^()]*\\)", with: "", options: .regularExpression)
        return noParens
            .replacingOccurrences(of: "\n", with: " ")
            .components(separatedBy: ". ")
            .filter { s in !banners.contains { s.lowercased().contains($0) } }
            .joined(separator: ". ")
            .replacingOccurrences(of: "\\s+([,.])", with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func search(rawQuery: String,
                       answerWith: ((_ instruction: String, @escaping (String?) -> Void) -> Void)? = nil,
                       completion: @escaping (Result<ResultCard, Error>) -> Void) {
        let query = String(cleanQuery(rawQuery).prefix(maxQueryLength))
        let terms = normalizedSearchQuery(query)
        // Sources and summary follow the language of the query, not the app UI ("avere il coltello dalla parte del
        // manico" with the app in English is still looked up on the Italian Wiktionary/Wikipedia/News).
        let lang = queryLanguage(terms)
        let summaryLang = summaryLanguage(for: terms)
        let meta = languageMeta[lang] ?? languageMeta["en"]!
        let summaryMeta = languageMeta[summaryLang] ?? meta
        let altLang = lang == "en" ? "it" : "en"
        guard !terms.isEmpty, let q = terms.addingPercentEncoding(withAllowedCharacters: queryAllowed) else {
            completion(.failure(URLError(.badURL))); return
        }
        let isQA = isQuestionOrNews(rawQuery) || isQuestionOrNews(terms)
        let keys = contentWords(in: terms)
        let wordCount = terms.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).count
        let isIdiom = isIdiomQuery(terms, isQA: isQA)
        let core = phraseCore(terms)
        let keyTerms = isQA && !keys.isEmpty ? keys.joined(separator: " ") : terms
        let kq = keyTerms.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? q
        let coreQ = ("\"" + core + "\"").addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? q
        let dictionaryMeaning = isIdiom || wordCount >= 2 ? idiomMeaning(terms) : nil

        let session = lookupSession
        let group = DispatchGroup()
        let lock = NSLock()
        var ddgInstant: (text: String, url: URL)?
        var rawNews: [SourceItem] = []
        var wikiCandidates: [(title: String, text: String, url: URL)] = []
        var wiktCandidates: [(title: String, text: String, url: URL)] = []
        var fallbackWikiCandidates: [(title: String, text: String, url: URL)] = []
        var wikiSnippets: [WebSnippet] = []
        var wiktSnippets: [WebSnippet] = []
        var quoteSnippets: [WebSnippet] = []

        func fetch(_ urlString: String, timeout: TimeInterval = 6, _ handle: @escaping (Data?) -> Void) {
            guard let url = URL(string: urlString) else { return }
            group.enter()
            var req = URLRequest(url: url, timeoutInterval: timeout)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue(meta.accept, forHTTPHeaderField: "Accept-Language")
            session.dataTask(with: req) { data, _, _ in
                lock.lock(); handle(data); lock.unlock()
                group.leave()
            }.resume()
        }
        func mediaWiki(_ host: String, _ params: String) -> String { "https://\(host)/w/api.php?\(params)&format=json" }

        // 1. DuckDuckGo Instant Answer API (official JSON endpoint).
        fetch("https://api.duckduckgo.com/?q=\(q)&format=json&no_html=1&skip_disambig=1", timeout: 5) { data in
            if let data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let abstract = (json["AbstractText"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !abstract.isEmpty,
               let link = (json["AbstractURL"] as? String).flatMap(URL.init(string:)), isWebLink(link) {
                ddgInstant = (abstract, link)
            }
        }
        // 2. Wiktionary + Wikiquote in the query's language.
        if !isQA {
            fetch(mediaWiki("\(lang).wiktionary.org", "action=query&generator=search&gsrsearch=\(q)&gsrlimit=2&prop=extracts|info&inprop=url&explaintext=1&exsentences=4&redirects=1")) {
                wiktCandidates = parseMediaWikiAll(data: $0)
            }
            fetch(mediaWiki("\(lang).wiktionary.org", "action=query&list=search&srsearch=\(isIdiom ? coreQ : q)&srlimit=3&srprop=snippet")) {
                wiktSnippets = parseMediaWikiSearch(data: $0, host: "\(lang).wiktionary.org")
            }
            if isIdiom {
                fetch(mediaWiki("\(lang).wikiquote.org", "action=query&list=search&srsearch=\(coreQ)&srlimit=4&srprop=snippet")) {
                    quoteSnippets = parseMediaWikiSearch(data: $0, host: "\(lang).wikiquote.org")
                }
            }
        }
        // 3. Wikipedia in the query's language + fallback language (multiple candidates to skip bad hits/disambig).
        fetch(mediaWiki("\(lang).wikipedia.org", "action=query&generator=search&gsrsearch=\(kq)&gsrlimit=3&prop=extracts|info&inprop=url&exintro=1&explaintext=1&exsentences=4&redirects=1")) {
            wikiCandidates = parseMediaWikiAll(data: $0)
        }
        fetch(mediaWiki("\(lang).wikipedia.org", "action=query&list=search&srsearch=\(isIdiom ? coreQ : kq)&srlimit=3&srprop=snippet")) {
            wikiSnippets = parseMediaWikiSearch(data: $0, host: "\(lang).wikipedia.org")
        }
        fetch(mediaWiki("\(altLang).wikipedia.org", "action=query&generator=search&gsrsearch=\(kq)&gsrlimit=3&prop=extracts|info&inprop=url&exintro=1&explaintext=1&exsentences=3&redirects=1")) {
            fallbackWikiCandidates = parseMediaWikiAll(data: $0)
        }
        // 4. Google News RSS in the query's language (skipped for idioms).
        if !isIdiom {
            fetch("https://news.google.com/rss/search?q=\(kq)&hl=\(meta.newsHL)&gl=\(meta.newsGL)&ceid=\(meta.newsCEID)") { data in
                if let xml = data.flatMap({ String(data: $0, encoding: .utf8) }) { rawNews = parseRSS(xml) }
            }
        }

        group.notify(queue: .main) {
            let termsLower = terms.lowercased()
            let news = rawNews.filter { isRelevantNewsItem(title: $0.title, forQuery: terms) }
            // An idiom must appear as such (its core words, in order); otherwise the usual relevance rules apply.
            func aboutQuery(title: String, text: String) -> Bool {
                if isIdiom { return text.lowercased().contains(core) || title.lowercased().contains(core) }
                return isRelevantWikiExtract(title: title, text: text, forQuery: terms)
            }
            let validWiki = (wikiCandidates + fallbackWikiCandidates).first { aboutQuery(title: $0.title, text: $0.text) }
            // A Wiktionary page counts as the answer only if it is about the phrase itself (not the "manico" entry).
            let validWiktionary = wiktCandidates.first { w in
                wordCount <= 2 || w.title.lowercased() == termsLower || w.text.lowercased().contains(core)
            }
            let relevantWikiSnippets = wikiSnippets.filter { aboutQuery(title: $0.title, text: $0.snippet) }
            let relevantWiktSnippets = wiktSnippets.filter { wordCount <= 2 || $0.snippet.lowercased().contains(core) }
            let examples = quoteSnippets.compactMap { s -> (String, WebSnippet)? in
                guard let f = focusedSentence(s.snippet, on: core), isUsageExample(f, core: core) else { return nil }
                return (f, s)
            }
            let bestEncyclopedia = validWiktionary ?? validWiki ?? ddgInstant.map { ("", $0.text, $0.url) }

            // Clickable sources.
            var sources: [SourceItem] = []
            var seen = Set<String>()
            func addSource(_ item: SourceItem) {
                let key = item.url.absoluteString.lowercased()
                guard !seen.contains(key), sources.count < 5 else { return }
                seen.insert(key)
                sources.append(item)
            }
            if let w = validWiktionary { addSource(SourceItem(title: "Wiktionary", source: "Wiktionary", url: w.url)) }
            for s in relevantWiktSnippets.prefix(1) { addSource(SourceItem(title: "Wiktionary · \(s.title)", source: "Wiktionary", url: s.url)) }
            for (_, s) in examples.prefix(1) { addSource(SourceItem(title: "Wikiquote · \(s.title)", source: "Wikiquote", url: s.url)) }
            if let v = validWiki { addSource(SourceItem(title: "Wikipedia", source: "Wikipedia", url: v.url)) }
            if !isIdiom {
                for s in relevantWikiSnippets.prefix(2) { addSource(SourceItem(title: "Wikipedia · \(s.title)", source: "Wikipedia", url: s.url)) }
            }
            if let d = ddgInstant { addSource(SourceItem(title: "DuckDuckGo", source: "DuckDuckGo", url: d.url)) }
            for n in news.prefix(3) { addSource(n) }

            // Key points: news for questions, usage examples for idioms, else encyclopedia sentences or snippets.
            var bullets: [String] = []
            var bulletTitle = L("Key points", "Punti chiave")
            if isQA && !news.isEmpty {
                bullets = Array(news.prefix(4).map(\.title))
                bulletTitle = L("Latest news & highlights", "Ultime notizie e punti chiave")
            } else if isIdiom {
                var seenLines = Set<String>()
                bullets = examples.map(\.0).filter { seenLines.insert($0.lowercased()).inserted }.prefix(3).map { "«\($0)»" }
                bulletTitle = L("Usage examples", "Esempi d'uso")
            } else if let enc = bestEncyclopedia {
                let sentences = cleanEncyclopedia(enc.text)
                    .components(separatedBy: ". ")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { $0.count > 14 }
                bullets = Array(sentences.dropFirst(2).prefix(3)).map { $0.hasSuffix(".") ? $0 : $0 + "." }
            }
            if bullets.isEmpty, !isIdiom {
                bullets = relevantWikiSnippets.prefix(3).map { "\($0.title) — \(cleanEncyclopedia($0.snippet))" }
            }

            // Best answer without the model, strongest first.
            let fallbackSummary: String? = {
                if let d = dictionaryMeaning { return d }
                if let w = validWiktionary { return firstTwoSentences(of: cleanEncyclopedia(w.text)) }
                if isIdiom {
                    // "Col coltello fra i denti - Con grande tenacia." inside a list of idioms.
                    for s in relevantWikiSnippets + relevantWiktSnippets {
                        if let f = focusedSentence(s.snippet, on: core), f.contains(" - ") || f.contains(": ") {
                            addSource(SourceItem(title: s.source, source: s.source.contains("wikipedia") ? "Wikipedia" : "Wiktionary", url: s.url))
                            return f
                        }
                    }
                    return nil
                }
                if let v = validWiki { return firstTwoSentences(of: cleanEncyclopedia(v.text)) }
                if let d = ddgInstant { return firstTwoSentences(of: d.text) }
                if let s = relevantWikiSnippets.first(where: { $0.snippet.count >= 30 }) { return cleanEncyclopedia(s.snippet) }
                return news.first?.title
            }()

            // Rich multi-source context so the model can write a fast, accurate summary ("sunto veloce").
            var contextPieces: [String] = []
            if let w = validWiktionary { contextPieces.append("[Wiktionary] \(cleanEncyclopedia(w.text).prefix(450))") }
            for s in relevantWiktSnippets.prefix(2) { contextPieces.append("[Wiktionary · \(s.title)] \(s.snippet)") }
            for (e, s) in examples.prefix(3) { contextPieces.append("[Wikiquote · \(s.title)] \(e)") }
            if let v = validWiki { contextPieces.append("[Wikipedia] \(cleanEncyclopedia(v.text).prefix(450))") }
            for s in relevantWikiSnippets.prefix(3) { contextPieces.append("[Wikipedia · \(s.title)] \(cleanEncyclopedia(s.snippet))") }
            if let d = ddgInstant { contextPieces.append("[DuckDuckGo] \(d.text.prefix(400))") }
            for n in news.prefix(4) { contextPieces.append("[News - \(n.source)] \(n.title)") }
            let combinedContext = contextPieces.joined(separator: "\n")

            func card(_ summary: String, aiOnly: Bool = false) -> ResultCard {
                var finalSources = sources
                if finalSources.isEmpty, let searchURL = URL(string: "https://duckduckgo.com/?q=\(q)") {
                    finalSources.append(SourceItem(title: "DuckDuckGo", source: "DuckDuckGo", url: searchURL))
                }
                // An answer no online source backs is labelled as such, without sounding like an error.
                return ResultCard(query: terms, isDefinition: !isQA, summary: summary,
                                  bullets: aiOnly ? [L("Explained by the AI model: no online source covers it directly.",
                                                       "Spiegazione del modello IA: nessuna fonte online la tratta direttamente.")] : bullets,
                                  bulletTitle: aiOnly ? L("Note", "Nota") : bulletTitle, sources: finalSources)
            }

            // A known idiom: the exact meaning, instantly — no model needed.
            if let d = dictionaryMeaning {
                completion(.success(card(d)))
                return
            }

            let prompt = combinedContext.isEmpty
                ? """
                  Answer clearly and directly in \(summaryMeta.name) (maximum 2 sentences) about “\(terms)”. If it is an idiom, explain its figurative meaning (not a literal translation); if it is a question, answer it directly. Write ONLY in \(summaryMeta.name).

                  Summary in \(summaryMeta.name):
                  """
                : """
                  Use the following search results to provide a fast, clear and direct summary in \(summaryMeta.name) (maximum 2 sentences) about “\(terms)”. If it is an idiom, explain its figurative meaning; if it is a question or news topic, answer it directly. Write ONLY in \(summaryMeta.name):
                  \(combinedContext.prefix(1100))

                  Summary in \(summaryMeta.name):
                  """

            guard let answerWith else {
                if let s = fallbackSummary { completion(.success(card(s))) } else { completion(.failure(URLError(.cannotFindHost))) }
                return
            }
            // Even with sparse or no web data, the model answers (explains the idiom, answers the question):
            // never a dead-end "Nothing found".
            answerWith(prompt) { aiText in DispatchQueue.main.async {
                let cleanAI = cleanAISummary(aiText) ?? ""
                let dom = Spelling.dominantLanguageCode(of: cleanAI)
                let rightLanguage = cleanAI.split(separator: " ").count < 6 || dom.isEmpty || dom == summaryLang || dom == lang
                if cleanAI.count >= 8, rightLanguage {
                    completion(.success(card(cleanAI, aiOnly: sources.isEmpty && bullets.isEmpty)))
                } else if let s = fallbackSummary {
                    completion(.success(card(s)))
                } else if let firstSnippet = relevantWikiSnippets.first?.snippet, !firstSnippet.isEmpty {
                    completion(.success(card(cleanEncyclopedia(firstSnippet))))
                } else if let firstNews = news.first?.title, !firstNews.isEmpty {
                    completion(.success(card(firstNews)))
                } else {
                    completion(.failure(URLError(.cannotFindHost)))
                }
            } }
        }
    }

    /// Full-text search hits (`list=search&srprop=snippet`): the exact passage where the words appear, even deep
    /// inside an entry (idioms listed under "manico", events inside a long article).
    static func parseMediaWikiSearch(data: Data?, host: String) -> [WebSnippet] {
        guard let data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = json["query"] as? [String: Any],
              let hits = query["search"] as? [[String: Any]] else { return [] }
        return hits.compactMap { hit in
            guard let title = hit["title"] as? String,
                  let enc = title.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
                  let url = URL(string: "https://\(host)/wiki/\(enc)") else { return nil }
            let snippet = stripHTML((hit["snippet"] as? String) ?? "")
            return WebSnippet(title: title, snippet: snippet, source: host, url: url)
        }
    }

    private static func firstTwoSentences(of text: String) -> String {
        let sentences = text
            .replacingOccurrences(of: "\n", with: " ")
            .components(separatedBy: ". ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count > 10 }
        guard !sentences.isEmpty else { return text }
        let joined = sentences.prefix(2).joined(separator: ". ")
        return joined.hasSuffix(".") ? joined : joined + "."
    }

    static func isRelevantWikiExtract(title: String, text: String, forQuery query: String) -> Bool {
        let qLower = query.lowercased()
        let titleLower = title.lowercased()
        let textLower = text.lowercased()
        // Reject obvious false-positive album/song/film pages when searching a common word or idiom.
        let words = qLower.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.count == 1 {
            let musicFilmCues = ["album discografico", "singolo del", "brano musicale", "studio album by", "is a song by", "è un film del"]
            if musicFilmCues.contains(where: { textLower.contains($0) }) { return false }
        }
        if titleLower == qLower || textLower.contains(qLower) { return true }
        let keys = contentWords(in: query)
        guard !keys.isEmpty else { return true }
        let matched = keys.filter { mentions(titleLower, $0) || mentions(textLower, $0) }.count
        // Questions: the key subject is enough ("palestina"). Phrases/idioms: nearly all key words.
        if isQuestionOrNews(query) { return matched >= 1 }
        return matched >= (keys.count >= 3 ? keys.count - 1 : keys.count)
    }

    /// Only plain web pages may be opened from a result card (no file:, custom app schemes, javascript:…).
    static func isWebLink(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }

    /// Longest text sent to search engines: a selection or OCR'd area can be a whole page of private text.
    static let maxQueryLength = 300

    private static func stripHTML(_ s: String) -> String {
        let noTags = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return decode(noTags).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    private static func parseMediaWikiAll(data: Data?) -> [(title: String, text: String, url: URL)] {
        guard let data,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let query = json["query"] as? [String: Any],
              let pages = query["pages"] as? [String: Any] else { return [] }
        let disambigCues = ["può riferirsi a", "may refer to", "can refer to", "disambiguation", "disambiguazione"]
        return pages.values
            .compactMap { $0 as? [String: Any] }
            .filter { $0["missing"] == nil }
            .sorted { (($0["index"] as? Int) ?? 999) < (($1["index"] as? Int) ?? 999) }
            .compactMap { page -> (title: String, text: String, url: URL)? in
                guard let raw = page["extract"] as? String else { return nil }
                let title = (page["title"] as? String) ?? ""
                let cleaned = raw
                    .components(separatedBy: "\n")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && !$0.hasPrefix("==") && $0.count > 4 }
                    .joined(separator: " ")
                let low = cleaned.lowercased()
                guard !cleaned.isEmpty,
                      !disambigCues.contains(where: { low.prefix(160).contains($0) }),
                      let link = (page["fullurl"] as? String).flatMap(URL.init(string:)), isWebLink(link) else { return nil }
                return (title, cleaned, link)
            }
    }

    private static func parseMediaWiki(data: Data?) -> (title: String, text: String, url: URL)? {
        parseMediaWikiAll(data: data).first
    }

    /// Items of a Google News RSS feed ("Headline - Source").
    static func parseRSS(_ xml: String) -> [SourceItem] {
        func tag(_ name: String, in s: String) -> String? {
            guard let open = s.range(of: "<\(name)"), let start = s[open.upperBound...].firstIndex(of: ">"),
                  let close = s.range(of: "</\(name)>", range: start..<s.endIndex) else { return nil }
            return decode(String(s[s.index(after: start)..<close.lowerBound]))
        }
        return xml.components(separatedBy: "<item>").dropFirst().prefix(8).compactMap { item in
            guard let title = tag("title", in: item), let url = tag("link", in: item).flatMap(URL.init(string:)),
                  isWebLink(url) else { return nil }
            let source = tag("source", in: item) ?? url.host ?? ""
            let clean = title.hasSuffix(" - \(source)") ? String(title.dropLast(source.count + 3)) : title
            return SourceItem(title: clean, source: source, url: url)
        }
    }

    private static func decode(_ s: String) -> String {
        var out = s.replacingOccurrences(of: "<![CDATA[", with: "").replacingOccurrences(of: "]]>", with: "")
        for (k, v) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&#039;", "'"), ("&#x27;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " ")] {
            out = out.replacingOccurrences(of: k, with: v)
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
