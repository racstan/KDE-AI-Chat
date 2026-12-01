# Watch web pages

A watch checks a public web page on a schedule and tells you when something you care about happens: the page changes, a price drops below a number you chose, or a text appears (for example "in stock"). It checks **also when the widget is closed**, while you are logged in.

The feature is **off until you turn it on**: Settings → Features → **Watch web pages**. It fetches pages in the background, which is why it is not on by default. Turning it off stops all checks and removes the timer; your saved watches are kept.

## Add a watch

1. Open **Settings → Schedules**. The **Watch web pages** section is under the schedules.
2. Press **New watch...**, give it a name, the web address, and choose what to tell you about:
   - **The page changes.** The first check only remembers the page. After that you are told when its text is different.
   - **A price drops below...** Give the price, and optionally a text the price comes after (for example `Price`). Without a text the first price-like number on the page is used.
   - **A text appears...** Give the text. It is found without regard to capital letters.
3. Choose how often to check (15 minutes up to a day), the chat that gets a line when something happens (or **No chat: notify only**), and whether to show a notification. Save.

In a chat you can type `/watch https://example.com/page below 80 Price` (or `changed`, or `appears in stock`). That only **fills in the form** and opens Settings: nothing is watched until you press Save. The command is not offered while the feature is off, and not in an incognito chat.

Each watch in the list has a switch (pause or resume), **Check now**, Edit and Remove, and shows its last result and its next check.

## What counts as a change

For **The page changes**, the text of the page is cleaned first: spaces and line breaks are collapsed, and things that change on every visit are removed: clock times, dates, "5 minutes ago", numbers of seven or more digits (view counters, ids) and lines starting with "Updated" or "Last modified". Only a short fingerprint of what is left is kept and compared. If a page still looks different on every visit because of some other counter, use a price or a text watch instead.

## Alerts

An alert is sent **once per new state**:

- *Changed:* once for each new version of the page.
- *Below:* once when the price goes below your number, and again only if it falls to a different price. It re-arms when the price goes back to your number or above.
- *Appears:* once when the text shows up, and again only after it has been gone and returns.

An alert is:

- **a notification** with the watch name and what happened, for example "Headphones: Price is now 79.99, below 80". With the widget running it has an **Open page** button. When it is not running, the background job sends a plain notification without buttons;
- **a line in the chat** that you chose in the form, with a link to the page. There is no separate "Watches" chat: the line goes where you asked for it. A watch with no chat only notifies.

A watch made from an incognito chat is not tied to that chat, adds no chat line, and its notification only says "A watched page has news": no name, address or result.

## Failures

When a page cannot be read (the site is down, the answer is not text, or no price is found after your text), the watch shows the problem and tries again later: after each failure in a row the wait doubles (the interval times 2, 4, 8 ...), up to 24 hours. The first success goes back to the normal interval. A failure on its own is not a notification.

## Privacy and safety

- Pages are read with the same rules as the AI's **Read web pages** tool: only public internet addresses (addresses on your computer or home network are refused, also after redirects), a size and time limit, and text only. Links with a user name or password are refused.
- Nothing is sent to an AI. No key is involved.
- The watches are in a private file in the widget's data folder (`watches.json`, readable only by you). The page itself is never stored, only a fingerprint, a price or yes/no, and one line of the last result.
- Addresses and texts reach the helper in a private file, never on a command line.

## How it runs

One systemd user timer (`kdeaichat-watch.timer`) starts a check every 15 minutes, and each watch is checked when its own interval is due. The timer exists only while the feature is on and at least one watch is active; it is removed otherwise. Up to 20 watches are checked in one run, and at most 50 watches can be saved.
