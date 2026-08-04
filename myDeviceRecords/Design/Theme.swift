//
//  Theme.swift
//  myDeviceRecords
//
//  Shared visual language: surfaces, gradients, typography helpers.
//

import SwiftUI

enum Theme {
    static let accent = Color(red: 0.29, green: 0.44, blue: 0.98)
    static let accentSecondary = Color(red: 0.55, green: 0.35, blue: 0.98)

    static let brandGradient = LinearGradient(
        colors: [accent, accentSecondary],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static func gradient(_ color: Color) -> LinearGradient {
        LinearGradient(
            colors: [color, color.opacity(0.65)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static let cardCornerRadius: CGFloat = 22
}

// MARK: - Surfaces

/// The standard raised surface used by every card in the app.
struct CardSurface: ViewModifier {
    var cornerRadius: CGFloat = Theme.cardCornerRadius
    var padding: CGFloat = 16

    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.background.secondary)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        .white.opacity(colorScheme == .dark ? 0.10 : 0.65),
                                        .white.opacity(0.02)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1
                            )
                    }
                    .shadow(
                        color: .black.opacity(colorScheme == .dark ? 0.35 : 0.07),
                        radius: 14, x: 0, y: 6
                    )
            }
    }
}

extension View {
    func cardSurface(cornerRadius: CGFloat = Theme.cardCornerRadius, padding: CGFloat = 16) -> some View {
        modifier(CardSurface(cornerRadius: cornerRadius, padding: padding))
    }

    /// Ambient wash behind scrollable screens so cards have something to sit on.
    func ambientBackground() -> some View {
        background {
            ZStack {
                Color.groupedBackground
                RadialGradient(
                    colors: [Theme.accent.opacity(0.22), .clear],
                    center: .init(x: 0.1, y: -0.05),
                    startRadius: 0, endRadius: 520
                )
                RadialGradient(
                    colors: [Theme.accentSecondary.opacity(0.18), .clear],
                    center: .init(x: 1.05, y: 0.12),
                    startRadius: 0, endRadius: 460
                )
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: - Typography

extension View {
    /// Rounded, tabular figures — keeps counters from shifting as they animate.
    func metricFont(_ size: CGFloat, weight: Font.Weight = .bold) -> some View {
        font(.system(size: size, weight: weight, design: .rounded))
            .monospacedDigit()
    }
}

// MARK: - Section header

struct SectionHeader: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    var tint: Color = Theme.accent

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
