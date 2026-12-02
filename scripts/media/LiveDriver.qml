// Live test driver for the dev window (scripts/dev-run.sh DEV_DRIVE=<command file>, scripts/dev-drive.sh):
// polls the command file and runs each new line ("<n> <javascript>") inside the widget, so a test can press the
// real buttons, type in the real fields and read what the widget shows, step by step, without any input device.
// Results go to the log as one line each:  DRIVE_OK <n> <result as JSON>  /  DRIVE_ERR <n> <error>.
// In scope of a command: root (main.qml), repRoot (the chat UI), plasmoid, and the helpers below.
// Staged copy only: never part of the shipped widget.
import QtQuick
import QtQuick.Controls as QQC2

Item {
    id: driver

    property var app: null          // main.qml root
    property var target: null       // FullRepresentationContent (repRoot)
    property var plasmoidRef: null
    property string commandFile: ""
    property int done: 0

    // The first visible-or-not item under `item` (default: the chat UI) whose objectName is `name`.
    function find(name, item) {
        item = item || driver.target;
        if (!item)
            return null;
        if (item.objectName === name)
            return item;
        var kids = item.children || [];
        for (var i = 0; i < kids.length; i++) {
            var hit = driver.find(name, kids[i]);
            if (hit)
                return hit;
        }
        if (item.contentItem && kids.indexOf(item.contentItem) < 0)
            return driver.find(name, item.contentItem);
        return null;
    }

    // Every item with that objectName.
    function all(name, item, into) {
        into = into || [];
        item = item || driver.target;
        if (!item)
            return into;
        if (item.objectName === name)
            into.push(item);
        var kids = item.children || [];
        for (var i = 0; i < kids.length; i++)
            driver.all(name, kids[i], into);
        return into;
    }

    // Items whose `text` contains `text` (buttons, labels, menu items).
    function withText(text, item, into) {
        into = into || [];
        item = item || driver.target;
        if (!item)
            return into;
        if (typeof item.text === "string" && item.text.indexOf(text) >= 0)
            into.push(item);
        var kids = item.children || [];
        for (var i = 0; i < kids.length; i++)
            driver.withText(text, kids[i], into);
        if (item.contentItem && kids.indexOf(item.contentItem) < 0)
            driver.withText(text, item.contentItem, into);
        return into;
    }

    // Presses a button found by objectName (or the item itself), as a click does.
    function click(nameOrItem) {
        var it = typeof nameOrItem === "string" ? driver.find(nameOrItem) : nameOrItem;
        if (!it)
            throw new Error("no item " + nameOrItem);
        if (it.checkable) { it.toggle(); if (it.toggled) it.toggled(); }
        if (it.clicked) it.clicked();
        else if (it.triggered) it.triggered();
        return it.objectName || it.text || "clicked";
    }

    // Presses the first visible button whose text contains `text`; open popups and dialogs (the window overlay) first.
    function clickText(text) {
        var overlay = QQC2.Overlay.overlay;
        var hits = driver.withText(text, overlay).concat(driver.withText(text)).filter(function(i) { return i.visible !== false && (i.clicked || i.triggered); });
        if (hits.length === 0)
            throw new Error("no visible button with text " + text);
        return driver.click(hits[0]);
    }

    // The composer's text area: types (replaces) its text.
    function type(text, name) {
        var field = driver.find(name || "composerInput");
        if (!field)
            throw new Error("no text field " + (name || "composerInput"));
        field.forceActiveFocus();
        field.text = text;
        return field.text;
    }

    // The open chat's messages, short: [role, first 300 characters].
    function messages() {
        return (driver.app.messages || []).map(function(m) {
            return [m.role, String(m.content || "").substring(0, 300), m.status || ""];
        });
    }

    function _run(n, code) {
        var root = driver.app, repRoot = driver.target, plasmoid = driver.plasmoidRef;
        var find = driver.find, all = driver.all, withText = driver.withText, click = driver.click,
            clickText = driver.clickText, type = driver.type, messages = driver.messages;
        try {
            var result = eval(code);
            var shown;
            try { shown = JSON.stringify(result === undefined ? null : result); } catch (e) { shown = String(result); }
            console.log("DRIVE_OK " + n + " " + String(shown).substring(0, 4000));
        } catch (e) {
            console.log("DRIVE_ERR " + n + " " + e);
        }
    }

    function _poll() {
        var xhr = new XMLHttpRequest();
        xhr.open("GET", "file://" + driver.commandFile + "?t=" + Date.now());
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return;
            var lines = String(xhr.responseText || "").split("\n");
            for (var i = 0; i < lines.length; i++) {
                var m = /^(\d+) (.*)$/.exec(lines[i]);
                if (m && Number(m[1]) > driver.done) {
                    driver.done = Number(m[1]);
                    driver._run(m[1], m[2]);
                }
            }
        };
        xhr.send();
    }

    Timer { interval: 300; running: driver.commandFile !== ""; repeat: true; onTriggered: driver._poll() }
    Component.onCompleted: console.log("DRIVE_READY")
}
