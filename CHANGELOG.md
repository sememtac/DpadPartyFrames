# Party D-pad Layout

## 0.3.2

- Each kind of party frame has its own room side by side: 60 for unit frame addons (their buffs and debuffs sit
  beside the frames), 20 for Blizzard's classic party frames, 8 for its raid-style ones (an even plus).
  `/partydpad gap <n>` sets one for all; `/partydpad gap reset` goes back to each kind's own.

## 0.3.1

- Blizzard's raid-style party frames: the cross sits centred under the "Party" title (from the left when raid frames
  are in rows), the rows a little apart; Edit Mode's preview fills the whole cross, so you can see it without a full
  group.

## 0.3.0

- Works with any party frames built on Blizzard's group header - Forever Unit Frames and most unit frame addons -
  found by themselves; Forever Unit Frames is no longer required.
- Works with Blizzard's own party frames, classic and raid-style (you in the middle). In combat, after someone joins
  or leaves, they're back in place within a fifth of a second.
- A party block that restyles itself through its settings still updates at once.

## 0.2.1

- The party block no longer lays itself out five times a second: Blizzard's visibility driver (which hides
  the block in raids) touches it every 0.2 s, and each touch moved the frames out and back - the likely cause
  of the slight jitter out of combat. Out of combat each frame also goes to its place the moment the block
  hands it its member, as in combat.
- `/partydpad debug` also shows what reached the block and how often it laid itself out.

## 0.2.0

- Works in combat: the D-pad layout holds through the fight, and someone joining or leaving mid-fight goes
  straight to their place.
- The party block is no longer laid out again every time any name updates (every nameplate), only when the
  group changes - the likely cause of the frames' shaking text.
- `/partydpad debug`: every 10 s, what made the party block lay itself out and how many frames moved.

## 0.1.1

- Fixed: the party frames flickered out of combat and fell back to FUF's column in combat. In combat a member
  joining or leaving now shows when the fight ends.

## 0.1.0

- First version.
