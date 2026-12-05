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
its right. `/partydpad debug`: every 10 s, what reached FUF's party block (`header attribute <name>`,
`header OnEvent <event>`, `header OnShow`...), how often it laid itself out (`header pass`), and how many frames
this addon moved (`frames moved`). In steady play: `header attribute statehidden` about 50 (Blizzard's
visibility driver, now without effect) and no passes, no frames moved. Move the block with FUF's movers as before (`/fuf unlock`); the cross
hangs from the block's corner the way FUF grows it (top-left by default).

## How it works

FUF's party block is a `SecureGroupHeaderTemplate` header (`ForeverUnitFramesParty`). Blizzard's
`configureChildren` (SecureGroupHeaders.lua) lays its buttons out in FUF's line whenever it is shown, given an
attribute, or hears `GROUP_ROSTER_UPDATE` / `UNIT_NAME_UPDATE`. Each button goes to its unit's place:
`party1`..`party4` by Blizzard's mapping (FriendlyTargetingActionBar.lua), `player` in the middle; by the
button's `unit` attribute, so FUF's sort by role doesn't matter. Spacing comes from the header's own attributes
(`yOffset` / `xOffset` between members, `columnSpacing` between lines), so castbars, party targets and pets
FUF fits between frames still fit.

- **Out of combat** each button goes to its unit's place the moment the header hands it its unit (a
  `HookScript` on the button's OnAttributeChanged), before the header goes on - the same moment as the combat
  snippet below. Moving the buttons back after the whole pass, even in the same frame, made the text shake. The
  header's OnShow / OnHide / OnEvent / OnAttributeChanged are post-hooked too, to work the places out again when
  FUF restyles the block; buttons already in place are left alone.
- **Fewer passes.** Every pass moves the buttons into FUF's line and back, so the needless ones are cut:
  - Blizzard's visibility driver (SecureStateDriver.lua's `resolveDriver`; FUF hides the party block in raids
    with one) sets the header's `statehidden` every 0.2 s and on every target change, modifier key and more,
    changed or not - and every attribute change was a pass: five a second. The header's own switch,
    `"_ignore"` (`SecureGroupHeader_OnAttributeChanged` makes no pass while it's set), stays on while this is on.
    FUF sets and clears it around its restyles (to nil, not to what it was), so it goes back on after each:
    FUF ends a restyle by hiding the header (and showing it), and this follows the hide. Never over FUF's own
    value. The block still lays out when shown and on `GROUP_ROSTER_UPDATE`, as FUF needs.
  - `UNIT_NAME_UPDATE` fires all the time (every nameplate). The header needs it only to sort by name (FUF sorts
    by index), so it doesn't hear it while this is on (unregistered out of combat). When a party member's name
    changes (it resolves after joining) the addon asks for a pass itself - `"_ignore"` off for it, on again -
    as that event did: FUF redraws a member whose name changed in one.
- **In combat** addon code may not move the buttons, so each carries a snippet the header runs as secure code
  as it hands the button its unit (configureChildren's `refreshUnitChange`): the button goes to its unit's place
  in that same pass - a roster change mid-fight included. The places are the button's attributes
  (`dpad-point`, `dpad-corner`, `dpad-x-<unit>`, `dpad-y-<unit>`), kept up to date out of combat. Blizzard
  refuses a snippet in a pass that addon code started (`CallRestrictedClosure`: "Cannot call restricted closure
  from insecure code"), and the refusal ends the pass - FUF shows the header from its own code when it builds
  buttons, for one - so the snippets are on only for combat: put on at `PLAYER_REGEN_DISABLED`, before the
  lockdown, taken off at `PLAYER_REGEN_ENABLED`. Blizzard also refuses a snippet with the word `function` or a
  brace in it, comments included.
- Each button gets one anchor, on the header's own `point` attribute, so the header's SetPoint replaces it
  instead of adding a second one.
- A raid in the block (any unit that isn't party1-4 / player): FUF's layout is left alone.
- FUF's test mode (its `ForeverUnitFramesPartyTest1..5` members) is arranged the same way.
- It writes only FUF's frames (anchors, attributes, the header's `"_ignore"` and `UNIT_NAME_UPDATE`); nothing
  of Blizzard's gamepad UI. `/partydpad off` gives the header back as it was.

Limits: FUF's mover and options outline still show the block as a column; pets in FUF's "list" layout hang
under the header's bottom (pets "beside" their member follow it). A `/reload` in combat skips
`PLAYER_REGEN_DISABLED`: no snippets for that fight, so a roster change in it lines the block up until the
fight ends. With FUF's "hide in raid" off, FUF shows the block from its own code; if it does that in the same
moment combat ends, before the snippets come off, Blizzard refuses the snippet once (a Lua error) - with it on
(the default) FUF shows the block through a state driver, which Blizzard runs as secure code.

## Tests

`tests/run.sh` (or `tests/run.ps1`; luajit, or Neovim's `nvim -l`) from the repo root runs each suite in its
own process. `static`: the TOC, the package, every file valid Lua 5.1 and reading only the globals it means
to. The other suites: the addon's behaviour against mocks of the game's widgets. Only the game can confirm:

- [ ] It loads with no Lua error (`/console scriptErrors 1` first).
- [ ] In a party: the frames form the diamond, and RB/LB (friendly modifier) + each D-pad direction targets
      the member placed in that direction.
- [ ] Left and right frames' auras clear each other (else `/partydpad gap 100`...).
- [ ] No flicker and no shaking text out of combat (in town, with nameplates about); `/partydpad debug` shows
      `header attribute statehidden` (about 50) but no `header pass` and no `frames moved` while nothing
      changes.
- [ ] The diamond holds through a fight, with no "Interface action failed" and no Lua error.
- [ ] Someone leaves / joins in combat: their frame goes / comes at once, in the right place.
- [ ] Combat ends: no Lua error ("Cannot call restricted closure from insecure code").
- [ ] FUF test mode (`/fuf` > Test mode) shows the pretend members as a diamond.
- [ ] `/fuf unlock`: dragging the block moves the whole cross.
- [ ] `/partydpad off` puts FUF's column back at once; `on` brings the diamond back; both stick across
      `/reload`.
