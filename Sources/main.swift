import AppKit
import AVFoundation

final class SoundBank {
    private var players: [Cue: AVAudioPlayer] = [:]
    var volume: Float = 0.52

    init() throws {
        for cue in [Cue.focus, .shutter] {
            guard let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            players[cue] = player
        }
    }

    func play(_ cue: Cue) {
        guard let player = players[cue] else { return }
        player.currentTime = 0
        player.volume = volume
        player.play()
    }
}

final class ShutterView: NSView {
    var play: ((Cue) -> Void)?
    private var cycle = PressCycle()
    private var count = 0
    private var stage = 0
    override var isOpaque: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        pressureConfiguration = NSPressureConfiguration(pressureBehavior: .primaryDeepDrag)
    }
    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    // Only pressure events produce audio. A mouse-down alone is not a force click.
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) { resetPress() }
    override func pressureChange(with event: NSEvent) {
        guard event.phase != .cancelled && event.phase != .ended else {
            resetPress()
            return
        }
        stage = event.stage
        for cue in cycle.receive(stage: stage) {
            if cue == .shutter { count += 1 }
            play?(cue)
        }
        needsDisplay = true
    }
    func resetPress() {
        cycle.reset()
        stage = 0
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let white = NSColor(white: 0.93, alpha: 1)
        let muted = NSColor(white: 0.67, alpha: 1)
        let green = NSColor(red: 0.42, green: 0.94, blue: 0.61, alpha: 1)
        let orange = NSColor(red: 1, green: 0.54, blue: 0.23, alpha: 1)
        let tint = cycle.fired ? orange : (cycle.focused ? green : white)
        NSColor(white: 0.085, alpha: 1).setFill()
        NSBezierPath(rect: bounds).fill()
        let x = bounds.midX, y = bounds.midY + 15
        func label(_ text: String, _ centerX: CGFloat, _ originY: CGFloat,
                   _ size: CGFloat, _ color: NSColor) {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: size, weight: .medium),
                .foregroundColor: color
            ]
            let str = text as NSString
            let point = NSPoint(x: centerX - str.size(withAttributes: attrs).width/2, y: originY)
            str.draw(at: point, withAttributes: attrs)
        }
        NSColor(white: 0.17, alpha: 1).setStroke()
        for offset: CGFloat in [-1, 1] {
            let grid = NSBezierPath()
            grid.move(to: NSPoint(x: x + offset * bounds.width/6, y: 0))
            grid.line(to: NSPoint(x: x + offset * bounds.width/6, y: bounds.height))
            grid.move(to: NSPoint(x: 0, y: bounds.midY + offset * bounds.height/6))
            grid.line(to: NSPoint(x: bounds.width, y: bounds.midY + offset * bounds.height/6))
            grid.stroke()
        }
        tint.setStroke()
        let r: CGFloat = cycle.focused ? 33 : 41
        for dx: CGFloat in [-1, 1] {
            for dy: CGFloat in [-1, 1] {
                let corner = NSBezierPath()
                corner.lineWidth = 2.5
                corner.move(to: NSPoint(x: x + dx*(r-13), y: y + dy*r))
                corner.line(to: NSPoint(x: x + dx*r, y: y + dy*r))
                corner.line(to: NSPoint(x: x + dx*r, y: y + dy*(r-13)))
                corner.stroke()
            }
        }
        tint.setFill()
        NSBezierPath(ovalIn: NSRect(x: x-4, y: y-4, width: 8, height: 8)).fill()
        label("AF-S", 38, bounds.height - 30, 13, tint)
        label(String(format: "%04d", count), bounds.width - 38, bounds.height - 30, 13, white)
        label("STAGE  \(stage)", x, bounds.height - 30, 12, muted)
        let caption = cycle.fired ? "快門已觸發・放開重設" : (cycle.focused ? "已合焦・繼續加壓" : "在此按下觸控板")
        label(caption, x, 43, 17, tint)
        label("第一段  對焦      第二段  快門", x, 15, 12, muted)
    }
}

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var bank: SoundBank!
    private let pad = ShutterView(frame: NSRect(x: 0, y: 62, width: 480, height: 280))

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { bank = try SoundBank() } catch {
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
            return
        }
        let menu = NSMenu()
        let item = NSMenuItem()
        let actions = NSMenu()
        actions.addItem(withTitle: "結束 ShutterPad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.submenu = actions
        menu.addItem(item)
        NSApp.mainMenu = menu
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 342),
                          styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "ShutterPad  ·  觸控板快門"
        window.isReleasedWhenClosed = false
        window.delegate = self
        pad.play = { [weak self] cue in self?.bank.play(cue) }
        window.contentView?.addSubview(pad)
        for (index, name) in ["試聽對焦", "試聽快門"].enumerated() {
            let button = NSButton(title: name, target: self, action: #selector(preview(_:)))
            button.tag = index
            button.frame = NSRect(x: 12 + CGFloat(index)*100, y: 15, width: 100, height: 32)
            window.contentView?.addSubview(button)
        }
        let volumeLabel = NSTextField(labelWithString: "音量")
        volumeLabel.frame = NSRect(x: 250, y: 22, width: 36, height: 18)
        window.contentView?.addSubview(volumeLabel)
        let slider = NSSlider(value: Double(bank.volume), minValue: 0, maxValue: 1,
                              target: self, action: #selector(volumeChanged(_:)))
        slider.frame = NSRect(x: 289, y: 19, width: 170, height: 24)
        window.contentView?.addSubview(slider)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func preview(_ sender: NSButton) { bank.play(sender.tag == 0 ? .focus : .shutter) }
    @objc private func volumeChanged(_ sender: NSSlider) { bank.volume = sender.floatValue }
    func windowDidResignKey(_ notification: Notification) { pad.resetPress() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.regular)
app.delegate = controller
app.run()
