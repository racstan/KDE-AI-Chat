# Modes

KDE AI Chat can send your messages in three built-in ways (Direct, OpenCode and Pi), and in two more if you turn them on in Settings → Features: ACP agents and AG-UI agents (both beta). You choose the way for **new chats** in **Settings → Connection**, under **Send messages**.

| Mode | What it is | Good for |
| :--- | :--- | :--- |
| **Directly to a provider** (Direct) | The widget talks to an AI service, or to a model on your computer such as Ollama. | Everyday chat. The usual choice. |
| **Through OpenCode** | [OpenCode](https://opencode.ai/), a separate coding agent, does the work. It can read and change files in the chat's folder. It has to be installed. | Coding help. |
| **Through Pi** | Like OpenCode, but with the Pi coding agent, which also has to be installed. | Coding help. |
| **Through an ACP agent** (optional, beta) | Another coding agent installed on this computer that speaks the [Agent Client Protocol](https://agentclientprotocol.com/), such as Gemini CLI, Goose or Codex. The widget starts it in the chat's folder. Off until you turn it on in Settings → Features. | Coding agents that have no mode of their own here. |
| **Through an AG-UI agent** (optional, beta) | An agent that already runs as a web service and speaks the [AG-UI](https://docs.ag-ui.com/) protocol. You give its web address. Off until you turn it on in Settings → Features. | An agent you or your team built or host. |

**Which one for OpenCode or Pi?** Their own modes, *Through OpenCode* and *Through Pi*. These are built in: the widget talks to OpenCode's server and to Pi directly, not through ACP or AG-UI, and they offer more (agents, models, session history). ACP is for the other coding agents; AG-UI is for agents that run as a web service.

## A chat keeps its mode

**A chat can't change mode.** A chat started in Direct mode stays Direct. A chat started in OpenCode stays OpenCode. A chat started in Pi stays Pi, and an AG-UI chat stays AG-UI. This holds for every chat, including one that is still writing a reply.

Changing the mode in Settings (or with the `/mode` command) only affects **new chats**. Your open chat does not move.

If the mode in Settings is different from the open chat's mode, the chat shows a notice: "The mode is now ... This chat stays in ... mode, because a chat can't change mode. Start a new chat to use ...". The notice has a **New chat** button.

To use another mode, start a new chat. Chat info shows the mode of the open chat, marked "set when the chat was started".

![The notice when Settings uses another mode than the open chat](media/chat-mode-notice-light.png)
*The notice when Settings uses another mode than the open chat.*

## Direct mode

You set up providers in [Providers](providers.md). The widget sends your messages and the earlier messages of the chat to the provider you chose. Direct chats can also:

- let the AI **ask you a question** in the chat and wait for your answer (switch this off in Settings → Chat → **Let the AI ask me questions**);
- use **tools**: your MCP servers, a web search and reading web pages, each call only after you allow it (see [Tools](tools.md));
- show pictures that models send back, and make pictures with `/image` (see [Pictures](pictures.md)).

![The AI asks a question in the chat](media/chat-ask-light.png)
*The AI asks a question in the chat.*

## OpenCode mode

1. Install OpenCode (see [opencode.ai](https://opencode.ai/); for example `curl -fsSL https://opencode.ai/install | bash`) and choose **Through OpenCode** in Settings → Connection.
2. Set the **Server address** (keep the suggested one unless you started OpenCode on another port). Press **Start** to run it in the background, or **Check** to see whether it answers. **Stop** only stops a server that this widget started.
3. Choose the **Provider**, **Model** and **Variant** for new OpenCode chats. The list comes from OpenCode itself, which keeps its own keys.

**OpenCode v1 is deprecated:** it still works, but support for it will be removed in a later version, so please [update to v2](https://opencode.ai/docs/migrate-v1).

**OpenCode v1 and v2 both work for now, also side by side.** The OpenCode section of Settings → Connection starts with **Version**: Automatic (the default) finds out which one answers at the address and shows it (“Automatic (v2 found)”). If you have both installed, choose v1 or v2: **Start** then starts that version (the widget looks through every installed `opencode`), and a chosen version wins over what the widget finds (v1 never gets the password). Each running OpenCode needs its own address: if the other version already runs there, the page says so and suggests another port. With OpenCode stopped and a local address, the page starts it by itself to show the providers and models. OpenCode 2 asks for a password: when the widget starts the server itself it makes one and keeps it in KDE Wallet for you (without KDE Wallet: in a private file, see [privacy](privacy.md)); for a server you started yourself with `OPENCODE_PASSWORD=... opencode serve`, type that password in **Server password** (also kept in KDE Wallet, never in a file). A reply that is a web page, not OpenCode's own answer, is reported as such instead of being treated as a working server. With OpenCode 2, questions the agent asks are not shown yet (permission requests are), and the chat's system text goes in front of each message instead of being sent separately. See [the OpenCode 2 plan](plan/08-opencode-v2.md) for the details.

The model you choose is always used, also when the chat has an agent (such as `build`) that names its own model in OpenCode's configuration. Leave the model empty to let the agent use its own.

In an OpenCode chat you can pick the agent and the folder it works in. The agent shows what it is doing in cards. When OpenCode asks for permission, you answer with **Allow**, **Always allow** or **Reject**; [by default it rarely asks](#does-the-agent-ask-first). If the popup is closed, an "input needed" notification lets you answer from the desktop.

![OpenCode at work: thinking, steps and a permission request](media/chat-opencode-light.png)
*OpenCode at work: thinking, steps and a permission request.*

## Does the agent ask first?

In direct chats the widget asks you before a tool changes something or goes online. In OpenCode and Pi chats that is up to the agent:

- **Pi** has no permission questions of its own. It changes files and runs commands without asking, unless you add an extension that asks.
- **OpenCode** asks only for what its [permission settings](https://opencode.ai/docs/permissions/) say. By default it allows most things.

So give such a chat a folder you have a backup of, or that is under version control.

## Pi mode

1. Install Pi (see [its project page](https://github.com/earendil-works/pi); with Node.js: `npm install -g @earendil-works/pi-coding-agent`), set it up with your provider by running `pi` once in a terminal, and choose **Through Pi** in Settings → Connection.
2. Choose the **Provider**, **Model** and **Thinking** level for new Pi chats. The list comes from Pi itself.

The widget starts a small helper that runs one Pi per chat, in the chat's own folder. It stops by itself when idle.

**Pi doesn't ask before it changes files or runs commands.** See [Does the agent ask first?](#does-the-agent-ask-first)

### Pi extensions

[Extensions](https://pi.dev/packages) add tools and commands to Pi. The widget uses the ones Pi has, and **Settings → Connection → Through Pi** lists them:

- **Install** adds a package by its npm name; the buttons beside a package update or remove it. This uses Pi's own commands, so the terminal shows the same. An extension is a program that can do everything you can on this computer: install only ones you trust.
- Files you put in Pi's own `extensions` folder are named too, but you manage those yourself. Packages from git or a folder are installed with `pi install` in a terminal.
- Type **/** in a Pi chat to see the commands of your extensions and skills. A command that gives no reply ends with "Command done."
- What an extension shows, such as a plan's to-do list, appears above the message box. Its questions appear as cards in the chat. Extensions that draw their own screens work only in a terminal.
- A chat uses a new or changed extension from its next message on; an incognito chat only when it is started anew.

![A Pi chat](media/chat-pi-light.png)
*A Pi chat.*

## ACP mode (beta)

The [Agent Client Protocol](https://agentclientprotocol.com/) is how many coding agents talk to editors: Gemini CLI, Goose, Codex and others. If you use one of them, this mode chats with it the way an editor would. OpenCode and Pi have their own built-in modes and don't need it.

1. Turn on **ACP agents** in Settings → Features and press Apply.
2. In Settings → Connection choose **Through an ACP agent** and enter the agent's **command** (the one its documentation gives for ACP), and a **Name** if you like.
3. Start a new chat and choose its folder: the widget starts the agent in that folder, shows its replies, the tools it runs and its permission requests, which wait for your answer.

**ACP agent sessions…** in the chat's More menu lists the agent's earlier sessions, to continue one in a new chat (or delete it, when the agent allows that). Schedules and background tasks don't run in ACP chats.

## AG-UI mode

[AG-UI](https://docs.ag-ui.com/) is an open protocol that many agent frameworks speak: LangGraph and LangChain, Mastra, CrewAI, Google ADK, Pydantic AI, the Claude Agent SDK and more. If you (or your team) run such an agent, this mode chats with it directly. The widget needs nothing installed: it sends your messages to the agent's web address and shows what comes back.

1. Turn on **AG-UI agents** in Settings → Features (it is off by default, because your messages, pictures and attached files go to that address) and press Apply.
2. In Settings → Connection choose **Through an AG-UI agent** and enter the **Address** of the agent's endpoint (for example `https://example.com/agent`; `http://` is fine for your own computer or network).
3. If the agent asks for a key, type it in **Key**. It is sent as `Authorization: Bearer <key>` and kept in KDE Wallet, never in a file.
4. Give the agent a **Name** if you like; it shows on its replies. **Test connection** sends one short message ("Reply with OK.") and tells you whether the agent answered, refused the key, was not found, or doesn't speak AG-UI.

Replies stream as they are written, and the agent's thinking and tool calls show as cards, as in the other agent modes. When the agent needs your approval it ends its run with a request; the chat shows an **Allow / Reject** card (or a question card with its choices or a free-text answer). Your answer starts a new run on the same conversation and the reply continues. There is no "always allow". A card that can't be answered any more (you pressed Stop, the request ran out, or you restarted the widget) shows as **Expired**. Servers that report approvals the LangGraph way (a `on_interrupt` event) work too.

The chat sends its messages as the conversation, your Personality and project text as context, and pictures as picture parts. The agent chooses its own model, so there is nothing to pick in the chat. Attached documents are named by their path, as in Pi and OpenCode, so an agent on another computer can't read them. Tools of your own desktop (frontend tools), shared state and schedules or background tasks are not part of AG-UI mode. When the switch is turned off, nothing is sent; an AG-UI chat stays readable with a note.

![An AG-UI chat: thinking, a tool call and an approval card](media/chat-agui-light.png)
*An AG-UI chat: thinking, a tool call and an approval card.*

![The AG-UI section of Settings → Connection](media/settings-connection-agui-light.png)
*The AG-UI section of Settings → Connection.*

![AG-UI agents in Settings → Features](media/settings-features-agui-light.png)
*AG-UI agents in Settings → Features.*

To try the mode without a real agent, run `python3 scripts/dev-agui-mock.py` and use `http://127.0.0.1:8000/agent` as the address (ask about "the weather", to "delete" something, or say "langgraph" or "error").

## Folders (workspaces)

Every mode can have a **workspace**: a folder on your computer. It shows under the header as "No workspace" until you choose one, and a button clears it. In Settings → Chat you can set a **Default workspace for new chats**. The agent modes read and change files in this folder. A folder in your home is shown as `~/...`.

![A chat with a workspace folder, shown under the header](media/chat-workspace-light.png)
*A chat with a workspace folder, shown under the header.*

## Attached files in each mode

- **Direct chats** have no file tools, so an attached document (PDF, Word, CSV, text) is read by the widget and its text is put into your message. When that text is very large (over about 100,000 characters) the file shows a warning icon: sending it may be slow or expensive, and the AI may not use all of it.
- **Pi, OpenCode and AG-UI chats** do not read the document. The message just names the file ("Attached file: /path/to/book.pdf") and the agent reads only what it needs with its own tools, so a long book does not go into every question. The file stays where it is, so it must still be there when the agent reads it.
- **Images** are sent with the message in every mode.

## Per-chat model settings

By default every chat uses the mode, provider and model from the main settings. Turn on **Settings → Chat → Let chats have their own model settings** to let each chat choose its own provider and model in its **Chat info** panel (the (i) button in the header). You also choose who wins when they differ: **This chat's settings win** or **Main settings win**. The Chat info panel always says what the chat is using and where that comes from.

The model of a chat can also be changed with `/model`, and its thinking level with `/variant`. If per-chat model settings are off, these commands tell you how to turn them on.

## Variants (thinking levels)

Some models can think longer before answering. When the selected model offers this, a **variant** picker appears next to the model. Nothing is shown when the model has none.

## Where do my messages go?

The small badge in the status line by the message box says it: "OpenRouter · online", "Ollama · this computer", "Ollama · your network", or "OpenCode agent" / "Pi agent". An AG-UI agent is judged by its address: "Weather agent · online", "· your network" or "· this computer". OpenCode and Pi run on your computer but send your messages to the model it is set up with.

## When an error is about the model

If a reply fails because of the model (it can't read images, or it is not available on your account), the error card has a **Change model** button. With per-chat model settings on, it opens the model picker for just this chat. Otherwise it opens the widget's settings.

![An error card with Try again](media/chat-error-light.png)
*An error card with Try again.*
