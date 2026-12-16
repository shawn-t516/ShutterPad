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
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView?.wantsLayer = true
        outlines.fillColor = nil
        outlines.strokeColor = NSColor(srgbRed: 0.14, green: 1, blue: 0.29, alpha: 1).cgColor
        outlines.lineWidth = 1.2
        outlines.lineJoin = .miter
        outlines.shadowColor = NSColor.black.cgColor
        outlines.shadowOpacity = 0.85
        outlines.shadowOffset = .zero
        outlines.shadowRadius = 1.0
        panel.contentView?.layer?.addSublayer(outlines)
    }

    func stop() {
        tracking?.cancel()
        tracking = nil
        outlines.removeAllAnimations()
        outlines.path = nil
        panel.orderOut(nil)
    }

    func start(in view: NSView?) {
        stop()
        guard isEnabled else { return }
        let local = view != nil
        tracking = Task { [weak self, weak view] in
            guard let self else { return }
            var lastRects: [CGRect]?
            var lastHadCluster = false
            var lastSampleOrigin: CGPoint?
            var filter: SCContentFilter?
            var lastDisplay: CGDirectDisplayID?

            while !Task.isCancelled && isEnabled {
                // Throttle discarded captures too, even while the pointer is moving.
                if lastRects != nil {
                    try? await Task.sleep(nanoseconds: 125_000_000)
                    guard !Task.isCancelled, isEnabled else { return }
                    if NSEvent.pressedMouseButtons & 1 == 0 { break }
                }
                let point = NSEvent.mouseLocation
                let screens = NSScreen.screens
                guard let screenIdx = FocusGrid.displayIndex(for: point, in: screens.map(\.frame)) else { break }
                let screen = screens[screenIdx]

                let area: CGRect
                if local {
                    guard let view, let window = view.window, window.isKeyWindow, window.isVisible, !window.isMiniaturized else { break }
                    area = window.convertToScreen(view.convert(view.bounds, to: nil)).intersection(screen.frame)
                    guard FocusGrid.containsInclusive(area, point: point) else { break }
                } else {
                    area = screen.frame
                }

                if panel.frame != area {
                    lastSampleOrigin = nil
                }
                guard let placement = FocusGrid.placement(cursor: point, in: area, screen: screen.frame,
                                                          previousSampleOrigin: lastSampleOrigin) else { break }
                lastSampleOrigin = placement.sampleRect.origin

                if panel.frame != placement.panelFrame {
                    panel.setFrame(placement.panelFrame, display: false)
                    outlines.contentsScale = screen.backingScaleFactor
                    lastRects = nil
                }

                if lastRects == nil {
                    let initial = FocusGrid.rects(for: [], in: placement)
                    show(initial, animate: true)
                    panel.orderFrontRegardless()
                    lastRects = initial
                    lastHadCluster = false
                }

                var image: CGImage?
                if local, let view, let window = view.window {
                    let localRect = view.convert(window.convertFromScreen(placement.sampleRect), from: nil)
                    if let bitmap = view.bitmapImageRepForCachingDisplay(in: localRect) {
                        view.cacheDisplay(in: localRect, to: bitmap)
                        image = bitmap.cgImage
                    }
                } else if #available(macOS 14.0, *), !local, isEnabled, sampleOtherApps,
                          CGPreflightScreenCaptureAccess(),
                          let id = Self.displayID(for: screen) {
                    @MainActor func stillNearPointer() -> Bool {
                        let now = NSEvent.mouseLocation
                        let frames = NSScreen.screens
                        guard let index = FocusGrid.displayIndex(for: now, in: frames.map(\.frame)),
                              Self.displayID(for: frames[index]) == id else { return false }
                        return hypot(now.x - point.x, now.y - point.y) <= FocusGrid.pitch
                    }
                    if id != lastDisplay || filter == nil {
                        lastDisplay = id
                        filter = try? await Self.filter(for: id)
                        guard !Task.isCancelled, isEnabled else { return }
                        guard NSEvent.pressedMouseButtons & 1 != 0 else { break }
                        guard stillNearPointer() else { continue }
                    }
                    if sampleOtherApps, let activeFilter = filter, CGPreflightScreenCaptureAccess() {
                        guard NSEvent.pressedMouseButtons & 1 != 0 else { break }
                        let config = SCStreamConfiguration()
                        config.showsCursor = false
                        config.width = Int(FocusGrid.sampleSize.width)
                        config.height = Int(FocusGrid.sampleSize.height)
                        config.sourceRect = placement.sourceRect
                        let captured = try? await SCScreenshotManager.captureImage(contentFilter: activeFilter, configuration: config)
                        guard !Task.isCancelled, isEnabled else { return }
                        guard NSEvent.pressedMouseButtons & 1 != 0 else { break }
                        if sampleOtherApps {
                            guard stillNearPointer() else { continue }
                            image = captured
                        }
                    }
                } else {
                    filter = nil
                    lastDisplay = nil
                }

                let cells = image.map { Self.cells($0, focus: placement.focusPoint) } ?? []
                image = nil
                let nextRects = FocusGrid.rects(for: cells, in: placement)
                let hasCluster = !cells.isEmpty
                if nextRects != lastRects {
                    show(nextRects, animate: hasCluster && !lastHadCluster)
                    lastRects = nextRects
                }
                lastHadCluster = hasCluster
            }
            if !Task.isCancelled {
                stop()
            }
        }
    }

    private static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    private static func filter(for id: CGDirectDisplayID) async throws -> SCContentFilter? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == id }),
              let ownApp = content.applications.first(where: { $0.processID == getpid() }) else { return nil }
        return SCContentFilter(display: display, excludingApplications: [ownApp], exceptingWindows: [])
    }

    static func cells(_ image: CGImage, focus: CGPoint = CGPoint(x: 0.5, y: 0.5)) -> [Int] {
        let width = Int(FocusGrid.sampleSize.width)
        let height = Int(FocusGrid.sampleSize.height)
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { bytes in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        return FocusGrid.cells(luma: pixels, width: width, height: height, focus: focus)
    }

    private func show(_ rects: [CGRect], animate: Bool) {
        guard let box = rects.reduce(nil as CGRect?, { $0?.union($1) ?? $1 }) else {
            outlines.path = nil
            return
        }
        let path = CGMutablePath()
        for rect in rects {
            path.addRect(rect.offsetBy(dx: -box.minX, dy: -box.minY))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outlines.frame = box
        outlines.path = path
        CATransaction.commit()
        if animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            let lock = CABasicAnimation(keyPath: "transform.scale")
            lock.fromValue = 1.14
            lock.toValue = 1
            lock.duration = 0.12
            lock.timingFunction = CAMediaTimingFunction(name: .easeOut)
            outlines.add(lock, forKey: "focus")
        }
    }
}
