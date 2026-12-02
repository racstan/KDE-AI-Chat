// Settings › Connection (direct mode, while Settings › Features › Fallback models is on): the models to try,
// in order, when a direct chat's model can't answer (chat/Fallback.js, chat/DirectFallback.qml). The page owns
// the saved value (cfg_fallbackModelsJson); this form edits `json`.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "../ProviderService.js" as ProviderService
import "../chat/Fallback.js" as Fallback

// i18n() is provided by Plasma at runtime.
// qmllint disable unqualified

Kirigami.FormLayout {
    id: form

    property string json: "[]"
    property var configuration: null

    // The rows being edited ([{provider, model}]); rows without a model are kept here but not saved.
    property var rows: []
    property bool _loaded: false
    readonly property var providerItems: ProviderService.getSupportedProviders(form.configuration).filter(function(id) {
        return ProviderService.getProviderConfig(id, form.configuration).type !== "image";
    }).map(function(id) { return {"value": id, "text": ProviderService.getProviderDisplayName(id, form.configuration) || id}; })

    function load() {
        form.rows = Fallback.parseList(form.json);
        form._loaded = true;
    }

    function save(next) {
        form.rows = next;
        form.json = Fallback.serialize(next);
    }

    function setRow(index, field, value) {
        var next = form.rows.map(function(r) { return Object.assign({}, r); });
        next[index][field] = value;
        form.save(next);
    }

    function addRow() {
        var provider = form.providerItems.length > 0 ? form.providerItems[0].value : "";
        var model = provider ? (ProviderService.getProviderConfig(provider, form.configuration).model || "") : "";
        form.save(form.rows.concat([{"provider": provider, "model": model}]));
    }

    function removeRow(index) {
        form.save(form.rows.filter(function(r, i) { return i !== index; }));
    }

    function moveUp(index) {
        if (index <= 0)
            return;
        var next = form.rows.slice();
        var row = next.splice(index, 1)[0];
        next.splice(index - 1, 0, row);
        form.save(next);
    }

    Component.onCompleted: form.load()
    onJsonChanged: if (!form._loaded) form.load()

    Kirigami.Separator {
        Kirigami.FormData.isSection: true
        Kirigami.FormData.label: i18n("Fallback models")
    }

    ColumnLayout {
        Kirigami.FormData.label: i18n("Try in order:")
        Kirigami.FormData.labelAlignment: Qt.AlignTop
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        Repeater {
            model: form.rows

            delegate: RowLayout {
                id: line

                required property var modelData
                required property int index

                objectName: "fallbackRow"
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                QQC2.Label {
                    text: (line.index + 1) + "."
                }
                QQC2.ComboBox {
                    objectName: "fallbackProvider"
                    Accessible.name: i18n("Provider of fallback model %1", line.index + 1)
                    model: form.providerItems
                    textRole: "text"
                    valueRole: "value"
                    currentIndex: Math.max(0, form.providerItems.map(function(p) { return p.value; }).indexOf(line.modelData.provider))
                    onActivated: form.setRow(line.index, "provider", currentValue)
                }
                QQC2.TextField {
                    objectName: "fallbackModel"
                    Layout.fillWidth: true
                    Layout.minimumWidth: Kirigami.Units.gridUnit * 8
                    placeholderText: i18n("Model, such as openai/gpt-5-mini")
                    text: line.modelData.model
                    Accessible.name: i18n("Fallback model %1", line.index + 1)
                    onEditingFinished: if (text.trim() !== line.modelData.model) form.setRow(line.index, "model", text.trim())
                }
                QQC2.Button {
                    icon.name: "go-up"
                    display: QQC2.AbstractButton.IconOnly
                    text: i18n("Try this one earlier")
                    enabled: line.index > 0
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: text
                    onClicked: form.moveUp(line.index)
                }
                QQC2.Button {
                    objectName: "fallbackRemove"
                    icon.name: "list-remove"
                    display: QQC2.AbstractButton.IconOnly
                    text: i18n("Remove this fallback model")
                    QQC2.ToolTip.visible: hovered
                    QQC2.ToolTip.text: text
                    onClicked: form.removeRow(line.index)
                }
            }
        }

        QQC2.Button {
            objectName: "fallbackAdd"
            icon.name: "list-add"
            text: i18n("Add a fallback model")
            enabled: form.rows.length < Fallback.MAX_ENTRIES && form.providerItems.length > 0
            onClicked: form.addRow()
        }
    }

    SettingHelp {
        text: i18n("When a direct chat's model can't answer (the service is down, too slow, limiting how fast you send, out of credit, or the model is gone), these are tried in order, before anything of the reply shows. The reply says which model answered. A rejected key or a setup problem is shown as usual.")
    }
}
