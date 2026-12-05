-- Blizzard's own party frames:
-- - classic: PartyFrame's four PartyMemberFrames (PartyFrame.MemberFrame1..4), frame N always party N
--   (PartyMemberFrameMixin:Setup: "party" .. layoutIndex) - so each goes by its slot, not by its "unit"
--   attribute, which a vehicle swaps (UnitFrame_SetUnit);
-- - raid-style (Edit Mode's "Raid-Style Party Frames"): CompactPartyFrame's members, the player and party1..4,
--   sorted again on every roster change (CompactPartyFrameMixin:RefreshMembers) - so each goes by its unit.
--
-- Out of combat the frames are moved right after Blizzard lays them out (hooksecurefunc on its layout
-- functions), only those not in place. In combat Blizzard lays them out again on a roster change, and nothing
-- secure runs inside that layout to hook, so a secure ticker puts them back: a SecureHandlerStateTemplate
-- frame whose state driver "[combat] tock; idle" ticks every 0.2 s in combat (SecureStateDriverManager), each
-- tick moving only the frames whose rect changed since it last placed them - in steady combat, none. (A
-- frame's GetPoint can't tell: in combat it returns nothing for a frame anchored to one without a handle, as
-- Blizzard's are.) The ticker's places are its own attributes. Nothing of Blizzard's is written to but these
-- frames' anchors, and none of its functions is called - not even to lay them out again when this is switched
-- off (that would run Blizzard's layout as addon code): its next layout, or /reload, does.
--
-- With another addon's party frames Blizzard's stay hidden, and so untouched.

local _, ns = ...;

local CELLS, Setting = ns.CELLS, ns.Setting;

-- Each tick in combat (newstate "tock"): every frame not where this placed it goes back. Its places: "point",
-- "corner", "x-<unit>" / "y-<unit>"; frame i: "f<i>" (a frame ref), "key<i>" (its unit, when it goes by its
-- slot), "l<i>" / "b<i>" (its rect when placed). Blizzard refuses a snippet with the word "function" or a brace
-- in it, comments included.
local TICK = [[
if newstate ~= "tock" then
	return
end
local count = self:GetAttribute("count") or 0
local point, corner = self:GetAttribute("point"), self:GetAttribute("corner")
for i = 1, count do
	local f = self:GetFrameRef("f" .. i)
	if f and f:IsVisible() then
		local key = self:GetAttribute("key" .. i) or f:GetAttribute("unit")
		local x = key and self:GetAttribute("x-" .. key)
		local y = key and self:GetAttribute("y-" .. key)
		if x and y and point and corner then
			local l, b = f:GetRect()
			local pl, pb = self:GetAttribute("l" .. i), self:GetAttribute("b" .. i)
			if not (l and pl and math.abs(l - pl) < 0.01 and math.abs(b - pb) < 0.01) then
				f:ClearAllPoints()
				f:SetPoint(point, "$parent", corner, x, y)
				l, b = f:GetRect()
				self:SetAttribute("l" .. i, l)
				self:SetAttribute("b" .. i, b)
			end
		end
	end
end
self:SetAttribute("state-tick", "tick")
]];
ns.TICK_SNIPPET = TICK;

local DRIVER = "[combat] tock; idle";

-- Room side by side: the classic frames draw their auras along the bottom, growing right (AuraFrameContainer,
-- PartyFrameTemplates.xml), so a little; the raid-style ones draw them inside, so as between the rows.
local CLASSIC_SIDE_GAP = 20;

-- The tickers: made out of combat (at login, or when the combat a /reload landed in ends) - protected frames.
local classicTicker, compactTicker;

local function NewTicker()
	local ticker = CreateFrame("Frame", nil, UIParent, "SecureHandlerStateTemplate");
	ticker:SetAttribute("_onstate-tick", TICK);
	RegisterStateDriver(ticker, "tick", DRIVER);
	return ticker;
end

local function SetIfChanged(frame, name, value)
	if frame:GetAttribute(name) ~= value then
		frame:SetAttribute(name, value);
	end
end

-- A ticker's places and frames, out of combat. keys[i]: frames[i]'s unit when it goes by its slot. Its recorded
-- rects are cleared, so its first tick places every frame once.
local function Publish(ticker, frames, keys, offsets, point, corner)
	if not ticker then
		return;
	end
	SetIfChanged(ticker, "point", point);
	SetIfChanged(ticker, "corner", corner);
	for unit in pairs(CELLS) do
		local offset = offsets[unit];
		SetIfChanged(ticker, "x-" .. unit, offset and offset[1]);
		SetIfChanged(ticker, "y-" .. unit, offset and offset[2]);
	end
	for i, frame in ipairs(frames) do
		SecureHandlerSetFrameRef(ticker, "f" .. i, frame);
		SetIfChanged(ticker, "key" .. i, keys and keys[i]);
		SetIfChanged(ticker, "l" .. i, nil);
		SetIfChanged(ticker, "b" .. i, nil);
	end
	SetIfChanged(ticker, "count", #frames);
end

-- ---- classic: PartyFrame ------------------------------------------------------------------------------------

local classicDirty = false;

-- The member frames and the unit each stands for, by its slot.
local function ClassicFrames()
	local frames, keys = {}, {};
	for i = 1, #ns.PARTY_UNITS do
		local frame = PartyFrame["MemberFrame" .. i];
		if frame and frame.layoutIndex then
			frames[#frames + 1] = frame;
			keys[#keys + 1] = "party" .. frame.layoutIndex;
		end
	end
	return frames, keys;
end

local function ClassicLayout()
	if not PartyFrame then
		return;
	end
	if InCombatLockdown() then
		classicDirty = true;
		return;
	end
	classicDirty = false;
	if not Setting("enabled") then
		if classicTicker then
			SetIfChanged(classicTicker, "count", 0);
		end
		return;
	end
	local frames, keys = ClassicFrames();
	if #frames == 0 then
		return;
	end
	-- Blizzard's own room between members (more with party pets shown).
	local spacing = PartyFrame.spacing or 10;
	local offsets = ns.Offsets(frames[1]:GetWidth(), frames[1]:GetHeight(), "TOPLEFT", "TOPLEFT",
		spacing + ns.SideGap(CLASSIC_SIDE_GAP), spacing, false, PartyFrame:GetEffectiveScale());
	Publish(classicTicker, frames, keys, offsets, "TOPLEFT", "TOPLEFT");
	if PartyFrame:IsVisible() then
		for i, frame in ipairs(frames) do
			ns.Place(frame, offsets[keys[i]], "TOPLEFT", PartyFrame, "TOPLEFT");
		end
	end
end

-- ---- raid-style: CompactPartyFrame ------------------------------------------------------------------------------

local compactDirty = false;

local function CompactMembers()
	local members = {};
	for i = 1, 5 do
		local member = _G["CompactPartyFrameMember" .. i];
		if member then
			members[#members + 1] = member;
		end
	end
	return members;
end

-- Between the rows (Blizzard's raid-style frames touch), and side by side unless the player set a gap.
local COMPACT_ROW_GAP = 8;

-- The unit each member's place is for. Edit Mode shows every slot, those without a member as the player
-- (CompactPartyFrameMixin:RefreshMembers' usePlayerOverride): the first player goes in the middle, the others to
-- the free places in turn - the whole cross, to preview.
local function CompactUnits(members)
	local units, taken, spare = {}, {}, {};
	for i, member in ipairs(members) do
		local unit = member:GetAttribute("unit");
		if unit and not taken[unit] then
			units[i], taken[unit] = unit, true;
		elseif unit == "player" then
			spare[#spare + 1] = i;
		end
	end
	for _, unit in ipairs(ns.PARTY_UNITS) do
		if #spare > 0 and not taken[unit] then
			units[table.remove(spare, 1)], taken[unit] = unit, true;
		end
	end
	return units;
end

local function CompactLayout()
	local frame = CompactPartyFrame;
	if not frame then
		return;
	end
	if InCombatLockdown() then
		compactDirty = true;
		return;
	end
	compactDirty = false;
	if not Setting("enabled") then
		if compactTicker then
			SetIfChanged(compactTicker, "count", 0);
		end
		return;
	end
	local members = CompactMembers();
	if #members == 0 then
		return;
	end
	-- Under its title and lined up with it, as Blizzard's own layout is: centred under it in a column (the title
	-- at the block's TOP), from the left in a row (at its TOPLEFT); rows a little apart. The player is always a
	-- member: the plus.
	local top = frame.title and frame.title:GetHeight() or 0;
	local corner = frame.title and frame.title:GetPoint(1) == "TOPLEFT" and "TOPLEFT" or "TOP";
	local offsets = ns.Offsets(members[1]:GetWidth(), members[1]:GetHeight(), corner, "TOPLEFT",
		ns.SideGap(COMPACT_ROW_GAP), COMPACT_ROW_GAP, true, frame:GetEffectiveScale(), top);
	Publish(compactTicker, members, nil, offsets, "TOPLEFT", corner);
	if frame:IsVisible() then
		local shown = {};
		for _, member in ipairs(members) do
			if member:IsShown() then
				shown[#shown + 1] = member;
			end
		end
		local units = CompactUnits(shown);
		for i, member in ipairs(shown) do
			ns.Place(member, units[i] and offsets[units[i]], "TOPLEFT", frame, corner);
		end
	end
end

-- ---- following Blizzard's layouts -------------------------------------------------------------------------------

-- PartyFrame (a VerticalLayoutFrame) lays its members out in Layout, which Mixin put on the frame itself: a
-- method hook sees each call.
if PartyFrame then
	hooksecurefunc(PartyFrame, "Layout", function()
		ns.Count("Blizzard party layout");
		ClassicLayout();
	end);
end

-- CompactPartyFrame (made when first needed) lays its members out through CompactRaidGroup_UpdateLayout, by name
-- (its RefreshMembers too, at the end).
hooksecurefunc("CompactRaidGroup_UpdateLayout", function(frame)
	if frame == CompactPartyFrame then
		ns.Count("Blizzard raid-style party layout");
		CompactLayout();
	end
end);

local function MakeTickers()
	if classicTicker or InCombatLockdown() then
		return;
	end
	classicTicker, compactTicker = NewTicker(), NewTicker();
	ClassicLayout();
	CompactLayout();
end

ns.On("PLAYER_LOGIN", MakeTickers);

-- Just before the lockdown: the places and frames up to date for the tickers.
ns.On("PLAYER_REGEN_DISABLED", function()
	ClassicLayout();
	CompactLayout();
end);

ns.On("PLAYER_REGEN_ENABLED", function()
	MakeTickers();
	if classicDirty then
		ClassicLayout();
	end
	if compactDirty then
		CompactLayout();
	end
end);

ns.adapters[#ns.adapters + 1] = {
	Apply = function()
		ClassicLayout();
		CompactLayout();
	end,
};
