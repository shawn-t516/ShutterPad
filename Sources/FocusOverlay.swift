import AppKit
import ScreenCaptureKit

@MainActor
final class FocusOverlay {
    private let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private let outlines = CAShapeLayer()
    private var tracking: Task<Void, Never>?
    var isEnabled = true {
        didSet {
            if !isEnabled {
                sampleOtherApps = false
                stop()
            }
        }
    }
    var sampleOtherApps = false

    init() {
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView?.wantsLayer = true
        outlines.fillColor = nil
        outlines.strokeColor = NSColor(srgbRed: 0.14, green: 1, blue: 0.29, alpha: 1).cgColor
        outlines.lineWidth = 1.6
        outlines.shadowColor = NSColor.black.cgColor
        outlines.shadowOpacity = 0.95
        outlines.shadowOffset = .zero
        outlines.shadowRadius = 1.2
        panel.contentView?.layer?.addSublayer(outlines)
    }

    func stop() {
        tracking?.cancel()
        tracking = nil
        outlines.removeAllAnimations()
        panel.orderOut(nil)
    }

    func start(in view: NSView?) {
        stop()
        guard isEnabled else { return }
        let local = view != nil
        tracking = Task { [weak self, weak view] in
            guard let self else { return }
            var lastCells: [Int]?
            var filter: SCContentFilter?
            var lastDisplay: CGDirectDisplayID?
            while !Task.isCancelled && isEnabled {
                let point = NSEvent.mouseLocation
                guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { break }
                let area: CGRect
                if local {
                    guard let view, let window = view.window, window.isKeyWindow else { break }
                    area = window.convertToScreen(view.convert(view.bounds, to: nil)).intersection(screen.frame)
                } else {
                    area = screen.frame
                }
                guard area.width >= 176, area.height >= 112, area.contains(point) else { break }
                let rect = CGRect(x: min(max(point.x.rounded() - 88, area.minX), area.maxX - 176),
                                  y: min(max(point.y.rounded() - 56, area.minY), area.maxY - 112),
                                  width: 176, height: 112)
                panel.setFrame(rect, display: false)
                if lastCells == nil {
                    show([], cursor: CGPoint(x: point.x - rect.minX, y: point.y - rect.minY), animate: true)
                    panel.orderFrontRegardless()
                }
                var image: CGImage?
                if let view, let window = view.window {
                    let local = view.convert(window.convertFromScreen(rect), from: nil)
                    if let bitmap = view.bitmapImageRepForCachingDisplay(in: local) {
                        view.cacheDisplay(in: local, to: bitmap)
                        image = bitmap.cgImage
                    }
                } else if #available(macOS 14.0, *), !local, isEnabled, sampleOtherApps, CGPreflightScreenCaptureAccess(),
                          let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
                    if id != lastDisplay {
                        filter = try? await Self.filter(for: id)
                        lastDisplay = id
                    }
                    guard !Task.isCancelled, isEnabled else { return }
                    guard NSEvent.pressedMouseButtons & 1 != 0 else { break }
                    if sampleOtherApps, let filter {
                        let config = SCStreamConfiguration()
                        config.showsCursor = false
                        config.width = 176
                        config.height = 112
                        config.sourceRect = CGRect(x: rect.minX - screen.frame.minX, y: screen.frame.maxY - rect.maxY,
                                                   width: rect.width, height: rect.height)
                        image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    }
                }
                guard !Task.isCancelled, isEnabled else { return }
                let cells = image.map(Self.cells) ?? []
                image = nil
                if cells != lastCells || cells.isEmpty {
                    show(cells, cursor: CGPoint(x: point.x - rect.minX, y: point.y - rect.minY),
                         animate: !cells.isEmpty && lastCells?.isEmpty != false)
                    lastCells = cells
                }
                try? await Task.sleep(nanoseconds: 125_000_000)
                if NSEvent.pressedMouseButtons & 1 == 0 { break }
            }
            if !Task.isCancelled { stop() }
        }
    }

    private static func filter(for id: CGDirectDisplayID) async throws -> SCContentFilter? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }),
              let ownApp = content.applications.first(where: { $0.processID == getpid() }) else { return nil }
        return SCContentFilter(display: display, excludingApplications: [ownApp], exceptingWindows: [])
    }

    static func cells(_ image: CGImage) -> [Int] {
        var pixels = [UInt8](repeating: 0, count: 88 * 56)
        pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: 88, height: 56,
                                          bitsPerComponent: 8, bytesPerRow: 88,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
            context.draw(image, in: CGRect(x: 0, y: 0, width: 88, height: 56))
        }
        return FocusGrid.cells(luma: pixels, width: 88, height: 56)
    }

    private func show(_ cells: [Int], cursor: CGPoint, animate: Bool) {
        let path = CGMutablePath()
        if cells.isEmpty {
            path.addRect(CGRect(x: min(146, max(2, cursor.x - 14)), y: min(82, max(2, cursor.y - 14)),
                                width: 28, height: 28))
        } else {
            for cell in cells {
                path.addRect(CGRect(x: (cell % 11) * 16 + 1, y: (6 - cell / 11) * 16 + 1, width: 14, height: 14))
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outlines.frame = CGRect(x: 0, y: 0, width: 176, height: 112)
        outlines.path = path
        CATransaction.commit()
        if animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let lock = CABasicAnimation(keyPath: "transform.scale")
            lock.fromValue = 1.16
            lock.toValue = 1
            lock.duration = 0.14
            lock.timingFunction = CAMediaTimingFunction(name: .easeOut)
            outlines.add(lock, forKey: "focus")
        }
    }
}
