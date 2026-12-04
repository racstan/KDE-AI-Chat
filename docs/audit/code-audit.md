# Code audit: bugs, obsolete and duplicate code (2026-12-04)

Scope: the app code in `org.kde.plasma.kdeaichat/contents/ui/` on master `e005271`: about 40 000 lines of QML, JS and Python, not counting the vendored `mermaid.min.js` or the translations.

How it was done:
- **Unused code:** a script counted every QML property, function and signal, every top-level JS function and variable, every Python `def`, all 63 helper commands and all 210 `main.xml` keys across the app, `tests/` and `scripts/`. Each name with a single hit was then checked by hand with `grep -w`.
- **Duplicate code:** a script listed every run of 6 or more identical (normalised) lines that appears in two places.
- **Bugs:** two line-by-line reads by Sonnet helpers. One covered `backends/`, the send/receive path in `chat/`, the stores, `Security.js` and the provider checks. The other covered the Python helper package. The main session then checked each finding against the code. Findings that were not checked by hand are marked *(not hand-checked)*.

Already covered elsewhere and not repeated here: `docs/audit/*.md` (2026-12-03) and `docs/plan/dead-code.md` / `audit-1.4.0.md`.

Paths below are relative to `org.kde.plasma.kdeaichat/contents/ui/`. Severity: **high** means data loss, or people can't do the thing; **medium** means a wrong result people will hit; **low** means a rare case or harmless.

---

## 1. Bugs: QML / JS

| # | Sev | Bug | Where | Scenario | Fix |
|---|---|---|---|---|---|
| B1 | **high** | **Editing an assistant reply deletes every later message, with no Undo.** Edit is offered on assistant replies (`MessageActions.qml:113`). `saveEditedMessage` keeps only `messages.slice(0, i+1)` plus queued items for every role. Only a *user* edit is re-sent. It also always calls `invalidateActiveRequest(false)`, which aborts a reply that is still streaming. Editing a user message drops the later turns without `chat.messagesDropped(...)`, so no Undo is offered (regenerate does offer one, `MessageEdits.qml:116`). | `chat/MessageEdits.qml:40-70` | 20-message chat, fix a typo in reply 4: messages 5–20 are gone for good. | Non-user roles: replace the content in place and keep the rest; don't abort. User edits: call `chat.messagesDropped(sessionId, before)` first. |
| B2 | medium | **Any 400/422 that mentions "tool" or "function" turns tools off for that model until plasmashell restarts.** `_retryReason` matches `/tool\|function/i`, so the sticky `_rejectsToolsFor[model] = true` is never cleared. If it happens mid tool-loop, the retry resends tool_call/tool_result history with no `tools`, which providers reject. | `backends/DirectBackend.js:93-99`, `:343-346` | A too-large tool result, a bad MCP schema, or "tool_use ids without tool_result" gives a 400. From then on that model silently gets no tools. | Match only explicit "does not support tools / function calling" wording. Set the flag only on the first round. Give it an expiry. |
| B3 | medium | **Token counts are overwritten per tool round while cost is summed.** `usage.input/output/cacheRead/cacheWrite = event.*`, but `cost += event.cost`. | `chat/ReplyEvents.qml:145-153` | A 3-round tool reply (1000/50, 1100/200, 1300/100) is saved as 1300/100, so Spending under-counts. | Add up input/output/cache per round. Keep the last round's input separately for `contextUsed`. |
| B4 | medium | **The context limit can make the request start with an assistant message.** It keeps `configured + 1` messages from the end, and the 6 MB cut can also land on an assistant message. | `chat/DirectRequest.qml:95-112` | Limit 5 with u,a,u,a,u,a,u keeps a,u,a,u,a,u. Anthropic (and some others) answer 400. | After slicing, drop leading non-user messages. |
| B5 | medium | **A streaming request that gets a plain JSON body ends as "(empty response)".** With `stream: true`, a proxy that ignores streaming, or returns a JSON error with status 200, is fed to the SSE parser. No `data:` lines are found and the request ends as "complete". | `backends/DirectBackend.js:353-359` | LiteLLM or another proxy with streaming off: the user sees an empty reply and the real text or error is lost. | At readyState 4, if no SSE event was parsed and the body starts with `{`, handle it as a full response (or show `error`). |
| B6 | low | **Export cuts a message from a literal `<think>` to its end.** `clean()` strips `<think>…(</think>\|$)` from every text: user messages, code and tool output. | `chat/ChatExport.js:84` | A question about `<think>` tags, or code that contains one, is cut off in the exported file. | Strip only a leading `<think>…</think>` in assistant text. |
| B7 | low | **A tool call the user approved once can run twice.** On `status 0` (connection reset) the bridge is restarted and the call is resent, including `write`/`run` tools. Timeouts are already excluded. | `chat/ToolBridge.qml:266-279` | The bridge dies after `run_command` ran but before it answered: the command runs again. | Don't retry `write`/`run` kinds on status 0. Retry them only on 401/404. |
| B8 | low | **Parallel OpenAI tool calls that share an `index` are merged** *(not hand-checked)*. The key is `tc.index` whenever it is present. | `backends/DirectTools.js:160-171` | Some proxies send two calls with index 0 and different ids. They become one call with `{}` arguments. | Start a new call when `tc.id` differs from the stored id. |
| B9 | low | **Wallet load and write can race** *(not hand-checked)*. `_withWallet` has no queue, so a `load()` that read the list before a `writeMany` finished overwrites `keys` without the new key. | `store/Wallet.qml:122-177` | Save a key while the wallet is reloading: "API key missing" until the next reload. | Queue `_withWallet` calls, or ignore a load older than the last write. |

Checked and fine: ChatStore flush/dirty handling; the SSE parser (CRLF, split chunks, `[DONE]`); the AG-UI, Pi and ACP watchdogs; the Horde, Pollinations and ImageHttp backends; `Security.js`.

## 2. Bugs: Python helpers

Paths are in `kdeaichat/`.

| # | Sev | Bug | Where | Scenario | Fix |
|---|---|---|---|---|---|
| P1 | **high** | **`search_files` follows symlinks out of the workspace.** `read_file` checks the real path (`_inside`), but `search_files` opens every `os.path.join(folder, name)` without that check. Read tools need no approval. | `workspace_tools.py:143-168` | A cloned repo contains `link -> ~/.ssh/id_rsa`. A prompt-injected model calls `search_files` with pattern `.` and gets the key's lines. | Skip files whose `realpath` is outside the root (or skip symlinks). |
| P2 | medium | **`qsettings_ini.write_values` writes every updated key twice in files that already have `[General]`.** The first `[General]` header triggers `flush()` before the header is appended, and the keys inside the section are then rewritten again. | `qsettings_ini.py:169-190` | Each scheduled delivery, import, restore or `add_to_index` stores the whole messages JSON twice in `chat-*.ini` / `index.ini`. The helper reproduced it. Qt reads the file, so it is bloat, not loss, but chat files double in size. | Only flush when *leaving* `[General]`, or skip the flush for a leading `[General]` header. |
| P3 | medium | **A scheduled run stays "running" forever on an unexpected exception.** `_run_prompt` is not guarded. A malformed provider answer (non-dict `choices`, non-numeric usage) or `http.client.HTTPException` (`BadStatusLine`, `IncompleteRead`) escapes. | `schedule_job.py:66`, `schedule_direct.py:103-146` | The history shows "running" forever, `runCount` is not increased, no failure notice is sent, and limits/finish are skipped. | `try/except Exception` around `_run_prompt` → `"error: <Type>"`. Catch `HTTPException` in `post()`. |
| P4 | medium | **`ensure_bridge` for tools has no lock** (the Pi bridge has a flock). Two starts at once spawn two bridges. The loser's token is overwritten, and it runs unreachable with its MCP children until its idle timeout. `tool-bridge.log` is opened without 0600 and has no size cap, unlike `private_log`. | `tool_bridge.py:55-68` | Chat and Settings start the tool bridge together: an orphan bridge and MCP processes. | Copy the flock block from `pi_bridge.ensure_bridge`. Use `common.private_log`. |
| P5 | medium | **The ACP bridge can start two agents for one chat** *(not hand-checked)*. The lock is released between `agents.get` and `agents[chat_id] = agent`. | `acp_bridge_server.py:127-160` | Double send: two agent processes start, and the first is never stopped. | Reserve the slot under the lock. |
| P6 | medium | **`search_files` regex has no time limit (ReDoS)** *(not hand-checked)*. The regex comes from the model, and the bridge thread holds the GIL. `run_command` output is also unbounded. | `workspace_tools.py:140`, `:161` | Pattern `(a+)+$` over a long line freezes every tool call in every chat. | Cap the line length searched (e.g. 2000 chars), or run the search in a subprocess with a timeout. Cap `run_command` output. |
| P7 | medium-low | **A task stop can be undone** *(not hand-checked)*. `record()` checks the state, releases the lock, then `update()` writes "done". Runners also write `state: running/needs_you` without checking for a stop. | `task_run.py:88-97`, `task_store.py:197-208`, `task_direct.py:188/194`, `task_agents.py:75/81` | Stop during the gap: the task shows done/running again. | Add an `only_if_state` guard to `update`, or check and write under one lock. |
| P8 | medium-low | **Memories that fail validation are dropped on the next save** *(not hand-checked)*. `load` skips items that fail `normalize()`, and `_save` writes only the kept ones. | `memory.py:129-139` | A memory written by a newer version (longer text, new scope) disappears after any add or delete. | Keep unknown raw items and write them back. |
| P9 | low | **A failed import leaves orphan chat files** *(not hand-checked)*. An out-of-range timestamp raises in `fromtimestamp` after some `chat-imp-*.ini` files were written but before `add_to_index`. A retry then skips them as already known. | `import_chats.py:154-157`, `:250-266` | Imported chats exist on disk but never show in the list. | Clamp timestamps in `_ms`. Write the index in a `finally`. |
| P10 | low | **The Pi and ACP bridges don't validate `Content-Length`** (the tool bridge does). A negative value reads to EOF past `MAX_BODY`. A non-number gives no reply. Only callers with the token can do this. | `pi_bridge_server.py:~226`, `acp_bridge_server.py:~263` | | Reuse the tool bridge's parsing (this belongs in the shared bridge module, section 4). |

Smaller items *(not hand-checked)*:
- Unlocked read-modify-write in task notes (`task_store.py:228-251`) and in log truncation (`:258-262`).
- `schedule_job` can recreate the run-state file of a just-deleted schedule.
- A watch edited during its first check compares the new URL against the old page.
- A NUL in a `read_file` path gives a 500 instead of a tool error (`workspace_tools.py:75`).
- The Pi bridge accepts chat id `.` / `..` (`pi_files.py:48`).

Checked and fine: the `net_guard` SSRF check (connect-time IP and redirects, IPv4-mapped IPv6); zip-slip guards in backup/restore/import; bearer-token checks in all three bridges; `private_payload`; attachment and image paths; cron/rules and DST.

## 3. Unused code

Nothing calls these in the app; at most a unit test does. All 210 `main.xml` keys and all 63 helper commands are used.

| Item | Where | Uses | Suggestion |
|---|---|---|---|
| `_ALLOWED_URL_SCHEMES`, `_SAFE_PATH_CHARS` | `Security.js:20-21` | none | Remove. |
| `validateCommandTemplate()` | `Security.js:313` | tests only (`tests/test_security.py:415`) | Remove with its test, unless custom voice commands come back. |
| `randomSeed()`, `clampInt()` | `backends/ImageHttp.js:109`, `:114` | tests only | Remove, or use them in the image backends. |
| `isUp()` | `backends/OpenCodeProbe.js:98` | tests only | Remove, or use it where the probe result is checked. |
| `SITE_URL`, `KEYS_URL` | `backends/PollinationsBackend.js:23-24` | none | Remove. |
| `DEFAULT_TITLE` | `chat/ChatTitle.js:10` | none | Remove. |
| `parseResponse()` | `chat/ChatTitle.js:105` | tests only (`request()` uses `send` + `cleanGenerated`) | Remove with its test. |
| `MAX_CONTEXT_CHARS` | `chat/SideChats.js:8` | none | Remove, or apply it where side-chat context is built. |
| `allIds()` | `chat/Starters.js:80` | tests only | Keep as a test hook, or remove. |
| `clampSpeed()` | `voice/TtsEngines.js:240` | tests only | Remove, or use it where the speed is read. |
| `setGlobalEnabled()` | `store/MemoryStore.qml:60` | tests only | Remove with the test line. |
| `attachmentFiles` alias | `store/ChatStore.qml:34` | none | Remove. |
| `partialSave` alias | `chat/ReplyEvents.qml:16` | none (`_partial` holds the object) | Remove the alias. |
| `wav_exists()` | `kdeaichat/stt_http.py:102` | none | Remove. |
| `read_clipboard()` | `kdeaichat/selection.py:62` | tests only | Check against `klipper_clip.py`. Remove if superseded. |

Test-only hooks that are fine to keep: `ChatBody.composerItem` / `historyPane` / `projectEditor`, `ChatShortcuts.undoNotice`, `PermissionButtons.iconSource`, `MonoBlock.fontFamily`, `ProvidersPanel.providerChecker`, `Composer.refocusPending`, `Personality.TONE_IDS` / `PERSONALITY_IDS`, `MemoryList.FILTERS`, `Prefs.*Keys`.

## 4. Duplicate code

| Copies | Where | What | Suggestion |
|---|---|---|---|
| ~40 lines | `backends/AcpBackend.js:15-45` = `backends/PiBackend.js:143-175` | `_request()` and `_errorFrom()` are identical, and the stall-watchdog code is nearly identical. | Move them into a shared `backends/BridgeHttp.js`. |
| ~30 lines | `kdeaichat/acp_bridge_server.py:108` = `pi_bridge_server.py:176` | The HTTP handler: auth check, body read, JSON replies. | Move into a shared `bridge_http.py` (with the next row). |
| ~20 lines | `kdeaichat/pi_bridge_server.py:227` = `tool_bridge_server.py:247` (and `acp_bridge_server.py:211`) | Server start/serve loop. | Same shared module. |
| ~20 lines | `kdeaichat/acp_bridge.py:37` = `pi_bridge.py:39` (and `tool_bridge.py:42`) | Starting the bridge process and the token/port file. | A shared `bridge_launch.py`. |
| ~10 lines | `chat/ActivityBox.qml:64` = `chat/ReasoningBlock.qml:15` | Collapsible header. | Small shared component. |
| ~8 lines each | `chat/AcpMode.qml:28` / `PiMode.qml:38`, `QuoteBlock.qml:52` / `QuoteChips.qml:89`, `ProviderService.js:285` / `config/SetupChecks.js:151`, `task_store.py:274` / `watch_store.py:203` | Small copied helpers. | Fold them when those files are next touched. |

The bridge copies matter most: a fix to auth or timeouts in one bridge has to be made three times.

## 5. Obsolete code (migrations for old installs)

These only exist to clean up after versions from October 2026 (before 1.4.0). They are harmless, but they run, or are checked, on every start.

| Item | Where | Added | Suggestion |
|---|---|---|---|
| `stopLegacyWatchdog()`, `stopLegacyTtsService()`, `cleanupLegacy()` | `chat/HelperCommands.qml:71-101` | Oct 2026 | Remove in 1.7 or later, together with the helper commands they call. |
| Old voice engine cleanup | `kdeaichat/voice_legacy.py` (`voice_startup`) | 2026-10-26 | Same. |
| Old voice files listed in Storage | `kdeaichat/voice_leftovers.py` | 2026-10-27 | Keep while people may still have those files. Drop later. |
| v1 schedules migration | `kdeaichat/schedule_migrate.py` | 2026-10-26 | Remove once no supported version can still have `schedules.json` v1. |
| Key/chat migration from "KaiChat" | `store/Migration.qml`, `main.qml:481` (`onCustomProvidersJsonChanged`) | 2026-10-24 | Same. |
| `pollinations-legacy` image service | `config/ImageProviderEditor.qml:32` | | Check whether any saved config can still have it. If not, remove. |

## 6. Suggested order

1. **B1** (data loss), **P1** (file read outside the workspace) and **B2** (tools silently off): small, contained fixes with tests.
2. P2–P4 and B3–B5.
3. Remove the unused code in section 3 (one commit, tests adjusted).
4. Shared bridge modules (section 4): a refactor, best done by a helper with the existing bridge tests as the safety net.
5. Migrations (section 5) in a later release.
