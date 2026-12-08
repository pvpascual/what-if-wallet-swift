import SwiftUI

extension Binding where Value == Bool {
    /// `true` while `optional` holds a value; dismissing sets it back to `nil`.
    init<Wrapped: Sendable>(presenting optional: Binding<Wrapped?>) {
        self.init(
            get: { optional.wrappedValue != nil },
            set: { isPresented in
                if !isPresented { optional.wrappedValue = nil }
            }
        )
    }
}

extension View {
    /// Floating card surface: Liquid Glass on iOS 26+, material on iOS 18 (TRD Section 9.3).
    /// Only for floating cards and controls — list rows and body text stay on solid backgrounds.
    @ViewBuilder func cardSurface(cornerRadius: CGFloat = 24) -> some View {
        if #available(iOS 26, *) {
            self.glassEffect(.regular, in: .rect(cornerRadius: cornerRadius))
        } else {
            self.background(.ultraThinMaterial, in: .rect(cornerRadius: cornerRadius))
        }
    }

    /// Primary actions ("Calculate", "Save Scenario").
    @ViewBuilder func primaryActionStyle() -> some View {
        if #available(iOS 26, *) {
            self.buttonStyle(.glassProminent)
        } else {
            self.buttonStyle(.borderedProminent)
        }
    }

    /// Secondary actions.
    @ViewBuilder func secondaryActionStyle() -> some View {
        if #available(iOS 26, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }

    /// Minimizes the tab bar on scroll where supported.
    @ViewBuilder func minimizeTabBarOnScroll() -> some View {
        if #available(iOS 26, *) {
            self.tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }

    /// Adds a "Done" button above the decimal pad, which has no return key (TRD Section 6.4).
    func decimalPadDoneButton(focus: FocusState<Bool>.Binding) -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focus.wrappedValue = false }
            }
        }
    }
}
