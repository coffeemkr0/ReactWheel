-- UI: a small flat-styled widget toolkit with automatic (stacked) layout, used by the settings window.
--
-- Controls are placed by a Stack that flows top to bottom, so they cannot overlap. Every placed control
-- records its rectangle in UI.rects; UI.CheckLayout() reports any control that overlaps another or
-- falls outside its container, and the test run calls it, so layout mistakes fail the tests.
ReactWheel = ReactWheel or {}
local RW = ReactWheel

local UI = {}
RW.UI = UI

local WHITE = "Interface\\Buttons\\WHITE8X8"
local FONT = "Fonts\\ARIALN.TTF"

-- A thin square border made of four edge textures. Behaves like one texture for SetVertexColor.
function RW.SquareBorder(parent, layer, thickness)
	local t = thickness or 2
	local e = {}
	local function edge(p1, p2, w, h)
		local tex = parent:CreateTexture(nil, layer or "BORDER")
		tex:SetTexture(WHITE)
		tex:SetPoint(p1, parent, p1, 0, 0)
		tex:SetPoint(p2, parent, p2, 0, 0)
		if w then tex:SetWidth(w) end
		if h then tex:SetHeight(h) end
		e[#e + 1] = tex
	end
	edge("TOPLEFT", "TOPRIGHT", nil, t)
	edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, t)
	edge("TOPLEFT", "BOTTOMLEFT", t, nil)
	edge("TOPRIGHT", "BOTTOMRIGHT", t, nil)
	local border = {}
	function border:SetVertexColor(r, g, b, a)
		for _, tex in ipairs(e) do tex:SetVertexColor(r, g, b, a or 1) end
	end
	function border:Show() for _, tex in ipairs(e) do tex:Show() end end
	function border:Hide() for _, tex in ipairs(e) do tex:Hide() end end
	return border
end

-- "Editing is locked during combat": said at most once every few seconds, so a view-only window
-- doesn't repeat it on every click.
local lastLockedMsg = 0
function RW.LockedMessage()
	local now = GetTime()
	if now - lastLockedMsg > 3 then
		lastLockedMsg = now
		RW.Print("In combat the settings window is view-only. Editing unlocks when combat ends.")
	end
end

UI.c = {
	bg = { 0.06, 0.06, 0.09, 0.98 },
	panel = { 0.10, 0.10, 0.14, 1 },
	field = { 0.03, 0.03, 0.06, 1 },
	line = { 0.26, 0.28, 0.35, 1 },
	text = { 0.92, 0.92, 0.95 },
	muted = { 0.70, 0.72, 0.78 },
	head = { 0.80, 0.82, 0.90 },
	accent = { 0.28, 0.56, 1 },
	gold = { 1, 0.82, 0.1 }, -- used sparingly: the wheel's name in the preview
	danger = { 1, 0.4, 0.4 },
	good = { 0.35, 1, 0.5 },
}
local C = UI.c

UI.loading = false   -- true while refreshers re-read values: widget callbacks stay quiet
UI.refreshers = {}   -- functions that re-read their value
UI.rects = {}        -- layout registry (for UI.CheckLayout)

UI.edits = {}        -- every text box, so combat can take the cursor out of them

-- In combat the settings window is view-only: Check, Cycle, Slider and Edit refuse changes (unless a
-- control sets allowCombat), so editing can't touch the layout while it is locked.
local function readOnly(widget)
	return RW.InCombat() and not widget.allowCombat
end

function UI.Refresh()
	local was = UI.loading
	UI.loading = true
	for _, r in ipairs(UI.refreshers) do r() end
	UI.loading = was
end

local function addRefresher(fn) UI.refreshers[#UI.refreshers + 1] = fn end
function UI.OnRefresh(fn) addRefresher(fn) end

function UI.Record(container, name, x, y, w, h, cw, ch)
	UI.rects[#UI.rects + 1] = { c = container, n = name, x = x, y = y, w = w, h = h, cw = cw, ch = ch }
end

-- Every control must lie inside its container and not overlap a sibling.
function UI.CheckLayout()
	local problems, byContainer = {}, {}
	for _, r in ipairs(UI.rects) do
		byContainer[r.c] = byContainer[r.c] or {}
		table.insert(byContainer[r.c], r)
	end
	for c, list in pairs(byContainer) do
		for i, a in ipairs(list) do
			if a.x < 0 or a.y < 0 or a.x + a.w > a.cw or a.y + a.h > a.ch then
				problems[#problems + 1] = c .. ": '" .. a.n .. "' is outside its container"
			end
			for j = i + 1, #list do
				local b = list[j]
				if a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h then
					problems[#problems + 1] = c .. ": '" .. a.n .. "' overlaps '" .. b.n .. "'"
				end
			end
		end
	end
	return problems
end

---------------------------------------------------------------------------
-- Basic widgets
---------------------------------------------------------------------------
function UI.Text(parent, text, size, color, w, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetFont(FONT, size or 12)
	local col = color or C.text
	fs:SetTextColor(col[1], col[2], col[3])
	fs:SetJustifyH(justify or "LEFT")
	if w then fs:SetWidth(w) end
	fs:SetText(text or "")
	return fs
end

function UI.Panel(parent, w, h, color)
	local f = CreateFrame("Frame", nil, parent)
	f:SetWidth(w)
	f:SetHeight(h)
	f.bg = f:CreateTexture(nil, "BACKGROUND")
	f.bg:SetAllPoints(f)
	f.bg:SetTexture(WHITE)
	local col = color or C.panel
	f.bg:SetVertexColor(col[1], col[2], col[3], col[4] or 1)
	f.border = RW.SquareBorder(f, "BORDER", 1)
	f.border:SetVertexColor(C.line[1], C.line[2], C.line[3], 1)
	return f
end

-- Button styles. A raised button has a lighter fill than the text boxes, a bevel (light top edge, dark
-- bottom edge), a hover glow and a pressed look, so it reads as clickable. Colour says what it does:
--   default  steel     ordinary actions (Copy, Move, Swap, Export...)
--   primary  blue      the main action (Save slot, Import); also the selected tab / type / wheel
--   success  green     adds something (New)
--   danger   red       deletes or clears (Delete, Clear slot, Restore)
--   key      purple    key bindings (Set key)
--   info     teal      shortcuts to elsewhere (To action bar, Export)
--   warn     amber     resets (Reset position)
--   row      (list rows) a quiet row that turns blue when selected;  flat: a plain label, not clickable
UI.styles = {
	default = { fill = { 0.19, 0.21, 0.29 }, border = { 0.40, 0.44, 0.56 }, text = { 0.93, 0.94, 0.98 } },
	primary = { fill = { 0.18, 0.42, 0.84 }, border = { 0.42, 0.66, 1.00 }, text = { 1.00, 1.00, 1.00 } },
	success = { fill = { 0.12, 0.44, 0.26 }, border = { 0.32, 0.78, 0.50 }, text = { 0.92, 1.00, 0.95 } },
	danger = { fill = { 0.50, 0.14, 0.16 }, border = { 0.90, 0.40, 0.42 }, text = { 1.00, 0.90, 0.90 } },
	key = { fill = { 0.34, 0.22, 0.60 }, border = { 0.64, 0.50, 0.94 }, text = { 0.96, 0.93, 1.00 } },
	info = { fill = { 0.10, 0.40, 0.46 }, border = { 0.32, 0.74, 0.82 }, text = { 0.92, 0.99, 1.00 } },
	warn = { fill = { 0.50, 0.34, 0.08 }, border = { 0.94, 0.70, 0.28 }, text = { 1.00, 0.96, 0.84 } },
	row = { fill = { 0.13, 0.14, 0.20 }, border = { 0.13, 0.14, 0.20 }, text = { 0.90, 0.91, 0.96 } },
	flat = { fill = { 0.10, 0.10, 0.14 }, border = { 0.10, 0.10, 0.14 }, text = { 0.78, 0.80, 0.88 }, flat = true },
}
local SELECTED = { fill = { 0.18, 0.42, 0.84 }, border = { 0.42, 0.66, 1.00 }, text = { 1, 1, 1 } }

local function styleButton(b)
	local st = b.selected and SELECTED or UI.styles[b.style or "default"]
	b.bg:SetVertexColor(st.fill[1], st.fill[2], st.fill[3], st.flat and 0 or 1)
	b.border:SetVertexColor(st.border[1], st.border[2], st.border[3], st.flat and 0 or 1)
	b.label:SetTextColor(st.text[1], st.text[2], st.text[3])
	local bevel = not (st.flat or b.style == "row") or b.selected
	if b.selected and b.style == "row" then bevel = false end
	if bevel then b.bevelTop:Show(); b.bevelBot:Show() else b.bevelTop:Hide(); b.bevelBot:Hide() end
end

-- A flat button. SetText / GetText / SetSelected are provided; the click handler is the OnClick script
-- (left and right clicks are both delivered, the handler gets (self, mouseButton)).
function UI.Button(parent, text, w, h, onClick, style)
	local b = CreateFrame("Button", nil, parent)
	b:SetWidth(w)
	b:SetHeight(h or 24)
	if style and not UI.styles[style] then error("unknown button style '" .. tostring(style) .. "'") end
	b.selected = false
	b.style = style or false
	b.textValue = text or ""
	b.bg = b:CreateTexture(nil, "BACKGROUND")
	b.bg:SetAllPoints(b)
	b.bg:SetTexture(WHITE)
	b.border = RW.SquareBorder(b, "BORDER", 1)
	b.hl = b:CreateTexture(nil, "HIGHLIGHT")
	b.hl:SetAllPoints(b)
	b.hl:SetTexture(WHITE)
	b.hl:SetVertexColor(1, 1, 1, 0.14) -- hover: brighten whatever colour the button is
	-- bevel: a light line along the top and a dark one along the bottom make it look raised
	b.bevelTop = b:CreateTexture(nil, "ARTWORK")
	b.bevelTop:SetTexture(WHITE)
	b.bevelTop:SetHeight(1)
	b.bevelTop:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
	b.bevelTop:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -1)
	b.bevelTop:SetVertexColor(1, 1, 1, 0.20)
	b.bevelBot = b:CreateTexture(nil, "ARTWORK")
	b.bevelBot:SetTexture(WHITE)
	b.bevelBot:SetHeight(1)
	b.bevelBot:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
	b.bevelBot:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
	b.bevelBot:SetVertexColor(0, 0, 0, 0.40)
	-- pressed: darken while the mouse is down
	b.pressed = b:CreateTexture(nil, "OVERLAY")
	b.pressed:SetAllPoints(b)
	b.pressed:SetTexture(WHITE)
	b.pressed:SetVertexColor(0, 0, 0, 0.30)
	b.pressed:Hide()
	b:SetScript("OnMouseDown", function(self) if self.style ~= "flat" then self.pressed:Show() end end)
	b:SetScript("OnMouseUp", function(self) self.pressed:Hide() end)
	b:SetScript("OnLeave", function(self) self.pressed:Hide() end)
	b.label = UI.Text(b, text, 12, C.text, w - 8, "CENTER")
	b.label:SetPoint("CENTER", b, "CENTER", 0, 0)
	if b.label.SetWordWrap then b.label:SetWordWrap(false) end
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	function b:SetText(t) self.textValue = t or ""; self.label:SetText(t or "") end
	function b:GetText() return self.textValue end
	function b:SetSelected(on) self.selected = on and true or false; styleButton(self) end
	styleButton(b)
	if onClick then b:SetScript("OnClick", onClick) end
	return b
end

-- A tab: plain text with an accent underline when selected (same API as a button: SetSelected).
function UI.Tab(parent, text, w, h, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetWidth(w)
	b:SetHeight(h or 28)
	b.selected = false
	b.textValue = text or ""
	b.label = UI.Text(b, text, 13, C.muted, w, "CENTER")
	b.label:SetPoint("CENTER", b, "CENTER", 0, 1)
	b.under = b:CreateTexture(nil, "ARTWORK")
	b.under:SetTexture(WHITE)
	b.under:SetHeight(2)
	b.under:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
	b.under:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 0, 0)
	b.under:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
	b.under:Hide()
	b.hl = b:CreateTexture(nil, "HIGHLIGHT")
	b.hl:SetAllPoints(b)
	b.hl:SetTexture(WHITE)
	b.hl:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.10)
	b:RegisterForClicks("LeftButtonUp")
	function b:SetText(t) self.textValue = t or ""; self.label:SetText(t or "") end
	function b:GetText() return self.textValue end
	function b:SetSelected(on)
		self.selected = on and true or false
		if self.selected then self.under:Show(); self.label:SetTextColor(C.text[1], C.text[2], C.text[3])
		else self.under:Hide(); self.label:SetTextColor(C.muted[1], C.muted[2], C.muted[3]) end
	end
	if onClick then b:SetScript("OnClick", onClick) end
	return b
end

-- A checkbox with a label. set(value) may return false to refuse the change.
function UI.Check(parent, label, get, set, w)
	local c = CreateFrame("Button", nil, parent)
	c:SetWidth(w)
	c:SetHeight(22)
	c.checked = false
	c.allowCombat = false
	c.box = c:CreateTexture(nil, "BACKGROUND")
	c.box:SetWidth(16)
	c.box:SetHeight(16)
	c.box:SetPoint("LEFT", c, "LEFT", 0, 0)
	c.box:SetTexture(WHITE)
	c.box:SetVertexColor(C.field[1], C.field[2], C.field[3], 1)
	c.edge = CreateFrame("Frame", nil, c)
	c.edge:SetWidth(16)
	c.edge:SetHeight(16)
	c.edge:SetPoint("LEFT", c, "LEFT", 0, 0)
	c.border = RW.SquareBorder(c.edge, "BORDER", 1)
	c.border:SetVertexColor(C.line[1], C.line[2], C.line[3], 1)
	c.mark = c:CreateTexture(nil, "ARTWORK")
	c.mark:SetWidth(8)
	c.mark:SetHeight(8)
	c.mark:SetPoint("CENTER", c.box, "CENTER", 0, 0)
	c.mark:SetTexture(WHITE)
	c.mark:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
	c.mark:Hide()
	c.label = UI.Text(c, label, 12, C.text, w - 24, "LEFT")
	c.label:SetPoint("LEFT", c, "LEFT", 24, 0)
	if c.label.SetWordWrap then c.label:SetWordWrap(false) end
	c.hl = c:CreateTexture(nil, "HIGHLIGHT")
	c.hl:SetAllPoints(c)
	c.hl:SetTexture(WHITE)
	c.hl:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.12)
	function c:SetChecked(v)
		self.checked = v and true or false
		if self.checked then self.mark:Show() else self.mark:Hide() end
	end
	function c:GetChecked() return self.checked end
	c:SetScript("OnClick", function(self)
		if UI.loading then return end
		if readOnly(self) then RW.LockedMessage() return end
		local v = not self.checked
		if set(v) == false then return end -- refused (for example: in combat)
		self:SetChecked(v)
	end)
	addRefresher(function() c:SetChecked(get()) end)
	return c
end

-- A button that steps through options (left-click forward, right-click back).
-- options = { { value, "Label" }, ... }; set(value) may return false to refuse.
function UI.Cycle(parent, options, get, set, w)
	local function idx()
		local v = get()
		for i, o in ipairs(options) do if o[1] == v then return i end end
		return 1
	end
	local b = UI.Button(parent, "", w, 24, nil)
	b.allowCombat = false
	b:SetScript("OnClick", function(self, mouse)
		if UI.loading then return end
		if readOnly(self) then RW.LockedMessage() return end
		local n, i = #options, idx()
		i = (mouse == "RightButton") and ((i - 2) % n) + 1 or (i % n) + 1
		if set(options[i][1]) == false then return end
		self:SetText(options[i][2])
	end)
	b.refresh = function() b:SetText(options[idx()][2]) end
	addRefresher(b.refresh)
	return b
end

-- A text box that commits when you leave it (Enter, Tab or clicking elsewhere) and cancels on Escape.
-- onCommit(text) applies the change (omit it for boxes that are read by a Save button); onCancel() restores.
function UI.Edit(parent, w, h, onCommit, onCancel)
	local e = CreateFrame("EditBox", nil, parent)
	e:SetWidth(w)
	e:SetHeight(h or 24)
	e:SetAutoFocus(false)
	e:SetFont(FONT, 12, "")
	e:SetTextColor(C.text[1], C.text[2], C.text[3])
	e:SetTextInsets(6, 6, 0, 0)
	e.cancelled = false
	e.bg = e:CreateTexture(nil, "BACKGROUND")
	e.bg:SetAllPoints(e)
	e.bg:SetTexture(WHITE)
	e.bg:SetVertexColor(C.field[1], C.field[2], C.field[3], 1)
	e.border = RW.SquareBorder(e, "BORDER", 1)
	e.border:SetVertexColor(C.line[1], C.line[2], C.line[3], 1)
	e.blocked = false
	e.allowCombat = false
	UI.edits[#UI.edits + 1] = e
	e:SetScript("OnEditFocusGained", function()
		if readOnly(e) then -- view-only in combat: no typing
			e.blocked = true
			e:ClearFocus()
			e.blocked = false
			RW.LockedMessage()
			return
		end
		e.border:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
	end)
	e:SetScript("OnEscapePressed", function()
		e.cancelled = true
		e:ClearFocus()
	end)
	e:SetScript("OnEnterPressed", function() e:ClearFocus() end) -- leaving the box commits it
	e:SetScript("OnEditFocusLost", function()
		e.border:SetVertexColor(C.line[1], C.line[2], C.line[3], 1)
		if e.blocked then return end -- the cursor was taken away (combat): nothing to commit
		if e.cancelled then
			e.cancelled = false
			if onCancel then onCancel() end
			return
		end
		if onCommit then onCommit(e:GetText()) end
	end)
	return e
end

-- A horizontal slider. onText(value) is called whenever the value changes (to update a readout).
function UI.Slider(parent, min, max, step, get, set, onText, w)
	local s = CreateFrame("Slider", nil, parent)
	s:SetWidth(w)
	s:SetHeight(16)
	s:EnableMouse(true)
	s.allowCombat = false
	s:SetOrientation("HORIZONTAL")
	s:SetMinMaxValues(min, max)
	s:SetValueStep(step)
	if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
	s.track = s:CreateTexture(nil, "BACKGROUND")
	s.track:SetPoint("LEFT", s, "LEFT", 0, 0)
	s.track:SetPoint("RIGHT", s, "RIGHT", 0, 0)
	s.track:SetHeight(4)
	s.track:SetTexture(WHITE)
	s.track:SetVertexColor(C.line[1], C.line[2], C.line[3], 1)
	s:SetThumbTexture(WHITE)
	local thumb = s:GetThumbTexture()
	if thumb then
		thumb:SetWidth(10)
		thumb:SetHeight(16)
		thumb:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 1)
	end
	s:SetScript("OnValueChanged", function(_, v)
		if onText then onText(v) end
		if UI.loading then return end
		if readOnly(s) then -- put the slider back
			local was = UI.loading
			UI.loading = true
			s:SetValue(get())
			UI.loading = was
			RW.LockedMessage()
			return
		end
		if set(v) == false then s:SetValue(get()) end
	end)
	s.refresh = function() s:SetValue(get()); if onText then onText(get()) end end
	addRefresher(s.refresh)

	-- Click (or click and drag) anywhere on the track to put the value there, snapped to the step.
	s.dragging = false
	local function valueFromCursor()
		local cx = GetCursorPosition()
		cx = cx / s:GetEffectiveScale()
		local left, width = s:GetLeft(), s:GetWidth()
		local f = (cx - left) / width
		if f < 0 then f = 0 elseif f > 1 then f = 1 end
		local v = min + f * (max - min)
		v = math.floor((v - min) / step + 0.5) * step + min
		if v < min then v = min elseif v > max then v = max end
		return math.floor(v * 10000 + 0.5) / 10000
	end
	s:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		if readOnly(self) then RW.LockedMessage() return end
		self.dragging = true
		self:SetValue(valueFromCursor())
	end)
	s:SetScript("OnMouseUp", function(self) self.dragging = false end)
	s:SetScript("OnUpdate", function(self)
		if self.dragging then self:SetValue(valueFromCursor()) end
	end)
	-- one step up or down (the - and + buttons beside a slider use this)
	function s:Nudge(dir)
		if readOnly(self) then RW.LockedMessage() return end
		local v = get() + dir * step
		if v < min then v = min elseif v > max then v = max end
		self:SetValue(math.floor(v * 10000 + 0.5) / 10000)
	end
	return s
end

---------------------------------------------------------------------------
-- Stack: flows controls top to bottom inside a container and records their rectangles.
---------------------------------------------------------------------------
local Stack = {}
Stack.__index = Stack

-- name: container name for the layout check; (x, y): offset inside parent; w: stack width;
-- cw, ch: the container's size (for the bounds check)
function UI.Stack(parent, name, x, y, w, cw, ch)
	return setmetatable({ parent = parent, name = name, x = x, y = y, w = w, cw = cw, ch = ch, cur = 0, gap = 8,
		items = {}, marks = {} }, Stack)
end

local function track(self, widget, xoff, ypos)
	self.items[#self.items + 1] = { widget, xoff, ypos }
end

local function place(self, widget, label, xoff, w, h)
	widget:ClearAllPoints()
	widget:SetPoint("TOPLEFT", self.parent, "TOPLEFT", self.x + xoff, -(self.y + self.cur))
	UI.Record(self.name, label, self.x + xoff, self.y + self.cur, w, h, self.cw, self.ch)
	track(self, widget, xoff, self.y + self.cur)
end

-- Remember where we are, so everything placed after this point can be shifted later.
function Stack:Mark(name) self.marks[name] = #self.items + 1 end

-- Shift everything placed after Mark(name) by dy pixels (negative = up) from its original position.
-- The layout check records the original (tallest) layout, so a shift up can never create an overlap.
function Stack:ShiftFrom(name, dy)
	local first = self.marks[name]
	if not first then return end
	for i = first, #self.items do
		local it = self.items[i]
		it[1]:ClearAllPoints()
		it[1]:SetPoint("TOPLEFT", self.parent, "TOPLEFT", self.x + it[2], -(it[3] + dy))
	end
end

-- Lines a wrapped text of this length needs in w pixels at this font size (same estimate Note uses).
function UI.EstimateLines(text, size, w)
	local perLine = math.max(1, math.floor(w / ((size or 11) * 0.56)))
	return math.max(1, math.ceil(string.len(text) / perLine))
end

local function advance(self, h) self.cur = self.cur + h + self.gap end

function Stack:Space(h) self.cur = self.cur + h end

function Stack:Header(text)
	local fs = UI.Text(self.parent, string.upper(text), 11, C.head, self.w, "LEFT")
	if fs.SetWordWrap then fs:SetWordWrap(false) end -- one line, cut off rather than wrapped
	place(self, fs, "header " .. text, 0, self.w, 14)
	local line = self.parent:CreateTexture(nil, "ARTWORK")
	line:SetTexture(WHITE)
	line:SetVertexColor(C.line[1], C.line[2], C.line[3], 1)
	line:SetWidth(self.w)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", self.parent, "TOPLEFT", self.x, -(self.y + self.cur + 17))
	track(self, line, 0, self.y + self.cur + 17)
	advance(self, 18)
	return fs
end

-- A larger title for a section whose text changes (the selected slot).
function Stack:Title(text)
	local fs = UI.Text(self.parent, text, 14, C.text, self.w, "LEFT")
	if fs.SetWordWrap then fs:SetWordWrap(false) end
	place(self, fs, "title " .. text, 0, self.w, 18)
	advance(self, 18)
	return fs
end

-- Wrapped muted text. The height is estimated from the text length so the layout can reserve it.
function Stack:Note(text, size, color)
	size = size or 11
	local perLine = math.max(1, math.floor(self.w / (size * 0.56)))
	local lines = math.max(1, math.ceil(string.len(text) / perLine))
	local h = lines * (size + 3)
	local fs = UI.Text(self.parent, text, size, color or C.muted, self.w, "LEFT")
	if fs.SetWordWrap then fs:SetWordWrap(true) end
	place(self, fs, "note: " .. string.sub(text, 1, 24), 0, self.w, h)
	advance(self, h)
	return fs
end

-- A small caption above a control
function Stack:Caption(text)
	local fs = UI.Text(self.parent, text, 11, C.muted, self.w, "LEFT")
	place(self, fs, "caption " .. text, 0, self.w, 14)
	self.cur = self.cur + 15
	return fs
end

function Stack:Check(label, get, set)
	local c = UI.Check(self.parent, label, get, set, self.w)
	place(self, c, "check " .. label, 0, self.w, 22)
	advance(self, 22)
	return c
end

function Stack:Cycle(label, options, get, set)
	self:Caption(label)
	local b = UI.Cycle(self.parent, options, get, set, self.w)
	place(self, b, "cycle " .. label, 0, self.w, 24)
	advance(self, 24)
	return b
end

function Stack:Slider(label, min, max, step, get, set, fmt)
	local head = UI.Text(self.parent, label, 11, C.muted, self.w - 60, "LEFT")
	place(self, head, "slider label " .. label, 0, self.w - 60, 14)
	local val = UI.Text(self.parent, "", 11, C.text, 56, "RIGHT")
	val:ClearAllPoints()
	val:SetPoint("TOPLEFT", self.parent, "TOPLEFT", self.x + self.w - 56, -(self.y + self.cur))
	UI.Record(self.name, "slider value " .. label, self.x + self.w - 56, self.y + self.cur, 56, 14, self.cw, self.ch)
	track(self, val, self.w - 56, self.y + self.cur)
	self.cur = self.cur + 16
	-- [-] track [+]: click the track to jump, or the buttons to step
	local s = UI.Slider(self.parent, min, max, step, get, set, function(v) val:SetText(string.format(fmt or "%d", v)) end, self.w - 52)
	local minus = UI.Button(self.parent, "-", 22, 18, function() s:Nudge(-1) end)
	local plus = UI.Button(self.parent, "+", 22, 18, function() s:Nudge(1) end)
	place(self, minus, "slider minus " .. label, 0, 22, 18)
	place(self, s, "slider " .. label, 26, self.w - 52, 18)
	place(self, plus, "slider plus " .. label, self.w - 22, 22, 18)
	s.minus, s.plus = minus, plus
	advance(self, 18)
	return s
end

function Stack:Edit(label, onCommit, onCancel)
	if label then self:Caption(label) end
	local e = UI.Edit(self.parent, self.w, 24, onCommit, onCancel)
	place(self, e, "edit " .. tostring(label), 0, self.w, 24)
	advance(self, 24)
	return e
end

-- A row of buttons: specs = { { "Text", onClick, width? }, ... }; widths without a size share the rest.
function Stack:Buttons(specs, h)
	h = h or 26
	local gap, fixed, free = 4, 0, 0
	for _, sp in ipairs(specs) do if sp[3] then fixed = fixed + sp[3] else free = free + 1 end end
	local each = free > 0 and math.floor((self.w - gap * (#specs - 1) - fixed) / free) or 0
	local out, off = {}, 0
	for i, sp in ipairs(specs) do
		local bw = sp[3] or each
		local b = UI.Button(self.parent, sp[1], bw, h, sp[2], sp[4])
		place(self, b, "button " .. sp[1], off, bw, h)
		off = off + bw + gap
		out[i] = b
	end
	advance(self, h)
	return out
end

function Stack:Button(text, onClick, h, style)
	return self:Buttons({ { text, onClick, nil, style } }, h)[1]
end

function Stack:Height() return self.cur end

-- Two side-by-side stacks sharing one row. Returns left, right; call done() when both are filled and the
-- parent stack continues below the taller one.
function Stack:Split(gap)
	gap = gap or 8
	local half = math.floor((self.w - gap) / 2)
	local L = UI.Stack(self.parent, self.name, self.x, self.y + self.cur, half, self.cw, self.ch)
	local R = UI.Stack(self.parent, self.name, self.x + half + gap, self.y + self.cur, half, self.cw, self.ch)
	local outer = self
	local function done()
		local used = math.max(L.cur, R.cur)
		for _, side in ipairs({ L, R }) do -- the halves' items belong to the parent for later shifts
			for _, it in ipairs(side.items) do outer.items[#outer.items + 1] = it end
		end
		outer.cur = outer.cur + used
	end
	return L, R, done
end

-- A row of widgets built by the caller: specs = { { w = number|nil, name = "...", build = function(parent, w) return widget end }, ... }
-- Specs without w share the remaining width.
function Stack:Cols(h, specs)
	local gap, fixed, free = 4, 0, 0
	for _, sp in ipairs(specs) do if sp.w then fixed = fixed + sp.w else free = free + 1 end end
	local each = free > 0 and math.floor((self.w - gap * (#specs - 1) - fixed) / free) or 0
	local out, off = {}, 0
	for i, sp in ipairs(specs) do
		local w = sp.w or each
		local widget = sp.build(self.parent, w)
		place(self, widget, sp.name or ("column " .. i), off, w, h)
		off = off + w + gap
		out[i] = widget
	end
	advance(self, h)
	return out
end

---------------------------------------------------------------------------
-- Icon picker: pages of the game's icons to click, with a search box.
-- UI.OpenIconPicker(onPick): onPick(value) gets an icon name (e.g. "INV_Misc_Note_01") or a file number,
-- whichever this game version lists.
---------------------------------------------------------------------------
local ICON_COLS, ICON_ROWS, ICON_SIZE, ICON_GAP = 9, 7, 40, 4
local ICON_PER_PAGE = ICON_COLS * ICON_ROWS
local iconSets -- { all = {...}, spells = {...}, items = {...} }, built on first use
UI.extraSets = {}  -- sets the addon supplies itself (emoji): { key, label, list, names }

-- Register a set of the addon's own icons for the picker. list = texture paths; names[path] = display name.
function UI.AddIconSet(key, label, list, names)
	UI.extraSets[#UI.extraSets + 1] = { key = key, label = label, list = list, names = names or {} }
end

local function collectIcons(...)
	local out, seen = {}, {}
	for _, name in ipairs({ ... }) do
		local fn = _G[name]
		if type(fn) == "function" then
			local t = {}
			pcall(fn, t) -- these functions fill the table you pass in
			for _, v in ipairs(t) do
				local key = tostring(v)
				if (type(v) == "string" or type(v) == "number") and not seen[key] then
					seen[key] = true
					out[#out + 1] = v
				end
			end
		end
	end
	return out
end

-- The icons the game can list: spells and abilities, items, or both (without repeats).
function UI.IconList(which)
	if not iconSets then
		local spells = collectIcons("GetMacroIcons", "GetLooseMacroIcons")
		local items = collectIcons("GetMacroItemIcons", "GetLooseMacroItemIcons")
		local all, seen = {}, {}
		for _, list in ipairs({ spells, items }) do
			for _, v in ipairs(list) do
				local key = tostring(v)
				if not seen[key] then seen[key] = true; all[#all + 1] = v end
			end
		end
		iconSets = { all = all, spells = spells, items = items }
	end
	for _, set in ipairs(UI.extraSets) do
		if set.key == which then return set.list end
	end
	return iconSets[which or "all"] or iconSets.all
end

-- What to call a listed icon: an addon icon's display name, else the name itself (or the file number).
function UI.IconName(v)
	for _, set in ipairs(UI.extraSets) do
		if set.names[v] then return set.names[v] end
	end
	if type(v) == "string" then return (string.match(v, "([^\\/]+)$")) or v end
	return tostring(v)
end

function UI.ResetIconCache() iconSets = nil end

-- A texture the game can draw for a listed icon.
function UI.IconTexture(v)
	if type(v) == "number" then return v end
	if string.find(v, "[\\/]") then return v end
	return "Interface\\Icons\\" .. v
end

-- The icons of one set that match the search text (names for names; digits for numbers).
function UI.FilterIcons(which, query)
	local list = UI.IconList(which)
	query = string.lower(string.gsub(query or "", "^%s*(.-)%s*$", "%1"))
	if query == "" then return list end
	local out = {}
	for _, v in ipairs(list) do
		if string.find(string.lower(UI.IconName(v)), query, 1, true) then out[#out + 1] = v end
	end
	return out
end

local picker
local function refreshPicker()
	local p = picker
	local list = UI.FilterIcons(p.set, p.query)
	p.list = list
	local pages = math.max(1, math.ceil(#list / ICON_PER_PAGE))
	if p.page > pages then p.page = pages end
	if p.page < 1 then p.page = 1 end
	for i, b in ipairs(p.cells) do
		local v = list[(p.page - 1) * ICON_PER_PAGE + i]
		b.value = v
		if v ~= nil then b.tex:SetTexture(UI.IconTexture(v)); b:Show() else b:Hide() end
	end
	p.pageText:SetText(#list == 0 and "No icons" or string.format("Page %d of %d   (%d icons)", p.page, pages, #list))
	for key, btn in pairs(p.setButtons) do btn:SetSelected(key == p.set) end
end

function UI.IconPicker() return picker end

function UI.OpenIconPicker(onPick)
	if not picker then
		local W = 20 + ICON_COLS * (ICON_SIZE + ICON_GAP) - ICON_GAP
		local H = 10 + 20 + 8 + 24 + 8 + ICON_ROWS * (ICON_SIZE + ICON_GAP) - ICON_GAP + 8 + 24 + 10
		local f = CreateFrame("Frame", "ReactWheelIconPicker", UIParent)
		picker = f
		f:SetWidth(W)
		f:SetHeight(H)
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
		f:SetMovable(true)
		f:EnableMouse(true)
		f:SetClampedToScreen(true)
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", function() f:StartMoving() end)
		f:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
		f:EnableMouseWheel(true)
		f.bg = f:CreateTexture(nil, "BACKGROUND")
		f.bg:SetAllPoints(f)
		f.bg:SetTexture(WHITE)
		f.bg:SetVertexColor(C.bg[1], C.bg[2], C.bg[3], 1)
		f.border = RW.SquareBorder(f, "BORDER", 1)
		f.border:SetVertexColor(C.line[1], C.line[2], C.line[3], 1)
		f.page, f.set, f.query, f.list, f.cells, f.setButtons = 1, "all", "", {}, {}, {}
		f.onPick = false

		local title = UI.Text(f, "Pick an icon", 14, C.text, 250, "LEFT")
		title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -10)
		local close = UI.Button(f, "x", 24, 20, function() f:Hide() end, "danger")
		close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -8)

		local inner = W - 20
		local setW, gap = 58, 4
		local setSpecs = {}
		for _, set in ipairs(UI.extraSets) do setSpecs[#setSpecs + 1] = { set.key, set.label } end
		for _, spec in ipairs({ { "all", "All" }, { "spells", "Spells" }, { "items", "Items" } }) do setSpecs[#setSpecs + 1] = spec end
		local boxW = inner - #setSpecs * (setW + gap)
		f.firstSet = setSpecs[1][1]
		f.set = f.firstSet
		f.search = UI.Edit(f, boxW, 24)
		f.search:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -38)
		f.search:SetMaxLetters(40)
		f.search:SetScript("OnTextChanged", function()
			if UI.loading then return end
			f.query = f.search:GetText() or ""
			f.page = 1
			refreshPicker()
		end)
		for i, spec in ipairs(setSpecs) do
			local key = spec[1]
			local b = UI.Button(f, spec[2], setW, 24, function() f.set = key; f.page = 1; refreshPicker() end)
			b:SetPoint("TOPLEFT", f, "TOPLEFT", 10 + boxW + gap + (i - 1) * (setW + gap), -38)
			f.setButtons[key] = b
		end

		local top = 38 + 24 + 8
		for i = 1, ICON_PER_PAGE do
			local row, col = math.floor((i - 1) / ICON_COLS), (i - 1) % ICON_COLS
			local b = CreateFrame("Button", nil, f)
			b:SetWidth(ICON_SIZE)
			b:SetHeight(ICON_SIZE)
			b:SetPoint("TOPLEFT", f, "TOPLEFT", 10 + col * (ICON_SIZE + ICON_GAP), -(top + row * (ICON_SIZE + ICON_GAP)))
			b.value = false
			b.tex = b:CreateTexture(nil, "ARTWORK")
			b.tex:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
			b.tex:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -2, 2)
			b.hl = b:CreateTexture(nil, "HIGHLIGHT")
			b.hl:SetAllPoints(b)
			b.hl:SetTexture(WHITE)
			b.hl:SetVertexColor(C.accent[1], C.accent[2], C.accent[3], 0.35)
			b:SetScript("OnClick", function(self)
				if self.value == nil or self.value == false then return end
				local cb = f.onPick
				f:Hide()
				if cb then cb(self.value) end
			end)
			b:SetScript("OnEnter", function(self)
				if self.value == nil or self.value == false then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(UI.IconName(self.value), 1, 1, 1)
				GameTooltip:Show()
			end)
			b:SetScript("OnLeave", function() GameTooltip:Hide() end)
			f.cells[i] = b
		end
		local foot = top + ICON_ROWS * (ICON_SIZE + ICON_GAP) - ICON_GAP + 8
		local prev = UI.Button(f, "<", 40, 24, function() f.page = f.page - 1; refreshPicker() end)
		prev:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -foot)
		local nxt = UI.Button(f, ">", 40, 24, function() f.page = f.page + 1; refreshPicker() end)
		nxt:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -foot)
		f.pageText = UI.Text(f, "", 11, C.muted, inner - 100, "CENTER")
		f.pageText:SetPoint("TOP", f, "TOP", 0, -(foot + 6))
		f.prev, f.next = prev, nxt
		f:SetScript("OnMouseWheel", function(_, delta)
			f.page = f.page - (delta > 0 and 1 or -1)
			refreshPicker()
		end)
		tinsert(UISpecialFrames, "ReactWheelIconPicker")
		f:Hide()
	end
	picker.onPick = onPick or false
	picker.page, picker.query, picker.set = 1, "", picker.firstSet
	local was = UI.loading
	UI.loading = true
	picker.search:SetText("")
	UI.loading = was
	refreshPicker()
	picker:Show()
	if #UI.IconList("all") == 0 then
		RW.Print("This game version doesn't list its icons. Type an icon name or number instead.")
	end
end
