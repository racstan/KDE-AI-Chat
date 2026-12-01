# Memory and personality

Two pages in the settings help the AI know you: **Personality** (who you are, how the AI should act) and **Memory** (short notes you ask it to keep).

## Personality

Open **Settings → Personality**.

![Settings, Personality page](media/settings-personality-light.png)
*Settings → Personality.*

**You**
- **Your name**: what the AI calls you, and the name shown above your messages. Leave it empty to stay "You".
- **About you**: a few lines about yourself, such as your job, what you know well and what you are working on.
- **Tone you like**: Friendly, Professional, Concise or Playful, or no preference.
- **Reply language**: the language replies are written in, or "Same as my message".
- **Always / never**: things the AI should always or never do, one per line.
- **Your avatar**: a small picture next to your messages (see [Customising](customising.md)).

**The AI**
- **Its name**: shown above its replies. Leave it empty to show the name of the model instead.
- **Personality**: None, Friendly, Professional, Witty, Mentor, Concise, or **Custom** in your own words.
- **Avatar**: a small picture next to its replies.

**Extra instructions**: anything else the AI should know or do in every chat. This is sometimes called the system prompt. It starts with a short default text. **Send these instructions before every chat** is on by default; turn it off to keep the text without sending it.

What you fill in is sent at the start of every chat: Direct, OpenCode and Pi alike. Nothing is sent for fields you leave empty. A chat can turn it off with **Use my Personality settings** in its own settings.

## Memory

Memories are short notes you ask the assistant to keep. Only you save them; the AI does not add any by itself.

**Save a memory**
- Press **Remember** under a message (or select some text first). A small editor opens and asks where the note applies: all chats (the default), the chat's project, or this chat only.
- Or type `/remember your note` in the message box. It saves a note for all chats and sends nothing.

Both confirm with "Saved to memory" and an **Undo**.

**Manage memories** in **Settings → Memory**. You can search and filter the list (all chats, a project, one chat, turned off), add a note, and for each note turn it off, pin it, edit it or delete it (with Undo).

![Settings, Memory page](media/settings-memory-light.png)
*Settings → Memory.*

**How memories are used**
- **Memory** in **Settings → Features** switches memory on or off for every chat. **Settings → Memory** shows a note while it is off; your notes are kept.
- With each message, the pinned notes and the notes that best fit what you ask go along, up to a size you choose in **Send per message** (2000 characters by default; a lower number keeps requests small, or choose no limit). They are picked by the words you use, so "plans on Saturday" finds a note about Saturday, but "this weekend" may not.
- To send **all** your notes with one question, start it with `/memories`, like `/memories what am I doing this weekend?`. Typing `/memories` alone does the same for your next message.
- Notes go along with the message you send, not with the AI's standing instructions, so the rest of the conversation stays the same from message to message: replies don't slow down and the provider's discount for repeated text keeps working. Changes in **Settings → Memory** are used from your next message on. Memories brought over from an older version start turned off; **Turn on all** switches them on.
- In **Chat info**, a Memory section shows the notes the latest message was sent with, and **Use memories in this chat** turns memory off for just that chat.
- Memories work in all modes.
- In an [incognito chat](chats.md#incognito-chats), memories are neither used nor saved.

Memories are kept in a private file, `~/.local/share/kdeaichat/memory.json`, never in the widget's settings. Deleting a chat or project deletes its notes (Undo brings them back). See [Privacy](privacy.md).

![A memory saved from the chat, with Undo](media/chat-remember-light.png)
*A memory saved from the chat, with Undo.*
