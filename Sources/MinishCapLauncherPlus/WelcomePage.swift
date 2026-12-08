import MinishCapLauncherPlusKit
import SwiftUI
import UniformTypeIdentifiers

/// First run of a game: pick the player's own ROM (S-001, S-040). The build starts from here (S-002).
/// Ported from AM2R Launcher Plus's WelcomePage.
struct WelcomePage: View {
    @Environment(AppModel.self) private var model

    /// .gba, .zip and .7z in the open panel.
    static let romTypes: [UTType] = [UTType(filenameExtension: "gba"), .zip, UTType(filenameExtension: "7z")].compactMap { $0 }

    var body: some View {
        @Bindable var model = model
        LauncherWelcome(title: String(localized: "Play \(model.activeGame.name) on This Mac"),
                        subtitle: String(localized: "Minish Cap Launcher Plus builds \(model.activeGame.port), a native port of \(model.activeGame.name), on this Mac from your own ROM."),
                        announcement: title,
                        back: model.forceWelcome && model.currentProfile != nil ? { model.forceWelcome = false } : nil) {
            RomDropZone(verdict: verdict, isChecking: isChecking, title: title, detail: detail,
                        detailHelp: model.rom?.path,
                        accent: Palette.accent, cornerRadius: Radius.card, padding: Space.xxl,
                        choose: { model.showChooser = true }, drop: { url in Task { await model.choose(url) } },
                        decorate: { AnyView($0.gridProbe("drop-content", area: "drop-zone")) })
                .gridArea("drop-zone", inset: Space.xxl)
        } footer: {
            footer
        }
        .fileImporter(isPresented: $model.showChooser, allowedContentTypes: Self.romTypes) { result in
            if case .success(let url) = result { Task { await model.choose(url) } }
        }
    }

    @ViewBuilder private var footer: some View {
        switch model.welcome {
        case .ready:
            VStack(spacing: Space.sm) {
                Button("Build Game") { model.startInstall() }
                    .disabled(model.install != nil)
                    .help(model.install != nil ? String(localized: "Wait for the other game to finish building.") : "")
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                Button("Choose Another…") { model.showChooser = true }
                    .buttonStyle(.borderless)
            }
        case .failed:
            Button("Choose Another…") { model.showChooser = true }
                .controlSize(.large)
        case .empty, .checking:
            VStack(spacing: Space.md) {
                Button("Choose…") { model.showChooser = true }
                    .controlSize(.large)
                    .disabled(isChecking)
                Text("Your ROM stays where it is and nothing is uploaded. The game reads it every time it starts, so keep it in a folder you won't clean out.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var isChecking: Bool { model.isCheckingROM }

    private var verdict: RomVerdict? {
        switch model.welcome {
        case .ready: .match
        case .failed(let problem, _): problem.game != nil ? .wrongCopy : .wrongGame
        case .empty, .checking: nil
        }
    }

    private var title: String {
        switch model.welcome {
        case .empty: String(localized: "Drop your ROM here, or choose it.")
        case .checking: String(localized: "Checking your ROM…")
        case .failed(let problem, _): problem.message
        case .ready: String(localized: "\(model.activeGame.romName) found")
        }
    }

    private var detail: String? {
        switch model.welcome {
        case .empty: String(localized: ".gba, or a .zip or .7z holding one")
        case .checking(let name), .failed(_, let name): name
        case .ready: model.rom?.name
        }
    }
}
