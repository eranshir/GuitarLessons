import AVFoundation
import SwiftUI

struct EditTab: View {
  @EnvironmentObject var st: Studio
  let d: Lesson
  @State private var draft: TabDraft
  @State private var count = 1
  @State private var instruction = ""
  @State private var proposal: FixProposal?
  @State private var error = ""
  @State private var busy = false
  @State private var preview = ""
  @State private var previewTask: Task<Void, Never>?
  @State private var player = AVPlayer()
  @State private var spent = LessonUsage()
  @State private var latest: LessonUsage?
  @StateObject private var key = KeyEntry()
  @State private var worker: Process?
  @State private var sent = false
  @State private var confirm = false

  init(d: Lesson, selected: Int) {
    self.d = d
    _draft = State(initialValue: TabDraft(d, selected))
  }
  var idx: Int { draft.index }
  var event: Event { draft.event }
  var selection: [Event] { Array(draft.events.dropFirst(idx).prefix(count)) }
  var recording: Bool { FileManager.default.fileExists(atPath: d.localMedia) }
  var left: Double {
    let a = st.stamp(event.time)
    return max(0, a - min(0.25, idx == 0 ? 0.25 : (a - st.stamp(draft.events[idx - 1].time)) * 0.5))
  }
  var right: Double {
    let last = selection.last ?? event
    let after = idx + selection.count
    let next = after < draft.events.count ? st.stamp(draft.events[after].time) : d.duration
    return min(next, st.stamp(last.time) + min(10, max(0.4, last.duration)))
  }
  var start: Double { max(0, left - 0.6) }
  var end: Double { min(d.duration, right + 0.6) }
  var changed: Bool { draft.events != d.events }
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Edit tab").font(.title.bold())
        Text(d.title).foregroundStyle(Color.dim).lineLimit(1)
        Spacer()
        Button("Undo") {
          stop()
          draft.back()
          count = 1
        }.keyboardShortcut("z").disabled(draft.undo.isEmpty || busy || proposal != nil)
        Button("Redo") {
          stop()
          draft.forward()
          count = 1
        }.keyboardShortcut("z", modifiers: [.command, .shift]).disabled(
          draft.redo.isEmpty || busy || proposal != nil)
      }
      HStack {
        Button("←") { select(idx - 1) }.disabled(idx == 0)
        Text("Attack \(idx+1) of \(draft.events.count)").monospacedDigit()
        Button("→") { select(idx + 1) }.disabled(idx + 1 >= draft.events.count)
        Spacer()
        Button("Insert after") {
          stop()
          draft.insert()
          count = 1
        }.disabled(draft.latest - event.time < 0.022)
        Button("Delete attack") {
          stop()
          draft.replace(1, with: [])
          count = 1
        }.disabled(draft.events.count == 1)
      }.disabled(busy || proposal != nil)
      ScrollView {
        VStack(alignment: .leading, spacing: 12) {
          manual.disabled(busy || proposal != nil)
          Divider()
          fixPanel
        }.padding(3)
      }
      if !error.isEmpty {
        Text(error).foregroundStyle(Color.gold).lineLimit(3).fixedSize(
          horizontal: false, vertical: true)
      }
      HStack {
        if recording { Button(preview == "recording" ? "Stop" : "Recording") { compare() } }
        Button(preview == "before" ? "Stop" : proposal == nil ? "Hear selection" : "Before") {
          listen(false)
        }
        if proposal != nil { Button(preview == "after" ? "Stop" : "After") { listen(true) } }
        Spacer()
        Button("Cancel") {
          if changed || proposal != nil { confirm = true } else { close() }
        }.disabled(busy)
        Button("Save edited copy") { save() }.buttonStyle(Chip(solid: true))
          .disabled(!changed || busy || proposal != nil)
      }
    }.padding(20).frame(width: 745, height: 665).interactiveDismissDisabled()
      .onDisappear { stop() }
      .alert("Discard these changes?", isPresented: $confirm) {
        Button("Keep editing", role: .cancel) {}
        Button("Discard", role: .destructive) { close() }
      }
  }

  var manual: some View {
    VStack(alignment: .leading, spacing: 9) {
      HStack(spacing: 14) {
        Stepper(
          String(format: "Start %.3f s", event.time), onIncrement: { shift(0.01) },
          onDecrement: { shift(-0.01) })
        Stepper(
          String(format: "Length %.2f s", event.duration),
          onIncrement: { change { $0.duration = min(60, $0.duration + 0.05) } },
          onDecrement: { change { $0.duration = max(0.03, $0.duration - 0.05) } })
        TextField(
          "Chord",
          text: Binding(
            get: { event.chord ?? "" },
            set: { name in change { $0.chord = String(name.prefix(60)) } })
        ).frame(width: 75)
        Picker(
          "Stroke",
          selection: Binding(
            get: { event.attack ?? "" },
            set: { value in change { $0.attack = value.isEmpty ? nil : value } })
        ) {
          Text("Auto").tag("")
          ForEach(["down", "up", "pick", "pluck", "legato", "tap", "mute"], id: \.self) {
            Text($0.capitalized)
          }
        }.frame(width: 146)
      }.monospacedDigit()
      Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
        GridRow {
          Text("String")
          Text("Fret")
          Text("Left finger")
          Text("Right finger")
          Text("Technique")
        }.foregroundStyle(Color.dim).font(.caption)
        ForEach(1...d.tuning.count, id: \.self) { string in
          GridRow {
            Toggle(
              "\(string)   " + d.tuning[string - 1],
              isOn: Binding(
                get: { event.notes.contains { $0.string == string } },
                set: { on in
                  change { e in
                    if on {
                      e.notes.append(Note(string: string, fret: 0, tech: "", finger: 0))
                    } else if e.notes.count > 1 {
                      e.notes.removeAll { $0.string == string }
                    }
                  }
                })
            ).frame(width: 72, alignment: .leading)
            if let n = event.notes.first(where: { $0.string == string }) {
              fretControl(n)
              fingerControl(n)
              pickControl(n)
              techniqueControl(n)
            } else {
              Text("—")
              Color.clear.frame(height: 20)
              Text("")
              Text("")
            }
          }
        }
      }
    }.padding(12).plate()
  }

  func fretControl(_ n: Note) -> some View {
    Stepper(
      value: Binding(
        get: { n.fret },
        set: { v in
          update(n) {
            $0.fret = v
            $0.finger = v == 0 ? 0 : nil
          }
        }), in: 0...36
    ) {
      Text("\(n.fret)").monospacedDigit()
    }.frame(width: 72)
  }
  func fingerControl(_ n: Note) -> some View {
    Picker(
      "Left finger",
      selection: Binding(
        get: { n.finger ?? -1 }, set: { v in update(n) { $0.finger = v == -1 ? nil : v } })
    ) {
      Text("Auto").tag(-1)
      if n.fret == 0 { Text("Open").tag(0) }
      ForEach(1...5, id: \.self) { f in Text(Finger(rawValue: f)?.name ?? "").tag(f) }
    }.labelsHidden().frame(width: 105).disabled(n.fret == 0)
  }
  func pickControl(_ n: Note) -> some View {
    Picker(
      "Picking finger",
      selection: Binding(get: { n.pick ?? "-" }, set: { v in update(n) { $0.pick = v } })
    ) {
      Text("—").tag("-")
      ForEach(["p", "i", "m", "a"], id: \.self) { Text($0) }
    }.labelsHidden().frame(width: 90).disabled(event.attack != "pluck")
  }
  func techniqueControl(_ n: Note) -> some View {
    Picker(
      "Technique", selection: Binding(get: { n.tech }, set: { v in update(n) { $0.tech = v } })
    ) {
      Text("Normal").tag("")
      ForEach(["b", "/", "h/p", "~", "×", "PM", "◇", "tie"], id: \.self) { Text($0) }
    }.labelsHidden().frame(width: 110)
  }

  var fixPanel: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label("Fix with Astra", systemImage: "sparkles").font(.headline).foregroundStyle(Color.gold)
        Spacer()
        Stepper(
          "\(count) attack\(count == 1 ? "" : "s")", value: $count,
          in: 1...max(1, min(96, draft.events.count - idx))
        )
        .fixedSize().disabled(busy || proposal != nil)
        Text(String(format: "%.2f – %.2f s", left, right)).monospacedDigit()
      }
      if let proposal {
        Text(proposal.explanation).fixedSize(horizontal: false, vertical: true)
        comparison(proposal)
        HStack {
          Button("Reject") {
            stop()
            self.proposal = nil
          }
          Button("Apply to draft") {
            stop()
            if draft.replace(count, with: proposal.events) {
              self.proposal = nil
              count = 1
              instruction = ""
              error = ""
            } else {
              error = "That change would leave an empty or invalid tab."
            }
          }
        }
      } else {
        TextField(
          "Describe the mistake, e.g. the bass should be an open A, played with the thumb",
          text: $instruction, axis: .vertical
        )
        .lineLimit(1...3).textFieldStyle(.roundedBorder).disabled(busy)
        Text(
          recording
            ? "Paid request. Sends your description, selected tab and a short recording excerpt to OpenAI. Only send material you have permission to share."
            : "Paid request. Sends only your description and selected tab to OpenAI. No recording is available."
        ).font(.callout).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
        if busy {
          HStack {
            ProgressView().controlSize(.small)
            Text("Checking this passage…")
            Spacer()
            Button("Stop request") { if worker?.isRunning == true { worker?.terminate() } }
          }
        } else {
          HStack {
            KeyEditor(entry: key)
            Button("Propose fix") { requestFix() }.disabled(
              !key.ready || instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
          }
        }
      }
      if spent.responses > 0 || spent.partial { UsageBadge(usage: spent) }
    }
  }
  func comparison(_ proposal: FixProposal) -> some View {
    HStack(alignment: .top) {
      changes("Before", selection)
      changes("After", proposal.events)
    }
  }
  func changes(_ title: String, _ events: [Event]) -> some View {
    VStack(alignment: .leading) {
      Text(title).bold()
      if events.isEmpty { Text("Rest") }
      ForEach(events.indices, id: \.self) { j in
        let e = events[j]
        let notes = e.notes.map { n in
          "S\(n.string)/\(n.fret)" + n.tech + (n.finger.map { " f\($0)" } ?? "") + (n.pick ?? "")
        }.joined(separator: "  ")
        Text(
          String(format: "%.3f +%.2f ", st.stamp(e.time), e.duration) + e.strokeSymbol + " "
            + (e.chord ?? "") + " " + notes
        ).font(.system(size: 11, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
      }
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  func select(_ i: Int) {
    stop()
    draft.select(i)
    count = 1
    error = ""
  }
  func change(_ mutation: (inout Event) -> Void) {
    stop()
    draft.change(mutation)
  }
  func shift(_ dt: Double) {
    let t = min(draft.latest, max(draft.earliest, event.time + dt))
    if t >= draft.earliest { change { $0.time = t } }
  }
  func update(_ n: Note, _ mutate: (inout Note) -> Void) {
    change { e in
      if let j = e.notes.firstIndex(where: { $0.string == n.string }) { mutate(&e.notes[j]) }
    }
  }
  func stop() {
    previewTask?.cancel()
    player.pause()
    st.instrument.stop()
    preview = ""
  }
  func listen(_ after: Bool) {
    let name = after ? "after" : "before"
    let was = preview
    stop()
    if was == name { return }
    preview = name
    let replacement = after ? proposal?.events ?? [] : selection
    let before = draft.events.prefix(idx).suffix(8).filter { st.stamp($0.time) >= start }
    let later = draft.events.dropFirst(idx + selection.count).prefix { st.stamp($0.time) < end }
    let notes = GuitarVoice.plan(
      Array(before) + replacement + Array(later), tuning: d.tuning, capo: d.capo ?? 0,
      stamp: st.stamp)
    do {
      try st.instrument.play(notes, strings: d.tuning.count, from: start, to: end, speed: st.speed)
      { preview = "" }
    } catch {
      self.error = error.localizedDescription
      preview = ""
    }
  }
  func compare() {
    let was = preview
    stop()
    if was == "recording" { return }
    preview = "recording"
    let item = AVPlayerItem(url: URL(fileURLWithPath: d.localMedia))
    item.audioTimePitchAlgorithm = .timeDomain
    item.forwardPlaybackEndTime = CMTime(seconds: end, preferredTimescale: 60000)
    player.replaceCurrentItem(with: item)
    previewTask = Task { @MainActor in
      await player.seek(
        to: CMTime(seconds: start, preferredTimescale: 60000), toleranceBefore: .zero,
        toleranceAfter: .zero)
      guard !Task.isCancelled else { return }
      player.playImmediately(atRate: Float(st.speed))
      try? await Task.sleep(
        nanoseconds: UInt64(max(0.1, end - start) / st.speed * 1e9) + 150_000_000)
      if !Task.isCancelled { stop() }
    }
  }

  func requestFix() {
    stop()
    guard right > left, end - start <= 14 else {
      error = "Select a shorter passage of up to 14 seconds."
      return
    }
    do {
      let clip = selection.map { e in
        var c = e
        c.time = st.stamp(e.time) - start
        c.duration = max(0.02, st.stamp(e.time + e.duration) - st.stamp(e.time))
        return c
      }
      let request: [String: Any] = [
        "action": "fix", "key": try key.valueForRequest(),
        "language": AdviceLanguage.current.rawValue,
        "media": recording ? d.localMedia : "", "video": d.video, "tuning": d.tuning,
        "capo": d.capo ?? 0,
        "instruction": instruction, "start": start, "end": end, "left": left - start,
        "right": right - start,
        "events": try JSONSerialization.jsonObject(with: JSONEncoder().encode(clip)),
      ]
      busy = true
      error = ""
      latest = nil
      sent = true
      let process = Process()
      worker = process
      Task { @MainActor in
        defer {
          busy = false
          worker = nil
          spent.add(latest ?? LessonUsage(partial: true))
        }
        do {
          var result = try await Worker.run(
            request, as: FixProposal.self, process: process, usage: { latest = $0 })
          result.events = result.events.map { hit in
            var e = hit
            let t = start + hit.time - st.offset
            e.time = max(0, st.convert(t, reverse: true))
            e.duration = max(
              0.03, st.convert(min(d.duration, t + hit.duration), reverse: true) - e.time)
            return e
          }
          var check = draft
          guard check.replace(count, with: result.events) else {
            error = "Astra returned an empty or invalid tab. Try a different description."
            return
          }
          proposal = result
        } catch { self.error = error.localizedDescription }
      }
    } catch { self.error = error.localizedDescription }
  }
  func close() {
    stop()
    if sent {
      var base = d
      var usage = base.recordedUsage
      usage.add(spent)
      base.usage = usage
      do {
        try base.write()
        st.refreshLesson(base)
        st.reload()
      } catch {
        self.error = "Could not save usage. Close again to discard usage."
        sent = false
        return
      }
    }
    st.panel = nil
  }
  func save() {
    stop()
    let next = d.revision(draft.events, usage: spent)
    guard next.usable else {
      error = "Check the notes and timing."
      return
    }
    do {
      try next.write()
      let time = st.stamp(event.time)
      let tab = st.tabOnly
      UserDefaults.standard.set(st.corrections, forKey: next.id + "sync")
      UserDefaults.standard.set(st.offset, forKey: next.id + "delay")
      st.reload()
      st.panel = nil
      st.open(next)
      if tab { st.switchSource(true) }
      st.seek(time)
    } catch { self.error = error.localizedDescription }
  }
}
