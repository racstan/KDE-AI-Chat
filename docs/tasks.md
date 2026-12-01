# Background tasks

A background task hands a longer job to its own worker: "research the best terminal fonts and summarise", "fix the failing test in this project". The task has its own notes, keeps working **after you close the chat**, and its result comes back to the chat it started from, with a notification.

The feature is **off until you turn it on**: Settings → Features → **Background tasks**. A task can send many requests to your AI provider, which is why it is not on by default. Turning it off stops every running task and hides the buttons and the `/task` command; your tasks and their notes are kept and come back when you turn it on again.

## Start a task

- Type what the task should do in the message box and press **Run as background task** (the small checklist button next to Send), or
- type `/task research the best terminal fonts and summarise` and press Enter.

The chat says where the task works and that the result comes back there. An **incognito chat can't start a task**: a task is saved on this computer.

## What a task does, by mode

| Chat mode | What the task does |
| --- | --- |
| Direct | Works in a loop of requests to your provider. It may use the tools of **Settings → Tools** (your MCP servers, web search, reading web pages) and has one tool of its own, `task_note`, to write notes. Only tools you already chose **Always allow** for run by themselves. For any other tool the task **pauses** and shows "Needs you". |
| OpenCode | Works in its own OpenCode session (not the chat's). It works in the chat's project folder when the chat has one (the chat tells you which), otherwise in a scratch folder inside the task's folder. A permission request from OpenCode pauses the task the same way. |
| Pi | The same, in its own Pi session. |

When a task needs you, the dot on the panel icon turns yellow-orange. Open **⋮ → Background tasks…**, open the task and press **Allow** or **Deny**. Nothing is ever approved by itself: if nobody answers within 30 minutes the task stops (you can retry it), and a refused tool is reported to the AI, which then carries on without it.

## The Tasks list

Open it from the chat's **⋮ menu → Background tasks…**. Each row shows the title, the state, the mode and model, how long it ran and what it is doing. The states are *Waiting*, *Running*, *Needs you*, *Done*, *Failed* and *Stopped*.

- **Open**: the request, the answer, the approval card, the notes and the last log lines, and a button to go to the chat.
- **Stop**: ends the task (a waiting task simply never starts).
- **Retry**: runs the task again. An OpenCode or Pi task goes on in its session; a direct task starts over with its notes.
- **Remove**: deletes the task, its notes and its log, after asking.

## Notes

Every task has a notes file. The task can add to it with `task_note`; you can edit it in the task's detail view (**Save notes**). On every run the notes are put in front of the request, so a retry knows what was already found. Only the newest 8,000 characters are sent (the file may be up to 64 KB). Notes never go to other chats or into your memories.

## The result

When a task ends, a message appears in the chat it started from: the task title, how it ended and the answer (shortened after 4,000 characters), and a notification says "<title> is ready" (or failed, or stopped). **The notification never contains the answer.** If the chat was deleted meanwhile, you only get the notification.

## Limits

To keep a task from running away, these limits apply (the same for every task):

| Limit | Value |
| --- | --- |
| Tasks running at once | 2 (more wait and start when one ends) |
| Run time of one task | 30 minutes (time spent waiting for your approval does not count) |
| Model requests of one task (direct mode) | 40 |
| Text a task may write (direct mode) | 400,000 characters |
| Waiting for one approval | 30 minutes |

A task that reaches a limit stops, says so, and can be retried.

## How it works

Each task runs as its own process, started with `systemd-run --user` (a transient unit named `kdeaichat-task-<id>`; without `systemd-run` a detached process is used). It therefore **keeps working when plasmashell restarts or the popup is closed**. Tasks that were running when the computer stopped are shown as *Failed: interrupted* and can be retried. The tasks live in `~/.local/share/kdeaichat/tasks/<id>/` (`task.json`, `notes.md`, `log.jsonl`), with private permissions. The widget only shows them: while a task is active it reads the list every few seconds, and while none is active it does nothing.

The API key is read from KWallet by the task's own process, as for scheduled prompts. If KWallet is locked, the task fails with a message and can be retried.

## For developers

The design is in [plan/09-topics.md](plan/09-topics.md). The pieces: `kdeaichat/task_store.py` (folders, notes, limits), `task_control.py` (start, stop, queue, `task_sync`), `task_run.py` (the process each task runs), `task_direct.py` and `task_agents.py` (the three modes), `task_approval.py` (the waiting request), `task_deliver.py` (the chat message and the notification); in the widget `chat/Tasks.qml`, `TaskList.qml`, `TaskRow.qml`, `TaskDetail.qml` and `Tasks.js`. Tests: `tests/test_task_*.py`, `tests/js/tasks.test.js`, `tests/qml/tst_tasks.qml`.
