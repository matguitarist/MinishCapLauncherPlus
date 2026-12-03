import Foundation
import Testing
@testable import MinishCapLauncherPlusKit

struct SourceCreditsTests {
    @Test func allSourcesListsEachProjectOnceWithItsCommit() {
        let sources = BuildRecipe.allSources
        #expect(Set(sources.map(\.name)).count == sources.count)
        #expect(sources.first?.name == "MinishCapRecomp")
        for name in ["gbarecomp", "recomp-ui", "SDL2", "FreeType"] {
            #expect(sources.contains { $0.name == name }, "\(name)")
        }
        let gbarecomp = sources.first { $0.name == "gbarecomp" }!
        #expect(gbarecomp.commitURL.absoluteString == "https://github.com/mstan/gbarecomp/commit/63af0aecbd9bf644d1a1c006c1d82bbc6ea9ea71")
        #expect(gbarecomp.shortCommit == "63af0ae")
    }
}
