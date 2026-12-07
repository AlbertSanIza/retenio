struct CallWork {
    enum Status {
        case working, webSearch, openAIDocs, waitingForSpeech
    }

    private struct Delegation {
        var responseID: String?
        var tools: [String: Status] = [:]
    }

    private var delegations: [String: Delegation] = [:]
    private var isPaused = false

    var status: Status? {
        if delegations.values.contains(where: { $0.tools.values.contains(.webSearch) }) { return .webSearch }
        if delegations.values.contains(where: { $0.tools.values.contains(.openAIDocs) }) { return .openAIDocs }
        if !delegations.isEmpty { return .working }
        return isPaused ? .waitingForSpeech : nil
    }

    mutating func receive(_ event: VoiceSession.Event) {
        switch event.type {
        case "session.paused":
            isPaused = true
        case "session.resumed":
            isPaused = false
        case "session.delegation.created":
            guard let delegation = event.delegation, delegation.target == "responses" else { return }
            begin(delegation.id, responseID: delegation.response_id)
        case "response.event":
            guard let response = event.event else { return }
            let delegationID =
                event.delegation_id
                ?? response.response.flatMap { response in
                    delegations.first { $0.value.responseID == response.id }?.key
                }
            guard let delegationID else { return }
            receive(response, delegationID: delegationID)
        default:
            break
        }
    }

    private mutating func begin(_ delegationID: String, responseID: String?) {
        if delegations[delegationID] == nil { delegations[delegationID] = Delegation() }
        if let responseID { delegations[delegationID]?.responseID = responseID }
    }

    private mutating func receive(_ event: VoiceSession.Event.ResponseEvent, delegationID: String) {
        switch event.type {
        case "response.created", "response.queued", "response.in_progress":
            begin(delegationID, responseID: event.response?.id)
        case "response.completed", "response.failed", "response.incomplete", "error":
            delegations.removeValue(forKey: delegationID)
        case "response.web_search_call.in_progress", "response.web_search_call.searching":
            if let itemID = event.item_id { delegations[delegationID]?.tools[itemID] = .webSearch }
        case "response.mcp_call.in_progress":
            // The call backend configures OpenAI Docs as its only MCP server.
            if let itemID = event.item_id { delegations[delegationID]?.tools[itemID] = .openAIDocs }
        case "response.output_item.added":
            guard let item = event.item, item.status == "in_progress" || item.status == "searching" else { return }
            switch item.type {
            case "web_search_call":
                delegations[delegationID]?.tools[item.id] = .webSearch
            case "mcp_call" where item.server_label == "openai_docs":
                delegations[delegationID]?.tools[item.id] = .openAIDocs
            default:
                break
            }
        case "response.web_search_call.completed", "response.mcp_call.completed", "response.mcp_call.failed", "response.output_item.done":
            if let itemID = event.item_id ?? event.item?.id { delegations[delegationID]?.tools.removeValue(forKey: itemID) }
        default:
            break
        }
    }
}
