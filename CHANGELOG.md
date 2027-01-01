# Changelog

## v0.3.27

Changed, after a day of play with it:

- **The mount zoom remembers both cameras exactly.** 0.3.26 moved the camera out by an amount when you mounted and back by the same amount when you dismounted, and the camera did not come back to where it had been. Now there are two cameras, and each is where you left it:
    - **On foot:** wherever your camera stands. That is the baseline. A dismount returns to exactly that, whatever was done to the camera while you rode.
    - **On a mount:** further out than your camera on foot by the slider's percent ("Zoom out by", Options > Toolbox). Every mount goes to exactly that place.
- **Zoom by hand while mounted and that is your mount camera from then on.** When you dismount, how far out the camera stood is taken as a percent of your camera on foot, and the slider shows it. So the mount camera can be chosen with the slider or simply by zooming on the mount. A camera pulled in to where it stands on foot, or closer, is taken for a look around and changes nothing.
- The percent is of the camera on foot: choose another camera on foot and the mount camera goes with it.
- The slider now goes to 100% (it went to 50%).

Good to know:

- The camera is sent to a place and measured, and put right if it is not there. It no longer counts on the game moving it exactly as far as it is asked to.
- A camera already as far out as the game allows still cannot go further ("Max Camera Distance", Options > Controls).
- For a second after you mount or dismount the camera is the addon's: a zoom of your own in that second is undone by the glide.
- The line "Zoom out while mounted" of `/pug status` says where the camera stood on foot, where it was sent for the mount, where it is now and how the last glide ended. That is the line to send if a camera is not where it should be.

## v0.3.26

New:

- **A toolbox, and in it: the camera zooms out while you are mounted.** The options have a new page, Toolbox (Options > AddOns > Pug Unit Frames > Toolbox), for small helpers that are not about unit frames. The first one: tick "Zoom out while mounted" and the camera glides out when you mount and back in by the same amount when you dismount, a second each way. "Zoom out by" is a slider from 1% to 50% of how far away the camera is; it starts at 10%. It starts switched off.
- While you sit on a mount the camera follows the slider, so you can choose the percent by eye.

Good to know:

- A camera that is already as far out as the game allows cannot go further, so mounting changes nothing there. How far that is, is the game's own setting "Max Camera Distance" (Options > Controls), which starts at its lowest: raise it, or play a notch closer than the farthest, and the mount zoom has room.
- After a dismount the camera never ends closer than it was before you mounted. If you pull it in yourself while riding, it stays where you put it; if you push it out, your own part stays.
- Logging out or reloading on a mount loses nothing: what the camera is owed is kept for the character.
- Forms that only travel fast (a druid's, a shaman's) are not mounts to the game and do not count.
- `/pug status` has a line "Zoom out while mounted": whether it is on, whether the game says you are mounted, how far the camera is and how far it was moved. That is the line to send if it does not behave.
- If you update while the game is running, the toolbox is not there until the game has been closed and started again (a new file is only found then); its page says so.

## v0.3.25

Asked for by a player:

- **Both numbers can be written "Percent / maximum".** A new style for the health number and for the power number: "87% / 1234K", the share that is left and the whole it is a share of. It comes right after "Short / maximum" as you click through the styles (Options > Frames > Text and portrait > Health text, Power text).
- **The power number can be as large as the health number.** It is written two sizes smaller, because it sits on the power bar, which is much lower than the health bar. A player found the two sizes side by side distracting, so each frame now has a switch: "Power text as large as health text" (Options > Frames > Text and portrait). It starts switched off, and a frame that leaves it off looks as it did.

Good to know:

- A power bar holds a number smaller than the bar is high. The player's and the target's power bars start 12 high, which holds the large number at the text size the addon starts with (11). On a lower bar, or with a larger text size, the large number stands beside the level instead; to have it on the bar, make the bar taller (Options > Frames > Bars > Power bar height).
- "Percent and short" from 0.3.24 stays.

## v0.3.24

Asked for by a player:

- **The power number can be written "Short and percent".** That was a style of the health number alone. The power number has it now too: "1234K  87%" (Options > Frames > Text > Power text).
- **Both numbers can be written the other way round: "Percent and short".** A new style for the health number and for the power number: "87%  1234K". It comes right after "Short and percent" as you click through the styles.

After a player's report:

- **A target's range is asked about in every way the game offers.** With "Fade when out of range" on, a hunter still saw an enemy's frame in full until about a hundred yards, which is where the game stops drawing a creature at all. A frame can only fade where the game has an answer about one of your spells, and why it had none there cannot be seen from outside the game. So this version does three things about it:
    - It asks about the highest rank of a spell that you know, the one you cast, where it used to ask about the lowest. Where the game has no answer about that rank, the next look asks about the next one.
    - Where the game has no answer about a spell and a unit asked for by name, it is asked the way its own controller bar asks (about the spell and your target), then about the spell's place in your spell book, then about a button on your action bars that holds the spell. The first answer counts.
    - A look that goes wrong no longer ends the fading until you log in again. The frame stays in full, the error is on record as always, and the look is tried again at your next target.
- **`/pug status` has a new line, "Fading of the target"**, and "Fading of the focus" where that one is switched on. The line "Range of target and focus" is what the game answers at the moment you type, which is seldom the moment that matters. The new line is the frame's own record: how it is drawn right now and why (within reach, only just out of reach, faded, no spell can tell), how often it has been looked at, and what the looks of your last fight came to.
- The line "Range of target and focus" now says after an answer which way of asking gave it, where that was not the first, and says so plainly when the game has no answer at all about a target it should have one for.

Good to know:

- Nothing changes for a target frame that already fades where it should.
- If yours still fades at the wrong distance: fight something, let it get out of your reach, and after the fight type `/pug status` and send the two lines "Range of target and focus" and "Fading of the target". The second one counts what the frame found during the fight, so there is no need to type in the middle of one.
- A power number written as two numbers beside the name has the room a health number written as two has, so a long name ends a little sooner there.

## v0.3.23

New:

- **The time left on icons, in figures.** Every buff and debuff icon now says how long it has left, along its foot: "42s", "5m", "2h". A count of stacks stands in the top right corner of the icon, out of its way. "Time left as a number on icons" is now a setting of each frame (Options > Frames > Icons) and starts switched on; the one switch for all frames, which started off, is gone. An icon smaller than 16 carries no figures: they could not be read.
- **A right click on one of your own buffs takes it off**, as on the game's own row of buff icons. That goes for the buff icons of your player frame and for a lit reminder of a class buff.
- **A right click on a debuff removes it, if your class can.** It casts the spell of yours that takes that kind of debuff off, on whoever has it: you, your target, your focus, your pet, a member of your party. Which spell is chosen by what they have on them:
    - mage: Remove Lesser Curse for a curse;
    - druid: Remove Curse for a curse, Abolish Poison (Cure Poison until you have it) for poison;
    - priest: Dispel Magic for magic, Abolish Disease (Cure Disease until you have it) for a disease;
    - paladin: Cleanse for magic, a disease and poison (Purify for the last two until you have it);
    - shaman: Cure Poison and Cure Disease;
    - warlock: the felhunter's Devour Magic for magic, while the felhunter is out;
    - on yourself, for a kind your class has nothing for: an orc's Shatter Curse, a dwarf's Stoneform.

  "Right-click a debuff to remove it" is a setting of each frame (Options > Frames > Icons) and starts switched on.

Good to know:

- If someone has two kinds on them that you can remove, the click casts the spell that stands first in the list above. Click again for the next.
- The right click is for someone you can help. Nothing is cast on an enemy, and a debuff that is none of your kinds is left alone: the click then goes where it always went.
- It counts what the icons show. With "Only my debuffs" on for a frame, a debuff that is not shown there is not removed by a click there either.
- Where the icons stand on the frame itself (the raid frames, as they start), an icon takes no mouse and a click is the frame's, as before.
- A spell you learn, or a setting you change, in the middle of a fight is taken up when the fight ends.
- A click on one of your own buff icons, and a right click on a debuff you can remove, no longer goes through to the world behind the icon.
- `/pug status` has two new lines. "Icons" says how the time came to be written and whether a right click takes a buff off; "Right click on a debuff" names the spells in place for your character, the kinds each is for, and the frames. If the figures are missing or a click does nothing, type `/pug status` and send those two lines.
- This version adds a file to the addon, and the game only learns of a new file when it is started. If you update while the game is running, close the game completely and start it again: after a reload alone, the right click on a debuff is not there yet.

## v0.3.22

After a player's question:

- **The target frame has its raid icon from the start.** A player asked whether the raid leader's mark on a target was supported. It is, by a switch, and since 0.3.4 that switch had started switched off on the target's frame. New settings, and a target frame you reset, now start with it on. Nothing is drawn on a target nobody marked. The in-combat mark has its own switch and still starts switched off there.
- **`/pug status` has a new line, "Raid mark".** It says what the game answers when it is asked for your target's mark: none, or one, with "sealed" where the game keeps which one to itself. It says whether the mark is drawn on the target frame and, where it is not, why. And it lists the frames that have their marks switched on.

Good to know:

- **Settings you already have are not changed.** If the raid leader's marks are missing on your target frame, tick "Marks (raid icon, ready check)" under Options > Frames > Target > Marks. Every frame has that switch.
- The mark sits at the end of the name's line, or at the middle of the top edge on a frame with a single line of text.
- If a mark does not show with the switch on: target the marked creature, type `/pug status` and send the line "Raid mark".

## v0.3.21

After a player's report:

- **A hunter is measured by the shots.** With "Fade when out of range" on, a hunter saw the target fade only at about a hundred yards, as far as Hunter's Mark reaches, where the shots reach 35. What kept it lit cannot be seen from outside the game. Of the spells a hunter was measured by, Summon Hawk is the only one with a hundred yards about it (the spells that put the hawks into the world reach that far), so it no longer counts. A hunter is now measured by Auto Shot, Arcane Shot and Aimed Shot, as that player asked, and by Raptor Strike for hand to hand.
- **The range line of `/pug status` says why.** A dash after a spell means that spell is not asked about your target. The line now gives the reason: the target cannot be attacked, cannot be helped, is dead, or is out of sight. The first report from the game was four dashes and nothing else, which told nobody what the target had been.
- If the game hands over its answers about range sealed in a fight, the frame now fades by them all the same, the way the party frames fade. Until now such an answer counted as none and the frame stayed in full.

New, asked for by a player:

- **The row of totems and hawks can stand over the player frame.** "Totems and hawks go" (Options > Frames > Player > Bars): Below, where it was, or Above. Above, the row starts just over the marks on the frame's top edge, buff or debuff icons you keep above the frame start past it, and a shaman's totems are sent away with a right click there as they are below.

Good to know:

- A target that steps out of reach now fades once that has lasted a moment (0.7 seconds), and is back in full at once when it is within reach again. A hunter, a warrior and a rogue have a gap between what the blade reaches and what the bow or a charge reaches, from 5 to 8 yards, and an enemy running in through it made the frame blink. One that stays in the gap still fades: nothing reaches it there. Up to 0.3.20 Summon Hawk covered a hunter's gap.
- A target that none of your spells can be cast on has nothing to be measured by: a friend, for a hunter, a warrior or a rogue. Its frame stays in full until it is out of sight, which is at about a hundred yards. A friend who is in your group still fades by the game's own word, as on the party frames.
- If a target still fades at the wrong distance: target an enemy that is alive, stand where the frame is wrong, type `/pug status` and send the line "Range of target and focus". It then reads like "Auto Shot no, Arcane Shot no, Raptor Strike no".

## v0.3.20

Fixed, reported by a player:

- **A hunter's hawks had no icon.** With the Hawk talent, each hawk you send has an icon with its time left in the row under the game's own player frame. That row is gone with the game's frame, and the one here was a shaman's alone. The game keeps a hawk where it keeps a totem, so a hunter's player frame now has the row too: under the plate, an icon for each hawk that is out, with the sweep of its eighteen seconds. A shaman's totems are as they were.

New, asked for by a player:

- **The target and the focus can fade when they are out of range.** "Fade when out of range", which the party and raid frames have, is now a setting of the target's frame and of the focus's too (Options > Frames > Target or Focus > Marks). It starts switched off. With it on, the frame fades while whoever is on it is beyond the reach of your spells: your class's attacks for someone you can attack, your healing and helping spells for a friend. How far it fades is the setting the party frames use ("Out-of-range members fade to").

Good to know:

- Each class has a short list of the spells that count: the ones it reaches furthest with, and one for hand to hand where a class has both. So a hunter's target also fades in the gap between blade and bow, where neither reaches. Marks and tricks that reach further than anything that hurts (Hunter's Mark, Mind Soothe) do not count. A friend stays in full for a class with nothing to cast on a friend, unless that friend is in your group: then the game's own word on being in range decides, as on the party frames. The dead stay in full.
- `/pug status` has a new line, "Range of target and focus". It names the spells that count for your character and says what the game answers for each of them and your target. If a target fades when it should not, or does not when it should, target it, type `/pug status` and send that line.
- The option "Totems" is now called "Totems and hawks" (Options > Frames > Player > Bars). The "Totems" line of `/pug status` is there for hunters too. If a hawk has no icon, type `/pug status` while the hawk is out and send that line.
- Nothing in a hunter's row takes a click. A shaman's totems are still sent away with a right click.
- A hunter with buff or debuff icons under the player frame will find them one row lower: the hawks' row stands between the cast bar and the icons, where a shaman's totems stand.

## v0.3.19

- The hidden tune has a new voice, a new march and a visitor in a blanket. He stays in the lower right for three seconds and lets clicks through. `/pug tune` shows him too, without playing a second copy over the first.
- If you use FreeControl too, update it to 1.10.6 so you get the same surprise whichever addon hears the last press first. Close the game completely and restart it after updating so it finds the new picture.

## v0.3.18

Fixed:

- **The hidden tune played from the keyboard but not from a controller.** Three things are different for the controller now. Its buttons are also read from the controller's own report, not only by asking the game about them as if they were keys. Its B and A may end the code either way round, because what the game says of a pad's lettering need not be what is printed on it. And no other controller button is looked at, so none can get in the way.

Good to know:

- `/pug tune` now also says how the controller's buttons were read and which presses were seen. If a controller still brings no tune: press the ten buttons, type `/pug tune`, and send the line it prints.
- With FreeControl installed as well, update it to 1.10.5, which has the same fix. Beside FreeControl 1.10.1 or 1.10.2 the tune used to be left to FreeControl. It is now played here whatever version stands beside, so beside those two it can sound twice.

## v0.3.17

Fixed:

- **The hidden tune stayed silent.** Its sound now ships as an `.ogg` file, which the game is known to play (it was a `.wav`), and it plays on the main sound channel, so it is heard with Sound Effects switched off too. Sound itself has to be on.

New:

- **The tune's presses can be made on the keyboard too:** the arrow keys, then B and A. Controller and keyboard can be mixed.
- **`/pug tune`** plays the tune without the presses and prints one line that says what the game answered. If the presses bring no tune, type it and send that line.

Good to know:

- Close the game completely and start it again after updating. The game only finds a sound file that was there when it started.
- With FreeControl installed as well, update it to 1.10.4. It has the same fix, and whichever of the two comes to the last press first is the one that plays.

## v0.3.16

New:

- **A little something for players with a controller and a good memory.** The tune FreeControl hides in the D-pad is hidden here too. Turn on Sound Effects.

Good to know:

- With FreeControl installed as well, the tune plays once, not twice: whichever addon comes to the last press first plays it and the other stays quiet. That takes FreeControl 1.10.3 or newer. Beside FreeControl 1.10.1 or 1.10.2, Pug Unit Frames leaves the tune to FreeControl.
- The buttons are only looked at. None is bound or taken over, so each goes on doing what it does.
- Once the presses have been made, `/pug status` has a new line, "Tune", that says what became of them: played, left to FreeControl, or could not be played. If the last press brings no tune, send that line, or say that it is missing.

## v0.3.15

Fixed:

- **The focus's target can be seen.** For anyone who plays at an interface scale of their own, the frame could start on top of another frame: on the author's screen it lay on the player's. The addon chose its place while the game was still loading, before the interface scale was applied, and so for a screen of the wrong size. Places are now chosen once the screen has its size. If 0.3.13 or 0.3.14 left the frame on top of another frame or off the screen, it is put right at your next login, beside your focus frame. A place that is clear stays as it is.
- **The same for your party's pets and for new players.** The pets' frames get the same one-time check. A new player on a wide screen now gets the wide arrangement that was meant for it; up to now it was the close one.

New:

- **See every frame without needing anyone on it.** `/pug test`, or "Show every frame (test)" in the options, shows every frame that is switched on with you on it: the target, the focus, the focus's target, the pet, and one party frame if you are alone. Do it again to end it. A fight ends it too.

Good to know:

- The focus's target has a frame only while you have a focus and your focus has a target. The "Target of focus" line of `/pug status` now says which of the two is missing, and whether the frame lies on another one.
- If you had put the focus's target on top of another frame on purpose, it is moved once by this update. Drag it back and it stays.

## v0.3.14

New:

- **The game's own dragon around the portrait of an elite or a rare.** On your target and focus frames an elite or rare creature now has the dragon of the game's own target frame wrapped around its portrait: head over the top, body down the outer side, tail underneath. It is silver with wings for a rare, gold for an elite and gold with wings for a boss, as on the game's frame, and it reaches past the frame as it does there. The "+" or "R" after the level stays, and the small dragon beside the level is left out for a creature that has the large one. "Dragon around the portrait" (Options > Frames > Target or Focus > Marks) says who has it: elites and rares, as it starts; rares alone; or nobody, which brings back the small dragon beside the level.

Good to know:

- The dragon belongs to the portrait: a frame whose portrait is switched off keeps the small dragon beside the level. That is how "Target of target" and "Target of focus" start; they have the same choice for when you give them a portrait. On a frame whose portrait is at the left, as the focus's is when it starts, the dragon is turned round.
- Where the dragon meets something else of the frame (a full row of icons over the portrait's end, the cast bar under it), that is drawn over the dragon. So is the frame of the target's target or of the focus's target, which start next to that end.
- `/pug status` has a new line, "Dragon around the portrait", that says whether the game has the three pictures. If an elite or a rare has no dragon around its portrait, send that line.

## v0.3.13

Changed:

- **A rare creature has the silver dragon.** A rare creature that is not elite had a small star beside its level. It now has the game's silver dragon, the one a rare elite already had: on this game's own target frame every rare is silver and an elite is gold, and these frames now say the same. The "R" after a rare's level and the "R+" after a rare elite's stay, so the two can still be told apart.

New:

- **A frame for your focus's target.** "Target of focus" (Options > Frames) shows whom your focus has targeted, the way "Target of target" does for your target: the name, health and a thin power bar, a click to target and a right click for the menu. It starts switched on and stands beside your focus frame, wherever you have that: at the side away from the middle of the screen, or under or over the focus frame where that side is off the screen or another frame of yours stands there. Move it with `/pug unlock`, change it like any other frame, or switch it off with "Show this frame".

Good to know:

- The new frame is only there while you have a focus and the focus has a target. `/pug status` has a new line, "Target of focus", that says where the frame was put and whether it is on the screen: send that line if the frame does not come up.
- If it starts somewhere that suits you badly, `/pug reset focustarget` puts it beside the focus frame again, where that stands now.
- With the level on a badge (a setting that starts off), a rare has the silver dragon and its number, and a rare elite the silver dragon and a "+" after the number.
- The options' row of frames has nine names now, and takes a second line in English too.

## v0.3.12

Fixed, reported by a player:

- **An enemy's level has the color the game gives it.** The color of a level said the wrong thing over part of the range: a level 45 character saw creatures of level 41 and 42 in yellow and lower ones in gray, all of which the game itself shows in green. The addon had been working the color out from the two levels. It now asks the game how hard the fight would be, the same question the game's own target frame asks, so the two agree at every level.

Changed, asked for by the same player:

- **Bolder level colors.** The red of a creature far above you and the green of an easy one were pale, half way to white. The five colors (gray, green, yellow, orange, red) are now the game's own bright ones.

New, asked for by a player:

- **Frames for your party's pets.** "Party pets" (Options > Frames) is a new group of small frames, one for each pet the others in your party have out: a hunter's beast, a warlock's demon. Each is drawn like your own pet's frame, with its name, health and power, and takes a click to target and a right click for the menu. The group starts switched on and stands beside your party frames, wherever you have those: at their right, at their left if the right would be off the screen, or under them if your party stands side by side. Move it with `/pug unlock`, change it like any other frame, or switch it off with "Show this frame". In a raid it steps aside when the party frames do.
- **A choice of resting icon.** "Resting icon" (Options > Frames > Player > Marks): the moon as before, or the game's own Zs rising beside your frame.

Good to know:

- `/pug status` has a new line, "Party pets", that says how many pet frames are on the screen. If a party member's pet has no frame, send that line and the errors under it.
- If the pets start somewhere that suits you badly, `/pug reset partypet` puts them beside the party frames again, where those stand now.
- If a level's color still looks wrong, tell us your level, the creature's level, and the color the game's own target frame gives it.
- The options' row of frames has eight names now. In German, Spanish and French it takes a second line.

## v0.3.11

Fixed, both reported by players:

- **Shamans: no more error at every reload, and totems show again.** With a totem slot empty, the addon raised an error at every login and reload ("Sealed.lua:482: bad argument #2 ... SetCooldownFromDurationObject") and stopped looking at the slots after the empty one. So a totem behind an empty slot was not drawn, and one that had gone could leave an empty square on the frame. An empty slot is now drawn as empty, and every other slot is drawn whatever stands beside it. If you switched "Totems" off to be rid of the error, you can switch it on again (Options > Frames > Player > Bars). Thanks to the shaman who sent the error with its line and its cause.
- **Combo points lie against the target frame.** The row of pips hung a cast bar's height below your target's frame, with nothing between the two except during a cast. The pips are now right under the frame, and the target's cast bar is under the pips.

New, asked for by a player:

- **The buff reminders at the left end or the right.** "Reminders go" (Options > Frames > Player > Icons) puts the reminders of your class's buffs at the left end of your player frame, or at the right as before. Buff or debuff icons you have on the same side start after them.

Good to know:

- `/pug status` has a new line for shamans, "Totems", that says what the game answers about each totem slot. If a totem of yours does not show, send that line, once with the totem standing out of a fight and once in a fight, and the errors under it.
- On a screen where the frames start close together, the pet frame stands just left of the player frame. If you have a pet and put the reminders at the left end, move one of the two (`/pug unlock`).
- The target's cast bar sits a few pixels lower than before for rogues and druids, under the pips. Nothing moves for any other class.

## v0.3.10

Changed:

- **Your target's cast bar is green or red.** Green while the cast can be interrupted, red while it cannot, on the cast bar of your target and of your focus. Until now the two were the cast's gold and a grayed orange, and in a fight they looked the same. The shield on the end of a bar that cannot be interrupted is still there. It is the same setting under a new name, "Green if interruptible, else red" (Options > Frames > Bars): on for target and focus as before, and off for player, pet and party, whose casts stay gold. Switch it off to have every cast in gold.
- **Druids are reminded of Thorns** as well as Mark of the Wild, beside the player frame: lit while it is on you, gray and blinking while it is not.

## v0.3.9

New, asked for by a player:

- **The cast's time in numbers.** A cast bar now says how much of the cast is left and how long the whole cast is, at the end of the bar: "2.5s / 5.0s". It counts down for a cast and for a channel alike, on your own bar and on your target's, your focus's and your party's. "Time on the cast bar" (Options > Frames > Bars) is a setting of each frame's cast bar: None, Time left, or Left / total. It starts with both numbers on the player, the target and the focus, and with the time left alone on the pet and the party, whose bars are shorter. That goes for settings you already have too: pick None where you liked the bar without.

Good to know:

- The numbers are written by the game itself. In a fight the game does not tell an addon how long someone else's cast takes, so this addon hands the cast to the game's own text writer and never sees the time. The spell's name has the room the numbers leave, so a long name is cut a little earlier.
- `/pug status` has a new line, "Time on the cast bar", that shows the numbers as your game writes them. If a cast bar of yours has no numbers, send that line and the errors under it.

## v0.3.8

New:

- **A reminder of your class's own buffs.** A mage without Arcane Intellect, a paladin without a blessing: the buffs your class keeps on itself each have a place at the right end of your player frame. While a buff is on you, its icon stands there with its time left. While it is not, the icon is gray and blinks. It works in a fight as well as out of one, and a buff counts whoever cast it and at any rank: Arcane Brilliance from another mage is Arcane Intellect. "Remind me of missing class buffs" (Options > Frames > Player > Icons) starts switched on, also for settings you already have.
- **Which buffs.** Mage: Arcane Intellect, and an armor (Frost, Ice, Mage or Molten Armor). Priest: Power Word: Fortitude, Inner Fire, and Divine Spirit. Druid: Mark of the Wild. Paladin: a blessing, and an aura. Warlock: Demon Skin, Demon Armor or Fel Armor. Hunter: an aspect, and Trueshot Aura. You are only reminded of a buff you know a spell of, so a new character starts with one or two and a talent brings its own. Warriors, rogues and shamans have none yet: what they keep up is shouts, poisons, weapon enchants and shields with charges, and an icon that blinks through most of a fight would be worse than none. If you want one of those, or a buff that is missing from your class's list, say so on the addon's page.

Changed:

- **American spelling.** Four settings are spelled differently: "Health color", "Dark bar, color where health is missing", "Color tanks and healers by role" and "Gray orange if uninterruptible". They do what they did, and your settings are untouched. This changelog and the addon's page follow.

Good to know:

- The reminders are drawn in full even if you have made your frames see-through, and they do not fade with the player frame when nothing is going on. While a buff is on, the game's own icon for it lies over the reminder and hides it, and a see-through icon would let the reminder blink through a buff you have.
- They take the player frame's icon size, in a column as high as the frame. Buff or debuff icons you have put at the right of the player frame start after them.
- There are no reminders while you are dead, and none on the party frames: if your player frame stays away in a group, the reminders stay away with it.
- `/pug status` has a new line, "Buff reminders", that names the buffs it found for your character. That is the line to send if a reminder blinks at a buff you have, or a buff of yours has no reminder.

## v0.3.7

New, all three asked for by players:

- **Tanks and healers in their own colors.** On the party and the raid frames a tank's health bar can be blue and a healer's green, so you find them at a glance without putting the group in order of roles. Everyone else keeps the color they have. "Color tanks and healers by role" (Options > Frames > Party or Raid > Bars) starts switched off. The two colors are fixed.
- **Your own place among the party frames.** If you include yourself among them, "My place among them" (Options > Frames > Party > Frame) puts you first, as before, or last. Last is the game's list read backwards, which is all it offers, so the others then stand in the opposite order as well. With "Tanks first, then healers" on, the tanks still come first, and you are the last of those who play your part.
- **The game's rows of buff and debuff icons can step aside.** "Buffs and debuffs" is new in the list of the game's own frames to hide (Options > AddOns > Pug Unit Frames). It starts switched off, because the player frame starts without icons of its own: switch it on once your buffs and debuffs are on the player frame (Options > Frames > Player > Icons).

Good to know:

- With the game's buff icons away you cannot cancel a buff with a right click (the icons on these frames cannot do that), and the time left on a weapon enchant, which only the game's row shows, is gone with it. Switched off again, the game's icons come back with the next reload, like every frame of the game's.

## v0.3.6

New, both asked for by a player:

- **In a raid, the party frames step aside for the raid frames.** With the raid frames switched on, your own party of five went on standing beside them in a raid, so those five were on the screen twice. While you are in a raid the party frames are now put away, and they come back when the raid is over, in the middle of a fight too. "Hide the party frames in a raid" is a setting of the raid frames (Options > Frames > Raid > Frame) and starts switched on, also for settings you already have: if you have the raid frames on and liked your party frames beside them in a raid, switch it off. With the raid frames switched off nothing changes: the party frames stay in a raid as before.
- **The in-combat mark has a switch of its own**: "Combat and resting mark" (Options > Frames > Marks), frame by frame. Until now it came and went with the raid icon and the ready check. Your frames keep it wherever they have it, so on raid frames it is yours to switch off if a mark on every member of a fighting raid is more than you want. New settings start with it switched off there.

## v0.3.5

New:

- **A cast that cannot be interrupted is a gray orange.** On the cast bar of your target and of your focus, a cast that cannot be interrupted is drawn in a grayed orange in place of the cast's gold, so you see before you reach for an interrupt whether it would do anything. The shield on the end of the bar is still there, and the color changes with it if a cast becomes interruptible part-way. "Gray orange if uninterruptible" is a setting of each frame's cast bar (Options > Frames > Bars): it starts on for target and focus, and off for player, pet and party.

Fixed:

- **A pale strip on the end of every health bar.** The cap that says "more shield than there is room for" stood on every health bar, shield or no shield, a dead creature's included. It is drawn only while the unit has a shield and the shield does not all fit, which is what it was made for. It is one even color now, without the fade it had.
- **The addon's font.** Whether the game takes the addon's font file was decided on a piece of text nobody sees, and in the game the answer was no for a whole evening: every text stayed in the game's font, and ten minutes in it was called an error. Each text is now given the game's font and then the addon's on top of it, so a text carries the addon's font from the moment the game takes it there, and keeps the game's where it does not.
- A font the game does not take is no longer listed as an error, and the game is no longer asked for it on a timer all evening: a few times as the frames are made, once more a little later, and after that only when frames are laid out again. The "Font" line of `/pug status` says how many texts carry the addon's font, whether the game knows the file, and what it answered.

Good to know:

- If your frames are lettered in the game's font and you would like the addon's: close the game completely and start it again. This game works with the files that were in an addon's folder when it was started, and a font file that was installed or updated while it was running may not be taken until then. A reload does not change that.

## v0.3.4

- **New starting settings.** A new profile, and a frame you reset, now starts with the settings the addon's author plays with:
    - larger frames (player and target at 115%, party at 120%, focus at 130%), with a taller power bar and cast bar on player and target;
    - health written as an amount on player, target and party;
    - cast bars and levels on the party, and party portraits that look toward the bars;
    - at most six buffs on the target, and no raid mark or combat mark on it;
    - no shadows under the frames;
    - raid frames switched off: in a raid you keep the game's own raid frames until you switch these on (Options > Frames > Raid > Show this frame).
- **Where the frames start.** On a wide screen (an interface scaled down, or an ultrawide monitor) they start in the author's arrangement: player at the left and target at the right of the fight, focus and pet out at the left edge, the party below the player. Where that does not fit, they start close together around the lower middle, as before, moved apart a little for their new sizes.
- **Settings you already have are not changed**: no frame of yours is moved, resized or switched off by this update. `/pug reset all` gives you the new starting settings if you want them.

## v0.3.3

- **The level is plain text again**, at the start of the line under the name with the dragon before it, exactly as it was before 0.3.2. The badge that 0.3.2 put on the portrait is still there for those who liked it, as a setting that starts switched off: "Level as a badge", Options > Frames > Text and portrait. Settings saved by 0.3.2 have it switched off once, since 0.3.2 had switched it on for everyone; if you want the badge, switch it on again.

Fixed, after a second reading of 0.3.2:

- Logging in or reloading in the middle of a fight, with the game slow to hand the addon's font over: the frames made when the fight ended were lettered in the game's font, while `/pug status` said the addon's was in use. They are made in the font the game has handed over by then.
- With the font set to the game's own, the addon's font file was still tried, and reported after ten minutes if the game would not take it. A font nobody asks for is left alone.
- Icons on the target of target (off unless you switch them on) were taken down and put up again four times a second, and the tooltip of the one under the mouse with them. Once a second now.
- A part of a frame that could not be made was made again at every change of a setting, each time leaving its pieces behind. It is tried once.
- The level's badge, on a frame without a portrait and with a low health bar, could hang a pixel over the bar's lower edge.

## v0.3.2

Fixed:

- **Buffs and debuffs in a fight.** In a fight this game does not let an addon ask which buffs and debuffs a unit has: every such question is an error (the line "Auras cannot be accessed when secret" in `/pug status`, hundreds of times in an evening), and the icons stood still until the fight was over. The icons are now drawn by the game's own aura container, which the game fills itself, in a fight and out of it, on buttons this addon dresses: icon, time left, stacks, and a rim in the color of the debuff's kind. The light on a party or raid frame for a debuff you can remove works the same way. The tooltip on an icon is the game's own.
- **The addon's font.** The game can take its time before it hands an addon's font file over. Version 0.3.1 gave up after twelve seconds, lettered the frames in the game's font for the rest of the session and called it an error. The file is now asked for as the addon loads and tried again for as long as it takes, and the frames change to it the moment the game takes it. Only after ten minutes of refusals is anything said, once. `/pug status` has a "Font" line that says which font is in use and why.
- One part of a frame that fails no longer keeps the rest of that frame, or the frames laid out after it, from being set up; it is reported and left out.

New:

- **The level on a badge.** The player's and the target's level stands on a small dark tile at the foot of the portrait, the number and the rim in the color of how hard the fight would be, gold for someone who cannot be fought. An elite's dragon and a rare creature's star are inside it, and the number then stands alone. On a frame without a portrait the badge starts the line the level was on. "Level as a badge" is a setting of each frame (Options > Frames > Text and portrait) and starts switched on; off, the level is plain text as before.

Good to know:

- Icons come in the game's order now, your own first.
- A change to the icons' size made in the middle of a fight is taken up when the fight ends: the game closes its aura buttons to addons while it keeps auras sealed.

## v0.3.1

- **Shields are drawn the way healing on its way is**: a pale stretch of bar that starts where the health ends (after the healing, when some is on its way) and is as long as the shield is large. It takes the place of the band along the top of the bar. Only as much of a shield is drawn as there is room for before the end of the bar; when there is more shield than room, a pale cap lights up on the bar's end. That cap is all a shield on someone at full health has to show, which is when a shield is usually cast. "Shields on the health bar" still switches it, frame by frame.

## v0.3.0

What you see when you log in has changed. Every part of it is a setting, and can be switched back.

- **First name and surname.** A character on Forever has both, and the frames wrote only the first. They write both now, as the game's own frames do. On a raid frame the surname has a line of its own under the first name. If you have the game hide your own surname, your own frame leaves it off as well. "Surname" is a setting of each frame.
- **Room for a whole name.** Where a frame has the height, the name has a line to itself, as wide as the health bar, with the level and the health number on the line under it and the power number on the power bar. A long creature name is written out where it used to be cut short, and the party frame starts wider so that two names of twelve letters fit beside a portrait.
- **Portraits** on the player, the target (at the right end, as the game has it), the focus and each party member. Options > Frames > Text and portrait.
- **A dragon beside the level of an elite or rare creature**: the game's own, as on its nameplates. Gold for an elite or a boss, silver for a rare elite, a star for a rare creature. The "+" and "R" after the level stay.
- **Questie's quest icon.** A creature that one of your quests needs carries the icon Questie puts on its nameplate, in the top right corner of the target, target of target and focus frames. It needs Questie to be installed. In a dungeon the game does not tell addons which creature a unit is, and there is no icon there.
- **The leader's mark, the role mark and the PvP flag start switched off**, and each has its own setting now (Options > Frames > Marks). Raid icons, resting, in combat and ready-check answers are as before.
- **Party: buffs above each member**, in a row as on the target, with the debuffs still beside the frame; and health written as an amount, not a percentage.
- Buffs and debuffs each have their own side of a frame ("Buffs go", "Debuffs go"), in place of one setting for both.
- The members of a group stand apart by the gap you set plus whatever stands between them (a row of icons, a cast bar), so one member's icons no longer lie on the next member's frame. A gap you had set by hand is taken down by what stood between the frames, so they stay as far apart as you had them.
- The target of target starts wider and without a health number, so that a name fits on it; the focus frame starts larger, with room for a portrait and a long name.
- On a frame with two lines of text a raid mark sits at the end of the name's line, clear of the name and of the icons above the frame, and the small marks on the frame's top edge stand over its portrait, clear of where the name begins.
- The frame settings have a fifth section, Marks.

Your settings: a setting you had never changed moves to its new starting value, and whatever you had chosen stays as you chose it. A party whose icons you had set up keeps them exactly as they were. There is no telling a setting left alone from one set to the same value on purpose, so if you had, say, kept portraits off deliberately, switch them off once more. Profile text exported from 0.2 can still be pasted in.

## v0.2.0

- A new name: Pug Unit Frames. It was Free Unit Frames, a name that turned out to be in use already. A pug is a small dog, and a PUG is a pick-up group. It is a homage to PitBull Unit Frames, which has not come to Forever, and it is not that project.
- The addon's folder is now `PugUnitFrames` and its command `/pug` (also `/puf` and `/pugunitframes`). Delete the old `FreeUnitFrames` folder: the addon says so at login if it is still there. Settings made under the old name are not carried over.
- A new emblem: a pug in the compass ring.

Fixed:

- With a controller, the menu the game opens on your target (inspect, trade, follow) closed the moment it opened. The game opens it as the menu of its own target frame, which this addon used to hide, and a menu closes when the frame it belongs to is not on screen. That frame is now set aside unseen instead of hidden, and the game shows it with your target as it always did.
- A shaman's totem slots could light up empty in a fight, and a totem whose time had run out could stay drawn until the fight ended. In a fight the game calls a slot taken for every element you have learnt; a slot is now drawn by the time left on it.
- A click on a frame with Shift, Ctrl or Alt held did nothing. It now targets, as a plain click does. A click you have bound to a spell, in the game's click casting or in an addon such as Clique, is cast as bound.
- The game's ping key did nothing with the mouse over a frame. It now pings whoever the frame shows.
- A cast bar could stay up for good when the game never said the cast had ended (a party member's Aimed Shot is the known case). A bar on show is now looked at again a few times a second and goes when its time is up.
- "The font could not be loaded" could be reported at login when the game was only slow to have the file ready. It is tried again a few times first, and the frames change to it when it arrives.
- The count of stacks on an icon could not be read on a bright icon. It is outlined now, whatever the text setting.
- The power number followed the bar in steps, and a combo point showed a moment late. Both now move with every tick on the frames you watch closely.
- A rare creature had no mark beside its level: it is now "23R", and "23R+" when it is elite as well.
- Someone else's kill was only gray when the bar was colored by class or by friend and foe. It is gray however the bar is colored.

New:

- Totems: a right click on one sends it away, in a fight too, and the mouse over one says what it is, as on the game's own totem frame.
- Shields that soak up damage (Power Word: Shield) show as a pale band along the top of the health bar, sized against full health, so it shows on someone at full health too.
- A druid in bear or cat form keeps a thin strip of mana under the form's bar.
- A hunter sees how the pet feels in a small face beside the pet frame: green, amber, or red when it is time to feed it.
- A flag on anyone marked for fighting other players, in their side's color, and a mark for the part a group member plays (tank, healer, damage). The party can be put in that order: tanks first, then healers.
- A bright line around the party or raid frame of whoever you have targeted.
- The power bar of a creature that has no power to show is put away and its health bar takes the room (target, target of target and focus; a setting).
- The player's and the pet's frame can fade while nothing is going on (no fight, no target) and come back with a fight, a target or the mouse. One setting for how solid all frames are drawn. The player's frame can stay away while you are in a group.
- The game's own frames can stay hidden also where the frame here is switched off, for those who show themselves among the party frames and want no player frame at all.
- Bars can fill to the left or upwards. A bar can be turned round: dark, with the color where health is missing. The portrait can be mirrored.
- Buffs can be limited to your own, as debuffs could. The time left on an icon can be shown as a number.
- The light for a debuff you can remove now pulses, so it is seen in a fight.
- The options show a frame's settings in four sections (Frame, Bars, Text and marks, Icons) instead of one long list.

## v0.1.1

- Nothing in the frames has changed. This is the first version built and published by the release workflow, to CurseForge and GitHub alike, and the addon now carries its CurseForge project id.

## v0.1.0

The first version.

- Frames for the player, the target, the target's target, the focus, the pet, the party, and the raid. Each can be switched off, sized, scaled and moved on its own; raid frames are drawn larger in raids of up to 10 and up to 20 players.
- Health and power bars, colored by class, by friend or foe, by how full they are, or plain. Health and power as exact numbers, short numbers, a percentage, both, against the maximum, or as what is missing.
- Buffs and debuffs as icons with time left and stacks, debuffs rimmed in the color of their kind, optionally only your own. A choice of where they go: above, below, left, right, or on the frame.
- Cast bars for the player, target, focus and pet: icon, spell name, a bright edge on the end of the fill, a shield when the cast cannot be interrupted, and a moment in red when it is.
- For party and raid: members out of range fade, an outline shows on whoever is being attacked, healing on its way shows past the end of the health bar, and a frame lights up in the color of a debuff you can remove.
- Party frames can stay up when you are alone, with or without yourself among them, and your own party frame does not repeat your cast bar.
- With the game's target frame put away, picking and losing a target still makes the sounds it always has.
- Marks on the rim of a frame: raid icons, the leader, resting, in combat, ready-check answers, a resurrection on its way.
- Combo points on the target for rogues and druids. Totems under the player for shamans.
- Three themes (Slate, Night, Hearth) and three bar textures. Every plate casts a soft shadow, which can be switched off. The empty part of a bar is the bar's own color, darkened, and very light class colors are taken down a little so the lettering stands out on them.
- Lettering in Inter, a typeface the addon brings with it (SIL Open Font License, in the `Fonts` folder). The game's own font can be chosen instead, and is used where the game runs in Korean or Chinese.
- Profiles: copy, switch per character, delete, and export or import as text.
- The game's own player, target, focus, pet, party and raid frames and its cast bar step aside while the matching frame here is in use. Each can be kept in the options.
- Commands: `/freeuf`, `/freeuf unlock`, `/freeuf lock`, `/freeuf reset`, `/freeuf profile`, `/freeuf status`.
- English, German, Spanish and French.
