.pragma library

// "Check setup": what the current settings need, in plain words with the fix.
//
// Two halves make the list (config/SetupCheck.qml runs both):
// - directChecks() here, from the provider list and the KWallet state the
//   widget already has (no key is read for it: only whether one is there);
// - the helper's `setup_check` (kdeaichat/diagnostics.py) for what needs the
//   computer: local servers, OpenCode, Pi, attachment tools, voice, schedules.
//   helperPayload() builds its payload from the settings (never a secret).
// Both give rows {id, area, status: ok|warn|error, code, args}; MESSAGES turns
// a code into a sentence and a one-line fix, with %1… filled from args. The
// texts are marked with I18N_NOOP and the QML shows them through i18n().
// Plain JavaScript, so tests run it in node.

function I18N_NOOP(text) {
    return text;
}

var MESSAGES = {
    // KWallet and the provider list (directChecks)
    "wallet-ready": [I18N_NOOP("KWallet is open, so API keys can be read."), ""],
    "wallet-disabled": [I18N_NOOP("KWallet is turned off, so API keys can't be read."),
                        I18N_NOOP("Turn it on in System Settings › KDE Wallet.")],
    "wallet-denied": [I18N_NOOP("KWallet is locked or refused access."),
                      I18N_NOOP("Unlock the wallet when it asks, or allow KDE AI Chat in KWallet Manager.")],
    "wallet-unavailable": [I18N_NOOP("KWallet isn't running, so API keys can't be read."),
                           I18N_NOOP("Check that KDE Wallet (kwalletd6) is installed and running.")],
    "wallet-unknown": [I18N_NOOP("KWallet hasn't answered yet."), I18N_NOOP("Check again in a moment.")],
    "no-providers": [I18N_NOOP("No provider is set up."), I18N_NOOP("Add one under Settings › Connection.")],
    "provider-ok": [I18N_NOOP("%1 is set up."), ""],
    "key-missing": [I18N_NOOP("%1 has no API key."), I18N_NOOP("Add the key in Settings › Connection; it is kept in KWallet.")],
    "url-bad": [I18N_NOOP("The address of %1 isn't a valid web address: %2"),
                I18N_NOOP("Correct it in the provider's settings; it starts with https:// or http://.")],
    "url-placeholder": [I18N_NOOP("The address of %1 still contains a placeholder."),
                        I18N_NOOP("Replace YOUR_ACCOUNT_ID in the address with your account id.")],
    "key-plain-http": [I18N_NOOP("%1 uses a plain http:// address to another computer, so its API key and your messages travel unencrypted."),
                       I18N_NOOP("Use an https:// address if the provider offers one; plain http is only safe on this computer or a network you trust.")],
    "model-missing": [I18N_NOOP("%1 has no model chosen."), I18N_NOOP("Pick one in the provider's settings.")],
    // Local servers
    "local-ok": [I18N_NOOP("%1 answers at %2."), ""],
    "local-needs-key": [I18N_NOOP("%1 answers at %2 and asks for a key."), ""],
    "local-refused": [I18N_NOOP("Nothing answers at %2, so %1 isn't running there."),
                      I18N_NOOP("Start %1, or correct the address.")],
    "local-refused-ollama": [I18N_NOOP("Nothing answers at %2, so %1 isn't running there."),
                             I18N_NOOP("Start Ollama (the command is: ollama serve), or correct the address.")],
    "local-timeout": [I18N_NOOP("%1 at %2 didn't answer in time."),
                      I18N_NOOP("Check that the computer at that address is on and the server isn't stuck.")],
    "local-not-found": [I18N_NOOP("%1 answers at %2, but has no model list there (HTTP 404)."),
                        I18N_NOOP("Check the address: it usually ends in /v1.")],
    "local-http": [I18N_NOOP("%1 at %2 answered with an error (HTTP %3)."), I18N_NOOP("Check the address and the server's log.")],
    "local-no-host": [I18N_NOOP("The computer named in %2 can't be found."), I18N_NOOP("Correct the address of %1.")],
    "local-unreachable": [I18N_NOOP("%1 can't be reached at %2: %3"), I18N_NOOP("Check the address and your network.")],
    // AG-UI agent
    "agui-no-url": [I18N_NOOP("No AG-UI agent address is set."), I18N_NOOP("Enter the agent's address under Settings › Connection.")],
    "agui-bad-url": [I18N_NOOP("The AG-UI agent address isn't a valid web address: %1"),
                     I18N_NOOP("Correct it under Settings › Connection; it starts with https:// or http://.")],
    "agui-plain-http": [I18N_NOOP("The AG-UI agent at %1 uses a plain http:// address to another computer, so its key and your messages travel unencrypted."),
                        I18N_NOOP("Use an https:// address if the agent offers one; plain http is only safe on this computer or a network you trust.")],
    "agui-ready": [I18N_NOOP("The AG-UI agent address (%1) is set."), I18N_NOOP("Use Test connection under Settings › Connection to see that it answers.")],
    // OpenCode
    "opencode-running": [I18N_NOOP("OpenCode answers at %1 (version %2)."), ""],
    "opencode-running-plain": [I18N_NOOP("OpenCode answers at %1."), ""],
    "opencode-running-2": [I18N_NOOP("OpenCode v2 answers at %1 (version %2)."), ""],
    "opencode-running-2-plain": [I18N_NOOP("OpenCode v2 answers at %1."), ""],
    "opencode-v2-auth": [I18N_NOOP("OpenCode v2 at %1 needs its password."),
                         I18N_NOOP("Enter the OPENCODE_PASSWORD the server was started with in Server password above.")],
    "opencode-v2-denied": [I18N_NOOP("OpenCode v2 at %1 refused the saved password."),
                           I18N_NOOP("Check the Server password above; it must match the server's OPENCODE_PASSWORD.")],
    "opencode-not-api": [I18N_NOOP("Something answers at %1, but with a web page, not OpenCode's API."),
                         I18N_NOOP("Check the address. OpenCode v2 has its API under /api; if this is OpenCode v2, check that the program is up to date.")],
    "opencode-starts": [I18N_NOOP("OpenCode is installed (%2) and starts by itself at %1 when you send."), ""],
    "opencode-starts-plain": [I18N_NOOP("OpenCode is installed and starts by itself at %1 when you send."), ""],
    "opencode-missing": [I18N_NOOP("OpenCode isn't installed: there is no opencode program."),
                         I18N_NOOP("Install it (see opencode.ai), then check again.")],
    "opencode-unreachable": [I18N_NOOP("Nothing answers at %1."),
                             I18N_NOOP("Start opencode serve there, or correct the server address above.")],
    "opencode-timeout": [I18N_NOOP("OpenCode at %1 didn't answer in time."), I18N_NOOP("Check that the server isn't stuck.")],
    "opencode-not-server": [I18N_NOOP("Something answers at %1, but it isn't an OpenCode server (HTTP %2)."),
                            I18N_NOOP("Check the port in the server address.")],
    "opencode-bad-url": [I18N_NOOP("The OpenCode server address isn't valid: %1"),
                         I18N_NOOP("Use an address like http://127.0.0.1:4096.")],
    // Pi
    "acp-ok": [I18N_NOOP("The ACP agent's program is installed (%1)."), ""],
    "acp-missing": [I18N_NOOP("The ACP agent can't start: %1"), I18N_NOOP("Install the agent, or pick another on Settings › Connection.")],
    "pi-ok": [I18N_NOOP("Pi is installed (%2)."), ""],
    "pi-ok-plain": [I18N_NOOP("Pi is installed."), ""],
    "pi-missing": [I18N_NOOP("Pi isn't installed: there is no pi program."),
                   I18N_NOOP("Install the Pi coding agent, then check again.")],
    "pi-bridge-running": [I18N_NOOP("The Pi bridge is running."), ""],
    "pi-bridge-starts": [I18N_NOOP("The Pi bridge starts by itself when you send."), ""],
    "pi-bridge-broken": [I18N_NOOP("The Pi bridge can't start: %1."),
                         I18N_NOOP("Reinstall the widget, or see pi-bridge.log in ~/.local/share/kdeaichat.")],
    // Attachments
    "pdf-ok": [I18N_NOOP("PDF files you attach with the paperclip can be read: pdftotext is installed."), ""],
    "pdf-missing": [I18N_NOOP("PDF files can't be read: pdftotext is missing."),
                    I18N_NOOP("Install poppler-utils (Arch: poppler).")],
    "docx-ok": [I18N_NOOP("Word files you attach with the paperclip can be read: pandoc is installed."), ""],
    "docx-basic": [I18N_NOOP("Word files are read with a simpler built-in reader: pandoc is missing."),
                   I18N_NOOP("Install pandoc for better results.")],
    // Dictation
    "stt-bad-settings": [I18N_NOOP("A dictation setting isn't valid: %1"), I18N_NOOP("Correct it in Settings › Voice.")],
    "stt-recorder-ok": [I18N_NOOP("The microphone is recorded with %1."), ""],
    "stt-no-recorder": [I18N_NOOP("There is no recording program (pw-record, parecord or arecord)."),
                        I18N_NOOP("Install PipeWire's tools (pipewire-tools or pipewire-utils).")],
    "stt-remote-url": [I18N_NOOP("Dictation has no speech server address."), I18N_NOOP("Enter it in Settings › Voice.")],
    "stt-ready": [I18N_NOOP("Dictation with %1 is ready."), ""],
    // Read aloud (and Speech Note, the default engine of both)
    "speechnote-missing-stt": [I18N_NOOP("Speech Note isn't installed, so dictation can't listen."),
                               I18N_NOOP("Install Speech Note (see Settings › Voice), then download a speech model in it.")],
    "speechnote-missing-tts": [I18N_NOOP("Speech Note isn't installed, so replies are read with the robotic system voice."),
                               I18N_NOOP("Install Speech Note (see Settings › Voice), then download a voice in it.")],
    "speechnote-no-model-stt": [I18N_NOOP("Speech Note has no speech-to-text model yet."),
                                I18N_NOOP("Open Speech Note and download a speech-to-text model in your language.")],
    "speechnote-no-model-tts": [I18N_NOOP("Speech Note has no voice yet, so replies are read with the robotic system voice."),
                                I18N_NOOP("Open Speech Note and download a voice in your language.")],
    "speechnote-service": [I18N_NOOP("Speech Note could not be started: %1"), I18N_NOOP("Open Speech Note once by hand to see what it says.")],
    "speechnote-ready-stt": [I18N_NOOP("Dictation with Speech Note is ready."), ""],
    "speechnote-ready-tts": [I18N_NOOP("Read aloud with Speech Note is ready."), ""],
    "tts-remote-url": [I18N_NOOP("Read aloud has no valid speech server address."), I18N_NOOP("Enter it in Settings › Voice.")],
    "tts-speechd-missing": [I18N_NOOP("Speech Dispatcher isn't installed, so the system voices may be silent."),
                            I18N_NOOP("Install speech-dispatcher and espeak-ng.")],
    "tts-ready": [I18N_NOOP("Read aloud with %1 is ready."), ""],
    // Schedules
    "sched-none": [I18N_NOOP("No schedule is waiting to run."), ""],
    "sched-ok": [I18N_NOOP("%1 schedules have their timers."), ""],
    "sched-unreadable": [I18N_NOOP("The schedule file can't be read."), I18N_NOOP("Open Settings › Schedules to see what's wrong.")],
    "sched-no-systemd": [I18N_NOOP("systemd's user service manager isn't available, so schedules can't run."),
                         I18N_NOOP("Schedules need systemctl --user (a systemd session).")],
    "sched-timers-missing": [I18N_NOOP("%1 schedules are missing their timer, so they won't run."),
                             I18N_NOOP("Press Recreate timers.")],
    "check-failed": [I18N_NOOP("One check failed: %1"), ""]
};

// Rows with an action button: the action's id (config/SetupCheck.qml runs it).
var ACTIONS = {"sched-timers-missing": "sync-schedules"};

function row(id, area, status, code, args) {
    return {"id": id, "area": area, "status": status, "code": code, "args": (args || []).map(String)};
}

function _validUrl(url) {
    var value = String(url || "").trim();
    if (!/^https?:\/\/[^\s\/?#@<>"'`]+/i.test(value) || /[\s\u0000-\u001f\u007f]/.test(value))
        return false;
    return true;
}

// A plain http:// address of a computer other than this one (same rule as ProviderService.isPlainHttpRemote).
function _plainHttpRemote(url) {
    var value = String(url || "").trim();
    if (!/^http:\/\//i.test(value))
        return false;
    var host = value.substring(7).split(/[\/?#]/, 1)[0].toLowerCase();
    if (host.charAt(0) === "[")
        host = host.substring(1, host.indexOf("]") < 0 ? host.length : host.indexOf("]"));
    else
        host = host.replace(/:\d*$/, "");
    return !(host === "" || host === "localhost" || host === "::1" || /^127\.\d+\.\d+\.\d+$/.test(host)
             || host === "0:0:0:0:0:0:0:1" || /\.localhost$/.test(host));
}

// entries: the chat providers [{id, name, baseUrl, model, local}] (image
// services left out); walletStatus/walletKeys: store/Wallet.qml status and keys;
// defaultId: the default provider, the only one whose missing model is
// mentioned (chats pick their own model). Local providers' addresses are
// checked by the helper (helperPayload).
function directChecks(entries, walletStatus, walletKeys, defaultId) {
    var out = [];
    var list = entries || [];
    if (list.length === 0)
        return [row("providers", "connection", "error", "no-providers")];
    var needsWallet = list.some(function(e) { return !e.local; });
    var walletUsable = walletStatus === "ready";
    if (needsWallet) {
        var walletCode = {"ready": "wallet-ready", "disabled": "wallet-disabled", "denied": "wallet-denied",
                          "unavailable": "wallet-unavailable"}[walletStatus] || "wallet-unknown";
        out.push(row("wallet", "connection", walletUsable ? "ok" : (walletCode === "wallet-unknown" ? "warn" : "error"), walletCode));
    }
    list.forEach(function(e) {
        var id = "provider:" + e.id;
        if (/YOUR_ACCOUNT_ID/.test(e.baseUrl || ""))
            out.push(row(id, "connection", "error", "url-placeholder", [e.name]));
        else if (!_validUrl(e.baseUrl))
            out.push(row(id, "connection", "error", "url-bad", [e.name, e.baseUrl || ""]));
        else if (!e.local && walletUsable && !(walletKeys || {})[e.id])
            out.push(row(id, "connection", "error", "key-missing", [e.name]));
        else if ((walletKeys || {})[e.id] && _plainHttpRemote(e.baseUrl))
            out.push(row(id, "connection", "warn", "key-plain-http", [e.name]));
        else if (!String(e.model || "").trim() && e.id === defaultId)
            out.push(row(id, "connection", "warn", "model-missing", [e.name]));
        else if (!e.local)
            out.push(row(id, "connection", "ok", "provider-ok", [e.name]));
    });
    return out;
}

// AG-UI mode: only looks at the settings (there is nothing to ask an AG-UI agent without sending a message,
// which the Test connection button on the Connection page does). hasKey: a key is saved in KWallet.
function aguiChecks(url, hasKey) {
    var value = String(url || "").trim();
    if (value === "")
        return [row("agui", "connection", "error", "agui-no-url")];
    if (!_validUrl(value))
        return [row("agui", "connection", "error", "agui-bad-url", [value])];
    if (_plainHttpRemote(value) && hasKey)
        return [row("agui", "connection", "warn", "agui-plain-http", [value])];
    return [row("agui", "connection", "ok", "agui-ready", [value])];
}

// The helper's payload. mode: direct|opencode|pi|agui; cfg: plasmoid.configuration
// (or a plain object with the same names); entries as in directChecks.
var STT_KEYS = ["sttEnabled", "sttEngine", "sttLanguage", "sttRemoteUrl", "sttRemoteModel"];
var TTS_KEYS = ["voiceTtsEnabled", "voiceTtsEngine", "voiceTtsRemoteUrl"];

function _pick(cfg, keys) {
    var out = {};
    keys.forEach(function(k) {
        var v = cfg ? cfg[k] : undefined;
        if (v !== undefined && v !== null)
            out[k] = typeof v === "boolean" ? v : String(v);
    });
    return out;
}

function helperPayload(mode, cfg, entries, openCodeUrl) {
    var endpoints = mode === "direct" ? (entries || []).filter(function(e) { return e.local && _validUrl(e.baseUrl); })
        .map(function(e) { return {"id": e.id, "name": e.name, "url": e.baseUrl}; }) : [];
    return {"mode": mode, "openCodeUrl": String(openCodeUrl !== undefined ? openCodeUrl : (cfg && cfg.openCodeUrl) || ""),
            "acpCommand": mode === "acp" && cfg ? String(cfg.acpCommand || "") : "",
            "endpoints": endpoints, "stt": _pick(cfg, STT_KEYS), "tts": _pick(cfg, TTS_KEYS)};
}

// [text template, fix template] for a row; unknown codes show the code.
function message(r) {
    return MESSAGES[r.code] || [r.code + " %1 %2", ""];
}

function counts(rows) {
    var c = {"ok": 0, "warn": 0, "error": 0};
    (rows || []).forEach(function(r) { c[r.status] = (c[r.status] || 0) + 1; });
    return c;
}

// The helper's stdout -> rows (a "check-failed" row when it can't be read).
function parseHelper(stdout, exitCode) {
    try {
        var data = JSON.parse(String(stdout || "").trim().split("\n").pop());
        if (exitCode === 0 && data && Array.isArray(data.checks))
            return data.checks.filter(function(r) { return r && typeof r.code === "string"; });
    } catch (e) {
    }
    return [row("helper", "other", "warn", "check-failed", [String(stdout || "").trim().substring(0, 200) || "helper"])];
}
