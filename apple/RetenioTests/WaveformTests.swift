import SwiftUI
import Testing

@testable import Retenio

@MainActor struct WaveformTests {
    @Test func connectingBlobSeparatesIntoFourCenteredDots() throws {
        let size = CGSize(width: 240, height: 140)
        var shape = CallShape(separation: 0, time: 0, breathAmount: 0, tint: .mint)
        let blob = shape.rectangles(in: size)
        #expect(blob.count == 4)
        #expect(try #require(blob.last).midX - #require(blob.first).midX == 18)
        shape.separation = 1
        let dots = shape.rectangles(in: size)
        #expect(dots.count == 4)
        #expect(dots.map(\.midX) == [45, 95, 145, 195])
        #expect(dots.allSatisfy { $0.width == 38 && $0.height == 38 && $0.midY == 70 })
    }

    @Test func speechMakesMovingDotsTallerWithoutChangingTheirCenters() {
        let size = CGSize(width: 240, height: 140)
        var shape = CallShape(separation: 1, time: 0, motionTime: 2, motionAmount: 1, tint: .mint)
        let quiet = shape.rectangles(in: size)
        shape.level = 0.75
        let speaking = shape.rectangles(in: size)
        for (resting, active) in zip(quiet, speaking) {
            #expect(active.height > resting.height)
            #expect(abs(active.midY - resting.midY) < 0.001)
        }
    }

    @Test func brightnessFadesAndChangesDirectionFromItsCurrentValue() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var envelope = CallDots.Envelope(initialValue: 0.5, attack: 0.07, release: 0.18)
        envelope.update(to: 1, at: start)
        #expect(envelope.value(at: start) == 0.5)
        let speech = start.addingTimeInterval(0.08)
        let brightness = envelope.value(at: speech)
        #expect(brightness > 0.5 && brightness < 1)
        envelope.update(to: 0.5, at: speech)
        #expect(envelope.value(at: speech) == brightness)
        let fading = envelope.value(at: speech.addingTimeInterval(0.08))
        #expect(fading > 0.5 && fading < brightness)
    }
}
