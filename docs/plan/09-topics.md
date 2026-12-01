# Phase 9 design: background tasks ("topics")

Status: design for review, no feature code yet. Goal: hand a longer job ("research X and summarise", "fix the
failing test in project Y") to its own task. The task has its own chat and notes, keeps running after the popup
closes, and its result comes back to the chat it came from with a notification. A Tasks list offers stop, retry
and open. Ideas taken from OpenMuse (topics with notes) and OpenFuse's Activity view (one list of what is running).

## What exists today (short)

- **Replies in the widget.** A direct, OpenCode or Pi reply runs inside plasmashell (`DirectRequest.qml`,
  `OpenCodeMode.qml`, `PiMode.qml`), so closing the popup does not stop it; `PartialSave.qml` saves an unfinished
  reply every 20 s. A plasmashell restart kills it. Only one reply per chat runs, driven by that chat's UI.
- **Scheduled runs** (`kdeaichat/schedule_*.py`) already run with no widget: a systemd user timer starts
  `run_schedule`, which runs the prompt in the chat's own mode (direct: one request, **no tools**; OpenCode: own
  session over HTTP, permissions rejected; Pi: through the Pi bridge, dialogs refused), writes the reply into the
  chat file plus an `inbox/` copy, and notifies (`schedule_notify.py`: through the widget when plasmashell runs,
  directly over D-Bus otherwise). `ScheduleInbox.qml` merges inbox files by run id.
- **Ask inbox / panel status.** `ask_inbox.py` is a runtime-dir folder of one-shot JSON requests watched by
  `AskInbox.qml`. `PanelStatus.js` is a pure state (requests, replies, errors, working) with priority
  needs > error > working > reply.
- **Feature registry.** `Features.js` + `main.xml` + `Prefs.js` + `ConfigFeatures.qml`; rule s1: off means UI,
  commands and background work are gone, data is kept.

## 1. Where a task runs: recommendation = detached helper process

| | In the widget (plasmashell) | Detached helper (like schedules) |
|---|---|---|
| Survives a plasmashell restart | no | **yes** |
| Several at once | competes with the open chat; one reply per chat UI | **independent processes** |
| Agent modes | reuses today's UI code, only while the shell lives | OpenCode and Pi already have headless runners (`schedule_opencode*.py`, `schedule_pi.py`) |
| Tool approvals with nobody watching | cards exist but nobody sees them | needs a new approval path (below) |
| New code | little | a Python runner plus a task store |
| A stuck task | slows the shell | a process we can kill |

Recommended: **a detached helper**. `kde_ai_helper.py task_start <id>` launches `kdeaichat.task_run` with
`systemd-run --user --collect --unit=kdeaichat-task-<id>` (no unit file to install; `systemctl --user stop` also
kills the child agent processes). Fallback when systemd-run is missing: a detached
`Popen(start_new_session=True)` with a pid file checked against the recorded command (same pattern as `procs.py`
and `tool_bridge.py`). The runner reuses `schedule_context` (mode, provider, model, key from KWallet), the three
`schedule_*` runners and `schedule_notify`. The widget never runs the task; it only shows state and answers.

Cost: the direct runner needs its own tool loop (scheduled direct has none today). It talks to the existing tool
bridge over loopback with its token, so MCP servers and web tools are the same ones the widget uses, under the
same settings (`webFetchEnabled`, tool allow-lists).

## 2. What a task can do, per mode

- **OpenCode / Pi:** the task gets its **own session**, not the chat's (a long job must not fill the main
  conversation's context). OpenCode: a new session in a task folder, or in the chat's project folder; Pi: bridge
  session `task-<id>`. The session id is kept in the task file, so **Retry continues** the same session or starts
  fresh on request. Permissions and dialogs: instead of rejecting (the scheduled behaviour) the runner records a
  *pending request* and waits, as below.
- **Direct with tools:** a loop of model call, tool calls, results, capped at 40 rounds. Tools the user already
  allows "always" in Settings → Tools run without asking. Any other tool call needs approval: the runner writes
  `pending.json` (tool, argument summary, id) into the task folder and **pauses** (state `needs you`, no tokens
  spent). The widget's folder watcher (same technique as `AskInbox.qml`) sees it and calls
  `PanelStatus.requestOpened` for the task, so the panel dot shows "needs you"; the Tasks list shows an Allow /
  Deny card; the answer goes to `answer.json` and the runner resumes. With no widget running, the runner sends a
  desktop notification "needs your OK". No answer within 30 min (setting) ends the task as `stopped: no answer`
  (Retry possible). Nothing is ever auto-approved.
- **Direct without tools:** one request like a schedule, with the task's notes and a longer output cap.
- The mode is taken from the chat at start and stored; it never changes mid-task.

## 3. Task notes

One Markdown file per task: `~/.local/share/kdeaichat/tasks/<id>/notes.md`, beside `task.json`, `log.jsonl`
(events, capped), `pending.json`, `answer.json`. The model can add to the notes with a built-in tool
`task_note(text)`; the user edits them in a text box in the task's detail view (saved on blur) or with their
editor ("Open notes"). On every run (first or retry) the notes are **prepended to the context** as a "Task
notes" block, newest part kept, limit 8 000 characters (the detail view says "oldest part not sent" when cut).
Hard file cap 64 KB; `task_note` refuses beyond it. Files are 0600. Notes never go to other chats or to global
memory.

## 4. Result delivery

- On `done` the runner appends a summary message (task title, status, final answer up to 4 000 characters, "open
  task for the full log") to the **chat the task came from**, through the existing `schedule_chat` writer (lock
  plus `inbox/` copy merged by `ScheduleInbox.qml` by run id), so nothing is lost if the widget is closed. A failed
  or stopped task adds a one-line status message the same way.
- Notification through `schedule_notify` (widget notifier when plasmashell runs, D-Bus otherwise); a click opens
  the chat. The panel dot shows "new reply" (`replyFinished`) or "error" (`failed`).
- **Incognito:** an incognito chat cannot start a task (button and `/task` hidden, and `task_start` refuses chat
  ids matching `s-incognito-*`). So no incognito content is stored or announced.
- Notification text carries the task title only, never answer text.

## 5. Tasks list and starting a task

- **Where:** a "Tasks" entry in the chat header menu opens a panel over the chat (like `ScheduleOverlay.qml`),
  with a count badge while any task runs or needs you. No new top-level tab.
- **States:** queued, running, needs you, done, failed, stopped. A row: title, mode/model, state, elapsed, last
  activity line (the Activity view idea), source chat.
- **Actions:** Stop (stops the unit; state stopped), Retry (continue the session or start fresh), Open (detail:
  log, notes editor, approval card, "go to chat"), Delete (after confirm). Finished tasks older than 30 days are
  offered for cleanup, never deleted silently.
- **Starting:** (a) "Run as background task" in the composer's send menu (typed text plus the chat's
  mode/provider/model/project), (b) `/task <request>` in `Commands.js`. Both add a "Started task …" line to the
  chat. v1 is text only (no attachments).
- **Limits** (defaults, editable on the Features page): 2 tasks at once (others `queued`; a lock file counts
  running ones across restarts); 30 min maximum run time (`stopped: time limit`); **cost guard**: at most 40 model
  calls and a cap on total output characters per task; hitting a limit stops the task, says so and offers Retry.
  First use shows a note: "a task can use many requests of your provider".

## 6. The switch

`backgroundTasksEnabled`, default **false** (heavy: sends data to the AI on its own). Registered in all four
places (`main.xml`, `Prefs.js`, `Features.js` group "tools", `ConfigFeatures.qml`). When off: no Tasks entry, no
menu item, `/task` neither listed nor run, no folder watcher, and **every running task is stopped** (the widget
calls `task_stop_all` when the key turns false and at start if it is off, so no unit lingers). Task folders and
notes are kept and reappear when it is turned on. `task_start` also refuses when the key is off (read through
`applet_config`), so a stale shortcut cannot start one.

## 7. Files, tests, steps

New Python (`kdeaichat/`, each under 400 lines): `task_store.py` (layout, state machine, locks, limits),
`task_run.py` (runner entry), `task_direct.py` (tool loop via the bridge), `task_agents.py` (OpenCode/Pi wrapper
with the approval path), `task_control.py` (start/stop/stop_all/approve commands, systemd-run), `task_deliver.py`
(summary and notification). Changed: `kde_ai_helper.py` (commands), `schedule_opencode*.py` / `schedule_pi.py`
(optional approval callback instead of reject), `applet_config.py`, `schedule_chat.py` (summary message kind).

New QML (`chat/`): `Tasks.qml` (store, folder watcher, helper calls), `TaskList.qml`, `TaskDetail.qml`,
`TaskApprovalCard.qml`, `Tasks.js` (pure helpers). Changed: `Commands.js`, `Composer.qml`, `PanelStatus.js/.qml`
(tasks feed needs/error/reply), `main.qml` (instantiate only; must not grow), `Features.js`, `main.xml`,
`Prefs.js`, `ConfigFeatures.qml`. Docs: `docs/tasks.md`, `docs/features.md`, Unreleased changelog.

Tests: `tests/test_task_store.py` (states, limits, notes cap, locks), `test_task_run.py` (fake provider and
bridge: done, tool loop, approval pause/resume/timeout, time limit, round cap), `test_task_control.py` (fake
`systemd-run`/`systemctl`, stop_all, switch off, incognito refusal), `test_task_deliver.py` (chat append,
notification never contains the answer), `tests/js/tasks.test.js`, `tests/qml/tst_tasks.qml` (list states,
stop/retry, approval card), and extended `test_features.py`, `test_prefs.py` and panel-status tests.

| Step | Estimate |
|---|---|
| 1. Switch in four places; entries hidden when off | 2 h |
| 2. `task_store`, layout, notes, limits, helper commands + tests | 4 h |
| 3. `task_control` (systemd-run, stop, stop_all, queue) + tests | 3 h |
| 4. Direct runner with tool loop via the bridge, approval pause/resume + tests | 6 h |
| 5. OpenCode / Pi runners, own sessions, retry-continue, approval path + tests | 6 h |
| 6. Delivery: summary, notification, incognito guard + tests | 3 h |
| 7. Tasks QML: list, detail, notes editor, approval card, panel status feed + tests | 7 h |
| 8. Docs, changelog, ratchet, CI run | 2 h |
| Total | about 33 h, 8 commits |

## Open questions for the main session

1. Mechanism: systemd-run transient units with a Popen fallback (recommended), or Popen only (simpler, but weaker
   when the session ends).
2. Direct tools without asking: only those already "always allowed" in Settings → Tools (recommended), or a
   per-task checklist at start?
3. OpenCode task folder: the chat's project folder when it has one (the "fix the failing test" case; shown plainly
   on the start confirmation), scratch folder otherwise. Recommended.
