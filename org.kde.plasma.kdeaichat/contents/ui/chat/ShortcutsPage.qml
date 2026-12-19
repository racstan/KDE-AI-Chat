// "Keyboard shortcuts" from the chat's ⋮ menu (t11): every chat shortcut with
// its keys as set in Settings › Appearance (ShortcutList.js), over the chat.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PC3
import "ShortcutList.js" as ShortcutList

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

OverlayPage {
    id: page
    objectName: "shortcutsPage"

    readonly property string overrides: !!chat && !!chat.prefs ? chat.prefs.chatShortcuts : ""

    function openPage() {
        visible = true;
        forceActiveFocus();
    }

    title: i18n("Keyboard shortcuts")
    headerActions: [
        PC3.Button {
            objectName: "shortcutsChange"
            icon.name: "configure"
            text: i18n("Change…")
            onClicked: {
                page.visible = false;
                if (page.chat && typeof page.chat.openSettings === "function")
                    page.chat.openSettings();
            }
        }
    ]

    PC3.ScrollView {
        id: scroll
        anchors.fill: parent
        contentWidth: availableWidth

        ColumnLayout {
            width: scroll.availableWidth
            spacing: Kirigami.Units.smallSpacing

            PC3.Label {
                Layout.fillWidth: true
                text: i18n("Change them in Settings › Appearance.")
                wrapMode: Text.Wrap
                opacity: 0.7
            }

            Repeater {
                model: ShortcutList.shortcuts
                delegate: RowLayout {
                    id: row
                    required property var modelData
                    objectName: "shortcutRow"
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.largeSpacing
                    Accessible.role: Accessible.StaticText
                    Accessible.name: i18n("%1: %2", label.text, keys.text)

                    PC3.Label {
                        id: label
                        Layout.fillWidth: true
                        text: i18n(row.modelData.text)
                        wrapMode: Text.Wrap
                    }
                    PC3.Label {
                        id: keys
                        text: ShortcutList.keysFor(row.modelData.id, page.overrides) || i18n("None")
                        font.family: "monospace"
                        opacity: 0.8
                    }
                }
            }
        }
    }
}
