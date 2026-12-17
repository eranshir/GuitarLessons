import SwiftUI
import UniformTypeIdentifiers

struct NewLessonPanel: View {
  @EnvironmentObject var queue: LessonQueue
  @StateObject private var entry = KeyEntry()
  @State private var chosenSource: Int?
  private var source: Int { chosenSource ?? (entry.saved ? 0 : 1) }
  @State private var busy = false
  @State private var link = ""
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      if let d = queue.existing {
        HStack {
          Text("Transcribe both hands").font(.title.bold())
          Spacer()
          Button("Change source") { queue.existing = nil }
        }
        Text(d.title).foregroundStyle(Color.gold).lineLimit(2)
        Text(
          d.streamID == nil && !d.localMedia.isEmpty
            ? "Use the saved recording to create a separate Astra lesson."
            : (d.streamID != nil
              ? "Astra needs a new temporary download. The app deletes it after analysis."
              : "Choose a recording you have permission to analyze."))
        SongPanel(link: $link, detailed: true, existing: d, key: entry)
      } else {
        HStack {
          Picker("Source", selection: Binding(get: { source }, set: { chosenSource = $0 })) {
            Text("YouTube · Astra").tag(0)
            Text("YouTube · Local").tag(1)
            Text("File · Astra").tag(3)
            Text("Local file").tag(2)
          }.pickerStyle(.segmented).labelsHidden().disabled(busy)
        }
        if source == 2 {
          ImportPanel(busy: $busy)
        } else {
          SongPanel(link: $link, detailed: source != 1, existing: nil, key: entry, useFile: source == 3).id(source)
        }
      }
    }.textFieldStyle(.roundedBorder)
  }
}

struct SongPanel: View {
  @EnvironmentObject var studio: Studio
  @EnvironmentObject var queue: LessonQueue
  @Binding var link: String
  let detailed: Bool
  let existing: Lesson?
  @ObservedObject var key: KeyEntry
  var useFile = false
  @State private var rhythm = true
  @State private var problem = ""
  @State private var recording: URL?
  @State private var song = ""
  @State private var artist = ""
  private var needsFile: Bool {
    if let existing {
      return existing.streamID == nil && existing.localMedia.isEmpty
    }
    return useFile
  }
  private func pickRecording() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.audio, .movie]
    panel.allowsMultipleSelection = false
    panel.begin { response in
      guard response == .OK, let file = panel.url else { return }
      recording = file
      song = existing?.title ?? file.deletingPathExtension().lastPathComponent
      artist = existing?.artist ?? ""
      selection = nil
      problem = ""
    }
  }
  @State private var webHints = true
  @ObservedObject private var tabs = TabFolders.shared
  @State private var libraryHints = true
  @State private var selection: LibraryChoice?
  @AppStorage("passageLimit") private var workers = 10
  @FocusState private var focused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      VStack(alignment: .leading, spacing: 10) {
        if needsFile {
          HStack {
            Button("Choose recording…") { pickRecording() }
            Text(recording?.lastPathComponent ?? "Audio or video · Up to 15 minutes").lineLimit(1)
          }
          if recording != nil {
            HStack {
              TextField("Song title", text: $song)
              TextField("Artist", text: $artist)
            }
            Text("Check the title and artist before using search.").font(.caption).foregroundStyle(Color.dim)
          }
        } else if existing == nil {
          TextField("Paste a YouTube video link", text: $link).controlSize(.large)
            .focused($focused).onAppear { focused = true }
          if let id = Community.video(link), let saved = studio.library.first(where: { $0.streamID == id }) {
            Button("Open saved lesson · " + saved.title) { studio.open(saved); queue.hide() }
          }
          CommunityHint(network: studio.community, link: link)
          Text(
            "Use only videos you have permission to download and analyze. The app deletes the temporary file after analysis. Playback streams from YouTube. Limit 15 minutes and 250 MB."
          )
          .font(.callout).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
        }
        Divider().padding(.vertical, 3)
        if detailed {
          Label("Full song · Both hands", systemImage: "sparkles").font(.headline).foregroundStyle(
            Color.gold)
          Text(
            "Astra creates a timed tab with fingering and strokes. It estimates hand movements when the view is unclear."
          )
          .fixedSize(horizontal: false, vertical: true)
          Text(
            "Only send permitted recordings. OpenAI receives the full audio and selected frames and may retain data."
          )
          .font(.callout).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
          Text(costNotice).font(.callout).foregroundStyle(Color.gold).fixedSize(
            horizontal: false, vertical: true)
          HStack {
            Text("Passages at once")
            Picker("Passages at once", selection: $workers) {
              ForEach(1...10, id: \.self) { Text(String($0)).tag($0) }
            }.pickerStyle(.menu).labelsHidden().frame(width: 70)
            if workers > 1 {
              Text("Slows down at rate limits. Overlap can cost extra.").font(.caption)
                .foregroundStyle(Color.dim)
            }
          }
          LibraryOptions(
            enabled: $libraryHints, web: $webHints, choice: $selection,
            initialQuery: existing?.title ?? ""
          )
          .onChange(of: link) { old, new in
            if LessonInput.canonicalLink(old) != nil
              && LessonInput.canonicalLink(old) != LessonInput.canonicalLink(new)
            {
              selection = nil
            }
          }
          .onChange(of: existing?.id) { _, _ in selection = nil }
          KeyEditor(entry: key)
        } else {
          Text("Quick estimate on this Mac · No Astra").font(.headline)
          Picker("Guitar part", selection: $rhythm) {
            Text("Rhythm chords").tag(true)
            Text("Notes").tag(false)
          }.pickerStyle(.segmented).labelsHidden()
          Text(
            rhythm
              ? "Chord changes and grips only. This skips picking and strumming patterns."
              : "Estimate notes from a clear guitar part. Other instruments can add extra notes."
          )
          .foregroundStyle(Color.dim).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
      }
      if !problem.isEmpty { Text(problem).foregroundStyle(Color.gold) }
      HStack {
        Spacer()
        Button("Close") { queue.hide() }.keyboardShortcut(.cancelAction)
        Button(detailed ? "Queue with Astra" : "Add to queue") { submit() }
          .buttonStyle(Chip(solid: true))
          .disabled(
            (needsFile ? (recording == nil || song.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) : (existing == nil && link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
              || (detailed && (!key.ready || (libraryHints && tabs.busy))))
      }
    }.onChange(of: detailed) { _, _ in problem = "" }
  }

  var costNotice: String {
    let count =
      existing.map { "\(Int(ceil($0.duration / 20))) passages" } ?? "one passage per 20 seconds"
    let timing =
      existing.map {
        "Initial estimate about \(Int(ceil((90+135*ceil(ceil($0.duration/20)/Double(max(1,workers))))/60))) minutes."
      } ?? "The countdown starts when the app knows the recording length."
    return
      "Paid analysis with high reasoning effort. One overview plus \(count). Each passage can retry once. "
      + timing
  }

  func submit() {
    var input = LessonInput(
      action: detailed ? "astra" : "youtube", workers: detailed ? workers : nil,
      rhythm: !detailed && rhythm,
      webHints: detailed && webHints && (!libraryHints || selection == nil),
      libraryHints: detailed && libraryHints,
      libraryID: detailed && libraryHints ? selection?.id : nil,
      language: AdviceLanguage.current.code)
    if input.libraryID != nil { input.track = selection?.track ?? -1 }
    if needsFile {
      guard let recording else { return }
      input.media = recording.path
      input.title = song
      input.artist = artist
    } else if let d = existing {
      input.media = d.localMedia
      input.link = d.streamID == nil ? "" : d.recordingLink
      input.title = d.title
      input.artist = d.artist
    } else {
      guard let canonical = LessonInput.canonicalLink(link) else {
        problem = "Paste a link to one YouTube video."
        return
      }
      input.link = canonical
    }
    do {
      let temporary = detailed && !key.saved ? try key.valueForRequest() : nil
      if queue.submit(input, key: temporary) {
        recording = nil
        key.reset()
        selection = nil
        if existing == nil { link = "" }
        problem = ""
      }
    } catch { problem = error.localizedDescription }
  }
}
