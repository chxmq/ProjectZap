# Synthetic ground fixtures by category

`make_synthetic.py` draws every fixture (2880×1800, scale 2). Each JSON has a `category`.
syn-01 to syn-12 are the original smoke set and stay byte-identical. syn-13 to syn-88 are edge cases.

| Category | Count | What it tests |
|---|---|---|
| button | 4 | Plain labelled buttons in a dialog, page or compose window (original set) |
| sidebar | 1 | A row in a settings sidebar (original set) |
| icon | 3 | Normal-size toolbar icons: gear, trash, magnifier (original set) |
| language | 2 | Hindi and Punjabi button labels (original set) |
| menus | 7 | Open menus, submenus, context and status menus. Disabled items sit next to the enabled target |
| popup-covering | 9 | Cookie banners, newsletter and ad overlays, notifications, update prompts, chat widgets. The target is the popup's close or reject button, or a page control the popup does not cover |
| duplicate-labels | 8 | Two or more controls with the same text (Delete per row, toolbar Reply vs message Reply, Save in a toolbar and in a dialog). The instruction says which one |
| modal-dialog | 6 | A sheet or alert over a window that has a control with the same name behind it. The target is in the dialog |
| tiny-icons | 8 | 12–16 pt icons (gear, trash, share, filter, sort, bell, plus, info) among look-alike neighbours, placed at corners and edges |
| similar-icons | 6 | Near-identical icon pairs: archive vs trash, bookmark vs star, alarm vs bell, upload vs share/download, forward vs reply, heart vs star |
| dark-mode | 8 | #1e1e1e windows with low-contrast grey text or icon targets (sidebars, status bar, tabs, buttons) |
| dense-ui | 8 | 30+ item lists, ribbons, explorers, calendars and grids with the target deep inside, often beside near-duplicate names (report-2024-11 vs -11-draft, tsconfig.json vs tsconfig.build.json) |
| web-page | 8 | Browser chrome (address bar, tabs, new tab) plus page content: same text as link and as button, a fake Download ad, search results, a sticky header |
| absent-target | 10 | Negative cases. The requested control is not on screen (often a near miss is). The JSON has `"expectAbsent": true` and no `box`. The right answer is no box, or a confidence below the pointing threshold |
| **Total** | **88** | |

Regenerate with `python3 evals/synthetic/make_synthetic.py` (needs Pillow with raqm).
