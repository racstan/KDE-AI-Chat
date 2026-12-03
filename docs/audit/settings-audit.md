# Settings audit (2026-12-03)

Scope: every page of the widget's Settings dialog (`contents/config/config.qml`: 13 pages), the 205
entries in `contents/config/main.xml`, the shared parts in `contents/ui/config/` (ResetPage,
ResetRow, SettingHelp, editors) and the page pictures the offscreen QML tests draw
(`build/qml-screens/config-*.png`, `stress-*.png`).

Not repeated here: what `docs/plan/settings-stress-findings.md` (all fixed) and the "Checked and
fixed" table of `docs/plan/ui-ux-audit.md` already cover.

Severity: **high** = people will get it wrong or lose something; **medium** = confusing or
inconsistent, people hit it often; **low** = polish.

Rule references: s1 (every optional feature has a switch in Features), s7 (a chat never changes
mode), s13 (calm settings, grouped, off by default, reset per section).

---

## 1. Overall structure

### Findings

| # | Sev | Finding | Where |
|---|---|---|---|
| S1 | high | **Too many pages.** 13 widget pages plus Plasma's own "Keyboard Shortcuts" and "About" make 15 entries in the sidebar. Several are thin (Memory has one setting plus the memory list; Storage and Support have no settings at all), and pages of features that are off (Spending, Voice, most of Desktop integration) stay in the list. For a first-time user this is the opposite of "calm and grouped" (s13). | `contents/config/config.qml` |
| S2 | medium | **Page order does not follow importance.** Spending (off by default) is the 3rd page, before Chat; Personality and Memory (on by default, used by everyone) come after Tools. | `config.qml` |
| S3 | high | **Three different save models on one dialog.** Providers and their keys, memories, schedules, watches and the web-search key are saved *at once* with their own Save button; everything else waits for OK/Apply; templates wait for Apply. Each page explains this in its intro text ("Providers and keys are saved as soon as you press Save in the list; the other settings on this page wait for Apply"), which is a sign the model is hard to grasp. Cancel then undoes only half of what the person did on a page. | `ConfigConnection.qml` (providersHelp), `ConfigMemory.qml:182`, `ConfigSchedules.qml:128`, `ConfigTools.qml:333`, `ConfigChat.qml:274` |
| S4 | medium | **Settings that are not about appearance live on Appearance.** Desktop notifications, the notification sound and the in-chat keyboard shortcuts are on Appearance; the chat layout and top buttons are there too. A person looking for "notify me when…" will look under Chat. | `ConfigAppearance.qml:114-182` |
| S5 | medium | **Two places for keyboard shortcuts.** In-chat shortcuts are edited on Appearance (`ShortcutsEditor`), global ones on Plasma's "Keyboard Shortcuts" page or in System Settings, the desktop-feature keys from Features/Desktop integration ("Change…" opens System Settings). Three entry points for one concept. | `ConfigAppearance.qml:171`, `ConfigFeatures.qml` featureKeys row, `ConfigDesktop.qml` |
| S6 | medium | **"Reset to defaults" is not on every section.** Schedules, Storage and Support have no reset (fine for the last two: they hold no settings) but per-row reset buttons exist only on the Chat page (`ResetRow`), so the pages look different from each other. Either use row resets everywhere or nowhere. | `ConfigChat.qml` (ResetRow), others use only `ResetPage` |
| S7 | low | **Support page sits in the main sidebar.** "Support the developer", terms and credits belong to Plasma's About page (or the end of the list, which is where it is, but it is still a full settings page). | `ConfigSupport.qml` |

### Suggestions

1. **Regroup into 7 pages** (s13): *Connection* (modes, providers, fallback, requests), *Chat*
   (behaviour, history, per-chat settings, templates, notifications), *Personality & memory*,
   *Tools* (MCP, web, agent tools, skills, permissions), *Automation* (schedules, watches, background
   tasks), *Desktop & voice* (KRunner, Dolphin, shortcuts, quick actions, KDE Connect, read aloud,
   dictation), *Appearance* (look, layout, icon). Keep *Features* and put *Storage*, *Spending* and
   *Support* under one "Data & about" page.
2. **Hide pages whose feature is off** (Spending, Voice, Desktop integration when all its
   features are off) instead of showing a page that only says "this is off". `ConfigModel`
   categories have a `visible` property.
3. **One save model.** Make the list editors draft-based (saved with OK/Apply like the rest), or,
   if that is impossible for KWallet, at least give at-once lists a visible "Saved" toast and make
   Cancel say "Providers you saved stay saved". The help paragraphs about save timing could then go.
4. Move *Notifications* and *Sound* to Chat; move *Keyboard shortcuts* to its own small section on
   Chat or Desktop integration with one line pointing to Plasma's Keyboard Shortcuts page for the
   global key.

---

## 2. Features page

### Findings

| # | Sev | Finding | Where |
|---|---|---|---|
| F1 | high | **The page is a wall of text.** 24 switches, each with a 2–5 line explanation, a "Direct chats only" tag and a "More options: Settings › X" line: about 2,600 px tall at 760 px wide (`config-features.png`). There is no search and nothing is folded. This is the page s1 sends everyone to. | `ConfigFeatures.qml`, `config/Features.js` |
| F2 | medium | **Groups mix different kinds of thing.** "Chat" holds memory, two whole chat *modes* (AG-UI, ACP), panel icon status, notification replies, spending, context ring, fallback models and charts. Modes are not features of a chat. | `config/Features.js` groups |
| F3 | medium | **"Reply from a notification" is beta and on by default**, against s13 (new features off by default). Same question for "Charts and diagrams" (on, runs a helper program for Mermaid). | `Features.js` notificationReply, visuals; `main.xml` |
| F4 | low | **"Direct chats only" is drawn in the warning colour** (`neutralTextColor`, orange in Breeze). It reads like a warning about the feature. | `ConfigFeatures.qml` featureDirectOnly label |
| F5 | low | **"More options: Settings › X" is plain text,** not a link. The person has to find the page in the sidebar themselves. | `ConfigFeatures.qml` featurePage label |
| F6 | low | The second intro paragraph ("With their default settings they may change files in the chat's folder without asking") is an important safety note about OpenCode/Pi hidden in the Features intro; it belongs on the Connection page next to those modes. | `ConfigFeatures.qml` featuresModesNote |

### Suggestions

1. Show **one line per feature** (switch + title + one short sentence); put the long explanation
   behind the existing `SettingHelp` "details" disclosure. That alone halves the page.
2. Add a **search field** at the top that filters switches by title and explanation.
3. Regroup: *Chat*, *Agent modes* (AG-UI, ACP), *Tools*, *Automation* (watches, background tasks),
   *Voice*, *Desktop*, *Panel & notifications*.
4. Make "More options" a button that switches the dialog to that page (KCM pages can request it
   through `ConfigModel`/`kcm.push` alternatives, or at least `Qt.openUrlExternally` to the
   systemsettings module is not possible: a button that sets the dialog's current category).
5. Use the plain small-text colour plus an icon (e.g. `network-connect`) for "Direct chats only".

---

## 3. Connection

### Findings

| # | Sev | Finding | Where |
|---|---|---|---|
| C1 | high | **The mode choice does not say it only affects new chats** until the third option's text ("A chat keeps the way it was started; this choice is for new chats" is under *Through Pi*). The label "Send messages:" suggests it changes the current chat. With s7 this is the single most important fact on the page. | `config/ModeChooser.qml:22,44` |
| C2 | medium | **Mixed layouts on one page.** Providers and Local servers are left-aligned blocks; Requests is a centred FormLayout with a centred heading (`config-connection-direct-light.png`). Reads like two different dialogs. | `ConfigConnection.qml`, `config/RequestOptions.qml` |
| C3 | medium | **A provider can still be saved and made default with no model** (stress finding 2 was fixed for the error text; `saveEdit()` still commits an empty model). The row then says "no model set" and the first send fails. | `config/ProvidersPanel.qml:181-193`, `config/ProviderRow.qml:60` |
| C4 | medium | **"API type" offers only OpenAI-compatible and Anthropic.** Gemini (native) and Ollama's native API are not offered, though the project description lists Gemini; people with a Gemini key must know the OpenAI-compatible URL. | `config/ProviderEditor.qml:60` |
| C5 | low | Picture services (AI Horde, Pollinations) are managed inside the chat-providers panel ("Picture services for /image… have their own list") though they never answer chats. | `config/ProvidersPanel.qml:366` |
| C6 | low | "Time limit" defaults to 60 s of silence. Thinking models routinely go quiet longer; the error then looks like a provider failure. | `main.xml` requestTimeout, `RequestOptions.qml:54` |
| C7 | low | AG-UI and ACP have a switch in Features **and** a radio button here; when the feature is off the radio is replaced by a line of text. Two switches for one thing. | `ModeChooser.qml:49-71` |

### Suggestions

1. Rename the label to **"New chats use:"** and put the "existing chats keep their way" sentence
   once, under the label, not under Pi.
2. Make Requests and Fallback models full-width sections like Providers (left-aligned headings), or
   put Providers in the FormLayout too.
3. Refuse "Use by default" for a provider without a model, or open its editor on the model field.
4. Default time limit 120 s, or "no limit while the model is thinking" when the provider reports a
   reasoning phase.
5. Consider a third API type "Google Gemini" (or a preset that fills the OpenAI-compatible URL).

---

## 4. Chat

### Findings

| # | Sev | Finding | Where |
|---|---|---|---|
| CH1 | medium | **Help text contradicts s7.** With per-chat settings off, the help says "Every chat uses the *mode*, provider and model from Settings", but a chat keeps its mode (`chat/EffectiveConfig.js:6-10`). | `ConfigChat.qml` perChatSwitch help |
| CH2 | medium | **"When they differ: Main settings win"** makes the per-chat switch nearly pointless (a chat's choice is then only used when the main setting is empty). Two settings (switch + priority) for one idea is hard to reason about. | `ConfigChat.qml:216-238` |
| CH3 | low | **Mixed controls**: the per-chat setting is a Switch, every other yes/no on the page is a CheckBox. | `ConfigChat.qml:199` |
| CH4 | low | **"Earlier messages sent: All (up to 100)"**: "All" is really 100, and the box goes to 99. A long chat silently loses its start. | `ConfigChat.qml:76-90` |
| CH5 | low | "Default workspace for new chats:" is the longest label on the page and pushes the label column (and every field) to the right (`config-chat.png`). | `ConfigChat.qml:150` |
| CH6 | low | "Warn that switching models resets the provider's cache" is jargon for most users (prompt caching) and sits in "Model settings per chat". | `ConfigChat.qml:241-253` |

### Suggestions

1. Fix the help sentence: "Every chat uses the provider and model from Settings (a chat always keeps
   its mode)".
2. Replace switch + radio with one choice: *Model for each chat:* "Always the one from Settings" /
   "Chats can choose their own".
3. Label "Default folder:" with the full explanation in the help line.
4. Show "All" only when it really is all, or name it "Last 100".
5. Move the cache warning to an *Advanced* fold, default on is fine.

---

## 5. Tools

### Findings

| # | Sev | Finding | Where |
|---|---|---|---|
| T1 | high | **MCP servers are raw JSON.** A text box with a horizontal scrollbar and a help paragraph that itself contains JSON (`config-tools-default.png`). Non-programmers cannot add a server; a typo is only caught by the check line. | `ConfigTools.qml:184-204` |
| T2 | medium | The page intro says every use "asks you first… unless a rule under Tool permissions says otherwise", then Agent tools, Skills and permissions follow as separate blocks; the page is long and its sections have no fold. | `ConfigTools.qml:172` |
| T3 | medium | The web-search key has its own Save/Remove (saved at once) while the provider choice beside it waits for Apply (see S3). Choosing Brave + typing a key + Cancel leaves the key saved but Brave not chosen. | `ConfigTools.qml:313-350` |
| T4 | low | "Web pages:" shows an info box "Reading web pages is off. Turn it on in Settings › Features." The same switch could simply be here (Features would mirror it), saving a trip. | `ConfigTools.qml:367-370` |

### Suggestions

1. An **MCP server list** like the providers list: Add → name, "Program" (command + arguments) or
   "Web address" (URL + headers), Test. Keep "Edit as JSON…" and "Import from Claude Desktop /
   VS Code config…" for power users.
2. Fold Agent tools, Skills and Tool permissions into collapsible sections, closed by default.

---

## 6. Personality

### Findings

| # | Sev | Finding | Where |
|---|---|---|---|
| P1 | medium | **Tone is asked twice.** "Tone you like" (You: Friendly/Professional/Concise/Playful) and "Personality" (The AI: Friendly/Professional/Witty/Mentor/Concise/Custom). A person picking "Concise" + "Friendly" gets conflicting instructions. | `ConfigPersonality.qml:58-71` |
| P2 | medium | **Three free-text instruction boxes**: "Always / never", "In your words" (custom personality) and "Extra instructions". It is unclear which one to use; all go to the system prompt. | `ConfigPersonality.qml:204+` |
| P3 | low | Avatars for you and the AI support video (needs Qt Multimedia) – a heavy option on a calm page; the help text mentions a package name. | `ConfigPersonality.qml:153` |

### Suggestions

1. Keep one tone control under *The AI*; drop "Tone you like" (or make it "How formal").
2. Merge "Always / never" and "Extra instructions" into one "Instructions for every chat" box.
3. Put avatars in a fold "Pictures".

---

## 7. Memory

| # | Sev | Finding | Where |
|---|---|---|---|
| M1 | low | The only setting is "Send per message: N characters". Characters are not a unit people think in, and tokens are what cost money. | `ConfigMemory.qml:145-174` |
| M2 | low | Memories can be added while Memory is off (placeholder says "used once Memory is on"): fine, but the Add button could say "Add (Memory is off)". | `ConfigMemory.qml:233` |

Suggestion: offer "Small / Medium / Large / No limit" instead of a character count, with the
number in the help line.

---

## 8. Schedules (and watches)

| # | Sev | Finding | Where |
|---|---|---|---|
| SC1 | medium | **Watches live under Schedules** but are a Features "Tools" item; Features says "manage watches in Settings › Schedules › Watches". Not where people look. | `ConfigSchedules.qml:169`, `Features.js` watches |
| SC2 | low | No page reset (S6); fine since there are no `cfg_` keys, but the page looks different from its neighbours. | `ConfigSchedules.qml` |
| SC3 | low | Empty state is good (icon, sentence, example); the intro paragraph above it repeats most of it. | `ConfigSchedules.qml:128-152` |

Suggestion: an *Automation* page with "Schedules", "Watches" and "Background tasks".

---

## 9. Voice

| # | Sev | Finding | Where |
|---|---|---|---|
| V1 | medium | **Stale test pictures** (`config-voice.png`, `config-voice-*.png`, `config-dictation-parakeet*.png`) still show the old faster-whisper/Piper engine page (venv, espeak-ng, CUDA). Anyone reviewing pictures is misled; the tests that drew them no longer exist. | `build/qml-screens/` |
| V2 | low | Engine help is long; "System voices… sounds robotic" is honest but could be shorter. | `ConfigVoice.qml:226` |

Suggestion: delete stale pictures at the start of `tests/test_qml.py` (or name them by test file) so
the folder only shows what the current code draws.

---

## 10. Appearance

| # | Sev | Finding | Where |
|---|---|---|---|
| A1 | medium | See S4/S5: notifications, sound and shortcuts on Appearance. | `ConfigAppearance.qml` |
| A2 | low | Shortcut buttons use a sliders icon (`configure`) beside the key text; KDE's key-sequence button shows only the keys (`KeySequenceItem`). | `config/ShortcutsEditor.qml` |
| A3 | low | Chat size is in pixels ("in pixels") – the only pixel setting; the grip already sets it. | `config/LayoutSettings.qml:52-87` |
| A4 | low | "Play a sound when a reply is finished" is on by default **and** the notification itself may play Plasma's sound: two sounds. | `main.xml` playNotificationSound |

---

## 11. Desktop integration

| # | Sev | Finding | Where |
|---|---|---|---|
| D1 | medium | **With everything off the page is a column of blue "X is off. Turn it on in Settings › Features." boxes** (`config-desktop-on.png`), plus a disabled field, plus a technical "Installed now: KRunner yes, Dolphin yes, shortcut yes, quick actions no." line. | `ConfigDesktop.qml:140-180` |
| D2 | low | "Installed now…" is a debugging line; it is useful only when it disagrees with the switches, and then it needs an action ("Repair"). | `ConfigDesktop.qml:179` |
| D3 | low | The intro tells people to turn integrations off *before* removing the widget or files stay behind (stress finding 24); people won't remember. | `ConfigDesktop.qml` intro |

Suggestions: one info line "None of these are on. Turn them on in Features." when all are off;
show "Installed now" only on mismatch with a *Repair* button; clean up the desktop files from the
helper on the next start if the widget id is gone (or from `install.sh --remove`).

---

## 12. Spending, Storage, Support

| # | Sev | Finding | Where |
|---|---|---|---|
| SP1 | low | Spending is the 3rd page but off by default (S2). | `config.qml` |
| ST1 | low | Storage lists "Old voice engines (no longer used)" – good clean-up path; it should disappear when empty. | `ConfigStorage.qml:59` |
| SU1 | low | Support has no settings; it could be a link from Plasma's About page. | `ConfigSupport.qml` |

---

## 13. Config file (main.xml)

| # | Sev | Finding | Where |
|---|---|---|---|
| X1 | low | **79 of 205 entries have no settings page**: 60+ are the pre-1.4 per-provider keys (`groqApiKey`, `openRouterModel`, …) kept only for migration, plus `chatSessionsJson`, `providersJson`, `enableMemory`, `userMemory`, `voiceEnabled`, `voiceLanguage`. They still appear in every `cfg_` initial-properties set. | `contents/config/main.xml` |
| X2 | low | Internal state lives in the config (`walletKeysRevision`, `chatsReloadRevision`, `firstRunDismissed`, `pollinationsFreeState`, `lastSessionId`). Plasma shows them in the applet's config file; harmless but noisy. | `main.xml` |

Suggestion: after 1.6 (two releases after the migration), drop the migration-only keys from
`main.xml` and keep their names only in `Migration.qml`/`privacy.py` (read with
`plasmoid.configuration[name]` is not possible for undeclared keys, so read them once from the
applet's config file through the helper instead).

---

## Top 10 to do first

1. C1 – say "new chats" at the mode chooser.
2. S3 – one save model (or clear "saved" feedback for at-once lists).
3. F1 – one-line feature rows with folded details, plus search.
4. T1 – MCP server list editor.
5. S1/S2 – fewer, reordered pages; hide pages of features that are off.
6. P1/P2 – one tone control, one instructions box.
7. CH1/CH2 – fix the per-chat help text; one control instead of switch + radio.
8. F3 – notification reply (beta) off by default.
9. D1 – calm Desktop integration page when everything is off.
10. V1 – remove stale test pictures.
