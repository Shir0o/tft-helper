import SwiftUI

// MARK: - Button styles

/// Filled or outlined rounded button. Used for every labelled control.
struct FilledButtonStyle: ButtonStyle {
    var fill: Color
    var foreground: Color
    var outline: Color?
    var height: CGFloat = 36
    var horizontalPadding: CGFloat = 12
    var radius: CGFloat = 10
    var expands = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        configuration.label
            .lineLimit(1)
            .padding(.horizontal, horizontalPadding)
            .frame(minWidth: 28, maxWidth: expands ? .infinity : nil)
            .frame(height: height)
            .foregroundStyle(foreground)
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(outline ?? .clear, lineWidth: 1) }
            .contentShape(shape)
            .modifier(PressFeedback(isPressed: configuration.isPressed, dimsWhenDisabled: true))
            .modifier(FocusRing(shape: AnyShape(shape)))
    }
}

/// Adds only hit shape, press feedback and focus ring; the label draws itself.
/// It never fades when disabled, because names must stay readable.
struct BareButtonStyle: ButtonStyle {
    var shape: AnyShape

    init<S: Shape>(_ shape: S) {
        self.shape = AnyShape(shape)
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(shape)
            .modifier(PressFeedback(isPressed: configuration.isPressed, dimsWhenDisabled: false))
            .modifier(FocusRing(shape: shape))
    }
}

private struct PressFeedback: ViewModifier {
    let isPressed: Bool
    let dimsWhenDisabled: Bool
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.opacity(opacity)
    }

    private var opacity: Double {
        if dimsWhenDisabled && !isEnabled { return 0.45 }
        return isPressed ? 0.75 : 1
    }
}

private struct FocusRing: ViewModifier {
    let shape: AnyShape
    @Environment(\.isFocused) private var isFocused
    @Environment(\.palette) private var palette

    func body(content: Content) -> some View {
        content
            .contentShape(.focusEffect, shape)
            .overlay {
                if isFocused {
                    shape
                        .stroke(palette.focus, lineWidth: 3)
                        .padding(-2)
                        .allowsHitTesting(false)
                }
            }
    }
}

// MARK: - Stepper

/// "− 9 +" as in the mockups, with real buttons and spoken names.
struct CountStepper: View {
    let name: String
    let display: String
    let canDecrease: Bool
    let canIncrease: Bool
    let height: CGFloat
    let change: (Int) -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 0) {
            stepButton("minus", label: "\(name)減一", delta: -1, enabled: canDecrease)
            Text(display)
                .ui(15, .bold, digits: true)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 24)
                .accessibilityLabel("\(name) \(display)")
            stepButton("plus", label: "\(name)加一", delta: 1, enabled: canIncrease)
        }
        .foregroundStyle(palette.text)
        .background(palette.control, in: RoundedRectangle(cornerRadius: 10))
    }

    private func stepButton(_ symbol: String, label: String, delta: Int, enabled: Bool) -> some View {
        Button {
            change(delta)
        } label: {
            Image(systemName: symbol)
                .ui(13, .bold)
                .frame(width: 14)
        }
        .buttonStyle(FilledButtonStyle(fill: .clear, foreground: palette.text, height: height, horizontalPadding: 9))
        .disabled(!enabled)
        .accessibilityLabel(label)
        .help(label)
    }
}

// MARK: - Menu label

/// Label for menus that look like the mockup's select boxes.
struct SelectLabel: View {
    let title: String

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .ui(14, .medium)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down")
                .ui(11, .bold)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Notice

/// Inline message with an optional action and an optional close button.
struct NoticeView: View {
    let symbol: String
    let title: String
    var message: String?
    let tint: Color
    var actionTitle: String?
    var action: (() -> Void)?
    var dismiss: (() -> Void)?
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .ui(16, .bold)
                .foregroundStyle(tint)
                .accessibilityHidden(true)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 8) {
                texts
                actionButton
            }
            Spacer(minLength: 0)
            closeButton
        }
        .padding(12)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(tint, lineWidth: 1)
        }
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .ui(14, .bold)
                .foregroundStyle(palette.text)
            if let message {
                Text(message)
                    .ui(13)
                    .foregroundStyle(palette.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private var actionButton: some View {
        if let actionTitle, let action {
            Button(action: action) {
                Text(actionTitle).ui(13, .bold)
            }
            .buttonStyle(FilledButtonStyle(fill: palette.accent, foreground: palette.onAccent, height: 32))
        }
    }

    @ViewBuilder
    private var closeButton: some View {
        if let dismiss {
            Button(action: dismiss) {
                Image(systemName: "xmark").ui(12, .bold)
            }
            .buttonStyle(FilledButtonStyle(fill: .clear, foreground: palette.text, height: 28, horizontalPadding: 8))
            .accessibilityLabel("關閉訊息")
            .help("關閉訊息")
        }
    }
}
