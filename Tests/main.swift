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
    var localPressActive: Bool
    var primaryButtonPressed: Bool
    var events: [FeedbackEvent] = []
    var router: BackgroundShutterRouter!

    init(
        mode: DriveMode = .single,
        hapticsEnabled: Bool = true,
        localPressActive: Bool = false,
        primaryButtonPressed: Bool = true,
        enabled: Bool = true
    ) {
        self.engine = ShutterEngine(mode: mode, hapticsEnabled: hapticsEnabled, scheduler: scheduler)
        self.localPressActive = localPressActive
        self.primaryButtonPressed = primaryButtonPressed
        self.engine.onFeedback = { [weak self] in self?.events.append($0) }
        self.router = BackgroundShutterRouter(
            engine: engine,
            isLocalPressActive: { [weak self] in self?.localPressActive ?? false },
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

test("Local press guard prevents duplicate engine triggers and hands off safely with background bursts") {
    // When no local press is active, background single-shot routes immediately and preserves diagnostics.
    let single = BackgroundHarness(mode: .single, localPressActive: false)
    single.emit(.leftMouseDown(supportsPressure: true))
    single.emit(.pressure(stage: 2, endedOrCancelled: false, behavior: .twoStage))
    single.emit(.leftMouseUp)
    expect(single.events.map(\.cue) == [.focus, .shutter] && single.engine.totalShotCount == 1,
           "Background single shot routes when no local press is active")
    expect(single.router.lastPress == BackgroundPressDiagnostic(peakStage: 2, pressureBehavior: .twoStage, focused: true, shutterCount: 1),
           "Background diagnostic records single shot")

    // Active local press blocks background events from clobbering engine state or diagnostics.
    let h = BackgroundHarness(mode: .continuous, localPressActive: true)
    h.engine.receive(stage: 1)
    h.engine.receive(stage: 2)
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    h.emit(.leftMouseUp)
    h.emit(.pressure(stage: 0, endedOrCancelled: true))
    expect(h.engine.isRepeating && h.engine.totalShotCount == 1 && !h.router.isPressActive && h.router.lastPress == nil,
           "Background events during active local press do not clobber foreground press or diagnostics")
    h.scheduler.fireActive()
    expect(h.engine.totalShotCount == 2, "Local burst continues normally")
    h.engine.stop(reason: .release)

    // Background burst runs when local press ends; explicit handoff cancels burst and drops stale ticks.
    h.localPressActive = false
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    let bgHandle = h.scheduler.handles.last!
    expect(h.engine.isRepeating && h.router.isPressActive && h.engine.totalShotCount == 3, "Background burst active when local idle")

    h.router.stopActivePress(reason: .deactivation)
    h.localPressActive = true
    expect(bgHandle.isCancelled && !h.engine.isRepeating && !h.router.isPressActive, "Handoff to local press cancels background burst")
    bgHandle.fireEvenIfCancelled()
    expect(h.engine.totalShotCount == 3, "Stale tick after handoff is dropped")

    // Pre-tick local-press guard stops background burst even before explicit stopActivePress.
    h.localPressActive = false
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    let preTickHandle = h.scheduler.handles.last!
    expect(h.engine.totalShotCount == 4, "New background burst shot #1")
    h.localPressActive = true
    h.scheduler.fireActive()
    expect(preTickHandle.isCancelled && !h.engine.isRepeating && !h.router.isPressActive && h.engine.totalShotCount == 4,
           "Pre-tick local-press guard stops background burst")
    preTickHandle.fireEvenIfCancelled()
    expect(h.engine.totalShotCount == 4, "Stale tick after pre-tick local-press stop is dropped")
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
    let fg = BackgroundHarness(mode: .continuous, localPressActive: true, primaryButtonPressed: false)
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
    expect(h.router.lastPress?.peakStage == 0, "A capable click reports no pressure stage")
    h.emit(.leftMouseUp)
    h.emit(.pressure(stage: 1, endedOrCancelled: false))
    h.emit(.pressure(stage: 3, endedOrCancelled: false))
    h.emit(.pressure(stage: 0, endedOrCancelled: true))
    expect(h.router.lastPress?.peakStage == 1, "Keep last true stage after release")
    expect(h.engine.totalShotCount == 0 && h.scheduler.handles.isEmpty, "No timer or shot without stage two")
    h.emit(.pressure(stage: 2, endedOrCancelled: false))
    h.emit(.pressure(stage: 1, endedOrCancelled: false))
    h.emit(.leftMouseUp)
    expect(h.router.lastPress?.peakStage == 2 && h.engine.totalShotCount == 1, "Keep peak stage despite easing")
    h.router.setEnabled(false)
    expect(h.router.lastPress?.peakStage == nil, "Turning off clears pressure status")
}

test("A late mouse-down without a pressure flag cannot split a real press") {
    for stage in [1, 2] {
        let h = BackgroundHarness(mode: .single)
        h.emit(.pressure(stage: stage, endedOrCancelled: false))
        h.emit(.leftMouseDown(supportsPressure: false))
        h.emit(.pressure(stage: 2, endedOrCancelled: false))
        h.emit(.leftMouseUp)
        expect(h.events.map(\.cue) == [.focus, .shutter], "One press must yield one focus and one shot")
        expect(h.router.lastPress?.shutterCount == 1, "Shot count matches forwarded events")
    }
}

test("Background diagnostics distinguish unsupported pressure, single-stage behavior, focus, and burst shot counts") {
    let h = BackgroundHarness(mode: .three)
    expect(h.router.lastPress == nil, "Diagnostics start empty before any background press")
    expect(BackgroundPressDiagnostic.statusTitle(for: h.router.lastPress) == "等待背景按壓", "Idle status title")

    h.emit(.leftMouseDown(supportsPressure: false))
    h.emit(.leftMouseUp)
    expect(!h.router.isPressActive, "Plain mouse click should remain idle")
    expect(
        h.router.lastPress == BackgroundPressDiagnostic(pressureSupported: false),
        "Unsupported click records unsupported pressure without focus or shots"
    )
    expect(
        BackgroundPressDiagnostic.statusTitle(for: h.router.lastPress) == "上次背景按壓　不支援壓力 · 無對焦 · 無快門",
        "Unsupported pressure title"
    )
    expect(h.engine.totalShotCount == 0, "Unsupported click never fires")

    // Pressure-capable click without pressure events records stage 0, focus, and zero shots.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.leftMouseUp)
    expect(
        h.router.lastPress == BackgroundPressDiagnostic(peakStage: 0, focused: true),
        "Capable click records focus with zero shots"
    )
    expect(
        BackgroundPressDiagnostic.statusTitle(for: h.router.lastPress) == "上次背景按壓　僅收到點擊 · 對焦 · 無快門",
        "Capable click status title"
    )

    // Single-stage-only target behavior records stage 1, focus, no shot, and single-stage distinction.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 1, endedOrCancelled: false, behavior: .singleStageOnly))
    h.emit(.pressure(stage: 0, endedOrCancelled: true, behavior: .singleStageOnly))
    h.emit(.leftMouseUp)
    expect(
        h.router.lastPress == BackgroundPressDiagnostic(peakStage: 1, pressureBehavior: .singleStageOnly, focused: true),
        "Single-stage behavior is preserved after release"
    )
    expect(
        BackgroundPressDiagnostic.statusTitle(for: h.router.lastPress) == "上次背景按壓　第一段（僅單段） · 對焦 · 無快門",
        "Single-stage status title"
    )

    // Real stage 2 three-shot burst records all forwarded shots (including repeats).
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 2, endedOrCancelled: false, behavior: .twoStage))
    h.scheduler.fireActive()
    h.scheduler.fireActive()
    h.emit(.leftMouseUp)
    expect(
        h.router.lastPress == BackgroundPressDiagnostic(peakStage: 2, pressureBehavior: .twoStage, focused: true, shutterCount: 3),
        "Three-shot burst diagnostic records all 3 forwarded shots"
    )
    expect(
        BackgroundPressDiagnostic.statusTitle(for: h.router.lastPress) == "上次背景按壓　第二段 · 對焦 · 快門 3 次",
        "Burst shot count status title"
    )

    // Continuous burst stopped by lost release keeps full forwarded shot count.
    h.engine.setMode(.continuous)
    h.emit(.pressure(stage: 2, endedOrCancelled: false, behavior: .twoStage))
    h.scheduler.fireActive()
    h.scheduler.fireActive()
    h.primaryButtonPressed = false
    h.scheduler.fireActive()
    h.emit(.pressure(stage: 1, endedOrCancelled: true, behavior: .twoStage))
    expect(!h.router.isPressActive && h.router.lastPress?.shutterCount == 3 && h.router.lastPress?.peakStage == 2,
           "Lost-release stop and trailing end event preserve continuous burst shot count and peak stage")
}

test("Terminal pressure events retain real peak without fabricating shots and never clobber finished bursts") {
    let h = BackgroundHarness(mode: .continuous)

    // Active press receiving stage 2 only on ended/cancelled retains peak 2 with zero shots.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 1, endedOrCancelled: false, behavior: .twoStage))
    h.emit(.pressure(stage: 2, endedOrCancelled: true, behavior: .twoStage))
    expect(!h.router.isPressActive && h.engine.totalShotCount == 0 && h.scheduler.handles.isEmpty,
           "Ended/cancelled stage 2 must never fire or schedule burst")
    expect(
        h.router.lastPress == BackgroundPressDiagnostic(peakStage: 2, pressureBehavior: .twoStage, focused: true),
        "Terminal stage 2 retains real peak with zero shots"
    )
    expect(
        BackgroundPressDiagnostic.statusTitle(for: h.router.lastPress) == "上次背景按壓　第二段（僅結束事件） · 對焦 · 無快門",
        "Terminal stage 2 status title"
    )

    // Invalid stage 3 on terminal event does not corrupt peak stage.
    h.emit(.pressure(stage: 1, endedOrCancelled: false, behavior: .twoStage))
    h.emit(.pressure(stage: 3, endedOrCancelled: true, behavior: .twoStage))
    expect(!h.router.isPressActive && h.router.lastPress?.peakStage == 1 && h.router.lastPress?.shutterCount == 0,
           "Invalid terminal stage 3 stops press without corrupting peak stage")

    // Raced leftMouseUp before trailing terminal pressure promotes peak without fabricating shots.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 1, endedOrCancelled: false, behavior: .twoStage))
    h.emit(.leftMouseUp)
    h.emit(.pressure(stage: 2, endedOrCancelled: true, behavior: .twoStage))
    expect(h.engine.totalShotCount == 0, "Trailing terminal stage 2 after leftMouseUp must never fire")
    expect(h.router.lastPress?.peakStage == 2 && h.router.lastPress?.focused == true && h.router.lastPress?.shutterCount == 0,
           "Trailing terminal stage 2 updates peak while preserving focus and zero shots")

    // Raced leftMouseUp after a real stage-2 burst is not clobbered by trailing lower-stage terminal event.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 2, endedOrCancelled: false, behavior: .twoStage))
    h.scheduler.fireActive()
    h.emit(.leftMouseUp)
    h.emit(.pressure(stage: 1, endedOrCancelled: true, behavior: .twoStage))
    expect(h.router.lastPress?.peakStage == 2 && h.router.lastPress?.shutterCount == 2,
           "Trailing stage-1 end after leftMouseUp must not clobber peak 2 or burst shot count")

    // Standalone terminal stage 2 while idle records peak 2 with no focus and no shot.
    h.emit(.pressure(stage: 2, endedOrCancelled: true, behavior: .twoStage))
    expect(h.engine.totalShotCount == 2, "Standalone terminal stage 2 must not fire")
    expect(
        h.router.lastPress == BackgroundPressDiagnostic(peakStage: 2, pressureBehavior: .twoStage),
        "Standalone terminal stage 2 records peak without focus or shots"
    )
}

test("Foreground shots stay isolated from background diagnostics and shutdown detaches hooks") {
    let h = BackgroundHarness(mode: .single, localPressActive: false)
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 1, endedOrCancelled: false, behavior: .singleStageOnly))
    h.emit(.leftMouseUp)
    let saved = h.router.lastPress

    // Foreground press increments engine.totalShotCount without mutating background lastPress.
    h.localPressActive = true
    h.engine.receive(stage: 1)
    h.engine.receive(stage: 2)
    h.engine.receive(stage: 0)
    expect(h.engine.totalShotCount == 1, "Foreground shot increments shared foreground count")
    expect(h.router.lastPress == saved, "Foreground press must not overwrite background last-press diagnostic")

    // Blocked background event while local press is active does not overwrite lastPress.
    h.emit(.leftMouseDown(supportsPressure: false))
    expect(h.router.lastPress == saved, "Blocked event while local press active leaves lastPress intact")

    h.router.shutdown()
    expect(h.router.lastPress == nil && h.engine.repeatStopReason == nil && h.engine.onCueForwarded == nil,
           "Shutdown clears diagnostics and detaches engine hooks")
}

test("External focusedCaption distinguishes click-only, single-stage, and real two-stage transitions") {
    let h = BackgroundHarness(mode: .single, localPressActive: false)
    expect(h.router.activePressDiagnostic == nil, "Idle router exposes no active diagnostic")

    // Click-only (peakStage == 0): honest caption, not asking to press deeper.
    h.emit(.leftMouseDown(supportsPressure: true))
    expect(h.router.activePressDiagnostic?.peakStage == 0, "Click-only peak stage is 0")
    expect(h.router.activePressDiagnostic?.focusedCaption == "已對焦・尚未收到壓力段數",
           "Click-only external press supplies honest caption")

    // Transition to real stage 1 (two-stage) while engine.stage stays 1: diagnostic updates and caption returns nil.
    let before = h.router.activePressDiagnostic
    h.emit(.pressure(stage: 1, endedOrCancelled: false, behavior: .twoStage))
    expect(h.router.activePressDiagnostic != before && h.router.activePressDiagnostic?.peakStage == 1,
           "Stage 1 arrival updates active diagnostic despite unchanged engine.stage")
    expect(h.router.activePressDiagnostic?.focusedCaption == nil,
           "Real two-stage stage 1 falls back to normal viewfinder caption")
    h.emit(.leftMouseUp)
    expect(h.router.activePressDiagnostic == nil, "Release clears active diagnostic")

    // Single-stage surface avoids asking to press deeper.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 1, endedOrCancelled: false, behavior: .singleStageOnly))
    expect(h.router.activePressDiagnostic?.peakStage == 1 && h.router.activePressDiagnostic?.focusedCaption == "已合焦・此處僅單段",
           "Single-stage external press reports single-stage caption")
    h.emit(.leftMouseUp)
    expect(h.router.activePressDiagnostic == nil, "Release after single-stage clears active diagnostic")
}

test("Calibrated single-finger pressure separates light clicks, deep presses and easing") {
    var depth = TrackpadDepth()
    for value: Float in [0, 95, 97, 108, 241, 253, .nan, .infinity] {
        expect(depth.update(pressure: value) == nil, "Light or invalid input must not fire")
    }
    expect(depth.update(pressure: 257) == true, "Calibrated deep press")
    for value: Float in [1023, 1939, 260, 241, 151] {
        expect(depth.update(pressure: value) == nil, "Held depth does not chatter")
    }
    expect(depth.update(pressure: 144) == false, "Ease pressure before releasing")
    expect(depth.update(pressure: 0) == nil, "No release trigger")
}

test("Background trackpadDepth routes guarded deep press, burst easing, native takeover/dedup, and honest diagnostics") {
    let h = BackgroundHarness(mode: .single, localPressActive: false)
    let staleCallback = h.monitor.callbacks[0]

    // Idle, plain click, button-up, disabled, stale callback, and local-press never trigger from trackpadDepth.
    h.emit(.trackpadDepth(deep: true))
    h.emit(.leftMouseDown(supportsPressure: false))
    h.emit(.trackpadDepth(deep: true))
    h.emit(.leftMouseUp)
    expect(h.events.isEmpty && !h.router.isPressActive, "Idle and plain click ignore trackpadDepth")

    h.primaryButtonPressed = false
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.trackpadDepth(deep: true))
    expect(h.events.map(\.cue) == [.focus] && h.engine.totalShotCount == 0, "Released primary button blocks trackpadDepth")
    h.emit(.leftMouseUp)
    h.primaryButtonPressed = true

    h.events.removeAll()
    h.localPressActive = true
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.trackpadDepth(deep: true))
    expect(h.events.isEmpty, "Active local press blocks trackpadDepth")
    h.localPressActive = false

    h.router.setEnabled(false)
    staleCallback(.leftMouseDown(supportsPressure: true))
    staleCallback(.trackpadDepth(deep: true))
    expect(h.events.isEmpty, "Disabled router and stale callback ignore trackpadDepth")
    h.router.setEnabled(true)

    // Single-shot cycle: fires once, keeps peakStage 0, reports 觸控板深按, resets cleanly across cycles.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.trackpadDepth(deep: true))
    h.emit(.trackpadDepth(deep: true))
    h.emit(.trackpadDepth(deep: false))
    h.emit(.trackpadDepth(deep: true))
    expect(h.events.map(\.cue) == [.focus, .shutter] && h.engine.totalShotCount == 1,
           "trackpadDepth fires once per press without refiring before release")
    expect(h.router.lastPress?.peakStage == 0 && h.router.lastPress?.shutterCount == 1,
           "trackpadDepth preserves peakStage 0 and never impersonates NSEvent.stage 2")
    expect(BackgroundPressDiagnostic.statusTitle(for: h.router.lastPress) == "上次背景按壓　觸控板深按 · 對焦 · 快門 1 次",
           "Diagnostic reports 觸控板深按 with exact shot count")
    h.emit(.leftMouseUp)

    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.trackpadDepth(deep: true))
    h.emit(.leftMouseUp)
    expect(h.engine.totalShotCount == 2, "Fresh press after release triggers next cycle")

    // Burst mode: trackpadDepth(false) eases back to stage 1 and cancels repeating immediately.
    h.engine.setMode(.continuous)
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.trackpadDepth(deep: true))
    h.scheduler.fireActive()
    let burstHandle = h.scheduler.handles.last!
    expect(h.engine.isRepeating && h.engine.totalShotCount == 4, "Burst active via trackpadDepth")
    h.emit(.trackpadDepth(deep: false))
    expect(burstHandle.isCancelled && !h.engine.isRepeating && h.engine.stage == 1,
           "Easing trackpadDepth(false) stops burst immediately")
    burstHandle.fireEvenIfCancelled()
    h.emit(.trackpadDepth(deep: true))
    expect(h.engine.totalShotCount == 4 && !h.engine.isRepeating, "Cannot refire after easing until full release")
    expect(BackgroundPressDiagnostic.statusTitle(for: h.router.lastPress) == "上次背景按壓　觸控板深按 · 對焦 · 快門 2 次",
           "Burst diagnostic reports 觸控板深按 with burst shot count")
    h.emit(.leftMouseUp)

    // Single-stage apps still allow a measured deep press.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.pressure(stage: 1, endedOrCancelled: false, behavior: .singleStageOnly))
    h.emit(.trackpadDepth(deep: true))
    h.emit(.pressure(stage: 1, endedOrCancelled: false, behavior: .singleStageOnly))
    expect(h.engine.totalShotCount == 5 && h.router.lastPress?.peakStage == 1 && h.engine.isRepeating,
           "A single-stage app cannot mask physical depth or stop a held burst")
    expect(h.router.lastPress?.usesTrackpadDepth == true, "Distinguish from native stage two")
    h.emit(.leftMouseUp)

    // Native stage 2 arriving after trackpadDepth(true) takes over without duplicating shutter or letting depth stop burst.
    h.emit(.leftMouseDown(supportsPressure: true))
    h.emit(.trackpadDepth(deep: true))
    expect(h.engine.totalShotCount == 6 && h.engine.isRepeating, "Initial shot fired by trackpadDepth")
    h.emit(.pressure(stage: 2, endedOrCancelled: false, behavior: .twoStage))
    expect(h.engine.totalShotCount == 6 && h.router.lastPress?.peakStage == 2,
           "Late native stage 2 takes over without duplicating shot")
    expect(BackgroundPressDiagnostic.statusTitle(for: h.router.lastPress) == "上次背景按壓　第二段 · 對焦 · 快門 1 次",
           "Native takeover updates diagnostic to 第二段 without double count")
    h.emit(.trackpadDepth(deep: false))
    expect(h.engine.isRepeating, "Once native pressure takes over, trackpadDepth(false) is ignored")
    h.emit(.leftMouseUp)
}

// MARK: - FocusGrid tests

private func isSingleConnectedCluster(_ cells: [Int]) -> Bool {
    guard let first = cells.first else { return true }
    let target = Set(cells)
    var seen: Set<Int> = [first]
    var queue = [first]
    while let current = queue.popLast() {
        let r = current / FocusGrid.cols, c = current % FocusGrid.cols
        for dr in -1...1 {
            for dc in -1...1 where dr != 0 || dc != 0 {
                let nr = r + dr, nc = c + dc
                guard nr >= 0 && nr < FocusGrid.rows && nc >= 0 && nc < FocusGrid.cols else { continue }
                let idx = nr * FocusGrid.cols + nc
                if target.contains(idx) && seen.insert(idx).inserted {
                    queue.append(idx)
                }
            }
        }
    }
    return seen.count == target.count
}

private func makeLuma(_ w: Int, _ h: Int, background: UInt8 = 16, draw: (inout [UInt8]) -> Void = { _ in }) -> [UInt8] {
    var img = [UInt8](repeating: background, count: w * h)
    draw(&img)
    return img
}

private func paintBox(_ img: inout [UInt8], w: Int, xs: Range<Int>, ys: Range<Int>, value: UInt8 = 240) {
    for y in ys { for x in xs { img[y * w + x] = value } }
}

test("FocusGrid returns empty on malformed buffers and flat scenes") {
    expect(FocusGrid.cells(luma: [], width: 0, height: 0).isEmpty, "Empty buffer returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 176 * 112), width: -176, height: 112).isEmpty, "Negative width returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 176 * 112), width: 176, height: -112).isEmpty, "Negative height returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 100), width: Int.max, height: 2).isEmpty, "Overflowing dimensions return empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 16 * 11), width: 16, height: 11).isEmpty, "Width < cols returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 17 * 10), width: 17, height: 10).isEmpty, "Height < rows returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 176 * 112 - 1), width: 176, height: 112).isEmpty, "Truncated buffer returns empty")
    expect(FocusGrid.cells(luma: [UInt8](repeating: 128, count: 176 * 112 + 1), width: 176, height: 112).isEmpty, "Oversized buffer returns empty")

    expect(FocusGrid.cells(luma: makeLuma(176, 112, background: 0), width: 176, height: 112).isEmpty, "Flat black returns empty")
    expect(FocusGrid.cells(luma: makeLuma(176, 112, background: 200), width: 176, height: 112).isEmpty, "Flat gray returns empty")
    let ramp = makeLuma(176, 112) { img in
        for y in 0..<112 { for x in 0..<176 { img[y * 176 + x] = UInt8(x) } }
    }
    expect(FocusGrid.cells(luma: ramp, width: 176, height: 112).isEmpty, "Smooth subtle ramp returns empty")
}

test("FocusGrid is deterministic, preserves central targets, and varies shape/count within one connected cluster") {
    let centerCell = 5 * FocusGrid.cols + 8

    // Strictly centered tiny target must select the center cell (never dropped) and tolerate non-finite focus safely.
    let centerDot = makeLuma(176, 112) { paintBox(&$0, w: 176, xs: 85..<91, ys: 53..<59) }
    let centerHit = FocusGrid.cells(luma: centerDot, width: 176, height: 112)
    expect(centerHit == [centerCell], "Central target must select center cell \(centerCell), got \(centerHit)")
    expect(FocusGrid.cells(luma: centerDot, width: 176, height: 112, focus: CGPoint(x: CGFloat.nan, y: CGFloat.infinity)) == centerHit,
           "Non-finite focus falls back safely to centered bias")

    // Varying shapes: horizontal bar vs vertical bar vs compact 2D subject vs dense checkerboard.
    let hBar = makeLuma(176, 112) { paintBox(&$0, w: 176, xs: 55..<121, ys: 54..<58) }
    let vBar = makeLuma(176, 112) { paintBox(&$0, w: 176, xs: 86..<90, ys: 24..<88) }
    let compact2D = makeLuma(176, 112) { paintBox(&$0, w: 176, xs: 74..<102, ys: 42..<70) }
    let hCells = FocusGrid.cells(luma: hBar, width: 176, height: 112)
    let vCells = FocusGrid.cells(luma: vBar, width: 176, height: 112)
    let boxCells = FocusGrid.cells(luma: compact2D, width: 176, height: 112)

    expect(hCells == FocusGrid.cells(luma: hBar, width: 176, height: 112), "Selection must be deterministic")
    expect(hCells.count >= 3 && hCells.allSatisfy { $0 / FocusGrid.cols == 5 }, "Horizontal bar forms horizontal strip, got \(hCells)")
    expect(vCells.count >= 3 && vCells.allSatisfy { $0 % FocusGrid.cols == 8 }, "Vertical bar forms vertical strip, got \(vCells)")
    expect(boxCells.count >= 4 && boxCells.count <= FocusGrid.limit, "Compact 2D target grows a multi-cell cluster, got \(boxCells)")
    expect(Set(boxCells.map { $0 / FocusGrid.cols }).count >= 2 && Set(boxCells.map { $0 % FocusGrid.cols }).count >= 2,
           "Compact 2D target spans rows and cols, got \(boxCells)")
    expect(isSingleConnectedCluster(hCells) && isSingleConnectedCluster(vCells) && isSingleConnectedCluster(boxCells),
           "All clusters must be single 8-connected components")

    // Dense uniform texture caps at limit, stays tightly connected around center, and includes center cell.
    let checker = makeLuma(176, 112) { img in
        for y in 0..<112 { for x in 0..<176 { img[y * 176 + x] = ((x + y) & 1 == 0) ? 255 : 0 } }
    }
    let dense = FocusGrid.cells(luma: checker, width: 176, height: 112)
    expect(dense.count == FocusGrid.limit && Set(dense).count == dense.count, "Dense texture caps at \(FocusGrid.limit) unique cells, got \(dense.count)")
    expect(dense.contains(centerCell) && isSingleConnectedCluster(dense), "Dense cluster includes center and stays connected, got \(dense)")
    expect(dense.allSatisfy { abs($0 % FocusGrid.cols - 8) <= 2 && abs($0 / FocusGrid.cols - 5) <= 2 },
           "Dense cluster stays tightly bounded near cursor, got \(dense)")
}

test("FocusGrid tracks moving shapes smoothly without scatter") {
    let leftImg = makeLuma(176, 112) { paintBox(&$0, w: 176, xs: 22..<46, ys: 44..<68) }
    let midImg = makeLuma(176, 112) { paintBox(&$0, w: 176, xs: 76..<100, ys: 44..<68) }
    let rightImg = makeLuma(176, 112) { paintBox(&$0, w: 176, xs: 130..<154, ys: 44..<68) }
    let topImg = makeLuma(176, 112) { paintBox(&$0, w: 176, xs: 76..<100, ys: 12..<36) }
    let botImg = makeLuma(176, 112) { paintBox(&$0, w: 176, xs: 76..<100, ys: 76..<100) }

    let left = FocusGrid.cells(luma: leftImg, width: 176, height: 112)
    let mid = FocusGrid.cells(luma: midImg, width: 176, height: 112)
    let right = FocusGrid.cells(luma: rightImg, width: 176, height: 112)
    let top = FocusGrid.cells(luma: topImg, width: 176, height: 112)
    let bot = FocusGrid.cells(luma: botImg, width: 176, height: 112)

    func meanCol(_ cs: [Int]) -> Double { Double(cs.map { $0 % FocusGrid.cols }.reduce(0, +)) / Double(cs.count) }
    func meanRow(_ cs: [Int]) -> Double { Double(cs.map { $0 / FocusGrid.cols }.reduce(0, +)) / Double(cs.count) }

    expect(!left.isEmpty && !mid.isEmpty && !right.isEmpty && !top.isEmpty && !bot.isEmpty, "Moving shape must always be detected")
    expect(meanCol(left) < meanCol(mid) && meanCol(mid) < meanCol(right), "Cluster must shift right with moving shape")
    expect(meanRow(top) < meanRow(bot), "Cluster must shift down with moving shape")
    expect([left, mid, right, top, bot].allSatisfy(isSingleConnectedCluster), "Every shifted position stays a single connected cluster")
}

test("FocusGrid locks onto one target near true cursor without scattering across dual targets") {
    // Target A near center (moderate contrast) + Target B at top-left corner (higher contrast).
    let dual = makeLuma(176, 112) { img in
        paintBox(&img, w: 176, xs: 2..<24, ys: 2..<24, value: 255)    // Corner target (rows 0..2, cols 0..2)
        paintBox(&img, w: 176, xs: 78..<98, ys: 46..<66, value: 160)  // Center target (rows 4..6, cols 7..9)
    }

    // Center cursor -> selects ONLY center target, zero corner cells.
    let centerPick = FocusGrid.cells(luma: dual, width: 176, height: 112, focus: CGPoint(x: 0.5, y: 0.5))
    expect(!centerPick.isEmpty && isSingleConnectedCluster(centerPick), "Center dual pick must be a single connected cluster")
    expect(centerPick.allSatisfy { ($0 % FocusGrid.cols) >= 6 && ($0 / FocusGrid.cols) >= 3 },
           "Center cursor must ignore disconnected corner target, got \(centerPick)")

    // True cursor at top-left edge (as when clamped at screen edge) -> selects ONLY corner target, zero center cells.
    let edgePick = FocusGrid.cells(luma: dual, width: 176, height: 112, focus: CGPoint(x: 0.04, y: 0.06))
    expect(!edgePick.isEmpty && isSingleConnectedCluster(edgePick), "Edge dual pick must be a single connected cluster")
    expect(edgePick.allSatisfy { ($0 % FocusGrid.cols) <= 3 && ($0 / FocusGrid.cols) <= 3 },
           "Edge cursor must lock onto corner target without jumping to center, got \(edgePick)")
}

test("FocusGrid handles edge clamping, display switches, and compact Sony rect geometry") {
    let leftScreen = CGRect(x: -1920, y: -100, width: 1920, height: 1080)
    let mainScreen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    let screens = [leftScreen, mainScreen]

    expect(FocusGrid.displayIndex(for: CGPoint(x: 10, y: 10), in: []) == nil, "Empty screen list returns nil")
    expect(FocusGrid.displayIndex(for: CGPoint(x: -2000, y: 500), in: screens) == nil, "Do not sample an unrelated screen")
    expect(FocusGrid.displayIndex(for: CGPoint(x: -500, y: 400), in: screens) == 0, "Point on external display picks index 0")
    expect(FocusGrid.displayIndex(for: CGPoint(x: 0, y: 400), in: screens) == 1, "Shared seam x=0 picks main display")
    expect(FocusGrid.displayIndex(for: CGPoint(x: 1512, y: 982), in: screens) == 1, "Exact outer maxX/maxY edge stays on main display")
    expect(FocusGrid.displayIndex(for: CGPoint(x: -1920, y: 980), in: screens) == 0, "Exact top-left corner of external display picks index 0")

    // Corner clamping and sourceRect/focusPoint orientation on both displays.
    let extTopLeft = FocusGrid.placement(cursor: CGPoint(x: -1920, y: 980), in: leftScreen, screen: leftScreen)!
    expect(extTopLeft.panelFrame == leftScreen, "Background panel covers entire cursor display")
    expect(extTopLeft.sampleRect == CGRect(x: -1920, y: 868, width: 176, height: 112), "External top-left sample rect clamps inside display")
    expect(extTopLeft.sourceRect == CGRect(x: 0, y: 0, width: 176, height: 112), "External top-left sourceRect maps to display-local (0,0)")
    expect(abs(extTopLeft.focusPoint.x) < 1e-6 && abs(extTopLeft.focusPoint.y) < 1e-6, "Top-left corner focusPoint is (0,0)")

    let mainBotRight = FocusGrid.placement(cursor: CGPoint(x: 1512, y: 0), in: mainScreen, screen: mainScreen)!
    expect(mainBotRight.sampleRect == CGRect(x: 1336, y: 0, width: 176, height: 112), "Main bottom-right sample rect clamps inside display")
    expect(mainBotRight.sourceRect == CGRect(x: 1336, y: 870, width: 176, height: 112), "Main bottom-right sourceRect stays within display bounds")
    expect(abs(mainBotRight.focusPoint.x - 1) < 1e-6 && abs(mainBotRight.focusPoint.y - 1) < 1e-6, "Bottom-right corner focusPoint is (1,1)")

    // Static stability & shift tracking: small tremor keeps sampleRect stationary, larger shift moves it cleanly.
    let p1 = FocusGrid.placement(cursor: CGPoint(x: 700, y: 450), in: mainScreen, screen: mainScreen)!
    let p2 = FocusGrid.placement(cursor: CGPoint(x: 702, y: 451), in: mainScreen, screen: mainScreen,
                                 previousSampleOrigin: p1.sampleRect.origin)!
    let p3 = FocusGrid.placement(cursor: CGPoint(x: 730, y: 450), in: mainScreen, screen: mainScreen,
                                 previousSampleOrigin: p2.sampleRect.origin)!
    expect(p1.sampleRect == p2.sampleRect, "Small tremor keeps localized sampleRect stable")
    expect(p3.sampleRect.minX > p1.sampleRect.minX, "Deliberate shift moves localized sampleRect")

    // Compact square & fallback rects stay strictly inside panel bounds on edges.
    let extBounds = CGRect(origin: .zero, size: leftScreen.size)
    let fallbackRects = FocusGrid.rects(for: [], in: extTopLeft)
    expect(fallbackRects.count == 1 && fallbackRects[0].width == FocusGrid.fallbackSize && extBounds.contains(fallbackRects[0]),
           "Fallback renders a single small square inside panel bounds")

    let adjacent = FocusGrid.rects(for: [0, 1], in: extTopLeft)
    expect(adjacent.count == 2 && adjacent.allSatisfy { $0.width == FocusGrid.squareSize && $0.height == FocusGrid.squareSize && extBounds.contains($0) },
           "Cluster squares use compact dimensions and stay inside panel bounds")
    expect(adjacent[1].minX - adjacent[0].minX == FocusGrid.pitch, "Adjacent squares advance by exact pitch")

    // Area smaller than 176x112 returns nil cleanly.
    expect(FocusGrid.placement(cursor: CGPoint(x: 50, y: 50), in: CGRect(x: 0, y: 0, width: 100, height: 100), screen: mainScreen) == nil,
           "Area smaller than localized sample size returns nil")
}

print("ShutterPad tests passed (\(passedTests) suites).")
