<div align="center">

# ⚡ Zap

### Stop typing. Show AI what you mean.

**A screen-aware assistant that lives in your Mac's notch. Ask about anything on your screen, or say what you want to do, and Zap points at the exact spot.**

[![Platform: macOS 14+](https://img.shields.io/badge/macOS-14%2B-1a0810?style=flat-square&labelColor=ff5b3d)](#setup)
[![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-1a0810?style=flat-square&labelColor=c965ff)](#technologies)
[![AI: Gemini](https://img.shields.io/badge/AI-Gemini-1a0810?style=flat-square&labelColor=ffa45e)](#privacy)

[**How it works**](#what-zap-does) · [**Ways in**](#ways-in) · [**Setup**](#setup) · [**Privacy**](#privacy) · [**Project structure**](#project-structure)

</div>

**Team Snack Overflow** · Code Rush 24-hour hackathon, IGNITRON 2K26, GM University · Domain: AI for Education & Smart Learning

> Status: hackathon build, in development. Full end-to-end testing across many apps is still pending.

---

## Why Zap

Most AI help dies because you are **retyping what is already on your screen**, and then reading a chat that describes a button you still cannot find. Zap removes both steps:

> **Press ⌘⇧Space or hold the right ⌘ key → ask or say what you need → Zap answers and rings the exact spot on your real screen, or walks you through the task one click at a time.**

अपनी भाषा में बोलो — Zap आपकी स्क्रीन पढ़ लेगा। *(Speak in your own language; Zap reads your screen.)*

---

## What Zap does
Zap has one field, in a panel that drops from the notch. You type or say one line. Zap decides locally whether it is a question or a task; an unclear line is treated as a question.

### Ask about your screen
1. Zap takes a screenshot and reads the text and controls on screen.
2. Google Gemini answers. For a how-to or a factual question it answers directly. For an exercise or a mistake it gives a hint, not the answer.
3. Zap rings the relevant text on your real screen. If it is not confident, it says there is nothing to point at instead of guessing.
4. Follow-ups, typed or spoken, continue the same thread.

### Learn a task
1. Zap plans the task against what is on screen. A plan it has learned before is reused without a new AI call.
2. It rings the control to use next, shows the step beside it and says it aloud.
3. It moves on when you click that control. Zap never clicks for you.
4. Targets come from the app's accessibility tree and on-device OCR first. Gemini's box is used only above a confidence floor; otherwise Zap highlights the area and describes where to look.
5. If a control cannot be found, Zap asks Gemini to relabel or replan from a fresh screenshot.

While a guide runs, the notch shows "Step N of M".

**It helps less as you learn a task:**
- runs 1–2: full spoken steps and the ring;
- runs 3–4: a short cue;
- run 5 on: you try first, and Zap points only if you wait.

Turn this off with **Help less as I learn** in Settings → Overlay.

### History
History lists the questions you asked and the tasks Zap walked you through, newest first. Open an answer again, or rerun a task.

## Ways in
- Click the notch (on a Mac without one, the top-centre strip of the screen).
- Click the bolt in the menu bar: Open Zap, History, Settings, Quit.
- Click Zap in the Dock.
- Use a hotkey. Defaults, all rebindable in Settings → Hotkeys:

| Action | Default |
|---|---|
| Open Zap | ⌘⇧Space |
| Show or Hide Zap | ⌘⇧; |
| Speak to Zap | ⌘⇧L |
| Next Guide Step (opens Zap when no guide runs) | ⌘⇧G |
| Open History | ⌘⇧Y |

Fixed keys:
- Hold the right ⌘ key (or ⌃⌥⌘V) and speak a question or a task. During a guide, speech is taken as a correction.
- Esc stops a running guide.
- ⌃⌥⌘N after clicking away from the ring: confirms that click as the right target and moves on. Without such a click, Zap looks for the target again.

## Settings
- **AI Provider**: choose a provider and store its key and model. Cards exist for OpenAI, Anthropic, Google Gemini, Groq, Ollama and a custom local server.
- **Overlay**: speak answers and steps aloud, show the step beside the ring, help less as I learn.
- **History**: reopen, delete or clear saved questions and tasks.
- **Hotkeys**: rebind each action.
- **Privacy**: what Zap sends and where.

Note: answers and guides currently call **Google Gemini only**, with the Gemini key from this tab. Keys saved for other providers are stored but not used yet.

## Requirements
- macOS 14 or later
- Xcode or the Swift toolchain (Swift 5.10 or later)
- A Google Gemini API key
- Permissions: Screen Recording and Accessibility; Microphone and Speech Recognition to speak to Zap

## Setup
```bash
./scripts/setup-signing.sh   # once: a local signing identity, so macOS keeps permissions across rebuilds
./scripts/build-app.sh       # debug build; pass "release" for a release build
open build/Zap.app
```
1. Open Settings from the menu bar bolt, go to **AI Provider**, pick Google Gemini and paste your key.
2. Grant Screen Recording and Accessibility when asked. If one is missing, the panel shows an **Allow** button that walks you through it.
3. Grant Microphone and Speech Recognition if you want to speak.

Run the unit tests with:
```bash
swift test
```

## Privacy
- When you ask or start a guide, a screenshot, the text and controls on screen, and your words go to Google Gemini with your own key. Google's privacy policy applies.
- Speech is turned into text by Apple Speech, which may use Apple's servers.
- History stays on this Mac in `~/Library/Application Support/ZapStudy/`.
- What the guide learns (plans, labels, clicks, icons, recent sessions) stays on this Mac in `~/Library/Application Support/ZapGuide/`. Run counts are kept in the app's preferences.
- Zap never sends a password manager's or Keychain Access's screen to a cloud model; a local model (Ollama, Custom) still works there.
- Cost and accuracy log: each model call (job, model, token counts, time) and each guided step's outcome go to `~/Library/Logs/Zap/events.jsonl` on this Mac. No screen text. `python3 scripts/zap_report.py` reads it.
- Eval harvest is off unless you turn it on (`defaults write com.zap.app zap.eval.harvest -bool YES`). Then the screenshot of each step you finish is saved with where the target was, in `~/Library/Application Support/ZapEval/fixtures/`, for `EvalTests`. Delete the folder to remove them.
- API key: debug builds (the default) store it **unencrypted** in a private file, `~/Library/Application Support/ZapDevKeys/keys.json` (owner-only permissions). Release builds store it in the Keychain.
- Zap runs no server of its own and has no analytics.

## Project structure
```
Sources/Zap/
  App/              entry point, app delegate, menu bar bolt, settings window
  Notch/            the notch pill and panel; routes a line to Answer or Guide
  Answer/           questions about the screen: capture, Gemini tutor, ring, history
  Guide/            on-screen guide engine (from Waylo)
    Engine/         guide state machine, plan parsing, run counts and back-off
    Planning/       Gemini planner, recovery and grounding; on-device memory
    Targeting/      finds the control: accessibility tree, OCR, vision, learned picks
    Overlay/        the ring, banner and step label drawn over the screen
    Voice/          push-to-talk, spoken steps, languages
    Onboarding/     permission walkthrough
  Platform/         settings store, hotkeys, key tap, key storage, OCR, permissions
  Settings/         the Settings window and its tabs
  Theme/            colours and shared components
  Resources/        entitlements and app icon
Tests/ZapTests/     unit tests: answers, guide, hotkeys, notch rendering
scripts/            build, signing, icon and DMG packaging scripts
site/               the Zap website (site/downloads/Zap.dmg comes from scripts/package-dmg.sh)
assets/             brand artwork
```

## Carried over vs built at Code Rush
- **Carried over from our earlier ZAP macOS app:** the app base: screen capture, settings and theme. It arrived in commit `ac5d0f2`.
- **Carried over from our earlier Waylo project** ([waylo-1/waylo-agent-client](https://github.com/waylo-1/waylo-agent-client), macOS client): the on-screen guide engine in `Sources/Zap/Guide/` (planning, the accessibility, OCR and vision target finder, click detection, the overlay and voice), and the notch panel window it came with.
- **Built at Code Rush:**
  - the answer flow (`Answer/`);
  - the single notch interface (`Notch/`): one field for questions and tasks;
  - Waylo's backend replaced by direct Gemini calls with Waylo's prompts (`Guide/Planning/`), and its memories kept on this Mac;
  - guidance that backs off as you learn a task (`Guide/Engine/LearnerProgress.swift`);
  - History of questions and tasks;
  - the wiring: menu bar, Dock, hotkeys, push-to-talk and settings;
  - the tests.

## Technologies
Swift, SwiftUI, AppKit, ScreenCaptureKit, Vision, Accessibility API, Speech, AVFoundation; Gemini, Claude, OpenAI, Groq and Ollama APIs. The notch runs on [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) (MIT), the one third-party Swift package.

Pick the AI provider in Settings → AI Provider. Every call goes to the provider you picked, with your own key; Ollama and local servers need none. Models as of December 2026, in one place: `Sources/Zap/Platform/ModelClient.swift`.

| Provider | Answers, plans, finds controls | Fast pick between look-alikes | Boxes |
|---|---|---|---|
| Google Gemini (default) | `gemini-4-hydrogen`, then `gemini-3.5-flash-lite` (recovery: `gemini-3.8-flash`) | `gemini-3.5-flash-lite` | 0–1000 grid |
| Anthropic | `claude-opus-5-5`, then `claude-sonnet-5-5` | `claude-haiku-5-5` | pixels |
| OpenAI | `gpt-6.1-terra`, then `gpt-6-luna` | `gpt-6-luna` | 0–1000 grid |
| Groq | `qwen/qwen3.8-27b` | same | 0–1000 grid |
| Ollama, on this Mac | `qwen3.5:9b` (16 GB Mac) or `qwen3.8:27b` (32 GB+) | same | 0–1000 grid |
| Any OpenAI-compatible server | the model you name | same | 0–1000 grid |

Every listed model reads images, because Zap works from screenshots (checked on each provider's model page, December 2026). Gemini 4 Neon and Carbon are in the Settings menu too. A model you type or choose goes first, with the provider's own chain behind it; a local Ollama model that can't read images is refused with a message instead of answering blind.

## Team
- Yash Saraogi ([@chxmq](https://github.com/chxmq))
- Tallam Sri Sai Subramanyam ([@tallamSai](https://github.com/tallamSai))
