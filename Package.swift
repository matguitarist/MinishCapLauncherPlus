// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MinishCapLauncherPlus",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Sparkle updates, the language picker and window behavior, shared by my Mac apps. Brings Sparkle.
        .package(url: "https://github.com/matguitarist/AppShellKit", from: "0.4.0"),
        // The Log page's viewer, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/LogKit", from: "0.7.0"),
        // Runs zip, the game's --help and the tests' tools, with output read safely, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/ProcessKit", from: "0.3.0"),
        // Save backups, the release zip, and ROMs and mod files read out of a .zip or .7z, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/ArchiveKit", from: "0.3.1"),
        // The ROM archive reads and, in S-002, the build tools checked against their SHA-256, shared by my apps.
        .package(url: "https://github.com/matguitarist/DownloadKit", from: "0.3.0"),
        // Moving the data folder to another disk without losing a file, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/FileKit", from: "0.3.0"),
        // The self-test's lines and exit code, the snapshots and the /tmp guard, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/AppTestKit", from: "0.3.1"),
        // Our own Metal picture effects (LCD, CRTs, Scale2x), their contract and previews, shared by my apps.
        .package(url: "https://github.com/matguitarist/ShaderKit", from: "0.2.0"),
        // Controllers, their buttons' names and icons, shared by my apps. Local until its first release: then
        // use .package(url: "https://github.com/matguitarist/ControllerKit", from: "0.1.0") before merging to main.
        .package(path: "../../kits/ControllerKit"),
        // RetroAchievements sign-in and each game's achievements, shared with Attic.
        .package(url: "https://github.com/matguitarist/AchievementsKit", from: "0.2.0"),
        // What my Game Boy Advance launchers share: ROM check, building with gbarecomp, profiles, game settings.
        .package(url: "https://github.com/matguitarist/GBALauncherKit", from: "0.4.2"),
        .package(url: "https://github.com/matguitarist/LauncherKit", from: "0.6.1"),
    ],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "MinishCapLauncherPlusKit", dependencies: [.product(name: "GBALauncherKit", package: "GBALauncherKit"),
                                                         .product(name: "LogKit", package: "LogKit"),
                                                         .product(name: "ProcessKit", package: "ProcessKit"),
                                                         .product(name: "ArchiveKit", package: "ArchiveKit"),
                                                         .product(name: "DownloadKit", package: "DownloadKit"),
                                                         .product(name: "ShaderKit", package: "ShaderKit")]),
        .executableTarget(
            name: "MinishCapLauncherPlus",
            dependencies: ["MinishCapLauncherPlusKit", .product(name: "AppShellUpdates", package: "AppShellKit"),
                           .product(name: "LauncherKitUI", package: "LauncherKit"),
                           .product(name: "LogKitUI", package: "LogKit"), .product(name: "ProcessKit", package: "ProcessKit"),
                           .product(name: "ArchiveKit", package: "ArchiveKit"), .product(name: "DownloadKit", package: "DownloadKit"),
                           .product(name: "FileKit", package: "FileKit"), .product(name: "AppTestKit", package: "AppTestKit"),
                           .product(name: "AchievementsKitUI", package: "AchievementsKit"),
                           .product(name: "ControllerKitUI", package: "ControllerKit"),
                           .product(name: "ShaderKitUI", package: "ShaderKit")],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)],
            // Sparkle.framework sits in Contents/Frameworks (build.sh copies it).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "MinishCapLauncherPlusKitTests", dependencies: ["MinishCapLauncherPlusKit", .product(name: "ProcessKit", package: "ProcessKit"),
                                                                .product(name: "DownloadKit", package: "DownloadKit")]),
    ]
)
