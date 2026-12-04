<div align="center">

# ⚡ Zap

### Stop typing. Show AI what you mean.

**A screen-aware assistant that lives in your Mac's notch. Ask about anything on your screen, or say what you want to do, and Zap points at the exact spot.**

[![macOS 14+ · Apple silicon](https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20silicon-1a0810?style=flat-square&labelColor=ff5b3d)](#requirements)
[![Swift 6](https://img.shields.io/badge/Swift-6-1a0810?style=flat-square&labelColor=c965ff)](#build-from-source)
[![AI: your choice](https://img.shields.io/badge/AI-your%20choice-1a0810?style=flat-square&labelColor=ffa45e)](#ai-providers-and-local-models)

[**How it works**](#what-zap-does) · [**Install**](#install) · [**Hotkeys**](#ways-in) · [**Privacy**](PRIVACY.md) · [**Build**](#build-from-source)

</div>

**Team Snack Overflow** · Code Rush 24-hour hackathon, IGNITRON 2K26, GM University · Domain: AI for Education & Smart Learning

> Status: 1.0.0, not released yet. Apple has not notarized Zap yet, so the first launch takes one extra step (see [Install](#install)).

---

## Why Zap

Most AI help dies because you are **retyping what is already on your screen**, and then reading a chat that describes a button you still cannot find. Zap removes both steps:

> **Press ⌃⌥⌘Space or hold the right ⌘ key → ask or say what you need → Zap answers and rings the exact spot on your real screen, or walks you through the task one click at a time.**

अपनी भाषा में बोलो — Zap आपकी स्क्रीन पढ़ लेगा। *(Speak in your own language; Zap reads your screen.)*

---

## What Zap does
Zap has one field, in a panel that drops from the notch. You type or say one line. Zap decides on your Mac whether it is a question or a task; an unclear line is treated as a question.

Every question and task goes to the AI provider you pick in Settings: Google Gemini, Anthropic Claude, OpenAI, Groq, or a model running on your Mac. Zap never clicks for you.

### Ask about your screen
1. Zap takes a screenshot and reads the text and controls on screen.
2. Your AI provider answers. A how-to or a factual question gets a direct answer. An exercise or a mistake gets a hint, not the answer.
3. Zap rings the relevant text on your real screen. If it is not confident, it says there is nothing to point at instead of guessing.
4. Follow-ups, typed or spoken, continue the same thread.

### Learn a task
1. Zap plans the task against what is on screen. A plan it has learned before is reused without a new AI call. A vague request gets one question first ("Which app?").
2. It rings the control to use next, shows the step beside it and says it aloud.
3. It moves on when you click that control.
4. Targets come from the app's accessibility tree and on-device text recognition first. The model's box is used only above a confidence floor; otherwise Zap highlights the area and describes where to look.
5. If a control cannot be found, Zap asks the model to relabel or replan from a fresh screenshot. It stops asking after 2 tries on one step, or 20 calls for one task, and hands over to you.

While a guide runs, the notch shows "Step N of M".

**It helps less as you learn a task:**
- runs 1–2: full spoken steps and the ring;
- runs 3–4: a short cue;
- run 5 on: you try first, and Zap points only if you wait.

Turn this off with **Help less as I learn** in Settings → Overlay.

### History
History lists the questions you asked and the tasks Zap walked you through, newest first. It keeps each task's steps and how the last run went, and each question's follow-up conversation. Open an answer again, or rerun a task. It keeps the newest 500.

## Requirements
- A Mac with Apple silicon (M1 or later). Zap is built for arm64 only.
- macOS 14 Sonoma or later.
- One of:
  - an API key for Google Gemini, Anthropic, OpenAI or Groq; or
  - a local model: [Ollama](https://ollama.com/download) with a vision model, or any OpenAI-compatible server.

## Install
1. Download `Zap.dmg`, open it, and drag **Zap** into **Applications**.
2. Open Zap. Apple has not notarized Zap yet, so macOS blocks the first launch. Close the warning; don't move Zap to the Trash.
3. Open **System Settings → Privacy & Security** and scroll down to Security. Next to the line saying Zap was blocked, click **Open Anyway**, confirm with your password, and open Zap. macOS asks only once.
4. Allow the permissions Zap asks for:

   | Permission | Why |
   |---|---|
   | Screen Recording | to take the screenshot it reads and sends with your question |
   | Accessibility | to read the controls on screen, to see your clicks, and for the hotkeys |
   | Microphone | to hear you when you speak (optional) |
   | Speech Recognition | to turn what you say into text (optional) |

   If Screen Recording or Accessibility is missing, the panel shows an **Allow** button that walks you through it.

5. Open Settings from the bolt in the menu bar, go to **AI Provider**, pick a provider and paste your key. For a local model, pick Ollama or Custom instead; they need no key.
6. Press ⌃⌥⌘Space and try "make a new folder on the Desktop".

Updates: when a build has an update feed, **Check for Updates…** in the menu bar bolt installs new versions (Sparkle). Otherwise it is greyed out; download the new DMG instead.

## Ways in
- Click the notch (on a Mac without one, the top-centre strip of the screen).
- Click the bolt in the menu bar: Open Zap, History, Settings, Check for Updates, Quit.
- Click Zap in the Dock.
- Use a hotkey. Defaults, all rebindable in Settings → Hotkeys:

| Action | Default |
|---|---|
| Open Zap | ⌃⌥⌘Space |
| Show or Hide Zap | ⌃⌥⌘; |
| Speak to Zap | ⌃⌥⌘L |
| Next Guide Step (opens Zap when no guide runs) | ⌃⌥⌘G |
| Open History | ⌃⌥⌘Y |

Fixed keys:
- Hold the right ⌘ key (or ⌃⌥⌘V) and speak a question or a task. During a guide, speech is taken as a correction.
- Esc stops a running guide, or cancels planning before it starts.
- ⌃⌥⌘N, "found it / look again": after you click away from the ring, it confirms that click as the right target and moves on. Without such a click, Zap looks for the target again.

A rebound hotkey needs ⌘ or ⌃. ⌃⌥⌘V and ⌃⌥⌘N are reserved. Hotkeys moved from ⇧⌘ to ⌃⌥⌘ in 1.0.0, so custom hotkeys from earlier builds reset once.

## Settings
- **AI Provider**: pick a provider, store its key and choose a model.
- **Overlay**: speak answers and steps aloud; language (English, Hindi beta, Punjabi beta); voice (Apple, or Kokoro); show the step beside the ring; help less as I learn; open Zap at login.
- **History**: reopen, delete or clear saved questions and tasks.
- **Hotkeys**: rebind each action.
- **Privacy**: what Zap sends and where, **Show logs in Finder**, and the version.

Hindi and Punjabi are beta: steps from the AI follow your language, but some of Zap's own phrases are still in English. If macOS has no speech model for the language, listening stays in English.

The Kokoro voice sounds more natural. It downloads once (about 95 MB) from Hugging Face into `~/.cache/fluidaudio`, runs on your Mac, and reads English only.

## AI providers and local models
Every call goes to the provider you picked, with your own key. Ollama and local servers need none. All models are in one place: `Sources/Zap/Platform/ModelClient.swift`.

| Provider | Answers, plans, finds controls | Fast pick between look-alikes | Boxes |
|---|---|---|---|
| Google Gemini (default) | `gemini-4-hydrogen`, then `gemini-3.5-flash-lite` (recovery: `gemini-3.8-flash`) | `gemini-3.5-flash-lite` | 0–1000 grid |
| Anthropic | `claude-opus-5-5`, then `claude-sonnet-5-5` | `claude-haiku-5-5` | pixels |
| OpenAI | `gpt-6.1-terra`, then `gpt-6-luna` | `gpt-6-luna` | 0–1000 grid |
| Groq | `qwen/qwen3.8-27b` | same | 0–1000 grid |
| Ollama, on this Mac | `qwen3.5:9b` (16 GB Mac) or `qwen3.8:27b` (32 GB+) | same | 0–1000 grid |
| Any OpenAI-compatible server | the model you name | same | 0–1000 grid |

Every listed model reads images, because Zap works from screenshots (checked on each provider's model page, December 2026). A model you type or choose goes first, with the provider's own chain behind it.

**Ollama:**
1. Install [Ollama](https://ollama.com/download) and start it.
2. Get a vision model: `ollama pull qwen3.5:9b` (about 6.6 GB), or use the pull button in Settings → AI Provider → Ollama.
3. In Zap, pick **Ollama (Local)**. The default address is `http://localhost:11434`.

Pick Ollama, not Custom pointed at Ollama's `/v1`. Zap talks to Ollama's own API, where it can ask for a context large enough for a task plan (16K tokens). A model that can't read images is refused with a message instead of answering blind.

**Custom (Local)**: any OpenAI-compatible server (LM Studio, llama.cpp, vLLM, …). The default address is `http://127.0.0.1:8080/v1`. A bearer token is optional.

A local provider keeps everything on your Mac only when its address is `localhost`, `127.0.0.1` or `::1`. Settings → Privacy tells you which applies.

## Privacy
Short version. The full one is in [PRIVACY.md](PRIVACY.md).
- When you ask or start a guide, a screenshot, the text and controls on screen, and your words go to the provider you picked. Their privacy policy applies. With a local model, nothing leaves your Mac.
- Zap never sends a password manager's screen (1Password, Bitwarden, LastPass, Dashlane, KeePassXC, Enpass, Keychain Access, Passwords) to a cloud model. A local model still works there.
- Speech is turned into text by Apple Speech, which may use Apple's servers.
- History, what the guide learns, logs and crash reports stay on your Mac.
- The release build keeps your API key in the macOS Keychain.
- Zap runs no server of its own and has no analytics.

## Where your data lives
| What | Where |
|---|---|
| History (questions, answers, tasks, screenshot crops) | `~/Library/Application Support/ZapStudy/` |
| What the guide learns (plans, labels, picks, icon spots, recent tasks) | `~/Library/Application Support/ZapGuide/` |
| Settings and run counts | preferences domain `com.zap.app` |
| API keys, release build | Keychain, service `com.zap.app.apikeys` |
| API keys, debug build | `~/Library/Application Support/ZapDevKeys/keys.json` (not encrypted) |
| Debug trace, cost and accuracy events, crash and hang reports | `~/Library/Logs/Zap/` (`agent-debug.log`, `events.jsonl`, `diagnostics/`) |
| Kokoro voice, if you picked it | `~/.cache/fluidaudio/` |
| Eval screenshots, debug builds only, if turned on | `~/Library/Application Support/ZapEval/` |
| macOS caches | `~/Library/Caches/com.zap.app`, `~/Library/HTTPStorages/com.zap.app` |

## Uninstall
Quit Zap (bolt → Quit Zap). If **Open Zap at login** is on, turn it off first. Then, in Terminal:

```bash
rm -rf /Applications/Zap.app
rm -rf ~/Library/Application\ Support/ZapStudy ~/Library/Application\ Support/ZapGuide \
       ~/Library/Application\ Support/ZapDevKeys ~/Library/Application\ Support/ZapEval
rm -rf ~/Library/Logs/Zap ~/Library/Caches/com.zap.app \
       ~/Library/HTTPStorages/com.zap.app ~/Library/HTTPStorages/com.zap.app.binarycookies
rm -rf ~/.cache/fluidaudio   # the Kokoro voice; skip if another app uses FluidAudio
defaults delete com.zap.app
while security delete-generic-password -s com.zap.app.apikeys >/dev/null 2>&1; do :; done
tccutil reset All com.zap.app   # removes Zap from Screen Recording, Accessibility, Microphone, Speech
```

---

## Build from source
You need Xcode 16 or later (Swift 6 tools and the macOS 15 SDK, which the dependencies need) on an Apple silicon Mac.

```bash
./scripts/setup-signing.sh        # once: a local signing identity, so macOS keeps permissions across rebuilds
./scripts/build-app.sh            # release build (the default)
./scripts/build-app.sh debug      # debug build, for development
open build/Zap.app
```

- `setup-signing.sh` creates a self-signed "Zap Local Signer" in your login keychain. It asks for your Mac login password once, so `codesign` stops asking on every build.
- `build-app.sh` signs with, in order: `ZAP_SIGNING_IDENTITY` if set, then a Developer ID Application, Apple Development, Mac Developer or Zap Local Signer identity, then ad-hoc. Ad-hoc builds lose their permissions on every rebuild.
- Every build uses the hardened runtime.
- A debug build stores API keys **unencrypted** in `~/Library/Application Support/ZapDevKeys/keys.json` (owner-only permissions), because a self-signed build would ask for Keychain access after every rebuild. A release build uses the Keychain.
- The version comes from `VERSION`; `ZAP_VERSION` overrides it. The build number is the git commit count.

## Test
```bash
swift test
```

Two opt-in tools measure accuracy and cost:
- **EvalTests** scores one model on the fixtures in `evals/`, through the app's own prompts and parsers. It is skipped unless you set `ZAP_EVAL_DIR` and `ZAP_EVAL_PROVIDER`. Cloud runs cost real calls: every fixture's screenshot goes to that provider.

  ```bash
  ZAP_EVAL_DIR=/tmp/zap-eval ZAP_EVAL_PROVIDER=ollama ZAP_EVAL_MODEL=qwen3.5:9b \
    swift test --filter EvalTests
  ```

  Optional: `ZAP_EVAL_MODEL` (else the provider's default), `ZAP_EVAL_API_KEY` (else the debug key file), `ZAP_EVAL_FIXTURES` (colon-separated folders; default `evals/` only), `ZAP_EVAL_ONLY=ground|plan|text`, `ZAP_EVAL_LIMIT=N`. Results go to `$ZAP_EVAL_DIR/runs/`.
- **Eval harvest** (debug builds only): `defaults write com.zap.app zap.eval.harvest -bool YES` saves each finished step's screenshot and where the target really was, in `~/Library/Application Support/ZapEval/fixtures/`. Name that folder in `ZAP_EVAL_FIXTURES` to score on it. A release build never saves them.
- **Report**: `scripts/zap_report.py` turns the logs into cost and accuracy tables (standard library only).

  ```bash
  python3 scripts/zap_report.py                              # live use: ~/Library/Logs/Zap/events.jsonl
  python3 scripts/zap_report.py --runs /tmp/zap-eval/runs    # plus EvalTests runs
  python3 scripts/zap_report.py --selftest
  ```

## Release
`./scripts/release.sh` builds a release Zap.app, packages `build/Zap.dmg` (via `package-dmg.sh`), signs it, notarizes it when `ZAP_NOTARY_PROFILE` is set, copies it to `site/downloads/Zap.dmg`, and writes a signed `site/appcast.xml` for Sparkle.

One-time setup:
1. Sparkle's update-signing key:
   ```bash
   swift package resolve
   .build/artifacts/sparkle/Sparkle/bin/generate_keys      # creates the key in your login Keychain, prints the public key
   .build/artifacts/sparkle/Sparkle/bin/generate_keys -x sparkle-private-key   # back it up; keep it offline
   ```
   Lose the private key and installed copies can never be updated again.
2. Notarization, once you have a Developer ID Application certificate:
   ```bash
   xcrun notarytool store-credentials zap-notary --apple-id <your Apple ID> --team-id <your Team ID>
   ```
   It asks for an app-specific password. Without a Developer ID, the release is not notarized and users need **Open Anyway** (see [Install](#install)).

Each release:
1. Put the new version in `VERSION` (up to three numbers, e.g. `1.0.1`).
2. Run:
   ```bash
   export ZAP_SPARKLE_PUBLIC_KEY="<the public key generate_keys printed>"
   export ZAP_APPCAST_URL="https://<your site>/appcast.xml"
   export ZAP_NOTARY_PROFILE=zap-notary        # optional; needs a Developer ID
   ./scripts/release.sh
   ```
3. Upload the whole `site/` folder over HTTPS, so `appcast.xml` and `downloads/Zap.dmg` are served next to each other.

`release.sh` stops if the public key does not match the key in your Keychain. Without `ZAP_APPCAST_URL` and `ZAP_SPARKLE_PUBLIC_KEY`, `build-app.sh` and `package-dmg.sh` still work, and the app's updater stays off.

## CI
`.github/workflows/ci.yml` runs on every push and pull request, on `macos-15`: `swift build -c release`, then `swift test`.

## Project structure
```
Sources/Zap/
  App/              entry point, app delegate, menu bar bolt, settings window
  Notch/            the notch pill and panel; routes a line to Answer or Guide
  Answer/           questions about the screen: capture, tutor, ring, history
  Guide/            on-screen guide engine (from Waylo)
    Engine/         guide state machine, plan parsing, run counts and back-off
    Planning/       planner, recovery and grounding; on-device memory
    Targeting/      finds the control: accessibility tree, OCR, vision, learned picks
    Overlay/        the ring, banner and step label drawn over the screen
    Voice/          push-to-talk, spoken steps, languages, Kokoro
    Onboarding/     permission walkthrough
  Platform/         model client, settings store, hotkeys, key tap, key storage, OCR, permissions, logs
  Settings/         the Settings window and its tabs
  Theme/            colours and shared components
  Resources/        entitlements and app icon
Tests/ZapTests/     unit tests, plus the opt-in EvalTests
evals/              eval fixtures: plan cases and synthetic screenshots
scripts/            build, signing, icon, DMG, release and report scripts
site/               the Zap website (site/downloads/Zap.dmg and site/appcast.xml come from the release scripts)
assets/             brand artwork
```

## Carried over vs built at Code Rush
- **Carried over from our earlier ZAP macOS app:** the app base: screen capture, settings and theme. It arrived in commit `ac5d0f2`.
- **Carried over from our earlier Waylo project** ([waylo-1/waylo-agent-client](https://github.com/waylo-1/waylo-agent-client), macOS client): the on-screen guide engine in `Sources/Zap/Guide/` (planning, the accessibility, OCR and vision target finder, click detection, the overlay and voice), and the notch panel window it came with.
- **Built at Code Rush:**
  - the answer flow (`Answer/`);
  - the single notch interface (`Notch/`): one field for questions and tasks;
  - Waylo's backend replaced by direct model calls with Waylo's prompts (`Guide/Planning/`), and its memories kept on this Mac;
  - guidance that backs off as you learn a task (`Guide/Engine/LearnerProgress.swift`);
  - History of questions and tasks;
  - the wiring: menu bar, Dock, hotkeys, push-to-talk and settings;
  - the tests.

## Technologies
Swift, SwiftUI, AppKit, ScreenCaptureKit, Vision, Accessibility API, Speech, AVFoundation, MetricKit; Gemini, Claude, OpenAI, Groq and Ollama APIs.

Swift packages, pinned in `Package.swift`:
- [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) 1.1.0 (MIT): the notch window.
- [FluidAudio](https://github.com/FluidInference/FluidAudio) 0.18.5 (Apache-2.0): runs the Kokoro voice on device.
- [Sparkle](https://github.com/sparkle-project/Sparkle) 2.10.1 (MIT): updates.

Their licenses, and those of the parts they bring in, are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## License
Copyright © 2026 Yash Saraogi. All rights reserved. See [LICENSE](LICENSE).

## Team
- Yash Saraogi ([@chxmq](https://github.com/chxmq))
- Tallam Sri Sai Subramanyam ([@tallamSai](https://github.com/tallamSai))
