import SwiftUI

struct LessonUsage: Codable, Equatable {
  var inputTokens = 0, outputTokens = 0, cached = 0, write30 = 0, write12 = 0
  var reasoning = 0, nanoUSD = 0, responses = 0
  var searches: Int?
  var partial = false

  var tokens: Int { inputTokens + outputTokens }
  var amount: String {
    if nanoUSD == 0 { return "$0.00" }
    if nanoUSD < 100_000 { return "<$0.0001" }
    return String(format: nanoUSD < 10_000_000 ? "$%.4f" : "$%.2f", Double(nanoUSD) / 1e9)
  }
  var summary: String {
    if partial && responses == 0 { return "Usage unavailable" }
    let cost = nanoUSD > 0 ? "≈" + amount : amount
    return (partial ? "Partial · " : "") + "\(tokens.formatted()) tokens · " + cost
  }
  mutating func add(_ more: LessonUsage) {
    inputTokens += more.inputTokens
    outputTokens += more.outputTokens
    cached += more.cached
    write30 += more.write30
    write12 += more.write12
    reasoning += more.reasoning
    nanoUSD += more.nanoUSD
    responses += more.responses
    searches = (searches ?? 0) + (more.searches ?? 0)
    partial = partial || more.partial
  }
}

extension Lesson {
  var recordedUsage: LessonUsage {
    if let usage { return usage }
    // Local chords, notes and tab imports never required an OpenAI request.
    let local =
      !detailed && !source.contains("Astra")
      && !tips.contains { $0.headline == Tip.noteHeadline }
      && ["Estimated chords", "Estimated notes", "Tab · estimated timing"].contains(mode)
    return LessonUsage(partial: !local)
  }
}

struct UsageBadge: View {
  let usage: LessonUsage
  @State private var show = false
  var body: some View {
    Button {
      show = true
    } label: {
      HStack(spacing: 5) {
        Image(systemName: "chart.bar")
        Text(usage.summary).monospacedDigit()
      }.font(.system(size: 12, weight: .medium)).foregroundStyle(Color.dim)
    }.buttonStyle(.plain).fixedSize().help("OpenAI token usage and estimated cost in US dollars")
      .popover(isPresented: $show) {
        VStack(alignment: .leading, spacing: 10) {
          Text("Lesson usage").font(.headline)
          if !usage.partial || usage.responses > 0 {
            row("Input tokens", usage.inputTokens)
            if usage.cached > 0 { row("Included cached reads", usage.cached) }
            if usage.write30 + usage.write12 > 0 {
              row("Included cache writes", usage.write30 + usage.write12)
            }
            row("Output tokens", usage.outputTokens)
            if usage.reasoning > 0 { row("Included reasoning tokens", usage.reasoning) }
            Divider()
            row("Total tokens", usage.tokens)
            row("Responses", usage.responses)
            if let n = usage.searches, n > 0 { row("Web searches", n) }
            HStack {
              Text("Estimated cost (USD)")
              Spacer()
              Text(usage.amount).monospacedDigit().bold().foregroundStyle(Color.gold)
            }
          }
          if usage.partial {
            Text(
              "Some token counts are missing. The app can only show costs for responses with usage data."
            ).foregroundStyle(Color.gold)
          }
          if usage.responses > 0 {
            Text(
              "The estimate uses OpenAI list prices for GPT-6.3 Astra on 12 December 2026. Your bill can differ."
            ).foregroundStyle(Color.dim)
          } else if !usage.partial {
            Text("This lesson used local analysis.").foregroundStyle(Color.dim)
          }
        }.font(.callout).fixedSize(horizontal: false, vertical: true).padding(18).frame(width: 310)
      }
  }
  private func row(_ title: String, _ count: Int) -> some View {
    HStack {
      Text(title)
      Spacer()
      Text(count.formatted()).monospacedDigit()
    }
  }
}
