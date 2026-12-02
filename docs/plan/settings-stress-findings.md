# Settings stress test: findings (2026-12-02)

**Status (2026-12-02): all fixed**, and every stress test passes without an expectFail/skip/xfail marker.
Kept as they are, on purpose: 5 (Enter in a number box presses OK: KDE's own behaviour) and 33's
provider headers in plain config (only built-in presets set headers; secrets go in the API key field,
which is in KWallet). 14 (memory per Settings open) was measured: the growth is Plasma's Settings window
(the same with a near-empty page) and levels off; the widget now stops the bursts that made many hidden
windows (chat/SettingsOpen.js). Not reproduced, so not changed: the "uneven line spacing" note in 25.
Finding 10's "Valid JSON: 3 servers" count for unusable entries is also still open (low).

How it was tested: the real sandboxed widget (`scripts/dev-run.sh`, sandbox config, dev wallet folder
`KDEAIChat-dev`) running under XWayland inside a nested Xephyr display on the small monitor (DP-3),
driven with xdotool; screenshots and logs in `build/stress/<timestamp>/`. Plus offscreen stress tests
(`tests/qml/tst_stress_*.qml`, `tests/test_stress_*.py`) written by a helper.

Severity: **high** = wrong behaviour or data loss a user will hit; **medium** = broken in a less common
path; **low** = cosmetic or log noise.

## Connection

1. **high — "There's no API key" is shown when the key is fine but the model is missing.** Add provider →
   Other OpenAI-compatible → name, URL, API key, no model → Save → Use by default → Apply → send: "There's
   no API key for <name> yet". The key is in KWallet and Check setup agrees ("has no model chosen").
   Cause: `SendController.qml:157` builds "Missing: model. Please open Widget Settings … to set your API
   key or model.", and `chat/ErrorText.js:85` tests `/missing:.*api key/i`, which matches the words "API
   key" in that boilerplate. Any missing setting is reported as a missing key. Screens: `w5.png`, `k4.png`.
2. **medium — A provider can be saved with no model** ("no model set") and made the default; nothing warns
   until a send fails (with the wrong message above).
3. **low — Error text renders the provider name as Markdown**: backticks in a name vanish in the
   "Something went wrong" card (`` `x` `` shows as `x`), while the same name is plain text in Settings.
4. **low — Log noise at startup:** `Menu.qml:30:26: TypeError: Cannot read property 'width' of null`
   (Plasma's Menu with no parent yet) and a stray `qml: 0` console line.

Works well: a `javascript:` URL is refused with a clear message; an unreachable server gives
"Could not fetch models from 127.0.0.1:9."; hostile names (quotes, `$(id)`, `<b>`, RTL, emoji, 90 A's)
show as plain text and elide in lists.
5. **low — Enter in a number box presses OK** and closes Settings (KDE default behaviour, noted only
   because the next keys then go to the chat's message box).
6. **low — Scrolling the page with the mouse wheel changes the time-limit box** when the pointer passes
   over it (60 → 55 → 50 while scrolling the Connection page).

## Features

7. **medium — `ModeSync.qml` pollutes the widget's settings map.** `chat/ModeSync.qml` is a `Connections`
   whose target is `plasmoid.configuration` (a property map) and which also holds ordinary functions and
   properties. Qt looks up each of its members on the target, and the property map creates a key for
   each: `apply`, `applyOpenChat`, `chooseWorkspace`, `effectiveConfig`, `newChatMode`,
   `newChatWorkspace`, `chatChanged`, `_appliedSessionIdChanged`. Every settings page then gets
   `cfg_apply…` initial properties (dozens of "Setting initial properties failed" lines per page) and,
   after turning every feature on and pressing Apply:
   `ModeSync.qml:90: ReferenceError: sync is not defined` (the AG-UI switch handler).
   Fix: keep only `on…` handlers in a Connections; move the logic to a QtObject around it.
8. **low — Code reads settings that main.xml doesn't declare:** `mimoModel`, `moonshotModel`,
   `qwenModel` (they become empty ghost keys of the same map).

Works well: switches toggled 21 times each land in the right state; Apply with every feature on adds
the mic, attach, screenshot and clipboard buttons to the message box with no other warnings.

## Chat

9. **medium — A file is accepted as the default workspace folder.** Chat → Default workspace for new
   chats: `/nonexistent/../../etc/passwd` is taken without a word; after Apply a new chat shows
   workspace "passwd". Nothing checks that the path exists or is a folder (OpenCode/Pi would then be
   started in it). Screen: `ch3.png`.

## Tools

10. **low — Server check messages:** broken JSON says "Not valid JSON: JSON.parse: Parse error" (a
    developer message; could say where). "Valid JSON: 3 servers" is shown for a list where two entries
    are unusable (`"url": "ftp://x"`, an empty `{}`); only Check servers says so (and says it well).

## Personality

11. **medium — "About you" and the other long fields are cut without notice.** About you takes 50,000
    characters (no limit in the box), but only the first 600 are sent (`Personality.LIMITS.userAbout`;
    Always/never 800, AI personality 800). The name boxes do stop at their limit. Either limit the box
    and show a counter, or say how much is used.

## Memory

12. **high — Enter in "Add a memory" closes Settings when nothing is added.** With a blank or duplicate
    memory typed, Enter is not taken by the field and presses the dialog's OK: Settings closes, and the
    next keys go to the chat's message box (my next test lines were sent as chat messages). A memory
    being saved at that moment is cut off: `QProcess: Destroyed while process ("/bin/sh") is still running.`
13. **medium — Memories can be added while Memory is off** (the page says it is off, but the add field and
    button work). Probably fine (notes are kept), but the button could say they won't be used yet.

## Settings dialog (all pages)

14. **high — Settings leaks memory every time it opens.** Each open builds every page again and the old
    ones are never freed: opening and closing Settings 10 times from the toolbar adds about 80 MB to the
    widget for good; pressing a chat card's "Open settings" while Settings is open adds 10 to 50 MB per
    press (380 MB → 790 MB in 20 presses), never given back.
15. **high — Seen once: 173 hidden Settings windows, 5 GB of memory, 100 % CPU, Settings would not open
    any more.** After Settings had been closed twice by Enter (12) and the chat's "Open settings" button
    had the keyboard focus while about 165 spaces were typed. The widget then spent a full core destroying
    the windows one by one (about 1 a second). Not reproduced on a fresh widget with 10 presses; the leak
    in 14 is the reproducible part. Log: `qml-run1.log` (67,000 lines).
16. **low — Check setup suggests "For Ollama, the command is: ollama serve"** for any local-address
    provider, also a custom one that isn't Ollama.
17. **low — Helper commands are killed when Settings closes or a check is re-run:** six
    `QProcess: Destroyed while process ("/bin/sh") is still running.` lines after Check setup.

## Schedules

18. **medium — Names are shown as HTML.** A schedule named `"; touch /tmp/PWNED; echo " 😀 <b>x</b>` shows
    a bold **x** in the list and in History (the tags are interpreted). Nothing runs (the timer file has
    only the id; no /tmp/PWNED), but a name like `<img src=...>` would be rendered too. Use plain text.
19. **low — Save stays enabled for an out-of-range cron line.** `99 25 32 13 8` shows "Not valid yet:
    cron value 8 is out of range 0-7" and Save is still clickable; the helper then refuses ("Not saved").
    The message names only the last bad field (99, 25, 32 and 13 are wrong too). Five-field and
    every-15-minutes checks work.
20. **low — A refused save's red "Not saved" box stays** after the rule is fixed, and pushes Save down.
21. **low — "Add time" after an invalid time adds another invalid time** (`25:99` → `02:99`).

Works well: `25:99` is marked red with a tooltip; `;`-style cron is refused; the timer file
(`OnCalendar=` lines, `Persistent=true`) is correct; the DST warning shows for times in 02:00–03:00.

## Voice

22. **medium — "Looking for Speech Note…" never ends and "Check again" stays disabled** (over 40 s,
    Speech Note is installed). Partly the dev sandbox (it changes XDG_DATA_HOME, which hides user
    Flatpaks), but the page should time out and say it wasn't found. A `QProcess: Destroyed` line
    appeared when Apply rebuilt the page, so the probe may be killed and never answered.
    Dictation was not turned on (it would start Speech Note / the microphone path).

## Appearance

23. **low — A blank (spaces only) widget name is accepted**; the window keeps "KDE AI Chat", so
    probably fine, but the field could refuse it. Text size refuses 1000 % (back to 100 %).

## Desktop integration

24. **low — Files stay behind if the widget is removed with an integration on** (the page says so).
    Turning all integrations on and off removed every file in the sandbox; the real shortcuts were
    not touched by the test widget.
25. **low — Uneven line spacing** in some help texts (Desktop integration intro and Actions, Features →
    Watch web pages): about twice the normal line height.

## Storage

26. **medium — Import reports success when nothing was imported:** a ChatGPT export with one usable
    conversation (and malformed ones) says "Imported 0 chats, 0 already there" in green. It should say
    nothing usable was found (and why). A `../../` entry in the zip was ignored (good).
27. **low — Import errors are raw Python messages:** "Unterminated string starting at: line 1 column 31
    (char 30)". And the result box appears below the visible area; the page doesn't scroll to it.
28. **low — Sizes are disk blocks:** one short memory shows as "4.1 KB".

## Support

Nothing found (links not opened).

## How to simplify the widget (proposals)

Measured: 13 settings pages, 190 saved settings, 22 feature switches, 4 chat modes, about 60,000 lines
of code in 381 files.

1. **Hide the page of a feature that is off.** Voice, Spending, Schedules (and its Watches), Memory, Tools,
   Desktop integration today show an "X is off, turn it on in Features" box. Show the page only when its
   feature is on: with the new defaults a fresh install would show about 7 pages instead of 13.
2. **Merge small pages.** Support → an "About" section of Storage (or Plasma's own About page);
   Personality + Memory → "You and the AI"; Spending → part of Chat or its own page only when on.
3. **Fewer, plainer settings.** Many of the 190 are expert knobs (time limit, earlier messages sent,
   keep-ready time, alert share, code colours, spacing...). Keep the common ones visible and put the
   rest under one "More options" fold per page (KDE HIG allows that), with good defaults.
4. **Modes.** Four modes (direct, OpenCode, Pi, AG-UI) each have their own settings and code. AG-UI is
   already a Features switch; make OpenCode and Pi switches too (off by default), so a direct-only user
   never sees them. Also drop the OpenCode 1 path once OpenCode 2 is common.
5. **Chat toolbar.** Seven buttons (history, pin, settings, new, incognito, info, menu): move pin,
   incognito and info into the ⋮ menu; keep history, new chat, settings.
6. **Remove old migration code** after a few releases (the 23 historical key settings declared in
   main.xml only for migration, the old schedule daemon migration, the KaiChat wallet folder).
7. **One error card.** Replace raw/internal messages ("JSON.parse: Parse error", Python decode
   messages, "Cannot send message with …") with one plain sentence plus "Show details".

## Offscreen stress tests (helper, `tests/qml/tst_stress_*.qml`, `tests/test_stress_*.py`)

Each bug below is a test marked expectFail/skip/strict xfail, so fixing it flips the test. Numbers
continue the list above.

- **29 medium (Spending)** — a budget above 1e12 silently **deletes** that provider's existing budget
  (setBudget stores it, serializeBudgets drops it). Also: `0x10` saved as $16; "1,000" read as $1;
  an unreadable budget is erased with no message; `__proto__` key throws in the QML engine.
- **30 medium (Memory)** — delete two memories quickly, then Undo: only the last comes back, the first
  is lost (`lastDeleted` holds one). Also a saved budget 1..199 shows 200 but saves unchanged;
  `memory_add` with `created=1e999` raises OverflowError.
- **31 medium (Storage/backup)** — `backup_restore` crashes (TypeError) on a schedule whose id is a list,
  after chats and memories were already restored, and sends no reply. Also accepts messages `[1,2,3]`;
  writes attachments through a planted symlinked `attachments/` folder.
- **32 medium (Chat)** — a saved "earlier messages" limit above 99 is clamped and written back on OK
  without the user touching it. Templates: duplicate names, empty text, 10,000-char names allowed;
  `remove(-1)` deletes the last one; a null template entry throws on every row; "Reset this page"
  misses "Ask before leaving an incognito chat".
- **33 medium (Connection)** — `http://localhost` / `http://127.0.0.1` / `http://[::1]` without a port are
  not treated as local, so a key is demanded for a local server; duplicate provider ids both kept;
  custom `headers` (e.g. Authorization) are stored in plain config, not KWallet.
- **34 medium (Tools)** — the SearXNG address is saved with no check (`javascript:`, `file://`, a bare
  word); null replies throw TypeErrors (ConfigTools.qml:137, ToolsCheck.js:17).
- **35 medium (Desktop)** — a KRunner word with quotes/backslash passes the page but the helper rewrites
  it to "ai": page and saved setting disagree. Emptied quick-action name saves "Rewrite"; instruction box
  takes 2,500 chars but saves 2,000.
- **36 low (Personality)** — avatar path over 1,024 chars ignored silently; malformed `%` escape throws
  URIError; trailing spaces saved.
- **37 low (Voice)** — `validateHttpUrl` accepts U+202E and 10,000-char addresses.
- **38 low (Appearance, Chat)** — at 420 px wide the pages are cut off on the right; saved text size
  outside 50–200 shown clamped but not saved.
- **39 low (Storage)** — "1000 KB" instead of "1 MB"; lone-surrogate path makes Open folder do nothing;
  odd `storage_usage` answers throw TypeErrors.

Held up: the schedules helper (88 tests), memory add/update/delete fuzz and corrupt stores, cfg_
declarations vs main.xml, 101× rapid toggling of every Features switch.
Not covered offscreen: the Connection and Schedules QML pages, watch_/task_/kdeconnect/import_chats
helper commands.
