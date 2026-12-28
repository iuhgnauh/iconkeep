import AppKit
import Combine
import SwiftUI

/// Unified soft-neutral adaptive color system shared across the suite (Light, Dark, and System modes).
public enum IKTheme {
    private static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let match = appearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? dark : light
        }
    }

    public static let canvasNSColor = dynamic(
        light: NSColor(srgbRed: 0.910, green: 0.918, blue: 0.933, alpha: 1),
        dark: NSColor(srgbRed: 0.212, green: 0.220, blue: 0.243, alpha: 1)
    )
    public static let cardNSColor = dynamic(
        light: NSColor(srgbRed: 0.961, green: 0.965, blue: 0.973, alpha: 0.92),
        dark: NSColor(srgbRed: 0.165, green: 0.173, blue: 0.192, alpha: 0.94)
    )
    public static let cardBorderNSColor = dynamic(
        light: NSColor.white.withAlphaComponent(0.65),
        dark: NSColor.white.withAlphaComponent(0.055)
    )
    public static let cardShadowNSColor = dynamic(
        light: NSColor.black.withAlphaComponent(0.05),
        dark: NSColor.black.withAlphaComponent(0.18)
    )
    public static let sidebarSelectionNSColor = dynamic(
        light: NSColor.black.withAlphaComponent(0.065),
        dark: NSColor.white.withAlphaComponent(0.115)
    )
    public static let pillTrackNSColor = dynamic(
        light: NSColor.black.withAlphaComponent(0.055),
        dark: NSColor.white.withAlphaComponent(0.08)
    )
    public static let pillSelectedNSColor = dynamic(
        light: NSColor(srgbRed: 0.545, green: 0.561, blue: 0.596, alpha: 1),
        dark: NSColor(srgbRed: 0.541, green: 0.553, blue: 0.584, alpha: 1)
    )
    public static let pillSelectedTextNSColor = dynamic(
        light: NSColor.white,
        dark: NSColor(srgbRed: 0.118, green: 0.125, blue: 0.145, alpha: 1)
    )
    public static let softButtonFillNSColor = dynamic(
        light: NSColor.black.withAlphaComponent(0.045),
        dark: NSColor.white.withAlphaComponent(0.075)
    )
    public static let softButtonBorderNSColor = dynamic(
        light: NSColor.black.withAlphaComponent(0.09),
        dark: NSColor.white.withAlphaComponent(0.12)
    )
    public static let hairlineNSColor = dynamic(
        light: NSColor.black.withAlphaComponent(0.065),
        dark: NSColor.white.withAlphaComponent(0.07)
    )
    public static let rowHoverNSColor = dynamic(
        light: NSColor.black.withAlphaComponent(0.03),
        dark: NSColor.white.withAlphaComponent(0.04)
    )
    public static let greenNSColor = dynamic(
        light: NSColor(srgbRed: 0.196, green: 0.745, blue: 0.345, alpha: 1),
        dark: NSColor(srgbRed: 0.255, green: 0.808, blue: 0.420, alpha: 1)
    )
    public static let amberNSColor = dynamic(
        light: NSColor(srgbRed: 0.855, green: 0.490, blue: 0.043, alpha: 1),
        dark: NSColor(srgbRed: 1.000, green: 0.651, blue: 0.145, alpha: 1)
    )
    public static let redNSColor = dynamic(
        light: NSColor(srgbRed: 0.863, green: 0.196, blue: 0.196, alpha: 1),
        dark: NSColor(srgbRed: 1.000, green: 0.369, blue: 0.341, alpha: 1)
    )
    public static let cyanNSColor = dynamic(
        light: NSColor(srgbRed: 0.180, green: 0.569, blue: 0.863, alpha: 1),
        dark: NSColor(srgbRed: 0.353, green: 0.784, blue: 0.980, alpha: 1)
    )

    public static let canvas = Color(nsColor: canvasNSColor)
    public static let card = Color(nsColor: cardNSColor)
    public static let cardBorder = Color(nsColor: cardBorderNSColor)
    public static let cardShadow = Color(nsColor: cardShadowNSColor)
    public static let sidebarSelection = Color(nsColor: sidebarSelectionNSColor)
    public static let pillTrack = Color(nsColor: pillTrackNSColor)
    public static let pillSelected = Color(nsColor: pillSelectedNSColor)
    public static let pillSelectedText = Color(nsColor: pillSelectedTextNSColor)
    public static let softButtonFill = Color(nsColor: softButtonFillNSColor)
    public static let softButtonBorder = Color(nsColor: softButtonBorderNSColor)
    public static let hairline = Color(nsColor: hairlineNSColor)
    public static let rowHover = Color(nsColor: rowHoverNSColor)
    public static let green = Color(nsColor: greenNSColor)
    public static let amber = Color(nsColor: amberNSColor)
    public static let red = Color(nsColor: redNSColor)
    public static let cyan = Color(nsColor: cyanNSColor)
    public static let mutedDot = Color.secondary.opacity(0.45)
}

public struct IKSidebarBackdrop: NSViewRepresentable {
    public init() {}

    public func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    public func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

public struct IKCard<Content: View>: View {
    private let padding: CGFloat
    private let spacing: CGFloat
    private let cornerRadius: CGFloat
    private let content: Content

    public init(
        spacing: CGFloat = 12,
        padding: CGFloat = 16,
        cornerRadius: CGFloat = 14,
        @ViewBuilder content: () -> Content
    ) {
        self.spacing = spacing
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IKTheme.card, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(IKTheme.cardBorder, lineWidth: 0.75)
        )
        .shadow(color: IKTheme.cardShadow, radius: 7, y: 2)
    }
}

public struct IKCardHeader<Accessory: View>: View {
    public let title: String
    public let count: Int?
    private let accessory: Accessory

    public init(_ title: String, count: Int? = nil, @ViewBuilder accessory: () -> Accessory) {
        self.title = title
        self.count = count
        self.accessory = accessory()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .tracking(0.4)
            if let count {
                Text("\(count)")
                    .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(IKTheme.pillTrack, in: Capsule())
            }
            Spacer(minLength: 8)
            accessory
        }
    }
}

public extension IKCardHeader where Accessory == EmptyView {
    init(_ title: String, count: Int? = nil) {
        self.init(title, count: count, accessory: { EmptyView() })
    }
}

public struct IKStatusPill: View {
    public let title: String
    public let dotColor: Color
    public let isInteractive: Bool
    public let action: () -> Void

    public init(title: String, dotColor: Color, isInteractive: Bool = true, action: @escaping () -> Void = {}) {
        self.title = title
        self.dotColor = dotColor
        self.isInteractive = isInteractive
        self.action = action
    }

    public var body: some View {
        Group {
            if isInteractive {
                Button(action: action) { pillLabel }
                    .buttonStyle(.plain)
            } else {
                pillLabel
            }
        }
    }

    private var pillLabel: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(dotColor)
                .frame(width: 7, height: 7)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.88))
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5)
        .background(IKTheme.pillTrack, in: Capsule())
        .contentShape(Capsule())
    }
}

public struct IKBadgePill: View {
    public let label: String
    public let color: Color

    public init(label: String, color: Color) {
        self.label = label
        self.color = color
    }

    public var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .fixedSize(horizontal: true, vertical: false)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(color.opacity(0.14), in: Capsule())
        .foregroundStyle(color)
    }
}

public struct IKSegmentedOption<Value: Hashable>: Identifiable {
    public let id: Value
    public let title: String

    public init(value: Value, title: String) {
        self.id = value
        self.title = title
    }
}

public struct IKSegmentedPill<Value: Hashable>: View {
    public let options: [IKSegmentedOption<Value>]
    @Binding public var selection: Value
    public var expandEqually: Bool = false

    public init(
        options: [IKSegmentedOption<Value>],
        selection: Binding<Value>,
        expandEqually: Bool = false
    ) {
        self.options = options
        self._selection = selection
        self.expandEqually = expandEqually
    }

    public var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let selected = selection == option.id
                Button {
                    withAnimation(.easeOut(duration: 0.14)) {
                        selection = option.id
                    }
                } label: {
                    Text(option.title)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(selected ? IKTheme.pillSelectedText : Color.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, expandEqually ? 6 : 10)
                        .padding(.vertical, 4)
                        .frame(maxWidth: expandEqually ? .infinity : nil)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(selected ? IKTheme.pillSelected : Color.clear)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2.5)
        .background(IKTheme.pillTrack, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

public struct IKToggle: View {
    @Binding public var isOn: Bool
    public var disabled: Bool = false

    public init(isOn: Binding<Bool>, disabled: Bool = false) {
        self._isOn = isOn
        self.disabled = disabled
    }

    public var body: some View {
        Button {
            guard !disabled else { return }
            withAnimation(.easeOut(duration: 0.14)) {
                isOn.toggle()
            }
        } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule()
                    .fill(isOn ? IKTheme.green : IKTheme.pillTrack)
                    .frame(width: 34, height: 19)
                    .overlay(
                        Capsule()
                            .strokeBorder(isOn ? Color.clear : IKTheme.softButtonBorder, lineWidth: 0.75)
                    )
                Circle()
                    .fill(Color.white)
                    .frame(width: 15, height: 15)
                    .shadow(color: Color.black.opacity(0.18), radius: 1.5, y: 0.75)
                    .padding(.horizontal, 2)
            }
            .opacity(disabled ? 0.5 : 1)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

@MainActor
private final class IKInfoPopoverState: ObservableObject {
    @Published var isPresented = false
    @Published var isHovered = false
}

/// Lightweight inline `info.circle` button that opens a selectable popover and also provides a hover tooltip.
public struct IKInfoPopoverButton: View {
    public let text: String
    @StateObject private var state = IKInfoPopoverState()

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        Button {
            state.isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(state.isHovered || state.isPresented ? Color.secondary : Color.secondary.opacity(0.55))
                .frame(width: 18, height: 18)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { state.isHovered = $0 }
        .help(text)
        .popover(isPresented: $state.isPresented, arrowEdge: .bottom) {
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 264, alignment: .leading)
                .padding(12)
                .textSelection(.enabled)
        }
    }
}

public struct IKToggleRow: View {
    public let title: String
    public let subtitle: String?
    public let info: String?
    @Binding public var isOn: Bool

    public init(_ title: String, subtitle: String? = nil, info: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.subtitle = subtitle
        self.info = info
        self._isOn = isOn
    }

    public var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .textSelection(.enabled)
                    if let info, !info.isEmpty {
                        IKInfoPopoverButton(info)
                    }
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            Spacer(minLength: 12)
            IKToggle(isOn: $isOn)
        }
    }
}

public struct IKButton: View {
    public let title: String
    public let systemImage: String?
    public let tint: Color?
    public let disabled: Bool
    public let action: () -> Void

    public init(
        _ title: String,
        systemImage: String? = nil,
        tint: Color? = nil,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.tint = tint
        self.disabled = disabled
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .fixedSize(horizontal: true, vertical: false)
            }
            .foregroundStyle(tint ?? .primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(
                (tint?.opacity(0.14) ?? IKTheme.softButtonFill),
                in: RoundedRectangle(cornerRadius: 7, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(tint?.opacity(0.28) ?? IKTheme.softButtonBorder, lineWidth: 0.75)
            )
            .opacity(disabled ? 0.45 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }
}

public struct IKIconButton: View {
    public let systemImage: String
    public let helpText: String
    public let disabled: Bool
    public let action: () -> Void

    public init(systemImage: String, help: String = "", disabled: Bool = false, action: @escaping () -> Void) {
        self.systemImage = systemImage
        self.helpText = help
        self.disabled = disabled
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 25)
                .background(IKTheme.softButtonFill, in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .strokeBorder(IKTheme.softButtonBorder, lineWidth: 0.75)
                )
                .opacity(disabled ? 0.45 : 1)
                .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(helpText)
    }
}

public struct IKMenuEntry: Identifiable {
    public let id = UUID()
    public let title: String
    public let systemImage: String?
    public let selected: Bool
    public let isSeparator: Bool
    public let action: @MainActor () -> Void

    public init(title: String, systemImage: String? = nil, selected: Bool = false, action: @escaping @MainActor () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.selected = selected
        self.isSeparator = false
        self.action = action
    }

    private init(separator: Bool) {
        self.title = ""
        self.systemImage = nil
        self.selected = false
        self.isSeparator = separator
        self.action = {}
    }

    public static var separator: IKMenuEntry { IKMenuEntry(separator: true) }
}

private struct IKMenuTriggerOverlay: NSViewRepresentable {
    let entries: [IKMenuEntry]

    func makeCoordinator() -> Coordinator { Coordinator(entries: entries) }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.showMenu(_:)))
        button.isBordered = false
        button.isTransparent = true
        button.image = nil
        return button
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.entries = entries
    }

    @MainActor
    final class Coordinator: NSObject {
        var entries: [IKMenuEntry]
        init(entries: [IKMenuEntry]) { self.entries = entries }

        @objc func showMenu(_ sender: NSButton) {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for (index, entry) in entries.enumerated() {
                if entry.isSeparator { menu.addItem(.separator()); continue }
                let item = NSMenuItem(title: entry.title, action: #selector(handleSelection(_:)), keyEquivalent: "")
                item.target = self
                item.tag = index
                item.state = entry.selected ? .on : .off
                if let systemImage = entry.systemImage {
                    item.image = NSImage(systemSymbolName: systemImage, accessibilityDescription: nil)
                }
                menu.addItem(item)
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
        }

        @objc private func handleSelection(_ sender: NSMenuItem) {
            guard entries.indices.contains(sender.tag) else { return }
            entries[sender.tag].action()
        }
    }
}

public struct IKMenuButton: View {
    public let title: String
    public let systemImage: String?
    public let entries: [IKMenuEntry]

    public init(_ title: String, systemImage: String? = nil, entries: [IKMenuEntry]) {
        self.title = title
        self.systemImage = systemImage
        self.entries = entries
    }

    public var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 11, weight: .semibold))
            }
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .fixedSize(horizontal: true, vertical: false)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5.5)
        .background(IKTheme.softButtonFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(IKTheme.softButtonBorder, lineWidth: 0.75)
        )
        .overlay(IKMenuTriggerOverlay(entries: entries))
    }
}

public struct IKIconMenuButton: View {
    public let systemImage: String
    public let helpText: String
    public let entries: [IKMenuEntry]

    public init(systemImage: String, help: String = "", entries: [IKMenuEntry]) {
        self.systemImage = systemImage
        self.helpText = help
        self.entries = entries
    }

    public var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(.secondary)
            .frame(width: 26, height: 25)
            .background(IKTheme.softButtonFill, in: RoundedRectangle(cornerRadius: 6.5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(IKTheme.softButtonBorder, lineWidth: 0.75)
            )
            .overlay(IKMenuTriggerOverlay(entries: entries))
            .help(helpText)
    }
}

@MainActor
private final class IKRowHoverState: ObservableObject {
    @Published var isHovered = false
}

public struct IKRow<Content: View>: View {
    private let horizontalPadding: CGFloat
    private let verticalPadding: CGFloat
    private let content: Content
    @StateObject private var hover = IKRowHoverState()

    public init(
        horizontalPadding: CGFloat = 10,
        verticalPadding: CGFloat = 8,
        @ViewBuilder content: () -> Content
    ) {
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hover.isHovered ? IKTheme.rowHover : Color.clear)
            )
            .contentShape(Rectangle())
            .onHover { hover.isHovered = $0 }
    }
}

public struct IKDivider: View {
    public init() {}

    public var body: some View {
        Rectangle()
            .fill(IKTheme.hairline)
            .frame(height: 1)
            .padding(.horizontal, 10)
    }
}

@MainActor
public final class IconKeepWindow: NSWindow {
    /// Prevents NSHostingController layout passes from zeroing window minSize on macOS 27+.
    public var enforcedMinContentSize: NSSize = .zero {
        didSet {
            applyEnforcedMinSize()
        }
    }

    public override var contentMinSize: NSSize {
        get {
            let current = super.contentMinSize
            return NSSize(
                width: max(current.width, enforcedMinContentSize.width),
                height: max(current.height, enforcedMinContentSize.height)
            )
        }
        set {
            super.contentMinSize = NSSize(
                width: max(newValue.width, enforcedMinContentSize.width),
                height: max(newValue.height, enforcedMinContentSize.height)
            )
        }
    }

    public override var minSize: NSSize {
        get {
            let current = super.minSize
            let floor = frameRect(forContentRect: NSRect(origin: .zero, size: enforcedMinContentSize)).size
            return NSSize(width: max(current.width, floor.width), height: max(current.height, floor.height))
        }
        set {
            let floor = frameRect(forContentRect: NSRect(origin: .zero, size: enforcedMinContentSize)).size
            super.minSize = NSSize(width: max(newValue.width, floor.width), height: max(newValue.height, floor.height))
        }
    }

    private func applyEnforcedMinSize() {
        guard enforcedMinContentSize.width > 0 || enforcedMinContentSize.height > 0 else { return }
        super.contentMinSize = enforcedMinContentSize
        super.minSize = frameRect(forContentRect: NSRect(origin: .zero, size: enforcedMinContentSize)).size
    }

    static func isEditableTextInputView(_ view: NSView?) -> Bool {
        var current = view
        while let v = current {
            if let tv = v as? NSTextView, tv.isEditable { return true }
            if let combo = v as? NSComboBox, combo.isEditable { return true }
            if let tf = v as? NSTextField, tf.isEditable { return true }
            current = v.superview
        }
        return false
    }

    public override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown {
            let hitPoint = contentView?.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
            let hitView = contentView?.hitTest(hitPoint)
            let isEditing = (firstResponder as? NSTextView)?.isEditable == true
                || (firstResponder as? NSTextField)?.isEditable == true
            if isEditing && !Self.isEditableTextInputView(hitView) {
                makeFirstResponder(nil)
            }
        }
        super.sendEvent(event)
    }
}
