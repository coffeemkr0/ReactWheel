-- Editor: the data and pure helpers behind the slot editor. The editor itself is part of the settings
-- window (Config.lua, Wheels tab, right pane).
ReactWheel = ReactWheel or {}
local RW = ReactWheel

RW.EMOTES = { "", "WAVE", "CHEER", "CLAP", "LAUGH", "THANK", "NOD", "NO", "YES", "LOVE", "KISS", "HUG", "BOW",
	"SALUTE", "DANCE", "FLEX", "CRY", "CONFUSED", "SORRY", "CHARGE", "OOM", "HEALME", "HELLO", "BYE", "WELCOME",
	"CONGRATULATE", "ROAR", "SHRUG", "POINT", "SMILE", "GRIN", "SIGH", "SLEEP", "VICTORY", "APPLAUD", "BEG",
	"BLUSH", "CHICKEN", "LISTEN", "RUDE", "SHY", "SURPRISED", "WINK", "TIRED", "TALK", "SALUTE" }

RW.EMOTE_WHEN = {
	{ nil, "Default (only where seen)" }, { "public", "Say / party / raid" }, { "always", "Always" }, { "never", "Never" },
}
RW.DESTS = {
	{ nil, "Wheel default" }, { "AUTO", "Smart reply" }, { "SAY", "Say" }, { "PARTY", "Party" },
	{ "RAID", "Raid" }, { "GUILD", "Guild" }, { "WHISPER_TARGET", "Whisper my target" },
}
RW.COLORS = {
	{ nil, "White" }, { "green", "Green" }, { "red", "Red" }, { "pink", "Pink" }, { "blue", "Blue" }, { "gold", "Gold" },
}
RW.COLOR_RGB = {
	green = { 0.3, 1, 0.3 }, red = { 1, 0.3, 0.3 }, pink = { 1, 0.4, 0.5 }, blue = { 0.4, 0.7, 1 }, gold = { 1, 0.82, 0.2 },
}

function RW.ColorName(rgb)
	if not rgb then return nil end
	for name, c in pairs(RW.COLOR_RGB) do
		if math.abs(c[1] - rgb[1]) < 0.01 and math.abs(c[2] - rgb[2]) < 0.01 and math.abs(c[3] - rgb[3]) < 0.01 then return name end
	end
	return nil
end

local function Trim(s) return (string.gsub(s or "", "^%s*(.-)%s*$", "%1")) end

-- Turn the editor's field values into a slot table (pure; unit tested).
-- f = { label, text, emote, emoteWhen, command, dest, icon, color, opensWheel }
function RW.SlotFromFields(f, old)
	local s = {}
	local function put(k, v) if v ~= nil and v ~= "" then s[k] = v end end
	put("label", Trim(f.label))
	put("text", Trim(f.text))
	put("emote", string.upper(Trim(f.emote)))
	put("emoteWhen", f.emoteWhen)
	put("command", Trim(f.command))
	put("dest", f.dest)
	local icon = Trim(f.icon)
	if string.lower(icon) == "none" then icon = "" end
	put("icon", icon)
	if f.color and RW.COLOR_RGB[f.color] then s.color = { RW.COLOR_RGB[f.color][1], RW.COLOR_RGB[f.color][2], RW.COLOR_RGB[f.color][3] } end
	put("opensWheel", f.opensWheel)
	if string.len(s.text or "") > 250 then s.text = string.sub(s.text, 1, 250) end
	return s
end


-- Emoji icons (our own textures, Textures/Emoji): { file name, display name }
local EMOJI_DIR = "Interface\\AddOns\\ReactWheel\\Textures\\Emoji\\"
RW.EMOJI = {
	{ "Smile", "Smile" }, { "Grin", "Grin" }, { "Laugh", "Laughing" }, { "Wink", "Wink" }, { "Cool", "Cool" },
	{ "HeartEyes", "Heart eyes" }, { "Kiss", "Kiss" }, { "Blush", "Blush" }, { "Silly", "Silly" }, { "Meh", "Meh" },
	{ "Surprised", "Surprised" }, { "Oops", "Oops" }, { "Sleep", "Sleepy" }, { "Sad", "Sad" }, { "Cry", "Crying" }, { "Angry", "Angry" },
	{ "Heart", "Heart" }, { "BrokenHeart", "Broken heart" }, { "Star", "Star" }, { "Fire", "Fire" }, { "Check", "Yes" },
	{ "Cross", "No" }, { "Question", "Question" }, { "Exclamation", "Warning" }, { "Skull", "Skull" },
	{ "Nice", "Nice (100)" }, { "PartyPopper", "Party popper" }, { "Praise", "Praise hands" }, { "Wave", "Wave" }, { "Trophy", "Trophy" },
}
function RW.EmojiPath(file) return EMOJI_DIR .. file end
