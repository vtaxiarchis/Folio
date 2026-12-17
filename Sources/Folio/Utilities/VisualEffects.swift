import SwiftUI

/// Shared visual-effect helpers.
///
/// On macOS 26 and later these use Liquid Glass (`glassEffect`, glass button styles). Older
/// macOS versions fall back to materials, gradients and shadows that keep the same visual language.
extension View {
    @ViewBuilder
    func folioGlass<S: InsettableShape>(
        in shape: S,
        tint: Color? = nil,
        interactive: Bool = false
    ) -> some View {
        if #available(macOS 26.0, *) {
            let base: Glass = tint.map { Glass.regular.tint($0) } ?? Glass.regular
            self.glassEffect(base.interactive(interactive), in: shape)
        } else {
            self
                .background(.ultraThinMaterial, in: shape)
                .background(tint ?? Color.clear, in: shape)
                .overlay(shape.strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75))
                .shadow(color: .black.opacity(0.10), radius: 8, x: 0, y: 2)
        }
    }

    @ViewBuilder
    func folioProminentButton() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    func folioGlassButton() -> some View {
        if #available(macOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }
}
