import SwiftUI
import UIKit

enum DiagnosticJSONTheme {
    static let fontSize: CGFloat = 12
    static let lineSpacing: CGFloat = 4
    static let indentationWidth: CGFloat = 14
    static let guideInset: CGFloat = 3
    static let maximumIndentedDepth = 12

    private static let guideUIColors: [UIColor] = [UIColor.systemBlue, .systemGreen, .systemOrange, .systemPurple, .systemPink, .systemTeal]
        .map { $0.withAlphaComponent(0.4) }

    private static let keyUIColor = dynamicColor(light: 0x1F5FAE, dark: 0x7CB4FF)
    private static let stringUIColor = dynamicColor(light: 0x0D7A3E, dark: 0x7EE2A8)
    private static let numberUIColor = dynamicColor(light: 0xB45309, dark: 0xF5B971)
    private static let literalUIColor = dynamicColor(light: 0x7C3AED, dark: 0xC4A7FF)
    private static let punctuationUIColor = dynamicColor(light: 0x7A8291, dark: 0x8B93A0)

    static func uiColor(for tokenKind: DiagnosticJSONTokenKind) -> UIColor {
        switch tokenKind {
        case .key: return keyUIColor
        case .string: return stringUIColor
        case .number: return numberUIColor
        case .literal: return literalUIColor
        case .punctuation: return punctuationUIColor
        }
    }

    static func color(for tokenKind: DiagnosticJSONTokenKind) -> Color {
        Color(uiColor(for: tokenKind))
    }

    private static func fontWeight(for tokenKind: DiagnosticJSONTokenKind) -> UIFont.Weight {
        tokenKind == .key ? .semibold : .regular
    }

    static func font(for tokenKind: DiagnosticJSONTokenKind) -> Font {
        .system(size: fontSize, weight: tokenKind == .key ? .semibold : .regular, design: .monospaced)
    }

    static func uiFont(for tokenKind: DiagnosticJSONTokenKind) -> UIFont {
        .monospacedSystemFont(ofSize: fontSize, weight: fontWeight(for: tokenKind))
    }

    static func indentation(forDepth depth: Int) -> CGFloat {
        CGFloat(indentedDepth(of: depth)) * indentationWidth
    }

    static func indentedDepth(of depth: Int) -> Int {
        min(depth, maximumIndentedDepth)
    }

    static func guideUIColor(forLevel level: Int) -> UIColor {
        guideUIColors[level % guideUIColors.count]
    }

    static func guideColor(forLevel level: Int) -> Color {
        Color(guideUIColor(forLevel: level))
    }

    private static func dynamicColor(light lightHex: UInt32, dark darkHex: UInt32) -> UIColor {
        UIColor { traitCollection in
            makeColor(hex: traitCollection.userInterfaceStyle == .dark ? darkHex : lightHex)
        }
    }

    private static func makeColor(hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
