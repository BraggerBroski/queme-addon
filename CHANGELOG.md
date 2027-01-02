# Que Me

## v1.1.3
### New
- **Reputation gained per battleground.** The History tab has a Rep column next to Honor, a total and average at the top, and the faction's name when you point at a game. It starts with your next battleground; games already in your history show a dash.

### Fixed
- **Numbers cut off on the History tab.** Honor and reputation totals have their own line, so the filter buttons no longer cover them, and the button on each game fits its text.

## v1.1.2
### New
- **Choose which battlegrounds show enemy frames.** BG Tools, Enemy frames: turn them on or off separately for 10v10 (Warsong Gulch), 15v15 (Arathi Basin, Darkspear Islands) and 40v40 (Alterac Valley). All three start on.

### Fixed
- **Alterac Valley timers showed a "?".** Timers now show the base's own map icon, such as a tower or a graveyard.
- Alterac Valley timers that were gray because Que Me couldn't tell who was attacking now take their side from the map icon.

## v1.1.1
### Changed
- **Click a flag carrier to target them.** Flag carriers now have their own two rows (Alliance carrier, Horde carrier) that target the player when clicked, the same way the enemy frames do. Shift-click one to tell your raid who has the flag. The game doesn't let addons change who a click targets during combat, so if the carrier changes while you're fighting, the row says "(after combat)" until your combat ends. Move the rows with Options, Move bars.
- **Shift-click a base timer to post it straight to raid chat.** No window pops up any more. Callouts go to your raid (or party), and to battleground chat only when you're not in a group of your own. Que Me now always tries to post on your click, even when the game says chat is restricted. If the game still refuses, you get one line in your own chat and nothing else.

## v1.1.0
### New
- **Synced Queue: two groups, one battleground.** On the new Synced Queue tab the two party leaders link up (type a name or use your target; if you name someone who isn't the leader, Que Me asks their leader). Both press I'm ready, a countdown starts for both, and you queue at the same moment.
- **Take it or drop it.** When a queue pops, Que Me compares it with the other group's and tells everyone in both groups TAKE IT or DROP IT, with a banner, a sound and the reason. Players without Que Me don't see the banner, so the leader gets a Tell party button.
- The game doesn't show which battleground a queue is for, so the call goes by how close together the two queues popped (3 seconds, or set it to 2, 5 or 10). Once you're in, Que Me tells you whether the other group is on your team.
- New commands: `/qm sync`, `/qm sync <leader's name>`, `/qm sync go` and `/qm sync stop`.

## v1.0.2
### Fixed
- **"attempt to perform arithmetic on a secret number value" from the chat settings window.** After joining its hidden channel, Que Me also took that channel out of each chat window, which changed data the game's own chat settings use. The game then blamed Que Me each time those settings refreshed. Que Me no longer touches your chat windows or the chat settings window; the channel stays hidden by a chat filter, as before.
- **"attempt to perform arithmetic on field 'endAlpha'" from whisper tabs.** Opening the game's chat box from Que Me could make every whisper tab opened afterwards error as it faded. Que Me no longer opens the game's chat box.

### Changed
- The **W** (whisper) button opens a small Que Me window to type in, instead of the game's chat box.
- When the game refuses a base timer callout, Que Me shows it ready to copy (Ctrl+C, then paste it in chat) instead of putting it in your chat box.

## v1.0.1
### Fixed
- **Still no base timers in Arathi Basin.** On WoW Forever each Arathi Basin base swaps its map marker for a new one every time it is assaulted or taken, so Que Me saw a brand-new base instead of a change and never started a countdown. Bases are now followed by name (or by where they are on the map), so assaults start a timer again.

## v1.0.0
The first full release of Que Me, with everything from the v0.7 betas.

### New
- **Write your own invite message.** Options, Invite message: the whisper players without Que Me get when you invite them from chat or the Group Finder. `{bg}` becomes the battlegrounds you queue and `{tip}` your tip. A preview under the box shows exactly what gets sent. The Default button (or `/qm invitemsg reset`) puts the default back, and `/qm invitemsg <text>` sets it from chat.

### Changed
- **Shorter default invite message**, with Que Me as a small tag at the end instead of an ad: "Invited you to my Warsong Gulch group. I'll queue us, stay where you are. - Que Me". The tag is left off when your own message already says Que Me, or when "Mention Que Me" is off in Options.

### Fixed
- **"Interface action blocked" when your queue group filled up.** Taking your Que Me listing down when the group was full sent hidden text to the Que Me channel from the group-change event, which the game only allows from a click. Que Me now never sends channel text, or searches the Group Finder, from an event or timer, whatever path it takes there. Clicks and typed commands still can.

## v0.7.3
### Fixed
- **Clicking or shift-clicking a base timer didn't post to chat.** If the game refused the post, Que Me dropped it without a word. Now, when the game blocks addon chat (it can during a battleground), the callout goes into your chat box already set to battleground chat, so pressing Enter sends it. Timer rows also no longer start a drag when the mouse moves a little during a click, which ate the click. Move the bar with Options, Move bars, or by its top edge.
- **No base timers in Arathi Basin.** On WoW Forever, Arathi Basin draws its bases from named pictures instead of icon numbers, and Que Me only followed icon numbers. It now follows both, and falls back to Arathi Basin's own map when the game doesn't say which map you're on.
- An error while reading bases or the score now shows in `/qm errors` instead of being skipped silently.
- New `/qm bgdebug`: lists the base markers Que Me can see in the battleground you're in, for a bug report.

## v0.7.2
### Fixed
- **Invites stuck as "waiting" in Be the Queuer.** When someone you invite is already in another group, declines, or never answers, Que Me now takes them out of Your Group's waiting slots and puts them back in the list with a tag saying why: "In a group", "Declined" or "No answer" (after about two minutes). It reads the game's own messages, so it works in every language.
- If the player you invited is already in your group, or joins before you press Start queuing, they now show as in your group instead of waiting.
- Posting again in chat no longer resets a player you've invited.

## v0.7.1
### Fixed
- **"Interface action blocked" after a /reload while queuing.** Picking your queue group back up after a reload sent hidden text to the Que Me channel from a timer, which the game only allows from a click. It now waits for your next click.
- **One protected action per click.** Start queuing and Sign me up now search the Group Finder first and only then send to the channel, and Que Me never tries a second protected action in the same click, so neither gets blocked.
- **"attempt to perform boolean test on field 'isDelisted' (a secret boolean value)".** The Group Finder can hide a listing's details from addons. Que Me now reads only what it's allowed to and skips listings it can't read, instead of erroring.

## v0.7.0
### New
- **Achievements tab.** Every achievement as a tile with its icon, what it takes, your progress bar ("1 / 25") or the day you unlocked it. Filter by All, General or a battleground. Picking a battleground shows your record there: games, wins, win rate and your best in one game (flag captures, bases assaulted, graveyards and towers...). The sidebar shows how many you have.
- **30 new achievements, 52 in all.** Seven for each battleground:
  - Warsong Gulch: Gulch Victor, Warsong Veteran (25 wins), Flag Runner, Hat Trick (3 caps in one game), Not on My Watch (5 returns), Gulch Butcher (10 killing blows), Ghost of the Gulch (win without dying).
  - Arathi Basin: Basin Victor, Arathi Veteran, Assault!, Land Grab (3 bases assaulted), Hold the Line (3 defended), Basin Brawler, Field Hospital (top healer).
  - Darkspear Islands: Island Victor, Darkspear Veteran, Islander (score an objective), Island Conqueror (5 in one game), Headhunter, Voodoo Fury (top damage), Untouchable Islander.
  - Alterac Valley: Alterac Victor, Lord of the Valley (10 wins), Grave Robber, Tower Toppler, Bulwark (3 defended), Meat Grinder (100 HKs), Avalanche (500k damage).
  - General: Conqueror (50 wins) and Warmonger (250 wins).
- Que Me now reads your objective columns from the scoreboard (flag captures and returns, bases, graveyards and towers assaulted or defended), in any language, and keeps them in your history.
- Battlegrounds already in your History count towards the new battleground achievements the first time you log in, so wins and killing blows carry over. Objective ones start from your next game.
- **Welcome guide.** The first time Que Me loads, a one-page guide explains Be the Queuer and Find a Queuer, with buttons straight to either. Open it again from Options or with `/qm welcome`.
- **Version check.** Que Me tells your group which version it runs when someone joins, and says it on the hidden channel when you log in. If a group member has a newer Que Me, you get one line in chat and the window shows "v0.7.x is out" next to your version. Outside your group it takes two different players with the newer version, so one person can't fake it. `/qm version` lists the versions Que Me has heard.
- **More options:** turn the raid-warning alerts off (chat and sound still come), and turn off the automatic Group Finder search when you open Find a Queuer or Be the Queuer. The sound option now also covers the window flash.

### Changed
- The General tab's achievements card shows your latest unlocks and the ones you're closest to, a "Next up" line, and a See all button. Profiles show one row of achievement icons with the count beside it.

### Fixed
- **Stability in battlegrounds and combat.** Every Que Me event handler, timer, tooltip line and right-click menu entry now runs behind an error guard. If the game hands Que Me something it can't read (a hidden "secret" value in a battleground, a unit that just left), that one update is skipped instead of breaking the rest of Que Me or popping an error every quarter second. Que Me says so once in chat, and `/qm errors` (or Options, Show errors) lists what happened for a bug report.
- Chat and addon messages, group members, queue status and the battleground winner are checked for hidden values before Que Me reads them. Que Me's chat filters can no longer error inside the chat window.

## v0.6.1
### Fixed
- **Group Finder players still needed the Group Finder window open.** WoW Forever allows an addon only one protected action per click, and Que Me's search tried a second form after the first was refused, so the real search was always blocked. Que Me now makes one search, in the form Forever accepts, before anything else in the click. It also asks the game for the Group Finder categories at login (the window normally does this), and remembers the battleground category between sessions.
- The top right of Find a Queuer and Be the Queuer now says when a search was blocked or the Group Finder was busy.
- **Opening Be the Queuer or Find a Queuer now searches right away**, without pressing Refresh. Que Me thought the Group Finder window was open whenever its browse pane had been shown once, and skipped the search.

### Changed
- **My Group** has the new look: a group card with class-colored slots, queue and listing status, the leader and teammates in sections with role, spec and Que Me tags, and thumbs up / down on each row.

## v0.6.0
### New
- **Redesigned Be the Queuer and Find a Queuer pages.** A setup card at the top with battleground toggle buttons, a filter bar (Everyone / Healers / DPS on Be the Queuer; All / Que Me / Group Finder / Chat on Find a Queuer, each with counts), "Only my BGs", "Has room", sort options, and a cleaner list.
- **Be the Queuer sorts players into sections:** In your group, Asked you, Signed up with Que Me, and Waiting in Group Finder & chat. Each row shows role, class, spec, battlegrounds, where they came from and how long they've waited. Your group shows as slots colored by class.
- **See who's waiting before you start.** Be the Queuer now lists every player looking for a queue even before you press Start queuing, with a banner such as "9 players in your bracket are waiting". Stop queuing no longer clears the list.
- **Spec from talents.** Que Me reads your talents, names your spec (for example "Holy 31/20/0") and sets Healer or DPS for you. Picking the other role by hand sticks. Your spec goes out with your sign-up, your "Ask for spot" and your queue listing.
- **Find a Queuer** shows how full each group is, its tip and note, and the queuer's class.

### Fixed
- **Group Finder players only appeared after you joined in.** Que Me now keeps Group Finder and chat players whether or not you're queuing, and searches the Group Finder on its own (quietly, at most every 30 seconds) whenever you open or click around these pages. The game only allows that search right after a click. The top right shows when the Group Finder was last checked.

## v0.5.5
### New
- **Honor per battleground in History.** Each battleground you finish now saves the honor you gained in it, the end-of-match bonus included (it keeps counting for 90 seconds after you leave, since the bonus can arrive late). History has an Honor column, hovering a game shows it, and the record at the top adds total honor and the average per game for the filter.
- **Session honor per hour** on the General tab, always shown next to your honor: "Session: +1,240, 620 per hour". The per-hour figure starts after 5 minutes.

### Fixed
- **"Queued the group" raid warning over and over.** A queuer queued for two battlegrounds told the group again on every queue update, as the two queues took turns. Now it's said once per queue, when it starts. Players on this version also ignore repeats of the same message for 5 minutes, so the spam stops even while the queuer is on an older version.

## v0.5.4
### New
- **Honor tracker** on the General tab: your honor against the 25,000 cap (with a warning when you're capped), honor gained since you logged in and per hour, and honorable kills today and lifetime.
- **Battleground marks** on the General tab: how many Warsong Gulch, Arathi Basin, Darkspear Islands and Alterac Valley marks you hold, bags and bank together. Hover one for the item.
- **Tab targets enemy players only** (BG Tools, Battleground setup). In battlegrounds, the keys you use for Target Nearest Enemy (Tab) and Target Previous Enemy pick enemy players only, never a pet, totem or guardian. Your own key bindings aren't changed: it switches back when you leave the battleground or untick it. Off until you turn it on.

### Changed
- The Achievements card on the General tab is a little shorter to make room for Honor and marks.

### Fixed
- **Tooltip error: "bad argument #1 to 'UnitIsPlayer' … Secret values".** The game can hide which unit a tooltip is showing. Que Me's tooltip line now skips those. The right-click menu, gear inspect and player names got the same check.
- **"Sync.lua:129: attempt to call a nil value".** Sending a whole scoreboard to other Que Me players (after a match, and when catching up on matches you missed) used a helper that was removed in v0.3.5, so it had failed since then. It works again, so leaderboards fill in faster.
- **Scoreboard numbers the game still hides at the end of a match** are no longer recorded wrong. Que Me waits for them, and after 30 seconds records what it can read.

## v0.5.3
### Fixed
- **Enemy frames didn't show, with a "secret number value" error.** During a match the game now hides some numbers from addons, like scoreboard damage and healing, and sometimes enemy health and names. Que Me tried to compare them, which stopped the enemy frames before they were drawn. BG Tools now skips anything the game hides: enemy frames show, health bars still fill when the game lets them (without the % text), and healers are marked from any time their healing could be read. Base timers, the win prediction and flag carriers got the same protection.

## v0.5.2
### New
- **See the class of Group Finder players.** Players and groups found in the Group Finder now show a class icon and class-colored name, plus their level and role (Heal or DPS) when the Group Finder gives them, instead of "?". Players and queuers who use Que Me show their class icon too.

### Fixed
- **Group Finder players now leave the list when they delist.** Before, a player picked up from the Group Finder stayed in your Players list (and groups stayed in Find a Queuer) as long as the game kept its old search results around. Now every new battleground search replaces the Group Finder entries with what is listed right now, anyone the game marks as delisted is removed straight away, and entries that no search has shown for 5 minutes (players) or 10 minutes (groups) drop off. Players you already invited stay. Searching another category, like dungeons, doesn't touch your battleground list.

## v0.5.1
### Fixed
- **"C stack overflow" error in battlegrounds.** Enemy frames reset the scoreboard's faction filter every time the scoreboard updated, and that reset made the scoreboard update again, over and over. Que Me now only does that once per battleground, when the scoreboard is filtered to your own side and closed, and never while the scoreboard or the end-of-match results are open.

## v0.5.0
### New: BG Tools
A new **BG Tools** tab with tools for inside the battleground. Everything works in every client language: bases are followed on the map and names are matched against the scoreboard, not read from chat words.
- **Base timers.** A countdown on every base being assaulted in Arathi Basin, Alterac Valley and Darkspear Islands, colored by the side that will take it, soonest first. Darkspear Islands learns its capture time from the first base it sees taken. Click a timer to tell your team in battleground chat: "Que Me: Stables will be captured by Horde in 0:42". Click a flag carrier to call out who has the flag.
- **Win prediction.** From the score at the top of the screen: who reaches the end first, when, the final score, and how many bases you need to hold to win. Arathi Basin uses the known rates; other battlegrounds measure them while you play and remember them.
- **Flag carriers.** Who has the flag in Warsong Gulch and Darkspear Islands, and for how long.
- **Time to enter.** When a queue pops, a bar counts down how long you have to enter.
- **Enemy frames.** A bar per enemy player from the scoreboard, class colored, with healers marked. Click a bar to target them. Health shows whenever anyone on your team can see them, a number shows how many of your team target each one, a red edge shows who is targeting you, and a flag shows the carrier.
- **Battleground setup.** One click turns on settings that help in a battleground: enemy nameplates from the farthest distance the game allows, class colors, enemy totems, enemy names, target of target and a farther camera, plus optional ones like hiding pets and friendly nameplates. Pick the ones you want. **Restore mine** puts your own settings back, and they can go on and off by themselves as you enter and leave battlegrounds. Distances are only ever raised, never lowered.
- **Show and move frames** (or `/qm bgtest`) shows sample timers and enemy frames so you can drag them into place. `/qm bg` opens the tab.

## v0.4.3
### New
- **History tab.** Every battleground you finish with Que Me running is saved: when, which battleground, won or lost, your damage, healing, killing blows, honorable kills and deaths (with a #1 tag when you topped damage or healing), and whether it's verified on the leaderboard. The top shows your record for the filter: games, wins, losses, win rate, current and best streak, and averages. Filter by battleground and by all time, this week or the last 24 hours.
- **Scoreboards.** Click a battleground in History to see its full scoreboard, winners first. Click a player there to open their profile. Scoreboards are kept for 3 weeks, your history line for good (up to 500 games).
- Battlegrounds you played before this update show up too, as far back as Que Me still has their scoreboards. `/qm history` opens the tab.

## v0.4.2
### Fixed
- **Leaderboards stayed empty on Forever.** Two Que Me players in the same battleground have to agree on the scoreboard before it counts, and on Forever their clients could disagree: one showed "Bragger", the other "Bragger Broski", or one read the damage column a moment before the other. Matches are now matched on first names and the kill, honorable kill and death counts, so both players agree. Que Me also stopped adding the sender's surname as a "realm" to names in shared scoreboards.
- Matches you played on 0.4.0 or 0.4.1 that never got verified are offered again after you log in, so they can still count once your teammate has updated too.
- `/qm stats` now shows your last match's ID and who vouched for it, plus the match IDs heard from other players, to make problems like this easy to spot.

## v0.4.1
### Fixed
- **My Group showed "not in a Que Me group" while you were in one.** Right after logging in or a /reload, the game can report only your first name for a moment, and Que Me took that to mean you'd left your group. My Group now shows any party you're in, says when it was formed with Que Me, and lets you rate everyone in it.
- **A /reload while queuing no longer drops your queue group.** If you were the queuer in the last 10 minutes and you're still in a group, Que Me picks the group back up.

## v0.4.0
### New
- **My Group tab.** Shows your Que Me group: who's in it (queuer first), their role, level and whether they use Que Me, plus your queue status (queued, waiting time, popped, in a battleground). Queuers also see whether they're listed on Que Me and in the Group Finder. Click a player to open their profile.
- **Rate your group after each battleground.** When a battleground ends, a small window asks you to give each teammate a thumbs up or down once you're back outside. It goes on their Que Me reputation, and you can change your vote for a week. Turn it off on the My Group tab, or tick "Don't ask again for this group". `/qm rate` opens it any time, and `/qm group` opens the tab.
- Everyone in a Que Me group can now rate each other, not just the queuer and the players they picked.

### Changed
- **Your listing comes down when the group fills.** Que Me players stop seeing your group once it's full, and it comes back on its own if a spot opens. If you're also listed in the Group Finder, Que Me reminds you to remove that listing (the game doesn't let addons do it).

## v0.3.9

### Changed
- **Leaderboard overview.** Instead of a "Rank by" button, the Leaderboard opens on tiles for every board at once: Damage, Healing, Killing blows, Wins, Win rate and Honorable kills. Each tile shows this week's top 5 and your own place. Click a tile to see that whole board, and "All boards" to go back. The role, class, battleground and bracket filters apply to every tile.

## v0.3.8
### New
- **Achievements** on the General tab, in place of What's new: 22 personal battleground feats to show you try hard. For example: 100k / 200k / 400k damage in one battleground, 150k / 300k / 500k healing, 15 and 30 killing blows, 75 honorable kills, winning without dying, topping the scoreboard for damage, healing or killing blows, win streaks of 3, 5 and 10, winning every battleground, 10 and 100 battlegrounds played, a weekly award, forming 10 groups and 10 thumbs up. Hover an icon for what it takes and how close you are. You get an alert when one unlocks.
- **Win streak tracker and personal bests**: your current and best win streak, and your best damage, healing, killing blows and honorable kills in one battleground.
- Profiles show other players' achievements and best win streak.

### Changed
- **Reputation goes both ways.** Queuers can now give thumbs up or down to the players they picked, not just the other way round. The profile card is now called Reputation.
- What's new is no longer on the General tab (it didn't fit). Release notes stay on the CurseForge page.

## v0.3.7
### Fixed
- **"Bragger Broski-Broski" is gone for good.** On the live Forever client the game reports the surname in a different place than Que Me expected, so 0.3.5 didn't notice it was running on Forever and kept adding the surname as a realm. Que Me now recognises the Forever client directly and never adds a "-Name" to anyone. Clicking your own character, whispers, invites and profile requests all use the full first and last name.
- Names saved with the extra "-Surname" are cleaned up, and leaderboard stats saved with those names are cleared once (your queuer counts are kept).

## v0.3.6
### New
- **Share my rank** on the Leaderboard: posts your place on the board you're looking at, like "#1 in healing this week (900k): Healers, Alterac Valley, level 60", to guild, party or battleground chat.
- **Share award** on your profile: posts your latest weekly award, like "Top Healer for the week of Dec 16, level 50-59".
- **Tell my guild** on the General tab, and `/qm guild`: posts a short note to guild chat about what Que Me does. Que Me works best when your guildmates have it too.
- Whispers to queuers without Que Me, and invites to players found in chat or the Group Finder, now carry a short "Que Me (free addon on CurseForge)" line. An invite comes with a one-line whisper saying which battlegrounds you're queuing. Turn it off in Options; with it off, invites go out on their own as before.

### Good to know
- Que Me never posts to chat on its own. Share windows show the exact message first, and nothing is sent until you pick guild, party or battleground.

## v0.3.5
### Fixed
- **WoW Forever first and last names.** Que Me treated the surname as a realm, so names showed as "Bragger Broski-Broski", whispers and invites went to players who don't exist, and players looked like strangers to their own profile. Names are now kept whole ("Bragger Broski") everywhere: lists, profiles, whispers, invites, the leaderboard, gear and messages between Que Me users. `/qm profile first last` and the profile search take full names.
- Chat from players with a surname is read again (0.3.3 wrongly skipped names with a space). Pets and NPCs are still ignored.
- Because the old data used the wrong names, leaderboard stats from before this update are cleared once. Your queuer counts (groups formed, queues popped, tips) are kept.

## v0.3.4
### Fixed
- **List in Group Finder** no longer asks you to paste: the game blocks pasting into the Group Finder description. It now shows a short line to type instead (like "Que Me queuer: AB, need 3, tip 5g"). The description is optional, and Que Me users see your listing either way.

## v0.3.3
### Fixed
- Odd names (with spaces, like "Blamethe Pet-Broski") showing up as chat sign-ups on Be the Queuer. Que Me now only reads chat from real players, not pets, NPCs or community names.
- Profiles of players who don't use Que Me no longer look broken: they say "Not using Que Me", show what the player posted, and point you to Inspect for their gear.
- The version showed as "vv0.3.2-beta".
- Names showed your own realm after them (like "-Broski"). Your realm is now left off; other realms still show.

### Changed
- **List in Group Finder** replaces Post to LFG on the Be the Queuer tab. Instead of posting in the LookingForGroup channel, it helps you list your group under Battlegrounds in the Group Finder: it writes the description (battlegrounds, level, group size, how many more you need, your tip and a line about Que Me), selected and ready to copy, with the steps to paste it. The button shows "Listed in Group Finder" once your listing is up.
- The game only lets its own Group Finder window create listings and fill in their description, so Que Me can't list you on its own. Doing it any other way would break the Group Finder's List button.

## v0.3.2
### New
- **Post to LFG** button on the Be the Queuer tab. While you're queuing, one click posts your group in the LookingForGroup channel: battlegrounds, level, group size, how many more you need and your tip, plus a line pointing people to the Que Me addon. Hover the button to see the exact message. It can be used once every 90 seconds so nobody gets reported for spam. The game only allows chat posts from a click, so it never posts on its own.
- Other Que Me users see these posts as a queuer listing (from chat), the same as any other queue post.

## v0.3.1
New look, a General tab, and your character on profiles.

### New
- **General tab** (opens first): quick options (role, sign up, auto-accept, sound, minimap, hide profile), your week at a glance (games, win rate, item level, damage, healing, killing blows, leaderboard rank) and what's new.
- **Character model on profiles**: the player is shown wearing their gear between the gear columns. Drag to rotate, scroll to zoom. Players close by are shown exactly as they look; others are drawn from the gear their Que Me shares.
- **New look**: dark panels, bronze borders, gold headings and a gold title plate. Profile sections are now cards.

## v0.3.0
New look, and gear on profiles.

### New
- **Sidebar tabs**: the window is bigger and the buttons along the top are now tabs down the left side: Find a Queuer, Be the Queuer, Leaderboard, Profiles and Options. Tabs show what needs you (new requests, your group size, "Picked!"), and the bottom of the sidebar shows whether you're queuing or signed up. Click your name there to open your own profile.
- **Profiles tab**: profiles open inside the main window instead of a separate one. Look anyone up by name, or press Me or Target.
- **Gear on profiles**: see what other players are wearing, laid out like the character window, with item quality, item level on each slot and the average item level. Hover an item for its tooltip, shift-click to link it in chat, ctrl-click to try it on.
- Que Me users share their gear with each other automatically (a few seconds after you change gear). Players without Que Me can be inspected when they're close by: target them or group with them and press Inspect.
- Click any player in the Find, Queuer or Leaderboard lists to open their profile.

### Changed
- Hiding your profile also hides your gear.

## v0.2.0
Leaderboard and player profiles.

### New
- **Leaderboard tab**: this week's battleground stats for everyone in matches with Que Me users. Rank by damage, healing, killing blows, wins or win ratio, and filter by role (Healer or DPS), class, battleground and level bracket. Resets at the weekly reset.
- Stats come from the end-of-match scoreboard and are shared between Que Me users across the realm, on every layer. A match only counts once at least 2 Que Me players in it report the same scoreboard, so one edited copy can't add fake stats. You can raise this to 5 in Options.
- Missed matches while you were offline? Que Me asks other users for them about 30 seconds after you log in, or press **Sync now**.
- **Player profiles**: this week's record, stats for each battleground, favourite battleground, usual role, win streak and weekly award badges.
- **Queuer reputation** on profiles: groups formed, queues popped, tips received, and thumbs up or down from players the queuer picked.
- **Weekly awards**: Top Healer, Most Killing Blows and Best Win Rate (10+ games) in each bracket, shown as badges.
- Hover over a player to see their Que Me record in the tooltip, or right-click them and choose **Que Me profile**. `/qm profile` works on your target or a name.
- **Hide my profile** in Options takes you off the leaderboard. Unhiding starts your leaderboard stats from zero.
- New commands: `/qm board`, `/qm profile [name]`, `/qm stats`.

## v0.1.0
First test version.

### New
- **Be the Queuer**: choose the battlegrounds you'll queue (Warsong Gulch, Arathi Basin, Darkspear Islands, Alterac Valley), set how many people you want (2 to 40) and an optional tip. See everyone who signed up or asked you for a spot, filter by Healers or DPS, and pick or decline each one.
- **Que Me**: sign up as Healer or DPS for the battlegrounds you want, see the queuers for your level bracket, and ask any of them for a spot. When you're picked you get an alert and the invite is accepted for you.
- Your group gets an alert when the queuer has queued.
- Works across layers: Que Me players find each other through a hidden channel, whispers and guild.
- Reads Group Finder battleground listings in every language, and queue posts in public chat in English, German, French, Spanish, Portuguese, Italian, Russian, Korean and Chinese.
- Minimap button (left-click opens, right-click goes to Be the Queuer). `/qm minimap` hides it.
