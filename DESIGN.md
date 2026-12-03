---
name: Zap
description: One Zap that hangs from the notch, answers about your screen and rings the real control.
colors:
  mars: "#ff5b3d"
  amber: "#ffa45e"
  plasma: "#c965ff"
  aurora: "#6ee7b7"
  ink: "#f3eee5"
  ink-soft: "rgba(243, 238, 229, 0.72)"
  ink-faint: "rgba(243, 238, 229, 0.45)"
  on-mars: "#1a0d0f"
  surface-1: "#0a0612"
  surface-0: "#060309"
  notch-black: "#000000"
  bolt-cream: "#ffd18a"
  icon-plum: "#1a0a1f"
  icon-cream: "#ffe2a6"
  glass-card: "rgba(255, 255, 255, 0.04)"
  glass-control: "rgba(255, 255, 255, 0.06)"
  glass-raised: "rgba(255, 255, 255, 0.07)"
  hairline: "rgba(255, 255, 255, 0.08)"
  glass-hover: "rgba(255, 255, 255, 0.10)"
  glass-stroke: "rgba(255, 255, 255, 0.12)"
  amber-wash: "rgba(255, 164, 94, 0.10)"
typography:
  display:
    fontFamily: "SF Pro Display, -apple-system, system-ui, sans-serif"
    fontSize: "26px"
    fontWeight: 700
  display-accent:
    fontFamily: "New York, ui-serif, Georgia, serif"
    fontSize: "22px"
    fontWeight: 400
  headline:
    fontFamily: "SF Pro Display, -apple-system, system-ui, sans-serif"
    fontSize: "21px"
    fontWeight: 700
    letterSpacing: "-0.2px"
  title:
    fontFamily: "SF Pro Display, -apple-system, system-ui, sans-serif"
    fontSize: "19px"
    fontWeight: 700
    letterSpacing: "-0.2px"
  banner:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "15px"
    fontWeight: 600
  wordmark:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "14px"
    fontWeight: 700
    letterSpacing: "-0.3px"
  body:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "13.5px"
    fontWeight: 400
    lineHeight: 1.42
  body-sm:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 400
  caption:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "13px"
    fontWeight: 600
  label:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "12.5px"
    fontWeight: 600
  small:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "12.5px"
    fontWeight: 400
  status:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "12px"
    fontWeight: 600
    fontFeature: "\"tnum\""
  meta:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "11.5px"
    fontWeight: 400
  link:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "11.5px"
    fontWeight: 500
  stamp:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "11px"
    fontWeight: 400
    fontFeature: "\"tnum\""
  label-caps:
    fontFamily: "SF Pro Text, -apple-system, system-ui, sans-serif"
    fontSize: "10px"
    fontWeight: 600
    letterSpacing: "1.5px"
  mono:
    fontFamily: "SF Mono, ui-monospace, Menlo, monospace"
    fontSize: "10px"
    fontWeight: 600
rounded:
  chip: "5px"
  ring: "7px"
  row: "8px"
  button: "9px"
  plate: "10px"
  field: "12px"
  card: "14px"
  pill: "16px"
  panel: "18px"
  full: "9999px"
spacing:
  hair: "2px"
  xs: "4px"
  sm: "8px"
  md: "10px"
  lg: "14px"
  panel: "16px"
  card: "18px"
  section: "22px"
  window: "28px"
components:
  notch-pill:
    backgroundColor: "{colors.notch-black}"
    textColor: "{colors.ink}"
    rounded: "{rounded.pill}"
    padding: "0 16px"
    height: "32px"
    width: "440px"
  notch-panel:
    backgroundColor: "{colors.surface-1}"
    textColor: "{colors.ink}"
    rounded: "{rounded.panel}"
    padding: "{spacing.panel}"
    width: "440px"
  button-primary:
    backgroundColor: "{colors.mars}"
    textColor: "{colors.on-mars}"
    typography: "{typography.label}"
    rounded: "{rounded.button}"
    padding: "0 13px"
    height: "32px"
  button-secondary:
    backgroundColor: "{colors.glass-control}"
    textColor: "{colors.ink}"
    typography: "{typography.label}"
    rounded: "{rounded.button}"
    padding: "0 13px"
    height: "32px"
  button-secondary-hover:
    backgroundColor: "{colors.glass-hover}"
  button-secondary-disabled:
    textColor: "{colors.ink-faint}"
  button-quiet:
    textColor: "{colors.ink-soft}"
    typography: "{typography.label}"
    padding: "0 10px"
    height: "32px"
  button-quiet-hover:
    textColor: "{colors.ink}"
  icon-button:
    backgroundColor: "{colors.glass-raised}"
    textColor: "{colors.ink-soft}"
    rounded: "{rounded.full}"
    size: "28px"
  send-button:
    backgroundColor: "{colors.mars}"
    textColor: "#ffffff"
    rounded: "{rounded.full}"
    size: "28px"
  send-button-empty:
    backgroundColor: "{colors.glass-stroke}"
  input-field:
    backgroundColor: "{colors.glass-control}"
    textColor: "{colors.ink}"
    typography: "{typography.body}"
    rounded: "{rounded.field}"
    padding: "0 7px 0 14px"
    height: "44px"
  input-field-compact:
    height: "40px"
  hotkey-chip:
    backgroundColor: "{colors.glass-control}"
    textColor: "{colors.ink-soft}"
    typography: "{typography.mono}"
    rounded: "{rounded.chip}"
    padding: "3px 6px"
  history-row:
    textColor: "{colors.ink}"
    typography: "{typography.body-sm}"
    rounded: "{rounded.row}"
    padding: "7px 8px"
  history-row-hover:
    backgroundColor: "{colors.glass-control}"
  section-label:
    textColor: "{colors.ink-soft}"
    typography: "{typography.label-caps}"
    padding: "0 8px"
  notice:
    backgroundColor: "{colors.amber-wash}"
    textColor: "{colors.ink}"
    typography: "{typography.status}"
    rounded: "{rounded.plate}"
    padding: "{spacing.md}"
  step-segment-done:
    backgroundColor: "{colors.aurora}"
    rounded: "{rounded.full}"
    height: "6px"
  step-segment-current:
    backgroundColor: "{colors.mars}"
    rounded: "{rounded.full}"
    height: "6px"
  step-segment-todo:
    backgroundColor: "{colors.glass-stroke}"
    rounded: "{rounded.full}"
    height: "6px"
  target-dot:
    backgroundColor: "{colors.mars}"
    rounded: "{rounded.full}"
    size: "22px"
  caption-plate:
    backgroundColor: "{colors.surface-1}"
    textColor: "{colors.ink}"
    typography: "{typography.caption}"
    rounded: "{rounded.plate}"
    padding: "7px 12px"
  banner:
    backgroundColor: "{colors.surface-1}"
    textColor: "{colors.ink}"
    typography: "{typography.banner}"
    rounded: "{rounded.card}"
    padding: "12px 18px"
  group-card:
    backgroundColor: "{colors.glass-card}"
    rounded: "{rounded.card}"
    padding: "{spacing.card}"
  sidebar-item:
    textColor: "{colors.ink-soft}"
    typography: "{typography.body-sm}"
    rounded: "{rounded.plate}"
    padding: "9px 12px"
  sidebar-item-selected:
    backgroundColor: "{colors.glass-raised}"
    textColor: "{colors.ink}"
---

# Design System: Zap

## Overview

**Creative North Star: "Night Fire in the Notch"**

Zap is a spark kept in the dark strip at the top of the Mac. The hardware notch grows a black pill, the pill drops one plum-black panel, and the only fire in the room is the amber-to-Mars bolt and the ring Zap draws around the real control on the user's screen. Everything else is warm bone ink on deep space plum, lit from the top by a hairline and from two corners by soft halos: Mars top right, plasma bottom left. The look is cinematic but quiet; the panel is a dark instrument, and the colour is spent on where to look.

Density is compact and native. The panel is 440pt wide and sized to its content, typed in the system face at desktop sizes (10 to 21pt), with small tracked caps naming lists and monospaced chips naming keys. Nothing floats beside it: asking, answering, guiding and History all happen in that one panel or on the user's own screen, and Settings is the only window. The incumbent theme was pinned by the user ("use my old ui ux theme only it looked cool"), so this file records it as built.

Colour carries meaning, never decoration. Mars is the target and the one thing to press; amber is live attention; plasma marks a question and aurora marks something done. Every colour signal is paired with words (a meta line, a step count, a label) because many users are new to computers and nothing may rely on colour alone.

**Key Characteristics:**
- A pure black pill fused to the hardware notch, with the bolt wordmark on the left wing and live status on the right.
- One plum-black panel, bottom corners rounded only, edged by a top-lit 1px gradient hairline.
- Warm bone ink in three strengths (100%, 72%, 45%) on plum; never cool greys.
- Mars ring and glow on the real on-screen control; the step count lives in the notch.
- Plasma dot = question, aurora dot = task or done, everywhere history appears.
- System type throughout; monospaced chips for every key; tracked caps only as list and field labels.

## Colors

A night palette: two plum-blacks and warm ink, one hot accent pair (amber into Mars), and two cool semantic hues used as small dots and fills.

### Primary
- **Mars Ember** (#ff5b3d): the target and the action. The 2.5pt ring and pulsing dot on the real control, the answer ring, the active send button, the current step segment, the hot end of every primary button gradient, the live "stop listening" glyph, switch tint and error status in Settings. 6.5:1 on Night Plum, so it reads as a line or a fill, never as small body text.

### Secondary
- **Fuse Amber** (#ffa45e): live attention. The cool end of the Mars gradient, the "Step n of m" counter in the pill, every spinner, the focused input stroke (55%), the warning triangle and wash of a notice, the selected sidebar stroke (45%), the hotkey recorder while recording, Settings' serif accent words and privacy icons, and a task row's run count once it has run twice.

### Tertiary
- **Plasma Violet** (#c965ff): questions. The 6pt dot beside every asked question in Recent and History, and the bottom-left halo of the background (20 to 22%).
- **Aurora Mint** (#6ee7b7): done. Completed step segments, the dot beside every task in Recent and History, and "connected / key saved" status in Settings.

### Neutral
- **Warm Bone Ink** (#f3eee5): titles, instructions, row text, input text, captions. Text the user reads first.
- **Bone Ink 72%** (ink-soft): all informational text: answer body, meta lines, labels, timestamps, footer, hints, idle icons. 9:1 on Night Plum.
- **Bone Ink 45%** (ink-faint): disabled button text and the "·" separator only. 4:1, so it is never used for text that must be read.
- **Char** (#1a0d0f): label colour on Mars and amber fills (6.2:1 on Mars, 9.7:1 on amber).
- **Night Plum** (#0a0612) and **Deep Space Plum** (#060309): the top and bottom of every surface gradient: the panel, caption plates, banners, the Settings window.
- **Notch Black** (#000000): the pill only, so it reads as the hardware notch extended.
- **Glass layers** (white at 4, 6, 7, 10, 12%): cards (4%), controls and chips (6%), icon buttons and selected sidebar rows (7%), hover (10%), control strokes, empty send and future step segments (12%). **Hairline** (white 8%) for dividers, the footer rule and the resting input stroke.
- **Bolt Cream** (#ffd18a): the top stop of the in-app bolt; the app icon uses **Icon Cream** (#ffe2a6) and **Icon Plum** (#1a0a1f) for its own gradient.

### Named Rules
**The Mars Ring Rule.** A Mars stroke with a Mars glow means "this one, on your screen". It is drawn only around the real on-screen target (guide box, dot, answer ring). Inside the panel, a Mars fill is spent once per view, on the single primary action or the active send button; the current step segment, the listening glyph, switch tint and error status are the only other Mars.

**The Two Kinds Rule.** Plasma means a question; aurora means a task or something finished. They are never swapped, never used as button fills, and always sit beside words that say the same thing.

**The Warm Ink Rule.** Text is Warm Bone Ink at 100% (read first), 72% (everything informational) or 45% (disabled and separators only). Zap sets no cool or system greys of its own.

## Typography

**Display Font:** SF Pro (the macOS system face, via `.system`)
**Body Font:** SF Pro (system)
**Label/Mono Font:** SF Mono (system monospaced) for key chips and the hotkey recorder; New York italic (system serif) for Settings accent words only

**Character:** One native family doing all the work, set tight and bold for instructions, regular and slightly open for answers. The only second voice is a serif italic accent word in amber, kept to the Settings window.

### Hierarchy
- **Display** (700, 26pt): Settings section titles ("Bind", "How Zap", "What you").
- **Display Accent** (New York, 400 italic, 22pt, amber): the accent word after a Settings title ("anything.", "points."), and 16pt beside the wordmark as "settings".
- **Headline** (700, 21pt, -0.2pt tracking): the current guide instruction and "Done". The biggest thing in the notch.
- **Title** (700, 19pt, -0.2pt tracking): an answer's topic, History, a saved entry.
- **Banner** (600, 15pt): the on-screen instruction banner for type/press steps.
- **Wordmark** (700, 14pt in the pill; 12, 17, 21 at other sizes, -0.3pt tracking).
- **Body** (400, 13.5pt, system leading plus 3pt): answer text and the input field. Answers are set in ink-soft and are selectable.
- **Body Small** (400, 13pt): history rows, the Done summary, empty states.
- **Caption** (600, 13pt): on-screen captions under the ring or dot; Settings row titles.
- **Label** (600, 12.5pt): every button label.
- **Small** (400, 12.5pt): working lines ("Reading your screen…"), the empty Recent hint, Settings blurbs. Notices, the "Next:" line and Settings row details sit at 12pt.
- **Status** (600, 12pt, tabular digits, amber): "Step 3 of 7" in the pill.
- **Meta** (400, 11.5pt): "You asked "…" · ringed on your screen", task meta, the footer's "Hold … to speak".
- **Link** (500, 11.5pt): footer History / Settings.
- **Stamp** (400, 11pt, tabular digits): "51m ago", "3 runs".
- **Label Caps** (600, 10pt, 1.5pt tracking, uppercase, ink-soft): list labels such as RECENT.
- **Mono** (SF Mono 600, 10pt): hotkey chips.

### Named Rules
**The Instruction Is Biggest Rule.** In the notch, the largest type is always what the user should do or what they asked about (21pt / 19pt bold). Labels, meta and chrome stay at 10 to 12.5pt.

**The Chip For Keys Rule.** Any key or shortcut shown to the user is a monospaced Hotkey Chip, read from the user's current bindings, never typed inline as prose.

## Layout

The notch is the layout. The window is 440pt wide, centred on the built-in display's top edge, and sized to the SwiftUI content's natural height every time state changes; it never keeps a transparent dead zone. On Macs without a notch it hangs just below the menu bar instead of covering it.

The pill is `max(notch height, 32pt)` tall with 16pt side padding. Its left wing holds the small wordmark, the centre is an empty spacer exactly as wide as the physical notch, and the right wing holds status (hotkey chip when open, amber "Step n of m" while guiding, an amber spinner while working). Collapsed, the pill is click-through so menu items under its wings still work; clicking the notch itself opens the panel. The pill is hidden when Zap is neither open nor guiding.

Inside the panel, content has 16pt padding and a vertical rhythm of 4pt (title to meta), 10pt (meta to body), 14pt (body to actions, actions to input, meta to step bar), 16pt (input to RECENT). Recent shows at most 4 rows with 2pt between rows; History scrolls at 320pt max, an answer's body at 220pt max. The footer (History · Settings on the left, "Hold [right ⌘] to speak" on the right) has 16 × 11pt padding and a hairline top rule; it disappears while guiding, answering or working.

On-screen overlays live in a click-through layer above every app (screen-saver level) that never takes focus. The guide box pads the target's bounds by 6pt; the answer ring pads text by 8 × 5pt. Captions sit 8pt below the ring or dot, capped at 260pt (dot) or 300pt (box) wide. Banners are centred 120pt below the top of the active screen, 440pt max.

Settings is an 880 × 640pt window: a 200pt sidebar (16 × 22pt padding, 12pt between items), a hairline divider, and a scrolling detail column with 28pt padding, 22pt between blocks and 18pt under each header.

## Elevation & Depth

Depth is tonal and lit, not stacked. Surfaces are a vertical plum gradient (Night Plum to Deep Space Plum) with two radial halos, Mars from just above the top-right corner and plasma from just below the bottom-left, plus a 5% white wash fading from the top edge so borders read. Controls float on translucent white glass (4 to 12%). Real shadows are few: one soft black drop under anything that floats over another app, and coloured glows that belong to Mars things.

### Shadow Vocabulary
- **Panel drop** (black 40%, radius 14, y 6): under the notch panel.
- **Plate drop** (black 35%, radius 8, y 4): under caption plates and banners on the user's screen.
- **Badge drop** (black 45%, radius 5): under candidate number badges.
- **Mars glow, action** (Mars 35%, radius 7, y 3 in the notch; 45%, radius 12, y 4 in Settings): under the primary button.
- **Mars glow, target** (Mars 45%, radius 4 on the guide box; 80% settling from radius 18 to 6 on the answer ring; 50%, radius 6 on the dot; 60%, radius 5 on the current step segment).
- **Bolt glow** (Mars 50%, radius 3 to 6, y 1): under the wordmark bolt.

### Named Rules
**The Top-Lit Hairline Rule.** Every floating edge is a 1pt gradient stroke, white 16% at the top fading to 4% at the bottom: the panel, caption plates, banners, Settings cards. No flat grey borders on surfaces.

**The Glow Means Mars Rule.** Coloured glow is only ever Mars, and only on the target, the current step or the primary action. Everything else that lifts uses the neutral black drop.

## Shapes

Continuous (squircle) corners on every control and plate, in a small ladder: 5pt chips, 8pt rows, 9pt buttons, 10pt notices, captions and sidebar items, 12pt input fields, 14pt cards and banners. Anything that hangs from the notch is flat on top and rounded only on the bottom: the collapsed pill at 16pt, the panel at 18pt, and the pill's own corners drop to 0 when the panel opens so the two fuse into one shape. Icon buttons, the send button, kind dots, the target dot and candidate badges are circles; step segments are 6pt capsules spaced 5pt apart. On-screen rings use plain rounded corners (9pt guide box, 7pt answer ring) with a 2.5pt stroke.

The bolt is the one silhouette: a seven-point lightning polygon, filled top-to-bottom from Bolt Cream to Mars. In the app icon (Night Fire) it is drawn chunky with a 64pt round-joined stroke on a 1024pt tile with 228pt corners, over Icon Plum with the same Mars and plasma halos as the panel.

**The Hanging Shape Rule.** Whatever attaches to the notch has square top corners and round bottom corners. Never round the top of the pill or the panel.

## Components

### Buttons
Tactile glass with one hot exception.
- **Shape:** gently squared continuous corners (9pt), 32pt tall, 13pt side padding, 12.5pt semibold labels.
- **Primary:** the Mars gradient (amber top-left to Mars bottom-right) with Char labels and the action Mars glow. One per view: "Show me on screen", "Show me now", "Ask something else", Settings' "Save" / "Test connection".
- **Secondary:** 6% white glass with a 12% white 1pt stroke and ink labels; hover lifts the glass to 10%; disabled drops the label to ink-faint. "Back", "Next", "Explain more", "Allow".
- **Quiet:** label only, ink-soft, ink on hover, 10pt side padding. Used for "Stop", sitting alone at the right of the guide's button row.
- **Icon buttons:** 28pt circles on 7% white with a 12pt medium SF Symbol in ink-soft (mic, close at 86% scale). Every one carries a tooltip and an accessibility label.
- **Send:** a 28pt circle with a 12pt bold white up-arrow; Mars when there is text, 12% white and disabled when empty. In the compact follow-up field it appears only once something is typed.
- **Footer links:** 11.5pt medium ink-soft text, ink on hover, separated by a faint "·".

### Chips
- **Hotkey Chip:** SF Mono 10pt semibold in ink-soft, 6 × 3pt padding, 6% white fill, 12% white 1pt stroke, 5pt continuous corners, with a help tooltip. Used for the open-Zap hotkey in the pill and "right ⌘" in the footer; the label is read from the user's bindings.

### Cards / Containers
- **Notch panel:** 440pt wide, Night Plum surface with compact halos (Mars 28% to radius 220, plasma 20% to radius 200), 18pt bottom corners, top-lit hairline, panel drop shadow, 16pt padding.
- **Settings Group Card:** 14pt continuous corners, 4% white fill, top-lit hairline, 18pt padding, 14pt between children, hairline (8%) dividers between rows.
- **Notice:** amber wash (10%) with an amber 28% 1pt stroke, 10pt corners, 10pt padding; an amber warning triangle, 12pt ink text, and an optional secondary action button on the right. Used for missing permissions and status problems.

### Inputs / Fields
- **Style:** 44pt tall (40pt compact for follow-ups), 12pt continuous corners, 6% white fill, hairline (8%) stroke, 14pt leading and 7pt trailing padding, 13.5pt ink text over the system placeholder tint; mic and send sit inside on the right, 8pt apart.
- **Focus:** the stroke turns amber at 55%. No glow.
- **Listening:** the placeholder reads "Listening…" and the mic glyph becomes a Mars stop square.
- **Hotkey recorder (Settings):** SF Mono 13pt, 12 × 8pt padding, 200pt minimum width, 10pt corners, 5% white fill with a 14% stroke; while recording, the fill rises to 9% and the stroke and text turn amber.

### Navigation
- **Notch footer:** History · Settings, the only way to other places from the panel; History swaps in place inside the panel, Settings opens the one window.
- **Settings sidebar:** 12pt semibold SF Symbol plus 13pt medium title, 12 × 9pt padding, 10pt corners. Rest: ink-soft, no fill. Selected: ink, 7% white fill, amber 45% 1pt stroke. Tabs: AI Provider, Overlay, History, Hotkeys, Privacy.

### Notch Pill (signature)
Pure black, fused to the notch. Left wing: the small wordmark (9 × 14pt bolt with Mars glow, 14pt bold "Zap"). Right wing: the Hotkey Chip when open, "Step n of m" in amber tabular digits while a guide runs, an amber spinner while Zap is working. 16pt bottom corners when collapsed, 0 when the panel is open.

### Step Bar (signature)
A row of 6pt capsules, 5pt apart, filling the panel width: done segments in aurora, the current segment in the Mars gradient with a Mars glow (60%, radius 5), future segments in 12% white. Exposed to accessibility as one element, "Step n of m". On Done, every segment turns aurora.

### History Row
A 6pt kind dot (plasma for a question, aurora for a task), 13pt ink text truncated to one line, and a trailing 11pt tabular stamp ("3h ago", or "2 runs" for tasks, in amber once a task has run twice), 7 × 8pt padding, 10pt between parts. Hover fills an 8pt-cornered 6% white plate. Rows carry a tooltip ("See this answer" / "Walk through this task again") and a Delete context menu in History. Settings' History list uses the same dots at 7pt with a two-line row.

### Section Label
RECENT-style list label: 10pt semibold, 1.5pt tracking, uppercase, ink-soft, 8pt side inset to align with row text. Names a list; it never sits above a headline.

### On-Screen Pointers (signature)
The signature move: Zap rings the real control.
- **Guide box:** the target's bounds plus 6pt, 2.5pt Mars stroke, 9pt corners, Mars fill breathing between 3% and 8% (ease-in-out, 0.9s, reversing), Mars 45% glow.
- **Dot:** a 22pt Mars dot with a 44pt Mars 30% halo that expands to 1.4× and fades out every 0.9s.
- **Answer ring:** each matched line padded 8 × 5pt, 7pt corners, Mars 12% fill, 2.5pt Mars stroke; it lands with a spring (response 0.45, damping 0.6) from 1.12× scale and an 18pt glow to 1× and 6pt.
- **Caption plate:** 13pt semibold ink on the plum gradient, 12 × 7pt padding, 10pt corners, top-lit hairline, plate drop; sits 8pt under the ring or dot. Captions can be turned off in Settings › Overlay.
- **Banner:** the bolt (no wordmark text) plus 15pt semibold ink, 18 × 12pt padding, 14pt corners, same plate; for type/press steps and planning.
- **Scroll arrow:** a 46pt Mars 92% circle with a 22pt bold ink chevron, bouncing 9pt (0.6s, reversing), with a 9pt-cornered caption.
- **Candidate badges:** 34pt numbered circles (first Mars, others amber) pulsing to 1.12× (0.7s) with a black drop, plus a banner asking which one.
- **Locating:** a white 3pt arc spinning (0.8s linear) on a 44pt 35% black circle.

### Motion
Motion only lives on the user's screen, and only to say "here" or "working". The panel itself has no entrance transition: it appears at its content size and swaps sections in place. Hover changes are instant fill or ink shifts.

## Do's and Don'ts

### Do:
- **Do** keep every ask, answer, guide step and History view inside the one 440pt panel that hangs from the notch, sized to its content with 16pt padding.
- **Do** ring the real on-screen control in Mars (2.5pt stroke, glow) with a caption plate 8pt below it, and keep the step count in the pill ("Step n of m", amber, tabular digits).
- **Do** mark questions with a plasma dot and tasks with an aurora dot, and always pair the dot with words (the row text, a stamp, a meta line).
- **Do** spend one Mars gradient button per view, with Char (#1a0d0f) labels; everything else is secondary glass or a quiet text button.
- **Do** set informational text (answers, meta, labels, hints, timestamps) in ink-soft; keep full ink for what the user reads first and ink-faint for disabled text and separators only.
- **Do** show keys as Hotkey Chips read from the user's current bindings, and keep Esc closing the panel and stopping a guide.
- **Do** edge floating surfaces with the top-lit 1pt hairline (white 16% to 4%) over the plum gradient with Mars top-right and plasma bottom-left halos.
- **Do** keep anything attached to the notch flat on top and rounded on the bottom (pill 16pt, panel 18pt), and keep the collapsed pill click-through.

### Don't:
- **Don't** open another window, popover, HUD or floating chat for asking, answering, guiding or History. Settings is the only window.
- **Don't** draw a Mars ring or Mars glow around anything except the on-screen target, and don't use Mars for headings, links or decoration.
- **Don't** use plasma for tasks or aurora for questions, and don't use either as a button fill or text colour for body copy.
- **Don't** set white or ink text on a Mars or amber fill; it measures 1.7 to 3.1:1. Labels on those fills are Char. The send button's white arrow glyph (3.1:1, non-text) is the one exception.
- **Don't** add a launcher of modes or make a chat transcript the main view; the notch shows one subject at a time.
- **Don't** round the top corners of the pill or panel, or give the pill any colour but pure black.
- **Don't** put a tracked-caps eyebrow line above a title; tracked caps name lists and fields only.
- **Don't** hand-pick `Color.gray`, `Color.red`, `.secondary` or light-mode defaults for Zap's own surfaces, fills or text; surfaces are the plum gradient and text is Warm Bone Ink.
