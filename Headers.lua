-- Party frames a SecureGroupHeaderTemplate makes: Forever Unit Frames' party block, and those of most unit
-- frame addons. A header is taken on once it shows party members, and nothing but party1..4 and the player:
-- a hook on SecureGroupHeader_Update, which a header's events and attribute changes run by name.
--
-- A header lays its buttons out in its line (configureChildren) whenever it is shown, given an attribute, or
-- hears GROUP_ROSTER_UPDATE / UNIT_NAME_UPDATE. Every pass moves the buttons into the line and back, so the
-- passes are kept to the ones that matter:
-- - Blizzard's visibility driver (SecureStateDriver.lua's resolveDriver; addons hide their party block in
--   raids with one) sets the header's "statehidden" every 0.2 s and on every target change or modifier key,
--   changed or not, and each attribute change was a pass. The header's own switch for that, its "_ignore"
--   attribute, stays on while this is on. Addons set and clear it around their restyles (FUF clears it to
--   nil, not to what it was), so it goes back on each time this lays the header out - only when it's off,
--   never over an addon's own value. Any other attribute change still gets its pass, one frame later.
-- - UNIT_NAME_UPDATE fires all the time (every nameplate); a header needs it only to sort by name, so one that
--   doesn't (sortMethod not NAME / NAMELIST, no nameList) doesn't hear it while this is on. A party member's
--   name changing still makes a pass (FUF redraws a member whose name changed in one).
--
-- Each button goes to its unit's place the moment the header hands it its unit, before the header goes on
-- (moving them after the whole pass, even in the same frame, made the text shake):
-- - out of combat, a hook on the button's OnAttributeChanged;
-- - in combat addon code may not move it, so it carries a snippet the header runs itself (configureChildren's
--   "refreshUnitChange", secure code) - someone joining or leaving mid-fight included. Blizzard refuses to
--   run a snippet in a pass that addon code started (FUF shows its header that way out of combat), and the
--   refusal ends the pass, so the snippets are on only for combat: from PLAYER_REGEN_DISABLED, just before
--   the lockdown, to PLAYER_REGEN_ENABLED. A button with a snippet of its own keeps it; this one runs after.
--
-- Each button is anchored by the header's own "point", so the header's SetPoint replaces this addon's anchor
-- instead of adding a second one; the cross hangs from the point the header itself is anchored by.

local _, ns = ...;

local CELLS, Setting, Count = ns.CELLS, ns.Setting, ns.Count;

-- Unit frame addons draw buffs and debuffs beside a member (FUF: buffs left, debuffs right): room for them.
local SIDE_GAP = 60;

-- FUF's test mode: pretend members, ForeverUnitFramesPartyTest1..5, on a plain block where its header would be.
local FUF_HEADER = "ForeverUnitFramesParty";
local FUF_TEST_BUTTON = "ForeverUnitFramesPartyTest";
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

-- This addon's value for a header's "_ignore" (SecureGroupHeader_OnAttributeChanged: any value, no pass).
local QUIET = "dpadparty";
-- What the cross is worked out from, of a header's attributes: the header is laid out again when one changes.
local GEOMETRY = { point = true, xOffset = true, yOffset = true, columnSpacing = true, showPlayer = true };

-- An attribute change that isn't a request to lay out: the visibility driver's, the header's own bookkeeping
-- (configureChildren's child / frameref, "_ignore"), a state driver's, this addon's.
local function IsNoise(name)
	return type(name) ~= "string" or name == "statehidden" or name == "_ignore" or name:match("^child%d+$") ~= nil
		or name:match("^frameref%-") ~= nil or name:match("^state%-") ~= nil or name:match("^dpad%-") ~= nil;
end

-- Each header taken on: whether it's set up and kept from UNIT_NAME_UPDATE, its cross as last worked out
-- (placing: point, corner, offsets), and what waits for the next frame or the end of combat.
local headers = {};
local order = {};
local hookedButtons = setmetatable({}, { __mode = "k" });
-- A button's own refreshUnitChange (or false), while this addon's runs after it.
local ownSnippets = setmetatable({}, { __mode = "k" });
local names = {};
local pokes = 0;
local namePending, scheduled = false, false;

-- Every button a header has made, shown or not.
local function HeaderChildren(header)
	local children = {};
	local child = header:GetAttribute("child1");
	while child do
		children[#children + 1] = child;
		child = header:GetAttribute("child" .. (#children + 1));
	end
	return children;
end

-- A header's shown buttons and their units; nothing when one isn't a party unit (a raid).
local function ShownUnits(children)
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

-- Whether a header shows the party: party members, and nothing but party1..4 and the player.
local function ShowsParty(header)
	local buttons, units = ShownUnits(HeaderChildren(header));
	if not buttons then
		return false;
	end
	for _, unit in ipairs(units) do
		if unit ~= "player" then
			return true;
		end
	end
	return false;
end

local function NameSorted(header)
	local sortMethod = header:GetAttribute("sortMethod");
	return sortMethod == "NAME" or sortMethod == "NAMELIST" or header:GetAttribute("nameList") ~= nil;
end

-- The room the header leaves between two buttons along its line, and between two lines (castbars, party
-- targets and pets beside them are in these); side by side, the extra gap for the auras too.
local function Gaps(header, point)
	local alongRow = point == "LEFT" or point == "RIGHT";
	local along = math.abs(header:GetAttribute(alongRow and "xOffset" or "yOffset") or 0);
	local across = header:GetAttribute("columnSpacing") or 0;
	local gapX, gapY = across, along;
	if alongRow then
		gapX, gapY = along, across;
	end
	return gapX + ns.SideGap(SIDE_GAP), gapY;
end

-- FUF's shown test-mode members, in order, and the units they stand for.
local function TestButtons()
	local buttons = {};
	for i = 1, #TEST_UNITS_WITH_PLAYER do
		local button = _G[FUF_TEST_BUTTON .. i];
		if button and button:IsShown() then
			buttons[#buttons + 1] = button;
		end
	end
	if #buttons == 0 then
		return nil;
	end
	return buttons, #buttons > #ns.PARTY_UNITS and TEST_UNITS_WITH_PLAYER or ns.PARTY_UNITS;
end

local function SetIfChanged(frame, name, value)
	if frame:GetAttribute(name) ~= value then
		frame:SetAttribute(name, value);
	end
end

-- What the combat snippet reads, on each button: only what changed is set.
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

-- The header hands a button its unit (configureChildren: SetPoint in its line, then the unit, then the
-- snippet). Out of combat the button goes to its place right then. Runs inside the header's pass: nothing
-- else here.
local function OnButtonAttribute(button, name, value)
	if name ~= "unit" then
		return;
	end
	local header = button:GetParent();
	local state = headers[header];
	if not state then
		return;
	end
	if button == header:GetAttribute("child1") then
		Count(InCombatLockdown() and "header pass in combat" or "header pass");
	end
	local placing = state.placing;
	if InCombatLockdown() or not (placing and value and Setting("enabled")) then
		return;
	end
	ns.Place(button, placing.offsets[value], placing.point, header, placing.corner);
end

local function Layout(header)
	local state = headers[header];
	if not (state and state.setUp and Setting("enabled")) then
		return;
	end
	if InCombatLockdown() then
		state.dirty = true;
		return;
	end
	state.dirty = false;
	-- Back on after an addon's restyle; never over the addon's own value while it restyles.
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
		local offsets = ns.Offsets(children[1]:GetWidth(), children[1]:GetHeight(), corner, point, gapX, gapY,
			header:GetAttribute("showPlayer") and true or false, header:GetEffectiveScale());
		state.placing = { point = point, corner = corner, offsets = offsets };
		PublishOffsets(children, point, corner, offsets);
		local buttons, units = ShownUnits(children);
		if buttons then
			ns.Arrange(buttons, units, header, corner, point, offsets);
		end
	end
	if header:GetName() == FUF_HEADER then
		-- FUF places its pretend members from its block's top-left.
		local fakes, fakeUnits = TestButtons();
		if fakes then
			local block = fakes[1]:GetParent();
			local offsets = ns.Offsets(fakes[1]:GetWidth(), fakes[1]:GetHeight(), "TOPLEFT", "TOPLEFT", gapX, gapY,
				#fakes > #ns.PARTY_UNITS, block:GetEffectiveScale());
			ns.Arrange(fakes, fakeUnits, block, "TOPLEFT", "TOPLEFT", offsets);
		end
	end
end

local function LayoutAll()
	scheduled = false;
	for _, header in ipairs(order) do
		Layout(header);
	end
end

-- Once more next frame: FUF places its test-mode members only after hiding its header.
local function Schedule()
	if not scheduled then
		scheduled = true;
		C_Timer.After(0, LayoutAll);
	end
end

local function Follow(header)
	Layout(header);
	Schedule();
end

-- A pass of the header's (its OnAttributeChanged, with "_ignore" off for it; none while the header is hidden -
-- it lays out when shown anyway).
local function Poke(header)
	if InCombatLockdown() then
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

-- An attribute change "_ignore" kept from making its pass gets one next frame (several at once: one), or
-- when combat ends.
local function RequestPass(header)
	local state = headers[header];
	if state.passQueued then
		return;
	end
	state.passQueued = true;
	C_Timer.After(0, function()
		state.passQueued = false;
		if InCombatLockdown() then
			state.passAfterCombat = true;
		else
			Poke(header);
		end
	end);
end

-- The combat snippet on every button the header has made, after a snippet of the button's own; or back to its
-- own. Out of combat only (protected frames).
local function SetSnippets(header, on)
	if InCombatLockdown() then
		return;
	end
	for _, button in ipairs(HeaderChildren(header)) do
		if on and ownSnippets[button] == nil then
			local own = button:GetAttribute("refreshUnitChange");
			ownSnippets[button] = own or false;
			button:SetAttribute("refreshUnitChange", own and ("do\n" .. own .. "\nend\n" .. SNIPPET) or SNIPPET);
		elseif not on and ownSnippets[button] ~= nil then
			local own = ownSnippets[button];
			ownSnippets[button] = nil;
			button:SetAttribute("refreshUnitChange", own or nil);
		end
	end
end

-- On: the header kept from UNIT_NAME_UPDATE (when it doesn't sort by name) and laid out as the cross. Off: given
-- back as it was, and laid out in its own line. Out of combat only (a protected frame), else when combat ends.
local function ApplyTo(header)
	local state = headers[header];
	if not state.setUp then
		return;
	end
	if InCombatLockdown() then
		state.applyAfterCombat = true;
		return;
	end
	state.applyAfterCombat = false;
	local on = Setting("enabled");
	if on and not state.deaf and not NameSorted(header) and header:IsEventRegistered("UNIT_NAME_UPDATE") then
		header:UnregisterEvent("UNIT_NAME_UPDATE");
		state.deaf = true;
	elseif not on and state.deaf then
		header:RegisterEvent("UNIT_NAME_UPDATE");
		state.deaf = false;
	end
	if on then
		Follow(header);
	else
		if header:GetAttribute("_ignore") == QUIET then
			header:SetAttribute("_ignore", nil);
		end
		Poke(header);
	end
end

local function Setup(header)
	local state = headers[header];
	if state.setUp then
		return;
	end
	if InCombatLockdown() then
		state.setupAfterCombat = true;
		return;
	end
	state.setUp = true;
	for _, script in ipairs({ "OnShow", "OnHide", "OnEvent" }) do
		header:HookScript(script, function(_, event)
			Count("header " .. script .. (script == "OnEvent" and (" " .. tostring(event)) or "")
				.. (InCombatLockdown() and " in combat" or ""));
			Follow(header);
		end);
	end
	header:HookScript("OnAttributeChanged", function(_, name)
		Count("header attribute " .. tostring(name) .. (InCombatLockdown() and " in combat" or ""));
		if GEOMETRY[name] then
			Follow(header);
		end
		if not IsNoise(name) and header:GetAttribute("_ignore") == QUIET then
			RequestPass(header);
		end
	end);
	ApplyTo(header);
end

-- Every header's pass: one showing the party is taken on, and set up out of its pass (next frame) or when
-- combat ends.
hooksecurefunc("SecureGroupHeader_Update", function(header)
	if headers[header] or not ShowsParty(header) then
		return;
	end
	headers[header] = {};
	order[#order + 1] = header;
	Count("party header found");
	C_Timer.After(0, function() Setup(header); end);
end);

-- A party member's name: when it changes (it resolves after joining) each header kept from UNIT_NAME_UPDATE
-- makes a pass, as that event did. Values this client hides from addons ("secret") count as unknown.
local issecret = issecretvalue or function() return false; end;

local function UnitNameNow(unit)
	local ok, name = pcall(UnitName, unit);
	if not ok or issecret(name) then
		return nil;
	end
	return name;
end

local function PokeDeafHeaders()
	for _, header in ipairs(order) do
		if headers[header].deaf then
			Poke(header);
		end
	end
end

ns.On("UNIT_NAME_UPDATE", function(_, unit)
	if not CELLS[unit] or unit == "player" then
		return;
	end
	local name = UnitNameNow(unit);
	if name == names[unit] then
		return;
	end
	names[unit] = name;
	if InCombatLockdown() then
		namePending = true;
	else
		PokeDeafHeaders();
	end
end);

-- The headers lay out on this themselves; the members may have moved between party1..4.
ns.On("GROUP_ROSTER_UPDATE", function()
	for _, unit in ipairs(ns.PARTY_UNITS) do
		names[unit] = UnitNameNow(unit);
	end
end);

-- Just before the lockdown: the places up to date, and the snippets on.
ns.On("PLAYER_REGEN_DISABLED", function()
	if not Setting("enabled") then
		return;
	end
	for _, header in ipairs(order) do
		if headers[header].setUp then
			Layout(header);
			SetSnippets(header, true);
		end
	end
end);

ns.On("PLAYER_REGEN_ENABLED", function()
	for _, header in ipairs(order) do
		local state = headers[header];
		SetSnippets(header, false);
		if state.setupAfterCombat then
			state.setupAfterCombat = false;
			Setup(header);
		end
		if state.applyAfterCombat then
			ApplyTo(header);
		end
		if state.dirty then
			Follow(header);
		end
		if state.passAfterCombat then
			state.passAfterCombat = false;
			Poke(header);
		end
	end
	if namePending then
		namePending = false;
		PokeDeafHeaders();
	end
end);

ns.adapters[#ns.adapters + 1] = {
	Apply = function()
		for _, header in ipairs(order) do
			ApplyTo(header);
		end
	end,
};
