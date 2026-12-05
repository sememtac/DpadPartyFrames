-- Party D-pad Layout: lays Forever Unit Frames' party frames out like the D-pad, so each member sits where the
-- friendly-targeting shoulder + D-pad reaches them. Blizzard's fixed party targeting
-- (FriendlyTargetingActionBar.lua, GamepadUsePartyTargeting): party1 up, party2 right, party3 down, party4
-- left, the player on the bottom face button. Swapping the D-pad and face buttons keeps the directions.
--
-- FUF's party block is a SecureGroupHeaderTemplate that lines its buttons up (configureChildren) whenever it
-- is shown, given an attribute, or hears GROUP_ROSTER_UPDATE / UNIT_NAME_UPDATE. Straight after each of those
-- (a hook on the header's scripts, same frame, so the line is never drawn) this moves the shown buttons to
-- their unit's place - out of combat only, the buttons are protected. For combat the header stops hearing
-- those two events (from PLAYER_REGEN_DISABLED, before the lockdown, to PLAYER_REGEN_ENABLED), so it keeps
-- the cross; a roster change in combat shows after it. Each button is anchored by the header's own "point",
-- so if the header lines the block up anyway, its SetPoint replaces this one instead of fighting it.

local ADDON_NAME, ns = ...;

local HEADER = "ForeverUnitFramesParty";
-- FUF's test mode: pretend members, ForeverUnitFramesPartyTest1..5, in a block where the header would be.
local TEST_BUTTON = "ForeverUnitFramesPartyTest";

-- Column and row of each unit in a 3x3 cross.
local CELLS = {
	party1 = { 2, 1 },
	party4 = { 1, 2 }, player = { 2, 2 }, party2 = { 3, 2 },
	party3 = { 2, 3 },
};
local TEST_UNITS = { "party1", "party2", "party3", "party4" };
local TEST_UNITS_WITH_PLAYER = { "player", "party1", "party2", "party3", "party4" }; -- the header lists the player first

-- The settings, each with its default (the saved table holds only what the player changed).
local DEFAULTS = {
	enabled = true,
	-- Extra room between the frames side by side (left, right, the player between): FUF draws a member's
	-- buffs on its left and debuffs on its right, which in its column have the screen beside them.
	gap = 60,
};
local MAX_GAP = 400;

local function DB()
	PartyDpadLayoutDB = PartyDpadLayoutDB or {};
	return PartyDpadLayoutDB;
end

local function Setting(key)
	local value = DB()[key];
	if value == nil then
		return DEFAULTS[key];
	end
	return value;
end

local function Print(message)
	print("|cff33ff99Party D-pad Layout|r: " .. message);
end

ns.DB, ns.Setting, ns.Print = DB, Setting, Print;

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

-- Moves each button to its unit's cell (units[i] is buttons[i]'s). The cross hangs from relativeTo's corner
-- the way FUF's block grows from it: from the top-left corner it grows right and down.
local function Arrange(buttons, units, relativeTo, corner, point, gapX, gapY)
	local w, h = buttons[1]:GetWidth(), buttons[1]:GetHeight();
	local withCentre = false;
	for _, unit in ipairs(units) do
		if unit == "player" then
			withCentre = true;
		end
	end
	local crossW = withCentre and (3 * w + 2 * gapX) or (2 * w + gapX);
	local crossH = 3 * h + 2 * gapY;
	local cornerX, cornerY = PointIn(corner, crossW, crossH);
	local pointX, pointY = PointIn(point, w, h);
	local scale = relativeTo:GetEffectiveScale();
	for i, button in ipairs(buttons) do
		local cell = CELLS[units[i]];
		local x, y = CellOffset(cell[1], cell[2], w, h, gapX, gapY, withCentre);
		button:ClearAllPoints();
		button:SetPoint(point, relativeTo, corner, Snap(x - cornerX, scale) + pointX, Snap(-y - cornerY, scale) + pointY);
	end
end

-- The room FUF leaves between two members along its line, and between two lines (castbars, party targets
-- and pets beside them are in these); side by side, the extra gap for the auras too.
local function Gaps(header, point)
	local alongRow = point == "LEFT" or point == "RIGHT";
	local along = math.abs(header:GetAttribute(alongRow and "xOffset" or "yOffset") or 0);
	local across = header:GetAttribute("columnSpacing") or 0;
	local gapX, gapY = across, along;
	if alongRow then
		gapX, gapY = along, across;
	end
	return gapX + Setting("gap"), gapY;
end

-- The header's shown buttons and their units; nothing when one isn't a party unit (a raid).
local function HeaderButtons(header)
	local buttons, units = {}, {};
	local i = 1;
	local button = header:GetAttribute("child1");
	while button do
		if button:IsShown() then
			local unit = button:GetAttribute("unit");
			if not (unit and CELLS[unit]) then
				return nil;
			end
			buttons[#buttons + 1], units[#units + 1] = button, unit;
		end
		i = i + 1;
		button = header:GetAttribute("child" .. i);
	end
	return buttons, units;
end

-- FUF's shown test-mode members, in order, and the units they stand for.
local function TestButtons()
	local buttons = {};
	for i = 1, #TEST_UNITS_WITH_PLAYER do
		local button = _G[TEST_BUTTON .. i];
		if button and button:IsShown() then
			buttons[#buttons + 1] = button;
		end
	end
	if #buttons == 0 then
		return nil;
	end
	return buttons, #buttons > #TEST_UNITS and TEST_UNITS_WITH_PLAYER or TEST_UNITS;
end

-- ---- following FUF's header ---------------------------------------------------------------------------------

-- What the header lines its buttons up on, besides being shown or given an attribute (SecureGroupHeader_OnLoad).
-- Both fire often - any roster detail, a name coming into range - so the header doesn't hear them in combat:
-- there nothing may move the buttons back until combat ends.
local HEADER_EVENTS = { "GROUP_ROSTER_UPDATE", "UNIT_NAME_UPDATE" };

local scheduled, dirty, attached = false, false, false;
local restoreAfterCombat = false;
-- In combat: the header's events taken away, and whether the roster changed meanwhile.
local deaf, missedRoster = false, false;

local function Layout()
	if not Setting("enabled") then
		return;
	end
	if InCombatLockdown() then
		dirty = true;
		return;
	end
	dirty = false;
	local header = _G[HEADER];
	if not header then
		return;
	end
	local point = header:GetAttribute("point") or "TOP";
	local gapX, gapY = Gaps(header, point);
	local corner = header:GetPoint(1);
	local buttons, units = HeaderButtons(header);
	if corner and buttons and #buttons > 0 then
		Arrange(buttons, units, header, corner, point, gapX, gapY);
	end
	-- FUF places the pretend members from its block's top-left.
	local fakes, fakeUnits = TestButtons();
	if fakes then
		Arrange(fakes, fakeUnits, fakes[1]:GetParent(), "TOPLEFT", "TOPLEFT", gapX, gapY);
	end
end

local function ScheduledLayout()
	scheduled = false;
	Layout();
end

-- Once more next frame: FUF places its test-mode members only after hiding the header.
local function Schedule()
	if scheduled then
		return;
	end
	scheduled = true;
	C_Timer.After(0, ScheduledLayout);
end

-- Straight after each pass of the header's, before the screen is drawn, so its line never shows.
local function Follow()
	Layout();
	Schedule();
end

-- FUF makes the header at PLAYER_LOGIN, or after combat if logged in fighting.
local function Attach()
	if attached then
		return;
	end
	local header = _G[HEADER];
	if not header then
		return;
	end
	attached = true;
	for _, script in ipairs({ "OnShow", "OnHide", "OnEvent", "OnAttributeChanged" }) do
		header:HookScript(script, Follow);
	end
	Follow();
end

-- Hide + Show: the header lays its buttons out again (as FUF restyles it), and Follow arranges them, unless off.
local function Relayout()
	local header = _G[HEADER];
	if header and header:IsShown() and not InCombatLockdown() then
		header:Hide();
		header:Show();
	end
end

-- Just before combat locks the buttons in place.
local function Deafen()
	local header = _G[HEADER];
	if not (attached and header and Setting("enabled")) then
		return;
	end
	for _, event in ipairs(HEADER_EVENTS) do
		header:UnregisterEvent(event);
	end
	deaf = true;
end

-- After combat: the header hears them again and catches up with a roster change it missed.
local function Undeafen()
	if not deaf then
		return;
	end
	deaf = false;
	local header = _G[HEADER];
	for _, event in ipairs(HEADER_EVENTS) do
		header:RegisterEvent(event);
	end
	if missedRoster then
		missedRoster = false;
		Relayout();
	end
end

local events = CreateFrame("Frame");
events:RegisterEvent("ADDON_LOADED");
events:RegisterEvent("PLAYER_LOGIN");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:RegisterEvent("PLAYER_REGEN_DISABLED");
events:RegisterEvent("PLAYER_REGEN_ENABLED");
events:RegisterEvent("GROUP_ROSTER_UPDATE");
events:SetScript("OnEvent", function(_, event, name)
	if event == "ADDON_LOADED" then
		if name == ADDON_NAME then
			events:UnregisterEvent("ADDON_LOADED");
			DB(); -- the saved table is the loaded one now
		end
	elseif event == "PLAYER_REGEN_DISABLED" then
		Deafen();
	elseif event == "GROUP_ROSTER_UPDATE" then
		if deaf then
			missedRoster = true;
		end
	else
		C_Timer.After(0, Attach); -- after FUF's own handler (it may make the header now)
		if event == "PLAYER_REGEN_ENABLED" then
			Undeafen();
			if dirty then
				Follow();
			end
			if restoreAfterCombat then
				restoreAfterCombat = false;
				if not Setting("enabled") then
					Relayout();
				end
			end
		end
	end
end);

SLASH_PARTYDPADLAYOUT1 = "/partydpad";
SlashCmdList.PARTYDPADLAYOUT = function(message)
	message = strtrim(message or ""):lower();
	local gap = tonumber(message:match("^gap%s+(%-?%d+)$"));
	if gap then
		DB().gap = math.max(0, math.min(MAX_GAP, gap));
		Schedule();
	elseif message == "on" or message == "off" then
		local on = message == "on";
		if on ~= Setting("enabled") then
			DB().enabled = on;
			if on then
				Schedule();
			elseif InCombatLockdown() then
				restoreAfterCombat = true;
			else
				Relayout();
			end
		end
	end
	Print(("%s, side gap %d. /partydpad on | off | gap <0-%d>"):format(Setting("enabled") and "On" or "Off", Setting("gap"), MAX_GAP));
end;
