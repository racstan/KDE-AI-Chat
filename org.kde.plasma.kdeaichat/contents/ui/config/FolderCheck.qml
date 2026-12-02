// Whether `path` is a folder that exists, without the helper: the parent folder
// is listed (folders only, hidden ones too) and the last part of the path must
// be one of them. (A FolderListModel's own status can't tell: it is Ready for a
// file too.) Used by Settings › Chat to warn about a default workspace that isn't
// a folder (stress finding 9). `known` is false until the listing has answered
// for the current path. A QtObject, not an Item, so it takes no row in a form.
import QtQuick
import Qt.labs.folderlistmodel

QtObject {
    id: check

    property string path: ""
    readonly property bool known: check.path === "" || check._clean === "/" || check._answered
    readonly property bool exists: check._clean === "/" || (check._answered && check._found)

    // The path without trailing slashes, its parent folder and its last part.
    readonly property string _clean: check.path === "" ? "" : (check.path.replace(/\/+$/, "") || "/")
    readonly property string _parent: {
        var cut = check._clean.lastIndexOf("/");
        return cut <= 0 ? "/" : check._clean.substring(0, cut);
    }
    readonly property string _name: check._clean.substring(check._clean.lastIndexOf("/") + 1)
    property bool _answered: false
    property bool _found: false

    function _toUrl(p) {
        return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F");
    }

    // Looks for the name among the listed folders once the listing is Ready.
    function _look() {
        if (check._clean === "" || check._clean === "/" || _listing.status !== FolderListModel.Ready)
            return;
        var found = false;
        for (var i = 0; i < _listing.count && !found; i++)
            found = String(_listing.get(i, "fileName")) === check._name;
        check._found = found;
        check._answered = true;
    }

    on_CleanChanged: { _answered = false; _found = false; _settle.restart(); }
    Component.onCompleted: _settle.restart()

    readonly property FolderListModel _listing: FolderListModel {
        showFiles: false
        showDirs: true
        showHidden: true
        showDotAndDotDot: false
        folder: check._clean === "" || check._clean === "/" ? "" : check._toUrl(check._parent)
        onStatusChanged: check._look()
        onCountChanged: check._look()
    }

    // A parent folder that doesn't exist never becomes Ready: after a moment, that is an answer too.
    readonly property Timer _settle: Timer {
        interval: 400
        onTriggered: {
            check._look();
            check._answered = true;
        }
    }
}
