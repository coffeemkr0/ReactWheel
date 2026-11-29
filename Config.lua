-- Config: the settings window. Wheels (wheel list | preview | slot editor), Look, Behaviour, Targeting,
-- Emotes, Share. Built on the UI toolkit (UI.lua): flat widgets placed by stacks, so nothing overlaps.
-- In combat the window opens view-only: browsing works, every change is refused until combat ends.
ReactWheel = ReactWheel or {}
local RW = ReactWheel
local UI = RW.UI

local WIN_W, WIN_H = 920, 590
local TAB_X, TAB_Y, TAB_W, TAB_H = 14, 76, 892, 500
local WHITE = "Interface\\Buttons\\WHITE8X8"
local TEX = "Interface\\AddOns\\ReactWheel\\Textures\\"
local FONT = "Fonts\\ARIALN.TTF"
local MAXROWS = 14 -- wheels shown in the list

local frame
local tabs, tabButtons = {}, {}
local selected -- id of the wheel shown in the Wheels tab
local sel = 1  -- selected slot
local pendingImport
local RefreshWheels, RefreshLookPreview, RefreshRules

local function S() return RW.P().settings end
local function OnChanged() if RW.RefreshWheel then RW.RefreshWheel() end end
local function Locked()
	if RW.InCombat() then RW.LockedMessage() return true end
	return false
end
local function Selected()
	local p = RW.P()
	if not (selected and p.wheels[selected]) then selected = p.order[1] end
	return p.wheels[selected], selected
end
local function SlotName(s)
	if not s then return "" end
	if s.label and s.label ~= "" then return s.label end
	return s.text or s.emote or ""
end
local IconPath = RW.IconPath

-- the picker's Emoji set
do
	local list, names = {}, {}
	for _, e in ipairs(RW.EMOJI) do
		local path = RW.EmojiPath(e[1])
		list[#list + 1] = path
		names[path] = e[2]
	end
	UI.AddIconSet("emoji", "Emoji", list, names)
end

---------------------------------------------------------------------------
-- Wheels tab: wheel list | preview | slot editor
---------------------------------------------------------------------------
local form = { emoteWhen = nil, dest = nil, color = nil, opensWheel = nil } -- the pending values of the slot editor's selectors
local opensOptions = { { nil, "(none)" } }                                    -- rebuilt for each wheel
local RING_R, RING_BTN, RING_TOP = 100, 44, 170
local ringButtons = {}

local function LoadForm()
	local def, id = Selected()
	local slot = def.items[sel] or {}
	frame.slotTitle:SetText("Slot " .. sel .. (RW.IsEmpty(slot) and " (empty)" or (": " .. SlotName(slot))))
	frame.fLabel:SetText(slot.label or "")
	frame.fIcon:SetText(slot.icon or "")
	frame.fText:SetText(slot.text or "")
	frame.fEmote:SetText(slot.emote or "")
	frame.fCmd:SetText(slot.command or "")
	form.emoteWhen, form.dest, form.color, form.opensWheel = slot.emoteWhen, slot.dest, RW.ColorName(slot.color), slot.opensWheel
	-- "opens another wheel" lists the other wheels
	for k = #opensOptions, 2, -1 do opensOptions[k] = nil end
	local p = RW.P()
	for _, wid in ipairs(p.order) do
		if wid ~= id then opensOptions[#opensOptions + 1] = { wid, "Open: " .. p.wheels[wid].name } end
	end
	local icon = IconPath(slot.icon)
	if icon then frame.iconPreview:SetTexture(icon); frame.iconPreview:Show() else frame.iconPreview:Hide() end
end

local function CollectFields()
	return {
		label = frame.fLabel:GetText(), text = frame.fText:GetText(), emote = frame.fEmote:GetText(),
		emoteWhen = form.emoteWhen, command = frame.fCmd:GetText(), dest = form.dest,
		icon = frame.fIcon:GetText(), color = form.color, opensWheel = form.opensWheel,
	}
end

RefreshWheels = function()
	local p = RW.P()
	local def, id = Selected()
	if sel > def.slots then sel = def.slots end
	-- the list; the sections below it follow the number of wheels (the list has room for MAXROWS)
	for i, row in ipairs(frame.wheelRows) do
		local wid = p.order[i]
		if wid then
			row:SetText(i .. "   " .. p.wheels[wid].name)
			row:SetSelected(wid == id)
			row:Show()
		else
			row:Hide()
		end
	end
	frame.leftStack:ShiftFrom("below", -(MAXROWS - math.min(#p.order, MAXROWS)) * 22)
	frame.wheelName:SetText(def.name)
	frame.hubName:SetText(def.name)
	frame.hubSub:SetText("slot " .. sel .. " of " .. def.slots)
	-- the ring preview
	local n = def.slots
	local step = 2 * math.pi / n
	for i = 1, 12 do
		local b = ringButtons[i]
		if i <= n then
			local a = (i - 1) * step
			b:ClearAllPoints()
			b:SetPoint("CENTER", frame.ring, "CENTER", math.sin(a) * RING_R, math.cos(a) * RING_R)
			local slot = def.items[i] or {}
			local c = slot.color or { 1, 1, 1 }
			local path = IconPath(slot.icon)
			if RW.IsEmpty(slot) then
				b.icon:Hide()
				b.text:SetFont(FONT, 18)
				b.text:SetText("+")
				b.text:SetTextColor(0.45, 0.45, 0.5)
			elseif path then
				b.icon:SetTexture(path)
				b.icon:SetVertexColor(c[1], c[2], c[3])
				b.icon:Show()
				b.text:SetText("")
			else
				local label = SlotName(slot)
				local len = string.len(label)
				b.icon:Hide()
				b.text:SetFont(FONT, (len <= 3 and 16) or (len <= 6 and 12) or 10)
				b.text:SetText(string.sub(label, 1, 9))
				b.text:SetTextColor(c[1], c[2], c[3])
			end
			if i == sel then b.ring:SetVertexColor(UI.c.accent[1], UI.c.accent[2], UI.c.accent[3], 1)
			else b.ring:SetVertexColor(0.4, 0.45, 0.55, 1) end
			b:Show()
		else
			b:Hide()
		end
	end
	LoadForm()
	if RefreshRules then RefreshRules() end
	UI.Refresh()
	RefreshLookPreview()
end

local function SelectSlot(i)
	sel = i
	RefreshWheels()
end

local function BuildRing(t)
	frame.ring = CreateFrame("Frame", nil, t)
	frame.ring:SetWidth(10)
	frame.ring:SetHeight(10)
	frame.ring:SetPoint("TOPLEFT", t, "TOPLEFT", 151, -(RING_TOP + 145))
	frame.guide = t:CreateTexture(nil, "BACKGROUND")
	frame.guide:SetTexture(TEX .. "Circle")
	frame.guide:SetWidth(2 * RING_R + 12)
	frame.guide:SetHeight(2 * RING_R + 12)
	frame.guide:SetPoint("CENTER", frame.ring, "CENTER", 0, 0)
	frame.guide:SetVertexColor(0.15, 0.16, 0.22, 0.55)
	frame.hubName = UI.Text(t, "", 15, UI.c.gold, 120, "CENTER")
	frame.hubName:SetPoint("CENTER", frame.ring, "CENTER", 0, 8)
	frame.hubSub = UI.Text(t, "", 11, UI.c.muted, 120, "CENTER")
	frame.hubSub:SetPoint("CENTER", frame.ring, "CENTER", 0, -10)
	for i = 1, 12 do
		local b = CreateFrame("Button", nil, t)
		b:SetWidth(RING_BTN)
		b:SetHeight(RING_BTN)
		b:RegisterForClicks("LeftButtonUp")
		b.bg = b:CreateTexture(nil, "BACKGROUND")
		b.bg:SetAllPoints(b)
		b.bg:SetTexture(TEX .. "Circle")
		b.bg:SetVertexColor(0.07, 0.07, 0.11, 0.95)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetWidth(RING_BTN - 12)
		b.icon:SetHeight(RING_BTN - 12)
		b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
		b.ring = b:CreateTexture(nil, "BORDER")
		b.ring:SetAllPoints(b)
		b.ring:SetTexture(TEX .. "Ring")
		b.text = UI.Text(b, "", 14, { 1, 1, 1 }, RING_BTN - 4, "CENTER")
		b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
		b.hl = b:CreateTexture(nil, "HIGHLIGHT")
		b.hl:SetAllPoints(b)
		b.hl:SetTexture(TEX .. "Circle")
		b.hl:SetVertexColor(UI.c.accent[1], UI.c.accent[2], UI.c.accent[3], 0.30)
		b:SetScript("OnClick", function() SelectSlot(i) end)
		ringButtons[i] = b
	end
	frame.ringButtons = ringButtons
end

local function BuildWheelsTab(t)
	local C = UI.c
	local left = UI.Panel(t, 190, TAB_H)
	left:SetPoint("TOPLEFT", t, "TOPLEFT", 0, 0)
	local centre = UI.Panel(t, 312, TAB_H)
	centre:SetPoint("TOPLEFT", t, "TOPLEFT", 202, 0)
	local right = UI.Panel(t, 366, TAB_H)
	right:SetPoint("TOPLEFT", t, "TOPLEFT", 526, 0)

	-- left: the wheels
	local L = UI.Stack(left, "wheels-left", 10, 10, 170, 190, TAB_H)
	frame.leftStack = L
	L:Header("Wheels")
	L.gap = 2
	frame.wheelRows = {}
	for i = 1, MAXROWS do
		frame.wheelRows[i] = L:Button("", function()
			local p = RW.P()
			local id = p.order[i]
			if not id then return end
			selected, sel = id, 1 -- browsing is allowed in combat: it only changes what the window shows
			RefreshWheels()
		end, 20, "row")
	end
	L.gap = 8
	L:Mark("below")
	local del
	local row = L:Buttons({
		{ "New", function()
			if Locked() then return end
			selected, sel = RW.NewWheel(), 1
			RefreshWheels(); OnChanged()
		end, nil, "success" },
		{ "Copy", function()
			if Locked() then return end
			local _, id = Selected()
			selected, sel = RW.NewWheel(nil, id), 1
			RefreshWheels(); OnChanged()
		end },
		{ "Delete", function()
			if Locked() then return end
			if not del.armed then
				del.armed = true
				del:SetText("Sure?")
				RW.After(3, function() del.armed = false; del:SetText("Delete") end)
				return
			end
			del.armed = false
			del:SetText("Delete")
			local _, id = Selected()
			if RW.DeleteWheel(id) then selected, sel = nil, 1; RefreshWheels(); OnChanged()
			else RW.Print("You need at least one wheel.") end
		end, nil, "danger" },
	}, 24)
	del = row[3]
	del.armed = false
	L:Buttons({
		{ "Move up", function()
			if Locked() then return end
			local _, id = Selected()
			RW.MoveWheel(id, -1); RefreshWheels()
		end },
		{ "Move down", function()
			if Locked() then return end
			local _, id = Selected()
			RW.MoveWheel(id, 1); RefreshWheels()
		end },
	}, 24)
	L:Button("Open this wheel", function()
		if Locked() then return end
		local _, id = Selected()
		RW.OpenWheel(id)
	end, 26, "info")

	-- centre: this wheel and its preview
	local M = UI.Stack(centre, "wheels-centre", 10, 10, 292, 312, TAB_H)
	M:Header("This wheel")
	frame.wheelName = M:Edit("Name", function(txt)
		if Locked() then return end
		local def = Selected()
		if txt ~= "" and txt ~= def.name then def.name = txt; RefreshWheels(); OnChanged() end
	end, function() RefreshWheels() end)
	local cl, cr, cdone = M:Split(8)
	local destOpts = { { nil, "Smart reply" }, { "SAY", "Say" }, { "PARTY", "Party" }, { "RAID", "Raid" }, { "GUILD", "Guild" } }
	local autoOpts = { { nil, "Never" }, { "whisper", "After a whisper" }, { "party", "In a party / raid" }, { "solo", "When solo" } }
	cl:Cycle("Wheel sends to", destOpts,
		function() return (Selected()).dest end,
		function(v) if Locked() then return false end (Selected()).dest = v; OnChanged() end)
	cr:Cycle("Auto-opens", autoOpts,
		function() return (Selected()).auto end,
		function(v) if Locked() then return false end (Selected()).auto = v; OnChanged() end)
	cdone()
	M:Slider("Slots (4 to 12)", 4, 12, 1,
		function() return (Selected()).slots end,
		function(v)
			if Locked() then return false end
			local _, id = Selected()
			RW.SetSlotCount(id, v)
			RefreshWheels(); OnChanged()
		end)
	UI.Record("wheels-centre", "ring area", 10, RING_TOP, 292, 290, 312, TAB_H)
	BuildRing(centre)
	local hint = UI.Text(centre, "Click a slot to edit it in the panel on the right.", 11, C.muted, 292, "LEFT")
	hint:SetPoint("TOPLEFT", centre, "TOPLEFT", 10, -(RING_TOP + 296))
	UI.Record("wheels-centre", "preview hint", 10, RING_TOP + 296, 292, 14, 312, TAB_H)

	-- right: the slot
	local R = UI.Stack(right, "wheels-right", 10, 10, 346, 366, TAB_H)
	frame.slotTitle = R:Title("Slot 1")
	frame.fLabel = R:Edit("Label (on the wheel)")
	frame.fLabel:SetMaxLetters(30)
	R:Caption("Icon (name, number or path)")
	R:Cols(24, {
		{ name = "icon box", build = function(parent, w)
			frame.fIcon = UI.Edit(parent, w, 24)
			frame.fIcon:SetTextInsets(6, 28, 0, 0)
			return frame.fIcon
		end },
		{ name = "icon picker", w = 64, build = function(parent, w)
			return UI.Button(parent, "Pick...", w, 24, function()
				if Locked() then return end
				UI.OpenIconPicker(function(v) frame.fIcon:SetText(tostring(v)) end)
			end)
		end },
	})
	frame.iconPreview = frame.fIcon:CreateTexture(nil, "ARTWORK")
	frame.iconPreview:SetWidth(18)
	frame.iconPreview:SetHeight(18)
	frame.iconPreview:SetPoint("RIGHT", frame.fIcon, "RIGHT", -4, 0)
	frame.iconPreview:Hide()
	frame.fIcon:SetScript("OnTextChanged", function()
		local path = IconPath(string.gsub(frame.fIcon:GetText() or "", "^%s*(.-)%s*$", "%1"))
		if path and string.lower(tostring(path)) ~= "interface\\icons\\none" then frame.iconPreview:SetTexture(path); frame.iconPreview:Show()
		else frame.iconPreview:Hide() end
	end)
	frame.fText = R:Edit("Chat text   (%t your target, %p you, %z your zone)")
	frame.fText:SetMaxLetters(250)
	R:Caption("Emote")
	local emRow = R:Cols(24, {
		{ name = "emote", build = function(parent, w)
			frame.fEmote = UI.Edit(parent, w, 24)
			frame.fEmote:SetMaxLetters(30)
			return frame.fEmote
		end },
		{ name = "emote picker", w = 36, build = function(parent, w)
			return UI.Button(parent, "...", w, 24, function(_, mb)
				if Locked() then return end
				local cur = string.upper(string.gsub(frame.fEmote:GetText() or "", "^%s*(.-)%s*$", "%1"))
				local n, at = #RW.EMOTES, 1
				for i, e in ipairs(RW.EMOTES) do if e == cur then at = i end end
				at = (mb == "RightButton") and ((at - 2) % n) + 1 or (at % n) + 1
				frame.fEmote:SetText(RW.EMOTES[at])
			end)
		end },
	})
	local c1, c2, cdn = R:Split(8)
	c1:Cycle("Play emote when", RW.EMOTE_WHEN, function() return form.emoteWhen end, function(v) form.emoteWhen = v end)
	c2:Cycle("Colour", RW.COLORS, function() return form.color end, function(v) form.color = v end)
	cdn()
	local d1, d2, ddn = R:Split(8)
	d1:Cycle("Send to", RW.DESTS, function() return form.dest end, function(v) form.dest = v end)
	d2:Cycle("Opens another wheel", opensOptions, function() return form.opensWheel end, function(v) form.opensWheel = v end)
	ddn()
	frame.fCmd = R:Edit("Slash command (runs instead of sending text)")
	frame.fCmd:SetMaxLetters(250)
	R:Note("Click a selector to change it (right-click goes back). Icon: a game icon name such as INV_Misc_Note_01, or leave it empty to show the label.", 11)
	local sb = R:Buttons({
		{ "Save slot", function()
			if Locked() then return end
			local def = Selected()
			def.items[sel] = RW.SlotFromFields(CollectFields())
			frame.status:SetText("|cff60ff60Saved.|r")
			RefreshWheels(); OnChanged()
		end, nil, "primary" },
		{ "Test", function()
			if Locked() then return end
			local s = RW.SlotFromFields(CollectFields())
			local st = S()
			local cand
			if RW.NeedsDest(s) then cand = RW.Targeting.Decide(RW.Targeting.Env(), RW.Targeting.ctx, st) end
			RW.Execute(s, cand, st)
		end, nil, "info" },
		{ "Clear slot", function()
			if Locked() then return end
			local def = Selected()
			def.items[sel] = {}
			frame.status:SetText("")
			RefreshWheels(); OnChanged()
		end, nil, "danger" },
	}, 26)
	frame.saveBtn, frame.testBtn, frame.clearBtn = sb[1], sb[2], sb[3]
	frame.status = R:Note("Saved.", 11)
	frame.status:SetText("")
end

-- Open the settings window on a given slot (the wheel's right-click menu uses this). Works in combat too,
-- as a view-only window.
function RW.OpenSlotEditor(wheelId, idx)
	local p = RW.P()
	if not p.wheels[wheelId] then return end
	if not frame then RW.BuildConfig() end
	selected, sel = wheelId, idx
	RefreshWheels()
	RW.SelectConfigTab(1)
	RW.UpdateConfigCombat()
	frame:Show()
end

---------------------------------------------------------------------------
-- Look tab: sizes, with a live preview of the wheel
---------------------------------------------------------------------------
local PV_AREA = 390
local pv
RW.LookPreview = function() return pv end

-- A live, scaled copy of the wheel (Wheel.lua, Render) that follows the sliders; same formulas.
RefreshLookPreview = function()
	if not pv then return end
	local S = RW.P().settings
	local def = Selected()
	local btn, hs, fs, scale = S.buttonSize or 56, S.hubScale or 1, S.fontScale or 1, S.scale or 1
	local n = def.slots
	local hub = 48 * hs
	local minR = math.max(hub + btn / 2 + 8, btn * n / (2 * math.pi) + 4)
	local radius = math.max(S.radius or 105, minR)
	local diameter = (2 * (radius + btn / 2 + 4)) * scale
	local k = math.min(1, PV_AREA / diameter)
	local f = scale * k
	local function font(fsx, size) fsx:SetFont(FONT, math.max(6, size)) end

	pv.hub:SetWidth(hub * 2 * f)
	pv.hub:SetHeight(hub * 2 * f)
	font(pv.name, 12 * hs * f)
	pv.name:ClearAllPoints()
	pv.name:SetPoint("CENTER", pv.center, "CENTER", 0, 24 * hs * f)
	font(pv.dest, 11 * hs * f)
	pv.dest:SetWidth((hub * 2 - 8) * f)
	pv.dest:ClearAllPoints()
	pv.dest:SetPoint("CENTER", pv.center, "CENTER", 0, 6 * hs * f)
	font(pv.page, 10 * hs * f)
	pv.page:ClearAllPoints()
	pv.page:SetPoint("CENTER", pv.center, "CENTER", 0, -12 * hs * f)
	pv.name:SetText(def.name)
	pv.page:SetText("1/" .. #RW.P().order)
	for i, spec in ipairs({ { -30, -12 }, { 30, -12 }, { 0, -31 } }) do
		local a = pv.ctrl[i]
		a:SetWidth(20 * hs * f)
		a:SetHeight(18 * hs * f)
		a:ClearAllPoints()
		a:SetPoint("CENTER", pv.center, "CENTER", spec[1] * hs * f, spec[2] * hs * f)
		font(a.t, 14 * hs * f)
	end
	local step = 2 * math.pi / n
	for i = 1, 12 do
		local b = pv.slots[i]
		if i <= n then
			local a = (i - 1) * step
			b:SetWidth(btn * f)
			b:SetHeight(btn * f)
			b:ClearAllPoints()
			b:SetPoint("CENTER", pv.center, "CENTER", math.sin(a) * radius * f, math.cos(a) * radius * f)
			b.icon:SetWidth(math.max(2, (btn - 14) * f))
			b.icon:SetHeight(math.max(2, (btn - 14) * f))
			local slot = def.items[i] or {}
			local c = slot.color or { 1, 1, 1 }
			local path = IconPath(slot.icon)
			if RW.IsEmpty(slot) then
				b.icon:Hide()
				font(b.text, 20 * fs * f)
				b.text:SetText("+")
				b.text:SetTextColor(0.45, 0.45, 0.45)
			elseif path then
				b.icon:SetTexture(path)
				b.icon:SetVertexColor(c[1], c[2], c[3])
				b.icon:Show()
				b.text:SetText("")
			else
				local label = SlotName(slot)
				local len = string.len(label)
				b.icon:Hide()
				font(b.text, ((len <= 3 and 20) or (len <= 6 and 15) or 12) * fs * f)
				b.text:SetText(label)
				b.text:SetTextColor(c[1], c[2], c[3])
			end
			b:Show()
		else
			b:Hide()
		end
	end
	pv.state = { radius = radius, diameter = diameter, k = k, f = f, n = n }
	pv.note:SetText(k < 1 and string.format("Shown at %d%% of its real size to fit.", math.floor(k * 100 + 0.5))
		or "Shown at its real size.")
end

local function BuildLookPreview(t, x, y, w, h)
	local C = UI.c
	local panel = UI.Panel(t, w, h)
	panel:SetPoint("TOPLEFT", t, "TOPLEFT", x, -y)
	UI.Record("look", "wheel preview", x, y, w, h, TAB_W, TAB_H)
	local P = UI.Stack(panel, "look-preview", 10, 10, w - 20, w, h)
	P:Header("Preview")
	pv = { slots = {}, ctrl = {} }
	pv.center = CreateFrame("Frame", nil, panel)
	pv.center:SetWidth(1)
	pv.center:SetHeight(1)
	pv.center:SetPoint("TOPLEFT", panel, "TOPLEFT", w / 2, -(34 + PV_AREA / 2))
	pv.hub = pv.center:CreateTexture(nil, "BACKGROUND")
	pv.hub:SetTexture(TEX .. "Circle")
	pv.hub:SetVertexColor(0.04, 0.04, 0.08, 0.95)
	pv.hub:SetPoint("CENTER", pv.center, "CENTER", 0, 0)
	-- the hub's text lives on the same frame as the disc so it draws above it
	pv.name = UI.Text(pv.center, "", 12, C.gold, nil, "CENTER")
	pv.dest = UI.Text(pv.center, "-> Smart reply", 11, { 0.38, 1, 0.38 }, nil, "CENTER")
	pv.page = UI.Text(pv.center, "", 10, C.muted, nil, "CENTER")
	for i, glyph in ipairs({ "<", ">", "x" }) do
		local a = CreateFrame("Frame", nil, panel)
		a.bg = a:CreateTexture(nil, "BACKGROUND")
		a.bg:SetAllPoints(a)
		a.bg:SetTexture(WHITE)
		a.bg:SetVertexColor(0.19, 0.21, 0.29, 1)
		a.t = UI.Text(a, glyph, 14, C.text, nil, "CENTER")
		a.t:SetPoint("CENTER", a, "CENTER", 0, 0)
		pv.ctrl[i] = a
	end
	for i = 1, 12 do
		local b = CreateFrame("Frame", nil, panel)
		b.bg = b:CreateTexture(nil, "BACKGROUND")
		b.bg:SetAllPoints(b)
		b.bg:SetTexture(TEX .. "Circle")
		b.bg:SetVertexColor(0.07, 0.07, 0.11, 0.92)
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
		b.ring = b:CreateTexture(nil, "OVERLAY")
		b.ring:SetAllPoints(b)
		b.ring:SetTexture(TEX .. "Ring")
		b.ring:SetVertexColor(0.4, 0.45, 0.55, 1)
		b.text = UI.Text(b, "", 14, { 1, 1, 1 }, nil, "CENTER")
		b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
		pv.slots[i] = b
	end
	pv.note = UI.Text(panel, "", 11, C.muted, w - 20, "LEFT")
	pv.note:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 10, 10)
	UI.Record("look-preview", "preview note", 10, h - 24, w - 20, 14, w, h)
	UI.Record("look-preview", "preview area", 25, 34, PV_AREA, PV_AREA, w, h)
end

local function BuildLookTab(t)
	local function size(field)
		return function(v)
			if Locked() then return false end
			S()[field] = v
			OnChanged()
			RefreshLookPreview()
		end
	end
	local A = UI.Stack(t, "look", 0, 0, 420, TAB_W, TAB_H)
	A:Header("Size")
	A:Slider("Button size", 40, 110, 1, function() return S().buttonSize end, size("buttonSize"))
	A:Slider("Text size", 0.7, 2.5, 0.1, function() return S().fontScale end, size("fontScale"), "%.1f")
	A:Slider("Centre controls size", 0.8, 2.5, 0.1, function() return S().hubScale end, size("hubScale"), "%.1f")
	A:Slider("Minimum ring radius", 70, 200, 1, function() return S().radius end, size("radius"))
	A:Slider("Whole wheel scale", 0.6, 2, 0.05, function() return S().scale end, size("scale"), "%.2f")
	local winSize = A:Slider("Settings window size", 0.8, 1.5, 0.05, function() return ReactWheelDB.uiScale or 1 end,
		function(v) ReactWheelDB.uiScale = v; if frame then frame:SetScale(v) end end, "%.2f")
	winSize.allowCombat = true -- only changes this window, so it stays adjustable in combat
	A:Note("Click a slider's bar to jump there, or use the - and + buttons to step. The ring grows by itself when the buttons need more room. The preview shows the wheel selected in the Wheels tab.", 11)
	BuildLookPreview(t, 452, 0, 440, TAB_H)
end

---------------------------------------------------------------------------
-- Behaviour tab
---------------------------------------------------------------------------
local function BuildBehaviourTab(t)
	local A = UI.Stack(t, "behaviour", 0, 0, 420, TAB_W, TAB_H)
	A:Header("Opening the wheel")
	A:Cycle("Opening", { { "toggle", "Press to open / close" }, { "hold", "Hold to show" } },
		function() return S().openMode end, function(v) if Locked() then return false end S().openMode = v end)
	A:Cycle("Appears", { { "cursor", "At the cursor" }, { "center", "At the screen centre" } },
		function() return S().openAt end, function(v) if Locked() then return false end S().openAt = v end)
	A:Space(6)
	A:Header("Behaviour")
	A:Check("Switch wheel when my situation changes",
		function() return S().autoWheel end, function(v) if Locked() then return false end S().autoWheel = v end)
	A:Check("Play sounds",
		function() return S().sounds end, function(v) if Locked() then return false end S().sounds = v end)
	A:Check("Show the minimap button",
		function() return not ReactWheelDB.minimap.hide end,
		function(v) ReactWheelDB.minimap.hide = not v; RW.UpdateMinimap() end)
	A:Slider("Pause between reactions (seconds)", 0, 3, 0.1,
		function() return S().minInterval end, function(v) if Locked() then return false end S().minInterval = v end, "%.1f")

	local B = UI.Stack(t, "behaviour", 452, 0, 420, TAB_W, TAB_H)
	B:Header("Profile")
	B:Cycle("Wheels are", { { "account", "Shared by all characters" }, { "char", "Just this character" } },
		function() return (ReactWheelCharDB and ReactWheelCharDB.useChar) and "char" or "account" end,
		function(v)
			if Locked() then return false end
			if v == "char" then
				if not ReactWheelCharDB.profile then ReactWheelCharDB.profile = RW.Copy(ReactWheelDB.profile) end
				ReactWheelCharDB.useChar = true
			else
				ReactWheelCharDB.useChar = false
			end
			selected, sel = nil, 1
			RefreshWheels()
			OnChanged()
		end)
	B:Button("Key bindings...", function() RW.OpenKeyBindings() end, 26)
	B:Space(8)
	B:Header("Reset")
	B:Button("Reset wheels to the defaults", function()
		if Locked() then return end
		RW.P().wheels, RW.P().order = RW.DefaultWheels()
		RW.P().current = RW.P().order[1]
		selected, sel = nil, 1
		RefreshWheels()
		OnChanged()
		RW.Print("Wheels reset to the defaults.")
	end, 26, "danger")
	local resetAll
	resetAll = B:Button("Reset everything", function()
		if Locked() then return end
		-- two clicks: the first arms the button, the second (within 5 s) does it
		if not resetAll.armed then
			resetAll.armed = true
			resetAll:SetText("Click again to confirm")
			RW.After(5, function() resetAll.armed = false; resetAll:SetText("Reset everything") end)
			return
		end
		resetAll.armed = false
		resetAll:SetText("Reset everything")
		RW.ResetAll()
		RW.UpdateMinimap()
		selected, sel = nil, 1
		RefreshWheels()
		OnChanged()
		RW.Print("Everything reset to defaults.")
	end, 26, "danger")
	resetAll.armed = false
	B:Note("The key to open the wheel is set under Esc > Key Bindings > AddOns > ReactWheel.", 11)
end

---------------------------------------------------------------------------
-- Targeting tab
---------------------------------------------------------------------------
local RULE_NAMES = {
	whisper = "A recent whisper", guild = "Recent guild chat", group = "Raid / party",
	say = "Recent /say nearby", target = "Whisper my target", fallback = "Otherwise: say",
}
local ruleChecks, ruleUp, ruleDown = {}, {}, {}

RefreshRules = function()
	local r = S().rules
	for i = 1, 6 do
		if r[i] then
			ruleChecks[i].label:SetText(i .. ". " .. (RULE_NAMES[r[i].id] or r[i].id))
			ruleChecks[i]:Show(); ruleUp[i]:Show(); ruleDown[i]:Show()
		else
			ruleChecks[i]:Hide(); ruleUp[i]:Hide(); ruleDown[i]:Hide()
		end
	end
end

local function LiveText()
	if not (frame and frame:IsShown() and frame.live) then return end
	local ok, d = pcall(function() return RW.Targeting.Decide(RW.Targeting.Env(), RW.Targeting.ctx, S()) end)
	if ok and d then
		frame.live:SetText("Right now a reaction would go to:\n|cff60ff60" .. d.label .. "|r (" .. d.reason .. ")" ..
			(d.confidence == "low" and "\n|cffffb030unsure - you would be asked|r" or ""))
	end
end

local function BuildTargetingTab(t)
	local function win(label, field)
		return label, 5, 120, 1, function() return S()[field] end, function(v) if Locked() then return false end S()[field] = v end
	end
	local A = UI.Stack(t, "targeting", 0, 0, 420, TAB_W, TAB_H)
	A:Header("Where reactions go (smart reply)")
	A:Slider(win("Whisper counts for (seconds)", "whisperWindow"))
	A:Slider(win("Guild chat counts for (seconds)", "guildWindow"))
	A:Slider(win("Group chat counts for (seconds)", "groupWindow"))
	A:Slider(win("/say counts for (seconds)", "sayWindow"))
	A:Check("Keep replying to the last whisperer",
		function() return S().stickWhisper end, function(v) if Locked() then return false end S().stickWhisper = v end)
	A:Cycle("When unsure", { { "low", "Ask me where" }, { "never", "Use the best guess" }, { "always", "Always ask" } },
		function() return S().askMode end, function(v) if Locked() then return false end S().askMode = v end)
	A:Cycle("/say sending", { { "auto", "Send, else the chat box" }, { "prefill", "Always the chat box" } },
		function() return S().sayMode end, function(v) if Locked() then return false end S().sayMode = v end)

	local B = UI.Stack(t, "targeting", 452, 0, 420, TAB_W, TAB_H)
	B:Header("Order of checks (first match wins)")
	for i = 1, 6 do
		local cols = B:Cols(26, {
			{ name = "rule " .. i, build = function(parent, w)
				return UI.Check(parent, "", function() local r = S().rules[i]; return r and r.on and true or false end,
					function(v) if Locked() then return false end S().rules[i].on = v end, w)
			end },
			{ name = "rule up " .. i, w = 30, build = function(parent, w)
				return UI.Button(parent, "^", w, 24, function()
					if Locked() then return end
					if RW.MoveRule(i, -1) then RefreshRules(); UI.Refresh() end
				end)
			end },
			{ name = "rule down " .. i, w = 30, build = function(parent, w)
				return UI.Button(parent, "v", w, 24, function()
					if Locked() then return end
					if RW.MoveRule(i, 1) then RefreshRules(); UI.Refresh() end
				end)
			end },
		})
		ruleChecks[i], ruleUp[i], ruleDown[i] = cols[1], cols[2], cols[3]
	end
	B:Space(4)
	frame.ignore = B:Edit("Ignore whispers from (names, separated by commas)", function(txt)
		if Locked() then return end
		local ig = {}
		for name in string.gmatch(txt or "", "[^,%s]+") do ig[name] = true end
		S().ignore = ig
	end, function() UI.Refresh() end)
	UI.OnRefresh(function()
		local names = {}
		for n in pairs(S().ignore or {}) do names[#names + 1] = n end
		table.sort(names)
		frame.ignore:SetText(table.concat(names, ", "))
	end)
	B:Space(4)
	frame.live = B:Note(string.rep("x", 150), 12, UI.c.text)
	frame.live:SetText("")
end

---------------------------------------------------------------------------
-- Emotes tab
---------------------------------------------------------------------------
local function BuildEmotesTab(t)
	local A = UI.Stack(t, "emotes", 0, 0, 520, TAB_W, TAB_H)
	A:Header("Emotes")
	A:Note("Each reaction can also play an emote. Emotes are only seen by people near you, so by default they play only for say, party and raid. A slot can override this in its own editor (Wheels tab).", 12)
	A:Check("Also play the emote when replying to a whisper",
		function() return S().emoteOnWhisper end, function(v) if Locked() then return false end S().emoteOnWhisper = v end)
	A:Check("Also play the emote when sending to guild chat",
		function() return S().emoteOnGuild end, function(v) if Locked() then return false end S().emoteOnGuild = v end)
end

---------------------------------------------------------------------------
-- Share tab (import / export)
---------------------------------------------------------------------------
local function BuildShareTab(t)
	local A = UI.Stack(t, "share", 0, 0, 870, TAB_W, TAB_H)
	A:Header("Share wheels")
	A:Note("Export gives you text to paste to a friend (or another character). To import, paste it into the box and press Import. Links between wheels are not shared.", 12)
	frame.shareBox = UI.Edit(t, 870, 26)
	frame.shareBox:SetMaxLetters(0)
	frame.shareBox:SetScript("OnTextChanged", function() pendingImport = nil end)
	frame.shareBox:ClearAllPoints()
	frame.shareBox:SetPoint("TOPLEFT", t, "TOPLEFT", 0, -A.cur)
	UI.Record("share", "share box", 0, A.cur, 870, 26, TAB_W, TAB_H)
	A.cur = A.cur + 34
	local function status(msg) frame.shareStatus:SetText(msg or "") end
	A:Buttons({
		{ "Export this wheel", function()
			local _, id = Selected()
			frame.shareBox:SetText(RW.ExportWheels({ id }))
			frame.shareBox:HighlightText()
			frame.shareBox:SetFocus()
			status("Selected wheel exported. Press Ctrl+C to copy it.")
		end, 180, "info" },
		{ "Export all wheels", function()
			frame.shareBox:SetText(RW.ExportWheels())
			frame.shareBox:HighlightText()
			frame.shareBox:SetFocus()
			status("All wheels exported. Press Ctrl+C to copy it.")
		end, 180, "info" },
		{ "Import", function()
			if Locked() then return end
			local text = frame.shareBox:GetText()
			local result, err = RW.PreviewImport(text)
			if not result then status("|cffff6060" .. err .. "|r") pendingImport = nil return end
			if #result.commands > 0 and pendingImport ~= text then
				-- slash commands run as if you typed them: make the player look first
				pendingImport = text
				status("|cffffb030This import contains slash commands that run when you click them:|r\n" ..
					table.concat(result.commands, "\n", 1, math.min(#result.commands, 6)) ..
					"\nPress Import again to accept.")
				return
			end
			local ids = RW.CommitImport(result)
			pendingImport = nil
			selected, sel = ids[1], 1
			RefreshWheels()
			OnChanged()
			status("|cff60ff60Imported " .. #ids .. " wheel(s).|r")
		end, 180, "primary" },
	}, 26)
	frame.shareStatus = A:Note(string.rep("x", 400), 12)
	frame.shareStatus:SetText("")
end

---------------------------------------------------------------------------
-- The window and its tabs
---------------------------------------------------------------------------
local function SelectTab(i)
	for k, t in ipairs(tabs) do
		if k == i then t:Show() else t:Hide() end
	end
	for k, b in ipairs(tabButtons) do b:SetSelected(k == i) end
end

local function Build()
	frame = CreateFrame("Frame", "ReactWheelConfig", UIParent)
	frame:SetWidth(WIN_W)
	frame:SetHeight(WIN_H)
	frame:SetFrameStrata("DIALOG")
	frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:SetClampedToScreen(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function() frame:StartMoving() end)
	frame:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
	frame:SetScale((ReactWheelDB and ReactWheelDB.uiScale) or 1)
	frame.bg = frame:CreateTexture(nil, "BACKGROUND")
	frame.bg:SetAllPoints(frame)
	frame.bg:SetTexture(WHITE)
	frame.bg:SetVertexColor(UI.c.bg[1], UI.c.bg[2], UI.c.bg[3], UI.c.bg[4])
	frame.border = RW.SquareBorder(frame, "BORDER", 1)
	frame.border:SetVertexColor(UI.c.line[1], UI.c.line[2], UI.c.line[3], 1)

	local title = UI.Text(frame, "ReactWheel", 18, UI.c.text, nil, "LEFT")
	title:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -11)
	UI.Record("window", "title", 16, 11, 130, 22, WIN_W, WIN_H)
	local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
	local ver = meta and meta("ReactWheel", "Version")
	local verText = UI.Text(frame, type(ver) == "string" and ("v" .. ver) or "", 11, UI.c.muted, nil, "LEFT")
	verText:SetPoint("LEFT", title, "RIGHT", 8, -2)
	UI.Record("window", "version", 16 + 130 + 8, 17, 60, 14, WIN_W, WIN_H)
	local close = UI.Button(frame, "x", 28, 24, function() frame:Hide() end, "danger")
	close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -12, -10)
	UI.Record("window", "close", WIN_W - 12 - 28, 10, 28, 24, WIN_W, WIN_H)
	frame:Hide()
	tinsert(UISpecialFrames, "ReactWheelConfig")

	local names = { "Wheels", "Look", "Behaviour", "Targeting", "Emotes", "Share" }
	local builders = { BuildWheelsTab, BuildLookTab, BuildBehaviourTab, BuildTargetingTab, BuildEmotesTab, BuildShareTab }
	for i, n in ipairs(names) do
		local b = UI.Tab(frame, n, 104, 28, function() SelectTab(i) end)
		b:SetPoint("TOPLEFT", frame, "TOPLEFT", 14 + (i - 1) * 108, -40)
		UI.Record("window", "tab " .. n, 14 + (i - 1) * 108, 40, 104, 28, WIN_W, WIN_H)
		tabButtons[i] = b
		local t = CreateFrame("Frame", nil, frame)
		t:SetPoint("TOPLEFT", frame, "TOPLEFT", TAB_X, -TAB_Y)
		t:SetWidth(TAB_W)
		t:SetHeight(TAB_H)
		tabs[i] = t
		builders[i](t)
	end
	UI.Record("window", "tab area", TAB_X, TAB_Y, TAB_W, TAB_H, WIN_W, WIN_H)

	-- view-only in combat: a banner in the header, and a light dim over the contents (it does not take
	-- the mouse, so wheels and slots can still be browsed)
	frame.banner = UI.Text(frame, "IN COMBAT: view only. Editing unlocks when combat ends.", 12, { 1, 0.78, 0.3 }, 430, "RIGHT")
	frame.banner:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -52, -17)
	frame.banner:Hide()
	UI.Record("window", "combat banner", WIN_W - 52 - 430, 17, 430, 14, WIN_W, WIN_H)
	frame.dim = CreateFrame("Frame", nil, frame)
	frame.dim:SetPoint("TOPLEFT", frame, "TOPLEFT", TAB_X, -TAB_Y)
	frame.dim:SetWidth(TAB_W)
	frame.dim:SetHeight(TAB_H)
	frame.dim:SetFrameLevel(frame:GetFrameLevel() + 60)
	frame.dim:EnableMouse(false)
	frame.dim.tex = frame.dim:CreateTexture(nil, "OVERLAY")
	frame.dim.tex:SetAllPoints(frame.dim)
	frame.dim.tex:SetTexture(WHITE)
	frame.dim.tex:SetVertexColor(0, 0, 0, 0.18)
	frame.dim:Hide()

	frame.elapsed = 0
	frame:SetScript("OnUpdate", function(_, dt)
		frame.elapsed = frame.elapsed + (dt or arg1 or 0)
		if frame.elapsed > 0.5 then frame.elapsed = 0; LiveText() end
	end)
end

-- The window opens in combat as a view-only window: a banner says so, the contents dim a little, and
-- every change is refused until combat ends (see readOnly in UI.lua).
function RW.UpdateConfigCombat(inCombat)
	if inCombat == nil then inCombat = RW.InCombat() end
	if inCombat then
		for _, e in ipairs(UI.edits) do -- take the cursor out of any text box
			e.blocked = true
			e:ClearFocus()
			e.blocked = false
		end
	end
	if frame then
		if inCombat then frame.banner:Show(); frame.dim:Show() else frame.banner:Hide(); frame.dim:Hide() end
		if frame:IsShown() then RefreshWheels() end
	end
end

local cf = CreateFrame("Frame")
cf:RegisterEvent("PLAYER_REGEN_DISABLED")
cf:RegisterEvent("PLAYER_REGEN_ENABLED")
cf:SetScript("OnEvent", function(_, event) RW.UpdateConfigCombat(event == "PLAYER_REGEN_DISABLED") end)

RW.BuildConfig = function() Build() end
RW.ConfigFrame = function() return frame end
RW.SelectConfigTab = function(i) SelectTab(i) end

function RW.ConfigShown() return frame and frame:IsShown() or false end

function RW.RefreshConfig()
	if frame and frame:IsShown() then RefreshWheels() end
end

function RW.HideConfig()
	if frame and frame:IsShown() then frame:Hide() end
end

function RW.ShowConfig()
	if not frame then Build() end
	if frame:IsShown() then frame:Hide() return end
	RW.UpdateConfigCombat()
	RefreshWheels()
	SelectTab(1)
	frame:Show()
	LiveText()
end

---------------------------------------------------------------------------
-- First-run welcome
---------------------------------------------------------------------------
local welcome
local function ShowWelcome()
	welcome = UI.Panel(UIParent, 380, 170, UI.c.bg)
	welcome:SetFrameStrata("DIALOG")
	welcome:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	local title = UI.Text(welcome, "Welcome to ReactWheel", 16, UI.c.text, 350, "LEFT")
	title:SetPoint("TOPLEFT", welcome, "TOPLEFT", 14, -14)
	local msg = UI.Text(welcome, "Pick a key to open the wheel, then left-click a reaction to send it. Right-click a reaction to change it.", 12, UI.c.muted, 350, "LEFT")
	msg:SetPoint("TOPLEFT", welcome, "TOPLEFT", 14, -44)
	local b1 = UI.Button(welcome, "Set key...", 112, 28, function() welcome:Hide(); RW.OpenKeyBindings() end, "primary")
	b1:SetPoint("BOTTOMLEFT", welcome, "BOTTOMLEFT", 14, 14)
	local b2 = UI.Button(welcome, "Settings", 112, 28, function() welcome:Hide(); RW.ShowConfig() end)
	b2:SetPoint("LEFT", b1, "RIGHT", 8, 0)
	local b3 = UI.Button(welcome, "Later", 112, 28, function() welcome:Hide() end)
	b3:SetPoint("LEFT", b2, "RIGHT", 8, 0)
	tinsert(UISpecialFrames, "ReactWheelWelcome")
end

local wf = CreateFrame("Frame")
wf:RegisterEvent("PLAYER_LOGIN")
wf:SetScript("OnEvent", function()
	if ReactWheelDB and RW.NeedsWelcome(GetBindingKey("REACTWHEEL_SHOW") ~= nil) then
		RW.Print("Welcome! Set a key under Key Bindings > ReactWheel (or /rw config).")
		ShowWelcome()
	end
end)
