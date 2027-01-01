import Foundation

public enum WeightUnit: String, Codable, Sendable, CaseIterable {
  case kg, lb
  public var kilograms: Double { self == .kg ? 1 : 0.45359237 }
}

/// A weight as it was entered. The unit is never thrown away.
public struct Weight: Hashable, Codable, Sendable {
  public var value: Double
  public var unit: WeightUnit
  public init(_ value: Double, _ unit: WeightUnit = .kg) {
    self.value = value
    self.unit = unit
  }
  public var kilograms: Double { value * unit.kilograms }
  public func converted(to unit: WeightUnit) -> Weight {
    unit == self.unit ? self : Weight(kilograms / unit.kilograms, unit)
  }
}

/// How the number on the screen relates to the equipment.
public enum LoadType: String, Codable, Sendable, CaseIterable {
  /// The weight of one dumbbell.
  case dumbbell
  /// The bar and its plates.
  case barbell
  /// Only the added plates, without the machine.
  case plates
  /// A stack with a pin, or a cable.
  case stack
  /// The machine lifts part of the body: more weight is easier.
  case assisted
  case bodyweight
  case cardio

  /// The first time, ask whether the machine shows kilograms or pounds.
  public var asksForUnit: Bool { self == .stack || self == .assisted }
}

/// The weights that exist. One step of `LoadProfile` is always one of these.
public enum WeightScale: Hashable, Codable, Sendable {
  case step(Double, from: Double)
  case list([Double])
}

public struct LoadProfile: Hashable, Codable, Sendable {
  public var type: LoadType
  public var unit: WeightUnit
  public var scale: WeightScale

  public init(type: LoadType, unit: WeightUnit = .kg, scale: WeightScale) {
    self.type = type
    self.unit = unit
    self.scale = scale
  }

  /// docs/SPEC.md section 5.1
  public static func standard(_ type: LoadType, unit: WeightUnit = .kg) -> LoadProfile {
    let pounds = unit == .lb
    let scale: WeightScale = switch type {
    case .dumbbell: pounds ? .step(5, from: 5) : .step(2.5, from: 2.5)
    case .barbell: pounds ? .step(10, from: 45) : .step(5, from: 20)
    case .plates, .bodyweight, .cardio: pounds ? .step(10, from: 0) : .step(5, from: 0)
    case .stack: pounds ? .step(10, from: 10) : .step(5, from: 5)
    case .assisted: pounds ? .step(10, from: 0) : .step(5, from: 0)
    }
    return LoadProfile(type: type, unit: unit, scale: scale)
  }

  // Sums like 2.5 * 7 are exact, but a converted pound is not.
  private static let tolerance = 1e-6

  /// The next weight above, or nil at the end of the machine.
  public func above(_ value: Double) -> Double? {
    switch scale {
    case .step(let step, let from):
      guard step > 0 else { return nil }
      if value < from - Self.tolerance { return from }
      return from + (((value - from) / step + Self.tolerance).rounded(.down) + 1) * step
    case .list(let values): return values.filter { $0 > value + Self.tolerance }.min()
    }
  }

  /// The next weight below, or nil at the lightest one.
  public func below(_ value: Double) -> Double? {
    switch scale {
    case .step(let step, let from):
      guard step > 0, value > from + Self.tolerance else { return nil }
      return from + (((value - from) / step - Self.tolerance).rounded(.up) - 1) * step
    case .list(let values): return values.filter { $0 < value - Self.tolerance }.max()
    }
  }

  /// The heaviest existing weight that is not above, or the lightest of all.
  public func roundedDown(_ value: Double) -> Double {
    if let next = above(value), let result = below(next) { return result }
    switch scale {
    case .step(_, let from): return max(from, value)
    case .list(let values): return values.filter { $0 <= value + Self.tolerance }.max() ?? values.min() ?? value
    }
  }

  private func roundedUp(_ value: Double) -> Double {
    let low = roundedDown(value)
    return low >= value - Self.tolerance ? low : above(value) ?? low
  }

  /// One step harder or easier. With `assisted` the numbers run the other way.
  public func harder(_ value: Double) -> Double? { type == .assisted ? below(value) : above(value) }
  public func easier(_ value: Double) -> Double? { type == .assisted ? above(value) : below(value) }

  /// `fraction` easier, on an existing weight, and never harder than asked.
  public func lightened(_ value: Double, by fraction: Double) -> Double {
    type == .assisted ? roundedUp(value * (1 + fraction)) : roundedDown(value * (1 - fraction))
  }

  /// In the unit of this profile, on an existing weight if the unit had to change.
  public func adopt(_ weight: Weight) -> Double {
    weight.unit == unit ? weight.value : roundedDown(weight.converted(to: unit).value)
  }
}
