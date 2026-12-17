import Foundation

struct Note: Codable, Equatable {
  var string, fret: Int
  var tech: String
  var finger: Int?
  var pick: String?
}
struct Event: Codable, Equatable {
  var time, duration: Double
  var notes: [Note]
  var bar: Int
  var chord: String?
  var attack: String?
  var evidence: String?
}

/// Numeric values follow guitar fingering notation. Uncertain grips stay unassigned.
enum Finger: Int, CaseIterable {
  case unknown = -2
  case mute = -1
  case open, index, middle, ring, little, thumb
  var symbol: String {
    switch self {
    case .mute: return "×"
    case .open: return "0"
    case .thumb: return "T"
    case .unknown: return "?"
    default: return String(rawValue)
    }
  }
  var name: String {
    switch self {
    case .mute: return "Mute"
    case .open: return "Open"
    case .index: return "Index"
    case .middle: return "Middle"
    case .ring: return "Ring"
    case .little: return "Little"
    case .thumb: return "Thumb"
    case .unknown: return "Check grip"
    }
  }
}

struct Grip {
  var position: Int
  var fingers: [Finger]
  var reach: Int
  var reliable: Bool { !fingers.contains(.unknown) }
  func barre(_ event: Event) -> (finger: Finger, fret: Int, lower: Int, upper: Int)? {
    for f in [Finger.index, .ring, .little] {
      let group = fingers.indices.filter { fingers[$0] == f }
      if group.count > 1 {
        let strings = group.map { event.notes[$0].string }
        return (f, event.notes[group[0]].fret, strings.min()!, strings.max()!)
      }
    }
    return nil
  }
}

struct HandPlan {
  private let events: [Event]
  private var shapes: [Shape?] = []
  private(set) var grips: [Grip] = []
  private(set) var nextShift: [Int?] = []
  private struct Candidate {
    let grip: Grip
    let cost: Double
  }
  private struct Row {
    let event: Int
    let choices: [Candidate]
    let parents: [Int]
  }
  private static func initial(_ e: Event) -> Grip {
    Grip(
      position: 0,
      fingers: e.notes.map { n in
        if n.tech == "×" { return .mute }
        return n.fret == 0 ? .open : .unknown
      }, reach: 0)
  }
  /// Enumerate ordered fingerings for one attack. A barre cannot cross a
  /// sounding open string or a lower fretted note.
  private static func candidates(_ e: Event, thumb: Bool, preferThumb: Bool) -> [Candidate] {
    var grip = initial(e)
    let notes = e.notes
    let active = notes.indices.filter { grip.fingers[$0] == .unknown }.sorted {
      let a = notes[$0]
      let b = notes[$1]
      return a.fret == b.fret ? a.string > b.string : a.fret < b.fret
    }
    guard let first = active.first, let last = active.last,
      Set(notes.map(\.string)).count == notes.count
    else { return [] }
    let lo = notes[first].fret
    let hi = notes[last].fret
    guard hi - lo <= 4 else { return [] }
    var out = [Candidate]()
    func place(_ j: Int, _ cost: Double) {
      if j == active.count {
        let fingers = grip.fingers
        let sound = active.filter { fingers[$0] != .thumb }
        if sound.isEmpty && !preferThumb { return }
        let low = sound.map { notes[$0].fret }.min() ?? lo
        let high = sound.map { notes[$0].fret }.max() ?? hi
        let extra = high - low == 4 || high >= 8 ? 1 : 0
        guard high - low <= 3 + extra else { return }
        for p in max(1, high - 3 - extra)...low {
          var total = cost
          if fingers.contains(.thumb) && p != lo { continue }
          for k in sound {
            let n = notes[k]
            let f = fingers[k]
            let delta = n.fret - p - (f.rawValue - 1)
            if abs(delta) > 1 {
              total += 35
            } else if delta != 0 {
              total += (delta == 1 && f == .ring && n.fret >= 8) ? 0.55 : 2.1
            }
            if f == .index && n.fret != p { total += 3 }
            if f == .little { total += 0.28 }
            if n.tech == "b" {
              total += f == .ring ? 0 : f == .middle ? 2 : 5
            }
          }
          if high - p > 3 { total += 1.8 }
          if total < 25 {
            grip.position = p
            grip.reach = min(36, max(high, p + 3))
            out.append(Candidate(grip: grip, cost: total))
          }
        }
        return
      }
      let k = active[j]
      let note = notes[k]
      let prior = active.prefix(j)
      let top = prior.map { grip.fingers[$0] }.filter { $0 != .thumb }.map(\.rawValue).max() ?? 0
      if thumb && note.string == 6 && note.fret == lo && note.fret <= 9 && note.tech != "b" {
        grip.fingers[k] = .thumb
        place(j + 1, cost + (preferThumb ? -0.8 : 1.25))
      }
      for f in [Finger.index, .middle, .ring, .little] where f.rawValue >= top {
        var local = cost
        if let earlier = prior.first(where: { grip.fingers[$0] == f }) {
          let n = notes[earlier]
          guard n.fret == note.fret, f != .middle, n.tech != "b", note.tech != "b" else { continue }
          let range = note.string...n.string
          if f != .index && range.count > 3 { continue }
          if notes.contains(where: {
            range.contains($0.string) && $0.tech != "×" && $0.fret < note.fret
          }) {
            continue
          }
          local += f == .index ? 0.12 : 0.75
        }
        grip.fingers[k] = f
        place(j + 1, local)
      }
      grip.fingers[k] = .unknown
    }
    place(0, 0)
    return Array(out.sorted { $0.cost < $1.cost }.prefix(22))
  }
  private static func travel(_ a: Event, _ from: Grip, _ b: Event, _ to: Grip) -> Double {
    let dt = b.time - a.time
    if dt > 2.5 { return 0 }
    let gap = max(0, dt - a.duration)
    let scale = gap > 0.32 ? 0.32 : dt > 0.6 ? 0.67 : 1
    let shift = abs(from.position - to.position)
    var cost = shift == 0 ? 0 : (2.4 + 0.84 * Double(min(shift, 5))) * scale
    for i in a.notes.indices where from.fingers[i].rawValue > 0 {
      let x = a.notes[i]
      let f = from.fingers[i]
      for j in b.notes.indices where to.fingers[j].rawValue > 0 {
        let y = b.notes[j]
        let g = to.fingers[j]
        if x.string == y.string {
          if x.fret == y.fret {
            if f != g { cost += y.tech == "tie" ? 90 : 5 * scale }
          } else if x.tech == "/" {
            if f != g { cost += 12 }
          } else if x.tech == "h/p" {
            if (y.fret - x.fret) * (g.rawValue - f.rawValue) <= 0 || f == .thumb || g == .thumb {
              cost += 65
            }
          } else if f == g && shift == 0 {
            cost += 2.1 * scale
          }
        } else if f == g && x.fret != y.fret {
          cost += 0.7 * scale
        }
      }
    }
    return cost
  }

  init(
    _ events: [Event], strings: Int = 6, allowThumb: Bool = false, showHeld: Bool = false,
    standard: Bool = false
  ) {
    self.events = events
    guard !events.isEmpty else { return }
    var result = events.map(Self.initial)
    let supplied = events.map {
      ($0.attack != nil || $0.evidence == "edited") && !$0.notes.isEmpty
        && $0.notes.allSatisfy { n in
          guard let value = n.finger, (0...5).contains(value) else { return false }
          return (n.fret == 0) == (value == 0) && (value != 5 || allowThumb)
        }
    }
    if supplied.contains(true) {
      for (i, event) in events.enumerated() where supplied[i] {
        let fingers = event.notes.map { Finger(rawValue: $0.finger ?? -2) ?? .unknown }
        let frets = event.notes.map(\.fret).filter { $0 > 0 }
        let position =
          event.notes.compactMap { n -> Int? in
            guard let f = n.finger, (1...4).contains(f) else { return nil }
            return max(1, n.fret - f + 1)
          }.min() ?? frets.min() ?? 0
        result[i] = Grip(
          position: position, fingers: fingers,
          reach: max(position + 3, frets.max() ?? 0))
      }
    }
    var rows = [Row]()
    var costs = [Double]()
    // Find the lowest total cost over the phrase instead of making each
    // note locally convenient at the expense of the following grip.
    for i in events.indices {
      let e = events[i]
      if supplied[i] || !result[i].fingers.contains(.unknown) { continue }
      let canThumb = allowThumb && strings == 6
      let prefer =
        canThumb
        && e.notes.contains { n in
          n.string == 6 && n.fret > 0
            && events[i..<min(i + 8, events.count)].contains { later in
              later.time - e.time < 2.1
                && later.notes.contains { $0.string <= 3 && $0.fret == n.fret && $0.tech != "×" }
            }
        }
      let opts = Self.candidates(e, thumb: canThumb, preferThumb: prefer)
      guard !opts.isEmpty else { continue }
      var parents = [Int](repeating: 0, count: opts.count)
      var next = opts.map(\.cost)
      if let prev = rows.last {
        for j in opts.indices {
          var best = Double.infinity
          for k in costs.indices {
            let v =
              costs[k] + Self.travel(events[prev.event], prev.choices[k].grip, e, opts[j].grip)
            if v < best {
              best = v
              parents[j] = k
            }
          }
          next[j] += best
        }
      }
      costs = next
      rows.append(Row(event: i, choices: opts, parents: parents))
    }
    if var j = costs.indices.min(by: { costs[$0] < costs[$1] }) {
      for row in rows.reversed() {
        result[row.event] = row.choices[j].grip
        j = row.parents[j]
      }
    }
    for (i, event) in events.enumerated() where event.evidence == "edited" {
      for (j, note) in event.notes.enumerated() {
        if let raw = note.finger, let finger = Finger(rawValue: raw), raw > 0, note.fret > 0,
          note.tech != "×", allowThumb || finger != .thumb
        {
          result[i].fingers[j] = finger
        }
      }
    }
    // An open or muted attack leaves the hand free to prepare the next shape.
    var following: Int?
    for i in events.indices.reversed() {
      if result[i].position > 0 {
        following = i
      } else if result[i].reliable, let j = following, events[j].time - events[i].time <= 2 {
        result[i].position = result[j].position
        result[i].reach = result[j].reach
      }
    }
    if showHeld {
      shapes = Self.inferShapes(
        events, grips: &result, thumb: allowThumb && strings == 6,
        standard: standard && strings == 6)
    }
    var shifts = [Int?](repeating: nil, count: events.count)
    var upcoming: Int?
    for i in events.indices.reversed() {
      if let j = upcoming {
        shifts[i] = result[i].position == result[j].position ? shifts[j] : j
      }
      if result[i].position > 0 && result[i].fingers.contains(where: { $0.rawValue > 0 }) {
        upcoming = i
      }
    }
    grips = result
    nextShift = shifts
  }
}

// What the hand should do at one event. Add a function to translate these cues.
enum HandCue {
  case check
  case hold(chord: String, string: Int)
  case pick(string: Int, fret: Int)
  case free(open: Bool, index: Int)
  case bend(fret: Int)
  case tie(Finger, fret: Int)
  case slide(Finger, string: Int, from: Int, to: Int)
  case pullToOpen(fret: Int)
  case hammer(Finger, fret: Int, onto: Finger, target: Int)
  case pull(Finger, fret: Int, to: Finger, target: Int)
  case barre(Finger, strings: ClosedRange<Int>, fret: Int)
  case thumb(fret: Int)
  case shift(fret: Int)
  case keep(Finger, string: Int, fret: Int)
  case index(string: Int, fret: Int)
  case place(Finger, string: Int, fret: Int, index: Int)
  case form(fret: Int)

  func text(_ language: String) -> String { language == "ja" ? japanese : english }

  private var english: String {
    switch self {
    case .check:
      return "Check this grip. Try the notes separately before playing them together."
    case .hold(let chord, let string):
      return "Hold the \(chord.isEmpty ? "" : chord + " ")shape. Let string \(string) ring open."
    case .pick(let string, let fret):
      return "Pick string \(string) at fret \(fret). Keep the other fingers down."
    case .free(let open, let index):
      return (open ? "Let the open strings ring." : "Mute with a light touch.")
        + (index > 0 ? " Prepare your index at fret \(index)." : "")
    case .bend(let fret):
      return "Bend with your ring finger at fret \(fret). Support it with your middle finger."
    case .tie(let finger, let fret):
      return
        "Keep your \(finger.name.lowercased()) finger on fret \(fret). Let the note ring without picking again."
    case .slide(let finger, let string, let start, let end):
      return
        "Slide from \(start) to \(end) with your \(finger.name.lowercased()) finger. Keep it on string \(string)."
    case .pullToOpen(let fret):
      return "Pull off fret \(fret). Let the open string ring."
    case .hammer(let held, let fret, let next, let target):
      return
        "Hold fret \(fret) with finger \(held.symbol). Hammer onto \(target) with finger \(next.symbol)."
    case .pull(let held, let fret, let next, let target):
      return
        "Set finger \(next.symbol) on fret \(target) first. Pull off fret \(fret) with finger \(held.symbol)."
    case .barre(let finger, let strings, let fret):
      return
        "Lay your \(finger.name.lowercased()) finger across strings \(strings.lowerBound)–\(strings.upperBound) at fret \(fret)."
    case .thumb(let fret):
      return
        "Use your thumb on the low string at fret \(fret). Keep your fingers free for the high strings."
    case .shift(let fret):
      return "Look ahead to fret \(fret). Release pressure and move your hand as a unit."
    case .keep(let finger, let string, let fret):
      return
        "Keep finger \(finger.symbol) on string \(string) at fret \(fret) through the change."
    case .index(let string, let fret):
      return "Place your index on string \(string) at fret \(fret). Keep the other fingers close."
    case .place(let finger, let string, let fret, let index):
      return
        "\(finger.name) finger on string \(string), fret \(fret). Keep your index near fret \(index)."
    case .form(let fret):
      return
        "Form the grip around fret \(fret). Check each string before playing the notes together."
    }
  }

  private var japanese: String {
    func name(_ finger: Finger) -> String {
      switch finger {
      case .index: return "人差し指"
      case .middle: return "中指"
      case .ring: return "薬指"
      case .little: return "小指"
      case .thumb: return "親指"
      case .mute, .open, .unknown: return "指"
      }
    }
    switch self {
    case .check:
      return "この押さえ方はうまく推定できませんでした。1音ずつ鳴らして確かめてから、まとめて弾いてみましょう。"
    case .hold(let chord, let string):
      return "\(chord.isEmpty ? "今の形" : chord + " の形")を押さえたまま、\(string)弦を開放で響かせましょう。"
    case .pick(let string, let fret):
      return "\(string)弦\(fret)フレットを弾きます。ほかの指は離さず、押さえたままにしましょう。"
    case .free(let open, let index):
      return (open ? "開放弦をきれいに響かせましょう。" : "弦に軽く触れて、音を止めましょう。")
        + (index > 0 ? "人差し指は\(index)フレットの近くで待たせておきます。" : "")
    case .bend(let fret):
      return "\(fret)フレットを薬指でチョーキングします。中指も添えると、楽に持ち上がります。"
    case .tie(let finger, let fret):
      return "\(name(finger))を\(fret)フレットに置いたまま、弾き直さずに音を伸ばしましょう。"
    case .slide(let finger, let string, let start, let end):
      return "\(name(finger))で\(string)弦を\(start)から\(end)フレットまでスライドしましょう。"
    case .pullToOpen(let fret):
      return "\(fret)フレットからプリングして、開放弦を響かせましょう。"
    case .hammer(let held, let fret, let next, let target):
      return "\(name(held))で\(fret)フレットを押さえたまま、\(name(next))で\(target)フレットをハンマリングしましょう。"
    case .pull(let held, let fret, let next, let target):
      return "先に\(name(next))を\(target)フレットに置いておきます。\(name(held))で\(fret)フレットからプリングしましょう。"
    case .barre(let finger, let strings, let fret):
      return
        "\(name(finger))を寝かせて、\(fret)フレットの\(strings.lowerBound)〜\(strings.upperBound)弦をまとめて押さえましょう。"
    case .thumb(let fret):
      return "低音弦の\(fret)フレットは、ネックの上から親指で押さえます。ほかの指は高音弦に使いましょう。"
    case .shift(let fret):
      return "次は\(fret)フレットへ移ります。力を抜いて、手の形を保ったまま動かしましょう。"
    case .keep(let finger, let string, let fret):
      return "\(name(finger))は\(string)弦\(fret)フレットに残したまま、次の形へ移りましょう。"
    case .index(let string, let fret):
      return "人差し指で\(string)弦\(fret)フレットを押さえます。ほかの指も弦から離しすぎないようにしましょう。"
    case .place(let finger, let string, let fret, let index):
      return "\(name(finger))で\(string)弦\(fret)フレットを押さえます。人差し指は\(index)フレットの近くに置いておきましょう。"
    case .form(let fret):
      return "\(fret)フレットのあたりで形を作ります。1弦ずつ鳴るか確かめてから、まとめて弾きましょう。"
    }
  }
}

extension HandPlan {
  func cue(_ i: Int, language: String = "en") -> String { advice(i).text(language) }
  func advice(_ i: Int) -> HandCue {
    let grip = grips[i]
    let e = events[i]
    guard grip.reliable else {
      return .check
    }
    let next = i + 1 < events.count ? events[i + 1] : nil
    let sounding = e.notes.indices.filter { grip.fingers[$0].rawValue > 0 }
    let held = heldFrets(i, at: e.time)
    if !held.isEmpty && e.notes.count == 1, let n = e.notes.first {
      if n.fret == 0 {
        return .hold(chord: e.chord ?? "", string: n.string)
      }
      if held.count > 1 && n.tech.isEmpty {
        return .pick(string: n.string, fret: n.fret)
      }
    }
    if sounding.isEmpty {
      return .free(open: grip.fingers.contains(.open), index: max(0, grip.position))
    }
    for k in sounding {
      let n = e.notes[k]
      let f = grip.fingers[k]
      if n.tech == "b" && f == .ring {
        return .bend(fret: n.fret)
      }
      if n.tech == "tie" {
        return .tie(f, fret: n.fret)
      }
      if let next, next.time - e.time < 1.5,
        let j = next.notes.firstIndex(where: {
          $0.string == n.string && $0.tech != "×" && $0.fret != n.fret
        })
      {
        let target = next.notes[j]
        let g = grips[i + 1].fingers[j]
        if n.tech == "/" && f == g {
          return .slide(f, string: n.string, from: n.fret, to: target.fret)
        }
        if n.tech == "h/p" && target.fret == 0 {
          return .pullToOpen(fret: n.fret)
        }
        if n.tech == "h/p" && g.rawValue > 0 && f != g {
          if target.fret > n.fret {
            return .hammer(f, fret: n.fret, onto: g, target: target.fret)
          }
          return .pull(f, fret: n.fret, to: g, target: target.fret)
        }
      }
    }
    if let bar = grip.barre(e) {
      return .barre(bar.finger, strings: bar.lower...bar.upper, fret: bar.fret)
    }
    if let k = grip.fingers.firstIndex(of: .thumb) {
      return .thumb(fret: e.notes[k].fret)
    }
    if let j = nextShift[i], events[j].time - e.time < 0.85 {
      return .shift(fret: grips[j].position)
    }
    if let next, next.time - e.time < 1 {
      for k in sounding {
        let n = e.notes[k]
        let f = grip.fingers[k]
        if let j = next.notes.firstIndex(where: { $0.fret == n.fret && $0.string == n.string }),
          grips[i + 1].fingers[j] == f
        {
          return .keep(f, string: n.string, fret: n.fret)
        }
      }
    }
    if let k = sounding.first, sounding.count == 1 {
      let n = e.notes[k]
      let f = grip.fingers[k]
      if f == .index {
        return .index(string: n.string, fret: n.fret)
      }
      return .place(f, string: n.string, fret: n.fret, index: grip.position)
    }
    return .form(fret: grip.position)
  }
}

extension Event {
  var pickingOrder: [Note] { notes.sorted { $0.string > $1.string } }
  var strokeSymbol: String {
    switch attack {
    case "down": return "↓"
    case "up": return "↑"
    case "pluck": return pickingOrder.compactMap(\.pick).joined()
    case "legato": return "h/p"
    case "tap": return "tap"
    case "mute": return "×"
    default: return "pick"
    }
  }
  var rightHand: String {
    let order = attack == "up" ? Array(pickingOrder.reversed()) : pickingOrder
    let strings = order.map { String($0.string) }.joined(separator: " · ")
    switch attack {
    case "down": return "↓ Downstroke   " + strings
    case "up": return "↑ Upstroke   " + strings
    case "pluck":
      let names = ["p": "Thumb", "i": "Index", "m": "Middle", "a": "Ring"]
      return order.map { (names[$0.pick ?? ""] ?? "Pick") + " → " + String($0.string) }.joined(
        separator: "   +   ")
    case "legato": return "Let the fretting hand sound the note   " + strings
    case "tap": return "Tap   " + strings
    case "mute": return "Mute   " + strings
    default: return "Pick   " + strings
    }
  }
}

extension HandPlan {
  struct Placement: Equatable {
    let string, fret: Int
    let finger: Finger
  }

  private struct Shape {
    let placements: [Placement]
    let until: Double
  }

  func heldFrets(_ index: Int, at time: Double) -> [Placement] {
    guard shapes.indices.contains(index), let shape = shapes[index],
      time >= events[index].time - 0.002, time < shape.until
    else { return [] }
    return shape.placements
  }

  // The strings of a picked chord arrive in separate events. Find a single
  // playable grip for a continuous run. Never add notes to the transcription.
  private static func inferShapes(
    _ events: [Event], grips: inout [Grip],
    thumb: Bool, standard: Bool
  ) -> [Shape?] {
    var shapes = [Shape?](repeating: nil, count: events.count)
    var start = 0
    while start < events.count {
      var end = start
      var chord = ""
      var strings = [Int: Note]()
      var overlaps = false
      var repeated = false
      while end < events.count {
        let e = events[end]
        let name = (e.chord ?? "").trimmingCharacters(in: .whitespaces)
        if !chord.isEmpty && !name.isEmpty && name != chord { break }
        if e.notes.isEmpty || e.attack == "mute" || e.attack == "tap"
          || e.notes.contains(where: { !["", "tie"].contains($0.tech) })
        {
          break
        }
        if end > start {
          let prior = events[end - 1]
          let gap = e.time - prior.time
          if gap > max(0.85, prior.duration + 0.2) || (chord.isEmpty && e.bar != prior.bar) {
            break
          }
          if gap < prior.duration - 0.015 && e.notes.contains(where: { strings[$0.string] == nil })
          {
            overlaps = true
          }
        }
        var trial = strings
        var conflict = false
        for n in e.notes {
          if let prev = trial[n.string] {
            if n.fret != prev.fret
              || (n.finger != nil && prev.finger != nil && n.finger != prev.finger)
            {
              conflict = true
              break
            }
            if prev.finger == nil { trial[n.string] = n }
          } else {
            trial[n.string] = n
          }
        }
        let frets = trial.values.map(\.fret).filter { $0 > 0 }
        if conflict || (frets.max() ?? 0) - (frets.min() ?? 0) > 4 { break }
        if trial.values.contains(where: { note in
          guard let finger = note.finger, finger > 0 else { return false }
          return trial.values.contains { $0.finger == finger && $0.fret != note.fret }
        }) {
          break
        }
        if trial.count < strings.count + e.notes.count { repeated = true }
        if !name.isEmpty { chord = name }
        strings = trial
        end += 1
      }
      defer { start = max(end, start + 1) }
      guard end - start >= 2, strings.count >= 2,
        !chord.isEmpty || (strings.count >= 3 && (overlaps || repeated))
      else { continue }
      let notes = strings.values.sorted { $0.string > $1.string }
      let full = standard ? completeOpenChord(chord, notes) : notes
      guard
        let (shape, grip) = solve(full, thumb: thumb)
          ?? (full != notes ? solve(notes, thumb: thumb) : nil)
      else { continue }
      let last = events[end - 1]
      var until = last.time + max(0.1, last.duration)
      if end < events.count && events[end].time - until < 0.55 {
        until = events[end].time
      }
      for i in start..<end {
        shapes[i] = Shape(placements: shape, until: until)
        for (k, n) in events[i].notes.enumerated() {
          if let held = shape.first(where: { $0.string == n.string }) {
            grips[i].fingers[k] = held.finger
          }
        }
        grips[i].position = grip.position
        grips[i].reach = grip.reach
      }
    }
    return shapes
  }

  // Only fill an unpicked string if at least two fretted notes identify
  // a familiar open shape and every observed string agrees with that shape.
  private static let openChords: [String: ([Int], [Int])] = [
    "Am": ([-1, 0, 2, 2, 1, 0], [0, 0, 2, 3, 1, 0]),
    "A": ([-1, 0, 2, 2, 2, 0], [0, 0, 1, 2, 3, 0]),
    "C": ([-1, 3, 2, 0, 1, 0], [0, 3, 2, 0, 1, 0]),
    "D": ([-1, -1, 0, 2, 3, 2], [0, 0, 0, 1, 3, 2]),
    "Dm": ([-1, -1, 0, 2, 3, 1], [0, 0, 0, 2, 3, 1]),
    "E": ([0, 2, 2, 1, 0, 0], [0, 2, 3, 1, 0, 0]),
    "Em": ([0, 2, 2, 0, 0, 0], [0, 2, 3, 0, 0, 0]),
    "G": ([3, 2, 0, 0, 0, 3], [2, 1, 0, 0, 0, 4]),
  ]

  private static func completeOpenChord(_ name: String, _ notes: [Note]) -> [Note] {
    guard let (frets, fingers) = openChords[name], notes.filter({ $0.fret > 0 }).count >= 2,
      notes.allSatisfy({ (1...6).contains($0.string) && frets[6 - $0.string] == $0.fret })
    else { return notes }
    return frets.indices.compactMap { k in
      guard frets[k] >= 0 else { return nil }
      var note = notes.first { $0.string == 6 - k } ?? Note(string: 6 - k, fret: frets[k], tech: "")
      if note.finger == nil { note.finger = fingers[k] }
      return note
    }
  }

  private static func solve(_ notes: [Note], thumb: Bool) -> ([Placement], Grip)? {
    let chord = Event(time: 0, duration: 1, notes: notes, bar: 0)
    let options = candidates(
      chord, thumb: thumb, preferThumb: thumb && notes.contains { $0.finger == 5 })
    guard
      let grip = options.first(where: { option in
        notes.indices.allSatisfy { k in
          guard let finger = notes[k].finger, finger > 0, thumb || finger != 5 else { return true }
          return option.grip.fingers[k].rawValue == finger
        }
      })?.grip
    else { return nil }
    let frets: [Placement] = notes.indices.compactMap { k in
      let n = notes[k]
      guard n.fret > 0 else { return nil }
      return Placement(string: n.string, fret: n.fret, finger: grip.fingers[k])
    }
    return (frets, grip)
  }
}
