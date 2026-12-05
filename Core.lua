-- Party D-pad Layout: lays Forever Unit Frames' party frames out like the D-pad, so each member sits where the
-- friendly-targeting shoulder + D-pad reaches them. Blizzard's fixed party targeting
-- (FriendlyTargetingActionBar.lua, GamepadUsePartyTargeting): party1 up, party2 right, party3 down, party4
-- left, the player on the bottom face button. Swapping the D-pad and face buttons keeps the directions.
--
-- FUF's party block is a SecureGroupHeaderTemplate. It lays its buttons out in FUF's line (configureChildren)
-- whenever it is shown, given an attribute, or hears GROUP_ROSTER_UPDATE / UNIT_NAME_UPDATE.
--
-- Every pass moves the buttons into FUF's line and this addon moves them back; even in the same frame that
-- showed (the text shook), so passes are kept to the ones that matter:
-- - Blizzard's visibility driver (SecureStateDriver.lua's resolveDriver) sets the header's "statehidden"
--   every 0.2 s and on every target change or modifier key, changed or not, and each attribute change was a
--   pass. The header's own switch for that, its "_ignore" attribute, stays on while this is on. FUF sets and
--   clears it around its restyles (to nil, not to what it was), so it goes back on after each one: FUF ends
--   a restyle by hiding (and showing) the header, which this follows.
-- - UNIT_NAME_UPDATE fires all the time (every nameplate); the header needs it only to sort by name (FUF
--   sorts by index), so it doesn't hear it while this is on. A party member's name changing still makes a
--   pass (FUF redraws that member in one).
--
-- Out of combat each button goes to its unit's place the moment the header hands it its unit (a hook on the
-- button's OnAttributeChanged), before the header goes on - as the combat snippet does.
--
-- In combat addon code may not move the buttons, so each carries a snippet the header runs itself as it hands
-- the button its unit (configureChildren's "refreshUnitChange", secure code): the button goes to its unit's
-- place in that same pass - someone joining or leaving mid-fight included. Blizzard refuses to run a snippet
-- in a pass that addon code started (FUF shows the header that way out of combat), and the refusal stops the
-- pass, so the snippets are on only for combat: from PLAYER_REGEN_DISABLED, just before the lockdown, to
-- PLAYER_REGEN_ENABLED.
--
-- Each button is anchored by the header's own "point", so the header's SetPoint replaces this addon's
-- anchor instead of adding a second one.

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
local PARTY_UNITS = { "party1", "party2", "party3", "party4" };
local TEST_UNITS_WITH_PLAYER = { "player", "party1", "party2", "party3", "party4" }; -- the header lists the player first

-- Run by the header for each button it hands a unit, in combat (see above). Blizzard refuses a snippet with
-- the word "function" or a brace in it, comments included. The attributes are this addon's, set out of combat.
local SNIPPET = [[
local unit = self:GetAttribute("unit")
local x = unit and self:GetAttribute("dpad-x-" .. unit)
local y = unit and self:GetAttribute("dpad-y-" .. unit)
local point, corner = self:GetAttribute("dpad-point"), self:GetAttribute("dpad-corner")
if x and y and point and corner then
	self:ClearAllPoints()
	self:SetPoint(point, "$parent", corner, x, y)
end
]];
ns.SNIPPET = SNIPPET;

-- This addon's value for the header's "_ignore" (SecureGroupHeader_OnAttributeChanged: any value, no pass).
local QUIET = "partydpad";
-- What the cross is worked out from, of the header's attributes: Layout follows the header when one changes.
local GEOMETRY = { point = true, xOffset = true, yOffset = true, columnSpacing = true, showPlayer = true };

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

-- /partydpad debug: what made the header lay out, and how many frames this addon moved, every 10 s.
local tally;

local function Count(what)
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

-- Each unit's offset for SetPoint(point, relativeTo, corner, x, y), w x h buttons. The cross hangs from
-- relativeTo's corner the way FUF's block grows from it: from the top-left corner it grows right and down.
local function Offsets(w, h, corner, point, gapX, gapY, withCentre, scale)
	local crossW = withCentre and (3 * w + 2 * gapX) or (2 * w + gapX);
	local crossH = 3 * h + 2 * gapY;
	local cornerX, cornerY = PointIn(corner, crossW, crossH);
	local pointX, pointY = PointIn(point, w, h);
	local offsets = {};
	for unit, cell in pairs(CELLS) do
		if withCentre or unit ~= "player" then
			local x, y = CellOffset(cell[1], cell[2], w, h, gapX, gapY, withCentre);
			offsets[unit] = { Snap(x - cornerX, scale) + pointX, Snap(-y - cornerY, scale) + pointY };
		end
	end
	return offsets;
end

-- Whether a button has that one anchor already: then it's left alone.
local function Placed(button, point, relativeTo, corner, x, y)
	if button:GetNumPoints() ~= 1 then
		return false;
	end
	local p, r, c, px, py = button:GetPoint(1);
	return p == point and r == relativeTo and c == corner and math.abs((px or 0) - x) < 0.01 and math.abs((py or 0) - y) < 0.01;
end

-- Moves a button to its place, out of combat; nothing when it's there already.
local function Place(button, offset, point, relativeTo, corner)
	if offset and not Placed(button, point, relativeTo, corner, offset[1], offset[2]) then
		button:ClearAllPoints();
		button:SetPoint(point, relativeTo, corner, offset[1], offset[2]);
		Count("frames moved");
	end
end

-- Each button to its unit's place (units[i] is buttons[i]'s).
local function Arrange(buttons, units, relativeTo, corner, point, offsets)
	for i, button in ipairs(buttons) do
		Place(button, offsets[units[i]], point, relativeTo, corner);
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

-- Every button the header has made, shown or not.
local function HeaderChildren(header)
	local children = {};
	local child = header:GetAttribute("child1");
	while child do
		children[#children + 1] = child;
		child = header:GetAttribute("child" .. (#children + 1));
	end
	return children;
end

-- The header's shown buttons and their units; nothing when one isn't a party unit (a raid).
local function HeaderButtons(children)
	local buttons, units = {}, {};
	for _, button in ipairs(children) do
		if button:IsShown() then
			local unit = button:GetAttribute("unit");
			if not (unit and CELLS[unit]) then
				return nil;
			end
			buttons[#buttons + 1], units[#units + 1] = button, unit;
		end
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
	return buttons, #buttons > #PARTY_UNITS and TEST_UNITS_WITH_PLAYER or PARTY_UNITS;
end

-- What the combat snippet reads, on each button: only what changed is set.
local function SetIfChanged(frame, name, value)
	if frame:GetAttribute(name) ~= value then
		frame:SetAttribute(name, value);
	end
end

local function PublishOffsets(children, point, corner, offsets)
	for _, button in ipairs(children) do
		SetIfChanged(button, "dpad-point", point);
		SetIfChanged(button, "dpad-corner", corner);
		for unit in pairs(CELLS) do
			local offset = offsets[unit];
			SetIfChanged(button, "dpad-x-" .. unit, offset and offset[1]);
			SetIfChanged(button, "dpad-y-" .. unit, offset and offset[2]);
		end
	end
end

-- ---- following FUF's header ---------------------------------------------------------------------------------

local scheduled, dirty, attached = false, false, false;
-- Whether the header is kept from UNIT_NAME_UPDATE (it is while on); a setting change waiting for combat to
-- end; a party member's name that changed in combat.
local deaf, pendingApply, namePending = false, false, false;
local names = {};
local pokes = 0;
-- The header's cross as last worked out: header, point, corner, offsets (per unit).
local placing;
local hookedButtons = setmetatable({}, { __mode = "k" });

-- The header hands a button its unit (configureChildren: SetPoint in FUF's line, then the unit, then the
-- snippet). Out of combat the button goes to its place right then. Runs inside the header's pass: nothing
-- else here.
local function OnButtonAttribute(button, name, value)
	if name ~= "unit" then
		return;
	end
	local header = _G[HEADER];
	if header and button == header:GetAttribute("child1") then
		Count(InCombatLockdown() and "header pass in combat" or "header pass");
	end
	if InCombatLockdown() or not (placing and value and Setting("enabled")) then
		return;
	end
	Place(button, placing.offsets[value], placing.point, placing.header, placing.corner);
end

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
	-- Back on after FUF's restyle; never over FUF's own value while it restyles.
	if header:GetAttribute("_ignore") == nil then
		header:SetAttribute("_ignore", QUIET);
	end
	local point = header:GetAttribute("point") or "TOP";
	local gapX, gapY = Gaps(header, point);
	local corner = header:GetPoint(1);
	local children = HeaderChildren(header);
	for _, child in ipairs(children) do
		if not hookedButtons[child] then
			hookedButtons[child] = true;
			child:HookScript("OnAttributeChanged", OnButtonAttribute);
		end
	end
	if corner and #children > 0 then
		local w, h = children[1]:GetWidth(), children[1]:GetHeight();
		local offsets = Offsets(w, h, corner, point, gapX, gapY, header:GetAttribute("showPlayer") and true or false,
			header:GetEffectiveScale());
		placing = { header = header, point = point, corner = corner, offsets = offsets };
		PublishOffsets(children, point, corner, offsets);
		local buttons, units = HeaderButtons(children);
		if buttons then
			Arrange(buttons, units, header, corner, point, offsets);
		end
	end
	-- FUF places the pretend members from its block's top-left.
	local fakes, fakeUnits = TestButtons();
	if fakes then
		local w, h = fakes[1]:GetWidth(), fakes[1]:GetHeight();
		local block = fakes[1]:GetParent();
		local offsets = Offsets(w, h, "TOPLEFT", "TOPLEFT", gapX, gapY, #fakes > #PARTY_UNITS, block:GetEffectiveScale());
		Arrange(fakes, fakeUnits, block, "TOPLEFT", "TOPLEFT", offsets);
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

-- A pass of the header's (its OnAttributeChanged, with "_ignore" off for it; none while the header is hidden -
-- it lays out when shown anyway).
local function Poke()
	local header = _G[HEADER];
	if not header or InCombatLockdown() then
		return;
	end
	pokes = pokes + 1;
	Count("passes asked for");
	local quiet = header:GetAttribute("_ignore");
	if quiet then
		header:SetAttribute("_ignore", nil);
	end
	header:SetAttribute("dpad-refresh", pokes);
	if quiet then
		header:SetAttribute("_ignore", quiet);
	end
end

-- The combat snippet on every button the header has made, or off. Out of combat only (protected frames).
local function SetSnippets(on)
	local header = attached and _G[HEADER];
	if not header or InCombatLockdown() then
		return;
	end
	for _, button in ipairs(HeaderChildren(header)) do
		SetIfChanged(button, "refreshUnitChange", on and SNIPPET or nil);
	end
end

-- The header kept from UNIT_NAME_UPDATE while on, given it back when off: out of combat only (a protected
-- frame), else when combat ends.
local function Apply()
	local header = attached and _G[HEADER];
	if not header then
		return;
	end
	if InCombatLockdown() then
		pendingApply = true;
		return;
	end
	pendingApply = false;
	local on = Setting("enabled");
	if on ~= deaf then
		if on then
			header:UnregisterEvent("UNIT_NAME_UPDATE");
		else
			header:RegisterEvent("UNIT_NAME_UPDATE");
		end
		deaf = on;
	end
	if on then
		Follow();
	else
		if header:GetAttribute("_ignore") == QUIET then
			header:SetAttribute("_ignore", nil);
		end
		Poke(); -- FUF's line back
	end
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
	for _, script in ipairs({ "OnShow", "OnHide", "OnEvent" }) do
		header:HookScript(script, function(_, event)
			Count("header " .. script .. (script == "OnEvent" and (" " .. tostring(event)) or "")
				.. (InCombatLockdown() and " in combat" or ""));
			Follow();
		end);
	end
	header:HookScript("OnAttributeChanged", function(_, name)
		Count("header attribute " .. tostring(name) .. (InCombatLockdown() and " in combat" or ""));
		if GEOMETRY[name] then
			Follow();
		end
	end);
	Apply();
end

-- A party member's name: when it changes (it resolves after joining) the header makes a pass, as it did on
-- UNIT_NAME_UPDATE - FUF redraws a member whose name changed in one. Values this client hides from addons
-- ("secret") count as unknown.
local issecret = issecretvalue or function() return false; end;

local function UnitNameNow(unit)
	local ok, name = pcall(UnitName, unit);
	if not ok or issecret(name) then
		return nil;
	end
	return name;
end

local function NameChanged(unit)
	local name = UnitNameNow(unit);
	if name == names[unit] then
		return;
	end
	names[unit] = name;
	if not (deaf and Setting("enabled")) then
		return;
	end
	if InCombatLockdown() then
		namePending = true;
	else
		Poke();
	end
end

local events = CreateFrame("Frame");
events:RegisterEvent("ADDON_LOADED");
events:RegisterEvent("PLAYER_LOGIN");
events:RegisterEvent("PLAYER_ENTERING_WORLD");
events:RegisterEvent("PLAYER_REGEN_DISABLED");
events:RegisterEvent("PLAYER_REGEN_ENABLED");
events:RegisterEvent("GROUP_ROSTER_UPDATE");
events:RegisterEvent("UNIT_NAME_UPDATE");
events:SetScript("OnEvent", function(_, event, arg)
	if event == "ADDON_LOADED" then
		if arg == ADDON_NAME then
			events:UnregisterEvent("ADDON_LOADED");
			DB(); -- the saved table is the loaded one now
		end
	elseif event == "UNIT_NAME_UPDATE" then
		if CELLS[arg] and arg ~= "player" then
			NameChanged(arg);
		end
	elseif event == "GROUP_ROSTER_UPDATE" then
		-- The header lays out on this itself; the members may have moved between party1..4.
		for _, unit in ipairs(PARTY_UNITS) do
			names[unit] = UnitNameNow(unit);
		end
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- Just before the lockdown: the places up to date, and the snippets on.
		if attached and Setting("enabled") then
			Layout();
			SetSnippets(true);
		end
	else
		C_Timer.After(0, Attach); -- after FUF's own handler (it may make the header now)
		if event == "PLAYER_REGEN_ENABLED" then
			SetSnippets(false);
			if pendingApply then
				Apply();
			end
			if dirty then
				Follow();
			end
			if namePending then
				namePending = false;
				Poke();
			end
		end
	end
end);

-- ---- /partydpad -----------------------------------------------------------------------------------------------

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

SLASH_PARTYDPADLAYOUT1 = "/partydpad";
SlashCmdList.PARTYDPADLAYOUT = function(message)
	message = strtrim(message or ""):lower();
	local gap = tonumber(message:match("^gap%s+(%-?%d+)$"));
	if message == "debug" then
		if ticker then
			ticker:Cancel();
			ticker, tally = nil, nil;
			Print("debug off.");
		else
			tally = {};
			ticker = C_Timer.NewTicker(10, Report);
			Print("debug on: every 10 s, what made FUF's party block lay out and how many frames this moved. /partydpad debug again to stop.");
		end
		return;
	elseif gap then
		DB().gap = math.max(0, math.min(MAX_GAP, gap));
		Follow();
	elseif message == "on" or message == "off" then
		local on = message == "on";
		if on ~= Setting("enabled") then
			DB().enabled = on;
			Apply();
		end
	end
	Print(("%s, side gap %d. /partydpad on | off | gap <0-%d> | debug"):format(Setting("enabled") and "On" or "Off", Setting("gap"), MAX_GAP));
end;
