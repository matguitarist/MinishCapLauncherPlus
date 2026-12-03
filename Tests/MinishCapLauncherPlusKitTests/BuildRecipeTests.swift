import Foundation
import ProcessKit
import Testing
@testable import MinishCapLauncherPlusKit

/// S-003. The bundled recipe and the pieces of the build that run without the network or a ROM.
@Suite struct BuildRecipeTests {
    @Test(arguments: Game.allCases)
    func theRecipePinsEverySourceOnce(game: Game) {
        let recipe = game.recipe
        #expect(recipe.game == game && recipe.title.name == game.port && recipe.title.path.isEmpty && recipe.executable == game.port)
        #expect(recipe.sources.allSatisfy { $0.commit.count == 40 && $0.commit.allSatisfy(\.isHexDigit) })
        #expect(Set(recipe.sources.map(\.path)).count == recipe.sources.count)
        #expect(recipe.sources.contains { $0.path == "gbarecomp" } && recipe.sources.contains { $0.path == ".deps/tomlplusplus" })
        // The title goes first: the others are checked out inside it.
        #expect(recipe.sources.first?.path == "")
    }

    @Test(arguments: Game.allCases)
    func theRecipeRoundTripsAsJSON(game: Game) throws {
        let data = try JSONEncoder().encode(game.recipe)
        #expect(try JSONDecoder().decode(BuildRecipe.self, from: data) == game.recipe)
    }

    /// What The Minish Cap's build needs that the Metroids' doesn't (docs/research/minish-cap.md).
    @Test func minishCapBuildsTheOriginalGameOnly() {
        let recipe = BuildRecipe.minishCap
        #expect(recipe.patches.map(\.name) == ["no-definitive-edition", "controller-mapping", "metal-effects"])
        let controls = recipe.patches[1].diff
        #expect(controls.contains("b/gbarecomp/CMakeLists.txt") && controls.contains("b/recomp-ui/src/consoles/gba/gba_pad_binds.h"))
        #expect(controls.contains("RUI_GBA_PAD_ACTIONS = 10") && controls.contains("\"up2\""))
        #expect(recipe.generatedFolder == "generated" && !recipe.romInSource)
        #expect(recipe.generatorArguments == ["--config", "symbols/minishcap.toml", "--config", "symbols/minishcap_reviewed.toml"])
        // Its own, newer recomp-ui; the Metroids' gbarecomp.
        #expect(recipe.sources.first { $0.name == "recomp-ui" }?.commit == "4cf13251557e6459142630271a6ca69495a56657")
        #expect(recipe.sources.first { $0.name == "gbarecomp" } == BuildRecipe.gbarecompSources.first { $0.name == "gbarecomp" })
        let patch = recipe.patches[0].diff
        #expect(patch.hasPrefix("diff --git a/CMakeLists.txt") && patch.contains("b/src/mods/minish_definitive14.cpp"))
        #expect(!patch.contains("b/gbarecomp/") && patch.hasSuffix("\n"))
    }

    @Test func theToolsAndLibrariesArePinned() {
        let recipe = BuildRecipe.minishCap
        for tool in [recipe.cmake, recipe.ninja] {
            #expect(tool.sha256.count == 64 && tool.sha256.allSatisfy(\.isHexDigit), "\(tool.name)")
            #expect(tool.url.scheme == "https" && tool.url.absoluteString.contains(tool.version))
        }
        #expect(recipe.libraries.map(\.source.name) == ["SDL2", "FreeType"])
        #expect(recipe.libraries.allSatisfy { $0.source.commit.count == 40 })
        // Any change to a pin or an option builds the libraries again, in a folder of their own.
        var changed = recipe
        changed.libraries[1].options.append("-DFT_DISABLE_ZLIB=ON")
        #expect(recipe.librariesKey.count == 12 && recipe.librariesKey == BuildRecipe.minishCap.librariesKey && changed.librariesKey != recipe.librariesKey)
    }

    @Test func aToolInToolsIsReusedOnlyWhenItIsTheRecipesOne() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "BuildToolsTests-\(UUID())", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = BuildRecipe.ninja
        #expect(BuildTools.toolState(tool, in: folder) == .missing)
        let home = folder.appending(path: tool.folderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        let executable = home.appending(path: tool.executable)
        try Data("#!/bin/sh\n".utf8).write(to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        #expect(BuildTools.toolState(tool, in: folder) == .mismatch, "no record of where it came from")
        try Data(String(repeating: "0", count: 64).utf8).write(to: home.appending(path: ".sha256"))
        #expect(BuildTools.toolState(tool, in: folder) == .mismatch, "another archive")
        try Data(tool.sha256.utf8).write(to: home.appending(path: ".sha256"))
        #expect(BuildTools.toolState(tool, in: folder) == .ready)
        try FileManager.default.removeItem(at: executable)
        #expect(BuildTools.toolState(tool, in: folder) == .mismatch, "its executable is gone")
    }

    @Test func onlyMacOSLibrariesAndTheGamesOwnAreAllowed() {
        let clean = """
        /x/MinishCapRecomp:
        \t/usr/lib/libz.1.dylib (compatibility version 1.0.0, current version 1.2.12)
        \t@rpath/libSDL2-2.0.0.dylib (compatibility version 3201.0.0, current version 3201.10.0)
        \t/System/Library/Frameworks/OpenGL.framework/Versions/A/OpenGL (compatibility version 1.0.0, current version 1.0.0)
        \t/usr/lib/libc++.1.dylib (compatibility version 1.0.0, current version 2200.32.0)
        """
        #expect(GameBuilder.outsideLibraries(otool: clean).isEmpty)
        let homebrew = clean + "\n\t/opt/homebrew/opt/freetype/lib/libfreetype.6.dylib (compatibility version 27.0.0, current version 27.7.0)"
        #expect(GameBuilder.outsideLibraries(otool: homebrew) == ["/opt/homebrew/opt/freetype/lib/libfreetype.6.dylib"])
    }

    @Test func buildingNeverHappensInAPathWithASpace() async throws {
        let caches = URL(fileURLWithPath: "/Users/sam/Library/Caches/MinishCapLauncherPlus")
        let temporary = URL(fileURLWithPath: "/var/folders/xy/T/MinishCapLauncherPlus")
        #expect(BuildTools.root(caches: caches, temporary: temporary) == caches)
        #expect(BuildTools.root(caches: URL(fileURLWithPath: "/Users/Sam Lee/Library/Caches/MinishCapLauncherPlus"), temporary: temporary) == temporary)
        // "Application Support" broke SDL2's install (2026-12-02): such a folder is refused before anything runs.
        let spaced = URL(fileURLWithPath: "/tmp/Application Support \(UUID())", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: spaced) }
        let builder = GameBuilder(recipe: .minishCap, work: spaced, tools: .init(cmake: spaced, ninja: spaced, prefix: spaced))
        await #expect(throws: GameBuilder.Failure.pathWithSpace(spaced.path)) { try await builder.build(rom: spaced) }
    }

    @Test func theControllerPatchAddsTheTableAndTurnsItOn() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "BuildRecipeTests-\(UUID())", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder.appending(path: "gbarecomp"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        // gbarecomp's CMakeLists.txt around the place the patch goes, at the pinned commit (lines 610 to 620).
        let context = """
        line before
        endif()
        if(EMSCRIPTEN AND GBARECOMP_RUNTIME_UI_ROOT)
            message(FATAL_ERROR "The SDL_Renderer2 runtime UI is unavailable on wasm; use the HTML host controls")
        endif()
        if(GBARECOMP_WEB_HOST)
            target_sources(gbarecomp_runtime PRIVATE src/runtime/host_window_web.cpp)
            target_compile_definitions(gbarecomp_runtime PUBLIC GBARECOMP_WEB_HOST=1)
        line after

        """
        try Data(context.utf8).write(to: folder.appending(path: "gbarecomp/CMakeLists.txt"))
        _ = try Shell.runSync("/usr/bin/git", ["init", "-q"], options: Shell.Options(directory: folder)).check()
        var recipe = BuildRecipe.minishCap
        // The kit's patch, which adds the table; Minish Cap's own replaces upstream's (minishCapBuildsTheOriginalGameOnly).
        recipe.patches = [BuildRecipe.Patch(name: "controller-mapping", diff: BuildRecipe.controllerMapping)]
        let builder = GameBuilder(recipe: recipe, work: folder.appending(path: "work"),
                                  tools: .init(cmake: URL(fileURLWithPath: "/x"), ninja: URL(fileURLWithPath: "/x"), prefix: URL(fileURLWithPath: "/x")))
        try FileManager.default.createDirectory(at: builder.work, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: builder.source, withDestinationURL: folder)
        try await builder.applyPatches(log: { _ in })
        let cmake = try String(contentsOf: folder.appending(path: "gbarecomp/CMakeLists.txt"), encoding: .utf8)
        #expect(cmake.contains("GBARECOMP_GBA_PAD_BINDS=1"))
        let table = try String(contentsOf: folder.appending(path: "recomp-ui/src/consoles/gba/gba_pad_binds.h"), encoding: .utf8)
        #expect(table.contains("kRuiGbaPadSpec") && table.contains("kRuiGbaKeyBits"))
        #expect(BuildRecipe.hasControllerMapping(version: BuildRecipe.minishCap.version))
        #expect(!BuildRecipe.hasControllerMapping(version: "2026.12.02"))
    }

    @Test func metalEffectsPatchIsInTheRecipe() {
        for recipe in [BuildRecipe.minishCap] {
            let patch = recipe.patches.first { $0.name == "metal-effects" }
            #expect(patch?.diff.contains("b/gbarecomp/src/runtime/metal_effect.mm") == true)
            #expect(patch?.diff.contains("GBARECOMP_METAL_EFFECTS=1") == true)
            #expect(BuildRecipe.hasMetalEffects(version: recipe.version))
            // git apply calls a patch without its last newline corrupt.
            #expect(recipe.patches.allSatisfy { $0.diff.hasSuffix("\n") })
        }
        #expect(!BuildRecipe.hasMetalEffects(version: "2026.12.02.2"))
    }

    @Test func retroAchievementsHashIsAnMD5() {
        #expect(Game.minishCap.retroAchievementsHash.count == 32 && Game.minishCap.retroAchievementsHash.allSatisfy(\.isHexDigit))
    }
}
