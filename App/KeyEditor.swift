import Combine
import SwiftUI

@MainActor final class KeyEntry: ObservableObject {
  @Published var draft = ""
  @Published var saved = false
  @Published var replacing = false
  @Published var message = ""
  static let managementURL = URL(string: "https://platform.openai.com/api-keys")!
  private let store = OpenAIKey.shared
  // Keep the non-modal lesson window in sync. Never broadcast the key itself.
  private static let changes = PassthroughSubject<Bool, Never>()
  private var subscription: AnyCancellable?

  var empty: Bool { draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
  var ready: Bool { saved ? !replacing : !empty }

  init() {
    do { saved = try store.exists() } catch { message = error.localizedDescription }
    subscription = Self.changes.sink { [weak self] present in
      self?.saved = present
      self?.reset()
    }
  }

  func valueForRequest() throws -> String {
    try saved ? store.read() : OpenAIKey.cleaned(draft)
  }

  func reset() {
    replacing = false
    draft = ""
    message = ""
  }

  func save() {
    do {
      try store.save(draft)
      Self.changes.send(true)
    } catch { message = error.localizedDescription }
  }

  func remove() {
    do {
      try store.remove()
      Self.changes.send(false)
    } catch { message = error.localizedDescription }
  }
}

struct KeyEditor: View {
  @ObservedObject var entry: KeyEntry
  @State private var confirmRemoval = false
  var body: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        if entry.saved && !entry.replacing {
          Label("Saved in Keychain", systemImage: "checkmark.circle.fill").foregroundStyle(
            Color.mint)
          Spacer()
          Button("Replace") { entry.replacing = true }
          Button("Remove") { confirmRemoval = true }
            .alert("Remove the OpenAI key from Keychain?", isPresented: $confirmRemoval) {
              Button("Cancel", role: .cancel) {}
              Button("Remove", role: .destructive) { entry.remove() }
            } message: {
              Text("This removes the saved key for all lessons on this Mac.")
            }
        } else {
          SecureField("OpenAI API key", text: $entry.draft).textFieldStyle(.roundedBorder)
          if entry.replacing { Button("Cancel") { entry.reset() } }
          Button("Save in Keychain") { entry.save() }.disabled(entry.empty)
        }
      }
      if !entry.message.isEmpty { Text(entry.message).foregroundStyle(Color.gold) }
    }
  }
}

struct SettingsPanel: View {
  @EnvironmentObject var st: Studio
  @StateObject private var entry = KeyEntry()
  @State private var policies = false
  @AppStorage(AdviceLanguage.key) private var language = AdviceLanguage.en
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Settings").font(.title.bold())
      HStack {
        Text("OpenAI API key").font(.headline)
        Spacer()
        Link("Get a key ↗", destination: KeyEntry.managementURL).foregroundStyle(Color.mint)
      }
      KeyEditor(entry: entry)
      Text(
        "Guitar Lessons is free and open source. OpenAI charges separately for Astra. You can play and edit lessons without a key."
      )
      .foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
      Divider()
      HStack {
        Text("Advice language").font(.headline)
        Spacer()
        Picker("Advice language", selection: $language) {
          ForEach(AdviceLanguage.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) }
        }.pickerStyle(.menu).labelsHidden().frame(width: 190, alignment: .trailing)
      }
      Text("Astra uses this language for new lessons and answers. Other advice is available in English and Japanese.")
        .foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
      Divider()
      TabFolderSettings()
      #if canImport(Sparkle)
        Divider()
        UpdatePreferences()
      #endif
      HStack {
        Button("Privacy, Terms and Community") { policies = true }
          .buttonStyle(.link).sheet(isPresented: $policies) { PolicyPanel() }
        Spacer()
        Button("Done") { st.panel = nil }.keyboardShortcut(.cancelAction)
      }
    }.padding(26).frame(width: 530)
  }
}
