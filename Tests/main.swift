func check(_ stages: [Int], _ expected: [Cue]) {
    var cycle = PressCycle()
    var actual: [Cue] = []
    for stage in stages {
        actual += cycle.receive(stage: stage)
    }
    precondition(actual == expected, "Unexpected cues for \(stages)")
}
check([0, 0], [])
check([1, 1, 0], [.focus])
check([1, 2, 2, 1, 2, 0], [.focus, .shutter])
check([2, 0], [.focus, .shutter])
check([1, 0, 1, 2, 0, 1, 2, 0], [.focus, .focus, .shutter, .focus, .shutter])
print("PressCycle tests passed.")
