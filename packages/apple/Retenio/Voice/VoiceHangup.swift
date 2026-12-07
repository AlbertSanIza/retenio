import Foundation

/// A completed end_call request closes the call after playback falls quiet.
struct VoiceHangup {
    private struct TranscriptProgress {
        let endMS: Double
        let receivedAt: ContinuousClock.Instant
    }

    private struct PendingHangup {
        let requestedAt: ContinuousClock.Instant
        let after: TranscriptProgress
    }

    private var playbackBoundaries: [String: TranscriptProgress] = [:]
    private var calls: [String: [String]] = [:]
    private var seenCalls: Set<String> = []
    private var latestInput: TranscriptProgress?
    private var latestOutput: TranscriptProgress?
    private var lastAudibleAt: ContinuousClock.Instant?
    private var pending: PendingHangup?

    mutating func receive(_ event: VoiceSession.Event, at now: ContinuousClock.Instant = .now) -> [String]? {
        switch event.type {
        case "session.input_transcript.delta", "session.output_transcript.delta":
            guard let end = event.end_ms, event.delta?.isEmpty == false else { break }
            if event.type == "session.input_transcript.delta" {
                if end > (latestInput?.endMS ?? -.infinity) { latestInput = TranscriptProgress(endMS: end, receivedAt: now) }
            } else if end > (latestOutput?.endMS ?? -.infinity) {
                latestOutput = TranscriptProgress(endMS: end, receivedAt: now)
            }
        case "session.delegation.created":
            if let delegation = event.delegation, delegation.target == "responses", let offset = event.offset_ms {
                // The farewell can play before the delegation. Exclude playback from before the caller's turn.
                playbackBoundaries[delegation.id] =
                    latestInput.flatMap { $0.endMS <= offset ? $0 : nil }
                    ?? TranscriptProgress(endMS: offset, receivedAt: now)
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

    private mutating func receive(_ response: VoiceSession.Event.ResponseEvent, id: String, at now: ContinuousClock.Instant) -> [String]? {
        switch response.type {
        case "response.output_item.done":
            if let item = response.item, item.type == "function_call", item.name == "end_call",
                item.status != "incomplete", let callID = item.call_id, seenCalls.insert(callID).inserted
            {
                calls[id, default: []].append(callID)
            }
        case "response.completed", "response.failed", "response.incomplete", "error":
            let boundary = playbackBoundaries.removeValue(forKey: id)
            let callIDs = calls.removeValue(forKey: id)
            guard response.type == "response.completed", let callIDs else { return nil }
            if pending == nil {
                let after = boundary ?? TranscriptProgress(endMS: latestOutput?.endMS ?? 0, receivedAt: now)
                pending = PendingHangup(requestedAt: now, after: after)
            }
            return callIDs
        default:
            break
        }
        return nil
    }

    mutating func shouldEnd(isOutputAudible: Bool, at now: ContinuousClock.Instant = .now) -> Bool {
        if isOutputAudible { lastAudibleAt = now }
        guard let pending, !isOutputAudible else { return false }
        let transcriptAt = latestOutput.flatMap { $0.endMS > pending.after.endMS ? $0.receivedAt : nil }
        let audioAt = lastAudibleAt.flatMap { $0 >= pending.after.receivedAt ? $0 : nil }
        if let transcriptAt, let audioAt {
            return max(transcriptAt, audioAt).duration(to: now) >= .milliseconds(1500)
        }
        let lastActivity = max(transcriptAt ?? pending.requestedAt, audioAt ?? pending.requestedAt)
        return pending.requestedAt.duration(to: now) >= .seconds(8) && lastActivity.duration(to: now) >= .milliseconds(1500)
    }

    mutating func cancel() { pending = nil }
}
