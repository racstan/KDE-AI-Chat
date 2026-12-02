.pragma library

// "Clickable answers" (Settings → Features): the two non-blocking direct-mode tools
// suggest_replies (buttons under the reply) and show_cards (cards with a link). What the
// model sends is made safe here, then shown as plain text only. Plain JavaScript, so tests run it in node.

var SUGGEST_REPLIES = "suggest_replies";
var SHOW_CARDS = "show_cards";

var MAX_CHOICES = 5;
var MAX_CHOICE_LENGTH = 80;
var MAX_CARDS = 8;
var MAX_TITLE = 120;
var MAX_SNIPPET = 300;
var MAX_URL = 2000;

// (The tool definitions are in DirectTools.js: a .js module cannot import another.)

function isClickableTool(name) {
    return name === SUGGEST_REPLIES || name === SHOW_CARDS;
}

// Text from the model: a string with control characters (and line breaks) turned into spaces, trimmed, cut.
function cleanText(value, max) {
    if (typeof value !== "string" && typeof value !== "number")
        return "";
    // eslint-disable-next-line no-control-regex
    var text = String(value).replace(/[\u0000-\u001f\u007f-\u009f\u2028\u2029\u202a-\u202e\u2066-\u2069]/g, " ").replace(/\s+/g, " ").trim();
    return text.length > max ? text.substring(0, max - 1) + "…" : text;
}

// The replies to show: [string], at most MAX_CHOICES, no empty or repeated ones.
function cleanChoices(args) {
    var given = args && Array.isArray(args.options) ? args.options : [];
    var out = [];
    for (var i = 0; i < given.length && out.length < MAX_CHOICES; i++) {
        var item = given[i] && typeof given[i] === "object" ? (given[i].label || given[i].text || "") : given[i];
        var label = cleanText(item, MAX_CHOICE_LENGTH);
        if (label !== "" && out.indexOf(label) < 0)
            out.push(label);
    }
    return out;
}

// The address of a card when it is a plain http or https address, else "".
function safeUrl(value) {
    var url = cleanText(value, MAX_URL);
    if (!/^https?:\/\/[^\s\/?#]+/i.test(url) || /\s/.test(url))
        return "";
    return url;
}

// The part of an address a card shows: the host.
function hostOf(url) {
    var m = /^https?:\/\/(?:[^\/?#@]*@)?([^\/?#:]*)/i.exec(String(url || ""));
    return m ? m[1].toLowerCase() : "";
}

// The cards to show: [{title, url, host, snippet}], at most MAX_CARDS. A card needs a title.
function cleanCards(args) {
    var given = args && Array.isArray(args.cards) ? args.cards : [];
    var out = [];
    for (var i = 0; i < given.length && out.length < MAX_CARDS; i++) {
        var card = given[i] && typeof given[i] === "object" ? given[i] : {};
        var url = safeUrl(card.url);
        var title = cleanText(card.title, MAX_TITLE) || hostOf(url);
        if (title === "")
            continue;
        out.push({"title": title, "url": url, "host": hostOf(url), "snippet": cleanText(card.snippet, MAX_SNIPPET)});
    }
    return out;
}

// The tool result: {ok, output, isError}; `output` goes back to the model at once.
function resultFor(name, args) {
    if (name === SUGGEST_REPLIES) {
        var choices = cleanChoices(args);
        if (choices.length === 0)
            return {"ok": false, "output": "No usable options. Call suggest_replies again with a list of short replies, or just answer.", "isError": true};
        return {"ok": true, "choices": choices, "output": "Shown to the user as buttons. End your reply now.", "isError": false};
    }
    var cards = cleanCards(args);
    if (cards.length === 0)
        return {"ok": false, "output": "No usable cards. Each card needs a title.", "isError": true};
    return {"ok": true, "cards": cards, "output": "Shown to the user as cards.", "isError": false};
}

// May a card be opened: http or https only (a card from an old or edited chat is checked again).
function openable(url) {
    return safeUrl(url) !== "";
}
