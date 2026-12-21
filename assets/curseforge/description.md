![Que Me: get into battlegrounds from anywhere, then win them](https://raw.githubusercontent.com/BraggerBroski/queme-addon/main/assets/curseforge/v0.5/QueMe-1-hero.png)

# Que Me

Only the person who queues for a battleground has to be at a battlemaster. **Que Me** links that person with everyone else who wants in, so you can quest, farm or level while someone else queues for you. Once you're inside, **BG Tools** track bases, flags and enemies so your team knows what's coming.

**New in 0.5: BG Tools.** Base timers with one-click callouts, win prediction, flag carriers, enemy frames and a one-click battleground setup.

## How it works

![How it works: Be the Queuer or Que Me](https://raw.githubusercontent.com/BraggerBroski/queme-addon/main/assets/curseforge/v0.5/QueMe-2-how-it-works.png)

**Be the Queuer**
- Pick the battlegrounds you're queuing: Warsong Gulch, Arathi Basin, Darkspear Islands, Alterac Valley
- Set the most players you'll take (2 to 40) and ask for an optional gold tip
- See everyone who signed up, with their role, level and class, filter to Healers or DPS, and pick who you want
- **List in Group Finder** writes a short line for your Group Finder listing, so players without Que Me can find you too
- Your listing comes down by itself when the group is full

**Que Me**
- Choose Healer or DPS and the battlegrounds you want
- Browse the queuers with their bracket, open spots and tip
- When a queuer picks you, you get an alert and their invite is accepted automatically

## Finds players everywhere

![Finds players on every layer, in the Group Finder and in public chat](https://raw.githubusercontent.com/BraggerBroski/queme-addon/main/assets/curseforge/v0.5/QueMe-3-finds-players.png)

- Que Me users find each other across every layer of the realm
- Reads battleground listings in the Group Finder with all languages turned on
- Picks up queue posts in public chat in English, German, French, Spanish, Portuguese, Italian, Russian, Korean and Chinese
- Players without the addon get a Whisper or Invite button
- Works with WoW Forever's first and last names

## BG Tools (new)

![Base timers, win prediction and flag carriers](https://raw.githubusercontent.com/BraggerBroski/queme-addon/main/assets/curseforge/v0.5/QueMe-4-bg-timers.png)

- **Base timers:** a countdown on every base being assaulted in Arathi Basin, Alterac Valley and Darkspear Islands, colored by the side that will take it, soonest first
- **Call it out:** click a timer to tell your team in battleground chat, like "Que Me: Stables will be captured by Horde in 0:42". Click a flag carrier to call out who has the flag.
- **Win prediction:** who reaches the end first, when, the final score, and how many bases you need to hold to win
- **Flag carriers:** who has the flag in Warsong Gulch and Darkspear Islands, and for how long
- **Time to enter:** a countdown bar when your queue pops

![Enemy frames and battleground setup](https://raw.githubusercontent.com/BraggerBroski/queme-addon/main/assets/curseforge/v0.5/QueMe-5-enemy-frames.png)

- **Enemy frames:** a class-colored bar for every enemy player, with healers marked. Click a bar to target them. Health shows whenever anyone on your team can see them, a number shows how many of your team are targeting each one, a red edge shows who is targeting you, and a flag marks the carrier.
- **Battleground setup:** one click turns on settings that help in battlegrounds: enemy nameplates from the farthest distance the game allows, class colors, enemy totems and names, target of target and a farther camera. Optional extras hide pets and friendly nameplates.
- **Restore mine** puts your own settings back, and Que Me can switch them on and off by itself as you enter and leave battlegrounds
- Everything works in every client language
- `/qm bgtest` shows sample frames so you can drag them into place

## Weekly leaderboards

![Weekly leaderboard tiles and Share my rank](https://raw.githubusercontent.com/BraggerBroski/queme-addon/main/assets/curseforge/v0.5/QueMe-6-leaderboards.png)

- Tiles for every board at once: Damage, Healing, Killing blows, Wins, Win rate and Honorable kills, each with the top 5 and your own place
- Filter by role, class, battleground and level bracket. Resets every week.
- Stats come from the end-of-match scoreboard. A match only counts once at least 2 Que Me players in it report the same result, so one edited copy can't add fake stats. You can raise this to 5 in Options.
- Missed matches while you were offline are synced from other users after you log in
- Weekly awards in every bracket: **Top Healer**, **Most Killing Blows** and **Best Win Rate**
- **Share my rank** posts your place to guild, party or battleground chat

## Profiles, gear and achievements

![Player profile with gear, achievements, reputation and personal bests](https://raw.githubusercontent.com/BraggerBroski/queme-addon/main/assets/curseforge/v0.5/QueMe-7-profiles.png)

- See a player's **gear** laid out like the character window, with item levels and their character shown wearing it
- Stats for each battleground, favourite battleground, usual role and weekly award badges
- **Achievements:** 22 battleground feats, from 400k damage in one match to winning without dying and 10-win streaks
- **Personal bests** and your current and best win streak
- **Reputation** both ways: groups formed, queues popped, tips received, and thumbs up or down from teammates
- Hover over a player for their Que Me record, right-click them and choose **Que Me profile**, or type `/qm profile`
- **Hide my profile** in Options takes you off the leaderboard and hides your gear

## My Group and History

![My Group, Rate your group and History](https://raw.githubusercontent.com/BraggerBroski/queme-addon/main/assets/curseforge/v0.5/QueMe-8-group-history.png)

- **My Group:** who's in your group, their role and level, and your queue status from queued to popped
- **Rate your group:** after each battleground, give each teammate a thumbs up or down. You can change your vote for a week, or turn it off.
- **History:** every battleground you finish is saved with the result, your damage, healing, killing blows and deaths, plus your record, win rate and streaks. Click one to see its full scoreboard.

## Getting started

Type `/qm` or click the minimap button. Left-click opens the window, and right-click goes straight to Be the Queuer.

| Command | What it does |
|---|---|
| `/qm` | Open Que Me |
| `/qm host` | Be the Queuer |
| `/qm find` | Find a queuer |
| `/qm group` | My Group |
| `/qm rate` | Rate your group |
| `/qm bg` | BG Tools |
| `/qm bgtest` | Show sample frames to move them |
| `/qm bgsetup` / `/qm bgrestore` | Turn on battleground settings / put yours back |
| `/qm board` | Weekly leaderboards |
| `/qm history` | Your battleground history |
| `/qm profile [name]` | Profile of your target or a player |
| `/qm guild` | Tell your guild about Que Me |
| `/qm minimap` | Show or hide the minimap button |

## Good to know

- Que Me never posts to chat on its own. Every message comes from a button you press or a command you type.
- The tip is a request only. Payment is by trade, on the honor system.

## Beta

Que Me is new. Please report bugs and anything that doesn't work on your client in the comments.

*Images on this page are illustrations made for Que Me. Player names and numbers are examples.*
