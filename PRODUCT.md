# Product

<!-- impeccable:product-schema 1 -->

## Platform

macos

Native macOS 14+ app (Swift, SwiftUI inside AppKit panels), not a website. Not one of the web/ios/android values: it follows macOS conventions (menu bar item, floating non-activating panels, global hotkeys, click-through overlays).

## Users

Anyone using a Mac who is stuck on something on their screen or does not know how to do something in an app. Not limited to students or to one subject: Zap is a universal screen-aware assistant. Users include people new to a Mac as well as experienced users in an unfamiliar app. Many speak Hindi, Kannada or other Indian languages alongside English.

## Product Purpose

Two jobs, one interface:
1. **Ask about my screen.** The user asks anything (typed or spoken) about what is on screen. Zap reads the screen, answers, and boxes the relevant text or control on the real screen when there is one.
2. **Guide me through a task.** The user says what they want to do in any app. Zap plans it, points at the next control on the real screen, notices the click, and moves to the next step, helping less each time the same task is repeated.

Success: the user gets unstuck without retyping, screenshotting or leaving the app they are in.

## Positioning

Zap works on the user's real screen, in any app, with no setup per app: answers point at the actual text or control, and guides advance on the user's own clicks. A guide backs off as the user learns a task (full steps, then a short cue, then try first), so the user ends up able to do it alone.

## Operating Context

- Summoned over whatever app the user is in; it must not steal focus from that app, because Zap reads it.
- Global hotkeys and the menu bar are the entry points; push-to-talk on the right ⌘ key.
- Guides run while the user works in the target app; progress shows on screen (overlay box/dot, spoken step).
- The user's own Gemini API key; screenshots and questions go to Google Gemini.

## Capabilities and Constraints

- Core (must stay first-class): Ask about my screen (Study tutor: highlight, answer or hint, follow-up chat) and Guide me through a task (guide engine in `Sources/Zap/Guide/`, ported from Waylo).
- Secondary (may be demoted or cut from the main interface): Live voice conversation, Capture context to clipboard, spaced revision log, chat history, multi-provider settings.
- Permissions needed: Screen Recording, Accessibility, Microphone (for speech).
- Esc stops a guide. Hotkeys are user-rebindable.
- Languages: replies follow the user's language; speech in Indian languages.

## Brand Commitments

- Name: **Zap**.
- App icon: **Night Fire** (`assets/brand/zap-app-icon.svg`): a chunky rounded bolt in cream, amber and Mars red on a plum surface.
- The **bolt** is the mark.

## Evidence on Hand

- Demo exercise: `demo/` (an off-by-one bug).
- No user testimonials, usage numbers or benchmarks exist; do not invent any.

## Product Principles

1. One way in: a single interface where the user says what they need; Zap decides whether it is a question or a task.
2. Point at the real screen: show where, on the user's own app, instead of describing it in a chat.
3. Never take over: Zap does not click for the user, and stays out of the way of the app being used.
4. Teach, then let go: each repeat gives less help until the user can do it alone.

## Accessibility & Inclusion

Users include people new to computers and speakers of Indian languages: plain words, spoken guidance, large readable targets, full keyboard control, and nothing that relies on colour alone.
