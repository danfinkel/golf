import SwiftUI

/// The app's colors and fonts. Every view reads them from here, so switching
/// the theme in Settings repaints the whole app. The values come from the
/// theme the person picked (`AppTheme`); "Fairway" is the original look,
/// whose colors also live in Assets.xcassets.
enum Theme {
    /// The selected theme. Views that read any `Theme` value re-render when
    /// it changes, because `ThemeStore` is observable.
    static var current: AppTheme { ThemeStore.shared.theme }
    private static var palette: ThemePalette { current.palette }

    static var pine: Color { palette.pine }
    static var ground: Color { palette.ground }
    static var card: Color { palette.card }
    static var fairway: Color { palette.fairway }
    static var flag: Color { palette.flag }
    static var ink: Color { palette.ink }
    /// Practice posts: a second accent, so they read differently from rounds.
    static var range: Color { palette.range }

    /// The deep band behind hero cards, the splash and a round's score.
    static var roundHeader: LinearGradient {
        LinearGradient(colors: [palette.headerTop, palette.headerBottom],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The same band, top to bottom, for full-screen backgrounds.
    static var headerVertical: LinearGradient {
        LinearGradient(colors: [palette.headerTop, palette.headerBottom],
                       startPoint: .top, endPoint: .bottom)
    }

    /// The font family for all text in the theme.
    static var design: Font.Design { current.design }

    /// Big numbers: bold, with digits that line up.
    static func score(_ style: Font.TextStyle = .title) -> Font {
        let font = Font.system(style, design: current.design, weight: .bold).monospacedDigit()
        return current.condensedHeadings ? font.width(.condensed) : font
    }

    /// Screen titles and the wordmark.
    static func display(_ style: Font.TextStyle = .largeTitle) -> Font {
        let font = Font.system(style, design: current.design, weight: .heavy)
        return current.condensedHeadings ? font.width(.condensed) : font
    }
}

/// The five looks someone can pick in Settings.
enum AppTheme: String, CaseIterable, Identifiable {
    case fairway, clubhouse, coastal, desert, nightRange

    var id: String { rawValue }

    var name: String {
        switch self {
        case .fairway: "Fairway"
        case .clubhouse: "Clubhouse"
        case .coastal: "Coastal"
        case .desert: "Desert"
        case .nightRange: "Night Range"
        }
    }

    var blurb: String {
        switch self {
        case .fairway: "Greens and flag yellow, condensed scoreboard numbers"
        case .clubhouse: "Burgundy and brass, classic serif type"
        case .coastal: "Navy and coral, clean system type"
        case .desert: "Terracotta and sage, soft rounded type"
        case .nightRange: "Charcoal and lime, monospaced like a launch monitor"
        }
    }

    var design: Font.Design {
        switch self {
        case .fairway, .coastal: .default
        case .clubhouse: .serif
        case .desert: .rounded
        case .nightRange: .monospaced
        }
    }

    var condensedHeadings: Bool { self == .fairway }

    var palette: ThemePalette {
        switch self {
        case .fairway:
            ThemePalette(
                pine: .accentColor,
                ground: Color("Ground"),
                card: Color("Card"),
                fairway: Color("Fairway"),
                flag: Color("Flag"),
                ink: Color("Ink"),
                range: Color(light: 0x295FA3, dark: 0x78A8E6),
                headerTop: Color(hex: 0x246640),
                headerBottom: Color(hex: 0x0F3321))
        case .clubhouse:
            ThemePalette(
                pine: Color(light: 0x7A1F2B, dark: 0xD98C95),
                ground: Color(light: 0xF5EFE4, dark: 0x1A1214),
                card: Color(light: 0xFFFDF8, dark: 0x271B1E),
                fairway: Color(light: 0xC4A27E, dark: 0x6E5446),
                flag: Color(light: 0xB8862E, dark: 0xE0B458),
                ink: Color(light: 0x2A1A1C, dark: 0xF1E8E3),
                range: Color(light: 0x2F5D62, dark: 0x86C1C6),
                headerTop: Color(hex: 0x7A1F2B),
                headerBottom: Color(hex: 0x3A0E15))
        case .coastal:
            ThemePalette(
                pine: Color(light: 0x1F4E79, dark: 0x7FB2E0),
                ground: Color(light: 0xEEF2F5, dark: 0x0D141B),
                card: Color(light: 0xFFFFFF, dark: 0x16202B),
                fairway: Color(light: 0x8FB3CC, dark: 0x36597A),
                flag: Color(light: 0xE07A4F, dark: 0xF29A72),
                ink: Color(light: 0x0F1E2C, dark: 0xE4ECF3),
                range: Color(light: 0x1F7A70, dark: 0x6FCFC2),
                headerTop: Color(hex: 0x245A8A),
                headerBottom: Color(hex: 0x0C2238))
        case .desert:
            ThemePalette(
                pine: Color(light: 0xB4542D, dark: 0xE88B62),
                ground: Color(light: 0xF6EFE7, dark: 0x1B1410),
                card: Color(light: 0xFFFFFF, dark: 0x2A1F19),
                fairway: Color(light: 0xA3B58F, dark: 0x5B6B4C),
                flag: Color(light: 0xD99A2B, dark: 0xF2C35E),
                ink: Color(light: 0x2E1E16, dark: 0xF3E7DD),
                range: Color(light: 0x3E6E8E, dark: 0x8DB8D6),
                headerTop: Color(hex: 0xA84B27),
                headerBottom: Color(hex: 0x5A2412))
        case .nightRange:
            ThemePalette(
                pine: Color(light: 0x3B7A1A, dark: 0xA6E22E),
                ground: Color(light: 0xEEF0EE, dark: 0x0B0D0C),
                card: Color(light: 0xFFFFFF, dark: 0x171B19),
                fairway: Color(light: 0xA9C99A, dark: 0x30482B),
                flag: Color(light: 0xD81B60, dark: 0xFF5C9D),
                ink: Color(light: 0x121614, dark: 0xE6EEE6),
                range: Color(light: 0x1565C0, dark: 0x5AB0FF),
                headerTop: Color(hex: 0x24302A),
                headerBottom: Color(hex: 0x050807))
        }
    }
}

/// One theme's colors. `pine` is the main accent (buttons, tint), `flag` the
/// highlight, `fairway` the soft fill for bars and chips, `ink` the text.
/// The header colors sit behind white text, so they stay dark in both modes.
struct ThemePalette {
    let pine, ground, card, fairway, flag, ink, range: Color
    let headerTop, headerBottom: Color
}

/// Holds the picked theme and saves it, so it survives relaunches.
@Observable
final class ThemeStore {
    static let shared = ThemeStore()
    static let key = "appTheme"

    var theme: AppTheme {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: Self.key) }
    }

    private init() {
        theme = UserDefaults.standard.string(forKey: Self.key).flatMap(AppTheme.init(rawValue:)) ?? .fairway
    }
}

extension View {
    /// Applies the theme's accent and font family to everything below.
    func themed() -> some View {
        modifier(ThemedModifier())
    }
}

private struct ThemedModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .tint(Theme.pine)
            .fontDesign(Theme.design)
    }
}

extension Color {
    /// A color from a hex number like 0x1F4E79.
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }

    /// A color with separate light and dark mode values.
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { traits in
            UIColor(Color(hex: traits.userInterfaceStyle == .dark ? dark : light))
        })
    }
}

/// The app icon's ball flight, drawn live for the welcome screen.
struct BallFlightMark: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let start = CGPoint(x: w * 0.16, y: h * 0.74)
            let end = CGPoint(x: w * 0.84, y: h * 0.59)
            let control = CGPoint(x: w * 0.46, y: -h * 0.15)
            ZStack {
                Capsule()
                    .fill(Theme.fairway)
                    .frame(width: w * 0.76, height: h * 0.028)
                    .position(x: w * 0.5, y: h * 0.74)
                Path { path in
                    path.move(to: start)
                    path.addQuadCurve(to: end, control: control)
                }
                .stroke(Color.white, style: StrokeStyle(lineWidth: w * 0.05, lineCap: .round))
                Circle()
                    .fill(Theme.flag)
                    .frame(width: w * 0.13, height: w * 0.13)
                    .position(end)
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .background(
            Theme.headerVertical,
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .accessibilityHidden(true)
    }
}
