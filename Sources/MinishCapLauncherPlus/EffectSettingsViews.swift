import MinishCapLauncherPlusKit
import ShaderKit
import SwiftUI

/// S-047: the Effects tab.
struct EffectsSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsGamePicker()
        if let profile = model.currentProfile {
            EffectSettingsSection(profile: profile)
        } else {
            NotInstalledSection()
        }
    }
}

/// A ShaderKit effect over the game's picture, with a live preview on our own test scene.
struct EffectSettingsSection: View {
    let profile: Profile
    @Environment(AppModel.self) private var model
    @State private var settings = EffectSettings()
    @State private var loadedFor: UUID?
    @State private var saveError: String?

    var body: some View {
        Section {
            Picker("Effect", selection: $settings.effectID) {
                Text("None").tag(String?.none)
                ForEach(EffectCatalog.all) { effect in
                    Text(verbatim: effect.name.local).tag(Optional(effect.id))
                }
            }
            if let effect = settings.effect {
                EffectPreview(effect: effect, values: settings.values(for: effect))
                Text(verbatim: effect.summary.local)
                    .foregroundStyle(.secondary)
                ForEach(effect.parameters) { parameter in
                    ParameterSlider(parameter: parameter, value: binding(parameter, of: effect))
                }
                HStack {
                    Spacer()
                    Button("Restore Defaults") { settings.restoreDefaults(of: effect) }
                        .disabled(effect.parameters.allSatisfy { settings.values["\(effect.id).\($0.id)"] == nil })
                }
            }
        } footer: {
            if !BuildRecipe.hasMetalEffects(version: profile.gameVersion) {
                Text("This build can't show effects yet. Rebuild the game from its page; saves and settings stay.")
            } else {
                Text("An effect replaces Display › Scaling; screen colours and scanlines still apply. The preview uses a made-up scene.")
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
        SaveErrorSection(message: saveError)
    }

    private func binding(_ parameter: EffectParameter, of effect: Effect) -> Binding<Float> {
        Binding {
            settings.values(for: effect)[parameter.id] ?? parameter.defaultValue
        } set: {
            settings.set($0, for: parameter, of: effect)
        }
    }

    private func load() {
        loadedFor = nil
        settings = EffectSettings.read(game: profile.gameFolder)
        saveError = nil
        loadedFor = profile.uuid
    }
}

/// One parameter: name, slider, value.
private struct ParameterSlider: View {
    let parameter: EffectParameter
    @Binding var value: Float

    var body: some View {
        LabeledContent {
            HStack(spacing: Space.sm) {
                Slider(value: $value, in: parameter.range) { Text(verbatim: parameter.name.local) }
                    .labelsHidden()
                    .accessibilityValue(Text(verbatim: Self.format(value)))
                ZStack(alignment: .trailing) {
                    Text(verbatim: Self.format(parameter.range.upperBound + 0.88)).hidden()
                    Text(verbatim: Self.format(value))
                }
                .monospacedDigit()
                .accessibilityHidden(true)
            }
        } label: {
            Text(verbatim: parameter.name.local)
        }
    }

    static func format(_ value: Float) -> String {
        Double(value).formatted(.number.precision(.fractionLength(2)))
    }
}

/// The effect drawn on ShaderKit's test scene at 3×, the way the game draws it.
struct EffectPreview: View {
    let effect: Effect
    let values: [String: Float]
    @State private var image: CGImage?
    @State private var failure: String?

    private static let renderer = try? EffectRenderer()
    private static let scene = TestPicture.scene()

    var body: some View {
        HStack {
            Spacer()
            Group {
                if let image {
                    Image(decorative: image, scale: 2)
                        .resizable()
                        .interpolation(.none)
                } else {
                    Color.black
                }
            }
            .frame(width: 360, height: 240)
            .clipShape(.rect(cornerRadius: Radius.control))
            .overlay {
                if let failure {
                    Text(verbatim: failure).font(.caption).foregroundStyle(.white).padding(Space.sm)
                }
            }
            .accessibilityLabel(Text("Preview of the effect"))
            Spacer()
        }
        .task(id: PreviewKey(effect: effect.id, values: values)) { render() }
    }

    private struct PreviewKey: Hashable {
        let effect: String
        let values: [String: Float]
    }

    private func render() {
        guard let renderer = Self.renderer else {
            failure = String(localized: "This Mac can't draw the preview.")
            return
        }
        do {
            image = try renderer.render(effect, values: effect.values(values), picture: Self.scene, width: 720, height: 480)
            failure = nil
        } catch {
            image = nil
            failure = String(describing: error)
        }
    }
}

extension EffectText {
    /// In the app's language: French when the app shows French.
    var local: String {
        resolved(for: Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en"))
    }
}
