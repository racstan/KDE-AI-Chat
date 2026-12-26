# Features

Open **Settings → Features** (right-click the widget and choose **Configure KDE AI Chat...**) to turn the optional parts of the widget on or off. Every switch has a short explanation under it and a line saying which page holds the feature's other options.

A feature that is off adds nothing to the chat: its buttons and shortcuts are gone, and nothing runs in the background for it. Features that are heavy, or that send something to the AI or a server, are off until you turn them on.

| Feature | Starts | Options on |
| --- | --- | --- |
| Memory | on | Settings → Memory |
| Clickable answers | off | none ([details](tools.md#clickable-answers)) |
| Side chats | off | none ([details](chats.md#side-chats)) |
| Sub-agents | off | none ([details](tools.md#sub-agents)) |
| Charts and diagrams | on | none. In direct chats the AI is told the chart format, about 80 tokens with each message (not when all your instructions are off) |
| Spending and budgets | off | Settings → Spending: tokens and cost per provider used this month (direct, OpenCode and Pi chats; AG-UI chats are not counted), with optional monthly budgets |
| Read web pages | off | Settings → Tools |
| Watch web pages | off | Settings → Schedules → Watches ([details](watches.md)) |
| Background tasks | off | none: start one with **Run as background task** or `/task` ([details](tasks.md)) |
| Read aloud | off | Settings → Voice |
| Dictation | off | Settings → Voice |
| Ask from KRunner | off | Settings → Desktop integration |
| Ask about a file in Dolphin | off | Settings → Desktop integration |
| Ask about selected text | off | Settings → Desktop integration |
| Quick actions on selected text | off | Settings → Desktop integration → Actions |
| Ask about my screen | off | Settings → Desktop integration |
| KDE Connect: send to phone, ask from phone | off | Settings → Desktop integration → Ask from phone ([details](desktop-integration.md#kde-connect-send-to-phone-ask-from-phone)) |
| Panel icon status | on | none: a dot on the panel icon (see [Customising](customising.md)) |

The switch lives only on the Features page. The page of the feature keeps the detailed options (the voice, the KRunner word, the memory size) and shows a one-line note while the feature is off, such as "Dictation is off. Turn it on in Settings → Features." Press OK or Apply to save; the KRunner, Dolphin and shortcut files are installed or removed then, as before.

## For developers: adding a feature

1. Add a Bool entry with its default to `contents/config/main.xml` (heavy or privacy-sensitive features: `false`).
2. Add the same key and default to `featureDefaults` in `contents/ui/chat/Prefs.js`.
3. Add one entry to `contents/ui/config/Features.js`: id, key, group, title, explanation, the settings page with its options, heavy, default.
4. Add one `property bool cfg_<key>` line to `contents/ui/ConfigFeatures.qml`.
5. Make the feature's code do nothing when the key is off, and give its settings page a note for the off state. Never bind the key on that page: two pages saving one key overwrite each other.

`tests/test_features.py` checks the registry against `main.xml` and `Prefs.js`, that every entry has a title and an explanation, and that no switch key is bound on two pages.
