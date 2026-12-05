# Party D-pad Layout

Lays Forever Unit Frames' party frames out like the D-pad: party1 up, party2 right, party3 down, party4 left.

For World of Warcraft (Interface 16001).

Needs [Forever Unit Frames](https://www.curseforge.com/wow/addons/forever-unit-frames) for the party frames, and
Settings > Gamepad > "Party Targeting" on (`GamepadUsePartyTargeting`), the mode where holding the friendly
targeting shoulder turns the D-pad into party1 up, party2 right, party3 down, party4 left.

```
        [party1]                        [party1]
[party4]        [party2]        [party4][player][party2]
        [party3]                        [party3]
  player not in the block         FUF's "show player" on
```

## Using it

`/partydpad` - says whether it's on; `/partydpad on` / `/partydpad off`. `/partydpad gap <0-400>` (default
60): extra room between the frames side by side, for the buffs FUF draws on a frame's left and the debuffs on
its right. Move the block with FUF's movers as
before (`/fuf unlock`); the cross hangs from the block's corner the way FUF grows it (top-left by default).

## How it works

FUF's party block is a `SecureGroupHeaderTemplate` header (`ForeverUnitFramesParty`). Blizzard's
`configureChildren` (SecureGroupHeaders.lua) lines its buttons up whenever it is shown, given an attribute, or
hears `GROUP_ROSTER_UPDATE` / `UNIT_NAME_UPDATE` - which fire often (any roster detail, any name coming into
range, nameplates included). The addon post-hooks the header's OnShow / OnHide / OnEvent / OnAttributeChanged
(`HookScript`) and, straight after the header's pass - the same frame, so FUF's line is never drawn (waiting a
frame made the block flicker) - moves each shown button to its unit's place: `party1`..`party4` by
Blizzard's mapping (FriendlyTargetingActionBar.lua), `player` in the middle. Placement goes by the button's
`unit` attribute, so FUF's sort by role doesn't matter. Spacing comes from the header's own attributes
(`yOffset` / `xOffset` between members, `columnSpacing` between lines), so castbars, party targets and pets
FUF fits between frames still fit.

- Out of combat only: the buttons are protected. So for combat the header stops hearing those two events
  (unregistered at `PLAYER_REGEN_DISABLED`, before the lockdown; registered again at `PLAYER_REGEN_ENABLED`),
  else it would line the block up and nothing could move it back until combat ends. A roster change in combat
  (someone joins or leaves) shows when combat ends: the header is laid out again then (Hide + Show, as FUF
  does). Until then a leaver's frame stays, and a newcomer has none.
- Each button gets one anchor, on the header's own `point` attribute: if the header lines the block up anyway
  in combat (shown by its visibility driver), its SetPoint replaces this one cleanly, and the cross comes back
  after combat.
- A raid in the block (any unit that isn't party1-4 / player): FUF's layout is left alone.
- FUF's test mode (its `ForeverUnitFramesPartyTest1..5` members) is arranged the same way.
- It writes only FUF's frames' anchors; nothing of Blizzard's gamepad UI.

Limits: FUF's mover and options outline still show the block as a column; pets in FUF's "list" layout hang
under the header's bottom (pets "beside" their member follow it).

## Tests

`tests/run.sh` (or `tests/run.ps1`; luajit, or Neovim's `nvim -l`) from the repo root runs each suite in its
own process. `static`: the TOC, the package, every file valid Lua 5.1 and reading only the globals it means
to. The other suites: the addon's behaviour against mocks of the game's widgets. Only the game can confirm:

- [ ] It loads with no Lua error (`/console scriptErrors 1` first).
- [ ] In a party: the frames form the diamond, and RB/LB (friendly modifier) + each D-pad direction targets
      the member placed in that direction.
- [ ] Left and right frames' auras clear each other (else `/partydpad gap 100`...).
- [ ] No flicker out of combat (in town, with nameplates about; someone joining or leaving).
- [ ] The diamond holds through a fight, with no "Interface action failed".
- [ ] Someone leaves / joins in combat: their frame goes / comes when combat ends, in the right place.
- [ ] FUF test mode (`/fuf` > Test mode) shows the pretend members as a diamond.
- [ ] `/fuf unlock`: dragging the block moves the whole cross.
- [ ] `/partydpad off` puts FUF's column back at once; `on` brings the diamond back; both stick across
      `/reload`.
