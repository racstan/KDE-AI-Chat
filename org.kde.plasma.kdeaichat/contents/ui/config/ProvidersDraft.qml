// What Settings › Connection changes about providers, kept on the page until
// Apply or OK: ConfigConnection.qml aliases these as cfg_ properties, so Plasma
// saves them with the page's other settings and Cancel drops them. It reads
// like plasmoid.configuration for ProviderService.js and the provider list.
// Never put a key here: keys go to KWallet (config/WalletDraft.qml).
import QtQuick

QtObject {
    property var source: null   // plasmoid.configuration (the saved values)

    property string providersJson: source ? String(source.providersJson || "") : ""
    property string provider: source ? String(source.provider || "") : ""
    property string imageProvider: source ? String(source.imageProvider || "") : ""
    // Raised when keys change, so the widget reads KWallet again after Apply.
    property int walletKeysRevision: source ? (Number(source.walletKeysRevision) || 0) : 0

    // Read only, for providers set up before 1.4.0 (ProviderService.legacyProviders).
    readonly property string customProvidersJson: source ? String(source.customProvidersJson || "[]") : "[]"
}
