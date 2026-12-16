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

print("PressCycle & ShutterEngine tests passed (\(passedTests) suites).")
