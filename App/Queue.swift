import SwiftUI

// Everything persisted in a queue entry is explicitly listed. Credentials are never encoded.
struct LessonInput: Codable, Equatable {
  var action: String
  var link = "", media = "", title = "", artist = "", tab = ""
  var workers: Int?
  var track = -1
  var rhythm = false, webHints = false, askAfterImport = false
  var libraryHints: Bool?
  var libraryID: String?
  var language: String?
  var label: String {
    if !title.isEmpty { return title }
    if !media.isEmpty { return URL(fileURLWithPath: media).lastPathComponent }
    return link
  }
  var kind: String {
    if action == "astra" {
      if libraryHints == true { return "Astra · Library first" }
      return webHints ? "Astra + web" : "Astra"
    }
    if !tab.isEmpty { return "Guitar Pro" }
    return rhythm ? "Chords" : "Notes"
  }
  var request: [String: Any] {
    var fields: [String: Any] = [
      "action": action, "link": link, "rhythm": rhythm, "webHints": webHints,
    ]
    if let language { fields["language"] = language }
    if action == "astra" {
      fields["workers"] = workers ?? 1
      fields["libraryHints"] = libraryHints == true
      if libraryHints == true, let libraryID {
        fields["libraryID"] = libraryID
        fields["track"] = track
      }
    }
    if !media.isEmpty {
      fields["media"] = media
      fields["title"] = title
      fields["artist"] = artist
      fields["tab"] = tab
      fields["track"] = track
    }
    return fields
  }

  static func canonicalLink(_ text: String) -> String? {
    guard let u = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
      ["http", "https"].contains(u.scheme?.lowercased()), let host = u.host?.lowercased(),
      u.user == nil, u.password == nil, u.port == nil
    else { return nil }
    let parts = u.path.split(separator: "/").map(String.init)
    var id: String?
    if host == "youtu.be", parts.count == 1 { id = parts.first }
    if ["youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com"].contains(host) {
      if parts == ["watch"] {
        let values = u.queryItems?.filter { $0.name == "v" } ?? []
        if values.count == 1 { id = values[0].value }
      } else if parts.count == 2, ["shorts", "live", "embed"].contains(parts[0]) {
        id = parts[1]
      }
    }
    guard let id, id.range(of: "^[a-zA-Z0-9_-]{11}$", options: .regularExpression) != nil else {
      return nil
    }
    return "https://youtu.be/" + id
  }
}

struct LessonJob: Identifiable, Codable {
  enum State: String, Codable { case waiting, running, stopping, stopped, failed, ready, paused }
  let id: UUID
  let input: LessonInput
  var name: String
  var state: State = .waiting
  var status = "Waiting"
  var usage: LessonUsage?
  var started: Date?
  var estimate: Date?
  var finishedAt: Date?
  mutating func updateEstimate(_ value: String, now: Date = Date()) {
    guard let seconds = Double(value), seconds.isFinite, seconds >= 0, seconds < 86400 else {
      return
    }
    estimate = now.addingTimeInterval(seconds)
  }
  func timing(_ now: Date, compact: Bool = false) -> String {
    guard let started else { return "" }
    let elapsed = max(0, (finishedAt ?? now).timeIntervalSince(started))
    let shown = clockText(elapsed) + " elapsed"
    guard state == .running else { return shown }
    guard let estimate else { return shown + " · Estimating…" }
    let left = ceil(estimate.timeIntervalSince(now))
    if left <= 0 { return shown + " · Updating estimate…" }
    return shown + " · ~" + clockText(left) + " left"
      + (compact ? "" : " · ~" + clockText(elapsed + left) + " total")
  }
  var lessonID: String?
  var active: Bool { state == .running || state == .stopping }
  var pending: Bool { active || state == .waiting }
}

@MainActor final class LessonQueue: NSObject, ObservableObject, NSWindowDelegate {
  enum Page { case add, jobs, community }
  @Published var page = Page.add
  @Published var existing: Lesson?
  @Published private(set) var jobs = [LessonJob]()
  @Published var warning = ""
  private weak var studio: Studio?
  private(set) var window: NSWindow?
  private weak var playerWindow: NSWindow?
  private var process: Process?
  private var keys: [UUID: String] = [:]
  private var quitting = false
  private let file: URL
  var running: LessonJob? { jobs.first(where: \.active) }
  var waiting: Int { jobs.filter { $0.state == .waiting }.count }
  var finished: Int { jobs.filter { $0.state == .ready }.count }

  init(studio: Studio, file: URL = Worker.root.appendingPathComponent("Queue.json")) {
    self.studio = studio
    self.file = file
    super.init()
    if let stored = try? Data(contentsOf: file) {
      do {
        jobs = try JSONDecoder().decode([LessonJob].self, from: stored)
        for i in jobs.indices where jobs[i].pending {
          jobs[i].state = .paused
          jobs[i].status = "Paused after restart"
        }
      } catch { warning = "Could not restore the queue." }
    }
  }

  func show(_ target: Page, lesson: Lesson? = nil) {
    guard let studio else { return }
    if let current = NSApp.keyWindow, current !== window, current.title == "Guitar Lessons" {
      playerWindow = current
    }
    if target == .add { existing = lesson }
    page = target
    if window == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 685, height: 655),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
        defer: false)
      w.title = "New lesson and queue"
      w.isReleasedWhenClosed = false
      w.delegate = self
      w.contentView = NSHostingView(
        rootView: CreationWindow().environmentObject(self).environmentObject(studio)
          .preferredColorScheme(.dark))
      w.contentMinSize = NSSize(width: 660, height: 450)
      w.center()
      w.setFrameAutosaveName("LessonQueue")
      window = w
    }
    if window?.isMiniaturized == true { window?.deminiaturize(nil) }
    window?.makeKeyAndOrderFront(nil)
  }
  func windowDidBecomeKey(_ notification: Notification) { studio?.creating = true }
  func windowDidResignKey(_ notification: Notification) { studio?.creating = false }
  func hide() {
    window?.orderOut(nil)
    playerWindow?.makeKeyAndOrderFront(nil)
  }

  func open(_ job: LessonJob) {
    guard let studio, let lesson = studio.library.first(where: { $0.id == job.lessonID }) else {
      warning = "This lesson is no longer in the library."
      return
    }
    guard studio.panel == nil else {
      warning = "Close the current dialog in the player first."
      return
    }
    studio.open(lesson)
    if job.input.askAfterImport { studio.panel = .fullLesson }
    hide()
  }

  private func persist() {
    guard !ProcessInfo.processInfo.arguments.contains("--self-test") else { return }
    do {
      try JSONEncoder().encode(jobs.filter { $0.state != .ready }).write(to: file, options: .atomic)
    } catch { warning = "Could not save the queue on this Mac." }
  }
  @discardableResult func submit(_ input: LessonInput, key: String? = nil) -> Bool {
    if jobs.contains(where: { $0.pending && $0.input == input }) {
      warning = "This lesson is already in the queue."
      page = .jobs
      return false
    }
    warning = ""
    let job = LessonJob(id: UUID(), input: input, name: input.label)
    keys[job.id] = key
    jobs.append(job)
    page = .jobs
    existing = nil
    persist()
    startNext()
    return true
  }
  func remove(_ id: UUID) {
    guard let job = jobs.first(where: { $0.id == id }), !job.active else { return }
    keys[id] = nil
    jobs.removeAll { $0.id == id }
    persist()
  }
  func retry(_ id: UUID) {
    guard let job = jobs.first(where: { $0.id == id }), !job.pending, job.state != .ready else {
      return
    }
    guard !jobs.contains(where: { $0.pending && $0.input == job.input }) else {
      warning = "This lesson is already in the queue."
      return
    }
    remove(id)
    submit(job.input)
  }
  func stop(_ id: UUID) {
    guard let i = jobs.firstIndex(where: { $0.id == id }), jobs[i].state == .running else { return }
    jobs[i].state = .stopping
    jobs[i].status = "Stopping…"
    if let process, process.isRunning { process.terminate() }
  }
  func shutdown() {
    quitting = true
    persist()
    if let process, process.isRunning { process.terminate() }
    keys.removeAll()
  }

  private func startNext() {
    guard !quitting, process == nil, let i = jobs.firstIndex(where: { $0.state == .waiting }) else {
      return
    }
    let input = jobs[i].input
    let id = jobs[i].id
    let worker = Process()
    process = worker
    jobs[i].state = .running
    jobs[i].started = Date()
    if input.action != "astra" {
      let seconds = UserDefaults.standard.double(forKey: "recentDuration." + input.kind)
      if seconds > 0 { jobs[i].estimate = Date().addingTimeInterval(seconds) }
    }
    jobs[i].status = input.media.isEmpty ? "Preparing temporary recording…" : "Reading recording…"
    persist()
    Task { @MainActor in
      defer {
        if let j = jobs.firstIndex(where: { $0.id == id }) {
          jobs[j].finishedAt = Date()
          if jobs[j].state == .ready, let start = jobs[j].started, input.action != "astra" {
            UserDefaults.standard.set(
              Date().timeIntervalSince(start), forKey: "recentDuration." + input.kind)
          }
        }
        keys[id] = nil
        process = nil
        persist()
        startNext()
      }
      do {
        var request = input.request
        if input.action == "astra" {
          request["key"] = try keys.removeValue(forKey: id) ?? OpenAIKey.shared.read()
        }
        guard !quitting, running?.state == .running else { throw CancellationError() }
        let path = try await Worker.run(
          request, as: String.self, process: worker,
          progress: { [weak self] value in
            guard let self, let j = self.jobs.firstIndex(where: { $0.id == id }),
              self.jobs[j].state == .running
            else { return }
            if value.hasPrefix("@eta ") {
              self.jobs[j].updateEstimate(String(value.dropFirst(5)))
            } else if value.hasPrefix("@title ") {
              self.jobs[j].name = String(value.dropFirst(7))
            } else {
              self.jobs[j].status = value
            }
          },
          usage: { [weak self] value in
            guard let self, let j = self.jobs.firstIndex(where: { $0.id == id }) else { return }
            self.jobs[j].usage = value
            self.persist()
          })
        guard let studio, let j = jobs.firstIndex(where: { $0.id == id }) else { return }
        let fileID = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        studio.reload()
        guard let lesson = studio.library.first(where: { $0.id == fileID }),
          input.action != "astra" || lesson.detailed
        else { throw CocoaError(.fileReadCorruptFile) }
        jobs[j].lessonID = lesson.id
        jobs[j].name = lesson.title
        jobs[j].usage = lesson.recordedUsage
        jobs[j].status = lesson.tabHints.map { "Ready · " + $0.label } ?? "Ready in Library"
        jobs[j].state = .ready
      } catch {
        guard let j = jobs.firstIndex(where: { $0.id == id }) else { return }
        let stopped = jobs[j].state == .stopping || quitting
        jobs[j].state = stopped ? .stopped : .failed
        jobs[j].status =
          stopped
          ? "Stopped" : error.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
      }
    }
  }
}

struct QueueStatus: View {
  @ObservedObject var queue: LessonQueue
  var body: some View {
    if !queue.jobs.isEmpty {
      Button {
        queue.show(.jobs)
      } label: {
        HStack(spacing: 10) {
          Image(systemName: "list.bullet.rectangle")
          Text("Lesson queue").bold()
          if let current = queue.running {
            ProgressView().controlSize(.small)
            Text(current.name).lineLimit(1).truncationMode(.middle)
            Text(current.status).foregroundStyle(Color.gold).lineLimit(1).layoutPriority(1)
            TimelineView(.periodic(from: .now, by: 1)) { context in
              Text(current.timing(context.date, compact: true)).monospacedDigit().fixedSize()
            }
            if let spent = current.usage {
              Text(spent.summary).foregroundStyle(Color.dim).monospacedDigit()
            }
          } else if let job = queue.jobs.last {
            Text(job.name).lineLimit(1)
            Text(job.state == .ready ? "Ready" : "Check queue").foregroundStyle(Color.gold)
          }
          Spacer(minLength: 4)
          if queue.waiting > 0 { Text("\(queue.waiting) waiting") }
          if queue.finished > 0 { Text("\(queue.finished) ready").foregroundStyle(Color.mint) }
          Image(systemName: "chevron.right").font(.caption)
        }.font(.system(size: 12)).padding(.horizontal, 24).frame(height: 32).background(Color.panel)
      }.buttonStyle(.plain)
    }
  }
}

struct CreationWindow: View {
  @EnvironmentObject var studio: Studio
  @EnvironmentObject var queue: LessonQueue
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text(queue.page == .jobs ? "Lesson queue" : queue.page == .add ? "New lesson" : "Community")
          .font(.title.bold())
        Spacer()
        if queue.page != .add {
          Button("New lesson") {
            queue.existing = nil
            queue.page = .add
          }.buttonStyle(Chip(solid: true))
        }
        if queue.page != .community {
          Button("Community") { queue.page = .community }.buttonStyle(Chip())
        }
        if queue.page != .jobs {
          Button("Queue (\(queue.jobs.count))") { queue.page = .jobs }.buttonStyle(Chip())
        }
      }
      Divider()
      if !queue.warning.isEmpty {
        HStack {
          Text(queue.warning).foregroundStyle(Color.gold)
          Spacer()
          Button("Dismiss") { queue.warning = "" }
        }
      }
      if queue.page == .add {
        ScrollView { NewLessonPanel().padding(2) }
      } else if queue.page == .community {
        CommunityView(network: studio.community)
      } else {
        if queue.jobs.isEmpty {
          Spacer()
          Text("No lessons in the queue").foregroundStyle(Color.dim).frame(maxWidth: .infinity)
          Spacer()
        } else {
          ScrollView {
            LazyVStack(spacing: 10) {
              ForEach(queue.jobs.filter(\.pending) + queue.jobs.filter { !$0.pending }.reversed()) {
                job in
                JobRow(job: job)
              }
            }
          }
        }
        HStack {
          Text("You can close this window and keep practising.").font(.callout).foregroundStyle(
            Color.dim)
          Spacer()
          Button("Back to player") { queue.hide() }.keyboardShortcut(.cancelAction)
        }
      }
    }.padding(22).frame(
      minWidth: 660, maxWidth: .infinity, minHeight: 450, maxHeight: .infinity,
      alignment: .topLeading
    ).background(Color.bg).foregroundStyle(Color.ink)
  }
}

private struct JobRow: View {
  @EnvironmentObject var queue: LessonQueue
  let job: LessonJob
  var body: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack {
        Text(job.name).font(.headline).lineLimit(1).truncationMode(.middle).help(job.name)
        Spacer()
        SmallLabel(job.input.kind)
      }
      HStack(spacing: 10) {
        if job.active { ProgressView().controlSize(.small) }
        Text(job.status).font(.callout).foregroundStyle(
          job.state == .ready ? Color.mint : job.state == .waiting ? Color.dim : Color.gold
        )
        .fixedSize(horizontal: false, vertical: true)
        Spacer()

        switch job.state {
        case .running: Button("Stop") { queue.stop(job.id) }
        case .stopping: EmptyView()
        case .ready: Button(job.input.askAfterImport ? "Open and ask" : "Open") { queue.open(job) }
        case .failed, .stopped, .paused:
          Button(job.state == .failed ? "Retry" : "Resume") { queue.retry(job.id) }
        case .waiting: EmptyView()
        }
        if !job.active {
          Button {
            queue.remove(job.id)
          } label: {
            Image(systemName: "xmark")
          }.buttonStyle(.plain)
            .accessibilityLabel("Remove from queue").help(
              "Remove from queue. Saved lessons stay in Library.")
        }
      }
      if job.active {
        TimelineView(.periodic(from: .now, by: 1)) { context in
          VStack(alignment: .leading, spacing: 5) {
            if let start = job.started, let end = job.estimate, end > start {
              ProgressView(
                value: min(
                  0.99, max(0, context.date.timeIntervalSince(start) / end.timeIntervalSince(start))
                )
              )
              .tint(Color.gold)
            }
            Text(job.timing(context.date)).monospacedDigit().foregroundStyle(Color.dim).font(
              .callout)
          }
        }
      } else if job.finishedAt != nil {
        Text(job.timing(.now)).monospacedDigit().font(.caption).foregroundStyle(Color.dim)
      }
      if let usage = job.usage { UsageBadge(usage: usage) }
    }.padding(15).plate()
  }
}
