import Foundation

extension BuildRecipe {
    /// The Minish Cap's recipe in this version of the launcher (2026.12.09: GBALauncherKit 0.3's patch text). Tested 2026-12-03 on Apple silicon: built
    /// with Apple clang against gbarecomp 63af0ae, 10,000 frames headless FULLY_STATIC with gbarecomp's BIOS
    /// HLE, to the title screen and its attract loop (docs/research/minish-cap.md).
    public static let minishCap = BuildRecipe(
        game: .minishCap,
        version: "2026.12.09",
        sources: [
            Source(name: "MinishCapRecomp", repository: URL(string: "https://github.com/mstan/MinishCapRecomp")!, commit: "47e8dd5a1998661fbd7b4e13efeae01ffb07278d", path: ""),
        ] + gbarecompSources.map { $0.name == "recomp-ui" ? minishCapUI : $0 },
        patches: [
            Patch(name: "no-definitive-edition", diff: noDefinitiveEdition),
            Patch(name: "controller-mapping", diff: minishCapControllerMapping),
            Patch(name: "metal-effects", diff: metalEffects),
        ],
        generatorArguments: ["--config", "symbols/minishcap.toml", "--config", "symbols/minishcap_reviewed.toml"],
        generatedFolder: "generated",
        notes: """
        - Adds Metal display effects (Handheld LCD, CRT, Rounded pixels) in Settings › Effects.
        - Adds customizable controller button bindings in Settings › Controls.
        - Aligns shared GBA patches with GBALauncherKit.
        - Keeps your saves and settings when rebuilding.
        """
    )

    /// The title's own pin of recomp-ui, 321 commits past the one the Metroids use.
    static let minishCapUI = Source(name: "recomp-ui", repository: URL(string: "https://github.com/mstan/recomp-ui")!, commit: "4cf13251557e6459142630271a6ca69495a56657", path: "recomp-ui")

    /// Everything a build fetches, once each, in the order About lists it.
    public static var allSources: [Source] {
        var seen = Set<String>()
        return (minishCap.sources + bundledLibraries.map(\.source)).filter { seen.insert($0.name).inserted }
    }

    /// Controller buttons from input.ini, as for the Metroids, against the title's newer recomp-ui. That
    /// version ships a table of its own under other key names ("up_alt", not "up2"); ours replaces it so
    /// Settings › Controls writes keys the game reads, keeping the one name recomp-ui's launcher screen uses.
    static let minishCapControllerMapping = #"""
    diff --git a/gbarecomp/CMakeLists.txt b/gbarecomp/CMakeLists.txt
    --- a/gbarecomp/CMakeLists.txt
    +++ b/gbarecomp/CMakeLists.txt
    @@ -613,6 +613,12 @@ endif()
     if(EMSCRIPTEN AND GBARECOMP_RUNTIME_UI_ROOT)
         message(FATAL_ERROR "The SDL_Renderer2 runtime UI is unavailable on wasm; use the HTML host controls")
     endif()
    +# Metroid Advance Launcher Plus: controller buttons from input.ini, without the in-game menu.
    +if(NOT GBARECOMP_RUNTIME_UI_ROOT AND GBARECOMP_SDL2_OK AND RECOMP_UI_ROOT AND
    +   EXISTS "${RECOMP_UI_ROOT}/src/consoles/gba/gba_pad_binds.h")
    +    target_include_directories(gbarecomp_runtime PRIVATE "${RECOMP_UI_ROOT}/src")
    +    target_compile_definitions(gbarecomp_runtime PRIVATE GBARECOMP_GBA_PAD_BINDS=1)
    +endif()
     if(GBARECOMP_WEB_HOST)
         target_sources(gbarecomp_runtime PRIVATE src/runtime/host_window_web.cpp)
         target_compile_definitions(gbarecomp_runtime PUBLIC GBARECOMP_WEB_HOST=1)
    diff --git a/recomp-ui/src/consoles/gba/gba_pad_binds.h b/recomp-ui/src/consoles/gba/gba_pad_binds.h
    index ad1246d..6fe1f49 100644
    --- a/recomp-ui/src/consoles/gba/gba_pad_binds.h
    +++ b/recomp-ui/src/consoles/gba/gba_pad_binds.h
    @@ -1,15 +1,43 @@
    -#ifndef RUI_GBA_PAD_BINDS_H
    -#define RUI_GBA_PAD_BINDS_H
    -#include "pad_binds.h"
    -#define RUI_GBA_PAD_BIND_SLOTS 2
    -/* Same order as the GBA controller page, shared with the native runner. */
    -/* The first ten keys retain the original file format and defaults. Alternate
    - * sources start unbound and use the same per-controller store. */
    -enum { RUI_GBA_PAD_ACTIONS = 10, RUI_GBA_PAD_SOURCES = 20 };
    -static const char* const kRuiGbaPadKeys[]={"up","down","left","right","a","b","l","r","start","select",
    -    "up_alt","down_alt","left_alt","right_alt","a_alt","b_alt","l_alt","r_alt","start_alt","select_alt"};
    -static const char* const kRuiGbaPadDefaults[]={"dpup","dpdown","dpleft","dpright","a","b","leftshoulder","rightshoulder","start","back",
    -    "","","","","","","","","",""};
    -static const int kRuiGbaKeyBits[]={6,7,5,4,0,1,9,8,3,2};
    -static const RuiPadSpec kRuiGbaPadSpec={kRuiGbaPadKeys,kRuiGbaPadDefaults,RUI_GBA_PAD_SOURCES,4,20,0,0,0,0};
    +// consoles/gba/gba_pad_binds.h — the Game Boy Advance shape of the shared per-GUID input.ini store.
    +// Written by Metroid Advance Launcher Plus (MIT), so gbarecomp's host_window can read controller
    +// buttons from input.ini (GBARECOMP_GBA_PAD_BINDS). The table is in GBA KEYINPUT bit order; entries
    +// 10 to 19 are a second source for each button, so the left stick moves as well as the d-pad.
    +
    +#ifndef RUI_CONSOLE_GBA_PAD_BINDS_H
    +#define RUI_CONSOLE_GBA_PAD_BINDS_H
    +
    +#include "../../common/pad_binds.h"
    +
    +/* recomp-ui's own launcher screen (launcher_binds.c) walks the first ten entries. */
    +enum { RUI_GBA_PAD_ACTIONS = 10 };
    +
    +static const char* const kRuiGbaPadKeyNames[20] = {
    +    "a", "b", "select", "start", "right", "left", "up", "down", "r", "l",
    +    "a2", "b2", "select2", "start2", "right2", "left2", "up2", "down2", "r2", "l2",
    +};
    +
    +static const char* const kRuiGbaPadDefaults[20] = {
    +    "a", "b", "back", "start", "dpright", "dpleft", "dpup", "dpdown", "rightshoulder", "leftshoulder",
    +    "none", "none", "none", "none", "leftx+", "leftx-", "lefty-", "lefty+", "none", "none",
    +};
    +
    +/* KEYINPUT bit of each of the first ten entries; host_window takes entry i to bit [i % 10]. */
    +static const int kRuiGbaKeyBits[10] = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 9 };
    +
    +static const char kRuiGbaPadSeed[] =
    +    "; Game Boy Advance controller mapping. A button is pressed when any listed\n"
    +    "; source is. Per-device overrides live in [mapping.<guid>].\n\n";
    +
    +static const RuiPadSpec kRuiGbaPadSpec = {
    +    kRuiGbaPadKeyNames,
    +    kRuiGbaPadDefaults,
    +    20,
    +    4,              /* right, left, up, down */
    +    30,             /* deadzone, percent */
    +    0,
    +    kRuiGbaPadSeed,
    +    0,
    +    4,              /* the d-pad starts at entry 4 */
    +};
    +
     #endif

    """#

    /// The title also links a second, "Definitive Edition 1.4" program, generated from the fan patch's
    /// author IPS, which players don't have, and refuses to configure without it. This builds the
    /// original game only: the IPS check goes, and the mod's two entry points do nothing.
    static let noDefinitiveEdition = #"""
    diff --git a/CMakeLists.txt b/CMakeLists.txt
    index 44abb55..84df1eb 100644
    --- a/CMakeLists.txt
    +++ b/CMakeLists.txt
    @@ -59,18 +59,8 @@ add_executable(verify_rom_hash tools/verify_rom_hash/main.cpp)
     # The game links separate generated stock and exact DE1.4 native programs.
     # ROMs, the author patch, and generated sources remain local build inputs.
     # ─────────────────────────────────────────────────────────────────────
    -if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/generated/definitive14/de14_dispatch_table.cpp"
    -   OR NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/generated/definitive14/de14_rom_data.h")
    -    message(FATAL_ERROR
    -        "The separate Definitive Edition USA1.4 native program is missing. "
    -        "Run tools/generate_definitive14.py with the current gba_recompile, "
    -        "your original USA ROM and exact author USA1.4 IPS; see README.md.")
    -endif()
     gbarecomp_collect_generated_sources(MINISH_GENERATED_SOURCES
         DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/generated")
    -file(GLOB MINISH_DE14_SOURCES CONFIGURE_DEPENDS
    -    "${CMAKE_CURRENT_SOURCE_DIR}/generated/definitive14/*.cpp")
    -list(APPEND MINISH_GENERATED_SOURCES ${MINISH_DE14_SOURCES})
     
     set(MINISH_RUNTIME_SOURCES
         src/main.cpp
    @@ -78,7 +68,6 @@ set(MINISH_RUNTIME_SOURCES
         src/minish_extended_view.cpp
         src/mods/minish_adaptive_view_plugin.cpp
         src/mods/minish_definitive14.cpp
    -    src/mods/minish_definitive14_patch.cpp
         src/mods/minish_diagnostics.cpp
         ${MINISH_GENERATED_SOURCES}
     )
    diff --git a/src/mods/minish_definitive14.cpp b/src/mods/minish_definitive14.cpp
    index 7224fec..e488d85 100644
    --- a/src/mods/minish_definitive14.cpp
    +++ b/src/mods/minish_definitive14.cpp
    @@ -1,33 +1,5 @@
     #include "minish_definitive14.h"
    -#include "mod_runtime.h"
    -#include "runtime.h"
     
    -extern "C" const RuntimeNativeProgram de14_kNativeProgram;
    -namespace {
    -bool enabled = false;
    -bool prepared = false;
    -void reset_definitive() { enabled = false; prepared = false; }
    -void activate_definitive() { enabled = true; }
    -const gbarecomp::ModNativeProgramProfile profiles[] = {
    -    {"5de00d88ecc367c9d374c6b2601caa51a17ca743", &de14_kNativeProgram, "definitive-1-4",
    -     "minish-cap.gameplay.definitive-edition", "definitive-edition"},
    -};
    -gbarecomp::ModRomDataResult prepare(std::uint8_t* data, std::size_t size, const char** error) {
    -    using gbarecomp::ModRomDataResult;
    -    prepared = false;
    -    if (!enabled) return ModRomDataResult::Unchanged;
    -    prepared = minish::prepare_definitive14_image(data, size, error);
    -    return prepared ? ModRomDataResult::PreparedNativeProgram : ModRomDataResult::Failed;
    -}
    -GBA_MOD_CONSTRUCTOR(register_definitive14) {
    -    gba_mod_register_reset_callback(reset_definitive);
    -    gba_mod_register_activation_plugin("minish-cap.definitive-edition-1-4", activate_definitive);
    -}
    -}
    -bool minish::definitive14_active() { return prepared; }
    -void minish::configure_definitive14(gbarecomp::RunOptions& options) {
    -    prepared = false;
    -    options.prepare_mod_rom_data = prepare;
    -    options.mod_native_programs = profiles;
    -    options.mod_native_program_count = 1;
    -}
    +// Built without the Definitive Edition program: it needs the author's IPS, which players don't have.
    +bool minish::definitive14_active() { return false; }
    +void minish::configure_definitive14(gbarecomp::RunOptions&) {}

    """#
}
