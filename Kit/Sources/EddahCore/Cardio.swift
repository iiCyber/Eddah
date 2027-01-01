import Foundation

public enum CardioMachine: String, Codable, Sendable, CaseIterable, Identifiable {
  case treadmill, elliptical
  public var id: String { rawValue }
  /// One ID for each machine, whatever the program: distances are only compared on the same machine.
  public var exercise: String { self == .treadmill ? "treadmill-run" : "elliptical" }
}

public enum CardioLevel: String, Codable, Sendable, CaseIterable { case light, medium, strong }

/// What to set on the machine.
public struct CardioSetting: Hashable, Codable, Sendable {
  /// In km/h. nil on the elliptical.
  public var speed: Double?
  /// The incline of the treadmill, or the resistance of the elliptical.
  public var grade: Double
  public init(speed: Double? = nil, grade: Double) {
    self.speed = speed
    self.grade = grade
  }
}

/// The user says once what light, medium and strong are. docs/SPEC.md section 7.
public struct CardioLevels: Hashable, Codable, Sendable {
  public struct Three: Hashable, Codable, Sendable { public var light, medium, strong: CardioSetting }
  public var treadmill, elliptical: Three
  /// The machines the user has set. The others still have the suggested numbers.
  public var known: [CardioMachine] = []

  /// Only a place to start from.
  public static let suggested = CardioLevels(
    treadmill: Three(light: .init(speed: 5, grade: 1), medium: .init(speed: 6, grade: 2), strong: .init(speed: 8, grade: 2)),
    elliptical: Three(light: .init(grade: 4), medium: .init(grade: 7), strong: .init(grade: 11)))

  public subscript(machine: CardioMachine, level: CardioLevel) -> CardioSetting {
    get {
      let three = machine == .treadmill ? treadmill : elliptical
      return switch level { case .light: three.light; case .medium: three.medium; case .strong: three.strong }
    }
    set {
      var three = machine == .treadmill ? treadmill : elliptical
      switch level { case .light: three.light = newValue; case .medium: three.medium = newValue; case .strong: three.strong = newValue }
      if machine == .treadmill { treadmill = three } else { elliptical = three }
    }
  }
}

public struct CardioPhase: Hashable, Codable, Sendable {
  public var seconds: Int
  public var setting: CardioSetting
  /// nil in the climb, which has its own numbers.
  public var level: CardioLevel?
  public init(seconds: Int, setting: CardioSetting, level: CardioLevel? = nil) {
    self.seconds = seconds
    self.setting = setting
    self.level = level
  }
}

/// The raw values are those of content/plans.json.
public enum CardioProgram: String, Codable, Sendable, CaseIterable {
  case steady, intervals, climb, light = "cardio_light", free

  /// `minutes` is what the plan asks for; only the programs with one phase can change.
  public func phases(on machine: CardioMachine, levels: CardioLevels, minutes: Int? = nil) -> [CardioPhase] {
    func phase(_ level: CardioLevel, _ minutes: Int) -> CardioPhase {
      CardioPhase(seconds: minutes * 60, setting: levels[machine, level], level: level)
    }
    switch self {
    case .free: return []
    case .steady: return [phase(.medium, minutes ?? 45)]
    case .light: return [phase(.light, minutes ?? 15)]
    case .intervals: return [phase(.light, 5)] + (0..<8).flatMap { _ in [phase(.strong, 1), phase(.light, 2)] } + [phase(.light, 5)]
    case .climb:
      let grades: [Double] = machine == .treadmill ? [2, 4, 6, 8, 8, 6, 4, 2] : [4, 6, 8, 10, 10, 8, 6, 4]
      let speed = levels[machine, .light].speed
      return grades.map { CardioPhase(seconds: 180, setting: CardioSetting(speed: speed, grade: $0)) }
    }
  }
}

/// A session on a machine while it runs. It only keeps moments in time, so it is right after the app was closed.
public struct CardioRun: Hashable, Codable, Sendable {
  public let machine: CardioMachine
  public let program: CardioProgram
  /// Empty for a free session.
  public let phases: [CardioPhase]
  /// Seconds into the program and seconds of work, until `resumedAt`. They differ when a phase is skipped.
  private var position = 0.0, worked = 0.0
  /// nil while it is paused.
  public private(set) var resumedAt: Date?

  public init(machine: CardioMachine, program: CardioProgram, phases: [CardioPhase], at start: Date) {
    self.machine = machine
    self.program = program
    self.phases = phases
    resumedAt = start
  }

  public var total: Double { Double(phases.map(\.seconds).reduce(0, +)) }
  public var isFree: Bool { phases.isEmpty }
  public var isPaused: Bool { resumedAt == nil }

  /// What was added since `resumedAt`. Nothing is counted after the end of a program.
  private func added(_ now: Date) -> Double {
    let passed = max(0, resumedAt.map { now.timeIntervalSince($0) } ?? 0)
    return isFree ? passed : min(passed, max(0, total - position))
  }
  public func position(at now: Date) -> Double { position + added(now) }
  /// The time on the machine, without pauses and skipped parts.
  public func seconds(at now: Date) -> Double { worked + added(now) }
  public func isOver(at now: Date) -> Bool { !isFree && position(at: now) >= total - 0.001 }

  /// The phase of now and the seconds left in it. nil in a free session and at the end.
  public func current(at now: Date) -> (index: Int, left: Double)? {
    guard !isOver(at: now) else { return nil }
    var left = position(at: now)
    for (index, phase) in phases.enumerated() {
      if left < Double(phase.seconds) - 0.001 { return (index, Double(phase.seconds) - left) }
      left -= Double(phase.seconds)
    }
    return nil
  }

  private mutating func settle(_ now: Date) {
    let added = added(now)
    position += added
    worked += added
    if !isPaused { resumedAt = now }
  }
  public mutating func pause(at now: Date) { settle(now); resumedAt = nil }
  public mutating func resume(at now: Date) { if isPaused { resumedAt = now } }
  public mutating func skip(at now: Date) {
    guard let current = current(at: now) else { return }
    settle(now)
    position = Double(phases[...current.index].map(\.seconds).reduce(0, +))
  }

  /// When the next phases start, if nobody touches it. The last one is the end, with an index after the last phase.
  public func changes(after now: Date) -> [(index: Int, date: Date)] {
    guard !isPaused, let current = current(at: now) else { return [] }
    var date = now.addingTimeInterval(current.left), result = [(current.index + 1, date)]
    for index in (current.index + 1)..<max(phases.count, current.index + 1) {
      date.addTimeInterval(Double(phases[index].seconds))
      result.append((index + 1, date))
    }
    return result
  }

  /// The highest incline or resistance so far.
  public func peak(at now: Date) -> Double? {
    guard !isFree else { return nil }
    return phases[...(current(at: now)?.index ?? phases.count - 1)].map(\.setting.grade).max()
  }
}
