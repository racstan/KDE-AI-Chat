"""Regression test: ensure no QML `.import` directives leak into .js files.

`Security.js`, `ProviderService.js`, etc. are imported as aliases in
`main.qml` (e.g. `import "Security.js" as Sec`). When a JS helper file
re-declares them with `.import "Security.js" as Sec`, the .import
directive is a QML-only construct and causes a SyntaxError when the same file is loaded by a non-QML context — for
instance, when the plasmoid test runner (qmltestrunner), the QML
compiler (qmllint), or any tooling that evaluates the file under
plain JavaScript tries to parse it.

The previous fix (commit 4414f4d) explicitly removed these lines and
documented the rationale. A later lag-fix commit (bce6fc8) re-added
them by accident. This test guards against re-introduction.

Each JS module imported by the live widget must start with either
`.pragma library`, a `//`-style comment, or a top-level `function` / `var` / `let` / `const` declaration.
"""
import os
import re
import unittest

UI_DIR = os.path.join(
    os.path.dirname(__file__),
    "..", "org.kde.plasma.kdeaichat", "contents", "ui",
)

# Every JS module imported by the live QML. Extend this list when a new
# module is added.
WATCHED_FILES = (
    "Security.js",
    "config/StorageFormat.js",
    "chat/Privacy.js",
    "chat/Starters.js",
    "chat/DisplayPath.js",
    "chat/FirstRun.js",
    "ProviderService.js",
    "ProviderCheck.js",
    "ProviderVariants.js",
    "Variants.js",
    "chat/Activity.js",
    "backends/DirectBackend.js",
    "backends/DirectStream.js",
    "backends/DirectCache.js",
    "backends/DirectTools.js",
    "backends/ClickableAnswers.js",
    "chat/SideChats.js",
    "backends/OpenCodeBackend.js",
    "backends/OpenCodeAgents.js",
    "backends/OpenCodeCatalog.js",
    "backends/OpenCodeEvents.js",
    "backends/OpenCodeHistory.js",
    "backends/PiEvents.js",
    "backends/BridgeBackend.js",
    "config/PageReset.js",
    "config/ConfigDefaults.js",
    "backends/AcpEvents.js",
    "backends/AgUiBackend.js",
    "backends/AgUiEvents.js",
    "backends/AgentEvents.js",
    "backends/HordeBackend.js",
    "backends/PollinationsBackend.js",
    "backends/ImageHttp.js",
    "backends/HttpDeadline.js",
    "chat/ContextUse.js",
    "chat/Fallback.js",
    "chat/ToolRules.js",
    "chat/ChartSpec.js",
    "chat/ChatExport.js",
    "chat/Projects.js",
    "chat/MemoryRecall.js",
    "chat/Personality.js",
    "config/MemoryList.js",
    "chat/ImageExtract.js",
    "chat/MessageBlocks.js",
    "chat/MessageGroups.js",
    "chat/ChatStats.js",
    "chat/Spending.js",
    "chat/EffectiveConfig.js",
    "chat/ChatTitle.js",
    "chat/PanelIcon.js",
    "config/ScheduleDraft.js",
    "voice/SttConfig.js",
    "voice/SpeechNote.js",
    "voice/SttEngines.js",
    "config/ScheduleDescribe.js",
    "chat/ShortcutList.js",
    "chat/ChatSearch.js",
    "chat/ErrorText.js",
    "chat/PromptTemplates.js",
    "chat/Commands.js",
    "chat/SpokenText.js",
    "chat/TimeFormat.js",
    "chat/Prefs.js",
    "chat/Skills.js",
    "chat/MessageContent.js",
    "chat/ReplyState.js",
    "components/ModelFilter.js",
    "voice/TtsEngines.js",
    "config/SetupChecks.js",
    "config/LocalServers.js",
    "chat/ReadAloudAction.js",
    "chat/SettingsOpen.js",
)

# Top-of-file patterns that are legal in a plain .js file.
_LEGAL_HEADER = re.compile(
    r"^(?:\.pragma\s+library|//[^\n]*|/\*|\s*$|\s*(?:function|var|let|const|class)\b)"
)


class TestNoQmlImportInJsFiles(unittest.TestCase):
    """`.import` is a QML-only directive. Plain .js files must not
    contain it."""

    def test_watched_files_have_legal_header(self):
        for name in WATCHED_FILES:
            path = os.path.join(UI_DIR, name)
            with open(path) as f:
                first_line = f.readline().rstrip("\n")
            with self.subTest(file=name):
                self.assertFalse(
                    first_line.lstrip().startswith(".import"),
                    msg=(
                        f"{name} starts with a `.import` directive. "
                        "QML-only `.import` causes a SyntaxError when "
                        "the file is evaluated outside QML (qmllint, "
                        "qmltestrunner, plain node). The intended fix "
                        "(see commit 4414f4d) is to delete the line and "
                        "rely on the alias declared in the importing "
                        "QML file's `import` statement."
                    ),
                )
                self.assertRegex(
                    first_line,
                    _LEGAL_HEADER,
                    msg=(
                        f"{name} has an unexpected first line: {first_line!r}. "
                        "Expected `.pragma library`, a `//` comment, "
                        "or a top-level `function`/`var`/`let`/`const`."
                    ),
                )

    def test_no_qml_import_anywhere_in_watched_files(self):
        """No `.import` directive at the start of any line anywhere
        in the watched files."""
        for name in WATCHED_FILES:
            path = os.path.join(UI_DIR, name)
            with open(path) as f:
                contents = f.read()
            with self.subTest(file=name):
                self.assertNotRegex(
                    contents,
                    r"^\s*\.import\s+",
                    msg=f"{name} contains a `.import` directive (QML-only).",
                )


if __name__ == "__main__":
    unittest.main()
