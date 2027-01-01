import AVFoundation
import UIKit
import UserNotifications

/// Tells that a rest or a warm-up move is over: a sound and a vibration, or a notification when the phone is locked.
@MainActor
final class Bell {
  static let shared = Bell()
  private static let sound = "rest-over.wav"
  private var player: AVAudioPlayer?
  private let center = UNUserNotificationCenter.current()
  private let id = "rest"
  /// A newer rest must not be replaced by an older one that was still waiting for the permission.
  private var latest = 0

  func tap() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }

  /// Over the music, and also with the silent switch on, because headphones would stay silent too.
  func ring() {
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    guard let url = Bundle.main.url(forResource: Self.sound, withExtension: nil) else { return }
    try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers, .duckOthers])
    try? AVAudioSession.sharedInstance().setActive(true)
    player = try? AVAudioPlayer(contentsOf: url)
    player?.play()
    Task {
      try? await Task.sleep(for: .seconds(1.6))
      // The music gets loud again.
      if player?.isPlaying != true { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
    }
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
