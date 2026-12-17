import AppKit
import AVFoundation

final class SoundBank {
    private let engine = AVAudioEngine()
    private var buffers: [Cue: AVAudioPCMBuffer] = [:]
    private var voices: [Cue: [AVAudioPlayerNode]] = [:]
    private var nextVoiceIndex: [Cue: Int] = [:]
    private var configObserver: NSObjectProtocol?
    private var shouldStayWarm = false

    var volume: Float = 0.52 {
        didSet {
            engine.mainMixerNode.outputVolume = volume
        }
    }

    init() throws {
        let voiceCounts: [Cue: Int] = [
            .focus: 2,
            .shutter: 4
        ]

        for cue in Cue.allCases {
            guard let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let file = try AVAudioFile(forReading: url)
            let frameCount = AVAudioFrameCount(file.length)
            guard frameCount > 0,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frameCount) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            try file.read(into: buffer)
            buffers[cue] = buffer

            let count = voiceCounts[cue] ?? 2
            var nodes: [AVAudioPlayerNode] = []
            nodes.reserveCapacity(count)
            for _ in 0..<count {
                let node = AVAudioPlayerNode()
                engine.attach(node)
                engine.connect(node, to: engine.mainMixerNode, format: buffer.format)
                nodes.append(node)
            }
            voices[cue] = nodes
            nextVoiceIndex[cue] = 0
        }

        engine.mainMixerNode.outputVolume = volume

        configObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.handleConfigurationChange()
        }
    }

    deinit {
        if let observer = configObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        stopAllVoices()
        engine.stop()
    }

    func prepare() {
        shouldStayWarm = true
        _ = ensureEngineRunning()
    }

    func suspend() {
        shouldStayWarm = false
        stopAllVoices()
        if engine.isRunning {
            engine.stop()
        }
    }

    func play(_ cue: Cue) {
        guard let buffer = buffers[cue],
              let cueVoices = voices[cue],
              !cueVoices.isEmpty else { return }
        guard ensureEngineRunning() else { return }

        let index = nextVoiceIndex[cue] ?? 0
        let node = cueVoices[index]
        nextVoiceIndex[cue] = (index + 1) % cueVoices.count

        node.scheduleBuffer(buffer, at: nil, options: .interrupts)
        if !node.isPlaying {
            node.play()
        }
    }

    private func ensureEngineRunning() -> Bool {
        if engine.isRunning {
            return true
        }
        engine.prepare()
        do {
            try engine.start()
            return true
        } catch {
            return false
        }
    }

    private func stopAllVoices() {
        for cueVoices in voices.values {
            for node in cueVoices {
                node.stop()
            }
        }
    }

    private func handleConfigurationChange() {
        stopAllVoices()
        if shouldStayWarm {
            _ = ensureEngineRunning()
        }
    }
}

final class HapticPerformer {
    func perform(_ cue: Cue) {
        let pattern: NSHapticFeedbackManager.FeedbackPattern = (cue == .focus) ? .alignment : .levelChange
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}

final class ShutterView: NSView {
    let focusOverlay = FocusOverlay()
    var onFeedback: ((FeedbackEvent) -> Void)?
    var onBeforeForegroundPress: (() -> Void)?
    var activeExternalPress: (() -> BackgroundPressDiagnostic?)?

    private let engine: ShutterEngine
    private(set) var isForegroundPressActive = false
    private var leftViewfinder = false
    private var flashActive = false
    private var flashResetWorkItem: DispatchWorkItem?

    override var isOpaque: Bool { true }

    var driveMode: DriveMode {
        get { engine.mode }
        set { engine.setMode(newValue) }
    }

    var hapticsEnabled: Bool {
        get { engine.hapticsEnabled }
        set { engine.hapticsEnabled = newValue }
    }

    init(frame: NSRect, engine: ShutterEngine = ShutterEngine()) {
        self.engine = engine
        super.init(frame: frame)
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryDeepDrag)

        engine.onFeedback = { [weak self] event in
            guard let self = self else { return }
            if event.cue == .shutter,
               let window = self.window, window.isVisible, !window.isMiniaturized {
                self.triggerShutterFlash()
            }
            self.onFeedback?(event)
        }
        engine.onStateChange = { [weak self] in
            guard let self = self else { return }
            if self.engine.stage == 1 && !self.engine.cycle.fired && self.focusOverlay.isEnabled {
                self.focusOverlay.start(in: self.isForegroundPressActive ? self : nil)
            } else {
                self.focusOverlay.stop()
            }
            if let window = self.window, window.isVisible, !window.isMiniaturized {
                self.needsDisplay = true
            }
        }
    }

    required init?(coder: NSCoder) {
        fatalError("Use init(frame:)")
    }

    deinit {
        cancelFlash()
        stopPress(reason: .hide)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // Only pressure events trigger cues. A mouse-down alone is not a force click.
    override func mouseDown(with event: NSEvent) { leftViewfinder = false }

    private func staysInside(_ location: NSPoint) -> Bool {
        guard !leftViewfinder, bounds.contains(convert(location, from: nil)) else {
            leftViewfinder = true
            stopPress(reason: .release)
            return false
        }
        return true
    }

    override func mouseDragged(with event: NSEvent) { _ = staysInside(event.locationInWindow) }
    override func mouseUp(with event: NSEvent) {
        leftViewfinder = false
        stopPress(reason: .release)
    }

    override func viewDidHide() {
        super.viewDidHide()
        stopPress(reason: .hide)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopPress(reason: .hide)
        }
    }

    override func pressureChange(with event: NSEvent) {
        guard let window = window, window.isVisible, !window.isMiniaturized else {
            stopPress(reason: .hide)
            return
        }
        guard window.isKeyWindow, NSApp.isActive else {
            stopPress(reason: .deactivation)
            return
        }
        guard event.phase.intersection([.ended, .cancelled]).isEmpty else {
            leftViewfinder = false
            stopPress(reason: .release)
            return
        }
        let stage = event.stage
        guard stage <= 2 else { return }
        guard stage > 0 else {
            leftViewfinder = false
            stopPress(reason: .release)
            return
        }
        guard staysInside(window.mouseLocationOutsideOfEventStream) else { return }
        onBeforeForegroundPress?()
        isForegroundPressActive = true
        engine.receive(stage: stage)
    }

    func stopPress(reason: StopReason) {
        cancelFlash()
        guard isForegroundPressActive else { return }
        isForegroundPressActive = false
        engine.stop(reason: reason)
    }

    private func triggerShutterFlash() {
        flashResetWorkItem?.cancel()
        flashActive = true
        needsDisplay = true

        let workItem = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.flashActive = false
            self.needsDisplay = true
        }
        flashResetWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: workItem)
    }

    private func cancelFlash() {
        flashResetWorkItem?.cancel()
        flashResetWorkItem = nil
        if flashActive {
            flashActive = false
            needsDisplay = true
        }
    }

    private var statusCaption: String {
        let cycle = engine.cycle
        if engine.isRepeating {
            switch engine.mode {
            case .single:
                return "快門已觸發・放開重設"
            case .three:
                return "三連拍中 \(cycle.shotCount)/3・減壓停止"
            case .continuous:
                return "持續連拍中 \(cycle.shotCount)・減壓停止"
            }
        }
        if cycle.fired {
            switch engine.mode {
            case .single:
                return "快門已觸發・放開重設"
            case .three:
                return cycle.reachedShotLimit ? "三連拍完成・放開重設" : "連拍已停止・放開重設"
            case .continuous:
                return "連拍已停止・放開重設"
            }
        }
        if cycle.focused {
            if !isForegroundPressActive, let caption = activeExternalPress?()?.focusedCaption {
                return caption
            }
            return "已合焦・繼續加壓"
        }
        return "在此按下觸控板"
    }

    private var footerHint: String {
        switch engine.mode {
        case .single:
            return "第一段  對焦      第二段  快門"
        case .three:
            return "第一段  對焦      第二段  長壓三連拍"
        case .continuous:
            return "第一段  對焦      第二段  長壓持續連拍"
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let white = NSColor(white: 0.93, alpha: 1)
        let muted = NSColor(white: 0.67, alpha: 1)
        let green = NSColor(red: 0.42, green: 0.94, blue: 0.61, alpha: 1)
        let orange = NSColor(red: 1, green: 0.54, blue: 0.23, alpha: 1)

        let cycle = engine.cycle
        let tint = cycle.fired ? orange : (cycle.focused ? green : white)

        NSColor(white: 0.085, alpha: 1).setFill()
        NSBezierPath(rect: bounds).fill()

        let x = bounds.midX
        let y = bounds.midY + 15

        func drawText(_ text: String, at origin: NSPoint, size: CGFloat, color: NSColor) {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: size, weight: .medium),
                .foregroundColor: color
            ]
            (text as NSString).draw(at: origin, withAttributes: attrs)
        }

        func textSize(_ text: String, size: CGFloat) -> NSSize {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: size, weight: .medium)
            ]
            return (text as NSString).size(withAttributes: attrs)
        }

        func labelCentered(_ text: String, _ centerX: CGFloat, _ originY: CGFloat, _ size: CGFloat, _ color: NSColor) {
            let measured = textSize(text, size: size)
            drawText(text, at: NSPoint(x: centerX - measured.width / 2, y: originY), size: size, color: color)
        }

        NSColor(white: 0.17, alpha: 1).setStroke()
        for offset: CGFloat in [-1, 1] {
            let grid = NSBezierPath()
            grid.move(to: NSPoint(x: x + offset * bounds.width / 6, y: 0))
            grid.line(to: NSPoint(x: x + offset * bounds.width / 6, y: bounds.height))
            grid.move(to: NSPoint(x: 0, y: bounds.midY + offset * bounds.height / 6))
            grid.line(to: NSPoint(x: bounds.width, y: bounds.midY + offset * bounds.height / 6))
            grid.stroke()
        }

        if flashActive {
            orange.withAlphaComponent(0.65).setStroke()
            let framePath = NSBezierPath(rect: bounds.insetBy(dx: 1.5, dy: 1.5))
            framePath.lineWidth = 2.0
            framePath.stroke()
        }

        tint.setStroke()
        if !cycle.focused || cycle.fired {
            let r: CGFloat = cycle.focused ? 33 : 41
            for dx: CGFloat in [-1, 1] {
                for dy: CGFloat in [-1, 1] {
                    let corner = NSBezierPath()
                    corner.lineWidth = 2.5
                    corner.move(to: NSPoint(x: x + dx * (r - 13), y: y + dy * r))
                    corner.line(to: NSPoint(x: x + dx * r, y: y + dy * r))
                    corner.line(to: NSPoint(x: x + dx * r, y: y + dy * (r - 13)))
                    corner.stroke()
                }
            }

            tint.setFill()
            let dotRadius: CGFloat = flashActive ? 5.5 : 4.0
            NSBezierPath(ovalIn: NSRect(x: x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)).fill()
        }

        let hudY = bounds.height - 30
        let leftHud = "AF-S · \(engine.mode.hudLabel)"
        drawText(leftHud, at: NSPoint(x: 18, y: hudY), size: 13, color: tint)

        let counterText = String(format: "%04d", engine.totalShotCount)
        let counterWidth = textSize(counterText, size: 13).width
        drawText(counterText, at: NSPoint(x: bounds.width - 18 - counterWidth, y: hudY), size: 13, color: white)

        let stageText: String
        if !isForegroundPressActive, let press = activeExternalPress?(), press.usesTrackpadDepth {
            stageText = "FORCE"
        } else if !isForegroundPressActive, cycle.focused, activeExternalPress?()?.peakStage == 0 {
            stageText = "STAGE  —"
        } else {
            stageText = "STAGE  \(engine.stage)"
        }
        labelCentered(stageText, x, hudY, 12, muted)
        labelCentered(statusCaption, x, 43, 17, tint)
        labelCentered(footerHint, x, 15, 12, muted)
    }
}

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var window: NSWindow!
    private var bank: SoundBank?
    private let haptics = HapticPerformer()
    private let engine = ShutterEngine()
    private let pad: ShutterView
    private var background: BackgroundShutterRouter?
    private var workspaceObservers: [NSObjectProtocol] = []

    private static let focusBoxDefaultsKey = "showFocusBox"

    private var statusItem: NSStatusItem!
    private var statusMenu: NSMenu!
    @MainActor private lazy var updateMenu = UpdateMenu()
    private var showMenuItem: NSMenuItem!
    private var hideMenuItem: NSMenuItem!
    private var backgroundMenuItem: NSMenuItem!
    private let focusBoxItem = NSMenuItem(title: "顯示對焦綠框", action: #selector(toggleFocusBox(_:)), keyEquivalent: "")
    private let pressureStatus = NSMenuItem()
    private let pixelItem = NSMenuItem(title: "跨 App 像素對焦", action: #selector(togglePixels(_:)), keyEquivalent: "")

    private var modeSelector: NSSegmentedControl!
    private var hapticToggle: NSButton!

    override init() {
        self.pad = ShutterView(frame: NSRect(x: 0, y: 98, width: 480, height: 280), engine: engine)
        super.init()
    }

    deinit {
        cleanupForTermination()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            bank = try SoundBank()
        } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
            return
        }

        setupBackgroundShutter()
        setupWorkspaceObservers()
        setupMainMenu()
        setupStatusBar()
        setupWindow()
        showWindow(nil)
    }

    private var isViewfinderVisible: Bool {
        guard let window = window else { return false }
        return window.isVisible && !window.isMiniaturized && !NSApp.isHidden
    }

    private static func pressureBehaviorSupport(_ behavior: NSEvent.PressureBehavior) -> BackgroundPressureBehavior {
        switch behavior {
        case .primaryClick, .primaryGeneric, .primaryAccelerator:
            return .singleStageOnly
        case .primaryDefault, .primaryDeepClick, .primaryDeepDrag:
            return .twoStage
        case .unknown:
            return .unknown
        @unknown default:
            return .unknown
        }
    }

    private func setupBackgroundShutter() {
        background = BackgroundShutterRouter(
            engine: engine,
            isLocalPressActive: { [weak self] in
                self?.pad.isForegroundPressActive ?? false
            },
            isPrimaryButtonPressed: {
                (NSEvent.pressedMouseButtons & 1) != 0
            },
            installMonitor: { [weak self] emit in
                let mask: NSEvent.EventTypeMask = [.pressure, .leftMouseDown, .leftMouseUp]
                var trackpad = TrackpadForce()
                guard let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] event in
                    switch event.type {
                    case .pressure:
                        let previous = self?.background?.activePressDiagnostic
                        let ended = !event.phase.intersection([.ended, .cancelled]).isEmpty
                        if ended || event.stage <= 0 || event.stage == 2 { trackpad?.disarm() }
                        emit(.pressure(
                            stage: event.stage,
                            endedOrCancelled: ended,
                            behavior: Self.pressureBehaviorSupport(event.pressureBehavior)
                        ))
                        if let self = self,
                           self.background?.activePressDiagnostic != previous,
                           let window = self.window, window.isVisible, !window.isMiniaturized {
                            self.pad.needsDisplay = true
                        }
                    case .leftMouseDown:
                        let supported = event.associatedEventsMask.contains(.pressure)
                        trackpad?.disarm()
                        if supported {
                            trackpad?.arm { emit(.trackpadDepth(deep: $0)) }
                        }
                        emit(.leftMouseDown(supportsPressure: supported))
                    case .leftMouseUp:
                        trackpad?.disarm()
                        emit(.leftMouseUp)
                    default:
                        break
                    }
                }) else {
                    return nil
                }
                return {
                    trackpad = nil
                    NSEvent.removeMonitor(monitor)
                }
            }
        )
        pad.activeExternalPress = { [weak self] in
            self?.background?.activePressDiagnostic
        }
        pad.onBeforeForegroundPress = { [weak self] in
            self?.background?.stopActivePress(reason: .deactivation)
        }
    }

    private func setupWorkspaceObservers() {
        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.pad.stopPress(reason: .sleep)
                self?.background?.stopActivePress(reason: .sleep)
                self?.bank?.suspend()
            },
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                self?.pad.stopPress(reason: .sleep)
                self?.background?.stopActivePress(reason: .sleep)
            },
            center.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                self?.pad.stopPress(reason: .deactivation)
                self?.background?.stopActivePress(reason: .deactivation)
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self = self else { return }
                self.syncAudioState(viewfinderVisible: self.isViewfinderVisible)
            }
        ]
    }

    private func syncAudioState(viewfinderVisible: Bool) {
        if viewfinderVisible || (background?.isEnabled ?? false) {
            bank?.prepare()
        } else {
            bank?.suspend()
        }
    }

    private func cleanupForTermination() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in workspaceObservers {
            center.removeObserver(observer)
        }
        workspaceObservers.removeAll()
        background?.shutdown()
        pad.stopPress(reason: .hide)
        bank?.suspend()
    }

    private func setupMainMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let actions = NSMenu()
        let closeItem = NSMenuItem(title: "隱藏取景框", action: #selector(hideWindow(_:)), keyEquivalent: "w")
        closeItem.target = self
        actions.addItem(closeItem)
        let hideItem = NSMenuItem(title: "隱藏 ShutterPad", action: #selector(hideWindow(_:)), keyEquivalent: "h")
        hideItem.target = self
        actions.addItem(hideItem)
        actions.addItem(NSMenuItem.separator())
        let quitItem = NSMenuItem(title: "結束 ShutterPad", action: #selector(quitApp(_:)), keyEquivalent: "q")
        quitItem.target = self
        actions.addItem(quitItem)
        appItem.submenu = actions
        menu.addItem(appItem)
        NSApp.mainMenu = menu
    }

    @MainActor private func setupStatusBar() {
        pad.focusOverlay.isEnabled = UserDefaults.standard.object(forKey: Self.focusBoxDefaultsKey) as? Bool ?? true
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            if let image = NSImage(systemSymbolName: "camera.aperture", accessibilityDescription: "ShutterPad") {
                image.isTemplate = true
                button.image = image
            } else {
                button.title = "SP"
            }
            button.toolTip = "ShutterPad"
        }

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        updateMenu.addItems(to: menu)
        menu.addItem(.separator())

        let showItem = NSMenuItem(title: "顯示取景框", action: #selector(showWindow(_:)), keyEquivalent: "")
        showItem.target = self
        menu.addItem(showItem)
        showMenuItem = showItem

        let hideItem = NSMenuItem(title: "隱藏取景框", action: #selector(hideWindow(_:)), keyEquivalent: "")
        hideItem.target = self
        menu.addItem(hideItem)
        hideMenuItem = hideItem

        menu.addItem(NSMenuItem.separator())

        focusBoxItem.target = self
        focusBoxItem.state = pad.focusOverlay.isEnabled ? .on : .off
        menu.addItem(focusBoxItem)

        menu.addItem(NSMenuItem.separator())

        let bgItem = NSMenuItem(title: "背景執行", action: #selector(toggleBackgroundShutter(_:)), keyEquivalent: "")
        bgItem.target = self
        bgItem.state = .off
        bgItem.isEnabled = true
        bgItem.toolTip = "在整個螢幕偵測按壓。內建觸控板可用單指加壓觸發快門。"
        menu.addItem(bgItem)
        backgroundMenuItem = bgItem
        pressureStatus.isEnabled = false
        menu.addItem(pressureStatus)
        pixelItem.target = self
        pixelItem.toolTip = "需螢幕錄製權限。只在對焦時分析游標附近的明暗，不儲存影像。"
        menu.addItem(pixelItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "結束 ShutterPad", action: #selector(quitApp(_:)), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusMenu = menu
        statusItem.menu = menu
    }

    private func setupWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 378),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "ShutterPad  ·  觸控板快門"
        window.appearance = NSAppearance(named: .darkAqua)
        window.isReleasedWhenClosed = false
        window.delegate = self

        pad.onFeedback = { [weak self] event in
            guard let self = self else { return }
            self.bank?.play(event.cue)
            if event.shouldPerformHaptic {
                self.haptics.perform(event.cue)
            }
        }
        window.contentView?.addSubview(pad)

        let modeLabel = NSTextField(labelWithString: "模式")
        modeLabel.frame = NSRect(x: 16, y: 59, width: 36, height: 18)
        window.contentView?.addSubview(modeLabel)

        let modes = DriveMode.allCases
        let selector = NSSegmentedControl(
            labels: modes.map { $0.title },
            trackingMode: .selectOne,
            target: self,
            action: #selector(modeChanged(_:))
        )
        selector.selectedSegment = 0
        selector.frame = NSRect(x: 56, y: 55, width: 264, height: 26)
        window.contentView?.addSubview(selector)
        modeSelector = selector

        let hapticButton = NSButton(
            checkboxWithTitle: "觸覺回饋",
            target: self,
            action: #selector(hapticToggled(_:))
        )
        hapticButton.state = pad.hapticsEnabled ? .on : .off
        hapticButton.frame = NSRect(x: 344, y: 58, width: 120, height: 20)
        window.contentView?.addSubview(hapticButton)
        hapticToggle = hapticButton

        for (index, name) in ["試聽對焦", "試聽快門"].enumerated() {
            let button = NSButton(title: name, target: self, action: #selector(preview(_:)))
            button.tag = index
            button.frame = NSRect(x: 16 + CGFloat(index) * 102, y: 14, width: 96, height: 30)
            window.contentView?.addSubview(button)
        }

        let volumeLabel = NSTextField(labelWithString: "音量")
        volumeLabel.frame = NSRect(x: 234, y: 20, width: 36, height: 18)
        window.contentView?.addSubview(volumeLabel)

        let slider = NSSlider(
            value: Double(bank?.volume ?? 0.52),
            minValue: 0,
            maxValue: 1,
            target: self,
            action: #selector(volumeChanged(_:))
        )
        slider.frame = NSRect(x: 274, y: 17, width: 190, height: 24)
        window.contentView?.addSubview(slider)

        window.center()
    }

    @objc private func showWindow(_ sender: Any?) {
        background?.stopActivePress(reason: .deactivation)
        syncAudioState(viewfinderVisible: true)
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        pad.needsDisplay = true
    }

    @objc private func hideWindow(_ sender: Any?) {
        pad.stopPress(reason: .hide)
        window.orderOut(nil)
        syncAudioState(viewfinderVisible: false)
    }

    @MainActor @objc private func toggleFocusBox(_ sender: NSMenuItem) {
        let enabled = !pad.focusOverlay.isEnabled
        pad.focusOverlay.isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.focusBoxDefaultsKey)
        focusBoxItem.state = enabled ? .on : .off
        pad.needsDisplay = true
    }

    @MainActor @objc private func toggleBackgroundShutter(_ sender: Any?) {
        guard let background = background else { return }
        let target = !background.isEnabled
        let enabled = background.setEnabled(target)
        if target && !enabled {
            NSSound.beep()
        }
        backgroundMenuItem.state = enabled ? .on : .off
        if !enabled { pad.focusOverlay.sampleOtherApps = false }
        syncAudioState(viewfinderVisible: isViewfinderVisible)
    }

    @MainActor @objc private func togglePixels(_ sender: NSMenuItem) {
        guard background?.isEnabled == true, pad.focusOverlay.isEnabled else { return }
        let enable = !pad.focusOverlay.sampleOtherApps
        pad.focusOverlay.sampleOtherApps = enable && (CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess())
        if enable && !pad.focusOverlay.sampleOtherApps {
            let alert = NSAlert()
            alert.messageText = "跨 App 像素對焦尚未開啟"
            alert.informativeText = "請在「系統設定 → 隱私權與安全性 → 螢幕錄製」允許 ShutterPad，再重新開啟 App 並勾選此功能。未授權時仍會顯示單一綠框。"
            alert.runModal()
        }
    }

    @objc private func quitApp(_ sender: Any?) {
        NSApp.terminate(nil)
    }

    @objc private func modeChanged(_ sender: NSSegmentedControl) {
        let modes = DriveMode.allCases
        let index = sender.selectedSegment
        guard index >= 0 && index < modes.count else { return }
        background?.stopActivePress(reason: .modeChange)
        pad.driveMode = modes[index]
    }

    @objc private func hapticToggled(_ sender: NSButton) {
        pad.hapticsEnabled = (sender.state == .on)
    }

    @objc private func preview(_ sender: NSButton) {
        bank?.play(sender.tag == 0 ? .focus : .shutter)
    }

    @objc private func volumeChanged(_ sender: NSSlider) {
        bank?.volume = sender.floatValue
    }

    @MainActor func menuWillOpen(_ menu: NSMenu) {
        updateMenu.refresh()
        pad.stopPress(reason: .deactivation)
        background?.stopActivePress(reason: .deactivation)
        let isVisibleOnScreen = window.isVisible && !window.isMiniaturized
        showMenuItem.isEnabled = !(isVisibleOnScreen && NSApp.isActive)
        hideMenuItem.isEnabled = window.isVisible || window.isMiniaturized
        backgroundMenuItem.state = (background?.isEnabled ?? false) ? .on : .off
        focusBoxItem.state = pad.focusOverlay.isEnabled ? .on : .off
        let enabled = backgroundMenuItem.state == .on
        pressureStatus.isHidden = !enabled
        pressureStatus.title = BackgroundPressDiagnostic.statusTitle(for: background?.lastPress)
        if #available(macOS 14, *) {
            pixelItem.isEnabled = enabled && pad.focusOverlay.isEnabled
            pixelItem.state = pad.focusOverlay.sampleOtherApps ? .on : .off
        } else {
            pixelItem.title = "跨 App 像素對焦需 macOS 14 以上"
            pixelItem.isEnabled = false
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hideWindow(sender)
        return false
    }

    func windowWillMiniaturize(_ notification: Notification) {
        pad.stopPress(reason: .hide)
        syncAudioState(viewfinderVisible: false)
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        syncAudioState(viewfinderVisible: window.isVisible && !NSApp.isHidden)
        pad.needsDisplay = true
    }

    func windowDidBecomeKey(_ notification: Notification) {
        background?.stopActivePress(reason: .deactivation)
        pad.needsDisplay = true
    }

    func windowDidResignKey(_ notification: Notification) {
        pad.stopPress(reason: .deactivation)
    }

    func applicationWillBecomeActive(_ notification: Notification) {
        background?.stopActivePress(reason: .deactivation)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        background?.stopActivePress(reason: .deactivation)
    }

    func applicationWillResignActive(_ notification: Notification) {
        pad.stopPress(reason: .deactivation)
    }

    func applicationWillHide(_ notification: Notification) {
        pad.stopPress(reason: .hide)
        syncAudioState(viewfinderVisible: false)
    }

    func applicationDidUnhide(_ notification: Notification) {
        syncAudioState(viewfinderVisible: window.isVisible && !window.isMiniaturized)
        pad.needsDisplay = true
    }

    func applicationWillTerminate(_ notification: Notification) {
        cleanupForTermination()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow(nil)
        return true
    }
}

let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
