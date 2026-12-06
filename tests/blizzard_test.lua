-- D-pad Party Frames, Blizzard.lua: Blizzard's own party frames, classic and raid-style. Behaviour tests against mocks of
-- the game's widgets and Blizzard's layouts. Run: tests/run.sh (from the repo root).
local lib = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("[^/\\]*$", "") .. "lib/"
local H = dofile(lib .. "harness.lua")
local W = dofile(lib .. "widgets.lua")
local S = dofile(lib .. "secure.lua")
local check = H.check

-- ---- a small game world -------------------------------------------------------------------------------------
local world = { combat = false, printed = {}, timers = {}, tickers = {} }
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
PixelUtil = { GetNearestPixelSize = function(v, scale) return math.floor(v * scale + 0.5) / scale end }
function UnitName() return nil end
local R = S.new({ inCombat = function() return world.combat end, GetActionInfo = function() end,
	enterSecure = function() local was = W.inSecure; W.inSecure = true; return was end,
	leaveSecure = function(was) W.inSecure = was end })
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
function SecureGroupHeader_Update() end

local function nextFrame()
	local due = world.timers
	world.timers = {}
	for _, fn in ipairs(due) do fn() end
end
local function asSecure(fn, ...)
	local was = W.inSecure
	W.inSecure = true
	fn(...)
	W.inSecure = was
end
-- A Blizzard layout function run from the addon's code would run as the addon's: a violation.
local function blizzardOnly(name)
	if H.addonInStack(2) then W.violations[#W.violations + 1] = name .. " run from the addon's code" end
end
local moves = 0
local function countMoves(frame)
	local setPoint = frame.SetPoint
	frame.SetPoint = function(...) moves = moves + 1; return setPoint(...) end
end

-- ---- Blizzard's classic party frames -------------------------------------------------------------------------------
-- PartyFrame (a VerticalLayoutFrame): four PartyMemberFrames, frame N party N; Layout puts the shown ones in
-- layoutIndex order, each under the one before, "spacing" apart; it runs on GROUP_ROSTER_UPDATE (secure).
PartyFrame = W.CreateFrame("Frame", "PartyFrame", UIParent)
PartyFrame.blizzard = true
PartyFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 20, -200)
PartyFrame.spacing = 10
local classic = {}
for i = 1, 4 do
	local member = W.CreateFrame("Button", "PartyMemberFrame" .. i, PartyFrame, "SecureUnitButtonTemplate")
	member.protected, member.blizzard = true, true
	member:SetSize(120, 52)
	member.layoutIndex = i
	member.attrs.unit = "party" .. i
	countMoves(member)
	PartyFrame["MemberFrame" .. i] = member
	classic[i] = member
end
function PartyFrame:Layout()
	blizzardOnly("PartyFrame:Layout")
	local previous
	for i = 1, 4 do
		local member = self["MemberFrame" .. i]
		if member:IsShown() then
			member:ClearAllPoints()
			if previous then member:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -self.spacing) else member:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0) end
			previous = member
		end
	end
end
PartyFrame.events.GROUP_ROSTER_UPDATE = true
PartyFrame.scripts.OnEvent = function(self, event)
	if event == "GROUP_ROSTER_UPDATE" then asSecure(function() self:Layout() end) end
end

-- ---- Blizzard's raid-style party frames --------------------------------------------------------------------------
-- CompactPartyFrame, made when first needed: five members; RefreshMembers (GROUP_ROSTER_UPDATE, secure) hands them
-- the player and party units in its sort order, then CompactRaidGroup_UpdateLayout (by name) puts them in a column
-- under the title.
local compactOrder = { "player", "party1", "party2", "party3", "party4" }
local compactMembers = {}
local horizontalGroups = false -- Edit Mode's raid frame option: members in a row
function CompactRaidGroup_UpdateLayout(frame)
	blizzardOnly("CompactRaidGroup_UpdateLayout")
	local name = frame:GetName()
	local first = _G[name .. "Member1"]
	frame.title:ClearAllPoints()
	first:ClearAllPoints()
	if horizontalGroups then
		frame.title:SetPoint("TOPLEFT")
		first:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -frame.title:GetHeight())
	else
		frame.title:SetPoint("TOP")
		first:SetPoint("TOP", frame, "TOP", 0, -frame.title:GetHeight())
	end
	for i = 2, 5 do
		local member = _G[name .. "Member" .. i]
		member:ClearAllPoints()
		if horizontalGroups then
			member:SetPoint("LEFT", _G[name .. "Member" .. (i - 1)], "RIGHT", 0, 0)
		else
			member:SetPoint("TOP", _G[name .. "Member" .. (i - 1)], "BOTTOM", 0, 0)
		end
	end
end
local function generateCompact()
	local frame = W.CreateFrame("Frame", "CompactPartyFrame", PartyFrame)
	frame.blizzard = true
	frame:SetPoint("TOPLEFT", PartyFrame, "TOPLEFT", 0, 0)
	frame.title = frame:CreateFontString()
	frame.title:SetHeight(14)
	for i = 1, 5 do
		local member = W.CreateFrame("Button", "CompactPartyFrameMember" .. i, frame, "SecureUnitButtonTemplate")
		member.protected, member.blizzard = true, true
		member:SetSize(90, 36)
		countMoves(member)
		compactMembers[i] = member
	end
	function frame:RefreshMembers()
		blizzardOnly("CompactPartyFrame:RefreshMembers")
		for i, member in ipairs(compactMembers) do
			local unit = compactOrder[i]
			member.unit = unit
			member:SetAttribute("unit", unit)
			member:SetShown(unit ~= nil)
		end
		CompactRaidGroup_UpdateLayout(self)
	end
	frame.events.GROUP_ROSTER_UPDATE = true
	frame.scripts.OnEvent = function(self) asSecure(function() self:RefreshMembers() end) end
	return frame
end

local function at(frame)
	local p = frame.point
	if not p then return "(nowhere)" end
	local rel = p[2] == PartyFrame and "PartyFrame" or p[2] == CompactPartyFrame and "CompactPartyFrame" or tostring(p[2] and p[2].name)
	return table.concat({ tostring(p[1]), rel, tostring(p[3]), tostring(p[4]), tostring(p[5]) }, " ")
end
local function compactAt(unit)
	for _, member in ipairs(compactMembers) do
		if member.attrs.unit == unit then return at(member) end
	end
	return "(nowhere)"
end
-- Blizzard shows the members there are (secure), then GROUP_ROSTER_UPDATE.
local function roster(n)
	asSecure(function() for i, member in ipairs(classic) do member:SetShown(i <= n) end end)
	W.fireEvent("GROUP_ROSTER_UPDATE")
end

-- ---- load --------------------------------------------------------------------------------------------------------
H.loadAddon({})
DpadPartyFramesDB = nil
W.fireEvent("ADDON_LOADED", "DpadPartyFrames")
W.fireEvent("PLAYER_LOGIN")
nextFrame()
local tickers = {}
for _, f in ipairs(W.frames) do
	if f.template == "SecureHandlerStateTemplate" and f.attrs["_onstate-tick"] then tickers[#tickers + 1] = f end
end
local classicTicker, compactTicker = tickers[1], tickers[2]
check(classicTicker and compactTicker, "two secure tickers, made at login")
check(S.compileError(classicTicker.attrs["_onstate-tick"], "self,stateid,newstate") == nil, "Blizzard compiles the ticker's snippet (no 'function', no braces)")
local problems = S.staticProblems(classicTicker.attrs["_onstate-tick"], "self,stateid,newstate")
check(#problems == 0, "the ticker's snippet uses only what the restricted environment has (" .. table.concat(problems, "; ") .. ")")

-- ---- classic, out of combat --------------------------------------------------------------------------------------
-- 120 x 52 frames, Blizzard's 10 between them, 10 + 20 side by side (the classic frames' own side gap): left 0-120,
-- right 150-270, up and down centred over the gap (75), rows 62 apart; from PartyFrame's top-left.
roster(4)
check(at(classic[1]) == "TOPLEFT PartyFrame TOPLEFT 75 0", "classic: party1 up: " .. at(classic[1]))
check(at(classic[2]) == "TOPLEFT PartyFrame TOPLEFT 150 -62", "party2 right: " .. at(classic[2]))
check(at(classic[3]) == "TOPLEFT PartyFrame TOPLEFT 75 -124", "party3 down: " .. at(classic[3]))
check(at(classic[4]) == "TOPLEFT PartyFrame TOPLEFT 0 -62", "party4 left: " .. at(classic[4]))
check(classicTicker.attrs.count == 4 and classicTicker.attrs.key2 == "party2" and classicTicker.attrs["x-party2"] == 150
	and classicTicker.attrs["frameref-f2"] == classic[2], "the ticker has the frames, their slots and the places")
-- Blizzard lays them out again: back in the same call.
roster(3)
check(at(classic[3]) == "TOPLEFT PartyFrame TOPLEFT 75 -124" and at(classic[1]) == "TOPLEFT PartyFrame TOPLEFT 75 0", "after Blizzard's layout: the cross again at once")

-- ---- classic, in combat: the ticker -----------------------------------------------------------------------------------
roster(4)
W.fireEvent("PLAYER_REGEN_DISABLED")
world.combat = true
W.blockedMessages = 0
R.tick()
local m = moves
R.tick()
check(moves == m, "in combat, nothing moved while nothing changed")
-- Someone leaves mid-fight; Blizzard puts the rest in its column (secure). The next tick puts them back.
roster(3)
check(at(classic[2]) == "TOPLEFT PartyMemberFrame1 BOTTOMLEFT 0 -10", "(Blizzard's column in combat)")
R.tick()
check(at(classic[2]) == "TOPLEFT PartyFrame TOPLEFT 150 -62" and at(classic[3]) == "TOPLEFT PartyFrame TOPLEFT 75 -124", "the ticker puts them back: " .. at(classic[2]))
m = moves
R.tick()
R.tick()
check(moves == m, "...and leaves them be")
-- A member in a vehicle: Blizzard swaps the frame's unit attribute; it still goes by its slot.
classic[2].attrs.unit = "partypet2"
roster(4)
R.tick()
check(at(classic[2]) == "TOPLEFT PartyFrame TOPLEFT 150 -62", "a vehicle's unit swap: the frame keeps its slot's place")
classic[2].attrs.unit = "party2"
check(W.blockedMessages == 0, "nothing refused in combat")
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
R.tick() -- out of combat the driver is idle
m = moves
R.tick()
check(moves == m, "out of combat the ticker does nothing")

-- ---- raid-style ------------------------------------------------------------------------------------------------------
-- Edit Mode's raid-style party frames: Blizzard hides the classic ones and makes CompactPartyFrame.
for _, member in ipairs(classic) do member:Hide() end
CompactPartyFrame = generateCompact()
compactOrder = { "party2", "player", "party1", "party4", "party3" } -- sorted by role
W.fireEvent("GROUP_ROSTER_UPDATE")
-- 90 x 36 frames, 8 apart every way (auras are inside them); the player in the middle: a plus 286 wide, centred
-- under the 14-high title as Blizzard's column is (its left edge 143 left of the block's top).
check(compactAt("player") == "TOPLEFT CompactPartyFrame TOP -45 -58", "raid-style: the player in the middle: " .. compactAt("player"))
check(compactAt("party1") == "TOPLEFT CompactPartyFrame TOP -45 -14", "party1 over it, under the title, centred on it")
check(compactAt("party2") == "TOPLEFT CompactPartyFrame TOP 53 -58" and compactAt("party4") == "TOPLEFT CompactPartyFrame TOP -143 -58", "party2 right, party4 left, 8 from the middle: " .. compactAt("party2"))
check(compactAt("party3") == "TOPLEFT CompactPartyFrame TOP -45 -102", "party3 under it")
check(compactMembers[1].attrs.unit == "party2" and at(compactMembers[1]) == "TOPLEFT CompactPartyFrame TOP 53 -58", "placed by unit: the first member, holding party2, goes right")
check(compactTicker.attrs.count == 5 and compactTicker.attrs.key1 == nil and compactTicker.attrs["x-player"] == -45
	and compactTicker.attrs.corner == "TOP", "its ticker goes by unit, from the block's top")
-- In combat the sort order changes (someone left); Blizzard re-sorts and lays out its column; the ticker follows the units.
W.fireEvent("PLAYER_REGEN_DISABLED")
world.combat = true
compactOrder = { "player", "party1", "party2", "party3" }
W.fireEvent("GROUP_ROSTER_UPDATE")
check(at(compactMembers[2]) == "TOP CompactPartyFrameMember1 BOTTOM 0 0", "(Blizzard's column in combat)")
R.tick()
check(at(compactMembers[1]) == "TOPLEFT CompactPartyFrame TOP -45 -58" and at(compactMembers[4]) == "TOPLEFT CompactPartyFrame TOP -45 -102",
	"the ticker places each by its new unit: the player middle, party3 down")
check(not compactMembers[5]:IsShown(), "(the leaver's frame hidden by Blizzard)")
m = moves
R.tick()
check(moves == m, "...and leaves them be")
world.combat = false
W.fireEvent("PLAYER_REGEN_ENABLED")
-- In a raid it shows raid units: left alone, by both.
compactOrder = { "raid1", "raid2", "raid3", "raid4", "raid5" }
W.fireEvent("GROUP_ROSTER_UPDATE")
check(at(compactMembers[2]) == "TOP CompactPartyFrameMember1 BOTTOM 0 0", "raid units: Blizzard's column")
world.combat = true
R.tick()
check(at(compactMembers[2]) == "TOP CompactPartyFrameMember1 BOTTOM 0 0", "...in combat too")
world.combat = false
R.tick()

-- One party member (the usual first try): party1 up, the player in the middle, nothing else.
compactOrder = { "party1", "player" }
W.fireEvent("GROUP_ROSTER_UPDATE")
check(compactAt("party1") == "TOPLEFT CompactPartyFrame TOP -45 -14" and compactAt("player") == "TOPLEFT CompactPartyFrame TOP -45 -58",
	"one member: party1 up, the player under it, both under the title")
-- Edit Mode shows every slot, the empty ones as the player: the whole cross, to preview.
compactOrder = { "party1", "player", "player", "player", "player" }
W.fireEvent("GROUP_ROSTER_UPDATE")
check(at(compactMembers[2]) == "TOPLEFT CompactPartyFrame TOP -45 -58", "Edit Mode: the first player in the middle")
check(at(compactMembers[3]) == "TOPLEFT CompactPartyFrame TOP 53 -58" and at(compactMembers[4]) == "TOPLEFT CompactPartyFrame TOP -45 -102"
	and at(compactMembers[5]) == "TOPLEFT CompactPartyFrame TOP -143 -58", "...the others in the free places: right, down, left")
-- Raid frames in rows (Edit Mode's horizontal groups): the title and the row from the left, so the cross too.
horizontalGroups = true
compactOrder = { "player", "party1", "party2", "party3", "party4" }
W.fireEvent("GROUP_ROSTER_UPDATE")
check(compactAt("party4") == "TOPLEFT CompactPartyFrame TOPLEFT 0 -58" and compactAt("party1") == "TOPLEFT CompactPartyFrame TOPLEFT 98 -14",
	"rows: the cross from the block's top-left, under the title: " .. compactAt("party1"))
horizontalGroups = false
W.fireEvent("GROUP_ROSTER_UPDATE") -- (Blizzard lays the block out again when the option changes)

-- The side gap: /dpadparty gap sets it for every kind of party frame; "gap reset" gives each kind its own again.
SlashCmdList.DPADPARTYFRAMES("gap 30")
check(compactAt("party2") == "TOPLEFT CompactPartyFrame TOP 75 -58" and world.printed[#world.printed]:find("side gap 30", 1, true),
	"/dpadparty gap 30: 30 side by side, and it says so: " .. compactAt("party2"))
SlashCmdList.DPADPARTYFRAMES("gap reset")
check(compactAt("party2") == "TOPLEFT CompactPartyFrame TOP 53 -58" and DpadPartyFramesDB.gap == nil
	and world.printed[#world.printed]:find("each kind's own", 1, true), "/dpadparty gap reset: each kind's own again")

-- ---- /dpadparty off ----------------------------------------------------------------------------------------------------
compactOrder = { "player", "party1", "party2", "party3", "party4" }
W.fireEvent("GROUP_ROSTER_UPDATE")
SlashCmdList.DPADPARTYFRAMES("off")
check(classicTicker.attrs.count == 0 and compactTicker.attrs.count == 0, "off: the tickers stop")
W.fireEvent("GROUP_ROSTER_UPDATE")
check(at(compactMembers[2]) == "TOP CompactPartyFrameMember1 BOTTOM 0 0", "off: Blizzard's own layout stays")
world.combat = true
R.tick()
check(at(compactMembers[2]) == "TOP CompactPartyFrameMember1 BOTTOM 0 0", "off: nothing in combat either")
world.combat = false
R.tick()
SlashCmdList.DPADPARTYFRAMES("on")
check(compactAt("party1") == "TOPLEFT CompactPartyFrame TOP -45 -14" and compactTicker.attrs.count == 5, "on: the cross and the ticker again")

check(#W.violations == 0, "nothing done that Blizzard's widgets refuse, none of its layouts run as the addon's (" .. table.concat(W.violations, ", ") .. ")")
H.finish()
