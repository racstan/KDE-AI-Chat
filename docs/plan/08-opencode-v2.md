# OpenCode 2 support (issue #14)

Sources read on 2026-12-01: https://opencode.ai/docs/api, https://opencode.ai/docs/migrate-v1 and
https://opencode.ai/docs/openapi.json (OpenAPI 3.1, "opencode HttpApi" 0.0.1). No live OpenCode 2
server was available, so everything below is the documentation's word, not a tested run. Where the
docs say nothing, this file says so and names the safest reading chosen.

## The problem

OpenCode 2 removed the V1 HTTP routes. On a V2 server the old paths (`/global/health`, `/session`,
...) answer HTTP 200 with the web UI's `index.html` (`text/html`), so a health check that only looks
at the status code passes, and the failure shows later as "The server sent a reply that isn't JSON".

## Detecting the version

The docs name no version route. `GET /api/info` (operation `server.info`, `ServerInfo`: required
`version`, `pid`, `urls`, `paths`) is the closest. Chosen probe, in order:

1. `GET /global/health` -> HTTP 2xx **and** a JSON object (not HTML) -> **1.x** (its `version` field
   is shown when present).
2. else `GET /api/info` -> JSON object with a string `version` -> **2.x**; HTTP 401/403 with a
   non-HTML body -> **2.x, password needed**.
3. else HTTP 2xx but HTML -> "something answers here, but it is not OpenCode's API" (a V2 server
   whose `/api/info` we could not read, or a web page). Never counted as healthy.
4. else refused / timeout / other -> not running (the widget may start one for a local address).

The same probe is written once in Python (`opencode_probe.py`: server start, Check setup, scheduled
runs) and once in JS (`backends/OpenCodeProbe.js`: the chat). Unclear: whether a V1 server answers
`/api/info` at all (it should return the UI HTML or 404, both rejected by the JSON test).

## Authentication (V2)

From the migrate page: V2 servers still use **HTTP Basic**; the username is always `opencode`
(`OPENCODE_SERVER_USERNAME` is gone); the password is `OPENCODE_PASSWORD` (`OPENCODE_SERVER_PASSWORD`
still works). The OpenAPI document declares no security scheme, and no route says how a password is
created or printed by `opencode serve`. A pairing flow exists (`POST /api/pair`, `GET
/auth/connect/{code}` returns a token "to use as the password") but it is meant for browsers and
nothing says which username the token pairs with. Safest reading: **Basic auth, user `opencode`,
password from the environment**; no pairing.

Where the credential comes from:

- **Server started by the widget** (Settings -> Start, or the first chat): the password is the one
  stored in KWallet (entry `opencode-server`); if there is none, the helper makes a random one
  (`secrets.token_urlsafe`), hands it to the server **in the environment**
  (`OPENCODE_PASSWORD`, never on the command line), and returns it to the widget once so it can
  store it in KWallet. Only `OPENCODE_PASSWORD` is set (1.x ignores it, so a 1.x server stays
  open on loopback exactly as before).
- **Server started by the user** with `OPENCODE_PASSWORD=... opencode serve`: the user types the
  password in Settings -> Connection -> OpenCode ("Server password"), saved to KWallet under the same
  entry. It is never written to the config or a command line, and never logged.
- **Scheduled runs**: read from KWallet through `schedule_wallet.read_key` (like provider keys); a
  locked wallet means the run is skipped with the wallet's usual reason. A temporary server started
  for one run gets a fresh random password that lives only in that process.
- The `Authorization` header is sent from QML/Python only to the configured server address.

If a V2 server answers 401 and there is no password: the chat error and Check setup say that the
server needs its password and where to enter it.

## Route mapping (V1 -> V2)

All V2 routes live under `/api`. Every route takes an optional `location[directory]` query parameter
(V1's `?directory=`), except the permission reply, which takes none.

| V1 call | V2 call | Notes |
| --- | --- | --- |
| `GET /global/health` | `GET /api/info` | version in `data`-less `ServerInfo.version`. No readiness field. |
| `GET /config/providers` (fallback `GET /provider`) | `GET /api/model` (+ `GET /api/provider`) | `Model.Info` has `providerID`, `modelID`, `name`, `variants`, `enabled`; the widget groups models by `providerID` and skips `enabled: false`. Replies carry no API keys. |
| `GET /agent?directory=` | `GET /api/agent` | `Agent.Info`: `id`, `name`, `mode` (`primary`/`subagent`/`all`), `hidden`, `description`, `model` (`Model.Ref`). Response wrapped in `data`. |
| `POST /session` `{title}` | `POST /api/session` | Body: `title`, `agent`, `model` (`Model.Ref`: `id`, `providerID`, optional `variant`), `location` (`{directory}`). Reply `{data: Session.Info}`; the id is `data.id`. |
| `POST /session/{id}/prompt_async` | `POST /api/session/{id}/prompt` | Body: `text` (required), `files[]` (`{uri, name}`, `data:` URLs), `resume`. **No `agent`, `model` or `system` field.** Returns when queued. |
| (agent/model in the prompt body) | `POST /api/session/{id}/agent` `{agent}`, `POST /api/session/{id}/model` `{model}` | Both 204. Sent before the prompt, on a session that already exists, when the chat chose one. |
| (`system` in the prompt body) | not available | Unclear in the docs. Safest reading: the system text goes in front of the message text as a clearly marked block (it is sent with every prompt, like V1's `system`). |
| `GET /session/{id}/message` | `GET /api/session/{id}/message` | `{data: [...], cursor}`; messages have `type` (`user`, `assistant`, ...) and `content[]` (`text`, `reasoning`, `tool` with `state.status` `streaming|running|completed|error`). Converted to the V1 history shape for history sync. |
| `GET /session/status` | `GET /api/session/active` | `{data: {"ses_...": {type: "running"}}}`; a session missing from the map is idle. |
| `POST /session/{id}/abort` | `POST /api/session/{id}/interrupt` | Reply `{interrupted: boolean}`. |
| `POST /permission/{id}/reply` `{reply}` | `POST /api/session/{sessionID}/permission/{requestID}/reply` | Body `{decision: "once"|"always"|"reject"}`; 204. The session id is needed: the event carries it. |
| `GET /permission` | `GET /api/permission/request` | Pending requests for a catch-up after a lost stream. |
| `GET /event` | `GET /api/event` | See below. |
| `POST /question/...` | `POST /api/session/{id}/form/{formID}/reply` `{answer: {fieldKey: value}}`, `DELETE …/form/{formID}` | V2 asks with "forms": `form.created` `{form: {id, sessionID, fields: [{key, type, title, description, options, custom}]}}`, then `form.replied` or `form.cancelled`; pending ones at `GET /api/form`. Shown as question cards (seen live with 2.4.3). Cancelling a form interrupts the whole run, so schedules and tasks answer that nobody is there. |

## Event stream

`GET /api/event` is `text/event-stream`; each record is `{id, event, data}` where `event` is the
event name and `data` is the JSON of one event: `{id, created, type, location?, durable?, data}`
(the payload is under `data`, V1 had `properties`). `server.connected` is the first event. The stream
is "volatile": a slow consumer fails and events while disconnected are lost, so the widget keeps the
V1 recovery (reopen, then rebuild the reply from `GET /api/session/{id}/message`).

Events used (payload fields under `data`):

- `session.execution.started`, `session.status` (`status.type` `idle|busy|retry`), `session.idle`,
  `session.execution.succeeded|failed|interrupted` -> busy / done / error.
- `session.text.started|delta|ended` (`sessionID`, `assistantMessageID`, `ordinal`, `delta`),
  `session.reasoning.*` -> text and reasoning deltas.
- `session.tool.called` (`id`, `input`), `session.tool.progress`, `session.tool.success` (`content[]`),
  `session.tool.failed` (`error`) -> tool cards. The tool's name field is not in the required list;
  `name`/`tool` are read when present.
- `permission.asked` (`id`, `sessionID`, `action`, `resources[]`, `metadata`, `message`),
  `permission.replied` (`requestID`, `reply`) -> permission cards.
- `session.step.failed`, `session.execution.failed` (`error: {type, message}`) -> error.

Approach: a translator (`backends/OpenCodeV2Events.js`) turns each V2 event into the V1-shaped event
the existing mapper (`OpenCodeEvents.js`) already understands, so cards, usage, streaming and the
subagent handling stay one code path. Token usage comes from the finished assistant message
(`tokens`, `cost`), read once when the run ends.

## Not stated in the docs (and what was chosen)

- Version route, credential creation/printing by `opencode serve`, health route, SSE framing details
  beyond the schema, the tool-event name field, token fields in events, question/form shapes,
  how subagent sessions announce their parent. Each is handled tolerantly (missing field = skipped,
  never a crash) and listed as unverified in the changelog hand-over.
- `/api/info` is described as "Security: none" in the schema but a password-protected server may
  still answer 401; both are handled.

**Subagents (seen live with 2.4.3).** They run in the background: `session.created` with `parentID`, the main session's
`session.execution.succeeded`, then the subagent's end, a `synthetic` `session.inbox.enqueued` for the main session, and a
second execution by itself. `createSubagentWatch` (OpenCodeV2Events.js) and `_track_subagents` (schedule_opencode_v2.py)
keep the reply open until no subagent runs and no result is unread.
