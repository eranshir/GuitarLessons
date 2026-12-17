import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct SectionMark: Codable {
  let time: Double
  let name: String
}
struct Tip: Codable {
  let time: Double
  let headline, body, chord: String
}
struct TabHints: Codable {
  struct Reference: Codable { let title, url: String }
  let summary: String
  let sources: [Reference]
  var origin, match, reason: String?
  var label: String {
    switch origin {
    case "library": return "Local tab"
    case "recording": return "Recording only"
    default: return "Web sources"
    }
  }
}
struct Lesson: Codable, Identifiable {
  let id, title, artist: String
  var source: String
  let mode: String
  var media: String
  var video: Bool
  let duration: Double
  let tuning: [String]
  let wave: [Double]
  var events: [Event]
  let sections: [SectionMark]
  var tips: [Tip]
  var capo: Int?
  var usage: LessonUsage?
  var tabHints: TabHints?
  var videoID, publicID: String?
  func write() throws {
    guard UUID(uuidString: id) != nil else { throw CocoaError(.fileWriteInvalidFileName) }
    try JSONEncoder().encode(self).write(
      to: Worker.lessons.appendingPathComponent(id + ".json"), options: .atomic)
  }
  var detailed: Bool { events.first?.attack != nil }
  var usable: Bool {
    UUID(uuidString: id) != nil && duration > 0 && duration <= 900 && !events.isEmpty
      && !sections.isEmpty && !tips.isEmpty
      && (4...8).contains(tuning.count) && !wave.isEmpty && wave.allSatisfy { $0 >= 0 }
      && zip(events, events.dropFirst()).allSatisfy { $0.time <= $1.time }
      && events.allSatisfy { e in
        e.time >= 0 && e.time < duration + 0.5 && e.duration > 0
          && e.notes.allSatisfy {
            (1...tuning.count).contains($0.string) && (0...36).contains($0.fret)
          }
      }
  }
  func index(_ t: Double) -> Int {
    var l = 0
    var r = events.count
    while l < r {
      let m = (l + r) / 2
      if events[m].time <= t + 0.001 { l = m + 1 } else { r = m }
    }
    return max(0, l - 1)
  }
  func section(_ t: Double) -> Int { sections.lastIndex { $0.time <= t + 0.001 } ?? 0 }
  func tip(_ t: Double) -> Tip {
    let cue = tips.last { $0.time <= t + 0.001 } ?? tips[0]
    let i = index(t)
    if events[i].chord != nil {
      let recent = events[max(0, i - 65)...i]
      let name = recent.last { !($0.chord ?? "").isEmpty && t - $0.time < 8 }?.chord ?? ""
      return Tip(
        time: cue.time, headline: cue.headline, body: cue.body,
        chord: name.isEmpty ? cue.chord : name)
    }
    return cue
  }
}
func clockText(_ t: Double) -> String {
  let seconds = max(0, Int(t))
  return String(format: "%d:%02d", seconds / 60, seconds % 60)
}
enum Panel: String, Identifiable {
  case coach, fullLesson, info, settings, edit
  var id: String { rawValue }
}

enum Worker {
  static let root = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
      "GuitarLessons")
  static let lessons = root.appendingPathComponent("Lessons")
  // Distribution builds must never run code from Homebrew or a user-writable virtual environment.
  static var tools: URL? {
    guard Bundle.main.object(forInfoDictionaryKey: "GLBundledRuntime") as? Bool == true else { return nil }
    return Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/Runtime/bin")
  }
  static var environment: [String: String] {
    let path = tools.map { $0.path + ":/usr/bin:/bin" } ?? "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
    return ["HOME": NSHomeDirectory(), "PATH": path, "LANG": "en_US.UTF-8",
            "SSL_CERT_FILE": "/etc/ssl/cert.pem", "PYTHONNOUSERSITE": "1", "NODE_OPTIONS": "--jitless"]
  }
  static func run<T: Decodable>(
    _ request: [String: Any], as: T.Type, process: Process = Process(),
    progress: (@MainActor @Sendable (String) -> Void)? = nil,
    usage: (@MainActor @Sendable (LessonUsage) -> Void)? = nil
  ) async throws -> T {
    let data = try JSONSerialization.data(withJSONObject: request)
    let result = try await Task.detached(priority: .userInitiated) { () -> Data in
      let task = process
      let input = Pipe()
      let output = Pipe()
      let err = Pipe()
      task.executableURL = tools?.appendingPathComponent("python3.12") ?? root.appendingPathComponent("runtime/bin/python")
      guard let script = Bundle.main.url(forResource: "lesson", withExtension: "py") else {
        throw CocoaError(.fileNoSuchFile)
      }
      task.arguments = ["-B", script.path]
      task.standardInput = input
      task.standardOutput = output
      task.standardError = err
      task.environment = environment
      task.currentDirectoryURL = script.deletingLastPathComponent()
      try task.run()
      try input.fileHandleForWriting.write(contentsOf: data)
      try input.fileHandleForWriting.close()
      let warnings = Task.detached {
        var details = ""
        do {
          for try await line in err.fileHandleForReading.bytes.lines {
            if line.hasPrefix("@usage ") {
              if let value = try? JSONDecoder().decode(
                LessonUsage.self, from: Data(line.dropFirst(7).utf8))
              {
                await usage?(value)
              }
            } else if let progress, line.hasPrefix("@stage ") {
              await progress(String(line.dropFirst(7)))
            } else if let progress, line == "transcribing" {
              await progress("Estimating on this Mac…")
            } else {
              details += line + "\n"
            }
          }
        } catch { details += "Could not read analysis progress." }
        return details
      }
      let bytes = output.fileHandleForReading.readDataToEndOfFile()
      task.waitUntilExit()
      let details = await warnings.value
      guard task.terminationStatus == 0 else {
        throw NSError(
          domain: "Lesson", code: 1,
          userInfo: [NSLocalizedDescriptionKey: String(details.suffix(500))])
      }
      return bytes
    }.value
    return try JSONDecoder().decode(T.self, from: result)
  }
}
// SwiftUI can redraw the outgoing practice view after another lesson opens.
// Keep the events and the grips derived from them in one immutable value.
struct PracticeScore {
  let lesson: Lesson
  let hand: HandPlan

  init(_ lesson: Lesson, allowThumb: Bool, showHeld: Bool) {
    self.lesson = lesson
    let standard =
      (lesson.capo ?? 0) == 0
      && (lesson.tuning == ["E", "B", "G", "D", "A", "E"]
        || lesson.tuning == ["E4", "B3", "G3", "D3", "A2", "E2"])
    hand = HandPlan(
      lesson.events, strings: lesson.tuning.count, allowThumb: allowThumb, showHeld: showHeld,
      standard: standard)
  }
}

@MainActor final class Studio: ObservableObject {
  lazy var community = Community(self)
  lazy var queue = LessonQueue(studio: self)
  @Published var creating = false
  @Published var welcoming =
    !UserDefaults.standard.bool(forKey: "didFinishWelcome")
    && !CommandLine.arguments.contains("--self-test")
  @Published var library: [Lesson] = []
  @Published private(set) var current: PracticeScore?
  var lesson: Lesson? { current?.lesson }

  func refreshLesson(_ updated: Lesson) {
    guard updated.id == lesson?.id else { return }
    current = PracticeScore(updated, allowThumb: allowThumb, showHeld: showHeld)
  }
  @Published var panel: Panel?
  @Published var time: Double = 0
  @Published var speed: Double = 1
  @Published var playing = false
  @Published var loop = false
  @Published var a = 0.0
  @Published var b = 0.0
  @Published var offset = 0.0
  @Published var message: String?
  @Published var corrections: [[Double]] = []
  @Published var showFingers = true { didSet { prefs.set(!showFingers, forKey: "displayFrets") } }
  @Published var showHeld = true {
    didSet {
      prefs.set(!showHeld, forKey: "hideHeldFrets")
      if let d = lesson { refreshLesson(d) }
    }
  }
  @Published var allowThumb = true {
    didSet {
      prefs.set(!allowThumb, forKey: "excludeThumb")
      if let d = lesson { refreshLesson(d) }
    }
  }
  func practiceShift(_ j: Int) {
    guard let d = lesson, d.events.indices.contains(j) else { return }
    let shift = stamp(d.events[j].time)
    a = max(0, shift - 1.65)
    b = min(d.duration, shift + 1.4)
    loop = true
    setSpeed(slowRate)
    seek(a)
    if !playing { toggle() }
  }
  let instrument = TabAudio()
  @Published var stream: YouTubeStream?
  @Published var streamError: String?
  @Published var rates = [0.5, 0.75, 1.0]
  @Published var tabOnly = false
  @Published var soundError: String?
  let player = AVPlayer()
  private var observer: Any?
  private var seekID = 0
  private var seeking = false
  private var stateObserver: NSKeyValueObservation?
  private var displayLink: CADisplayLink?
  private var lastFrame = 0.0
  let prefs =
    ProcessInfo.processInfo.arguments.contains("--self-test")
    ? UserDefaults(suiteName: "com.eranshir.GuitarLessons.checks")! : .standard
  func convert(_ value: Double, reverse: Bool) -> Double {
    guard let d = lesson, !corrections.isEmpty else { return value }
    let x = reverse ? 1 : 0
    let y = 1 - x
    var prev = [0.0, 0.0]
    for next in corrections + [[d.duration, d.duration]] {
      if value <= next[x] {
        return prev[y] + (value - prev[x]) * (next[y] - prev[y]) / max(0.001, next[x] - prev[x])
      }
      prev = next
    }
    return value
  }
  var scoreTime: Double { max(0, convert(time - offset, reverse: true)) }
  func savePoint(at score: Double) -> Bool {
    guard let d = lesson else { return false }
    let v = time - offset
    guard score > 0 && score < d.duration && v > 0 && v < d.duration else { return false }
    var updated = corrections.filter { abs($0[0] - score) > 0.001 }
    updated.append([score, v])
    updated.sort { $0[0] < $1[0] }
    guard zip(updated, updated.dropFirst()).allSatisfy({ $0[1] < $1[1] }) else { return false }
    corrections = updated
    prefs.set(updated, forKey: d.id + "sync")
    return true
  }
  func resetPoints() {
    if let d = lesson { prefs.removeObject(forKey: d.id + "sync") }
    corrections = []
  }
  func stamp(_ t: Double) -> Double {
    max(0, min(lesson?.duration ?? 0, convert(t, reverse: false) + offset))
  }

  init() {
    showHeld = !prefs.bool(forKey: "hideHeldFrets")
    showFingers = !prefs.bool(forKey: "displayFrets")
    allowThumb = !prefs.bool(forKey: "excludeThumb")
    try? FileManager.default.createDirectory(at: Worker.lessons, withIntermediateDirectories: true)
    if !CommandLine.arguments.contains("--self-test"),
      FileManager.default.fileExists(
        atPath: Worker.root.appendingPathComponent("TemporaryMedia").path)
    {
      Task {
        do { _ = try await Worker.run(["action": "clearTemporaryMedia"], as: Bool.self) } catch {
          queue.warning = "Could not clear temporary analysis files. " + error.localizedDescription
        }
      }
    }
    reload()
    player.automaticallyWaitsToMinimizeStalling = false
    observer = player.addPeriodicTimeObserver(
      forInterval: CMTime(value: 1, timescale: 45), queue: .main
    ) { [weak self] tick in
      MainActor.assumeIsolated {
        guard let self else { return }
        // The display link stops while the window is hidden. Keep the loop, the end
        // of the song and the clock running here.
        self.advance(
          to: tick.seconds,
          showing: CACurrentMediaTime() - self.lastFrame > 0.1 ? tick.seconds : nil)
      }
    }
    let candidates =
      CommandLine.arguments.contains("--self-test")
      ? library.filter { $0.streamID == nil && !$0.media.isEmpty } : library
    if let d = candidates.first(where: { $0.id == prefs.string(forKey: "last") })
      ?? candidates.first
    {
      open(d)
    }
  }
  // Decide loops and the end from the current position. Draw the tab at `shown`,
  // or leave it alone if nil because the display link is already moving it.
  private func advance(to seconds: Double, showing shown: Double?) {
    guard let d = lesson, playing, !tabOnly, stream == nil, !seeking, seconds.isFinite else {
      return
    }
    if loop && seconds >= b - 0.025 {
      seek(a)
    } else if seconds >= d.duration - 0.04 {
      pause()
      time = d.duration
    } else if let shown {
      time = max(0, min(shown, loop ? b : d.duration))
    }
  }
  // Move the tab once per screen refresh. The player's timer counts media time, so
  // it fires only 27 times a second at 60% speed.
  private func startFrames() {
    stopFrames()
    guard let window = NSApp.windows.first(where: { $0.title == "Guitar Lessons" }) else { return }
    let link = window.displayLink(target: self, selector: #selector(drawFrame(_:)))
    // About 60 updates are smooth enough. Do not redraw at 120 Hz on ProMotion displays.
    // Allow up to 80, or a 75 Hz display would drop to every second refresh.
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 80, preferred: 60)
    link.add(to: .main, forMode: .common)
    displayLink = link
    // Stop the timer from moving the tab back before the first frame arrives.
    lastFrame = CACurrentMediaTime()
  }
  private func stopFrames() {
    displayLink?.invalidate()
    displayLink = nil
    lastFrame = 0
  }
  @objc private func drawFrame(_ link: CADisplayLink) {
    let now = CACurrentMediaTime()
    lastFrame = now
    // A recording can stop before the lesson ends. Do not redraw a still tab.
    guard let timebase = player.currentItem?.timebase, CMTimebaseGetRate(timebase) > 0 else {
      return
    }
    // Use the position at the moment when this frame appears on screen.
    let ahead = min(0.05, max(0, link.targetTimestamp - now)) * CMTimebaseGetRate(timebase)
    let position = CMTimebaseGetTime(timebase).seconds
    advance(to: position, showing: position + ahead)
  }
  func reload() {
    let urls =
      (try? FileManager.default.contentsOfDirectory(
        at: Worker.lessons, includingPropertiesForKeys: nil)) ?? []
    let decoded: [Lesson] = urls.filter { $0.pathExtension == "json" }.compactMap { url in
      guard let d = try? JSONDecoder().decode(Lesson.self, from: Data(contentsOf: url)), d.usable
      else { return nil }
      return d
    }
    library = Lesson.resolveStreams(decoded, directory: Worker.root.appendingPathComponent("Media"))
      .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
  }
  func open(_ d: Lesson) {
    pause()
    seekID += 1
    seeking = false
    stateObserver = nil
    stream?.stop()
    stream = nil
    streamError = nil
    current = PracticeScore(d, allowThumb: allowThumb, showHeld: showHeld)
    prefs.set(d.id, forKey: "last")
    offset = prefs.double(forKey: d.id + "delay")
    corrections = prefs.array(forKey: d.id + "sync") as? [[Double]] ?? []
    loop = false
    a = 0
    b = d.sections.dropFirst().first.map { stamp($0.time) } ?? d.duration
    message = nil
    soundError = nil
    tabOnly = false
    if let id = d.streamID {
      player.replaceCurrentItem(with: nil)
      let point = prefs.double(forKey: d.id + "point")
      time = point > 0 && point < d.duration - 0.1 ? point : min(d.events[0].time, d.duration / 2)
      connectStream(id)
      return
    }
    var media = d.media
    if let relocated = prefs.string(forKey: d.id + "media") { media = relocated }
    guard FileManager.default.fileExists(atPath: media) else {
      tabOnly = true
      player.replaceCurrentItem(with: nil)
      if !media.isEmpty {
        message = "Recording missing. Choose Locate to reconnect the local file."
      }
      time = max(0, min(d.duration, prefs.double(forKey: d.id + "point")))
      return
    }
    let item = AVPlayerItem(url: URL(fileURLWithPath: media))
    item.audioTimePitchAlgorithm = .timeDomain
    stateObserver = item.observe(\.status, options: [.new]) { [weak self] item, _ in
      if item.status == .failed {
        Task { @MainActor in
          guard self?.player.currentItem === item else { return }
          self?.pause()
          self?.message = "Cannot play this file. Locate a compatible recording."
        }
      }
    }
    player.replaceCurrentItem(with: item)
    let saved = prefs.double(forKey: d.id + "point")
    seek(saved > 0 && saved < d.duration - 0.1 ? saved : min(d.events[0].time, d.duration / 2))
  }
  func locate() {
    guard var d = lesson else { return }
    pause()
    let p = NSOpenPanel()
    p.allowedContentTypes = [.audio, .movie]
    if p.runModal() == .OK, let url = p.url {
      d.video = UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true
      do {
        try d.write()
        reload()
      } catch {
        message = error.localizedDescription
        return
      }
      prefs.set(url.path, forKey: d.id + "media")
      open(d)
    }
  }
  func seek(_ requested: Double) {
    guard let d = lesson else { return }
    let t = min(d.duration, max(0, requested))
    if loop && (t < a - 0.01 || t >= b) { loop = false }
    time = t
    seekID += 1
    if tabOnly {
      seeking = false
      if playing { playTab() }
      return
    }
    if let stream {
      seeking = false
      stream.command(seek: true)
      return
    }
    let token = seekID
    seeking = true
    player.seek(
      to: CMTime(seconds: t, preferredTimescale: 60000), toleranceBefore: .zero,
      toleranceAfter: .zero
    ) { [weak self] _ in
      Task { @MainActor in
        guard let self, token == self.seekID else { return }
        self.seeking = false
        if self.playing { self.player.rate = Float(self.speed) }
      }
    }
  }
  func pause() {
    playing = false
    stopFrames()
    instrument.stop()
    player.pause()
    stream?.command()
    if let d = lesson { prefs.set(time, forKey: d.id + "point") }
  }
  func toggle() {
    guard let d = lesson, tabOnly || message == nil else { return }
    if playing {
      pause()
      return
    }
    if loop && (time < a || time >= b) { seek(a) } else if time >= d.duration - 0.04 { seek(0) }
    playing = true
    if tabOnly {
      playTab()
    } else if let stream {
      stream.command()
    } else {
      player.playImmediately(atRate: Float(speed))
      startFrames()
    }
  }
  func setSpeed(_ s: Double) {
    speed = s
    if let stream {
      stream.command()
      return
    }
    if playing { if tabOnly { playTab() } else { player.rate = Float(s) } }
  }
  func step(_ delta: Int) {
    guard let d = lesson else { return }
    pause()
    let next =
      delta > 0
      ? d.events.first { $0.time > scoreTime + 0.004 }
      : d.events.last { $0.time < scoreTime - 0.004 }
    if let e = next { seek(stamp(e.time)) }
  }
  func select(_ i: Int) {
    guard let d = lesson, d.sections.indices.contains(i) else { return }
    a = i == 0 ? 0 : stamp(d.sections[i].time)
    b = i + 1 < d.sections.count ? stamp(d.sections[i + 1].time) : d.duration
    if b - a < 0.15 { loop = false }
    seek(a)
  }
  func setA() {
    guard let d = lesson else { return }
    a = min(time, max(0, d.duration - 0.25))
    if b < a + 0.2 { b = min(d.duration, a + 4) }
  }
  func setB() {
    guard let d = lesson else { return }
    b = min(d.duration, max(time, 0.25))
    if b - a < 0.2 { a = max(0, b - 4) }
    loop = true
    seek(a)
  }
  func toggleLoop() {
    if b - a < 0.15 { return }
    loop.toggle()
    if loop && (time < a || time >= b) { seek(a) } else if tabOnly && playing { playTab() }
  }
  func adjust(_ value: Double) {
    guard let d = lesson else { return }
    offset = min(120, max(-120, value))
    prefs.set(offset, forKey: d.id + "delay")
  }
}
