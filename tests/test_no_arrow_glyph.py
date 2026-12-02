"""Display text uses "›", never "→" (stress finding 25).

Noto Sans (the usual Plasma font) has no "→", so Qt draws it from a fallback font with
taller lines, and every line of a paragraph that contains one gets about 1.5 times the
normal line height.
"""
import pathlib

UI = pathlib.Path(__file__).resolve().parent.parent / "org.kde.plasma.kdeaichat" / "contents"


def test_no_right_arrow_in_widget_text():
    found = [str(p.relative_to(UI)) for p in UI.rglob("*")
             if p.suffix in {".qml", ".js", ".py", ".po"} and "→" in p.read_text(encoding="utf-8", errors="replace")]
    assert found == [], "use › instead of → in: " + ", ".join(found)
