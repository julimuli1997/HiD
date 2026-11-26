import SwiftUI

/// Design tokens from spec §14. "Roles in, paint out": components ask for a role and one
/// resolver returns paint, so a label can never be drawn in its own fill colour.
enum Theme {

    // MARK: §14.1 colour (semantic, both schemes)

    enum Role {
        case speakerA
        case speakerB
        case danger
        case warn
        case neutral
        case ok
    }

    struct Paint {
        let fill: Color
        let ink: Color
        let border: Color
        let tint: Color
    }

    static func paint(_ role: Role, _ scheme: ColorScheme) -> Paint {
        let dark = scheme == .dark
        switch role {
        case .speakerA:
            return Paint(
                fill: dark ? Color(hex: 0x5CC8DA) : Color(hex: 0x0B6373),
                ink: dark ? Color(hex: 0x06222A) : .white,
                border: Color(hex: dark ? 0x3A3A44 : 0xCFCFD8),
                tint: Color(hex: dark ? 0x123038 : 0xE4F0F2)
            )
        case .speakerB:
            return Paint(
                fill: dark ? Color(hex: 0xE8A75C) : Color(hex: 0x8A4A0F),
                ink: dark ? Color(hex: 0x29190A) : .white,
                border: Color(hex: dark ? 0x3A3A44 : 0xCFCFD8),
                tint: Color(hex: dark ? 0x3A2814 : 0xF7EDE2)
            )
        case .danger:
            return Paint(
                fill: dark ? Color(hex: 0xFF9A90) : Color(hex: 0xA8261D),
                ink: dark ? Color(hex: 0x3A1D1B) : .white,
                border: Color(hex: 0xA8261D),
                tint: Color(hex: dark ? 0x3A1D1B : 0xFBEAE8)
            )
        case .warn:
            return Paint(
                fill: dark ? Color(hex: 0xF0C86A) : Color(hex: 0x7A5300),
                ink: dark ? Color(hex: 0x33280F) : .white,
                border: Color(hex: 0x7A5300),
                tint: Color(hex: dark ? 0x33280F : 0xFFF4D6)
            )
        case .ok:
            return Paint(
                fill: dark ? Color(hex: 0x6FD394) : Color(hex: 0x1B6B3F),
                ink: dark ? Color(hex: 0x0E0E11) : .white,
                border: Color(hex: 0x1B6B3F),
                tint: Color(hex: dark ? 0x12281B : 0xE8F5EC)
            )
        case .neutral:
            return Paint(
                fill: card(scheme),
                ink: inkSecondary(scheme),
                border: separator(scheme),
                tint: panel(scheme)
            )
        }
    }

    static func appBackground(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0x0E0E11 : 0xF2F2F7) }
    static func card(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0x1B1B20 : 0xFFFFFF) }
    static func panel(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0x242429 : 0xECECF3) }
    static func inkPrimary(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0xF3F2F7 : 0x111114) }
    static func inkSecondary(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0xB7B6C0 : 0x4E4E57) }
    static func inkTertiary(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0x8E8D99 : 0x6B6A74) }
    static func separator(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0x3A3A44 : 0xCFCFD8) }
    static func borderControl(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0x8B8A96 : 0x8A8994) }

    // MARK: §14.5 chat surface — the thread is the card now, so the bubbles carry the paint

    /// The conversation background: iMessage white (black in dark), not the grouped grey.
    static func thread(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0x000000 : 0xFFFFFF) }

    /// Incoming bubble (speaker A): system-grey, left side.
    static func bubbleIn(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? 0x26262B : 0xE9E9EB) }
    /// Outgoing bubble (speaker B): **4.95:1** with white ink. iMessage's #0B84FF measures
    /// 3.65:1, which fails the §12.5 floor for body text, so the shipped blue is two steps
    /// deeper. Same hue to the eye, legal at 17 pt.
    static func bubbleOut(_ scheme: ColorScheme) -> Color { Color(hex: 0x0B6FD4) }

    static func bubbleFill(_ role: Role, _ scheme: ColorScheme) -> Color {
        role == .speakerB ? bubbleOut(scheme) : bubbleIn(scheme)
    }

    static func bubbleInk(_ role: Role, _ scheme: ColorScheme) -> Color {
        role == .speakerB ? .white : Color(hex: scheme == .dark ? 0xF3F2F7 : 0x111114)
    }

    /// The original utterance inside the bubble: 7.4:1 on the grey bubble, 4.95:1 on the
    /// blue one. Hierarchy is carried by size and weight, never by a failing tint.
    static func bubbleOriginalInk(_ role: Role, _ scheme: ColorScheme) -> Color {
        role == .speakerB ? .white : Color(hex: scheme == .dark ? 0xC9C8D2 : 0x4C4C4F)
    }

    static func bubbleHairline(_ role: Role, _ scheme: ColorScheme) -> Color {
        role == .speakerB ? Color(hex: 0x4E96DF) : Color(hex: scheme == .dark ? 0x3C3C42 : 0xD3D3D7)
    }

    /// Replay disc inside the bubble (white 26 % over the blue, ink 12 % over the grey).
    static func bubbleControl(_ role: Role, _ scheme: ColorScheme) -> Color {
        role == .speakerB ? Color(hex: 0x4E96DF) : Color(hex: scheme == .dark ? 0x424247 : 0xD5D5D7)
    }

    /// Listening ghost: a tinted, dashed bubble (never a solid one — nothing has been said).
    static func bubbleGhostFill(_ scheme: ColorScheme) -> Color {
        Color(hex: scheme == .dark ? 0x0E2033 : 0xEAF2FC)
    }

    static func bubbleGhostBorder(_ scheme: ColorScheme) -> Color {
        Color(hex: scheme == .dark ? 0x2E6FA8 : 0x7FB2E5)
    }


    // MARK: §13.1 grid and §14.2 radii

    static let pageMargin: CGFloat = 16
    static let contentColumn: CGFloat = 358
    static let turnGap: CGFloat = 10
    static let cardRadius: CGFloat = 22
    static let panelRadius: CGFloat = 14
    static let talkButtonRadius: CGFloat = 22
    static let bannerRadius: CGFloat = 16
    static let sheetRadius: CGFloat = 26
    static let minHit: CGFloat = 44

    // MARK: §14.5 bubble geometry (390 pt reference)

    /// Bubbles hug their text and stop at 300 pt — 268 pt of measure after the 14 pt insets.
    static let bubbleMaxWidth: CGFloat = 300
    static let bubbleRadius: CGFloat = 20
    /// The corner the tail grows out of is squared to 6 pt; the other three stay 20.
    static let bubbleTailRadius: CGFloat = 6
    static let bubbleTailWidth: CGFloat = 8
    static let bubbleTailHeight: CGFloat = 16
    /// 2 pt inside a run of the same speaker, 10 pt between speakers.
    static let bubbleRunGap: CGFloat = 2
    static let bubbleGap: CGFloat = 10
    /// Time separator between turns more than five minutes apart.
    static let separatorGap: TimeInterval = 300

    // MARK: §14.4 motion

    static func cardInsertAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? .linear(duration: 0.12) : .spring(response: 0.40, dampingFraction: 0.86)
    }

    static func dockMorphAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? .linear(duration: 0.12) : .spring(response: 0.34, dampingFraction: 0.86)
    }

    static func targetRevealAnimation(reduceMotion: Bool) -> Animation? {
        reduceMotion ? .linear(duration: 0.12) : .spring(response: 0.35, dampingFraction: 0.90)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}
