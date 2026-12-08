import AppKit
import AppShellUpdates
import MinishCapLauncherPlusKit
import SwiftUI
import UniformTypeIdentifiers

extension DataFolder {
    /// `Backups/<profile id>/`: zipped copies of a profile's saves (S-033).
    static func backups(for profile: UUID) -> URL {
        url.appending(path: "Backups/\(profile.uuidString)", directoryHint: .isDirectory)
    }
}

extension SaveBackup.Failure {
    var message: String {
        switch self {
        case .noSaves: String(localized: "This profile has no saves yet. Play and save once, then back up.")
        case .notABackup: String(localized: "This zip has no game save in it.")
        case .failed(let reason): String(localized: "Unable to finish: \(reason)")
        }
    }
}

/// S-033: back up a profile's saves, restore one, and a backup before each update.
/// Ported from AM2R Launcher Plus.
extension AppModel {
    /// Profile › Back Up Saves (⌘B): opens the Saves sheet and makes a backup there.
    func startBackup(_ profile: Profile) {
        backupsFor = profile
        Task { _ = await backUpSaves(profile) }
    }

    /// Zips the profile's `saves/` into Backups/<id>/. `label` marks automatic ones ("before update to 0.4.11").
    @discardableResult
    func backUpSaves(_ profile: Profile, label: String? = nil) async -> URL? {
        guard !backingUp else { return nil }
        backingUp = true
        defer { backingUp = false }
        backupError = nil
        backupMessage = nil
        let saves = SaveLayout.gba.saves(game: profile.gameFolder), folder = DataFolder.backups(for: profile.uuid), name = profile.name
        let result = await Task.detached(priority: .userInitiated) { () async -> Result<URL, SaveBackup.Failure> in
            do throws(SaveBackup.Failure) { return .success(try await SaveBackup(.gba).backup(saves: saves, into: folder, profileName: name, label: label)) } catch { return .failure(error) }
        }.value
        switch result {
        case .success(let zip):
            log.post(.info, "Backed up the saves of \(name) to \(zip.path)", source: "Backups")
            if label == nil { backupMessage = String(localized: "Backed up as \(zip.deletingPathExtension().lastPathComponent).") }
            return zip
        case .failure(let failure):
            log.post(.error, "Back up \(name): \(failure)", source: "Backups")
            backupError = failure.message
            return nil
        }
    }

    /// Puts a backup back. The current saves are backed up first ("before restore"), so a restore can be undone.
    @discardableResult
    func restoreSaves(_ profile: Profile, from zip: URL) async -> Bool {
        guard game?.profileID != profile.uuid, !backingUp else { return false }
        let saves = SaveLayout.gba.saves(game: profile.gameFolder)
        let hasSaves = ProfileFiles(.gba).hasSaves(game: profile.gameFolder)
        if hasSaves, await backUpSaves(profile, label: String(localized: "before restore")) == nil { return false }
        backingUp = true
        defer { backingUp = false }
        let scoped = zip.startAccessingSecurityScopedResource()
        defer { if scoped { zip.stopAccessingSecurityScopedResource() } }
        let result = await Task.detached(priority: .userInitiated) { () async -> Result<Void, SaveBackup.Failure> in
            do throws(SaveBackup.Failure) { return .success(try await SaveBackup(.gba).restore(zip, into: saves)) } catch { return .failure(error) }
        }.value
        switch result {
        case .success:
            log.post(.info, "Restored the saves of \(profile.name) from \(zip.path)", source: "Backups")
            backupMessage = hasSaves
                ? String(localized: "Restored \(zip.deletingPathExtension().lastPathComponent). The saves from before are in the list, marked “before restore”.")
                : String(localized: "Restored \(zip.deletingPathExtension().lastPathComponent).")
            return true
        case .failure(let failure):
            log.post(.error, "Restore \(profile.name) from \(zip.lastPathComponent): \(failure)", source: "Backups")
            backupError = failure.message
            return false
        }
    }
}

extension SaveImport.Problem {
    @MainActor var message: String {
        switch self {
        case .unreadable: String(localized: "Unable to read this save.")
        case .wrongSize(let size):
            String(localized: "This save is \(size.formatted(.byteCount(style: .file).locale(.app))); a save of The Minish Cap is 8 KB.")
        }
    }
}

/// S-006, S-044: an emulator's save into a profile.
extension AppModel {
    /// The emulator saves found for the profile's game, newest first.
    func emulatorSaves(for profile: Profile) -> [URL] {
        SaveImport.candidates(for: profile.game, rom: rom(for: profile.game)?.url, home: Store.isOverridden ? DataFolder.url : FileManager.default.homeDirectoryForCurrentUser)
    }

    /// Backs up the profile's saves, then puts the emulator's save in place of the game's own.
    @discardableResult
    func importSave(_ profile: Profile, from file: URL) async -> Bool {
        guard game?.profileID != profile.uuid, !backingUp else { return false }
        backupError = nil
        backupMessage = nil
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let data: Data
        do throws(SaveImport.Problem) { data = try SaveImport.read(file, size: profile.game.saveSize) } catch {
            log.post(.warning, "Import save \(file.path): \(error)", source: "Backups")
            backupError = error.message
            return false
        }
        if ProfileFiles(.gba).hasSaves(game: profile.gameFolder), await backUpSaves(profile, label: String(localized: "before import")) == nil { return false }
        do {
            try SaveImport.install(data, as: profile.saveFile)
        } catch {
            log.post(.error, "Import save into \(profile.name): \(error)", source: "Backups")
            backupError = String(localized: "Unable to finish: \(error.localizedDescription)")
            return false
        }
        log.post(.info, "Imported \(file.path) into \(profile.name)", source: "Backups")
        backupMessage = String(localized: "Imported \(file.lastPathComponent). The save from before is in the list, marked “before import”.")
        return true
    }
}

/// The save backups of one profile (S-033), in LauncherKitUI's sheet: back up now, restore one (asks first),
/// restore from a zip.
struct SavesSheet: View {
    @Environment(AppModel.self) private var model
    let profile: Profile
    @State private var emulatorSaves: [URL] = []
    @State private var confirmImport: URL?
    @State private var choosingSave = false

    private var playingThis: Bool { model.game?.profileID == profile.uuid }

    var body: some View {
        SaveBackupsSheet(profileName: profile.name, folder: DataFolder.backups(for: profile.uuid), layout: .gba,
                         isPlaying: playingThis, isBusy: model.backingUp,
                         message: model.backupMessage, error: model.backupError,
                         emptyMessage: String(localized: "Back up this profile's save to keep a copy you can restore."),
                         backUp: { await model.backUpSaves(profile) },
                         restore: { await model.restoreSaves(profile, from: $0) }) {
            Menu("Import Save") {
                if !emulatorSaves.isEmpty {
                    Section("Found on This Mac") {
                        ForEach(emulatorSaves, id: \.self) { save in
                            Button { confirmImport = save } label: {
                                Text(verbatim: "\(save.lastPathComponent) (\(save.deletingLastPathComponent().lastPathComponent))")
                            }
                        }
                    }
                }
                Button("Choose File…") { choosingSave = true }
            }
            .fixedSize()
            .help("Bring a save from mGBA, RetroArch or another emulator into this profile")
            .disabled(playingThis)
        }
        .confirmationDialog("Replace this profile's save?", isPresented: Binding(get: { confirmImport != nil }, set: { if !$0 { confirmImport = nil } })) {
            Button("Replace") {
                if let save = confirmImport { Task { await model.importSave(profile, from: save) } }
            }
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The save of \(profile.name) is replaced by \(confirmImport?.lastPathComponent ?? ""). A backup is made first.")
        }
        .background {
            // A second importer on the same view doesn't open; this one lives on its own.
            Color.clear.fileImporter(isPresented: $choosingSave, allowedContentTypes: SavesSheet.saveTypes) { result in
                if case .success(let url) = result { confirmImport = url }
            }
        }
        .task { emulatorSaves = model.emulatorSaves(for: profile) }
        .onChange(of: model.backingUp) { emulatorSaves = model.emulatorSaves(for: profile) }
    }

    /// .srm and .sav, any type the system gives them.
    static let saveTypes: [UTType] = [UTType(filenameExtension: "srm"), UTType(filenameExtension: "sav")].compactMap { $0 } + [.data]
}
