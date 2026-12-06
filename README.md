# D-pad Party Frames

Lays your party frames out like the D-pad - party1 up, party2 right, party3 down, party4 left - so the
controller's party targeting matches what you see. Healers, and anyone who targets party members a lot with a
controller, watch the health bars, not the crossbar's portraits: with the frames in a column, every press means
working out which direction the dropping bar is. In the cross, the bar you see is the direction you press.

For World of Warcraft: Forever (Interface 16001). Tested with Forever Unit Frames and Blizzard's raid-style party
frames.

Uses the gamepad's party targeting (Settings > Gamepad; CVar `GamepadUsePartyTargeting`): holding the
friendly-targeting shoulder turns the D-pad into party1 up, party2 right, party3 down, party4 left (and the bottom
face button into you). Party1..4 are join-order slots, not places on the screen - which is why the frames have to
match them.

![Blizzard's raid-style party frames laid out like the D-pad](media/listing/01-blizzard-raid-style.png)

```
        [party1]                        [party1]
[party4]        [party2]        [party4][player][party2]
        [party3]                        [party3]
  the player not in the block     the player in the block
```

## Which party frames

- **Unit frame addons** whose party block is a `SecureGroupHeaderTemplate` header - Forever Unit Frames, and most
  unit frame addons (oUF-based and others). Found by themselves: any header that shows party members.
- **Blizzard's party frames**, classic or raid-style (Edit Mode's "Raid-Style Party Frames").

A unit frame addon that builds its party frames some other way needs its own adapter.

## Using it

`/dpadparty` - says whether it's on; `/dpadparty on` / `/dpadparty off`. `/dpadparty gap <0-400>`: extra room
between the frames side by side, for every kind of party frame; `/dpadparty gap reset`: each kind's own again -
60 for unit frame addons (they draw buffs and debuffs beside a member: FUF buffs left, debuffs right), 20 for
Blizzard's classic frames (auras along the bottom, growing right; on top of Blizzard's own 10), 8 for its
raid-style ones (auras inside; the same as between their rows).
`/dpadparty debug`: every 10 s, what reached the party frames (`header attribute <name>`, `header OnEvent
<event>`, `Blizzard party layout`...), how often a header laid itself out (`header pass`), and how many frames this
addon moved (`frames moved`). In steady play: no passes, no frames moved.

Move the block as before (your frame addon's movers, or Edit Mode for Blizzard's): the cross hangs from the
block's anchor the way the block grew from it.

## How it works

`Core.lua` has the settings, the cross (`ns.Offsets`: each unit's anchor offset, on the pixel grid), an event hub
and `/dpadparty`; `Headers.lua` and `Blizzard.lua` each handle one kind of party frame.

### Group headers (Headers.lua)

A hook on `SecureGroupHeader_Update` (a header's events and attribute changes run it by name) finds the headers:
one is taken on once it shows party members and nothing but party1..4 and the player - so a raid group's header
never is. Blizzard's `configureChildren` (SecureGroupHeaders.lua) lays a header's buttons out in its line whenever
it is shown, given an attribute, or hears `GROUP_ROSTER_UPDATE` / `UNIT_NAME_UPDATE`. Each button goes to its unit's
place by its `unit` attribute (sorting by role doesn't matter), with the header's own spacing (`yOffset` / `xOffset`
along its line, `columnSpacing` between lines) plus the side gap; the cross hangs from the point the header itself
is anchored by.

- **The moment a button gets its unit**, before the header goes on - moving them after the whole pass, even in the
  same frame, made the text shake. Out of combat: a `HookScript` on the button's OnAttributeChanged. In combat
  addon code may not move it, so it carries a snippet the header runs as secure code as it hands the button its
  unit (configureChildren's `refreshUnitChange`): a roster change mid-fight lands in place at once. The places are
  the button's attributes (`dpad-point`, `dpad-corner`, `dpad-x-<unit>`, `dpad-y-<unit>`), kept up to date out of
  combat. Blizzard refuses a snippet in a pass that addon code started (`CallRestrictedClosure`: "Cannot call
  restricted closure from insecure code") and the refusal ends the pass - FUF shows its header from its own code
  when it builds buttons, for one - so the snippets are on only for combat: put on at `PLAYER_REGEN_DISABLED`,
  before the lockdown, taken off at `PLAYER_REGEN_ENABLED`. A button with a `refreshUnitChange` of its own keeps it
  (`do ... end`, then this one), and gets it back after combat. Blizzard also refuses a snippet with the word
  `function` or a brace in it, comments included.
- **Fewer passes**, since each moves the buttons into the line and back:
  - Blizzard's visibility driver (SecureStateDriver.lua's `resolveDriver`; addons hide their party block in raids
    with one) sets the header's `statehidden` every 0.2 s and on every target change, modifier key and more,
    changed or not - and every attribute change was a pass: five a second. The header's own switch, `"_ignore"`
    (`SecureGroupHeader_OnAttributeChanged` makes no pass while it's set), stays on while this is on. Addons set and
    clear it around their restyles (FUF to nil, not to what it was), so it goes back on each time this lays the
    header out - only when it's off, never over an addon's own value. Any other attribute change still gets its
    pass, one frame later (an addon restyling with attributes alone still sees its change).
  - `UNIT_NAME_UPDATE` fires all the time (every nameplate). A header needs it only to sort by name, so one that
    doesn't (`sortMethod` not NAME / NAMELIST, no `nameList`) doesn't hear it while this is on. When a party
    member's name changes (it resolves after joining) the addon asks for a pass itself (`"_ignore"` off for it, on
    again), as that event did: FUF redraws a member whose name changed in one.
- Each button gets one anchor, on the header's own `point`, so the header's SetPoint replaces it instead of adding
  a second one; buttons already in place are left alone.
- FUF's test mode (its `ForeverUnitFramesPartyTest1..5` members) is arranged the same way.

### Blizzard's party frames (Blizzard.lua)

- **Classic**: `PartyFrame`'s four `PartyMemberFrame`s, frame N always party N (`PartyMemberFrameMixin:Setup`) -
  each goes by its slot, not its `unit` attribute, which a vehicle swaps. Its room between members is Blizzard's
  (`PartyFrame.spacing`). Followed with `hooksecurefunc(PartyFrame, "Layout")` - Mixin put `Layout` on the frame.
- **Raid-style**: `CompactPartyFrame`'s members, the player and party1..4, sorted again on every roster change - each
  goes by its unit; the player in the middle; under the block's title and lined up with it as Blizzard's own layout
  is - centred under it in a column, from the left in rows (Edit Mode's horizontal groups; read from where Blizzard
  anchored the title) - rows 8 apart (Blizzard's touch). Edit Mode shows every slot, those without a member as the
  player (`RefreshMembers`' usePlayerOverride): the first goes in the middle, the others to the free places - the
  whole cross, to preview without a full group. Followed with
  `hooksecurefunc("CompactRaidGroup_UpdateLayout")`, filtered to `CompactPartyFrame` (its `RefreshMembers` ends with it).
- **In combat** Blizzard lays them out again on a roster change, and nothing secure runs inside that layout to hook.
  A secure ticker puts them back: a `SecureHandlerStateTemplate` frame per kind, state driver `[combat] tock; idle`,
  so it ticks every 0.2 s in combat (SecureStateDriverManager) and sits idle out of it. Each tick moves only the
  frames whose rect (`GetRect`) changed since it placed them - in steady combat, none. (A frame's `GetPoint` can't
  tell: in combat it returns nothing for a frame anchored to one without a handle, as Blizzard's are.) Its places
  are its own attributes, its frames frame refs. Made at login (protected frames), or after combat when a `/reload`
  landed in one.
- Nothing of Blizzard's is written to but these frames' anchors, and none of its functions is called - not even to
  lay them out again when this is switched off (that would run Blizzard's layout as addon code): `/dpadparty off`
  stops the tickers, and Blizzard's next layout (the next roster change) or a `/reload` brings its column back.
- With another addon's party frames, Blizzard's stay hidden (FUF conceals them), and so untouched.

Limits: a frame addon's mover outline (and Edit Mode's) still shows the block as a column; pets in a list under the
block hang under the block's bottom (pets beside their member follow it). With Blizzard's frames, a roster change in
combat shows Blizzard's column for up to 0.2 s before the ticker puts the frames back. A `/reload` in combat skips
`PLAYER_REGEN_DISABLED`: no header snippets for that fight, so a roster change in it lines a header up until the
fight ends. With FUF's "hide in raid" off, FUF shows its block from its own code; if it does that in the same moment
combat ends, before the snippets come off, Blizzard refuses the snippet once (a Lua error) - with it on (the
default) FUF shows the block through a state driver, which Blizzard runs as secure code.

## Tests

`tests/run.sh` (or `tests/run.ps1`; luajit, or Neovim's `nvim -l`) from the repo root runs each suite in its own
process. `static`: the TOC, the package, every file valid Lua 5.1 and reading only the globals it means to.
`headers`: FUF's header and another addon's (a row, anchored by its centre, sorted by name, a snippet of its own), a
raid group's header. `blizzard`: Blizzard's classic and raid-style frames and their tickers. The mocks: strict widgets
(`tests/lib/widgets.lua`), Blizzard's restricted environment for the snippets (`tests/lib/secure.lua`,
`restricted_env.lua` generated from the UI source - from Gesture Commands, with `HANDLE:SetPoint` / `GetRect` added),
and minimal Blizzard layouts (ClearAllPoints + SetPoint chains, as theirs). Only the game can confirm:

- [ ] It loads with no Lua error (`/console scriptErrors 1` first).
- [ ] **FUF** (the regression check): the diamond out of combat and in a fight, no shaking text, someone joining or
      leaving mid-fight goes straight to their place; `/dpadparty debug` shows `header attribute statehidden` (about
      50) but no `header pass` and no `frames moved` while nothing changes.
- [ ] Combat ends: no Lua error ("Cannot call restricted closure from insecure code").
- [ ] **Blizzard's classic frames** (FUF off for a session - FUF hides Blizzard's): the diamond; a fight; someone
      joining or leaving mid-fight - back in place within a moment.
- [ ] **Blizzard's raid-style frames** (Edit Mode > Party Frames > "Raid-Style Party Frames"): the plus, you in the
      middle, centred under "Party"; Edit Mode's preview shows the whole plus; the same fight checks.
- [ ] Left and right frames' auras clear each other (else `/dpadparty gap 100`...).
- [ ] Another unit frame addon's party block, if there's one to try.
- [ ] `/dpadparty off` / `on`; both stick across `/reload`.
