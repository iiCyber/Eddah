import Foundation
import RealityKit
import Testing
import UIKit
@testable import Player3D

private let library = ExerciseLibrary(folder: URL(filePath: #filePath)
  .deletingLastPathComponent().appending(path: "../../Data3D").standardizedFileURL)

@Suite @MainActor struct PlaybackTests {
  /// Every exercise, in four parts.
  @Test(arguments: 0..<4)
  func playsEveryExerciseAndMistake(_ part: Int) async throws {
    let texture = try await TextureResource(contentsOf: library.skin(.male), options: .init(semantic: .color))
    let exercises = try library.exercises()
    #expect(exercises.count == 684)
    for exercise in stride(from: part, to: exercises.count, by: 4).map({ exercises[$0] }) {
      let assets = try library.assets(for: "\(exercise.id)-male")
      let clip = try ExerciseClip(assets.clip, rig: assets.rig, shading: texture)
      #expect(clip.depth.count == exercise.frames, "\(exercise.id)")
      #expect(clip.body.counts.count == exercise.muscles.count + 1, "\(exercise.id)")
      for mode in ["good"] + exercise.mistakes.map(\.id) {
        _ = clip.pose(Double(exercise.frames) / 2 + 0.5, weights: [mode: 1])
        #expect(clip.isIntact, "\(exercise.id) \(mode)")
      }
    }
  }

  @Test func refusesDamagedClips() {
    #expect(throws: (any Error).self) { try ExerciseAsset(clip: Data("TTF1 but not really a clip".utf8)) }
    #expect(throws: (any Error).self) { try ExerciseAsset(clip: Data()) }
  }

  @Test func halfSpeedTakesTwiceAsLong() {
    func seconds(speed: Double) -> Double {
      var frame = 0.0, ticks = 0
      while true {
        let next = ExercisePlayback.next(frame, elapsed: 1.0 / 30, rate: 30 * speed, count: 102)
        ticks += 1
        if next < frame || ticks > 1000 { return Double(ticks) / 30 }
        frame = next
      }
    }
    #expect(abs(seconds(speed: 1) - 3.4) < 0.1)
    #expect(abs(seconds(speed: 0.5) - 6.8) < 0.1)
  }

  @Test func drawsPosesBetweenFramesAndLoopsWithoutAJump() {
    let track = (0..<100).map { Float($0) / 100 }
    #expect(abs(ExerciseClip.depth(in: track, at: 10) - 0.10) < 1e-5)
    #expect(abs(ExerciseClip.depth(in: track, at: 10.5) - 0.105) < 1e-5)
    #expect(abs(ExerciseClip.depth(in: track, at: 99.5) - 0.995) < 1e-5)
  }
}
