# Desktop integration

You can ask KDE AI Chat from other parts of your desktop. **Settings → Features** has four switches for it: **Ask from KRunner**, **Ask about a file in Dolphin**, **Ask about selected text** and **Quick actions on selected text**. All are **off** until you turn them on. **Settings → Desktop integration** keeps the KRunner word and shows what is installed. They add small files outside the widget and remove them again when you switch them off. The widget has to be on your panel or desktop.

![Settings, Desktop integration page](media/settings-desktop-light.png)
*Settings → Desktop integration.*

## KRunner

Press **Alt+Space**, type `ai` and a question, for example `ai why is the sky blue`, and press Enter. The widget opens and sends the question to the chat you had open, in that chat's own mode. Choose **Ask in a new chat** to start a new chat in your default mode instead.

The word `ai` can be changed (**Word to type first**: one short word, no spaces). If KRunner does not offer it at once, restart KRunner with `kquitapp6 krunner`.

## Dolphin

Right-click a text file, Markdown, CSV, JSON, PDF, Word document or picture and choose **Ask KDE AI Chat about this file**. The file is attached to your message and the widget opens with the message box ready. **Nothing is sent until you press Send.** Select more than 10 files and the first 10 are attached, with a notification saying so.

## Selected text

Select text in any app and press **Meta+Alt+A**. The widget opens with the text quoted (lines starting with ">") in the message box. Type your question below it and send. **Nothing is sent by itself.** If nothing is selected, the clipboard text is quoted instead and a short notice says so.

Change or remove the shortcut in System Settings → Keyboard → Shortcuts, under "Ask KDE AI Chat about the selected text" (use "Add Application" there if it is not listed).

## Quick actions on selected text

Select text in any app and press **Meta+Alt+1** to **Meta+Alt+5** to run an action on it. The five actions start as **Rewrite** (clearer, same meaning and language), **Fix grammar** (spelling and grammar only), **Shorter** (about half as long), **Explain** and **Translate** (into English; if the text is already English, into the language of your Plasma locale). Turn the feature on in **Settings → Features**; it is **off** by default because the selected text is sent to your AI provider.

**Settings → Desktop integration → Actions** lists the five actions. For each one you can change the **name**, the **instruction** the AI gets, and what happens with the result:

- **Copy the result** (Rewrite, Fix grammar, Shorter, Translate): nothing opens. The widget asks your AI provider once, copies the answer to the clipboard and shows a notification, "Result copied — paste with Ctrl+V". The notification never shows the text. Nothing is saved as a chat.
- **Show in a new chat** (Explain): the popup opens with a new chat that holds the question and the answer, like any chat.

**Reset the actions to the defaults** brings the original five back.

How it works and what it needs:

- The request uses the provider and model of the chat you have open, in direct mode (an API provider with its key). If none is set up, the notification says so and has an **Open settings** button; nothing is sent.
- Only the text you selected (the primary selection) is used. If nothing is selected the action does nothing and says so; unlike "Ask about selected text" it never falls back to the clipboard, because it would send that text to the AI.
- Copying uses `wl-copy` (Wayland, package `wl-clipboard`), or `xclip` or `xsel` (X11). Without one the notification says it could not copy the result.
- The text reaches the helper through private files, never a command line, and nothing is logged.
- The shortcuts are the ones Plasma reads from five small files; change them in System Settings → Keyboard → Shortcuts, under "KDE AI Chat quick action 1" to "5". Switching the feature off removes the files, and the shortcuts with them.
- **Replacing the selected text in place is not offered.** It would need a background program with the right to type into other apps (a root service such as `ydotool`), or a permission prompt each time on Wayland, and neither is worth it here. Press Ctrl+V to paste the result over your selection.

## Safety rules for the ask inbox

Other programs hand a question to the widget through a private "ask inbox": one private file per request in your runtime folder, which is gone at logout. So a question never sits on a command line that other users could read. The rules:

- A request that has **files** never sends by itself. The files are attached, the question is put in the message box, and you press Enter. (A KRunner question without files sends at once.)
- Files must be real, readable files under your **home folder** or on a mounted drive (`/media`, `/run/media` or `/mnt`).
- Anything inside a **hidden folder or a hidden file** (such as `.ssh` or `.gnupg`) is refused. Each refused file is named in the chat.
- A request goes into the open chat in that chat's own mode. It never changes a chat's mode.
- Requests older than a day are dropped.

## Command line

`kdeaichat-ask [--new-chat] [--send] [--file PATH] "question"` (or `kdeaichat-ask --selection`, or `kdeaichat-ask --action N` for quick action N). It is in the widget's `contents/ui/scripts/` folder. Use `--stdin` to pass a private question without putting it on the command line.

## Before you remove the widget

Turn the four switches off first (in **Settings → Features**). Their files live outside the widget, so removing the widget does not remove them.

## Notifications

The widget shows desktop notifications (**Settings → Appearance → Notifications**) when a reply finishes while the chat is closed, a request fails, a scheduled task runs, or the AI needs an answer or permission ("input needed"). Each one has an **Open chat** button that opens the popup on that chat. A finished reply also has **Read aloud** while read aloud is on. For "input needed", you can often answer right in the notification (answer buttons, a reply box, or Allow and Deny). Incognito chats show no name or text in notifications.
