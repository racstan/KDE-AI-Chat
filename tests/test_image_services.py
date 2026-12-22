"""The image backends' constants (their behaviour: tests/js/image_services.test.js)."""
import json
import os
import re

ROOT = os.path.join(os.path.dirname(__file__), "..")
PACKAGE = os.path.join(ROOT, "org.kde.plasma.kdeaichat")


def test_horde_client_agent_fallback_is_the_metadata_website():
    """The widget passes plasmoid.metaData's version and website; the fallback must say the same."""
    with open(os.path.join(PACKAGE, "metadata.json"), encoding="utf-8") as f:
        website = json.load(f)["KPlugin"]["Website"]
    with open(os.path.join(PACKAGE, "contents/ui/backends/HordeBackend.js"), encoding="utf-8") as f:
        source = f.read()
    assert re.search(r'var REPO_URL = "([^"]+)";', source).group(1) == website
