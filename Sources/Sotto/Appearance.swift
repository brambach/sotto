import SwiftUI

enum SottoDesign {
    static let inset: CGFloat = 20
    static let gap: CGFloat = 12
    static let radius: CGFloat = 12
}

enum GlassStyle: String, CaseIterable, Identifiable {
    case system, clear, tinted, dark
    var id: Self { self }

    var label: String {
        switch self {
        case .system: "Automatic"
        case .clear: "Clear"
        case .tinted: "Tinted"
        case .dark: "Dark"
        }
    }

    @available(macOS 26, *)
    fileprivate var glass: Glass {
        switch self {
        case .system: .regular
        case .clear: .clear
        case .tinted: .regular.tint(.accentColor.opacity(0.24))
        case .dark: .regular.tint(.black.opacity(0.38))
        }
    }
}

extension View {
    func sottoGlass<S: InsettableShape>(_ style: GlassStyle, in shape: S, opaque: Bool = false) -> some View {
        modifier(SottoGlass(style: style, shape: shape, opaque: opaque))
    }
}

private struct SottoGlass<S: InsettableShape>: ViewModifier {
    let style: GlassStyle
    let shape: S
    let opaque: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .foregroundStyle(.primary)
            .background {
                if opaque || reduceTransparency || contrast == .increased {
                    shape.fill(Color(nsColor: .windowBackgroundColor))
                        .overlay(shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.8 : 0.25),
                                                    lineWidth: contrast == .increased ? 1.5 : 0.5))
                } else if #available(macOS 26, *) {
                    // A nonactivating panel can float over any mix of light and dark content.
                    shape.fill(backing)
                        .glassEffect(style.glass, in: shape)
                        .overlay(shape.strokeBorder(.primary.opacity(0.10), lineWidth: 0.5))
                } else {
                    shape.fill(style == .clear ? Material.thin : Material.regular)
                        .overlay(shape.fill(style == .tinted ? Color.accentColor.opacity(0.14) : .clear))
                        .overlay(shape.strokeBorder(.primary.opacity(0.15), lineWidth: 0.5))
                }
            }
            .environment(\.colorScheme, style == .dark ? .dark : scheme)
    }

    private var backing: Color {
        let dark = style == .dark || scheme == .dark
        let base = dark ? Color.black : Color.white
        switch style {
        case .system: return dark ? Color(white: 0.23).opacity(0.49) : .white.opacity(0.8)
        case .clear: return base.opacity(0.58)
        case .tinted: return base.mix(with: .accentColor, by: 0.16).opacity(0.84)
        case .dark: return Color(white: 0.08).opacity(0.8)
        }
    }
}
