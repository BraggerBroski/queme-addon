# Que Me (WoW Forever addon)

Lets players who can't stand at a battlemaster get queued by someone who can.

## Install
1. Unzip the test zip (for example `QueMe-v0.1.0-test.zip`) into `World of Warcraft\_forever_\Interface\AddOns\`, so you end up with `AddOns\QueMe\QueMe.toc`.
2. Restart the game or `/reload`. Open with `/qm` or the minimap banner button. The tabs are down the left side of the window.

## Two ways to use it
**Be the Queuer** (you're at a battlemaster or a world queue point)
- Tick the battlegrounds you'll queue, set **Max people** (2-40, raid above 5) and an optional **tip** in gold.
- The list shows everyone waiting for a queue (same faction and bracket) even before you start: Que Me sign-ups, Group Finder and chat. Press **Start queuing** to pick them.
- Sections: In your group, Asked you, Signed up with Que Me, Waiting in Group Finder & chat. Filter by Healers / DPS, press **Pick** to invite, **x** to pass. Then press *Join as Group* at the battlemaster.
- Your party gets a "queued" alert when the queue starts.

**Find a Queuer (Que Me)**
- Your role is set from your talents (the tree with the most points); pick the other one if you play it anyway. Choose your battlegrounds, then **Sign me up**.
- Queuers show in the list with their BGs, bracket, group size and tip. **Ask spot** sends a request; when picked you get an alert (with the tip, if any) and the invite is accepted for you.

## Synced queue (two groups, one battleground)
- **Synced Queue** tab, or `/qm sync <leader's name>`: links the two party leaders by addon whisper. `/qm sync go` starts the countdown and `/qm sync stop` ends the link.
- When a queue pops, both groups get TAKE IT (both popped within 3 seconds, adjustable) or DROP IT. The leader who sent the invite makes the call for both groups; leaders pass it to their party in a group addon message.
- The Forever client gives addons no battleground instance number for a popped queue, so this is a judgement from timing. Two groups can pop together for different battlegrounds. After you enter, Que Me looks for the other leader on your team.
- Que Me never joins, enters or leaves a queue. Those stay clicks on the game's own buttons.
- `lua5.1 tests/premade_test.lua .` runs two leaders and two members through linking, the countdown and every take/drop case.

## Where listings come from
- **Que Me users**: a hidden `QueMeNet` channel, whispers and guild. All are realm-wide, so they work across layers.
- **Group Finder**: battleground listings (and any listing whose title or comment mentions a BG), with the language filter set to every language. Que Me searches on its own, at most every 30 seconds, when you open or click around Find a Queuer and Be the Queuer (the game only allows a search right after a click). Press **Refresh** to search now, or search in the Group Finder yourself and Que Me reads the results.
- **Chat**: posts in any public channel that mention a BG and queuing, in English, German, French, Spanish, Portuguese, Italian, Russian, Korean and Chinese. Non-addon players get a **Whisper** / **Invite** button.

## Leaderboard and profiles
- After each battleground, every Que Me player in it records the final scoreboard. One of them shares it on the hidden channel; the others send a short "I saw this too". A match counts once 2 or more Que Me players report the same scoreboard (Options: 2 to 5).
- The **Leaderboard** tab ranks this week's verified matches by damage, healing, killing blows, wins or win ratio, filtered by role, class, battleground and bracket. Weeks follow the game's weekly reset (Tuesday on US realms).
- The **Profiles** tab (click any player in a list, the tooltip line's right-click menu entry, or `/qm profile`) shows per-battleground stats, queuer reputation, weekly awards and **gear**.
- Gear: Que Me users share what they're wearing automatically. Players without the addon can be inspected when they're close by (target or group with them, then Inspect). Hiding your profile hides your gear too.
- **Hide my profile** takes you off the board; unhiding starts your board stats from zero.
- **Share my rank** (Leaderboard) and **Share award** (your profile) post your place or your latest award to guild, party or battleground chat. You see the exact message first.
- Leaderboard data needs addon messages in the hidden channel; in "text mode" it falls back to guild only.

## BG Tools
The **BG Tools** tab has tools for inside the battleground:
- **Base timers**: a countdown on each base being taken, colored by the side that takes it. Click one to tell your team in battleground chat ("Que Me: Stables will be captured by Horde in 0:42").
- **Win prediction**: who wins, when, the final score and how many bases you need.
- **Flag carriers** in Warsong Gulch and Darkspear Islands, and a countdown to enter a popped queue.
- **Enemy frames**: one bar per enemy from the scoreboard. Click to target. Shows last seen health, healers, how many of your team target each enemy, who targets you and the flag carrier. Turn them on or off for 10v10, 15v15 and 40v40 separately.
- **Battleground setup**: one click for max nameplate distance, class colors, enemy totems and more. **Restore mine** puts yours back; it can also switch on and off as you enter and leave battlegrounds.
- **Tab targets enemy players only**: in battlegrounds Tab skips pets, totems and guardians (optional, your bindings aren't changed).
- **Show and move frames** (`/qm bgtest`) shows samples so you can place the frames.

## Honor and marks
The General tab shows your honor against the cap, honor gained this session and per hour, honorable kills, and your Warsong Gulch, Arathi Basin, Darkspear Islands and Alterac Valley marks (bags and bank).

## Sharing
- Que Me never posts to chat on its own. Every message comes from a button you press or a command you type.
- **Tell my guild** (General tab) or `/qm guild` posts a short note about Que Me to guild chat. Que Me works best when the people around you have it too.
- Whispers and invites to players without Que Me carry a short "Que Me (free addon on CurseForge)" line, so they know where the invite came from. Turn it off in Options.

## Commands
`/qm` open · `/qm host` · `/qm find` · `/qm board` · `/qm bg` · `/qm bgtest` · `/qm bgsetup` · `/qm bgrestore` · `/qm profile [name]` · `/qm stats` · `/qm scan` · `/qm stop` · `/qm status` · `/qm guild` · `/qm minimap` · `/qm welcome` · `/qm version` · `/qm errors`

## Tests
`lua5.1 tests/test.lua .` runs three simulated clients through a match, verification, catch-up, hide/unhide, ratings, awards and gear sharing. `lua5.1 tests/groupfinder_test.lua .` checks that delisted Group Finder players leave the list. `lua5.1 tests/queuer_test.lua .` checks specs from talents, that waiting players show before you start queuing, and that invites which fail or go unanswered stop showing as waiting. `lua5.1 tests/release_test.lua .` checks the version check, the error guard, hidden chat values and the alert options. `lua5.1 tests/chat_test.lua .` checks that joining the Que Me channel leaves the game's chat windows alone. It stubs the game API, so it is not a substitute for testing in game.

## Known limits
- Forever's patch notes say addon messages in custom channels were being re-enabled in Update 1. If your server still blocks them, `/qm status` shows "text mode": button presses then send hidden tagged text instead, and whispers still carry requests and picks.
- Darkspear Islands names in non-English clients are unverified guesses (marked in `Keywords.lua`); the English name and "DI" always work.
- The tip is a request only; payment is by trade, on the honor system.

## Releases
- Every push to `main` builds a test copy (Actions, "Package and release", artifact `QueMe`). Nothing goes to CurseForge.
- To upload: Actions, "Package and release", Run workflow, type the version (e.g. `0.1.0`) and pick beta or release. Add a heading for that version to `CHANGELOG.md` first, since it becomes the CurseForge changelog.
- Before the first upload: the project ID (1885420) is already in both TOCs; add the `CF_API_TOKEN` repository secret.
- Copies installed straight from the repository show "dev build" instead of a version number.

## License
MIT, see `LICENSE`.
