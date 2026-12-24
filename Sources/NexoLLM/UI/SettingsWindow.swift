import SwiftUI

/// Sidebar destinations of the Settings window.
enum SettingsPane: String, CaseIterable, Identifiable, Hashable {
    case setup, general, models, context, personalization, emoji, shortcuts, battery, apps, tools, statistics, about

    var id: String { rawValue }

    private var meta: (title: String, tagline: String, symbol: String, color: Color) {
        switch self {
        case .setup:
            return (L("Overview", "Panoramica"), L("Permissions and status.", "Permessi e stato."), "lock.shield", Theme.amber)
        case .general:
            return (L("Behavior", "Comportamento"), L("How and when suggestions appear.", "Come e quando compaiono i suggerimenti."),
                    "gearshape", Color(red: 0.45, green: 0.52, blue: 0.68))
        case .models:
            return (L("Models", "Modelli"), L("The model that writes with you.", "Il modello che scrive con te."), "shippingbox", Theme.violet)
        case .context:
            return (L("Awareness", "Contesto"), L("What NexoLLM reads to understand the moment.", "Cosa legge NexoLLM per capire il momento."),
                    "text.viewfinder", Theme.cyan)
        case .personalization:
            return (L("Memory & Style", "Memoria e stile"), L("Your style, your history, your data.", "Il tuo stile, la tua cronologia, i tuoi dati."),
                    "wand.and.stars", Theme.violet)
        case .emoji:
            return ("Emoji", L("Emoji while you type.", "Emoji mentre scrivi."), "face.smiling", Color(red: 1.0, green: 0.78, blue: 0.20))
        case .shortcuts:
            return (L("Hotkeys", "Scorciatoie"), L("Keys to accept, dismiss and control suggestions.", "Tasti per accettare, ignorare e controllare i suggerimenti."),
                    "command", Color(red: 0.96, green: 0.36, blue: 0.70))
        case .battery:
            return (L("Power", "Alimentazione"), L("Lighter behavior when unplugged.", "Comportamento più leggero a batteria."),
                    "battery.100.bolt", Theme.mint)
        case .apps:
            return (L("Per-App Rules", "Regole per app"), L("Settings for individual apps.", "Impostazioni per le singole app."),
                    "slider.horizontal.3", Theme.rose)
        case .tools:
            return (L("Word Tools", "Strumenti testo"), L("Other words and other phrasings, on demand.", "Altre parole e altre formulazioni, su richiesta."),
                    "text.badge.plus", Theme.accent)
        case .statistics:
            return (L("Insights", "Statistiche"), L("What NexoLLM has written for you.", "Quanto ha scritto NexoLLM per te."),
                    "chart.bar.fill", Color(red: 0.16, green: 0.72, blue: 0.78))
        case .about:
            return (L("About", "Informazioni"), L("Version, updates and project information.", "Versione, aggiornamenti e informazioni sul progetto."),
                    "info.circle", Theme.blue)
        }
    }

    var title: String { meta.title }
    var tagline: String { meta.tagline }
    var symbol: String { meta.symbol }
    var color: Color { meta.color }

    var tab: SettingsTab { SettingsTab.allCases.first { $0.panes.contains(self) } ?? .home }
}

/// Top-level sections of the window (top navigation). Each holds one or more panes (sub-tabs).
enum SettingsTab: String, CaseIterable, Identifiable {
    case home, engine, mind, input, apps, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return L("Home", "Home")
        case .engine: return L("Engine", "Motore")
        case .mind: return L("Mind", "Mente")
        case .input: return L("Input", "Input")
        case .apps: return L("Apps", "App")
        case .about: return L("About", "Info")
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .engine: return "cpu.fill"
        case .mind: return "brain.head.profile"
        case .input: return "keyboard.fill"
        case .apps: return "square.grid.2x2.fill"
        case .about: return "sparkle"
        }
    }

    var panes: [SettingsPane] {
        switch self {
        case .home: return [.setup, .statistics]
        case .engine: return [.general, .models, .battery]
        case .mind: return [.context, .personalization]
        case .input: return [.shortcuts, .emoji, .tools]
        case .apps: return [.apps]
        case .about: return [.about]
        }
    }
}

/// A page the window should jump to (menu bar → View, About…). Cleared once the window has shown it.
final class SettingsNavigation: ObservableObject {
    static let shared = SettingsNavigation()
    @Published var request: SettingsPane?
}

/// Coordinates animated language switches with a brief full-window spinner overlay.
final class LanguageTransition: ObservableObject {
    static let shared = LanguageTransition()
    @Published var isSwitching = false

    func switchTo(_ lang: ExampleLanguage) {
        guard Settings.shared.prefs.exampleLanguage != lang, !isSwitching else { return }
        withAnimation(.easeInOut(duration: 0.16)) { isSwitching = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) {
            Settings.shared.prefs.exampleLanguage = lang
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                withAnimation(.easeOut(duration: 0.18)) { self.isSwitching = false }
            }
        }
    }
}

/// Glass language selector: a popover with every interface language.
struct LanguagePickerButton: View {
    var compact: Bool = false
    @ObservedObject private var settings = Settings.shared
    @State private var open = false

    var body: some View {
        Button { open.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: "globe")
                    .font(.system(size: compact ? 11 : 12, weight: .medium))
                Text(compact ? settings.prefs.exampleLanguage.code : settings.prefs.exampleLanguage.label)
                    .font(.system(size: compact ? 11 : 12.5, weight: .medium))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(GlassButtonStyle(capsule: compact))
        .controlSize(compact ? .small : .regular)
        .popover(isPresented: $open, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("APP LANGUAGE", "LINGUA DELL'APP"))
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.top, 4)
                    .padding(.bottom, 2)
                ForEach(ExampleLanguage.allCases) { lang in
                    LanguageRowButton(title: "\(lang.flag)  \(lang.label)",
                                      selected: settings.prefs.exampleLanguage == lang,
                                      badge: nil) {
                        open = false
                        LanguageTransition.shared.switchTo(lang)
                    }
                }
            }
            .padding(8)
            .frame(width: 215)
        }
    }
}

private struct LanguageRowButton: View {
    let title: String
    let selected: Bool
    let badge: String?
    let action: (() -> Void)?
    @State private var hover = false

    var body: some View {
        Button { action?() } label: {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(action == nil ? .tertiary : .primary)
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.accent)
                } else if let badge {
                    Text(badge)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? Theme.accent.opacity(0.14) : (hover && action != nil ? Color.primary.opacity(0.06) : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action == nil)
        .onHover { hover = $0 }
    }
}

/// Full-window animated spinner overlay shown briefly while switching app language.
private struct LanguageLoadingOverlay: View {
    @State private var spin = false

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 12) {
                Circle()
                    .trim(from: 0.15, to: 0.88)
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 30, height: 30)
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .animation(.linear(duration: 0.65).repeatForever(autoreverses: false), value: spin)
                Text(L("Updating language…", "Aggiornamento lingua…"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 18, y: 6)
        }
        .onAppear { spin = true }
        .transition(.opacity)
    }
}

/// Floating circular widget button anchored at the bottom-right of the Settings window that opens Buy Me a Coffee.
private struct FloatingCoffeeWidget: View {
    @State private var hover = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(Brand.coffee)
        } label: {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(hover ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(.primary))
                .frame(width: 40, height: 40)
                .background(
                    Circle()
                        .fill(.regularMaterial)
                        .shadow(color: .black.opacity(hover ? 0.28 : 0.18), radius: hover ? 12 : 8, y: 4)
                )
                .overlay(
                    Circle()
                        .strokeBorder(hover ? Theme.accent.opacity(0.55) : Color.primary.opacity(0.14), lineWidth: 1)
                )
                .scaleEffect(hover ? 1.07 : 1.0)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) { hover = hovering }
        }
        .help(L("Support \(Brand.author) · Buy Me a Coffee (\(Brand.coffeeLabel))",
                "Supporta \(Brand.author) · Offrimi un caffè (\(Brand.coffeeLabel))"))
    }
}

/// Root view of the Settings window (hosted by AppDelegate in an NSWindow).
struct SettingsRootView: View {
    let actions: SettingsActions
    @State private var tab: SettingsTab
    @State private var pane: SettingsPane
    @State private var lastPane: [SettingsTab: SettingsPane] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var modals = ModalCenter.shared
    @ObservedObject private var settings = Settings.shared
    @ObservedObject private var langTransition = LanguageTransition.shared
    @ObservedObject private var stats = Stats.shared
    @ObservedObject private var network = NetworkMonitor.shared

    /// The only motion in the window: a 140 ms ease when switching pages (none with Reduce Motion).
    private var pageAnimation: Animation? { reduceMotion ? nil : .easeOut(duration: 0.14) }

    init(actions: SettingsActions, initial: SettingsPane = .setup) {
        self.actions = actions
        _tab = State(initialValue: initial.tab)
        _pane = State(initialValue: initial)
    }

    var body: some View {
        dashboardBody
        .overlay(alignment: .bottomTrailing) {
            if modals.current == nil {
                FloatingCoffeeWidget()
                    .padding(.trailing, 20)
                    .padding(.bottom, 18)
            }
        }
        .id(settings.prefs.exampleLanguage)   // a new app language redraws every page at once
        .background(AuroraBackground())
        .environment(\.locale, Fmt.locale)   // dates, numbers and charts in the app language
        .tint(Theme.accent)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .blur(radius: modals.current == nil ? 0 : 14)
        .overlay { if let m = modals.current { ModalHost(modal: m, actions: actions) } }
        .overlay { if langTransition.isSwitching { LanguageLoadingOverlay() } }
        .buttonStyle(GlassButtonStyle())
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.82), value: modals.current)
        .onReceive(SettingsNavigation.shared.$request.compactMap { $0 }) { target in
            SettingsNavigation.shared.request = nil
            withAnimation(pageAnimation) {
                lastPane[tab] = pane
                tab = target.tab
                pane = target
                lastPane[target.tab] = target
            }
        }
    }

    /// Always-on Dashboard layout: left command sidebar, adaptive top bar (with traffic-light room & drag strip
    /// when windowed), and a single clean, freely-resizable workspace per page (never clipped or crammed).
    private var dashboardBody: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let showPills = w >= 1220
            let showBadge = w >= 880
            let compactButtons = w < 960
            let sidebarWidth: CGFloat = w >= 1120 ? 228 : 204
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    HStack(spacing: 9) {
                        BrandOrb(size: 19)
                        Text(Brand.name)
                            .font(.system(size: 15, weight: .semibold))
                            .lineLimit(1)
                            .fixedSize()
                        if showBadge {
                            Text(L("DASHBOARD", "DASHBOARD"))
                                .font(.system(size: 9.5, weight: .bold))
                                .tracking(0.8)
                                .foregroundStyle(Theme.accent)
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Theme.accent.opacity(0.14)))
                        }
                    }
                    Spacer(minLength: 12)
                    HStack(spacing: 8) {
                        if showPills {
                            StatusPill(
                                text: L("\(Fmt.number(stats.today.words)) words today", "\(Fmt.number(stats.today.words)) parole oggi"),
                                symbol: "sparkles",
                                color: Theme.accent
                            )
                            StatusPill(
                                text: network.isOnline ? L("Online", "Online") : L("100% Offline", "100% Offline"),
                                symbol: network.isOnline ? "wifi" : "checkmark.shield.fill",
                                color: Theme.mint
                            )
                        }
                        LanguagePickerButton(compact: true)
                            .fixedSize()
                            .help(L("Choose app language", "Scegli la lingua dell'app"))
                        Button { ModalCenter.shared.current = .walkthrough } label: {
                            if compactButtons {
                                Image(systemName: "sparkles").font(.system(size: 11.5, weight: .medium))
                            } else {
                                Label(L("Tour", "Tour"), systemImage: "sparkles").font(.system(size: 11.5, weight: .medium))
                            }
                        }
                        .buttonStyle(GlassButtonStyle(capsule: true))
                        .fixedSize()
                        .help(L("Replay the interactive tour", "Rivedi il tour interattivo"))
                        Button { actions.restartServices() } label: {
                            if compactButtons {
                                Image(systemName: "arrow.clockwise").font(.system(size: 11.5, weight: .medium))
                            } else {
                                Label(L("Restart", "Riavvia"), systemImage: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .medium))
                            }
                        }
                        .buttonStyle(GlassButtonStyle(capsule: true))
                        .fixedSize()
                        .help(L("Restart NexoLLM services (\(settings.prefs.restartShortcut.display))",
                                "Riavvia i servizi di NexoLLM (\(settings.prefs.restartShortcut.display))"))
                        EngineChip()
                            .fixedSize()
                    }
                }
                .padding(.leading, 78)
                .padding(.trailing, 16)
                .frame(width: w, height: 48)
                .background(Color.primary.opacity(0.03))
                .background(WindowDragArea())
                .clipped()
                Divider().opacity(0.5)

                HStack(spacing: 0) {
                    // Left sidebar with compact spacing so all sections fit cleanly
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(SettingsTab.allCases) { sectionTab in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sectionTab.title.uppercased())
                                        .font(.system(size: 9.5, weight: .bold))
                                        .tracking(0.7)
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 10)
                                        .padding(.bottom, 1)
                                    ForEach(sectionTab.panes) { p in
                                        let isSelected = (pane == p)
                                        Button {
                                            withAnimation(pageAnimation) {
                                                lastPane[tab] = pane
                                                tab = sectionTab
                                                pane = p
                                                lastPane[sectionTab] = p
                                            }
                                        } label: {
                                            HStack(spacing: 9) {
                                                Image(systemName: p.symbol)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .foregroundStyle(isSelected ? .white : p.color)
                                                    .frame(width: 22, height: 22)
                                                    .background(
                                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                            .fill(isSelected ? Color.white.opacity(0.2) : p.color.opacity(0.14))
                                                    )
                                                Text(p.title)
                                                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                                    .lineLimit(1)
                                                    .foregroundStyle(isSelected ? .white : .primary)
                                                Spacer(minLength: 4)
                                            }
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5.5)
                                            .background(
                                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                    .fill(isSelected ? Theme.accent : Color.clear)
                                            )
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: max(0, geo.size.height - 49), alignment: .top)
                        .background(WindowDragArea())
                    }
                    .frame(width: sidebarWidth)
                    .background(Color.primary.opacity(0.025))
                    .clipped()

                    Divider().opacity(0.5)

                    // Clean, full-width workspace for the active page (never crammed side-by-side)
                    detail(pane)
                        .environment(\.settingsPane, pane)
                        .id(pane)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .clipped()
                        .transition(.opacity)
                }
                .frame(width: w, height: max(0, geo.size.height - 49))
            }
            .frame(width: w, height: geo.size.height)
        }
    }

    @ViewBuilder
    private func detail(_ pane: SettingsPane) -> some View {
        switch pane {
        case .setup: SetupPane(actions: actions)
        case .general: GeneralPane()
        case .models: ModelsPane()
        case .context: ContextPane(actions: actions)
        case .personalization: PersonalizationPane()
        case .emoji: EmojiPane()
        case .shortcuts: ShortcutsPane()
        case .battery: BatteryPane()
        case .apps: AppSettingsPane()
        case .tools: WordToolsPane()
        case .statistics: StatisticsPane()
        case .about: AboutPane()
        }
    }
}

// MARK: - Brand & status pieces

/// The NexoLLM mark, drawn like the app icon: dark indigo squircle with the slanted cursor nib + sheared ghost matrix.
struct BrandOrb: View {
    var size: CGFloat = 30
    var body: some View {
        Canvas { ctx, sz in
            // Coordinates of the 824 pt icon body (scripts/make-icon.swift, Option A+B), top-left origin.
            let k = sz.width / 824
            let thick: CGFloat = sz.width < 24 ? 1.28 : 1.0
            let tile = Path(roundedRect: CGRect(origin: .zero, size: sz), cornerRadius: 186 * k, style: .continuous)
            ctx.fill(tile, with: .linearGradient(
                Gradient(stops: [
                    .init(color: Color(red: 0.27, green: 0.33, blue: 0.88), location: 0.0),
                    .init(color: Color(red: 0.14, green: 0.17, blue: 0.52), location: 0.58),
                    .init(color: Color(red: 0.09, green: 0.10, blue: 0.28), location: 1.0),
                ]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: sz.height)))
            ctx.stroke(Path(roundedRect: CGRect(origin: .zero, size: sz).insetBy(dx: 0.5, dy: 0.5),
                            cornerRadius: 185 * k, style: .continuous),
                       with: .color(.white.opacity(0.16)), lineWidth: max(0.75, 4 * k))

            var nibCtx = ctx
            nibCtx.translateBy(x: 236 * k, y: 412 * k)
            nibCtx.rotate(by: .degrees(15))
            let nw = 72 * k * thick, nh = 420 * k
            nibCtx.fill(Path(roundedRect: CGRect(x: -nw / 2, y: -nh / 2, width: nw, height: nh), cornerRadius: nw / 2),
                        with: .color(.white))

            let d = 82 * k * thick
            func dot(_ cx: CGFloat, _ cy: CGFloat, _ alpha: Double) {
                let x = cx * k, y = cy * k
                ctx.fill(Path(ellipseIn: CGRect(x: x - d / 2, y: y - d / 2, width: d, height: d)),
                         with: .color(.white.opacity(alpha)))
            }
            for (x, a) in [(405.4, 0.92), (531.4, 0.54), (657.4, 0.25)] as [(CGFloat, Double)] { dot(x, 332, a) }
            for (x, a) in [(362.6, 0.68), (488.6, 0.34)] as [(CGFloat, Double)] { dot(x, 492, a) }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(Brand.name)
    }
}

/// Live engine state, top right.
private struct EngineChip: View {
    @ObservedObject private var status = AppStatus.shared
    @State private var onBattery = Power.onBattery

    private var label: String {
        let s = status.engine
        return Fmt.status(s.range(of: " · ").map { String(s[..<$0.lowerBound]) } ?? s)
    }

    private var color: Color {
        if status.engine.hasPrefix("Sleeping") { return Theme.violet }
        if status.engine.hasPrefix("Error") { return Theme.rose }
        return status.modelReady ? Theme.mint : Theme.amber
    }

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label).font(.system(size: 11, weight: .medium))
            Image(systemName: onBattery ? "battery.75percent" : "powerplug.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.primary.opacity(0.06)))
        .help(Fmt.status(status.engine))
        .onReceive(NotificationCenter.default.publisher(for: Power.changed)) { _ in onBattery = Power.onBattery }
    }
}

/// Lets non-interactive areas (top bar, sidebar spacing, page margins) drag the window without stealing clicks from controls or scrollbars.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
