// One complete press can produce at most one focus cue and one shutter cue.
enum Cue: String { case focus, shutter }

struct PressCycle {
    private(set) var focused = false
    private(set) var fired = false

    mutating func reset() {
        focused = false
        fired = false
    }

    mutating func receive(stage: Int) -> [Cue] {
        guard stage > 0 else { reset(); return [] }
        var cues: [Cue] = []
        if !focused {
            focused = true
            cues.append(.focus)
        }
        if stage >= 2 && !fired {
            fired = true
            cues.append(.shutter)
        }
        return cues
    }
}
