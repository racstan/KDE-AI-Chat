"""Stress: Settings -> Connection, the pure provider logic behind the provider list (ProviderService.js, Security.js) in node:
hostile provider JSON, URL checks, local-address rules, duplicate ids."""
import json
import os
import subprocess

import pytest

UI = os.path.join(os.path.dirname(__file__), "..", "org.kde.plasma.kdeaichat", "contents", "ui")


def node(path, snippet):
    with open(os.path.join(UI, path), encoding="utf-8") as f:
        source = f.read().replace(".pragma library", "")
    result = subprocess.run(["node", "-e", source + "\n" + snippet], capture_output=True, text=True, timeout=60)
    assert result.returncode == 0, result.stderr
    return json.loads(result.stdout)


def service(snippet):
    return node("ProviderService.js", snippet)


HOSTILE_URLS = ["", " ", "localhost", "localhost:8080", "ftp://x", "javascript:alert(1)", "file:///etc/passwd", "http://", "https://", "http:///x", "http://user:pw@host/", "http://host@evil/",
                "http://ho st/", "http://host/\u0000", "http://host/\n", "http://<x>/", "http://\"x\"/", "http://x'y/", "http://`x`/", "HTTP://UPPER.example", "http://[::1]:8080/v1",
                "http://127.0.0.1:1/v1", "https://api.openai.com/v1", "http://localhost", "http://localhost/", "http://localhost:1", "http://127.0.0.1", "http://[::1]", "http://[::1", "http://LOCALHOST:1/",
                "http://localhost.evil.com/", "http://127.0.0.1.evil.com/", "http://127.1/", "http://0.0.0.0:1/", "http://evil.localhost/", "http://localhost@evil.com/", "http://localhost:80@evil.com/",
                "http://a" * 3, "http://" + "a" * 20000, "http://‮evil.com/", "http:\\\\host", "http://host/%00", "  http://host/  "]


def test_url_checks_never_throw_and_agree_on_basics():
    out = service("var urls = %s; console.log(JSON.stringify(urls.map(function(u){ return [isHttpUrlAllowed(u), isPlainHttpRemote(u)]; })));" % json.dumps(HOSTILE_URLS))
    table = dict(zip(HOSTILE_URLS, out))
    for u in ("", " ", "localhost", "ftp://x", "javascript:alert(1)", "file:///etc/passwd", "http://", "https://", "http:///x", "http://user:pw@host/", "http://host@evil/",
              "http://ho st/", "http://host/\u0000", "http://<x>/", "http://\"x\"/", "http://x'y/", "http://`x`/", "http://localhost@evil.com/", "http://localhost:80@evil.com/"):
        assert table[u][0] is False, "accepted " + repr(u)
    for u in ("http://127.0.0.1:1/v1", "http://[::1]:8080/v1", "http://localhost", "http://localhost/", "http://LOCALHOST:1/", "http://127.0.0.1", "http://[::1]"):
        assert table[u][0] is True and table[u][1] is False, "a local address must be allowed and not 'remote': " + u
    for u in ("http://localhost.evil.com/", "http://127.0.0.1.evil.com/", "http://0.0.0.0:1/", "http://127.1/"):
        assert table[u][1] is True, "must count as a remote plain-http address: " + u


@pytest.mark.xfail(reason="BUG: a base URL without a trailing slash or port (http://localhost, http://127.0.0.1, http://[::1]) is not treated as local by getProviderConfig (regex needs [:/] after the host), so a key is demanded for a local server, while isPlainHttpRemote treats it as local", strict=True)
def test_local_address_without_slash_is_local_for_empty_key_rule():
    out = service("""
      var r = {};
      ["http://localhost", "http://127.0.0.1", "http://[::1]"].forEach(function(u) {
        r[u] = getProviderConfig("mine", {providersJson: JSON.stringify([{id: "mine", name: "m", type: "openai-compat", baseUrl: u, model: "x"}])}).allowEmptyKey;
      });
      console.log(JSON.stringify(r));""")
    assert all(out.values()), out


def test_local_check_is_not_fooled_by_lookalike_hosts():
    out = service("""
      var r = {};
      ["http://localhost.evil.com/v1", "http://127.0.0.1.evil.com/v1", "http://localhost@evil.com/", "http://evil.com/localhost:1/", "http://evil.com/?x=http://localhost/"].forEach(function(u) {
        r[u] = getProviderConfig("mine", {providersJson: JSON.stringify([{id: "mine", name: "m", type: "openai-compat", baseUrl: u, model: "x"}])}).allowEmptyKey;
      });
      console.log(JSON.stringify(r));""")
    assert not any(out.values()), out


@pytest.mark.parametrize("raw", ["", "{bad", "null", "5", "\"x\"", "{}", "[null]", "[5]", "[[]]", "[{}]", "[{\"id\":null}]", "[{\"id\":\"\"}]", "[{\"id\":0}]", "[{\"id\":5}]", "[{\"id\":{}}]",
                                 "[{\"id\":\"a\",\"name\":{}}]", "[{\"id\":\"a\",\"baseUrl\":5,\"model\":[]}]", "[{\"id\":\"a\",\"headers\":5}]", "[{\"id\":\"a\",\"type\":\"image\"}]",
                                 "[{\"id\":\"a\",\"type\":\"image\",\"service\":\"__proto__\"}]", "[{\"id\":\"a\",\"type\":\"image\",\"service\":\"constructor\"}]",
                                 "[{\"id\":\"__proto__\"}]", "[{\"id\":\"constructor\"}]", "[{\"id\":\"toString\"}]"])
def test_parse_and_lookup_never_throw_on_hostile_provider_json(raw):
    out = service("""
      var c = {providersJson: %s};
      var list = parseProviders(c);
      var ids = list.map(function(p){return p.id;});
      var cfgs = ids.concat(["x", "__proto__", "constructor", ""]).map(function(i){ return getProviderConfig(i, c); });
      getProviderDisplayName("a", c); getSupportedProviders(c); imageProviders(c); defaultImageProvider(c);
      serializeProviders(list);
      console.log(JSON.stringify(list.length));""" % json.dumps(raw))
    assert isinstance(out, int)


@pytest.mark.xfail(reason="BUG: two saved providers with the same id are both kept by parseProviders: getProviderConfig uses the last (url) while getProviderDisplayName uses the first (name), and the id appears twice in the picker", strict=True)
def test_duplicate_ids_in_saved_json():
    out = service("""
      var c = {providersJson: JSON.stringify([{id: "a", name: "first", baseUrl: "http://one/v1", model: "m"}, {id: "a", name: "second", baseUrl: "http://two/v1", model: "m"}])};
      console.log(JSON.stringify({n: parseProviders(c).length, url: getProviderConfig("a", c).baseUrl, name: getProviderDisplayName("a", c), ids: getSupportedProviders(c)}));""")
    assert out["n"] == 1, "two providers with the same id are both kept (%r): the list shows two rows but only the last one is ever used" % out


def test_new_provider_ids_are_unique_even_after_many_adds():
    out = service("""
      var list = [];
      for (var i = 0; i < 300; i++) list.push({id: newProviderId(list, i % 3 === 0 ? "custom" : (i % 3 === 1 ? "openai" : "__proto__"))});
      var seen = {}; var dup = 0;
      list.forEach(function(p){ if (seen[p.id]) dup++; seen[p.id] = true; });
      console.log(JSON.stringify({dup: dup, first: list[0].id}));""")
    assert out["dup"] == 0


def test_serialize_keeps_headers_in_the_config_text():
    """Headers can carry an Authorization value; they would be saved in plain text in the applet config."""
    out = service("""
      console.log(JSON.stringify(serializeProviders([{id: "a", name: "n", baseUrl: "http://x/v1", model: "m", headers: {"Authorization": "Bearer SECRET-TOKEN"}}])));""")
    if "SECRET-TOKEN" in out:
        pytest.xfail("BUG (design): provider 'headers' (e.g. Authorization) are saved as plain text in providersJson in the applet config; only the API key goes to KWallet")


def test_serialize_round_trip_is_stable_and_cleans_text():
    out = service("""
      var raw = [{id: "a", name: "  N  ", baseUrl: "  http://x/v1  ", model: "  m \\n", variant: "  v "}, {id: "b"}, null, 5];
      var once = serializeProviders(raw);
      var twice = serializeProviders(JSON.parse(once));
      console.log(JSON.stringify({once: once, same: once === twice}));""")
    assert out["same"]
    data = json.loads(out["once"])
    assert data[0]["baseUrl"] == "http://x/v1" and data[0]["model"] == "m"


def test_huge_provider_values_do_not_hang():
    out = service("""
      var big = "x".repeat(2000000);
      var list = [];
      for (var i = 0; i < 200; i++) list.push({id: "p" + i, name: big.substring(0, 1000), baseUrl: "http://x/v1", model: "m"});
      var s = serializeProviders(list);
      console.log(JSON.stringify(parseProviders({providersJson: s}).length));""")
    assert out == 200
