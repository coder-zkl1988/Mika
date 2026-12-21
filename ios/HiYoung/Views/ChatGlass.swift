import SwiftUI

/// Keep the material behind the controls so changing transparency doesn't replace a focused field.
struct ChatGlass: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var cornerRadius: CGFloat = 15

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if #available(iOS 26.0, *), !reduceTransparency {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            Group {
                if reduceTransparency {
                    shape.fill(Brand.paper)
                } else {
                    shape.fill(.regularMaterial)
                }
            }
            .overlay(shape.strokeBorder(Brand.hair))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
        }
    }
}
