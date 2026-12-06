-- D-pad Party Frames: lays your party frames out like the D-pad, so each member sits where the
-- friendly-targeting shoulder + D-pad reaches them. Blizzard's fixed party targeting
-- (FriendlyTargetingActionBar.lua, GamepadUsePartyTargeting): party1 up, party2 right, party3 down, party4
-- left, the player on the bottom face button. Swapping the D-pad and face buttons keeps the directions.
--
-- Party frames come in a few kinds, one file each:
-- - Headers.lua: frames a SecureGroupHeaderTemplate makes - Forever Unit Frames' party block, and those of
--   most unit frame addons (any header showing party members);
-- - Blizzard.lua: Blizzard's own party frames, classic and raid-style.
-- This file: the settings, the cross, an event hub, /dpadparty.

local ADDON_NAME, ns = ...;

-- Column and row of each unit in a 3x3 cross.
ns.CELLS = {
	party1 = { 2, 1 },
	party4 = { 1, 2 }, player = { 2, 2 }, party2 = { 3, 2 },
	party3 = { 2, 3 },
};
ns.PARTY_UNITS = { "party1", "party2", "party3", "party4" };

-- The settings, each with its default (the saved table holds only what the player changed). Also "gap": extra
-- room between the frames side by side (left, right, the player between), for every kind of party frame; unset,
-- each kind has its own (ns.SideGap).
local DEFAULTS = {
	enabled = true,
};
local MAX_GAP = 400;

local function DB()
	DpadPartyFramesDB = DpadPartyFramesDB or {};
	return DpadPartyFramesDB;
end

local function Setting(key)
	local value = DB()[key];
	if value == nil then
		return DEFAULTS[key];
	end
	return value;
end

local function Print(message)
	print("|cff33ff99D-pad Party Frames|r: " .. message);
end

ns.DB, ns.Setting, ns.Print = DB, Setting, Print;

-- The side gap for a kind of party frame: the player's /dpadparty gap, else that kind's own (own) - wide for frames
-- that draw buffs and debuffs beside a member, narrow for those that draw them inside.
function ns.SideGap(own)
	local gap = DB().gap;
	if gap == nil then
		return own;
	end
	return gap;
end

-- /dpadparty debug: what reached the party frames and how many this addon moved, every 10 s.
local tally;

function ns.Count(what)
	if tally then
		tally[what] = (tally[what] or 0) + 1;
	end
end

-- ---- the cross ----------------------------------------------------------------------------------------------

-- Where a point lies in a w x h rectangle, from its top-left (y up, as SetPoint offsets).
local function PointIn(point, w, h)
	local x = point:find("LEFT") and 0 or point:find("RIGHT") and w or w / 2;
	local y = point:find("TOP") and 0 or point:find("BOTTOM") and -h or -h / 2;
	return x, y;
end

-- Top-left of a cell, from the cross's top-left (x right, y down). With the player in the middle: a plus,
-- three frames wide. Without: a diamond two frames wide, up and down centred over the gap between left and
-- right.
local function CellOffset(col, row, w, h, gapX, gapY, withCentre)
	local x;
	if withCentre then
		x = (col - 1) * (w + gapX);
	elseif col == 2 then
		x = (w + gapX) / 2;
	else
		x = col == 1 and 0 or (w + gapX);
	end
	return x, (row - 1) * (h + gapY);
end

local function Snap(value, scale)
	return PixelUtil.GetNearestPixelSize(value, scale);
end

-- Each unit's offset for SetPoint(point, relativeTo, corner, x, y), w x h frames. The cross hangs from
-- relativeTo's corner the way the frames grew from it: from the top-left corner it grows right and down.
-- top (optional): room kept above the cross (a title).
function ns.Offsets(w, h, corner, point, gapX, gapY, withCentre, scale, top)
	local crossW = withCentre and (3 * w + 2 * gapX) or (2 * w + gapX);
	local crossH = 3 * h + 2 * gapY;
	local cornerX, cornerY = PointIn(corner, crossW, crossH);
	local pointX, pointY = PointIn(point, w, h);
	local offsets = {};
	for unit, cell in pairs(ns.CELLS) do
		if withCentre or unit ~= "player" then
			local x, y = CellOffset(cell[1], cell[2], w, h, gapX, gapY, withCentre);
			offsets[unit] = { Snap(x - cornerX, scale) + pointX, Snap(-y - cornerY - (top or 0), scale) + pointY };
		end
	end
	return offsets;
end

-- Whether a frame has that one anchor already: then it's left alone.
local function Placed(frame, point, relativeTo, corner, x, y)
	if frame:GetNumPoints() ~= 1 then
		return false;
	end
	local p, r, c, px, py = frame:GetPoint(1);
	return p == point and r == relativeTo and c == corner and math.abs((px or 0) - x) < 0.01 and math.abs((py or 0) - y) < 0.01;
end

-- Moves a frame to its place, out of combat; nothing when it's there already.
function ns.Place(frame, offset, point, relativeTo, corner)
	if offset and not Placed(frame, point, relativeTo, corner, offset[1], offset[2]) then
		frame:ClearAllPoints();
		frame:SetPoint(point, relativeTo, corner, offset[1], offset[2]);
		ns.Count("frames moved");
	end
end

-- Each frame to its unit's place (units[i] is frames[i]'s).
function ns.Arrange(frames, units, relativeTo, corner, point, offsets)
	for i, frame in ipairs(frames) do
		ns.Place(frame, offsets[units[i]], point, relativeTo, corner);
	end
end

-- ---- events -----------------------------------------------------------------------------------------------------

-- Several files hear the same events: each handler in the order the files registered them.
local listeners = {};
local events = CreateFrame("Frame");
events:SetScript("OnEvent", function(_, event, ...)
	for _, handler in ipairs(listeners[event]) do
		handler(event, ...);
	end
end);

function ns.On(event, handler)
	if not listeners[event] then
		listeners[event] = {};
		events:RegisterEvent(event);
	end
	listeners[event][#listeners[event] + 1] = handler;
end

ns.On("ADDON_LOADED", function(_, name)
	if name == ADDON_NAME then
		DB(); -- the saved table is the loaded one now
	end
end);

-- Each kind of party frame: Apply() when the layout is switched on or off or the gap changes.
ns.adapters = {};

local function ApplyAll()
	for _, adapter in ipairs(ns.adapters) do
		adapter.Apply();
	end
end

-- ---- /dpadparty -----------------------------------------------------------------------------------------------

local ticker;

local function Report()
	local keys = {};
	for key in pairs(tally) do
		keys[#keys + 1] = key;
	end
	table.sort(keys);
	local parts = {};
	for _, key in ipairs(keys) do
		parts[#parts + 1] = key .. " " .. tally[key];
	end
	Print("last 10 s: " .. (#parts > 0 and table.concat(parts, ", ") or "nothing"));
	tally = {};
end

SLASH_DPADPARTYFRAMES1 = "/dpadparty";
SlashCmdList.DPADPARTYFRAMES = function(message)
	message = strtrim(message or ""):lower();
	local gap = tonumber(message:match("^gap%s+(%-?%d+)$"));
	if message == "gap reset" then
		DB().gap = nil;
		ApplyAll();
	elseif message == "debug" then
		if ticker then
			ticker:Cancel();
			ticker, tally = nil, nil;
			Print("debug off.");
		else
			tally = {};
			ticker = C_Timer.NewTicker(10, Report);
			Print("debug on: every 10 s, what reached the party frames, how often they laid themselves out, and how many frames this moved. /dpadparty debug again to stop.");
		end
		return;
	elseif gap then
		DB().gap = math.max(0, math.min(MAX_GAP, gap));
		ApplyAll();
	elseif message == "on" or message == "off" then
		local on = message == "on";
		if on ~= Setting("enabled") then
			DB().enabled = on;
			ApplyAll();
		end
	end
	local gapText = DB().gap and ("side gap " .. DB().gap) or "side gap: each kind's own";
	Print(("%s, %s. /dpadparty on | off | gap <0-%d> | gap reset | debug"):format(Setting("enabled") and "On" or "Off", gapText, MAX_GAP));
end;
