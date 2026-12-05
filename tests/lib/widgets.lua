-- Strict widget mocks. Each widget type has an explicit method table; anything else is nil, as in the game,
-- so calling an unimplemented method fails the test instead of silently doing nothing. Events go to every
-- frame registered for them and OnUpdate runs on visible frames, like the game, so tests never need to find
-- the addon's frames.
--
-- Fields tests can read: kind, name, parent, template, shown, scripts, attrs, events, text, texture, atlas,
-- point (last SetPoint args), strata, level, enabled, checked, desaturated, textColor, locked, protected,
-- inputKey, center (set by tests for GetCenter).
local W = { frames = {}, focused = nil, inSecure = false, violations = {} }
local world -- set by W.install

local function classOf(kind)
	if kind == "Button" or kind == "CheckButton" or kind == "EditBox" or kind == "Frame" or kind == "Minimap" then return "Frame" end
	return kind
end

local Region = {}
-- A point set again replaces that point's anchor, as in the game; .point is the last one set.
function Region:SetPoint(...)
	self.point = { ... }
	self.points = self.points or {}
	for i, p in ipairs(self.points) do
		if p[1] == self.point[1] then self.points[i] = self.point; return end
	end
	self.points[#self.points + 1] = self.point
end
function Region:ClearAllPoints() self.point = nil; self.points = {} end
function Region:GetNumPoints() return self.points and #self.points or 0 end
-- A stand-in for the laid-out rect (left, bottom, width, height): there's no layout engine here, so it's made from
-- the first anchor - the same anchor gives the same rect, any other a different one.
function Region:GetRect()
	local p = self.points and self.points[1]
	if not p then return nil end
	local key = tostring(p[1]) .. "|" .. tostring(p[2] and (p[2].name or tostring(p[2]))) .. "|" .. tostring(p[3])
	local h = 0
	for i = 1, #key do h = (h * 31 + key:byte(i)) % 1000003 end
	return (tonumber(p[4]) or 0) + h, (tonumber(p[5]) or 0) - h, self.width or 0, self.height or 0
end
function Region:GetPoint(i)
	local p = self.points and self.points[i or 1]
	if p then return unpack(p) end
end
function Region:SetAllPoints(target) self.point = { "ALL", target } end
function Region:SetSize(w, h) self.width, self.height = w, h end
function Region:SetWidth(w) self.width = w end
function Region:SetHeight(h) self.height = h end
function Region:GetWidth() return self.width or 0 end
function Region:GetHeight() return self.height or 0 end
function Region:SetAlpha(a) self.alpha = a end
function Region:IsShown() return self.shown end
function Region:IsVisible()
	if not self.shown then return false end
	if self.parent and self.parent.IsVisible then return self.parent:IsVisible() end
	return true
end
-- In combat, addon code can't show, hide or re-layer a protected frame, nor one holding protected frames (a
-- protected child makes its parents protected too): blocked, "Interface action failed".
local function RefusedInCombat(self)
	if not (self.scripts and world and world.inCombat() and not W.inSecure) then return false end
	local protected = self.protected
	for _, f in ipairs(W.frames) do
		if protected then break end
		if f.protected then
			local p = f.parent
			while p and p ~= self do p = p.parent end
			protected = p == self
		end
	end
	if protected then W.blockedMessages = (W.blockedMessages or 0) + 1 end
	return protected
end
-- ...nor move, size or re-level it.
for _, method in ipairs({ "SetPoint", "ClearAllPoints", "SetAllPoints", "SetSize", "SetWidth", "SetHeight" }) do
	local plain = Region[method]
	Region[method] = function(self, ...) if not RefusedInCombat(self) then return plain(self, ...) end end
end
function Region:Show()
	if RefusedInCombat(self) then return end
	local was = self.shown
	self.shown = true
	if not was and self.scripts and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function Region:Hide()
	if RefusedInCombat(self) then return end
	local was = self.shown
	self.shown = false
	if was and self.scripts and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function Region:SetShown(v) if v then self:Show() else self:Hide() end end
function Region:GetParent() return self.parent end
function Region:IsForbidden() return self.forbidden == true end
function Region:GetSourceLocation() return self.sourceLocation end -- the file it was made in (nothing if unknown)
function Region:IsObjectType(t)
	if self.kind == t then return true end
	if t == "Button" and self.kind == "CheckButton" then return true end
	if t == "Frame" and classOf(self.kind) == "Frame" then return true end
	return false
end

local Texture = setmetatable({}, { __index = Region })
function Texture:SetTexture(t) self.texture = t end
function Texture:SetAtlas(a) self.atlas = a end
function Texture:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
function Texture:SetTexCoord(...) self.texCoord = { ... } end
function Texture:SetBlendMode(m) self.blend = m end
function Texture:SetDesaturated(v) self.desaturated = v end
function Texture:SetVertexColor(r, g, b, a) self.vertexColor = { r, g, b, a } end
function Texture:AddMaskTexture(m) self.masks = self.masks or {}; self.masks[#self.masks + 1] = m end

local MaskTexture = setmetatable({}, { __index = Region })
function MaskTexture:SetTexture(t) self.texture = t end

local FontString = setmetatable({}, { __index = Region })
function FontString:SetText(t) self.text = t end
function FontString:GetText() return self.text end
function FontString:SetJustifyH(v) self.justifyH = v end
function FontString:SetJustifyV(v) self.justifyV = v end
function FontString:SetWordWrap(v) self.wordWrap = v end
function FontString:SetTextColor(r, g, b) self.textColor = { r, g, b } end

local Frame = setmetatable({}, { __index = Region })
function Frame:SetScript(k, fn) self.scripts[k] = fn end
function Frame:GetScript(k) return self.scripts[k] end
function Frame:HookScript(k, fn)
	local old = self.scripts[k]
	self.scripts[k] = function(...) if old then old(...) end; fn(...) end
end
-- On a protected frame in combat, treated as refused to addon code (the worst case; unverified in the game).
function Frame:RegisterEvent(e)
	if self.protected and world.inCombat() and not W.inSecure then W.blockedMessages = (W.blockedMessages or 0) + 1; return end
	self.events[e] = true
end
function Frame:IsEventRegistered(e) return self.events[e] == true end
function Frame:UnregisterEvent(e)
	if self.protected and world.inCombat() and not W.inSecure then W.blockedMessages = (W.blockedMessages or 0) + 1; return end
	self.events[e] = nil
end
function Frame:SetAttribute(k, v)
	if self.protected and world.inCombat() and not W.inSecure then
		W.blockedMessages = (W.blockedMessages or 0) + 1 -- (an addon's SetAttribute on a protected frame in combat)
		return
	end
	if self.blizzard and not W.inSecure then W.violations[#W.violations + 1] = tostring(k) end
	if world.onSetAttribute then world.onSetAttribute(self, k, v) else self.attrs[k] = v end
end
function Frame:GetAttribute(k) return self.attrs[k] end
function Frame:CreateTexture() return W.region("Texture", self) end
function Frame:CreateFontString() return W.region("FontString", self) end
function Frame:CreateMaskTexture() return W.region("MaskTexture", self) end
function Frame:SetFrameStrata(v) if not RefusedInCombat(self) then self.strata = v end end
function Frame:GetFrameStrata() return self.strata or "MEDIUM" end
function Frame:SetFrameLevel(v) if not RefusedInCombat(self) then self.level = v end end
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:EnableMouse(v) self.mouse = v end
function Frame:EnableMouseWheel(v) self.mouseWheel = v end
function Frame:SetScale(v) if not RefusedInCombat(self) then self.scale = v end end
function Frame:GetScale() return self.scale or 1 end
function Frame:EnableKeyboard(v) self.keyboardEnabled = v end
-- Restricted in Forever (HasRestrictions; in combat at least). Treated as refused to addon code, the worst
-- case: a frame it lets hear keys keeps every key (off until set). Only the addon calls it here.
function Frame:SetPropagateKeyboardInput(v)
	W.blockedMessages = (W.blockedMessages or 0) + 1
end
function Frame:SetMovable(v) self.movable = v end
function Frame:RegisterForDrag(...) self.drag = { ... } end
function Frame:StartMoving() if not RefusedInCombat(self) then self.moving = true end end
function Frame:StopMovingOrSizing() self.moving = false end
function Frame:SetClampedToScreen(v) self.clamped = v end
function Frame:SetToplevel(v) self.toplevel = v end
function Frame:GetName() return self.name end
-- A set centre, else from a point at an offset in its parent (the keys: TOPLEFT, x, y).
function Frame:GetCenter()
	if self.center then return self.center[1], self.center[2] end
	if self.point and type(self.point[2]) == "number" then return self.point[2] + (self.width or 0) / 2, -self.point[3] end
end
function Frame:GetEffectiveScale() return self.scale or 1 end
function Frame:GetID() return self.id or 0 end
function Frame:SetID(id) self.id = id end

local Button = setmetatable({}, { __index = Frame })
function Button:RegisterForClicks(...) self.clicks = { ... } end
function Button:SetHighlightTexture(t) self.highlight = t end
function Button:SetEnabled(v) self.enabled = not not v end
function Button:Enable() self.enabled = true end
function Button:Disable() self.enabled = false end
function Button:IsEnabled() return self.enabled end
function Button:LockHighlight() self.locked = true end
function Button:UnlockHighlight() self.locked = false end
function Button:SetText(t) self.text = t end
function Button:GetText() return self.text end
function Button:Click(mouseButton)
	if not self.enabled then return end -- a disabled button doesn't click, as in the game
	-- A secure button clicked from an addon's code runs its secure action as the addon's: blocked in the game.
	if self.protected and world and world.isAddonCaller and world.isAddonCaller(2) then
		W.violations[#W.violations + 1] = "Click() on a secure button from the addon"
		return
	end
	if self.kind == "CheckButton" then self.checked = not self.checked end
	if self.scripts.OnClick then self.scripts.OnClick(self, mouseButton or "LeftButton", false) end
end

local CheckButton = setmetatable({}, { __index = Button })
function CheckButton:SetChecked(v) self.checked = not not v end
function CheckButton:GetChecked() return self.checked end

-- Edit boxes as the game runs them: SetText fires OnTextChanged(self, userInput = false); moving keyboard
-- focus fires OnEditFocusLost on the old box, then OnEditFocusGained on the new one.
local EditBox = setmetatable({}, { __index = Frame })
function EditBox:SetText(t)
	self.text = t
	if self.scripts.OnTextChanged then self.scripts.OnTextChanged(self, false) end
end
function EditBox:GetText() return self.text or "" end
function EditBox:SetAutoFocus(v) self.autoFocus = v end -- on unless turned off, as CreateFrame makes them
function EditBox:SetMaxLetters(n) self.maxLetters = n end
function EditBox:GetMaxLetters() return self.maxLetters or 0 end
function EditBox:IsNumeric() return self.numeric == true end
function EditBox:SetNumeric(v) self.numeric = v end
function EditBox:SetMultiLine(v) self.multiLine = v end
function EditBox:IsMultiLine() return self.multiLine == true end
function EditBox:SetFocus()
	if W.focused == self then return end
	local old = W.focused
	W.focused = self
	if old and old.scripts.OnEditFocusLost then old.scripts.OnEditFocusLost(old) end
	if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end
end
function EditBox:ClearFocus()
	if W.focused ~= self then return end
	W.focused = nil
	if self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
end
function EditBox:HasFocus() return W.focused == self end
function EditBox:IsEnabled() return self.enabled ~= false end

-- InputIconTextureFrameTemplate (Blizzard's controller-glyph widget).
local InputIcon = setmetatable({}, { __index = Frame })
function InputIcon:SetInputKey(key) assert(type(key) == "string", "SetInputKey needs a key name"); self.inputKey = key end
-- The press-and-hold glyph: BeginHold / EndHold do nothing unless it's a hold action (assertsafe).
function InputIcon:SetIsHoldAction(v) self.isHoldAction = v end
function InputIcon:BeginHold(duration)
	if not self.isHoldAction then W.violations[#W.violations + 1] = "BeginHold on a plain glyph"; return end
	self.holding = duration
end
function InputIcon:EndHold()
	if not self.isHoldAction then W.violations[#W.violations + 1] = "EndHold on a plain glyph"; return end
	self.holding = nil
end

local CLASSES = { Texture = Texture, FontString = FontString, MaskTexture = MaskTexture, Frame = Frame, Button = Button,
	CheckButton = CheckButton, EditBox = EditBox, InputIcon = InputIcon }

-- A forbidden object (Blizzard's store, Communities' secure boxes): addon code may only ask IsForbidden, any
-- other method errors (world.isAddonCaller says whether the caller is the addon's - past C functions between;
-- the test's own calls stand for the game's).
local function new(kind, parent, class)
	local o = { kind = kind, parent = parent, shown = true, scripts = {}, attrs = {}, events = {}, enabled = true, checked = false }
	local methods = CLASSES[class or kind] or Frame
	local forbidden = { __index = function(_, k)
		local v = methods[k]
		if type(v) == "function" and k ~= "IsForbidden" and world and world.isAddonCaller and world.isAddonCaller(2) then
			return function() error("forbidden object: " .. k .. " called from the addon", 2) end
		end
		return v
	end }
	return setmetatable(o, { __index = methods, __newindex = function(t, k, v)
		rawset(t, k, v)
		if k == "forbidden" and v then setmetatable(t, forbidden) end
	end })
end

function W.region(kind, parent)
	local r = new(kind, parent)
	W.frames[#W.frames + 1] = r
	return r
end

local function hasTemplate(template, name)
	return template ~= nil and (", " .. template .. ","):find(", " .. name .. ",", 1, true) ~= nil
end
W.hasTemplate = hasTemplate

function W.CreateFrame(kind, name, parent, template)
	local class = kind
	if hasTemplate(template, "UICheckButtonTemplate") then kind, class = "CheckButton", "CheckButton" end
	if hasTemplate(template, "InputBoxTemplate") then kind, class = "EditBox", "EditBox" end -- autoFocus="false"
	if hasTemplate(template, "InputIconTextureFrameTemplate") then class = "InputIcon" end
	assert(CLASSES[class] or class == "Frame", "CreateFrame: unsupported type " .. tostring(kind))
	local f = new(kind, parent, class)
	f.name, f.template = name, template
	if template and (template:find("SecureHandler") or template:find("SecureActionButton")) then f.protected = true end
	if hasTemplate(template, "BasicFrameTemplateWithInset") then
		-- UIPanelCloseButton_OnClick -> HideUIPanel, which refuses addon (insecure) code in combat with
		-- "Interface action failed" (UIParentPanelManager.lua's CheckProtectedFunctionsAllowed).
		f.CloseButton = W.CreateFrame("Button", nil, f)
		f.CloseButton.scripts.OnClick = function(self)
			if world.inCombat() then
				W.blockedMessages = (W.blockedMessages or 0) + 1
				return
			end
			self.parent:Hide()
		end
	end
	if hasTemplate(template, "SettingsDropdownWithButtonsTemplate") then
		-- Blizzard's dropdown with < > steppers (DropdownWithSteppersTemplate + WowStyle2DropdownTemplate). The
		-- menu: SetupMenu's generator builds radios (CreateRadio(text, isSelected, setSelected)); the shown text
		-- is the selected radio's; picking one (from the open menu, or a stepper) calls its setter, then the
		-- dropdown updates to the selection. A click: OnMouseDown_Intrinsic -> SetMenuOpen -> OpenMenu, which
		-- opens Blizzard's menu - in the controller UI that's FrameControlsManager's MenuProxy.OnShow (not
		-- isolated): opened from an addon, the focus manager is tainted (menusOpened counts them).
		local dropdown = W.CreateFrame("Button", nil, f)
		function dropdown:GenerateMenu()
			if self.menuOpen then -- (RegisterMenu: the open menu gets the new description, rebuilt without closing)
				self.rebuiltWhileOpen = (self.rebuiltWhileOpen or 0) + 1
			end
			local radios = {}
			local root = { CreateRadio = function(_, text, isSelected, setSelected) radios[#radios + 1] = { text = text, isSelected = isSelected, setSelected = setSelected } end }
			self.generator(self, root)
			self.radios, self.text = radios, nil
			for i, radio in ipairs(radios) do if radio.isSelected() then self.text, self.selected = radio.text, i end end
		end
		function dropdown:SetupMenu(generator) self.generator = generator; self:GenerateMenu() end
		function dropdown:Pick(i) self.radios[i].setSelected(); self.menuOpen = false; self:GenerateMenu() end
		function dropdown:Increment() if self.radios[self.selected + 1] then self:Pick(self.selected + 1) end end
		function dropdown:Decrement() if self.radios[self.selected - 1] then self:Pick(self.selected - 1) end end
		function dropdown:OpenMenu() self:GenerateMenu(); self.menuOpen = true; self.menusOpened = (self.menusOpened or 0) + 1 end
		function dropdown:CloseMenu() self.menuOpen = false end
		function dropdown:SetMenuOpen(open) if open then self:OpenMenu() else self:CloseMenu() end end
		function dropdown:IsMenuOpen() return self.menuOpen == true end
		function dropdown:MouseDown() self:SetMenuOpen(not self:IsMenuOpen()) end
		function dropdown:MouseUp() end
		f.Dropdown = dropdown
		f.IncrementButton = W.CreateFrame("Button", nil, f); f.IncrementButton.scripts.OnClick = function() dropdown:Increment() end
		f.DecrementButton = W.CreateFrame("Button", nil, f); f.DecrementButton.scripts.OnClick = function() dropdown:Decrement() end
		f.Label = W.region("FontString", f)
	end
	if hasTemplate(template, "FocusFramesInterfaceTemplate") then
		for _, key in ipairs({ "LeftJumpHint", "RightJumpHint", "FocusJumpHint" }) do
			f[key] = W.CreateFrame("Frame", nil, f, "InputIconTextureFrameTemplate")
			f[key].shown, f[key].level = false, 515
		end
		local glow = W.CreateFrame("Frame", nil, f)
		glow.shown, glow.level = false, 505 -- (FocusEffectTemplates.xml: frameLevel 505, the jump hints 515)
		glow.OnLoad = function(self) self.loadedWithLayout = rawget(f, "layoutType") end
		f.FrameGlow = glow
	end
	if class == "EditBox" and hasTemplate(template, "InputBoxTemplate") then f.autoFocus = false end
	if name then _G[name] = f end
	f.sourceLocation = world and world.sourceLocation -- (made by the test: an addon's file, unless it says otherwise)
	W.frames[#W.frames + 1] = f
	return f
end

-- The game's event delivery: every frame registered for the event, in creation order.
function W.fireEvent(event, ...)
	for _, f in ipairs(W.frames) do
		if f.events and f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
	end
end

-- One frame: a text box shown with auto-focus on takes the keyboard (once per showing), then OnUpdate on
-- every visible frame.
function W.update(elapsed)
	for _, f in ipairs(W.frames) do
		if f.kind == "EditBox" and f.autoFocus ~= false and f:IsVisible() and not f.autoFocused then
			f.autoFocused = true
			f:SetFocus()
		end
	end
	for _, f in ipairs(W.frames) do
		if f.scripts and f.scripts.OnUpdate and f:IsVisible() then f.scripts.OnUpdate(f, elapsed or 0.016) end
	end
end

function W.findByText(text, parent)
	for _, f in ipairs(W.frames) do
		if f.text == text and (not parent or f.parent == parent) then return f end
	end
end

-- world: inCombat(), onSetAttribute(frame, k, v) (optional).
function W.install(w)
	world = w
	CreateFrame = W.CreateFrame
end

return W
