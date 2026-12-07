import Foundation

/// A delegated hang-up stays provisional until the farewell has played.
struct VoiceHangup {
    struct Resolution {
        let callIDs: [String]
        let accepted: Bool
    }

    private struct Farewell {
        let requestedAt: ContinuousClock.Instant
        let delegationOffsetMS: Double
        var lastAudibleAt: ContinuousClock.Instant?
        var lastTranscriptAt: ContinuousClock.Instant?
    }

    private static let speechGapMS = 600.0
    private var offsets: [String: Double] = [:]
    private var calls: [String: [String]] = [:]
    private var seenCalls: Set<String> = []
    private var speechStartMS: Double?
    private var inputEndMS = 0.0
    private var outputEndMS = 0.0
    private var farewell: Farewell?

    mutating func receive(_ event: VoiceSession.Event, at now: ContinuousClock.Instant = .now) -> Resolution? {
        switch event.type {
        case "session.input_transcript.delta":
            if let start = event.start_ms, let text = event.delta, text.unicodeScalars.contains(where: CharacterSet.letters.contains) {
                // GPT-Live streams fragments of an utterance, including across a delegation's offset.
                if speechStartMS == nil || start - inputEndMS >= Self.speechGapMS {
                    speechStartMS = start
                    if let farewell, start >= farewell.delegationOffsetMS { cancel() }
                }
                inputEndMS = max(inputEndMS, event.end_ms ?? start)
            }
        case "session.output_transcript.delta":
            if let end = event.end_ms, end > outputEndMS, event.delta?.isEmpty == false {
                outputEndMS = end
                if let offset = farewell?.delegationOffsetMS, end > offset { farewell?.lastTranscriptAt = now }
            }
        case "session.delegation.created":
            if let delegation = event.delegation, delegation.target == "responses" {
                offsets[delegation.id] = event.offset_ms
            }
        case "response.event":
            if let response = event.event, let id = event.delegation_id {
                return receive(response, id: id, at: now)
            }
        default:
            break
        }
        return nil
    }

    private mutating func receive(_ response: VoiceSession.Event.ResponseEvent, id: String, at now: ContinuousClock.Instant) -> Resolution? {
        switch response.type {
        case "response.output_item.done":
            if let item = response.item, item.type == "function_call", item.name == "end_call",
                item.status != "incomplete", let callID = item.call_id, seenCalls.insert(callID).inserted
            {
                calls[id, default: []].append(callID)
            }
        case "response.completed", "response.failed", "response.incomplete", "error":
            let offset = offsets.removeValue(forKey: id)
            let callIDs = calls.removeValue(forKey: id)
            guard response.type == "response.completed", let callIDs else { return nil }
            // A delayed result can arrive after the caller has already moved on.
            guard let offset, (speechStartMS ?? -.infinity) < offset else {
                return Resolution(callIDs: callIDs, accepted: false)
            }
            if farewell == nil { farewell = Farewell(requestedAt: now, delegationOffsetMS: offset) }
            return Resolution(callIDs: callIDs, accepted: true)
        default:
            break
        }
        return nil
    }

    mutating func shouldEnd(isOutputAudible: Bool, at now: ContinuousClock.Instant = .now) -> Bool {
        guard var farewell else { return false }
        if isOutputAudible {
            farewell.lastAudibleAt = now
            self.farewell = farewell
            return false
        }
        // Assistant speech may pause while the tool result makes its way back to the voice model.
        let hasFarewellActivity = farewell.lastTranscriptAt != nil && farewell.lastAudibleAt != nil
        let lastActivity = max(farewell.lastAudibleAt ?? farewell.requestedAt, farewell.lastTranscriptAt ?? farewell.requestedAt)
        return farewell.requestedAt.duration(to: now) >= (hasFarewellActivity ? .milliseconds(2500) : .seconds(8))
            && lastActivity.duration(to: now) >= .milliseconds(1500)
    }

    mutating func cancel() { farewell = nil }
}
