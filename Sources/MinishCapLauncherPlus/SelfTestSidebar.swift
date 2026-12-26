import AppKit
import AppTestKit
import LauncherKit
import MinishCapLauncherPlusKit

extension SelfTest {
    /// A page taller than the smallest window pushes the sidebar under the toolbar. Every page as it opens, then the
    /// welcome, install and Play pages with the most they can show.
    static func checkSidebar(model: AppModel) async {
        let page = model.sidebar
        let profile = Profile(name: "Sidebar", gameVersion: "2026.01.01", game: .minishCap)
        model.context.insert(profile)
        try? model.context.save()
        model.selection = profile.uuid
        for item in SidebarItem.allCases {
            model.sidebar = item
            await checkSidebar(with: "the \(item.rawValue) page")
        }

        model.sidebar = .minishCap
        let welcome = model.welcome
        model.forceWelcome = true
        model.welcome = .failed(.patched(.minishCap), "\(Game.minishCap.name) (USA).zip")
        await checkSidebar(with: "a refused file on the welcome page")
        model.welcome = welcome
        model.forceWelcome = false

        var install = InstallState()
        install.game = .minishCap
        install.missingTools = ["Command Line Tools", "CMake"]
        install.failure = GameBuilder.Failure.missingTools(install.missingTools).message
        model.install = install
        await checkSidebar(with: "a build that needs tools")
        model.install = nil

        let (tests, upstream) = (model.offersTestBuilds, model.upstreamStates[.minishCap])
        model.offersTestBuilds = true
        model.upstreamStates[.minishCap] = BranchUpdateState(
            head: .init(sha: "0123456789abcdef", date: Date(timeIntervalSince1970: 1_797_000_000), message: "Sample"),
            changes: VersionChanges(tag: "0123456", notes: "- Sample change"))
        model.lastGameFailure = GameFailure(profile: profile.uuid, log: Store.logURL, status: 134, pid: 1,
                                            gameFolder: profile.gameFolder, newCrashFiles: [])
        model.playFailure = .rom(.missing)
        await checkSidebar(with: "the Play page with both updates and a game that stopped")
        model.offersTestBuilds = tests
        model.upstreamStates[.minishCap] = upstream
        model.lastGameFailure = nil
        model.playFailure = nil

        model.context.delete(profile)
        try? model.context.save()
        model.selection = nil
        model.sidebar = page
    }

    private static func checkSidebar(with what: String) async {
        let sidebar = await SidebarFit.atSmallestSize()
        check("\(what) leaves the sidebar in place", sidebar.fits, sidebar.detail)
    }
}
