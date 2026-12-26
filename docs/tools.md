# Tools in direct chats

In a **direct** chat the AI can use tools: tools from your own **MCP servers**, a **web search**, and **reading a web page**. You set them up in **Settings → Tools**; reading web pages is switched on in **Settings → Features**. OpenCode and Pi chats have their own tools and don't use these.

**Tool calls wait for you** unless you always allow the tool. Reading files in a chat's folder and starting [sub-agents](#sub-agents), once you turn those features on, don't ask each time. For the rest, the chat shows what the AI wants to run and with which input, with three buttons:

- **Allow** runs it this once;
- **Always allow** runs it now and from then on without asking (for that one tool, in every chat);
- **Reject** tells the AI it may not.

Settings → Tools lists the tools you always allow; **Ask again for all tools** clears the list. Scheduled runs never get tools.

## MCP servers

[MCP](https://modelcontextprotocol.io/) servers are small programs that give an AI tools (files, calendars, databases, ...). Paste them in the common `mcpServers` format, the same one Claude Desktop, VS Code and others use:

```json
{
  "mcpServers": {
    "files": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-filesystem", "/home/me/Documents"]
    },
    "remote-example": {
      "url": "https://mcp.example.com/mcp",
      "headers": {"Authorization": "Bearer ..."}
    }
  }
}
```

- A server with `command` runs on your computer (`args`, `env` and `cwd` are optional). It starts when a direct chat first needs the tool list and stops after ten minutes without use.
- A server with `url` is a remote one (Streamable HTTP).
- **Check servers** starts them and lists their tools, or says what went wrong.

The AI sees each tool as `<server>__<tool>`, for example `files__read_file`.

**Headers are stored in the widget's settings file**, not in KWallet. Use a remote server's token only if you are fine with that file holding it.

## Web search

Choose where searches go:

| Search | What you need |
| :--- | :--- |
| **SearXNG** | The address of a SearXNG server (your own, or one you trust) with the JSON format turned on. |
| **Brave Search** | A Brave Search API key. |
| **Tavily** | A Tavily API key. |

Keys are kept in KWallet, in the **KDEAIChat-tools** folder. The widget itself never reads them back; only the tool process does, when a search runs.

## Reading a web page

Turn on **Read web pages** in **Settings → Features**; it is off until you do, and each page still asks you first.

`fetch_url` downloads one page and gives the AI its readable text (at most about 50,000 characters). It only connects to public addresses: links to your computer or your home network, or redirects that lead there, are refused.

## Clickable answers

Two small tools are offered in direct chats next to the question tool (Settings → Features → Clickable answers, off by default; off means they are not offered and nothing new shows):

- **suggest_replies** shows 2 to 5 short replies as buttons under the AI's reply. A click sends that text as your next message. The buttons only work while no request is running and the reply is still the last message.
- **show_cards** shows up to 8 results as cards (title, the address's host, a short snippet). A click opens the address in your browser, for `http` and `https` addresses only; nothing is loaded from the web by itself, and all text is shown as plain text.

Neither tool waits for you or asks for permission: the AI gets its result at once and ends its reply. What was shown is saved with the reply, so it is still there when you reopen the chat. OpenCode, Pi and AG-UI chats are not affected.

## Sub-agents

A sub-agent (beta) is a helper the AI hands one job to, for example "compare these three fonts". It works on its own and only its answer comes back to the chat. The AI can start several at once. Turn on **Sub-agents** in **Settings → Features**; it is off until you do, and the switch is your permission: starting a sub-agent doesn't ask you each time. Sub-agents can send many requests to your AI provider.

A sub-agent:

- sees only the task the AI wrote for it, not your chat, your memories or your instructions;
- uses the same provider and model as the reply;
- may use only the tools that already run without asking: tools you always allow and, in a chat with a folder, the file reading tools. It can't ask you anything, show cards, load skills or start other sub-agents. Tools set to ask or never stay out of reach.

Limits: 3 work at once (more wait their turn), 6 for one reply, 12 steps each, and an answer of at most 20,000 characters.

Each sub-agent is a card on the reply that shows its title and current step. **Stop** ends them all. Their requests are counted in **Settings → Spending** when that is on.

Sub-agents differ from [background tasks](tasks.md): a sub-agent is part of the reply you are waiting for and ends with it. A background task keeps running after you close the chat and reports back later.

## How it works

The tools run in a small helper process on your computer (`tool_bridge_server.py`). It listens only on `127.0.0.1`, answers only the widget (a random token, stored in a file only you can read), and exits after ten minutes without use. Its log is `~/.local/share/kdeaichat/tool-bridge.log`.
