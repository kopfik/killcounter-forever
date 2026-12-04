# Kill Counter (WoW Forever)

## Development has ended here. This addon moved to [petynkaddons-forever](https://github.com/kopfik/petynkaddons-forever).

**This repository is no longer updated. Download the current version from https://github.com/kopfik/petynkaddons-forever**

**Counts how many of chosen mobs (or players) you have killed, and keeps the numbers on the screen like the quest tracker.**

Kill Counter is a World of Warcraft addon for the Forever client. Farming 15,000 raptors for a title, a reputation or just for fun? You tell Kill Counter what to count, and it counts every kill and shows the numbers on the screen, in the same style as your quest list:

```
Ravasaur
  - 13,204/15,000 (88%)
```

![Kill Counter: the counts on the screen (left, Compact) and the /kc list](docs/screenshot.png)

---

**Project status:** Early version (0.1).

**Transparency:** Kill Counter is written entirely by AI. All of the code and this documentation were produced by an AI coding assistant (Claude). The maintainer is not a programmer and did not write any of it by hand. His part was deciding what the addon should do, testing it in the game and reporting what was wrong. The code is one Lua file, kept readable and commented so that anyone can check it.

**License:** [MIT](LICENSE)

---

## Contents

- [The idea in one minute](#the-idea-in-one-minute)
- [Install](#install)
- [First setup, step by step](#first-setup-step-by-step)
- [Which kills count](#which-kills-count)
- [Three ways to say what to count](#three-ways-to-say-what-to-count)
- [The counts on the screen](#the-counts-on-the-screen)
- [The /kc window, piece by piece](#the-kc-window-piece-by-piece)
- [Chat commands and macros](#chat-commands-and-macros)
- [Counts are never lost by accident](#counts-are-never-lost-by-accident)
- [Not in dungeons and raids](#not-in-dungeons-and-raids)
- [New version notice](#new-version-notice)
- [Questions and problems](#questions-and-problems)
- [Requirements](#requirements)

---

## The idea in one minute

1. You target a mob, for example a Ravasaur, type `/kc` and press **Add target**.
2. From now on every Ravasaur you kill adds one to the count.
3. The count is on the screen, under a **Kill Counter** bar, like a quest objective.
4. You can give it a goal (15,000). Then it shows `13,204/15,000 (88%)`, and when you reach the goal it turns grey with a green tick, like a finished quest.

On top of that, Kill Counter quietly counts **every** kind of mob you kill, even those you never added. They just are not on the screen. When you later decide you want to see one, its count is already there.

What Kill Counter is **not**:

- Not a damage meter or a combat log. It counts kills, nothing else.
- Not a counter for the whole server. It counts only kills by you and your group.

## Install

1. Download this repository (on the web page: Code / Download ZIP, then unpack it).
2. Copy the folder `KillCounter` (the one with `KillCounter.toc` inside) into `World of Warcraft/_forever_/Interface/AddOns/`.
3. Start the game, or log out to the character select screen and back in.
4. On the character screen, under **AddOns**, check that Kill Counter is enabled.

The counts are stored by the game in `WTF/Account/<account>/SavedVariables/KillCounter.lua`, not in the addon folder. You can replace the addon folder with a newer version and keep your counts. To move them to another computer, copy that file (with the game closed).

## First setup, step by step

1. Target the mob you want to count.
2. Type **`/kc`** in chat. The Kill Counter window opens.
3. Press **Add target**. The mob is now in the list with the **show** box ticked, and its count is on the screen.
4. Optional: type a number into the **goal** box of the line (for example `15000`) and press Enter.
5. Hold **Alt** and drag the counts on the screen to where you want them.
6. Close the window (Esc, the X, or a middle click on the window).

That is all. Go and kill things.

## Which kills count

- A kill counts when **you, your pet or anyone in your group or raid** lands the killing blow. The game tells addons about exactly these kills.
- A mob that you hit but a stranger finished off does **not** count. The game does not tell addons about it as your kill.
- One death is never counted twice, even when the game reports it more than once.
- Kills **in dungeons, raids and scenarios do not count** at all. See [Not in dungeons and raids](#not-in-dungeons-and-raids).
- Every character has **its own list and its own counts**.

## Three ways to say what to count

**1. By name.** `Ravasaur` counts every mob (or player) called exactly Ravasaur. Upper and lower case do not matter. This is what **Add target** does, and also what you get by typing a name into the **Add** line.

**2. By NPC ID.** A number, for example `6505`, counts only that one kind of mob, even if other mobs have the same name. The number is the one in the Wowhead link of the mob (`wowhead.com/classic/npc=6505` → `6505`). Type it into the **Add** line. The name shows up in the list as soon as you see the mob in the game.

**3. A group, with a `*`.** A `*` stands for "anything". `*Diemetradon*` counts Diemetradon, Elder Diemetradon, Young Diemetradon and every other name with Diemetradon in it, all together, as one line called **Diemetradon (All)**. A new group starts with the kills already counted for the single names in your list that it covers, so you do not start from zero.

A kill counts on **every** line it matches. A Young Diemetradon adds one to "Young Diemetradon" and one to "Diemetradon (All)" if both are in the list.

**Players** can be counted too: target a player and press **Add target**. Players go to their own section on the screen, **Player Kills**, with their faction flag.

## The counts on the screen

```
Kill Counter               [-]
  Mob Kills                [-]
    ☠ Ravasaur
      - 13,204/15,000 (88%)
  Player Kills             [-]
    ⚑ Somebody
      - 3
```

- **Kill Counter** is the top bar. Its button on the right folds everything up and opens it again. A **middle click** (pressing the mouse wheel) on it opens the `/kc` window.
- **Mob Kills** and **Player Kills** are the two sections. Each folds up on its own with its button. A section with nothing to show is left out.
- Only lines with the **show** box ticked are on the screen.
- **Compact** (in the window) puts the count on the same line as the name, at its right end. That is the layout in the screenshot.
- **Frame** (in the window) puts a window frame around the counts, with a gear button (opens `/kc`) and an X (hides the counts).
- **Move** the counts with **Alt + drag**. Without Alt they let all clicks through, so they never get in the way of the game world.
- The **icon** left of each name is a skull for a mob and the faction flag for a player. It can be changed per line, see below.

The **tooltip** of a mob or player in your list shows its count too (when you hover over it in the world), also for lines that are not on the screen.

## The /kc window, piece by piece

Open it with **`/kc`** (also `/killcounter`) or with a middle click on the **Kill Counter** bar. Esc, the X or a middle click anywhere over the window closes it.

**Top line**

- **Add target** adds the name of your target, a mob or a player.
- **Search** (top right) shows only the lines whose name or NPC ID contains the typed text. The X in it clears it. The arrows are off while you search.

**The list.** The first line, **Add:**, adds a name, an NPC ID or a group with `*` (see [Three ways](#three-ways-to-say-what-to-count)). Every other line is one thing you count, from left to right:

| Part | What it does |
|---|---|
| show | Ticked = on the screen. Unticked = still counted, just not on the screen. Ticked lines are always at the top of the list, unticked ones under them. |
| Name | What is counted. A grey `(ID 6505)` means it is counted by NPC ID. |
| Icon | The icon left of the name on the screen. Click it to choose: automatic (skull for mobs, faction flag for players), a raid marker, or none. |
| kills | The count. |
| goal | Optional. With a goal the count shows as `count/goal (percent)`. Empty it to show just the count. |
| Arrows | Move the line up or down (also on the screen). They move a line only among the ticked lines, or among the unticked ones. |
| Reset | Sets the count to 0. It asks first. |
| Remove | Takes the line out of the list. The count is **kept** (see [below](#counts-are-never-lost-by-accident)). |

**Bottom line**

- **Frame**, **Compact**: see [The counts on the screen](#the-counts-on-the-screen).
- **Hide** hides the counts on the screen. The lines keep their show ticks, so unticking Hide brings everything back as it was.
- **Sort A-Z** puts the list in alphabetical order (ticked and unticked lines each on their own). The arrows can change it afterwards.
- **Sort by kills** keeps the list ordered by kills, most first, also on the screen. While it is on, the button stays lit and the arrows are off. Click it again, or **Sort A-Z**, to turn it off.

## Chat commands and macros

| Command | What it does |
|---|---|
| `/kc` | Opens or closes the window. |
| `/kc add` | Adds your target. |
| `/kc add Ravasaur` | Adds a name. Also `/kc add 6505` (NPC ID) or `/kc add *Diemetradon*` (group). |
| `/kc hide` / `/kc show` | Hides or shows the counts on the screen, like the **Hide** box. |
| `/kc debug` | Writes every kill and death the addon sees into the chat. For finding out why something did not count. Again to switch it off. |

All of them work from a macro, for example a button with `/kc add` to add whatever you are targeting.

## Counts are never lost by accident

- **Remove** keeps the count. Add the same line again and the count comes back.
- **Reset** is the only thing that sets a count to 0, and it asks first.
- **Mobs killed for the first time are added by themselves**, unticked, at the top of the unticked lines. So everything you kill is counted from the very first kill, and you can tick it any time later.
- A line you removed is **never added again by itself**, only by hand. Players are never added by themselves.

## Not in dungeons and raids

In dungeons, raids and scenarios the game hides the names of mobs from addons, so Kill Counter cannot tell what died. There:

- nothing is counted, and **Add target** cannot read the name;
- the counts leave the screen, with a line in the chat;
- they come back by themselves when you leave.

Battlegrounds and arenas are not affected.

## New version notice

When someone in your guild or in your group has a newer Kill Counter than you, you get one line in the chat, once per session:

```
Kill Counter: a newer version 0.3 is out (you have 0.2). Download it from https://github.com/kopfik/killcounter-forever
```

How it works: after login, Kill Counter tells its version number to the other copies of Kill Counter in your guild, and when you join a group also to those in it (party, raid), in a hidden addon message (players do not see these in the chat). Whoever has a newer one tells it back. Nothing is downloaded or installed by itself, the game does not let addons do that. You update the same way as you installed it.

This works only in a guild or a group, and only from version 0.2 on (in a group from version 0.3 on): older versions do not take part.

## Questions and problems

**I killed a mob and the count did not go up.**
Did someone outside your group land the killing blow? Then it is not your kill for the game. Were you in a dungeon? Then nothing counts. Is the name exactly the same (for example "Elder Ravasaur" is not "Ravasaur")? Use a group with `*` for that. To see what the addon sees, type `/kc debug` and kill another one.

**There is a lot of stuff in my list I never added.**
Those are the mobs added by themselves on the first kill. They are unticked, so they are not on the screen. Remove what you do not care about. Removed lines do not come back by themselves.

**The counts are not on the screen.**
Is at least one line ticked? Is **Hide** ticked? Are you in a dungeon? Is the top bar folded up (click its button)?

**I want the same mob counted on two characters together.**
Not possible. Every character has its own counts.

**Can I move my counts to another computer?**
Copy the file `WTF/Account/<account>/SavedVariables/KillCounter.lua` to the same place on the other computer (with the game closed). There is no export / import text.

## Requirements

- World of Warcraft, Forever client (interface 16001).
- No other addons or libraries.
