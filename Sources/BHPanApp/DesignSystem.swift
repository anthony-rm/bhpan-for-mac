import SwiftUI

/// Shared Lightfast visual scale (Keepers, Shrinkers, Glimmers). Keep radii,
/// spacing, control sizes and motion on this scale instead of introducing
/// one-off values.
enum DesignRadius {
    /// Row highlights, compact chips, small inset controls.
    static let small: CGFloat = 8
    /// Inset media, fields and compact panels.
    static let medium: CGFloat = 12
    /// Cards, panels and popovers.
    static let card: CGFloat = 16
    /// Floating bars and banners.
    static let bar: CGFloat = 22
    /// Full-window glass sheets.
    static let sheet: CGFloat = 28
}

enum DesignSpacing {
    static let hair: CGFloat = 4
    static let tight: CGFloat = 6
    static let small: CGFloat = 8
    static let medium: CGFloat = 12
    static let large: CGFloat = 16
    static let xl: CGFloat = 20
    static let section: CGFloat = 24
    static let modalMargin: CGFloat = 28
    static let chromeTop: CGFloat = 36
}

enum DesignSize {
    static let compactButton: CGFloat = 30
    static let overlayButton: CGFloat = 36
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
    static let surface = Color.primary.opacity(0.04)
    static let hairline = Color.primary.opacity(0.08)
    static let divider = Color.primary.opacity(0.07)
    static let chip = Color.primary.opacity(0.12)
    static let selectedFill = Color.primary.opacity(0.09)
    static let brandTint = AppTheme.brand.opacity(0.12)
    static let danger = Color.red
    static let disabled = Color.secondary.opacity(0.45)

    static func tint(_ color: Color) -> Color { color.opacity(0.12) }
}

/// Keynote-like springs shared with the Lightfast suite: quick responses, never
/// bouncy past the edges. Callers gate every use with the accessibility Reduce
/// Motion environment.
enum DesignMotion {
    static let standard = Animation.spring(response: 0.34, dampingFraction: 0.86)
    static let gentle = Animation.spring(response: 0.44, dampingFraction: 0.86)
    static let settle = Animation.spring(response: 0.38, dampingFraction: 0.86)
    static let quick = Animation.spring(response: 0.32, dampingFraction: 0.86)
    static let tint = Animation.easeInOut(duration: 0.35)
    static let fade = Animation.easeInOut(duration: 0.22)
}
