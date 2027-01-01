import Foundation
import UserNotifications

/// Says in Arabic when the next phase of a cardio program starts, also while the phone is locked.
///
/// iOS only keeps an app running in the background while it plays sound, so a silent sound plays during the program.
/// Every call is also planned as a notification two seconds later. It is taken back when the voice was in time, so it
/// only shows up when iOS stopped the app.
@MainActor
final class Coach {
  struct Call {
    /// Seconds from now.
    let after: TimeInterval
    let text: String
  }

  static let shared = Coach()
  private let sound = Sound.shared
  private let center = UNUserNotificationCenter.current()
  /// Fixed names, so those of an app that was closed are found too. A program has at most 18 phases.
  private let ids = (0..<32).map { "cardio-\($0)" }
  private var task: Task<Void, Never>?
  private var plan = 0

  /// Replaces what was planned before. `done` is called after the last one.
  func follow(_ calls: [Call], title: String, silent: Bool, done: @escaping () -> Void) {
    stop()
    guard !calls.isEmpty else { return }
    sound.stayAwake(true)
    let start = ContinuousClock.now
    notify(calls, title: title, from: Date())
    task = Task {
      for (i, call) in calls.enumerated() {
        let moment = start + .seconds(call.after)
        try? await Task.sleep(until: moment, clock: .continuous)
        guard !Task.isCancelled else { return }
        // Too late when iOS had stopped the app. Then the notification did it.
        if ContinuousClock.now - moment < .seconds(2) {
          center.removePendingNotificationRequests(withIdentifiers: [ids[i]])
          say(call.text, silent: silent)
        }
      }
      task = nil
      done()
      // The last words still need the sound.
      let mine = plan
      try? await Task.sleep(for: .seconds(8))
      if plan == mine { sound.stayAwake(false) }
    }
  }

  func stop() {
    task?.cancel()
    task = nil
    plan += 1
    sound.stayAwake(false)
    center.removePendingNotificationRequests(withIdentifiers: ids)
    center.removeDeliveredNotifications(withIdentifiers: ids)
  }

  /// A vibration, and the voice over the music.
  func say(_ text: String, silent: Bool) {
    sound.vibrate()
    if !silent { sound.say(text) }
  }

  private func notify(_ calls: [Call], title: String, from start: Date) {
    let mine = plan
    Task {
      guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
      for (id, call) in zip(ids, calls) {
        let left = start.addingTimeInterval(call.after + 2).timeIntervalSinceNow
        // Stopped or planned again in the meantime.
        guard plan == mine else { return }
        guard left > 2.5 else { continue }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = call.text
        content.sound = UNNotificationSound(named: UNNotificationSoundName("rest-over.wav"))
        try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
        if plan != mine { center.removePendingNotificationRequests(withIdentifiers: [id]) }
      }
    }
  }
}
