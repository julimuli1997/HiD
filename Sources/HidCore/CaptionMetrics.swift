import Foundation

/// How many **lines** the disabled-dock caption needs, measured instead of assumed (delta §1.6).
///
/// `CaptionSizeClass.lineBudget` is a budget in lines (2 / 2 / 3 / 4). The shipped v1.2 build
/// compared it with the *number of fragments*, so three blockers that fit two lines were collapsed
/// into `Pair unavailable + 2 more` and the AX5 geometry was never measured at all. Both are fixed
/// by asking the only question the budget is about: how wide does the joined caption render at the
/// current type size?
///
/// The answer comes from a deterministic advance model of the font the caption actually renders in
/// — SF Pro Text, regular, at the four caption sizes — over the dock's usable width. It is not a
/// `GeometryReader` measuring pass on purpose: `HidCore` has to reach the same decision on iOS, on
/// macOS and on Linux, and a unit test has to be able to assert it. Every value below was measured
/// with CoreText on iOS 27.2 / macOS 27.2 (`evidence/caption-metrics.txt`, calibrated in
/// `docs/EVIDENCE.md` §Caption metrics). Against those measurements the model reproduces the line
/// count of every deck fragment and every realistic combination at all four size classes, and
/// every measured width to within 2 %.
///
/// The fragment vocabulary is closed (§1.6), so `defaultAdvance` is a safety net rather than a
/// shipped case: text with an unmeasured character is still measured, only less precisely.
public enum CaptionMetrics {

    /// The narrowest dock the caption has to survive: a 320 pt device less the dock's 16 pt side
    /// padding on both sides (`Theme.pageMargin`). Wider iPhones only give the caption more room,
    /// so the floor is the conservative case and the one the decision is made against.
    public static let narrowestDockWidth: Double = 288

    /// Advance width of one character, in em, of SF Pro Text regular at 11.5 pt.
    static func advance(_ character: Character) -> Double {
        advances[character] ?? defaultAdvance
    }

    /// The platform font's tracking, in em per character, at one caption size.
    ///
    /// SF Pro tightens its tracking as the point size grows (measured: −0.0081 em at 12.5 pt,
    /// −0.0183 at 14.5, −0.0305 at 17). Without this term the 11.5 pt table over-estimates AX5 by
    /// 6–8 %, which is the error that would hide a fragment that fits.
    static func tracking(for sizeClass: CaptionSizeClass) -> Double {
        switch sizeClass {
        case .base: 0
        case .ax1Ax2: -0.0081
        case .ax3Ax4: -0.0183
        case .ax5: -0.0305
        }
    }

    /// The rendered width of `text` at one caption size, in points.
    static func width(of text: String, sizeClass: CaptionSizeClass) -> Double {
        let em = text.reduce(0.0) { $0 + advance($1) } + Double(text.count) * tracking(for: sizeClass)
        return em * sizeClass.captionPointSize
    }

    /// The number of lines `text` occupies, wrapping between words the way `Text` does.
    ///
    /// A single word wider than the dock stays one line: the caption never ellipsises and never
    /// scrolls, so a hypothetical overflow is a horizontal clip, not a new line (§1.6). With the
    /// closed vocabulary the widest fragment is 168 pt at AX5, so that case cannot arise.
    static func lineCount(of text: String,
                          sizeClass: CaptionSizeClass,
                          availableWidth: Double = CaptionMetrics.narrowestDockWidth) -> Int {
        let words = text.split(separator: " ", omittingEmptySubsequences: true)
        guard !words.isEmpty else { return 1 }
        let space = width(of: " ", sizeClass: sizeClass)
        var lines = 1
        var current = 0.0
        for word in words {
            let wordWidth = width(of: String(word), sizeClass: sizeClass)
            if current == 0 {
                current = wordWidth
            } else if current + space + wordWidth <= availableWidth {
                current += space + wordWidth
            } else {
                lines += 1
                current = wordWidth
            }
        }
        return lines
    }

    // MARK: - measured table

    /// Fallback advance for a character the table does not carry: the measured mean of the Latin
    /// lowercase set below. Only reachable if the closed vocabulary grows.
    private static let defaultAdvance: Double = 0.5750

    /// SF Pro Text regular, one character at a time, at 11.5 pt.
    private static let advances: [Character: Double] = [
        "a": 0.5547, "b": 0.6172, "c": 0.5625, "d": 0.6172, "e": 0.5742, "f": 0.3647,
        "g": 0.6123, "h": 0.5913, "i": 0.2500, "j": 0.2495, "k": 0.5459, "l": 0.2559,
        "m": 0.8730, "n": 0.5864, "o": 0.5938, "p": 0.6133, "q": 0.6123, "r": 0.3838,
        "s": 0.5264, "t": 0.3662, "u": 0.5864, "v": 0.5449, "w": 0.7773, "x": 0.5273,
        "y": 0.5459, "z": 0.5420, "A": 0.6768, "B": 0.6602, "C": 0.7188, "D": 0.7295,
        "E": 0.5986, "F": 0.5752, "G": 0.7495, "H": 0.7451, "I": 0.2705, "J": 0.5410,
        "K": 0.6616, "L": 0.5708, "M": 0.8770, "N": 0.7451, "O": 0.7744, "P": 0.6382,
        "Q": 0.7744, "R": 0.6562, "S": 0.6401, "T": 0.6367, "U": 0.7402, "V": 0.6768,
        "W": 0.9707, "X": 0.6816, "Y": 0.6582, "Z": 0.6646, "0": 0.6328, "1": 0.4668,
        "2": 0.6064, "3": 0.6299, "4": 0.6465, "5": 0.6211, "6": 0.6396, "7": 0.5723,
        "8": 0.6416, "9": 0.6396, " ": 0.2842, ".": 0.2998, ",": 0.2998, ";": 0.2998,
        ":": 0.2998, "!": 0.3140, "?": 0.5156, "'": 0.2998, "’": 0.2998, "\"": 0.4805,
        "·": 0.2998, "+": 0.6328, "%": 0.9282, "/": 0.3076, "-": 0.4746, "–": 0.5864,
        "—": 0.8770, "(": 0.3848, ")": 0.3848, "@": 0.9209, "#": 0.6328, "&": 0.7144,
        "_": 0.5864, "*": 0.4746, "=": 0.6328,
    ]
}
