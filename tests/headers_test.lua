-- Party D-pad Layout, Headers.lua: party frames a SecureGroupHeaderTemplate makes - Forever Unit Frames' party block
-- as the fixture. Behaviour tests against mocks of the game's widgets. Run: tests/run.sh (from the repo root).
local lib = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/\\]*$", "") .. "lib/"
local H = dofile(lib .. "harness.lua")
local W = dofile(lib .. "widgets.lua")
local S = dofile(lib .. "secure.lua")
local check = H.check

-- ---- a small game world -------------------------------------------------------------------------------------
local world = { combat = false, printed = {}, timers = {}, tickers = {}, names = {}, SECRET = {} }
-- Attribute changes run the frame's OnAttributeChanged (as secure code, whoever set the attribute).
W.install({ inCombat = function() return world.combat end,
	isAddonCaller = function(level) return H.isAddonSource(H.callerSource(level + 1)) end,
	onSetAttribute = function(frame, k, v)
		frame.attrs[k] = v
		if frame.scripts.OnAttributeChanged then frame.scripts.OnAttributeChanged(frame, k, v) end
	end })
function InCombatLockdown() return world.combat end
function print(s) world.printed[#world.printed + 1] = s end
function strtrim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
function tinsert(t, v) table.insert(t, v) end
SlashCmdList = {}
UIParent = W.CreateFrame("Frame", "UIParent")
C_Timer = {
	After = function(_, fn) world.timers[#world.timers + 1] = fn end,
	NewTicker = function(_, fn)
		local t = { fn = fn, Cancel = function(self) self.cancelled = true end }
		world.tickers[#world.tickers + 1] = t
		return t
	end,
}
-- PixelUtil.GetNearestPixelSize with one UI unit per pixel: Blizzard's Round (floor of x + 0.5).
PixelUtil = { GetNearestPixelSize = function(v, scale) return math.floor(v * scale + 0.5) / scale end }
function UnitName(unit) return world.names[unit] end
-- Values the game hides from addon code.
function issecretvalue(v) return v == world.SECRET end

-- Blizzard's restricted environment, for the snippet the header runs.
local R = S.new({ inCombat = function() return world.combat end, GetActionInfo = function() end,
	enterSecure = function() local was = W.inSecure; W.inSecure = true; return was end,
	leaveSecure = function(was) W.inSecure = was end })

-- Blizzard's functions the addon hooks (hooksecurefunc: the original, then the hook) or calls.
function hooksecurefunc(a, b, c)
	local t, name, hook = _G, a, b
	if type(a) == "table" then t, name, hook = a, b, c end
	local original = assert(t[name], "hooksecurefunc: no " .. tostring(name))
	t[name] = function(...)
		local r = { original(...) }
		hook(...)
		return unpack(r)
	end
end
RegisterStateDriver = R.registerStateDriver
SecureHandlerSetFrameRef = R.setFrameRef
function CompactRaidGroup_UpdateLayout() end

-- The next frame: the timers due.
local function nextFrame()
	local due = world.timers
	world.timers = {}
	for _, fn in ipairs(due) do fn() end
end

-- ---- FUF's party header, as SecureGroupHeaderTemplate runs it -----------------------------------------------
-- configureChildren (SecureGroupHeaders.lua), one column: the first button at the header's point, each next
-- one under the one before; then its unit (SetAttribute: the button's OnAttributeChanged runs), then its
-- "refreshUnitChange" snippet - which Blizzard refuses (an error, ending the pass) when addon code started the
-- pass; buttons past the roster hidden and cleared; then child1's width (GetWidth - recorded here, where the
-- button is then) and the header's size. Passes from events and attribute changes are secure; from Show(), as
-- secure as whoever called it. SecureGroupHeader_OnAttributeChanged makes no pass while "_ignore" is set.
local W_, H_ = 198, 53
local roster = {}
local header, buttons
local passes, moves = 0, 0
local function configure(self, secure)
	passes = passes + 1
	local was = W.inSecure
	W.inSecure = true
	local point = self.attrs.point or "TOP"
	local previous
	for i, unit in ipairs(roster) do
		local button = self.attrs["child" .. i]
		if previous then button:SetPoint(point, previous, "BOTTOM", 0, self.attrs.yOffset) else button:SetPoint(point, self, point, 0, 0) end
		button:SetAttribute("unit", unit)
		local body = button.attrs.refreshUnitChange
		if type(body) == "string" then
			if not secure then
				W.inSecure = was
				error("Cannot call restricted closure from insecure code")
			end
			R.run(button, button, "self", body)
		end
		button:Show()
		previous = button
	end
	local spare = #roster + 1
	while self.attrs["child" .. spare] do
		local button = self.attrs["child" .. spare]
		button:Hide()
		button:ClearAllPoints()
		button:SetAttribute("unit", nil)
		spare = spare + 1
	end
	local first = self.attrs.child1
	self.child1AtWidth = first.point and { unpack(first.point) }
	W.inSecure = was
end
-- SecureGroupHeader_Update: a pass. The header's events and attribute changes run it by name
-- (SecureGroupHeader_OnEvent / _OnAttributeChanged), as secure code; its OnShow has it bound since the header was
-- made (the template's function=).
function SecureGroupHeader_Update(self) configure(self, W.inSecure) end
local function asSecure(fn, ...)
	local was = W.inSecure
	W.inSecure = true
	fn(...)
	W.inSecure = was
end
local function makeHeader()
	header = W.CreateFrame("Frame", "ForeverUnitFramesParty", UIParent, "SecureGroupHeaderTemplate")
	header.protected = true
	header.shown = false
	header.attrs = { point = "TOP", yOffset = -27, columnSpacing = 27, showPlayer = false }
	header:SetPoint("TOPLEFT", UIParent, "CENTER", -680, 80)
	header:RegisterEvent("GROUP_ROSTER_UPDATE")
	header:RegisterEvent("UNIT_NAME_UPDATE")
	local update = SecureGroupHeader_Update
	header.scripts.OnShow = function(self) update(self) end
	header.scripts.OnEvent = function(self) if self:IsVisible() then asSecure(SecureGroupHeader_Update, self) end end
	header.scripts.OnAttributeChanged = function(self, name)
		if name == "_ignore" or self.attrs._ignore then return end
		if self:IsVisible() then asSecure(SecureGroupHeader_Update, self) end
	end
	buttons = {}
	for i = 1, 5 do
		local button = W.CreateFrame("Button", "ForeverUnitFramesPartyUnitButton" .. i, header, "SecureUnitButtonTemplate")
		button.protected = true
		button.shown = false
		button:SetSize(W_, H_)
		local setPoint = button.SetPoint
		button.SetPoint = function(...) moves = moves + 1; return setPoint(...) end
		header.attrs["child" .. i] = button
		buttons[i] = button
	end
end
-- The game's GROUP_ROSTER_UPDATE, to every frame registered (the addon's first, then the header).
local function rosterUpdate(...)
	roster = { ... }
	W.fireEvent("GROUP_ROSTER_UPDATE")
end
-- Where a button's one anchor is: its point, frame, relative point, x, y.
local function at(button)
	if not (button and button.point) then return "(nowhere)" end
	return table.concat({ tostring(button.point[1]), button.point[2] == header and "header" or tostring(button.point[2] and (button.point[2].name or "frame")), tostring(button.point[3]), tostring(button.point[4]), tostring(button.point[5]) }, " ")
end
local function unitButton(unit) for _, b in ipairs(buttons) do if b.attrs.unit == unit then return b end end end
local function snippetsOn()
	for _, b in ipairs(buttons) do if b.attrs.refreshUnitChange == nil then return false end end
	return true
end
local function snippetsOff()
	for _, b in ipairs(buttons) do if b.attrs.refreshUnitChange ~= nil then return false end end
	return true
end
local LINE2 = "TOP ForeverUnitFramesPartyUnitButton1 BOTTOM 0 -27" -- FUF's line: the second button under the first
-- SecureStateDriverManager's tick for the header's visibility driver ("show"): every 0.2 s, and on target
-- changes, modifier keys...: Show, then "statehidden" set - changed or not (resolveDriver). Secure.
local function tick()
	local was = W.inSecure
	W.inSecure = true
	header:Show()
	header:SetAttribute("statehidden", nil)
	W.inSecure = was
end
-- FUF's restyle (Units.SetAttributes, then ShowHeader): attributes set with "_ignore" on, "_ignore" set back
-- to nil, the header hidden, then shown by its visibility driver.
local function fufRestyle(attributes)
	header:SetAttribute("_ignore", "attributeChanges")
	for k, v in pairs(attributes) do header:SetAttribute(k, v) end
	header:SetAttribute("_ignore", nil)
	header:Hide()
	tick()
end

-- ---- load ---------------------------------------------------------------------------------------------------
local ns = {}
H.loadAddon(ns)
check(SlashCmdList.PARTYDPADLAYOUT ~= nil and SLASH_PARTYDPADLAYOUT1 == "/partydpad", "/partydpad")
-- The game loads the saved table after the addon's files, then fires ADDON_LOADED.
PartyDpadLayoutDB = nil
W.fireEvent("ADDON_LOADED", "PartyDpadLayout")
check(type(PartyDpadLayoutDB) == "table", "the saved table, once the game has loaded it")

-- ---- the snippet, as Blizzard would take it --------------------------------------------------------------------
check(S.compileError(ns.SNIPPET, "self") == nil, "Blizzard compiles the snippet (no 'function', no braces)")
local problems = S.staticProblems(ns.SNIPPET, "self")
check(#problems == 0, "the snippet uses only what the restricted environment has (" .. table.concat(problems, "; ") .. ")")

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
	world.names = { party1 = "Vapa", party2 = "Myths", party3 = "Original", party4 = "Kora" }
	header:Show()
end
W.fireEvent("PLAYER_REGEN_ENABLED")
check(at(unitButton("party2")) == LINE2, "(the mock header lines the block up)")
nextFrame() -- set up, out of the pass that found it
check(header.events.UNIT_NAME_UPDATE == nil, "the header no longer hears UNIT_NAME_UPDATE")
check(header.events.GROUP_ROSTER_UPDATE == true, "...but still GROUP_ROSTER_UPDATE (roster changes, in combat too)")
check(snippetsOff(), "no snippets out of combat")
check(header.attrs._ignore == "partydpad", "the header's \"_ignore\" on: no pass on attribute changes")
local p0, m0 = passes, moves
for _ = 1, 25 do tick() end -- 5 s of the visibility driver
check(passes == p0 and moves == m0, "the visibility driver's ticks: no pass, nothing moved")

-- ---- the side gap ---------------------------------------------------------------------------------------------
-- By default 60 more between the frames side by side, for their auras: 27 + 60 = 87, right at 285, up and
-- down centred at 142.5 (snapped to 143).
check(at(unitButton("party4")) == "TOP header TOPLEFT 99 -80" and at(unitButton("party2")) == "TOP header TOPLEFT 384 -80", "default side gap: " .. at(unitButton("party2")))
check(at(unitButton("party1")) == "TOP header TOPLEFT 242 0" and at(unitButton("party3")) == "TOP header TOPLEFT 242 -160", "up and down centred over it")
SlashCmdList.PARTYDPADLAYOUT("gap 1000")
check(PartyDpadLayoutDB.gap == 400 and world.printed[#world.printed]:find("side gap 400", 1, true), "/partydpad gap: at most 400, and it says so")
SlashCmdList.PARTYDPADLAYOUT("gap -5")
check(PartyDpadLayoutDB.gap == 0, "...at least 0")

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
check(buttons[3].attrs["dpad-x-party2"] == 324 and buttons[3].attrs["dpad-y-party2"] == -80 and buttons[3].attrs["dpad-point"] == "TOP"
	and buttons[3].attrs["dpad-corner"] == "TOPLEFT", "every button carries the places, for the combat snippet")
check(buttons[5].attrs["dpad-x-party4"] == 99 and buttons[5].attrs["dpad-x-player"] == nil, "...the spare ones too; no place for the player when it isn't shown")

-- ---- out of combat: as few passes and moves as can be ------------------------------------------------------------
local p, m = passes, moves
W.fireEvent("UNIT_NAME_UPDATE", "nameplate7")
nextFrame()
check(passes == p and moves == m, "a nameplate's name: no pass, nothing moved")
rosterUpdate("party1", "party2", "party3", "party4")
check(passes == p + 1 and at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "a roster update: the header's pass, the cross back in the same frame")
check(header.child1AtWidth and header.child1AtWidth[2] == header and header.child1AtWidth[4] == 212,
	"each button in its place as the header hands it its unit (child1 there before the header asks its width)")
m = moves
nextFrame()
check(moves == m, "...and nothing moved again next frame (buttons already in place are left alone)")
-- A party member's name resolving makes a pass, as UNIT_NAME_UPDATE did (FUF redraws that member); the same
-- name again doesn't.
world.names.party2 = "Unknown"
rosterUpdate("party1", "party2", "party3", "party4")
p = passes
world.names.party2 = "Myths"
W.fireEvent("UNIT_NAME_UPDATE", "party2")
check(passes == p + 1 and at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "party2's name resolving: a pass")
check(header.attrs._ignore == "partydpad", "...asked for with \"_ignore\" off for it, then on again")
W.fireEvent("UNIT_NAME_UPDATE", "party2")
check(passes == p + 1, "the same name again: none")
world.names.party2 = world.SECRET
W.fireEvent("UNIT_NAME_UPDATE", "party2")
W.fireEvent("UNIT_NAME_UPDATE", "party2")
check(passes == p + 2, "a name the game hides: unknown, one pass, no error")
world.names.party2 = "Myths"

-- A smaller group: each member still in its direction.
rosterUpdate("party1", "party2")
check(at(unitButton("party1")) == "TOP header TOPLEFT 212 0" and at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "two members: up and right")
check(not buttons[3].shown and buttons[3].point == nil, "the header's spare buttons stay hidden and unplaced")
-- Sorted by role (FUF's partySortRole): placed by unit, not by button.
rosterUpdate("party3", "party1", "party4", "party2")
check(buttons[1].attrs.unit == "party3" and at(buttons[1]) == "TOP header TOPLEFT 212 -160", "the first button, holding party3, goes down")
check(at(buttons[2]) == "TOP header TOPLEFT 212 0", "the second, holding party1, goes up")

-- ---- with the player in the block: a plus, the player in the middle ------------------------------------------
roster = { "player", "party1", "party2", "party3", "party4" }
fufRestyle({ showPlayer = true })
check(header.attrs._ignore == "partydpad", "FUF's restyle cleared \"_ignore\"; it's back on after")
check(at(unitButton("player")) == "TOP header TOPLEFT 324 -80", "player in the middle: " .. at(unitButton("player")))
check(at(unitButton("party1")) == "TOP header TOPLEFT 324 0", "party1 over it")
check(at(unitButton("party4")) == "TOP header TOPLEFT 99 -80" and at(unitButton("party2")) == "TOP header TOPLEFT 549 -80", "party4 left of it, party2 right")
check(at(unitButton("party3")) == "TOP header TOPLEFT 324 -160", "party3 under it")
check(buttons[1].attrs["dpad-x-player"] == 324, "the player's place published")
roster = { "party1", "party2", "party3", "party4" }
fufRestyle({ showPlayer = false })
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80" and buttons[1].attrs["dpad-x-player"] == nil, "player out again: the diamond")

-- ---- combat: the header's own passes keep the cross --------------------------------------------------------------
W.fireEvent("PLAYER_REGEN_DISABLED") -- just before the lockdown
check(snippetsOn(), "the snippet on every button for combat")
world.combat = true
W.blockedMessages = 0
rosterUpdate("party1", "party2", "party3", "party4") -- a roster detail
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80" and at(unitButton("party4")) == "TOP header TOPLEFT 99 -80", "in combat a pass keeps the cross (the snippet)")
p = passes
for _ = 1, 10 do tick() end
check(passes == p, "the visibility driver's ticks in combat: no pass")
world.names.party4 = nil
rosterUpdate("party1", "party2", "party3") -- someone left mid-fight
check(unitButton("party4") == nil and not buttons[4].shown, "someone leaves in combat: their frame goes")
check(at(unitButton("party3")) == "TOP header TOPLEFT 212 -160" and at(unitButton("party1")) == "TOP header TOPLEFT 212 0", "...the others in place")
world.names.party4 = "Kora"
rosterUpdate("party1", "party2", "party3", "party4") -- someone joins mid-fight
check(at(unitButton("party4")) == "TOP header TOPLEFT 99 -80", "someone joins in combat: their frame on the left")
-- The visibility driver showing the block in combat (secure).
W.inSecure = true
header:Hide()
header:Show()
W.inSecure = false
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "shown again in combat: the cross")
-- A name resolving in combat: no pass now (addon code can't start one), one after.
p = passes
world.names.party3 = "Orig"
W.fireEvent("UNIT_NAME_UPDATE", "party3")
check(passes == p, "a name change in combat waits")
nextFrame()
check(W.blockedMessages == 0, "nothing refused in combat")
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
check(snippetsOff(), "combat over: the snippets off")
check(passes == p + 1 and at(unitButton("party3")) == "TOP header TOPLEFT 212 -160", "...and the name change's pass")
nextFrame()

-- Out of combat FUF may show the header from its own code (an insecure pass): with the snippets off that
-- can't fail.
local ok, err = pcall(function() header:Hide(); header:Show() end)
check(ok, "FUF showing the block out of combat: no error (" .. tostring(err) .. ")")
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80", "...and the cross back at once")

-- ---- a raid in the block: left alone ----------------------------------------------------------------------------
rosterUpdate("raid1", "raid2", "raid3")
check(at(unitButton("raid2")) == LINE2, "raid units: FUF's layout")
W.fireEvent("PLAYER_REGEN_DISABLED")
world.combat = true
rosterUpdate("raid1", "raid2", "raid3")
check(at(unitButton("raid2")) == LINE2, "...in combat too (the snippet has no place for them)")
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
nextFrame()

-- ---- other growth corners ----------------------------------------------------------------------------------------
-- Growing up (FUF's "reverse"): the header hangs from its bottom-left; the cross sits on it.
header:ClearAllPoints()
header:SetPoint("BOTTOMLEFT", UIParent, "CENTER", -680, -200)
header.attrs.point = "BOTTOM"
header.attrs.yOffset = 27
rosterUpdate("party1", "party2", "party3", "party4")
check(at(unitButton("party3")) == "BOTTOM header BOTTOMLEFT 212 0", "growing up: party3 on the bottom edge: " .. at(unitButton("party3")))
check(at(unitButton("party1")) == "BOTTOM header BOTTOMLEFT 212 160", "party1 two rows above")
-- A row (FUF's horizontal orientation): xOffset between members, columnSpacing between rows.
header:ClearAllPoints()
header:SetPoint("TOPLEFT", UIParent, "CENTER", -680, 80)
header.attrs.point = "LEFT"
header.attrs.xOffset, header.attrs.yOffset, header.attrs.columnSpacing = 12, 0, 40
rosterUpdate("party1", "party2", "party3", "party4")
-- gapX 12: right at 210, centre (198 + 12) / 2 = 105; gapY 40: rows 93 apart; LEFT is half a frame down.
check(at(unitButton("party2")) == "LEFT header TOPLEFT 210 -119.5", "a row's spacing across, its line gap down: " .. at(unitButton("party2")))
check(at(unitButton("party1")) == "LEFT header TOPLEFT 105 -26.5", "party1: " .. at(unitButton("party1")))
-- ...and the snippet uses the same places.
W.fireEvent("PLAYER_REGEN_DISABLED")
world.combat = true
rosterUpdate("party1", "party2", "party3", "party4")
check(at(unitButton("party2")) == "LEFT header TOPLEFT 210 -119.5", "the snippet's place for a row: " .. at(unitButton("party2")))
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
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

-- ---- /partydpad debug -----------------------------------------------------------------------------------------------
SlashCmdList.PARTYDPADLAYOUT("debug")
local ticker = world.tickers[#world.tickers]
check(ticker ~= nil and world.printed[#world.printed]:find("debug on", 1, true), "/partydpad debug: on, every 10 s")
W.fireEvent("UNIT_NAME_UPDATE", "nameplate3")
for _ = 1, 3 do tick() end
rosterUpdate("party1", "party2", "party3", "party4")
ticker.fn()
local line = world.printed[#world.printed]
check(line:find("header OnEvent GROUP_ROSTER_UPDATE 1", 1, true) and line:find("header pass 1", 1, true)
	and line:find("header attribute statehidden 3", 1, true) and line:find("frames moved 4", 1, true)
	and not line:find("UNIT_NAME_UPDATE", 1, true),
	"it counts what reached the header, the passes, and the frames moved: " .. line)
ticker.fn()
check(world.printed[#world.printed]:find("nothing", 1, true), "...per 10 s: " .. world.printed[#world.printed])
SlashCmdList.PARTYDPADLAYOUT("debug")
check(ticker.cancelled and world.printed[#world.printed]:find("debug off", 1, true), "/partydpad debug again: off")

-- ---- the slash command --------------------------------------------------------------------------------------
SlashCmdList.PARTYDPADLAYOUT("off")
check(PartyDpadLayoutDB.enabled == false and world.printed[#world.printed]:find("Off", 1, true), "/partydpad off: off, and it says so")
check(at(unitButton("party2")) == LINE2, "off: FUF's line back at once")
check(header.events.UNIT_NAME_UPDATE == true, "off: the header hears UNIT_NAME_UPDATE again")
check(header.attrs._ignore == nil, "off: \"_ignore\" off again")
p = passes
tick()
check(passes == p + 1, "off: the visibility driver's ticks make passes again, as without the addon")
rosterUpdate("party1", "party2", "party3")
nextFrame()
check(at(unitButton("party2")) == LINE2, "off: left alone")
W.fireEvent("PLAYER_REGEN_DISABLED")
check(snippetsOff(), "off: no snippets for combat")
W.fireEvent("PLAYER_REGEN_ENABLED")
SlashCmdList.PARTYDPADLAYOUT("on")
check(PartyDpadLayoutDB.enabled == true and world.printed[#world.printed]:find("On", 1, true), "/partydpad on: back on")
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80" and header.events.UNIT_NAME_UPDATE == nil and header.attrs._ignore == "partydpad",
	"on: the cross again, the header deaf to names and quiet again")
-- Off in combat: the snippets stay to the end of the fight (they can't be taken off in it), then FUF's line.
W.fireEvent("PLAYER_REGEN_DISABLED")
world.combat = true
W.blockedMessages = 0
SlashCmdList.PARTYDPADLAYOUT("off")
rosterUpdate("party1", "party2", "party3")
check(at(unitButton("party2")) == "TOP header TOPLEFT 324 -80" and W.blockedMessages == 0, "off in combat: the cross to the end of the fight, nothing refused")
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
check(snippetsOff() and header.events.UNIT_NAME_UPDATE == true and at(unitButton("party2")) == LINE2, "...then FUF's line, its events back, no snippets")
SlashCmdList.PARTYDPADLAYOUT("on")
nextFrame()

-- ---- any addon's header ------------------------------------------------------------------------------------------
-- Another addon's party block: a row (point LEFT, xOffset between members), anchored by its centre, sorted by
-- name, its buttons with a refreshUnitChange snippet of their own, shown by its visibility driver.
local OWN = 'self:SetAttribute("own-ran", (self:GetAttribute("own-ran") or 0) + 1)'
local other = W.CreateFrame("Frame", "OtherUFParty", UIParent, "SecureGroupHeaderTemplate")
other.protected, other.shown = true, false
other.attrs = { point = "LEFT", xOffset = 4, yOffset = 0, columnSpacing = 10, sortMethod = "NAME" }
other:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
other:RegisterEvent("GROUP_ROSTER_UPDATE")
other:RegisterEvent("UNIT_NAME_UPDATE")
do
	local update = SecureGroupHeader_Update
	other.scripts.OnShow = function(self) update(self) end
	other.scripts.OnEvent = function(self) if self:IsVisible() then asSecure(SecureGroupHeader_Update, self) end end
	other.scripts.OnAttributeChanged = function(self, name)
		if name == "_ignore" or self.attrs._ignore then return end
		if self:IsVisible() then asSecure(SecureGroupHeader_Update, self) end
	end
end
local otherButtons = {}
for i = 1, 4 do
	local button = W.CreateFrame("Button", "OtherUFPartyUnitButton" .. i, other, "SecureUnitButtonTemplate")
	button.protected, button.shown = true, false
	button:SetSize(100, 40)
	button.attrs.refreshUnitChange = OWN
	other.attrs["child" .. i] = button
	otherButtons[i] = button
end
local function atOther(unit)
	for _, b in ipairs(otherButtons) do
		if b.attrs.unit == unit and b.point then
			return table.concat({ tostring(b.point[1]), b.point[2] == other and "other" or "?", tostring(b.point[3]), tostring(b.point[4]), tostring(b.point[5]) }, " ")
		end
	end
	return "(nowhere)"
end
roster = { "party1", "party2", "party3", "party4" }
asSecure(function() other:Show() end)
nextFrame() -- set up, out of the pass that found it
-- 100 x 40 buttons, 4 apart side by side (the side gap is 0 since "gap -5" above), 10 between rows; the cross
-- centred on the header's anchor (its centre): 204 x 140, so its left edge 102 left of it, its top 70 above it;
-- LEFT is half a button down.
check(atOther("party1") == "LEFT other CENTER -50 50", "another addon's header: party1 up, centred on its anchor: " .. atOther("party1"))
check(atOther("party2") == "LEFT other CENTER 2 0" and atOther("party4") == "LEFT other CENTER -102 0", "party2 right, party4 left: " .. atOther("party2") .. ", " .. atOther("party4"))
check(atOther("party3") == "LEFT other CENTER -50 -50", "party3 down")
check(other.attrs._ignore == "partydpad", "its \"_ignore\" on")
check(other.events.UNIT_NAME_UPDATE == true, "sorted by name: it keeps hearing UNIT_NAME_UPDATE")
-- Its addon changes the spacing with an attribute (no Show): the pass "_ignore" held back comes next frame.
p = passes
other:SetAttribute("xOffset", 8)
check(passes == p, "(an attribute change makes no pass while \"_ignore\" is on...)")
check(atOther("party2") == "LEFT other CENTER 4 0", "...but the cross follows the new spacing at once: " .. atOther("party2"))
nextFrame()
check(passes == p + 1, "...and the header gets its pass next frame, as without \"_ignore\"")
-- Combat: its own snippet runs, then this addon's.
W.fireEvent("PLAYER_REGEN_DISABLED")
world.combat = true
W.blockedMessages = 0
otherButtons[2].attrs["own-ran"] = nil
rosterUpdate("party1", "party2", "party3")
check(otherButtons[2].attrs["own-ran"] == 1 and atOther("party2") == "LEFT other CENTER 4 0", "in combat: its own snippet ran, and the button went to its place")
check(W.blockedMessages == 0, "nothing refused")
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
check(otherButtons[1].attrs.refreshUnitChange == OWN and otherButtons[4].attrs.refreshUnitChange == OWN, "after combat: its own snippet back as it was")
rosterUpdate("party1", "party2", "party3", "party4")
nextFrame()

-- A raid group's header (raid units) is never taken on.
local raidHeader = W.CreateFrame("Frame", "OtherUFRaidGroup1", UIParent, "SecureGroupHeaderTemplate")
raidHeader.protected = true
raidHeader.attrs = { point = "TOP", yOffset = 0 }
raidHeader:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 10, -10)
for i = 1, 5 do
	local button = W.CreateFrame("Button", nil, raidHeader, "SecureUnitButtonTemplate")
	button.protected = true
	button:SetSize(80, 30)
	raidHeader.attrs["child" .. i] = button
end
local saved = roster
roster = { "raid1", "raid2", "raid3", "raid4", "raid5" }
asSecure(SecureGroupHeader_Update, raidHeader)
nextFrame()
check(raidHeader.attrs._ignore == nil and raidHeader.attrs.child2.point[2] == raidHeader.attrs.child1, "a raid group's header: left as it is")
roster = saved
rosterUpdate("party1", "party2", "party3", "party4")
nextFrame()

check(#W.violations == 0, "nothing done that Blizzard's widgets refuse (" .. table.concat(W.violations, ", ") .. ")")
H.finish()
