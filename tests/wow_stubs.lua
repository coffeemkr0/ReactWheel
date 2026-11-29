-- Minimal WoW API stubs so the addon files can be loaded and exercised outside the game.
local printed = {}
_PRINTED = printed
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
SlashCmdList = {}
UISpecialFrames = {}
tinsert = table.insert
_NOW = 1000
function GetTime() return _NOW end
local me = "Tester"
function UnitName(u) if u == "player" then return me end if u == "target" then return _TARGET end end
function UnitExists(u) return u == "target" and _TARGET ~= nil end
function UnitIsPlayer() return true end
function UnitIsUnit() return false end
function InCombatLockdown() return _COMBAT or false end
function UnitAffectingCombat() return _COMBAT or false end
function GetCursorPosition() return 500, 400 end
function IsShiftKeyDown() return false end
function IsControlKeyDown() return false end
function GetZoneText() return "Elwynn" end
_SENT, _EMOTES = {}, {}
function SendChatMessage(t, ch, _, tgt) _SENT[#_SENT + 1] = { t, ch, tgt } end
function DoEmote(e) _EMOTES[#_EMOTES + 1] = e end

local proxy
local mt = {}
mt.__index = function(t, k)
	if k == "IsShown" or k == "IsVisible" then return function(self) return rawget(self, "_shown") or false end end
	if k == "Show" then return function(self) rawset(self, "_shown", true) end end
	if k == "Hide" then return function(self) rawset(self, "_shown", false) end end
	if k == "GetCenter" then return function() return 400, 300 end end
	if k == "GetEffectiveScale" then return function() return 1 end end
	if k == "GetWidth" or k == "GetHeight" then return function() return 100 end end
	if k == "GetLeft" then return function() return 0 end end
	if k == "GetFrameLevel" then return function() return 10 end end
	if k == "SetText" then return function(self, v) rawset(self, "_text", v) end end
	if k == "GetText" then return function(self) return rawget(self, "_text") or "" end end
	if k == "SetChecked" then return function(self, v) rawset(self, "_checked", v) end end
	if k == "GetChecked" then return function(self) return rawget(self, "_checked") end end
	if k == "SetValue" then return function(self, v)
		rawset(self, "_value", v)
		local f = rawget(self, "_OnValueChanged")
		if f then f(self, v) end
	end end
	if k == "GetValue" then return function(self) return rawget(self, "_value") or 0 end end
	if k == "SetTexture" then return function(self, tx) rawset(self, "_tex", tx) end end
	if k == "SetScale" then return function(self, sc) rawset(self, "_scale", sc) end end
	if k == "ClearFocus" then return function(self)
		local f = rawget(self, "_OnEditFocusLost")
		if f then f(self) end
	end end
	if k == "SetScript" then return function(self, name, fn) rawset(self, "_" .. name, fn) end end
	return function() return proxy() end
end
proxy = function() return setmetatable({}, mt) end
function CreateFrame() return proxy() end
UIParent = proxy()
GameTooltip = proxy()

_PREFILL = {}
function ChatFrame_OpenChat(m) _PREFILL[#_PREFILL + 1] = m end
function UnitGUID() return "Player-1" end
Minimap = proxy()

_BN = {}
function BNSendWhisper(id, text) _BN[#_BN + 1] = { id, text } end
