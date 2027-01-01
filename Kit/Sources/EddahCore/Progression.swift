import Foundation

/// What to lift next, and why. It is a proposal and is never stored as a lifted weight.
public struct Suggestion: Hashable, Sendable {
  /// nil: nothing is known yet, or the exercise has no added weight.
  public var weight: Weight?
  /// What to aim for.
  public var goal: Int
  /// The number already filled in.
  public var prefill: Int
  /// How many sets today.
  public var sets: Int
  public var reason: Reason
}

public enum Reason: Hashable, Sendable {
  case firstTime, firstTimeWithoutWeight
  case calibrationEasy, calibrationRight, calibrationHard
  case belowMinimum(Int)
  case reachedTop(Int)
  /// The next weight is a big jump, so first do this many.
  case bigJump(Int)
  case twoWeakSessions
  case oneMore, oneMoreRep
  case sameWeight
  case heaviest, lightest
  case holdLonger(Int)
  case lightWeek
  case comeback(percent: Int), comebackDone

  /// One sentence for the screen.
  public var text: String {
    switch self {
    case .firstTime: "أول مرة: ابدأ بوزن تحس إنه سهل."
    case .firstTimeWithoutWeight: "أول مرة: ابدأ بأقل المطلوب."
    case .calibrationEasy: "المجموعة كانت سهلة، فزدنا درجة."
    case .calibrationRight: "الوزن مناسب، كمّل عليه."
    case .calibrationHard: "المجموعة كانت صعبة، فنزّلنا درجة."
    case .belowMinimum(let min): "ما وصلت \(min)، فنزّلنا درجة."
    case .reachedTop(let max): "وصلت \(max) في كل المجموعات، فزدنا درجة."
    case .bigJump(let goal): "الوزن الجاي قفزة كبيرة، وصّل كل المجموعات \(goal) أول."
    case .twoWeakSessions: "جلستين ورا بعض تحت المطلوب، فنزّلنا درجة."
    case .oneMore: "نفس الوزن، وحاول تزيد عدّة."
    case .oneMoreRep: "حاول تزيد عدّة عن آخر مرة."
    case .sameWeight: "نفس وزن المجموعة السابقة."
    case .heaviest: "هذا آخر وزن في الجهاز، زد العدات."
    case .lightest: "هذا أقل وزن موجود، قلل العدات لو احتجت."
    case .holdLonger(let goal): "الهدف \(goal) ثانية في كل المجموعات."
    case .lightWeek: "أسبوع خفيف: نفس الوزن ونص المجموعات."
    case .comeback(let percent): "راجع بعد انقطاع، فخففنا \(percent)%."
    case .comebackDone: "رجعنا لوزنك قبل الانقطاع."
    }
  }
}

/// Everything the rules need to know about one exercise today. docs/SPEC.md section 5.
public struct ExerciseContext: Sendable {
  public var profile: LoadProfile
  public var target: SetTarget
  /// Oldest first, without the session of today.
  public var history: [PastSession]
  public var isCalibrated: Bool
  public var today: Today

  public enum Today: Hashable, Sendable {
    case normal, lightWeek
    case comeback(Comeback.Relief)
  }

  public init(profile: LoadProfile, target: SetTarget, history: [PastSession] = [],
              isCalibrated: Bool = false, today: Today = .normal) {
    self.profile = profile
    self.target = target
    self.history = history
    self.isCalibrated = isCalibrated
    self.today = today
  }

  /// How many sets today.
  public var plannedSets: Int {
    switch today {
    case .normal: target.sets
    case .lightWeek: (target.sets + 1) / 2
    case .comeback(let relief): max(1, target.sets - relief.fewerSets)
    }
  }

  private var calibrates: Bool {
    if case .comeback(let relief) = today, relief.calibrates { return true }
    return !isCalibrated
  }
  private var past: [PastSession] { history.filter { !$0.working.isEmpty } }
  /// Light weeks and comebacks say nothing about progress.
  private var normal: [PastSession] { past.filter { $0.mode == .normal } }

  // MARK: The first set

  public func firstSet() -> Suggestion {
    guard let last = normal.last ?? past.last else {
      let weightless = target.unit == .seconds || profile.type == .bodyweight
      return Suggestion(weight: nil, goal: target.min, prefill: target.min, sets: plannedSets,
                        reason: weightless ? .firstTimeWithoutWeight : .firstTime)
    }
    if target.unit == .seconds { return holdLonger(last, set: 0) }
    guard let base = base(of: last) else { return oneMoreRep(last, set: 0) }

    // A comeback that did not go well, even with less weight.
    var struggled: Double?
    if let latest = past.last, latest.mode == .comeback, let set = latest.working.last, set.amount < target.min || set.feel == .hard {
      struggled = set.weight.map(profile.adopt)
    }

    switch today {
    case .lightWeek: return same(base, last, .lightWeek)
    case .comeback(let relief):
      var weight = profile.lightened(base, by: relief.fraction)
      if let struggled { weight = profile.type == .assisted ? max(weight, struggled) : min(weight, struggled) }
      var result = same(weight, last, .comeback(percent: Int((relief.fraction * 100).rounded())))
      result.goal = target.min
      result.prefill = target.min
      return result
    case .normal: break
    }

    if let latest = past.last, latest.mode == .comeback {
      if let struggled { return same(struggled, latest, .oneMore) }
      if latest != last { return same(base, last, .comebackDone) }
    }
    if !isCalibrated, let set = last.working.last, let weight = set.weight { return calibrated(after: set, weight: profile.adopt(weight)) }
    return betweenSessions(last, base: base)
  }

  /// Section 5.3, between two sessions.
  private func betweenSessions(_ last: PastSession, base: Double) -> Suggestion {
    let working = last.working
    func reached(_ amount: Int) -> Bool { working.count >= last.plannedSets && working.allSatisfy { $0.amount >= amount } }

    if reached(target.max), working.last?.feel != .hard {
      guard let next = profile.harder(base) else { return same(base, last, .heaviest, limit: .max) }
      // Less help is not comparable with the weight that is lifted.
      let big = profile.type != .assisted && next - base > base * 0.10 + 1e-9
      if big && !reached(target.max + 2) { return same(base, last, .bigJump(target.max + 2), limit: target.max + 2) }
      return fresh(next, .reachedTop(big ? target.max + 2 : target.max))
    }
    func weak(_ session: PastSession) -> Bool { session.working.filter { $0.amount < target.min }.count >= 2 }
    if normal.count >= 2, normal.suffix(2).allSatisfy(weak) {
      guard let next = profile.easier(base) else { return same(base, last, .lightest) }
      return fresh(next, .twoWeakSessions)
    }
    return same(base, last, .oneMore)
  }

  /// The weight a session was about: the one of most sets that were not below the minimum.
  private func base(of session: PastSession) -> Double? {
    func values(_ sets: [LoggedSet]) -> [Double] { sets.compactMap { $0.weight.map(profile.adopt) } }
    let good = values(session.working.filter { $0.amount >= target.min })
    let weights = good.isEmpty ? values(session.working) : good
    let counts = Dictionary(grouping: weights) { $0 }.mapValues(\.count)
    guard let most = counts.values.max() else { return nil }
    let candidates = counts.filter { $0.value == most }.keys
    return profile.type == .assisted ? candidates.min() : candidates.max()
  }

  // MARK: The next set

  /// After every set, and again when a set was changed or deleted. `done` are the sets of today.
  public func nextSet(after done: [LoggedSet]) -> Suggestion {
    let working = done.filter { !$0.isWarmup }
    guard let set = working.last else { return firstSet() }
    let index = working.count
    let last = normal.last
    if target.unit == .seconds {
      return last.map { holdLonger($0, set: index) } ?? holdLonger(PastSession(date: .distantPast, plannedSets: plannedSets, sets: working), set: index)
    }
    guard let weight = set.weight.map(profile.adopt) else {
      if let last { return oneMoreRep(last, set: index) }
      return Suggestion(weight: nil, goal: set.amount, prefill: max(1, set.amount), sets: plannedSets, reason: .oneMoreRep)
    }
    if calibrates { return calibrated(after: set, weight: weight) }
    if set.amount < target.min {
      guard let lower = profile.easier(weight) else { return after(set, weight, .lightest) }
      return fresh(lower, .belowMinimum(target.min))
    }
    return after(set, weight, .sameWeight)
  }

  /// The table in section 5.2. Too few reps count more than the button.
  private func calibrated(after set: LoggedSet, weight: Double) -> Suggestion {
    let weak = set.amount < target.min
    if weak || set.feel == .hard {
      guard let lower = profile.easier(weight) else { return after(set, weight, .lightest) }
      return fresh(lower, weak ? .belowMinimum(target.min) : .calibrationHard)
    }
    if set.feel == .easy {
      guard let higher = profile.harder(weight) else { return after(set, weight, .heaviest) }
      return fresh(higher, .calibrationEasy)
    }
    return after(set, weight, .calibrationRight)
  }

  // MARK: Building suggestions

  private func fresh(_ value: Double, _ reason: Reason) -> Suggestion {
    Suggestion(weight: Weight(value, profile.unit), goal: target.min, prefill: target.min, sets: plannedSets, reason: reason)
  }

  private func after(_ set: LoggedSet, _ value: Double, _ reason: Reason) -> Suggestion {
    let amount = min(max(set.amount, target.min), max(target.max, set.amount))
    return Suggestion(weight: Weight(value, profile.unit), goal: amount, prefill: amount, sets: plannedSets, reason: reason)
  }

  /// The same weight and one more than last time, up to `limit`.
  private func same(_ value: Double, _ last: PastSession, _ reason: Reason, limit: Int? = nil) -> Suggestion {
    let amount = last.working.first?.amount ?? target.min
    let goal = max(target.min, min(limit ?? target.max, amount + 1))
    return Suggestion(weight: Weight(value, profile.unit), goal: goal, prefill: max(target.min, amount), sets: plannedSets, reason: reason)
  }

  private func amount(_ last: PastSession, set index: Int) -> Int {
    last.working.isEmpty ? target.min : last.working[min(index, last.working.count - 1)].amount
  }

  private func oneMoreRep(_ last: PastSession, set index: Int) -> Suggestion {
    let amount = amount(last, set: index)
    return Suggestion(weight: nil, goal: max(target.min, amount + 1), prefill: max(target.min, amount), sets: plannedSets, reason: .oneMoreRep)
  }

  /// Five seconds more once every set reached the top, up to 90.
  private func holdLonger(_ last: PastSession, set index: Int) -> Suggestion {
    let shortest = last.working.map(\.amount).min() ?? 0
    var goal = target.max
    if last.working.count >= last.plannedSets, shortest >= target.max {
      goal = max(target.max, min(90, target.max + ((shortest - target.max) / 5 + 1) * 5))
    }
    return Suggestion(weight: last.working.last?.weight, goal: goal, prefill: max(target.min, amount(last, set: index)),
                      sets: plannedSets, reason: .holdLonger(goal))
  }

  // MARK: Warm-up and calibration

  /// Half of the weight for ten, before the first exercise of the day. nil when that weight does not exist.
  public func warmup(for weight: Weight) -> LoggedSet? {
    guard profile.type != .assisted, profile.type != .bodyweight else { return nil }
    let value = profile.adopt(weight), half = profile.roundedDown(value / 2)
    guard half > 0, half < value else { return nil }
    return LoggedSet(Weight(half, profile.unit), 10, nil, isWarmup: true)
  }

  /// Two training weeks: two sessions, or four for an exercise that comes twice a week.
  public static func calibrationSessions(perWeek: Int) -> Int { 2 * max(1, perWeek) }
}
