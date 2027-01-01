import UIKit
import UserNotifications

/// Tells that a rest or a warm-up move is over: a sound and a vibration, or a notification when the phone is locked.
@MainActor
final class Bell {
  static let shared = Bell()
  private static let sound = "rest-over.wav"
  private let center = UNUserNotificationCenter.current()
  private let id = "rest"
  /// A newer rest must not be replaced by an older one that was still waiting for the permission.
  private var latest = 0

  func tap() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }

  func ring() {
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    Sound.shared.ring()
  }

  /// Asks for the permission the first time. iOS shows it only while the app is not on the screen.
  func schedule(after seconds: TimeInterval, text: String) {
    latest += 1
    let number = latest, end = Date().addingTimeInterval(seconds)
    Task {
      guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true, number == latest else { return }
      let content = UNMutableNotificationContent()
      content.title = "انتهت الراحة"
      content.body = text
      content.sound = UNNotificationSound(named: UNNotificationSoundName(Self.sound))
      content.interruptionLevel = .active
      let left = end.timeIntervalSinceNow
      guard left > 0.5 else { return }
      try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: left, repeats: false)))
    }
  }

  func cancel() {
    latest += 1
    center.removePendingNotificationRequests(withIdentifiers: [id])
    center.removeDeliveredNotifications(withIdentifiers: [id])
  }
}
