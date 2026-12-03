# Hands-on audit (2026-12-03)

What was actually run on master (`b34303c`), what happened, and what to do about it. Everything ran in
the dev sandbox (own config, data and wallet folder `KDEAIChat-dev`) on the small monitor (DP-3) or
offscreen; the installed widget, real chats and real keys were not touched. AG-UI was not run (s12),
the microphone and sound were not used.

## 1. What was run

| Check | Command | Result |
|---|---|---|
| Full test suite (Python, JS through node, offscreen QML) | `pytest -q` | **1502 passed**, 146 subtests, 1 warning, 5 min 03 s |
| File sizes | `scripts/check_file_sizes.py` | OK; only `main.qml` (553 lines) is allowlisted |
| qmllint ratchet in the CI container | `podman run … localhost/act-arch-plasma … qmllint_ratchet.py` | **OK: 99 warnings in 237 files** |
| qmllint ratchet on this computer | `scripts/qmllint_ratchet.py` | Fails: `main.qml` 26 warnings vs baseline 23 (host Qt differs from the container; see H8) |
| Sandboxed widget start | `DEV_OUTPUT=DP-3 scripts/dev-run.sh 10` | Starts, first-run screen shown, "No QML warnings" |
| Live send (direct mode) | `scripts/dev-send.sh nvidia nvidia/nemotron-3.5-bolt-e4b "…what is KDE Plasma?"` | Correct one-sentence answer, 210 in / 17 out tokens, chat auto-titled |
| Incognito send | `DEV_INCOGNITO=1 scripts/dev-send.sh nvidia …` | Answered "ok"; **"incognito: nothing of it on disk"** |
| Unknown model | `scripts/dev-send.sh nvidia nvidia/no-such-model-xyz "hi"` | Error card with the raw HTTP 404 (H3) |
| Helper with bad input | `kde_ai_helper.py` with no command, an unknown command, non-base64 payload, an empty memory | Clear refusals ("Unknown command", "Only base64 data is allowed"); empty memory is not added |
| Helper storage report | `kde_ai_helper.py storage_usage` on an empty data folder | Correct JSON, every item `exists: false` |

## 2. What works well

- The test suite is broad and green; the QML part runs in parallel and finishes in minutes.
- Direct mode end to end: send, streaming, token counts, auto-title, status line "NVIDIA NIM · online".
- Incognito really leaves nothing on disk.
- The first-run screen finds local servers (Ollama with 6 models was found in the sandbox) and
  lists online services.
- The helper refuses malformed input without tracebacks.
- Lint warnings in the container are well under the baseline in many files (e.g. `TtsProbe.qml` 0 vs
  16), so the ratchet has room to tighten.

## 3. Findings

Severity: **high** = people will hit it and be stuck; **medium** = confusing; **low** = polish or
developer-facing.

| # | Sev | Finding | Evidence | Suggestion |
|---|---|---|---|---|
| H1 | medium | **On the first-run screen the status line says "OpenAI · online"** while nothing is set up yet (no key). It tells a new user they are connected. The message box and Send are also active under the setup list, so a message can be typed and sent into a provider without a key. | `build/dev-run/screenshot.png` after a clean `dev-run.sh`; log "provider list created with 1 providers" | Hide the status chip (or say "Not set up yet") and disable the box with a hint until first run is done or skipped. |
| H2 | medium | **The folder bar ("No workspace") shows on a brand-new direct chat** and on the first-run screen. For most people, who never use folders, it is an extra row of meaning-free UI. | Same screenshot | Show the folder bar only for OpenCode/Pi/ACP chats or once a default workspace is set (Layout setting exists but is on by default). |
| H3 | **high** | **Unknown model → raw HTTP error.** "Request to https://integrate.api.nvidia.com/v1/chat/completions failed (HTTP 404): 404 page not found", with the API URL as a clickable link, and only *Try again* (which will fail the same way) as the highlighted action. No *Change model* or *Check setup*. `chat/ErrorText.js:121-128` treats a bare 404 as "other" on purpose (a wrong URL looks the same). | Screenshot of the error card | For a bare 404 on the chat endpoint, say "The provider doesn't know this model or this address" and offer *Change model* and *Check setup*; make the fix the primary button (also UI audit U23). Don't link the API endpoint. |
| H4 | low | **"Today (2)"** as the day separator: the "(2)" (message count?) means nothing to a reader. | Live-send screenshot | Plain "Today", or put the count in a tooltip. |
| H5 | low | **A bare number "227" next to the attach button** (the context use while the model's size is unknown): no unit, no circle. | Live-send screenshot | "227 tokens" in the tooltip and a neutral ring, or hide until the size is known. |
| H6 | low | **The reply is labelled with the model id** ("nvidia/nemotron-3.5-bolt-e4b") rather than the AI's name; for new users it looks technical. | Live-send screenshot | AI name from Personality; model in the usage line (UI audit U29). |
| H7 | low | **Settings stress finding 4 is back (or was never filtered):** every start logs `Menu.qml:30:26: TypeError: Cannot read property 'width' of null` and a stray `qml: 0` line, while `dev-run.sh` reports "No QML warnings". The script only counts lines that name the widget's own files (`scripts/dev-run.sh:297`), so an error raised inside Plasma's components on the widget's behalf, or a bare `console.log`, is never reported. | `build/dev-run/qml.log` | Find the `console.log` that prints `0`; give the header menu a parent before first use; make `dev-run.sh` list ignored lines so they stay visible. |
| H8 | low | **The lint ratchet gives a different answer on this computer** (fails on `main.qml`) than in the CI container (passes). Running it locally, as `CLAUDE.md` suggests, sends people chasing non-problems. | Both runs above | Make `qmllint_ratchet.py` print "baseline is from the CI container's Qt X.Y; this is X.Z" and exit 0 with a note on a version mismatch, or document "run it in the container". |
| H9 | low | **The ratchet baseline is stale on the low side**: many files are far below it (`TtsProbe.qml` 0/16, `SttBackend.qml` 0/2, `WavPlayer.qml` 0/1). New warnings can creep back in up to the old count. | Container run | Re-record the baseline from the container now (`--update`), so it only goes down. |
| H10 | low | **Stale test pictures**: `build/qml-screens/` still holds pictures from removed tests (old voice engine pages: `config-voice.png`, `config-voice-neural*.png`, `config-dictation-parakeet*.png`, `config-voice-whisper-cpp.png`). | `grep` of `tests/qml` finds no test that draws them | Clear the folder at the start of `tests/test_qml.py` (the mockup run already does this for its own files). |
| H11 | low | **Test warning** in `tests/test_stress_backup.py::test_restore_duplicate_member_names`: Python's zipfile warns "Duplicate name: 'memory.json'". It is the test's own input, but it shows in every run. | pytest summary | `pytest.mark.filterwarnings` on that test. |
| H12 | low | The helper has no `--help`/command list: an unknown command says only "Unknown command: x". Fine for the widget; slows down debugging by hand. | `kde_ai_helper.py nonsense` | Print the command names on an unknown command (no payloads, nothing secret). |

## 4. Not tested by hand (and why)

| Area | Why not | Suggested hand test for the owner |
|---|---|---|
| OpenCode and Pi modes live | Need their servers; covered by mock end-to-end scripts (`dev-opencode-e2e.sh`, `dev-pi-e2e.sh`) and unit tests | Start one OpenCode and one Pi chat on the real panel; check a file edit asks for permission. |
| AG-UI | Owner tests it (s12) | — |
| Voice (read aloud, dictation) | No microphone or sound without the owner's OK | Turn on Read aloud with the system voice; play one reply. |
| KRunner, Dolphin, global shortcuts | Need the real desktop session | Turn on "Ask from KRunner", type `ai hello` in KRunner. |
| Schedules firing for real | Tests point systemd at a sandbox folder (`KDEAICHAT_SYSTEMCTL=true`) | Make a schedule for two minutes from now; check the reply and the notification. |
| Narrow panel popup on the real panel | Covered offscreen (`tst_composer_narrow`, `tst_popup_fit`) | Make the popup as narrow as it goes; check header and composer (UI audit U1, U30). |
| Touch screen | No touch device | Check whether message buttons appear on tap (UI audit U17). |

## 5. Suggestions

1. **First-run polish** (H1, H2): until a provider works, show no status chip, no folder bar,
   and no live message box: the setup list is the only thing on screen.
2. **Better error card** (H3): model/URL errors name the likely cause in plain words and make the fix
   the primary button.
3. **Keep the dev tools honest** (H7, H8, H9, H10): visible ignored warnings, a clear message when
   the host Qt differs, a fresh lint baseline, and a clean screenshots folder, so the next audit
   isn't misled.
4. **A scripted hands-on pass** that runs `dev-send.sh` for: a normal send, incognito, an unknown
   model, a wrong key and an unreachable URL, and stores the five screenshots side by side in
   `build/handson/`. It took about five minutes by hand here and catches what the offscreen tests
   can't: the real error text from a real provider.
