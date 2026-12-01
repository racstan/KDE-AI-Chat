// One-shot timers for the backends' watchdogs (QML has no setTimeout):
// start(ms, fn) returns a handle, clear(handle) cancels it. Pass the object
// itself as `timers` (backends/AgUiBackend.js).
import QtQuick

QtObject {
    id: timers

    function start(ms, fn) {
        var t = Qt.createQmlObject("import QtQuick; Timer { repeat: false }", timers);
        t.interval = ms;
        t.triggered.connect(function() { t.destroy(); fn(); });
        t.running = true;
        return t;
    }

    function clear(t) {
        if (t) {
            t.running = false;
            t.destroy();
        }
    }
}
