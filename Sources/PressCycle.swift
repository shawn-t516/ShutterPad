import Foundation

enum Cue: String, Equatable, CaseIterable {
    case focus
    case shutter
}

enum DriveMode: String, Equatable, CaseIterable {
    case single
    case three
    case continuous

    var shotLimit: Int? {
        switch self {
        case .single:
            return 1
        case .three:
            return 3
        case .continuous:
            return nil
        }
    }

    var title: String {
        switch self {
        case .single:
            return "單張"
        case .three:
            return "三連拍"
        case .continuous:
            return "持續連拍"
        }
    }

    var hudLabel: String {
        switch self {
        case .single:
            return "單張"
        case .three:
            return "3連拍"
        case .continuous:
            return "連拍"
        }
    }
}

enum StopReason: Equatable {
    case easing
    case release
    case hide
    case deactivation
    case modeChange
    case disabled
    case sleep
}

struct FeedbackEvent: Equatable {
    let cue: Cue
    let shouldPerformHaptic: Bool
}

// Tracks one complete trackpad press cycle:
// - Stage 1 focuses at most once per press.
// - Stage 2 fires immediately once, then repeats at 6 fps while deep-held up to the mode limit.
// - Easing below stage 2 stops repeating until a full release resets the press.
struct PressCycle: Equatable {
    static let burstFramesPerSecond: Double = 6.0
    static let burstInterval: TimeInterval = 1.0 / burstFramesPerSecond

    var mode: DriveMode
    private(set) var focused = false
    private(set) var fired = false
    private(set) var shotCount = 0
    private(set) var isRepeating = false
    private(set) var stoppedEarly = false

    init(mode: DriveMode = .single) {
        self.mode = mode
    }

    var reachedShotLimit: Bool {
        guard let limit = mode.shotLimit else { return false }
        return shotCount >= limit
    }

    mutating func reset() {
        focused = false
        fired = false
        shotCount = 0
        isRepeating = false
        stoppedEarly = false
    }

    mutating func stopRepeating() {
        if isRepeating {
            isRepeating = false
            if !reachedShotLimit {
                stoppedEarly = true
            }
        }
    }

    mutating func receive(stage: Int) -> [Cue] {
        guard stage > 0 else {
            reset()
            return []
        }

        var cues: [Cue] = []
        if !focused {
            focused = true
            cues.append(.focus)
        }

        if stage >= 2 {
            if !fired {
                fired = true
                shotCount = 1
                cues.append(.shutter)
                isRepeating = !reachedShotLimit
            }
        } else {
            stopRepeating()
        }

        return cues
    }

    mutating func fireScheduledRepeat() -> Cue? {
        guard isRepeating, !reachedShotLimit else {
            isRepeating = false
            return nil
        }

        shotCount += 1
        if reachedShotLimit {
            isRepeating = false
        }
        return .shutter
    }
}

protocol RepeatingTaskHandle: AnyObject {
    func cancel()
}

protocol RepeatingScheduler {
    func scheduleRepeating(interval: TimeInterval, handler: @escaping () -> Void) -> RepeatingTaskHandle
}

final class MainQueueRepeatingScheduler: RepeatingScheduler {
    private final class Handle: RepeatingTaskHandle {
        private var source: DispatchSourceTimer?
        private var cancelled = false

        init(interval: TimeInterval, handler: @escaping () -> Void) {
            let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
            timer.schedule(
                deadline: .now() + interval,
                repeating: interval,
                leeway: .milliseconds(2)
            )
            timer.setEventHandler { [weak self] in
                guard let self = self, !self.cancelled else { return }
                handler()
            }
            self.source = timer
            timer.resume()
        }

        func cancel() {
            guard !cancelled else { return }
            cancelled = true
            source?.setEventHandler {}
            source?.cancel()
            source = nil
        }

        deinit {
            cancel()
        }
    }

    func scheduleRepeating(interval: TimeInterval, handler: @escaping () -> Void) -> RepeatingTaskHandle {
        Handle(interval: interval, handler: handler)
    }
}

final class ShutterEngine {
    private let scheduler: RepeatingScheduler
    private var repeatHandle: RepeatingTaskHandle?
    private var repeatGeneration: UInt64 = 0

    private(set) var cycle: PressCycle
    private(set) var stage: Int = 0
    private(set) var totalShotCount: Int = 0
    var hapticsEnabled: Bool

    var onFeedback: ((FeedbackEvent) -> Void)?
    var onStateChange: (() -> Void)?
    var repeatStopReason: (() -> StopReason?)?
    var onCueForwarded: ((Cue) -> Void)?

    init(
        mode: DriveMode = .single,
        hapticsEnabled: Bool = true,
        scheduler: RepeatingScheduler = MainQueueRepeatingScheduler()
    ) {
        self.cycle = PressCycle(mode: mode)
        self.hapticsEnabled = hapticsEnabled
        self.scheduler = scheduler
    }

    deinit {
        cancelRepeating()
    }

    var mode: DriveMode {
        cycle.mode
    }

    var isRepeating: Bool {
        cycle.isRepeating && repeatHandle != nil
    }

    func setMode(_ newMode: DriveMode) {
        guard cycle.mode != newMode else { return }
        stop(reason: .modeChange)
        cycle.mode = newMode
        onStateChange?()
    }

    func receive(stage newStage: Int) {
        let clampedStage = max(0, newStage)
        if clampedStage == 0 {
            stop(reason: .release)
            return
        }

        let previousStage = stage
        let previousCycle = cycle

        stage = clampedStage
        let wasRepeating = cycle.isRepeating
        let cues = cycle.receive(stage: clampedStage)

        if cycle.isRepeating && !wasRepeating {
            startRepeating()
        } else if !cycle.isRepeating && repeatHandle != nil {
            cancelRepeating()
        }

        let stateChanged = (previousStage != stage) || (previousCycle != cycle) || !cues.isEmpty
        if !cues.isEmpty {
            emit(cues)
        }
        if stateChanged {
            onStateChange?()
        }
    }

    func stop(reason: StopReason) {
        let previousStage = stage
        let previousCycle = cycle
        let hadRepeatHandle = (repeatHandle != nil)

        cancelRepeating()
        switch reason {
        case .easing:
            cycle.stopRepeating()
            if stage >= 2 {
                stage = 1
            }
        case .release, .hide, .deactivation, .modeChange, .disabled, .sleep:
            cycle.reset()
            stage = 0
        }

        if previousStage != stage || previousCycle != cycle || hadRepeatHandle {
            onStateChange?()
        }
    }

    private func startRepeating() {
        cancelRepeating()
        repeatGeneration &+= 1
        let expectedGeneration = repeatGeneration
        repeatHandle = scheduler.scheduleRepeating(interval: PressCycle.burstInterval) { [weak self] in
            self?.handleRepeatTick(generation: expectedGeneration)
        }
    }

    private func cancelRepeating() {
        repeatGeneration &+= 1
        repeatHandle?.cancel()
        repeatHandle = nil
    }

    private func handleRepeatTick(generation: UInt64) {
        guard generation == repeatGeneration, repeatHandle != nil else { return }
        if let reason = repeatStopReason?() {
            stop(reason: reason)
            return
        }
        guard let cue = cycle.fireScheduledRepeat() else {
            cancelRepeating()
            onStateChange?()
            return
        }
        if !cycle.isRepeating {
            cancelRepeating()
        }
        emit([cue])
        onStateChange?()
    }

    private func emit(_ cues: [Cue]) {
        for cue in cues {
            if cue == .shutter {
                totalShotCount += 1
            }
            onCueForwarded?(cue)
            onFeedback?(FeedbackEvent(cue: cue, shouldPerformHaptic: hapticsEnabled))
        }
    }
}

enum BackgroundPressureBehavior: Equatable {
    case unknown
    case singleStageOnly
    case twoStage
}

struct BackgroundPressDiagnostic: Equatable {
    var pressureSupported = true
    var peakStage: Int?
    var pressureBehavior: BackgroundPressureBehavior = .unknown
    var focused = false
    var shutterCount = 0

    mutating func observe(stage: Int, behavior: BackgroundPressureBehavior) {
        if stage == 1 || stage == 2 {
            peakStage = max(peakStage ?? 0, stage)
        }
        if behavior != .unknown && pressureBehavior != .twoStage {
            pressureBehavior = behavior
        }
    }

    var usesTrackpadDepth: Bool { shutterCount > 0 && peakStage != 2 }

    var focusedCaption: String? {
        if peakStage == 0 {
            return "已對焦・尚未收到壓力段數"
        }
        if pressureBehavior == .singleStageOnly {
            return "已合焦・此處僅單段"
        }
        return nil
    }

    static func statusTitle(for diagnostic: BackgroundPressDiagnostic?) -> String {
        guard let diagnostic = diagnostic else {
            return "等待背景按壓"
        }
        guard diagnostic.pressureSupported else {
            return "上次背景按壓　不支援壓力 · 無對焦 · 無快門"
        }

        let focusLabel = diagnostic.focused ? "對焦" : "無對焦"
        let shotLabel = diagnostic.shutterCount > 0 ? "快門 \(diagnostic.shutterCount) 次" : "無快門"
        let singleStageSuffix = (diagnostic.pressureBehavior == .singleStageOnly) ? "（僅單段）" : ""

        if diagnostic.usesTrackpadDepth {
            return "上次背景按壓　觸控板深按 · \(focusLabel) · \(shotLabel)"
        }
        switch diagnostic.peakStage {
        case 2:
            let stageLabel = diagnostic.shutterCount > 0 ? "第二段" : "第二段（僅結束事件）"
            return "上次背景按壓　\(stageLabel) · \(focusLabel) · \(shotLabel)"
        case 1:
            return "上次背景按壓　第一段\(singleStageSuffix) · \(focusLabel) · \(shotLabel)"
        case 0:
            return "上次背景按壓　僅收到點擊\(singleStageSuffix) · \(focusLabel) · \(shotLabel)"
        default:
            return "上次背景按壓　無壓力資料 · \(focusLabel) · \(shotLabel)"
        }
    }
}

enum BackgroundEvent: Equatable {
    case pressure(stage: Int, endedOrCancelled: Bool, behavior: BackgroundPressureBehavior = .unknown)
    case leftMouseDown(supportsPressure: Bool)
    case leftMouseUp
    case trackpadDepth(deep: Bool)
}

final class BackgroundShutterRouter {
    typealias MonitorInstaller = (@escaping (BackgroundEvent) -> Void) -> (() -> Void)?

    private enum PressState {
        case idle
        case active(sawMouseDown: Bool)
    }

    private let engine: ShutterEngine
    private let isLocalPressActive: () -> Bool
    private let isPrimaryButtonPressed: () -> Bool
    private let installMonitor: MonitorInstaller

    private var removeMonitor: (() -> Void)?
    private var monitorGeneration: UInt64 = 0
    private var pressState: PressState = .idle
    private var allowTrailingPressureEnd = false
    private(set) var lastPress: BackgroundPressDiagnostic?

    var isEnabled: Bool { removeMonitor != nil }

    var isPressActive: Bool {
        if case .idle = pressState { return false }
        return true
    }

    var activePressDiagnostic: BackgroundPressDiagnostic? {
        isPressActive ? lastPress : nil
    }

    init(
        engine: ShutterEngine,
        isLocalPressActive: @escaping () -> Bool,
        isPrimaryButtonPressed: @escaping () -> Bool,
        installMonitor: @escaping MonitorInstaller
    ) {
        self.engine = engine
        self.isLocalPressActive = isLocalPressActive
        self.isPrimaryButtonPressed = isPrimaryButtonPressed
        self.installMonitor = installMonitor

        engine.repeatStopReason = { [weak self] in
            self?.backgroundRepeatStopReason()
        }
        engine.onCueForwarded = { [weak self] cue in
            self?.recordForwardedCue(cue)
        }
    }

    deinit {
        shutdown()
    }

    @discardableResult
    func setEnabled(_ enabled: Bool) -> Bool {
        guard enabled != isEnabled else { return isEnabled }

        monitorGeneration &+= 1
        if enabled {
            let expectedGeneration = monitorGeneration
            guard let remover = installMonitor({ [weak self] event in
                guard let self = self, self.isEnabled, self.monitorGeneration == expectedGeneration else { return }
                self.handle(event)
            }) else {
                return false
            }
            removeMonitor = remover
            return true
        }

        let remover = removeMonitor
        removeMonitor = nil
        allowTrailingPressureEnd = false
        remover?()
        stopActivePress(reason: .disabled)
        lastPress = nil
        return false
    }

    func shutdown() {
        setEnabled(false)
        engine.repeatStopReason = nil
        engine.onCueForwarded = nil
    }

    func stopActivePress(reason: StopReason) {
        allowTrailingPressureEnd = false
        guard isPressActive else { return }
        pressState = .idle
        engine.stop(reason: reason)
    }

    private func handle(_ event: BackgroundEvent) {
        guard isEnabled else { return }
        guard !isLocalPressActive() else {
            stopActivePress(reason: .deactivation)
            return
        }

        switch event {
        case let .pressure(stage, endedOrCancelled, behavior):
            if endedOrCancelled || stage <= 0 {
                recordTerminalPressure(stage: stage, behavior: behavior)
                stopActivePress(reason: .release)
                return
            }
            guard stage == 1 || stage == 2 else { return }
            allowTrailingPressureEnd = false
            if !isPressActive {
                pressState = .active(sawMouseDown: false)
                lastPress = BackgroundPressDiagnostic()
            }
            lastPress?.observe(stage: stage, behavior: behavior)
            if stage == 1 && lastPress?.usesTrackpadDepth == true { return }
            engine.receive(stage: stage)

        case let .leftMouseDown(supportsPressure):
            allowTrailingPressureEnd = false
            // A real pressure event can precede its mouse-down, even without a pressure flag.
            if case .active(sawMouseDown: false) = pressState {
                pressState = .active(sawMouseDown: true)
                return
            }
            stopActivePress(reason: .release)
            guard supportsPressure else {
                lastPress = BackgroundPressDiagnostic(pressureSupported: false)
                return
            }
            pressState = .active(sawMouseDown: true)
            lastPress = BackgroundPressDiagnostic(peakStage: 0)
            engine.receive(stage: 1)

        case .leftMouseUp:
            let wasActive = isPressActive
            stopActivePress(reason: .release)
            allowTrailingPressureEnd = wasActive

        case let .trackpadDepth(deep):
            guard case .active(sawMouseDown: true) = pressState,
                  isPrimaryButtonPressed(),
                  lastPress?.peakStage != 2 else { return }
            engine.receive(stage: deep ? 2 : 1)
        }
    }

    private func recordForwardedCue(_ cue: Cue) {
        guard isPressActive else { return }
        switch cue {
        case .focus: lastPress?.focused = true
        case .shutter: lastPress?.shutterCount += 1
        }
    }

    private func recordTerminalPressure(stage: Int, behavior: BackgroundPressureBehavior) {
        guard (0...2).contains(stage) else { return }
        if !isPressActive && !allowTrailingPressureEnd {
            guard stage > 0 else { return }
            lastPress = BackgroundPressDiagnostic()
        }
        lastPress?.observe(stage: stage, behavior: behavior)
    }

    private func backgroundRepeatStopReason() -> StopReason? {
        guard isPressActive else { return nil }
        if !isEnabled {
            allowTrailingPressureEnd = false
            pressState = .idle
            return .disabled
        }
        if isLocalPressActive() {
            allowTrailingPressureEnd = false
            pressState = .idle
            return .deactivation
        }
        if !isPrimaryButtonPressed() {
            allowTrailingPressureEnd = true
            pressState = .idle
            return .release
        }
        return nil
    }
}
