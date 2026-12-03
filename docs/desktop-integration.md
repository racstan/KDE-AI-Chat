# Desktop integration

You can ask KDE AI Chat from other parts of your desktop. **Settings → Features** has five switches for it: **Ask from KRunner**, **Ask about a file in Dolphin**, **Ask about selected text**, **Quick actions on selected text** and **Ask about my screen**. All are **off** until you turn them on. **Settings → Desktop integration** keeps the KRunner word and shows what is installed. They add small files outside the widget and remove them again when you switch them off. The widget has to be on your panel or desktop.

![Settings, Desktop integration page](media/settings-desktop-light.png)
*Settings → Desktop integration.*

## Changing the keys

The keys named below (Meta+Alt+A, Meta+Alt+S, Meta+Alt+1 to 5, Alt+Space) are the ones KDE starts with. KDE keeps these shortcuts, so you change them in **System Settings → Shortcuts**: **Settings → Desktop integration → Shortcuts** shows the key in use now for each one, with a **Change…** button that opens that page. The texts in the widget show the key you set. The widget never changes your shortcuts itself, and installing it again does not reset them.

## KRunner

Press **Alt+Space**, type `ai` and a question, for example `ai why is the sky blue`, and press Enter. The widget opens and sends the question to the chat you had open, in that chat's own mode. Choose **Ask in a new chat** to start a new chat in your default mode instead.

The word `ai` can be changed (**Word to type first**: one short word, no spaces). If KRunner does not offer it at once, restart KRunner with `kquitapp6 krunner`.

## Dolphin

Right-click a text file, Markdown, CSV, JSON, PDF, Word document or picture and choose **Ask KDE AI Chat about this file**. The file is attached to your message and the widget opens with the message box ready. **Nothing is sent until you press Send.** Select more than 10 files and the first 10 are attached, with a notification saying so.

## Selected text

Select text in any app and press **Meta+Alt+A**. The widget opens with the text quoted (lines starting with ">") in the message box. Type your question below it and send. **Nothing is sent by itself.** If nothing is selected, the clipboard text is quoted instead and a short notice says so.

Change or remove the shortcut in System Settings → Keyboard → Shortcuts, under "Ask KDE AI Chat about the selected text" (use "Add Application" there if it is not listed).

## Ask about my screen

Press **Meta+Alt+S** in any app: Spectacle takes a picture of the window you are in, and the widget opens with the picture attached to the message box, like a pasted picture. Type your question and send. **Nothing is sent by itself**, and the picture stays on your computer until you send it. The switch is in **Settings → Features → Ask about my screen** and is **off** by default because it captures your screen. The shortcut file is installed and removed with the switch; change the key in System Settings → Keyboard → Shortcuts under "Ask KDE AI Chat about my screen".

A camera button next to the message box does the same from inside the chat. It closes the chat for a moment so the window you were in is the active one again, takes the picture of that window, then opens the chat with the picture attached. It is hidden while the switch is off and in incognito chats (whole-screen capture from the button is not offered: the window you were in is what you almost always mean, and it is the same code path as the shortcut).

- Needs **Spectacle** (`spectacle`). If it is missing you get a notification (or a note in the chat) saying how to install it.
- On **Wayland**, Spectacle may ask once for permission to capture the screen. Allow it and press the shortcut again; if no picture was made you are told so.
- The picture is a private file (0600) in your runtime folder (`$XDG_RUNTIME_DIR`), named `kdeaichat_shot_…png`, and follows the rules of pasted pictures: it is removed when you send it or take it off the message, anything older than a day is swept, and in an incognito chat it is gone when the chat closes.
- If the chat's model cannot read images, you get the usual "This model can't read images" message when you send; pick another model or remove the picture.
- Only the private picture file is named on the command line, never your text.

## Quick actions on selected text

Select text in any app and press **Meta+Alt+1** to **Meta+Alt+5** to run an action on it. The five actions start as **Rewrite** (clearer, same meaning and language), **Fix grammar** (spelling and grammar only), **Shorter** (about half as long), **Explain** and **Translate** (into English; if the text is already English, into the language of your Plasma locale). Turn the feature on in **Settings → Features**; it is **off** by default because the selected text is sent to your AI provider.

**Settings → Desktop integration → Actions** lists the five actions. For each one you can change the **name**, the **instruction** the AI gets, and what happens with the result:

- **Copy the result** (Rewrite, Fix grammar, Shorter, Translate): nothing opens. The widget asks your AI provider once, copies the answer to the clipboard and shows a notification, "Result copied — paste with Ctrl+V". The notification never shows the text. Nothing is saved as a chat.
- **Show in a new chat** (Explain): the popup opens with a new chat that holds the question and the answer, like any chat.

**Reset the actions to the defaults** brings the original five back.

How it works and what it needs:

- The request uses the provider and model of the chat you have open, in direct mode (an API provider with its key). If none is set up, the notification says so and has an **Open settings** button; nothing is sent.
- Only the text you selected (the primary selection) is used. If nothing is selected the action does nothing and says so; unlike "Ask about selected text" it never falls back to the clipboard, because it would send that text to the AI.
- Copying uses `wl-copy` (Wayland, package `wl-clipboard`), or `xclip` or `xsel` (X11). Without any of them the result goes to Plasma's clipboard (Klipper) over D-Bus; only when that fails too does the notification say it could not copy the result. Reading the selection without these tools uses the clipboard from Klipper instead (Klipper has no primary selection).
- The text reaches the helper through private files, never a command line, and nothing is logged.
- The shortcuts are the ones Plasma reads from five small files; change them in System Settings → Keyboard → Shortcuts, under "KDE AI Chat quick action 1" to "5". Switching the feature off removes the files, and the shortcuts with them.
- **Replacing the selected text in place is not offered.** It would need a background program with the right to type into other apps (a root service such as `ydotool`), or a permission prompt each time on Wayland, and neither is worth it here. Press Ctrl+V to paste the result over your selection.

## KDE Connect: send to phone, ask from phone

Turn on **Settings → Features → KDE Connect**. You need [KDE Connect](https://kdeconnect.kde.org/) on this computer (`kdeconnect-cli`) and a paired phone. While the switch is off, or `kdeconnect-cli` is missing, none of this shows.

**Send to phone.** Every message (yours and the AI's) gets a **Send to phone** button. Its text goes to your phone as shared text. With one phone available (paired and reachable) it is sent at once; with several you pick one; with none you are told "No phone is connected. Pair one in the KDE Connect app." The text is capped at 50 000 characters. It is sent over D-Bus to KDE Connect (`org.kde.kdeconnect.device.share.shareText`), not with `kdeconnect-cli --share-text`, because that tool takes the text as a command-line argument (readable by every local user in the process list) and cannot read it from standard input or a file; the widget's helper makes the call itself, so the text only travels in a private payload file and the session bus. Nothing is stored.

**Ask from phone.** KDE Connect's *Run command* plugin lets the phone run a command on the computer. Copy text on the phone (turn on *Clipboard* sync for it in KDE Connect), then open **Run command** in the KDE Connect app and tap **Ask KDE AI Chat**. The command is `kdeaichat-ask --clipboard`: it puts the clipboard text in a **new chat's message box**. It never sends by itself and never reads the selection: you press Send on the computer. Settings → Desktop integration → **Ask from phone** shows the exact command (with a Copy button) and **Add to my phones**, which adds the command to the Run-command list of every paired device, in `~/.config/kdeconnect/<device id>/kdeconnect_runcommand/config` (key `commands`, a JSON object of `{"name", "command"}` entries). Only the entry named `kdeaichat-ask` is added or removed; your other commands are kept, and a list that cannot be read is left alone. Turning the feature off removes the entry from every phone (or press **Remove from my phones**). The phone may have to open Run command again to refresh its list. If your KDE Connect version stores commands differently, add the command by hand in KDE Connect's Run command settings.

## Safety rules for the ask inbox

Other programs hand a question to the widget through a private "ask inbox": one private file per request in your runtime folder, which is gone at logout. So a question never sits on a command line that other users could read. The rules:

- A request that has **files** never sends by itself. The files are attached, the question is put in the message box, and you press Enter. (A KRunner question without files sends at once.)
- Files must be real, readable files under your **home folder** or on a mounted drive (`/media`, `/run/media` or `/mnt`).
- Anything inside a **hidden folder or a hidden file** (such as `.ssh` or `.gnupg`) is refused. Each refused file is named in the chat.
- A request goes into the open chat in that chat's own mode. It never changes a chat's mode.
- Requests older than a day are dropped.

## Command line

`kdeaichat-ask [--new-chat] [--send] [--file PATH] "question"` (or `kdeaichat-ask --selection`, `kdeaichat-ask --clipboard` (the clipboard text in a new chat, never sent), or `kdeaichat-ask --action N` for quick action N). It is in the widget's `contents/ui/scripts/` folder. Use `--stdin` to pass a private question without putting it on the command line.

## Before you remove the widget

Turn the four switches off first (in **Settings → Features**). Their files live outside the widget, so removing the widget does not remove them.

## Notifications

The widget shows desktop notifications (**Settings → Appearance → Notifications**) when a reply finishes while the chat is closed, a request fails, a scheduled task runs, or the AI needs an answer or permission ("input needed"). Each one has an **Open chat** button that opens the popup on that chat. A finished reply also has **Read aloud** while read aloud is on. For "input needed", you can often answer right in the notification (answer buttons, a reply box, or Allow and Deny). Incognito chats show no name or text in notifications.

### Reply from a notification

The notification for a finished reply has a **Reply…** box (Plasma's own inline reply). Type your answer and press Send: it goes into **that notification's chat** as a new message, without opening the popup, even if another chat is open. The widget then shows that chat. Your half-written message in the box is kept. If another reply is still being written, or the open chat is incognito, nothing is sent: the notification opens the chat and your text waits in its message box. There is no reply box on errors, scheduled or task notifications, or in incognito chats. Turn it off in **Settings → Features → Reply from a notification** (on by default; it adds no background work). If your notification service has no inline reply, the button just opens the chat.

![Reply from a notification in Settings → Features](media/settings-features-reply-light.png)
