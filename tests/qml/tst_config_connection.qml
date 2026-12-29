// Settings › Connection (ConfigConnection.qml), loaded the way Plasma loads a
// settings page: saved values passed as cfg_ initial properties, `plasmoid`
// and i18n() from the surrounding context. KWallet is a fake, the helper
// that lists Pi's models is a fake, and nothing here touches the real wallet
// or config.
//
// Plasma saves every `cfg_<name>` property of a settings page to the widget's
// config file, so no key may be one; providers are edited in
// config/ProvidersPanel.qml (tested in tst_providers_panel.qml).
// Screenshots: build/qml-screens/config-connection-<mode>.png.
import QtQuick
import QtQuick.Controls as QQC2
import QtTest
import org.kde.kirigami as Kirigami
import "../../org.kde.plasma.kdeaichat/contents/ui/store" as Store

// A TestCase is never visible, so the page lives in this Item.
Item {
    id: root
    width: 820
    height: 900

    property QtObject plasmoid: QtObject {
        property QtObject configuration: QtObject {
            property string providersJson: JSON.stringify([
                {id: "openrouter", name: "OpenRouter", type: "openai-compat", baseUrl: "https://openrouter.ai/api/v1", model: "openrouter/auto"},
                {id: "box", name: "Home server", type: "openai-compat", baseUrl: "http://127.0.0.1:8080/v1", model: "qwen3"}])
            property string provider: "openrouter"
            property string customProvidersJson: "[]"
            property bool useOpenCode: false
            property bool usePi: false
            property bool fallbackModelsEnabled: false
        }
    }
    function i18n(text) {
        for (var i = 1; i < arguments.length; i++)
            text = text.replace("%" + i, arguments[i]);
        return text;
    }
    function i18np(one, many, n) { return (n === 1 ? one : many).replace("%1", n); }

    Component {
        id: fakeWalletComponent
        Store.Wallet {
            id: fake
            property var store: ({"openrouter": "or-key"})
            property int calls: 0
            call: function(member, args, onReply, onError) {
                calls++;
                switch (member) {
                case "isEnabled": onReply(true); break;
                case "networkWallet": onReply("kdewallet"); break;
                case "open": onReply(3); break;
                case "close": onReply(0); break;
                case "hasFolder": onReply(true); break;
                case "createFolder": onReply(true); break;
                case "passwordList": onReply(Object.assign({}, store)); break;
                case "writePassword": store[args[2]] = args[3]; onReply(0); break;
                case "removeFolder": onReply(true); break;
                case "removeEntry": delete store[args[2]]; onReply(0); break;
                default: onError("unexpected " + member);
                }
            }
            int32: function(v) { return v; }
            int64: function(v) { return v; }
            bool_: function(v) { return v; }
        }
    }

    HarnessTestCase {
        id: testCase
        name: "ConfigConnection"

        property var page: null
        property var piCommands: []
        property var keyPayloads: []
        property bool holdKeySave: false
        // Answers `get_pi_models`; no real command is run.
        property var piReply: ({"providers": [{"id": "ollama", "models": ["llama3.2", "qwen3:8b"]}, {"id": "opencode", "models": ["big-pickle"]}]})
        readonly property QtObject fakeHelper: QtObject {
            function run(command, payload, done) {
                if (command === "pi_extensions_list") {   // config/PiExtensionList.qml, tested in tst_pi_extensions.qml
                    done(JSON.stringify({"packages": [], "files": ["plan-mode"]}), 0, "");
                    return;
                }
                testCase.piCommands.push(command);
                if (command === "wallet_keys_save") {
                    testCase.keyPayloads.push(payload);
                    if (testCase.holdKeySave) return;   // as if OK closed the dialog first
                    Object.keys(payload.keys).forEach(function(id) {
                        if (payload.keys[id]) testCase.page.wallet.store[id] = payload.keys[id];
                        else delete testCase.page.wallet.store[id];
                    });
                    done(JSON.stringify({"status": "saved", "failed": [], "message": ""}), 0, "");
                    return;
                }
                done(JSON.stringify(testCase.piReply), 0, "");
            }
        }

        readonly property var saved: ({
            "cfg_useOpenCode": false, "cfg_usePi": false, "cfg_useAgUi": false, "cfg_agUiUrl": "", "cfg_agUiName": "", "cfg_useAcp": false, "cfg_acpCommand": "gemini --acp", "cfg_acpName": "",
            "cfg_openCodeUrl": "http://127.0.0.1:9/v1", "cfg_openCodeProvider": "anthropic", "cfg_openCodeModel": "claude-sonnet",
            "cfg_openCodeVariant": "", "cfg_openCodeVersion": "auto",
            "cfg_piProvider": "ollama", "cfg_piModel": "qwen3:8b", "cfg_piThinking": "",
            "cfg_requestTimeout": 60, "cfg_disableStreaming": false, "cfg_fallbackModelsJson": "[]",
            "cfg_providersJson": root.plasmoid.configuration.providersJson, "cfg_provider": "openrouter", "cfg_imageProvider": "",
            "cfg_walletKeysRevision": 4})

        function open(overrides) {
            var component = Qt.createComponent(Qt.resolvedUrl("../../org.kde.plasma.kdeaichat/contents/ui/ConfigConnection.qml"));
            verify(component.status === Component.Ready, component.errorString());
            var wallet = fakeWalletComponent.createObject(root);
            // Plasma passes the saved values as initial properties.
            page = component.createObject(root, Object.assign({"width": root.width, "height": root.height, "wallet": wallet,
                                                               "helperRunner": fakeHelper}, saved, overrides || {}));
            verify(page !== null, "ConfigConnection could not be created");
            return page;
        }

        function init() {
            keyPayloads = [];
            holdKeySave = false;
            piReply = {"providers": [{"id": "ollama", "models": ["llama3.2", "qwen3:8b"]}, {"id": "opencode", "models": ["big-pickle"]}]};
        }

        function cleanup() {
            if (page) {
                var wallet = page.wallet;
                page.destroy();
                wallet.destroy();
            }
            page = null;
            // Let the style's animations end before the next page (or exit).
            wait(250);
        }

        function section(name) {
            return findChild(page.contentItem || page, name);
        }

        function find(item, test) {
            if (!item)
                return null;
            if (test(item))
                return item;
            for (var i = 0; i < item.children.length; i++) {
                var found = find(item.children[i], test);
                if (found) return found;
            }
            return null;
        }

        function radio(text) {
            var found = find(page.contentItem || page, function(item) { return item instanceof QQC2.RadioButton && item.text === text; });
            verify(found !== null, text + " not found");
            return found;
        }

        function chooseMode(text) {
            var button = radio(text);
            button.toggle();
            button.toggled();
        }

        // "light" or "dark", from the colour scheme Kirigami really reports.
        readonly property string themeName: root.Kirigami.Theme.backgroundColor.hslLightness < 0.5 ? "dark" : "light"

        function shot(name) {
            wait(300);
            screenshot(page, "config-connection-" + name + "-" + themeName);
        }

        // Which of the four mode sections show.
        function shown() {
            var names = ["providersSection", "requestsSection", "openCodeSection", "piSection"];
            return names.filter(function(name) { return section(name).visible; });
        }

        function stubPi() {
            return section("piSection");
        }

        // The owner found the Check setup box at the page foot had nothing of its own: it is gone (the error
        // card's Check setup button stays, with the cause of that error).
        function test_no_check_setup_box_at_the_page_foot() {
            open();
            compare(section("setupCheck"), null);
        }

        function test_find_local_servers_use_fills_in_a_provider() {
            piReply = {"servers": [
                {id: "lmstudio-1234", kind: "lmstudio", name: "LM Studio", port: 1234, baseUrl: "http://127.0.0.1:1234/v1",
                 models: ["gemma-3-4b", "qwen3-8b"], count: 2, needsKey: false, provider: "lmstudio"},
                {id: "openai-8080", kind: "openai", name: "OpenAI-compatible server", port: 8080, baseUrl: "http://127.0.0.1:8080/v1",
                 models: ["qwen3"], count: 1, needsKey: false, provider: "custom"},
                {id: "litellm-4000", kind: "litellm", name: "LiteLLM proxy", port: 4000, baseUrl: "http://127.0.0.1:4000/v1",
                 models: [], count: 0, needsKey: true, provider: "litellm"}]};
            open();
            var found = section("localServers");
            verify(found !== null && found.visible, "Find local servers is on the Connection page (direct mode)");
            tryVerify(function() { return found.phase === "ok"; }, 3000);
            verify(piCommands.indexOf("local_servers_scan") >= 0);
            var providers = section("providersSection");
            // The Home server provider already uses 8080, so only LM Studio offers Use.
            var buttons = findChildren(found, "useLocalServer").filter(function(b) { return b.visible; });
            compare(buttons.length, 2);
            var byName = function(name) { return buttons.filter(function(b) { return b.Accessible.name === name; })[0]; };
            var litellmButton = byName("Use LiteLLM proxy");
            var lmstudioButton = byName("Use LM Studio");
            wait(300);   // let the rows settle before clicking at a position
            mouseClick(lmstudioButton);
            compare(providers.editingIndex, 2);
            verify(providers.editingNew);
            compare(providers.draft.id, "lmstudio");
            compare(providers.draft.baseUrl, "http://127.0.0.1:1234/v1");
            compare(providers.draft.model, "gemma-3-4b");
            verify(!lmstudioButton.enabled, "Use is off while the new provider is being edited");
            wait(300);
            screenshot(page, "config-connection-local-servers-" + themeName);
            // A LiteLLM proxy asks for its key: the preset opens asking for it, and no model list is fetched.
            providers.cancelEdit();
            wait(300);
            mouseClick(litellmButton);
            compare(providers.draft.id, "litellm");
            compare(providers.draft.baseUrl, "http://127.0.0.1:4000/v1");
            compare(providers.draft.model, "");
            compare(providers.draftKey, "");
            verify(providers.status.indexOf("asks for a key") >= 0, providers.status);
            verify(!providers.providerChecker.listing, "no model list is requested before the key is saved");
            compare(providers.listAll.length, 0);
            chooseMode("Through OpenCode");
            verify(!found.visible, "Local servers belong to the direct mode only");
        }

        function test_no_key_is_a_saved_setting() {
            open();
            for (var name in page) {
                if (name.indexOf("cfg_") === 0)
                    verify(!/apikey|token|password|secret|sessions|messages/i.test(name), name + " would be saved by the settings dialog");
            }
        }

        // Audit S3: providers and keys wait for Apply/OK like the page's other settings.
        function test_provider_changes_wait_for_apply_and_cancel_drops_them() {
            open();
            var panel = section("providersSection");
            tryCompare(panel.providers, "length", 2);
            var savedJson = root.plasmoid.configuration.providersJson;
            panel.skipModelFetch = true;   // no model list from the real website
            panel.startEdit(0, false);
            panel.draftKey = "or-key-2";
            panel.saveEdit(true);
            panel.removeAt(1);
            compare(panel.providers.length, 1);
            compare(page.wallet.store["openrouter"], "or-key", "KWallet is untouched before Apply");
            compare(panel.wallet.keys["openrouter"], "or-key-2", "the page already shows the new key");
            compare(root.plasmoid.configuration.providersJson, savedJson, "the saved list is untouched before Apply");
            verify(page.cfg_providersJson !== savedJson);
            verify(page.cfg_providersJson.indexOf("or-key") < 0, "no key in the list Plasma saves");
            verify(page.unsavedChanges, "Apply lights up for key changes");
            // Cancel: the page goes away without saveConfig().
            page.destroy();
            page = null;
            compare(keyPayloads.length, 0);
            compare(root.plasmoid.configuration.providersJson, savedJson);
        }

        function test_apply_hands_the_keys_to_the_helper_and_raises_the_revision() {
            open();
            var panel = section("providersSection");
            tryCompare(panel.providers, "length", 2);
            panel.skipModelFetch = true;   // no model list from the real website
            panel.startEdit(0, false);
            panel.draftKey = "or-key-2";
            panel.saveEdit(true);
            panel.removeAt(1);
            page.saveConfig();
            compare(keyPayloads.length, 1);
            compare(keyPayloads[0].folder, "KDEAIChat");
            compare(JSON.stringify(keyPayloads[0].keys), JSON.stringify({"openrouter": "or-key-2", "box": ""}));
            verify(page.cfg_walletKeysRevision > 4, "the widget reads KWallet again");
            tryCompare(page.wallet.store, "openrouter", "or-key-2");
            verify(!page.unsavedChanges);
            tryCompare(panel.wallet.keys, "openrouter", "or-key-2");
            // Nothing waiting: Apply again sends nothing.
            page.saveConfig();
            compare(keyPayloads.length, 1);
        }

        function test_ok_closing_the_dialog_still_sends_every_key() {
            holdKeySave = true;
            open();
            var agUi = section("agUiSection");
            agUi.saveKey("agent-key");
            verify(page.unsavedChanges);
            page.saveConfig();
            compare(keyPayloads.length, 1);
            compare(keyPayloads[0].keys["ag-ui"], "agent-key");
            verify(!page.unsavedChanges, "handed over: nothing left waiting");
            compare(agUi.keySaved, true, "still shown while the helper writes it");
        }

        function test_the_mode_choice_is_the_first_thing_on_the_page() {
            open();
            var chooser = section("modeChooser");
            verify(chooser.visible);
            verify(chooser.y < section("providersSection").y);
            verify(radio("Directly to a provider").checked);
            verify(!radio("Through OpenCode").checked);
            verify(!radio("Through Pi").checked);
            // First on the page: the choice is for new chats only (audit C1).
            var note = findChild(page, "modeNewChatsNote");
            verify(note.visible);
            verify(note.text.indexOf("keep the way they were started") > 0, note.text);
        }

        function test_a_provider_without_a_model_opens_its_editor_instead_of_becoming_default() {
            plasmoid.configuration.providersJson = JSON.stringify([
                {id: "openrouter", name: "OpenRouter", type: "openai-compat", baseUrl: "https://openrouter.ai/api/v1", model: "openrouter/auto"},
                {id: "bare", name: "Bare", type: "openai-compat", baseUrl: "https://bare.example/v1", model: ""}]);
            open();
            var panel = section("providersSection");
            var buttons = findChildren(panel, "useByDefaultButton").filter(function(b) { return b.visible; });
            compare(buttons.length, 1, "only the provider that isn't the default");
            verify(buttons[0].needsModel);
            mouseClick(buttons[0]);
            compare(plasmoid.configuration.provider, "openrouter", "not made the default (audit C3)");
            compare(panel.editingIndex, 1, "its editor opened to choose a model");
            plasmoid.configuration.providersJson = JSON.stringify([
                {id: "openrouter", name: "OpenRouter", type: "openai-compat", baseUrl: "https://openrouter.ai/api/v1", model: "openrouter/auto"},
                {id: "box", name: "Home server", type: "openai-compat", baseUrl: "http://127.0.0.1:8080/v1", model: "qwen3"}]);
        }

        function test_direct_mode_shows_providers_and_request_options_only() {
            open();
            compare(page.mode, "direct");
            compare(shown().join(), "providersSection,requestsSection");
            var panel = section("providersSection");
            compare(panel.providers.length, 2);
            compare(panel.defaultProvider, "openrouter");
            tryVerify(function() { return page.wallet.status === "ready"; });
            shot("direct");
        }

        function test_fallback_models_section_follows_the_feature_switch() {
            open({"cfg_fallbackModelsJson": "[]"});
            compare(section("fallbackSection").visible, false, "off in Settings › Features");
            root.plasmoid.configuration.fallbackModelsEnabled = true;
            verify(section("fallbackSection").visible);
            mouseClick(findChild(page, "fallbackAdd"));
            compare(JSON.parse(page.cfg_fallbackModelsJson).length, 1, "a new row with the provider's model is saved");
            compare(JSON.parse(page.cfg_fallbackModelsJson)[0].provider, "openrouter");
            var model = findChildren(page, "fallbackModel")[0];
            model.text = "openai/gpt-5-mini";
            model.editingFinished();
            compare(JSON.parse(page.cfg_fallbackModelsJson)[0].model, "openai/gpt-5-mini");
            mouseClick(findChild(page, "fallbackAdd"));
            compare(findChildren(page, "fallbackRow").length, 2);
            shot("fallback");
            mouseClick(findChildren(page, "fallbackRemove")[0]);
            compare(JSON.parse(page.cfg_fallbackModelsJson).length, 1);
            root.plasmoid.configuration.fallbackModelsEnabled = false;
        }

        function test_opencode_mode_shows_the_server_section_only() {
            open();
            chooseMode("Through OpenCode");
            compare(page.mode, "opencode");
            verify(page.cfg_useOpenCode && !page.cfg_usePi);
            compare(shown().join(), "openCodeSection");
            compare(page.cfg_openCodeUrl, "http://127.0.0.1:9/v1");
            shot("opencode");
        }

        function test_pi_mode_shows_provider_and_model_only() {
            piCommands = [];
            open();
            var pi = stubPi();
            chooseMode("Through Pi");
            compare(page.mode, "pi");
            verify(page.cfg_usePi && !page.cfg_useOpenCode);
            compare(shown().join(), "piSection");
            compare(piCommands[piCommands.length - 1], "get_pi_models");
            compare(page.cfg_piProvider, "ollama");
            compare(page.cfg_piModel, "qwen3:8b");
            pi.choose("opencode", "");
            compare(page.cfg_piModel, "big-pickle");
            shot("pi");
        }

        // --- Variants: a picker next to the model only when the model has variants ---

        function test_pi_thinking_picker_only_for_a_model_marked_as_thinking() {
            piReply = {"providers": [{"id": "ollama", "models": ["llama3.2", "qwen3:8b"], "thinking": ["qwen3:8b"]}, {"id": "opencode", "models": ["big-pickle"]}]};
            open({"cfg_usePi": true});
            var pi = stubPi();
            var picker = findChild(pi, "variantPicker");
            verify(picker !== null);
            compare(pi.model, "qwen3:8b");
            verify(picker.visible, "qwen3:8b is a thinking model");
            // Pi's own levels (EffectiveConfig.PI_THINKING_LEVELS) after "Default".
            compare(picker.count, 8);
            compare(picker.currentText, "Default");
            picker.currentIndex = 5;
            picker.activated(5);
            compare(page.cfg_piThinking, "high");
            compare(picker.currentText, "High");
            shot("pi-variant");
            // A model that does not think: no picker, and the level is dropped.
            pi.choose("ollama", "llama3.2");
            verify(!picker.visible, "llama3.2 does not think");
            compare(page.cfg_piThinking, "", "another model starts without a level");
            pi.choose("ollama", "qwen3:8b");
            verify(picker.visible);
        }

        function test_pi_without_thinking_information_shows_no_picker() {
            open({"cfg_usePi": true});
            var picker = findChild(stubPi(), "variantPicker");
            verify(!picker.visible, "the helper reported no thinking models");
        }

        function test_opencode_variant_picker_only_for_a_model_the_server_gives_variants() {
            open({"cfg_useOpenCode": true});
            var oc = section("openCodeSection");
            var picker = findChild(oc, "variantPicker");
            verify(picker !== null);
            // What /config/providers answers; only the variant names are used from it.
            oc.applyProviders({"providers": [{"id": "anthropic", "name": "Anthropic", "key": "SHOULD-NEVER-BE-KEPT",
                "models": {"claude-sonnet": {"variants": {"low": {"effort": "low"}, "high": {"effort": "high"}}}, "claude-haiku": {}}}]});
            compare(oc.model, "claude-sonnet");
            verify(picker.visible);
            compare(picker.count, 3, "Default, low, high");
            picker.currentIndex = 2;
            picker.activated(2);
            compare(page.cfg_openCodeVariant, "high");
            shot("opencode-variant");
            oc.choose("anthropic", "claude-haiku");
            verify(!picker.visible, "claude-haiku has no variants");
            compare(page.cfg_openCodeVariant, "");
            verify(JSON.stringify(oc.variantsByModel).indexOf("SHOULD-NEVER-BE-KEPT") < 0, "no key is kept");
        }

        function test_the_wallet_is_opened_only_for_the_direct_mode() {
            open({"cfg_usePi": true});
            stubPi();
            compare(page.walletRequested, false);
            compare(page.wallet.calls, 0);
            chooseMode("Directly to a provider");
            compare(page.walletRequested, true);
            verify(page.wallet.calls > 0);
            tryVerify(function() { return page.wallet.status === "ready"; });
        }

        function test_switching_modes_keeps_every_value() {
            open({"cfg_requestTimeout": 30, "cfg_disableStreaming": true});
            stubPi();
            chooseMode("Through OpenCode");
            section("openCodeSection").model = "claude-opus";
            chooseMode("Through Pi");
            chooseMode("Directly to a provider");
            chooseMode("Through OpenCode");
            compare(page.cfg_openCodeModel, "claude-opus");
            compare(page.cfg_openCodeUrl, "http://127.0.0.1:9/v1");
            compare(page.cfg_openCodeProvider, "anthropic");
            compare(page.cfg_piProvider, "ollama");
            compare(page.cfg_piModel, "qwen3:8b");
            chooseMode("Directly to a provider");
            compare(page.cfg_requestTimeout, 30);
            compare(page.cfg_disableStreaming, true);
            verify(!page.cfg_useOpenCode && !page.cfg_usePi);
        }

        // What Plasma writes on OK/Apply is the page's cfg_ properties.
        function test_cfg_values_are_what_gets_saved() {
            open();
            stubPi();
            var check = find(page.contentItem || page, function(item) { return item instanceof QQC2.CheckBox && item.text === "Give up after"; });
            verify(check !== null && check.checked);
            check.toggle();
            check.toggled();
            compare(page.cfg_requestTimeout, 0);
            check.toggle();
            check.toggled();
            compare(page.cfg_requestTimeout, 60);
            var streaming = find(page.contentItem || page, function(item) { return item instanceof QQC2.CheckBox && item.text === "Show replies while they are written"; });
            verify(streaming.checked);
            streaming.toggle();
            streaming.toggled();
            compare(page.cfg_disableStreaming, true);

            chooseMode("Through Pi");
            // What the page hands to Plasma, as a settings dialog would read it.
            var snapshot = {};
            for (var name in page)
                if (name.indexOf("cfg_") === 0 && name.slice(-7) !== "Changed")
                    snapshot[name] = page[name];
            compare(Object.keys(snapshot).sort().join(), Object.keys(testCase.saved).sort().join());
            compare(snapshot.cfg_usePi, true);
            compare(snapshot.cfg_useOpenCode, false);
            compare(snapshot.cfg_disableStreaming, true);
            compare(snapshot.cfg_piModel, "qwen3:8b");
        }

        function test_model_fields_use_the_filterable_picker() {
            open({"cfg_usePi": true});
            var pi = stubPi();
            pi.refresh();
            var picker = find(pi, function(item) { return item.hasOwnProperty("matchCount") && item.hasOwnProperty("allowCustom"); });
            verify(picker !== null, "Pi's model field is not a ModelPicker");
            compare(picker.totalCount, 2);
            compare(picker.value, "qwen3:8b");
            picker.pick("llama3.2");
            compare(page.cfg_piModel, "llama3.2");
            chooseMode("Through OpenCode");
            var oc = section("openCodeSection");
            verify(find(oc, function(item) { return item.hasOwnProperty("matchCount") && item.hasOwnProperty("allowCustom"); }) !== null);
        }

        // Pi with an OpenRouter-sized list: the model field's drop-down filtered by "free".
        function test_long_model_list_is_searchable_in_the_page() {
            piReply = ({"providers": []});
            open({"cfg_usePi": true, "cfg_piProvider": "openrouter", "cfg_piModel": "openrouter/auto"});
            var pi = section("piSection");
            var ids = ["openrouter/auto"];
            for (var i = 0; i < 340; i++)
                ids.push(["meta-llama", "qwen", "google", "mistralai"][i % 4] + "/model-" + i + (i % 28 === 0 ? ":free" : ""));
            piReply = {"providers": [{"id": "openrouter", "models": ids}]};
            pi.refresh();
            var picker = find(pi, function(item) { return item.hasOwnProperty("matchCount") && item.hasOwnProperty("allowCustom"); });
            compare(picker.totalCount, 341);
            picker.open();
            tryVerify(function() { return picker.popupOpen; });
            keyClick("f");
            keyClick("r");
            keyClick("e");
            keyClick("e");
            compare(picker.countText, "13 of 341");
            wait(300);
            var path = screensDir + "config-connection-picker-" + themeName + ".png";
            var saved = false;
            verify(root.Window.contentItem.grabToImage(function(result) { saved = result.saveToFile(path); }));
            tryVerify(function() { return saved; }, 5000);
            keyClick(Qt.Key_Return);
            verify(page.cfg_piModel.indexOf(":free") > 0);
        }
    }
}
