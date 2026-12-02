"""Background tasks, direct mode: the tool loop, approvals, limits and the runner (task_direct.py, task_run.py)."""
import json

import pytest

from kdeaichat import task_approval, task_direct, task_run, task_store
from kdeaichat.schedule_direct import RunError

OPENAI = {"type": "openai-compat", "baseUrl": "http://x/v1", "headers": None}
ANTHROPIC = {"type": "anthropic", "baseUrl": "http://x/v1", "headers": None}


def openai_reply(text="", calls=()):
    message = {"role": "assistant", "content": text}
    if calls:
        message["tool_calls"] = [{"id": "c%d" % i, "type": "function", "function": {"name": n, "arguments": json.dumps(a)}}
                                 for i, (n, a) in enumerate(calls)]
    return {"choices": [{"message": message}]}


def anthropic_reply(text="", calls=()):
    blocks = ([{"type": "text", "text": text}] if text else []) + [
        {"type": "tool_use", "id": "u%d" % i, "name": n, "input": a} for i, (n, a) in enumerate(calls)]
    return {"content": blocks}


class FakeBridge:
    def __init__(self, names=("fetch_url", "write_file")):
        self.tools = [{"name": n, "description": n, "inputSchema": {"type": "object", "properties": {}}} for n in names]
        self.calls = []

    def call(self, name, args):
        self.calls.append((name, args))
        return "result of " + name, False


class Script:
    """A fake provider: answers from a list and records every request."""

    def __init__(self, *replies):
        self.replies = list(replies)
        self.seen = []

    def __call__(self, cfg, key, model, system, messages, max_tokens, timeout, opener, tools):
        self.seen.append({"messages": json.loads(json.dumps(messages)), "tools": tools, "timeout": timeout, "system": system})
        return self.replies.pop(0)


@pytest.fixture
def on(sched_env):
    task_store.write_config(True)
    return sched_env


def new_task(**over):
    task = task_store.create({"request": "Research it", "chatId": "s-1", "mode": "direct", "provider": "p", "model": "m", **over})
    return task_store.claim(task["id"])


def go(task, post, cfg=OPENAI, bridge=None, allowed=(), limits=None, **kw):
    limits = dict(task_store.read_config()["limits"], **(limits or {}))
    return task_direct.run(task, cfg=cfg, key="k", model="m", system="sys", max_tokens=100, bridge=bridge or FakeBridge(),
                           always_allowed=list(allowed), limits=limits, post=post, widget_running=lambda: True,
                           sleep=lambda s: None, **kw)


def test_answer_without_tools_is_done(on):
    task = new_task()
    out = go(task, Script(openai_reply("All done.")))
    assert out == {"status": "done", "text": "All done.", "reason": ""}
    assert task_store.get(task["id"])["calls"] == 1


def test_tool_definitions_for_both_providers():
    tools = [{"name": "fetch_url", "description": "d", "inputSchema": {"type": "string"}}]
    openai = task_direct.tool_definitions("openai-compat", tools)
    assert [t["function"]["name"] for t in openai] == ["task_note", "fetch_url"]
    assert openai[1]["function"]["parameters"] == {"type": "object", "properties": {}}
    anth = task_direct.tool_definitions("anthropic", tools)
    assert anth[0]["name"] == "task_note" and "input_schema" in anth[1]


def test_allowed_tool_runs_without_asking(on):
    task = new_task()
    post = Script(openai_reply("", [("fetch_url", {"url": "https://example.com"})]), openai_reply("Summary."))
    bridge = FakeBridge()
    out = go(task, post, bridge=bridge, allowed=["fetch_url"])
    assert out["status"] == "done" and bridge.calls == [("fetch_url", {"url": "https://example.com"})]
    second = post.seen[1]["messages"]
    assert second[1]["tool_calls"][0]["function"]["name"] == "fetch_url"
    assert second[2] == {"role": "tool", "tool_call_id": "c0", "content": "result of fetch_url"}
    assert task_approval.read_pending(task["id"]) is None
    assert post.seen[0]["tools"] and post.seen[0]["timeout"] <= 300


def test_a_tool_set_to_never_is_not_run_and_not_asked_for(on):
    task = new_task()
    post = Script(openai_reply("", [("fetch_url", {"url": "u"})]), openai_reply("Without it."))
    bridge = FakeBridge()
    out = go(task, post, bridge=bridge, allowed=["fetch_url"], denied=["fetch_url"])
    assert out["text"] == "Without it." and bridge.calls == []
    assert "turned off" in post.seen[1]["messages"][2]["content"]
    assert task_approval.read_pending(task["id"]) is None


def test_anthropic_round_trip(on):
    task = new_task()
    post = Script(anthropic_reply("Let me look.", [("fetch_url", {"url": "u"})]), anthropic_reply("Done here."))
    out = go(task, post, cfg=ANTHROPIC, allowed=["fetch_url"])
    assert out["text"] == "Done here."
    sent = post.seen[1]["messages"]
    assert sent[1]["content"][1]["type"] == "tool_use"
    assert sent[2]["content"][0] == {"type": "tool_result", "tool_use_id": "u0", "content": "result of fetch_url", "is_error": False}


def test_task_note_writes_the_notes_file(on):
    task = new_task()
    go(task, Script(openai_reply("", [("task_note", {"text": "found two fonts"})]), openai_reply("ok")))
    assert "found two fonts" in task_store.read_notes(task["id"])


def test_unknown_tool_is_an_error_result_not_a_crash(on):
    task = new_task()
    post = Script(openai_reply("", [("rm_rf", {})]), openai_reply("ok"))
    go(task, post)
    assert "Unknown tool" in post.seen[1]["messages"][2]["content"]


def answer_later(task, allow, post_calls=None):
    """A sleep that answers the waiting approval request (the widget's Allow / Deny)."""
    def sleeper(seconds):
        pending = task_approval.read_pending(task["id"])
        if pending:
            task_approval.answer(task["id"], pending["id"], allow)
    return sleeper


def test_other_tools_pause_for_approval_and_resume_on_allow(on):
    task = new_task()
    seen_states = []
    sleeper = answer_later(task, True)

    def watching_sleep(s):
        seen_states.append(task_store.get(task["id"])["state"])
        sleeper(s)
    post = Script(openai_reply("", [("write_file", {"path": "a"})]), openai_reply("Written."))
    bridge = FakeBridge()
    out = task_direct.run(task, cfg=OPENAI, key="k", model="m", system="s", max_tokens=1, bridge=bridge, always_allowed=["fetch_url"],
                          limits=task_store.read_config()["limits"], post=post, widget_running=lambda: True, sleep=watching_sleep)
    assert seen_states[0] == "needs_you" and out["status"] == "done"
    assert bridge.calls == [("write_file", {"path": "a"})]
    assert task_store.get(task["id"])["state"] == "running" and task_approval.read_pending(task["id"]) is None


def test_denied_tool_is_reported_to_the_model_and_not_run(on):
    task = new_task()
    post = Script(openai_reply("", [("write_file", {})]), openai_reply("Could not write."))
    bridge = FakeBridge()
    out = task_direct.run(
        task, cfg=OPENAI, key="k", model="m", system="s", max_tokens=1, bridge=bridge, always_allowed=[],
        limits=task_store.read_config()["limits"], post=post, widget_running=lambda: True, sleep=answer_later(task, False))
    assert out["status"] == "done" and bridge.calls == []
    assert "declined" in post.seen[1]["messages"][2]["content"]


def test_no_answer_stops_the_task_and_never_runs_the_tool(on):
    task = new_task()
    now = [0.0]

    def clock():
        return now[0]

    def sleep(s):
        now[0] += 600
    bridge = FakeBridge()
    out = task_direct.run(task, cfg=OPENAI, key="k", model="m", system="s", max_tokens=1, bridge=bridge, always_allowed=[],
                          limits=dict(task_store.read_config()["limits"], approvalMinutes=5), clock=clock, sleep=sleep,
                          post=Script(openai_reply("", [("write_file", {})])), widget_running=lambda: True)
    assert out["status"] == "stopped" and "nobody answered" in out["reason"] and bridge.calls == []


def test_notification_only_when_the_widget_is_not_running(on, monkeypatch):
    sent = []
    monkeypatch.setattr(task_direct.schedule_notify, "send", lambda *a, **k: sent.append(a) or True)
    for running in (True, False):
        task = new_task(request="job %s" % running)
        task_direct.run(task, cfg=OPENAI, key="k", model="m", system="s", max_tokens=1, bridge=FakeBridge(), always_allowed=[],
                        limits=task_store.read_config()["limits"], post=Script(openai_reply("", [("write_file", {})]), openai_reply("x")),
                        widget_running=lambda r=running: r, sleep=answer_later(task, False))
        task_store.update(task["id"], {"state": "done"})
    assert len(sent) == 1 and "write_file" in sent[0][1] and "{" not in sent[0][1]     # tool name only, never the arguments


def test_call_limit_time_limit_and_output_limit(on):
    task = new_task()
    loop = Script(*[openai_reply("", [("fetch_url", {})]) for _ in range(5)])
    out = go(task, loop, allowed=["fetch_url"], limits={"maxCalls": 3})
    assert out["status"] == "stopped" and "3 model calls" in out["reason"] and len(loop.seen) == 3
    task_store.update(task["id"], {"state": "stopped"})
    task = new_task(request="again")
    now = [0.0]
    out = task_direct.run(task, cfg=OPENAI, key="k", model="m", system="s", max_tokens=1, bridge=FakeBridge(), always_allowed=[],
                          limits=dict(task_store.read_config()["limits"], maxMinutes=1), clock=lambda: now.__setitem__(0, now[0] + 40) or now[0],
                          post=Script(openai_reply("", [("task_note", {"text": "n"})]), openai_reply("", [("task_note", {"text": "n"})]),
                                      openai_reply("never")), widget_running=lambda: True, sleep=lambda s: None)
    assert out["status"] == "stopped" and "time limit" in out["reason"]
    task_store.update(task["id"], {"state": "stopped"})
    task = new_task(request="chatty")
    out = go(task, Script(openai_reply("x" * 2000, [("task_note", {"text": "n"})])), limits={"maxOutputChars": 1000})
    assert out["status"] == "stopped" and "output limit" in out["reason"]


def test_stop_by_the_user_ends_the_loop_before_the_next_request(on):
    task = new_task()
    post = Script(openai_reply("", [("task_note", {"text": "n"})]))

    def stopping_post(*a):
        reply = post(*a)
        task_store.update(task["id"], {"state": "stopped"})
        return reply
    out = go(task, stopping_post)
    assert out["status"] == "stopped" and "Stopped by you" in out["reason"]


def test_bridge_config_from_the_widget_settings():
    config = {"toolServers": '{"fs": {"command": "x"}}', "webSearchProvider": "", "webFetchEnabled": True}
    assert task_direct.bridge_config(config) == {"servers": {"fs": {"command": "x"}},
                                                  "web": {"search": "none", "searxngUrl": "", "fetch": True}}
    assert task_direct.bridge_config({"toolServers": "{bad"})["servers"] == {}


# ---- the runner ----

def test_record_never_overwrites_a_stop(on):
    task = new_task()
    task_store.update(task["id"], {"state": "stopped", "statusText": "Stopped by you."})
    assert task_run.record(task["id"], {"status": "done", "text": "late"}) is None
    assert task_store.get(task["id"])["state"] == "stopped"


def test_run_records_done_and_delivers_and_starts_the_next(on, monkeypatch):
    first = new_task(request="first")
    second = task_store.create({"request": "second", "chatId": "s-1", "mode": "direct", "provider": "p", "model": "m"})
    monkeypatch.setattr(task_run.schedule_chat, "find_chat", lambda cid: {"appletId": "1", "directory": "/nope", "meta": {"value": cid}})
    monkeypatch.setattr(task_run.applet_config, "applet_settings", lambda aid: {})
    monkeypatch.setattr(task_run.schedule_chat, "load_projects", lambda d: [])
    started = []
    monkeypatch.setattr(task_run.task_control, "start_next", lambda: started.append(1) or [])
    delivered = []
    state = task_run.run(first["id"], deliver=delivered.append,
                         runners={"direct": lambda task, config, chat, project, limits: {"status": "done", "text": "The answer."}})
    assert state == "done" and started == [1]
    done = task_store.get(first["id"])
    assert done["result"] == "The answer." and done["endedAt"] > 0 and delivered[0]["id"] == first["id"]
    assert task_store.get(second["id"])["state"] == "queued"


@pytest.mark.parametrize("error,words", [(RunError("no key"), "no key"), (ValueError("boom with sk-secret"), "ValueError")])
def test_run_failures_become_a_failed_task_without_secrets(on, monkeypatch, error, words):
    task = new_task()
    monkeypatch.setattr(task_run.schedule_chat, "find_chat", lambda cid: {"appletId": "1", "directory": "/nope", "meta": {"value": cid}})
    monkeypatch.setattr(task_run.applet_config, "applet_settings", lambda aid: {})
    monkeypatch.setattr(task_run.schedule_chat, "load_projects", lambda d: [])
    monkeypatch.setattr(task_run.task_control, "start_next", lambda: [])

    def boom(*a):
        raise error
    assert task_run.run(task["id"], runners={"direct": boom}) == "failed"
    got = task_store.get(task["id"])
    assert words in got["error"] and "sk-secret" not in got["error"]


def test_missing_chat_and_unsupported_mode_fail_kindly(on, monkeypatch):
    monkeypatch.setattr(task_run.task_control, "start_next", lambda: [])
    task = new_task()
    monkeypatch.setattr(task_run.schedule_chat, "find_chat", lambda cid: None)
    assert task_run.run(task["id"]) == "failed" and "no longer exists" in task_store.get(task["id"])["error"]
    task = new_task(mode="pi", request="pi job")
    monkeypatch.setattr(task_run.schedule_chat, "find_chat", lambda cid: {"appletId": "1", "directory": "/n", "meta": {"value": cid}})
    monkeypatch.setattr(task_run.applet_config, "applet_settings", lambda aid: {})
    monkeypatch.setattr(task_run.schedule_chat, "load_projects", lambda d: [])
    assert task_run.run(task["id"], runners={"direct": lambda *a: {}}) == "failed" and "can't run yet" in task_store.get(task["id"])["error"]


def test_always_allowed_list_is_read_safely():
    assert task_run.always_allowed({"toolsAlwaysAllowed": '["a", 3, "b"]'}) == ["a", "b"]
    assert task_run.always_allowed({"toolsAlwaysAllowed": "nope"}) == []
    assert task_run.always_allowed({}) == []


def test_a_task_that_is_not_running_is_left_alone(on):
    task = task_store.create({"request": "q", "chatId": "s-1", "mode": "direct"})
    assert task_run.run(task["id"]) == "queued"
