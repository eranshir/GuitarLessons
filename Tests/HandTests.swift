import Foundation

@main struct HandTests {
  static func main() throws {
    func event(_ t: Double, _ notes: [(Int, Int, String)]) -> Event {
      Event(
        time: t, duration: 0.22, notes: notes.map { Note(string: $0.0, fret: $0.1, tech: $0.2) },
        bar: 1, chord: nil)
    }
    func check(_ condition: Bool, _ label: String) {
      guard condition else {
        print("Failed", label)
        exit(1)
      }
      print("PASS", label)
    }
    let pluck = Event(
      time: 0, duration: 0.3,
      notes: [
        Note(string: 2, fret: 3, tech: "", finger: 4, pick: "m"),
        Note(string: 6, fret: 0, tech: "", finger: 0, pick: "p"),
      ],
      bar: 0, chord: "G", attack: "pluck", evidence: "inferred")
    let pinch = HandPlan([pluck])
    check(pinch.grips[0].fingers == [.little, .open], "Keep Astra fretting fingers")
    check(
      pluck.strokeSymbol == "pm" && pluck.rightHand == "Thumb → 6   +   Middle → 2",
      "Show simultaneous picks")
    var up = pluck
    up.attack = "up"
    check(up.strokeSymbol == "↑" && up.rightHand.hasSuffix("2 · 6"), "Strum from high to low")
    let fill = [
      event(0, [(5, 12, "h/p"), (6, 12, "")]), event(0.2, [(5, 14, "")]), event(0.4, [(3, 12, "")]),
      event(0.6, [(3, 12, "tie"), (4, 14, "")]), event(0.9, [(6, 3, "")]),
    ]
    let plan = HandPlan(fill)
    check(plan.grips[0].fingers == [.index, .index], "Index barre")
    check(
      plan.grips[1].fingers == [.ring] && plan.grips[3].position == 12,
      "Hold position through the fill")
    check(plan.nextShift[0] == 4 && plan.nextShift[4] == nil, "Preview the next shift")
    check(plan.cue(0).contains("Hammer"), "Hammer-on instruction")
    check(plan.cue(0, language: "ja").contains("ハンマリング"), "Japanese hammer-on instruction")
    check(plan.cue(0, language: "fr") == plan.cue(0), "Use English without a translation")
    let release = [
      event(0, [(2, 13, "h/p")]), event(0.2, [(2, 12, "")]), event(0.5, [(2, 15, "b")]),
    ]
    let phrase = HandPlan(release)
    check(
      phrase.grips[0].fingers == [.middle] && phrase.grips[1].fingers == [.index],
      "Prepare pull-off")
    check(phrase.grips[2].fingers == [.ring], "Support a bend")
    let slide = HandPlan([event(0, [(3, 5, "/")]), event(0.22, [(3, 9, "")])])
    check(slide.grips[0].fingers == slide.grips[1].fingers, "Slide on one finger")
    let test = [
      event(0, [(1, 3, ""), (2, 0, ""), (3, 3, "")]), event(0.3, [(2, 0, "×"), (3, 0, "")]),
      event(0.6, [(1, 1, ""), (4, 9, "")]),
    ]
    let grips = HandPlan(test).grips
    check(
      grips[0].reliable && grips[0].fingers[0] != grips[0].fingers[2], "Open string blocks a barre")
    check(grips[1].fingers == [.mute, .open], "Open and muted strings")
    check(!grips[2].reliable, "Flag overextended chord")
    let bass = [event(0, [(6, 3, "")]), event(0.2, [(1, 3, ""), (2, 3, "")])]
    check(
      HandPlan(bass, allowThumb: true).grips[0].fingers == [.thumb]
        && HandPlan(bass).grips[0].fingers != [.thumb], "Thumb preference")
    // A minor, alternating bass. The first note is open. No individual
    // attack contains the full fretted shape.
    var pattern = [(5, 0), (3, 2), (4, 2), (2, 1), (5, 0), (1, 0), (4, 2), (2, 1)].enumerated().map
    { i, pair in
      var hit = event(Double(i) * 0.3, [(pair.0, pair.1, "")])
      hit.duration = 0.1
      hit.chord = "Am"
      return hit
    }
    var c = event(2.4, [(5, 3, ""), (4, 2, ""), (2, 1, "")])
    c.chord = "C"
    pattern.append(c)
    let together = HandPlan(pattern, showHeld: true, standard: true)
    let am: [HandPlan.Placement] = [
      .init(string: 4, fret: 2, finger: .middle), .init(string: 3, fret: 2, finger: .ring),
      .init(string: 2, fret: 1, finger: .index),
    ]
    check(
      (0..<8).allSatisfy { i in together.heldFrets(i, at: pattern[i].time + 0.19) == am },
      "Keep the Am shape between bass and treble picks, including before the first fretted note")
    check(
      together.heldFrets(8, at: 2.4).isEmpty && together.heldFrets(7, at: 2.4).isEmpty,
      "Release Am at C")
    check(HandPlan(pattern).heldFrets(1, at: 0.3).isEmpty, "Held markers can be disabled")
    let partial = Array(pattern.prefix(3))
    check(
      HandPlan(partial, showHeld: true, standard: true).heldFrets(0, at: 0) == am,
      "Complete a compatible open chord")
    check(
      HandPlan(partial, showHeld: true).heldFrets(0, at: 0).count == 2,
      "Keep only observed frets for alternate tuning")
    let rest = HandPlan(partial + [event(5, [(2, 3, "")])], showHeld: true)
    check(
      rest.heldFrets(2, at: 2).isEmpty && rest.heldFrets(0, at: -1).isEmpty,
      "Clear holds during rests")
    var moving = pattern[3]
    moving.notes[0].string = 3
    moving.notes[0].fret = 0
    let changed = HandPlan(partial + [moving], showHeld: true)
    check(
      changed.heldFrets(3, at: moving.time).isEmpty, "Release a finger when its string goes open")
    let muted = HandPlan(partial + [event(1, [(4, 0, "×")])], showHeld: true)
    check(muted.heldFrets(3, at: 1).isEmpty, "Clear the grip at a mute")
    let run = [event(0, [(1, 2, "")]), event(0.25, [(1, 3, "")]), event(0.5, [(1, 5, "")])]
    check(
      HandPlan(run, showHeld: true).heldFrets(1, at: 0.25).isEmpty,
      "Avoid invented shapes on a single-string run")
    if let path = CommandLine.arguments.dropFirst().first {
      struct Fixture: Decodable { let events: [Event] }
      let events = try JSONDecoder().decode(
        Fixture.self, from: Data(contentsOf: URL(fileURLWithPath: path))
      ).events
      for thumb in [true, false] {
        let p = HandPlan(events, allowThumb: thumb, showHeld: true)
        let shown = events.indices.filter { !p.heldFrets($0, at: events[$0].time).isEmpty }
        print("With held markers", shown.count, "of", events.count)
        for i in shown {
          let held = p.heldFrets(i, at: events[i].time)
          precondition(Set(held.map(\.string)).count == held.count)
          for h in held {
            precondition(h.fret > 0 && h.finger.rawValue > 0)
            for (k, n) in events[i].notes.enumerated() where n.string == h.string {
              precondition(n.fret == h.fret && p.grips[i].fingers[k] == h.finger)
            }
          }
        }
        for i in events.indices {
          let e = events[i]
          let g = p.grips[i]
          precondition(e.notes.count == g.fingers.count && !p.cue(i).isEmpty)
          precondition(!p.cue(i, language: "ja").contains("finger"))
          if let j = p.nextShift[i] { precondition(j > i && p.grips[j].position != g.position) }
          for (n, f) in zip(e.notes, g.fingers) {
            if f == .thumb { precondition(thumb && n.string == 6) }
            if f.rawValue > 0 && f != .thumb {
              precondition((g.position...g.reach).contains(n.fret))
            }
          }
        }
        print(
          "Audited", events.count, "events, thumb", thumb, "unresolved",
          p.grips.filter { !$0.reliable }.count)
      }
    }
  }
}
