# Kill Counter (WoW Forever)

**Counts how many of chosen mobs (or players) you have killed, and shows it like the quest tracker.**

Kill Counter is a World of Warcraft addon for the Forever client. You pick what to count, by name or by NPC ID, and the counts stay on the screen:

```
Ravasaur
  - 13,204/15,000 (88%)
```

![Kill Counter: the counts on the screen (left, Compact) and the /kc list](docs/screenshot.png)

---

**Project status:** Early version (0.1).

**Transparency:** Kill Counter is written entirely by AI. All of the code and this documentation were produced by an AI coding assistant (Claude); the maintainer is not a programmer and did not write any of it by hand. His part was deciding what the addon should do, testing it in the game and reporting what was wrong. The code is one Lua file, kept readable and commented so that it can be inspected directly.

**License:** [MIT](LICENSE)

---

## What it does

- Counts kills of every mob or player with a chosen name, or of one kind of mob by its NPC ID.
- Counts the kills of your group: the game reports a kill when you, your pet or someone in your group lands the killing blow.
- Shows the counts on the screen in the style of the quest tracker, optionally with a goal (13,204/15,000) and inside a window frame.
- Adds a mob by itself the first time you kill it, without the show tick: it is counted, but not on the screen until you tick it.
- Shows the count in the mouseover tooltip of every mob or player in the list, also of those not on the screen.
- Keeps a separate list and separate counts for every character.
- Never loses a count by accident: removing a line keeps its count (adding it again brings it back), and the Reset button asks first.

## Install

1. Download this repository.
2. Copy the folder `KillCounter` into `World of Warcraft/_forever_/Interface/AddOns/`.
3. Start the game, or log out to the character select screen and back in.

The counts are stored by the game in `WTF/Account/<account>/SavedVariables/KillCounter.lua`.

## Use

Type `/kc` or middle-click (mouse wheel) the **Kill Counter** bar on the screen to open the list; Esc or a middle click in the window closes it.

- **Add target** adds the name of your target, a mob or a player.
- **Search** (top right) shows only the lines whose name (or NPC ID) contains the typed text; the X clears it. The arrows are off while searching.
- **Add:** (first line of the list), a name or NPC ID + **Add**: a name counts everything with that name, a number (from the Wowhead URL) counts only that one kind of mob.
- **A group of mobs**: a `*` in the name stands for anything. `*Diemetradon*` counts Diemetradon, Elder Diemetradon and every other name with Diemetradon in it, as one line "Diemetradon (All)". A new group starts with the kills already counted for the single names in the list that it covers. Works with `/kc add *Diemetradon*` too.
- **show** (checkbox) says whether the line is on the screen. The lines with the tick are always at the top of the list, the ones without it under them.
- **Mobs killed for the first time** are added by themselves, at the top of the lines without the tick. Players are not added by themselves. A line you remove is never added again by itself (only by hand).
- **The icon** (before the kills) is the icon left of the name on the screen. A click opens a menu: automatic (the Horde / Alliance flag for players, a skull for mobs), a raid marker, or none. More icons are one line each in the `ICONS` table at the top of `KillCounter.lua`.
- **goal** (optional) turns the count into "count/goal (percent)", e.g. 13,204/15,000 (88%); a reached goal turns grey with a green tick.
- **The arrows** change the order of the lines (also on the screen), among the ticked ones or among the unticked ones; **Sort A-Z** puts both parts in alphabetical order.
- **Sort by kills** keeps the list ordered by kills, most first (also on the screen); while it is on the button stays lit and the arrows are off. A second click or **Sort A-Z** turns it off.
- **Reset** sets the count to 0, after a Yes/No question.
- **Remove** stops counting; the count is kept.
- **On the screen** the counts are split into two sections, **Mob Kills** and **Player Kills**, under a **Kill Counter** bar, as in the quest tracker. The button on the right of each bar folds that section, or with the top bar everything, up and opens it again.
- **Compact** puts the count on the same line as the name, at its right end.
- **Frame** puts a window frame around the counts on the screen. Its X hides them, as **Hide** does.
- **Hide** hides the counts on the screen; the lines keep their show ticks. `/kc hide` and `/kc show` do the same (also from a macro).
- **Alt + drag** moves the counts on the screen.
- `/kc add` adds your target, `/kc add <name or NPC ID>` adds that (also from a macro, e.g. `/kc add Ravasaur` or `/kc add 6505`).
- `/kc debug` writes every kill and death the addon sees into the chat.

**Not in instances:** in dungeons, raids and scenarios the game hides the names of mobs from addons, so nothing can be counted (and "Add target" cannot read the name). The counts leave the screen there, with a line in the chat, and come back when you leave. Battlegrounds and arenas are not affected.

## Requirements

- World of Warcraft, Forever client (interface 16001).
- No other addons or libraries.
