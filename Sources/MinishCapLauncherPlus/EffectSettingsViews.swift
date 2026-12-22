import MinishCapLauncherPlusKit
import ShaderKit
import ShaderKitUI
import LauncherKitUI
import SwiftUI

/// S-047: the Effects tab.
struct EffectsSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsGamePicker()
        if let profile = model.currentProfile {
            ProfileEffectSection(profile: profile)
        } else {
            NotInstalledSection()
        }
    }
}

/// The profile's ShaderKit effect, read from and saved to its effect.ini. The picker, the live preview on
/// ShaderKit's test scene, the sliders and Restore Defaults are ShaderKitUI's `EffectSettingsSection`.
struct ProfileEffectSection: View {
    let profile: Profile
    @Environment(AppModel.self) private var model
    @State private var settings = EffectSettings()
    @State private var loadedFor: UUID?
    @State private var saveError: String?

    var body: some View {
        EffectSettingsSection(effectID: $settings.effectID, values: $settings.values,
                              style: EffectSettingsStyle(cornerRadius: Radius.control, spacing: Space.sm)) {
            if !BuildRecipe.hasMetalEffects(version: profile.gameVersion) {
                Text("This build can't show effects yet. Rebuild the game from its page; saves and settings stay.")
            } else if settings.effectID == "handheld-colors" {
                // Screen colors imitates the same screens, so the two would stack.
                Text("Keep Display › Screen colors on Original game colors with this effect, or colors can be muted twice. An effect replaces Display › Scaling; scanlines still apply. The preview uses a made-up scene.")
            } else {
                Text("An effect replaces Display › Scaling; screen colors and scanlines still apply. The preview uses a made-up scene.")
            }
        }
        .disabled(model.isPlaying)
        .task(id: LoadKey(profile: profile.uuid, playing: model.isPlaying)) { load() }
        .onChange(of: settings) { old, new in
            guard loadedFor == profile.uuid, old != new else { return }
            do {
                try new.write(game: profile.gameFolder)
                saveError = nil
            } catch {
                saveError = error.localizedDescription
            }
        }
        SettingsErrorSection(saveError)
    }

    private func load() {
        loadedFor = nil
        settings = EffectSettings.read(game: profile.gameFolder)
        saveError = nil
        loadedFor = profile.uuid
    }
}
