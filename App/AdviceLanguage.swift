import Foundation

// The language of coaching text. Labels, notes and chord names do not change.
// Tools/advice.py lists the same codes with the names that Astra receives.
enum AdviceLanguage: String, CaseIterable {
  case en, de, es, fr, id, it, nl, pl
  case pt = "pt-BR"
  case vi, tr, ru, uk, hi, ja, ko
  case simplifiedChinese = "zh-Hans"
  case traditionalChinese = "zh-Hant"

  static let key = "adviceLanguage"
  static var current: AdviceLanguage {
    UserDefaults.standard.string(forKey: key).flatMap(AdviceLanguage.init) ?? .en
  }
  // English requests omit the language, so they match jobs queued by older versions.
  var code: String? { self == .en ? nil : rawValue }
  var name: String {
    switch self {
    case .en: return "English"
    case .de: return "Deutsch"
    case .es: return "Español"
    case .fr: return "Français"
    case .id: return "Bahasa Indonesia"
    case .it: return "Italiano"
    case .nl: return "Nederlands"
    case .pl: return "Polski"
    case .pt: return "Português (Brasil)"
    case .vi: return "Tiếng Việt"
    case .tr: return "Türkçe"
    case .ru: return "Русский"
    case .uk: return "Українська"
    case .hi: return "हिन्दी"
    case .ja: return "日本語"
    case .ko: return "한국어"
    case .simplifiedChinese: return "简体中文"
    case .traditionalChinese: return "繁體中文"
    }
  }
}

// Saved lessons keep these headlines in English because the app searches for them.
// Translate them only when they appear on screen.
extension Tip {
  static let joinHeadline = "Check this transition"
  static let joinBody =
    "The two passages may disagree here. Compare the tab with the recording and edit any missed notes or shifts."
  static let noteHeadline = "Astra practice note"
  static let tabHeadline = "Follow the tab"

  func shown(in language: AdviceLanguage) -> Tip {
    guard language == .ja else { return self }
    switch headline {
    // Tools/passages.py writes this warning.
    case Self.joinHeadline:
      return Tip(
        time: time, headline: "つなぎ目を確かめよう",
        body: body == Self.joinBody
          ? "この前後で、採譜がうまくつながっていないかもしれません。録音を聴きながら TAB を見て、抜けた音やずれがあれば直しましょう。" : body,
        chord: chord)
    case Self.noteHeadline:
      return Tip(time: time, headline: "Astra の練習メモ", body: body, chord: chord)
    case Self.tabHeadline:
      return Tip(time: time, headline: "TAB に合わせて弾こう", body: body, chord: chord)
    default: return self
    }
  }
}
