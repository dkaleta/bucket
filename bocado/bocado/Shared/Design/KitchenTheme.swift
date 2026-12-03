import CoreText
import SwiftUI

enum KitchenTheme {
    static let paper = Color(red: 0.97, green: 0.96, blue: 0.93)
    static let cream = Color(red: 1, green: 0.993, blue: 0.972)
    static let ink = Color(red: 0.15, green: 0.22, blue: 0.16)
    static let muted = Color(red: 0.34, green: 0.38, blue: 0.32)
    static let sage = Color(red: 0.89, green: 0.91, blue: 0.85)
    static let butter = Color(red: 0.97, green: 0.92, blue: 0.76)
    static let line = Color(red: 0.89, green: 0.87, blue: 0.82)

    // Pantry palette, in the poster style of the recipes: a warm paper, one dark ink and a bright highlight.
    static let surface = Color(hex: 0xF8F3D5)
    static let text = Color(hex: 0x43552D)
    /// Fills behind light text and tints controls, so it has to stay dark.
    static let accent = text
    /// Decorative fill behind ink-coloured content. Too light to carry text on the paper.
    static let highlight = Color(hex: 0xEFC32D)
    static let fill = Color(hex: 0xEEE7C0)
    static let secondary = Color(hex: 0x5F6E48)
    static let hairline = Color(hex: 0xE1DAB4)
}

struct KitchenHeading: View {
    let title: Text
    let subtitle: String

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 47

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            title
                .font(.system(size: titleSize, weight: .medium, design: .serif))
                .tracking(-1.9)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(KitchenTheme.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Font {
    /// The one size every poster title is set in, whatever its length.
    static let posterTitle = tanker(size: 56)

    /// Tanker (Fontshare) display face, used for poster titles.
    static func tanker(size: CGFloat, relativeTo style: TextStyle = .largeTitle) -> Font {
        .custom(tankerName, size: size, relativeTo: style)
    }

    private static let tankerName: String = {
        if let url = Bundle.main.url(forResource: "Tanker-Regular", withExtension: "otf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return "Tanker-Regular"
    }()
}
