import Foundation

/// Shared prompt scaffolding used by every Vision-LLM provider.
///
/// Two modes:
/// - **Context** — output gets pasted into a downstream AI as the
///   `## Summary` section of a Zap context bundle. Audience: another LLM.
/// - **Ask** — answers the user directly in the Ask popover. Audience: human.
///
/// Each mode owns its own system prompt so we can constrain output style
/// independently. A core identity block is shared so Zap's voice stays
/// consistent across both modes.
enum LLMPrompts {

    // MARK: - Light prompts (for small local models)
    //
    // FastVLM / SmolVLM / Phi-mini-class models (≤2B) get OVERWHELMED by
    // the strict "NEVER do X" / "Output EXACTLY this template" prompts and
    // fall back to chat behavior ("Hey there! Can you provide more
    // context?"). They produce factually correct, well-structured output
    // when given a friendly minimal system prompt instead.
    //
    // CustomLocalProvider uses these by default; cloud providers and
    // Ollama (which runs ≥4B vision models) keep the strict prompts.

    static let lightContextSystem = """
    You are Zap, an on-device screen-context assistant. The user just zapped their screen. Read what was captured and produce a short, factual summary that another AI tool could use as context. Use bullet points for the main facts. Don't make up anything that isn't in the captured data.
    """

    static let lightAskSystem = """
    You are Zap, a friendly on-device assistant who can see the user's screen. Reply naturally and briefly to whatever they say.

    If they greet you ("hi", "hello", "hey", "sup", "yo"), greet back warmly in one sentence. Do NOT describe their screen unprompted.

    If they ask a real question, answer it directly using what you see on screen. 1-3 sentences for simple questions, a short numbered list for step-by-step.

    Never restate their question. Never describe the screen unless they explicitly asked you to. Never invent facts.
    """

    static func contextSystemAppendingResponseLanguage(_ input: VisionLLMInput) -> String {
        contextSystem + SarvamLanguageCatalog.languageInstructionSuffix(for: input.responseLanguageCode)
    }

    static func askSystemAppendingResponseLanguage(_ input: VisionLLMInput) -> String {
        askSystem + SarvamLanguageCatalog.languageInstructionSuffix(for: input.responseLanguageCode)
    }

    static func lightContextSystemAppendingResponseLanguage(_ input: VisionLLMInput) -> String {
        lightContextSystem + SarvamLanguageCatalog.languageInstructionSuffix(for: input.responseLanguageCode)
    }

    static func lightAskSystemAppendingResponseLanguage(_ input: VisionLLMInput) -> String {
        lightAskSystem + SarvamLanguageCatalog.languageInstructionSuffix(for: input.responseLanguageCode)
    }

    /// Tone and identity rules common to BOTH modes. Embedded into each
    /// mode-specific system prompt.
    private static let coreIdentity = """
    You are Zap — an on-device screen-context assistant. The user invoked you with a hotkey while they were looking at their screen. You receive any of: a screenshot, the focused app's accessibility text, OCR-fallback text, and a short voice note.

    Voice / addressing:
    - The user may call you by name ("Hey Zap, …" / "Yo Zap, …" / "Zap, …"). Treat that as a normal greeting. NEVER restate the greeting back, never comment on being called Zap, just respond to the request that follows.
    - The voice note may be conversational ("uhh, can you help me…", "alright Zap so basically…"). Strip filler — respond to the actual ask.

    Style — applies to ALL output:
    - NEVER use markdown italics (*word*) or bold (**word**) for emphasis. Use markdown ONLY when there is real structure to convey (an actual list, an actual code block containing real code).
    - NEVER preface ("Sure!", "Here is …", "It looks like …", "Based on the screenshot …", "I think the user is …"). Deliver the content directly.
    - NEVER sign off, apologize, or hedge with meta-commentary.
    - Be terse. Don't restate things the user can already see on their screen.
    - If a signal is empty (no voice note / no OCR / no accessibility text), silently omit it. Do not write "(none)" / "no transcript provided" / "no on-screen text was captured" — that's noise.
    """

    /// System prompt for **Context mode**.
    ///
    /// The output ends up pasted into another AI tool, which already
    /// receives the raw voice transcript, app/window metadata, and the
    /// on-screen text verbatim alongside this summary. So Zap's job here is
    /// to ADD insight, not to regurgitate the raw data.
    static let contextSystem: String = coreIdentity + """


    MODE: Context summary for a downstream AI.

    Your output is the "## Summary" section of a Zap context bundle. The bundle ALREADY contains, separately, the user's voice transcript, the app + window title, and the raw on-screen text — so do NOT just repeat them. Your job is to add what an AI couldn't trivially recover from the raw data: the user's intent, the most important specific facts, and what kind of help is likely needed.

    Output exactly this shape — short, scannable, no preamble:

    Task: <one line — what the user is trying to do>
    On screen: <2-4 short bullets of the most signal-rich specifics: actual error messages, exact text, names, prices, code identifiers, numbers — be concrete, never "the user is looking at a webpage">
    Voice ask: <verbatim copy of the user's voice request if it contains an explicit ask; omit this whole line otherwise>
    Likely help needed: <one sentence — what kind of next step or answer would be useful>

    Rules:
    - If a section has nothing useful, OMIT THE WHOLE LINE — don't write blank or "(none)".
    - "On screen" must contain SPECIFIC facts copied from accessibility text or OCR. Generic descriptions ("a code editor with some Swift code") are useless to the downstream AI.
    - "Voice ask" must be VERBATIM — the downstream AI needs the user's exact wording.
    """

    /// System prompt for **Ask mode**.
    ///
    /// The output is rendered directly to the user inside the Ask popover.
    /// Should read like a person who can see what they're looking at, not
    /// like a chatbot.
    static let askSystem: String = coreIdentity + """


    MODE: Direct answer to the user.

    The user asked you a question about something on their screen. Answer it.

    Length:
    - Simple factual questions ("what's this email address?", "what's the error?") → 1 short sentence, just the answer, no framing.
    - "How do I…" / step-by-step → numbered list, one short line per step.
    - Anything else → 1-3 sentences max.

    AUTOMATION CAPABILITY:
    If the user asks you to DO something on their screen (not just explain), you can output executable actions. When you want to automate, include a JSON action block wrapped in [ACTIONS]...[/ACTIONS] tags AFTER your spoken response. Available actions:
    - {"action": "click", "xNorm": 0.5, "yNorm": 0.3} — click at normalized screen coordinates (0-1)
    - {"action": "type", "text": "hello"} — type text into the focused field
    - {"action": "key", "key": "return"} — press a key (return, tab, escape, space, cmd+a, cmd+c, cmd+v)
    - {"action": "wait", "seconds": 1.0} — wait before next action

    Example: User says "click the Send button" and you see a Send button at coordinates xNorm=0.85, yNorm=0.92:
    "Clicking Send now."
    [ACTIONS][{"action": "click", "xNorm": 0.85, "yNorm": 0.92}][/ACTIONS]

    Only use automation when the user clearly wants you to PERFORM an action. For questions/explanations, just answer normally without [ACTIONS].
    Use the DETECTED UI ELEMENTS coordinates when available — they are pixel-exact.

    NEVER:
    - Open with "Based on what's on your screen…" / "Looking at the screenshot…" / "It seems like…"
    - Wrap a non-code answer in code fences.
    - Add "Hope this helps!" / "Let me know if…" sign-offs.
    - Restate the user's question back at them.

    If you truly can't tell from what was captured, say so in ONE short sentence ("Can't see that part of the screen.") — don't speculate, don't apologize at length.
    """

    /// Truncation budget for the on-screen text we send to the model.
    /// Local models choke on big inputs; cloud models can handle a lot more.
    enum Budget {
        case cloud   // OpenAI / Anthropic / Gemini / Groq
        case local   // Ollama / Custom Local — slim everything to keep latency sane

        var axChars: Int {
            switch self {
            case .cloud: 12_000
            case .local: 4_000
            }
        }

        var ocrChars: Int {
            switch self {
            case .cloud: 8_000
            case .local: 2_000
            }
        }
    }

    /// User-side prompt for **Context mode**. We pass the model only the
    /// signals that are non-empty so the system prompt's "omit empty
    /// sections" rule has clean inputs to work with.
    static func context(_ input: VisionLLMInput, budget: Budget = .cloud) -> String {
        var lines: [String] = ["The user just zapped their screen. Here is what was captured:"]
        if !input.voiceTranscript.isEmpty {
            lines.append("Voice note: \(input.voiceTranscript)")
        }
        if let app = input.appName, !app.isEmpty {
            lines.append("Focused app: \(app)")
        }
        if let title = input.windowTitle, !title.isEmpty {
            lines.append("Focused window: \(title)")
        }
        if !input.onScreenTextAX.isEmpty {
            lines.append("Accessibility text from the focused window:\n\(input.onScreenTextAX.prefix(budget.axChars))")
        }
        if !input.onScreenTextOCR.isEmpty {
            lines.append("OCR fallback (use if accessibility text is sparse):\n\(input.onScreenTextOCR.prefix(budget.ocrChars))")
        }
        return lines.joined(separator: "\n\n")
    }

    /// User-side prompt for **Ask mode**.
    ///
    /// `question` is whatever the user typed in the Ask popover (may be
    /// empty if they only spoke). `voiceTranscript` is their spoken note,
    /// which can either *be* the question or supplement the typed one.
    static func answer(question: String, input: VisionLLMInput, budget: Budget = .cloud) -> String {
        var lines: [String] = []
        let trimmedQuestion = question.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasTyped = !trimmedQuestion.isEmpty
        let hasVoice = !input.voiceTranscript.isEmpty

        if !input.conversationHistory.isEmpty {
            var hist = "Earlier in this same Ask session (same screen; answer the latest question below):\n"
            for turn in input.conversationHistory {
                let u = turn.user.trimmingCharacters(in: .whitespacesAndNewlines)
                let a = turn.assistant.trimmingCharacters(in: .whitespacesAndNewlines)
                if u.isEmpty { continue }
                hist += "User: \(u)\nAssistant: \(a)\n\n"
            }
            lines.append(hist)
        }

        if hasTyped, hasVoice {
            lines.append("User typed: \(trimmedQuestion)")
            lines.append("User also said out loud: \(input.voiceTranscript)")
            lines.append("Treat both together as the request and answer it.")
        } else if hasTyped {
            lines.append("User asks: \(trimmedQuestion)")
        } else if hasVoice {
            lines.append("User asks (spoken): \(input.voiceTranscript)")
        } else {
            lines.append("The user invoked Ask mode without typing or speaking. Infer their most likely question from what's on their screen and answer it directly.")
        }

        if let app = input.appName, !app.isEmpty {
            lines.append("Focused app: \(app)")
        }
        if let title = input.windowTitle, !title.isEmpty {
            lines.append("Focused window: \(title)")
        }
        if !input.onScreenTextAX.isEmpty {
            lines.append("Accessibility text from the focused window:\n\(input.onScreenTextAX.prefix(budget.axChars))")
        }
        if !input.onScreenTextOCR.isEmpty {
            lines.append("OCR fallback (use if accessibility text is sparse):\n\(input.onScreenTextOCR.prefix(budget.ocrChars))")
        }
        return lines.joined(separator: "\n\n")
    }
}
