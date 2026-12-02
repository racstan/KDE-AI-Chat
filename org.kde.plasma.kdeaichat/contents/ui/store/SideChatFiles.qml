// The side chats of the chats (chat/SideChats.qml), kept in each chat's own file under the key "sideChats"
// next to "messages" (never in the index, which is read for every chat at start). They are read with the
// chat's messages and written with the chat, only when they changed. A chat whose messages are still on
// disk keeps its side chats untouched. `store` is store/ChatStore.qml.
import QtQuick

QtObject {
    id: files

    property var store: null
    // chat id -> the text last read from or written to its file ("" = none).
    property var written: ({})

    // The side chats in a chat's file: a list, [] when there are none or the text is unreadable
    // (the text then stays on disk until the chat's side chats change).
    function read(id) {
        var raw = files.store._read(files.store.fileNameForId(id), "sideChats");
        var list = [];
        try {
            const parsed = raw ? JSON.parse(raw) : [];
            list = Array.isArray(parsed) ? parsed : [];
        } catch (e) {
            files.store.lastError = "side chats of " + id + " unreadable: " + e;
        }
        files.written[id] = raw;
        return list;
    }

    // Writes `session.sideChats` into the chat's file if they differ from what is there.
    function save(session) {
        var text = Array.isArray(session.sideChats) && session.sideChats.length > 0 ? JSON.stringify(session.sideChats) : "";
        if (text !== (files.written[session.value] || ""))
            files.store._write(files.store.fileNameForId(session.value), "sideChats", text);
        files.written[session.value] = text;
    }
}
