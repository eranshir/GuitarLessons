import AVFoundation
import SwiftUI

@main struct GuitarLessons: App {
  @StateObject var studio = Studio()
  #if canImport(Sparkle)
    @StateObject private var updates = AppUpdates()
  #endif
  @State private var droppingLesson = false
  @Environment(\.openWindow) private var openWindow
  var body: some Scene {
    Window("Guitar Lessons", id: "studio") {
      Group {
        if studio.welcoming { Welcome() } else { Workspace() }
      }.environmentObject(studio)
        #if canImport(Sparkle)
          .environmentObject(updates)
          .onAppear { updates.start(studio) }
        #endif
        .frame(minWidth: 960, minHeight: 720)
        .preferredColorScheme(.dark)
        .onOpenURL { url in studio.openLessonFiles([url]) }
        .dropDestination(for: URL.self) { urls, _ in
          studio.openLessonFiles(urls)
        } isTargeted: { droppingLesson = $0 }
        .overlay {
          if droppingLesson {
            RoundedRectangle(cornerRadius: 14)
              .fill(Color.bg.opacity(0.88))
              .overlay {
                Label("Drop lesson files to open", systemImage: "square.and.arrow.down")
                  .font(.title2.weight(.semibold)).foregroundStyle(Color.mint)
              }
              .overlay {
                RoundedRectangle(cornerRadius: 14)
                  .strokeBorder(Color.mint, style: StrokeStyle(lineWidth: 2, dash: [9, 6]))
              }
              .padding(12).allowsHitTesting(false)
          }
        }
        .onReceive(
          NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
        ) { _ in
          studio.community.stop()
          studio.queue.shutdown()
          studio.pause()
        }
        .onReceive(
          NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.willSleepNotification)
        ) { _ in studio.community.stop() }
        .onReceive(
          NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
        ) { _ in studio.community.start() }
        .onAppear {
          studio.community.start()
          NSApp.setActivationPolicy(.regular)
          NSApp.activate(ignoringOtherApps: true)
          if ProcessInfo.processInfo.arguments.contains("--self-test") { runChecks(studio) }
        }
    }
    .defaultSize(width: 1170, height: 850)
    .windowStyle(.hiddenTitleBar)
    .commands {
      #if canImport(Sparkle)
        CommandGroup(after: .appInfo) {
          Button("Check for Updates…") { updates.check() }
            .disabled(!updates.canCheck || studio.panel != nil)
        }
      #endif
      CommandGroup(replacing: .help) {
        Button("Welcome to Guitar Lessons…") { studio.showWelcome() }
          .disabled(studio.panel != nil || studio.welcoming)
        Divider()
        Button("Privacy, Terms and Community…") { openWindow(id: "policies") }
      }
      CommandGroup(replacing: .appSettings) {
        Button("Settings…") {
          studio.pause()
          studio.panel = .settings
        }.keyboardShortcut(",").disabled(studio.panel != nil || studio.welcoming)
      }
      CommandGroup(replacing: .newItem) {
        Button("New Lesson…") {
          studio.queue.show(.add)
        }.keyboardShortcut("n").disabled(studio.panel != nil || studio.welcoming)
        Button("Open Lesson File…") { studio.chooseLessonFile() }.keyboardShortcut("o")
          .disabled(studio.panel != nil)
        Button("Export Lesson File…") { studio.exportLessonFile() }.keyboardShortcut(
          "e", modifiers: [.command, .shift]
        )
        .disabled(studio.panel != nil || studio.welcoming || studio.lesson == nil)
        Button("Community…") { studio.queue.show(.community) }.keyboardShortcut("k").disabled(
          studio.welcoming)
        Button("Lesson Queue…") { studio.queue.show(.jobs) }.keyboardShortcut("j").disabled(
          studio.welcoming)
      }
      CommandMenu("Practice") {
        Group {
          Button("Edit Tab…") {
            studio.pause()
            studio.panel = .edit
          }.keyboardShortcut("e")
          Button("Play or Pause") { studio.toggle() }.keyboardShortcut(.space, modifiers: [])
          Button("Previous Note") { studio.step(-1) }.keyboardShortcut(.leftArrow, modifiers: [])
          Button("Next Note") { studio.step(1) }.keyboardShortcut(.rightArrow, modifiers: [])
          Button("Set Start") { studio.setA() }.keyboardShortcut("a", modifiers: [])
          Button("Set End") { studio.setB() }.keyboardShortcut("b", modifiers: [])
          Button("Switch Fingers and Frets") { studio.showFingers.toggle() }.keyboardShortcut(
            "f", modifiers: [.command])
          Button("Toggle Loop") { studio.toggleLoop() }.keyboardShortcut("l", modifiers: [])
        }.disabled(
          studio.welcoming || studio.creating || studio.panel != nil || studio.lesson == nil)
      }
    }
    Window("Privacy, Terms and Community", id: "policies") {
      PolicyPanel().preferredColorScheme(.dark)
    }.defaultSize(width: 640, height: 580)
  }
}
struct SmallLabel: View {
  let text: String
  init(_ text: String) { self.text = text }
  var body: some View {
    Text(text.uppercased()).tracking(1.25).font(.system(size: 10.5, weight: .bold)).foregroundStyle(
      Color.dim)
  }
}
struct Chip: ButtonStyle {
  var active = false
  var solid = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: 13, weight: .semibold)).lineLimit(1)
      .padding(.horizontal, 13).frame(height: 32)
      .foregroundStyle(solid ? Color.bg : active ? Color.gold : Color.ink)
      .background(
        solid ? Color.gold : active ? Color.gold.opacity(0.12) : .white.opacity(0.055),
        in: RoundedRectangle(cornerRadius: 8)
      )
      .overlay(
        RoundedRectangle(cornerRadius: 8).stroke(active ? Color.gold.opacity(0.4) : Color.border)
      )
      .opacity(configuration.isPressed ? 0.6 : 1)
  }
}
extension View {
  func plate() -> some View {
    self.background(Color.panel, in: RoundedRectangle(cornerRadius: 14))
      .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.border))
  }
}
struct Workspace: View {
  @EnvironmentObject var st: Studio
  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        Image(systemName: "waveform").font(.system(size: 21, weight: .heavy)).foregroundStyle(
          Color.gold)
        Text("Guitar Lessons").font(.system(size: 16, weight: .bold))
        Divider().frame(height: 18)
        Menu {
          ForEach(st.library) { l in
            let label = l.title + " — " + l.artist + " · " + l.mode
            Button {
              st.open(l)
            } label: {
              if st.lesson?.id == l.id {
                Label(label, systemImage: "checkmark")
              } else {
                Text(label)
              }
            }
          }
          Divider()
          Button("Open Lesson File…") { st.chooseLessonFile() }
          Button("Export Lesson File…") { st.exportLessonFile() }.disabled(st.lesson == nil)
          Button("Community…") { st.queue.show(.community) }
          Button("Lesson Queue…") { st.queue.show(.jobs) }
          Button("Show Lesson Files") { NSWorkspace.shared.open(Worker.lessons) }
        } label: {
          Label("Library", systemImage: "books.vertical")
        }
        .fixedSize().menuStyle(.borderlessButton)
        Spacer()
        Button {
          st.queue.show(.community)
        } label: {
          Image(systemName: "person.2")
        }
        .buttonStyle(Chip()).accessibilityLabel("Community").help("Community (⌘K)")
        Button {
          st.pause()
          st.panel = .settings
        } label: {
          Image(systemName: "gearshape")
        }.buttonStyle(Chip()).accessibilityLabel("Settings").help("Settings (⌘,)")
        if let lesson = st.lesson, st.message == nil,
          lesson.streamID != nil || !lesson.media.isEmpty
        {
          if st.lesson?.detailed == false {
            Button {
              st.queue.show(.add, lesson: st.lesson)
            } label: {
              Label("Transcribe both hands", systemImage: "hand.raised")
            }.buttonStyle(Chip(active: true))
          }
          Button {
            st.pause()
            st.panel = .coach
          } label: {
            Label("Ask Astra", systemImage: "sparkles")
          }.buttonStyle(Chip())
        }
        Button {
          st.queue.show(.add)
        } label: {
          Label("New lesson", systemImage: "plus")
        }.buttonStyle(Chip(solid: true))
      }.padding(.leading, 86).padding(.trailing, 24).frame(height: 54)
      Divider()
      QueueStatus(queue: st.queue)
      if let score = st.current {
        Practice(score: score).id(score.lesson.id)
      } else {
        Spacer()
        Image(systemName: "guitars").font(.system(size: 52)).foregroundStyle(Color.gold)
        Text("Learn a recording").font(.largeTitle.bold()).padding(8)
        Text(
          "Paste a YouTube link or choose a local recording. A Guitar Pro tab is optional."
        ).foregroundStyle(Color.dim)
        HStack {
          Button("New lesson") { st.queue.show(.add) }.buttonStyle(Chip(solid: true))
          Button("Play First Light") {
            do { try st.startStudy() } catch { st.message = error.localizedDescription }
          }.buttonStyle(Chip())
        }.padding()
        if let message = st.message { Text(message).foregroundStyle(Color.gold) }
        Spacer()
      }
    }.background(Color.bg.ignoresSafeArea()).foregroundStyle(Color.ink)
      .sheet(item: $st.panel) { p in
        switch p {
        case .edit: if let d = st.lesson { EditTab(d: d, selected: d.index(st.scoreTime)) }
        case .settings: SettingsPanel()
        case .info: if let d = st.lesson { InfoPanel(d: d) }
        case .coach, .fullLesson: if let d = st.lesson { CoachPanel(d: d, whole: p == .fullLesson) }
        }
      }
  }
}
struct Practice: View {
  @AppStorage(AdviceLanguage.key) private var language = AdviceLanguage.en
  @EnvironmentObject var st: Studio
  let score: PracticeScore
  private var d: Lesson { score.lesson }
  var body: some View {
    GeometryReader { box in
      let t = st.scoreTime
      let i = d.index(t)
      let section = d.section(t)
      let tip = d.tip(t)
      let h = box.size.height
      VStack(spacing: 11) {
        HStack(spacing: 16) {
          Text(d.title).font(.system(size: 27, weight: .semibold, design: .serif)).lineLimit(1)
          Text(d.artist).font(.system(size: 14, weight: .medium)).foregroundStyle(Color.dim)
            .lineLimit(1)
          Spacer()
          if d.streamID != nil || !d.media.isEmpty {
            Picker("Listen to", selection: Binding(get: { st.tabOnly }, set: st.switchSource)) {
              Text(d.streamID == nil ? "Recording" : "YouTube").tag(false).disabled(
                st.message != nil)
              Text("Tab only").tag(true)
            }.pickerStyle(.segmented).labelsHidden().frame(width: 175).help(
              "Compare the transcription with the recording")
          } else if d.isPortableImport {
            VideoLinkButton(lesson: d)
          } else {
            Text(d.id == FirstLight.id ? "A minor · 80 bpm" : "Offline tab").foregroundStyle(
              Color.dim)
          }
          UsageBadge(usage: d.recordedUsage)
          Button {
            st.pause()
            st.panel = .info
          } label: {
            HStack {
              Image(systemName: "slider.horizontal.3")
              Text(d.mode)
            }
            .foregroundStyle(Color.mint).font(.system(size: 12, weight: .medium))
          }.buttonStyle(.plain).help("Source, timing adjustment and symbols")
        }.frame(height: 35)
        HStack(spacing: 12) {
          ZStack {
            if st.tabOnly {
              VStack(spacing: 12) {
                Label("Tab only", systemImage: "guitars.fill").font(.headline).foregroundStyle(
                  Color.gold)
                if let issue = st.soundError {
                  Text(issue)
                } else {
                  Wave(values: d.wave, fraction: st.time / d.duration, range: nil) {
                    st.seek($0 * d.duration)
                  }.frame(height: 50)
                }
                if d.streamID == nil && d.media.isEmpty {
                  Text(
                    st.playing
                      ? "Press Space to pause"
                      : "Press Space to play · Use the arrow keys to step through notes"
                  ).foregroundStyle(Color.dim).multilineTextAlignment(.center)
                } else if let problem = st.streamError, let url = URL(string: d.recordingLink) {
                  Text(problem).font(.callout).multilineTextAlignment(.center)
                  HStack {
                    Button("Retry YouTube") { st.switchSource(false) }
                    Link("Open on YouTube", destination: url)
                  }
                } else if st.message != nil {
                  Button("Locate recording") { st.locate() }
                } else {
                  Text("Classical guitar · Recording muted").foregroundStyle(Color.dim)
                }
              }.padding(16)
            } else if let stream = st.stream, d.streamID == stream.id, d.id == st.lesson?.id {
              YouTubePlayer(stream: stream).id(ObjectIdentifier(stream))
            } else if let msg = st.message {
              VStack {
                Text(msg)
                Button("Locate recording") { st.locate() }.buttonStyle(Chip())
              }
            } else if d.video {
              Movie(player: st.player).onTapGesture { st.toggle() }
            } else {
              VStack(spacing: 16) {
                Image(systemName: "waveform").font(.title).foregroundStyle(Color.gold)
                Wave(values: d.wave, fraction: st.time / d.duration, range: nil) {
                  st.seek($0 * d.duration)
                }.frame(height: 70)
                Text(URL(fileURLWithPath: d.localMedia).lastPathComponent).lineLimit(1)
                  .foregroundStyle(
                    Color.dim)
              }.padding(24)
            }
          }.frame(width: box.size.width * 0.46).frame(maxHeight: .infinity)
            .background(Color.black).clipShape(RoundedRectangle(cornerRadius: 14))
          guidance(tip, section: section, bar: d.events[i].bar)
        }.frame(height: min(300, max(d.streamID == nil ? 166 : 200, h * 0.289)))
        ScrollViewReader { proxy in
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
              ForEach(d.sections.indices, id: \.self) { k in
                Button {
                  st.select(k)
                } label: {
                  HStack(spacing: 9) {
                    Text(d.sections[k].name)
                    Text(clockText(d.sections[k].time)).font(.system(size: 11, design: .monospaced))
                      .opacity(0.72)
                  }
                }.buttonStyle(Chip(active: k == section)).id(k)
              }
            }.padding(.vertical, 1)
          }.onChange(of: section) { _, v in proxy.scrollTo(v, anchor: .center) }
        }.frame(height: 34)
        HandGuide(score: score, t: t, chord: tip.chord)
        VStack(spacing: 1) {
          HStack {
            if d.detailed {
              let event = d.events[i]
              SmallLabel("Right hand")
              Text(event.rightHand).foregroundStyle(Color.gold).font(
                .system(size: 13, weight: .semibold))
              Text("· " + (event.evidence ?? "inferred")).foregroundStyle(Color.dim).font(.caption)
              if let capo = d.capo, capo > 0 { Text("Capo \(capo)").foregroundStyle(Color.mint) }
            } else {
              SmallLabel("Tablature")
              Text("·  Click a note to jump").foregroundStyle(Color.dim).font(.system(size: 12))
            }
            Spacer()
            let checks = d.tips.filter { $0.headline == Tip.joinHeadline }
            if !checks.isEmpty {
              Menu("Review joins (\(checks.count))") {
                ForEach(checks.indices, id: \.self) { k in
                  Button("Loop around " + clockText(st.stamp(checks[k].time))) {
                    st.pause()
                    let point = st.stamp(checks[k].time)
                    st.a = max(0, point - 2)
                    st.b = min(d.duration, point + 2)
                    st.loop = st.b - st.a >= 0.15
                    st.seek(st.a)
                    st.toggle()
                  }
                }
              }.fixedSize().menuStyle(.borderlessButton).foregroundStyle(Color.gold)
            }
            Button {
              st.pause()
              st.panel = .edit
            } label: {
              Label("Edit tab", systemImage: "pencil")
            }.buttonStyle(.plain).foregroundStyle(Color.gold).help(
              "Edit the current notes or ask Astra (⌘E)")
            Button("Symbols and timing") {
              st.pause()
              st.panel = .info
            }.buttonStyle(.plain).foregroundStyle(Color.dim).font(.system(size: 12))
            Image(systemName: "info.circle").foregroundStyle(Color.dim)
          }.frame(height: 19)
          TabRoll(d: d, t: t) {
            st.pause()
            st.seek(st.stamp($0))
          }
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 6).plate()
        transport
      }.padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 14)
    }
  }
  func guidance(_ tip: Tip, section: Int, bar: Int) -> some View {
    let shown = tip.shown(in: language)
    return VStack(alignment: .leading, spacing: 9) {
      HStack {
        Text(d.sections[section].name.uppercased()).tracking(1.4).foregroundStyle(Color.gold)
        if d.detailed { SmallLabel("· " + (d.publicID == nil ? "Both hands" : "Community")) }
        if bar > 0 { SmallLabel("  /   Bar \(bar)") }
        Spacer()
      }.font(.system(size: 11, weight: .bold))
      Spacer(minLength: 0)
      Text(shown.headline).font(.system(size: 24, weight: .semibold, design: .serif)).lineLimit(2)
        .minimumScaleFactor(0.72)
      Text(shown.body).font(.system(size: 15)).lineLimit(4).minimumScaleFactor(0.85).foregroundStyle(
        Color(rgb: 0xD0D3D6)
      ).lineSpacing(3)
        .fixedSize(horizontal: false, vertical: true)
      Spacer(minLength: 0)
      HStack {
        Button {
          st.a = st.stamp(tip.time)
          st.b = d.tips.first(where: { $0.time > tip.time }).map { st.stamp($0.time) } ?? d.duration
          if st.b - st.a > 0.15 {
            st.loop = true
            st.setSpeed(st.slowRate)
            st.seek(st.a)
            if !st.playing { st.toggle() }
          }
        } label: {
          Label("Practice at \(Int(st.slowRate * 100))%", systemImage: "repeat")
        }.buttonStyle(.plain).foregroundStyle(Color.gold)
        Spacer()
        Button("Previous") {
          if let t = d.tips.last(where: { $0.time < tip.time }) { st.seek(st.stamp(t.time)) }
        }
        .disabled(tip.time == d.tips.first?.time)
        Button("Next") {
          if let t = d.tips.first(where: { $0.time > tip.time }) { st.seek(st.stamp(t.time)) }
        }
        .disabled(tip.time == d.tips.last?.time)
      }.buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.dim)
    }.padding(.horizontal, 21).padding(.vertical, 16).frame(
      maxWidth: .infinity, maxHeight: .infinity, alignment: .leading
    ).plate()
  }
  var transport: some View {
    VStack(spacing: 7) {
      HStack(spacing: 14) {
        Text(clockText(st.time)).foregroundStyle(Color.gold)
        Wave(
          values: d.wave, fraction: st.time / d.duration,
          range: st.loop ? (st.a / d.duration)...(st.b / d.duration) : nil
        ) { st.seek($0 * d.duration) }
        Text(clockText(d.duration)).foregroundStyle(Color.dim)
      }.frame(height: 28).font(.system(size: 13, weight: .medium, design: .monospaced))
      ZStack {
        HStack(spacing: 8) {
          Button("A  " + clockText(st.a)) { st.setA() }.buttonStyle(Chip()).help(
            "Mark loop start (A)")
          Button("B  " + clockText(st.b)) { st.setB() }.buttonStyle(Chip()).help(
            "Mark loop end and repeat (B)")
          Button {
            st.toggleLoop()
          } label: {
            Image(systemName: "repeat")
          }.buttonStyle(Chip(active: st.loop)).help("Repeat A to B (L)")
          Spacer()
          ForEach(st.stream == nil ? [0.5, 0.6, 0.75, 1.0] : st.rates, id: \.self) { v in
            Button("\(Int(v*100))%") { st.setSpeed(v) }.buttonStyle(Chip(active: st.speed == v))
          }
        }
        HStack(spacing: 21) {
          Button {
            st.seek(st.time - 5)
          } label: {
            Image(systemName: "gobackward.5")
          }.help("Back five seconds")
          Button {
            st.step(-1)
          } label: {
            Image(systemName: "backward.end.fill")
          }.help("Previous note (←)")
          Button {
            st.toggle()
          } label: {
            Image(systemName: st.playing ? "pause.fill" : "play.fill").foregroundStyle(Color.bg)
              .frame(width: 44, height: 44).background(Color.gold, in: Circle())
          }.help("Play or pause (Space)").accessibilityLabel(st.playing ? "Pause" : "Play")
          Button {
            st.step(1)
          } label: {
            Image(systemName: "forward.end.fill")
          }.help("Next note (→)")
          Button {
            st.seek(st.time + 5)
          } label: {
            Image(systemName: "goforward.5")
          }.help("Forward five seconds")
        }.buttonStyle(.plain).font(.system(size: 17, weight: .medium))
      }
    }.frame(height: 80)
  }
}
