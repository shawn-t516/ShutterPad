import Foundation

private var passedTests = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
    precondition(condition(), "FAIL (\(file):\(line)): \(message)")
}

func test(_ name: String, _ body: () -> Void) {
    body()
    passedTests += 1
}

final class FakeHandle: RepeatingTaskHandle {
    private(set) var cancelCount = 0
    var isCancelled: Bool { cancelCount > 0 }
    let interval: TimeInterval
    private let handler: () -> Void

    init(interval: TimeInterval, handler: @escaping () -> Void) {
        self.interval = interval
        self.handler = handler
    }

    func cancel() {
        cancelCount += 1
    }

    func fireEvenIfCancelled() {
        handler()
    }

    func fireIfActive() {
        guard !isCancelled else { return }
        handler()
    }
}

final class FakeScheduler: RepeatingScheduler {
    private(set) var handles: [FakeHandle] = []

    var activeHandles: [FakeHandle] {
        handles.filter { !$0.isCancelled }
    }

    func scheduleRepeating(interval: TimeInterval, handler: @escaping () -> Void) -> RepeatingTaskHandle {
        let handle = FakeHandle(interval: interval, handler: handler)
        handles.append(handle)
        return handle
    }

    func fireActive() {
        for handle in activeHandles {
            handle.fireIfActive()
        }
    }
}

// MARK: - PressCycle unit tests

test("PressCycle single-shot sequences match original behavior") {
    func check(_ stages: [Int], _ expected: [Cue]) {
        var cycle = PressCycle(mode: .single)
        var actual: [Cue] = []
        for stage in stages {
            actual += cycle.receive(stage: stage)
        }
        expect(actual == expected, "Unexpected cues \(actual) for stages \(stages), expected \(expected)")
    }

    check([0, 0], [])
    check([-1, 0], [])
    check([1, 1, 0], [.focus])
    check([1, 2, 2, 1, 2, 0], [.focus, .shutter])
    check([2, 0], [.focus, .shutter])
    check([1, 0, 1, 2, 0, 1, 2, 0], [.focus, .focus, .shutter, .focus, .shutter])
}

test("DriveMode limits and 6fps interval") {
    expect(DriveMode.single.shotLimit == 1, "Single mode limit must be 1")
    expect(DriveMode.three.shotLimit == 3, "Three mode limit must be 3")
    expect(DriveMode.continuous.shotLimit == nil, "Continuous mode must have no limit")
    expect(PressCycle.burstFramesPerSecond == 6.0, "Burst FPS must be 6.0")
    expect(abs(PressCycle.burstInterval - (1.0 / 6.0)) < 1e-9, "Burst interval must be 1/6s")
}

// MARK: - ShutterEngine mode tests

test("Single mode focuses once, fires immediately, never schedules burst") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .single, hapticsEnabled: true, scheduler: scheduler)
    var events: [FeedbackEvent] = []
    engine.onFeedback = { events.append($0) }

    engine.receive(stage: 1)
    engine.receive(stage: 1)
    expect(events == [FeedbackEvent(cue: .focus, shouldPerformHaptic: true)], "Stage 1 must focus once")
    expect(scheduler.handles.isEmpty, "Stage 1 must not schedule repeating timer")

    engine.receive(stage: 2)
    engine.receive(stage: 2)
    expect(events.map(\.cue) == [.focus, .shutter], "Stage 2 must fire once immediately")
    expect(scheduler.handles.isEmpty, "Single mode must never schedule repeating timer")
    expect(!engine.isRepeating, "Single mode must not be repeating")
    expect(engine.totalShotCount == 1, "Total shot count should be 1")

    engine.receive(stage: 1)
    engine.receive(stage: 2)
    expect(events.map(\.cue) == [.focus, .shutter], "Re-pressing without full release must not refire")

    engine.receive(stage: 0)
    expect(!engine.cycle.focused && !engine.cycle.fired && engine.stage == 0, "Release must reset press")
}

test("Three-shot mode fires immediately then repeats at 6fps up to 3 and auto-cancels") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .three, hapticsEnabled: true, scheduler: scheduler)
    var events: [FeedbackEvent] = []
    engine.onFeedback = { events.append($0) }

    engine.receive(stage: 1)
    expect(events.map(\.cue) == [.focus], "Stage 1 focuses once")
    expect(scheduler.handles.isEmpty, "No timer before stage 2")

    engine.receive(stage: 2)
    expect(events.map(\.cue) == [.focus, .shutter], "Stage 2 fires shot #1 immediately")
    expect(scheduler.handles.count == 1, "Exactly one repeating timer scheduled")
    expect(abs(scheduler.handles[0].interval - (1.0 / 6.0)) < 1e-9, "Timer interval must be 6fps")
    expect(engine.isRepeating, "Engine should be repeating after shot #1")
    expect(engine.cycle.shotCount == 1 && engine.totalShotCount == 1, "Shot count should be 1")

    // Pressure jitter while holding stage 2 must not reschedule or refire.
    engine.receive(stage: 2)
    engine.receive(stage: 2)
    expect(scheduler.handles.count == 1, "Pressure jitter must not reschedule timer")
    expect(engine.totalShotCount == 1, "Pressure jitter must not fire extra shot")

    // Second shot at +1/6s.
    scheduler.fireActive()
    expect(events.map(\.cue) == [.focus, .shutter, .shutter], "First tick fires shot #2")
    expect(engine.isRepeating, "Still repeating after shot #2")
    expect(engine.cycle.shotCount == 2 && engine.totalShotCount == 2, "Shot count should be 2")

    // Third shot at +2/6s reaches limit and cancels timer immediately.
    let handle = scheduler.handles[0]
    scheduler.fireActive()
    expect(events.map(\.cue) == [.focus, .shutter, .shutter, .shutter], "Second tick fires shot #3")
    expect(!engine.isRepeating, "Repeating must stop after reaching 3 shots")
    expect(engine.cycle.reachedShotLimit, "Cycle must report shot limit reached")
    expect(handle.isCancelled, "Timer handle must be cancelled once 3-shot limit is reached")
    expect(engine.totalShotCount == 3, "Total shot count should be 3")

    // Even a stale callback racing after limit must produce zero extra shots.
    handle.fireEvenIfCancelled()
    expect(engine.totalShotCount == 3, "Stale tick after limit must not fire 4th shot")

    // Full release starts a fresh 3-shot cycle.
    engine.receive(stage: 0)
    engine.receive(stage: 2)
    expect(events.suffix(2).map(\.cue) == [.focus, .shutter], "Direct 0->2 jump focuses and fires immediately")
    scheduler.fireActive()
    scheduler.fireActive()
    expect(engine.totalShotCount == 6, "Second full 3-shot press should reach 6 total shots")
    expect(scheduler.activeHandles.isEmpty, "All timers cancelled after second 3-shot burst")
}

test("Continuous mode repeats at 6fps indefinitely while deep held") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .continuous, hapticsEnabled: true, scheduler: scheduler)
    var cues: [Cue] = []
    engine.onFeedback = { cues.append($0.cue) }

    engine.receive(stage: 1)
    engine.receive(stage: 2)
    expect(cues == [.focus, .shutter], "Immediate shot #1")
    expect(scheduler.activeHandles.count == 1, "Repeating handle active")

    for _ in 0..<11 {
        scheduler.fireActive()
    }
    expect(engine.totalShotCount == 12, "Continuous mode should fire 12 shots across 11 ticks")
    expect(engine.cycle.shotCount == 12, "Cycle shotCount should be 12")
    expect(engine.isRepeating, "Continuous mode stays repeating while held")
    expect(scheduler.activeHandles.count == 1, "Single repeating handle stays active")
}

// MARK: - Cancellation tests (easing, release, hide, deactivation, mode change, cross-generation, deinit)

test("Easing below stage 2 stops burst immediately and blocks re-trigger until full release") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .three, hapticsEnabled: true, scheduler: scheduler)
    var cues: [Cue] = []
    engine.onFeedback = { cues.append($0.cue) }

    engine.receive(stage: 1)
    engine.receive(stage: 2) // shot #1
    scheduler.fireActive()   // shot #2
    let handle = scheduler.handles[0]
    expect(engine.totalShotCount == 2, "Expected 2 shots before easing")

    // Ease back to stage 1.
    engine.receive(stage: 1)
    expect(handle.isCancelled, "Easing must cancel repeating timer")
    expect(!engine.isRepeating, "Engine must stop repeating on easing")
    expect(engine.cycle.stoppedEarly, "Cycle should record early stop")
    expect(engine.stage == 1, "Stage should reflect stage 1")

    // Stale callback after easing must be ignored.
    handle.fireEvenIfCancelled()
    expect(engine.totalShotCount == 2, "Stale tick after easing must not fire")

    // Re-pressing stage 2 without full release must NOT restart burst or fire again.
    engine.receive(stage: 2)
    expect(engine.totalShotCount == 2, "Re-press without full release must not fire")
    expect(scheduler.activeHandles.isEmpty, "Re-press without full release must not schedule timer")

    // Full release allows next press.
    engine.receive(stage: 0)
    engine.receive(stage: 1)
    engine.receive(stage: 2)
    expect(engine.totalShotCount == 3, "Fresh press after release fires again")
    expect(cues == [.focus, .shutter, .shutter, .focus, .shutter], "Expected exact cue sequence")
}

test("Release cancels continuous burst and drops stale ticks") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .continuous, scheduler: scheduler)

    engine.receive(stage: 1)
    engine.receive(stage: 2)
    scheduler.fireActive()
    let handle = scheduler.handles[0]
    expect(engine.totalShotCount == 2, "Expected 2 shots before release")

    engine.receive(stage: 0)
    expect(handle.isCancelled, "Release must cancel timer")
    expect(!engine.isRepeating && !engine.cycle.focused && !engine.cycle.fired && engine.stage == 0, "Release must reset state")

    handle.fireEvenIfCancelled()
    expect(engine.totalShotCount == 2, "Stale tick after release must not fire")
}

test("Hide cancels active burst, resets state, and drops stale ticks") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .continuous, scheduler: scheduler)

    engine.receive(stage: 1)
    engine.receive(stage: 2)
    let handle = scheduler.handles[0]
    expect(engine.totalShotCount == 1, "Expected 1 shot before hide")

    engine.stop(reason: .hide)
    expect(handle.isCancelled, "Hide must cancel repeating timer")
    expect(!engine.isRepeating, "Hide must stop repeating")
    expect(!engine.cycle.focused && !engine.cycle.fired && engine.stage == 0, "Hide must reset press cycle")

    handle.fireEvenIfCancelled()
    expect(engine.totalShotCount == 1, "Stale tick after hide must not fire")

    // Subsequent press works cleanly.
    engine.receive(stage: 1)
    engine.receive(stage: 2)
    expect(engine.totalShotCount == 2, "Press after hide should fire normally")
}

test("Deactivation cancels active burst, resets state, and drops stale ticks") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .three, scheduler: scheduler)

    engine.receive(stage: 1)
    engine.receive(stage: 2)
    let handle = scheduler.handles[0]

    engine.stop(reason: .deactivation)
    expect(handle.isCancelled, "Deactivation must cancel repeating timer")
    expect(!engine.isRepeating && !engine.cycle.focused && !engine.cycle.fired && engine.stage == 0, "Deactivation must reset state")

    handle.fireEvenIfCancelled()
    expect(engine.totalShotCount == 1, "Stale tick after deactivation must not fire")
}

test("Mode change mid-burst cancels active timer and applies new mode") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .continuous, scheduler: scheduler)

    engine.receive(stage: 1)
    engine.receive(stage: 2)
    let handle = scheduler.handles[0]
    expect(engine.totalShotCount == 1, "Shot #1 fired")

    engine.setMode(.single)
    expect(handle.isCancelled, "Mode change must cancel active repeating timer")
    expect(!engine.isRepeating && !engine.cycle.focused && !engine.cycle.fired, "Mode change resets active press")
    handle.fireEvenIfCancelled()
    expect(engine.totalShotCount == 1, "Stale tick after mode change must not fire")

    engine.receive(stage: 1)
    engine.receive(stage: 2)
    expect(engine.totalShotCount == 2, "New single-mode press fires once")
    expect(scheduler.activeHandles.isEmpty, "Single mode schedules no repeating timer")
}

test("Cross-generation stale callback from previous burst cannot corrupt new burst") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .three, scheduler: scheduler)

    // Burst #1
    engine.receive(stage: 1)
    engine.receive(stage: 2) // shot #1
    let staleHandle = scheduler.handles[0]
    engine.stop(reason: .hide)

    // Burst #2 immediately starts
    engine.receive(stage: 1)
    engine.receive(stage: 2) // shot #2
    let currentHandle = scheduler.handles[1]
    expect(engine.totalShotCount == 2, "Expected 2 total shots across burst #1 and start of burst #2")

    // Fire stale callback from burst #1 while burst #2 is actively repeating!
    staleHandle.fireEvenIfCancelled()
    expect(engine.totalShotCount == 2, "Stale callback from earlier generation must be ignored")
    expect(engine.cycle.shotCount == 1, "Burst #2 shot count must remain 1")

    // Current burst #2 handle still works normally.
    currentHandle.fireIfActive()
    expect(engine.totalShotCount == 3 && engine.cycle.shotCount == 2, "Current burst #2 handle fires shot #2")
}

test("Deallocating ShutterEngine cancels any active repeating handle") {
    let scheduler = FakeScheduler()
    do {
        let engine = ShutterEngine(mode: .continuous, scheduler: scheduler)
        engine.receive(stage: 1)
        engine.receive(stage: 2)
        expect(scheduler.activeHandles.count == 1, "Handle active while engine is alive")
    }
    expect(scheduler.handles.count == 1 && scheduler.handles[0].isCancelled, "Deinit must cancel repeating handle")
}

// MARK: - Haptic toggle tests

test("Haptic toggle controls focus and every burst shot without muting audio cues") {
    let scheduler = FakeScheduler()
    let engine = ShutterEngine(mode: .three, hapticsEnabled: true, scheduler: scheduler)
    var events: [FeedbackEvent] = []
    engine.onFeedback = { events.append($0) }

    // Enabled: focus + all 3 shots perform haptic.
    engine.receive(stage: 1)
    engine.receive(stage: 2)
    scheduler.fireActive()
    scheduler.fireActive()
    expect(
        events == [
            FeedbackEvent(cue: .focus, shouldPerformHaptic: true),
            FeedbackEvent(cue: .shutter, shouldPerformHaptic: true),
            FeedbackEvent(cue: .shutter, shouldPerformHaptic: true),
            FeedbackEvent(cue: .shutter, shouldPerformHaptic: true)
        ],
        "Haptics enabled should mark focus and each shot true"
    )

    // Disabled: focus + all 3 shots still emit cues, with haptic false.
    events.removeAll()
    engine.receive(stage: 0)
    engine.hapticsEnabled = false
    engine.receive(stage: 1)
    engine.receive(stage: 2)
    scheduler.fireActive()
    scheduler.fireActive()
    expect(
        events == [
            FeedbackEvent(cue: .focus, shouldPerformHaptic: false),
            FeedbackEvent(cue: .shutter, shouldPerformHaptic: false),
            FeedbackEvent(cue: .shutter, shouldPerformHaptic: false),
            FeedbackEvent(cue: .shutter, shouldPerformHaptic: false)
        ],
        "Haptics disabled should keep cues while marking haptic false"
    )

    // Toggling mid-burst takes effect immediately on subsequent shots.
    events.removeAll()
    engine.receive(stage: 0)
    engine.receive(stage: 1)
    engine.receive(stage: 2) // shot #1 with haptics OFF
    engine.hapticsEnabled = true
    scheduler.fireActive()   // shot #2 with haptics ON
    scheduler.fireActive()   // shot #3 with haptics ON
    expect(
        events == [
            FeedbackEvent(cue: .focus, shouldPerformHaptic: false),
            FeedbackEvent(cue: .shutter, shouldPerformHaptic: false),
            FeedbackEvent(cue: .shutter, shouldPerformHaptic: true),
            FeedbackEvent(cue: .shutter, shouldPerformHaptic: true)
        ],
        "Mid-burst haptic toggle should apply immediately to subsequent shots"
    )
}

// MARK: - Real MainQueueRepeatingScheduler integration test

test("MainQueueRepeatingScheduler fires and cancels cleanly") {
    let scheduler = MainQueueRepeatingScheduler()

    // Immediate cancel should prevent any firing.
    var cancelledTicks = 0
    let cancelledHandle = scheduler.scheduleRepeating(interval: 0.015) {
        cancelledTicks += 1
    }
    cancelledHandle.cancel()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    expect(cancelledTicks == 0, "Cancelled MainQueueRepeatingScheduler handle must never fire")

    // Active handle fires and stops after cancellation.
    var activeTicks = 0
    var activeHandle: RepeatingTaskHandle?
    activeHandle = scheduler.scheduleRepeating(interval: 0.015) {
        activeTicks += 1
        if activeTicks >= 2 {
            activeHandle?.cancel()
        }
    }
    let deadline = Date(timeIntervalSinceNow: 0.3)
    while activeTicks < 2 && Date() < deadline {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
    }
    expect(activeTicks == 2, "Active handle should have fired twice before cancelling")

    // Confirm no more ticks arrive after cancellation.
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    expect(activeTicks == 2, "Cancelled handle must not fire additional ticks")
}

// MARK: - BackgroundShutterRouter tests

final class FakeBackgroundMonitor {
    var shouldFailInstall = false
    private(set) var installCount = 0
    private(set) var removeCount = 0
    private(set) var callbacks: [(BackgroundEvent) -> Void] = []

    var activeMonitorCount: Int { installCount - removeCount }

    func install(_ callback: @escaping (BackgroundEvent) -> Void) -> (() -> Void)? {
        if shouldFailInstall { return nil }
        installCount += 1
        callbacks.append(callback)
        var removed = false
        return { [weak self] in
            guard !removed else { return }
            removed = true
            self?.removeCount += 1
        }
    }

    func emit(_ event: BackgroundEvent) {
        callbacks.last?(event)
    }
}

final class BackgroundHarness {
    let scheduler = FakeScheduler()
    let engine: ShutterEngine
    let monitor = FakeBackgroundMonitor()
    var foregroundActive: Bool
    var primaryButtonPressed: Bool
    var events: [FeedbackEvent] = []
    var router: BackgroundShutterRouter!

    init(
        mode: DriveMode = .single,
        hapticsEnabled: Bool = true,
        foregroundActive: Bool = false,
        primaryButtonPressed: Bool = true,
        enabled: Bool = true
    ) {
        self.engine = ShutterEngine(mode: mode, hapticsEnabled: hapticsEnabled, scheduler: scheduler)
        self.foregroundActive = foregroundActive
        self.primaryButtonPressed = primaryButtonPressed
        self.engine.onFeedback = { [weak self] in self?.events.append($0) }
        self.router = BackgroundShutterRouter(
            engine: engine,
            isForegroundActive: { [weak self] in self?.foregroundActive ?? false },
            isPrimaryButtonPressed: { [weak self] in self?.primaryButtonPressed ?? false },
            installMonitor: monitor.install
        )
        if enabled {
            router.setEnabled(true)
        }
    }

    func emit(_ event: BackgroundEvent) { monitor.emit(event) }
}

test("BackgroundShutterRouter defaults OFF, handles failed install, and tears down cleanly") {
    let h = BackgroundHarness(enabled: false)
    expect(!h.router.isEnabled && h.monitor.installCount == 0, "Background shutter must default OFF with no monitor")

    h.monitor.shouldFailInstall = true
    expect(!h.router.setEnabled(true) && !h.router.isEnabled && h.monitor.installCount == 0, "Failed install keeps router OFF")

    h.monitor.shouldFailInstall = false
    expect(h.router.setEnabled(true) && h.router.setEnabled(true), "Enable succeeds and is idempotent")
    expect(h.monitor.installCount == 1 && h.monitor.activeMonitorCount == 1, "Single monitor active")

    expect(!h.router.setEnabled(false) && !h.router.setEnabled(false), "Disable is idempotent")
    expect(h.monitor.removeCount == 1 && h.monitor.activeMonitorCount == 0, "Monitor removed once on disable")

    expect(h.router.setEnabled(true) && h.monitor.installCount == 2, "Re-enable installs fresh monitor")
    h.router.shutdown()
    expect(!h.router.isEnabled && h.monitor.removeCount == 2 && h.engine.repeatStopReason == nil, "Shutdown removes monitor and hook")

    // Deinit removes monitor and cancels active burst.
    let deinitHarness = BackgroundHarness(mode: .continuous)
    deinitHarness.emit(.pressure(stage: 2, endedOrCancelled: false))
    expect(deinitHarness.monitor.activeMonitorCount == 1 && deinitHarness.scheduler.activeHandles.count == 1, "Burst active before deinit")
    deinitHarness.router = nil
    expect(deinitHarness.monitor.activeMonitorCount == 0 && deinitHarness.scheduler.activeHandles.isEmpty, "Deinit removes monitor and cancels burst")
    expect(!deinitHarness.engine.isRepeating && deinitHarness.engine.stage == 0, "Deinit resets engine")
}

test("Stale monitor callbacks after disable or re-enable are ignored") {
    let h = BackgroundHarness()
    let staleCallback = h.monitor.callbacks[0]
    h.router.setEnabled(false)

    staleCallback(.pressure(stage: 1, endedOrCancelled: false))
    staleCallback(.pressure(stage: 2, endedOrCancelled: false))
    expect(h.events.isEmpty, "Stale callback after disable must emit nothing")

    h.router.setEnabled(true)
    staleCallback(.pressure(stage: 2, endedOrCancelled: false))
    expect(h.events.isEmpty, "Previous generation callback must be dropped")

    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    expect(h.events.map(\.cue) == [.focus, .shutter], "Current monitor generation routes normally")
}

test("Plain mouse click never fires; pressure-capable leftMouseDown falls back to stage 1 without double firing") {
    let h = BackgroundHarness(mode: .single, hapticsEnabled: false)

    // Plain mouse click produces zero cues.
    h.emit(.leftMouseDown(supportsPressure: false))
    h.emit(.leftMouseUp)
    expect(h.events.isEmpty && !h.router.isPressActive, "Plain mouse click must never focus or fire")

    // Pressure-capable leftMouseDown without pressure events focuses once and resets on mouseUp.
    h.emit(.leftMouseDown(supportsPressure: true))
    expect(h.events == [FeedbackEvent(cue: .focus, shouldPerformHaptic: false)], "Trackpad mouseDown falls back to stage-1 focus")
    expect(h.engine.totalShotCount == 0, "Trackpad mouseDown fallback must never fire shutter")
    h.emit(.leftMouseUp)
    expect(!h.router.isPressActive && h.engine.stage == 0, "leftMouseUp resets fallback press")

    // leftMouseDown -> pressure(1) -> pressure(2): no double focus or double fire.
    h.events.removeAll()
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 1, endedOrCancelled: false))
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    h.emit(.leftMouseUp)
    expect(h.events.map(\.cue) == [.focus, .shutter], "No double focus/fire when mouseDown precedes pressure")

    for firstStage in [1, 2] {
        h.events.removeAll()
        h.emit(.pressure(stage: firstStage, endedOrCancelled: false))
        h.emit(.leftMouseDown(supportsPressure: true))
        h.emit(.pressure(stage: 2, endedOrCancelled: false))
        h.emit(.pressure(stage: 0, endedOrCancelled: false))
        h.emit(.leftMouseUp)
        expect(h.events.map(\.cue) == [.focus, .shutter], "Stage \(firstStage) before mouseDown must not duplicate cues")
    }
}

test("Background routing reuses shared mode and haptics and resets on leftMouseUp or ended pressure") {
    let h = BackgroundHarness(mode: .three, hapticsEnabled: true)

    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    h.scheduler.fireActive()
    expect(h.events.map(\.cue) == [.focus, .shutter, .shutter], "Three-shot mode repeats in background")
    expect(h.events.allSatisfy(\.shouldPerformHaptic), "Shared haptics setting is reused")

    let handle = h.scheduler.handles[0]
    h.emit(.leftMouseUp)
    expect(handle.isCancelled && !h.engine.isRepeating && !h.router.isPressActive, "leftMouseUp cancels burst and resets")
    handle.fireEvenIfCancelled()
    expect(h.engine.totalShotCount == 2, "Stale tick after leftMouseUp is dropped")

    h.engine.hapticsEnabled = false
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    expect(h.events.last == FeedbackEvent(cue: .shutter, shouldPerformHaptic: false), "Updated haptics applies immediately")
    h.emit(.pressure(stage: 2, endedOrCancelled: true))
    expect(!h.engine.isRepeating && !h.router.isPressActive, "Ended pressure phase cancels burst")
}

test("Foreground guard blocks background events and foreground return cancels active background burst") {
    let h = BackgroundHarness(mode: .continuous, foregroundActive: true)

    // Foreground active: foreground press runs undisturbed while background monitor events are ignored.
    h.engine.receive(stage: 1)
    h.engine.receive(stage: 2)
    h.emit(.leftMouseUp)
    h.emit(.pressure(stage: 0, endedOrCancelled: true))
    expect(h.engine.isRepeating && h.engine.totalShotCount == 1, "Background events while foreground active do not clobber foreground press")
    h.scheduler.fireActive()
    expect(h.engine.totalShotCount == 2, "Foreground burst continues normally")
    h.engine.stop(reason: .release)

    // Background burst starts once foreground inactive, then foreground return cancels it.
    h.foregroundActive = false
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    let bgHandle = h.scheduler.handles.last!
    expect(h.engine.isRepeating && h.router.isPressActive && h.engine.totalShotCount == 3, "Background burst active")

    h.foregroundActive = true
    h.router.stopActivePress(reason: .deactivation)
    expect(bgHandle.isCancelled && !h.engine.isRepeating && !h.router.isPressActive, "Foreground return cancels background burst")
    bgHandle.fireEvenIfCancelled()
    expect(h.engine.totalShotCount == 3, "Stale tick after foreground return is dropped")

    // Pre-tick foreground check stops background burst even before explicit stopActivePress.
    h.foregroundActive = false
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    expect(h.engine.totalShotCount == 4, "New background burst shot #1")
    h.foregroundActive = true
    h.scheduler.fireActive()
    expect(!h.engine.isRepeating && !h.router.isPressActive && h.engine.totalShotCount == 4, "Pre-tick foreground check stops background burst")
}

test("Lost release halts background burst via primary-button check and recovers on next press; foreground remains uncapped") {
    let h = BackgroundHarness(mode: .continuous)

    // Background continuous burst continues while primary button stays physically pressed.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    for _ in 0..<10 {
        h.scheduler.fireActive()
    }
    expect(h.engine.totalShotCount == 11 && h.engine.isRepeating, "Continuous background burst has no arbitrary cap while held")

    // Lost release: primary button released without mouseUp/pressure(0) stops burst on next tick.
    h.primaryButtonPressed = false
    let lostReleaseHandle = h.scheduler.handles.last!
    h.scheduler.fireActive()
    expect(lostReleaseHandle.isCancelled && !h.engine.isRepeating && !h.router.isPressActive, "Primary-button check stops runaway burst")
    expect(h.engine.totalShotCount == 11, "Lost release tick must not fire an extra shot")

    // Lost release in single mode clears cleanly on next leftMouseDown.
    h.primaryButtonPressed = true
    h.engine.setMode(.single)
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    expect(h.engine.totalShotCount == 12 && h.router.isPressActive, "Single shot fired")
    h.emit(.leftMouseDown(supportsPressure: false))
    expect(!h.router.isPressActive && h.engine.totalShotCount == 12, "Plain mouse click clears stale fired press without firing")
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    expect(h.engine.totalShotCount == 13, "Fresh Force Touch press works after lost release")

    // Foreground continuous burst is unaffected by background primary-button check.
    let fg = BackgroundHarness(mode: .continuous, foregroundActive: true, primaryButtonPressed: false)
    fg.engine.receive(stage: 1)
    fg.engine.receive(stage: 2)
    for _ in 0..<10 {
        fg.scheduler.fireActive()
    }
    expect(fg.engine.totalShotCount == 11 && fg.engine.isRepeating, "Foreground burst unaffected by background button check")
}

test("Disable and system sleep cancel background burst and reject stale ticks") {
    let h = BackgroundHarness(mode: .continuous)

    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    let disableHandle = h.scheduler.handles.last!
    h.router.setEnabled(false)
    expect(disableHandle.isCancelled && !h.engine.isRepeating && !h.router.isPressActive, "Disable cancels active burst")
    disableHandle.fireEvenIfCancelled()
    expect(h.engine.totalShotCount == 1, "Stale tick after disable is ignored")

    h.router.setEnabled(true)
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    let sleepHandle = h.scheduler.handles.last!
    h.router.stopActivePress(reason: .sleep)
    expect(sleepHandle.isCancelled && !h.engine.isRepeating && !h.router.isPressActive, "Sleep cancels active burst")
    expect(h.router.isEnabled, "Sleep preserves user opt-in toggle state")
    sleepHandle.fireEvenIfCancelled()
    expect(h.engine.totalShotCount == 2, "Stale tick after sleep is ignored")
}

test("Background clicks and first-stage pressure never substitute for real stage two") {
    let h = BackgroundHarness(mode: .continuous)
    h.emit(.leftMouseDown(supportsPressure: true))
    expect(h.router.lastPressureStage == 0, "A capable click reports no pressure stage")
    h.emit(.leftMouseUp)
    h.emit(.pressure(stage: 1, endedOrCancelled: false))
    h.emit(.pressure(stage: 3, endedOrCancelled: false))
    h.emit(.pressure(stage: 0, endedOrCancelled: true))
    expect(h.router.lastPressureStage == 1, "Keep last true stage after release")
    expect(h.engine.totalShotCount == 0 && h.scheduler.handles.isEmpty, "No timer or shot without stage two")
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    h.emit(.pressure(stage: 1, endedOrCancelled: false))
    h.emit(.leftMouseUp)
    expect(h.router.lastPressureStage == 2 && h.engine.totalShotCount == 1, "Keep peak stage despite easing")
    h.router.setEnabled(false)
    expect(h.router.lastPressureStage == nil, "Turning off clears pressure status")
}

// MARK: - FocusGrid tests

test("FocusGrid returns empty on invalid or flat inputs") {
    expect(FocusGrid.cells(luma: [], width: 0, height: 0).isEmpty, "Empty buffer returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 88 * 56), width: -88, height: 56).isEmpty, "Negative width returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 100), width: Int.max, height: 2).isEmpty, "Overflowing dimensions return empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 70), width: 10, height: 7).isEmpty, "Width < 11 returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 88 * 56 - 1), width: 88, height: 56).isEmpty, "Truncated buffer returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 0, count: 88 * 56), width: 88, height: 56).isEmpty, "Flat black returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 200, count: 132 * 84), width: 132, height: 84).isEmpty, "Flat gray 132x84 returns empty")

    var ramp = [UInt8](repeating: 0, count: 88 * 56)
    for y in 0..<56 {
        for x in 0..<88 { ramp[y * 88 + x] = UInt8(x) }
    }
    expect(FocusGrid.cells(luma: ramp, width: 88, height: 56).isEmpty, "Smooth subtle ramp returns empty")
}

test("FocusGrid preserves top-left row-major orientation, shifts with position, and biases modestly toward center") {
    func box(_ w: Int, _ h: Int, xs: Range<Int>, ys: Range<Int>, value: UInt8 = 240) -> [UInt8] {
        var img = [UInt8](repeating: 16, count: w * h)
        for y in ys { for x in xs { img[y * w + x] = value } }
        return img
    }

    // Top-left box in 88x56 (inside cell 0: x 2..<6, y 2..<6).
    let topLeft = FocusGrid.cells(luma: box(88, 56, xs: 2..<6, ys: 2..<6), width: 88, height: 56)
    expect(topLeft == [0], "Top-left feature must map to cell 0, got \(topLeft)")

    // Bottom-right box in 132x84 (inside cell 76: x 122..<130, y 74..<82).
    let bottomRight = FocusGrid.cells(luma: box(132, 84, xs: 122..<130, ys: 74..<82), width: 132, height: 84)
    expect(bottomRight == [76], "Bottom-right feature must map to cell 76, got \(bottomRight)")

    // Position shift: left bar (col 2) vs right bar (col 8).
    let leftCells = FocusGrid.cells(luma: box(88, 56, xs: 18..<22, ys: 16..<40), width: 88, height: 56)
    let rightCells = FocusGrid.cells(luma: box(88, 56, xs: 66..<70, ys: 16..<40), width: 88, height: 56)
    expect(!leftCells.isEmpty && leftCells.allSatisfy { $0 % 11 == 2 }, "Left bar selects col 2 cells, got \(leftCells)")
    expect(!rightCells.isEmpty && rightCells.allSatisfy { $0 % 11 == 8 }, "Right bar selects col 8 cells, got \(rightCells)")
    expect(leftCells == FocusGrid.cells(luma: box(88, 56, xs: 18..<22, ys: 16..<40), width: 88, height: 56), "Selection must be deterministic")

    // Equal contrast near center (cell 37) vs corner (cell 0): center bias ranks 37 first.
    var dual = box(88, 56, xs: 2..<6, ys: 2..<6)
    for y in 26..<30 { for x in 34..<38 { dual[y * 88 + x] = 240 } }
    let dualCells = FocusGrid.cells(luma: dual, width: 88, height: 56)
    expect(dualCells.first == 37 && dualCells.contains(0), "Center bias should rank cell 37 ahead of corner cell 0, got \(dualCells)")
}

test("FocusGrid caps at 8 unique cells and never selects center cell 38") {
    for (w, h) in [(88, 56), (132, 84)] {
        var checker = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h {
            for x in 0..<w { checker[y * w + x] = ((x + y) & 1 == 0) ? 255 : 0 }
        }
        let cells = FocusGrid.cells(luma: checker, width: w, height: h)
        expect(cells.count == 8, "Busy contrast image must cap at 8 cells, got \(cells.count)")
        expect(Set(cells).count == cells.count, "Returned cells must be unique")
        expect(cells.allSatisfy { $0 >= 0 && $0 < 77 && $0 != 38 }, "All cells must be in 0..<77 and avoid center 38")
    }

    // Bright patch strictly centered on cell 38 (x 41..<47, y 25..<31 in 88x56) must still exclude 38.
    var centerOnly = [UInt8](repeating: 16, count: 88 * 56)
    for y in 25..<31 { for x in 41..<47 { centerOnly[y * 88 + x] = 240 } }
    expect(!FocusGrid.cells(luma: centerOnly, width: 88, height: 56).contains(38), "Center cell 38 must never be selected")
}

print("ShutterPad tests passed (\(passedTests) suites).")
