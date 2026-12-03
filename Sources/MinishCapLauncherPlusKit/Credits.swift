import Foundation

/// Who made the game Minish Cap Launcher Plus builds, and under which license. The launcher ships none of
/// it: the sources come from their own repositories, the ROM from the player's Mac.
public enum Credits {
    public static let gameName = "MinishCapRecomp"
    public static let gameAuthor = "mstan"
    public static let project = URL(string: "https://github.com/mstan/MinishCapRecomp")!
    /// PolyForm Noncommercial 1.0.0, like gbarecomp.
    public static let license = URL(string: "https://github.com/mstan/MinishCapRecomp/blob/main/LICENSE")!
    public static let licenseName = "PolyForm Noncommercial 1.0.0"
    /// The recompilation framework, by mstan, under PolyForm Noncommercial 1.0.0.
    public static let framework = URL(string: "https://github.com/mstan/gbarecomp")!
    public static let frameworkLicense = URL(string: "https://github.com/mstan/gbarecomp/blob/main/LICENSE")!
    public static let frameworkLicenseName = "PolyForm Noncommercial 1.0.0"
    public static let frameworkAuthor = "mstan"
    /// The Minish Cap decompilation the symbol names come from.
    public static let decomp = URL(string: "https://github.com/zeldaret/tmc")!

    /// Our own picture effects, MIT.
    public static let shaderKit = URL(string: "https://github.com/matguitarist/ShaderKit")!

    public static func project(_ game: Game) -> URL { project }
    public static func license(_ game: Game) -> URL { license }
    public static func decomp(_ game: Game) -> URL { decomp }
}
