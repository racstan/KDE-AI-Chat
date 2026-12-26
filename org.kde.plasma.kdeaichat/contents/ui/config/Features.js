.pragma library

// The optional features of the widget: what Settings › Features lists, one switch each.
//
// To add a feature (project rule: every optional feature can be turned off, and when it is off its
// buttons, shortcuts and background work are gone):
//   1. contents/config/main.xml: a Bool entry with its default (heavy or privacy-sensitive: false).
//   2. chat/Prefs.js: the same key and default in `featureDefaults` (tests/test_prefs.py compares both).
//   3. Here: one entry in `features` below (id, key, title, explanation, group, page, heavy, default).
//   4. ConfigFeatures.qml: one `property bool cfg_<key>: <default>` line (a settings page can only save
//      keys it declares; tests/test_features.py checks that the page has one for every entry).
//   5. The feature's own code reads the key and does nothing at all when it is off; its detailed options go
//      on the settings page named in `page`, which shows a one-line note while the feature is off and does
//      not bind the key itself (no key may be bound on two pages: they would overwrite each other).
//   6. The explanation: plain words, what it does and when you would want it, one or two sentences.
//
// Fields: `group` is one of `groups`; `page` is the name of the settings page with the options;
// `heavy` marks a feature that is heavy or sends something to the AI or a server (off unless the user
// turns it on); `default` must equal main.xml; `directOnly` marks a feature that works in direct chats only
// (OpenCode and Pi chats get tools, skills and the like from OpenCode or Pi themselves, as extensions there);
// `beta` marks a new feature that has not been tried enough with real services yet: its title says "(beta)".

// Marks text for translation (xgettext -kI18N_NOOP); the QML shows it through i18n().
function I18N_NOOP(text) {
    return text;
}

var groups = [
    {"id": "chat", "title": I18N_NOOP("Chat")},
    {"id": "tools", "title": I18N_NOOP("Tools")},
    {"id": "voice", "title": I18N_NOOP("Voice")},
    {"id": "desktop", "title": I18N_NOOP("Desktop")}
];

var features = [
    {
        "id": "memory", "key": "memoryEnabled", "group": "chat", "page": "Memory", "heavy": false, "default": true,
        "title": I18N_NOOP("Memory"),
        "explanation": I18N_NOOP("The AI is reminded of the notes you asked it to keep when they fit what you ask. Turn off to chat without them; the notes are kept.")
    },
    {
        "id": "clickableAnswers", "beta": true, "directOnly": true, "key": "clickableAnswersEnabled", "group": "chat", "page": "Chat", "heavy": false, "default": false,
        "title": I18N_NOOP("Clickable answers"),
        "explanation": I18N_NOOP("When the AI offers choices they show as buttons under its reply, and results with sources show as cards that open in your browser when you click them. This adds two small tools (“suggest_replies” and “show_cards”) to requests in direct mode. Turn off to get plain replies only.")
    },
    {
        "id": "sideChats", "beta": true, "directOnly": true, "key": "sideChatsEnabled", "group": "chat", "page": "Chat", "heavy": false, "default": false,
        "title": I18N_NOOP("Side chats"),
        "explanation": I18N_NOOP("Adds a “Side chat” button to messages in direct mode: ask a side question about the chat up to that message without changing the chat itself, then add an answer to your next message or drop the side chat. Side chats have no tools. Turn off to hide them; the ones you made are kept.")
    },
    {
        "id": "webFetch", "directOnly": true, "key": "webFetchEnabled", "group": "tools", "page": "Tools", "heavy": true, "default": false,
        "title": I18N_NOOP("Read web pages"),
        "explanation": I18N_NOOP("Lets the AI open a web address and read the page with the “fetch_url” tool. Each page asks you first. Addresses on your own computer or network are refused.")
    },
    {
        "id": "watches", "beta": true, "key": "watchesEnabled", "group": "tools", "page": "Schedules", "heavy": true, "default": false,
        "title": I18N_NOOP("Watch web pages"),
        "explanation": I18N_NOOP("Checks web pages in the background, also when the widget is closed, and tells you when a page changes, a price drops below your number or a text appears, for example “in stock”. Only plain page fetches are made: nothing is sent to an AI, and addresses on your own computer or network are refused. Add and manage watches in Settings › Schedules › Watches.")
    },
    {
        "id": "backgroundTasks", "beta": true, "key": "backgroundTasksEnabled", "group": "tools", "page": "Tools", "heavy": true, "default": false,
        "title": I18N_NOOP("Background tasks"),
        "explanation": I18N_NOOP("Hand a longer job to its own task with “Run as background task” or /task: it keeps running after you close the chat and its result comes back to the chat with a notification. A task can send many requests to your AI provider and may need your approval for tools. Turning this off stops running tasks; their notes are kept.")
    },
    {
        "id": "agentTools", "directOnly": true, "key": "agentToolsEnabled", "group": "tools", "page": "Tools", "heavy": false, "default": false,
        "title": I18N_NOOP("Agent tools"),
        "explanation": I18N_NOOP("A direct chat with a workspace folder can let the AI list, read and search the files in that folder, and, if you allow it on Settings › Tools, change files and run commands there, each only after you say yes. Turn off to remove these tools from every chat.")
    },
    {
        "id": "skills", "directOnly": true, "key": "skillsEnabled", "group": "tools", "page": "Tools", "heavy": false, "default": false,
        "title": I18N_NOOP("Skills"),
        "explanation": I18N_NOOP("A direct chat can use skills: folders with a SKILL.md that tell the AI how to do a particular job. The AI sees each skill's name and one line about it, and reads the full instructions only when it needs them. Skills are only instructions, nothing in them is run. Choose which skills are on in Settings › Tools. Turn off to chat without them.")
    },
    {
        "id": "subAgents", "beta": true, "directOnly": true, "key": "subAgentsEnabled", "group": "tools", "page": "Tools", "heavy": true, "default": false,
        "title": I18N_NOOP("Sub-agents"),
        "explanation": I18N_NOOP("Lets the AI in a direct chat hand parts of a job to sub-agents that work on their own, also several at once, and get only their answers back. This can send many requests to your AI provider. A sub-agent can use only the tools that already run without asking you. Turn off to remove the “run_subagent” tool from requests.")
    },
    {
        "id": "readAloud", "key": "voiceTtsEnabled", "group": "voice", "page": "Voice", "heavy": true, "default": false,
        "title": I18N_NOOP("Read aloud"),
        "explanation": I18N_NOOP("Adds a speaker button under each reply that reads it out loud. Choose the voice on the Voice page.")
    },
    {
        "id": "dictation", "key": "sttEnabled", "group": "voice", "page": "Voice", "heavy": true, "default": false,
        "title": I18N_NOOP("Dictation"),
        "explanation": I18N_NOOP("Adds a microphone button: speak instead of typing and your words are written into the message box. The speech is turned into text on this computer unless you pick a server on the Voice page.")
    },
    {
        "id": "krunner", "keys": ["krunner"], "key": "krunnerEnabled", "group": "desktop", "page": "Desktop integration", "heavy": true, "default": false,
        "title": I18N_NOOP("Ask from KRunner"),
        "explanation": I18N_NOOP("Adds KDE AI Chat to KRunner (open it with %1): type a word and a question, for example “ai why is the sky blue”, and the widget opens and sends it. This adds a small file outside the widget; it is removed when you turn this off.")
    },
    {
        "id": "dolphinMenu", "key": "dolphinMenuEnabled", "group": "desktop", "page": "Desktop integration", "heavy": true, "default": false,
        "title": I18N_NOOP("Ask about a file in Dolphin"),
        "explanation": I18N_NOOP("Adds “Ask KDE AI Chat about this file” to Dolphin’s right-click menu for text files, PDFs, Word documents and pictures. The file goes to the AI only when you send your message. This adds a small file outside the widget; it is removed when you turn this off.")
    },
    {
        "id": "selectionShortcut", "keys": ["selection"], "key": "selectionShortcutEnabled", "group": "desktop", "page": "Desktop integration", "heavy": true, "default": false,
        "title": I18N_NOOP("Ask about selected text"),
        "explanation": I18N_NOOP("Adds a keyboard shortcut (%1) that works in any app: select some text, press it, and the widget opens with the text quoted in the message box. Nothing is sent until you send it. The shortcut is removed when you turn this off.")
    },
    {
        "id": "quickActions", "keys": ["action1", "action5"], "key": "quickActionsEnabled", "group": "desktop", "page": "Desktop integration", "heavy": true, "default": false,
        "title": I18N_NOOP("Quick actions on selected text"),
        "explanation": I18N_NOOP("Select text in any app and press %1 to %2 to rewrite it, fix its grammar, shorten it, explain it or translate it. The selected text is sent to the AI provider you set up, and the result is copied so you can paste it. You can change the five actions on the Desktop integration page. The shortcuts are removed when you turn this off.")
    },
    {
        "id": "screenshot", "keys": ["screenshot"], "key": "screenshotEnabled", "group": "desktop", "page": "Desktop integration", "heavy": true, "default": false,
        "title": I18N_NOOP("Ask about my screen"),
        "explanation": I18N_NOOP("Adds a keyboard shortcut (%1) and a camera button next to the message box that take a picture of the current window with Spectacle and attach it to your message. Nothing is sent until you send it; the picture stays on this computer until then. The shortcut is removed when you turn this off.")
    },
    {
        "id": "kdeConnect", "beta": true, "key": "kdeConnectEnabled", "group": "desktop", "page": "Desktop integration", "heavy": false, "default": false,
        "title": I18N_NOOP("KDE Connect: send to phone, ask from phone"),
        "explanation": I18N_NOOP("Adds “Send to phone” under each message: its text goes to a paired phone through KDE Connect. You can also ask from the phone: copy text there and run the “Ask KDE AI Chat” command, and it opens in a new chat here (you press Send). Needs KDE Connect and a paired phone. Set up asking from the phone on the Desktop integration page; the command is removed from the phone’s list when you turn this off.")
    },
    {
        "id": "agUi", "beta": true, "key": "agUiEnabled", "group": "chat", "page": "Connection", "heavy": true, "default": false,
        "title": I18N_NOOP("AG-UI agents"),
        "explanation": I18N_NOOP("Adds a way to chat with an agent that already runs as a web service and speaks the AG-UI protocol (for example one built with LangGraph, Mastra, CrewAI or the Claude Agent SDK). It is not for OpenCode or Pi, which have their own modes. Your messages, pictures and attached files go to the address you set on the Connection page. Turning this off stops all requests to it; existing AG-UI chats are kept.")
    },
    {
        "id": "acp", "beta": true, "key": "acpEnabled", "group": "chat", "page": "Connection", "heavy": true, "default": false,
        "title": I18N_NOOP("ACP agents"),
        "explanation": I18N_NOOP("Adds a chat mode for other coding agents on this computer that speak the Agent Client Protocol (ACP), such as Gemini CLI, Goose or Codex: the widget runs the agent's command in the chat's folder and shows its replies, tools and permission requests, and a browser lists its earlier sessions to continue them. OpenCode and Pi don't need it: they have their own built-in modes. Turn off to stop offering the mode; ACP chats you have are kept but send nothing.")
    },
    {
        "id": "panelStatus", "key": "panelStatusEnabled", "group": "chat", "page": "Appearance", "heavy": false, "default": true,
        "title": I18N_NOOP("Panel icon status"),
        "explanation": I18N_NOOP("A small dot on the panel icon shows when the AI is writing, needs your approval, has finished a reply you have not seen, or failed, so you can close the chat and still know when to come back. The tooltip says what is going on.")
    },
    {
        "id": "notificationReply", "beta": true, "key": "notificationReplyEnabled", "group": "chat", "page": "Appearance", "heavy": false, "default": false,
        "title": I18N_NOOP("Reply from a notification"),
        "explanation": I18N_NOOP("The notification for a finished reply gets a reply box: type your answer there and it is sent into that chat without opening the widget. Not offered in incognito chats. Turn off to keep the notification to “Open chat”.")
    },
    {
        "id": "spending", "key": "spendingEnabled", "group": "chat", "page": "Spending", "heavy": false, "default": false,
        "title": I18N_NOOP("Spending and budgets"),
        "explanation": I18N_NOOP("Keeps a log on this computer of the tokens and cost each reply reports (never the text), for the Spending page and its monthly budget alerts. Nothing is sent anywhere. Turn off to stop the log and the alerts; what is logged is kept.")
    },
    {
        "id": "contextRing", "key": "contextRingEnabled", "group": "chat", "page": "Chat", "heavy": false, "default": true,
        "title": I18N_NOOP("Context use"),
        "explanation": I18N_NOOP("A small circle by the message box shows how much of the model's context the chat fills, from the numbers the service reports. In direct chats the model list is asked once in a while to learn the model's size.")
    },
    {
        "id": "fallbackModels", "directOnly": true, "key": "fallbackModelsEnabled", "group": "chat", "page": "Connection", "heavy": false, "default": false,
        "title": I18N_NOOP("Fallback models"),
        "explanation": I18N_NOOP("When a direct chat's model can't answer (down, too slow, out of credit), the next model of your list on the Connection page answers instead, and the reply says which one did.")
    },
    {
        "id": "visuals", "key": "visualsEnabled", "group": "chat", "page": "Chat", "heavy": false, "default": true,
        "title": I18N_NOOP("Charts and diagrams"),
        "explanation": I18N_NOOP("Shows charts and Mermaid diagrams that a reply contains as pictures, with a button to open them larger. Charts are drawn by the widget; diagrams are drawn by a short-lived helper program on this computer from a copy of Mermaid that comes with the widget. Nothing is loaded from the internet. Turn off to see them as plain code.")
    }
];

// An explanation (already translated) with its %1, %2 … replaced by `values`: the keys in use.
function fill(text, values) {
    return String(text).replace(/%(\d)/g, function(match, n) {
        var value = (values || [])[Number(n) - 1];
        return value === undefined ? match : value;
    });
}

// [first sentence, rest] of an explanation (already translated and filled): the page shows the first
// sentence and folds the rest. Ends at ". ", "! ", "? " or a full-width stop; no stop = all first.
function splitFirst(text) {
    var m = /[.!?](?=\s)|[。！？]/.exec(text);
    if (!m)
        return [text, ""];
    var cut = m.index + 1;
    return [text.slice(0, cut).trim(), text.slice(cut).trim()];
}

// Whether a text contains the search (case-insensitive); an empty search matches everything.
function matches(haystack, query) {
    var q = String(query).trim().toLowerCase();
    return q === "" || String(haystack).toLowerCase().indexOf(q) >= 0;
}

// The shortcut ids whose keys an entry names (DesktopKeys.qml), in %1, %2 … order.
function keyIds(feature) {
    return (feature && feature.keys) || [];
}

// The keys of a feature as one short text: "Meta+Alt+A", or "Meta+Alt+1 … Meta+Alt+5" for a range.
function keyLabel(values) {
    return values.length > 1 ? values[0] + " … " + values[values.length - 1] : (values[0] || "");
}

// The features of one group, in the order above.
function inGroup(groupId) {
    return features.filter(function(f) { return f.group === groupId; });
}

// The groups that have at least one feature.
function usedGroups() {
    return groups.filter(function(g) { return inGroup(g.id).length > 0; });
}

// A feature's title, translated, with "(beta)" for a beta one. `tr` is i18n.
var BETA_TITLE = I18N_NOOP("%1 (beta)");

function title(feature, tr) {
    return feature.beta ? tr(BETA_TITLE, tr(feature.title)) : tr(feature.title);
}

// The features that work in direct chats only.
function directOnly() {
    return features.filter(function(f) { return f.directOnly === true; });
}

function byKey(key) {
    for (var i = 0; i < features.length; i++) {
        if (features[i].key === key)
            return features[i];
    }
    return null;
}

function keys() {
    return features.map(function(f) { return f.key; });
}
