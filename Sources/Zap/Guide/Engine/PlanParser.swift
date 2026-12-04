import Foundation

/// Decodes the JSON step plan returned by Gemini.
/// Tolerant of minor variations (markdown fences, missing `app`, string indices).
enum PlanParser {
    static func parsePlan(from data: Data, fallbackTask: String) throws -> GuidePlan {
        // Always parse by hand (no straight Codable decode), so every step gets the rules in stepFromDict.
        // The model may wrap JSON in markdown fences or return loosely typed values.
        guard let raw = String(data: data, encoding: .utf8) else {
            throw APIError.decodingError
        }
        let cleaned = stripMarkdownFences(raw)

        guard let cleanedData = cleaned.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: cleanedData) as? [String: Any] else {
            throw APIError.decodingError
        }

        let task = (object["task"] as? String) ?? fallbackTask
        let app = (object["app"] as? String) ?? (object["appName"] as? String) ?? "Unknown"

        let rawSteps = (object["steps"] as? [[String: Any]]) ?? []

        // The prompt asks for at most 15 steps; a longer plan is cut, not trusted.
        let steps: [Step] = Array(rawSteps.prefix(GuideConfig.maxPlanSteps).enumerated().compactMap { offset, dict in
            stepFromDict(dict, fallbackIndex: offset + 1)
        })

        guard !steps.isEmpty else { throw APIError.decodingError }
        let title = (object["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return GuidePlan(task: task, app: app, steps: steps, title: title?.isEmpty == false ? title : nil)
    }

    /// Builds a Step from a loosely-typed dictionary (shared by plan + replan).
    static func stepFromDict(_ dict: [String: Any], fallbackIndex: Int) -> Step? {
        let index = (dict["index"] as? Int)
            ?? (dict["stepNumber"] as? Int)
            ?? Int("\(dict["index"] ?? dict["stepNumber"] ?? "")")
            ?? fallbackIndex
        guard let instruction = dict["instruction"] as? String else { return nil }

        let findDescription = (dict["findDescription"] as? String)
            ?? (dict["elementDescription"] as? String)
            ?? instruction
        let targetLabel = (dict["targetLabel"] as? String) ?? ""
        let elementDescription = (dict["elementDescription"] as? String) ?? findDescription

        // A step that names its target ("Sai") points at it and has the click checked; only an
        // unnamed pick ("any photo") may advance on any click. An info "click Sai" becomes a click.
        let anyClick = (dict["advanceOnAnyClick"] as? Bool) ?? false
        let named = !targetLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let advanceOnAnyClick = anyClick && !named

        // action defaults to "click" unless specified.
        let actionRaw = (dict["action"] as? String)?.lowercased() ?? "click"
        let parsedAction = StepAction(rawValue: actionRaw) ?? .click
        let action: StepAction = anyClick && named && parsedAction == .info ? .click : parsedAction
        let key = dict["key"] as? String
        let region = ScreenRegion(lenient: dict["screenRegion"] as? String)
        let targetTypeRaw = (dict["targetType"] as? String)?.lowercased() ?? "text"
        let targetType = StepTargetType(rawValue: targetTypeRaw) ?? .text
        let controlKind = ((dict["controlKind"] as? String) ?? "").lowercased()
        let anchorText = (dict["anchorText"] as? String) ?? ""
        let anchorPosition = ((dict["anchorPosition"] as? String) ?? "").lowercased()
        let rawAutoAdvance = (dict["autoAdvanceSeconds"] as? Double)
            ?? (dict["autoAdvanceSeconds"] as? NSNumber)?.doubleValue ?? 0
        // Model-controlled: a huge value would trap the engine's UInt64 nanosecond conversion.
        let autoAdvanceSeconds = rawAutoAdvance.isNaN ? 0 : min(max(rawAutoAdvance, 0), 600)
        let silent = (dict["silent"] as? Bool) ?? false
        // Screen-reader name (aria-label / AXDescription) the planner provides for
        // icon targets, so the resolver can deep-search the AX tree for it directly.
        let accessibleName = (dict["accessibleName"] as? String)
            ?? (dict["ariaLabel"] as? String)
            ?? (dict["axName"] as? String) ?? ""
        // URL-gated navigation step: advance when the browser URL matches.
        let awaitURL = (dict["awaitURL"] as? String)
            ?? (dict["awaitUrl"] as? String)
            ?? (dict["waitForURL"] as? String) ?? ""

        return Step(
            index: index,
            instruction: instruction,
            findDescription: findDescription,
            targetLabel: targetLabel,
            elementDescription: elementDescription,
            action: action,
            key: key,
            screenRegion: region,
            targetType: targetType,
            controlKind: controlKind,
            anchorText: anchorText,
            anchorPosition: anchorPosition,
            autoAdvanceSeconds: autoAdvanceSeconds,
            silent: silent,
            advanceOnAnyClick: advanceOnAnyClick,
            accessibleName: accessibleName,
            awaitURL: awaitURL
        )
    }

    /// Parses a recovery response: a corrected label/instruction and/or a
    /// replan (new steps from the current point onward).
    static func parseRecover(from data: Data) -> RecoverResult {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return RecoverResult(visibleLabel: "", updatedInstruction: "", replan: false, steps: [], scrollDirection: "")
        }
        let visibleLabel = (object["visibleLabel"] as? String) ?? (object["targetLabel"] as? String) ?? ""
        let instruction = (object["instruction"] as? String) ?? ""
        let replan = (object["replan"] as? Bool) ?? false
        let scrollDirection = (object["scrollDirection"] as? String) ?? ""
        let rawSteps = (object["steps"] as? [[String: Any]]) ?? []
        let steps = rawSteps.prefix(GuideConfig.maxReplanSteps).enumerated().compactMap { offset, dict in
            stepFromDict(dict, fallbackIndex: offset + 1)
        }
        return RecoverResult(
            visibleLabel: visibleLabel,
            updatedInstruction: instruction,
            replan: replan && !steps.isEmpty,
            steps: steps,
            scrollDirection: ["up", "down", "left", "right"].contains(scrollDirection) ? scrollDirection : ""
        )
    }

    static func stripMarkdownFences(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.hasPrefix("```") {
            // Drop the opening fence (``` or ```json) and trailing fence.
            result = result.replacingOccurrences(of: "```json", with: "")
            result = result.replacingOccurrences(of: "```", with: "")
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
