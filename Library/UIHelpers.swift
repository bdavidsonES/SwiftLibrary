import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Adaptive card background: light in light mode, dark in dark mode.
var adaptiveCardBackground: Color {
    #if os(macOS)
    return Color(nsColor: .windowBackgroundColor)
    #else
    return Color(uiColor: .systemBackground)
    #endif
}

// MARK: - Collection theming (mirrors variables.scss / styles.scss)

/// Darkens a color for dark mode; returns it unchanged in light mode.
func darkModeAdjusted(_ color: Color, _ scheme: ColorScheme) -> Color {
    guard scheme == .dark else { return color }
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    #if os(macOS)
    let c = NSColor(color).usingColorSpace(.sRGB) ?? NSColor(color)
    c.getRed(&r, green: &g, blue: &b, alpha: &a)
    #else
    UIColor(color).getRed(&r, green: &g, blue: &b, alpha: &a)
    #endif
    return Color(red: r * 0.35, green: g * 0.35, blue: b * 0.35, opacity: a)
}

func headerColor(for collectionKey: String) -> Color {
    switch collectionKey {
    case "ND": return Color(red: 1.0, green: 215.0 / 255.0, blue: 0, opacity: 0.9)
    case "HB": return Color(red: 103.0 / 255.0, green: 168.0 / 255.0, blue: 241.0 / 255.0, opacity: 0.9)
    case "DG", "BG": return Color(red: 143.0 / 255.0, green: 188.0 / 255.0, blue: 143.0 / 255.0, opacity: 0.9)
    case "BB": return Color(red: 176.0 / 255.0, green: 135.0 / 255.0, blue: 243.0 / 255.0, opacity: 0.9)
    default: return adaptiveCardBackground.opacity(0.8)
    }
}

/// Per-collection "card" fill used by .booknumber circles and mat-cards in the
/// Angular app (variables.scss $xx-card).
func bookCardColor(for collectionKey: String) -> Color {
    switch collectionKey {
    case "ND": return Color(red: 135 / 255, green: 206 / 255, blue: 250 / 255, opacity: 0.9)
    case "HB": return Color(red: 210 / 255, green: 180 / 255, blue: 140 / 255, opacity: 0.9)
    case "DG": return Color(red: 226 / 255, green: 139 / 255, blue: 238 / 255, opacity: 0.9)
    case "BG": return Color(red: 222 / 255, green: 184 / 255, blue: 135 / 255, opacity: 0.9)
    case "BB": return Color(red: 210 / 255, green: 105 / 255, blue: 30 / 255, opacity: 0.9)
    default: return Color.white.opacity(0.8)
    }
}

/// Per-collection dark color used for the .booknumber border/text and card text
/// (variables.scss $xx-dark).
func bookDarkColor(for collectionKey: String) -> Color {
    switch collectionKey {
    case "ND": return Color(red: 80 / 255, green: 62 / 255, blue: 5 / 255)
    case "HB", "BB": return Color(red: 23 / 255, green: 41 / 255, blue: 94 / 255)
    case "DG": return Color(red: 6 / 255, green: 53 / 255, blue: 6 / 255)
    case "BG": return Color(red: 77 / 255, green: 50 / 255, blue: 9 / 255)
    default: return .black
    }
}

/// Per-collection light color (variables.scss $xx-light), used for the
/// .booknumber border/text in dark mode where the dark variant would vanish.
func bookLightColor(for collectionKey: String) -> Color {
    switch collectionKey {
    case "ND": return Color(red: 250 / 255, green: 209 / 255, blue: 76 / 255)
    case "HB": return Color(red: 156 / 255, green: 187 / 255, blue: 245 / 255)
    case "DG": return Color(red: 143 / 255, green: 188 / 255, blue: 143 / 255)
    default: return .white
    }
}

// MARK: - Small building blocks

/// Circular O/F badge (mirrors .badge in styles.scss).
struct BadgeView: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.white)
            .frame(minWidth: 20, minHeight: 20)
            .padding(2)
            .background(color, in: Circle())
    }
}

extension View {
    /// Glass content card (mirrors .pageframe; Liquid Glass on iOS 26+/macOS 26+).
    func pageFrame() -> some View {
        padding(12)
            .glassEffect(in: .rect(cornerRadius: 12))
    }
}

/// Page backdrop: collection background image with a light scrim (mirrors .backdrop/.scrim).
struct Backdrop<Content: View>: View {
    let collectionKey: String
    @ViewBuilder let content: Content

    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let small = sizeClass == .compact
        GeometryReader { geo in
            let isSmall = geo.size.width < 600 || small
            // The image lives in .background so it can never drive layout:
            // as a ZStack layer, its aspect ratio made the container grow to
            // width x imageAspect, overflowing the window bottom by an amount
            // that grew with window width (cutting off the last table rows).
            content
                .background {
                    ZStack {
                        AsyncImage(url: URL(string: ImageService.backgroundImagePath(forCollection: collectionKey, small: isSmall))) { phase in
                            if let image = phase.image {
                                image
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                            } else {
                                Color.gray.opacity(0.2)
                            }
                        }
                        adaptiveCardBackground.opacity(0.6)
                    }
                    .ignoresSafeArea()
                }
        }
    }
}

/// Text field bound to an optional Int (number pad on iOS).
struct OptionalIntField: View {
    let label: String
    @Binding var value: Int?

    var body: some View {
        TextField(label, text: Binding(
            get: { value.map { String($0) } ?? "" },
            set: { value = Int($0.trimmingCharacters(in: .whitespaces)) }
        ))
        #if os(iOS)
        .keyboardType(.numberPad)
        #endif
    }
}

/// Labeled row used in the book detail cards: "Label  value".
struct InfoRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value)
        }
    }
}

/// Simple wrapping flow layout for the tag chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = FlowResult(in: proposal.width ?? 0, subviews: subviews, spacing: spacing)
        return result.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x,
                                      y: bounds.minY + result.positions[index].y),
                          proposal: .unspecified)
        }
    }

    struct FlowResult {
        var size: CGSize = .zero
        var positions: [CGPoint] = []

        init(in maxWidth: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
            for subview in subviews {
                let size = subview.sizeThatFits(.unspecified)
                if x + size.width > maxWidth, x > 0 {
                    x = 0
                    y += rowHeight + spacing
                    rowHeight = 0
                }
                positions.append(CGPoint(x: x, y: y))
                rowHeight = max(rowHeight, size.height)
                x += size.width + spacing
                self.size = CGSize(width: max(self.size.width, x - spacing), height: max(self.size.height, y + rowHeight))
            }
        }
    }
}
