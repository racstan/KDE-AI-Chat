# Development

## Run the widget without touching your desktop

```bash
scripts/dev-run.sh [seconds] [screenshot.png]
```

- Installs the working tree as `org.kde.plasma.kdeaichat.dev` into a sandbox under `build/dev-run/sandbox/` (its own config, data and cache folders).
- Opens it in a window with `plasmawindowed`, with the chat view open.
- Saves a screenshot to `build/dev-run/screenshot.png`, then closes it.
- Prints any QML warnings from the widget's files, and exits 1 if there are any.
- With `QT_QPA_PLATFORM=offscreen` no window is opened at all (no placement, no screenshot): only the warnings check runs.

Your real widget, its settings and your chats are never read or changed. KWallet is the real session wallet, because it's a system service. The sandbox resets every run; use `DEV_KEEP=1` to keep chats between runs.

To send one **real message** through the widget's own send path (in the sandbox):

```bash
scripts/dev-send.sh openrouter openrouter/auto ["message"]
```

It copies that provider's key from your KWallet folder `KDEAIChat` into the dev folder `KDEAIChat-dev` inside D-Bus (never printed), has the widget type and send the message itself (`DEV_SEND_MESSAGE`, see `scripts/dev-run.sh`), prints the conversation, and deletes the dev folder afterwards.

To run **one real scheduled prompt** headless (what a schedule's systemd timer starts), into the sandbox chat while the dev widget is open:

```bash
scripts/dev-schedule-e2e.sh nvidia nvidia/nemotron-3.5-bolt-e4b ["message with {{date}}"]
DEV_TIMER=1 scripts/dev-schedule-e2e.sh ...   # also once from a transient, test-named systemd timer
```

It calls `kde_ai_helper.py run_schedule <id>` with the sandbox's folders (`KDEAICHAT_WALLET_FOLDER=KDEAIChat-dev`, units in the sandbox, `systemctl` a no-op), then prints the run history, the chat file and the inbox (empty once the open widget merged the run). The key is handled as in `dev-send.sh`. Only one dev widget can run at a time (plasmawindowed is single-instance per applet id), so the script refuses to start while another one, e.g. another worktree's, is open.

To try the schedule editor's **"Describe when"** with a real model (in the sandbox; nothing is saved):

```bash
scripts/dev-describe.sh nvidia nvidia/nemotron-3.5-bolt-e4b "weekdays at 9 and Sunday at noon" ["answer to its question"]
```

It copies the key the same way, opens "Schedule a message…", runs the sentence, prints the model's answers and the rules with their preview, and saves the editor (only the widget's own item) as `build/dev-run/describe-question.png` / `describe-rules.png`. Dev runs keep systemd units in the sandbox (`KDEAICHAT_UNIT_DIR`, and `KDEAICHAT_SYSTEMCTL=true`), so saving a schedule there never creates a real timer.

To make **one real picture** with AI Horde (anonymous, no key) through the `/image` path:

```bash
scripts/dev-image.sh ["prompt"] [seconds]
```

It switches AI Horde on in the sandbox, runs `/image` once, then prints the chat and the saved image files. Each run is a real job on a community service (the prompt is seen by a volunteer and anonymous images are shared with LAION), so use a harmless prompt and keep runs rare.

The agent modes have their own end-to-end runs, which need no model credit:

```bash
scripts/dev-opencode-e2e.sh            # OpenCode mode against scripts/dev-opencode-mock.py
scripts/dev-pi-e2e.sh ["message"]      # Pi mode; `pi` is scripts/dev-pi-mock.py replaying a real capture
PI_E2E_REAL=1 PI_E2E_SECONDS=150 PI_CODING_AGENT_DIR=/path/to/test-config \
    scripts/dev-pi-e2e.sh "message" ollama qwen3:8b   # the real `pi`, e.g. on a local Ollama model
```

Each prints what the agent was asked and the saved chat. For the real-Pi run, a test config folder with a `models.json` pointing at Ollama keeps your own `~/.pi/agent` out of it (see Pi's `docs/models.md`).

To make the **screenshots, GIFs and demo video for the docs** (`docs/media/`):

```bash
scripts/dev-media.sh [light|dark|both]       # windowed on your second monitor, or QT_QPA_PLATFORM=offscreen
```

Per theme it resets the dev sandbox, seeds made-up demo data (`scripts/media/seed.py`: six chats, memories, a schedule, templates, you are "Alex" and the AI "Nova") in a sandbox home (`build/dev-run/sandbox/home`, passed to `dev-run.sh` as `DEV_HOME`, so the widget shows `~/.local/share/kdeaichat` and the demo project `~/Projects/kdeaichat`, never your own paths), writes a Breeze Light or Dark `kdeglobals`/`plasmarc` into the sandbox (with `QT_QPA_PLATFORMTHEME=kde`), starts a fake OpenAI-compatible server (`scripts/media/mock_openai.py`, so no key, network or model), and runs the widget with `scripts/media/MediaTour.qml` (injected by `dev-run.sh` when `DEV_MEDIA_TOUR=1`). The tour saves only the widget's own items with `grabToImage` (never the screen), 460x640 logical px at ratio 2:

- `docs/media/<state>-<light|dark>.png`: the chat states, the settings pages (created inside the widget, so they show the sandbox data) and the extra states of `MediaExtras.qml`. A state that can't be reached is logged as `MEDIA_SKIP <name>: <why>` and left out; a failure of a main state exits 1.
- light only: frame sequences in `build/media-frames/<flow>/`, turned by ffmpeg (`scripts/media/encode.py`) into `send-message.gif`, `search.gif`, `incognito.gif`, `commands.gif` and `demo.webm`.

Every output is overwritten on a rerun. Logs: `build/dev-media-<theme>.log`. The generated media is not committed from a scratch run.

To try the widget on your real panel instead:

```bash
./install.sh && systemctl --user restart plasma-plasmashell.service
journalctl --user -u plasma-plasmashell -b --no-pager | grep kdeaichat
```

## Tests

```bash
pytest -q                                   # everything (Python, JS via node, QML)
pytest tests/test_security.py -q            # one file
pytest tests/test_security.py::test_name -q # one test
pytest -q tests/test_qml.py                 # only the QML suite
```

- **Python and JS:** JS modules are tested by loading the `.js` source into `node` (`tests/js/*.test.js`, all run by `tests/test_js.py`), so `.js` files must stay plain JavaScript with no QML `.import` lines.
- **QML:** `tests/qml/` runs offscreen with Qt 6's test runner.
  - `tst_components_load.qml` compiles every shipped QML file, so a component that would fail to load in Plasma fails here.
  - New component tests extend `HarnessTestCase` to get `screenshot(item, name)`, which saves to `build/qml-screens/`, and a fake `plasmoid.configuration`.
  - Requires `qmltestrunner6` (openSUSE/Fedora) or `/usr/lib/qt6/bin/qmltestrunner` (Arch/Debian). The plain `qmltestrunner` on some distros is the Qt 5 one.
  - Each `tst_*.qml` file runs in its own `qmltestrunner`, several at once (half the CPU cores, at most 6). Set `QML_JOBS=1` to run them one after another, or another number to change how many run together.

## Checks CI runs

CI runs on **GitHub Actions** (free for this public repository). The workflow is `.github/workflows/ci.yml` and runs on every push and on pull requests to `master`; see the runs with `gh run list` or on the repository's Actions tab.

- `test`: pytest on Python 3.11, 3.12 and 3.13 (`ubuntu-latest`), file sizes and the package manifest.
- `qml`: QML tests and the qmllint ratchet in an `archlinux:latest` container that installs Qt 6, Kirigami and Plasma 6 (Ubuntu only has Plasma 5). The packages are the same as in `ci/arch-plasma/Containerfile`, which builds the same setup as a local image for running the job on your own computer (below):

```bash
podman build -t localhost/act-arch-plasma:latest ci/arch-plasma
```

| Check | Command | Rule |
|---|---|---|
| Tests | `pytest -q` | Must pass on Python 3.11–3.13. |
| QML tests | `REQUIRE_QML_TESTS=1 pytest -q tests/test_qml.py` | Run in the Arch container (Plasma 6), because Ubuntu only has Plasma 5. |
| qmllint ratchet | `scripts/qmllint_ratchet.py` | Each QML file's warning count may only go down. After fixing warnings, run with `--update` **inside the CI container** (counts depend on Qt and module versions). |
| File sizes | `scripts/check_file_sizes.py` | Source files are limited to 400 lines; the big files listed in `scripts/file_size_allowlist.json` may only shrink. Use `--update` after splitting a file. |
| Package | (inline in `ci.yml`) | The built `.plasmoid` contains every tracked file. |

To reproduce the CI QML job without pushing:

```bash
podman run --rm -v "$PWD":/src:Z -w /src -e REQUIRE_QML_TESTS=1 localhost/act-arch-plasma:latest bash -c '
  pytest -q tests/test_qml.py && python scripts/qmllint_ratchet.py --qmllint /usr/lib/qt6/bin/qmllint'
```

## Design notes

How the larger parts were designed: [schedules](plan/05-scheduling-design.md), [OpenCode 2](plan/08-opencode-v2.md), [prompt caching](plan/09-prompt-caching.md), [background tasks](plan/09-topics.md) and [AG-UI](plan/10-ag-ui.md).
