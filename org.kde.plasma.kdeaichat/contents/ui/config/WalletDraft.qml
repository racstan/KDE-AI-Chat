// The settings page's wallet: it reads like store/Wallet.qml (keys, status,
// load, write, remove, statusMessage), but a write or a removal only becomes a
// change waiting for Apply or OK; `keys` already shows it. saveConfig() calls
// flush(), which hands every waiting key to the helper (kdeaichat/wallet_keys.py)
// in a private payload file: the helper keeps running when OK closes the
// dialog, so the keys are written even then. Cancel just drops the draft.
import QtQuick

QtObject {
    id: draft

    property var wallet: null          // store/Wallet.qml (reads, and the folder)
    property var helper: null          // store/HelperRunner.qml (writes)

    // providerId -> key ("" = remove), waiting for Apply.
    property var pending: ({})
    // Handed to the helper and not confirmed yet: still shown in `keys`.
    property var saving: ({})
    readonly property bool dirty: Object.keys(pending).length > 0

    readonly property string status: wallet ? wallet.status : "unavailable"
    readonly property bool usable: !!wallet && wallet.usable
    readonly property bool busy: !!wallet && wallet.busy
    readonly property string folder: wallet ? wallet.folder : ""
    readonly property var keys: _merge(wallet ? wallet.keys : ({}), saving, pending)
    // A message for the last failed save ("" when it worked).
    property string saveError: ""

    signal loaded()
    signal saved(bool ok)

    property Connections _relay: Connections {
        target: draft.wallet
        function onLoaded() { draft.loaded(); }
    }

    function _merge(base, a, b) {
        var out = Object.assign({}, base || {});
        [a, b].forEach(function(changes) {
            Object.keys(changes).forEach(function(id) {
                if (changes[id]) out[id] = changes[id];
                else delete out[id];
            });
        });
        return out;
    }

    function statusMessage() {
        return wallet ? wallet.statusMessage() : "";
    }

    function load(callback) {
        if (!wallet) { if (callback) callback(false, keys); return; }
        wallet.load(function(ok) { if (callback) callback(ok, draft.keys); });
    }

    // Kept until Apply. Refused at once when KWallet can't be used, so the
    // page can say so instead of losing the key later.
    function write(providerId, value, callback) {
        var stopped = wallet && ["disabled", "denied", "unavailable"].indexOf(wallet.status) >= 0;
        if (!wallet || !providerId || stopped) {
            if (callback) callback(false);
            return;
        }
        var next = Object.assign({}, pending);
        next[providerId] = String(value || "").trim();
        pending = next;
        if (callback) callback(true);
    }

    function remove(providerId, callback) {
        write(providerId, "", callback);
    }

    function discard() {
        pending = ({});
    }

    // Writes the waiting keys. done(ok) runs only while the page is still open (Apply).
    function flush(done) {
        if (!dirty || !helper || !wallet) {
            if (done) done(!dirty);
            return;
        }
        var batch = pending;
        saving = Object.assign({}, saving, batch);
        pending = ({});
        saveError = "";
        helper.run("wallet_keys_save", {"folder": wallet.folder, "keys": batch}, function(stdout) {
            var result = {};
            try { result = JSON.parse(String(stdout || "").trim()); } catch (e) { result = {}; }
            var failed = Array.isArray(result.failed) ? result.failed
                                                      : (result.status === "saved" ? [] : Object.keys(batch));
            var back = Object.assign({}, draft.pending);
            failed.forEach(function(id) { if (!(id in back) && (id in batch)) back[id] = batch[id]; });
            draft.pending = back;
            var left = Object.assign({}, draft.saving);
            Object.keys(batch).forEach(function(id) { delete left[id]; });
            draft.saveError = failed.length > 0 ? i18n("KWallet didn't keep every key. Press Apply to try again.") // qmllint disable unqualified
                                                : "";
            // Shows what KWallet now holds; saving is cleared once it is read back.
            draft.wallet.load(function() { draft.saving = left; });
            draft.saved(failed.length === 0);
            if (done) done(failed.length === 0);
        });
    }
}
