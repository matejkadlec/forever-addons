# Forever Enhanced Chat

An AddOn for **WoW: Forever** with three small improvements of the game's own chat: copy text from it, go through your sent messages with `Up` and `Down`, and set the size of the text you type.

## Copy text from the chat

- Click into the text of a line in the chat, and a small window shows it as plain text, selected and ready for `Ctrl+C`. It works on what players write, system messages, loot and what AddOns print
- A click on another line adds it below. `Clear` empties the window, `Esc` closes it
- `/fec copy`, or a key you set at `Options -> Keybindings -> Jim's Forever AddOns -> Copy text from the chat`, opens the window with every line the selected chat window still holds
- A click on a player's name, an item or another link works as before, and so do right-click, `Shift`+click, any click beside the text and every click in a chat window you made uninteractable. Only a channel's name (`[2. Trade]`) copies its line too and no longer opens the chat input on that channel

## Sent messages on Up and Down

While you type, `Up` and `Down` go through the messages you sent. The game itself does that only with `Alt` held.

## Text size of the chat input

The line you type in gets the text size of its chat window, a size of your own (8 to 24), or stays as the game shows it.

## Settings

`/fec options`, or `Esc -> Options -> AddOns -> Jim's Forever AddOns -> Enhanced Chat`:

- `Enable Forever Enhanced Chat`: off, the chat looks and works as Blizzard made it
- `Chat input`: `Match chat window font size` (the default), `Custom font size` with its size, or `Blizzard default`
- `Browse sent messages with Up / Down, without Alt` (on by default)
- `Copy text from the chat` (on by default): off, the click, the command and the key do nothing
- `Click on a line copies it` (on by default): off, only `/fec copy` and the key are left
- For all your characters or for one of them, with `Defaults`, `Import` and `Export`

## Commands

| Command | What it does |
| --- | --- |
| `/fec` or `/fec help` | Shows the commands |
| `/fec on`, `/fec off` | Switches the AddOn on or off, without a reload |
| `/fec size <8-24\|auto\|default>` | Text size of the chat input: your own, that of the chat window, or the game's |
| `/fec history <on\|off>` | Sent messages on `Up` and `Down` |
| `/fec copy` | Opens the window with every line of the chat window |
| `/fec copy <on\|off>` | Copying from the chat |
| `/fec options` | Opens the settings |
| `/fec debug` | Prints the state of the chat history and the chat copy, for a bug report |

## Good to know

- `Up` and `Down` do not go through your messages in a fight: there the two keys do what they always do, also when you open the chat
- In some fights the game hides chat lines from AddOns. Such a line stands in the copy window as `(hidden by the game)`
- With [Forever Anonymous Screenshots](https://github.com/matejkadlec/forever-addons#foreveranonymousscreenshots) installed, nothing can be copied from the chat while that AddOn hides it. Neither AddOn needs the other
- The AddOn shares a small piece of code with the other Jim's Forever AddOns: one minimap button "Jim's Forever AddOns" (an orange J; click: their overview page, right-click: a menu of their settings), one line at login, and `/jfa`, the list of them with their versions. `Show minimap button` on the overview page hides the button

## Bugs and ideas

Please report them on GitHub, not in the comments, so nothing gets lost:

- A bug: [bug report](https://github.com/matejkadlec/forever-addons/issues/new?template=bug_report.yml), with the AddOn's version (`/jfa` prints it), the game's version, what happened and the output of `/fec debug`
- An idea: [feature request](https://github.com/matejkadlec/forever-addons/issues/new?template=feature_request.yml)

## License

All Rights Reserved, Copyright (c) 2026 Matěj Kadlec, see `LICENSE`. You may download the AddOn and use it in your own game client; copying, changing, redistributing or republishing it needs the author's written permission. Source: https://github.com/matejkadlec/forever-addons
