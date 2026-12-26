import SwiftUI

/// App-wide geometry and translucency scale. One role, one value: corners,
/// spacing, control sizes and fill/stroke opacities come from here instead of
/// per-view literals.
enum DesignRadius {
    static let row: CGFloat = 8
    static let inset: CGFloat = 12
    static let card: CGFloat = 16
    static let bar: CGFloat = 22
}

enum DesignSpacing {
    static let hairline: CGFloat = 2
    static let tight: CGFloat = 4
    static let compact: CGFloat = 6
    static let base: CGFloat = 8
    static let medium: CGFloat = 12
    static let wide: CGFloat = 16
    static let section: CGFloat = 24
    static let chromeTop: CGFloat = 36
    static let windowEdge: CGFloat = 20
    static let windowBottom: CGFloat = 20
}

enum DesignSize {
    static let rowIcon: CGFloat = 24
    static let headerTile: CGFloat = 36
    static let dialogTile: CGFloat = 40
    static let rowAction: CGFloat = 24
    static let progressBar: CGFloat = 80
    static let statusDot: CGFloat = 6
    static let sidebarGlyph: CGFloat = 18
    static let emptyGlyph: CGFloat = 24
    static let glyphSmall: CGFloat = 13
    static let glyphMedium: CGFloat = 15
    static let glyphLarge: CGFloat = 17
}

enum DesignFont {
    static let display = Font.system(size: 32, weight: .bold)
    static let title = Font.system(size: 24, weight: .semibold)
    static let pageTitle = Font.system(size: 21, weight: .semibold)
}

enum DesignPalette {
    static let fill = Color.primary.opacity(0.05)
    static let hairline = Color.primary.opacity(0.08)
    static let chip = Color.primary.opacity(0.12)
    static let brandTint = AppTheme.brand.opacity(0.12)
    static let danger = Color.red
    static let disabled = Color.secondary.opacity(0.45)

    static func tint(_ color: Color) -> Color { color.opacity(0.12) }
}
