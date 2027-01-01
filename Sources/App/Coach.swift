import AudioToolbox
import AVFoundation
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
  /// Only loaded for cardio, because the voices of iOS take time.
  private lazy var speaker = Speaker()
  private let center = UNUserNotificationCenter.current()
  /// Fixed names, so those of an app that was closed are found too. A program has at most 18 phases.
  private let ids = (0..<32).map { "cardio-\($0)" }
  private var silence, chime: AVAudioPlayer?
  private var task: Task<Void, Never>?
  private var plan = 0

  init() {
    NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
      // After a phone call.
      guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue else { return }
      MainActor.assumeIsolated { if self?.task != nil { self?.stayAwake() } }
    }
  }

  /// Replaces what was planned before. `done` is called after the last one.
  func follow(_ calls: [Call], title: String, silent: Bool, done: @escaping () -> Void) {
    stop()
    guard !calls.isEmpty else { return }
    stayAwake()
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
      if plan == mine { rest() }
    }
  }

  func stop() {
    task?.cancel()
    task = nil
    rest()
    center.removePendingNotificationRequests(withIdentifiers: ids)
    center.removeDeliveredNotifications(withIdentifiers: ids)
  }

  /// A vibration, and the voice over the music.
  func say(_ text: String, silent: Bool) {
    AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    guard !silent else { return }
    setSession(ducks: true)
    if speaker.say(text, done: { [weak self] in self?.setSession(ducks: false) }) { return }
    // This phone has no Arabic voice.
    chime = Bundle.main.url(forResource: "rest-over", withExtension: "wav").flatMap { try? AVAudioPlayer(contentsOf: $0) }
    chime?.play()
    Task { try? await Task.sleep(for: .seconds(1.6)); setSession(ducks: false) }
  }

  private func setSession(ducks: Bool) {
    try? AVAudioSession.sharedInstance().setCategory(.playback, options: ducks ? [.mixWithOthers, .duckOthers] : [.mixWithOthers])
    if ducks { try? AVAudioSession.sharedInstance().setActive(true) }
  }

  private func stayAwake() {
    setSession(ducks: false)
    try? AVAudioSession.sharedInstance().setActive(true)
    if silence == nil {
      silence = try? AVAudioPlayer(data: Self.silentSound)
      silence?.numberOfLoops = -1
    }
    silence?.play()
  }
  private func rest() {
    plan += 1
    guard silence != nil else { return }
    silence?.stop()
    silence = nil
    if !speaker.isSpeaking { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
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

  /// One second of nothing: 8000 samples of 16 bits.
  private static let silentSound: Data = {
    func bytes<T: FixedWidthInteger>(_ value: T) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
    let size = 16000
    var data = Data("RIFF".utf8) + bytes(UInt32(36 + size)) + Data("WAVEfmt ".utf8)
    data += bytes(UInt32(16)) + bytes(UInt16(1)) + bytes(UInt16(1))
    data += bytes(UInt32(8000)) + bytes(UInt32(16000)) + bytes(UInt16(2)) + bytes(UInt16(16))
    data += Data("data".utf8) + bytes(UInt32(size)) + Data(count: size)
    return data
  }()
}

/// The Arabic voice of iOS.
@MainActor
private final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
  private let synthesizer = AVSpeechSynthesizer()
  private var done: (() -> Void)?
  /// The best one that is installed: the user can download better ones in the settings of iOS.
  private lazy var voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ar") }.max { $0.quality.rawValue < $1.quality.rawValue }
  var isSpeaking: Bool { synthesizer.isSpeaking }

  override init() {
    super.init()
    synthesizer.delegate = self
  }

  /// false when there is no Arabic voice.
  func say(_ text: String, done: @escaping () -> Void) -> Bool {
    guard let voice else { return false }
    synthesizer.stopSpeaking(at: .immediate)
    self.done = done
    let utterance = AVSpeechUtterance(string: text)
    utterance.voice = voice
    synthesizer.speak(utterance)
    return true
  }

  nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
    Task { @MainActor in
      guard !self.synthesizer.isSpeaking else { return }
      self.done?()
      self.done = nil
    }
  }
}
