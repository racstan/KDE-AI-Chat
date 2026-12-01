"""Background tasks: the summary in the chat, the notification and the incognito guard (task_deliver.py)."""
import pytest

from kdeaichat import task_deliver, task_store


@pytest.fixture
def on(sched_env):
    task_store.write_config(True)
    return sched_env


def finished(state="done", **over):
    task = task_store.create({"request": "Research fonts", "chatId": "s-1", "mode": "direct", "provider": "p", "model": "m"})
    task_store.update(task["id"], dict({"state": state, "result": "Use Iosevka. SECRET-ANSWER"}, **over))
    return task_store.get(task["id"])


def test_done_goes_into_the_chat_and_the_widget_notifies(on, chat_env, monkeypatch):
    chat_env.add_chat("s-1")
    chat_env.config(notifyOnScheduled=True)
    monkeypatch.setenv("KDEAICHAT_WIDGET_RUNNING", "1")
    task = finished()
    assert task_deliver.deliver(task) == {"chat": True, "notified": "widget"}
    (message,) = chat_env.messages("s-1")
    assert message["role"] == "assistant" and "Task finished: Research fonts" in message["content"]
    assert "Use Iosevka" in message["content"] and message["scheduleRunId"].startswith(task["id"])
    entry = chat_env.inbox_entry(chat_env.inbox()[0])
    assert entry["notify"] is True and entry["notified"] is False and entry["noPreview"] is True
    assert on.recorded("fake-notify-send") == []


def test_without_the_widget_the_job_notifies_with_the_title_only(on, chat_env, monkeypatch):
    chat_env.add_chat("s-1")
    chat_env.config(notifyOnScheduled=True)
    result = task_deliver.deliver(finished())
    assert result == {"chat": True, "notified": "job"}
    (call,) = on.recorded("fake-notify-send")
    text = " ".join(call)
    assert "Research fonts is ready" in text and "SECRET-ANSWER" not in text and "Iosevka" not in text


def test_failed_and_stopped_tasks_say_so_and_the_job_notifies(on, chat_env, monkeypatch):
    chat_env.add_chat("s-1")
    chat_env.config(notifyOnScheduled=True)
    monkeypatch.setenv("KDEAICHAT_WIDGET_RUNNING", "1")      # even with the widget up: a failure is not "ready"
    failed = finished("failed", error="no key", result="")
    assert task_deliver.deliver(failed)["notified"] == "job"
    stopped = finished("stopped", statusText="Stopped: the time limit of 30 minutes was reached.")
    assert task_deliver.deliver(stopped)["notified"] == "job"
    first, second = chat_env.messages("s-1")
    assert "Task failed" in first["content"] and "no key" in first["content"]
    assert "Task stopped" in second["content"] and "time limit" in second["content"]


def test_long_answers_are_shortened(on):
    text = task_deliver.message_text(finished(result="x" * 5000))
    assert "x" * 4000 in text and "x" * 4001 not in text and "shortened" in text


def test_a_deleted_chat_still_gets_a_notification_but_no_message(on, chat_env):
    result = task_deliver.deliver(finished())
    assert result == {"chat": False, "notified": "job"}


def test_notifications_can_be_turned_off(on, chat_env):
    chat_env.add_chat("s-1")
    chat_env.config(notifyOnScheduled=False)
    result = task_deliver.deliver(finished())
    assert result["chat"] is True and result["notified"] == "none" and on.recorded("fake-notify-send") == []


def test_incognito_is_never_delivered(on, chat_env):
    chat_env.add_chat("s-incognito-1")
    task = dict(finished(), chatId="s-incognito-1")        # cannot be created that way (task_store), but be safe
    assert task_deliver.deliver(task) == {"chat": False, "notified": "none"}
    assert chat_env.messages("s-incognito-1") == [] and on.recorded("fake-notify-send") == []
