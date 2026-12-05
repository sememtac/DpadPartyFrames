-- Party D-pad Layout: behaviour tests against mocks of the game's widgets. Run: tests/run.sh (from the repo root).
local lib = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/\\]*$", "") .. "lib/"
local H = dofile(lib .. "harness.lua")
local W = dofile(lib .. "widgets.lua")
local check = H.check

-- ---- a small game world -------------------------------------------------------------------------------------
local world = { combat = false, printed = {}, timers = {} }
W.install({ inCombat = function() return world.combat end,
	isAddonCaller = function(level) return H.isAddonSource(H.callerSource(level + 1)) end })
function InCombatLockdown() return world.combat end
function print(s) world.printed[#world.printed + 1] = s end
function strtrim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
function tinsert(t, v) table.insert(t, v) end
SlashCmdList = {}
UIParent = W.CreateFrame("Frame", "UIParent")
C_Timer = { After = function(_, fn) world.timers[#world.timers + 1] = fn end }
-- PixelUtil.GetNearestPixelSize with one UI unit per pixel: Blizzard's Round (floor of x + 0.5).
PixelUtil = { GetNearestPixelSize = function(v, scale) return math.floor(v * scale + 0.5) / scale end }

-- The next frame: the timers due.
local function nextFrame()
	local due = world.timers
	world.timers = {}
	for _, fn in ipairs(due) do fn() end
end

-- ---- FUF's party header, as SecureGroupHeaderTemplate runs it -----------------------------------------------
-- configureChildren (SecureGroupHeaders.lua), one column: the first button at the header's point, each next
-- one under the one before, the unit set after the SetPoint; buttons past the roster hidden and cleared. It's
-- Blizzard's secure code, allowed in combat.
local W_, H_ = 198, 53
local roster = {}
local header, buttons
local function configure(self)
	local was = W.inSecure
	W.inSecure = true
	local point = self.attrs.point or "TOP"
	local previous
	for i, unit in ipairs(roster) do
		local button = self.attrs["child" .. i]
		if previous then button:SetPoint(point, previous, "BOTTOM", 0, self.attrs.yOffset) else button:SetPoint(point, self, point, 0, 0) end
		button.attrs.unit = unit
		button:Show()
		previous = button
	end
	for i = #roster + 1, #buttons do
		buttons[i]:Hide()
		buttons[i]:ClearAllPoints()
		buttons[i].attrs.unit = nil
	end
	W.inSecure = was
end
local function makeHeader()
	header = W.CreateFrame("Frame", "ForeverUnitFramesParty", UIParent, "SecureGroupHeaderTemplate")
	header.protected = true
	header.shown = false
	header.attrs = { point = "TOP", yOffset = -27, columnSpacing = 27 }
	header:SetPoint("TOPLEFT", UIParent, "CENTER", -680, 80)
	header:RegisterEvent("GROUP_ROSTER_UPDATE")
	header:RegisterEvent("UNIT_NAME_UPDATE")
	header.scripts.OnShow = configure
	header.scripts.OnEvent = function(self) if self:IsVisible() then configure(self) end end
	header.scripts.OnAttributeChanged = function(self) if self:IsVisible() then configure(self) end end
	buttons = {}
	for i = 1, 5 do
		local button = W.CreateFrame("Button", "ForeverUnitFramesPartyUnitButton" .. i, header, "SecureUnitButtonTemplate")
		button.protected = true
		button.shown = false
		button:SetSize(W_, H_)
		header.attrs["child" .. i] = button
		buttons[i] = button
	end
end
-- The game's GROUP_ROSTER_UPDATE, to every frame registered (the header, if it still is).
local function rosterUpdate(...)
	roster = { ... }
	W.fireEvent("GROUP_ROSTER_UPDATE")
end
-- Where a button's one anchor is: its point, frame, relative point, x, y.
local function at(button) return table.concat({ tostring(button.point[1]), button.point[2] == header and "header" or tostring(button.point[2] and (button.point[2].name or "frame")), tostring(button.point[3]), tostring(button.point[4]), tostring(button.point[5]) }, " ") end
local function unitButton(unit) for _, b in ipairs(buttons) do if b.attrs.unit == unit then return b end end end

-- ---- load ---------------------------------------------------------------------------------------------------
H.loadAddon({})
check(SlashCmdList.PARTYDPADLAYOUT ~= nil and SLASH_PARTYDPADLAYOUT1 == "/partydpad", "/partydpad")
-- The game loads the saved table after the addon's files, then fires ADDON_LOADED.
PartyDpadLayoutDB = nil
W.fireEvent("ADDON_LOADED", "PartyDpadLayout")
check(type(PartyDpadLayoutDB) == "table", "the saved table, once the game has loaded it")

-- Logged in fighting: FUF makes the header after combat, in its own handler - which runs after the addon's
-- (FUF's frame here is made later, so it hears the event later).
W.fireEvent("PLAYER_LOGIN")
nextFrame()
local fuf = W.CreateFrame("Frame")
fuf.events.PLAYER_REGEN_ENABLED = true
fuf.scripts.OnEvent = function()
	if header then return end
	makeHeader()
	roster = { "party1", "party2", "party3", "party4" }
	header:Show()
end
W.fireEvent("PLAYER_REGEN_ENABLED")
check(at(unitButton("party2")) == "TOP ForeverUnitFramesPartyUnitButton1 BOTTOM 0 -27", "(the mock header lines the block up)")
nextFrame() -- Attach
nextFrame() -- the layout it schedules

-- ---- the side gap ---------------------------------------------------------------------------------------------
-- By default 60 more between the frames side by side, for their auras: 27 + 60 = 87, right at 285, up and
-- down centred at 142.5 (snapped to 143).
check(at(unitButton("party4")) == "TOP header TOPLEFT 99 -80" and at(unitButton("party2")) == "TOP header TOPLEFT 384 -80", "default side gap: " .. at(unitButton("party2")))
check(at(unitButton("party1")) == "TOP header TOPLEFT 242 0" and at(unitButton("party3")) == "TOP header TOPLEFT 242 -160", "up and down centred over it")
SlashCmdList.PARTYDPADLAYOUT("gap 1000")
check(PartyDpadLayoutDB.gap == 400 and world.printed[#world.printed]:find("side gap 400", 1, true), "/partydpad gap: at most 400, and it says so")
SlashCmdList.PARTYDPADLAYOUT("gap -5")
check(PartyDpadLayoutDB.gap == 0, "...at least 0")
nextFrame()

-- ---- the diamond: no player in the block ----------------------------------------------------------------------
-- 198 x 53 frames, 27 between lines and between members: left 0-198, right 225-423, up and down centred on
-- the gap (112.5, snapped to 113), rows 80 apart. Anchored by the header's point (TOP) to its corner.
check(at(unitButton("party1")) == "TOP header TOPLEFT 212 0", "party1 up: " .. at(unitButton("party1")))
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "party2 right: " .. at(unitButton("party2")))
check(at(unitButton("party3")) == "TOP header TOPLEFT 212 -160", "party3 down: " .. at(unitButton("party3")))
check(at(unitButton("party4")) == "TOP header TOPLEFT 99 -80", "party4 left: " .. at(unitButton("party4")))
local single = true
for _, b in ipairs(buttons) do if b.shown and #b.points ~= 1 then single = false end end
check(single, "one anchor per button, so the header's own SetPoint of that point replaces it")

-- The header lines the block up on every roster or name update; the cross is back before the screen is drawn
-- (no frame to wait for: that would show FUF's line for a frame - a flicker).
W.fireEvent("UNIT_NAME_UPDATE", "party2")
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "a name update: the cross back in the same frame")

-- A smaller group: each member still in its direction.
rosterUpdate("party1", "party2")
check(at(unitButton("party1")) == "TOP header TOPLEFT 212 0" and at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "two members: up and right")
check(not buttons[3].shown and buttons[3].point == nil, "the header's spare buttons stay hidden and unplaced")

-- Sorted by role (FUF's partySortRole): placed by unit, not by button.
rosterUpdate("party3", "party1", "party4", "party2")
check(buttons[1].attrs.unit == "party3" and at(buttons[1]) == "TOP header TOPLEFT 212 -160", "the first button, holding party3, goes down")
check(at(buttons[2]) == "TOP header TOPLEFT 212 0", "the second, holding party1, goes up")

-- ---- with the player in the block: a plus, the player in the middle ------------------------------------------
rosterUpdate("player", "party1", "party2", "party3", "party4")
check(at(unitButton("player")) == "TOP header TOPLEFT 324 -80", "player in the middle: " .. at(unitButton("player")))
check(at(unitButton("party1")) == "TOP header TOPLEFT 324 0", "party1 over it")
check(at(unitButton("party4")) == "TOP header TOPLEFT 99 -80" and at(unitButton("party2")) == "TOP header TOPLEFT 549 -80", "party4 left of it, party2 right")
check(at(unitButton("party3")) == "TOP header TOPLEFT 324 -160", "party3 under it")

-- ---- combat: the header kept from lining the block up --------------------------------------------------------
rosterUpdate("party1", "party2", "party3", "party4")
W.fireEvent("PLAYER_REGEN_DISABLED") -- just before the lockdown
world.combat = true
W.blockedMessages = 0
check(not header.events.GROUP_ROSTER_UPDATE and not header.events.UNIT_NAME_UPDATE, "in combat the header doesn't hear roster or name updates")
W.fireEvent("UNIT_NAME_UPDATE", "party2")
W.fireEvent("GROUP_ROSTER_UPDATE") -- a roster detail, same members
nextFrame()
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "...so the cross holds through them")
rosterUpdate("party1", "party2", "party3") -- someone left mid-fight
check(at(unitButton("party4")) == "TOP header TOPLEFT 99 -80", "a roster change in combat waits (the leaver's frame stays)")
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
check(header.events.GROUP_ROSTER_UPDATE and header.events.UNIT_NAME_UPDATE, "after combat the header hears them again")
check(unitButton("party4") == nil and at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "...catches up with the roster, and the cross is back at once")
-- Another fight: the header lines up anyway (shown by its visibility driver, secure). That stands until
-- combat ends.
W.fireEvent("PLAYER_REGEN_DISABLED")
world.combat = true
W.inSecure = true
header:Hide()
header:Show()
W.inSecure = false
nextFrame()
check(at(unitButton("party2")) == "TOP ForeverUnitFramesPartyUnitButton1 BOTTOM 0 -27", "the header's own line in combat stands")
check(W.blockedMessages == 0, "nothing tried on a protected frame in combat")
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "...the cross back as combat ends")

-- ---- a raid in the block: left alone ----------------------------------------------------------------------------
rosterUpdate("raid1", "raid2", "raid3")
check(at(unitButton("raid2")) == "TOP ForeverUnitFramesPartyUnitButton1 BOTTOM 0 -27", "raid units: FUF's layout")

-- ---- other growth corners ----------------------------------------------------------------------------------------
-- Growing up (FUF's "reverse"): the header hangs from its bottom-left; the cross sits on it.
header:ClearAllPoints()
header:SetPoint("BOTTOMLEFT", UIParent, "CENTER", -680, -200)
header.attrs.point = "BOTTOM"
header.attrs.yOffset = 27
rosterUpdate("party1", "party2", "party3", "party4")
nextFrame()
check(at(unitButton("party3")) == "BOTTOM header BOTTOMLEFT 212 0", "growing up: party3 on the bottom edge: " .. at(unitButton("party3")))
check(at(unitButton("party1")) == "BOTTOM header BOTTOMLEFT 212 160", "party1 two rows above")
-- A row (FUF's horizontal orientation): xOffset between members, columnSpacing between rows.
header:ClearAllPoints()
header:SetPoint("TOPLEFT", UIParent, "CENTER", -680, 80)
header.attrs.point = "LEFT"
header.attrs.xOffset, header.attrs.yOffset, header.attrs.columnSpacing = 12, 0, 40
rosterUpdate("party1", "party2", "party3", "party4")
nextFrame()
-- gapX 12: right at 210, centre (198 + 12) / 2 = 105; gapY 40: rows 93 apart; LEFT is half a frame down.
check(at(unitButton("party2")) == "LEFT header TOPLEFT 210 -119.5", "a row's spacing across, its line gap down: " .. at(unitButton("party2")))
check(at(unitButton("party1")) == "LEFT header TOPLEFT 105 -26.5", "party1: " .. at(unitButton("party1")))
header.attrs.point, header.attrs.xOffset, header.attrs.yOffset, header.attrs.columnSpacing = "TOP", 0, -27, 27
rosterUpdate("party1", "party2", "party3", "party4")
nextFrame()

-- ---- FUF's test mode ------------------------------------------------------------------------------------------------
-- Pretend members on a plain block, each placed from the block's top-left; the header hidden.
local block = W.CreateFrame("Frame", nil, UIParent)
local fakes = {}
for i = 1, 4 do
	local fake = W.CreateFrame("Button", "ForeverUnitFramesPartyTest" .. i, block, "SecureUnitButtonTemplate")
	fake.protected = true
	fake:SetSize(W_, H_)
	fake:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -(i - 1) * 80)
	fakes[i] = fake
end
header:Hide()
nextFrame()
local function atBlock(b) return table.concat({ b.point[1], b.point[2] == block and "block" or "?", b.point[3], b.point[4], b.point[5] }, " ") end
check(atBlock(fakes[1]) == "TOPLEFT block TOPLEFT 113 0" and atBlock(fakes[2]) == "TOPLEFT block TOPLEFT 225 -80", "test mode: pretend party1 up, party2 right")
check(atBlock(fakes[3]) == "TOPLEFT block TOPLEFT 113 -160" and atBlock(fakes[4]) == "TOPLEFT block TOPLEFT 0 -80", "pretend party3 down, party4 left")
for _, fake in ipairs(fakes) do fake:Hide() end
header:Show()
nextFrame()

-- ---- the slash command --------------------------------------------------------------------------------------
rosterUpdate("party1", "party2", "party3", "party4")
SlashCmdList.PARTYDPADLAYOUT("off")
check(PartyDpadLayoutDB.enabled == false and world.printed[#world.printed]:find("Off", 1, true), "/partydpad off: off, and it says so")
nextFrame()
check(at(unitButton("party2")) == "TOP ForeverUnitFramesPartyUnitButton1 BOTTOM 0 -27", "off: FUF's line back at once")
rosterUpdate("party1", "party2", "party3")
nextFrame()
check(at(unitButton("party2")) == "TOP ForeverUnitFramesPartyUnitButton1 BOTTOM 0 -27", "off: left alone")
W.fireEvent("PLAYER_REGEN_DISABLED")
check(header.events.GROUP_ROSTER_UPDATE and header.events.UNIT_NAME_UPDATE, "off: the header keeps its events in combat")
W.fireEvent("PLAYER_REGEN_ENABLED")
SlashCmdList.PARTYDPADLAYOUT("on")
check(PartyDpadLayoutDB.enabled == true and world.printed[#world.printed]:find("On", 1, true), "/partydpad on: back on")
nextFrame()
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "on: the diamond again")
-- Off in combat: FUF's line once combat ends, and the header's events back.
W.fireEvent("PLAYER_REGEN_DISABLED")
world.combat = true
SlashCmdList.PARTYDPADLAYOUT("off")
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "off in combat: nothing moved yet")
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
nextFrame()
check(at(unitButton("party2")) == "TOP ForeverUnitFramesPartyUnitButton1 BOTTOM 0 -27", "...and FUF's line after it")
check(header.events.GROUP_ROSTER_UPDATE and header.events.UNIT_NAME_UPDATE, "...with its events")
SlashCmdList.PARTYDPADLAYOUT("on")
nextFrame()

check(#W.violations == 0, "nothing done that Blizzard's widgets refuse (" .. table.concat(W.violations, ", ") .. ")")
H.finish()
