// "Reset this page to defaults…" at the foot of a settings page (the page's `footer`). It asks first, names how
// many settings change, and puts only this page's settings back (config/PageReset.js); Apply or OK keeps it,
// Cancel undoes it, as for any change. Lists you built, keys, chats and memories are never touched.
//
//     footer: Config.ResetPage { settingsPage: page }
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "ConfigDefaults.js" as ConfigDefaults
import "PageReset.js" as PageReset

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

QQC2.Control {
    id: bar

    // The settings page (its cfg_ properties).
    property var settingsPage: null
    // More settings of this page to leave alone (names without cfg_).
    property var keep: []
    // "" | "ask" | "none" | "done"
    property string step: ""
    property var pending: []
    property int resetCount: 0

    function ask() {
        bar.pending = PageReset.changed(bar.settingsPage, ConfigDefaults.DEFAULTS, bar.keep);
        bar.step = bar.pending.length > 0 ? "ask" : "none";
    }

    function confirm() {
        bar.resetCount = PageReset.reset(bar.settingsPage, ConfigDefaults.DEFAULTS, bar.pending);
        // A page with its own resetPage() (Appearance, Chat) also puts back what only it knows (its forms'
        // own defaults, such as the widget's name), and leaves alone what it keeps (Chat's templates).
        if (typeof bar.settingsPage.resetPage === "function")
            bar.settingsPage.resetPage();
        bar.pending = [];
        bar.step = "done";
    }

    // Whether the page has settings to reset; worked out once the page is there (a binding over all of the
    // page's properties would loop).
    property bool hasSettings: false
    function _check() { bar.hasSettings = !!bar.settingsPage && PageReset.hasSettings(bar.settingsPage, ConfigDefaults.DEFAULTS, bar.keep); }
    onSettingsPageChanged: Qt.callLater(bar._check)
    Component.onCompleted: Qt.callLater(bar._check)

    visible: hasSettings
    padding: Kirigami.Units.smallSpacing
    leftPadding: Kirigami.Units.largeSpacing
    rightPadding: Kirigami.Units.largeSpacing

    contentItem: RowLayout {
        spacing: Kirigami.Units.smallSpacing

        QQC2.Label {
            objectName: "resetPageText"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: bar.step === "" ? 0 : 1
            text: bar.step === "ask" ? i18np("Put %1 setting on this page back to its default? Your lists, keys, chats and memories stay.",
                                            "Put %1 settings on this page back to their defaults? Your lists, keys, chats and memories stay.", bar.pending.length)
                : bar.step === "none" ? i18n("Everything on this page is already at its default.")
                : bar.step === "done" ? i18np("%1 setting is back to its default. Press Apply or OK to keep it, Cancel to undo.",
                                             "%1 settings are back to their defaults. Press Apply or OK to keep them, Cancel to undo.", bar.resetCount)
                : ""
        }
        QQC2.Button {
            objectName: "resetPageButton"
            visible: bar.step !== "ask"
            text: i18n("Reset this page to defaults…")
            icon.name: "edit-reset"
            onClicked: bar.ask()
        }
        QQC2.Button {
            objectName: "resetPageConfirm"
            visible: bar.step === "ask"
            text: i18n("Reset")
            icon.name: "edit-reset"
            onClicked: bar.confirm()
        }
        QQC2.Button {
            objectName: "resetPageCancel"
            visible: bar.step === "ask"
            text: i18n("Keep my settings")
            onClicked: bar.step = ""
        }
    }
}
