import AppKit
import ControllerKit
import ControllerKitUI
import MinishCapLauncherPlusKit
import SwiftUI

/// Reloads the settings when the profile changes or a game ends.
struct LoadKey: Equatable {
    var profile: UUID
    var playing: Bool
}

/// The top of each game settings tab: which game's profile they're for (S-042).
struct SettingsGamePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            Picker("Game", selection: $model.activeGame) {
                ForEach(Game.allCases) { game in
                    Text(verbatim: game.name).tag(game)
                }
            }
            if let profile = model.currentProfile {
                LabeledContent("Profile", value: profile.name)
            }
        } footer: {
            if model.isPlaying {
                Text("Quit the game to change these settings.")
            } else if let profile = model.currentProfile {
                Text("Changes apply the next time you play \(profile.name).")
            }
        }
    }
}

/// What a tab shows when the chosen game isn't installed yet.
struct NotInstalledSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Text("Build \(model.activeGame.name) first. Its settings appear here once it's installed.")
                .foregroundStyle(.secondary)
        }
    }
}

/// Saves a profile's settings when they change, and shows why when that fails.
struct SaveErrorSection: View {
    let message: String?

    var body: some View {
        if let message {
            Section {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            }
        }
    }
}

// MARK: Display

/// Settings › Display (S-010): the window, how the picture is scaled, scanlines and the GBA screen's colours.
struct DisplaySettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings = DisplaySettings()
    @State private var loadedFor: UUID?
    @State private var saveError: String?

    var body: some View {
        SettingsGamePicker()
        if let profile = model.currentProfile {
            form
                .task(id: LoadKey(profile: profile.uuid, playing: model.isPlaying)) { load(profile) }
                .onChange(of: settings) { old, new in
                    guard loadedFor == profile.uuid, old != new else { return }
                    save(profile)
                }
        } else {
            NotInstalledSection()
        }
    }

    @ViewBuilder private var form: some View {
        Section {
            Picker("Show", selection: $settings.window) {
                Text("In a window").tag(WindowMode.window)
                Text("Full screen").tag(WindowMode.fullscreen)
            }
            Picker("Window size", selection: $settings.scale) {
                ForEach(DisplaySettings.scaleRange, id: \.self) { scale in
                    Text(verbatim: "\(scale)× (\(240 * scale) × \(160 * scale))").tag(scale)
                }
            }
            .disabled(settings.window != .window)
        } header: {
            Text("Window")
        } footer: {
            Text("While you play, Option-Return switches between a window and full screen.")
        }
        .disabled(model.isPlaying)
        Section {
            Picker("Scaling", selection: $settings.filter) {
                Text("Sharp").tag(ScaleFilter.sharp)
                Text("Pixel-perfect").tag(ScaleFilter.nearest)
                Text("Smooth").tag(ScaleFilter.smooth)
            }
            .help("How the 240 × 160 picture is enlarged")
            Toggle(isOn: $settings.integerScale) {
                Text("Whole multiples only")
                Text("Every pixel the same size, with a border around the picture.")
            }
            Picker("Screen colours", selection: $settings.screen) {
                Text("Original game colours").tag(ScreenModel.raw)
                Text("Game Boy Advance, unlit").tag(ScreenModel.unlit)
                Text("Game Boy Advance SP, front light").tag(ScreenModel.frontlit)
                Text("Game Boy Advance SP, backlight").tag(ScreenModel.backlit)
                Text("Classic emulator look").tag(ScreenModel.classic)
            }
            .help("Show the colours as a real Game Boy Advance screen did")
            Toggle("Scanlines", isOn: $settings.scanlines)
            LabeledContent("Strength") {
                HStack(spacing: Space.sm) {
                    Slider(value: strength, in: 0...100) { Text("Strength") }
                        .labelsHidden()
                        .accessibilityValue(Text(percent(settings.scanlineStrength)))
                    ZStack(alignment: .trailing) {
                        Text(percent(100)).hidden()
                        Text(percent(settings.scanlineStrength))
                    }
                    .monospacedDigit()
                    .accessibilityHidden(true)
                }
            }
            .disabled(!settings.scanlines)
        } header: {
            Text("Picture")
        } footer: {
            Text("Scanlines show when the picture is at least twice its size.")
        }
        .disabled(model.isPlaying)
        SaveErrorSection(message: saveError)
    }

    private var strength: Binding<Double> {
        Binding { Double(settings.scanlineStrength) } set: { settings.scanlineStrength = Int(($0 / 5).rounded()) * 5 }
    }

    private func percent(_ value: Int) -> String { (Double(value) / 100).formatted(.percent) }

    private func load(_ profile: Profile) {
        loadedFor = nil
        settings = DisplaySettings.read(game: profile.gameFolder)
        saveError = nil
        loadedFor = profile.uuid
    }

    private func save(_ profile: Profile) {
        guard !model.isPlaying else { return }
        do {
            try settings.write(game: profile.gameFolder)
            saveError = nil
        } catch {
            saveError = String(localized: "Unable to save the display settings: \(error.localizedDescription)")
            model.log.post(.error, "Unable to save the display settings: \(error.localizedDescription)", source: "Settings")
        }
    }
}

// MARK: Sound

/// Settings › Sound (S-011): the volume and the enhanced mixer.
struct SoundSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings = SoundSettings()
    @State private var loadedFor: UUID?
    @State private var saveError: String?

    var body: some View {
        SettingsGamePicker()
        if let profile = model.currentProfile {
            form
                .task(id: LoadKey(profile: profile.uuid, playing: model.isPlaying)) { load(profile) }
                .onChange(of: settings) { old, new in
                    guard loadedFor == profile.uuid, old != new else { return }
                    save(profile)
                }
        } else {
            NotInstalledSection()
        }
    }

    @ViewBuilder private var form: some View {
        Section {
            LabeledContent("Volume") {
                HStack(spacing: Space.sm) {
                    Slider(value: volume, in: 0...100) {
                        Text("Volume")
                    } minimumValueLabel: {
                        Image(systemName: "speaker.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                    } maximumValueLabel: {
                        Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    .labelsHidden()
                    .accessibilityValue(Text(percent(settings.volume)))
                    ZStack(alignment: .trailing) {
                        Text(percent(100)).hidden()
                        Text(percent(settings.volume))
                    }
                    .monospacedDigit()
                    .accessibilityHidden(true)
                }
            }
            Toggle(isOn: $settings.enhanced) {
                Text("Enhanced sound")
                Text("Mixes the music at a higher quality than the Game Boy Advance could.")
            }
        }
        .disabled(model.isPlaying)
        SaveErrorSection(message: saveError)
    }

    private var volume: Binding<Double> {
        Binding { Double(settings.volume) } set: { settings.volume = SoundSettings.clamp(Int(($0 / 5).rounded()) * 5) }
    }

    private func percent(_ volume: Int) -> String { (Double(volume) / 100).formatted(.percent) }

    private func load(_ profile: Profile) {
        loadedFor = nil
        settings = SoundSettings.read(game: profile.gameFolder, switches: profile.game.soundSwitches)
        saveError = nil
        loadedFor = profile.uuid
    }

    private func save(_ profile: Profile) {
        guard !model.isPlaying else { return }
        do {
            try settings.write(game: profile.gameFolder)
            saveError = nil
        } catch {
            saveError = String(localized: "Unable to save the sound settings: \(error.localizedDescription)")
            model.log.post(.error, "Unable to save the sound settings: \(error.localizedDescription)", source: "Settings")
        }
    }
}

// MARK: Controls

/// What the key recorder is waiting for.
enum ControlTarget: Equatable {
    case button(GBAButton)
    case hotkey(GameHotkey)
    /// A press on a controller; ControllerButtonPicker hears it.
    case pad(GBAButton)
}

/// Settings › Controls (S-012): player 1's keys, the controller's layout, and the game's shortcuts.
struct ControlsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings = ControlSettings()
    @State private var mappings = PadMappings()
    @State private var loadedFor: UUID?
    @State private var saveError: String?
    @State private var listening: ControlTarget?
    @State private var monitor: Any?

    private var controllers: ControllerMonitor { model.controllers }
    /// The buttons of the controller in use: each model keeps its own.
    private var pad: PadMapping {
        get { mappings[controllers.current] }
        nonmutating set { mappings[controllers.current] = newValue }
    }

    var body: some View {
        SettingsGamePicker()
        if let profile = model.currentProfile {
            form
                .task(id: LoadKey(profile: profile.uuid, playing: model.isPlaying)) { load(profile) }
                .onChange(of: settings) { old, new in
                    guard loadedFor == profile.uuid, old != new else { return }
                    save(profile)
                }
                .onChange(of: mappings) { old, new in
                    guard loadedFor == profile.uuid, old != new else { return }
                    save(profile)
                }
                .onChange(of: listening) { _, target in target == nil ? stopListening() : startListening() }
                .onAppear { controllers.startWatchingPresses() }
                .onDisappear { listening = nil; controllers.stopWatchingPresses() }
        } else {
            NotInstalledSection()
        }
    }

    @ViewBuilder private var form: some View {
        Section {
            Grid(alignment: .leading, horizontalSpacing: Space.lg, verticalSpacing: Space.xs) {
                GridRow(alignment: .firstTextBaseline) {
                    Text("Button")
                    Text("Keyboard")
                    VStack(alignment: .leading) {
                        Text("Controller")
                        Text(connected)
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .help(connected)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                ForEach(GBAButton.allCases) { button in
                    GridRow(alignment: .firstTextBaseline) {
                        HStack(spacing: Space.xs) {
                            Text(button.title)
                                .foregroundStyle(isPressed(button) ? AnyShapeStyle(Palette.accentText) : AnyShapeStyle(.primary))
                            if let action = button.action {
                                Text(action).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        keyCell(button)
                        padCell(button)
                    }
                }
            }
            .tint(.primary)
            HStack {
                if padEditable {
                    Button("Swap A and B") { (pad.sources[.a], pad.sources[.b]) = (pad.sources[.b], pad.sources[.a]) }
                        .help("Trades the controller's buttons for A and B. On a Game Boy Advance, A is on the right.")
                }
                Spacer()
                Button("Restore Defaults") { settings.keys = ControlSettings.defaultKeys; pad = PadMapping() }
                    .disabled(settings.keys == ControlSettings.defaultKeys && pad == PadMapping())
            }
        } header: {
            Text("Player 1")
        } footer: {
            if padEditable {
                Text("Click a key or a controller button, then press the new one. The keyboard and a controller work at the same time, and the left stick moves like the d-pad.")
            } else {
                Text("Click a key, then press the new one. The keyboard and a controller work at the same time. To change the controller's buttons, build the game again from its page: builds before 2026.12.02.2 have them fixed.")
            }
        }
        .disabled(model.isPlaying)
        Section {
            ConnectedControllersList(controllers, accent: Palette.accent)
            ControllerIconsPicker(selection: Bindable(model).controllerIcons)
        } header: {
            Text("Controllers")
        } footer: {
            Text("Each kind of controller keeps its own buttons. The game uses those of the one you used last when it starts.")
        }
        Section {
            ForEach(GameHotkey.allCases) { hotkey in
                LabeledContent(hotkey.title) { hotkeyCell(hotkey) }
            }
            HStack {
                Spacer()
                Button("Restore Defaults") { settings.hotkeys = ControlSettings().hotkeys }
                    .disabled(settings.hotkeys == ControlSettings().hotkeys)
            }
        } header: {
            Text("Shortcuts While Playing")
        } footer: {
            Text("Press a key with Control, Option or Shift if you like. Right-click a shortcut to clear it.")
        }
        .disabled(model.isPlaying)
        SaveErrorSection(message: saveError)
    }

    private var connected: String {
        guard let current = controllers.current else { return String(localized: "None connected") }
        return current.name ?? String(localized: "Controller")
    }

    // MARK: Controller

    /// Builds with the controller-mapping patch read input.ini.
    private var padEditable: Bool {
        model.currentProfile.map { BuildRecipe.hasControllerMapping(version: $0.gameVersion) } ?? false
    }

    @ViewBuilder private func padCell(_ button: GBAButton) -> some View {
        let source = (padEditable ? pad.sources[button] : PadMapping.defaults[button]) ?? "none"
        if padEditable {
            ControllerButtonPicker(String(localized: "Controller button for \(button.title)"),
                                   selection: Binding { controllerButton(source) } set: { assign($0, to: button) },
                                   isListening: Binding { listening == .pad(button) } set: { listening = $0 ? .pad(button) : nil },
                                   monitor: controllers, choices: PadMapping.choices.compactMap(controllerButton),
                                   unknown: source == "none" ? nil : String(localized: "Other (\(source))"))
                .pressedHighlight(isPressed(button), accent: Palette.accent, cornerRadius: Radius.control)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if let known = controllerButton(source) {
            ControllerButtonLabel(known, on: controllers.iconFamily)
                .foregroundStyle(.secondary)
                .pressedHighlight(isPressed(button), accent: Palette.accent, cornerRadius: Radius.control)
        }
    }

    private func controllerButton(_ source: String) -> ControllerButton? {
        ControllerButton(sdlSource: source, on: controllers.layoutFamily)
    }

    /// The button that had the new one gets this one's old one, so one press never does two things.
    private func assign(_ new: ControllerButton?, to button: GBAButton) {
        pad.sources.trade(new?.sdlSource(on: controllers.layoutFamily) ?? "none", to: button, unassigned: "none")
    }

    /// Whether the controller button that plays `button` is held down now.
    private func isPressed(_ button: GBAButton) -> Bool {
        // The game's second source for each direction is the left stick (up2, down2… in input.ini).
        if padEditable, let direction = button.direction, controllers.leftStick.contains(direction) { return true }
        let source = (padEditable ? pad.sources[button] : PadMapping.defaults[button]) ?? "none"
        return controllerButton(source).map(controllers.pressed.contains) ?? false
    }

    // MARK: Keyboard

    private func keyCell(_ button: GBAButton) -> some View {
        let warning = conflict(button)
        let target = ControlTarget.button(button)
        return HStack(spacing: Space.xs) {
            Button {
                listening = listening == target ? nil : target
            } label: {
                Text(listening == target ? String(localized: "Press a key…") : KeyTitle.title(settings.keys[button] ?? "None"))
                    .foregroundStyle(listening == target ? AnyShapeStyle(Palette.accentText) : AnyShapeStyle(.primary))
                    .frame(minWidth: 112)
            }
            .buttonStyle(.bordered)
            .contextMenu {
                Button("Clear Key") { settings.keys[button] = "None" }
                Button("Restore Default Key") { settings.keys[button] = ControlSettings.defaultKeys[button] }
            }
            .accessibilityLabel(Text("Key for \(button.title)"))
            .accessibilityValue(Text(KeyTitle.title(settings.keys[button] ?? "None")))
            Image(systemName: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .opacity(warning == nil ? 0 : 1)
                .help(warning ?? "")
                .accessibilityHidden(warning == nil)
                .accessibilityLabel(Text(warning ?? ""))
        }
    }

    private func hotkeyCell(_ hotkey: GameHotkey) -> some View {
        let target = ControlTarget.hotkey(hotkey)
        let value = settings.hotkeys[hotkey] ?? ""
        return Button {
            listening = listening == target ? nil : target
        } label: {
            Text(listening == target ? String(localized: "Press a key…") : KeyTitle.shortcut(value))
                .foregroundStyle(listening == target ? AnyShapeStyle(Palette.accentText) : AnyShapeStyle(.primary))
                .frame(minWidth: 112)
        }
        .buttonStyle(.bordered)
        .tint(.primary)
        .contextMenu {
            Button("Clear Shortcut") { settings.hotkeys[hotkey] = "" }
            Button("Restore Default Shortcut") { settings.hotkeys[hotkey] = hotkey.defaultValue }
        }
        .accessibilityLabel(Text(hotkey.title))
        .accessibilityValue(Text(KeyTitle.shortcut(value)))
    }

    /// Why a key may surprise the player: another button, or one of the game's shortcuts, uses it too.
    private func conflict(_ button: GBAButton) -> String? {
        let others = settings.buttons(sharingKeyOf: button)
        if !others.isEmpty {
            return String(localized: "Also used for \(others.map(\.title).formatted(.list(type: .and))).")
        }
        let hotkeys = settings.hotkeys(sharingKeyOf: button)
        if !hotkeys.isEmpty {
            return String(localized: "Also a shortcut: \(hotkeys.map(\.title).formatted(.list(type: .and))).")
        }
        return nil
    }

    private func startListening() {
        stopListening()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            guard let target = listening else { return event }
            if event.type == .keyDown, event.keyCode == 53 {  // Escape cancels, as in any Mac field.
                listening = nil
                return nil
            }
            switch target {
            case .pad: break
            case .button(let button):
                if event.type == .flagsChanged {
                    // A modifier counts when it goes down, not when it's released.
                    guard SDLKeyName.modifierKeyCodes.contains(event.keyCode), Self.isDown(event) else { return nil }
                }
                if let name = SDLKeyName.name(macKeyCode: event.keyCode) {
                    settings.keys[button] = name
                    listening = nil
                }
            case .hotkey(let hotkey):
                // A shortcut is a key with its modifiers; a modifier alone waits for the key.
                guard event.type == .keyDown, let name = SDLKeyName.name(macKeyCode: event.keyCode) else { return nil }
                var parts: [String] = []
                if event.modifierFlags.contains(.control) { parts.append("Ctrl") }
                if event.modifierFlags.contains(.option) { parts.append("Alt") }
                if event.modifierFlags.contains(.shift) { parts.append("Shift") }
                settings.hotkeys[hotkey] = (parts + [name]).joined(separator: "+")
                listening = nil
            }
            return nil
        }
    }

    private func stopListening() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private static func isDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        switch event.keyCode {
        case 56, 60: return flags.contains(.shift)
        case 59, 62: return flags.contains(.control)
        case 58, 61: return flags.contains(.option)
        case 55, 54: return flags.contains(.command)
        case 57: return flags.contains(.capsLock)
        default: return false
        }
    }

    // MARK: Files

    private func load(_ profile: Profile) {
        loadedFor = nil
        listening = nil
        settings = ControlSettings.read(game: profile.gameFolder)
        mappings = PadMappings.read(game: profile.gameFolder)
        saveError = nil
        loadedFor = profile.uuid
    }

    private func save(_ profile: Profile) {
        guard !model.isPlaying else { return }
        do {
            try settings.write(game: profile.gameFolder)
            // Only a real change: showing the page must not make the file.
            if padEditable, mappings != PadMappings.read(game: profile.gameFolder) {
                try mappings.write(game: profile.gameFolder, controller: controllers.current)
            }
            saveError = nil
        } catch {
            saveError = String(localized: "Unable to save the controls: \(error.localizedDescription)")
            model.log.post(.error, "Unable to save the controls: \(error.localizedDescription)", source: "Settings")
        }
    }
}

extension GBAButton {
    var title: String {
        switch self {
        case .up: String(localized: "Up")
        case .down: String(localized: "Down")
        case .left: String(localized: "Left")
        case .right: String(localized: "Right")
        case .start: String(localized: "Start")
        case .select: String(localized: "Select")
        case .a, .b, .l, .r: name
        }
    }

    /// The d-pad direction this is, if it's one.
    var direction: ControllerButton? {
        switch self {
        case .up: .dpadUp
        case .down: .dpadDown
        case .left: .dpadLeft
        case .right: .dpadRight
        case .a, .b, .l, .r, .start, .select: nil
        }
    }

    /// What the button does in The Minish Cap.
    var action: String? {
        switch self {
        case .a, .b: String(localized: "Use item")
        case .l: String(localized: "Fuse Kinstones")
        case .r: String(localized: "Roll, talk, grab")
        case .start: String(localized: "Items and map")
        case .select: String(localized: "Talk to Ezlo")
        case .up, .down, .left, .right: nil
        }
    }
}

extension GameHotkey {
    var title: String {
        switch self {
        case .fullscreen: String(localized: "Full screen")
        case .pause: String(localized: "Pause")
        case .turbo: String(localized: "Fast-forward (hold)")
        case .windowBigger: String(localized: "Bigger window")
        case .windowSmaller: String(localized: "Smaller window")
        case .volumeUp: String(localized: "Volume up")
        case .volumeDown: String(localized: "Volume down")
        case .displayPerf: String(localized: "Show frame rate")
        }
    }
}

/// Mac names for SDL's key names.
enum KeyTitle {
    static func title(_ name: String) -> String {
        switch name.lowercased() {
        case "none", "": String(localized: "Not set")
        case "up": String(localized: "Up Arrow")
        case "down": String(localized: "Down Arrow")
        case "left": String(localized: "Left Arrow")
        case "right": String(localized: "Right Arrow")
        case "return", "enter": String(localized: "Return")
        case "space": String(localized: "Space")
        case "tab": String(localized: "Tab")
        case "escape": String(localized: "Escape")
        case "backspace": String(localized: "Delete")
        case "delete": String(localized: "Forward Delete")
        case "capslock": String(localized: "Caps Lock")
        case "left shift", "lshift": String(localized: "Left Shift")
        case "right shift", "rshift": String(localized: "Right Shift")
        case "left ctrl", "lctrl": String(localized: "Left Control")
        case "right ctrl", "rctrl": String(localized: "Right Control")
        case "left alt": String(localized: "Left Option")
        case "right alt": String(localized: "Right Option")
        case "left gui": String(localized: "Left Command")
        case "right gui": String(localized: "Right Command")
        default: name.hasPrefix("Keypad") ? name.replacingOccurrences(of: "Keypad", with: String(localized: "Keypad")) : name
        }
    }

    /// "Alt+Return" as a Mac shows it: ⌥ Return.
    static func shortcut(_ value: String) -> String {
        guard !value.isEmpty else { return String(localized: "Not set") }
        var parts = value.components(separatedBy: "+")
        // "Keypad +" ends in "+": keep it whole.
        if value.hasSuffix("+"), parts.count > 1 { parts.removeLast(2); parts.append("Keypad +") }
        let key = parts.popLast() ?? ""
        let symbols = parts.map { ["ctrl": "⌃", "alt": "⌥", "shift": "⇧"][$0.lowercased()] ?? $0 }.joined()
        return symbols.isEmpty ? title(key) : "\(symbols) \(title(key))"
    }
}

extension ControllerMonitor {
    /// The real controllers, or the made-up ones a snapshot asks for (APP_SNAPSHOT_CONTROLLER="Pro Controller;Stadia
    /// Controller", the first in use), with buttons held down (APP_SNAPSHOT_PRESSED=right,l1).
    static func forApp() -> ControllerMonitor {
        let environment = ProcessInfo.processInfo.environment
        guard environment["APP_SNAPSHOT"] != nil, let names = environment["APP_SNAPSHOT_CONTROLLER"] else { return ControllerMonitor() }
        let pressed = (environment["APP_SNAPSHOT_PRESSED"] ?? "").split(separator: ",").compactMap { ControllerButton(rawValue: String($0)) }
        let levels = [0.76, 0.12]
        return ControllerMonitor(sample: names.split(separator: ";").enumerated().map { index, name in
            ConnectedController(name: String(name), battery: ControllerBattery(level: levels[index % levels.count]))
        }, pressed: Set(pressed))
    }
}
