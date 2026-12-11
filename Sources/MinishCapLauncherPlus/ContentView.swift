import AppKit
import AppShellUpdates
import AppTestKit
import LogKitUI
import MinishCapLauncherPlusKit
import SwiftData
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.sidebar) {
                Section("Games") {
                    ForEach(SidebarItem.games) { item in
                        Label {
                            Text(item.title)
                        } icon: {
                            if let box = item.game.flatMap({ model.gameArt[$0]?.box }) {
                                ArtImage(url: box, maxPixels: 64)
                                    .clipShape(.rect(cornerRadius: 3))  // grid: ok a 16 pt sidebar icon's own rounding
                            } else {
                                Image(systemName: item.symbol)
                            }
                        }
                        .tag(item)
                    }
                }
                Section {
                    ForEach(SidebarItem.others) { item in
                        Label(item.title, systemImage: item.symbol).tag(item)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } detail: {
            Group {
                switch model.sidebar ?? .minishCap {
                case .minishCap: PlayPage(game: .minishCap)
                case .profiles: ProfilesPage()
                case .log: LogPage()
                }
            }
            .id(model.dataFolderMoves)  // pages that hold a path into the data folder start over after a move (S-013)
        }
        .noInitialFocus()
        .modifier(ProfileDialogs())
        .task {
            model.load()
            SeedData.addIfRequested(model: model)
            SelfTest.runIfRequested(model: model)
            Snapshot.runIfRequested(model: model, openSettings: openSettings)
        }
    }
}

/// The sidebar. Snapshot mode walks through every case; rawValue names the PNG.
enum SidebarItem: String, CaseIterable, Identifiable {
    case minishCap = "play"
    case profiles, log

    var id: String { rawValue }

    init(_ game: Game) {
        self = .minishCap
    }

    /// The game whose Play page this is.
    var game: Game? {
        switch self {
        case .minishCap: .minishCap
        case .profiles, .log: nil
        }
    }

    static var games: [SidebarItem] { allCases.filter { $0.game != nil } }
    static var others: [SidebarItem] { allCases.filter { $0.game == nil } }

    var title: String {
        switch self {
        case .minishCap: Game.minishCap.name
        case .profiles: String(localized: "Profiles")
        case .log: String(localized: "Log")
        }
    }

    var symbol: String {
        switch self {
        case .minishCap: "play.fill"
        case .profiles: "square.stack"
        case .log: "doc.text.magnifyingglass"
        }
    }
}

/// A game's Play page: the welcome page until it's built, the build progress while it builds (S-042).
struct PlayPage: View {
    @Environment(AppModel.self) private var model
    let game: Game
    // Read so the page redraws when a profile is added.
    @Query private var profiles: [Profile]

    var body: some View {
        Group {
            if let install = model.install, install.game == game {
                InstallPage(state: install)
            } else if !model.forceWelcome, profiles.contains(where: { $0.game == game }), let profile = model.currentProfile {
                ProfileSummary(profile: profile)
            } else {
                WelcomePage()
            }
        }
        .background {
            if let backdrop = model.gameArt[game]?.backdrop { ArtBackdrop(url: backdrop) }
        }
        .navigationTitle(game.name)
        .toolbar {
            ToolbarItem {
                Button("Check for a New Version", systemImage: "arrow.clockwise") {
                    Task { await model.checkForUpstreamUpdate(force: true) }
                }
                .keyboardShortcut("r", modifiers: .command)
                .help("Look for newer upstream commits of \(game.recipe.title.name) (⌘R)")
                .disabled(model.checkingUpstream || model.install != nil)
            }
        }
    }
}

/// Centred in the window, and scrolls when the window is too short for it, so the page never spills
/// under the title bar (which also blanked the sidebar).
struct ScrollsWhenTall: ViewModifier {
    func body(content: Content) -> some View {
        GeometryReader { proxy in
            ScrollView {
                content.frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// S-031: this profile was built from an older recipe. Rebuild keeps its saves and settings.
struct RebuildBanner: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    @State private var showNotes = false

    /// What the newer recipe brings to this profile.
    private var reason: String {
        if !BuildRecipe.hasMetalEffects(version: profile.gameVersion) {
            String(localized: "Adds picture effects and controller buttons to Settings. Saves and settings stay.")
        } else {
            String(localized: "Saves and settings stay.")
        }
    }

    var body: some View {
        HStack(spacing: Space.md) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.title2)
                .foregroundStyle(Palette.accentText)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("A newer build is ready: \(profile.game.recipe.version)")
                    .font(.headline)
                Text(reason)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Space.lg)
            Button("What's New") { showNotes = true }
            Button("Rebuild") { model.startInstall(rebuilding: profile) }
                .disabled(model.rom(for: profile.game) == nil)
                .help(model.rom(for: profile.game) == nil ? String(localized: "Choose the ROM first") : String(localized: "Build the game again into this profile"))
        }
        .padding(Space.lg)
        .frame(maxWidth: 560)
        .cardBackground(Radius.banner)
        .sheet(isPresented: $showNotes) {
            WhatsNewSheet(
                title: String(localized: "What's New in \(profile.game.name) \(profile.game.recipe.version)"),
                installedVersion: profile.gameVersion,
                versions: [profile.game.recipe.recipeChanges],
                repo: profile.game.recipe.upstream,
                accentText: Palette.accentText,
                onUpdate: (model.rom(for: profile.game) == nil || model.isPlaying || model.install != nil)
                    ? nil
                    : { model.startInstall(rebuilding: profile) }
            )
        }
    }
}

/// A built profile: name, recipe, last played, and Play (S-005).
struct ProfileSummary: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    @State private var showInstalledNotes = false

    var body: some View {
        @Bindable var model = model
        VStack(spacing: Space.xxl) {
            VStack(spacing: Space.sm) {
                if let logo = model.gameArt[profile.game]?.logo {
                    ArtImage(url: logo, maxPixels: 900)
                        .frame(maxWidth: 360, maxHeight: 120)
                        .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
                        .accessibilityLabel(profile.game.name)
                    if profile.name != profile.game.name {
                        Text(profile.name)
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                    }
                } else {
                    Text(profile.name)
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                }
                Text("\(profile.game.port), built \(profile.gameVersion)")
                    .foregroundStyle(.secondary)
            }
            if profile.gameVersion != profile.game.recipe.version && !profile.gameVersion.hasPrefix("upstream-"), !model.isPlaying, model.install == nil {
                RebuildBanner(profile: profile)
            }
            if let upstream = model.upstreamStates[profile.game], model.hasUpstreamUpdate(for: profile), !model.isPlaying, model.install == nil {
                UpstreamUpdateView(profile: profile, upstream: upstream)
            }
            playControls
            VStack(spacing: Space.sm) {
                Text(PlayStats.summary(lastPlayed: profile.lastPlayedAt, playTime: profile.playTime))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                AchievementsRow(game: profile.game)
                if let failure = model.lastGameFailure, failure.profile == profile.uuid, !model.isPlaying {
                    FailureBanner(failure: failure)
                }
                if let failure = model.playFailure, !model.isPlaying {
                    Label(failure.message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                    if failure.needsROM {
                        Button("Choose…") { model.forceWelcome = true; model.showChooser = true }
                    }
                }
                HStack(spacing: Space.lg) {
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([profile.gameFolder]) }
                    Button("What's New") { showInstalledNotes = true }
                        .help("See what changed in this build")
                    if let manual = model.gameArt[profile.game]?.manual {
                        Button("Manual") { NSWorkspace.shared.open(manual) }
                            .help("Open the game's manual from your media folder")
                    }
                }
                .buttonStyle(.borderless)
                .sheet(isPresented: $showInstalledNotes) {
                    let versions: [VersionChanges] = {
                        if profile.gameVersion.hasPrefix("upstream-"), let changes = model.upstreamStates[profile.game]?.changes {
                            return [changes, profile.game.recipe.recipeChanges]
                        }
                        return [profile.game.recipe.recipeChanges]
                    }()
                    WhatsNewSheet(
                        title: String(localized: "What's New in \(profile.game.name) \(profile.gameVersion)"),
                        versions: versions,
                        repo: profile.game.recipe.upstream,
                        accentText: Palette.accentText
                    )
                }
                UpdateCheckStatus(
                    isChecking: model.checkingUpstream,
                    error: model.upstreamCheckError,
                    lastChecked: model.upstreamStates[profile.game]?.checkedAt,
                    updateAvailable: model.hasUpstreamUpdate(for: profile)
                )
            }
        }
        .padding(Space.section)
        .modifier(ScrollsWhenTall())
        .confirmationDialog("Stop the game?", isPresented: $model.confirmStop) {
            Button("Stop", role: .destructive) { model.stopGame() }
            Button("Keep Playing", role: .cancel) {}
        } message: {
            Text("Progress since your last save is lost.")
        }
        .sheet(item: $model.logSheet) { item in
            GameLogSheet(log: item.log, profileName: item.profileName, parser: GameReport.parser)
        }
        .achievementsSheet(model.achievements, appearance: Achievements.appearance, words: Achievements.words)
        .onChange(of: model.lastGameFailure) { _, failure in
            if failure != nil { AccessibilityNotification.Announcement(String(localized: "The game stopped unexpectedly")).post() }
        }
        .onChange(of: model.playFailure) { _, failure in
            if let failure { AccessibilityNotification.Announcement(failure.message).post() }
        }
    }

    @ViewBuilder var playControls: some View {
        if let startedAt = model.playStartedAt {
            VStack(spacing: Space.sm) {
                HStack(spacing: Space.md) {
                    Button("Playing…", systemImage: "gamecontroller.fill") {}
                        .buttonStyle(.borderedProminent)
                        .controlSize(.extraLarge)
                        .disabled(true)
                    Button("Stop") { model.confirmStop = true }
                        .controlSize(.extraLarge)
                        .help("Stop the game (⌘.)")
                }
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    Text(PlayStats.clock(context.date.timeIntervalSince(startedAt)))
                        .font(.title3.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(Text("Playing for \(PlayStats.playTime(context.date.timeIntervalSince(startedAt)))"))
                }
            }
        } else {
            Button("Play", systemImage: "play.fill") { Task { await model.play() } }
                .buttonStyle(.borderedProminent)
                .controlSize(.extraLarge)
                .keyboardShortcut(.defaultAction)
                .help("Start \(profile.game.name) (⌘R)")
        }
    }
}

/// The game quit with an error: inline on the Play page, not an alert (S-007).
struct FailureBanner: View {
    @Environment(AppModel.self) private var model
    let failure: GameFailure

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Label {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("The game stopped unexpectedly")
                        .font(.headline)
                    Text(failure.newCrashFiles.isEmpty
                         ? String(localized: "It quit with code \(failure.status).")
                         : String(localized: "It quit with code \(failure.status) and left a crash report."))
                        .foregroundStyle(.secondary)
                    if let error = model.reportError {
                        Text(error).foregroundStyle(.orange)
                    }
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            }
            HStack(spacing: Space.md) {
                Button("Show Log") { model.showGameLog() }
                    .help("Read what the game wrote before it stopped")
                Button("Report a Problem") { Task { await model.reportProblem() } }
                    .help("Save the log and the game's diagnostics to a zip on your Desktop, without your ROM")
            }
            .padding(.leading, Space.xxl)
        }
        .padding(Space.lg)
        .frame(width: 480, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(.separator, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}

/// "Last played 1 hour ago · 2 hr, 14 min in total". Ported from AM2R Launcher Plus.
enum PlayStats {
    static func summary(lastPlayed: Date?, playTime: Double) -> String {
        guard let lastPlayed else { return String(localized: "Never played") }
        let when = lastPlayed.formatted(.relative(presentation: .named).locale(.app))
        return String(localized: "Last played \(when) · \(Self.playTime(playTime)) in total")
    }

    /// "2 hours ago", or "Never" (the Profiles list).
    static func lastPlayed(_ date: Date?) -> String {
        date.map { $0.formatted(.relative(presentation: .named).locale(.app)) } ?? String(localized: "Never")
    }

    /// "2 hr, 14 min", "less than a minute"
    static func playTime(_ seconds: Double) -> String {
        seconds < 60 ? String(localized: "less than a minute")
            : Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(.app))
    }

    /// "0:12:34" for the running timer.
    static func clock(_ seconds: Double) -> String {
        Duration.seconds(max(0, seconds)).formatted(.time(pattern: .hourMinuteSecond))
    }
}

/// What the launcher did, line by line.
struct LogPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        LogViewer(model: model.logViewer, options: LogViewerOptions(
            emptyTitle: String(localized: "No Activity Yet"),
            emptyMessage: String(localized: "What Minish Cap Launcher Plus does is written here: builds, and each time the game starts or stops.")
        ))
        .navigationTitle("Log")
    }
}

/// Seed mode for snapshots: a chosen ROM (only its path; there is no file), two profiles, and a few log lines.
enum SeedData {
    static func addIfRequested(model: AppModel) {
        guard TestRun.isSeeded() else { return }
        for game in Game.allCases where model.rom(for: game) == nil {
            let url = URL(fileURLWithPath: "/Users/Shared/ROMs/\(game.romName).zip")
            model.context.insert(RomSource(rom: ROMCheck.ROM(url: url, game: game, kind: .zip, member: game.fileName, sha1: game.sha1)))
            try? model.context.save()
        }
        if !model.profiles.contains(where: { $0.game == .minishCap }) {
            let profile = Profile(name: "The Minish Cap", gameVersion: "2026.12.03")
            profile.installedAt = Date(timeIntervalSince1970: 1_795_100_000)
            profile.lastPlayedAt = Date.now.addingTimeInterval(-2 * 3600)
            profile.playTime = 8040
            model.context.insert(profile)
            try? model.context.save()
        }
        if model.profiles.count == 1 {
            let practice = Profile(name: "Practice", gameVersion: "2026.12.03")
            practice.installedAt = Date(timeIntervalSince1970: 1_794_500_000)
            practice.lastPlayedAt = Date.now.addingTimeInterval(-5 * 86400)
            practice.playTime = 1260
            model.context.insert(practice)
            try? model.context.save()
        }
        addPlaceholderArt()
        model.refreshArt()
        let log = model.log
        log.post(.info, "Checked the ROM: The Legend of Zelda: The Minish Cap (USA)", source: "ROM")
        log.post(.info, "Building MinishCapRecomp, recipe 2026.12.03", source: "Build")
        log.post(.debug, "[96/138] Building CXX object CMakeFiles/MinishCapRecomp.dir/generated/recompiled_003.cpp.o", source: "Build")
        log.post(.info, "The Minish Cap 2026.12.03 is ready", source: "Build")
        log.post(.info, "Started the game", source: "Play")
        log.post(.error, "The game ended after 81 s with status 134", source: "Play")
    }

    /// Our own stand-ins for the player's media (S-043) and an emulator save (S-044), in the test data folder.
    /// Snapshots never show the owner's art.
    static func addPlaceholderArt() {
        let root = DataFolder.url.appending(path: "SeedArt/gba", directoryHint: .isDirectory)
        for game in Game.allCases {
            let name = game.releaseNames[0]
            let hue = (NSColor(red: 0.10, green: 0.40, blue: 0.22, alpha: 1), NSColor(red: 0.62, green: 0.70, blue: 0.20, alpha: 1))
            writePNG(size: NSSize(width: 1600, height: 900), to: root.appending(path: "fanart/\(name).png")) { rect in
                NSGradient(starting: hue.0, ending: hue.1)?.draw(in: rect, angle: 30)
                NSColor.white.withAlphaComponent(0.12).setFill()
                for i in 0..<14 { NSBezierPath(ovalIn: NSRect(x: CGFloat(i * 120), y: CGFloat((i * 197) % 700), width: 90, height: 90)).fill() }  // grid: ok drawing placeholder art, not layout
            }
            writePNG(size: NSSize(width: 900, height: 260), to: root.appending(path: "logos/\(name).png")) { rect in
                let text = NSAttributedString(string: "MINISH CAP", attributes: [
                    .font: NSFont.systemFont(ofSize: 120, weight: .black), .foregroundColor: NSColor.white])
                let size = text.size()
                text.draw(at: NSPoint(x: (rect.width - size.width) / 2, y: (rect.height - size.height) / 2))
            }
            writePNG(size: NSSize(width: 300, height: 300), to: root.appending(path: "2dboxes/\(name).png")) { rect in
                NSGradient(starting: hue.1, ending: hue.0)?.draw(in: NSBezierPath(roundedRect: rect.insetBy(dx: 20, dy: 20), xRadius: 30, yRadius: 30), angle: 90)
            }
            let save = DataFolder.url.appending(path: "Emulation/Saves/gba/\(name).srm")
            try? FileManager.default.createDirectory(at: save.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(repeating: 3, count: game.saveSize).write(to: save)
        }
    }

    private static func writePNG(size: NSSize, to url: URL, draw: @escaping (NSRect) -> Void) {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        let image = NSImage(size: size, flipped: false) { rect in draw(rect); return true }
        guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? png.write(to: url)
    }

    /// A short made-up game log in the game's own style, for the log sheet snapshot.
    static func gameLog() -> URL {
        let folder = DataFolder.url.appending(path: "Logs/seed", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "2026-12-02T13-45-37.log")
        try? """
        cpu_backend=static-recompiled
        host_window: renderer=metal flags=0x0000000a vsync=no scaler=nearest
        host_window: open display=0 mode=2560x1440@60Hz
        host_window: controller=Wireless Controller id=0 gyro=unavailable
        [gbarecomp:runtime] present-in-place ON
        host_window: presentation drawable=960x640 output=960x640 window=960x640
        runtime_arm: generated call-return stack overflow at return_pc=0x08000BB2
        self_heal_recompile=DISABLED (build default)

        """.write(to: file, atomically: true, encoding: .utf8)
        return file
    }
}
