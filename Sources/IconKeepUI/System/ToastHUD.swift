import AppKit
import Foundation

@MainActor
public final class QuickToastHUD {
    private static var currentWindow: NSPanel?
    private static var dismissTask: Task<Void, Never>?

    public static func show(_ message: String, duration: TimeInterval = 1.6) {
        dismissTask?.cancel()
        currentWindow?.close()

        let label = NSTextField(labelWithString: message)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .white
        label.sizeToFit()

        let padW: CGFloat = 28
        let padH: CGFloat = 16
        let size = NSSize(width: label.frame.width + padW, height: label.frame.height + padH)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isRestorable = false

        let container = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        container.material = .hudWindow
        container.blendingMode = .withinWindow
        container.state = .active
        container.appearance = NSAppearance(named: .darkAqua)
        container.wantsLayer = true
        container.layer?.cornerRadius = size.height / 2
        container.layer?.masksToBounds = true

        label.frame.origin = NSPoint(x: padW / 2, y: padH / 2)
        container.addSubview(label)
        panel.contentView = container

        if let vf = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: (vf.midX - size.width / 2).rounded(), y: vf.minY + 90))
        }
        panel.orderFrontRegardless()
        currentWindow = panel

        dismissTask = Task {
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard !Task.isCancelled else { return }
            panel.close()
            if currentWindow === panel { currentWindow = nil }
        }
    }
}
