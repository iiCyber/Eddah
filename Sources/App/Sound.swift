import AudioToolbox
import AVFoundation

/// Everything that makes a sound. iOS can take many seconds to load a voice or to answer about the sound of the phone,
/// so all of it happens on its own queue and the screen never waits for it. Everything below `queue` is only used there.
final class Sound: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
  static let shared = Sound()
  private let queue = DispatchQueue(label: "sound", qos: .userInitiated)

  private lazy var bell = Bundle.main.url(forResource: "rest-over", withExtension: "wav").flatMap { try? AVAudioPlayer(contentsOf: $0) }
  private lazy var synthesizer: AVSpeechSynthesizer = {
    let synthesizer = AVSpeechSynthesizer()
    synthesizer.delegate = self
    hasVoice = true
    return synthesizer
  }()
  /// The sound of a rest does not need to load it.
  private var hasVoice = false
  /// The best Arabic one that is installed: the user can download better ones in the settings of iOS.
  private lazy var voice = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix("ar") }.max { $0.quality.rawValue < $1.quality.rawValue }
  /// Plays during a cardio program: iOS only keeps an app running in the background while it plays something.
  private var silence: AVAudioPlayer?

  private override init() {
    super.init()
    NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: nil) { [weak self] note in
      // After a phone call.
      guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.ended.rawValue else { return }
      self?.queue.async { if self?.silence != nil { self?.activate(ducks: false); self?.silence?.play() } }
    }
  }

  /// The first use of a voice after the installation is slow.
  func prepare() { queue.async { _ = self.voice; _ = self.synthesizer } }

  func vibrate() { DispatchQueue.global(qos: .userInitiated).async { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) } }

  /// Over the music, and also with the silent switch on, because headphones would stay silent too.
  func ring() {
    queue.async { self.playBell() }
  }
  private func playBell() {
    activate(ducks: true)
    bell?.currentTime = 0
    bell?.play()
    queue.asyncAfter(deadline: .now() + 1.6) { self.settle() }
  }

  /// Says nothing when it would come too late.
  func say(_ text: String) {
    let asked = ContinuousClock.now
    queue.async {
      let voice = self.voice, synthesizer = self.synthesizer
      guard ContinuousClock.now - asked < .seconds(4) else { return }
      guard let voice else { return self.playBell() }
      self.activate(ducks: true)
      synthesizer.stopSpeaking(at: .immediate)
      let utterance = AVSpeechUtterance(string: text)
      utterance.voice = voice
      synthesizer.speak(utterance)
    }
  }
  func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { queue.async { self.settle() } }

  func stayAwake(_ on: Bool) {
    queue.async {
      if on {
        if self.silence == nil {
          self.silence = try? AVAudioPlayer(data: Self.silentSound)
          self.silence?.numberOfLoops = -1
          self.activate(ducks: false)
        }
        self.silence?.play()
      } else if self.silence != nil {
        self.silence?.stop()
        self.silence = nil
        self.settle()
      }
    }
  }

  private func activate(ducks: Bool) {
    try? AVAudioSession.sharedInstance().setCategory(.playback, options: ducks ? [.mixWithOthers, .duckOthers] : [.mixWithOthers])
    try? AVAudioSession.sharedInstance().setActive(true)
  }
  /// The music gets loud again.
  private func settle() {
    guard bell?.isPlaying != true, !(hasVoice && synthesizer.isSpeaking) else { return }
    if silence != nil { return activate(ducks: false) }
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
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
