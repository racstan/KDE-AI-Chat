"""Agent tools for direct chats (Settings › Features › Agent tools): files in the chat's workspace folder.

The tool bridge (tool_bridge_server.py) runs these when a direct chat with a workspace calls them. Every
path is relative to the workspace and must stay inside it (symbolic links are followed before the check).
Reading tools: list_files, read_file, search_files. Changing tools, each only when the user turned it on
and after the user allowed that one call: write_file, edit_file, run_command. Outputs are capped.
"""
import fnmatch
import json
import os
import re
import signal
import subprocess
import sys
import tempfile
import threading

SKIP_DIRS = {".git", "node_modules", "__pycache__", ".venv", "venv", ".mypy_cache", ".pytest_cache", ".cache", "dist", "build"}
MAX_LIST = 500
MAX_READ_CHARS = 100_000
MAX_SEARCH_HITS = 200
MAX_SEARCH_FILE = 1_000_000
MAX_SEARCH_LINE = 2000
SEARCH_TIMEOUT = 20
MAX_WRITE = 2_000_000
MAX_RUN_OUTPUT = 30_000
RUN_TIMEOUT_DEFAULT = 60
RUN_TIMEOUT_MAX = 300

_PATH = {"type": "string", "description": "A path relative to the workspace folder"}

TOOLS = {
    "list_files": ("read", "List the files and folders in the workspace folder (or a folder in it), a few levels deep.",
                   {"type": "object", "properties": {"path": dict(_PATH, default="."),
                                                     "depth": {"type": "integer", "description": "How many levels (1-4, default 2)"}}}),
    "read_file": ("read", "Read a text file in the workspace folder. Long files: pass start_line and max_lines.",
                  {"type": "object", "properties": {"path": _PATH,
                                                    "start_line": {"type": "integer", "description": "First line, from 1"},
                                                    "max_lines": {"type": "integer", "description": "How many lines (default 2000)"}},
                   "required": ["path"]}),
    "search_files": ("read", "Search the text files of the workspace folder for a regular expression; returns file:line: text.",
                     {"type": "object", "properties": {"pattern": {"type": "string", "description": "A regular expression (Python syntax)"},
                                                       "path": dict(_PATH, default="."),
                                                       "glob": {"type": "string", "description": "Only file names matching this, such as *.py"}},
                      "required": ["pattern"]}),
    "write_file": ("write", "Create a file in the workspace folder, or replace all of its text. The user is asked first.",
                   {"type": "object", "properties": {"path": _PATH, "content": {"type": "string", "description": "The whole new text"}},
                    "required": ["path", "content"]}),
    "edit_file": ("write", "Replace one exact piece of text in a file of the workspace folder (it must occur exactly once). The user is asked first.",
                  {"type": "object", "properties": {"path": _PATH, "old_text": {"type": "string"}, "new_text": {"type": "string"}},
                   "required": ["path", "old_text", "new_text"]}),
    "run_command": ("run", "Run a shell command (bash) in the workspace folder and return its output and exit code. The user is asked first.",
                    {"type": "object", "properties": {"command": {"type": "string"},
                                                      "timeout_seconds": {"type": "integer", "description": "Default 60, at most 300"}},
                     "required": ["command"]}),
}


class ToolError(Exception):
    pass


def definitions():
    """[{name, kind, description, inputSchema}] of every agent tool; the widget picks the ones that are on."""
    return [{"name": name, "kind": kind, "description": desc, "inputSchema": schema} for name, (kind, desc, schema) in TOOLS.items()]


def _root(workspace):
    if not isinstance(workspace, str) or not workspace.startswith("/"):
        raise ToolError("This chat has no workspace folder.")
    root = os.path.realpath(workspace)
    if not os.path.isdir(root):
        raise ToolError("The workspace folder doesn't exist: " + workspace)
    return root


def _inside(root, rel, must_exist=True):
    rel = "." if rel in (None, "") else str(rel)
    path = os.path.realpath(os.path.join(root, rel))
    if os.path.commonpath([root, path]) != root:
        raise ToolError("That path is outside the workspace folder: " + rel)
    if must_exist and not os.path.exists(path):
        raise ToolError("Not found in the workspace folder: " + rel)
    return path


def _rel(root, path):
    return os.path.relpath(path, root)


def _int(value, default, low, high):
    try:
        return max(low, min(high, int(value)))
    except (TypeError, ValueError):
        return default


def _is_text(path):
    try:
        with open(path, "rb") as handle:
            return b"\0" not in handle.read(4096)
    except OSError:
        return False


def list_files(root, args):
    base = _inside(root, args.get("path"))
    depth = _int(args.get("depth"), 2, 1, 4)
    if os.path.isfile(base):
        return _rel(root, base)
    lines = []
    start = base.count(os.sep)
    for folder, dirs, files in os.walk(base):
        dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS)
        level = folder.count(os.sep) - start
        if level >= depth:
            dirs[:] = []
        for name in sorted(dirs):
            lines.append(_rel(root, os.path.join(folder, name)) + "/")
        for name in sorted(files):
            lines.append(_rel(root, os.path.join(folder, name)))
        if len(lines) >= MAX_LIST:
            return "\n".join(lines[:MAX_LIST]) + f"\n[stopped at {MAX_LIST} entries]"
    return "\n".join(sorted(lines)) or "(empty folder)"


def read_file(root, args):
    path = _inside(root, args.get("path"))
    if os.path.isdir(path):
        raise ToolError("That is a folder; use list_files.")
    if not _is_text(path):
        raise ToolError("That file isn't text.")
    start = _int(args.get("start_line"), 1, 1, 10_000_000)
    count = _int(args.get("max_lines"), 2000, 1, 20_000)
    out, size = [], 0
    with open(path, encoding="utf-8", errors="replace") as handle:
        for number, line in enumerate(handle, 1):
            if number < start:
                continue
            if number >= start + count or size + len(line) > MAX_READ_CHARS:
                out.append(f"[more lines follow: read again with start_line={number}]")
                break
            out.append(line.rstrip("\n"))
            size += len(line)
    return "\n".join(out) if out else "(no lines there)"


def search_files(root, args):
    """The model's regular expression can take forever (``(a+)+$``), and the bridge serves every chat: the search
    runs in a process of its own (``python workspace_tools.py search``) that is stopped after SEARCH_TIMEOUT seconds."""
    try:
        re.compile(str(args.get("pattern") or ""))
    except re.error as exc:
        raise ToolError("The pattern isn't a valid regular expression: " + str(exc)) from None
    try:
        done = subprocess.run([sys.executable, "-I", os.path.abspath(__file__), "search"], input=json.dumps({"root": root, "args": args}).encode(),
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=SEARCH_TIMEOUT)
    except subprocess.TimeoutExpired:
        raise ToolError(f"The search took longer than {SEARCH_TIMEOUT} seconds and was stopped. Try a simpler pattern.") from None
    try:
        reply = json.loads(done.stdout.decode("utf-8", "replace"))
    except ValueError:
        raise ToolError("The search failed.") from None
    if reply.get("error"):
        raise ToolError(str(reply["error"]))
    return str(reply.get("text", ""))


def _search(root, args):
    pattern = re.compile(str(args.get("pattern") or ""))
    base = _inside(root, args.get("path"))
    name_glob = str(args.get("glob") or "")
    hits = []
    walk = [(os.path.dirname(base), [], [os.path.basename(base)])] if os.path.isfile(base) else os.walk(base)
    for folder, dirs, files in walk:
        dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS)
        for name in sorted(files):
            if name_glob and not fnmatch.fnmatch(name, name_glob):
                continue
            path = os.path.join(folder, name)
            # A link may point out of the workspace (link -> ~/.ssh/id_rsa): only files that really live inside.
            real = os.path.realpath(path)
            if os.path.commonpath([root, real]) != root:
                continue
            try:
                if os.path.getsize(path) > MAX_SEARCH_FILE or not _is_text(path):
                    continue
                with open(path, encoding="utf-8", errors="replace") as handle:
                    for number, line in enumerate(handle, 1):
                        if pattern.search(line[:MAX_SEARCH_LINE]):
                            hits.append(f"{_rel(root, path)}:{number}: {line.strip()[:300]}")
                            if len(hits) >= MAX_SEARCH_HITS:
                                return "\n".join(hits) + f"\n[stopped at {MAX_SEARCH_HITS} matches]"
            except OSError:
                continue
    return "\n".join(hits) if hits else "No matches."


def _write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    mode = os.stat(path).st_mode & 0o777 if os.path.exists(path) else 0o644
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path), prefix=".kdeaichat-")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(text)
        os.chmod(tmp, mode)
        os.replace(tmp, path)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise


def write_file(root, args):
    content = args.get("content")
    if not isinstance(content, str):
        raise ToolError("content must be text.")
    if len(content) > MAX_WRITE:
        raise ToolError("That text is too long to write in one go.")
    path = _inside(root, args.get("path"), must_exist=False)
    if os.path.isdir(path):
        raise ToolError("That is a folder.")
    existed = os.path.exists(path)
    _write(path, content)
    return f"{'Replaced' if existed else 'Created'} {_rel(root, path)} ({len(content)} characters)."


def edit_file(root, args):
    path = _inside(root, args.get("path"))
    old, new = args.get("old_text"), args.get("new_text")
    if not isinstance(old, str) or not isinstance(new, str) or old == "":
        raise ToolError("old_text and new_text must be text, and old_text not empty.")
    if not _is_text(path):
        raise ToolError("That file isn't text.")
    with open(path, encoding="utf-8") as handle:
        text = handle.read()
    found = text.count(old)
    if found != 1:
        raise ToolError(f"old_text occurs {found} times in the file; it must occur exactly once. Read the file and use a longer piece.")
    _write(path, text.replace(old, new, 1))
    return f"Edited {_rel(root, path)}."


def run_command(root, args):
    command = str(args.get("command") or "").strip()
    if not command:
        raise ToolError("The command is empty.")
    timeout = _int(args.get("timeout_seconds"), RUN_TIMEOUT_DEFAULT, 1, RUN_TIMEOUT_MAX)
    # Its own process group, so a timeout stops everything the command started, not only bash.
    proc = subprocess.Popen(["bash", "-c", command], cwd=root, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                            stderr=subprocess.PIPE, start_new_session=True)
    out, err = _Tail(), _Tail()
    readers = [threading.Thread(target=out.drain, args=(proc.stdout,), daemon=True),
               threading.Thread(target=err.drain, args=(proc.stderr,), daemon=True)]
    for reader in readers:
        reader.start()
    try:
        proc.wait(timeout=timeout)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except OSError:
            pass
        proc.wait()
        for reader in readers:
            reader.join(5)
        return _cap(out.text() + err.text()) + f"\n[stopped after {timeout} seconds]"
    for reader in readers:
        reader.join(5)
    text = out.text() + (("\n[stderr]\n" + err.text()) if err.text().strip() else "")
    return _cap(text.strip() or "(no output)") + f"\n[exit code {proc.returncode}]"


class _Tail:
    """What a command wrote, kept in bounded memory: the first and the last MAX_RUN_OUTPUT // 2 bytes, and how much was left out."""

    def __init__(self):
        self.head, self.tail, self.skipped = b"", b"", 0

    def drain(self, pipe):
        half = MAX_RUN_OUTPUT // 2
        while True:
            chunk = pipe.read1(65536) if hasattr(pipe, "read1") else pipe.read(65536)
            if not chunk:
                return
            if len(self.head) < half:
                take = chunk[:half - len(self.head)]
                self.head += take
                chunk = chunk[len(take):]
            self.tail += chunk
            if len(self.tail) > half:
                self.skipped += len(self.tail) - half
                self.tail = self.tail[-half:]

    def text(self):
        middle = f"\n[... {self.skipped} characters left out ...]\n" if self.skipped else ""
        return self.head.decode("utf-8", "replace") + middle + self.tail.decode("utf-8", "replace")


def _cap(text):
    if len(text) <= MAX_RUN_OUTPUT + 100:   # a note of what was left out may sit on top of the cap
        return text
    return text[:MAX_RUN_OUTPUT // 2] + f"\n[... {len(text) - MAX_RUN_OUTPUT} characters left out ...]\n" + text[-MAX_RUN_OUTPUT // 2:]


RUNNERS = {"list_files": list_files, "read_file": read_file, "search_files": search_files,
           "write_file": write_file, "edit_file": edit_file, "run_command": run_command}


def call(name, arguments, workspace):
    """(text, is_error) for one call. workspace: {path, write, run} from the widget (what the user turned on)."""
    if name not in TOOLS:
        return "Unknown tool: " + str(name)[:100], True
    workspace = workspace if isinstance(workspace, dict) else {}
    kind = TOOLS[name][0]
    if kind == "write" and workspace.get("write") is not True:
        return "Changing files is turned off for this chat (Settings › Tools).", True
    if kind == "run" and workspace.get("run") is not True:
        return "Running commands is turned off for this chat (Settings › Tools).", True
    try:
        root = _root(workspace.get("path"))
        return RUNNERS[name](root, arguments if isinstance(arguments, dict) else {}), False
    except ToolError as exc:
        return str(exc), True
    except OSError as exc:
        return f"{name} failed: {exc.strerror or exc}", True


if __name__ == "__main__" and sys.argv[1:] == ["search"]:
    # The search child of search_files: {root, args} on stdin, {text} or {error} on stdout.
    _job = json.load(sys.stdin)
    try:
        print(json.dumps({"text": _search(_job["root"], _job["args"])}))
    except (ToolError, OSError, re.error) as _exc:
        print(json.dumps({"error": str(_exc)}))
