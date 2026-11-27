import SwiftUI

#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Exact sRGB artwork colors and the contrast-adjusted roles used by the interface.
enum BrandColor {
    static let graphite = 0x222624
    static let limestone = 0xF5F3EE
    static let stone = 0xD6D0C4
    static let sage = 0x858F82
    static let bronze = 0xA88C68

    static let background = adaptive(limestone, 0x1C201E)
    static let secondaryBackground = adaptive(0xEDE9E1, graphite)
    static let surface = adaptive(0xFBF9F5, 0x2A2F2C)
    static let primaryText = adaptive(graphite, limestone)
    static let secondaryText = adaptive(0x565C54, 0xC9C5BA)
    static let tertiaryText = adaptive(0x61665B, 0xB7B5A8)
    static let separator = adaptive(stone, 0x424A44, increased: (0x77776A, 0xA2A498))
    static let selection = adaptive(0xE5E0D5, 0x373F38)
    static let accent = adaptive(0x3F5448, 0xCBD9CC)
    static let positive = adaptive(0x3F5C47, 0xAFC9AD)
    static let warning = adaptive(0x7A5028, 0xE4BA87)
    static let critical = adaptive(0x8F3A30, 0xF0A29B)
    static let disabled = adaptive(0x6D7167, 0xADAEA3)
    static let detail = adaptive(bronze, 0xBBA27E, increased: (0x7A5028, 0xE4BA87))

    private static func adaptive(_ light: Int, _ dark: Int, increased: (Int, Int)? = nil) -> Color {
        #if os(macOS)
        Color(nsColor: NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.accessibilityHighContrastDarkAqua, .accessibilityHighContrastAqua, .darkAqua, .aqua])
            let darkMode = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
            let highContrast = match == .accessibilityHighContrastDarkAqua || match == .accessibilityHighContrastAqua
            let color = highContrast ? (increased ?? (light, dark)) : (light, dark)
            let (red, green, blue) = channels(darkMode ? color.1 : color.0)
            return NSColor(srgbRed: red, green: green, blue: blue, alpha: 1)
        })
        #else
        Color(uiColor: UIColor { traits in
            let color = traits.accessibilityContrast == .high ? (increased ?? (light, dark)) : (light, dark)
            let (red, green, blue) = channels(traits.userInterfaceStyle == .dark ? color.1 : color.0)
            return UIColor(red: red, green: green, blue: blue, alpha: 1)
        })
        #endif
    }

    private static func channels(_ hex: Int) -> (CGFloat, CGFloat, CGFloat) {
        (CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255)
    }
}

enum RecordSpacing {
    static let tight: CGFloat = 4
    static let row: CGFloat = 8
    static let label: CGFloat = 12
    static let section: CGFloat = 20
    static let page: CGFloat = 28
    static let thumbnailRadius: CGFloat = 6
}

extension View {
    func recordList(maxWidth: CGFloat = 760) -> some View {
        #if os(macOS)
        self
            .listStyle(.inset(alternatesRowBackgrounds: false))
            .contentMargins(.horizontal, RecordSpacing.section, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .background(BrandColor.background)
        #else
        self
            .listStyle(.insetGrouped)
            .listSectionSpacing(RecordSpacing.label)
            .scrollContentBackground(.hidden)
            .frame(maxWidth: maxWidth)
            .frame(maxWidth: .infinity)
            .background(BrandColor.background)
        #endif
    }

    func recordForm() -> some View {
        scrollContentBackground(.hidden)
            .background(BrandColor.background)
    }

    func recordRowSurface() -> some View {
        #if os(macOS)
        self
        #else
        listRowBackground(BrandColor.surface)
        #endif
    }

    func recordHeadingRow() -> some View {
        listRowBackground(BrandColor.background)
            .listRowSeparator(.hidden)
    }
}
