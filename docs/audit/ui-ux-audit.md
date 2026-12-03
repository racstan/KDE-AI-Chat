# UI/UX audit of the chat window (2026-12-03, second pass)

Scope: the chat window (not Settings; see `settings-audit.md`): `FullRepresentationContent.qml`,
the panel icon, `chat/*.qml` and `ChatSettingsDialog.qml`, judged against the KDE HIG and the
project rule that people must never feel overwhelmed (s13). Method: a line-by-line code read (by a
Sonnet helper; 12 of its findings were checked again by hand and all held) plus the pictures the
offscreen tests draw (`build/qml-screens/mockup-*`, `first-run-*`, `empty-state-*`).

Not repeated: everything in the "Checked and fixed" table of `docs/plan/ui-ux-audit.md` (first pass,
same day). Note that its item "row actions always shown with touch input" covered the **chat list**
rows only; the message action row still has no touch path (U17 below).

Paths are relative to `org.kde.plasma.kdeaichat/contents/ui/`. Severity: **high** = some people
can't do the thing at all; **medium** = confusing or often hit; **low** = polish.

**Overall:** the base is solid. No hard-coded `#rrggbb` colours in `chat/` (the only raw colour is a
swatch border in `chat/ProjectEditor.qml:135`), spacing uses `Kirigami.Units`, and nearly every string
goes through `i18n()`. Most findings are about **keyboard focus, touch, too many small buttons, and
wording that differs from place to place**.

---

## 1. Header and navigation

| # | Sev | Finding | Where | Suggestion |
|---|---|---|---|---|
| U1 | medium | Seven icon buttons (history, pin, settings, new chat, incognito, info, more) plus title in a row that never folds. At the 20 gridUnit minimum the title keeps about 100 px. The composer folds its tools; the header does not. | `chat/ChatHeader.qml:93-203` | Width tiers like the composer: below ~30 gridUnit, move Pin, Settings and Incognito into More. |
| U2 | medium | **The More menu opens on hover** (about 12 items) just by moving the pointer across the header. No other Plasma toolbar does this; it flickers when the pointer passes. | `chat/ChatHeader.qml:227-271` | Open on click only; drop the hover path. |
| U3 | medium | Four "Jump to…" items (first, previous, next, latest message) take a third of the More menu and show no shortcut. | `chat/ChatHeader.qml:309-336` | One "Jump to" submenu, or drop previous/next; show keys in the menu text. |
| U4 | low | Header tooltips have no delay and flash while the pointer moves (same in `MessageActions.qml:84`, `Composer.qml:293,339,354`, `ComposerTools.qml:96,111`, `SessionList.qml:116`, `ErrorActions.qml:94`); others use `Kirigami.Units.toolTipDelay`. | `chat/ChatHeader.qml:106,119,128,165,186,198,213` | One shared icon-button component with the delay. |
| U5 | low | The Pin button's accessible name flips between "Pin" and "Unpin…", so a screen reader announces the opposite of the state. | `chat/ChatHeader.qml:114-120` | Fixed name "Keep open" + `checked`. |
| U6 | low | The title is not clickable; rename is only in More. | `chat/ChatHeader.qml:137` | Double-click the title to rename. |
| U7 | low | `"New Chat"` is an untranslated literal used for export file names. | `chat/ChatHeader.qml:42` | `i18n("New chat")`. |
| U8 | low | "Background tasks (%1 running)…" without a plural form. | `chat/ChatHeader.qml:350` | `i18np`. |

## 2. Chat list (history)

| # | Sev | Finding | Where | Suggestion |
|---|---|---|---|---|
| U9 | medium | Up/Down from a focused row probably lands on that row's Rename button (the buttons become visible on `activeFocus` and are next in the focus chain), so arrow-key browsing stops at three extra buttons per row. *(Likely; not run.)* | `chat/SessionList.qml:164,194-195` | Move focus to `itemAtIndex(index ± 1)`; buttons `focusPolicy: Qt.NoFocus`, keyboard path through the context menu. |
| U10 | medium | The date swaps for three buttons on hover/focus, so on a narrow list the title's eliding jumps each time the pointer crosses a row. | `chat/SessionList.qml:307-319` | Keep the date; overlay the buttons (with a fade) or show one "⋮". |
| U11 | medium | **While renaming, the Delete slot becomes "Cancel rename"**, right next to Save. A double-click can hit Delete; with "Ask before deleting" off (the default) that deletes the chat (Undo exists for a few seconds). | `chat/SessionList.qml:346-354` | While editing show only Save and Cancel; hide Archive and Delete. |
| U12 | low | Mode tags "OC", "PI", "AG", "ACP" are untranslated letters that mean nothing to new users. | `chat/SessionList.qml:262-270` | Small icon + tooltip, or one word ("Agent"). |
| U13 | low | A row's accessible name is the title only (not current/archived/project). | `chat/SessionList.qml:188-189` | Put state in `Accessible.description`. |
| U14 | low | `dayLabel()` is copied in two files. | `chat/SessionList.qml:33-43`, `chat/ChatSearchPanel.qml:78-88` | Move to `chat/TimeFormat.js`. |
| U15 | low | "No chats yet." says nothing about how to start. | `chat/SessionList.qml:134-136` | "No chats yet. Start one with +." |
| U16 | low | Search results are reachable only with Down from the field, not Tab. | `chat/ChatSearchPanel.qml:155-182` | `activeFocusOnTab: true` on the list. |

## 3. Messages

| # | Sev | Finding | Where | Suggestion |
|---|---|---|---|---|
| U17 | **high** | **Message actions are hover-only.** `shown` is `hovered || focusWithin || editing || selected`; on a touch screen or tablet Copy, Edit, Regenerate and Delete never appear. `SessionList` already honours `Kirigami.Settings.tabletMode`. | `chat/MessageActions.qml:49` | Add `\|\| Kirigami.Settings.tabletMode \|\| Kirigami.Settings.hasTransientTouchInput`. |
| U18 | medium | Up to **twelve icon buttons** under one message (edit, resend, save, cancel, read aloud, regenerate, copy, quote, remember, send to phone, side chat, delete). At ~360 px they fill the width and squeeze the usage line. | `chat/MessageActions.qml:94`, `MessageDelegate.qml:383` | Copy + one main action (Regenerate for replies, Edit for yours) + "⋮" for the rest. |
| U19 | medium | Resend and Regenerate use the same `view-refresh` icon (and the edit confirm button too), so they look identical on neighbouring messages. | `chat/MessageActions.qml:129-134,177-185,235-238` | Different icon for Resend (`edit-redo`). |
| U20 | medium | **Deleting one message has no confirm and no Undo** (UndoNotice kinds: clear, delete chat, project, restore, memory, info: no message). The trash icon sits in a row that appears on hover. | `chat/MessageActions.qml:347-354`, `chat/UndoNotice.qml:22-27` | Add a "message" Undo kind. |
| U21 | medium | Tool cards, the activity box and reasoning blocks are `AbstractButton`s with no background, so keyboard focus is invisible on them. | `chat/ToolCard.qml:72-83`, `chat/ActivityBox.qml:78-88`, `chat/ReasoningBlock.qml:30-40` | Draw a focus frame in `background`. |
| U22 | low | Three different disclosure arrows (trailing up/down; leading right/down; `ErrorActions` up/down). | `chat/ToolCard.qml:134`, `ActivityBox.qml:95`, `ReasoningBlock.qml:40`, `ErrorActions.qml:84` | One pattern: leading right/down. |
| U23 | medium | In an error card **"Try again" is always the highlighted button**, even when the error needs a fix first (no key, model gone). | `chat/ErrorActions.qml:47-60` | Make "Open settings" / "Change model" primary when they apply. |
| U24 | low | "Open settings" and "Change model" share the `configure` icon; "Open Settings" vs "Open settings" capitalisation differs. | `chat/ErrorActions.qml:57,66`, `ChatHeader.qml:127` | Distinct icon; one spelling. |
| U25 | low | The whole message text is the accessible name: a screen reader reads long replies twice. | `chat/MessageDelegate.qml:80-82` | Name "Reply from %1", text in description. |
| U26 | low | Usage line glued by `+` ("(interrupted)" + usage): fixed word order for translators. | `chat/MessageDelegate.qml:380` | `i18n("%1 (interrupted)", usage)`. |
| U27 | low | "Longer"/"Shorter" use list icons (`format-list-ordered/unordered`). | `chat/MessageActions.qml:260,265` | No icon, or zoom-in/out. |
| U28 | low | Code blocks: language label is the model's raw tag ("py", "python"); no line-wrap toggle (`NoWrap`). | `chat/CodeBlock.qml:49-62,107` | Normalise names; a Wrap button beside Copy. |
| U29 | low | Reply sender is the model id ("openrouter/auto") rather than the AI's name from Personality (`mockup-hover-light.png`). Technical for most people. | `chat/SenderName.qml` | Show the AI name; model id in the tooltip / usage line. |

## 4. Message box (composer)

| # | Sev | Finding | Where | Suggestion |
|---|---|---|---|---|
| U30 | medium | The fold rule `width < gridUnit * (18 + 2 * visibleCount)` ignores Send (≥5 gridUnit), dictation, the context ring and Stop; at 20 gridUnit with dictation on the input is ~11 gridUnit, and Stop + Queue while a reply runs take ~10. | `chat/Composer.qml:37` | Fold from real implicit widths; icon-only Send/Stop when narrow. |
| U31 | medium | The dictation button never folds into More. | `chat/Composer.qml:283-313` | Add it to `ComposerTools`. |
| U32 | low | The voice spinner tests English substrings of `statusText` ("Loading", "Transcribing", "Processing"); `ComposerStatus` compares "Reading aloud…", "Paused" and falls back to raw English for unknown states. Rewording or translating breaks the spinner. | `chat/Composer.qml:310`, `chat/ComposerStatus.qml:158-194` | A `state` enum on `VoiceManager`. |
| U33 | low | "Queue" uses `list-add`, the same "+" as New chat. | `chat/Composer.qml:333` | `media-playlist-append`. |
| U34 | low | Send is disabled while attachments load, with no tooltip saying why. | `chat/Composer.qml:337` | "Waiting for the files to be read". |
| U35 | low | The key hint "Enter sends · Shift+Enter adds a line · / for commands and templates" is small, 0.7 opacity, elided when narrow, and the empty state says "Type /…" again (`mockup-empty-light.png`). | `chat/ComposerStatus.qml:171,229`, `chat/EmptyState.qml:125` | Say it once, wrapped; hide after the first few sends. |
| U36 | low | Attach tooltip lists "images, PDF, CSV, Word documents"; the dialog also takes txt/md/json; dialog title "Attach Files" is Title Case. | `chat/ComposerTools.qml:40`, `chat/AttachDialog.qml:24-26` | Same list; sentence case. |
| U37 | low | The mode line ("OpenCode agent") is shown twice on an empty chat: in the empty state and in the status row above the box. | `chat/EmptyState.qml`, `chat/ComposerStatus.qml` | Keep one. |

## 5. Overlays and panels

| # | Sev | Finding | Where | Suggestion |
|---|---|---|---|---|
| U38 | **high** | **No overlay gives the focus back to the message box when it closes** (Esc or Close only set `visible = false`). Only `ComposerPicker` calls `chat.focusInput()`. Keyboard users lose their place. | `chat/TaskList.qml:34,70,139`, `chat/AcpSessionList.qml:90,140`, `chat/ScheduleOverlay.qml:63`, `chat/SideChatPanel.qml:32-36,79`, `ChatSettingsDialog.qml:51,78,127` | Call `chat.focusInput()` on close, in one shared overlay base. |
| U39 | medium | Overlays block the mouse but not the keyboard: Tab walks into the header and composer behind them. | `chat/TaskList.qml:30-44`, `ScheduleOverlay.qml:28-43`, `SideChatPanel.qml:48-52`, `AcpSessionList.qml` | `FocusScope` + `enabled: false` on the main column while open. |
| U40 | medium | **Esc in Chat info stops a running reply** instead of only closing the panel: it lacks the `Keys.onShortcutOverride` the other overlays have. | `ChatSettingsDialog.qml:78`, `chat/ChatShortcuts.qml:91-104` | Same `onShortcutOverride` as `TaskList.qml:32`. |
| U41 | medium | Chat info drops unsaved edits silently on Esc, close or switching chat; "Unsaved changes" is shown but nothing asks. | `ChatSettingsDialog.qml:78-91,246` | Ask, or keep the draft. |
| U42 | medium | Chat info's "Apply" closes the panel (HIG: Apply keeps it open, OK closes); "Reset" doesn't say reset to what; Apply is a `highlighted` button instead of `PrimaryButton`. | `ChatSettingsDialog.qml:238-257` | "Save" as `PrimaryButton`; "Use main settings" for Reset. |
| U43 | medium | **Export problems are added to the chat as error messages** (and saved in its history); "Export cancelled: invalid destination" says cancelled when it failed. | `chat/HelperCommands.qml:44-55` | Status line or `NoticeBanner`, not the chat. |
| U44 | low | Side chat: question says "Delete", buttons say "Drop"; heading level 4 vs 2 (TaskList) vs 3 (Chat info). Labels "You"/"Assistant" ignore the Personality names. | `chat/SideChatPanel.qml:52-62,95-107,200-210` | One verb, one heading level, the names. |
| U45 | low | The Undo notice vanishes after 8 s even while the pointer is on it; its close button has no tooltip. | `chat/UndoNotice.qml:79-122,204` | Pause on hover/focus. |
| U46 | low | Background tasks: two paragraphs before "No tasks yet."; the inline remove confirm does not take focus. | `chat/TaskList.qml:77-127` | Empty state first; focus the confirm. |
| U47 | low | Four different ways to close an overlay (icon top-right, "Back to chat" top-left, Cancel at the end, icon + Apply). | TaskList, SideChatPanel, ScheduleOverlay, ChatSettingsDialog | One `OverlayHeader`: Back + title. |

## 6. Panel icon

| # | Sev | Finding | Where | Suggestion |
|---|---|---|---|---|
| U48 | medium | The panel icon is a bare `MouseArea`: no `Accessible.name`/role, not focusable, no Enter/Space. | `chat/PanelIcon.qml:17-58` | Button role, `Plasmoid.title` as name, keys. |
| U49 | medium | **The widget never sets `Plasmoid.status = NeedsAttention`** while the AI waits for an approval or answer. Hidden in the system tray, it only shows a dot on an icon nobody sees. | `main.qml` (no `Plasmoid.status` anywhere) | NeedsAttention while a permission/question is pending; Active while streaming. |
| U50 | medium | Animated icons and videos ignore reduced motion (`PanelBadge` checks `longDuration`, the GIF/APNG/video path does not). | `chat/PanelIcon.qml:113-132` | Pass `Kirigami.Units.longDuration === 0` to `shouldPlay`. |
| U51 | low | Badge states differ only by colour (working, done, needs you, error). | `chat/PanelBadge.qml:14-17` | Different glyph for error and needs-you. |
| U52 | low | Popup minimum size in raw pixels (500 × 620) when not inline: ignores font size and scale. | `main.qml:532-533` | `gridUnit * 28` × `* 34`. |

## 7. First run

| # | Sev | Finding | Where | Suggestion |
|---|---|---|---|---|
| U53 | **high** | "Skip", "Get a key" and the terms link are rich-text links in labels: **not reachable with Tab**, so a keyboard-only user cannot skip setup or open the key page. | `chat/FirstRunChoose.qml:97-106`, `chat/FirstRunKey.qml:37-47` | `Kirigami.UrlButton` / flat buttons. |
| U54 | medium | When KWallet is unavailable the key step shows an error with only "Back". | `chat/FirstRunKey.qml:95-120` | Add "Skip" / "Open settings". |
| U55 | low | Every online service repeats "Needs your own key" (`first-run-narrow.png`: 7 identical lines), and "Skip" is below the fold on a narrow widget. | `chat/FirstRunChoose.qml:72-106` | Say it once under "Online services"; put Skip at the top. |

## 8. Accessibility (other)

| # | Sev | Finding | Where |
|---|---|---|---|
| U56 | low | Context ring and privacy badge are Tab stops with a StaticText role that only show a tooltip. | `chat/ContextRing.qml:42-52`, `chat/PrivacyBadge.qml:47-50` |
| U57 | low | Project colour swatches are "Colour 1…", Space works, Return doesn't. | `chat/ProjectEditor.qml:116-140` |
| U58 | low | Icon-only remove buttons with no tooltip (quote chips, Undo close). | `chat/QuoteChips.qml:113-123`, `chat/UndoNotice.qml:204` |
| U59 | low | Starter chip name becomes "Start with Continue: <title>". | `chat/EmptyState.qml:172` |

## 9. Wording and consistency

| # | Sev | Finding | Where |
|---|---|---|---|
| U60 | medium | **Delete / Remove / Drop** for the same kind of action, with two icons (`trash-empty`, `edit-delete`): chats and messages "Delete", tasks "Remove"/"Keep", side chats "Drop", attachments and quotes "Remove". | `SessionList.qml:353`, `MessageActions.qml:352`, `TaskList.qml:117-123`, `SideChatPanel.qml:62,105`, `PendingFiles.qml:101`, `QuoteChips.qml:122` |
| U61 | low | "Start a conversation" vs "chat" everywhere else. | `chat/EmptyState.qml:94` |
| U62 | low | Capitalisation: "Open Settings" / "Open settings", "Attach Files", "New Chat". | `ChatHeader.qml:127`, `ErrorActions.qml:57`, `AttachDialog.qml:24` |
| U63 | low | "Direct" as a mode name in user text ("The mode is now Direct. This chat stays in OpenCode mode"). | `chat/ModeMismatchBanner.qml:25`, `ComposerPicker.qml:40` |
| U64 | low | Developer wording in the folder bar: "Clear the workspace (No workspace)", "uses model from opencode.json", "Sync session history from OpenCode". | `chat/WorkspaceBar.qml:135,159,176` |
| U65 | low | "Allow" and "Always allow" share an icon; "Always allow" is a lasting decision with no extra hint; "Reject" vs "Dismiss" in QuestionCard. | `chat/PermissionButtons.qml:22-62`, `QuestionCard.qml:108` |
| U66 | low | Two tooltip APIs (`PC3.ToolTip` and `QQC2.ToolTip`); three button styles for the main action (`PrimaryButton`, `highlighted: true`, plain). | `RenameRow.qml:44,52`, `TaskList.qml:68`, `ChatSettingsDialog.qml:254`, `SideChatPanel.qml:59-86` |

---

## Suggestions (bigger ideas)

1. **One `OverlayPage` component**: focus scope, Esc with shortcut override, focus back to the
   message box, one header (Back + title), click blocker. Fixes U38–U41, U47 at once.
2. **One `IconToolButton`**: accessible name, delayed tooltip, optional checked state. Fixes U4, U5,
   U58, U66.
3. **Calm message actions**: Copy + one main action + "⋮"; always visible on touch (U17, U18).
4. **Responsive header** with width tiers like the composer (U1).
5. **One place for short feedback** (copy done, export result, undo, voice state) instead of a mix
   of chat error messages, status line and banners (U43).
6. **Voice state enum** with translated texts in `VoiceManager` (U32).
7. **Reduced-motion pass**: one check used by the panel animation, badge pulse and list slide (U50).
8. **One delete vocabulary and Undo everywhere** instead of confirms (U20, U60).
9. **Show keyboard shortcuts** in menus and tooltips, and a "Keyboard shortcuts" item in More.
10. **`Plasmoid.status = NeedsAttention`** while the AI waits for you (U49): the single biggest
    win for people who keep the widget in the system tray.

## Top 10 to do first

U17 (touch actions), U53 (first-run keyboard), U38/U40 (overlay focus and Esc), U49
(NeedsAttention), U2 (hover menu), U20 (undo message delete), U11 (rename/delete slot), U23
(error primary action), U43 (export errors in chat), U18 (fewer message buttons).
