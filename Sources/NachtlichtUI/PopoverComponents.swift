import SwiftUI

// The popover's building blocks, in the style of Control Center: a thick slider with its icon and
// value inside, switch rows, menu-like rows and grey pills. Sizes match Control Center by eye.

/// The horizontal inset every popover row shares, so titles, sliders and headings line up.
let popoverInset: CGFloat = 14

/// A Control Center slider: a capsule filled from the left to the value, the symbol inside at the
/// left, the value text inside at the right. Drag or click anywhere to set; arrow keys step it when
/// focused; VoiceOver adjusts it in twentieths of the range.
struct ControlSlider: View {
    @Binding var value: Double
    let range: ClosedRange<Double>
    let systemImage: String
    var imageTint: Color?
    let valueText: String
    let accessibilityLabel: String
    let accessibilityValue: String

    @FocusState private var focused: Bool

    static let height: CGFloat = 24

    init(
        value: Binding<Double>, in range: ClosedRange<Double>, systemImage: String, imageTint: Color? = nil,
        valueText: String, accessibilityLabel: String, accessibilityValue: String
    ) {
        _value = value
        self.range = range
        self.systemImage = systemImage
        self.imageTint = imageTint
        self.valueText = valueText
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityValue = accessibilityValue
    }

    private var span: Double { range.upperBound - range.lowerBound }
    private var fraction: Double { span > 0 ? min(max((value - range.lowerBound) / span, 0), 1) : 0 }

    var body: some View {
        GeometryReader { geo in
            let fill = geo.size.width * fraction
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.primary.opacity(0.14))
                content(onFill: false)
                Rectangle().fill(Color.white.opacity(0.9)).frame(width: fill)
                // The same content again in a dark colour, shown only where the fill lies under it,
                // so icon and value stay legible whichever side of the fill edge they are on.
                content(onFill: true)
                    .mask(alignment: .leading) { Rectangle().frame(width: fill) }
            }
            .clipShape(Capsule())
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    guard geo.size.width > 0 else { return }
                    let f = min(max(drag.location.x / geo.size.width, 0), 1)
                    value = range.lowerBound + f * span
                })
        }
        .frame(height: Self.height)
        .overlay(Capsule().strokeBorder(Color.accentColor, lineWidth: 2).opacity(focused ? 1 : 0))
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .downArrow]) { _ in
            nudge(-1)
            return .handled
        }
        .onKeyPress(keys: [.rightArrow, .upArrow]) { _ in
            nudge(1)
            return .handled
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(accessibilityValue)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: nudge(1)
            case .decrement: nudge(-1)
            @unknown default: break
            }
        }
    }

    private func content(onFill: Bool) -> some View {
        let ink: Color = onFill ? Color.black.opacity(0.75) : Color.primary
        return HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(imageTint ?? ink)
                .frame(width: 16)
            Spacer(minLength: 4)
            Text(valueText)
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .foregroundStyle(onFill ? ink : Color.primary.opacity(0.85))
                .lineLimit(1)
        }
        .padding(.leading, 7)
        .padding(.trailing, 10)
    }

    private func nudge(_ steps: Double) {
        value = min(max(value + steps * span / 20, range.lowerBound), range.upperBound)
    }
}

/// A row with a title at the left and a switch at the right, and optional detail below it (the
/// "Paused by your changes" line with its Resume pill).
struct SwitchRow<Detail: View>: View {
    let title: String
    var bold = false
    var accessibilityLabel: String?
    @Binding var isOn: Bool
    @ViewBuilder let detail: Detail

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(bold ? .system(size: 14, weight: .bold) : .body)
                    .accessibilityHidden(true)
                Spacer()
                Toggle(title, isOn: $isOn)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
                    .accessibilityLabel(accessibilityLabel ?? title)
            }
            detail
        }
    }
}

extension SwitchRow where Detail == EmptyView {
    init(title: String, bold: Bool = false, accessibilityLabel: String? = nil, isOn: Binding<Bool>) {
        self.init(title: title, bold: bold, accessibilityLabel: accessibilityLabel, isOn: isOn) { EmptyView() }
    }
}

/// The highlight of a menu-like row: a subtle rounded fill while the pointer is over it.
private struct RowHighlight: ViewModifier {
    var pressed = false
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, popoverInset - 5)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(pressed ? 0.18 : hovering ? 0.1 : 0)))
            .padding(.horizontal, 5)
            .onHover { hovering = $0 }
    }
}

/// A menu row's content: the title at the left, a value, a shortcut or "›" at the right.
private struct RowLabel: View {
    let title: String
    var value: String?
    var trailing: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer(minLength: 8)
            if let value {
                Text(value).foregroundStyle(.secondary).lineLimit(1)
            }
            if let trailing {
                Text(trailing).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct MenuRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(RowHighlight(pressed: configuration.isPressed))
    }
}

/// A full-width row that acts like a menu item: title at the left, its keyboard shortcut at the
/// right, highlighted on hover.
struct MenuRow: View {
    let title: String
    var shortcut: KeyEquivalent?
    /// Shown at the right instead of a shortcut, e.g. "↗" for a row that opens another app.
    var trailing: String?
    var accessibilityLabel: String?
    let action: () -> Void

    var body: some View {
        let button = Button(action: action) {
            RowLabel(title: title, trailing: shortcut.map { "⌘" + String($0.character).uppercased() } ?? trailing)
        }
        .buttonStyle(MenuRowStyle())
        .accessibilityLabel(accessibilityLabel ?? title)
        if let shortcut {
            button.keyboardShortcut(shortcut, modifiers: .command)
        } else {
            button
        }
    }
}

/// A row that opens a menu, like a submenu item: title at the left, an optional value and "›" at
/// the right.
struct MenuRowMenu<Content: View>: View {
    let title: String
    var value: String?
    var accessibilityLabel: String?
    @ViewBuilder let content: Content

    var body: some View {
        Menu {
            content
        } label: {
            // The highlight goes inside the label: with the plain style a `Menu` takes clicks only
            // where its label is hit-testable, and `RowHighlight` makes the whole row so. Applied
            // outside the `Menu`, only the text and the "›" opened it.
            RowLabel(title: title, value: value, trailing: "›")
                .modifier(RowHighlight())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(accessibilityLabel ?? title)
    }
}

/// A small grey button, never the accent colour (owner's call).
struct PillButton: View {
    let title: String
    var accessibilityLabel: String?
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(PillStyle())
            .accessibilityLabel(accessibilityLabel ?? title)
    }
}

private struct PillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.26 : 0.16)))
            .contentShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// A section heading ("Screen"), small and grey.
struct SectionHeading: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, popoverInset)
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }
}
