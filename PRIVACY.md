# Zap privacy

Zap reads your screen to help you. This page says what it sends, to whom, and what stays on your Mac.

Short version: your screen and your words go only to the AI provider you pick. With a local model they never leave your Mac. Zap has no server, no account and no analytics.

## What Zap sends, and to whom
When you ask a question or start a guide, Zap sends:
- a screenshot of your screen;
- the text and controls it reads on screen;
- your words, typed or spoken.

Two small pieces of History go along, so answers and follow-ups stay consistent: the topic names of your recent questions (up to 30), and the wording of tasks you finished in the last 15 minutes.

They go only to the AI provider you pick in **Settings → AI Provider**, with your own API key:
- Google Gemini, Anthropic Claude, OpenAI or Groq. That company's privacy policy and data terms apply.
- Ollama or a Custom server. When its address is `localhost`, `127.0.0.1` or `::1`, everything stays on your Mac. Any other address is another computer, and its owner's policy applies.

**Settings → Privacy** says which of these applies to your current choice.

While a guide runs, Zap may send more screenshots to find the next control or to recover a lost step. It stops after 20 such calls for one task. A task Zap has learned before is replayed without any AI call.

## What never goes to a cloud model
Zap never sends the screen of a password manager to a cloud provider. This covers 1Password, Bitwarden, LastPass, Dashlane, KeePassXC, Enpass, Keychain Access and Apple Passwords. Zap shows a message instead. A local model on your Mac still works there.

## Speech
When you speak to Zap, Apple Speech turns your voice into text. It may use Apple's servers, and Apple's privacy policy applies. Only the text reaches Zap.

Zap reads steps aloud with the Apple voice or, if you pick it, the Kokoro voice. Both run on your Mac. Kokoro is downloaded once from Hugging Face (about 95 MB).

## What stays on your Mac
None of this is sent anywhere.

| What | Where |
|---|---|
| History: your questions, answers, follow-up conversations, guided tasks with each run's steps and outcome, and a cropped screenshot of the spot Zap pointed at. The newest 500 are kept. | `~/Library/Application Support/ZapStudy/` |
| What the guide learns: plans, control labels, your picks between look-alike controls, icon spots, and your last 5 finished tasks | `~/Library/Application Support/ZapGuide/` |
| Settings and how many times you finished each task | preferences domain `com.zap.app` |
| A trace of what Zap did since it was last opened, including the names of controls it looked for. It starts fresh at each launch. | `~/Library/Logs/Zap/agent-debug.log` |
| Cost and accuracy events: for each AI call the provider, model, tokens and time; for each step and task the app name and how it went. No screen text and no task text. Past 5 MB it moves to `events.1.jsonl`. | `~/Library/Logs/Zap/events.jsonl` |
| Crash and hang reports that macOS hands to Zap (MetricKit). The newest 20 are kept. | `~/Library/Logs/Zap/diagnostics/` |
| The Kokoro voice, if you picked it | `~/.cache/fluidaudio/` |
| Caches macOS keeps for the app | `~/Library/Caches/com.zap.app`, `~/Library/HTTPStorages/com.zap.app` |

**Settings → Privacy → Show logs in Finder** opens the logs folder. Lines Zap writes to the macOS system log are marked private.

## Your API key
- **The app you download (release build):** the macOS Keychain, service `com.zap.app.apikeys`, one entry per provider, on this Mac only.
- **A debug build you compile yourself:** a plain, unencrypted file, `~/Library/Application Support/ZapDevKeys/keys.json`, readable only by your user.

Your key is sent only to its own provider, with each request.

## No Zap server
Zap has no account, no analytics, no telemetry, no crash-reporting service and no remote configuration. It never uploads your logs or reports.

Zap connects only to:
- the AI provider you picked, or your local server;
- Apple Speech, when you speak;
- Hugging Face, once, if you pick the Kokoro voice;
- the update feed, if the build has one (below).

## Updates
Updates use [Sparkle](https://sparkle-project.org). They are on only when the build was made with an update feed address. Then Zap contacts that feed's host to look for a new version and download it. Zap does not turn on Sparkle's system profile, so the check carries only what any web request carries, such as your IP address and the app's version.

A build without a feed never checks. Its **Check for Updates…** menu item is greyed out.

## For developers: eval harvest
Debug builds only. After `defaults write com.zap.app zap.eval.harvest -bool YES`, Zap saves the screenshot of each finished step, and where the target was, in `~/Library/Application Support/ZapEval/fixtures/`. They are sent to a provider only if you run `EvalTests` with that folder in `ZAP_EVAL_FIXTURES`. A release build never saves them.

## Delete your data
**In the app:** Settings → History → **Clear history** removes your History and its screenshot crops, learned plans, the recent-task trail and the run counts. Learned labels, picks and icon spots stay until you delete the `ZapGuide` folder.

**Everything:** quit Zap (bolt → Quit Zap) and turn off **Open Zap at login** if it is on. Then, in Terminal:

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

Data you already sent to a cloud provider is kept under that provider's terms. Zap cannot delete it.
