-- KillCounter - written entirely by AI (Claude), designed and tested in the game by the maintainer.
--
-- Counts how many of chosen mobs (or players) you have killed, by name or by NPC ID, and shows the
-- counts on the screen in the style of the quest tracker:
--     Ravasaur
--       - 13,204/15,000
-- /kc opens the list.
--
-- How a kill is noticed: the game sends PARTY_KILL when you, your pet or someone in your group lands
-- the killing blow. It says only the GUID of the victim; the name comes from the unit itself while it
-- is still targeted or has a name plate, else from the names learned earlier (target, mouseover,
-- name plates), for players from the game's player info.
--
-- Counts are kept apart from the list: removing a mob from the list keeps its count, adding it
-- again brings the count back. Only the Reset button (with a Yes/No question) sets it to 0.
--
-- A mob killed for the first time is added by itself, without the show tick (so it is counted,
-- but not on the screen). The mouseover tooltip of a mob or player in the list shows its count.

local TRACKER_WIDTH = 260            -- as wide as the quest tracker
local PAD_LEFT, PAD_RIGHT = 14, 13   -- space inside the optional window frame (as in Buff Checker)
local PAD_TOP, PAD_BOTTOM = 33, 14
local ROW = 28                       -- height of a line in the /kc window

-- KillCounterDB = {
--   chars[charKey] = { list = { { key, name, npc, show, goal } ... }, counts = { [key] = kills } },
--   npcNames[npcID] = name as last seen, pos = tracker position, frame = window frame on, hidden, debug }
KillCounterDB = KillCounterDB
local me        -- KillCounterDB.chars[charKey]
local inInstance -- in a dungeon / raid: the game hides mob names from addons there, nothing is counted
local RefreshList, UpdateTracker
local iconMenu -- the menu of icons in /kc

local function Debug(...)
	if KillCounterDB and KillCounterDB.debug then print("|cffff8040KillCounter:|r", ...) end
end

local function IsSecret(v)
	return issecretvalue ~= nil and issecretvalue(v)
end

local function Short(n)
	return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

-- "Creature-0-1234-0-56-6505-0000ABCDEF" -> "Creature", 6505
local function ParseGUID(guid)
	if type(guid) ~= "string" or IsSecret(guid) then return end
	local kind, _, _, _, _, id = strsplit("-", guid)
	return kind, (kind == "Creature" or kind == "Vehicle") and tonumber(id) or nil
end

-- name and surname of a player ("Kopfik Shattered"); the game gives the surname as the second value
-- (mobs have none). Joined by a space, so that a name typed into /kc matches it.
local function FullName(name, surname)
	if not name or IsSecret(name) then return nil end
	if surname and not IsSecret(surname) and surname ~= "" then return name .. " " .. surname end
	return name
end

-- "*Diemetradon*" -> Lua pattern "^.*diemetradon.*$" (the * stands for anything, the rest is literal)
local function ToPattern(text)
	local parts = {}
	for piece in (text:lower() .. "*"):gmatch("([^*]*)%*") do
		parts[#parts + 1] = piece:gsub("[%^%$%(%)%%%.%[%]%+%-%?]", "%%%0")
	end
	return "^" .. table.concat(parts, ".*") .. "$"
end

-- ICONS left of the names on the screen, chosen per line in /kc (the icon button of a line).
-- To add an icon, add a line here: key (saved, never change it), label in the menu, texture.
local ICONS = {
	{ key = "skull", label = "Skull", texture = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull" },
	{ key = "horde", label = "Horde", texture = "Interface\\FriendsFrame\\PlusManz-Horde" },
	{ key = "alliance", label = "Alliance", texture = "Interface\\FriendsFrame\\PlusManz-Alliance" },
	{ key = "star", label = "Star", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1" },
	{ key = "circle", label = "Circle", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_2" },
	{ key = "diamond", label = "Diamond", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_3" },
	{ key = "triangle", label = "Triangle", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_4" },
	{ key = "moon", label = "Moon", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_5" },
	{ key = "square", label = "Square", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_6" },
	{ key = "cross", label = "Cross", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_7" },
	{ key = "raidskull", label = "Raid skull", texture = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8" },
}
local ICON_BY_KEY = {}
for _, icon in ipairs(ICONS) do ICON_BY_KEY[icon.key] = icon end

-- the icon of a line: the one chosen in /kc, else the faction flag for a player, the skull for a mob;
-- nil = no icon ("None" chosen)
local function IconOf(entry)
	if entry.icon == "none" then return nil end
	local icon = entry.icon and ICON_BY_KEY[entry.icon]
	if icon then return icon.texture end
	if entry.faction == "Horde" or entry.faction == "Alliance" then return ICON_BY_KEY[entry.faction:lower()].texture end
	return ICON_BY_KEY.skull.texture
end

-- "13,204/15,000 (88%)"; under 10 % with one decimal (17/15,000 = 0.1 %), so the first kills show too
local function GoalText(count, goal)
	if not goal then return Short(count) end
	local pct = count * 100 / goal
	pct = pct < 10 and string.format("%.1f", math.floor(pct * 10) / 10) or tostring(math.floor(pct))
	return Short(count) .. "/" .. Short(goal) .. " (" .. pct .. "%)"
end

local function DisplayName(entry)
	-- a group: the name without the stars, and "(All)"
	if entry.pattern then return strtrim((entry.name:gsub("%*", " "))):gsub("%s+", " ") .. " (All)" end
	return entry.name or (entry.npc and KillCounterDB.npcNames[entry.npc]) or ("NPC " .. tostring(entry.npc))
end

-- remembers the name of a creature by its NPC ID, so a kill can be named even without a unit
local function Learn(unit)
	if not UnitExists(unit) then return end
	local guid, name = UnitGUID(unit), FullName(UnitName(unit))
	if not name then return end
	local _, npcID = ParseGUID(guid)
	if npcID and KillCounterDB.npcNames[npcID] ~= name then
		KillCounterDB.npcNames[npcID] = name
		if RefreshList then RefreshList() end -- a line added by ID may get its name now
	end
end

---------------------------------------------------------------------------
-- COUNTING
---------------------------------------------------------------------------
local recent = {} -- victim GUID -> time, so one death is never counted twice

-- does a line count this unit? (by NPC ID, by a group with *, or by the exact name)
local function Matches(entry, npcID, lname)
	return (entry.npc and entry.npc == npcID)
		or (entry.pattern and lname and lname:find(entry.pattern))
		or (entry.name and not entry.pattern and lname and entry.name:lower() == lname)
end

-- is the line with this key in the list?
local function InList(key)
	for _, e in ipairs(me.list) do
		if e.key == key then return true end
	end
end

local function OnKill(attackerGUID, victimGUID)
	if not me or type(victimGUID) ~= "string" or IsSecret(victimGUID) then return end
	if recent[victimGUID] and GetTime() - recent[victimGUID] < 60 then return end
	recent[victimGUID] = GetTime()

	local kind, npcID = ParseGUID(victimGUID)
	local name
	local token = UnitTokenFromGUID and UnitTokenFromGUID(victimGUID)
	if token then
		name = FullName(UnitName(token))
	end
	if not name and kind == "Player" and UnitNameFromGUID then name = FullName(UnitNameFromGUID(victimGUID)) end
	local faction = kind == "Player" and token and UnitFactionGroup(token) or nil
	if not name and npcID then name = KillCounterDB.npcNames[npcID] end
	if not name and kind == "Player" and GetPlayerInfoByGUID then
		name = select(6, GetPlayerInfoByGUID(victimGUID))
	end
	if name and npcID then KillCounterDB.npcNames[npcID] = name end
	-- a player known only by the GUID (not targeted, no name plate) may come without the surname:
	-- "Name" for "Name Surname". Then it is the player line of the list with that first name,
	-- when there is exactly one.
	if kind == "Player" and not token and name and not IsSecret(name) and not name:find(" ") then
		local prefix, found = name:lower() .. " ", nil
		for _, e in ipairs(me.list) do
			if e.name and not e.pattern and (e.player or e.faction) and e.name:lower():sub(1, #prefix) == prefix then
				if found ~= nil then found = false break end -- two players with this first name: cannot tell
				found = e.name
			end
		end
		if found then name = found end
	end
	Debug("kill:", name or "?", npcID and ("(NPC " .. npcID .. ")") or kind or "")

	local lname = name and name:lower()
	local counted = false
	for _, entry in ipairs(me.list) do
		if Matches(entry, npcID, lname) then
			me.counts[entry.key] = (me.counts[entry.key] or 0) + 1
			if faction and not IsSecret(faction) then entry.faction = faction end
			if kind == "Player" then entry.player = true end -- goes to the "Player Kills" section
			counted = true
		end
	end
	-- a mob killed for the first time: add it by itself, at the top of the lines without the show
	-- tick (counted, not on the screen). A mob removed from the list has a count kept (at least 0)
	-- and is never added again by itself.
	if not counted and npcID and name and not IsSecret(name) then
		local key = "name:" .. lname
		if me.counts[key] == nil and not InList(key) then
			table.insert(me.list, 1, { key = key, name = name, show = false })
			me.counts[key] = 1
			Debug("added by itself:", name)
			counted = true
		end
	end
	if counted then
		UpdateTracker()
		RefreshList()
	end
end

---------------------------------------------------------------------------
-- THE TRACKER ON THE SCREEN (looks like the quest tracker)
---------------------------------------------------------------------------
local tracker = CreateFrame("Frame", "KillCounterTracker", UIParent)
tracker:SetSize(TRACKER_WIDTH, 20)
tracker:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -280, -260)
tracker:SetMovable(true)
tracker:SetClampedToScreen(true)
tracker:EnableMouse(false) -- takes the mouse only while Alt is held, so it never blocks clicks in the world

-- The look is copied from the game's quest tracker (Blizzard_ObjectiveTracker): the same header bar
-- with the +/- button ("Quests"), the same fonts, colours and spacing for the lines.
local function TrackerFont(name, fallback) return _G[name] and name or fallback end
local TITLE_COLOR = NORMAL_FONT_COLOR or { r = 1, g = 0.82, b = 0 }  -- the yellow of quest titles
local LINE_COLOR = { r = 0.8, g = 0.8, b = 0.8 }                    -- the grey-white of objectives
local DONE_COLOR = { r = 0.6, g = 0.6, b = 0.6 }                    -- a finished objective
local TOP_HEIGHT = 32        -- the "Kill Counter" bar (like "All Objectives")
local TOP_GAP = 6            -- space under it (measured on the screen against "All Objectives" / "Quests")
local HEADER_HEIGHT = 25     -- room a section bar takes (headerHeight)
local SECTION_SPACING = 10   -- between two sections (moduleSpacing)
local BLOCK_X = 20           -- lines start this far right of the bars (blockOffsetX)
local FROM_HEADER_Y = 10     -- space under a section bar (fromHeaderOffsetY)
local LINE_SPACING = 4       -- between lines (lineSpacing)
local BLOCK_SPACING = 10     -- between two mobs (fromBlockOffsetY)

-- a bar with a title and a +/- button; collapse/expand = the atlas names of the button's two states
local function MakeBar(height, atlas, text, collapse, expand, highlight, buttonX, buttonW, buttonH, onClick)
	local bar = CreateFrame("Frame", nil, tracker)
	bar:SetSize(TRACKER_WIDTH, height)
	bar.bg = bar:CreateTexture(nil, "BACKGROUND")
	bar.bg:SetAtlas(atlas, true)
	bar.bg:SetPoint("CENTER")
	bar.text = bar:CreateFontString(nil, "ARTWORK", TrackerFont("ObjectiveTrackerHeaderFont", "GameFontNormalMed2"))
	bar.text:SetPoint("LEFT", 7, 0)
	bar.text:SetText(text)
	bar.button = CreateFrame("Button", nil, bar)
	bar.button:SetSize(buttonW, buttonH) -- the size the game's own templates give these buttons
	bar.button:SetPoint("RIGHT", buttonX, 0)
	bar.button:SetHighlightAtlas(highlight, "ADD")
	bar.button:SetScript("OnClick", function()
		PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick()
		UpdateTracker()
	end)
	bar.SetCollapsed = function(self, collapsed)
		local state = collapsed and expand or collapse
		self.button:SetNormalAtlas(state)
		self.button:SetPushedAtlas(state .. "-pressed")
	end
	return bar
end

-- top bar, like "All Objectives": folds up the whole tracker
local header = MakeBar(TOP_HEIGHT, "ui-questtracker-primary-objective-header", "Kill Counter",
	"ui-questtrackerbutton-collapse-all", "ui-questtrackerbutton-expand-all", "ui-questtrackerbutton-red-highlight", -1, 18, 19,
	function() KillCounterDB.collapsed = not KillCounterDB.collapsed or nil end)
header:SetPoint("TOPLEFT", 0, 0)

-- the two sections, like "Quests": each folds up on its own
local function IsPlayer(entry) return entry.player or entry.faction ~= nil end
local SECTIONS = {
	{ key = "mobs", title = "Mob Kills", has = function(entry) return not IsPlayer(entry) end },
	{ key = "players", title = "Player Kills", has = IsPlayer },
}
for _, section in ipairs(SECTIONS) do
	section.bar = MakeBar(26, "UI-QuestTracker-Secondary-Objective-Header", section.title,
		"ui-questtrackerbutton-secondary-collapse", "ui-questtrackerbutton-secondary-expand", "ui-questtrackerbutton-yellow-highlight", 1, 16, 16,
		function()
			KillCounterDB.sectionCollapsed = KillCounterDB.sectionCollapsed or {}
			KillCounterDB.sectionCollapsed[section.key] = not KillCounterDB.sectionCollapsed[section.key] or nil
		end)
end

local lines = {} -- pairs of font strings: title (yellow) + count (grey-white)

-- optional frame around the tracker: the same window frame as Buff Checker's
local border = CreateFrame("Frame", "KillCounterFrame", tracker, "ButtonFrameTemplate")
border:SetFrameLevel(math.max(0, tracker:GetFrameLevel() - 1))
ButtonFrameTemplate_HidePortrait(border)
ButtonFrameTemplate_HideButtonBar(border)
if border.Inset then border.Inset:Hide() end
local BORDER_LAYOUT = {
	disableSharpening = true,
	TopLeftCorner = { layer = "OVERLAY", atlas = "UI-Frame-Metal-CornerTopLeft", x = -13, y = 16, },
	TopRightCorner = { layer = "OVERLAY", atlas = "UI-Frame-Metal-CornerTopRight", x = 4, y = 16, },
	BottomLeftCorner = { layer = "OVERLAY", atlas = "UI-Frame-Metal-CornerBottomLeft", x = -13, y = -3, },
	BottomRightCorner = { layer = "OVERLAY", atlas = "UI-Frame-Metal-CornerBottomRight", x = 4, y = -3, },
	TopEdge = { layer = "OVERLAY", atlas = "_UI-Frame-Metal-EdgeTop", x = 0, y = 0, x1 = 0, y1 = 0, },
	BottomEdge = { layer = "OVERLAY", atlas = "_UI-Frame-Metal-EdgeBottom", x = 0, y = 0, x1 = 0, y1 = 0, },
	LeftEdge = { layer = "OVERLAY", atlas = "!UI-Frame-Metal-EdgeLeft", x = 0, y = 0, x1 = 0, y1 = 0 },
	RightEdge = { layer = "OVERLAY", atlas = "!UI-Frame-Metal-EdgeRight", x = 0, y = 0, x1 = 0, y1 = 0, },
}
if border.Bg then border.Bg:Hide() end
if border.TopTileStreaks then border.TopTileStreaks:Hide() end
local flatBg = CreateFrame("Frame", nil, border, "FlatPanelBackgroundTemplate")
flatBg:SetFrameLevel(border:GetFrameLevel())
flatBg:SetPoint("TOPLEFT", 2, -3)
flatBg:SetPoint("BOTTOMRIGHT", -2, -3)
if border.NineSlice then
	border.NineSlice:SetPoint("BOTTOMRIGHT", 0, -5) -- the Forever client's bottom edge sits lower
	NineSliceUtil.ApplyLayout(border.NineSlice, BORDER_LAYOUT, border.NineSlice:GetFrameLayoutTextureKit())
end
-- the corner pictures are bigger than a small frame: cut each down to its half of the frame
local CORNERS = {
	TopLeftCorner = { left = true, top = true }, TopRightCorner = { top = true },
	BottomLeftCorner = { left = true }, BottomRightCorner = {},
}
local function FitCorners(width, height)
	local ns = border.NineSlice
	if not ns then return end
	local halfW, halfH = math.floor((width + 13 + 4) / 2), math.floor((height + 16 + 8) / 2)
	for key, side in pairs(CORNERS) do
		local piece = ns[key]
		local info = piece and C_Texture.GetAtlasInfo(BORDER_LAYOUT[key].atlas)
		if info then
			local w, h = math.min(info.width, halfW), math.min(info.height, halfH)
			local l, r, t, b = 0, 1, 0, 1
			if side.left then r = l + (r - l) * w / info.width else l = r - (r - l) * w / info.width end
			if side.top then b = t + (b - t) * h / info.height else t = b - (b - t) * h / info.height end
			piece:SetSize(w, h)
			piece:SetTexCoord(l, r, t, b)
		end
	end
end
border:Hide()
border.close = border.CloseButton
local titleBar = border.TitleContainer or border

border.gear = CreateFrame("Button", nil, titleBar, "UIPanelButtonTemplate")
border.gear:SetSize(30, 20)
border.gear:SetPoint("RIGHT", border.close, "LEFT", -2, 0)
border.gear.icon = border.gear:CreateTexture(nil, "OVERLAY")
border.gear.icon:SetTexture("Interface\\WorldMap\\GEAR_64GREY")
border.gear.icon:SetVertexColor(1, 0.82, 0)
border.gear.icon:SetPoint("CENTER")
border.gear.icon:SetSize(16, 16)
border.gear:SetScript("OnClick", function() KillCounterWindow:SetShown(not KillCounterWindow:IsShown()) end)

border.title = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
border.title:SetPoint("TOPLEFT", border, "TOPLEFT", 8, -5)
border.title:SetPoint("RIGHT", border.gear, "LEFT", -4, 0)
border.title:SetJustifyH("CENTER")
border.title:SetWordWrap(false)
border.title:SetText("Kill Counter")

-- hides the counts on the screen (the lines keep their show ticks); the "Hide" tick in /kc,
-- /kc hide, /kc show and the X of the frame all go through here
local function SetHidden(hidden)
	KillCounterDB.hidden = hidden or nil
	UpdateTracker()
	if RefreshList then RefreshList() end
end
border.close:SetScript("OnClick", function()
	SetHidden(true)
	print("Kill Counter: hidden - /kc show, or untick Hide in /kc, shows it again.")
end)

-- Alt+drag moves the tracker
local function StartMove() if IsAltKeyDown() then tracker:StartMoving() end end
local function StopMove()
	tracker:StopMovingOrSizing()
	local point, _, relPoint, x, y = tracker:GetPoint()
	KillCounterDB.pos = { point, relPoint, x, y }
end
-- middle click on the "Kill Counter" bar opens / closes the /kc window (as Buff Checker's icons do)
header:EnableMouse(true)
header:SetScript("OnMouseUp", function(self, mouseButton)
	if mouseButton == "MiddleButton" then KillCounterWindow:SetShown(not KillCounterWindow:IsShown()) end
end)
for _, f in ipairs({ tracker, border, header }) do
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", StartMove)
	f:SetScript("OnDragStop", StopMove)
end
border:EnableMouse(true)

-- one mob: yellow name, under it "- count" (or "- count/goal"); returns the new y
local n -- lines used so far
local function AddLine(entry, y)
	n = n + 1
	local line = lines[n]
	if not line then
		line = {}
		local font = TrackerFont("ObjectiveTrackerLineFont", "GameFontNormal")
		line.title = tracker:CreateFontString(nil, "ARTWORK", font)
		line.title:SetWidth(TRACKER_WIDTH - BLOCK_X)
		line.title:SetJustifyH("LEFT")
		line.title:SetWordWrap(false)
		line.title:SetTextColor(TITLE_COLOR.r, TITLE_COLOR.g, TITLE_COLOR.b)
		line.count = tracker:CreateFontString(nil, "ARTWORK", font)
		line.count:SetWidth(TRACKER_WIDTH - BLOCK_X)
		line.count:SetJustifyH("LEFT")
		-- Horde / Alliance flag left of a player's name
		line.faction = tracker:CreateTexture(nil, "ARTWORK")
		line.faction:SetSize(16, 16)
		line.faction:SetPoint("RIGHT", line.title, "LEFT", -2, 0)
		lines[n] = line
	end
	local count = me.counts[entry.key] or 0
	line.title:ClearAllPoints()
	line.title:SetPoint("TOPLEFT", BLOCK_X, y)
	line.title:SetText(DisplayName(entry))
	line.count:ClearAllPoints()
	local compact = KillCounterDB.compact
	if compact then
		-- compact: the count at the right end of the name's line, without the dash
		line.title:SetWidth(TRACKER_WIDTH - BLOCK_X - 80)
		line.count:SetPoint("TOPRIGHT", tracker, "TOPRIGHT", 0, y)
		line.count:SetJustifyH("RIGHT")
	else
		line.title:SetWidth(TRACKER_WIDTH - BLOCK_X)
		line.count:SetPoint("TOPLEFT", line.title, "BOTTOMLEFT", 0, -LINE_SPACING)
		line.count:SetJustifyH("LEFT")
	end
	if entry.goal and count >= entry.goal then
		-- done, like a finished quest objective: green tick, grey text
		line.count:SetText("|A:common-icon-checkmark:12:12|a " .. Short(count) .. "/" .. Short(entry.goal))
		line.count:SetTextColor(DONE_COLOR.r, DONE_COLOR.g, DONE_COLOR.b)
	else
		line.count:SetText((compact and "" or (QUEST_DASH or "- ")) .. GoalText(count, entry.goal))
		line.count:SetTextColor(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b)
	end
	local icon = IconOf(entry)
	line.faction:SetTexture(icon)
	line.faction:SetShown(icon ~= nil)
	line.title:Show()
	line.count:Show()
	if compact then return y - line.title:GetStringHeight() - LINE_SPACING * 2 end
	return y - line.title:GetStringHeight() - LINE_SPACING - line.count:GetStringHeight() - BLOCK_SPACING
end

-- "Sort by kills" on: the list stays ordered by kills, most first (also on the screen)
local function SortByKills()
	if not (KillCounterDB.sortKills and me) then return end
	table.sort(me.list, function(a, b)
		local ca, cb = me.counts[a.key] or 0, me.counts[b.key] or 0
		if ca ~= cb then return ca > cb end
		return DisplayName(a):lower() < DisplayName(b):lower()
	end)
end

UpdateTracker = function()
	SortByKills()
	local framed = KillCounterDB.frame
	local folded = KillCounterDB.sectionCollapsed or {}
	-- with the window frame the top bar is left out (the frame has its own title) and cannot fold
	local collapsed = KillCounterDB.collapsed and not framed
	header:SetShown(not framed)
	header:SetCollapsed(collapsed)
	local first = framed and 0 or -(TOP_HEIGHT + TOP_GAP) -- where the first section bar goes
	local y = first
	local total = 0
	n = 0
	for _, section in ipairs(SECTIONS) do
		local shown = {}
		for _, entry in ipairs(me and me.list or {}) do
			if entry.show ~= false and section.has(entry) then shown[#shown + 1] = entry end
		end
		total = total + #shown
		if #shown > 0 and not collapsed then
			if y ~= first then y = y - SECTION_SPACING end
			section.bar:ClearAllPoints()
			section.bar:SetPoint("TOPLEFT", 0, y)
			section.bar:SetCollapsed(folded[section.key])
			section.bar:Show()
			y = y - HEADER_HEIGHT
			if not folded[section.key] then
				y = y - FROM_HEADER_Y
				for _, entry in ipairs(shown) do y = AddLine(entry, y) end
				y = y + BLOCK_SPACING -- no gap after the last one
			end
		else
			section.bar:Hide()
		end
	end
	for i = n + 1, #lines do
		lines[i].title:Hide()
		lines[i].count:Hide()
		lines[i].faction:Hide()
	end
	local height = math.max(collapsed and TOP_HEIGHT or HEADER_HEIGHT, -y)
	tracker:SetHeight(height)
	if KillCounterDB.hidden or inInstance or total == 0 then
		tracker:Hide()
		return
	end
	tracker:Show()
	if framed then
		local width, h = TRACKER_WIDTH + PAD_LEFT + PAD_RIGHT, height + PAD_TOP + PAD_BOTTOM
		border:ClearAllPoints()
		border:SetPoint("TOPLEFT", tracker, "TOPLEFT", -PAD_LEFT, PAD_TOP)
		border:SetSize(width, h)
		FitCorners(width, h)
		border:Show()
	else
		border:Hide()
	end
end

---------------------------------------------------------------------------
-- THE /kc WINDOW
---------------------------------------------------------------------------
local window = CreateFrame("Frame", "KillCounterWindow", UIParent, "ButtonFrameTemplate")
window:Hide()
window:SetSize(610, 460)
window:SetPoint("CENTER")
window:SetToplevel(true)
window:SetMovable(true)
window:SetClampedToScreen(true)
window:EnableMouse(true)
window:RegisterForDrag("LeftButton")
window:SetScript("OnDragStart", window.StartMoving)
window:SetScript("OnDragStop", window.StopMovingOrSizing)
tinsert(UISpecialFrames, "KillCounterWindow") -- Esc closes it
local portrait = (window.PortraitContainer and window.PortraitContainer.portrait) or window.portrait
if window.SetTitle then
	window:SetTitle("Kill Counter")
elseif KillCounterWindowTitleText then
	KillCounterWindowTitleText:SetText("Kill Counter")
end

-- middle click anywhere over the window closes it (switched on one frame after it opens,
-- so the middle click that opened it does not close it again)
window:SetScript("OnEvent", function(self, event, mouseButton)
	if mouseButton == "MiddleButton" and self:IsMouseOver() then self:Hide() end
end)

local function ButtonTip(button, title, text)
	button:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(title)
		GameTooltip:AddLine(text, 1, 1, 1, true)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- top line: add the target (right of the portrait)
local addTargetButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
addTargetButton:SetSize(100, 22)
addTargetButton:SetPoint("TOPLEFT", 62, -32)
addTargetButton:SetText("Add target")
ButtonTip(addTargetButton, "Add target", "Counts kills of everything with the name of your target: a mob or a player.")

-- search: shows only the lines whose name contains the typed text (the rest are only hidden in the list)
local search = CreateFrame("EditBox", nil, window, "SearchBoxTemplate")
search:SetSize(180, 22)
search:SetPoint("TOPRIGHT", -20, -32)
search:SetMaxLetters(40)
search:HookScript("OnTextChanged", function() RefreshList() end)

local message = window:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
message:SetPoint("TOPLEFT", 62, -62)
message:SetPoint("RIGHT", -16, 0)
message:SetJustifyH("LEFT")

local colHeads = window:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
colHeads:SetPoint("TOPLEFT", 16, -80)
colHeads:SetText("show")
local colKills = window:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
colKills:SetPoint("TOPLEFT", 260, -80)
colKills:SetText("kills")
local colGoal = window:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
colGoal:SetPoint("TOPLEFT", 334, -80)
colGoal:SetText("goal")

local scroll = CreateFrame("ScrollFrame", "KillCounterScroll", window, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 10, -94)
scroll:SetPoint("BOTTOMRIGHT", -32, 34)
local content = CreateFrame("Frame", nil, scroll)
content:SetSize(560, 10)
scroll:SetScrollChild(content)

-- first line of the list: add a name or an NPC ID (as in Buff Checker)
local addRow = CreateFrame("Frame", nil, content)
addRow:SetSize(560, 26)
addRow:SetPoint("TOPLEFT", 0, -1)
local addLabel = addRow:CreateFontString(nil, "ARTWORK", "GameFontNormal")
addLabel:SetPoint("LEFT", 4, 0)
addLabel:SetText("Add:")

local input = CreateFrame("EditBox", nil, addRow, "InputBoxTemplate")
input:SetSize(200, 22)
input:SetPoint("LEFT", addLabel, "RIGHT", 12, 0)
input:SetAutoFocus(false)
input:SetMaxLetters(60)

local addButton = CreateFrame("Button", nil, addRow, "UIPanelButtonTemplate")
addButton:SetSize(60, 22)
addButton:SetPoint("LEFT", input, "RIGHT", 6, 0)
addButton:SetText("Add")
ButtonTip(addButton, "Add", "A name (any mob or player with that name) or an NPC ID (the number in the Wowhead URL, only that one kind of mob).\n\n"
	.. "A * stands for anything: *Diemetradon* counts Diemetradon, Elder Diemetradon and every other name with Diemetradon in it, as one line \"Diemetradon (All)\".")

local inputHint = addRow:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
inputHint:SetPoint("LEFT", addButton, "RIGHT", 8, 0)
inputHint:SetText("name or NPC ID")


local frameBox = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
frameBox:SetSize(24, 24)
frameBox:SetPoint("BOTTOMLEFT", 10, 6)
frameBox.label = window:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
frameBox.label:SetPoint("LEFT", frameBox, "RIGHT", 2, 0)
frameBox.label:SetText("Frame")
frameBox:SetScript("OnClick", function(self)
	KillCounterDB.frame = self:GetChecked() or nil
	UpdateTracker()
end)
ButtonTip(frameBox, "Frame", "A window frame around the counts on the screen. Move them with Alt + drag.")

local compactBox = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
compactBox:SetSize(24, 24)
compactBox:SetPoint("LEFT", frameBox.label, "RIGHT", 16, 0)
compactBox.label = window:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
compactBox.label:SetPoint("LEFT", compactBox, "RIGHT", 2, 0)
compactBox.label:SetText("Compact")
compactBox:SetScript("OnClick", function(self)
	KillCounterDB.compact = self:GetChecked() or nil
	UpdateTracker()
end)
ButtonTip(compactBox, "Compact", "The count on the same line as the name, at its right end.")

local hideBox = CreateFrame("CheckButton", nil, window, "UICheckButtonTemplate")
hideBox:SetSize(24, 24)
hideBox:SetPoint("LEFT", compactBox.label, "RIGHT", 16, 0)
hideBox.label = window:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
hideBox.label:SetPoint("LEFT", hideBox, "RIGHT", 2, 0)
hideBox.label:SetText("Hide")
hideBox:SetScript("OnClick", function(self) SetHidden(self:GetChecked()) end)
ButtonTip(hideBox, "Hide", "Hides the counts on the screen; the lines keep their show ticks. Same as /kc hide, /kc show shows them again.")

-- sorts the whole list by name, A to Z (the arrows can change it afterwards)
local sortButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
sortButton:SetSize(80, 22)
sortButton:SetPoint("LEFT", hideBox.label, "RIGHT", 20, 0)
sortButton:SetText("Sort A-Z")
sortButton:SetScript("OnClick", function()
	KillCounterDB.sortKills = nil -- Sort A-Z ends "Sort by kills"
	table.sort(me.list, function(a, b) return DisplayName(a):lower() < DisplayName(b):lower() end)
	UpdateTracker()
	RefreshList()
end)
ButtonTip(sortButton, "Sort A-Z", "Puts the whole list in alphabetical order. The arrows can change it afterwards.")

-- switches "Sort by kills" on / off; while on, the button stays lit and the arrows are off
local killsButton = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
killsButton:SetSize(100, 22)
killsButton:SetPoint("LEFT", sortButton, "RIGHT", 6, 0)
killsButton:SetText("Sort by kills")
killsButton:SetScript("OnClick", function()
	KillCounterDB.sortKills = not KillCounterDB.sortKills or nil
	UpdateTracker()
	RefreshList()
end)
ButtonTip(killsButton, "Sort by kills", "On: the list stays ordered by kills, most first (also on the screen), and the arrows are off. Click again (or Sort A-Z) to turn it off.")

local moveHint = window:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
moveHint:SetPoint("BOTTOMRIGHT", -16, 12)
moveHint:SetText("Alt + drag moves the counts")

StaticPopupDialogs["KILLCOUNTER_RESET"] = {
	text = "Reset the kill counter of %s (%s kills) to 0?",
	button1 = YES,
	button2 = NO,
	OnAccept = function(self, key)
		if me and key then
			me.counts[key] = nil
			UpdateTracker()
			RefreshList()
		end
	end,
	timeout = 0,
	whileDead = true,
	hideOnEscape = true,
	showAlert = true,
}

local rows = {}

-- the goal is saved to the line it was typed for: remembered when typing started, because the list
-- can move under the box meanwhile (a kill with "Sort by kills", a mob added by itself...)
local function SaveGoal(box)
	local entry = box.editing or box:GetParent().entry
	box.editing = nil
	if not entry then return end
	local n = tonumber(box:GetText())
	entry.goal = (n and n > 0) and n or nil
	-- the box shows the goal of the line it belongs to now (the box may still count as focused here)
	local shown = box:GetParent().entry
	box:SetText(shown and shown.goal and tostring(shown.goal) or "")
	UpdateTracker()
	RefreshList()
end

-- the up / down arrows of a line (as in Buff Checker)
local function ArrowButton(parent, direction)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(22, 22)
	b:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-Scroll" .. direction .. "-Up")
	b:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-Scroll" .. direction .. "-Down")
	b:SetDisabledTexture("Interface\\ChatFrame\\UI-ChatIcon-Scroll" .. direction .. "-Disabled")
	b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
	return b
end

-- moves a line one place up (-1) or down (1); the order is the order on the screen
local function Move(entry, step)
	for i, e in ipairs(me.list) do
		if e == entry then
			local j = i + step
			if me.list[j] then
				me.list[i], me.list[j] = me.list[j], me.list[i]
				UpdateTracker()
				RefreshList()
			end
			return
		end
	end
end

-- the menu of icons, one for all lines (iconMenu.entry = the line it was opened for)
iconMenu = CreateFrame("Frame", "KillCounterIconMenu", UIParent, "UIDropDownMenuTemplate")
local function SetIcon(_, key)
	if iconMenu.entry then iconMenu.entry.icon = key end
	CloseDropDownMenus()
	UpdateTracker()
	RefreshList()
end
UIDropDownMenu_Initialize(iconMenu, function()
	local entry = iconMenu.entry
	if not entry then return end
	local function Add(text, key, texture)
		local info = UIDropDownMenu_CreateInfo()
		info.text, info.icon, info.arg1, info.func = text, texture, key, SetIcon
		info.checked = entry.icon == key
		UIDropDownMenu_AddButton(info)
	end
	Add("Automatic (flag for players, skull for mobs)", nil, nil)
	for _, icon in ipairs(ICONS) do Add(icon.label, icon.key, icon.texture) end
	Add("None", "none", nil)
end, "MENU")

local function MakeRow(i)
	local row = CreateFrame("Frame", nil, content)
	row:SetSize(560, ROW - 2)
	row:SetPoint("TOPLEFT", 0, -i * ROW) -- under the add line

	row.box = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
	row.box:SetSize(24, 24)
	row.box:SetPoint("LEFT", 2, 0)
	row.box:SetScript("OnClick", function(self)
		row.entry.show = self:GetChecked() and true or false
		UpdateTracker()
		RefreshList() -- the line moves to the shown / not shown lines
	end)

	row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.name:SetPoint("LEFT", row.box, "RIGHT", 4, 0)
	row.name:SetWidth(192) -- leaves room for the faction flag
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)

	-- the icon of the line on the screen; a click opens the menu of icons
	row.icon = CreateFrame("Button", nil, row)
	row.icon:SetSize(20, 20)
	row.icon:SetPoint("LEFT", 224, 0)
	row.icon.tex = row.icon:CreateTexture(nil, "ARTWORK")
	row.icon.tex:SetAllPoints()
	row.icon.empty = row.icon:CreateTexture(nil, "BACKGROUND")
	row.icon.empty:SetAllPoints()
	row.icon.empty:SetColorTexture(1, 1, 1, 0.1) -- a faint square when the line has no icon
	row.icon:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
	row.icon:SetScript("OnClick", function(self)
		iconMenu.entry = row.entry
		ToggleDropDownMenu(1, nil, iconMenu, self, 0, 0)
	end)
	ButtonTip(row.icon, "Icon", "The icon left of the name on the screen. Click to choose another.")

	row.count = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
	row.count:SetPoint("LEFT", 250, 0)
	row.count:SetWidth(70)
	row.count:SetJustifyH("LEFT")

	row.goal = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
	row.goal:SetSize(60, 20)
	row.goal:SetPoint("LEFT", 330, 0)
	row.goal:SetAutoFocus(false)
	row.goal:SetNumeric(true)
	row.goal:SetMaxLetters(7)
	row.goal:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
	row.goal:SetScript("OnEditFocusGained", function(self) self.editing = row.entry end)
	row.goal:SetScript("OnEditFocusLost", SaveGoal)
	ButtonTip(row.goal, "Goal", "Optional. With a goal the count shows as 13,204/15,000. Empty = just the count.")

	row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.remove:SetSize(60, 20)
	row.remove:SetPoint("RIGHT", 0, 0)
	row.remove:SetText("Remove")
	row.remove:SetScript("OnClick", function()
		for n, e in ipairs(me.list) do
			if e == row.entry then table.remove(me.list, n) break end
		end
		local count = me.counts[row.entry.key] or 0
		me.counts[row.entry.key] = count -- a kept count (even 0) = removed by hand, never added again by itself
		message:SetText("Removed " .. DisplayName(row.entry) .. (count > 0 and (" - its count (" .. Short(count) ..
			") is kept and comes back when it is added again.") or "."))
		UpdateTracker()
		RefreshList()
	end)
	ButtonTip(row.remove, "Remove", "Stops counting it. The count is kept: adding it again brings it back.")

	row.reset = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
	row.reset:SetSize(56, 20)
	row.reset:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)

	row.down = ArrowButton(row, "Down")
	row.down:SetPoint("RIGHT", row.reset, "LEFT", -4, 0)
	row.down:SetScript("OnClick", function() Move(row.entry, 1) end)
	row.up = ArrowButton(row, "Up")
	row.up:SetPoint("RIGHT", row.down, "LEFT", 0, 0)
	row.up:SetScript("OnClick", function() Move(row.entry, -1) end)
	row.reset:SetText("Reset")
	row.reset:SetScript("OnClick", function()
		StaticPopup_Show("KILLCOUNTER_RESET", DisplayName(row.entry), Short(me.counts[row.entry.key] or 0), row.entry.key)
	end)
	ButtonTip(row.reset, "Reset counter", "Sets the count of this one to 0 (asks first).")

	rows[i] = row
	return row
end

-- the lines with the show tick always come first, then the ones without it (each keeps its order)
local function ShownFirst()
	local shown, hidden = {}, {}
	for _, e in ipairs(me.list) do
		if e.show ~= false then shown[#shown + 1] = e else hidden[#hidden + 1] = e end
	end
	for _, e in ipairs(hidden) do shown[#shown + 1] = e end
	me.list = shown
end

RefreshList = function()
	if not window:IsShown() or not me then return end
	SortByKills()
	ShownFirst()
	-- the lines to show: all, or with a search only those whose name (or NPC ID) contains the text
	local find = strtrim(search:GetText() or ""):lower()
	local visible = me.list
	if find ~= "" then
		visible = {}
		for _, e in ipairs(me.list) do
			local text = DisplayName(e):lower() .. (e.npc and (" " .. e.npc) or "")
			if text:find(find, 1, true) then visible[#visible + 1] = e end
		end
	end
	frameBox:SetChecked(KillCounterDB.frame and true or false)
	compactBox:SetChecked(KillCounterDB.compact and true or false)
	hideBox:SetChecked(KillCounterDB.hidden and true or false)
	if KillCounterDB.sortKills then killsButton:LockHighlight() else killsButton:UnlockHighlight() end
	for i, entry in ipairs(visible) do
		local row = rows[i] or MakeRow(i)
		row.entry = entry
		row.box:SetChecked(entry.show ~= false)
		row.name:SetText(DisplayName(entry) .. (entry.npc and ("  |cff808080(ID " .. entry.npc .. ")|r") or ""))
		local count = me.counts[entry.key] or 0
		row.count:SetText(Short(count))
		local icon = IconOf(entry)
		row.icon.tex:SetTexture(icon)
		row.icon.tex:SetShown(icon ~= nil)
		row.icon.empty:SetShown(icon == nil)
		if not row.goal:HasFocus() then row.goal:SetText(entry.goal and tostring(entry.goal) or "") end
		row.reset:SetEnabled(count > 0)
		-- the arrows move a line only among the shown ones, or among the not shown ones
		local shown = entry.show ~= false
		-- (not during a search: the neighbour in the list may be one that is not shown)
		local above, below = me.list[i - 1], me.list[i + 1]
		row.up:SetEnabled(find == "" and not KillCounterDB.sortKills and above ~= nil and (above.show ~= false) == shown)
		row.down:SetEnabled(find == "" and not KillCounterDB.sortKills and below ~= nil and (below.show ~= false) == shown)
		row:Show()
	end
	for i = #visible + 1, #rows do rows[i]:Hide() end
	content:SetHeight((#visible + 1) * ROW)
	if #me.list == 0 then
		message:SetText("Nothing counted yet: target a mob and press \"Add target\".")
	elseif #visible == 0 then
		message:SetText("Nothing in the list matches \"" .. find .. "\".")
	elseif (message:GetText() or ""):find("^Nothing in the list matches") then
		message:SetText("") -- the search found something again
	end
end

-- adds a line; name = count every unit with that name, npc = count only that NPC ID
local function AddEntry(name, npc, faction, player)
	local pattern = name and name:find("%*") and ToPattern(name) or nil
	local key = npc and ("npc:" .. npc) or ((pattern and "group:" or "name:") .. name:lower())
	for _, e in ipairs(me.list) do
		if e.key == key then
			message:SetText(DisplayName(e) .. " is already in the list.")
			return
		end
	end
	local entry = { key = key, name = (not npc) and name or nil, npc = npc, pattern = pattern, show = true, faction = faction, player = player }
	table.insert(me.list, entry)
	if pattern and not me.counts[key] then
		-- a new group starts with the kills already counted for the single names it covers
		local sum = 0
		for _, e in ipairs(me.list) do
			if e.name and not e.pattern and not e.npc and e.name:lower():find(pattern) then sum = sum + (me.counts[e.key] or 0) end
		end
		if sum > 0 then me.counts[key] = sum end
	end
	local count = me.counts[key] or 0
	message:SetText("Added " .. DisplayName(entry) .. (count > 0 and (" - with its earlier count " .. Short(count) .. ".") or "."))
	UpdateTracker()
	RefreshList()
end

-- adds the target (button "Add target" and /kc add)
local function AddTarget()
	if not UnitExists("target") then
		message:SetText("|cffff4040No target.|r")
		return
	end
	Learn("target")
	local name = FullName(UnitName("target"))
	if not name then
		message:SetText("|cffff4040The game does not tell the name of the target right now.|r")
		return
	end
	local faction = UnitIsPlayer("target") and UnitFactionGroup("target") or nil
	AddEntry(name, nil, (faction and not IsSecret(faction)) and faction or nil, UnitIsPlayer("target") or nil)
end
addTargetButton:SetScript("OnClick", AddTarget)

-- adds a name, or an NPC ID when it is a number (the Add field and /kc add <name or ID>)
local function AddText(text)
	text = strtrim(text or "")
	if text == "" then return end
	local id = text:match("^%d+$") and tonumber(text)
	AddEntry(not id and text or nil, id)
end

local function AddTyped()
	AddText(input:GetText())
	input:SetText("")
	input:ClearFocus()
end
addButton:SetScript("OnClick", AddTyped)
input:SetScript("OnEnterPressed", AddTyped)

window:SetScript("OnShow", function(self)
	message:SetText("")
	if portrait then SetPortraitTexture(portrait, "player") end -- the player's face, as in Buff Checker
	C_Timer.After(0, function()
		if self:IsShown() then self:RegisterEvent("GLOBAL_MOUSE_UP") end
	end)
	RefreshList()
end)
window:SetScript("OnHide", function(self)
	self:UnregisterEvent("GLOBAL_MOUSE_UP")
end)

---------------------------------------------------------------------------
-- START
---------------------------------------------------------------------------
local function LoadSettings()
	KillCounterDB = KillCounterDB or {}
	local db = KillCounterDB
	db.chars = db.chars or {}
	db.npcNames = db.npcNames or {}
	-- one list per character, by name and surname (the realm name is empty since the update of 2026-11-22)
	local name, surname = UnitName("player")
	local sep = Constants and Constants.CharacterNameSeparatorConsts and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " "
	local charKey = (surname and surname ~= "") and (name .. sep .. surname) or name
	db.chars[charKey] = db.chars[charKey] or { list = {}, counts = {} }
	me = db.chars[charKey]
	if db.pos then
		tracker:ClearAllPoints()
		tracker:SetPoint(db.pos[1], UIParent, db.pos[2], db.pos[3], db.pos[4])
	end
	UpdateTracker()
end

-- In dungeons, raids and scenarios (and on any map where the game restricts addons) the names and
-- GUIDs of mobs are secret to addons, so kills cannot be counted: the counts leave the screen there,
-- with a line in the chat. (Battlegrounds and arenas are left alone: names of players stay readable.)
local function CheckInstance()
	local _, kind = IsInInstance()
	local restricted = kind == "party" or kind == "raid" or kind == "scenario"
	if C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState and Enum.AddOnRestrictionType
		and Enum.AddOnRestrictionType.Map and Enum.AddOnRestrictionState
		and C_RestrictedActions.GetAddOnRestrictionState(Enum.AddOnRestrictionType.Map) ~= Enum.AddOnRestrictionState.Inactive then
		restricted = true
	end
	if restricted == (inInstance or false) then return end
	inInstance = restricted or nil
	if restricted then
		print("Kill Counter: does not work in instances - the game hides mob names from addons here. The counts come back when you leave.")
	end
	UpdateTracker()
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ADDON_RESTRICTION_STATE_CHANGED")
events:RegisterEvent("PARTY_KILL")
events:RegisterEvent("UNIT_DIED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("MODIFIER_STATE_CHANGED")
events:SetScript("OnEvent", function(self, event, ...)
	if event == "PLAYER_LOGIN" then
		LoadSettings()
	elseif event == "PLAYER_ENTERING_WORLD" or event == "ADDON_RESTRICTION_STATE_CHANGED" then
		if me then CheckInstance() end
	elseif event == "PARTY_KILL" then
		OnKill(...)
	elseif event == "UNIT_DIED" then
		-- not counted (that would count also mobs killed by strangers); only shown in /kc debug,
		-- to see whether a death came without a PARTY_KILL
		if KillCounterDB and KillCounterDB.debug then
			local guid = ...
			local _, npcID = ParseGUID(guid)
			Debug("died:", npcID and (KillCounterDB.npcNames[npcID] or ("NPC " .. npcID)) or (IsSecret(guid) and "?" or tostring(guid)))
		end
	elseif event == "PLAYER_TARGET_CHANGED" then
		Learn("target")
	elseif event == "UPDATE_MOUSEOVER_UNIT" then
		Learn("mouseover")
	elseif event == "NAME_PLATE_UNIT_ADDED" then
		Learn(...)
	elseif event == "MODIFIER_STATE_CHANGED" then
		-- the tracker takes the mouse only while Alt is held (to be dragged)
		tracker:EnableMouse(IsAltKeyDown())
	end
end)

-- the mouseover tooltip of a mob or player in the list shows its count (also with the show tick off)
if TooltipDataProcessor and Enum and Enum.TooltipDataType then
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip, data)
		if tooltip ~= GameTooltip or not me or not data or not data.guid or IsSecret(data.guid) then return end
		local guid = data.guid
		local _, npcID = ParseGUID(guid)
		local unit = UnitTokenFromGUID and UnitTokenFromGUID(guid)
		local name = unit and FullName(UnitName(unit)) or (npcID and KillCounterDB.npcNames[npcID])
		local lname = name and name:lower()
		for _, entry in ipairs(me.list) do
			if Matches(entry, npcID, lname) then
				local count = me.counts[entry.key] or 0
				local label = entry.pattern and ("Kills (" .. DisplayName(entry) .. ")") or "Kills"
				tooltip:AddDoubleLine(label, GoalText(count, entry.goal),
					TITLE_COLOR.r, TITLE_COLOR.g, TITLE_COLOR.b, 1, 1, 1)
			end
		end
	end)
end

SLASH_KILLCOUNTER1 = "/kc"
SLASH_KILLCOUNTER2 = "/killcounter"
SlashCmdList.KILLCOUNTER = function(msg)
	if msg == "debug" then
		KillCounterDB.debug = not KillCounterDB.debug or nil
		print("Kill Counter: debug " .. (KillCounterDB.debug and "on" or "off"))
		return
	end
	-- /kc add = the target, /kc add <name or NPC ID> = that (usable in a macro)
	local cmd, rest = (msg or ""):match("^(%S*)%s*(.-)%s*$")
	if cmd:lower() == "add" then
		if rest == "" then AddTarget() else AddText(rest) end
		print("Kill Counter: " .. (message:GetText() or ""))
		return
	end
	-- /kc hide, /kc show = the "Hide" tick (usable in a macro)
	if cmd:lower() == "hide" or cmd:lower() == "show" then
		SetHidden(cmd:lower() == "hide")
		print("Kill Counter: " .. (KillCounterDB.hidden and "hidden - /kc show shows it again." or "shown."))
		return
	end
	window:SetShown(not window:IsShown())
end

---------------------------------------------------------------------------
-- NEW VERSION NOTICE (the same in all of these addons). Every copy of this addon in your guild and
-- in your group (party, raid) tells its version in a hidden addon message (players do not see
-- these). Who hears a newer one than its own gets ONE line in the chat. Who has a newer one and hears an older one tells its
-- version back, so the news reaches also those who log in later. Nothing is downloaded or run:
-- the message is read only as a version number, and the line in the chat is our own text.
-- The version is "## Version" in the .toc: raise it with every release.
---------------------------------------------------------------------------
do
	local ADDON_NAME, TITLE = "KillCounter", "Kill Counter"
	local PREFIX = "KillCounter"  -- addon message prefix (at most 16 characters)
	local REPO_URL = "https://github.com/kopfik/killcounter-forever"
	local MY_VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version")) or "0"
	local toldNewer          -- the newer version was already told in this session
	local lastSameHeard = {} -- channel -> when someone there last told the same version as ours (then we need not tell it)
	local replyQueued = {}   -- channel -> we are about to tell our version back there

	local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) end

	-- "1.10" -> { 1, 10 }; nil when it is not a version number
	local function ParseVersion(v)
		if type(v) ~= "string" or Secret(v) or #v > 15 or not v:match("^%d+[%.%d]*$") then return nil end
		local parts = {}
		for n in v:gmatch("%d+") do parts[#parts + 1] = tonumber(n) end
		return parts
	end

	-- -1 = a older than b, 0 = the same, 1 = newer
	local function CompareVersions(a, b)
		for i = 1, math.max(#a, #b) do
			local x, y = a[i] or 0, b[i] or 0
			if x ~= y then return x > y and 1 or -1 end
		end
		return 0
	end

	-- the group you are in: an instance group (dungeon finder, battleground), a raid or a party
	local function GroupChannel()
		if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
		if IsInRaid() then return "RAID" end
		if IsInGroup() then return "PARTY" end
	end

	local CHANNELS = { GUILD = true, PARTY = true, RAID = true, INSTANCE_CHAT = true } -- where we tell our version
	local lastSent = {} -- channel -> when we last told our version there (at most once a minute)
	local function SendVersion(channel)
		if not CHANNELS[channel] or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
		if lastSent[channel] and GetTime() - lastSent[channel] < 60 then return end
		lastSent[channel] = GetTime()
		pcall(C_ChatInfo.SendAddonMessage, PREFIX, "v:" .. MY_VERSION, channel)
	end

	local function OnVersionMessage(text, channel)
		if type(text) ~= "string" or Secret(text) or Secret(channel) then return end
		local theirs, mine = ParseVersion(text:match("^v:(.+)$")), ParseVersion(MY_VERSION)
		if not theirs or not mine then return end
		local cmp = CompareVersions(theirs, mine)
		if cmp > 0 and not toldNewer then
			toldNewer = true
			print(TITLE .. ": a newer version " .. table.concat(theirs, ".") .. " is out (you have " .. MY_VERSION
				.. "). Download it from " .. REPO_URL)
		elseif cmp == 0 then
			lastSameHeard[channel] = GetTime()
		elseif cmp < 0 and CHANNELS[channel] and not replyQueued[channel] and GetTime() - (lastSameHeard[channel] or 0) > 60 then
			-- they have an older one: tell ours back, after a random moment, and only when nobody
			-- else with our version has told it meanwhile (so ten players do not all answer at once)
			replyQueued[channel] = true
			local asked = GetTime()
			C_Timer.After(2 + math.random() * 8, function()
				replyQueued[channel] = nil
				if (lastSameHeard[channel] or 0) < asked then SendVersion(channel) end
			end)
		end
	end

	local versionWatch = CreateFrame("Frame")
	if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
		C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
		versionWatch:RegisterEvent("CHAT_MSG_ADDON")
		versionWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
		versionWatch:RegisterEvent("GROUP_JOINED")
	end
	versionWatch:SetScript("OnEvent", function(self, event, prefix, text, channel)
		if event == "PLAYER_ENTERING_WORLD" then
			-- once after login, when the guild is known
			self:UnregisterEvent("PLAYER_ENTERING_WORLD")
			C_Timer.After(15, function() if IsInGuild() then SendVersion("GUILD") end end)
		elseif event == "GROUP_JOINED" then
			-- joined a party or a raid: tell those in it, a moment later (when the group is known)
			C_Timer.After(5, function() SendVersion(GroupChannel()) end)
		elseif not Secret(prefix) and prefix == PREFIX then
			OnVersionMessage(text, channel)
		end
	end)
end
