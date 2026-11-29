-- Run via tests/run_tests.py (Lua 5.1 through lupa). Run from the repo root.
dofile("tests/wow_stubs.lua")
for _, f in ipairs({ "Locales", "Core", "Defaults", "Targeting", "Actions", "Wheel", "Editor", "Share", "Minimap", "UI", "Config" }) do
	assert(loadfile(f .. ".lua"), f)()
end
local RW = ReactWheel
local Tg = RW.Targeting
local fails, total = 0, 0
local function eq(a, b, name)
	total = total + 1
	if a ~= b then fails = fails + 1; print("FAIL " .. name .. ": expected " .. tostring(b) .. " got " .. tostring(a)) end
end

local S = RW.Copy(RW.DEFAULT_SETTINGS); S.minInterval = 0 -- spam guard has its own test
local function env(o)
	local e = { now = 1000, inRaid = false, inParty = false, inGuild = false }
	for k, v in pairs(o or {}) do e[k] = v end
	return e
end
local function fresh() Tg.ctx = {} end

-- fresh whisper beats group chatter
fresh(); Tg.Observe("WHISPER", "Bob-Realm", 990, S); Tg.Observe("GROUP", nil, 995, S)
local d = Tg.Decide(env({ inParty = true }), Tg.ctx, S)
eq(d.dest, "WHISPER", "whisper wins"); eq(d.target, "Bob-Realm", "whisper target"); eq(d.confidence, "high", "whisper high")

-- stale whisper: group wins but low confidence
fresh(); Tg.Observe("WHISPER", "Bob", 960, S)
d = Tg.Decide(env({ inParty = true }), Tg.ctx, S)
eq(d.dest, "PARTY", "stale -> party"); eq(d.confidence, "low", "stale low")
eq(d.alternatives[2].dest, "WHISPER", "stale whisper listed as alternative")

-- very old whisper is not mentioned as ambiguity
fresh(); Tg.Observe("WHISPER", "Bob", 800, S)
d = Tg.Decide(env({ inParty = true }), Tg.ctx, S)
eq(d.confidence, "high", "old whisper ignored")

-- grouped, no chat -> group, high
fresh(); d = Tg.Decide(env({ inParty = true }), Tg.ctx, S)
eq(d.dest, "PARTY", "party"); eq(d.confidence, "high", "party high")
d = Tg.Decide(env({ inParty = true, inRaid = true }), Tg.ctx, S)
eq(d.dest, "RAID", "raid")

-- guild + group both recent: guild rule first, low confidence, picker alternatives
fresh(); Tg.Observe("GUILD", nil, 995, S); Tg.Observe("GROUP", nil, 996, S)
d = Tg.Decide(env({ inParty = true, inGuild = true }), Tg.ctx, S)
eq(d.dest, "GUILD", "guild first"); eq(d.confidence, "low", "guild+group low")
eq(#d.alternatives, 3, "alts guild/party/say")

-- guild only
fresh(); Tg.Observe("GUILD", nil, 995, S)
d = Tg.Decide(env({ inGuild = true }), Tg.ctx, S)
eq(d.dest, "GUILD", "guild only"); eq(d.confidence, "high", "guild only high")

-- solo, nothing: say fallback, low; solo with /say heard: say, high
fresh(); d = Tg.Decide(env(), Tg.ctx, S)
eq(d.dest, "SAY", "fallback say"); eq(d.confidence, "low", "fallback low")
Tg.Observe("SAY", nil, 995, S)
d = Tg.Decide(env(), Tg.ctx, S)
eq(d.confidence, "high", "say heard high")

-- rule reordering: group above whisper
fresh(); Tg.Observe("WHISPER", "Bob", 990, S)
local S2 = RW.Copy(S)
S2.rules = { { id = "group", on = true }, { id = "whisper", on = true }, { id = "fallback", on = true } }
d = Tg.Decide(env({ inParty = true }), Tg.ctx, S2)
eq(d.dest, "PARTY", "reordered rules")

-- ignore list, self filter and stick-to-whisper
fresh(); local S3 = RW.Copy(S); S3.ignore = { Spammer = true }
Tg.Observe("WHISPER", "Spammer-Realm", 995, S3)
eq(Tg.ctx.whisper, nil, "ignored whisper not recorded")
S3.stickWhisper = true
Tg.Observe("WHISPER", "Bob", 500, S3)
eq(Tg.Decide(env({ inParty = true }), Tg.ctx, S3).dest, "WHISPER", "stick overrides window")
Tg.OnSent("PARTY", S3)
eq(Tg.Decide(env({ inParty = true }), Tg.ctx, S3).dest, "PARTY", "stick released after other send")

-- Battle.net friend whispers are answered through BNSendWhisper
fresh(); Tg.Observe("WHISPER", "|Kg12|k", 990, S, 77, "Friend#1234")
d = Tg.Decide(env({ inParty = true }), Tg.ctx, S)
eq(d.dest, "WHISPER", "bn whisper wins"); eq(d.bnid, 77, "bn id carried"); eq(d.label, "Whisper Friend#1234", "bn label uses the friend's name")
_SENT, _BN = {}, {}
RW.Execute({ text = "hi" }, d, S)
eq(#_SENT, 0, "no normal whisper for a bn friend"); eq(_BN[1][1], 77, "sent to the bn account id"); eq(_BN[1][2], "hi", "bn text")
Tg.Observe("WHISPER", "Bob-Realm", 995, S)                      -- a later normal whisper replaces it
d = Tg.Decide(env({}), Tg.ctx, S); eq(d.bnid, nil, "latest whisper wins (normal)"); eq(d.target, "Bob-Realm", "normal whisper target")
Tg.Observe("WHISPER", "|Kg12|k", 996, S, 77, "Friend#1234")
eq(Tg.Decide(env({}), Tg.ctx, S).bnid, 77, "latest whisper wins (bn)")
fresh(); local SI = RW.Copy(S); SI.ignore = { ["Friend#1234"] = true }
Tg.Observe("WHISPER", "|Kg12|k", 990, SI, 77, "Friend#1234"); eq(Tg.ctx.whisper, nil, "ignored bn friend not recorded")
eq(RW.BNName(nil, "|Kg9|k"), "Battle.net friend", "placeholder name cleaned")
-- fixed destinations
local e = env({ inParty = true, inGuild = false, targetName = "Carl" })
eq(Tg.Fixed("PARTY", e).dest, "PARTY", "fixed party")
eq(Tg.Fixed("RAID", e), nil, "fixed raid unavailable")
eq(Tg.Fixed("GUILD", e), nil, "fixed guild unavailable")
eq(Tg.Fixed("WHISPER_TARGET", e).target, "Carl", "fixed whisper target")
eq(Tg.Fixed("SAY", e).dest, "SAY", "fixed say")

-- emote policy
local slot = { emote = "WAVE" }
eq(RW.ShouldEmote(slot, "SAY", S), true, "emote say")
eq(RW.ShouldEmote(slot, "WHISPER", S), false, "no emote whisper")
eq(RW.ShouldEmote(slot, "GUILD", S), false, "no emote guild")
S.emoteOnWhisper = true
eq(RW.ShouldEmote(slot, "WHISPER", S), true, "global whisper emote")
eq(RW.ShouldEmote({ emote = "X", emoteWhen = "never" }, "SAY", S), false, "never")
eq(RW.ShouldEmote({ emote = "X", emoteWhen = "always" }, "GUILD", S), true, "always")
eq(RW.ShouldEmote(slot, nil, S), true, "emote-only slot")
S.emoteOnWhisper = false

-- DB init + migration
ReactWheelDB = { ver = 3, reactions = { "x" }, upText = "OK" }
ReactWheelCharDB = nil
RW.InitDB()
eq(ReactWheelDB.ver, 7, "db version"); eq(ReactWheelDB.reactions, nil, "old reactions dropped")
eq(RW.P().wheels.quick.items[1].text, "OK", "upText carried over")
eq(#RW.P().order, 4, "four wheels"); eq(RW.P().wheels.quick.slots, 8, "slots")
eq(RW.P().wheels.quick.items[3].text, "\226\153\165", "heart text")
ReactWheelDB.ver = 6; ReactWheelDB.profile.settings.sayMode = "direct"; RW.InitDB()
eq(ReactWheelDB.profile.settings.sayMode, "auto", "migrated to auto")
ReactWheelDB.profile.wheels.quick.auto = nil; ReactWheelDB.autoDefaults = nil; RW.InitDB()
eq(ReactWheelDB.profile.wheels.quick.auto, "whisper", "auto hints backfilled")
eq(RW.P().wheels.social.items[1].text, "grats!", "default grats!"); eq(RW.P().wheels.social.items[6].text, "thanks!", "default thanks!"); eq(RW.P().wheels.social.items[6].emote, "THANK", "thanks emote")
ReactWheelDB.profile.wheels.social.items[1] = { label = "gz!", text = "gz!", emote = "CONGRATULATE" }
ReactWheelDB.profile.wheels.social.items[6] = { label = "o7", text = "o7", emote = "SALUTE" }
ReactWheelDB.profile.wheels.social.items[2] = { label = "hi", text = "yo" }
ReactWheelDB.socialRenamed = nil; RW.InitDB()
eq(RW.P().wheels.social.items[1].text, "grats!", "old gz! migrated"); eq(RW.P().wheels.social.items[6].label, "thanks!", "old o7 migrated"); eq(RW.P().wheels.social.items[2].text, "yo", "custom slot untouched")
ReactWheelDB.profile.wheels.social.items[1] = { label = "gz!", text = "my own gz" }
ReactWheelDB.socialRenamed = nil; RW.InitDB(); eq(RW.P().wheels.social.items[1].text, "my own gz", "customised slot kept")
eq(RW.P().wheels.social.items[7].text, "my bad", "default my bad"); eq(RW.P().wheels.social.items[7].emote, "APOLOGIZE", "apologize emote")
ReactWheelDB.profile.wheels.social.items[7] = { label = "welcome", text = "welcome!", emote = "WELCOME" }
ReactWheelDB.socialMyBad = nil; RW.InitDB()
eq(RW.P().wheels.social.items[7].label, "my bad", "old welcome migrated"); eq(RW.P().wheels.social.items[7].emote, "APOLOGIZE", "migrated emote")
ReactWheelDB.profile.wheels.social.items[7] = { label = "welcome", text = "welcome to my guild" }
ReactWheelDB.socialMyBad = nil; RW.InitDB(); eq(RW.P().wheels.social.items[7].text, "welcome to my guild", "customised slot 7 kept")
fresh()
RW.OnEvent(nil, "CHAT_MSG_BN_WHISPER", "hello", "|Kg9|k", nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 55)
eq(Tg.ctx.whisper and Tg.ctx.whisper.bnid, 55, "bn whisper event recorded with the account id")
fresh(); RW.OnEvent(nil, "CHAT_MSG_BN_WHISPER", "hello", "|Kg9|k"); eq(Tg.ctx.whisper, nil, "bn whisper without an id is ignored")
fresh()
-- profiles
ReactWheelCharDB.profile = RW.Copy(ReactWheelDB.profile); ReactWheelCharDB.useChar = true
ReactWheelCharDB.profile.current = "social"
eq(RW.P().current, "social", "character profile in use")
ReactWheelCharDB.useChar = false
eq(RW.P().current, "quick", "account profile in use")

-- actions
eq(RW.NeedsDest({ text = "hi" }), true, "text needs dest")
eq(RW.NeedsDest({ text = "", emote = "DANCE" }), false, "emote only")
eq(RW.IsEmpty({}), true, "empty slot"); eq(RW.IsEmpty({ label = "x", text = "y" }), false, "filled")
eq(RW.Expand("hi %t at %z"), "hi  at Elwynn", "token expand without target")
_TARGET = "Dora"; eq(RW.Expand("hi %t"), "hi Dora", "token expand target")
_SENT, _EMOTES = {}, {}
RW.Execute({ text = "gg", emote = "CLAP" }, { dest = "PARTY" }, S)
eq(#_SENT, 1, "sent"); eq(_SENT[1][2], "PARTY", "channel"); eq(_EMOTES[1], "CLAP", "emote played")
RW.Execute({ text = "ty", emote = "THANK" }, { dest = "WHISPER", target = "Bob" }, S)
eq(_SENT[2][3], "Bob", "whisper target"); eq(#_EMOTES, 1, "no emote on whisper")

-- /say: always try to send; if the game refuses, fall back to the chat box
S.sayMode = "auto"; _SENT, _PREFILL = {}, {}
RW.Execute({ text = "hi", emote = "WAVE" }, { dest = "SAY" }, S)
eq(#_SENT, 1, "say tried directly"); eq(#_PREFILL, 0, "no chat box when the send works")
-- popup suppression: frames are taken off the block events during the call and restored afterwards, even on error
local regs = {}
local function fakeFrame(name) return { name = name, UnregisterEvent = function(f, e) regs[name .. e] = false end, RegisterEvent = function(f, e) regs[name .. e] = true end } end
local ui, other = fakeFrame("ui"), fakeFrame("other")
GetFramesRegisteredForEvent = function(ev) if ev == "ADDON_ACTION_BLOCKED" then return ui, other end return ui end
regs.uiADDON_ACTION_BLOCKED, regs.uiADDON_ACTION_FORBIDDEN, regs.otherADDON_ACTION_BLOCKED = true, true, true
_TIMERS = {}; C_Timer = { After = function(_, fn) _TIMERS[#_TIMERS + 1] = fn end }
local function flush() local ts = _TIMERS; _TIMERS = {}; for _, f in ipairs(ts) do f() end end
local during
RW.QuietCall(function() during = { regs.uiADDON_ACTION_BLOCKED, regs.otherADDON_ACTION_BLOCKED, regs.uiADDON_ACTION_FORBIDDEN } end)
flush()
eq(during[1], false, "popup frame detached during call"); eq(during[2], false, "second frame detached"); eq(during[3], false, "forbidden event detached")
eq(regs.uiADDON_ACTION_BLOCKED, true, "popup frame restored"); eq(regs.otherADDON_ACTION_BLOCKED, true, "second frame restored"); eq(regs.uiADDON_ACTION_FORBIDDEN, true, "forbidden restored")
local ok = RW.QuietCall(function() error("boom") end); flush()
eq(ok, false, "error is contained"); eq(regs.uiADDON_ACTION_BLOCKED, true, "frames restored after an error")
-- delayed restore while a timer is pending
RW.QuietCall(function() end)
eq(regs.uiADDON_ACTION_BLOCKED, false, "popup stays off until the timer fires"); flush()
eq(regs.uiADDON_ACTION_BLOCKED, true, "popup back after the delay"); C_Timer = nil
GetFramesRegisteredForEvent = nil
-- game refuses the send: chat-box fallback
local function runTimers() local ts = _TIMERS; _TIMERS = {}; for _, f in ipairs(ts) do f() end end
_TIMERS = {}; C_Timer = { After = function(_, fn) _TIMERS[#_TIMERS + 1] = fn end }
local realSend = SendChatMessage
-- (a) the send works and the line shows up in chat: no fallback
_PREFILL = {}
SendChatMessage = function(text) RW.NoteSay(text) end
RW.Execute({ text = "yo" }, { dest = "SAY" }, S); runTimers()
eq(#_PREFILL, 0, "say that appeared in chat needs no fallback")
-- (b) the game raises the blocked event: immediate fallback, and no second fallback from the timer
_PREFILL = {}
SendChatMessage = function() RW.OnActionBlocked("ReactWheel", "SendChatMessage()") end
RW.Execute({ text = "yo" }, { dest = "SAY" }, S)
eq(_PREFILL[1], "/s yo", "refused say falls back to the chat box"); runTimers(); eq(#_PREFILL, 1, "timer does not double-fall back")
-- (c) silently refused (no event, no chat line): the timer falls back
_PREFILL = {}
SendChatMessage = function() end
RW.Execute({ text = "quiet" }, { dest = "SAY" }, S); eq(#_PREFILL, 0, "nothing yet"); runTimers()
eq(_PREFILL[1], "/s quiet", "silent refusal caught by the timer")
_PREFILL = {}
SendChatMessage = function() RW.OnActionBlocked("ReactWheel", "SendChatMessage()") end
RW.Execute({ text = "to party" }, { dest = "PARTY" }, S)
eq(_PREFILL[1], "/p to party", "refused party message falls back with the right prefix")
RW.OnActionBlocked("Other", "x"); eq(#_PREFILL, 1, "a block event with nothing pending is ignored")
SendChatMessage = realSend; C_Timer = nil; runTimers()
-- always-chat-box mode
S.sayMode = "prefill"; _SENT, _PREFILL = {}, {}
RW.Execute({ text = "pf" }, { dest = "SAY" }, S); eq(#_SENT, 0, "prefill mode does not send"); eq(_PREFILL[1], "/s pf", "prefill mode uses the chat box")
RW.Execute({ text = "ok" }, { dest = "PARTY" }, S); eq(#_SENT, 1, "prefill mode only affects /say")
S.sayMode = "auto"

-- slot editor field conversion
local sl = RW.SlotFromFields({ label = "  hi ", text = "yo %t", emote = "wave", emoteWhen = "always", command = "", dest = "PARTY",
	icon = "None", color = "green", opensWheel = nil })
eq(sl.label, "hi", "label trimmed"); eq(sl.text, "yo %t", "text"); eq(sl.emote, "WAVE", "emote upper")
eq(sl.emoteWhen, "always", "emoteWhen"); eq(sl.command, nil, "empty command dropped"); eq(sl.dest, "PARTY", "dest")
eq(sl.icon, nil, "icon none dropped"); eq(sl.color[2], 1, "colour"); eq(sl.opensWheel, nil, "opens none")
eq(string.len(RW.SlotFromFields({ text = string.rep("x", 400) }).text), 250, "text capped")
eq(RW.IsEmpty(RW.SlotFromFields({})), true, "all-empty fields give an empty slot")
RW.OpenSlotEditor("quick", 1)
RW.EditSlot("quick", 2)

-- wheel management
local nid = RW.NewWheel("Mine"); eq(RW.P().wheels[nid].name, "Mine", "new wheel"); eq(#RW.P().order, 5, "order grew")
local cid = RW.NewWheel(nil, "quick"); eq(RW.P().wheels[cid].items[1].text, RW.P().wheels.quick.items[1].text, "copied wheel")
RW.P().wheels.quick.items[8].opensWheel = nid
eq(RW.DeleteWheel(nid), true, "delete"); eq(RW.P().wheels.quick.items[8].opensWheel, nil, "sub-wheel link cleared")
eq(RW.MoveWheel(cid, -1), true, "move up"); eq(RW.P().order[#RW.P().order - 1], cid, "moved")
RW.SetSlotCount(cid, 12); eq(RW.P().wheels[cid].slots, 12, "12 slots"); eq(#RW.P().wheels[cid].items, 12, "items filled")
RW.SetSlotCount(cid, 99); eq(RW.P().wheels[cid].slots, 12, "slot cap"); RW.SetSlotCount(cid, 1); eq(RW.P().wheels[cid].slots, 4, "slot floor")
RW.DeleteWheel(cid)
local r1 = RW.P().settings.rules[1].id
eq(RW.MoveRule(1, 1), true, "rule down"); eq(RW.P().settings.rules[2].id, r1, "rule moved"); RW.MoveRule(2, -1)
eq(RW.MoveRule(1, -1), false, "rule can't move above top")
-- swap slots, reset everything
local sw = RW.P().wheels.quick
local first, second = sw.items[1], sw.items[2]
eq(RW.SwapSlots("quick", 1, 2), true, "swap"); eq(sw.items[1], second, "slot 1 now holds old slot 2"); eq(sw.items[2], first, "slot 2 now holds old slot 1")
eq(RW.SwapSlots("quick", 1, 1), false, "swap with itself"); eq(RW.SwapSlots("quick", 1, 99), false, "swap out of range")
RW.SwapSlots("quick", 1, 2)
RW.P().settings.buttonSize = 99; RW.NewWheel("junk"); ReactWheelDB.minimap.angle = 10
ReactWheelCharDB.profile = RW.Copy(ReactWheelDB.profile); ReactWheelCharDB.useChar = true
RW.ResetAll()
eq(RW.P().settings.buttonSize, 56, "settings reset"); eq(#RW.P().order, 4, "wheels reset"); eq(ReactWheelDB.minimap.angle, 215, "minimap reset")
eq(ReactWheelCharDB.profile, nil, "character profile removed"); eq(ReactWheelCharDB.useChar, false, "back to account profile")
SlashCmdList.REACTWHEEL("reset"); eq(RW.P().settings.buttonSize, 56, "plain /rw reset changes nothing")
SlashCmdList.REACTWHEEL("reset all")
-- right-click menu and swap flow
RW.OpenWheel(); local qw = RW.P().wheels.quick; local q1, q2 = qw.items[1], qw.items[2]
RW.Activate(1, "RightButton")                         -- opens the menu (no editor yet)
eq(RW.HideSlotMenu(), true, "right-click opened the menu"); eq(RW.HideSlotMenu(), false, "menu already closed")
RW.BeginSwap(1); RW.Activate(2, "LeftButton")
eq(qw.items[1], q2, "swap: slot 1 now has old slot 2"); eq(qw.items[2], q1, "swap: slot 2 now has old slot 1")
RW.SwapSlots("quick", 1, 2)
RW.BeginSwap(3); RW.Activate(3, "LeftButton"); RW.Activate(4, "LeftButton")      -- same slice cancels; swap is over, 4 is a normal click
eq(qw.items[3].text ~= nil, true, "same slice cancels the swap and nothing moved")
RW.BeginSwap(1); RW.Activate(2, "RightButton"); eq(qw.items[1], q1, "right-click cancels the swap")
RW.CancelSwap()
_COMBAT = true; RW.BeginSwap(1); RW.Activate(1, "RightButton"); _COMBAT = false
eq(RW.HideSlotMenu(), false, "no menu in combat"); RW.Activate(2, "LeftButton")  -- swap was refused, so this is just a send
RW.CloseWheel()
-- key bindings window: try the new Settings panel, then the old frame, then the Esc-menu button, then explain
local function nok() end
local opened
Settings = { KEYBINDINGS_CATEGORY_ID = 7, OpenToCategory = function(id) opened = "settings:" .. id end }
eq(RW.OpenKeyBindings(), "settings", "new settings panel used first"); eq(opened, "settings:7", "keybindings category requested")
Settings.OpenToCategory = function() error("nope") end
KeyBindingFrame = {}; ShowUIPanel = function(f) opened = "frame" end
eq(RW.OpenKeyBindings(), "frame", "falls back to the old key binding frame"); eq(opened, "frame", "old frame shown")
Settings = nil; KeyBindingFrame = nil; KeyBindingFrame_LoadUI = function() KeyBindingFrame = {} end
eq(RW.OpenKeyBindings(), "frame", "old frame is loaded on demand")
KeyBindingFrame = nil; KeyBindingFrame_LoadUI = nil
GameMenuButtonKeybindings = { Click = function() opened = "menu" end }
eq(RW.OpenKeyBindings(), "menu", "falls back to the game menu button"); eq(opened, "menu", "menu button clicked")
GameMenuButtonKeybindings = nil
local before = #_PRINTED
eq(RW.OpenKeyBindings(), nil, "nothing available"); eq(#_PRINTED, before + 1, "explains how to find key bindings")
-- context-aware wheel choice
Tg.ctx = {}; local pp = RW.P(); local SA = RW.Copy(pp.settings)
eq(Tg.PickWheel(env({}), Tg.ctx, SA, pp), "social", "solo -> solo wheel")
eq(Tg.PickWheel(env({ inParty = true }), Tg.ctx, SA, pp), "dungeon", "party -> party wheel")
eq(Tg.PickWheel(env({ inParty = true, inRaid = true }), Tg.ctx, SA, pp), "dungeon", "raid -> party wheel")
Tg.Observe("WHISPER", "Bob", 990, SA)
eq(Tg.PickWheel(env({ inParty = true }), Tg.ctx, SA, pp), "quick", "fresh whisper -> whisper wheel")
Tg.ctx = {}; Tg.Observe("WHISPER", "Bob", 500, SA)
eq(Tg.PickWheel(env({ inParty = true }), Tg.ctx, SA, pp), "dungeon", "old whisper ignored")
pp.wheels.social.auto = nil; eq(Tg.PickWheel(env({}), Tg.ctx, SA, pp), nil, "no matching wheel -> nil"); pp.wheels.social.auto = "solo"
-- situation keys and sticky auto-switching
eq(Tg.SituationKey(env({}), {}, SA), "solo", "key solo"); eq(Tg.SituationKey(env({ inParty = true }), {}, SA), "party", "key party")
eq(Tg.SituationKey(env({}), { whisper = { sender = "B", time = 990 } }, SA), "whisper", "key whisper")
RW.P().settings.autoWheel = true; RW.lastSituation = nil; RW.P().current = "quick"
RW.OpenWheel(); eq(RW.P().current, "social", "first open uses the wheel for the situation (solo)"); RW.CloseWheel()
RW.PageWheel(1); RW.CloseWheel()                                     -- player moves to another wheel themselves
local mine = RW.P().current
RW.OpenWheel(); eq(RW.P().current, mine, "same situation keeps the wheel the player chose"); RW.CloseWheel()
RW.OpenWheel(); eq(RW.P().current, mine, "...and again"); RW.CloseWheel()
Tg.Observe("WHISPER", "Bob", GetTime(), SA)                          -- situation changes: a whisper arrives
RW.OpenWheel(); eq(RW.P().current, "quick", "situation change switches once"); RW.CloseWheel()
RW.PageWheel(1); RW.CloseWheel(); mine = RW.P().current
RW.OpenWheel(); eq(RW.P().current, mine, "choice sticks after the switch"); RW.CloseWheel()
RW.OpenWheel("emotes"); eq(RW.P().current, "emotes", "explicit open ignores auto"); RW.CloseWheel()
RW.OpenWheel(); eq(RW.P().current, "emotes", "explicit choice is remembered"); RW.CloseWheel()
RW.P().current = "dungeon"; RW.PageWheel(1); eq(RW.P().current, "social", "paging from closed starts at the remembered wheel"); RW.CloseWheel()
RW.P().settings.autoWheel = false; RW.lastSituation = nil
RW.P().current = "dungeon"; RW.OpenWheel(); eq(RW.P().current, "dungeon", "auto off: just reopens the last wheel"); RW.CloseWheel()
RW.P().settings.autoWheel = false; RW.P().current = "quick"; Tg.ctx = {}
-- sounds
local played = 0; PlaySound = function() played = played + 1 end
RW.Sound("hover"); eq(played, 0, "no sound when off"); RW.P().settings.sounds = true; RW.Sound("hover"); eq(played, 1, "sound plays when on")
RW.P().settings.sounds = false; PlaySound = nil
-- settings window / minimap smoke
RW.ShowConfig(); RW.UpdateMinimap()
_COMBAT = true; RW.ShowConfig(); _COMBAT = false

-- spam guard
local SG = RW.Copy(S); SG.minInterval = 1; RW.lastExec = nil; _SENT = {}; _NOW = 2000
RW.Execute({ text = "a" }, { dest = "PARTY" }, SG); _NOW = 2000.5
eq(RW.Execute({ text = "b" }, { dest = "PARTY" }, SG), false, "second send inside the interval ignored")
_NOW = 2002; RW.Execute({ text = "c" }, { dest = "PARTY" }, SG)
eq(#_SENT, 2, "spam guard let two through"); RW.lastExec = nil

-- welcome
ReactWheelDB.welcomed = nil
eq(RW.NeedsWelcome(true), false, "no welcome when a key is bound"); eq(ReactWheelDB.welcomed, true, "flag set")
ReactWheelDB.welcomed = nil; eq(RW.NeedsWelcome(false), true, "welcome when unbound")
eq(RW.NeedsWelcome(false), false, "welcome only once")

-- share: round trip
local q = RW.P().wheels.quick
q.items[3].opensWheel = "social"
local str1 = RW.ExportWheels({ "quick" })
eq(string.sub(str1, 1, 4), "RW1:", "export prefix"); eq(string.find(str1, "%s"), nil, "export has no whitespace")
local pv = RW.PreviewImport(str1)
eq(#pv.wheels, 1, "one wheel previewed"); eq(pv.wheels[1].name, "Quick Chat", "name survives"); eq(pv.wheels[1].slots, 8, "slots survive")
eq(pv.wheels[1].items[1].text, q.items[1].text, "text survives (unicode)"); eq(pv.wheels[1].items[3].opensWheel, nil, "sub-wheel link stripped")
eq(pv.wheels[1].items[1].color[2], 1, "colour survives"); eq(pv.wheels[1].items[1].emote, "NOD", "emote survives")
local before = #RW.P().order
local ids = RW.CommitImport(pv); eq(#RW.P().order, before + 1, "import added a wheel"); eq(RW.P().wheels[ids[1]].items[2].emote, "NO", "imported slot content")
RW.DeleteWheel(ids[1]); q.items[3].opensWheel = nil
eq(#RW.PreviewImport(RW.ExportWheels()).wheels, #RW.P().order, "export all round trips")
-- share: hostile / malformed input
local function bad(s, why) local r = RW.PreviewImport(s); eq(r, nil, why) end
bad("", "empty"); bad("hello", "no prefix"); bad("RW1:", "empty payload"); bad("RW1:{", "unterminated"); bad("RW1:szz;", "bad hex")
bad("RW1:" .. string.rep("{", 50) .. string.rep("}", 50), "too deep"); bad(string.rep("x", 70000), "too long")
bad(RW.Serialize({ wheels = { { name = string.rep("A", 1000) } } }), "oversized string rejected"); bad("RW1:n1.0000;", "not a table"); bad(RW.Serialize({ v = 1 }), "no wheels")
local evil = RW.Serialize({ wheels = { { name = "x\ncontrol", slots = 99999, dest = "CHANNEL", items = {
	{ text = string.rep("A", 300), command = "no slash", icon = "Interface\\..\\x", emote = "BAD EMOTE!", emoteWhen = "sometimes",
	  color = { 9, -4, "z" }, opensWheel = "quick", __index = "x" },
	{ command = "/dance", icon = "INV_Misc_Note_01", color = { 2, 0.5, 0.25 } } } } } })
local ev = RW.PreviewImport(evil); local w1 = ev.wheels[1]
eq(w1.slots, 12, "slot count clamped"); eq(w1.dest, nil, "bad dest dropped"); eq(string.find(w1.name, "%c"), nil, "control chars stripped")
eq(string.len(w1.items[1].text), 250, "text capped"); eq(w1.items[1].command, nil, "non-slash command dropped")
eq(w1.items[1].icon, nil, "path traversal icon dropped"); eq(w1.items[1].emote, nil, "bad emote dropped")
eq(w1.items[1].emoteWhen, nil, "bad emoteWhen dropped"); eq(w1.items[1].color, nil, "bad colour dropped")
eq(w1.items[1].opensWheel, nil, "link dropped"); eq(w1.items[1].__index, nil, "unknown key dropped")
eq(w1.items[2].command, "/dance", "good command kept"); eq(w1.items[2].icon, "INV_Misc_Note_01", "icon name kept"); eq(w1.items[2].color[1], 1, "colour clamped")
eq(#ev.commands, 1, "commands listed for confirmation"); eq(#w1.items, 12, "items filled to slot count")

-- UI smoke test (stubbed frames): open, page, close, activate
RW.OpenWheel()
RW.PageWheel(1); eq(RW.P().current, "dungeon", "paged forward")
RW.PageWheel(-1); eq(RW.P().current, "quick", "paged back")
-- the mouse wheel stops at the first and last wheel; the arrows / keys still wrap
local order = RW.P().order
RW.PageWheel(-1, true); eq(RW.P().current, order[1], "mouse wheel up on the first wheel does nothing")
RW.PageWheel(1, true); eq(RW.P().current, order[2], "mouse wheel down moves on")
for _ = 1, #order + 2 do RW.PageWheel(1, true) end
eq(RW.P().current, order[#order], "mouse wheel stops at the last wheel")
RW.PageWheel(1, true); eq(RW.P().current, order[#order], "and does not wrap to the first")
RW.PageWheel(1); eq(RW.P().current, order[1], "the arrows still wrap round")
RW.PageWheel(-1); eq(RW.P().current, order[#order], "in both directions")
for _ = 1, #order - 1 do RW.PageWheel(-1, true) end
eq(RW.P().current, order[1], "back at the first wheel for the tests that follow")
Tg.ctx = {}; _SENT = {}
RW.Activate(4, "LeftButton", false, false)  -- LOL; solo, nothing heard -> low confidence, only 1-2 alts
RW.BindingUp(); RW.BindingDown(); RW.BindingDown()
_COMBAT = true; _PRINTED[#_PRINTED] = nil
RW.EditSlot("quick", 1)
eq(string.find(_PRINTED[#_PRINTED] or "", "combat") ~= nil, true, "edit locked in combat")
_COMBAT = false
SlashCmdList.REACTWHEEL("wheel social"); eq(RW.P().current, "social", "slash wheel")
SlashCmdList.REACTWHEEL("size font 2"); eq(RW.P().settings.fontScale, 2, "font scale set")
SlashCmdList.REACTWHEEL("size hub 9"); eq(RW.P().settings.hubScale, 2.5, "hub scale clamped")
SlashCmdList.REACTWHEEL("size buttons 80"); eq(RW.P().settings.buttonSize, 80, "button size")
RW.OpenWheel(); RW.PageWheel(1); RW.CloseWheel()
RW.OpenWheel(); RW.Activate(1, "LeftButton", false, false); RW.CloseWheel()
SlashCmdList.REACTWHEEL("size font 1"); SlashCmdList.REACTWHEEL("size hub 1"); SlashCmdList.REACTWHEEL("size buttons 56")
SlashCmdList.REACTWHEEL("debug"); SlashCmdList.REACTWHEEL("help")

-- secret chat values (combat / instances): never an error, and sensible behaviour
local SECRET = {}
local function secret() return setmetatable({}, SECRET) end
issecretvalue = function(v) return getmetatable(v) == SECRET end
RW.InitDB()
Tg.ctx = {}
eq(RW.BaseName(secret()), nil, "a secret name has no base name")
eq(pcall(RW.OnEvent, nil, "CHAT_MSG_PARTY", secret(), secret()), true, "party chat from a secret sender does not error")
eq(Tg.ctx.group ~= nil, true, "but it still counts as group chat")
eq(pcall(RW.OnEvent, nil, "CHAT_MSG_GUILD", secret(), secret()), true, "guild chat from a secret sender does not error")
eq(Tg.ctx.guild ~= nil, true, "and counts as guild chat")
eq(pcall(RW.OnEvent, nil, "CHAT_MSG_SAY", secret(), secret()), true, "say from a secret sender does not error")
eq(Tg.ctx.say ~= nil, true, "and counts as say")
Tg.ctx = {}
eq(pcall(RW.OnEvent, nil, "CHAT_MSG_WHISPER", secret(), secret()), true, "a whisper from a secret sender does not error")
eq(Tg.ctx.whisper, nil, "but is not tracked: there is nobody readable to reply to")
RW.sayWatch = { text = "hi", done = false }
eq(pcall(RW.NoteSay, secret()), true, "secret /say text does not error"); eq(RW.sayWatch.done, false, "and is ignored")
RW.sayWatch = nil
eq(pcall(RW.OnEvent, nil, "CHAT_MSG_BN_WHISPER", secret(), secret(), nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 55), true, "a Battle.net whisper with a secret name does not error")
eq(Tg.ctx.whisper ~= nil and Tg.ctx.whisper.bnid, 55, "it is tracked by account id")
eq(type(Tg.ctx.whisper.name), "string", "with a readable fallback name")
Tg.ctx = {}
eq(pcall(RW.OnEvent, nil, "CHAT_MSG_BN_WHISPER", secret(), secret(), nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, secret()), true, "a secret account id does not error")
eq(Tg.ctx.whisper, nil, "and is not tracked")
issecretvalue = nil

-- ===== settings window (UI toolkit) =====
RW.HideConfig()
RW.ShowConfig()
local cfg = RW.ConfigFrame()
local problems = RW.UI.CheckLayout()
for _, msg in ipairs(problems) do print("LAYOUT: " .. msg) end
eq(#problems, 0, "no control overlaps another or sticks out of its pane (" .. #RW.UI.rects .. " controls checked)")
eq(#RW.UI.rects > 80, true, "the layout registry covers the window")
local before = #RW.UI.rects
RW.UI.Record("selftest", "a", 10, 10, 50, 20, 200, 100)
RW.UI.Record("selftest", "b", 40, 20, 50, 20, 200, 100)
RW.UI.Record("selftest", "c", 190, 10, 30, 20, 200, 100)
local sawOverlap, sawOutside = false, false
for _, m in ipairs(RW.UI.CheckLayout()) do
	if string.find(m, "'a' overlaps 'b'", 1, true) then sawOverlap = true end
	if string.find(m, "'c' is outside", 1, true) then sawOutside = true end
end
eq(sawOverlap and sawOutside, true, "the layout check reports an overlap and a control outside its container")
for i = #RW.UI.rects, before + 1, -1 do table.remove(RW.UI.rects, i) end

-- button palette: readable text, unknown styles refused
local function lum(c)
	local function f(v) if v <= 0.03928 then return v / 12.92 end return ((v + 0.055) / 1.055) ^ 2.4 end
	return 0.2126 * f(c[1]) + 0.7152 * f(c[2]) + 0.0722 * f(c[3])
end
local function contrast(a, b) local la, lb = lum(a), lum(b); if la < lb then la, lb = lb, la end return (la + 0.05) / (lb + 0.05) end
local nstyles = 0
for name, st in pairs(RW.UI.styles) do
	nstyles = nstyles + 1
	eq(contrast(st.text, st.fill) >= 4.5, true, "button style '" .. name .. "' has readable text")
	RW.UI.Button(UIParent, "x", 40, 20, nil, name)
end
eq(nstyles >= 9, true, "the palette has its styles")
eq(pcall(RW.UI.Button, UIParent, "x", 40, 20, nil, "nonsense"), false, "an unknown style is an error")

-- selecting wheels and slots, saving and clearing a slot
local p = RW.P()
cfg.wheelRows[1]._OnClick(cfg.wheelRows[1])
eq(cfg.wheelName:GetText(), p.wheels[p.order[1]].name, "the first wheel is shown")
eq(cfg.wheelRows[#p.order]:IsShown(), true, "a row per wheel"); eq(cfg.wheelRows[#p.order + 1]:IsShown(), false, "and no more")
local wid = p.order[1]
cfg.ringButtons[3]._OnClick(cfg.ringButtons[3])
cfg.fLabel:SetText("Hi"); cfg.fText:SetText("hello %t"); cfg.fEmote:SetText("wave"); cfg.fIcon:SetText("INV_Misc_Note_01")
cfg.saveBtn._OnClick(cfg.saveBtn)
local saved = p.wheels[wid].items[3]
eq(saved.label, "Hi", "Save slot stores the label"); eq(saved.text, "hello %t", "the text"); eq(saved.emote, "WAVE", "the emote, upper-cased")
eq(saved.icon, "INV_Misc_Note_01", "the icon")
cfg.clearBtn._OnClick(cfg.clearBtn)
eq(RW.IsEmpty(p.wheels[wid].items[3]), true, "Clear slot empties it")
-- opening the editor on a slot (the wheel's right-click menu)
RW.HideConfig()
RW.EditSlot(wid, 5)
eq(cfg:IsShown(), true, "EditSlot opens the settings window"); eq(cfg.slotTitle:GetText() ~= nil, true, "on that slot")

-- a new wheel's list grows
local nrows = #p.order
cfg.wheelRows[1]._OnClick(cfg.wheelRows[1])
local nid2 = RW.NewWheel("Extra"); RW.RefreshConfig()
eq(cfg.wheelRows[nrows + 1]:IsShown(), true, "a new wheel gets a row"); RW.DeleteWheel(nid2); RW.RefreshConfig()

-- view-only in combat: browsing works, every change is refused
_COMBAT = true
RW.UpdateConfigCombat(true)
eq(cfg.banner:IsShown(), true, "a banner says the window is view-only"); eq(cfg.dim:IsShown(), true, "and the contents dim")
local labelBefore = p.wheels[wid].items[1].label
cfg.ringButtons[1]._OnClick(cfg.ringButtons[1])
cfg.fLabel:SetText("Changed")
cfg.saveBtn._OnClick(cfg.saveBtn)
eq(p.wheels[wid].items[1].label, labelBefore, "Save does nothing in combat")
cfg.clearBtn._OnClick(cfg.clearBtn)
eq(p.wheels[wid].items[1].label, labelBefore, "nor does Clear")
local slotsBefore = p.wheels[wid].slots
RW.NewWheel("x2"); -- direct API calls are not part of the window; the New button is
local n0 = #p.order
RW.DeleteWheel(p.order[#p.order]); RW.RefreshConfig()
cfg.ringButtons[2]._OnClick(cfg.ringButtons[2])
eq(cfg.slotTitle:GetText() ~= nil, true, "browsing slots still works in combat")
eq(p.wheels[wid].slots, slotsBefore, "the wheel is unchanged")
RW.HideConfig(); RW.ShowConfig()
eq(cfg:IsShown(), true, "the window opens in combat")
RW.HideConfig()
_COMBAT = false
RW.UpdateConfigCombat(false)
eq(cfg.banner:IsShown(), false, "the banner goes when combat ends"); eq(cfg.dim:IsShown(), false, "and so does the dim")
cfg.fLabel:SetText("After"); cfg.saveBtn._OnClick(cfg.saveBtn)
eq(p.wheels[wid].items[2].label, "After", "editing works again out of combat")

-- sliders: clicks and steps (same toolkit as ActionWheels)
local sv = {}
local function mkSlider(get)
	local sld = RW.UI.Slider(UIParent, 0, 100, 10, get or function() return 0 end, function(v) sv.set = v end, nil, 200)
	sld.GetLeft = function() return 100 end; sld.GetWidth = function() return 200 end; sld.GetEffectiveScale = function() return 1 end
	sld.SetValue = function(self, v) sv.value = v end
	return sld
end
local ss = mkSlider()
local realCursor = GetCursorPosition
local cx = 200
GetCursorPosition = function() return cx, 0 end
ss._OnMouseDown(ss, "LeftButton"); eq(sv.value, 50, "clicking the middle of a track sets the middle value")
cx = 137; ss._OnMouseDown(ss, "LeftButton"); eq(sv.value, 20, "values snap to the step")
cx = 400; ss._OnMouseDown(ss, "LeftButton"); eq(sv.value, 100, "right of the track gives the maximum")
_COMBAT = true; sv.value = nil
cx = 200; ss._OnMouseDown(ss, "LeftButton"); eq(sv.value, nil, "a click on a track does nothing in combat")
ss:Nudge(1); eq(sv.value, nil, "nor do the step buttons")
_COMBAT = false
local atMax = mkSlider(function() return 100 end); atMax:Nudge(1); eq(sv.value, 100, "no stepping past the maximum")
GetCursorPosition = realCursor

-- the Look tab's live preview follows the settings
RW.HideConfig(); RW.ShowConfig()
local lp = RW.LookPreview()
local ps = RW.P().settings
local def0 = RW.P().wheels[RW.P().order[1]]
RW.RefreshConfig()
eq(lp.state.n, def0.slots, "the preview draws the wheel's slot count"); eq(lp.slots[def0.slots]:IsShown(), true, "all its slots"); eq(lp.slots[def0.slots + 1]:IsShown(), false, "and no more")
eq(lp.state.k, 1, "the default wheel fits at real size"); eq(lp.note:GetText(), "Shown at its real size.", "and says so")
ps.scale = 2; RW.RefreshConfig()
eq(math.floor(lp.state.k * 100) < 100, true, "a bigger wheel is shrunk to fit"); eq(string.find(lp.note:GetText(), "of its real size", 1, true) ~= nil, true, "and the note says so")
ps.scale = 1; ps.radius = 200; ps.buttonSize = 110; RW.RefreshConfig()
eq(math.floor(lp.state.diameter), 518, "diameter = 2 x (radius + button / 2 + 4) x scale")
ps.buttonSize = 56; ps.radius = 105
RW.SetSlotCount(RW.P().order[1], 12); RW.RefreshConfig()
eq(lp.state.n, 12, "slot count follows the wheel")
eq(lp.state.radius >= 56 * 12 / (2 * math.pi) + 4, true, "the ring grows to fit 12 slots, like the real wheel")
RW.SetSlotCount(RW.P().order[1], def0.slots == 12 and 8 or def0.slots)
RW.HideConfig()
local problems2 = RW.UI.CheckLayout()
eq(#problems2, 0, "the layout is still clean after all of that")

-- ===== icon picker =====
local UIp = RW.UI
GetMacroIcons = function(t) t[1] = "INV_Misc_Note_01"; t[2] = "Spell_Nature_Heal"; t[3] = "Spell_Nature_Heal" end
GetLooseMacroIcons = function(t) t[1] = "Ability_Hunter_Aspect" end
GetMacroItemIcons = function(t) t[1] = "INV_Sword_01"; t[2] = "INV_Misc_Note_01" end
UIp.ResetIconCache()
eq(#UIp.IconList("spells"), 3, "spell icons: the two lists, without repeats")
eq(#UIp.IconList("items"), 2, "item icons")
eq(#UIp.IconList("all"), 4, "all icons, no repeats across the sets")
eq(#UIp.FilterIcons("all", "nature"), 1, "search by name"); eq(#UIp.FilterIcons("all", "  NOTE "), 1, "search ignores case and spaces")
eq(#UIp.FilterIcons("spells", ""), 3, "an empty search lists everything"); eq(#UIp.FilterIcons("all", "zzz"), 0, "no match")
eq(UIp.IconTexture("INV_Sword_01"), "Interface\\Icons\\INV_Sword_01", "a name gets the icon folder"); eq(UIp.IconTexture(134400), 134400, "a number is used as is")
eq(UIp.IconTexture("Interface\\AddOns\\X\\Y"), "Interface\\AddOns\\X\\Y", "a path is left alone")
local pickedIcon
UIp.OpenIconPicker(function(v) pickedIcon = v end)
local pk = UIp.IconPicker()
eq(pk.set, "emoji", "the picker starts on the Emoji set"); eq(pk.cells[#RW.EMOJI]:IsShown(), true, "every emoji is shown"); eq(pk.cells[#RW.EMOJI + 1]:IsShown(), false, "and nothing else")
pk.setButtons.all._OnClick(pk.setButtons.all)
eq(pk:IsShown(), true, "the picker opens"); eq(pk.cells[1]:IsShown(), true, "icons are shown"); eq(pk.cells[4]:IsShown(), true, "all four"); eq(pk.cells[5]:IsShown(), false, "and no more")
eq(string.find(pk.pageText:GetText(), "Page 1 of 1", 1, true) ~= nil, true, "the page counter")
pk.cells[2]._OnClick(pk.cells[2])
eq(pickedIcon, "Spell_Nature_Heal", "clicking an icon hands it back"); eq(pk:IsShown(), false, "and closes the picker")
UIp.OpenIconPicker(function(v) pickedIcon = v end)
pk.setButtons.all._OnClick(pk.setButtons.all)
pk.search:SetText("sword"); pk.search._OnTextChanged(pk.search)
eq(pk.cells[1]:IsShown(), true, "searching narrows the page"); eq(pk.cells[2]:IsShown(), false, "to the matches")
pk.setButtons.spells._OnClick(pk.setButtons.spells)
eq(pk.cells[1]:IsShown(), false, "the Spells filter hides item icons")
pk:Hide()
-- many icons: paging, and number-only lists
GetMacroIcons = function(t) for i = 1, 150 do t[i] = 130000 + i end end
GetLooseMacroIcons, GetMacroItemIcons = nil, nil
UIp.ResetIconCache()
UIp.OpenIconPicker(function(v) pickedIcon = v end)
pk.setButtons.all._OnClick(pk.setButtons.all)
eq(string.find(pk.pageText:GetText(), "Page 1 of 3", 1, true) ~= nil, true, "150 icons make 3 pages of 63")
pk.next._OnClick(pk.next); eq(pk.page, 2, "next page"); eq(pk.cells[1].value, 130064, "the second page starts after the first")
pk.page = 3; pk.next._OnClick(pk.next); eq(pk.page, 3, "no paging past the last page")
pk._OnMouseWheel(pk, -1); eq(pk.page, 3, "nor with the mouse wheel"); pk._OnMouseWheel(pk, 1); eq(pk.page, 2, "the wheel goes back a page")
pk.search:SetText("130149"); pk.search._OnTextChanged(pk.search); eq(#pk.list, 1, "numbers can be searched by digits")
pk:Hide()
GetMacroIcons, GetLooseMacroIcons, GetMacroItemIcons, GetLooseMacroItemIcons = nil, nil, nil, nil
UIp.ResetIconCache()
UIp.OpenIconPicker(function() end)
pk.setButtons.all._OnClick(pk.setButtons.all)
eq(#UIp.IconList("all"), 0, "no icon API: an empty list, no error"); eq(pk.cells[1]:IsShown(), false, "nothing to show")
pk:Hide(); UIp.ResetIconCache()
local pickBtn
for _, e in ipairs(UIp.rects) do if e.n == "icon picker" then pickBtn = true end end
eq(pickBtn, true, "the slot editor has a Pick... button beside the icon box")
-- emoji
eq(#RW.EMOJI, 24, "24 emoji"); eq(RW.EmojiPath("Smile"), "Interface\\AddOns\\ReactWheel\\Textures\\Emoji\\Smile", "an emoji is a texture path inside the addon")
eq(UIp.IconName(RW.EmojiPath("HeartEyes")), "Heart eyes", "emoji have friendly names"); eq(UIp.IconName("INV_Misc_Note_01"), "INV_Misc_Note_01", "icon names are shown as they are")
eq(UIp.IconName("Interface\\Icons\\INV_Sword_01"), "INV_Sword_01", "a path shows its file name")
eq(#UIp.FilterIcons("emoji", "heart"), 3, "searching emoji by name: Heart eyes, Heart and Broken heart")
for _, e in ipairs(RW.EMOJI) do
	local fh = io.open("Textures/Emoji/" .. e[1] .. ".tga", "rb")
	eq(fh ~= nil, true, "the texture file for emoji " .. e[1] .. " exists")
	if fh then fh:close() end
end
eq(RW.IconPath(RW.EmojiPath("Smile")), RW.EmojiPath("Smile"), "an emoji path is used as is")
eq(RW.IconPath("134400"), 134400, "a typed file number is used as a number"); eq(RW.IconPath(134400), 134400, "and a number stays one")
eq(RW.IconPath("INV_Misc_Note_01"), "Interface\\Icons\\INV_Misc_Note_01", "a name gets the icon folder"); eq(RW.IconPath(""), nil, "empty means no icon")
eq(RW.SlotFromFields({ icon = " 134400 " }).icon, "134400", "a number typed in the editor is kept")

print(string.format("%d checks, %d failed", total, fails))
if fails > 0 then error("tests failed") end
