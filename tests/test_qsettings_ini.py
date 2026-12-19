"""kdeaichat/qsettings_ini.py: write_values keeps the file's other keys and writes each key once."""
from kdeaichat import qsettings_ini


def _write(tmp_path, text):
    path = tmp_path / "chat.ini"
    path.write_text(text, encoding="utf-8")
    return str(path)


def test_a_file_with_a_general_header_gets_each_key_once(tmp_path):
    path = _write(tmp_path, "[General]\nmessages=old\ntitle=T\n\n[Other]\nx=1\n")
    qsettings_ini.write_values(path, {"messages": "new", "extra": "1"})
    text = open(path, encoding="utf-8").read()
    assert text.count("messages=") == 1
    assert text.count("extra=") == 1
    assert text.startswith("[General]\n")
    assert qsettings_ini.read_values(path) == {"messages": "new", "title": "T", "extra": "1"}
    assert "[Other]\nx=1" in text


def test_a_file_with_only_a_general_header_gets_each_key_once(tmp_path):
    path = _write(tmp_path, "[General]\nmessages=old\n")
    qsettings_ini.write_values(path, {"messages": "new", "n": "2"})
    text = open(path, encoding="utf-8").read()
    assert text == "[General]\nmessages=new\nn=2\n"


def test_a_file_without_a_general_section_still_gets_the_keys(tmp_path):
    path = _write(tmp_path, "[Other]\nx=1\n")
    qsettings_ini.write_values(path, {"a": "1"})
    assert qsettings_ini.read_values(path) == {"a": "1"}
    assert "[Other]\nx=1" in open(path, encoding="utf-8").read()


def test_keys_before_any_header_are_updated_in_place(tmp_path):
    path = _write(tmp_path, "a=old\n[Other]\nx=1\n")
    qsettings_ini.write_values(path, {"a": "new"})
    text = open(path, encoding="utf-8").read()
    assert text.count("a=") == 1
    assert qsettings_ini.read_values(path) == {"a": "new"}


def test_a_new_file_is_written(tmp_path):
    path = str(tmp_path / "new.ini")
    qsettings_ini.write_values(path, {"k": "v"})
    assert open(path, encoding="utf-8").read() == "[General]\nk=v\n"
