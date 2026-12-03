# UI/UX Audit (2026-12-03)

Scope: QML/JS UI under `org.kde.plasma.kdeaichat/contents/`, `tests/test_qml.py` (`3 passed`), `qmllint6` diagnostics, and rendered Breeze Light/Dark mockups and stress screenshots (`build/qml-screens/`, `docs/media/`).

## Checked and fixed (2026-12-03)

Each item was checked against the code and renders; fixes are in commits 9157b3a and 4997e30 (tests: `tst_ui_audit_fixes.qml`, `tst_chat_info.qml`, `tst_stress_{tools,voice,personality}.qml`).

| Item | Verdict | Done |
|---|---|---|
| 1 PrimaryButton contrast | Correct | Text from the Selection colours; disabled = neutral fill + disabled text |
| 2 TemplateSuggestions | Half right: Plasma's list highlight is a light tint, so normal text is correct there (the notice rows' `highlightedTextColor` was the wrong one) | Scrollbar, `fillWidth`, notice rows use normal text |
| 3 Tools narrow overflow | Correct | Fixed |
| 4 Voice / ProviderEditor widths | Correct (the Engine help line was elided text, not cut by width) | Fixed |
| 5 Personality boxes | Partly: 800-char cap bounds growth, but empty boxes were one line | 4–10 gridUnit box that scrolls inside |
| 6 False "Unsaved changes" | Correct (test fails before the fix) | `filling` guard in `ChatOverridesForm.fill()` |
| 7 Rename fields | Correct (also the draft was set after the row opened) | Refreshed on open, focus + select, Esc cancels |
| 8 Overlays and Esc | Esc part correct | Esc closes TaskList / AcpSessionList / ScheduleOverlay; side chat and rename take Esc before the stop shortcut. Grip below overlays left as is (they are modal; the grip would cover their close button) |
| 9 Chat info / EmptyState / ComposerPicker | Correct | Chat info covers a chat narrower than 40 gridUnit; empty state scrolls; picker kept inside the window |
| 10 Untranslated string | Correct | Fixed |
| 10 Paste double-acts | Partly: Ctrl+V did the same, not "unlike" | Both skip `file://`-only text |
| 10 Read-only implicitWidth | Wrong: `implicitWidth` is writable, set on purpose (FirstRunKey's comment explains the loop it avoids) | — |
| 10 `moreMenu.itemAt(1)` | Correct index today, just brittle | Found by its submenu now |
| Inconsistencies: SideChatPanel | Correct | Send key, text size, selectable replies with checked links, PrimaryButton, PC3 scrollbar |
| Stale ChatOverridesForm comment | Correct | Removed |
| ModeChooser ACP note | By design: ACP is an opt-in beta; a second "turned off" line breaks the calm-settings rule (and `tst_setting_help`) | — |
| FirstRunKey CTA | Correct | PrimaryButton |
| Overlay chrome, ResetRow, tooltips | Real but cosmetic | Done: tooltips on overlay/rename buttons, `window-close` in the schedule editor, per-row resets on Chat's upper half |
| UX suggestions 1–6 | Suggestions | All done: 1 Chat info covers a narrow chat; 2 room under the last message while Latest shows; 3 tools fold into a More menu when the input would get under ~18 gridUnit (`chat/ComposerTools.qml`); 4 row actions always shown with touch input; 5 code language plain text; 6 save-at-once hints on Connection, Memory, Schedules |

---

## 1. Bugs

### High-impact visual & contrast bugs

1. **`PrimaryButton` renders dark text/icons on the accent fill (and near-invisible disabled text in Breeze Dark)**
   - **Where:** `org.kde.plasma.kdeaichat/contents/ui/chat/PrimaryButton.qml:9-49`
   - **Cause:** `PrimaryButton` defines `accent: Kirigami.Theme.highlightColor` and `onAccent: Kirigami.Theme.highlightedTextColor` on a `QQC2.Button { highlighted: true }`. Because a button inherits `Kirigami.Theme.Button` rather than `Selection`, `onAccent` resolves to dark foreground text (`#232629`) in both Breeze Light and Breeze Dark (`Try again`, `Allow`, `Submit`, `Send` in `mockup-error-dark.png`, `mockup-templates-light.png`, `mockup-permission-question-light.png`).
   - **Impact:** When disabled (`Send` in `mockup-conversation-dark.png`, `mockup-history-dark.png`, `mockup-error-dark.png`), `opacity: 0.4` on the background combined with `opacity: 0.6` on dark `onAccent` produces dark charcoal text on a dark blue-grey fill, making the button nearly unreadable.
   - **Fix:** Read `highlightedTextColor` from a `Kirigami.Theme.Selection` scope (`Kirigami.Theme.colorSet: Kirigami.Theme.Selection; Kirigami.Theme.inherit: false`) for `onAccent`, and use a higher-contrast disabled treatment (e.g., muted neutral fill with `disabledTextColor`).

2. **`TemplateSuggestions` highlighted row omits `highlightedTextColor` and misses a scrollbar**
   - **Where:** `org.kde.plasma.kdeaichat/contents/ui/chat/TemplateSuggestions.qml:78-147`
   - **Cause:** Notice rows (lines 135, 144) set `color: parent.textColor` (`highlightedTextColor` when selected), whereas the normal command/template `RowLayout` labels (lines 108–124) leave default text color—rendering dark text on the blue highlight in Breeze Light (`mockup-templates-light.png`). In addition, the `RowLayout` at line 104 omits `Layout.fillWidth: true`, and the `ListView` (line 78) has no `QQC2.ScrollBar.vertical: PC3.ScrollBar {}` despite capping height at `gridUnit * 10` (`commands-list.png` clips `/fix` mid-row with no scroll indicator).

### Narrow-window layout & overflow bugs in Settings

3. **Settings › Tools overflows narrow windows and clips buttons**
   - **Where:** `org.kde.plasma.kdeaichat/contents/ui/ConfigTools.qml:183-318`
   - **Details:**
     - `serversArea` `ScrollView` (line 185) sets `Layout.preferredWidth: Kirigami.Units.gridUnit * 28` inside `Kirigami.FormLayout` (`wideMode: true`), overflowing the right edge in `stress-tools-narrow.png`.
     - `Search key:` sets `keyField` `Layout.preferredWidth: Kirigami.Units.gridUnit * 16` next to `Save` and `Remove` (line 312), slicing the `Remove` button in half at the right edge of `stress-tools-narrow.png`.
     - `serversStatus` (line 205), `checkNothing` (line 236), and `checkRow` (line 246) omit `Layout.preferredWidth: 0` (and `checkNothing` omits `Layout.fillWidth: true` and `wrapMode: Text.Wrap`), inflating `FormLayout` width contrary to `docs/kirigami-formlayout-guide.md`.
     - `searxField` (line 285) uses `Layout.preferredWidth: Kirigami.Units.gridUnit * 20` instead of `Layout.fillWidth: true` + `Layout.maximumWidth`.

4. **Settings › Voice & `ProviderEditor` force wide minimum widths inside `FormLayout`**
   - **Where:**
     - `org.kde.plasma.kdeaichat/contents/ui/config/TtsOption.qml:55-132`
     - `org.kde.plasma.kdeaichat/contents/ui/config/DictationSettings.qml:77-150`
     - `org.kde.plasma.kdeaichat/contents/ui/ConfigVoice.qml:224`
     - `org.kde.plasma.kdeaichat/contents/ui/config/ProviderEditor.qml:99,142,176`
   - **Details:** `TtsOption.qml` sets `Layout.minimumWidth: Kirigami.Units.gridUnit * 18` on `TextField`s (line 101) and `gridUnit * 14` on `keyField` (line 129), pushing `Server URL`, `Speech model`, and `Voice` past the right scrollbar in `stress-voice-narrow.png` (where the `SettingHelp` line under `Engine:` is also truncated at the right edge). `DictationSettings.qml` (line 79) overrides `SettingHelp` with `Layout.preferredWidth: Kirigami.Units.gridUnit * 24` and sets `gridUnit * 18` on `sttTestResult` (line 149); `ProviderEditor.qml` (lines 99, 142, 176) sets `Layout.preferredWidth: Kirigami.Units.gridUnit * 20` on wrapping labels instead of `0`.

5. **Settings › Personality multi-line boxes collapse when empty and grow unbounded when full**
   - **Where:** `org.kde.plasma.kdeaichat/contents/ui/ConfigPersonality.qml:85-118`
   - **Details:** `Box` sets `Layout.minimumWidth: Kirigami.Units.gridUnit * 20` and `implicitHeight: Kirigami.Units.gridUnit * 4` with no `Layout.maximumHeight`. In `stress-personality-narrow.png`, empty `About you` and `Always / never` fields shrink to ~1.5 lines (because the character counter label shares `gridUnit * 4`), while `In your words` with 800 characters expands vertically across the page instead of scrolling inside its `ScrollView`.

### Functional & state bugs in Chat UI

6. **Opening Chat info on an OpenCode chat falsely marks `"Unsaved changes"`**
   - **Where:** `org.kde.plasma.kdeaichat/contents/ui/chat/ChatOverridesForm.qml:49-86,215-258`, `org.kde.plasma.kdeaichat/contents/ui/chat/ChatSettingsDraft.qml:213-227`
   - **Cause:** `ChatSettingsDraft.load()` clears `loading = false` synchronously, then triggers async `refreshOpenCode()` / `refreshAgents()`, which emit `listsChanged()`. `ChatOverridesForm.onListsChanged` calls `fill(false)` and assigns `.model` and `.editText` on `ocProviderCombo`, `ocModelCombo`, and `agentCombo`. Unlike `modelCombo` (line 162, guarded by `if (activeFocus)`), `ocProviderCombo` (line 220) and `agentCombo` (line 254) have no focus/loading guard, and `ocModelCombo` (line 237) calls `form.edited()` even when `!activeFocus`—setting `draft.dirty = true` without user input.

7. **Broken `text` bindings, missing auto-focus, and missing `Esc` cancel in chat rename fields**
   - **Where:** `org.kde.plasma.kdeaichat/contents/ui/chat/RenameRow.qml:23-42`, `org.kde.plasma.kdeaichat/contents/ui/chat/SessionList.qml:284-293`
   - **Cause:** Both `TextField`s bind `text: ...Draft` and overwrite `...Draft = text` in `onTextChanged`, permanently breaking the QML property binding on the first keystroke. Since neither field is destroyed between renames (`SessionList` delegates stay cached with `cacheBuffer: 5000`), reopening rename can display stale draft text from a prior edit.
   - Neither field handles `Keys.onEscapePressed` to cancel renaming (and `ChatShortcuts.qml:95` only binds `Esc` to `loading || editingMessageIndex >= 0`), so pressing `Esc` closes the Plasma popup instead. `RenameRow` also does not focus its `TextField` when opened.

8. **Overlays cover `ResizeHandle` and lose `Esc` to `ChatShortcuts`**
   - **Where:** `org.kde.plasma.kdeaichat/contents/ui/FullRepresentationContent.qml:181-227`, `org.kde.plasma.kdeaichat/contents/ui/chat/ChatShortcuts.qml:91-104`
   - **Details:** `ResizeHandle` sits at `z: 1001`, while `ScheduleOverlay`, `TaskList`, `AcpSessionList`, and `SideChatPanel` fill the popup at `z: 1002`, blocking popup resizing while any overlay is open. `ScheduleOverlay.qml`, `TaskList.qml`, and `AcpSessionList.qml` lack `Keys.onEscapePressed` handling, and `ChatShortcuts.qml`'s `Qt.WindowShortcut` `Esc` handler stops the active main-chat stream/edit instead of letting `SideChatPanel` handle `Esc`.

9. **Narrow/short popup clipping in `ChatSettingsDialog`, `EmptyState`, and `ComposerPicker`**
   - **Where:**
     - `org.kde.plasma.kdeaichat/contents/ui/ChatSettingsDialog.qml:71` + `org.kde.plasma.kdeaichat/contents/ui/FullRepresentationContent.qml:102`: `Chat info` enforces a minimum width of `gridUnit * 19` (~342 px) via right margin on `mainContentColumn`. At the popup minimum (`500 px`, `chat-settings-light.png`), the chat column shrinks to ~150 px and clips `Send`; at the desktop inline minimum (`gridUnit * 20` ≈ 360 px), the chat shrinks to ~18 px.
     - `org.kde.plasma.kdeaichat/contents/ui/chat/EmptyState.qml:62-66`: Centered `ColumnLayout` with no `Flickable` (unlike `FirstRun.qml:247`), so short windows clip top/bottom content against `ChatBody`'s `clip: true`.
     - `org.kde.plasma.kdeaichat/contents/ui/chat/ComposerPicker.qml:162`: `y: -height - Kirigami.Units.smallSpacing` does not cap height to available space above the composer, allowing the top of the picker to extend above short popups.

10. **Other small functional bugs**
    - **Untranslated string:** `"Replace stored history"` in `org.kde.plasma.kdeaichat/contents/ui/FullRepresentationContent.qml:125` is missing `i18n(...)`.
    - **Paste button double-acts on copied files:** `org.kde.plasma.kdeaichat/contents/ui/chat/Composer.qml:330-335` runs both `checkClipboardForAttachments()` and `readClipboardText()`, which can attach a copied file *and* insert its `file://...` URI text into `msgInput` (unlike `Ctrl+V` at lines 246–248).
    - **Read-only `implicitWidth`/`implicitHeight` on `Control`s:** `org.kde.plasma.kdeaichat/contents/ui/chat/WorkspaceBar.qml:143-144` and `org.kde.plasma.kdeaichat/contents/ui/chat/FirstRunKey.qml:67-68` write `implicitWidth`/`implicitHeight` directly on `PC3.ComboBox` (flagged in `docs/qt-layout-attached-properties.md`) instead of `Layout.preferredWidth`/`Layout.preferredHeight`.
    - **Brittle hardcoded menu index:** `org.kde.plasma.kdeaichat/contents/ui/chat/ChatHeader.qml:251-253` hardcodes `moreMenu.itemAt(1)` for the `Move to project` submenu hover trigger.

---

## 2. Inconsistencies

- **`SideChatPanel` diverges from main chat UX:** `org.kde.plasma.kdeaichat/contents/ui/chat/SideChatPanel.qml:159-248` ignores `chat.prefs.sendKey === "ctrlEnter"` (hardcoding `Enter` to send), ignores `chat.prefs.scaledFont`, renders Markdown in non-selectable `PC3.Label` without `onLinkActivated` (no text selection, no clickable links, no copy button), uses `QQC2.ScrollBar` instead of `PC3.ScrollBar`, and uses `PC3.Button` instead of `PrimaryButton` for Send.
- **Inconsistent overlay chrome & control libraries:** `org.kde.plasma.kdeaichat/contents/ui/ScheduleDialog.qml:84-131` uses `QQC2.ToolButton` (`dialog-close`) and `QQC2.Button`, whereas `TaskList.qml:59-64`, `AcpSessionList.qml:121-133`, and `ChatSettingsDialog.qml:120-126` use `PC3.ToolButton` (`window-close`) and `PC3.Button`, and `SideChatPanel.qml:56-61` uses a `"Back to chat"` button. `TaskList`, `AcpSessionList`, `ScheduleDialog`, and `RenameRow` `ToolButton`s also lack `QQC2.ToolTip`s that `ChatHeader` and `SessionList` provide.
- **Stale comment vs code in `ChatOverridesForm`:** `org.kde.plasma.kdeaichat/contents/ui/chat/ChatOverridesForm.qml:6-8` states the combo boxes use `QQC2.ComboBox` to avoid a libplasma 6.8 binding loop, but lines 125, 152, 215, 232, 249, and 388 all use `PC3.ComboBox`.
- **Asymmetric disabled-feature note in `ModeChooser`:** `org.kde.plasma.kdeaichat/contents/ui/config/ModeChooser.qml:68-72` shows an explanation when AG-UI is disabled in Features, but shows nothing when ACP is disabled.
- **Inconsistent per-row reset controls on Settings › Chat:** `org.kde.plasma.kdeaichat/contents/ui/config/BehaviourSettings.qml` (lower half of Settings › Chat) and `ConfigAppearance.qml` provide per-row `ResetRow` undo buttons, whereas the upper half of `ConfigChat.qml` does not.
- **Primary CTA button mismatch in `FirstRunKey`:** `org.kde.plasma.kdeaichat/contents/ui/chat/FirstRunKey.qml:114-120` uses `PC3.Button { highlighted: true }` (which does not render accented in Plasma) instead of `PrimaryButton`.

---

## 3. UX Suggestions

1. **Make `Chat info` responsive on narrow/inline layouts:** Below ~`gridUnit * 40`, overlay `ChatSettingsDialog` over the chat instead of shrinking `mainContentColumn` via `anchors.rightMargin`, so the header and composer stay usable.
2. **Reserve bottom clearance for the floating `"Latest"` / `"New messages"` button:** Add bottom padding/footer clearance to `ChatView`'s `ListView` when `userScrolledUp` is true, because `org.kde.plasma.kdeaichat/contents/ui/chat/ChatView.qml:329-337` currently floats the button directly over the last message's text and action icons.
3. **Give `Composer` a graceful narrow layout:** In `org.kde.plasma.kdeaichat/contents/ui/chat/Composer.qml:185-399`, when Voice STT + Attach + Paste + Screenshot + Run-as-task + ContextRing + Send + Stop (`loading`) are all visible in a 500 px popup or 360 px inline desktop widget, the 7+ controls squeeze `msgInput`. Collapse secondary tools into an overflow menu on narrow widths or wrap action icons onto a compact sub-row.
4. **Improve touch/accessibility visibility for `SessionList` row actions:** In `org.kde.plasma.kdeaichat/contents/ui/chat/SessionList.qml:163-164`, Rename/Archive/Delete only appear on hover or keyboard focus. Adding a subtle `⋮` button (or keeping the active row's actions reachable) avoids hidden actions on touchscreens and pointer-less navigation.
5. **Unify `PlainText` escaping on metadata:** `org.kde.plasma.kdeaichat/contents/ui/chat/CodeBlock.qml:54-60` renders `language` without `textFormat: Text.PlainText` or `elide: Text.ElideRight`, unlike `SenderName` and `ChatHeader`. Setting both prevents fenced-block tags from rendering rich text or overflowing.
6. **Clarify immediate-save vs Apply/OK behavior in Settings:** `Connection` (providers/keys), `Memory`, and `Schedules` persist immediately on their own Save/Add/Delete buttons, whereas other controls on `Connection` (mode, timeout, streaming), `Memory` (budget), and `Chat` wait for Settings' `OK`/`Apply`. Adding a brief inline hint (or clarifying sub-editor actions while `ScheduleDialog` is open in `ConfigSchedules`) avoids confusion when pressing the dialog's `Cancel` button.
