# Customising

By default the widget follows your Plasma theme, light or dark, and your accent colour. Every option on this page is optional and off or at its normal value until you change it. Open them in **Settings → Appearance** (right-click the widget and choose **Configure KDE AI Chat...**).

![Settings, Appearance page](media/settings-appearance-light.png)
*Settings → Appearance.*

## Chat look

- **Text size**: makes the messages and the message box bigger or smaller. 100 % matches the rest of your desktop.
- **Spacing**: Compact, Normal or Roomy.
- **Message style**: Plain (text on the chat's background, like Plasma) or Bubbles (each message in a box; yours tinted with the accent colour).
- **Code colours**: Plasma colours, Light, Dark, Solarized light, Solarized dark or High contrast.
- **Accent colour**: the colour of highlights in the chat. By default it is your desktop's accent colour.

## Layout

- **Chat size**: the width and height the chat opens at, in pixels. Dragging the grip in the chat's bottom corner changes this too, so you can **resize** the chat by dragging. The grip sits in the corner that grows away from the panel.
- **History side**: left or right.
- **Folder bar**: show or hide the folder and project bar above the chat. OpenCode chats always show it, for the agent choice.
- **Buttons at the top**: hide the buttons you don't use (history, pin, settings, new chat, info). The keyboard shortcuts still work, and the More button always stays.

![A narrow popup: Send and ⋮ stay visible](media/chat-narrow-light.png)
*A narrow popup: Send and ⋮ stay visible.*

## Pop-out window

Turn on **Settings › Features › Pop-out window (beta)** and the chat's header gets a **Pop out** button. It moves the chat out of the panel popup into its own window, a normal desktop window: drag it anywhere, also to another monitor, resize it, maximise or minimise it, or move it to another virtual desktop.

- **The pin** keeps the window above other windows. Unpinned, other windows can cover it like any window.
- **The panel icon** shows the window, or minimises it when it is the active window. Notifications, KRunner and the other ways of opening the chat bring the window up too.
- **Back to the panel** (the button next to the pin), or closing the window, puts the chat back in the popup.
- The window opens again where you left it, with its size and pin, also after Plasma restarts.

The pin and the position go through KWin (a short KWin script the widget loads and removes at once), because Wayland lets no app keep its own window on top or place it. It works on Plasma, under Wayland and X11. It is the same chat as in the popup, never a copy.

## Behaviour

These are in **Settings → Chat**:

- **Send key**: Enter sends (Shift+Enter adds a line), or Ctrl+Enter sends (Enter adds a line).
- **Follow the answer while it is being written**: turn off to read at your own pace; a "New messages" button takes you to the end.
- **Time format**: 24-hour, 12-hour or like your region.
- **Ask before deleting a chat**, and **Start a new chat each time the widget opens**.

## Widget name, sound and notifications

The name shows at the top of the chat and when you hover over the widget. You can play a short sound when a reply is finished. **Notifications** lets you choose when you hear from the widget: a reply finishes while the chat is closed, a request fails, a scheduled task runs, or the AI needs an answer or permission.

## Icon

**Icon** is one setting with a menu: a picture from your theme, a still image of your own (PNG, JPEG, WebP, GIF, SVG or BMP), an **animated image** (GIF, APNG or WebP) or a **short video** (MP4, WebM, MKV, MOV, M4V or OGV). Videos are silent and repeat, and are offered only when Qt Multimedia is installed. A file over 20 MB is refused, and one over 5 MB gets a warning (big animations use more memory and power). The animation pauses while the panel is hidden or the screen is locked. **Animate only while the pointer is on it** keeps the panel calm. A missing or unplayable file falls back to the normal icon. **Reset to Default Icon** puts it back.

![The widget's icon setting](media/settings-icon-light.png)
*The widget's icon setting.*

### Status dot on the icon

A small dot in the corner of the panel icon shows what your chats are doing, so you can close the chat and still know when to come back. One state shows at a time, in this order: **needs you** (a permission or question card is waiting; orange), **error** (the last request failed; red), **working** (a reply is being written or a tool runs; the highlight colour, pulsing gently), **new reply** (a reply finished while the chat was closed; green). Nothing shows when none applies. Opening the chat clears its new reply and error. The colours come from your Plasma theme, the pulse follows Plasma's animation speed and is still when animations are off, and the dot works with every icon type. Hover the icon for one line of text, such as "Waiting for your approval in Plans"; an incognito chat counts but its name is never shown. Turn it off in **Settings → Features → Panel icon status**; it has no other options.

## Avatars

In **Settings → Personality** you can give the AI and yourself an avatar: an icon from your theme, an image, an animated image or a short video, with the same limits as the panel icon. The chat shows your name and the AI's name above the messages, once for each run of messages from the same sender.

![Your avatar and the AI's next to the messages](media/chat-avatars-light.png)
*Your avatar and the AI's next to the messages.*

## Keyboard shortcuts

Every shortcut can be changed. The keys named in these docs are the ones the widget starts with; the texts inside the widget always show the key you have set.

- **Keys in the chat** (new chat, search, history, browse the messages, quote and so on): **Settings → Appearance → Keyboard shortcuts**. Click a key, press the new keys, and it works at once. **Reset** puts the original key back. If two shortcuts share a key, or one takes a key the chat already uses (Enter, Shift+Enter, Ctrl+Enter, Up, Down, PgUp, PgDown or /), the row turns red and says so.
- **Keys that work in any app** (ask about selected text, ask about my screen, the five quick actions): KDE keeps these. **Settings → Desktop integration → Shortcuts** shows the key now in use and a **Change…** button that opens System Settings → Shortcuts. The Features page shows the same key and button next to each of these features.
- **Opening the widget** from anywhere: the widget's own **Keyboard Shortcuts** page in Plasma's widget settings.
