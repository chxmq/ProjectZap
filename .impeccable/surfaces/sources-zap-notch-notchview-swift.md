---
version: 1
slug: "sources-zap-notch-notchview-swift"
primary_target: "Sources/Zap/Notch/NotchView.swift"
related_targets: ["Sources/Zap/Guide/Overlay","Sources/Zap/Theme"]
---

# Zap notch: the single interface

Scope: the whole app interface. One surface hangs from the notch and carries both jobs (ask about my screen, guide me through a task), history and the way to settings. Mode: Operate.
Audience and job: anyone on a Mac who is stuck in an app; ask or say what they want and get pointed at the real screen.
Constraints: notch-first, no launcher of modes, no extra windows (Settings is the only window), no chat-app transcript as the main thing. Name Zap, Night Fire icon, bolt mark are binding.

## Direction contract

THESIS: One Zap that hangs from the notch: say or type anything, and Zap answers about your screen or walks you through the task, pointing at the real control. Refuses a launcher of modes, several floating windows, and a chat transcript as the main thing.
OWN-WORLD: Zap's own cinematic theme (ZapTheme): cosmic plum-black surfaces #0a0612 to #060309 with a Mars halo top right and a plasma glow bottom left, warm off-white ink #F3EEE5 at 100/72/45%, Mars #ff5b3d and amber #ffa45e for action and the on-screen target, plasma #c965ff for questions, aurora #6ee7b7 for done. System type, small tracked caps labels, monospaced hotkey chips, gradient-stroked panels, the amber-to-Mars bolt wordmark.
STORY: Press the hotkey or touch the notch; type or say anything; Zap decides if it is a question or a task; an answer rings the relevant text; a task rings each control and moves on when you click; repeats help less; History shows what you did.
FIRST VIEWPORT: Black notch pill with the bolt left and the hotkey chip right; a 440pt panel drops from it: one input (Ask about your screen, or say what to do) with mic and a Mars send button, Recent below with kind dots, footer with History, Settings and the push-to-talk hint. While guiding: the pill shows step n/m; the panel shows the task name, the instruction large, step dots, Back, Next, Stop.
FORM: the incumbent Zap theme, pinned by the user. seed: none (pinned) "use my old ui ux theme only it looked cool, just make sure to format and layout and look into things properly"; first screen pinned by "Lives in the notch" and the approved layout demo .impeccable/mocks/zap-notch-demo.html. Signature move: the Mars ring on the real control, with the step count living in the notch.
FINISH: unreviewed and undocumented is unfinished; this build ends with the finish review, the verdict, DESIGN.md, and every shipping raster carrying its provenance
