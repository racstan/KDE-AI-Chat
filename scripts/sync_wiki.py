#!/usr/bin/env python3
"""Copy the user guides in docs/ into a checkout of the GitHub wiki.

    git clone https://github.com/racstan/KDE-AI-Chat.wiki.git ../KDE-AI-Chat.wiki
    python scripts/sync_wiki.py ../KDE-AI-Chat.wiki
    cd ../KDE-AI-Chat.wiki && git add -A && git commit -m "Sync from docs" && git push

docs/ stays the source: every wiki page says so at the bottom, and edits made
on the wiki are overwritten by the next sync. Links between guides become wiki
links; pictures and other files point to the repository on GitHub.
"""
import re
import sys
from pathlib import Path

REPO = "https://github.com/racstan/KDE-AI-Chat"
RAW = "https://raw.githubusercontent.com/racstan/KDE-AI-Chat/master"
ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"

# (section, [doc file stems]) in sidebar order. Developer reference notes
# (Kirigami and Qt layout guides, plan/) stay in the repository only.
SECTIONS = [
    ("Using the widget", ["getting-started", "providers", "modes", "chats", "tools",
                          "memory-and-personality", "pictures", "schedules", "voice",
                          "customising", "desktop-integration"]),
    ("Help", ["faq", "troubleshooting", "privacy"]),
    ("Contributing", ["development", "translating"]),
]

LINK = re.compile(r"(!?)\[([^\]]*)\]\(([^)\s]+)\)")


def title_of(stem):
    first = (DOCS / f"{stem}.md").read_text(encoding="utf-8").splitlines()[0]
    return first.lstrip("#").strip()


def page_name(stem):
    return title_of(stem).replace(" ", "-")


def rewrite_target(target, is_image, pages):
    if re.match(r"^[a-z]+:", target) or target.startswith("#"):
        return target
    path, _, anchor = target.partition("#")
    resolved = (DOCS / path).resolve()
    try:
        rel = resolved.relative_to(ROOT).as_posix()
    except ValueError:
        return target
    if resolved.parent == DOCS and resolved.suffix == ".md" and resolved.stem in pages:
        return pages[resolved.stem] + (f"#{anchor}" if anchor else "")
    if is_image:
        return f"{RAW}/{rel}"
    kind = "tree" if resolved.is_dir() else "blob"
    return f"{REPO}/{kind}/master/{rel}" + (f"#{anchor}" if anchor else "")


def convert(stem, pages):
    text = (DOCS / f"{stem}.md").read_text(encoding="utf-8")
    body = text.split("\n", 1)[1].lstrip("\n")  # the wiki shows the page name as the title
    body = LINK.sub(lambda m: f"{m.group(1)}[{m.group(2)}]({rewrite_target(m.group(3), bool(m.group(1)), pages)})", body)
    return body.rstrip() + f"\n\n---\n*This page is copied from [docs/{stem}.md]({REPO}/blob/master/docs/{stem}.md); please suggest changes there.*\n"


def main():
    if len(sys.argv) != 2 or not (Path(sys.argv[1]) / ".git").exists():
        sys.exit("usage: sync_wiki.py <path to a clone of KDE-AI-Chat.wiki>")
    wiki = Path(sys.argv[1])
    stems = [s for _, group in SECTIONS for s in group]
    pages = {s: page_name(s) for s in stems}

    for old in wiki.glob("*.md"):
        old.unlink()
    for stem in stems:
        (wiki / f"{pages[stem]}.md").write_text(convert(stem, pages), encoding="utf-8")

    sidebar = ["**[Home](Home)**", ""]
    home = [
        "**KDE AI Chat** is a Plasma 6 widget for chatting with AI from your panel or desktop: "
        "online providers (OpenAI, Anthropic, Gemini, OpenRouter, ...), local models (Ollama, LM Studio, llama.cpp), "
        "and the OpenCode and Pi coding agents. Keys stay in KDE Wallet.",
        "",
        f"- **Install:** from the [KDE Store](https://store.kde.org/p/2360152/) (Add Widgets → Get New Widgets) "
        f"or the [latest release]({REPO}/releases/latest).",
        "- **New here?** Start with [Getting started](Getting-started).",
        f"- **Something wrong?** See [Troubleshooting](Troubleshooting), then [open an issue]({REPO}/issues/new/choose).",
        f"- **Questions:** [Discussions]({REPO}/discussions).",
        "",
    ]
    for section, group in SECTIONS:
        sidebar.append(f"**{section}**")
        home.append(f"## {section}")
        home.append("")
        for stem in group:
            sidebar.append(f"- [{title_of(stem)}]({pages[stem]})")
            home.append(f"- [{title_of(stem)}]({pages[stem]})")
        sidebar.append("")
        home.append("")
    home.append(f"*The guides here are copied from [docs/]({REPO}/tree/master/docs) in the repository.*")
    (wiki / "Home.md").write_text("\n".join(home) + "\n", encoding="utf-8")
    (wiki / "_Sidebar.md").write_text("\n".join(sidebar), encoding="utf-8")
    (wiki / "_Footer.md").write_text(
        f"[Repository]({REPO}) · [Releases]({REPO}/releases) · [Issues]({REPO}/issues) · "
        f"[Changelog]({REPO}/blob/master/changelog.md) · [Privacy](Privacy)\n", encoding="utf-8")
    print(f"wrote {len(stems)} pages, Home, _Sidebar and _Footer to {wiki}")


if __name__ == "__main__":
    main()
