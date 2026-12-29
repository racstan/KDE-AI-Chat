"""Background tasks, OpenCode and Pi: own sessions, the folder, retry-continue and the approval path (task_agents.py)."""
import os

import pytest

from kdeaichat import schedule_opencode, schedule_opencode_v2, schedule_pi, task_agents, task_approval, task_store


@pytest.fixture
def on(sched_env):
    task_store.write_config(True)
    return sched_env


def new_task(mode="opencode", **over):
    task = task_store.create({"request": "Fix the failing test", "chatId": "s-1", "mode": mode, "provider": "", "model": "", **over})
    return task_store.claim(task["id"])


LIMITS = {"maxMinutes": 30, "approvalMinutes": 30}
CONFIG = {"openCodeUrl": "http://127.0.0.1:4096/v1"}
CHAT = {"value": "s-1", "text": "A chat"}


def answer_with(task, allow):
    def sleeper(seconds):
        pending = task_approval.read_pending(task["id"])
        if pending:
            task_approval.answer(task["id"], pending["id"], allow)
    return sleeper


def approver(task, allow=None, now=None):
    clock = (lambda: now[0]) if now else __import__("time").time
    sleep = (lambda s: now.__setitem__(0, now[0] + 4000)) if now else (answer_with(task, allow))
    return task_agents.Approver(task, LIMITS, widget_running=lambda: True, sleep=sleep, clock=clock)


def test_workspace_prefers_the_project_folder_else_a_scratch_folder(on, tmp_path):
    task = new_task()
    assert task_agents.workspace(dict(task, projectDir=str(tmp_path)), CONFIG, CHAT, None) == str(tmp_path)
    scratch = task_agents.workspace(task, CONFIG, CHAT, None)
    assert scratch == os.path.join(task_store.task_dir(task["id"]), "work") and os.path.isdir(scratch)
    project = {"folder": str(tmp_path)}
    assert task_agents.workspace(task, CONFIG, CHAT, project) == str(tmp_path)
    assert task_agents.workspace(task, CONFIG, CHAT, {"folder": "/no/such/dir"}).endswith("/work")


def test_prompt_has_notes_and_says_when_continuing(on):
    task = new_task()
    assert task_agents.prompt_text(task) == "Task: Fix the failing test"
    task_store.write_notes(task["id"], "tried A, failed")
    text = task_agents.prompt_text(dict(task, sessionId="ses_1"))
    assert text.startswith("Continue the task") and "tried A, failed" in text and text.endswith("Task: Fix the failing test")


def test_opencode_task_uses_its_own_session_and_keeps_its_id(on, monkeypatch):
    task = new_task()
    seen = {}

    def fake_run(config, session, directory, body, timeout, decide=None, on_session=None):
        seen.update(session=session, directory=directory, timeout=timeout, body=body)
        on_session("ses_new")
        return {"content": "Fixed it.", "notes": [], "sessionId": "ses_new"}
    monkeypatch.setattr(schedule_opencode, "run", fake_run)
    out = task_agents.run_opencode(task, CONFIG, CHAT, None, LIMITS)
    assert out == {"status": "done", "text": "Fixed it."}
    assert seen["session"]["openCodeSessionId"] == "" and seen["timeout"] == 1800
    assert seen["directory"].endswith("/work")
    assert task_store.get(task["id"])["sessionId"] == "ses_new"
    # a retry continues the stored session
    task_store.update(task["id"], {"state": "running"})
    again = dict(task_store.get(task["id"]))
    task_agents.run_opencode(again, CONFIG, CHAT, None, LIMITS)
    assert seen["session"]["openCodeSessionId"] == "ses_new" and "Continue the task" in seen["body"]["parts"][0]["text"]


def test_a_permission_request_waits_for_the_users_answer(on, monkeypatch):
    task = new_task()
    asked = []

    def fake_run(config, session, directory, body, timeout, decide=None, on_session=None):
        states = [task_store.get(task["id"])["state"]]
        asked.append(decide("permission", "bash"))
        states.append(task_store.get(task["id"])["state"])
        asked.append(states)
        return {"content": "ok", "notes": []}
    monkeypatch.setattr(schedule_opencode, "run", fake_run)
    out = task_agents.run_opencode(task, CONFIG, CHAT, None, LIMITS, approver=approver(task, True))
    assert asked[0] is True and asked[1] == ["running", "running"] and out["status"] == "done"
    task = new_task(request="again")
    asked.clear()
    task_agents.run_opencode(task, CONFIG, CHAT, None, LIMITS, approver=approver(task, False))
    assert asked[0] is False


def test_an_unanswered_request_stops_the_task(on, monkeypatch):
    task = new_task()
    now = [0.0]

    def fake_run(config, session, directory, body, timeout, decide=None, on_session=None):
        assert decide("permission", "bash") is False
        return {"content": "Went on without it.", "notes": []}
    monkeypatch.setattr(schedule_opencode, "run", fake_run)
    out = task_agents.run_opencode(task, CONFIG, CHAT, None, LIMITS, approver=approver(task, now=now))
    assert out["status"] == "stopped" and "nobody answered" in out["reason"] and "Went on" in out["text"]


def test_pi_task_has_its_own_session_name_and_confirm_goes_to_the_user(on, monkeypatch):
    task = new_task("pi")
    seen = {}

    def fake_run(chat_id, body, timeout, decide=None):
        seen.update(chat_id=chat_id, body=body)
        seen["allowed"] = decide("confirm", "Delete file?")
        return {"content": "Done.", "notes": ["Pi asked"]}
    monkeypatch.setattr(schedule_pi, "run", fake_run)
    out = task_agents.run_pi(task, CONFIG, CHAT, None, LIMITS, approver=approver(task, True))
    assert seen["chat_id"].startswith("task-" + task["id"]) and seen["allowed"] is True
    assert out["status"] == "done" and "_Pi asked_" in out["text"]
    assert task_store.get(task["id"])["sessionId"] == seen["chat_id"]
    task_store.update(task["id"], {"state": "running"})
    first = seen["chat_id"]
    task_agents.run_pi(dict(task_store.get(task["id"])), CONFIG, CHAT, None, LIMITS, approver=approver(task, True))
    assert seen["chat_id"] == first                 # retry continues the same Pi session


# ---- the scheduled runners' own answer paths ----

def test_opencode_v1_permission_reply_follows_decide(monkeypatch):
    sent = []
    monkeypatch.setattr(schedule_opencode, "_request", lambda method, url, body=None, timeout=15: sent.append(body))
    event = {"type": "permission.asked", "properties": {"sessionID": "s", "id": "p1", "permission": "bash"}}
    notes = []
    schedule_opencode._answer("http://x", "", event, "s", notes, lambda k, l: True)
    schedule_opencode._answer("http://x", "", event, "s", notes, lambda k, l: False)
    schedule_opencode._answer("http://x", "", event, "s", notes, None)
    assert sent == [{"reply": "once"}, {"reply": "reject"}, {"reply": "reject"}]
    assert "it was refused." in notes[0] and "no one was there" in notes[1]


def test_opencode_v2_permission_reply_follows_decide(monkeypatch):
    sent = []
    monkeypatch.setattr(schedule_opencode_v2, "_call", lambda base, pw, method, path, directory="", body=None, timeout=15: sent.append(body))
    event = {"type": "permission.asked", "data": {"sessionID": "s", "id": "p1", "action": "edit"}}
    schedule_opencode_v2._on_event("http://x", "", "", "s", event, [], {}, lambda k, l: True)
    schedule_opencode_v2._on_event("http://x", "", "", "s", event, [], {}, None)
    assert sent == [{"decision": "once"}, {"decision": "reject"}]


def test_a_question_from_opencode_2_never_blocks_when_nobody_can_answer(monkeypatch):
    calls, notes = [], []
    monkeypatch.setattr(schedule_opencode_v2, "_call", lambda base, password, method, path, *rest, **more: calls.append((method, path, rest[1] if len(rest) > 1 else None)))
    form = {"type": "form.created", "data": {"form": {"id": "frm_1", "sessionID": "s", "fields": []}}}
    schedule_opencode_v2._on_event("http://x", "", "", "s", form, notes, {}, None)
    schedule_opencode_v2._on_event("http://x", "", "", "another", form, notes, {}, None)
    assert calls == [("DELETE", "/api/session/s/form/frm_1", None)] and len(notes) == 1 and "dismissed" in notes[0]
    form["data"]["form"]["fields"] = [{"key": "q0", "type": "string", "options": [{"value": "a", "label": "A"}], "custom": True},
                                      {"key": "q1", "type": "multiselect", "options": [], "custom": True}]
    schedule_opencode_v2._on_event("http://x", "", "", "s", form, notes, {}, None)
    said = schedule_opencode_v2.NOBODY   # dismissing would end the whole run
    assert calls[1] == ("POST", "/api/session/s/form/frm_1/reply", {"answer": {"q0": said, "q1": [said]}}) and "go on" in notes[1]
    form["data"]["form"]["fields"].append({"key": "ok", "type": "boolean"})
    schedule_opencode_v2._on_event("http://x", "", "", "s", form, notes, {}, None)
    assert calls[2][0] == "DELETE"


def test_an_opencode_2_run_waits_for_its_subagents():
    ended = {}

    def ev(who, kind, **data):
        schedule_opencode_v2._on_event("http://x", "", "", "root", {"type": kind, "data": {"sessionID": who, **data}}, [], ended, None)
        return bool(ended.get("done"))

    ev("kid", "session.created", parentID="root")
    assert not ev("root", "session.execution.succeeded")
    ev("kid", "session.execution.succeeded")
    ev("root", "session.inbox.enqueued", inboxID="i", item={"type": "synthetic"})
    assert not ev("root", "session.execution.succeeded")
    ev("root", "session.inbox.delivered", inboxID="i")
    assert ev("root", "session.execution.succeeded")
