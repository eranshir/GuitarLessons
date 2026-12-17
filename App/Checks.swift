import AVFoundation
import Combine
import SwiftUI

// Developer smoke test. Mute only this test player's output.
@MainActor func runChecks(_ st: Studio) {
  Task {
    func check(_ ok: Bool, _ label: String) {
      print(ok ? "PASS" : "FAIL", label)
      if !ok { exit(1) }
    }
    func delay(_ ms: UInt64) async { try? await Task.sleep(nanoseconds: ms * 1_000_000) }
    let peak = try? TabAudio().renderCheck()
    check((peak ?? 0) > 0.001, "Guitar bank renders a note")
    st.player.isMuted = true
    guard let d = st.lesson, d.sections.count > 1, d.duration > 8 else {
      print("Need a test lesson with sections")
      exit(2)
    }
    await delay(650)
    check(st.player.currentItem?.status == .readyToPlay, "Player ready")
    st.select(1)
    for _ in 0..<40 {
      if abs(st.player.currentTime().seconds - st.a) < 0.05 { break }
      await delay(50)
    }
    check(abs(st.player.currentTime().seconds - st.a) < 0.05, "Seek to section")
    st.step(1)
    await delay(220)
    check(st.time > st.a && abs(st.player.currentTime().seconds - st.time) < 0.05, "Next note")
    if let change = st.current?.hand.nextShift.compactMap({ $0 }).first {
      st.practiceShift(change)
      await delay(350)
      let target = st.stamp(d.events[change].time)
      check(
        st.a < target && st.b > target && st.speed == 0.6 && st.loop && st.playing,
        "Loop the next hand shift")
      st.pause()
      st.toggleLoop()
    }
    st.select(0)
    st.seek(2)
    st.setA()
    st.seek(2.6)
    st.setB()
    st.setSpeed(0.6)
    await delay(250)
    st.toggle()
    await delay(480)
    check(st.playing && st.time > 2.07 && st.time < 2.52, "Time-stretched playback")
    await delay(850)
    check(st.time >= 1.98 && st.time < 2.55 && st.loop && st.playing, "Loop returns to A")
    st.pause()
    st.toggleLoop()
    // Expect every refresh up to 80 Hz, and every second one on faster displays.
    let screen = Double(NSScreen.main?.maximumFramesPerSecond ?? 60)
    let refresh = screen / (screen / 80).rounded(.up)
    for speed in [1, st.slowRate] {
      st.seek(2)
      st.setSpeed(speed)
      await delay(250)
      var positions = [Double]()
      let watch = st.$time.sink { positions.append($0) }
      st.toggle()
      await delay(400)
      positions.removeAll()
      let busy = clock()
      await delay(2000)
      let load = Double(clock() - busy) / Double(CLOCKS_PER_SEC) / 2
      watch.cancel()
      st.pause()
      let steps = zip(positions, positions.dropFirst()).map { $1 - $0 }
      print(
        String(
          format: "Speed %.0f%%: tab updates %.1f/s, steps %.1f–%.1f ms, CPU %.0f%%",
          speed * 100, Double(positions.count) / 2, (steps.min() ?? 0) * 1000,
          (steps.max() ?? 0) * 1000, load * 100))
      check(
        steps.allSatisfy { $0 >= 0 } && Double(positions.count) / 2 > refresh * 0.9,
        "Tab follows the display refresh")
    }
    st.setSpeed(1)
    if let window = NSApp.windows.first(where: { $0.title == "Guitar Lessons" }) {
      st.seek(2)
      await delay(250)
      st.toggle()
      window.orderOut(nil)
      await delay(400)
      var positions = [Double]()
      let watch = st.$time.sink { positions.append($0) }
      await delay(1000)
      watch.cancel()
      let behind = abs(st.player.currentTime().seconds - st.time)
      st.pause()
      window.makeKeyAndOrderFront(nil)
      print("Hidden window: \(positions.count) updates, \(Int(behind * 1000)) ms behind")
      check(positions.count > 30 && behind < 0.1, "Clock runs while the window is hidden")
    }
    // Stop the player a second before the lesson ends.
    st.seek(d.duration - 1.35)
    st.player.currentItem?.forwardPlaybackEndTime = CMTime(
      seconds: d.duration - 1, preferredTimescale: 600)
    await delay(250)
    st.toggle()
    await delay(1200)
    var redraws = 0
    let still = st.$time.dropFirst().sink { _ in redraws += 1 }
    await delay(500)
    still.cancel()
    st.pause()
    st.player.currentItem?.forwardPlaybackEndTime = .invalid
    check(redraws < 3, "No redraws after a short recording stops")
    st.seek(4)
    check(st.savePoint(at: 3.5), "Insert sync point")
    check(abs(st.stamp(3.5) - 4) < 0.001 && abs(st.scoreTime - 3.5) < 0.001, "Two-way timing")
    check(!st.savePoint(at: 6), "Reject crossing points")
    st.resetPoints()
    st.adjust(0.4)
    check(abs(st.scoreTime - 3.6) < 0.001, "Delay control")
    st.adjust(0)
    st.seek(d.duration - 0.35)
    st.setSpeed(1)
    await delay(220)
    st.toggle()
    await delay(950)
    check(!st.playing, "End of recording")
    st.select(0)
    st.pause()
    // Let SwiftUI redraw both outgoing and incoming views. The last event
    // in the long score cannot index the shorter score's grip array.
    let study = FirstLight.lesson
    st.open(study)
    st.seek(study.events.last!.time)
    await delay(180)
    guard let outgoing = st.current else { exit(1) }
    var chord = study.events[0]
    chord.notes.append(study.events[1].notes[0])
    let short = study.revision([chord], usage: LessonUsage())
    st.open(short)
    st.seek(0)
    await delay(180)
    check(
      st.current?.hand.grips.first?.fingers.count == 2
        && st.current?.hand.grips.count == 1
        && outgoing.hand.grips.count == study.events.count
        && !outgoing.hand.cue(study.events.count - 1).isEmpty,
      "Switch from a long lesson to a single chord")
    st.open(study)
    await delay(180)
    check(st.current?.hand.grips.first?.fingers.count == 1, "Restore single-note fingering")
    st.open(d)
    await delay(180)
    check(st.current?.hand.grips.count == d.events.count, "Restore the recording and its grips")
    print("Playback checks complete")
    exit(0)
  }
}
