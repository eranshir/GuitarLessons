import SwiftUI

struct HandGuide: View {
  @AppStorage(AdviceLanguage.key) private var language = AdviceLanguage.en
  @EnvironmentObject var st: Studio
  let score: PracticeScore
  let t: Double
  let chord: String
  @State private var details = false

  var body: some View {
    let d = score.lesson
    let index = d.index(t)
    let plan = score.hand
    let grip = plan.grips[index]
    let change = plan.nextShift[index]
    VStack(spacing: 3) {
      HStack(spacing: 8) {
        if !chord.isEmpty {
          SmallLabel("Shape").frame(width: 56, alignment: .leading)
          Text(chord).font(.system(size: 23, weight: .bold, design: .rounded))
            .foregroundStyle(Color.gold).lineLimit(1).minimumScaleFactor(0.65)
            .help(chord)
        }
        Spacer(minLength: 0)
        if !st.showFingers {
          Text(d.tuning.reversed().joined(separator: "  ")).font(
            .system(size: 12, design: .monospaced))
        }
        Picker("Show on fretboard", selection: $st.showFingers) {
          Text("Fingers").tag(true)
          Text("Frets").tag(false)
        }.labelsHidden().pickerStyle(.segmented).frame(width: 135)
          .help("Show finger numbers or fret numbers. Open Hand guide for the finger key.")
        Toggle(isOn: $st.showHeld) {
          HStack(spacing: 5) {
            Circle().fill(Color.held).frame(width: 10, height: 10)
            Text("Held frets")
          }
        }.toggleStyle(.checkbox).controlSize(.small)
          .help("Show likely finger positions between picks. The tab and sound stay the same.")
          .accessibilityLabel("Show held frets")
        Circle().fill(Color.gold).frame(width: 9, height: 9)
        Text("Now")
        Circle().stroke(Color.mint, lineWidth: 1.5).frame(width: 9, height: 9)
        Text("Next")
        Button {
          st.pause()
          details = true
        } label: {
          Label("Hand guide", systemImage: "hand.raised").foregroundStyle(Color.mint)
        }.buttonStyle(.plain).help("See the finger key, check the grip and adjust thumb use")
          .popover(isPresented: $details, arrowEdge: .top) {
            GripDetail(score: score).environmentObject(st)
          }
      }.font(.system(size: 12)).foregroundStyle(Color.dim).frame(height: 24)
      HStack(spacing: 10) {
        Neck(score: score, fingerMode: st.showFingers, t: t)
        if st.showFingers {
          Divider().padding(.vertical, 6)
          VStack(alignment: .leading, spacing: 6) {
            HStack {
              Text(grip.position == 0 ? "Free hand" : "Position \(grip.position)").foregroundStyle(
                Color.gold)
              if let j = change {
                Image(systemName: "arrow.right").font(.caption)
                Text("\(plan.grips[j].position)").foregroundStyle(Color.mint)
              }
            }.font(.system(size: 15, weight: .semibold, design: .rounded))
            Text(plan.cue(index, language: language.rawValue)).foregroundStyle(Color.ink)
              .font(.system(size: 13)).lineLimit(4).minimumScaleFactor(0.82)
              .frame(maxWidth: .infinity, alignment: .leading)
            if let j = change {
              Button {
                st.practiceShift(j)
              } label: {
                Label(
                  "Loop shift at " + clockText(st.stamp(d.events[j].time)), systemImage: "repeat")
              }.buttonStyle(.plain).foregroundStyle(Color.mint).font(
                .system(size: 12, weight: .semibold)
              )
              .help("Repeat the change at \(Int(st.slowRate * 100))% speed")
            }
          }.frame(width: 242, alignment: .leading).padding(.leading, 3)
        }
      }
    }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 3).plate()
  }
}

private struct GripDetail: View {
  @AppStorage(AdviceLanguage.key) private var language = AdviceLanguage.en
  @Environment(\.dismiss) var dismiss
  @EnvironmentObject var st: Studio
  let score: PracticeScore
  var body: some View {
    let d = score.lesson
    let i = d.index(st.scoreTime)
    let e = d.events[i]
    let g = score.hand.grips[i]
    let held = score.hand.heldFrets(i, at: st.scoreTime).filter { fret in
      !e.notes.contains { $0.string == fret.string }
    }
    VStack(alignment: .leading, spacing: 12) {
      Text("Suggested fingering").font(.title2.bold())
      HStack(spacing: 8) {
        ForEach([Finger.index, .middle, .ring, .little, .thumb], id: \.rawValue) { f in
          if f != .thumb || (st.allowThumb && d.tuning.count == 6) {
            HStack(spacing: 4) {
              Text(f.symbol).font(.system(size: 10, weight: .bold)).frame(width: 16, height: 16)
                .foregroundStyle(Color.bg).background(Color.gold, in: Circle())
              Text(f.name)
            }
          }
        }
      }.font(.system(size: 12))
      Text(
        "The highlighted area shows the hand position. Its first fret is the resting position for your index finger."
      ).foregroundStyle(Color.dim)
      Text(score.hand.cue(i, language: language.rawValue)).foregroundStyle(Color.gold).fixedSize(
        horizontal: false, vertical: true)
      Divider()
      HStack {
        SmallLabel("String").frame(width: 58, alignment: .leading)
        SmallLabel("Fret").frame(width: 52, alignment: .leading)
        SmallLabel("Finger")
      }
      ForEach(e.notes.indices, id: \.self) { j in
        let n = e.notes[j]
        let f = g.fingers[j]
        HStack {
          Text("\(n.string)   " + d.tuning[n.string - 1]).frame(width: 58, alignment: .leading)
          Text(f == .mute ? "×" : String(n.fret)).frame(width: 52, alignment: .leading)
          Text(f.symbol + "   " + f.name)
        }.monospacedDigit()
      }
      Divider()
      if !held.isEmpty {
        SmallLabel("Likely held between picks")
        ForEach(held, id: \.string) { fret in
          HStack {
            Text("\(fret.string)   " + d.tuning[fret.string - 1]).frame(
              width: 58, alignment: .leading)
            Text(String(fret.fret)).frame(width: 52, alignment: .leading)
            Text(fret.finger.symbol + "   " + fret.finger.name)
          }.foregroundStyle(Color.heldText).monospacedDigit()
        }
        Divider()
      }
      if d.tuning.count == 6 {
        Toggle("Allow the thumb on the low string", isOn: $st.allowThumb)
      }
      Text(
        "0 means open. × means muted. ? means the guide could not find a grip. Use a different fingering if it feels easier."
      ).font(.callout).foregroundStyle(Color.dim)
      HStack {
        Button("← Previous") { st.step(-1) }.disabled(i == 0)
        Button("Next →") { st.step(1) }.disabled(i + 1 == d.events.count)
        Spacer()
        Button("Done") { dismiss() }
      }
    }.padding(19).frame(width: 362).fixedSize(horizontal: false, vertical: true)
  }
}
