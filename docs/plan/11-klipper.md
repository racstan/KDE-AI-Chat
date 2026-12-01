# 11. Klipper: "Ask KDE AI Chat" on a clipboard entry

Goal `klipper-ask-ai`. Status: **researched, not built.** The one blocker is how Klipper hands the text to a command (see "Verdict").

## What Klipper's actions are (Plasma 6, plasma-workspace master)

Sources (all under `https://invent.kde.org/plasma/plasma-workspace/-/raw/master/klipper/`): `klipper.kcfg`, `urlgrabber.cpp`, `klipper.cpp`, `klipper.h`, `configdialog.cpp`, `clipcommandprocess.cpp`. Read by a research helper, not by running Klipper. Not checked: the clipboard applet's QML (`applets/clipboard`).

**Storage.** `~/.config/klipperrc`. Actions are not kcfg entries; `urlgrabber.cpp` writes them by hand:

- `[General]` `Number of Actions`.
- `[Action_N]` (N from 0): `Description`, `Regexp`, `Automatic` (default true), `Number of commands`.
- `[Action_N/Command_M]`: `Commandline`, `Description`, `Enabled` (**default false**: a command without `Enabled=true` never shows or runs), `Icon`, `Output` (0 ignore, 1 replace, 2 add).

**Reading and writing.** Read at startup and on `reloadConfig()` (`URLGrabber::loadSettings`). `URLGrabber::saveSettings` rewrites `Number of Actions` and every `Action_N` from memory (called from `saveSession`, the config dialog Apply, and `clearClipboardHistory`). It never deletes groups, and it does not touch groups with other names. There is no file watching: an edit made while Klipper runs is **overwritten by the next save from memory** unless Klipper was told to reload first.

**D-Bus** (`org.kde.klipper`, `/klipper`, interface `org.kde.klipper.klipper`): `getClipboardContents`, `setClipboardContents`, `clearClipboardContents`, `clearClipboardHistory`, `saveClipboardHistory`, `getClipboardHistoryMenu`, `getClipboardHistoryItem(i)`, `showKlipperPopupMenu`, `showKlipperManuallyInvokeActionMenu`, and **`reloadConfig()` (since Plasma 6.3)**. `reloadConfig` re-parses klipperrc and reloads the actions. No call for an older Plasma.

**Popup on copy.** Needs `URLGrabberEnabled=true` (default **false**) and an action with `Automatic=true`, a matching regexp and an enabled command. An action with `Automatic=false` never pops up by itself. It only appears when the user invokes actions by hand, and then the regexp is the only filter. `NoActionsForWM_CLASS` does not exist in Plasma 6; the real keys are `URLGrabberEnabled`, `ActionOnSelection`, `TimeoutForActionPopups` (8 s), `StripWhiteSpace`, `ReplayActionInHistory`, `EnableMagicMimeActions`. So an always-matching regexp with `Automatic=false` would **not** be intrusive.

**Manual invoke.** `showKlipperManuallyInvokeActionMenu` and the "Manually Invoke Action on Current Clipboard" shortcut act on the **current top entry only**. Per-entry invoke from history goes through `HistoryModel::actionInvoked` (the history view shows a button for entries with a matching action). Whether the Plasma 6 applet shows that button for every entry is unverified.

**How the text reaches the command** (`clipcommandprocess.cpp`): `%s` (also `%u %U %f %F`, and `%0`-`%9` for regexp captures) is replaced by the text, shell-quoted, and the command runs with `KProcess::setShellCommand`. Nothing goes to stdin or the environment.

## Verdict

An action group would be installable and removable reliably on Plasma 6.3+ (write our `Action_N`, mark it with a fixed `Description`, call `reloadConfig`; to remove it, drop only our group, renumber and call `reloadConfig`). It would not pop up on copy (`Automatic=false`).

**But the entry's text can only arrive on the command line** (`%s`). The ask-inbox rule is that text never goes on a command line, where other users can read it in `/proc/<pid>/cmdline` for as long as the process lives. Klipper offers no stdin or file route, and no way to pass an entry number. A workaround (pass only a prefix with a regexp capture, then find the entry through `getClipboardHistoryItem`) still leaks that prefix and can pick the wrong entry. So this is **not built**.

Smaller problems if it were built: Plasma older than 6.3 has no reload call (the entry would appear after a plasmashell restart, and could be lost by a save in between); a user with many actions of their own shares one numbered list with us; the applet's per-entry button is unverified.

## Options for the owner

1. **Accept argv exposure** for this feature only: same exposure as any Klipper action, short-lived process, own machine. Then build as planned (switch `klipperAskEnabled`, default off, "heavy", desktop group; install and remove in `kdeaichat/desktop_integration.py`; command `scripts/kdeaichat-ask --stdin-arg`-style entry that quotes the text and never sends). The Features text must say the text is briefly visible to other users of the computer.
2. **Drop Klipper** and rely on the selection shortcut (Meta+Alt+A), which already quotes the selected text.
3. Wait for Klipper to offer a stdin or file route (none exists in the sources read).
