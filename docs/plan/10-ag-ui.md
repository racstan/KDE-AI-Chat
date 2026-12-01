# 10 – AG-UI agent mode

Goal: a fourth chat mode (after Direct, OpenCode and Pi) that talks to **any AG-UI endpoint**: Claude Agent SDK, LangGraph/LangChain, Mastra, CrewAI, Google ADK, Pydantic AI and the rest. Replies stream, tools show as tool cards, and the agent can ask for approval. The mode is an optional feature with its own switch in Settings → Features.

Protocol read on 2026-12-01 at docs.ag-ui.com (concepts/events, sdk/js/core/types, concepts/tools, concepts/interrupts, sdk/js/client/http-agent, concepts/capabilities). Interrupts are still marked draft there; everything else here is stable.

## 1. The protocol in one page

**Transport.** One HTTP `POST <endpoint>` per run, body = `RunAgentInput` as JSON, headers `Content-Type: application/json`, `Accept: text/event-stream`. The answer is an SSE stream: `data: {json event}` records. No discovery endpoint, no protocol-level cancel (the client closes the connection). Auth is not specified: servers use plain headers, in practice `Authorization: Bearer <key>`.

**RunAgentInput.** `threadId`, `runId`, `parentRunId?`, `state?`, `messages[]`, `tools[]`, `context[]`, `forwardedProps`, `resume?[]`.
Messages: `{id, role, content}` with roles `system`, `developer`, `user`, `assistant`, `tool`, `reasoning`, `activity`. User `content` is a string or parts (`{type: "text", text}`, `{type: "image", source: {type: "data", value: <base64>, mimeType}}`). Assistant may carry `toolCalls: [{id, type: "function", function: {name, arguments: <JSON string>}}]`; a tool message has `toolCallId`, `content`, `error?`. Context items are `{description, value}`.

**Events** (field `type`, SCREAMING_SNAKE):

| Group | Events and fields |
|---|---|
| Lifecycle | `RUN_STARTED {threadId, runId}` · `RUN_FINISHED {threadId, runId, result?, outcome?}` · `RUN_ERROR {message, code?}` · `STEP_STARTED/STEP_FINISHED {stepName}` |
| Text | `TEXT_MESSAGE_START {messageId, role}` · `TEXT_MESSAGE_CONTENT {messageId, delta}` · `TEXT_MESSAGE_END {messageId}` · `TEXT_MESSAGE_CHUNK {messageId?, role?, delta?}` |
| Tools | `TOOL_CALL_START {toolCallId, toolCallName, parentMessageId?}` · `TOOL_CALL_ARGS {toolCallId, delta}` · `TOOL_CALL_END {toolCallId}` · `TOOL_CALL_CHUNK {toolCallId?, toolCallName?, delta?}` · `TOOL_CALL_RESULT {messageId, toolCallId, content, role?}` |
| Reasoning | `REASONING_START/END {messageId}` · `REASONING_MESSAGE_START/END {messageId}` · `REASONING_MESSAGE_CONTENT {messageId, delta}` · `REASONING_MESSAGE_CHUNK` · `REASONING_ENCRYPTED_VALUE`. Older servers still send `THINKING_START/END`, `THINKING_TEXT_MESSAGE_START/CONTENT/END` (deprecated). |
| State | `STATE_SNAPSHOT {snapshot}` · `STATE_DELTA {delta: JSON Patch}` · `MESSAGES_SNAPSHOT {messages}` · activity snapshot/delta |
| Other | `RAW {event, source?}` · `CUSTOM {name, value}` |

**Approvals (interrupts, draft).** A run that needs the user ends with `RUN_FINISHED` and `outcome: {type: "interrupt", interrupts: [{id, reason, message?, toolCallId?, responseSchema?, expiresAt?, metadata?}]}`. `reason` is `confirmation`, `tool_call`, `input_required` or a custom string. The client answers with a new run on the same `threadId` whose `resume` holds one entry per open interrupt: `{interruptId, status: "resolved", payload}` or `{interruptId, status: "cancelled"}`. A refusal is `resolved` with `payload: {approved: false}`.
LangGraph-based servers (CopilotKit's adapter) instead send `CUSTOM {name: "on_interrupt", value}` before ending the run and take the answer back in `forwardedProps.command.resume`. We support both.

**Frontend tools.** The client may list its own tools in `tools`; the agent then calls them and the client runs them and sends a `tool` message in the next run. **Out of scope for this goal** (we send `tools: []`); a later goal can expose the widget's desktop tools this way.

## 2. Where it lives

No Python bridge: unlike Pi (a local process) an AG-UI agent is already an HTTP server, so the widget talks to it straight from QML with `XMLHttpRequest`, like Direct mode does. This keeps the helper out of the hot path.

| New file | Copies the pattern of | Job |
|---|---|---|
| `backends/AgUiBackend.js` | `backends/PiBackend.js` | `createEventMapper(emit)`, `buildInput(...)`, `send(options)` → `{abort(), answer(interruptId, response)}`, `check(options, done)`. Self-contained (SSE parser and XHR passed in) so node tests run it. |
| `chat/AgUiMode.qml` | `chat/PiMode.qml` | Glue: builds the request from the chat, feeds events to the chat, answers permission/question cards. |
| `config/AgUiSettings.qml` | `config/PiSettings.qml`, KWallet part of `config/OpenCodeSettings.qml` | Endpoint URL, key (KWallet entry `ag-ui`), agent name shown in chats, Check setup. |
| `scripts/dev-agui-mock.py` | `scripts/dev-pi-mock.py` | Stdlib AG-UI server replaying fixture streams (text, tools, reasoning, interrupt+resume, LangGraph `on_interrupt`, `RUN_ERROR`, 401, stream cut). |
| `tests/js/agui_backend.test.js`, `tests/fixtures/agui-*.jsonl` | `tests/js/pi_backend.test.js` | Mapper and request tests. |

Mode plumbing: every place that knows `"pi"` learns `"agui"` (display name **AG-UI**; the agent name from settings when set). The list is `git grep -n '"pi"\|usePi\|piMode'` — ~25 files (`EffectiveConfig.js`, `Commands.js` `/mode agui`, `ComposerPicker.qml`, `ChatExport.js`, `Privacy.js`/`PrivacyBadge.qml`, `EmptyState.qml`, `ErrorActions.qml`, `ModeChooser.qml`, `SetupCheck.qml`, `ModeSync.qml`, `ModeMismatchBanner.qml`, `SendController.qml`, `main.qml`, `AgentEvents.js` `harnessName`, `diag_agents.py`, schedules/tasks if they list modes, …). Where a mode is not supported (schedules, background tasks) AG-UI is simply not offered.

Config (`main.xml` + `Prefs.js` where needed): `useAgUi` (Bool, false), `agUiUrl` (String, empty), `agUiName` (String, empty). Feature switch: `agUiEnabled`, group `chat`, page the Connection page, `heavy: true`, default false. When the switch is off: the mode is not offered in the mode chooser, `/mode`, or the composer; existing AG-UI chats open read-only with a one-line note ("AG-UI agents are turned off in Settings → Features") and no request is ever made.

## 3. Request (RunAgentInput)

- `threadId` = the chat's id (stable, so servers that keep threads continue them); `runId` = fresh random id per run.
- `messages`: the chat's visible history in order: user turns (text, plus images as `image` parts with a `data` source; attached files as the same "Attached file: path" text Pi gets), assistant turns as plain text. Tool cards, notices and permission messages are not sent. Every message gets a stable `id` (the stored message id).
- `context`: the chat's personality and project instructions as `{description: "Instructions from the user", value}`; empty list if none. We don't send a `system` message: several servers reject or override it.
- `tools: []`, `state` omitted, `forwardedProps: {}` (or the LangGraph resume command, see 5).
- Headers: `Authorization: Bearer <key>` only when a key is saved.

## 4. Event mapping onto the shared agent events

The mapper emits the same backend events Pi and OpenCode emit, so `ReplyEvents`/`AgentEvents.applyToReply`, tool cards and permission cards need no changes.

| AG-UI | Widget event |
|---|---|
| `RUN_STARTED` | nothing (the backend already sent `start`) |
| `TEXT_MESSAGE_CONTENT`, `TEXT_MESSAGE_CHUNK` (role assistant or missing) | `text_delta`; a new `messageId` after text was already written first emits `"\n\n"` (as Pi) |
| `REASONING_MESSAGE_CONTENT`, `REASONING_MESSAGE_CHUNK`, `THINKING_TEXT_MESSAGE_CONTENT` | `reasoning_delta` |
| `TOOL_CALL_START` | `tool_start {callId, name, input: {}}` |
| `TOOL_CALL_ARGS`, `TOOL_CALL_CHUNK` | collected per `toolCallId` |
| `TOOL_CALL_END` | `tool_start` again with the parsed arguments (fills the card's detail and input; `applyToReply` only overwrites name/detail/input). Unparseable args: `{"arguments": text}` |
| `TOOL_CALL_RESULT` | `tool_end {callId, output: content (string, or JSON of parts, max 20000), isError: false}`; a result object/string carrying `error` → `isError: true` |
| `RUN_FINISHED` without interrupt | any tool still running → `tool_end` with empty output (server tools whose result wasn't streamed); then `done "complete"` |
| `RUN_FINISHED` with `outcome.type == "interrupt"` | one card per interrupt (see 5); **no `done`**: the reply stays open |
| `CUSTOM on_interrupt` | one card (see 5), then the run's `RUN_FINISHED` keeps the reply open |
| `RUN_ERROR` | `error {message: "<Agent>: " + message, status: 0}`, `done "error"` |
| `MESSAGES_SNAPSHOT` | only as a fallback: if the run wrote no text, the last assistant message's text at `RUN_FINISHED` becomes the reply |
| `STEP_*`, `STATE_*`, activity, `RAW`, other `CUSTOM`, `REASONING_ENCRYPTED_VALUE`, `*_START/END` markers | ignored |
| Unknown `type` | ignored (forward compatible) |
| Stream ends without `RUN_FINISHED`/`RUN_ERROR` | `error "<Agent> closed the connection before finishing."`, `done "error"` |

HTTP failures before the stream: 401/403 → "The agent refused the key (HTTP 401). Check the key in Settings → Connection."; 404 → "Nothing answers at this address."; a non-`text/event-stream` 200 → "This address doesn't speak AG-UI."; status 0 → "Can't reach the agent at <host>.". Stall watchdog as in `PiBackend.send` (60 s without any event while not waiting on the user ends with "The agent stopped responding.").

Abort: close the XHR, emit `done "aborted"`. Pending cards of the run are marked expired.

## 5. Approvals and questions

`AgentEvents.permissionMessage` / `questionMessage` with `extra = {harness: "agui", chatId, name: <agent name>}`; `canAlways` is false (AG-UI has no "always").

| Interrupt | Card |
|---|---|
| `reason` `confirmation` or `tool_call` | permission card: title = the tool name from `toolCallId` (looked up in this run's tool calls) or "Allow?"; detail = `message` plus the tool's arguments |
| `reason` `input_required` | question card, one question = `message`; options from `responseSchema.enum` when present, else free text |
| other reason | question card with `message`, free text |
| `CUSTOM on_interrupt` | `value` is a string → question card; an object with `message`/`question` and `options` → question card; anything else → permission card showing it as JSON |

Answers: the backend keeps the interrupts of the finished run. `answer(id, response)` stores the reply; once **every** open interrupt has one, it POSTs a new run (same `threadId`, same messages, new `runId`) with
- standard: `resume: [{interruptId, status: "resolved", payload: {approved: true|false}}]` for permissions, `payload: {answer: text}` (or the `responseSchema` shape if it is a plain string/enum) for questions; a rejected question → `status: "cancelled"`;
- LangGraph: `forwardedProps: {command: {resume: <answer>}}`.
The new run's events go into **the same reply** through the same mapper (it keeps its tool table), so to the user it looks like Pi's mid-run dialogs.
`expiresAt` in the past or a widget restart → the card is shown as expired and the reply ends with `done "aborted"`.

## 6. Settings, Check setup and the Features switch

Settings → Connection, mode "Through an AG-UI agent": **Address** (`https://…/agent`, http allowed), **Key** (optional, KWallet `ag-ui`, never in a file), **Name** (optional, shown on replies; default "AG-UI agent"), **Check setup**.

Check setup (no discovery exists, so it does a real, tiny run, and says so: "Sends one short message to the agent"): POST with one user message "Reply with OK.", read until `RUN_FINISHED`/`RUN_ERROR` or 30 s, then abort. Results: works (shows the first words of the answer) / refused key / not found / not AG-UI / unreachable / timed out. Also added to `SetupChecks.js` so the general setup check shows it.

Privacy badge: "AG-UI agent · this computer" for loopback, "· your network" for private ranges, "· online" otherwise (reuse the Direct-mode host classification).

## 7. Tests and media

- `tests/js/agui_backend.test.js`: every row of the table in 4, interrupts (standard and LangGraph), resume body, stall watchdog, abort, HTTP errors, request body building (history, images, context).
- `tests/fixtures/agui-*.jsonl`: hand-written from the spec plus one captured from a real server if one can run in the container (`ag-ui-protocol` Python example server), else spec-only.
- `scripts/dev-agui-mock.py` serves the fixtures; QML test for the settings page and the feature switch; `tests/test_features.py` covers the new entry by itself.
- Media tour: the new settings section and an AG-UI chat with a tool card and a permission card, light and dark.
- `docs/modes.md`: an "AG-UI mode" section (what it is, which frameworks, how to point it at a server, the key, approvals) and the comparison table row.

## 8. Not in this goal

Frontend tools (widget tools exposed to the agent), shared state (`STATE_*`) shown in the UI, generative-UI/activity rendering, protobuf transport, schedules and background tasks in AG-UI mode.
