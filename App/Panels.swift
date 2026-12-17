import SwiftUI
import UniformTypeIdentifiers

struct ImportPanel: View {
  @EnvironmentObject var queue: LessonQueue
  @State var media: URL?
  @State var tab: URL?
  @State var query = ""
  @State var title = ""
  @State var artist = ""
  @State var files: [URL] = []
  @State var tracks: [String] = []
  @State var track = -1
  @Binding var busy: Bool
  @State var loading = false
  @State var error = ""
  @State var link = ""
  @State var askAfterImport = false
  @ObservedObject private var tabs = TabFolders.shared
  @State private var folders = false
  @State private var folderError = ""
  let exts = ["gp3", "gp4", "gp5"]
  var matches: [URL] {
    let words = query.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(
      String.init)
    let useful = words.filter {
      !["audio", "video", "official", "remastered", "feat"].contains($0)
    }
    let parts = useful.isEmpty ? words : useful
    guard !parts.isEmpty else { return [] }
    var candidates: [(URL, Int)] = []
    for url in files {
      let name = url.deletingPathExtension().lastPathComponent.lowercased()
      let score = parts.reduce(0) { n, p in name.contains(p) ? n + 1 : n }
      if score >= min(parts.count, max(2, (parts.count + 1) / 2)) {
        candidates.append((url, score))
        if parts.count <= 2 && candidates.count == 80 { break }
      }
    }
    return candidates.sorted { $0.1 > $1.1 }.prefix(80).map { $0.0 }
  }
  func scan() async {
    files = []
    folderError = ""
    guard tabs.info.count > 0 else { return }
    do {
      let paths = try await Worker.run(["action": "tabFiles"], as: [String].self)
      guard !Task.isCancelled else { return }
      files = paths.map { URL(fileURLWithPath: $0) }
    } catch {
      if !Task.isCancelled { folderError = error.localizedDescription }
    }
  }
  func pick(_ type: String) {
    let p = NSOpenPanel()
    p.canChooseDirectories = false
    if type == "media" { p.allowedContentTypes = [.movie, .audio] }
    if type == "tab" { p.allowedContentTypes = exts.compactMap { UTType(filenameExtension: $0) } }
    guard let window = queue.window else { return }
    p.beginSheetModal(for: window) { result in
      guard result == .OK, let url = p.url else { return }
      switch type {
      case "media":
        media = url
        if query.isEmpty { query = url.deletingPathExtension().lastPathComponent }
      default: load(url)
      }
    }
  }
  func load(_ url: URL?) {
    tab = url
    tracks = []
    track = -1
    error = ""
    guard let url else {
      loading = false
      return
    }
    loading = true
    Task {
      do {
        let names = try await Worker.run(["action": "tracks", "tab": url.path], as: [String].self)
        guard tab == url else { return }
        tracks = names
        loading = false
        if names.isEmpty { error = "No string tracks found." }
      } catch {
        if tab == url {
          loading = false
          self.error = "Cannot read this Guitar Pro file. Choose another version."
        }
      }
    }
  }
  func lookup() {
    guard let u = URL(string: link), u.scheme == "https", let host = u.host?.lowercased(),
      let service = [
        "youtube.com": "https://www.youtube.com/oembed",
        "www.youtube.com": "https://www.youtube.com/oembed",
        "music.youtube.com": "https://www.youtube.com/oembed",
        "youtu.be": "https://www.youtube.com/oembed",
        "open.spotify.com": "https://open.spotify.com/oembed",
      ][host],
      var parts = URLComponents(string: service)
    else {
      error = "Enter a YouTube or Spotify link."
      return
    }
    parts.queryItems = [.init(name: "url", value: link), .init(name: "format", value: "json")]
    guard let url = parts.url else { return }
    busy = true
    Task {
      defer { busy = false }
      do {
        let (result, _) = try await URLSession.shared.data(
          for: URLRequest(url: url, timeoutInterval: 12))
        guard let dict = try JSONSerialization.jsonObject(with: result) as? [String: Any],
          let name = dict["title"] as? String
        else { throw URLError(.badServerResponse) }
        title = name
        query = name.components(separatedBy: " (")[0]
        error = ""
      } catch { self.error = "Could not look up this link. Enter the song title instead." }
    }
  }
  func create() {
    guard let media else { return }
    if queue.submit(
      LessonInput(
        action: "local", media: media.path, title: title, artist: artist,
        tab: tab?.path ?? "", track: track, askAfterImport: askAfterImport,
        language: AdviceLanguage.current.code))
    {
      self.media = nil
      load(nil)
      title = ""
      artist = ""
      query = ""
      link = ""
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        TextField("YouTube or Spotify link (optional)", text: $link)
        Button("Look up title") { lookup() }.disabled(link.isEmpty)
      }
      Text(
        "Lookup sends the link to its provider for the title only. Choose a local recording for playback and analysis."
      ).font(.callout).foregroundStyle(Color.dim)
      HStack {
        Button("Choose recording…") { pick("media") }
        Text(media?.lastPathComponent ?? "Audio or video").lineLimit(1).truncationMode(.middle)
      }
      HStack {
        TextField("Title from file", text: $title)
        TextField("Artist from file", text: $artist)
      }
      Divider()
      HStack {
        Text("Guitar Pro 3–5").font(.headline)
        Spacer()
        Text("\(files.count) files").foregroundStyle(Color.dim)
        Button("Folders…") { folders = true }
        Button("Open tab…") { pick("tab") }
      }
      TextField("Search by artist, title or venue", text: $query)
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 0) {
          let found = matches
          if found.isEmpty {
            Text(
              tabs.busy
                ? tabs.progress
                : !folderError.isEmpty
                  ? folderError
                  : query.isEmpty
                    ? "Search your folders or use Open tab."
                    : "No matches. Try fewer words or choose a different folder."
            ).padding(10).foregroundStyle(Color.dim)
          }
          ForEach(found, id: \.self) { url in
            Button {
              load(url)
            } label: {
              HStack {
                Image(systemName: tab == url ? "checkmark.circle.fill" : "music.note")
                Text(url.lastPathComponent).lineLimit(1)
                Spacer()
              }
              .padding(6).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(tab == url ? Color.gold : Color.ink)
          }
        }
      }.frame(height: 112).background(Color.bg, in: RoundedRectangle(cornerRadius: 8))
      if let tab {
        HStack {
          Text(tab.lastPathComponent).lineLimit(1).truncationMode(.middle)
          Spacer()
          if loading { ProgressView().controlSize(.small) }
          Picker("Track", selection: $track) {
            Text("Automatic").tag(-1)
            ForEach(tracks.indices, id: \.self) { Text("\($0+1) · " + tracks[$0]).tag($0) }
          }.frame(width: 205)
          Button("Clear") { load(nil) }
        }
        Text(
          "Choose the same performance. Timing is estimated. Repeats and alternative endings may need adjustment."
        ).foregroundStyle(Color.dim).font(.callout)
      } else {
        Text(
          "Without a tab, Basic Pitch estimates the notes on this Mac. Use a clear guitar recording. Other instruments can produce extra notes."
        ).foregroundStyle(Color.dim).font(.callout)
      }
      Toggle("Show Ask Astra when I open the result from the queue", isOn: $askAfterImport)
      if !error.isEmpty { Text(error).foregroundStyle(Color.gold).lineLimit(3) }
      HStack {
        if busy {
          ProgressView().controlSize(.small)
          Text("Working…")
        }
        Spacer()
        Button("Close") { queue.hide() }.keyboardShortcut(.cancelAction)
        Button("Add to queue") { create() }.buttonStyle(Chip(solid: true)).disabled(
          media == nil || loading || (tab != nil && tracks.isEmpty))
      }
    }.disabled(busy)
      .interactiveDismissDisabled(busy).onAppear { tabs.load() }.task(id: tabs.revision) {
        await scan()
      }.sheet(isPresented: $folders) { FolderPanel() }
  }
}
struct VideoLinkButton: View {
  @EnvironmentObject private var st: Studio
  let lesson: Lesson
  @State private var showing = false
  @State private var link = ""
  @State private var error = ""

  var body: some View {
    Button(lesson.streamID == nil ? "Link YouTube…" : "Change video…") {
      st.pause()
      link = lesson.recordingLink
      error = ""
      showing = true
    }.popover(isPresented: $showing) {
      VStack(alignment: .leading, spacing: 12) {
        Text("YouTube performance").font(.headline)
        Text("Use the same recording so the tab stays in sync. The player connects to YouTube. No analysis is needed.")
          .fixedSize(horizontal: false, vertical: true)
        TextField("Paste a YouTube link", text: $link)
        if !link.isEmpty && LessonInput.canonicalLink(link) == nil {
          Text("Enter a link to one YouTube video.").foregroundStyle(Color.gold)
        }
        if !error.isEmpty { Text(error).foregroundStyle(Color.gold) }
        HStack {
          if lesson.streamID != nil { Button("Unlink") { save(nil) } }
          Spacer()
          Button("Cancel") { showing = false }
          Button("Link video") { save(link) }
            .disabled(LessonInput.canonicalLink(link) == nil)
            .keyboardShortcut(.defaultAction)
        }
      }.padding(18).frame(width: 370)
    }
  }

  private func save(_ url: String?) {
    guard lesson.id == st.lesson?.id else { return }
    do {
      try st.setImportedVideo(url)
      showing = false
      st.panel = nil
    } catch { self.error = error.localizedDescription }
  }
}

struct InfoPanel: View {
  @State var at = 0
  @State var feedback = ""
  @State private var showReferences = false
  @EnvironmentObject var st: Studio
  let d: Lesson
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Lesson details").font(.title.bold())
        Spacer()
        if d.isPortableImport { VideoLinkButton(lesson: d) }
        if let hints = d.tabHints {
          Button(hints.label) { showReferences = true }.popover(isPresented: $showReferences) {
            ScrollView {
              VStack(alignment: .leading, spacing: 12) {
                Text(hints.label).font(.headline)
                if let match = hints.match { Text(match).foregroundStyle(Color.mint) }
                if let reason = hints.reason { Text(reason).foregroundStyle(Color.dim) }
                Text(hints.summary).textSelection(.enabled).fixedSize(
                  horizontal: false, vertical: true)
                ForEach(hints.sources, id: \.url) { item in
                  if let url = URL(string: item.url), url.scheme == "https", let host = url.host {
                    Link(item.title + " · " + host, destination: url)
                  }
                }
              }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(width: 440, height: 310)
          }
        }
      }
      ScrollView {
        Text(d.isPortableImport && d.streamID != nil ? d.recordingLink : d.source)
          .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
      }.frame(height: d.detailed ? 65 : 32)
      Text("Tuning, low to high   " + d.tuning.reversed().joined(separator: "   ")).foregroundStyle(
        Color.gold)
      Divider()
      Text("Tab symbols").font(.headline)
      if d.detailed {
        Text(
          "↓ Downstroke   ↑ Upstroke   p Thumb   i Index   m Middle   a Ring\nPlay letters in the same column together. Fret numbers start at the capo. Use ← and → to step through attacks."
        ).font(.callout)
      }
      Text(
        "b   Bend       /   Slide       ~   Vibrato       ×   Muted note\n⌒   Hammer-on or pull-off       PM   Palm mute       ◇   Harmonic"
      ).lineSpacing(6)
      Text(
        "Press Command-F to switch between fingers and frets. Gold marks the current note. Green marks the next one. The tab always shows frets."
      ).foregroundStyle(Color.dim)
      Divider()
      Text("Tab delay").font(.headline)
      HStack {
        Button("−1 s") { st.adjust(st.offset - 1) }
        Button("−50 ms") { st.adjust(st.offset - 0.05) }
        Text(String(format: "%+.2f s", st.offset)).monospacedDigit().frame(width: 84)
        Button("+50 ms") { st.adjust(st.offset + 0.05) }
        Button("+1 s") { st.adjust(st.offset + 1) }
        Button("Reset") { st.adjust(0) }
      }
      Text("Increase the delay if the tab moves ahead of the sound.").foregroundStyle(Color.dim)
      Divider()
      Text("Match a note to this moment").font(.headline)
      Text(
        "Pause at the sound you want to match. Choose the tab note below. The app adjusts timing between saved points."
      ).foregroundStyle(Color.dim)
      HStack {
        Button("←") { at -= 1 }.disabled(at <= 0)
        Button("→") { at += 1 }.disabled(at >= d.events.count - 1)
        Text(
          "Bar \(d.events[at].bar)   "
            + d.events[at].notes.map { "S\($0.string) / \($0.fret)" }.joined(separator: "  ")
        ).lineLimit(1).help("String / fret")
        Spacer()
        Button("Match at " + String(format: "%.2f s", st.time)) {
          feedback =
            st.savePoint(at: d.events[at].time)
            ? "Timing updated." : "Choose a note between adjacent timing points."
        }
      }
      HStack {
        Text("\(st.corrections.count) saved  " + feedback).font(.caption)
        Spacer()
        Button("Clear points") {
          st.resetPoints()
          feedback = ""
        }.disabled(st.corrections.isEmpty)
      }
      Text(
        "Space   Play or pause     ← →   Step through notes\nA   Set loop start     B   Set loop end     L   Toggle loop"
      ).lineSpacing(5)
      HStack {
        Spacer()
        Button("Done") { st.panel = nil }.keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 575).onAppear { at = d.index(st.scoreTime) }
  }
}
struct CoachPanel: View {
  @EnvironmentObject var st: Studio
  let d: Lesson
  @StateObject private var entry = KeyEntry()
  @State var question =
    "How should I play this phrase? Explain the fingering and suggest one slow exercise."
  @State var answer = ""
  @State var busy = false
  @State var failed = false
  @State var whole = false
  @State var goal =
    "Intermediate guitarist. Teach the original arrangement, especially the rhythm and position changes."
  @State var generated = [Tip]()
  @State private var spent: LessonUsage?
  @State private var pending = false
  @State private var costError = ""

  // Assign a full coaching response to its new lesson if saved. Otherwise count
  // this request against the lesson that was open when the user asked.
  func recordOnCurrentLesson() {
    guard pending, let spent, var base = st.lesson, base.id == d.id else { return }
    var total = base.recordedUsage
    total.add(spent)
    base.usage = total
    do {
      try JSONEncoder().encode(base).write(
        to: Worker.lessons.appendingPathComponent(base.id + ".json"), options: .atomic)
      pending = false
      st.refreshLesson(base)
      st.reload()
    } catch {
      costError = "Could not save the usage for this request."
    }
  }

  var body: some View {
    let start = whole ? 0 : max(0, st.time - 2)
    let end = whole ? d.duration : min(d.duration, start + 14)
    VStack(alignment: .leading, spacing: 14) {
      Text("Ask Astra").font(.title.bold())
      Picker("Scope", selection: $whole) {
        Text("Current passage").tag(false)
        Text("Full lesson").tag(true)
      }.pickerStyle(.segmented).labelsHidden().onChange(of: whole) { _, _ in
        recordOnCurrentLesson()
        spent = nil
        answer = ""
        generated = []
      }
      Text(d.title + "   ·   " + clockText(start) + " – " + clockText(end)).foregroundStyle(
        Color.gold)
      Text(
        d.streamID != nil
          ? "Astra receives your question and the tab. YouTube audio and video stay in the player. OpenAI charges for use and may retain data."
          : whole
            ? "Send the full recording, tab notes and your goal to OpenAI for timed practice cues. This can cost more than one passage. OpenAI may retain data. Use material you have permission to share."
            : "Send this passage, its tab notes and your question to OpenAI. Astra can request audio and video frames from this passage only. OpenAI charges for use and may retain data. Send only material you have permission to share."
      ).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
      KeyEditor(entry: entry)
      if !entry.saved {
        Text("Save the key for all lessons, or use it once in this window.").font(.callout)
          .foregroundStyle(Color.dim)
      }
      TextEditor(text: whole ? $goal : $question).font(.body).frame(height: 66).padding(5)
        .background(Color.panel)
      if let spent {
        Text("This request · " + spent.summary).monospacedDigit().foregroundStyle(Color.mint)
      }
      if !costError.isEmpty { Text(costError).foregroundStyle(Color.gold) }
      if !answer.isEmpty {
        ScrollView {
          Text(answer).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            .lineSpacing(4)
        }.frame(height: 185)
      }
      HStack {
        if busy {
          ProgressView().controlSize(.small)
          Text("Analyzing music…")
        }
        Spacer()
        Button("Close") { st.panel = nil }.keyboardShortcut(.cancelAction)
        if !answer.isEmpty && !failed {
          Button(whole ? "Save new lesson" : "Save note") {
            if whole {
              saveNew()
              return
            }
            var updated = st.lesson ?? d
            let t = st.scoreTime
            let tip = Tip(
              time: t, headline: Tip.noteHeadline, body: String(answer.prefix(165)),
              chord: d.tip(t).chord)
            updated.tips.removeAll { abs($0.time - t) < 0.001 }
            updated.tips.append(tip)
            updated.tips.sort { $0.time < $1.time }
            do {
              try JSONEncoder().encode(updated).write(
                to: Worker.lessons.appendingPathComponent(d.id + ".json"), options: .atomic)
              st.refreshLesson(updated)
              st.reload()
              st.panel = nil
            } catch {
              failed = true
              answer = error.localizedDescription
            }
          }
        }
        Button("Send to Astra") {
          recordOnCurrentLesson()
          guard !pending else { return }
          spent = nil
          busy = true
          failed = false
          answer = ""
          let rows = d.events.filter { st.stamp($0.time) >= start && st.stamp($0.time) < end }.map {
            e in
            String(format: "%.3f ", st.stamp(e.time) - start)
              + e.notes.map { "\($0.string)/\($0.fret)\($0.tech)" }.joined(separator: " ")
          }
          let media = d.localMedia
          Task {
            defer {
              busy = false
              pending = spent != nil
              if !whole || failed { recordOnCurrentLesson() }
            }
            do {
              let request: [String: Any] = [
                "action": "coach", "media": media, "video": d.video, "start": start, "end": end,
                "notes": rows, "tuning": d.tuning, "key": try entry.valueForRequest(),
                "question": whole ? goal : question,
                "whole": whole, "language": AdviceLanguage.current.rawValue,
              ]
              if whole {
                generated = try await Worker.run(request, as: [Tip].self, usage: { spent = $0 })
                answer = generated.map { clockText($0.time) + "  " + $0.headline + "\n" + $0.body }
                  .joined(separator: "\n\n")
              } else {
                answer = try await Worker.run(request, as: String.self, usage: { spent = $0 })
              }
            } catch {
              failed = true
              answer = error.localizedDescription
            }
          }
        }.buttonStyle(Chip(solid: true)).disabled(!entry.ready || (whole ? goal : question).isEmpty)
      }
    }.padding(26).frame(width: 590).disabled(busy).interactiveDismissDisabled(busy).onDisappear {
      recordOnCurrentLesson()
    }
  }

  func saveNew() {
    guard !generated.isEmpty else { return }
    let newID = UUID().uuidString.lowercased()
    let media = d.localMedia
    var updated = Lesson(
      id: newID, title: d.title + " · Astra", artist: d.artist,
      source: d.source + " · Astra practice cues", mode: d.mode, media: media, video: d.video,
      duration: d.duration, tuning: d.tuning, wave: d.wave, events: d.events, sections: d.sections,
      tips: generated.map {
        Tip(
          time: max(0, st.convert($0.time - st.offset, reverse: true)), headline: $0.headline,
          body: $0.body, chord: $0.chord)
      })
    updated.videoID = d.videoID
    updated.capo = d.capo
    updated.tabHints = d.tabHints
    updated.usage = spent ?? LessonUsage(partial: true)
    do {
      try JSONEncoder().encode(updated).write(
        to: Worker.lessons.appendingPathComponent(newID + ".json"), options: .atomic)
      pending = false
      UserDefaults.standard.set(st.corrections, forKey: newID + "sync")
      UserDefaults.standard.set(st.offset, forKey: newID + "delay")
      st.reload()
      st.open(updated)
      st.panel = nil
    } catch {
      failed = true
      answer = error.localizedDescription
    }
  }
}
