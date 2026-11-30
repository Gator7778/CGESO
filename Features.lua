-----------------------------------------
-- QoL FEATURES
-- Stuck-step, bug context, bookmarks, quest-link,
-- compact preset, zone nudge, /cgpos helpers,
-- guide notes, hide-completed, wayshrine/door list.
-- Settings live in Options.lua + AddonSettings.lua (Home + LAM).
-----------------------------------------

local CGV = _G.CGV
local tinsert, tremove, ipairs, type, tostring = table.insert, table.remove, ipairs, type, tostring
local GetFrameTimeSeconds = _G.GetFrameTimeSeconds
local GetMapPlayerPosition = _G.GetMapPlayerPosition
local GetZoneNameByIndex = _G.GetZoneNameByIndex
local GetCurrentMapZoneIndex = _G.GetCurrentMapZoneIndex
local GetMapName = _G.GetMapName
local GetNumPOIs = _G.GetNumPOIs
local GetPOIInfo = _G.GetPOIInfo
local GetPOIMapInfo = _G.GetPOIMapInfo
local IsPOIWayshrine = _G.IsPOIWayshrine
local SCENE_MANAGER = _G.SCENE_MANAGER
local MAP_PIN_TYPE_POI_COMPLETE = _G.MAP_PIN_TYPE_POI_COMPLETE

local Features = {}
CGV.Features = Features

local CGPOS_HISTORY_MAX = 25

-----------------------------------------
-- PROFILE / CHAR HELPERS
-----------------------------------------

local function Profile()
	return CGV.db and CGV.db.profile
end

local function Char()
	return CGV.sv and CGV.sv.char
end

local function OptBool(name, default)
	local p = Profile()
	if not p or p[name] == nil then return default end
	return not not p[name]
end

local function OptNum(name, default)
	local p = Profile()
	if not p or p[name] == nil then return default end
	return tonumber(p[name]) or default
end

local function StripColors(s)
	if not s then return "" end
	return tostring(s):gsub("|c%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|t.-|t", "")
end

-----------------------------------------
-- 1. STUCK-STEP DETECTOR
-----------------------------------------

Features.stuckKey = nil
Features.stuckSince = nil
Features.stuckOfferedKey = nil

function Features:NotifyStepFocused()
	local guide = CGV.CurrentGuide
	local step = CGV.CurrentStep
	if not guide or not step then
		self.stuckKey = nil
		self.stuckSince = nil
		self:UpdateNoteBadge()
		return
	end
	local key = (guide.title or "?") .. "#" .. tostring(step.num)
	if key ~= self.stuckKey then
		self.stuckKey = key
		self.stuckSince = GetFrameTimeSeconds()
	end
	-- Named Collect: credit crystals already in the quest-item bag (Dwarven Crystal).
	if self.SyncNamedCollectFromHeld then
		self:SyncNamedCollectFromHeld()
	end
	-- Boss essence (81/85): re-check held quest tools when the step focuses.
	if self.SyncBossEssenceFromHeld then
		self:SyncBossEssenceFromHeld()
	end
	self:UpdateNoteBadge()
end

function Features:CheckStuckStep()
	if not OptBool("stuckstep", true) then return end
	if not (CGV.Frame and CGV.Frame:IsShown()) then return end
	if not CGV.CurrentGuide or not CGV.CurrentStep then return end
	if CGV.pause or CGV.fastforward then return end

	local key = (CGV.CurrentGuide.title or "?") .. "#" .. tostring(CGV.CurrentStep.num)
	if key ~= self.stuckKey then
		self:NotifyStepFocused()
		return
	end
	if self.stuckOfferedKey == key then return end

	local minutes = OptNum("stuckstep_minutes", 10)
	if minutes < 1 then minutes = 1 end
	local since = self.stuckSince or GetFrameTimeSeconds()
	if (GetFrameTimeSeconds() - since) < (minutes * 60) then return end

	self.stuckOfferedKey = key
	self:ShowStuckPopup()
end

function Features:ShowStuckPopup()
	local step = CGV.CurrentStep
	local guide = CGV.CurrentGuide
	if not step or not guide then return end

	local popup = self.StuckPopup
	if popup and popup.IsModalTopLevel and popup:IsModalTopLevel() then
		popup:Hide()
		self.StuckPopup = nil
		popup = nil
	end
	if not popup then
		popup = CGV.Popup:New("CGESO_StuckStep_Overlay",nil,true)
		popup:EnableGuideViewerAnchor()
		popup.OnAccept = function()
			-- Mark done / skip this step.
			if CGV.SkipStep then
				CGV:SkipStep(true)
			end
		end
		popup.OnDecline = function()
			-- Stay; do not re-offer until the step changes.
		end
		self.StuckPopup = popup
	elseif popup.EnableGuideViewerAnchor then
		popup:EnableGuideViewerAnchor()
	end

	local stepText = ""
	if step.goals then
		for _, goal in ipairs(step.goals) do
			if goal and goal.GetText then
				local t = StripColors(goal:GetText())
				if t ~= "" then
					stepText = stepText .. (stepText ~= "" and "\n" or "") .. t
				end
			end
		end
	end
	if stepText == "" then stepText = "(no step text)" end

	local mins = OptNum("stuckstep_minutes", 10)
	popup:SetText(
		("You've been on this step for %d+ minutes."):format(mins),
		("Step %s — %s"):format(tostring(step.num), guide.title_short or guide.title or "?"),
		stepText .. "\n\nAccept = skip / mark done. Decline = stay."
	)
	popup:Show()
end

-----------------------------------------
-- 2. BUG REPORT CONTEXT / NOTES
-----------------------------------------

function Features:BuildStepTextBlock()
	local step = CGV.CurrentStep
	if not step then return "STEP TEXT: (none)\n" end
	local lines = { ("STEP NUMBER: %s"):format(tostring(step.num)), "STEP TEXT:" }
	if step.goals then
		for i, goal in ipairs(step.goals) do
			local t = goal.GetText and StripColors(goal:GetText()) or ""
			tinsert(lines, ("  %d. %s"):format(i, t ~= "" and t or "(empty)"))
		end
	else
		tinsert(lines, "  (no goals)")
	end
	return table.concat(lines, "\n") .. "\n"
end

function Features:GetBugNotes()
	local char = Char()
	return (char and char.bugnotes) or ""
end

function Features:SetBugNotes(text)
	local char = Char()
	if not char then return end
	char.bugnotes = text or ""
end

-----------------------------------------
-- PER-GUIDE NOTES
-----------------------------------------

function Features:GetGuideNotesTable()
	local char = Char()
	if not char then return {} end
	if type(char.guidenotes) ~= "table" then
		char.guidenotes = {}
	end
	return char.guidenotes
end

function Features:GetGuideNote(guideTitle)
	guideTitle = guideTitle or (CGV.CurrentGuide and CGV.CurrentGuide.title)
	if not guideTitle then return "" end
	local notes = self:GetGuideNotesTable()
	local entry = notes[guideTitle]
	if type(entry) == "table" then
		return entry.text or "", entry.step
	end
	return entry or "", nil
end

function Features:SetGuideNote(text, guideTitle, stepNum)
	guideTitle = guideTitle or (CGV.CurrentGuide and CGV.CurrentGuide.title)
	stepNum = stepNum or (CGV.CurrentStep and CGV.CurrentStep.num)
	if not guideTitle then
		if CGV.Print then CGV:Print("No guide for notes.") end
		return false
	end
	local notes = self:GetGuideNotesTable()
	text = text or ""
	if text == "" then
		notes[guideTitle] = nil
	else
		notes[guideTitle] = { text = text, step = stepNum }
	end
	if CGV.Print then
		CGV:Print(text == "" and ("Cleared note for %s"):format(guideTitle)
			or ("Saved note for %s (step %s)"):format(guideTitle, tostring(stepNum or "?")))
	end
	self:UpdateNoteBadge()
	return true
end

-- Edit via dump box (avoids EditBox inside ResizeToFit popups).
function Features:PromptGuideNote()
	local guide = CGV.CurrentGuide
	if not guide then
		if CGV.Print then CGV:Print("Load a guide first.") end
		return
	end
	local existing = self:GetGuideNote(guide.title)
	local starter = existing ~= "" and existing or ""
	local header = ("-- Guide note for: %s\n-- Print to Chat → copy, then run:\n-- /cgv note <your text>\n\n"):format(guide.title_short or guide.title)
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(header .. starter, "Guide note — copy text, then /cgv note …")
	end
	if CGV.Print then
		CGV:Print("Edit the note dump, copy your text, then: /cgv note your text here")
	end
end

function Features:BuildGuideNoteBlock()
	local guide = CGV.CurrentGuide
	if not guide then return "" end
	local text, step = self:GetGuideNote(guide.title)
	if not text or text == "" then return "" end
	return ("GUIDE NOTE (step %s):\n%s\n\n"):format(tostring(step or "?"), text)
end

-----------------------------------------
-- 3. BOOKMARKS / RESUME
-----------------------------------------

function Features:GetBookmarks()
	local char = Char()
	if not char then return {} end
	if type(char.bookmarks) ~= "table" then
		char.bookmarks = {}
	end
	return char.bookmarks
end

function Features:SetBookmark(guideTitle, stepNum)
	if not OptBool("bookmarks", true) then
		if CGV.Print then CGV:Print("Bookmarks are disabled in settings.") end
		return false
	end
	guideTitle = guideTitle or (CGV.CurrentGuide and CGV.CurrentGuide.title)
	stepNum = stepNum or (CGV.CurrentStep and CGV.CurrentStep.num)
	if not guideTitle or not stepNum then
		if CGV.Print then CGV:Print("No guide/step to bookmark.") end
		return false
	end
	local marks = self:GetBookmarks()
	marks[guideTitle] = tonumber(stepNum) or 1
	if CGV.Print then
		CGV:Print(("Bookmarked step %d in %s"):format(marks[guideTitle], guideTitle))
	end
	return true
end

function Features:ClearBookmark(guideTitle)
	guideTitle = guideTitle or (CGV.CurrentGuide and CGV.CurrentGuide.title)
	if not guideTitle then return end
	local marks = self:GetBookmarks()
	marks[guideTitle] = nil
	if CGV.Print then CGV:Print(("Cleared bookmark for %s"):format(guideTitle)) end
end

function Features:ResumeBookmark(guideTitle)
	if not OptBool("bookmarks", true) then
		if CGV.Print then CGV:Print("Bookmarks are disabled in settings.") end
		return false
	end
	guideTitle = guideTitle or (CGV.CurrentGuide and CGV.CurrentGuide.title)
	if not guideTitle then
		if CGV.Print then CGV:Print("No guide to resume.") end
		return false
	end
	local marks = self:GetBookmarks()
	local step = marks[guideTitle]
	if not step then
		if CGV.Print then CGV:Print(("No bookmark for %s"):format(guideTitle)) end
		return false
	end
	if CGV.CurrentGuide and CGV.CurrentGuide.title == guideTitle then
		CGV:FocusStep(step)
	else
		CGV:SetGuide(guideTitle, step)
	end
	if CGV.Print then
		CGV:Print(("Resumed %s at step %d"):format(guideTitle, step))
	end
	return true
end

-----------------------------------------
-- 4. QUEST LINK → JOURNAL
-----------------------------------------

function Features:FindQuestNameFromStep(step)
	step = step or CGV.CurrentStep
	if not step or not step.goals then return nil end
	for _, goal in ipairs(step.goals) do
		if goal.quest and goal.quest ~= "" then
			return goal.quest
		end
	end
end

function Features:OpenQuestInJournal(questName)
	if not OptBool("questlink", true) then return false end
	questName = questName or self:FindQuestNameFromStep()
	if not questName or questName == "" then
		if CGV.Print then CGV:Print("No quest name on this step.") end
		return false
	end

	local journalIndex = CGV.Quests and CGV.Quests:FindQuest(questName)
	if not journalIndex then
		if CGV.Print then
			CGV:Print(("Quest \"%s\" is not in your journal."):format(questName))
		end
		return false
	end

	-- Open journal if possible, then focus / assist the quest.
	if SCENE_MANAGER and SCENE_MANAGER.Show then
		pcall(function() SCENE_MANAGER:Show("questJournal") end)
	end

	local qj = _G.QUEST_JOURNAL_KEYBOARD or _G.QUEST_JOURNAL_MANAGER or _G.ZO_QuestJournal_Keyboard
	if qj then
		if type(qj.FocusQuestWithIndex) == "function" then
			pcall(function() qj:FocusQuestWithIndex(journalIndex) end)
		elseif type(qj.SelectQuest) == "function" then
			pcall(function() qj:SelectQuest(journalIndex) end)
		end
	end

	local tracker = _G.FOCUSED_QUEST_TRACKER or _G.QUEST_TRACKER
	if tracker and type(tracker.ForceAssist) == "function" then
		pcall(function() tracker:ForceAssist(journalIndex) end)
	elseif type(_G.SetAssistedQuestByIndex) == "function" then
		pcall(function() _G.SetAssistedQuestByIndex(journalIndex) end)
	end

	if CGV.Print then
		CGV:Print(("Opened journal for \"%s\"."):format(questName))
	end
	return true
end

-----------------------------------------
-- 5. COMPACT VIEWER PRESET
-----------------------------------------

function Features:ApplyCompactPreset()
	local p = Profile()
	if not p then return end
	p.numStepShow = 1
	p.fontsize = 11
	p.fontsecsize = 9

	-- Sync Home option widgets if present.
	if CGV.db and CGV.db.GetOptionObject then
		for _, name in ipairs({ "numStepShow", "fontsize", "fontsecsize" }) do
			local opt = CGV.db:GetOptionObject(name)
			if opt then
				if opt.frame and opt.frame.SetValue then
					opt.frame:SetValue(p[name])
				elseif opt.SetValue then
					opt:SetValue(p[name])
				end
			end
		end
	end

	if CGV.Viewer then
		if CGV.Viewer.Update then CGV.Viewer:Update(true) end
		if CGV.Viewer.ResizeToFitSteps then CGV.Viewer:ResizeToFitSteps() end
	end
	if CGV.PopupHandler and CGV.PopupHandler.SyncLiveSettings then
		CGV.PopupHandler:SyncLiveSettings()
	end
	if CGV.Print then
		CGV:Print("Compact viewer preset applied (1 step, smaller text).")
	end
end

-----------------------------------------
-- 6. ZONE-CHANGE SOFT NUDGE
-----------------------------------------

Features._lastNudgeZone = nil
Features._nudgeCooldownUntil = 0

local function GuideMatchesZone(guide, zoneLower)
	if not guide or zoneLower == "" then return false end
	local title = (guide.title or ""):lower()
	local short = (guide.title_short or ""):lower()
	return title:find(zoneLower, 1, true) or short:find(zoneLower, 1, true)
end

local function IsMidChapter()
	local guide = CGV.CurrentGuide
	if not guide then return false end
	local pct = nil
	if guide.GetCompletion then
		local ok, result = pcall(function()
			local s, _, comp = guide:GetCompletion()
			return tonumber(comp) or (type(s) == "string" and tonumber(s:match("(%d+)"))) or nil
		end)
		if ok then pct = result end
	end
	if not pct then
		local n = CGV.CurrentStepNum or 1
		local total = guide.steps and #guide.steps or 1
		if total <= 1 then return false end
		pct = (n / total) * 100
	end
	return pct > 5 and pct < 95
end

function Features:IsQuietMode()
	return OptBool("quiet_mode", false)
end

function Features:MaybeZoneNudge()
	if self:IsQuietMode() then return end
	if not OptBool("zone_nudge", true) then return end
	if not (CGV.Frame and CGV.Frame:IsShown()) then return end
	if GetFrameTimeSeconds() < (self._nudgeCooldownUntil or 0) then return end

	local zone = GetZoneNameByIndex(GetCurrentMapZoneIndex()) or ""
	local zoneLower = zone:lower()
	if zoneLower == "" then return end
	if self._lastNudgeZone == zoneLower then return end

	local cur = CGV.CurrentGuide
	if cur and GuideMatchesZone(cur, zoneLower) then
		self._lastNudgeZone = zoneLower
		return
	end

	-- Soft: don't interrupt mid-chapter progress on another guide.
	if cur and IsMidChapter() then
		return
	end

	local best = CGV.GetBestSuggestedGuide and CGV:GetBestSuggestedGuide()
	if not best then return end
	if cur and best.title == cur.title then
		self._lastNudgeZone = zoneLower
		return
	end
	if not GuideMatchesZone(best, zoneLower) then
		-- Best isn't for this zone — still ok if title matches zone string via GetBest.
		-- Only nudge when best looks like this zone.
		return
	end

	local ignored = (CGV.db and CGV.db.char and CGV.db.char.ignoredguides) or {}
	if ignored[best.title] then return end
	if self.IsSuggestionSnoozed and self:IsSuggestionSnoozed(best.title) then return end

	self._lastNudgeZone = zoneLower
	self._nudgeCooldownUntil = GetFrameTimeSeconds() + 120
	self:ShowZoneNudgePopup(best, zone)
end

function Features:ShowZoneNudgePopup(guide, zone)
	local popup = self.ZoneNudgePopup
	if popup and popup.IsModalTopLevel and popup:IsModalTopLevel() then
		popup:Hide()
		self.ZoneNudgePopup = nil
		popup = nil
	end
	if not popup then
		popup = CGV.Popup:New("CGESO_ZoneNudge_Overlay",nil,true)
		popup:EnableGuideViewerAnchor()
		popup.OnAccept = function(me)
			me._suggestHandled = true
			if me.guide then
				CGV:SetGuide(CGV.GetPreferredGuideVariant and CGV:GetPreferredGuideVariant(me.guide) or me.guide)
			end
		end
		popup.OnDecline = function(me)
			me._suggestHandled = true
			if me.guide and me.guide.title then
				Features:SnoozeSuggestion(me.guide.title)
			end
		end
		self.ZoneNudgePopup = popup
	elseif popup.EnableGuideViewerAnchor then
		popup:EnableGuideViewerAnchor()
	end
	popup.guide = guide
	popup._suggestHandled = nil
	if popup.declinebutton then
		popup.declinebutton:SetText(CGV.L and CGV.L['static_notnow'] or "Not now")
		if popup.declinebutton.ResizeToPerfect then popup.declinebutton:ResizeToPerfect() end
	end
	popup:SetText(
		"You're in a different zone.",
		guide.title_short or guide.title or "?",
		("Load the %s guide?\nNot now = snooze. Close keeps your current guide."):format(zone or "this zone")
	)
	popup:Show()
end

function Features:OnZoneChanged()
	-- Defer slightly so map/zone APIs settle.
	if self._zoneNudgePending then return end
	self._zoneNudgePending = true
	_G.zo_callLater(function()
		self._zoneNudgePending = false
		self:MaybeZoneNudge()
		self:MaybeExtrasNudge()
	end, 1500)
end

-----------------------------------------
-- 7. AUTHORING: /cgpos HISTORY + TEMPLATE
-----------------------------------------

Features.cgposHistory = Features.cgposHistory or {}

function Features:RecordCgpos(entry)
	if type(entry) ~= "string" or entry == "" then return end
	tinsert(self.cgposHistory, 1, {
		time = GetFrameTimeSeconds(),
		text = entry,
	})
	while #self.cgposHistory > CGPOS_HISTORY_MAX do
		tremove(self.cgposHistory)
	end
end

function Features:PrintCgposHistory()
	if #self.cgposHistory == 0 then
		d("|cfd5b02/cgpos history:|r no entries yet. Run |cffffff/cgpos|r or |cffffff/cgpos gps|r first.")
		return
	end
	d(("|cfd5b02/cgpos history|r (%d):"):format(#self.cgposHistory))
	for i, e in ipairs(self.cgposHistory) do
		d(("|cffaa55#%d|r %s"):format(i, e.text:gsub("\n", " · ")))
	end
end

function Features:BuildStepTemplate()
	local map = (CGV.Pointer and CGV.Pointer.GetMapTex and CGV.Pointer:GetMapTex()) or "?"
	local x, y = GetMapPlayerPosition("player")
	x = (x or 0) * 100
	y = (y or 0) * 100
	local zone = GetZoneNameByIndex(GetCurrentMapZoneIndex()) or GetMapName() or ""
	local lines = {
		("step\t\t-- %s"):format(zone),
		("\tgoto %s %.2f,%.2f"):format(map, x, y),
		("\ttalk "),
		("\taccept "),
		("\tturnin "),
	}
	return table.concat(lines, "\n")
end

function Features:CopyStepTemplate()
	local text = self:BuildStepTemplate()
	self:RecordCgpos("template:\n" .. text)
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(text, "Step template (Print to Chat)")
	else
		d("|cfd5b02Step template:|r")
		d(text)
	end
	return text
end

-- One pasteable pack: goto line + MapData-style offsets (for authoring / Solstice fixes).
function Features:CopyMapDataPack()
	local Pointer = CGV.Pointer
	local GPS = _G.LibGPS3
	local tex = Pointer and Pointer.GetMapTex and Pointer:GetMapTex() or "?"
	local x, y = GetMapPlayerPosition("player")
	x = (x or 0) * 100
	y = (y or 0) * 100
	local offsetX, offsetY, scaleX = 0, 0, 0
	local gps = GPS and GPS.GetCurrentMapMeasurement and GPS:GetCurrentMapMeasurement()
	if gps then
		offsetX = gps.GetOffset and select(1, gps:GetOffset()) or gps.offsetX or 0
		offsetY = gps.GetOffset and select(2, gps:GetOffset()) or gps.offsetY or 0
		scaleX = gps.GetScale and select(1, gps:GetScale()) or gps.scaleX or 0
	end
	local zone = GetZoneNameByIndex(GetCurrentMapZoneIndex()) or GetMapName() or ""
	local lines = {
		("-- MapData / guide pack: %s"):format(zone),
		("-- DDS / tex: %s"):format(tex),
		("goto %s %.2f,%.2f"):format(tex, x, y),
		("xoffset = %.19f"):format(offsetX),
		("yoffset = %.19f"):format(offsetY),
		("scale = %.19f"):format(scaleX),
		(""),
		self:BuildStepTemplate(),
	}
	local text = table.concat(lines, "\n")
	self:RecordCgpos("pack:\n" .. text)
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(text, "MapData pack (Print to Chat)")
	else
		d(text)
	end
	return text
end

-----------------------------------------
-- WAYSHRINE / DOOR LIST (Creator; Solstice-safe)
-- Lists POIs from the live zone API instead of the
-- guide `wayshrine Name` matcher (which fails in some zones).
-----------------------------------------

function Features:ListZoneWayshrinesAndDoors()
	local zid = GetCurrentMapZoneIndex()
	if not zid or zid <= 0 then
		d("|cfd5b02POI list:|r no zone index yet — open the map once.")
		return
	end
	local zone = GetZoneNameByIndex(zid) or GetMapName() or "?"
	local tex = (CGV.Pointer and CGV.Pointer.GetMapTex and CGV.Pointer:GetMapTex()) or "?"
	local num = GetNumPOIs and GetNumPOIs(zid) or 0
	local lines = {
		("-- POIs for %s (zoneIndex %d) tex=%s"):format(zone, zid, tex),
		("-- Use these names/indexes when `wayshrine Name` fails (e.g. Solstice)."),
		("-- Click a line format below into your guide, or goto from /cgpos pack."),
	}
	local shrines, doors = {}, {}
	for i = 1, num do
		local name = GetPOIInfo(zid, i)
		if name and name ~= "" then
			local _, _, pinType = GetPOIMapInfo(zid, i, true)
			local done = (pinType == MAP_PIN_TYPE_POI_COMPLETE)
			local lower = name:lower()
			local isShrine = (IsPOIWayshrine and IsPOIWayshrine(zid, i))
				or lower:find("wayshrine", 1, true)
			local isDoor = lower:find("door", 1, true) or lower:find("entrance", 1, true) or lower:find("portal", 1, true)
			local row = ("  [%d] %s%s%s"):format(
				i,
				name,
				isShrine and "  |c88ff88(wayshrine)|r" or "",
				done and "  |cffaa55[discovered]|r" or "  |caaaaaa[undiscovered]|r"
			)
			local plain = ("-- POI %d: %s%s"):format(i, name, isShrine and " (wayshrine)" or "")
			if isShrine then
				tinsert(shrines, row)
				tinsert(lines, ("wayshrine %s"):format(name:gsub("%s+Wayshrine%s*$", ""):gsub("^%s+", ""):gsub("%s+$", "")))
				tinsert(lines, plain)
			elseif isDoor then
				tinsert(doors, row)
				tinsert(lines, plain)
			end
		end
	end

	d(("|cfd5b02POIs in %s|r (zoneIndex %d, %d pins) — scrollable dump window"):format(zone, zid, num))
	if #shrines == 0 then
		d("|c88ff88Wayshrines:|r (none flagged IsPOIWayshrine — see full index in dump)")
	else
		d(("|c88ff88Wayshrines:|r %d (see dump window)"):format(#shrines))
	end

	-- Full index lives in the scrollable dump (not chat-only).
	tinsert(lines, "")
	tinsert(lines, "-- All POIs (index = GetPOIInfo):")
	for i = 1, num do
		local name = GetPOIInfo(zid, i)
		if name and name ~= "" then
			local lower = name:lower()
			local isShrine = (IsPOIWayshrine and IsPOIWayshrine(zid, i))
				or lower:find("wayshrine", 1, true)
			local _, _, pinType = GetPOIMapInfo(zid, i, true)
			local done = (pinType == MAP_PIN_TYPE_POI_COMPLETE)
			tinsert(lines, ("  %3d  %s%s%s"):format(
				i,
				name,
				isShrine and "  [WS]" or "",
				done and "  done" or ""
			))
		end
	end

	local dump = table.concat(lines, "\n")
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(dump, "Zone POIs (scroll + Print to Chat)")
	end
	return dump
end

function Features:FormatCgposDump(kind)
	local Pointer = CGV.Pointer
	local GPS = _G.LibGPS3
	local tex = Pointer and Pointer.GetMapTex and Pointer:GetMapTex() or "?"
	local x, y = GetMapPlayerPosition("player")
	x = (x or 0) * 100
	y = (y or 0) * 100

	local offsetX, offsetY, scaleX = 0, 0, 0
	local gps = GPS and GPS.GetCurrentMapMeasurement and GPS:GetCurrentMapMeasurement()
	if gps then
		offsetX = gps.GetOffset and select(1, gps:GetOffset()) or gps.offsetX or 0
		offsetY = gps.GetOffset and select(2, gps:GetOffset()) or gps.offsetY or 0
		scaleX = gps.GetScale and select(1, gps:GetScale()) or gps.scaleX or 0
	elseif Pointer and Pointer.Zones and Pointer.Zones[tex] then
		local Z = Pointer.Zones[tex]
		offsetX = Z.xoffset or 0
		offsetY = Z.yoffset or 0
		scaleX = Z.scale or 0
	end

	if kind == "gps" then
		return ("%s\nxoffset=%.19f\nyoffset=%.19f\nscale=%.19f\npos=%.2f,%.2f"):format(
			tex, offsetX, offsetY, scaleX, x, y)
	end
	local Z = Pointer and Pointer.Zones and Pointer.Zones[tex]
	return ("%s\nxoffset=%.19f\nyoffset=%.19f\nscale=%.19f\npos=%.2f,%.2f"):format(
		tex,
		Z and Z.xoffset or offsetX,
		Z and Z.yoffset or offsetY,
		scaleX,
		x, y)
end

-----------------------------------------
-- SUGGESTION SNOOZE ("Not now")
-----------------------------------------

Features.suggestionSnooze = Features.suggestionSnooze or {}

function Features:SnoozeSuggestion(title, seconds)
	if not title then return end
	seconds = seconds or (OptNum("suggest_snooze_minutes", 30) * 60)
	if seconds < 60 then seconds = 60 end
	self.suggestionSnooze = self.suggestionSnooze or {}
	self.suggestionSnooze[title] = GetFrameTimeSeconds() + seconds
	d(("|cfd5b02CGESO:|r snoozed suggestion for %d min — %s"):format(
		math.floor(seconds / 60 + 0.5), tostring(title)))
end

function Features:IsSuggestionSnoozed(title)
	if not title then return false end
	local untilT = self.suggestionSnooze and self.suggestionSnooze[title]
	if not untilT then return false end
	if GetFrameTimeSeconds() >= untilT then
		self.suggestionSnooze[title] = nil
		return false
	end
	return true
end

-----------------------------------------
-- UNDO LAST SKIP / MARK DONE
-----------------------------------------

function Features:RecordUndoPoint()
	local guide = CGV.CurrentGuide
	local step = CGV.CurrentStep
	if not guide or not step then return end
	self.undoPoint = {
		title = guide.title,
		step = step.num,
	}
end

function Features:UndoLastSkip()
	local u = self.undoPoint
	if not u or not u.title or not u.step then
		d("|cfd5b02CGESO:|r nothing to undo.")
		return
	end
	self.undoPoint = nil
	if CGV.SetGuide then
		CGV:SetGuide(u.title, u.step)
		d(("|cfd5b02CGESO:|r restored step %s"):format(tostring(u.step)))
	end
end

-----------------------------------------
-- IN-GUIDE STEP SEARCH
-----------------------------------------

function Features:SearchCurrentGuide(query)
	query = tostring(query or ""):match("^%s*(.-)%s*$") or ""
	if query == "" then
		d("|cfd5b02/cgv find <text>|r — search the current guide.")
		return
	end
	local guide = CGV.CurrentGuide
	if not guide or not guide.steps then
		d("|cfd5b02CGESO:|r no current guide.")
		return
	end
	local q = query:lower()
	local hits = {}
	for i, step in ipairs(guide.steps) do
		local blob = ""
		if step.goals then
			for _, goal in ipairs(step.goals) do
				if goal then
					if goal.GetText then blob = blob .. " " .. StripColors(goal:GetText()) end
					if goal.quest then blob = blob .. " " .. tostring(goal.quest) end
					if goal.wayshrine then blob = blob .. " " .. tostring(goal.wayshrine) end
					if goal.action then blob = blob .. " " .. tostring(goal.action) end
				end
			end
		end
		if blob:lower():find(q, 1, true) then
			local preview = StripColors(blob):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
			if #preview > 90 then preview = preview:sub(1, 87) .. "…" end
			tinsert(hits, { num = i, preview = preview })
		end
	end
	if #hits == 0 then
		d(("|cfd5b02CGESO find:|r no steps matching \"%s\""):format(query))
		return
	end
	local lines = { ("-- Find \"%s\" in %s (%d hits)"):format(
		query, guide.title_short or guide.title or "?", #hits) }
	d(("|cfd5b02CGESO find:|r %d hit(s) — /cgv step N to jump"):format(#hits))
	for _, h in ipairs(hits) do
		d(("  |cffffff%d|r  %s"):format(h.num, h.preview))
		tinsert(lines, ("%d  %s"):format(h.num, h.preview))
		if #lines > 60 then
			tinsert(lines, "…truncated")
			break
		end
	end
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(table.concat(lines, "\n"), "Guide find (Print to Chat)")
	end
end

function Features:JumpToStepNum(num)
	num = tonumber(num)
	if not num then
		d("|cfd5b02/cgv step <number>|r")
		return
	end
	local guide = CGV.CurrentGuide
	if not guide or not guide.steps or not guide.steps[num] then
		d("|cfd5b02CGESO:|r invalid step.")
		return
	end
	self:RecordUndoPoint()
	if CGV.FocusStep then
		CGV:FocusStep(guide.steps[num])
	elseif CGV.SetGuide then
		CGV:SetGuide(guide, num)
	end
end

-----------------------------------------
-- COPY CURRENT STEP (AUTHORING)
-----------------------------------------

function Features:CopyCurrentStep()
	local guide = CGV.CurrentGuide
	local step = CGV.CurrentStep
	if not step then
		d("|cfd5b02CGESO:|r no current step.")
		return
	end
	local lines = {
		("-- Current step %s — %s"):format(
			tostring(step.num),
			guide and (guide.title_short or guide.title) or "?"),
		"step",
	}
	if step.goals then
		for _, goal in ipairs(step.goals) do
			if goal then
				local action = goal.action or ""
				local text = goal.GetText and StripColors(goal:GetText()) or ""
				if action == "goto" and goal.map and goal.x and goal.y then
					tinsert(lines, ("goto %s %.2f,%.2f"):format(
						goal.map, goal.x * 100, goal.y * 100))
				elseif action == "wayshrine" and goal.wayshrine then
					tinsert(lines, ("wayshrine %s"):format(goal.wayshrine))
				elseif action ~= "" and text ~= "" then
					tinsert(lines, ("-- %s: %s"):format(action, text))
				elseif text ~= "" then
					tinsert(lines, ("-- %s"):format(text))
				end
			end
		end
	end
	local text = table.concat(lines, "\n")
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(text, "Current step (Print to Chat)")
	else
		d(text)
	end
	return text
end

-----------------------------------------
-- ESOUI GALLERY CHECKLIST
-----------------------------------------

function Features:ShowGalleryChecklist()
	local text = table.concat({
		"ESOUI gallery export checklist",
		"",
		"1. Capture full in-game screenshots (not cropped UI-only).",
		"2. Export as PNG, stretch-fill to exactly 799×498.",
		"3. No side bars, letterboxing, or black pillars.",
		"4. Prefer Guide Viewer, Home, Settings, waypoint, and zone shots.",
		"5. Upload on ESOUI when bumping the addon version.",
		"",
		"Preference: stretch-fill 799×498 PNG — no side bars.",
	}, "\n")
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(text, "ESOUI gallery checklist")
	end
	d("|cfd5b02CGESO:|r ESOUI gallery — 799×498 stretch-fill PNG, no side bars.")
	return text
end

-----------------------------------------
-- CLEAR IGNORED GUIDES
-----------------------------------------

function Features:ListIgnoredGuides()
	local ignored = (CGV.db and CGV.db.char and CGV.db.char.ignoredguides) or {}
	local lines = { "-- Ignored guides (Close-X forever on suggestions)" }
	local n = 0
	for title, v in pairs(ignored) do
		if v then
			n = n + 1
			tinsert(lines, title)
			d(("  |cffffff%s|r"):format(tostring(title)))
		end
	end
	if n == 0 then
		d("|cfd5b02CGESO:|r no ignored guides.")
		tinsert(lines, "(none)")
	else
		d(("|cfd5b02CGESO:|r %d ignored — /cgv unignore or Clear ignored guides"):format(n))
	end
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(table.concat(lines, "\n"), "Ignored guides")
	end
end

function Features:ClearIgnoredGuides()
	if not (CGV.db and CGV.db.char) then return end
	CGV.db.char.ignoredguides = {}
	d("|cfd5b02CGESO:|r cleared ignored guides.")
end

function Features:UnignoreGuide(title)
	title = tostring(title or ""):match("^%s*(.-)%s*$") or ""
	if title == "" then
		self:ListIgnoredGuides()
		return
	end
	local ignored = CGV.db and CGV.db.char and CGV.db.char.ignoredguides
	if ignored and ignored[title] then
		ignored[title] = nil
		d(("|cfd5b02CGESO:|r unignored %s"):format(title))
	else
		-- fuzzy: match short name
		local hit
		if ignored then
			for t, v in pairs(ignored) do
				if v and (t == title or (tostring(t):lower():find(title:lower(), 1, true))) then
					ignored[t] = nil
					hit = t
					break
				end
			end
		end
		if hit then
			d(("|cfd5b02CGESO:|r unignored %s"):format(hit))
		else
			d("|cfd5b02CGESO:|r not found in ignored list.")
		end
	end
end

-----------------------------------------
-- STEP HISTORY RING
-----------------------------------------

local STEP_HISTORY_MAX = 20
Features.stepHistory = Features.stepHistory or {}

function Features:PushStepHistory(guideTitle, stepNum)
	if not guideTitle or not stepNum then return end
	self.stepHistory = self.stepHistory or {}
	local last = self.stepHistory[1]
	if last and last.title == guideTitle and last.step == stepNum then
		return
	end
	tinsert(self.stepHistory, 1, { title = guideTitle, step = stepNum })
	while #self.stepHistory > STEP_HISTORY_MAX do
		tremove(self.stepHistory)
	end
end

function Features:StepHistoryBack()
	local h = self.stepHistory
	if not h or #h < 2 then
		d("|cfd5b02CGESO:|r no earlier step in history.")
		return
	end
	-- [1] is current; jump to [2] and rotate
	local prev = h[2]
	tremove(h, 1)
	if CGV.SetGuide then
		CGV:SetGuide(prev.title, prev.step)
		d(("|cfd5b02CGESO:|r history → step %s"):format(tostring(prev.step)))
	end
end

function Features:PrintStepHistory()
	local h = self.stepHistory or {}
	d(("|cfd5b02CGESO step history|r (%d) — /cgv back"):format(#h))
	for i, e in ipairs(h) do
		d(("  %d. step %s — %s"):format(i, tostring(e.step), tostring(e.title)))
		if i >= 12 then break end
	end
end

-----------------------------------------
-- MQO ↔ FULL JUMP
-----------------------------------------

function Features:SwitchGuideStyle()
	local cur = CGV.CurrentGuide
	if not cur or not CGV.GetGuideStylePair then
		d("|cfd5b02CGESO:|r no current guide.")
		return
	end
	local fullGuide, mqoGuide = CGV:GetGuideStylePair(cur)
	if not fullGuide or not mqoGuide then
		d("|cfd5b02CGESO:|r no Full/MQO pair for this guide.")
		return
	end
	local target = (cur == mqoGuide or (cur.title and mqoGuide.title and cur.title == mqoGuide.title))
		and fullGuide or mqoGuide
	-- Prefer same step number when possible; else step 1.
	local stepNum = (CGV.CurrentStep and CGV.CurrentStep.num) or 1
	if target.steps and not target.steps[stepNum] then
		stepNum = 1
	end
	self:RecordUndoPoint()
	CGV:SetGuide(target, stepNum)
	d(("|cfd5b02CGESO:|r switched to %s (step %s)"):format(
		target.title_short or target.title or "?", tostring(stepNum)))
end

-----------------------------------------
-- DOOR / PORTAL NEARBY ASSIST
-----------------------------------------

-- Strip colors / underscores / apostrophes so "Eagle's Strand" matches live text.
local function NormDoorPlace(s)
	s = StripColors(s or ""):lower()
		:gsub("_(.-)_", "%1")
		:gsub("['’`´]", "")
		:match("^%s*(.-)%s*$") or ""
	return s
end

local function ExtractOpenPlace(needle)
	local raw = NormDoorPlace(needle)
	local want = raw
		:gsub("^%s*'", "")
		:gsub("^%s*open%s+", "")
		:gsub("^%s*enter%s+", "")
		:gsub("^%s*climb%s+", "")
		:gsub("^%s*unlock%s+", "")
		:gsub("^%s*use%s+", "")
		:gsub("^%s*approach%s+", "")
		:match("^%s*(.-)%s*$") or ""
	-- Strip trailing door/portal/gate/entrance only when a real place name remains
	-- (Open Eagle's Strand Door → eagles strand). Keep short object names intact
	-- so reticle "Cell Door" / "E Open" matches guide 'Open _Cell Door_' exactly —
	-- jail/cell doors are normal Open doors (CLIENT_INTERACT), not loading portals.
	local stripped = want
		:gsub("%s+door%s*$", "")
		:gsub("%s+portal%s*$", "")
		:gsub("%s+entrance%s*$", "")
		:gsub("%s+gate%s*$", "")
		:match("^%s*(.-)%s*$") or ""
	if #stripped >= 5 then
		want = stripped
	elseif want == "" and raw:find("portal", 1, true) then
		want = "portal"
	elseif want == "" and raw:find("door", 1, true) then
		want = "door"
	end
	-- else keep want with door/gate (e.g. "cell door")
	return want
end

Features.doorArmedGoal = nil
Features.doorArmedAt = nil
Features.examineArmedGoal = nil
Features.takeArmedGoal = nil
Features.activateArmedGoal = nil
Features.destroyArmedGoal = nil

local function PlaceNameMatchesWant(place, want)
	if not place or place == "" or not want or want == "" then return false end
	if place == want then return true end
	if #want >= 4 and place:find(want, 1, true) then return true end
	if #place >= 4 and want:find(place, 1, true) then return true end
	-- Cell Door ↔ cell (either side still carrying door/gate/portal).
	local placeBase = place:gsub("%s+door%s*$", ""):gsub("%s+gate%s*$", "")
		:gsub("%s+portal%s*$", ""):gsub("%s+entrance%s*$", "")
		:match("^%s*(.-)%s*$") or ""
	local wantBase = want:gsub("%s+door%s*$", ""):gsub("%s+gate%s*$", "")
		:gsub("%s+portal%s*$", ""):gsub("%s+entrance%s*$", "")
		:match("^%s*(.-)%s*$") or ""
	if #placeBase >= 3 and #wantBase >= 3 then
		if placeBase == wantBase then return true end
		if #wantBase >= 4 and place:find(wantBase, 1, true) then return true end
		if #placeBase >= 4 and want:find(placeBase, 1, true) then return true end
	end
	-- One-letter near-miss for long equal-length place names (Quendeluum ↔ Quendeluun).
	if #place >= 8 and #place == #want then
		local diffs = 0
		for i = 1, #place do
			if place:sub(i, i) ~= want:sub(i, i) then
				diffs = diffs + 1
				if diffs > 1 then break end
			end
		end
		if diffs == 1 then return true end
	end
	return false
end

-----------------------------------------
-- LEARN SKILL ('Learn _Persuasive Will_ Skill)
-- Restores / replaces the old learnskill GOALTYPE (removed in 0033950 — parse
-- only, never completed). Guide lines use text action `'Learn _X_ Skill`; without
-- a completable goal, goto+text looked impossible and skipimpossible advanced
-- before the player bought the skill.
-----------------------------------------

function Features:IsLearnSkillGoal(goal)
	if not goal or goal.force_nocomplete then return false end
	if goal.action ~= "text" and goal.action ~= "learnskill" then return false end
	local label = NormDoorPlace(goal.text or goal.skillname or "")
	if label:find("^learn%s+") == nil then return false end
	if not label:find("skill", 1, true) then return false end
	-- Instruction / tip lines — never auto-complete.
	if label:find("skill point", 1, true) or label:find("manually skip", 1, true)
		or label:find("save ", 1, true) or label:find("don't spend", 1, true)
		or label:find("dont spend", 1, true) then
		return false
	end
	return true
end

function Features:ExtractLearnSkillWant(goal)
	local label = NormDoorPlace(goal and (goal.text or goal.skillname) or "")
	local want = label:match("^learn%s+(.-)%s+skills?%s*$")
		or label:match("^learn%s+(.-)%s*$")
		or ""
	want = want:gsub("%s+skills?%s*$", ""):match("^%s*(.-)%s*$") or ""
	return want
end

-- True when a purchased ability name matches want (Persuasive Will / Intimidating
-- Presence, etc.). Rank suffixes ignored via prefix / contains.
-- Restores the 55c0aa5 IsSkillAbilityPurchased check (commit lost in reauthor).
function Features:IsSkillAbilityPurchasedByName(want)
	want = NormDoorPlace(want or "")
	if #want < 3 then return false end
	local getTypes = _G.GetNumSkillTypes
	local getLines = _G.GetNumSkillLines
	local getAbs = _G.GetNumSkillAbilities
	local getInfo = _G.GetSkillAbilityInfo
	local isPurchased = _G.IsSkillAbilityPurchased
	if not (getTypes and getLines and getAbs and getInfo) then return false end
	local numTypes = getTypes()
	if type(numTypes) ~= "number" or numTypes < 1 then return false end
	local function nameMatches(name)
		local n = NormDoorPlace(name or "")
		if n == "" then return false end
		return n == want or n:find(want, 1, true)
			or (#n >= 4 and want:find(n, 1, true))
	end
	for skillType = 1, numTypes do
		local nLines = getLines(skillType) or 0
		for line = 1, nLines do
			local nAb = getAbs(skillType, line) or 0
			for ab = 1, nAb do
				local purchased = false
				if isPurchased then
					local ok, p = pcall(isPurchased, skillType, line, ab)
					purchased = ok and p and true or false
				end
				local ok, name, _, _, _, _, purch = pcall(getInfo, skillType, line, ab)
				if ok then
					if purch then purchased = true end
				else
					ok, name = pcall(function()
						return getInfo(skillType, line, ab)
					end)
				end
				if purchased and ok and nameMatches(name) then
					return true
				end
			end
		end
	end
	return false
end

function Features:IsLearnSkillFinished(goal)
	if not goal or not self:IsLearnSkillGoal(goal) then return false end
	if goal.learn_done then return true end
	local want = self:ExtractLearnSkillWant(goal)
	if want == "" then return false end
	if self:IsSkillAbilityPurchasedByName(want) then
		goal.learn_done = true
		return true
	end
	return false
end

-- After a successful skill purchase / points change, finish matching Learn goals.
function Features:OnSkillLearnEvent()
	local step = CGV.CurrentStep
	if not step or not step.goals then return end
	local any = false
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsLearnSkillGoal(g) and not g.learn_done then
			local want = self:ExtractLearnSkillWant(g)
			if want ~= "" and self:IsSkillAbilityPurchasedByName(want) then
				g.learn_done = true
				any = true
			end
		end
	end
	if any and CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

-- Quoted `'Examine _Name_'` parses as action text; lorebooks keep lorebook_book.
function Features:IsNamedExamineGoal(goal)
	if not goal or goal.lorebook_book then return false end
	if goal.action == "Examine" then return true end
	local label = NormDoorPlace(goal.text or "")
	return label:find("^examine%s+") ~= nil
end

function Features:ExtractExamineWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*examine%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

-- Arm named Examine on Examine reticle (never look-complete).
function Features:TryArmNamedExamine(goal)
	if not self:IsNamedExamineGoal(goal) or goal.interact_assist_done then return false end
	local want = self:ExtractExamineWant(goal)
	if #want < 4 then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	local matching = a:find("examine", 1, true) and PlaceNameMatchesWant(n, want)
	if matching then
		goal._examine_armed = true
		self.examineArmedGoal = goal
		return true
	end
	if self.examineArmedGoal == goal then
		goal._examine_armed = nil
		self.examineArmedGoal = nil
	end
	return false
end

function Features:IsNamedExamineFinished(goal)
	return goal and goal.interact_assist_done and self:IsNamedExamineGoal(goal)
end

-- Honor of the Queen — Examine Wood Elf Worker |q Search the Ancient Ruins |future.
-- Journal stays live incomplete (Broken Cart still open); Examine opens a dialogue.
-- Force-complete THIS Examine only on CLIENT_INTERACT / CHATTER_END (Talk-like).
-- Do not apply to other Examine+|q (Scorpion Ward waits for journal).
function Features:IsSearchAncientRuinsExamineGoal(goal)
	if not goal or not self:IsNamedExamineGoal(goal) then return false end
	local cond = goal.questcondtxt or ""
	return cond:find("Search the Ancient Ruins", 1, true) ~= nil
end

function Features:FinishSearchAncientRuinsExamine(goal, reason)
	if not self:IsSearchAncientRuinsExamineGoal(goal) or goal.interact_assist_done then
		return false
	end
	goal.interact_assist_done = true
	goal._examine_armed = nil
	if self.examineArmedGoal == goal then
		self.examineArmedGoal = nil
	end
	do
		local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
		if p and p.debug then
			d(("|cfd5b02CGESO:|r Ancient Ruins Examine done via %s"):format(tostring(reason or "?")))
		end
	end
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
	return true
end

-- Conversation opens on Examine Wood Elf Worker — finish like Talk (CHATTER), not |q.
function Features:OnAncientRuinsExamineChatterBegin()
	local step = CGV.CurrentStep
	if not step or not step.goals then return end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsSearchAncientRuinsExamineGoal(g) and not g.interact_assist_done then
			g._examine_armed = true
			self.examineArmedGoal = g
			return
		end
	end
end

function Features:OnAncientRuinsExamineChatterEnd()
	local step = CGV.CurrentStep
	if not step or not step.goals then return end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsSearchAncientRuinsExamineGoal(g) and not g.interact_assist_done then
			-- Prefer an armed Examine; otherwise sole Ancient Ruins Examine on step.
			if g._examine_armed or self.examineArmedGoal == g then
				self:FinishSearchAncientRuinsExamine(g, "CHATTER_END")
				return
			end
		end
	end
	-- Arm may have been cleared; still finish the sole matching Examine on this step.
	local sole = nil
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsSearchAncientRuinsExamineGoal(g) and not g.interact_assist_done then
			if sole then return end
			sole = g
		end
	end
	if sole then
		self:FinishSearchAncientRuinsExamine(sole, "CHATTER_END sole")
	end
end

-- Quoted `'Activate _Name_'` / `'Light _Brazier_'` (Moons / Crystals / Sever All
-- Ties braziers): finish on CLIENT_INTERACT. Shared |q|future often stays 0/1
-- until every object is done — interact owns the green; journal catch-up.
-- Guide text ^activate or ^light. Same-named ×N uses nearest sibling goto +
-- short finish lock like Named Search. Reticle may show Activate, Use, or Light.
-- Not Transitus / wayshrine pads — those are Travel.
Features.activateFinishLockUntil = 0

function Features:IsNamedActivateGoal(goal)
	if not goal or goal.lorebook_book then return false end
	local label = NormDoorPlace(goal.text or "")
	if label:find("transitus", 1, true) or label:find("wayshrine", 1, true) then
		return false
	end
	if goal.action == "Activate" or goal.action == "Light" then return true end
	return label:find("^activate%s+") ~= nil or label:find("^light%s+") ~= nil
end

function Features:ExtractActivateWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*activate%s+", "")
		:gsub("^%s*light%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

-- Reuse Search goto distance (sibling goto on this step).
function Features:GetActivateStepGotoDist(goal)
	return self:GetSearchStepGotoDist(goal)
end

-- Same-named Activate pillars: (1) within maxDist of THIS goto, and (2) THIS
-- step's goto is nearest among nearby Activate steps. No goto → allow (Moons
-- unique names / single Activate still fine).
function Features:ActivateStepGotoNear(goal, maxDist)
	maxDist = maxDist or 15
	local myDist = self:GetActivateStepGotoDist(goal)
	if myDist == nil then return true end
	if myDist > maxDist then return false end
	local step = goal.parentStep
	local guide = step and step.parentGuide
	if not guide or not guide.steps or not step.num then return true end
	local from = math.max(1, step.num - 6)
	local to = math.min(#guide.steps, step.num + 6)
	for si = from, to do
		local s = guide.steps[si]
		if s and s ~= step and s.goals then
			for gi = 1, #s.goals do
				local g = s.goals[gi]
				if g and self:IsNamedActivateGoal(g) then
					local d = self:GetActivateStepGotoDist(g)
					if d and d + 0.75 < myDist then
						return false
					end
				end
			end
		end
	end
	return true
end

function Features:IsActivateFinishLocked()
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	return now < (self.activateFinishLockUntil or 0)
end

function Features:LockActivateFinish(seconds)
	seconds = seconds or 2.25
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	local untilT = now + seconds
	if (self.activateFinishLockUntil or 0) < untilT then
		self.activateFinishLockUntil = untilT
	end
end

function Features:TryArmNamedActivate(goal)
	if not self:IsNamedActivateGoal(goal) or goal.interact_assist_done then
		return false
	end
	-- Prior pillar's interact busy must not arm the next same-named step.
	if self:IsActivateFinishLocked() then return false end
	if not self:ActivateStepGotoNear(goal, 15) then return false end
	local want = self:ExtractActivateWant(goal)
	if #want < 4 then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	-- Stones / crystals / braziers: Activate, Use, or Light reticle + name.
	local matching = (a:find("activate", 1, true) or a:find("use", 1, true)
			or a:find("light", 1, true))
		and PlaceNameMatchesWant(n, want)
	if matching then
		goal._activate_armed = true
		self.activateArmedGoal = goal
		do
			local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
			if p and p.debug then
				d(("|cfd5b02CGESO:|r Named Activate armed: action=%s name=%s want=%s"):format(
					tostring(action or ""), tostring(name or ""), tostring(want or "")))
			end
		end
		return true
	end
	if self.activateArmedGoal == goal then
		goal._activate_armed = nil
		self.activateArmedGoal = nil
	end
	return false
end

-- Door-class / Named Activate: never green on a combat-blocked press.
-- Primary signal: CLIENT_INTERACT_RESULT_IN_COMBAT / non-SUCCESS.
-- Belt: IsUnitInCombat("player") — covers INTERACT_BUSY finishing Activate
-- before the IN_COMBAT result arrives. Arm stays; finish lock is NOT set.
function Features:IsDoorClassCombatBlocked(result)
	local success = _G.CLIENT_INTERACT_RESULT_SUCCESS
	local combatRes = _G.CLIENT_INTERACT_RESULT_IN_COMBAT
	local inCombat = _G.IsUnitInCombat and _G.IsUnitInCombat("player")
	local why
	if combatRes ~= nil and result == combatRes then
		why = "in combat"
	elseif success ~= nil and result ~= nil and result ~= success then
		why = ("result=%s"):format(tostring(result))
	elseif inCombat then
		why = "in combat"
	end
	if not why then return false end
	do
		local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
		if p and p.debug then
			d(("|cfd5b02CGESO:|r door interact ignored: %s"):format(why))
		end
	end
	return true
end

local function FinishNamedActivateGoal(self, goal)
	if not goal or goal.interact_assist_done then return end
	if self:IsActivateFinishLocked() then return end
	if not self:ActivateStepGotoNear(goal, 15) then return end
	-- Combat / failed interact: keep arm, no finish lock — retry when clear.
	if self:IsDoorClassCombatBlocked(nil) then return end
	goal.interact_assist_done = true
	goal._activate_armed = nil
	-- Override advances the whole step. Never do that when a Travel sibling
	-- still needs real arrival (Activate Transitus + Travel to Gate).
	local override = true
	local step = goal.parentStep
	if step and step.goals then
		for i = 1, #step.goals do
			local g = step.goals[i]
			if g and g ~= goal and self:IsTravelGoal(g) then
				override = false
				break
			end
		end
	end
	goal.override = override
	self.activateArmedGoal = nil
	-- Lock so step N+1 same-named Crystal cannot arm/finish on this press.
	self:LockActivateFinish(2.25)
	do
		local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
		if p and p.debug then
			d(("|cfd5b02CGESO:|r Named Activate finished: %s"):format(
				tostring((goal.text and NormDoorPlace(goal.text)) or "?")))
		end
	end
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

-- Quoted `'Destroy _Name_'` (Guardian Crystal / Ritual Focus): finish on
-- CLIENT_INTERACT even when shared |q stays open (Ayrenn's crystal / both
-- required). Arm on Destroy, Activate, or Use reticle. Journal still catch-up.
function Features:IsNamedDestroyGoal(goal)
	if not goal or goal.lorebook_book then return false end
	if self:IsNamedActivateGoal(goal) then return false end
	if goal.action == "Destroy" then return true end
	local label = NormDoorPlace(goal.text or "")
	return label:find("^destroy%s+") ~= nil
end

function Features:ExtractDestroyWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*destroy%s+", "")
		:gsub("^%s*the%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

function Features:TryArmNamedDestroy(goal)
	if not self:IsNamedDestroyGoal(goal) or goal.interact_assist_done then
		return false
	end
	local want = self:ExtractDestroyWant(goal)
	if #want < 4 then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	-- Crystal may show Destroy, Activate, or Use — accept any of those.
	local matching = (a:find("destroy", 1, true) or a:find("activate", 1, true)
			or a:find("use", 1, true))
		and PlaceNameMatchesWant(n, want)
	if matching then
		goal._destroy_armed = true
		self.destroyArmedGoal = goal
		do
			local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
			if p and p.debug then
				d(("|cfd5b02CGESO:|r Named Destroy armed: action=%s name=%s want=%s"):format(
					tostring(action or ""), tostring(name or ""), tostring(want or "")))
			end
		end
		return true
	end
	if self.destroyArmedGoal == goal then
		goal._destroy_armed = nil
		self.destroyArmedGoal = nil
	end
	return false
end

local function FinishNamedDestroyGoal(self, goal)
	if not goal or goal.interact_assist_done then return end
	goal.interact_assist_done = true
	goal._destroy_armed = nil
	goal.override = true
	self.destroyArmedGoal = nil
	do
		local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
		if p and p.debug then
			d(("|cfd5b02CGESO:|r Named Destroy finished: %s"):format(
				tostring((goal.text and NormDoorPlace(goal.text)) or "?")))
		end
	end
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

function Features:IsNamedDestroyFinished(goal)
	return goal and goal.interact_assist_done and self:IsNamedDestroyGoal(goal)
end

-- Quoted `'Take _Name_'` (Torchbug Treacle): finish on Take interact, not journal alone.
function Features:IsNamedTakeGoal(goal)
	if not goal or goal.lorebook_book then return false end
	if goal.action == "Take" then return true end
	local label = NormDoorPlace(goal.text or "")
	return label:find("^take%s+") ~= nil
end

function Features:ExtractTakeWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*take%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

function Features:TryArmNamedTake(goal)
	-- |opt Take+|q: journal complete/vanish only (Shawn); interact is non-|opt Take.
	if not self:IsNamedTakeGoal(goal) or goal.optional or goal.interact_assist_done then return false end
	local want = self:ExtractTakeWant(goal)
	if #want < 4 then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	-- Bottles use Take; some world objects use Search/Use with the same name.
	local matching = (a:find("take", 1, true) or a:find("search", 1, true)
		or a:find("use", 1, true) or a:find("collect", 1, true))
		and PlaceNameMatchesWant(n, want)
	if matching then
		goal._take_armed = true
		self.takeArmedGoal = goal
		return true
	end
	if self.takeArmedGoal == goal then
		goal._take_armed = nil
		self.takeArmedGoal = nil
	end
	return false
end

local function FinishNamedTakeGoal(self, goal)
	if not goal or goal.interact_assist_done then return end
	goal.interact_assist_done = true
	goal._take_armed = nil
	-- So the step advances even if goto is a hair off the bottle.
	goal.override = true
	self.takeArmedGoal = nil
	-- Take / read-item chatter can END after SkipStep lands on the next Talk
	-- (Deployment Plans → Talk Advisor Norion). Same brief suppress as doors.
	self:SuppressTalkAfterDoor()
end

-- Cadwell / Coldharbour zoning portal: `'Use _Light of Meridia_` (guide spelling;
-- also accept Meria). Portal-class — not ordinary Use, Take, or Place.
local function IsLightOfMeridiaPortalLabel(label)
	if not label or label == "" then return false end
	return label:find("light of meridia", 1, true) ~= nil
		or label:find("light of meria", 1, true) ~= nil
end

-- Ordinary `'Use _Name_ |q … |opt` (Inkwell): forge/use IS the objective.
-- Optional journal hints often vanish without oldsteps → |opt stayed forever.
-- Arm on Use reticle; finish on CLIENT_INTERACT (never look). Non-|opt Use+|q
-- (catapult) stays journal-only. Do not call IsOpenEnterDoorGoal here (recursion).
function Features:IsOptionalUseQuestGoal(goal)
	if not goal or not goal.optional or not goal.quest then return false end
	if goal.lorebook_book then return false end
	if self:IsNamedExamineGoal(goal) or self:IsNamedTakeGoal(goal)
		or self:IsNamedActivateGoal(goal) or self:IsNamedDestroyGoal(goal) then
		return false
	end
	if self:IsTravelGoal(goal) or self:IsOpenMapGoal(goal) or self:IsBoatGoal(goal) then return false end
	local label = NormDoorPlace(goal.text or "")
	if label:find("^use%s+") == nil then return false end
	-- Door/portal-class Uses stay on CLIENT_INTERACT (not |opt journal).
	if label:find("portal", 1, true) or label:find("door", 1, true)
		or label:find("lever", 1, true) or label:find("switch", 1, true)
		or label:find("gate", 1, true) or label:find("crystal stand", 1, true)
		or IsLightOfMeridiaPortalLabel(label) then
		return false
	end
	return true
end

-- Three Use steps, |count 1 then 2 then 3. The journal row is a hint, not a
-- checked objective: "Absorb Ukaezai's Essence with the Heart" (banner
-- "Completed: Absorb Ukaezai's Essence with the Heart"). Each step shows that
-- hint's 0/3..3/3 and advances only when the hint reaches its own count.
-- Kill steps are not this path.
function Features:IsHeartUseCountGoal(goal)
	if not goal or goal.force_nocomplete or goal.lorebook_book then return false end
	if goal.action == "kill" then return false end
	local n = tonumber(goal.count)
	if n ~= 1 and n ~= 2 and n ~= 3 then return false end
	local label = NormDoorPlace(goal.text or "")
	if label:find("^use%s+") == nil then return false end
	return label:find("heart of anumaril", 1, true) ~= nil
		or label:find("anumaril", 1, true) ~= nil
end

function Features:HeartEssenceHintCounts(goal)
	local function norm(text)
		text = tostring(text or "")
		text = text:gsub("|c%x%x%x%x%x%x", ""):gsub("|r", "")
		text = text:gsub("['’`´]", "")
		return text:match("^%s*(.-)%s*$") or text
	end
	local hintKey = "absorb ukaezais essence with the heart"
	local pat = norm(goal and goal.questcondtxt or "")
	local function isHint(text)
		local raw = norm(text)
		local low = raw:lower()
		if low == hintKey or low == "objective hint: " .. hintKey
			or low == "completed: " .. hintKey then
			return true
		end
		if pat:find("*", 1, true) then
			local ok, matched = pcall(string.match, raw, pat)
			if ok and matched then return true end
		end
		return #low < 160 and low:find("absorb ukaezais essence", 1, true) ~= nil
	end
	local function consider(c, best, allowDone)
		if not (c and c.GetCompletion and isHint(c.text)) then return best end
		local done, _, cur, mx = c:GetCompletion()
		if done and not allowDone then return best end
		if type(cur) ~= "number" then cur = 0 end
		if type(mx) ~= "number" or mx <= 1 then return best end
		if not best or cur > best.cur or (cur == best.cur and mx > best.mx) then
			return { cur = cur, mx = mx }
		end
		return best
	end
	local quest = CGV.Quests and CGV.Quests:GetQuest("Heart of the Matter")
	local best
	if quest and quest.steps then
		local activeNum = quest.GetActiveStepNum and quest:GetActiveStepNum()
		local function scan(s, allowDone)
			if not (s and s.conditions) then return end
			for _, c in ipairs(s.conditions) do
				best = consider(c, best, allowDone)
			end
		end
		-- Only the current journal step. A finished counter on an older
		-- step must not fill 3/3 before this hint is live.
		if activeNum and quest.steps[activeNum] then
			scan(quest.steps[activeNum], true)
		else
			for _, s in ipairs(quest.steps) do
				scan(s, false)
			end
		end
	end
	if best then
		-- The journal row can stay 0/3 while the banner
		-- "Completed: Absorb Ukaezai's Essence with the Heart" has already
		-- fired. Keep the higher count.
		local cur = best.cur
		if (self._heartHintCur or 0) > cur then
			cur = self._heartHintCur
		end
		local mx = best.mx
		if type(mx) ~= "number" or mx < 1 then mx = 3 end
		self._heartHintCur = cur
		self._heartHintMax = mx
		self._heartHintLive = true
		self._heartHintGonePolls = nil
		return cur, mx, false
	end
	if (self._heartHintCur or 0) > 0 then
		return self._heartHintCur, self._heartHintMax or 3, false
	end
	if self._heartHintLive then
		return self._heartHintCur or 0, self._heartHintMax or 3, true
	end
	return 0, 3, false
end

function Features:HeartAbsorbTextHit(text)
	text = tostring(text or ""):lower()
	text = text:gsub("|c%x%x%x%x%x%x", ""):gsub("|r", "")
	text = text:gsub("['’`´]", "")
	return text:find("absorb ukaezai", 1, true) ~= nil
		and text:find("essence", 1, true) ~= nil
end

function Features:SetHeartAbsorbCount(n, why)
	n = tonumber(n) or 0
	if n < 1 then return end
	if n > 3 then n = 3 end
	if n <= (self._heartHintCur or 0) then return end
	self._heartHintCur = n
	self._heartHintMax = self._heartHintMax or 3
	if self._heartHintMax < 3 then self._heartHintMax = 3 end
	self._heartHintLive = true
	self._heartAbsorbAt = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
	if p and p.debug then
		d(("|cfd5b02CGESO:|r Heart absorb %s/3 (%s)"):format(tostring(n), tostring(why)))
	end
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

function Features:BumpHeartAbsorb(why)
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	if (self._heartAbsorbAt or 0) + 0.8 > now then return end
	self:SetHeartAbsorbCount((self._heartHintCur or 0) + 1, why)
end

-- Banner "Completed: Absorb Ukaezai's Essence with the Heart" is one absorb.
-- The journal row can stay 0/3, so |count 1 advances on the first banner,
-- |count 2 on the second, |count 3 on the third.
function Features:OnHeartAbsorbQuest(questName, conditionText, curr, newVal, maxValue, isComplete)
	local q = tostring(questName or ""):lower()
	if q ~= "" and not q:find("heart of the matter", 1, true) then return end
	if not self:HeartAbsorbTextHit(conditionText) then return end
	-- Journal hint text is up for the whole fight. It is not his death.
	local newN = tonumber(newVal)
	local maxN = tonumber(maxValue)
	local have = self._heartHintCur or 0
	if maxN and maxN > 1 then
		self._heartHintMax = maxN
	end
	if newN and newN > have and newN <= 3 then
		self:SetHeartAbsorbCount(newN, "journal")
		return
	end
	if isComplete then
		self:BumpHeartAbsorb("completed")
	end
	-- The 0/3 hint is up the whole fight. Only a higher count, after he has
	-- been fought this step, means the phase moved on. FinishUkaezai no-ops
	-- when this is not the Ukaezai kill.
	if self._ukaSawCombat and self.FinishUkaezai then
		local base = self._ukaAbsorbBase or 0
		if isComplete or (newN and newN > base) then
			self:FinishUkaezai("journal-absorb", tostring(conditionText or ""),
				"journal-absorb|" .. tostring(newN))
		end
	end
end

function Features:OnHeartAbsorbAnnounce(...)
	local n = select("#", ...)
	local parts = {}
	for i = 1, n do
		local v = select(i, ...)
		if type(v) == "string" then
			parts[#parts + 1] = v
		elseif type(v) == "table" then
			if type(v.text) == "string" then
				parts[#parts + 1] = v.text
			end
			if type(v.mainText) == "string" then
				parts[#parts + 1] = v.mainText
			end
			if type(v.GetMainText) == "function" then
				local ok, t = pcall(v.GetMainText, v)
				if ok and type(t) == "string" then
					parts[#parts + 1] = t
				end
			end
		end
	end
	local blob = table.concat(parts, " ")
	if not self:HeartAbsorbTextHit(blob) then return end
	-- Only the center "Completed:" banner. A hint announce is not a kill.
	if blob:lower():find("completed", 1, true) and self.FinishUkaezai then
		local now = (_G.GetFrameTimeSeconds and _G.GetFrameTimeSeconds()) or 0
		self:FinishUkaezai("absorb-banner", "Absorb Ukaezai's Essence",
			("absorb|%.2f"):format(now))
	end
	self:BumpHeartAbsorb("banner")
end

function Features:HeartUseCountHave(goal)
	local curv = self:HeartEssenceHintCounts(goal)
	return curv or 0
end

function Features:HeartUseCountReached(goal)
	local curv, maxv, gone = self:HeartEssenceHintCounts(goal)
	local need = tonumber(goal and goal.count) or 3
	if need < 1 then need = 3 end
	local function note(why)
		local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
		if not (p and p.debug) then return end
		local msg = ("Heart hint %s/%s (%s)"):format(tostring(curv), tostring(maxv), why)
		if msg == self._heartHintDbg then return end
		self._heartHintDbg = msg
		d("|cfd5b02CGESO:|r " .. msg)
	end
	if not gone then
		if curv >= need then
			note("advance")
			return true
		end
		return false
	end
	local seen = self._heartHintCur or 0
	if seen >= need then
		note("hint left at count")
		return true
	end
	-- Only |count 3. The 3/3 row often drops in the same journal update, so
	-- the last live number is 2. |count 1 and |count 2 stay until the hint
	-- itself reaches 1 and 2. A missing row below this step's count does not
	-- skip it.
	if need >= 3 and seen > 0 and seen >= need - 1 then
		self._heartHintGonePolls = (self._heartHintGonePolls or 0) + 1
		if self._heartHintGonePolls >= 3 then
			note("hint left")
			return true
		end
	end
	return false
end

function Features:TryArmHeartUseCount(goal)
	if not self:IsHeartUseCountGoal(goal) then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name, _blocked, _owned, extra = getInteract()
	local blob = NormDoorPlace(tostring(action or "") .. " " .. tostring(name or "")
		.. " " .. tostring(extra or ""))
	if blob:find("heart of anumaril", 1, true) or blob:find("anumaril", 1, true) then
		self._heartUseArmed = true
		self._heartUseArmedAt = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
		return true
	end
	return false
end

function Features:OnHeartUseCountInteract(result, targetName)
	local success = _G.CLIENT_INTERACT_RESULT_SUCCESS
	if success ~= nil and result ~= nil and result ~= success then return end
	local step = CGV.CurrentStep
	if not step or not step.goals then return end
	local watching = false
	for i = 1, #step.goals do
		if self:IsHeartUseCountGoal(step.goals[i]) then
			watching = true
			break
		end
	end
	if not watching then return end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	local action, name, extra = "", "", ""
	if getInteract then
		local a, n, _b, _o, e = getInteract()
		action, name, extra = a, n, e
	end
	local blob = NormDoorPlace(tostring(action or "") .. " " .. tostring(name or "")
		.. " " .. tostring(extra or "") .. " " .. tostring(targetName or ""))
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	local armedRecent = self._heartUseArmed and (now - (self._heartUseArmedAt or 0)) < 2
	local promptHit = blob:find("heart of anumaril", 1, true) or blob:find("anumaril", 1, true)
	if not promptHit and not armedRecent then return end
	if (self._heartUseCountAt or 0) + 0.45 > now then return end
	self._heartUseCountAt = now
	self._heartUseArmed = nil
	-- The number on the step is the journal hint, not this interact.
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

function Features:ExtractUseWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*use%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

function Features:TryArmOptionalUse(goal)
	if not self:IsOptionalUseQuestGoal(goal) or goal.interact_assist_done then return false end
	local want = self:ExtractUseWant(goal)
	if #want < 4 then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	local matching = a:find("use", 1, true) and PlaceNameMatchesWant(n, want)
	if matching then
		goal._use_armed = true
		self.useArmedGoal = goal
		return true
	end
	if self.useArmedGoal == goal then
		goal._use_armed = nil
		self.useArmedGoal = nil
	end
	return false
end

local function FinishOptionalUseGoal(self, goal)
	if not goal or goal.interact_assist_done then return end
	goal.interact_assist_done = true
	goal._use_armed = nil
	goal.override = true
	self.useArmedGoal = nil
end

-- Non-|opt `'Collect _Red Crystal_'` (Dangerous Past): journal hint
-- "Collect Red Crystals" stays 0/1 forever. Credit from (1) world Collect/Take
-- CLIENT_INTERACT or (2) EVENT_LOOT_RECEIVED item name match (spider loot).
-- `|count N` uses a local pickup counter (0/N). Regex Essences stay journal-only.
Features.collectFinishLockUntil = 0
Features.namedCollectArmedGoal = nil
Features._ncolDiagAt = 0

local function NamedCollectDebug(msg, force)
	local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
	if not (p and p.debug) then return end
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	if not force and (Features._ncolDiagAt or 0) + 1.25 > now then return end
	Features._ncolDiagAt = now
	d("|cfd5b02CGESO:|r Named Collect "..tostring(msg))
end

-- itemName from EVENT_LOOT_RECEIVED is often an item link — get plain name.
local function LootItemPlainName(itemNameOrLink)
	if not itemNameOrLink or itemNameOrLink == "" then return "" end
	local link = itemNameOrLink
	if _G.GetItemLinkName and tostring(link):find("|H", 1, true) then
		local ok, nm = pcall(_G.GetItemLinkName, link)
		if ok and nm and nm ~= "" then
			if _G.ZO_CachedStrFormat then
				local ok2, fmt = pcall(_G.ZO_CachedStrFormat, "<<t:1>>", nm)
				if ok2 and fmt and fmt ~= "" then return fmt end
			end
			return nm
		end
	end
	return tostring(link)
end

-- Simply Misplaced Collect Fork |q Retrieve the Fork |future — journal can stay
-- live-incomplete while "The Fork of Horripilation" is already a quest tool.
-- Narrow held-item complete for THIS step only (not Rashomta / Essences / Staff).
function Features:IsRetrieveForkCollectGoal(goal)
	if not goal or goal.optional or goal.lorebook_book or goal.force_nocomplete then
		return false
	end
	local cond = goal.questcondtxt or ""
	return cond:find("Retrieve the Fork", 1, true) ~= nil
end

function Features:IsRetrieveForkHeld(goal)
	if not self:IsRetrieveForkCollectGoal(goal) then return false end
	local getNum = _G.GetNumJournalQuests
	local getQName = _G.GetJournalQuestName
	local getToolCount = _G.GetQuestToolCount
	local getToolInfo = _G.GetQuestToolInfo
	local getNumSteps = _G.GetJournalQuestNumSteps
	local getNumConds = _G.GetJournalQuestNumConditions
	local getItemInfo = _G.GetQuestItemInfo
	if not getNum or not getToolCount or not getToolInfo then return false end
	local wantQuest = NormDoorPlace(goal.quest or "")
	local nq = getNum() or 0
	for ji = 1, nq do
		local qn = ""
		if getQName then
			local ok, nm = pcall(getQName, ji)
			if ok then qn = NormDoorPlace(nm or "") end
		end
		local questOk = true
		if wantQuest ~= "" and qn ~= "" then
			questOk = PlaceNameMatchesWant(qn, wantQuest) or PlaceNameMatchesWant(wantQuest, qn)
		end
		if questOk then
			local tc = getToolCount(ji) or 0
			for ti = 1, tc do
				local ok, _icon, stack, _usable, name = pcall(getToolInfo, ji, ti)
				if ok and (tonumber(stack) or 0) > 0 then
					local n = NormDoorPlace(name or "")
					if n:find("fork", 1, true) then
						return true
					end
				end
			end
			if getNumSteps and getNumConds and getItemInfo then
				local steps = getNumSteps(ji) or 0
				for si = 1, steps do
					local conds = getNumConds(ji, si) or 0
					for ci = 1, conds do
						local ok, _icon, stack, name = pcall(getItemInfo, ji, si, ci)
						if ok and (tonumber(stack) or 0) > 0 then
							local n = NormDoorPlace(name or "")
							if n:find("fork", 1, true) then
								return true
							end
						end
					end
				end
			end
		end
	end
	return false
end

-- Simply Misplaced steps 81/85: AD |q "Collect Rashomta's/Sahdina's Essence"
-- often never appears. World loot is "The Spider's Essence" / "The Scorpion's
-- Essence" (Shawn screenshots). Complete when that quest tool/item is held,
-- on Collect interact/loot of the orb, or Seal-current AFTER only after a
-- pickup was noted. Seal alone must not past (appears right after the kill).
function Features:IsNamedBossEssenceCollectGoal(goal)
	if not goal or goal.optional or goal.lorebook_book or goal.force_nocomplete then
		return false
	end
	local label = (goal.text or ""):lower()
	local cond = goal.questcondtxt or ""
	local cl = cond:lower()
	if not label:find("collect", 1, true) then return false end
	if cond:find(".*", 1, true) then return false end
	if not (label:find("essence", 1, true) or cl:find("essence", 1, true)) then
		return false
	end
	return cl:find("rashomta", 1, true) or cl:find("sahdina", 1, true)
		or label:find("rashomta", 1, true) or label:find("sahdina", 1, true)
		or label:find("scorpion", 1, true) or label:find("spider", 1, true)
end

local function BossEssenceWantKeys(goal)
	local label = (goal.text or ""):lower()
	local cond = (goal.questcondtxt or ""):lower()
	local rashomta = label:find("rashomta", 1, true) or cond:find("rashomta", 1, true)
		or label:find("spider", 1, true) or cond:find("spider", 1, true)
	local sahdina = label:find("sahdina", 1, true) or cond:find("sahdina", 1, true)
		or label:find("scorpion", 1, true) or cond:find("scorpion", 1, true)
	return rashomta and true or false, sahdina and true or false
end

-- ZOS inventory formats quest-tool names with SI_TOOLTIP_ITEM_NAME; raw API
-- strings often carry ^gender / grammar markers that NormDoorPlace alone
-- does not fully clean for matching.
local function FormatQuestItemName(name)
	if not name or name == "" then return "" end
	local s = tostring(name)
	local fmtConst = _G.SI_TOOLTIP_ITEM_NAME
	if _G.zo_strformat and fmtConst then
		local ok, out = pcall(_G.zo_strformat, fmtConst, s)
		if ok and out and out ~= "" then return out end
	end
	if _G.ZO_CachedStrFormat then
		local ok, out = pcall(_G.ZO_CachedStrFormat, "<<t:1>>", s)
		if ok and out and out ~= "" then return out end
	end
	return s
end

local function BossEssenceDebug(msg, force)
	local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
	if not (p and p.debug) then return end
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	if not force and (Features._bossEssenceDiagAt or 0) + 0.85 > now then return end
	Features._bossEssenceDiagAt = now
	d("|cfd5b02CGESO:|r Boss essence " .. tostring(msg))
end

-- In-game names (Shawn): "The Spider's Essence", "The Scorpion's Essence".
local function BossEssenceToolNameHit(name, wantRashomta, wantSahdina)
	local formatted = FormatQuestItemName(name)
	local n = NormDoorPlace(formatted)
	if n == "" then n = NormDoorPlace(name or "") end
	-- Strip leftover gender markers (^n /^m /^f) if format missed them.
	n = n:gsub("%^%a+", ""):gsub("%s+", " "):match("^%s*(.-)%s*$") or n
	if n == "" then return false end
	local hasEssence = n:find("essence", 1, true) ~= nil
	if wantRashomta then
		if n:find("rashomta", 1, true) then return true end
		if hasEssence and n:find("spider", 1, true) then return true end
	end
	if wantSahdina then
		if n:find("sahdina", 1, true) then return true end
		if hasEssence and n:find("scorpion", 1, true) then return true end
	end
	return false
end

local function BossEssenceKindFromName(name)
	local formatted = FormatQuestItemName(name)
	local n = NormDoorPlace(formatted)
	if n == "" then n = NormDoorPlace(name or "") end
	n = n:gsub("%^%a+", "")
	if n == "" or not n:find("essence", 1, true) then return nil end
	if n:find("spider", 1, true) or n:find("rashomta", 1, true) then return "spider" end
	if n:find("scorpion", 1, true) or n:find("sahdina", 1, true) then return "scorpion" end
	return nil
end

-- World pickup: green text is "The Spider's Essence", but the interact target
-- is often the corpse "Rashomta the Spider" (no word essence). Seal names must
-- not count (Seal is the next step and is current before loot).
local function BossEssenceInteractKind(name)
	local formatted = FormatQuestItemName(name)
	local n = NormDoorPlace(formatted)
	if n == "" then n = NormDoorPlace(name or "") end
	n = n:gsub("%^%a+", "")
	if n == "" or n:find("seal", 1, true) then return nil end
	local fromItem = BossEssenceKindFromName(name)
	if fromItem then return fromItem end
	if n:find("rashomta", 1, true) or n:find("spider", 1, true) then return "spider" end
	if n:find("sahdina", 1, true) or n:find("scorpion", 1, true) then return "scorpion" end
	return nil
end

function Features:NoteBossEssencePickup(kind, source, name)
	if not kind then return end
	self._bossEssencePickup = self._bossEssencePickup or {}
	self._bossEssencePickup[kind] = true
	BossEssenceDebug(("pickup noted (%s) via %s name='%s'"):format(
		tostring(kind), tostring(source or "?"), tostring(name or "")), true)
	local step = CGV.CurrentStep
	if step and step.goals then
		for i = 1, #step.goals do
			local g = step.goals[i]
			if g and self:IsNamedBossEssenceCollectGoal(g) then
				local wantR, wantS = BossEssenceWantKeys(g)
				if (kind == "spider" and wantR) or (kind == "scorpion" and wantS) then
					g._boss_essence_picked = true
				end
			end
		end
	end
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

function Features:IsBossEssencePickupSeen(goal)
	if not self:IsNamedBossEssenceCollectGoal(goal) then return false end
	if goal._boss_essence_picked then return true end
	local wantR, wantS = BossEssenceWantKeys(goal)
	local map = self._bossEssencePickup or {}
	if wantR and map.spider then return true end
	if wantS and map.scorpion then return true end
	return false
end

-- Resolve a display name from GetQuestToolInfo / tooltip / item id.
local function BossEssenceResolveToolName(ji, ti, rawName, questItemId)
	local name = rawName or ""
	if (name == "" or name == nil) and questItemId and _G.GetQuestItemName then
		local ok, nm = pcall(_G.GetQuestItemName, questItemId)
		if ok and nm then name = nm end
	end
	if _G.GetQuestToolTooltipInfo then
		local ok, _hdr, tipName = pcall(_G.GetQuestToolTooltipInfo, ji, ti)
		if ok and tipName and tipName ~= "" then
			name = tipName
		end
	end
	return FormatQuestItemName(name), name
end

local function BossEssenceResolveItemName(ji, si, ci, rawName, questItemId)
	local name = rawName or ""
	if (name == "" or name == nil) and questItemId and _G.GetQuestItemName then
		local ok, nm = pcall(_G.GetQuestItemName, questItemId)
		if ok and nm then name = nm end
	end
	if _G.GetQuestItemTooltipInfo then
		local ok, _hdr, tipName = pcall(_G.GetQuestItemTooltipInfo, ji, si, ci)
		if ok and tipName and tipName ~= "" then
			name = tipName
		end
	end
	return FormatQuestItemName(name), name
end

function Features:IsBossEssenceHeld(goal)
	if not self:IsNamedBossEssenceCollectGoal(goal) then return false end
	local getNum = _G.GetNumJournalQuests
	local getQName = _G.GetJournalQuestName
	local getToolCount = _G.GetQuestToolCount
	local getToolInfo = _G.GetQuestToolInfo
	local getNumSteps = _G.GetJournalQuestNumSteps
	local getNumConds = _G.GetJournalQuestNumConditions
	local getItemInfo = _G.GetQuestItemInfo
	if not getNum or not getToolCount or not getToolInfo then return false end
	local wantRashomta, wantSahdina = BossEssenceWantKeys(goal)
	local wantQuest = NormDoorPlace(goal.quest or "")
	local names = {}
	local function addName(src, nm, stack)
		if #names >= 24 then return end
		if (tonumber(stack) or 0) <= 0 and not tostring(nm or ""):lower():find("essence", 1, true) then
			return
		end
		names[#names + 1] = ("%s '%s' x%d"):format(src, tostring(nm or ""), tonumber(stack) or 0)
	end
	local nq = getNum() or 0
	-- Same list the quest-item bag UI uses (names already zo_strformat'd).
	local inv = _G.SHARED_INVENTORY
	if inv and inv.GetOrCreateQuestCache then
		for ji = 1, nq do
			local ok, items = pcall(function() return inv:GetOrCreateQuestCache(ji) end)
			if ok and type(items) == "table" then
				for _, data in pairs(items) do
					if type(data) == "table" then
						local nm = data.name or ""
						local stack = tonumber(data.stackCount) or 0
						addName("cache", nm, stack)
						if stack > 0 and BossEssenceToolNameHit(nm, wantRashomta, wantSahdina) then
							self._bossToolDump = table.concat(names, "; ")
							return true
						end
					end
				end
			end
		end
	end
	local function scan(questFilter)
		for ji = 1, nq do
			local qnRaw, qn = "", ""
			if getQName then
				local ok, nm = pcall(getQName, ji)
				if ok then
					qnRaw = FormatQuestItemName(nm or "")
					qn = NormDoorPlace(qnRaw)
				end
			end
			local questOk = true
			if questFilter and wantQuest ~= "" and qn ~= "" then
				questOk = PlaceNameMatchesWant(qn, wantQuest) or PlaceNameMatchesWant(wantQuest, qn)
			end
			if questOk then
				local tc = getToolCount(ji) or 0
				for ti = 1, tc do
					-- icon, stackCount, isUsable, name, questItemId
					local ok, _icon, stack, _usable, name, questItemId = pcall(getToolInfo, ji, ti)
					if ok then
						stack = tonumber(stack) or 0
						local fmt, raw = BossEssenceResolveToolName(ji, ti, name, questItemId)
						addName("tool", (fmt ~= "" and fmt) or raw or name, stack)
						if stack > 0 and (BossEssenceToolNameHit(fmt, wantRashomta, wantSahdina)
							or BossEssenceToolNameHit(raw, wantRashomta, wantSahdina)
							or BossEssenceToolNameHit(name, wantRashomta, wantSahdina)) then
							self._bossToolDump = table.concat(names, "; ")
							return true
						end
					end
				end
				if getNumSteps and getNumConds and getItemInfo then
					local steps = getNumSteps(ji) or 0
					local stepFrom = 1
					local mainStep = _G.QUEST_MAIN_STEP_INDEX
					if type(mainStep) == "number" and mainStep < 1 then
						stepFrom = mainStep
					end
					for si = stepFrom, steps do
						local conds = getNumConds(ji, si) or 0
						for ci = 1, conds do
							-- icon, stackCount, name, questItemId
							local ok, _icon, stack, name, questItemId = pcall(getItemInfo, ji, si, ci)
							if ok then
								stack = tonumber(stack) or 0
								local fmt, raw = BossEssenceResolveItemName(ji, si, ci, name, questItemId)
								if (fmt ~= "" or raw ~= "" or (name and name ~= "")) and stack > 0 then
									addName("item", (fmt ~= "" and fmt) or raw or name, stack)
								end
								if stack > 0 and (BossEssenceToolNameHit(fmt, wantRashomta, wantSahdina)
									or BossEssenceToolNameHit(raw, wantRashomta, wantSahdina)
									or BossEssenceToolNameHit(name, wantRashomta, wantSahdina)) then
									self._bossToolDump = table.concat(names, "; ")
									return true
								end
							end
						end
					end
				end
			end
		end
		return false
	end
	if scan(true) then
		self._bossToolDump = table.concat(names, "; ")
		return true
	end
	-- Quest-name filter can miss after zo_strformat differences — rescan all.
	if wantQuest ~= "" and scan(false) then
		self._bossToolDump = table.concat(names, "; ")
		return true
	end
	-- Quest-tool APIs were empty in Shawn's heldTools=(none) line. Also look in
	-- backpack / virtual bags, and every valid journal index (not only 1..count).
	self:RefreshBossEssenceBagScan()
	local bagHit = false
	for i = 1, #(self._bossBagEssence or {}) do
		local row = self._bossBagEssence[i]
		addName(row.tag or "bag", row.name, row.stack)
		if BossEssenceToolNameHit(row.name, wantRashomta, wantSahdina) then
			bagHit = true
		end
	end
	if bagHit then
		self._bossToolDump = table.concat(names, "; ")
		return true
	end
	if #names == 0 and getToolCount and getToolInfo then
		local isValid = _G.IsValidQuestIndex
		local maxQ = _G.MAX_JOURNAL_QUESTS or 25
		local toolSlots = 0
		for ji = 1, maxQ do
			if not isValid or isValid(ji) then
				local okc, tc = pcall(getToolCount, ji)
				tc = (okc and tonumber(tc)) or 0
				toolSlots = toolSlots + tc
				for ti = 1, tc do
					local ok, _icon, stack, _usable, name, questItemId = pcall(getToolInfo, ji, ti)
					if ok then
						stack = tonumber(stack) or 0
						local fmt, raw = BossEssenceResolveToolName(ji, ti, name, questItemId)
						local shown = (fmt ~= "" and fmt) or raw or name
						local low = NormDoorPlace(shown or "")
						if low:find("essence", 1, true) or stack > 0 then
							addName(("q%dtool"):format(ji), shown, stack)
						end
						if stack > 0 and (BossEssenceToolNameHit(fmt, wantRashomta, wantSahdina)
							or BossEssenceToolNameHit(raw, wantRashomta, wantSahdina)
							or BossEssenceToolNameHit(name, wantRashomta, wantSahdina)) then
							self._bossToolDump = table.concat(names, "; ")
							return true
						end
					end
				end
			end
		end
		if #names == 0 then
			names[1] = ("(none) journalQuests=%d toolSlots=%d"):format(nq, toolSlots)
		end
	end
	self._bossToolDump = (#names > 0) and table.concat(names, "; ") or "(none)"
	return false
end

-- Backpack + virtual bag, throttled. Only rows whose name contains "essence".
function Features:RefreshBossEssenceBagScan()
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	if self._bossBagEssence and (self._bossBagScanAt or 0) + 0.5 > now then
		return
	end
	self._bossBagScanAt = now
	local found = {}
	local bags = {
		{ id = _G.BAG_BACKPACK or 1, tag = "backpack" },
		{ id = _G.BAG_VIRTUAL or 5, tag = "virtual" },
	}
	local getSize = _G.GetBagSize
	local getName = _G.GetItemName
	local getLink = _G.GetItemLink
	local getStack = _G.GetSlotStackSize
	if getSize then
		for b = 1, #bags do
			local bag = bags[b]
			local okS, sz = pcall(getSize, bag.id)
			sz = (okS and tonumber(sz)) or 0
			if sz > 240 then sz = 240 end
			for slot = 0, sz do
				local stack = 0
				if getStack then
					local okSt, st = pcall(getStack, bag.id, slot)
					if okSt then stack = tonumber(st) or 0 end
				end
				if stack > 0 then
					local nm = ""
					if getLink then
						local okL, link = pcall(getLink, bag.id, slot)
						if okL and link and link ~= "" then
							nm = FormatQuestItemName(LootItemPlainName(link))
						end
					end
					if (nm == "" or not nm) and getName then
						local okN, raw = pcall(getName, bag.id, slot)
						if okN and raw then nm = FormatQuestItemName(raw) end
					end
					local low = NormDoorPlace(nm or "")
					if low:find("essence", 1, true) then
						found[#found + 1] = { name = nm, stack = stack, tag = bag.tag }
						if #found >= 8 then break end
					end
				end
			end
			if #found >= 8 then break end
		end
	end
	self._bossBagEssence = found
end

function Features:BossEssenceHeldNames()
	return self._bossToolDump or "(none)"
end

-- Seal can be journal-current right after the kill while the orb is still on
-- the ground. Only treat as complete when a pickup was already noted.
function Features:IsBossEssenceLaterSealCurrent(goal)
	if not self:IsNamedBossEssenceCollectGoal(goal) then return false end
	local wantRashomta, wantSahdina = BossEssenceWantKeys(goal)
	local quest = goal.quest and CGV.Quests and CGV.Quests:GetQuest(goal.quest)
	local function SealTextHit(t)
		t = (t or ""):lower()
		if t == "" then return false end
		if not (t:find("seal", 1, true) and t:find("activate", 1, true)) then
			return false
		end
		if wantRashomta and t:find("spider", 1, true) then return true end
		if wantSahdina and t:find("scorpion", 1, true) then return true end
		return false
	end
	if quest then
		local active = quest.activeStepTrackerText or quest.activeStepText or ""
		if SealTextHit(active) then return true end
		if quest.steps then
			for _, s in ipairs(quest.steps) do
				if SealTextHit(s.trackerText) or SealTextHit(s.text) then
					return true
				end
				if s.conditions then
					for _, c in ipairs(s.conditions) do
						if SealTextHit(c.text) then return true end
					end
				end
			end
		end
	end
	return false
end

-- Pickup is an aura on the player, not a bag item. Name must be the essence
-- (spider/rashomta or scorpion/sahdina). A bare "spider" combat debuff does not count.
local function BossEssenceAuraKind(name)
	local n = NormDoorPlace(FormatQuestItemName(name or ""))
	n = n:gsub("%^%a+", "")
	if n == "" or n:find("seal", 1, true) then return nil end
	local essence = n:find("essence", 1, true) ~= nil
	local spider = n:find("spider", 1, true) or n:find("rashomta", 1, true)
	local scorp = n:find("scorpion", 1, true) or n:find("sahdina", 1, true)
	if essence and spider then return "spider" end
	if essence and scorp then return "scorpion" end
	if n:find("rashomta", 1, true) then return "spider" end
	if n:find("sahdina", 1, true) then return "scorpion" end
	return nil
end

function Features:ApplyBossEssenceAura(kind, name)
	if not kind then return end
	self._bossEssencePickup = self._bossEssencePickup or {}
	if self._bossEssencePickup[kind] then return end
	self:NoteBossEssencePickup(kind, "aura", name)
	local step = CGV.CurrentStep
	if step and step.goals then
		for i = 1, #step.goals do
			local g = step.goals[i]
			if g and self:IsNamedBossEssenceCollectGoal(g) then
				local wantR, wantS = BossEssenceWantKeys(g)
				if (kind == "spider" and wantR) or (kind == "scorpion" and wantS) then
					g._boss_essence_picked = true
					g.interact_assist_done = true
					g.override = true
				end
			end
		end
	end
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

-- Print each new player buff once while 81/85 is current. Advance on the essence aura.
function Features:ScanPlayerBuffsForBossEssence(reason)
	if not self:CurrentStepHasBossEssenceCollect() then return end
	local getNum = _G.GetNumBuffs
	local getInfo = _G.GetUnitBuffInfo
	if not getNum or not getInfo then return end
	local step = CGV.CurrentStep
	local stepKey = tostring(step and step.num or "?")
	if self._bossAuraStep ~= stepKey then
		self._bossAuraStep = stepKey
		self._bossAuraSeen = {}
	end
	self._bossAuraSeen = self._bossAuraSeen or {}
	local okN, n = pcall(getNum, "player")
	n = (okN and tonumber(n)) or 0
	for i = 1, n do
		-- buffName, times, slot, stack, icon, buffType, effectType, abilityType,
		-- statusEffectType, abilityId, ...
		local ok, buffName, _, _, _, _, _, _, _, _, _, abilityId = pcall(getInfo, "player", i)
		if ok then
			local name = FormatQuestItemName(buffName or "")
			local id = tonumber(abilityId)
			if (name == "" or not name) and id and _G.GetAbilityName then
				local okA, an = pcall(_G.GetAbilityName, id)
				if okA and an then name = FormatQuestItemName(an) end
			end
			local key = tostring(id or 0) .. "|" .. NormDoorPlace(name or "")
			if key ~= "0|" and not self._bossAuraSeen[key] then
				self._bossAuraSeen[key] = true
				BossEssenceDebug(("player effect name='%s' abilityId=%s via %s"):format(
					tostring(name), tostring(abilityId), tostring(reason or "scan")), true)
			end
			local kind = BossEssenceAuraKind(name)
			if not kind and id and _G.GetAbilityName then
				local okA, an = pcall(_G.GetAbilityName, id)
				if okA then kind = BossEssenceAuraKind(an) end
			end
			if kind then
				self:ApplyBossEssenceAura(kind, name)
			end
		end
	end
end

local function BossEssenceEffectLabel(changeType)
	if changeType == _G.EFFECT_RESULT_GAINED or changeType == 1 then return "GAINED" end
	if changeType == _G.EFFECT_RESULT_FADED or changeType == 2 then return "FADED" end
	if changeType == _G.EFFECT_RESULT_UPDATED or changeType == 3 then return "UPDATED" end
	if changeType == _G.EFFECT_RESULT_FULL_REFRESH or changeType == 4 then return "REFRESH" end
	return tostring(changeType)
end

-- ZoS: changeType, effectSlot, effectName, unitTag, ..., abilityId
function Features:OnBossEssenceEffectChanged(changeType, _effectSlot, effectName, unitTag,
	_beginTime, _endTime, _stackCount, _iconName, _buffType, _effectType, _abilityType,
	_statusEffectType, _unitName, _unitId, abilityId)
	if not self:CurrentStepHasBossEssenceCollect() then return end
	local tag = tostring(unitTag or "")
	if tag ~= "" and tag ~= "player" then return end
	local label = BossEssenceEffectLabel(changeType)
	if label == "FADED" then return end
	local name = FormatQuestItemName(effectName or "")
	local id = tonumber(abilityId)
	if (name == "" or not name) and id and _G.GetAbilityName then
		local ok, an = pcall(_G.GetAbilityName, id)
		if ok and an then name = FormatQuestItemName(an) end
	end
	if label == "GAINED" or label == "REFRESH" then
		BossEssenceDebug(("EVENT_EFFECT_CHANGED %s unit=%s name='%s' abilityId=%s"):format(
			label, tostring(unitTag), tostring(name), tostring(abilityId)), true)
	end
	local kind = BossEssenceAuraKind(name)
	if kind then
		self:ApplyBossEssenceAura(kind, name)
		return
	end
	self:ScanPlayerBuffsForBossEssence(label)
end

function Features:OnBossEssenceQuestCondition(questName, conditionText, curr, newVal, maxValue,
	isComplete, isConditionComplete)
	if not self:CurrentStepHasBossEssenceCollect() then return end
	BossEssenceDebug(("EVENT_QUEST_CONDITION quest=%s cond='%s' %s→%s/%s complete=%s condDone=%s"):format(
		tostring(questName), tostring(conditionText), tostring(curr), tostring(newVal),
		tostring(maxValue), tostring(isComplete), tostring(isConditionComplete)), true)
	local n = NormDoorPlace(conditionText or "")
	if n == "" or n:find("seal", 1, true) then return end
	local done = isConditionComplete or isComplete
	local maxv, nv = tonumber(maxValue), tonumber(newVal)
	if not done and maxv and maxv > 0 and nv and nv >= maxv then done = true end
	if not done then return end
	local kind = BossEssenceAuraKind(conditionText) or BossEssenceKindFromName(conditionText)
	if not kind and n:find("essence", 1, true) then
		if n:find("spider", 1, true) or n:find("rashomta", 1, true) then kind = "spider" end
		if n:find("scorpion", 1, true) or n:find("sahdina", 1, true) then kind = "scorpion" end
	end
	if kind then
		self:ApplyBossEssenceAura(kind, conditionText)
	end
end

function Features:IsBossEssenceComplete(goal)
	if not self:IsNamedBossEssenceCollectGoal(goal) then return false end
	if goal.interact_assist_done or goal._boss_essence_picked then return true end
	if self:IsBossEssenceHeld(goal) then return true end
	-- Pickup event noted (interact / quest_tool / loot), or Seal only after pickup.
	if self:IsBossEssencePickupSeen(goal) then return true end
	return false
end

function Features:SyncBossEssenceFromHeld()
	if self.ScanPlayerBuffsForBossEssence then
		self:ScanPlayerBuffsForBossEssence("sync")
	end
	local step = CGV.CurrentStep
	if not step or not step.goals then return end
	local any = false
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsNamedBossEssenceCollectGoal(g) and not g.interact_assist_done then
			if self:IsBossEssenceHeld(g) then
				local wantR, wantS = BossEssenceWantKeys(g)
				self._bossEssencePickup = self._bossEssencePickup or {}
				if wantR then
					self._bossEssencePickup.spider = true
					g._boss_essence_picked = true
				end
				if wantS then
					self._bossEssencePickup.scorpion = true
					g._boss_essence_picked = true
				end
				g.interact_assist_done = true
				g.override = true
				BossEssenceDebug("complete via held sync", true)
				any = true
			end
		end
	end
	if any and CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

function Features:OnBossEssenceQuestToolUpdated(_journalIndex, questName, countDelta,
	_icon, questItemId, questItemName)
	local plain = questItemName
	if (not plain or plain == "") and questItemId and _G.GetQuestItemName then
		local ok, nm = pcall(_G.GetQuestItemName, questItemId)
		if ok then plain = nm end
	end
	plain = FormatQuestItemName(plain or "")
	local kind = BossEssenceKindFromName(plain)
	local onStep = self:CurrentStepHasBossEssenceCollect()
	local low = NormDoorPlace(plain)
	if onStep or kind or low:find("essence", 1, true) then
		BossEssenceDebug(("EVENT_QUEST_TOOL_UPDATED quest=%s delta=%s item='%s' id=%s"):format(
			tostring(questName), tostring(countDelta), tostring(plain),
			tostring(questItemId)), true)
	end
	if kind and (tonumber(countDelta) or 0) > 0 then
		self:NoteBossEssencePickup(kind, "quest_tool", plain)
		return
	end
	if onStep then
		self:SyncBossEssenceFromHeld()
	end
end

function Features:OnBossEssenceLootReceived(receivedBySelf, itemNameOrLink, quantity)
	if receivedBySelf == false then return end
	local plain = FormatQuestItemName(LootItemPlainName(itemNameOrLink))
	local kind = BossEssenceKindFromName(plain)
	local onStep = self:CurrentStepHasBossEssenceCollect()
	if onStep or kind then
		BossEssenceDebug(("EVENT_LOOT_RECEIVED item='%s' qty=%s"):format(
			tostring(plain), tostring(quantity or 1)), true)
	end
	if kind then
		self:NoteBossEssencePickup(kind, "loot", plain)
		return
	end
	if onStep then
		self:SyncBossEssenceFromHeld()
	end
end

function Features:OnBossEssenceInventorySlot(bagId, slotId, isNewItem, stackChange)
	local name = ""
	if _G.GetItemLink and bagId ~= nil and slotId ~= nil then
		local ok, link = pcall(_G.GetItemLink, bagId, slotId)
		if ok and link and link ~= "" then
			name = LootItemPlainName(link)
		end
	end
	if (name == "" or not name) and _G.GetItemName and bagId ~= nil and slotId ~= nil then
		local ok, nm = pcall(_G.GetItemName, bagId, slotId)
		if ok and nm then name = nm end
	end
	local plain = FormatQuestItemName(name or "")
	local low = NormDoorPlace(plain)
	local change = tonumber(stackChange) or 0
	local onStep = self:CurrentStepHasBossEssenceCollect()
	local essence = low:find("essence", 1, true) ~= nil
	-- One line per pickup-ish slot update (essence name, or a new stack on this step).
	if essence or (onStep and (isNewItem or change > 0)) then
		BossEssenceDebug(("EVENT_INVENTORY bag=%s slot=%s new=%s change=%s item='%s'"):format(
			tostring(bagId), tostring(slotId), tostring(isNewItem), tostring(stackChange),
			tostring(plain)), essence)
	end
	if not essence or change < 0 then return end
	local kind = BossEssenceKindFromName(plain)
	if kind and (isNewItem or change > 0) then
		self:NoteBossEssencePickup(kind, "inventory", plain)
	end
end

function Features:OnBossEssenceInteract(result, targetName)
	local success = _G.CLIENT_INTERACT_RESULT_SUCCESS
	if success ~= nil and result ~= nil and result ~= success then return end
	if not self:CurrentStepHasBossEssenceCollect() then return end
	local plain = FormatQuestItemName(targetName or "")
	local kind = BossEssenceInteractKind(plain)
	-- Always print the interact target on this step so we see the real name.
	BossEssenceDebug(("CLIENT_INTERACT result=%s name='%s' kind=%s"):format(
		tostring(result), tostring(targetName), tostring(kind)), true)
	if not kind then return end
	self:NoteBossEssencePickup(kind, "interact", plain)
	local step = CGV.CurrentStep
	if step and step.goals then
		for i = 1, #step.goals do
			local g = step.goals[i]
			if g and self:IsNamedBossEssenceCollectGoal(g) then
				local wantR, wantS = BossEssenceWantKeys(g)
				if (kind == "spider" and wantR) or (kind == "scorpion" and wantS) then
					g.interact_assist_done = true
					g.override = true
				end
			end
		end
	end
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

function Features:CurrentStepHasBossEssenceCollect()
	local step = CGV.CurrentStep
	if not step or not step.goals then return false end
	for i = 1, #step.goals do
		if self:IsNamedBossEssenceCollectGoal(step.goals[i]) then return true end
	end
	return false
end

function Features:IsNamedCollectGoal(goal)
	if not goal or goal.optional or goal.lorebook_book or goal.force_nocomplete then
		return false
	end
	-- Regex multi-collect |q (.*Collect Essence.*) — journal owns the tally.
	local cond = goal.questcondtxt or ""
	if cond:find(".*", 1, true) or cond:find("*", 1, true) then return false end
	-- Named Collect is ONLY for local `|count N` pickups when the journal hint
	-- stays stuck (Dwarven Crystal 0/2). Plain Collect+|q (Fork, Staff,
	-- Rashomta's Essence, Essences) must journal-green like last night — debug
	-- showed those waiting forever on "loot of 'fork'" under bare Named Collect.
	-- Fork held-item catch-up is IsRetrieveForkHeld (not Named Collect).
	if not (goal.count and goal.count > 0) then return false end
	if self:IsNamedExamineGoal(goal) or self:IsNamedTakeGoal(goal)
		or self:IsNamedActivateGoal(goal) or self:IsNamedDestroyGoal(goal) then
		return false
	end
	if goal.action == "Search" or goal.action == "search" then return false end
	local label = NormDoorPlace(goal.text or "")
	if label:find("^search%s+") then return false end
	if goal.action == "collect" or goal.action == "Collect" then return true end
	return label:find("^collect%s+") ~= nil
end

function Features:ExtractNamedCollectWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*collect%s+", "")
		:gsub("^%s*the%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

-- Guide text + journal |q fragment (e.g. Collect Red Crystals) as match keys.
function Features:NamedCollectWants(goal)
	local wants = {}
	local seen = {}
	local function add(w)
		w = NormDoorPlace(w or "")
		if w == "" or seen[w] then return end
		seen[w] = true
		wants[#wants + 1] = w
	end
	add(self:ExtractNamedCollectWant(goal))
	local cond = NormDoorPlace(goal and goal.questcondtxt or "")
		:gsub("^%.*", ""):gsub("%.*$", "")
		:gsub("^%s*collect%s+", "")
		:gsub("^%s*the%s+", "")
		:match("^%s*(.-)%s*$") or ""
	add(cond)
	-- Dangerous Past: guide/journal say Red Crystal(s); quest item is Dwarven Crystal.
	-- Simply Misplaced boss essences: guide/|q say Rashomta's/Sahdina's; loot is
	-- "The Spider's Essence" / (likely) "The Scorpion's Essence".
	local aliases = {
		["red crystal"] = { "dwarven crystal", "red crystals", "dwarven crystals" },
		["red crystals"] = { "dwarven crystal", "red crystal", "dwarven crystals" },
		["dwarven crystal"] = { "red crystal", "red crystals", "dwarven crystals" },
		["dwarven crystals"] = { "dwarven crystal", "red crystal", "red crystals" },
		["rashomta's essence"] = {
			"the spider's essence", "spider's essence", "spider essence", "rashomtas essence",
		},
		["rashomtas essence"] = {
			"the spider's essence", "spider's essence", "rashomta's essence",
		},
		["sahdina's essence"] = {
			"the scorpion's essence", "scorpion's essence", "scorpion essence", "sahdinas essence",
		},
		["sahdinas essence"] = {
			"the scorpion's essence", "scorpion's essence", "sahdina's essence",
		},
		["the scorpion's essence"] = {
			"scorpion's essence", "sahdina's essence", "scorpion essence",
		},
		["scorpion's essence"] = {
			"the scorpion's essence", "sahdina's essence", "scorpion essence",
		},
		["the spider's essence"] = {
			"spider's essence", "rashomta's essence", "spider essence",
		},
		["spider's essence"] = {
			"the spider's essence", "rashomta's essence", "spider essence",
		},
	}
	local base = {}
	for i = 1, #wants do base[i] = wants[i] end
	for i = 1, #base do
		local list = aliases[base[i]]
		if list then
			for j = 1, #list do add(list[j]) end
		end
	end
	return wants
end

-- Red/Dwarven Crystal ↔ plurals; avoid matching next-step "Crystal Stand".
local function CollectNameMatches(place, want)
	if not place or place == "" or not want or want == "" then return false end
	if place:find("stand", 1, true) and want:find("crystal", 1, true)
		and not want:find("stand", 1, true) then
		return false
	end
	if PlaceNameMatchesWant(place, want) then return true end
	local placeS = place:gsub("s$", "")
	local wantS = want:gsub("s$", "")
	if placeS ~= place or wantS ~= want then
		if PlaceNameMatchesWant(placeS, wantS) then return true end
	end
	return false
end

function Features:NamedCollectItemMatchesGoal(plainName, goal)
	local n = NormDoorPlace(plainName or "")
	if #n < 3 then return false end
	local wants = self:NamedCollectWants(goal)
	for i = 1, #wants do
		if CollectNameMatches(n, wants[i]) then return true end
	end
	-- Boss essence Collect: guide says Rashomta's/Sahdina's; world/tool is
	-- "The Spider's Essence" / "The Scorpion's Essence".
	if self:IsNamedBossEssenceCollectGoal(goal) then
		local wantRashomta, wantSahdina = BossEssenceWantKeys(goal)
		if BossEssenceToolNameHit(plainName, wantRashomta, wantSahdina) then
			return true
		end
	end
	return false
end

function Features:GetCollectStepGotoDist(goal)
	return self:GetSearchStepGotoDist(goal)
end

function Features:CollectStepGotoNear(goal, maxDist)
	maxDist = maxDist or 25
	local myDist = self:GetCollectStepGotoDist(goal)
	if myDist == nil then return true end
	if myDist > maxDist then return false end
	local step = goal.parentStep
	local guide = step and step.parentGuide
	if not guide or not guide.steps or not step.num then return true end
	local from = math.max(1, step.num - 6)
	local to = math.min(#guide.steps, step.num + 6)
	for si = from, to do
		local s = guide.steps[si]
		if s and s ~= step and s.goals then
			for gi = 1, #s.goals do
				local g = s.goals[gi]
				if g and self:IsNamedCollectGoal(g) then
					local d = self:GetCollectStepGotoDist(g)
					if d and d + 0.75 < myDist then
						return false
					end
				end
			end
		end
	end
	return true
end

function Features:IsCollectFinishLocked()
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	return now < (self.collectFinishLockUntil or 0)
end

function Features:LockCollectFinish(seconds)
	seconds = seconds or 2.25
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	local untilT = now + seconds
	if (self.collectFinishLockUntil or 0) < untilT then
		self.collectFinishLockUntil = untilT
	end
end

function Features:GetNamedCollectNeed(goal)
	local need = tonumber(goal and goal.count) or 1
	if need < 1 then need = 1 end
	return need
end

function Features:GetNamedCollectHave(goal)
	return tonumber(goal and goal.named_collect_count) or 0
end

function Features:TryArmNamedCollect(goal)
	if not self:IsNamedCollectGoal(goal) then
		return false
	end
	if goal.interact_assist_done then return false end
	if self:IsCollectFinishLocked() then
		NamedCollectDebug("arm rejected: finish lock")
		return false
	end
	local dist = self:GetCollectStepGotoDist(goal)
	if not self:CollectStepGotoNear(goal, 25) then
		NamedCollectDebug(("arm rejected: proximity dist=%s (need <=25)"):format(
			dist ~= nil and string.format("%.1f", dist) or "nil"))
		return false
	end
	local want = self:ExtractNamedCollectWant(goal)
	if #want < 3 then
		NamedCollectDebug("arm rejected: want too short")
		return false
	end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	if a == "" and n == "" then
		-- Spider-loot Collect has no world reticle — waiting for EVENT_LOOT_RECEIVED.
		NamedCollectDebug(("waiting for loot of '%s' (have=%d/%d; no Collect reticle)"):format(
			want, self:GetNamedCollectHave(goal), self:GetNamedCollectNeed(goal)))
		return false
	end
	local nameOk = self:NamedCollectItemMatchesGoal(n, goal)
	-- World pedestals: Collect, Take, Pick, Examine, Use, Search, Activate, Destroy.
	local verbOk = a:find("collect", 1, true) or a:find("take", 1, true)
		or a:find("pick", 1, true) or a:find("examine", 1, true)
		or a:find("use", 1, true) or a:find("search", 1, true)
		or a:find("activate", 1, true) or a:find("destroy", 1, true)
		or a:find("loot", 1, true)
	-- Search/Loot on a corpse (Dwarven Spider): item is a quest tool, not the
	-- reticle name. Mark loot-watch; EVENT_QUEST_TOOL_UPDATED credits the crystal.
	local corpseLoot = (a:find("search", 1, true) or a:find("loot", 1, true)) and not nameOk
	if corpseLoot then
		goal._named_collect_loot_watch = true
		NamedCollectDebug(("loot-watch: action=%s name=%s want=%s (waiting for quest item)"):format(
			tostring(action or ""), tostring(name or ""), tostring(want or "")))
		return false
	end
	if not nameOk or not verbOk then
		NamedCollectDebug(("arm rejected: action=%s name=%s want=%s nameOk=%s verbOk=%s"):format(
			tostring(action or ""), tostring(name or ""), tostring(want or ""),
			tostring(nameOk), tostring(verbOk)))
		if self.namedCollectArmedGoal == goal then
			goal._named_collect_armed = nil
			self.namedCollectArmedGoal = nil
		end
		return false
	end
	goal._named_collect_armed = true
	self.namedCollectArmedGoal = goal
	NamedCollectDebug(("armed: action=%s name=%s want=%s have=%d/%d"):format(
		tostring(action or ""), tostring(name or ""), tostring(want or ""),
		self:GetNamedCollectHave(goal), self:GetNamedCollectNeed(goal)))
	return true
end

-- Credit one or more pickups (world interact or loot). Per-event finish lock
-- stops CLIENT_INTERACT + LOOT_RECEIVED double-count of the same crystal.
local function CreditNamedCollectPickup(self, goal, add, sourceLabel)
	if not goal or goal.interact_assist_done or not self:IsNamedCollectGoal(goal) then
		return false
	end
	if self:IsCollectFinishLocked() then
		NamedCollectDebug("credit ignored: finish lock ("..tostring(sourceLabel)..")")
		return false
	end
	if not self:CollectStepGotoNear(goal, 25) then
		NamedCollectDebug("credit ignored: proximity ("..tostring(sourceLabel)..")")
		return false
	end
	add = tonumber(add) or 1
	if add < 1 then add = 1 end
	local need = self:GetNamedCollectNeed(goal)
	local have = self:GetNamedCollectHave(goal)
	local room = need - have
	if room <= 0 then return false end
	if add > room then add = room end
	self:LockCollectFinish(2.25)
	goal._named_collect_armed = nil
	if self.namedCollectArmedGoal == goal then
		self.namedCollectArmedGoal = nil
	end
	goal.named_collect_count = have + add
	have = goal.named_collect_count
	NamedCollectDebug(("pickup %d/%d via %s"):format(have, need, tostring(sourceLabel or "?")), true)
	if have < need then
		if CGV.TryToCompleteStep then
			CGV:TryToCompleteStep(true)
		end
		return true
	end
	goal.interact_assist_done = true
	goal.override = true
	self:SuppressTalkAfterDoor()
	NamedCollectDebug(("finished %d/%d via %s"):format(have, need, tostring(sourceLabel or "?")), true)
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
	return true
end

local function FinishNamedCollectGoal(self, goal)
	CreditNamedCollectPickup(self, goal, 1, "interact")
end

-- True when the current step still has an incomplete Named Collect.
function Features:CurrentStepHasNamedCollect()
	local step = CGV.CurrentStep
	if not step or not step.goals then return false end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and not g.optional and not g.interact_assist_done and not g.force_nocomplete
			and self:IsNamedCollectGoal(g) then
			return true
		end
	end
	return false
end

-- Match plain item/quest-item name against current Named Collect goals and credit.
function Features:TryCreditNamedCollectByItemName(plainName, quantity, sourceLabel)
	local n = NormDoorPlace(plainName or "")
	if #n < 3 then return false end
	local step = CGV.CurrentStep
	if not step or not step.goals then return false end
	local qty = tonumber(quantity) or 1
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and not g.optional and not g.interact_assist_done and not g.force_nocomplete
			and self:IsNamedCollectGoal(g) then
			if self:NamedCollectItemMatchesGoal(n, g) then
				local want = self:ExtractNamedCollectWant(g)
				NamedCollectDebug(("%s item='%s' qty=%s want=%s"):format(
					tostring(sourceLabel or "item"), tostring(plainName),
					tostring(qty), tostring(want)), true)
				CreditNamedCollectPickup(self, g, qty, sourceLabel or "item")
				return true
			end
		end
	end
	return false
end

-- Sum stacks of matching quest tools / quest items (optionally for goal.quest).
-- logTools: when true (once per step under /cgv debug), print every tool name.
function Features:CountHeldQuestItemsForCollect(goal, logTools)
	if not goal or not self:IsNamedCollectGoal(goal) then return 0 end
	local getNum = _G.GetNumJournalQuests
	local getQName = _G.GetJournalQuestName
	local getToolCount = _G.GetQuestToolCount
	local getToolInfo = _G.GetQuestToolInfo
	local getNumSteps = _G.GetJournalQuestNumSteps
	local getNumConds = _G.GetJournalQuestNumConditions
	local getItemInfo = _G.GetQuestItemInfo
	if not getNum or not getToolCount or not getToolInfo then return 0 end
	local wantQuest = NormDoorPlace(goal.quest or "")
	local total = 0
	local nq = getNum() or 0
	for ji = 1, nq do
		local qn = ""
		if getQName then
			local ok, nm = pcall(getQName, ji)
			if ok then qn = NormDoorPlace(nm or "") end
		end
		local questOk = true
		if wantQuest ~= "" and qn ~= "" then
			questOk = PlaceNameMatchesWant(qn, wantQuest) or PlaceNameMatchesWant(wantQuest, qn)
		end
		if questOk then
			local tc = getToolCount(ji) or 0
			for ti = 1, tc do
				local ok, _icon, stack, _usable, name = pcall(getToolInfo, ji, ti)
				if ok then
					name = name or ""
					stack = tonumber(stack) or 0
					if logTools then
						NamedCollectDebug(("quest tool [%s] '%s' x%d"):format(
							tostring(qn), tostring(name), stack), true)
					end
					if stack > 0 and self:NamedCollectItemMatchesGoal(name, goal) then
						total = total + stack
					end
				end
			end
			if getNumSteps and getNumConds and getItemInfo then
				local steps = getNumSteps(ji) or 0
				for si = 1, steps do
					local conds = getNumConds(ji, si) or 0
					for ci = 1, conds do
						local ok, _icon, stack, name = pcall(getItemInfo, ji, si, ci)
						if ok then
							name = name or ""
							stack = tonumber(stack) or 0
							if logTools and name ~= "" then
								NamedCollectDebug(("quest item [%s] '%s' x%d"):format(
									tostring(qn), tostring(name), stack), true)
							end
							if stack > 0 and self:NamedCollectItemMatchesGoal(name, goal) then
								total = total + stack
							end
						end
					end
				end
			end
		end
	end
	return total
end

-- On step focus / complete check: if he already holds N Dwarven Crystals, set count / green.
function Features:SyncNamedCollectFromHeld()
	local step = CGV.CurrentStep
	if not step or not step.goals then return end
	local stepKey = tostring(step.num) .. ":" .. tostring(self:ExtractNamedCollectWant(step.goals[1]) or "")
	local logTools = false
	do
		local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
		if p and p.debug and self._ncolHeldLogKey ~= stepKey then
			self._ncolHeldLogKey = stepKey
			logTools = true
		end
	end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and not g.optional and not g.force_nocomplete
			and self:IsNamedCollectGoal(g) and not g.interact_assist_done then
			local held = self:CountHeldQuestItemsForCollect(g, logTools)
			local need = self:GetNamedCollectNeed(g)
			local have = self:GetNamedCollectHave(g)
			if logTools or held > have then
				NamedCollectDebug(("held sync want=%s held=%d have=%d need=%d"):format(
					tostring(self:ExtractNamedCollectWant(g)), held, have, need), true)
			end
			if held > have then
				local setTo = held
				if setTo > need then setTo = need end
				g.named_collect_count = setTo
				if setTo >= need then
					g.interact_assist_done = true
					g.override = true
					NamedCollectDebug(("finished %d/%d via held"):format(setTo, need), true)
				else
					NamedCollectDebug(("pickup %d/%d via held"):format(setTo, need), true)
				end
				if CGV.TryToCompleteStep then
					CGV:TryToCompleteStep(true)
				end
			end
		end
	end
end

-- Bag loot (non-quest): item name matches Collect want.
function Features:OnNamedCollectLootReceived(receivedBySelf, itemNameOrLink, quantity)
	if receivedBySelf == false then return end
	if self:CurrentStepHasNamedCollect() then
		NamedCollectDebug(("EVENT_LOOT_RECEIVED self=%s raw=%s qty=%s"):format(
			tostring(receivedBySelf), tostring(itemNameOrLink), tostring(quantity or 1)), true)
	end
	local plain = LootItemPlainName(itemNameOrLink)
	self:TryCreditNamedCollectByItemName(plain, quantity or 1, "loot")
end

-- Quest items (Red Crystal): ZoS uses EVENT_QUEST_TOOL_UPDATED, not LOOT_RECEIVED.
-- Args: journalIndex, questName, countDelta, icon, questItemId, name
function Features:OnNamedCollectQuestToolUpdated(journalIndex, questName, countDelta,
	_icon, questItemId, questItemName)
	local delta = tonumber(countDelta) or 0
	local plain = questItemName
	if (not plain or plain == "") and questItemId and _G.GetQuestItemName then
		local ok, nm = pcall(_G.GetQuestItemName, questItemId)
		if ok then plain = nm end
	end
	plain = plain or ""
	if self:CurrentStepHasNamedCollect() then
		NamedCollectDebug(("EVENT_QUEST_TOOL_UPDATED quest=%s delta=%s item='%s' id=%s"):format(
			tostring(questName), tostring(delta), tostring(plain), tostring(questItemId)), true)
	end
	if delta <= 0 then return end
	self:TryCreditNamedCollectByItemName(plain, delta, "quest_tool")
end

-- Inventory slot (BAG_BACKPACK / BAG_VIRTUAL): new stacks while Named Collect is current.
function Features:OnNamedCollectInventorySlot(bagId, slotId, isNewItem, _sound, _reason, stackChange)
	if not self:CurrentStepHasNamedCollect() then return end
	local change = tonumber(stackChange) or 0
	if not isNewItem and change <= 0 then
		NamedCollectDebug(("EVENT_INVENTORY_SINGLE_SLOT_UPDATE bag=%s slot=%s new=%s change=%s (ignored)"):format(
			tostring(bagId), tostring(slotId), tostring(isNewItem), tostring(stackChange)), true)
		return
	end
	local name = ""
	if _G.GetItemLink and bagId ~= nil and slotId ~= nil then
		local ok, link = pcall(_G.GetItemLink, bagId, slotId)
		if ok and link and link ~= "" then
			name = LootItemPlainName(link)
		end
	end
	if (name == "" or not name) and _G.GetItemName and bagId ~= nil and slotId ~= nil then
		local ok, nm = pcall(_G.GetItemName, bagId, slotId)
		if ok and nm then name = nm end
	end
	NamedCollectDebug(("EVENT_INVENTORY_SINGLE_SLOT_UPDATE bag=%s slot=%s new=%s change=%s item='%s'"):format(
		tostring(bagId), tostring(slotId), tostring(isNewItem), tostring(stackChange),
		tostring(name)), true)
	if change < 1 then change = 1 end
	if name and name ~= "" then
		self:TryCreditNamedCollectByItemName(name, change, "inventory")
	end
end

-- Debug-only: journal condition / quest advanced while Named Collect is current.
function Features:OnNamedCollectQuestDebug(kind, detail)
	if not self:CurrentStepHasNamedCollect() then return end
	NamedCollectDebug(("%s %s"):format(tostring(kind), tostring(detail or "")), true)
end

function Features:IsNamedCollectFinished(goal)
	return goal and goal.interact_assist_done and self:IsNamedCollectGoal(goal)
end

-- `|opt` Collect / Search+|q: same vanish / CLIENT_INTERACT path as Take and Use|opt.
-- Non-|opt Collect uses Named Collect (above). Do not call IsOpenEnterDoorGoal.
function Features:IsOptionalCollectQuestGoal(goal)
	if not goal or not goal.optional or not goal.quest then return false end
	if goal.lorebook_book then return false end
	if self:IsNamedExamineGoal(goal) or self:IsNamedTakeGoal(goal)
		or self:IsNamedActivateGoal(goal) or self:IsNamedDestroyGoal(goal)
		or self:IsNamedCollectGoal(goal) then
		return false
	end
	-- Non-|opt Search is Named Search (Moons-style); |opt Search stays here.
	if self:IsNamedSearchGoal(goal) then return false end
	if self:IsOptionalUseQuestGoal(goal) then return false end
	if self:IsTravelGoal(goal) or self:IsOpenMapGoal(goal) or self:IsBoatGoal(goal) then return false end
	if goal.action == "collect" then return true end
	local label = NormDoorPlace(goal.text or "")
	return label:find("^collect%s+") ~= nil or label:find("^search%s+") ~= nil
end

function Features:ExtractCollectWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*collect%s+", "")
		:gsub("^%s*search%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

function Features:TryArmOptionalCollect(goal)
	if not self:IsOptionalCollectQuestGoal(goal) or goal.interact_assist_done then return false end
	local want = self:ExtractCollectWant(goal)
	if #want < 4 then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	-- Bodies often show Search; floating essences Use/Collect; bags Take.
	local matching = (a:find("collect", 1, true) or a:find("search", 1, true)
		or a:find("take", 1, true) or a:find("use", 1, true))
		and PlaceNameMatchesWant(n, want)
	if matching then
		goal._collect_armed = true
		self.collectArmedGoal = goal
		return true
	end
	if self.collectArmedGoal == goal then
		goal._collect_armed = nil
		self.collectArmedGoal = nil
	end
	return false
end

local function FinishOptionalCollectGoal(self, goal)
	if not goal or goal.interact_assist_done then return end
	goal.interact_assist_done = true
	goal._collect_armed = nil
	goal.override = true
	self.collectArmedGoal = nil
end

-----------------------------------------
-- NAMED SEARCH (Worm Cultist bodies, etc.)
-- Moons-Stone style: finish THIS step on Search CLIENT_INTERACT even while a
-- shared |q stays 0/1 until every body is done. Identical names → require near
-- the step's sibling goto so searching a different body does not green early.
-- |opt Search stays on OptionalCollect (journal/vanish).
-----------------------------------------

function Features:IsNamedSearchGoal(goal)
	-- Non-|opt only (|opt Search stays on OptionalCollect — no recursion).
	if not goal or goal.optional or goal.lorebook_book or goal.force_nocomplete then
		return false
	end
	if self:IsNamedExamineGoal(goal) or self:IsNamedTakeGoal(goal)
		or self:IsNamedActivateGoal(goal) or self:IsNamedDestroyGoal(goal)
		or self:IsNamedCollectGoal(goal) then
		return false
	end
	if goal.action == "Search" or goal.action == "search" then return true end
	local label = NormDoorPlace(goal.text or "")
	return label:find("^search%s+") ~= nil
end

function Features:ExtractSearchWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*search%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

-- Distance to this Search step's sibling goto (yards), or nil if none.
function Features:GetSearchStepGotoDist(goal)
	local step = goal and goal.parentStep
	if not step or not step.goals then return nil end
	local best = nil
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and g.action == "goto" and g.x and g.y then
			local dist = CGV.Pointer and CGV.Pointer:GetDistToCoords(g.map, g.x, g.y)
			if dist and (not best or dist < best) then best = dist end
		end
	end
	return best
end

-- One body must not green two steps: (1) within maxDist of THIS goto, and
-- (2) THIS step's goto is nearest among nearby Search steps (bodies ~10–20 yd
-- apart beat a flat 25 yd circle). No goto → allow (single Search).
function Features:SearchStepGotoNear(goal, maxDist)
	maxDist = maxDist or 15
	local myDist = self:GetSearchStepGotoDist(goal)
	if myDist == nil then return true end
	if myDist > maxDist then return false end
	local step = goal.parentStep
	local guide = step and step.parentGuide
	if not guide or not guide.steps or not step.num then return true end
	local from = math.max(1, step.num - 6)
	local to = math.min(#guide.steps, step.num + 6)
	for si = from, to do
		local s = guide.steps[si]
		if s and s ~= step and s.goals then
			for gi = 1, #s.goals do
				local g = s.goals[gi]
				if g and self:IsNamedSearchGoal(g) then
					local d = self:GetSearchStepGotoDist(g)
					-- Other Search step's goto is closer → not this body's step.
					if d and d + 0.75 < myDist then
						return false
					end
				end
			end
		end
	end
	return true
end

-- After one Search finishes, ignore arm/loot/busy until the lock ends so the
-- same body's loot window cannot green the next step.
function Features:IsSearchFinishLocked()
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	return now < (self.searchFinishLockUntil or 0)
end

function Features:LockSearchFinish(seconds)
	seconds = seconds or 2.0
	local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
	local untilT = now + seconds
	if (self.searchFinishLockUntil or 0) < untilT then
		self.searchFinishLockUntil = untilT
	end
end

function Features:TryArmNamedSearch(goal)
	if not goal or not self:IsNamedSearchGoal(goal) or goal.interact_assist_done then
		return false
	end
	-- Fresh Search reticle only — never arm during the prior body's loot lock.
	if self:IsSearchFinishLocked() then return false end
	if not self:SearchStepGotoNear(goal, 15) then return false end
	local want = self:ExtractSearchWant(goal)
	if #want < 4 then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	-- Require live Search verb (not leftover loot / empty reticle after advance).
	local matching = a:find("search", 1, true) and PlaceNameMatchesWant(n, want)
	if matching then
		goal._search_armed = true
		self.searchArmedGoal = goal
		return true
	end
	if self.searchArmedGoal == goal then
		goal._search_armed = nil
		self.searchArmedGoal = nil
	end
	return false
end

local function FinishNamedSearchGoal(self, goal)
	if not goal or goal.interact_assist_done then return end
	if self:IsSearchFinishLocked() then return end
	if not self:SearchStepGotoNear(goal, 15) then return end
	goal.interact_assist_done = true
	goal._search_armed = nil
	goal.override = true
	self.searchArmedGoal = nil
	-- Lock through loot open/close so step N+1 cannot arm/finish on this body.
	self:LockSearchFinish(2.25)
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

function Features:IsNamedSearchFinished(goal)
	return goal and goal.interact_assist_done and self:IsNamedSearchGoal(goal)
end

-----------------------------------------
-- HIDE / HIDEYHOLE
-----------------------------------------

Features.hideArmedGoal = nil
Features.hideWasInHole = false
Features.hideSawBusy = false

-- `'Hide _Hiding Spot_'` / `'Hide _Rock_'` — text action, not Examine/Take/Use.
function Features:IsHideGoal(goal)
	if not goal or goal.lorebook_book then return false end
	if self:IsNamedExamineGoal(goal) or self:IsNamedTakeGoal(goal)
		or self:IsNamedActivateGoal(goal) or self:IsNamedDestroyGoal(goal) then
		return false
	end
	if self:IsOptionalUseQuestGoal(goal) then return false end
	if self:IsOptionalCollectQuestGoal(goal) then return false end
	if self:IsTravelGoal(goal) or self:IsOpenMapGoal(goal) then return false end
	local label = NormDoorPlace(goal.text or "")
	-- "Hide and Wait…" is a different pattern; still starts with hide.
	return label:find("^hide%s+") ~= nil
end

function Features:ExtractHideWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*hide%s+and%s+", "")
		:gsub("^%s*hide%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

-- True while the player is inside a hideyhole. ZoS has no IsInHideyHole();
-- use INTERACTION_HIDEYHOLE and GetGameCameraInteractableActionInfo's
-- ADDITIONAL_INTERACT_INFO_IN_HIDEYHOLE (Exit Hideyhole reticle).
function Features:PlayerInHideyHole()
	if _G.GetInteractionType and _G.INTERACTION_HIDEYHOLE then
		local ok, typ = pcall(_G.GetInteractionType)
		if ok and typ == _G.INTERACTION_HIDEYHOLE then return true end
	end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	local inHoleInfo = _G.ADDITIONAL_INTERACT_INFO_IN_HIDEYHOLE
	if getInteract and inHoleInfo ~= nil then
		local ok, action, name, _b, _o, additionalInfo = pcall(function()
			return getInteract()
		end)
		if ok and additionalInfo == inHoleInfo then return true end
		if ok then
			local a = NormDoorPlace(action or "")
			local n = NormDoorPlace(name or "")
			-- Leave/Exit prompt while still in the hole.
			if (a:find("leave", 1, true) or a:find("exit", 1, true))
				and (n == "" or n:find("hid", 1, true) or n:find("hole", 1, true)) then
				return true
			end
		end
	end
	return false
end

-- Still mid-hide (hole or eavesdrop chatter) — do not treat as "left".
function Features:IsStillHideInteracting()
	if not _G.GetInteractionType then return false end
	local ok, typ = pcall(_G.GetInteractionType)
	if not ok or typ == nil then return false end
	if _G.INTERACTION_NONE and typ == _G.INTERACTION_NONE then return false end
	if _G.INTERACTION_HIDEYHOLE and typ == _G.INTERACTION_HIDEYHOLE then return true end
	if _G.INTERACTION_CONVERSATION and typ == _G.INTERACTION_CONVERSATION then return true end
	return false
end

-- Range gate (~30 yd) on real hide arms — never arm from distance alone.
function Features:HideStepGotoNear(goal, maxDist)
	maxDist = maxDist or 30
	local step = goal and goal.parentStep
	if not step or not step.goals then return true end -- no goto → allow
	local best = nil
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and g.action == "goto" and g.x and g.y then
			local dist = CGV.Pointer and CGV.Pointer:GetDistToCoords(g.map, g.x, g.y)
			if dist and (not best or dist < best) then best = dist end
		end
	end
	if best == nil then return true end
	return best <= maxDist
end

function Features:IsHideGoalFinished(goal)
	return goal and self:IsHideGoal(goal) and goal.hide_done
end

local function FinishHideGoal(self, goal)
	if not goal or goal.hide_done then return end
	goal.hide_done = true
	goal._hide_armed = nil
	self.hideArmedGoal = nil
	self.hideWasInHole = false
	self.hideSawBusy = false
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

function Features:ArmHideGoal(goal, reason)
	if not goal or goal.hide_done or not self:IsHideGoal(goal) then return false end
	-- Never arm from bare proximity — caller must prove hideyhole / Hide reticle.
	if not self:HideStepGotoNear(goal, 30) then return false end
	goal._hide_armed = true
	self.hideArmedGoal = goal
	if reason == "hole" then
		self.hideWasInHole = true
		self.hideSawBusy = true
	end
	return true
end

function Features:TryArmHideFromReticle(goal)
	if not goal or goal.hide_done or goal._hide_armed then
		if goal and goal._hide_armed then return true end
		return false
	end
	if not self:IsHideGoal(goal) then return false end
	if not self:HideStepGotoNear(goal, 30) then return false end
	local want = self:ExtractHideWant(goal)
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	-- Hide / Use Hiding Spot reticle (not Examine / Talk).
	local hideVerb = a:find("hide", 1, true)
		or (a:find("use", 1, true) and (n:find("hiding", 1, true) or n:find("hide", 1, true)
			or (#want >= 3 and PlaceNameMatchesWant(n, want))))
	if not hideVerb then return false end
	if #want >= 3 and n ~= "" and not PlaceNameMatchesWant(n, want)
		and not n:find("hiding", 1, true) then
		return false
	end
	return self:ArmHideGoal(goal, "reticle")
end

function Features:PollHideState()
	local step = CGV.CurrentStep
	if not step or not step.goals then return end
	local goal = self.hideArmedGoal
	if goal and (goal.hide_done or goal.parentStep ~= step) then
		goal = nil
		self.hideArmedGoal = nil
	end
	if not goal then
		for i = 1, #step.goals do
			local g = step.goals[i]
			if g and self:IsHideGoal(g) and not g.hide_done and not g.force_nocomplete then
				goal = g
				break
			end
		end
	end
	if not goal then return end

	local inHole = self:PlayerInHideyHole()
	if inHole then
		self:ArmHideGoal(goal, "hole")
		self.hideWasInHole = true
		self.hideSawBusy = true
		return
	end

	-- Left the hideyhole after a real arm → finish. Stay put during eavesdrop chatter.
	if goal._hide_armed and self.hideWasInHole then
		if self:IsStillHideInteracting() then return end
		FinishHideGoal(self, goal)
		return
	end

	-- Reticle arm while near goto (still need leave / journal / busy-end to finish).
	self:TryArmHideFromReticle(goal)
end

-- INTERACT_BUSY: only count when already in hideyhole (Examine at 17 yd must not arm).
function Features:OnHideInteractBusy()
	-- Armed Activate (Moons / Crystal): INTERACT_BUSY = press started.
	-- Finish lock + nearest goto stop same-named step N+1 from greening.
	local act = self.activateArmedGoal
	if act and act._activate_armed and not act.interact_assist_done
		and self:IsNamedActivateGoal(act)
		and not self:IsActivateFinishLocked()
		and self:ActivateStepGotoNear(act, 15) then
		FinishNamedActivateGoal(self, act)
		return
	end
	-- Armed Destroy (Guardian Crystal): busy after Destroy/Activate/Use press.
	local dest = self.destroyArmedGoal
	if dest and dest._destroy_armed and not dest.interact_assist_done
		and self:IsNamedDestroyGoal(dest) then
		FinishNamedDestroyGoal(self, dest)
		return
	end
	-- Armed Search (Worm Cultist): busy / loot-open after Search press.
	local search = self.searchArmedGoal
	if search and search._search_armed and not search.interact_assist_done
		and self:IsNamedSearchGoal(search) then
		FinishNamedSearchGoal(self, search)
		return
	end
	-- Armed Named Collect (Red Crystal): busy after Collect/Take press.
	local ncol = self.namedCollectArmedGoal
	if ncol and ncol._named_collect_armed and not ncol.interact_assist_done
		and self:IsNamedCollectGoal(ncol)
		and not self:IsCollectFinishLocked()
		and self:CollectStepGotoNear(ncol, 25) then
		FinishNamedCollectGoal(self, ncol)
		return
	end
	if not self:PlayerInHideyHole() then return end
	local step = CGV.CurrentStep
	if not step or not step.goals then return end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsHideGoal(g) and not g.hide_done then
			self:ArmHideGoal(g, "hole")
			self.hideSawBusy = true
			return
		end
	end
end

-- Eavesdrop / hide chatter end after a real hide arm (busy/hole). Chatter alone must not finish.
function Features:OnHideEventEnd()
	local goal = self.hideArmedGoal
	if not goal or goal.hide_done or not goal._hide_armed then return end
	if goal.parentStep ~= CGV.CurrentStep then return end
	if not self.hideSawBusy and not self.hideWasInHole then return end
	-- Still in the hole — wait until leave (or journal).
	if self:PlayerInHideyHole() then return end
	FinishHideGoal(self, goal)
end

-- Journal finish only after a real hide arm; ignore empty conditionText (Examine skip).
function Features:TryFinishHideFromJournal(goal, conditionText)
	if not goal or not self:IsHideGoal(goal) or goal.hide_done then return false end
	if not goal._hide_armed then return false end
	if not conditionText or conditionText == "" then return false end
	local want = NormDoorPlace(goal.questcondtxt or "")
	local got = NormDoorPlace(conditionText)
	if want == "" or got == "" then return false end
	if got == want or got:find(want, 1, true) or want:find(got, 1, true) then
		FinishHideGoal(self, goal)
		return true
	end
	return false
end

function Features:OnHideQuestConditionChanged(_, journalIndex, _questName, conditionText, _prev, current, maxVal, isComplete)
	local step = CGV.CurrentStep
	if not step or not step.goals then return end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsHideGoal(g) and not g.hide_done and g._hide_armed then
			if isComplete or (maxVal and current and current >= maxVal and maxVal > 0) then
				if self:TryFinishHideFromJournal(g, conditionText) then
					return
				end
			end
			-- Matching |q dropped after arm (hint vanish while/after hide).
			if g.questcondtxt and conditionText and conditionText ~= "" then
				local want = NormDoorPlace(g.questcondtxt)
				local got = NormDoorPlace(conditionText)
				if want ~= "" and got ~= "" and (got == want or got:find(want, 1, true)) then
					-- Still incomplete — keep waiting for leave.
				end
			end
		end
	end
	-- Armed Hide + matching |q now gone from journal (recently completed / vanished).
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsHideGoal(g) and not g.hide_done and g._hide_armed and g.quest and g.questcondtxt then
			local qdone, _, qwhy = CGV.Quests:GetCompletionStatus(g.quest, g.questcondtxt)
			if qdone and (qwhy == "cond completion" or qwhy == "cond recently completed"
				or qwhy == "step completion") then
				FinishHideGoal(self, g)
				return
			end
			-- no step matched after we armed and entered — optional-style vanish
			if not qdone and qwhy == "no step matched" and self.hideWasInHole then
				FinishHideGoal(self, g)
				return
			end
		end
	end
end

-----------------------------------------
-- TRAVEL / OPEN MAP
-----------------------------------------

Features.lastFastTravel = nil -- { dest = normalized name, t = GetFrameTimeSeconds() }
local TRAVEL_FT_RECENT = 90 -- seconds; still used for pad / post-load confirm

-- Boat / ship / ferry / rowboat / skiff / boat wheel — not wayshrine Travel.
-- "Shipyards" / "Shipwreck …" place names are destinations, not vessels.
local function IsBoatishLabel(label)
	if not label or label == "" then return false end
	if label:find("shipyard", 1, true) or label:find("shipwreck", 1, true) then
		return false
	end
	if label:find("boat", 1, true) or label:find("ferry", 1, true)
		or label:find("rowboat", 1, true) or label:find("skiff", 1, true) then
		return true
	end
	-- Vessel "ship to …" / "travel ship …" — not shipyard/shipwreck (excluded above).
	if label:find("ship", 1, true) then return true end
	return false
end

-- `'Travel _Rowboat_` / `'Travel _Boat to High Isle_` / `'Travel _Vanus's Enchanted Boat_`.
function Features:IsBoatTravelGoal(goal)
	if not goal then return false end
	local label = NormDoorPlace(goal.text or "")
	if label == "" or label:find("map", 1, true) then return false end
	if not label:find("travel", 1, true) then return false end
	return IsBoatishLabel(label)
end

-- `'Use _Boat to Skywatch_` / `'Use _Prowler Skiff_` — same after-action as boat Travel.
function Features:IsBoatUseGoal(goal)
	if not goal or self:IsBoatTravelGoal(goal) or self:IsOpenMapGoal(goal) then return false end
	local label = NormDoorPlace(goal.text or "")
	if label:find("^use%s+") == nil then return false end
	return IsBoatishLabel(label)
end

function Features:IsBoatGoal(goal)
	return self:IsBoatTravelGoal(goal) or self:IsBoatUseGoal(goal)
end

-- Wayshrine / zone Travel only — boats are use-on-interact, not arrival.
function Features:IsTravelGoal(goal)
	if not goal then return false end
	local label = NormDoorPlace(goal.text or "")
	if label == "" then return false end
	if label:find("map", 1, true) then return false end
	if not label:find("travel", 1, true) then return false end
	if IsBoatishLabel(label) then return false end
	return true
end

-----------------------------------------
-- EXAMINE BOOKCASE HINT
-----------------------------------------

-- Heart of the Matter bookcase step is |q Explore the Hall of Might, but the
-- journal row Shawn sees is the hint "Objective Hint: Examine the Bookcase".
-- That parent objective can stay incomplete after the hint is gone. Advance
-- when the hint completes or leaves (Investigate the Reliquary is current).
-- Stay orange while the hint is still incomplete. Not used for boss essence.
function Features:IsBookcaseExamineGoal(goal)
	if not goal or goal.future or goal.optional then return false end
	if goal.quest ~= "Heart of the Matter" then return false end
	if goal.questcondtxt ~= "Explore the Hall of Might" then return false end
	local label = (goal.text or ""):lower()
	return label:find("bookcase", 1, true) ~= nil
end

function Features:BookcaseExamineHintStatus(goal)
	if not self:IsBookcaseExamineGoal(goal) then return nil end
	local quest = CGV.Quests and CGV.Quests:GetQuest(goal.quest)
	if not quest or not quest.steps then return "stay" end
	local function plain(text)
		text = tostring(text or "")
		text = text:gsub("|c%x%x%x%x%x%x", ""):gsub("|r", "")
		return text:match("^%s*(.-)%s*$") or text
	end
	local function isHint(text)
		return text == "Objective Hint: Examine the Bookcase"
			or text == "Examine the Bookcase"
	end
	local function isLater(text)
		return text == "Investigate the Reliquary"
			or text == "Objective: Investigate the Reliquary"
			or text == "Objective Hint: Investigate the Reliquary"
	end
	local hintLive, hintComplete, laterLive = false, false, false
	local function noteHint(text, done)
		text = plain(text)
		if text == "" then return end
		if isHint(text) then
			if done then
				hintComplete = true
			else
				hintLive = true
				goal._bookcaseHintSeen = true
			end
		end
		-- Current objective. A leftover hint row can still look incomplete.
		if isLater(text) and not done then
			laterLive = true
		end
	end
	noteHint(quest.activeStepTrackerText, false)
	for _, s in ipairs(quest.steps) do
		noteHint(s.trackerText, s.complete and true or false)
		if s.conditions then
			for _, c in ipairs(s.conditions) do
				local done = c.complete
				if c.GetCompletion then
					done = select(1, c:GetCompletion())
				end
				noteHint(c.text, done and true or false)
			end
		end
	end
	-- Journal already on Investigate the Reliquary: the bookcase hint has left.
	-- Do not stay on an older "Examine the Bookcase" row that still looks open.
	if laterLive or hintComplete then
		return "done"
	end
	if hintLive then
		goal._bookcaseHintGone = nil
		return "stay"
	end
	if goal._bookcaseHintSeen then
		goal._bookcaseHintGone = (goal._bookcaseHintGone or 0) + 1
		if goal._bookcaseHintGone < 3 then return "stay" end
		return "done"
	end
	return "stay"
end

-----------------------------------------
-- USE KEY RITUAL ORB
-----------------------------------------

-- Guide line is |q Simply Misplaced/Use the Key Ritual Orb. It is a door:
-- arm on the Use/Open reticle and finish on CLIENT_INTERACT success.
-- Backup only: if that interact already happened, past when the banner
-- "Completed: Wait For the Tomb to Open" fires or Retrieve the Staff is
-- current. Collect Staff is separate.
function Features:IsKeyRitualOrbGoal(goal)
	if not goal or goal.optional or goal.action == "kill" then return false end
	if goal.quest ~= "Simply Misplaced" then return false end
	if goal.questcondtxt ~= "Use the Key Ritual Orb" then return false end
	local label = (goal.text or ""):lower()
	return label:find("ritual orb", 1, true) ~= nil
		and label:find("use", 1, true) ~= nil
end

function Features:KeyRitualOrbPlain(text)
	text = tostring(text or "")
	text = text:gsub("|c%x%x%x%x%x%x", ""):gsub("|r", "")
	text = text:lower()
	text = text:gsub("^completed:%s*", "")
	text = text:gsub("^objective hint:%s*", "")
	text = text:gsub("^objective:%s*", "")
	return text:match("^%s*(.-)%s*$") or text
end

function Features:NoteKeyRitualOrbOpened(why)
	if self._ritualOrbTombOpened then return end
	self._ritualOrbTombOpened = true
	local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
	if p and p.debug then
		d(("|cfd5b02CGESO:|r Ritual orb tomb opened (%s)"):format(tostring(why)))
	end
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
end

function Features:OnKeyRitualOrbQuest(questName, conditionText, isComplete)
	local q = tostring(questName or ""):lower()
	if q ~= "" and not q:find("simply misplaced", 1, true) then return end
	if self:KeyRitualOrbPlain(conditionText) ~= "wait for the tomb to open" then return end
	if isComplete then
		self:NoteKeyRitualOrbOpened("journal")
	end
end

function Features:OnKeyRitualOrbAnnounce(...)
	local n = select("#", ...)
	local parts = {}
	for i = 1, n do
		local v = select(i, ...)
		if type(v) == "string" then
			parts[#parts + 1] = v
		elseif type(v) == "table" then
			if type(v.text) == "string" then parts[#parts + 1] = v.text end
			if type(v.mainText) == "string" then parts[#parts + 1] = v.mainText end
		end
	end
	local blob = table.concat(parts, " "):lower()
	if blob:find("completed", 1, true) and blob:find("wait for the tomb to open", 1, true) then
		self:NoteKeyRitualOrbOpened("banner")
	end
end

function Features:KeyRitualOrbStatus(goal)
	if not self:IsKeyRitualOrbGoal(goal) then return nil end
	if self._ritualOrbTombOpened then return "done" end
	local quest = CGV.Quests and CGV.Quests:GetQuest(goal.quest)
	if not quest or not quest.steps then return "stay" end
	local waitLive, waitDone, staffLive = false, false, false
	local function note(text, done, onActive)
		local key = self:KeyRitualOrbPlain(text)
		if key == "" then return end
		if key == "wait for the tomb to open" then
			if done then
				waitDone = true
			elseif onActive then
				waitLive = true
			end
		elseif key == "retrieve the staff" and onActive and not done then
			staffLive = true
		end
	end
	note(quest.activeStepTrackerText, false, true)
	local activeNum = quest.GetActiveStepNum and quest:GetActiveStepNum()
	local active = activeNum and quest.steps[activeNum]
	if active then
		note(active.trackerText, active.complete and true or false, true)
		note(active.text, active.complete and true or false, true)
		if active.conditions then
			for _, c in ipairs(active.conditions) do
				local done = c.complete
				if c.GetCompletion then
					done = select(1, c:GetCompletion())
				end
				note(c.text, done and true or false, true)
			end
		end
	end
	for _, s in ipairs(quest.steps) do
		if s.conditions then
			for _, c in ipairs(s.conditions) do
				if self:KeyRitualOrbPlain(c.text) == "wait for the tomb to open" then
					local done = c.complete
					if c.GetCompletion then
						done = select(1, c:GetCompletion())
					end
					if done then waitDone = true end
				end
			end
		end
	end
	if waitLive and not waitDone and not staffLive then
		return "stay"
	end
	if waitDone or staffLive or self._ritualOrbTombOpened then
		return "done"
	end
	return "stay"
end

-----------------------------------------
-- COLLECT STAFF OBJECTIVE
-----------------------------------------

-- Guide line is |q Simply Misplaced/Retrieve the Staff. The live journal row
-- is "Objective: Retrieve the Staff", so that |q never matches. Stay orange
-- while that row is current and incomplete. Past when it completes or the
-- journal has moved on. Not the Open Tomb line. Not boss essence.
function Features:IsCollectStaffGoal(goal)
	if not goal or goal.optional then return false end
	if goal.quest ~= "Simply Misplaced" then return false end
	if goal.questcondtxt ~= "Retrieve the Staff" then return false end
	local label = (goal.text or ""):lower()
	if not label:find("collect", 1, true) then return false end
	if not label:find("staff", 1, true) then return false end
	return true
end

function Features:CollectStaffJournalStatus(goal)
	if not self:IsCollectStaffGoal(goal) then return nil end
	local quest = CGV.Quests and CGV.Quests:GetQuest(goal.quest)
	if not quest or not quest.steps then return "stay" end
	local function plain(text)
		text = tostring(text or "")
		text = text:gsub("|c%x%x%x%x%x%x", ""):gsub("|r", "")
		return text:match("^%s*(.-)%s*$") or text
	end
	local function isStaff(text)
		return text == "Objective: Retrieve the Staff"
			or text == "Retrieve the Staff"
	end
	local tracker = plain(quest.activeStepTrackerText)
	if isStaff(tracker) then
		goal._staffObjSeen = true
		goal._staffObjGone = nil
		return "stay"
	end
	local activeNum = quest.GetActiveStepNum and quest:GetActiveStepNum()
	local active = activeNum and quest.steps[activeNum]
	local staffHere, staffDone, otherHere, staffAnywhere = false, false, false, false
	local function note(text, done, onActive)
		text = plain(text)
		if text == "" then return end
		if isStaff(text) then
			staffAnywhere = true
			if done then
				staffDone = true
			elseif onActive then
				staffHere = true
			end
		elseif onActive and not done then
			otherHere = true
		end
	end
	if active then
		note(active.trackerText, active.complete and true or false, true)
		if active.conditions then
			for _, c in ipairs(active.conditions) do
				local done = c.complete
				if c.GetCompletion then
					done = select(1, c:GetCompletion())
				end
				note(c.text, done and true or false, true)
			end
		end
	end
	for _, s in ipairs(quest.steps) do
		if s.conditions then
			for _, c in ipairs(s.conditions) do
				if isStaff(plain(c.text)) then
					staffAnywhere = true
				end
			end
		end
	end
	if staffHere then
		goal._staffObjSeen = true
		goal._staffObjGone = nil
		return "stay"
	end
	if staffDone then
		return "done"
	end
	-- Row left the current step. A past copy can still look incomplete.
	if staffAnywhere and (otherHere or (tracker ~= "" and not isStaff(tracker))) then
		return "done"
	end
	if goal._staffObjSeen then
		goal._staffObjGone = (goal._staffObjGone or 0) + 1
		if goal._staffObjGone < 3 then return "stay" end
		return "done"
	end
	return "stay"
end

-----------------------------------------
-- JOURNAL MOVED PAST THIS |q
-----------------------------------------

-- Goto on a mixed step is only a pin. The |q on the same step owns completion
-- (Examine Bookcase |q Explore the Hall of Might). When that objective leaves
-- the journal in the same update as the stage change, oldsteps often never
-- records it complete, so the goal goes gray and the pin stays highlighted.
-- If a later step's |q for the same quest is the live objective, this one is done.
function Features:LaterSameQuestCondIsCurrent(goal)
	if not goal or goal.future or not goal.quest or not goal.questcondtxt then
		return false
	end
	if not (CGV.Quests and CGV.Quests.ClassifyQuestCond) then return false end
	local state = CGV.Quests:ClassifyQuestCond(goal.quest, goal.questcondtxt)
	if state == "live_incomplete" or state == "live_complete"
		or state == "quest_done" or state == "recently_done" then
		return false
	end
	local step = goal.parentStep
	local guide = step and step.parentGuide
	if not guide or not guide.steps or not step.num then return false end
	local quest, mine = goal.quest, goal.questcondtxt
	local last = math.min(#guide.steps, step.num + 40)
	for si = step.num + 1, last do
		local s = guide.steps[si]
		if s and s.goals then
			for i = 1, #s.goals do
				local g = s.goals[i]
				local cond = g and g.questcondtxt
				if g and g.quest == quest and cond and cond ~= "" and cond ~= mine then
					local st = CGV.Quests:ClassifyQuestCond(quest, cond)
					if st == "live_incomplete" or st == "live_complete" then
						return true, cond
					end
				end
			end
		end
	end
	return false
end

-----------------------------------------
-- ALLIANCE WAR / CYRODIIL CAMPAIGN ENTER
-----------------------------------------

-- Cyrodiil Tutorial / City on the Brink: Press L → Choose Home → Enter Campaign.
-- Those text lines hang (tip: manually skip) until the player is already in
-- Cyrodiil. Detect Enter Campaign (and the Press-L / Home Campaign siblings)
-- so arrival can complete the step without a guide edit.
function Features:IsCampaignEnterGoal(goal)
	if not goal or goal.lorebook_book then return false end
	-- Never Travel / Transitus / Gate arrival — those use Travel pad / FT only.
	if self:IsTravelGoal(goal) then return false end
	local label = NormDoorPlace(goal.text or "")
	if label == "" then return false end
	if label:find("travel", 1, true) or label:find("transitus", 1, true) then
		return false
	end
	if label:find("enter campaign", 1, true) then return true end
	if label:find("alliance war campaign", 1, true) then return true end
	if label:find("home campaign", 1, true) then return true end
	-- `'Press _L_ to open Alliance War Campaigns`
	if label:find("press", 1, true) and label:find("alliance war", 1, true) then
		return true
	end
	return false
end

function Features:IsPlayerInCyrodiil()
	if _G.IsInCyrodiil and _G.IsInCyrodiil() then return true end
	if _G.IsPlayerInAvAWorld and _G.IsPlayerInAvAWorld() then return true end
	for _, z in ipairs(self:CurrentZoneCandidates()) do
		if z:find("cyrodiil", 1, true)
			or z:find("elsweyr gate", 1, true)
			or z:find("high rock gate", 1, true)
			or z:find("morrowind gate", 1, true)
			or z:find("ava_whole", 1, true)
			or z:find("imperial city", 1, true) then
			return true
		end
	end
	return false
end

-- Enter Campaign (and Press L / Choose Home) complete once the player is in
-- Cyrodiil — same outcome as a successful Enter Campaign teleport.
function Features:IsCampaignEnterFinished(goal)
	return goal and self:IsCampaignEnterGoal(goal) and self:IsPlayerInCyrodiil()
end

-- Speed-past when the guide/journal has already moved on (quest done, dropped
-- cond, finished step). Not live mid-quest "cond completion" — that still waits
-- for arrival (Travel) or Use (boat).
function Features:QuestGoalShouldSpeedPast(goal)
	if not goal or not goal.quest then return false end
	local qdone, _, qwhy = CGV.Quests:GetCompletionStatus(goal.quest, goal.questcondtxt)
	if not qdone then return false end
	return qwhy == "quest complete" or qwhy == "past stage"
		or qwhy == "cond recently completed" or qwhy == "quest POI complete"
		or qwhy == "step completion"
end

function Features:IsOpenMapGoal(goal)
	if not goal then return false end
	local label = NormDoorPlace(goal.text or "")
	return label:find("map", 1, true)
		and (label:find("open", 1, true) or label:find("^use%s+") ~= nil)
end

function Features:ExtractTravelPlace(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*travel%s+to%s+the%s+", "")
		:gsub("^%s*travel%s+to%s+", "")
		:gsub("^%s*travel%s+", "")
		:gsub("%s+in%s+.+$", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

-- True if `here` is the Travel destination pad/zone name.
-- Stricter than PlaceNameMatchesWant: bidirectional substring falsely equated
-- "Elden Root" ↔ "Elden Root Temple" (want contains place). Those are ~400 yd
-- apart — Temple Travel must only match the Temple wayshrine/pad.
local function ZoneMatchesTravelWant(here, want)
	if not here or here == "" or not want or want == "" then return false end
	here = NormDoorPlace(here):gsub("%s+wayshrine%s*$", ""):match("^%s*(.-)%s*$") or ""
	want = NormDoorPlace(want):gsub("%s+wayshrine%s*$", ""):match("^%s*(.-)%s*$") or ""
	if here == "" or want == "" then return false end
	if here == want then return true end
	-- Compact form only on full equality (khenarthisroost ↔ khenarthis roost).
	local hc, wc = here:gsub("%s+", ""), want:gsub("%s+", "")
	if #wc >= 4 and hc == wc then return true end
	-- Symmetric token sets (≥4 chars): every want token in here AND every here
	-- token in want. "elden root" vs "elden root temple" fails (temple).
	local function tokens(s)
		local t = {}
		for w in s:gmatch("%w+") do
			if #w >= 4 then t[#t + 1] = w end
		end
		return t
	end
	local th, tw = tokens(here), tokens(want)
	if #th == 0 or #tw == 0 then return false end
	for i = 1, #tw do
		if not here:find(tw[i], 1, true) then return false end
	end
	for i = 1, #th do
		if not want:find(th[i], 1, true) then return false end
	end
	return true
end

-- Player's real zone names — never use the viewed world-map title alone.
function Features:CurrentZoneCandidates()
	local out, seen = {}, {}
	local function add(s)
		if not s or s == "" then return end
		if CGV.Utils and CGV.Utils.Delocalize then
			local ok, d = pcall(CGV.Utils.Delocalize, s)
			if ok and d and d ~= "" then s = d end
		end
		s = NormDoorPlace(s)
		if s == "" or s == "tamriel" or seen[s] then return end
		seen[s] = true
		out[#out + 1] = s
	end
	-- These ignore world-map UI (already-in-zone while map open still counts).
	if _G.GetPlayerActiveZoneName then add(_G.GetPlayerActiveZoneName()) end
	if _G.GetUnitZone then add(_G.GetUnitZone("player")) end
	if _G.GetPlayerLocationName then add(_G.GetPlayerLocationName()) end
	local zid = GetCurrentMapZoneIndex and GetCurrentMapZoneIndex()
	if zid and zid > 0 and GetZoneNameByIndex then
		add(GetZoneNameByIndex(zid))
	end
	-- Map name / texture only when the world map is NOT open (viewed map ≠ player zone).
	-- Browsing Eastern Elsweyr Gate on the map must not count as standing there.
	if not (_G.IsWorldMapShowing and _G.IsWorldMapShowing()) then
		add(GetMapName and GetMapName())
		if CGV.Pointer and CGV.Pointer.Zones then
			local tex = nil
			if CGV.Pointer.GetMapTex then
				local ok, t = pcall(CGV.Pointer.GetMapTex, CGV.Pointer)
				if ok then tex = t end
			end
			if type(tex) == "string" and tex ~= "" then
				add(tex)
				local z = CGV.Pointer.Zones[tex]
				if z and z.name then add(z.name) end
			end
		end
	end
	return out
end

function Features:MarkSiblingOpenMapsOptional(travelGoal)
	local step = travelGoal and travelGoal.parentStep
	if not step or not step.goals then return end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and g ~= travelGoal and self:IsOpenMapGoal(g) then
			g.optional = true
		end
	end
end

-- True when this Open Map shares a step with Travel (must never green first / block).
function Features:IsTravelPairedOpenMap(goal)
	if not goal or not self:IsOpenMapGoal(goal) then return false end
	local step = goal.parentStep
	if not step or not step.goals then return false end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and g ~= goal and self:IsTravelGoal(g) then return true end
	end
	return false
end

-- `'Use _Vulkhel Guard_` / `'Use _Greenwater_` next to Travel: not a door, not Open Map.
local function IsPlainShrineUseText(self, goal)
	if not goal or self:IsTravelGoal(goal) or self:IsOpenMapGoal(goal) then return false end
	local label = NormDoorPlace(goal.text or "")
	if label:find("^use%s+") == nil then return false end
	if label:find("portal", 1, true) or label:find("door", 1, true)
		or label:find("lever", 1, true) or label:find("switch", 1, true)
		or label:find("gate", 1, true) or label:find("crystal stand", 1, true)
		or IsLightOfMeridiaPortalLabel(label) then
		return false
	end
	return true
end

-- True when this Use shares a step with a Travel goal (wayshrine Use → Travel).
function Features:IsTravelPairedPlainUse(goal)
	if not IsPlainShrineUseText(self, goal) then return false end
	local step = goal.parentStep
	if not step or not step.goals then return false end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and g ~= goal and self:IsTravelGoal(g) then return true end
	end
	return false
end

-- Travel owns arrival: sibling wayshrine Use and origin goto must not block the step.
function Features:MarkSiblingPlainUsesOptional(travelGoal)
	local step = travelGoal and travelGoal.parentStep
	if not step or not step.goals then return end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and g ~= travelGoal then
			if IsPlainShrineUseText(self, g) then
				g.optional = true
				g.interact_assist_done = nil
				g._door_armed = nil
				g.sticky_complete = nil
			end
			if g.action == "goto" then
				g.optional = true
			end
		end
	end
end

-- When Travel's |q is already done / guide moved past, past the paired Use.
function Features:TryTravelPairedUsePast(useGoal)
	if not self:IsTravelPairedPlainUse(useGoal) then return false end
	if self:QuestGoalShouldSpeedPast(useGoal) then
		useGoal.optional = true
		return true
	end
	local step = useGoal.parentStep
	if not step or not step.goals then return false end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsTravelGoal(g) and self:QuestGoalShouldSpeedPast(g) then
			useGoal.optional = true
			return true
		end
	end
	return false
end

-- Paired Open Map speed-past when Travel has arrived or its |q is already done.
-- Open Map itself never greens from map-open; once Travel owns arrival the map
-- line must not pin the step (CLG-169 leftover / Grahtwood 167).
function Features:TryTravelPairedOpenMapPast(mapGoal)
	if not self:IsTravelPairedOpenMap(mapGoal) then return false end
	if self:QuestGoalShouldSpeedPast(mapGoal) then
		mapGoal.optional = true
		return true
	end
	local step = mapGoal.parentStep
	if not step or not step.goals then return false end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and self:IsTravelGoal(g) then
			if self:QuestGoalShouldSpeedPast(g)
				or g.travel_arrived
				or self:HasArrivedAtTravelPlace(g) then
				mapGoal.optional = true
				return true
			end
		end
	end
	return false
end

function Features:ExtractBoatWant(goal)
	local want = NormDoorPlace(goal and goal.text or "")
		:gsub("^%s*travel%s+to%s+the%s+", "")
		:gsub("^%s*travel%s+to%s+", "")
		:gsub("^%s*travel%s+", "")
		:gsub("^%s*use%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return want
end

-- Arm boat Travel / Use Boat on matching Use/Travel/Board reticle — never look-complete.
function Features:TryArmBoatGoal(goal)
	if not goal or goal.interact_assist_done or not self:IsBoatGoal(goal) then return false end
	local want = self:ExtractBoatWant(goal)
	if #want < 3 then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	local actOk = a:find("use", 1, true) or a:find("travel", 1, true)
		or a:find("board", 1, true) or a:find("sail", 1, true)
	local nameOk = PlaceNameMatchesWant(n, want)
		or (IsBoatishLabel(n) and (#want < 4 or want:find("boat", 1, true) or want:find("ship", 1, true)
			or want:find("skiff", 1, true) or want:find("ferry", 1, true) or want:find("rowboat", 1, true)))
	if actOk and nameOk then
		goal._boat_armed = true
		self.boatArmedGoal = goal
		return true
	end
	if self.boatArmedGoal == goal then
		goal._boat_armed = nil
		self.boatArmedGoal = nil
	end
	return false
end

function Features:IsBoatGoalFinished(goal)
	return goal and goal.interact_assist_done and self:IsBoatGoal(goal)
end

function Features:RememberFastTravelNode(nodeIndex)
	if not nodeIndex then return end
	local getInfo = _G.GetFastTravelNodeInfo
	if not getInfo then return end
	local ok, known, name = pcall(getInfo, nodeIndex)
	if not ok then
		ok, name = pcall(function()
			local _, n = getInfo(nodeIndex)
			return n
		end)
		if not ok then return end
	else
		-- GetFastTravelNodeInfo → known, name, ...
		if type(known) == "string" and (name == nil or name == true or name == false) then
			name = known
		end
	end
	local dest = NormDoorPlace(name or "")
	if dest == "" then return end
	-- Remember only — never mark travel_arrived here. Selecting Eastern Gate on
	-- the Transitus UI fires FastTravelToNode before the load; arrival is
	-- confirmed after PLAYER_ACTIVATED / pad / zone match.
	self.lastFastTravel = { dest = dest, t = GetFrameTimeSeconds and GetFrameTimeSeconds() or 0 }
	CGV:Debug("&travel FT selected |cffeeaa%s|r (wait for arrival)", dest)
end

local TRAVEL_PAD_NEAR2 = 0.02 * 0.02

-- Standing on a destination wayshrine / fast-travel pad (not "anywhere in the zone").
function Features:IsNearTravelPad(want)
	want = NormDoorPlace(want or "")
	if #want < 4 then return false end
	local px, py = GetMapPlayerPosition("player")
	if not px then return false end

	-- Name-matched pad only. Zone-named Travel (Khenarthi's Roost) must hit that
	-- shrine — not Mistral / any other pad just because the player is in-zone.
	local getInfo = _G.GetFastTravelNodeInfo
	local num = _G.GetNumFastTravelNodes and _G.GetNumFastTravelNodes() or 0
	if getInfo and num > 0 then
		for i = 1, num do
			local ok, a, b, c, d = pcall(getInfo, i)
			if ok then
				local known, name, x, y
				if type(a) == "boolean" then
					known, name, x, y = a, b, c, d
				elseif type(a) == "string" then
					known, name, x, y = true, a, b, c
				end
				if known and type(x) == "number" and type(y) == "number" then
					local n = NormDoorPlace(name or "")
					local place = n:gsub("%s+wayshrine%s*$", "")
					local nameHit = ZoneMatchesTravelWant(n, want) or ZoneMatchesTravelWant(place, want)
					if nameHit then
						local dx, dy = px - x, py - y
						if (dx * dx + dy * dy) <= TRAVEL_PAD_NEAR2 then
							return true
						end
					end
				end
			end
		end
	end

	-- POI wayshrines on the current map (fallback).
	local zid = GetCurrentMapZoneIndex and GetCurrentMapZoneIndex()
	if zid and zid > 0 and GetNumPOIs then
		local npoi = GetNumPOIs(zid) or 0
		for i = 1, npoi do
			local name = GetPOIInfo(zid, i)
			if name and name ~= "" then
				local place = NormDoorPlace(name):gsub("%s+wayshrine%s*$", "")
				local isShrine = (IsPOIWayshrine and IsPOIWayshrine(zid, i))
					or NormDoorPlace(name):find("wayshrine", 1, true)
				if isShrine then
					local nameHit = ZoneMatchesTravelWant(place, want)
						or ZoneMatchesTravelWant(NormDoorPlace(name), want)
					if nameHit then
						local poiX, poiY = GetPOIMapInfo(zid, i, true)
						if poiX and poiY then
							local dx, dy = px - poiX, py - poiY
							if (dx * dx + dy * dy) <= TRAVEL_PAD_NEAR2 then
								return true
							end
						end
					end
				end
			end
		end
	end
	return false
end

local function RecentFastTravel(self)
	local ft = self.lastFastTravel
	local now = GetFrameTimeSeconds and GetFrameTimeSeconds() or 0
	if not (ft and ft.dest and ft.t and (now - ft.t) <= TRAVEL_FT_RECENT) then
		return nil
	end
	return ft
end

-- Travel finishes only on real arrival: FastTravel to that place, or standing
-- on a matching wayshrine/pad. Bare zone-name (anywhere in the zone) does NOT.
-- Opening the world map never counts.
function Features:HasArrivedAtTravelPlace(goal)
	if not goal or not self:IsTravelGoal(goal) then return false end
	local want = self:ExtractTravelPlace(goal)
	if #want < 4 then return false end

	self:MarkSiblingOpenMapsOptional(goal)
	self:MarkSiblingPlainUsesOptional(goal)

	if goal.travel_arrived then
		return true
	end

	-- Opening / browsing the world map never counts as arrival. Cyrodiil Transitus
	-- pads share similar local coords across gates — pad checks while the map is
	-- open on the destination falsely greened Travel to Eastern Elsweyr Gate.
	if _G.IsWorldMapShowing and _G.IsWorldMapShowing() then
		return false
	end

	-- 1) Recent FastTravel to this place, only after real arrival (pad or zone).
	-- Selecting the node alone must not green — wait for load / stand on pad.
	local ft = RecentFastTravel(self)
	if ft and ZoneMatchesTravelWant(ft.dest, want) then
		if self:IsNearTravelPad(want) then
			goal.travel_arrived = true
			CGV:Debug("&travel arrived via FT+pad |cffeeaa%s|r", want)
			return true
		end
		for _, z in ipairs(self:CurrentZoneCandidates()) do
			if ZoneMatchesTravelWant(z, want) then
				goal.travel_arrived = true
				CGV:Debug("&travel arrived via FT+zone |cffeeaa%s|r (~%s)", want, z)
				return true
			end
		end
	end

	-- 2) Standing on the destination wayshrine / travel pad (name-matched).
	if self:IsNearTravelPad(want) then
		goal.travel_arrived = true
		CGV:Debug("&travel arrived via pad |cffeeaa%s|r", want)
		return true
	end

	return false
end

function Features:TryTravelComplete(goal)
	if not goal then return false end
	if self:IsTravelGoal(goal) then
		return self:HasArrivedAtTravelPlace(goal)
	end
	-- Open Map stays its own path; paired Open Map never greens from map-open.
	if self:IsOpenMapGoal(goal) then
		if goal.optional or self:IsTravelPairedOpenMap(goal) then
			goal.optional = true
			return false
		end
		-- Solo Open Map: green when that zone map is showing.
		if not (_G.IsWorldMapShowing and _G.IsWorldMapShowing()) then return false end
		local want = NormDoorPlace(goal.text or "")
			:gsub("^%s*open%s+", ""):gsub("^%s*use%s+", "")
			:gsub("%s+map%s*$", ""):match("^%s*(.-)%s*$") or ""
		local viewed = NormDoorPlace(GetMapName and GetMapName() or "")
		return #want >= 4 and PlaceNameMatchesWant(viewed, want)
	end
	return false
end

-- Walk-into-area Enter (Temple Courtyard, Warehouse District, …): journal `|q`
-- completes when the objective finishes (e.g. skeleton appears at the arch).
-- Not a door — no CLIENT_INTERACT. Keep real Enter Portal / Open doors on doors.
local function IsAreaEnterLabel(label)
	if not label or not label:find("enter", 1, true) then return false end
	if label:find("portal", 1, true) or label:find("door", 1, true)
		or label:find("gate", 1, true) or label:find("entrance", 1, true) then
		return false
	end
	return label:find("courtyard", 1, true) or label:find("district", 1, true)
		or label:find("grounds", 1, true) or label:find("plaza", 1, true)
		or label:find("square", 1, true) or label:find("camp", 1, true)
		or label:find("beach", 1, true) or label:find("shore", 1, true)
		or label:find("field", 1, true)
end

-- Open/Enter/Unlock + door/portal-class Use (portal / door / gate / switch /
-- lever / crystal stand / Light of Meridia). Finish on CLIENT_INTERACT; zoning
-- portals also finish on PLAYER_ACTIVATED while door-armed (never bare zone-in).
-- Unlock stays orange through the pick. Non-door Use+|opt uses journal.
-- Area Enter (courtyard/district/…) is NOT door-class — ordinary `|q`.
function Features:IsOpenEnterDoorGoal(goal)
	if not goal or goal.lorebook_book then return false end
	if self:IsNamedExamineGoal(goal) or self:IsNamedTakeGoal(goal)
		or self:IsNamedActivateGoal(goal) or self:IsNamedDestroyGoal(goal)
		or self:IsNamedCollectGoal(goal) then
		return false
	end
	if self:IsOptionalUseQuestGoal(goal) then return false end
	if self:IsOptionalCollectQuestGoal(goal) then return false end
	if self:IsHideGoal(goal) then return false end
	if self:IsTravelGoal(goal) or self:IsOpenMapGoal(goal) or self:IsBoatGoal(goal) then return false end
	local label = NormDoorPlace(goal.text or goal.wayshrine or "")
	if label == "" then return false end
	if label:find("map", 1, true) or label:find("journal", 1, true)
		or label:find("inventory", 1, true) or label:find("codex", 1, true)
		or label:find("travel", 1, true) then
		return false
	end
	if IsAreaEnterLabel(label) then
		return false
	end
	-- `'Close _The Portal_'` (Long Lost Lore): kill waves — journal owns it.
	-- Word "portal" alone must not make Close a door (blocks |q until CLIENT_INTERACT).
	if label:find("^close%s+") then
		return false
	end
	-- `'Unlock _The Undercroft_` / `'Unlock Locked Chest` — same door after-action.
	if label:find("^unlock%s+") or label:find("unlock", 1, true) then
		return true
	end
	if label:find("open", 1, true) or label:find("enter", 1, true)
		or label:find("climb", 1, true) or label:find("approach", 1, true)
		or label:find("portal", 1, true) or label:find("door", 1, true) then
		return true
	end
	-- `'Use _… Switch/Gate/Lever/Crystal Stand_` / `'Use _Light of Meridia_`
	-- (portal-class zoning) — same after-action as Open Door / portals.
	-- `'Use _Key Ritual Orb_`: arm on the Use/Open reticle and finish on
	-- CLIENT_INTERACT success. Tomb-open journal past is only a backup.
	if label:find("^use%s+") then
		if label:find("key", 1, true) and label:find("ritual orb", 1, true) then
			return true
		end
		return label:find("portal", 1, true) or label:find("door", 1, true)
			or label:find("lever", 1, true) or label:find("switch", 1, true)
			or label:find("gate", 1, true) or label:find("crystal stand", 1, true)
			or IsLightOfMeridiaPortalLabel(label)
	end
	return false
end

local function MarkDoorArmed(self, goal)
	goal._door_armed = true
	self.doorArmedGoal = goal
	self.doorArmedAt = GetFrameTimeSeconds and GetFrameTimeSeconds() or 0
end

-- Arm Open/Enter/Unlock/Approach on matching reticle. Never look-complete.
-- Walk-in portals may show Use/Enter briefly, or only zone on approach.
function Features:TryArmOpenDoor(goal)
	if not goal or goal.interact_assist_done then return false end
	if not self:IsOpenEnterDoorGoal(goal) then return false end
	local want = ExtractOpenPlace(goal.text or "")
	if #want < 4 then return false end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if not getInteract then return false end
	local action, name = getInteract()
	local a = NormDoorPlace(action)
	local n = NormDoorPlace(name)
	local matching = (a:find("open", 1, true) or a:find("enter", 1, true)
		or a:find("climb", 1, true) or a:find("use", 1, true)
		or a:find("unlock", 1, true))
		and PlaceNameMatchesWant(n, want)
	if matching then
		MarkDoorArmed(self, goal)
		return true
	end
	-- Keep POI / prior arm across brief reticle gaps (walk-in Approach Portal).
	if goal._door_armed and self.doorArmedGoal == goal then
		return true
	end
	-- Diag once while facing an Open reticle that did not arm (Cell Door debug).
	-- Quiet unless /cgv debug (profile.debug) is on — default off.
	do
		local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
		local debugOn = p and p.debug
		if debugOn and (a:find("open", 1, true) or a:find("unlock", 1, true)) and n ~= "" then
			local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
			if (self._doorArmDiagAt or 0) + 3 < now then
				self._doorArmDiagAt = now
				local msg = ("CGESO door arm miss: action=%s name=%s want=%s goal=%s")
					:format(tostring(a), tostring(n), tostring(want),
						tostring(NormDoorPlace(goal.text or "")))
				if CGV and CGV.Print then CGV:Print("%s", msg) end
			end
		end
	end
	return false
end

-- Zoning / walk-in portals: finish if still door-armed across the load
-- (CLIENT_INTERACT can be lost; walk-in may never fire Use).
function Features:FinishArmedDoorOnZone()
	local goal = self.doorArmedGoal
	if not goal or not goal._door_armed or goal.interact_assist_done then return end
	local now = GetFrameTimeSeconds and GetFrameTimeSeconds() or 0
	local armedAt = self.doorArmedAt or goal._door_armed_at or 0
	if armedAt > 0 and (now - armedAt) > 45 then return end
	goal.interact_assist_done = true
	goal._door_armed = nil
	self.doorArmedGoal = nil
	self.doorArmedAt = nil
	self:SuppressTalkAfterDoor()
end

-- Place-named Open/Enter (Eagle's Strand, Catacombs) + named Examine:
-- finish only on CLIENT_INTERACT SUCCESS — never look-only or walk-up.
function Features:OnArmedDoorInteract(result, targetName)
	-- Non-SUCCESS (incl. CLIENT_INTERACT_RESULT_IN_COMBAT): nothing finishes.
	-- Arm stays so door-class / Activate can retry. Non-door Named (Take/
	-- Collect/Search/Examine) also correctly stay incomplete on a failed press.
	local success = _G.CLIENT_INTERACT_RESULT_SUCCESS
	if success ~= nil and result ~= nil and result ~= success then
		self:IsDoorClassCombatBlocked(result) -- debug line when combat/fail
		return
	end

	local tn = NormDoorPlace(targetName or "")

	-- Hide: Use/Hide Hiding Spot enter arms the hole; Exit/Leave after arm finishes.
	-- Must run before Take/Use/door so a Hiding Spot interact is not mis-handled.
	do
		local step = CGV.CurrentStep
		local hideG = self.hideArmedGoal
		if (not hideG or hideG.hide_done or hideG.parentStep ~= step) and step and step.goals then
			hideG = nil
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and self:IsHideGoal(g) and not g.hide_done and not g.force_nocomplete then
					hideG = g
					break
				end
			end
		end
		if hideG and self:IsHideGoal(hideG) and not hideG.hide_done then
			local want = self:ExtractHideWant(hideG)
			local enterHide = (#tn >= 3 and PlaceNameMatchesWant(tn, want))
				or tn:find("hiding", 1, true) or tn:find("hidey", 1, true)
			local leaveHide = tn:find("leave", 1, true) or tn:find("exit", 1, true)
				or (tn == "" and (hideG._hide_armed and (self.hideWasInHole or self.hideSawBusy)))
			if enterHide and not (hideG._hide_armed and self.hideWasInHole) then
				self:ArmHideGoal(hideG, "hole")
				self.hideWasInHole = true
				self.hideSawBusy = true
				return
			end
			if hideG._hide_armed and (self.hideWasInHole or self.hideSawBusy) and leaveHide then
				FinishHideGoal(self, hideG)
				return
			end
		end
	end

	-- Named Take (non-|opt only): finish on Take/Search of that name.
	-- |opt Take+|q completes via journal condition / hint-vanish (not interact).
	local take = self.takeArmedGoal
	if take and take.optional then
		take = nil
	end
	if (not take or not take._take_armed) and #tn >= 4 then
		local step = CGV.CurrentStep
		if step and step.goals then
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and not g.optional and not g.interact_assist_done and not g.force_nocomplete
					and self:IsNamedTakeGoal(g) then
					local want = self:ExtractTakeWant(g)
					if PlaceNameMatchesWant(tn, want) then
						g._take_armed = true
						take = g
						self.takeArmedGoal = g
						break
					end
				end
			end
		end
	end
	if take and take._take_armed and not take.interact_assist_done then
		local want = self:ExtractTakeWant(take)
		-- Empty targetName still finishes if we were armed on the Take reticle.
		if #tn < 4 or PlaceNameMatchesWant(tn, want) then
			FinishNamedTakeGoal(self, take)
			return
		end
		take._take_armed = nil
		if self.takeArmedGoal == take then
			self.takeArmedGoal = nil
		end
	end

	-- Named Collect (Red Crystal): count pickups even while |q hint stays 0/1.
	-- Empty tn OK if already armed. Proximity + per-pickup lock.
	local ncol = self.namedCollectArmedGoal
	if (not ncol or not ncol._named_collect_armed) and #tn >= 3
		and not self:IsCollectFinishLocked() then
		local step = CGV.CurrentStep
		if step and step.goals then
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and not g.optional and not g.interact_assist_done and not g.force_nocomplete
					and self:IsNamedCollectGoal(g) and self:CollectStepGotoNear(g, 25) then
					if self:NamedCollectItemMatchesGoal(tn, g) then
						g._named_collect_armed = true
						ncol = g
						self.namedCollectArmedGoal = g
						break
					end
				end
			end
		end
	end
	if ncol and ncol._named_collect_armed and not ncol.interact_assist_done then
		if (#tn < 3 or self:NamedCollectItemMatchesGoal(tn, ncol))
			and self:CollectStepGotoNear(ncol, 25) then
			FinishNamedCollectGoal(self, ncol)
			return
		end
		ncol._named_collect_armed = nil
		if self.namedCollectArmedGoal == ncol then
			self.namedCollectArmedGoal = nil
		end
	end

	-- |opt Use / Collect / Search: no CLIENT_INTERACT finish (journal complete/vanish).
	-- Door-class Use is handled below via _door_armed.

	-- Boat Travel / Use Boat: finish on Use/Travel/Board of that vessel (never look).
	do
		local boat = self.boatArmedGoal
		if (not boat or not boat._boat_armed) and #tn >= 3 then
			local step = CGV.CurrentStep
			if step and step.goals then
				for i = 1, #step.goals do
					local g = step.goals[i]
					if g and not g.interact_assist_done and not g.force_nocomplete
						and self:IsBoatGoal(g) then
						local want = self:ExtractBoatWant(g)
						if PlaceNameMatchesWant(tn, want) or IsBoatishLabel(tn) then
							g._boat_armed = true
							boat = g
							self.boatArmedGoal = g
							break
						end
					end
				end
			end
		end
		if boat and boat._boat_armed and not boat.interact_assist_done then
			local want = self:ExtractBoatWant(boat)
			if #tn < 3 or PlaceNameMatchesWant(tn, want) or IsBoatishLabel(tn) then
				boat.interact_assist_done = true
				boat._boat_armed = nil
				self.boatArmedGoal = nil
				return
			end
			boat._boat_armed = nil
			if self.boatArmedGoal == boat then
				self.boatArmedGoal = nil
			end
		end
	end

	-- Named Examine: finish only when the interact target matches the Examine name.
	-- Stale examine arm must NOT swallow Open Catacombs / door interacts.
	local exam = self.examineArmedGoal
	if (not exam or not exam._examine_armed) and #tn >= 4 then
		local step = CGV.CurrentStep
		if step and step.goals then
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and not g.interact_assist_done and not g.force_nocomplete
					and self:IsNamedExamineGoal(g) then
					local want = self:ExtractExamineWant(g)
					if PlaceNameMatchesWant(tn, want) then
						g._examine_armed = true
						exam = g
						self.examineArmedGoal = g
						break
					end
				end
			end
		end
	end
	if exam and exam._examine_armed and not exam.interact_assist_done then
		local want = self:ExtractExamineWant(exam)
		if #tn >= 4 and PlaceNameMatchesWant(tn, want) then
			exam.interact_assist_done = true
			exam._examine_armed = nil
			self.examineArmedGoal = nil
			-- Ancient Ruins Wood Elf Worker: may open dialogue after interact — still
			-- mark done here; CHATTER_END is the backup if interact never arms.
			if self:IsSearchAncientRuinsExamineGoal(exam) then
				do
					local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
					if p and p.debug then
						d("|cfd5b02CGESO:|r Ancient Ruins Examine done via CLIENT_INTERACT")
					end
				end
				if CGV.TryToCompleteStep then
					CGV:TryToCompleteStep(true)
				end
			end
			return
		end
		-- Target is not this Examine (e.g. Open Catacombs) — clear stale arm, fall through.
		exam._examine_armed = nil
		if self.examineArmedGoal == exam then
			self.examineArmedGoal = nil
		end
	end

	-- Named Activate: finish on Activate/Use of that name (even with shared |q|future).
	-- Stones often clear targetName on success — if already armed, empty tn still finishes
	-- (same as named Take). Same-named Crystal: nearest goto + finish lock.
	local act = self.activateArmedGoal
	if (not act or not act._activate_armed) and #tn >= 4
		and not self:IsActivateFinishLocked() then
		local step = CGV.CurrentStep
		if step and step.goals then
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and not g.interact_assist_done and not g.force_nocomplete
					and self:IsNamedActivateGoal(g) and self:ActivateStepGotoNear(g, 15) then
					local want = self:ExtractActivateWant(g)
					if PlaceNameMatchesWant(tn, want) then
						g._activate_armed = true
						act = g
						self.activateArmedGoal = g
						break
					end
				end
			end
		end
	end
	if act and act._activate_armed and not act.interact_assist_done then
		local want = self:ExtractActivateWant(act)
		if (#tn < 4 or PlaceNameMatchesWant(tn, want))
			and self:ActivateStepGotoNear(act, 15) then
			-- Combat belt even if result was SUCCESS (or nil); keep arm on block.
			if self:IsDoorClassCombatBlocked(result) then return end
			FinishNamedActivateGoal(self, act)
			return
		end
		act._activate_armed = nil
		if self.activateArmedGoal == act then
			self.activateArmedGoal = nil
		end
	end

	-- Named Destroy (Guardian Crystal): finish on Destroy/Activate/Use of that name
	-- even while shared |q stays open (Ayrenn's crystal). Empty tn OK if armed.
	local dest = self.destroyArmedGoal
	if (not dest or not dest._destroy_armed) and #tn >= 4 then
		local step = CGV.CurrentStep
		if step and step.goals then
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and not g.interact_assist_done and not g.force_nocomplete
					and self:IsNamedDestroyGoal(g) then
					local want = self:ExtractDestroyWant(g)
					if PlaceNameMatchesWant(tn, want) then
						g._destroy_armed = true
						dest = g
						self.destroyArmedGoal = g
						break
					end
				end
			end
		end
	end
	if dest and dest._destroy_armed and not dest.interact_assist_done then
		local want = self:ExtractDestroyWant(dest)
		if #tn < 4 or PlaceNameMatchesWant(tn, want) then
			FinishNamedDestroyGoal(self, dest)
			return
		end
		dest._destroy_armed = nil
		if self.destroyArmedGoal == dest then
			self.destroyArmedGoal = nil
		end
	end

	-- Named Search (Worm Cultist): live Search reticle + nearest sibling goto.
	-- Do not arm during post-finish loot lock (one body must not green two steps).
	local search = self.searchArmedGoal
	if (not search or not search._search_armed) and #tn >= 4
		and not self:IsSearchFinishLocked() then
		local step = CGV.CurrentStep
		if step and step.goals then
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and not g.interact_assist_done and not g.force_nocomplete
					and self:IsNamedSearchGoal(g) and self:SearchStepGotoNear(g, 15) then
					local want = self:ExtractSearchWant(g)
					if PlaceNameMatchesWant(tn, want) then
						g._search_armed = true
						search = g
						self.searchArmedGoal = g
						break
					end
				end
			end
		end
	end
	if search and search._search_armed and not search.interact_assist_done then
		local want = self:ExtractSearchWant(search)
		if (#tn < 4 or PlaceNameMatchesWant(tn, want))
			and self:SearchStepGotoNear(search, 15) then
			FinishNamedSearchGoal(self, search)
			return
		end
		search._search_armed = nil
		if self.searchArmedGoal == search then
			self.searchArmedGoal = nil
		end
	end

	local goal = self.doorArmedGoal
	if (not goal or not goal._door_armed) and #tn >= 4 then
		local step = CGV.CurrentStep
		if step and step.goals then
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and not g.interact_assist_done and not g.force_nocomplete
					and self:IsOpenEnterDoorGoal(g) then
					local want = ExtractOpenPlace(g.text or "")
					if PlaceNameMatchesWant(tn, want) then
						MarkDoorArmed(self, g)
						goal = g
						break
					end
				end
			end
		end
	end
	-- Armed door finishes even if targetName was empty (zone transition clears reticle).
	if not goal or not goal._door_armed or goal.interact_assist_done then return end
	-- Combat / failed door: keep _door_armed so TryArm + retry still work.
	if self:IsDoorClassCombatBlocked(result) then return end
	goal.interact_assist_done = true
	goal._door_armed = nil
	self.doorArmedGoal = nil
	self.doorArmedAt = nil
	-- Open Mistral / Harborage: zone-in bark must not finish the next Talk that shares |q.
	self:SuppressTalkAfterDoor()
end

-- goal optional: when present, Open/Enter/Approach arms that goal (never look-complete).
function Features:IsNearMatchingDoorPOI(needle, goal)
	if not OptBool("door_nearby", true) then return false end
	if goal and goal.interact_assist_done then return true end

	needle = NormDoorPlace(needle)
	if needle == "" then return false end
	-- Never treat map/journal/Travel tips as doors ("Open Auridon Map", Travel to …).
	if needle:find("map", 1, true) or needle:find("journal", 1, true)
		or needle:find("inventory", 1, true) or needle:find("codex", 1, true)
		or needle:find("travel", 1, true) then
		return false
	end
	-- Open/Enter/Unlock/Approach/portal: arm only — never POI walk-up complete.
	-- (Approach Portal used to fall through to walk-up because it lacked Open/Enter.)
	local isOpenEnter = needle:find("open", 1, true) or needle:find("enter", 1, true)
		or needle:find("climb", 1, true) or needle:find("unlock", 1, true)
		or needle:find("approach", 1, true)
		or needle:find("portal", 1, true) or needle:find("door", 1, true)
	if not isOpenEnter then
		return false
	end
	local want = ExtractOpenPlace(needle)

	-- Arm on reticle; finish only on CLIENT_INTERACT or PLAYER_ACTIVATED while armed.
	if #want >= 4 then
		if goal then
			self:TryArmOpenDoor(goal)
			-- Walk-in portal: also arm when standing on a matching portal/door POI
			-- (no Use press) — still never return complete from proximity alone.
			if not goal._door_armed then
				local zid = GetCurrentMapZoneIndex and GetCurrentMapZoneIndex()
				local px, py = GetMapPlayerPosition("player")
				if zid and zid > 0 and px and GetNumPOIs then
					local near2 = 0.02 * 0.02
					local num = GetNumPOIs(zid) or 0
					for i = 1, num do
						local name = GetPOIInfo(zid, i)
						if name and name ~= "" then
							local place = NormDoorPlace(name):gsub("%s+wayshrine%s*$", "")
							local isDoor = place:find("door", 1, true)
								or place:find("entrance", 1, true)
								or place:find("portal", 1, true)
								or place:find("gate", 1, true)
							if isDoor and PlaceNameMatchesWant(place, want) then
								local poiX, poiY = GetPOIMapInfo(zid, i, true)
								if poiX and poiY then
									local dx, dy = px - poiX, py - poiY
									if (dx * dx + dy * dy) <= near2 then
										MarkDoorArmed(self, goal)
										break
									end
								end
							end
						end
					end
				end
			end
		end
		return false
	end
	return false
end

-----------------------------------------
-- UPLOAD-DAY CHECKLIST
-----------------------------------------

function Features:ShowUploadChecklist()
	local ver = tostring(CGV.version or "?")
	local toc = "?"
	if CGV.AddonVersion then toc = tostring(CGV.AddonVersion) end
	local text = table.concat({
		"CGESO upload-day checklist",
		"",
		("Current version string: %s"):format(ver),
		("AddOnVersion: %s"):format(toc),
		"",
		"1. Bump Version + AddOnVersion in CGESO.txt (Shawn owns the numbers).",
		"2. Date the README TBD changelog block (and keep Summary accurate).",
		"3. ESOUI gallery: stretch-fill 799×498 PNG — no side bars (see /cgv gallery).",
		"4. Confirm no Art/ gallery folder left inside the addon zip.",
		"5. Libraries: LibGPS3, LibMapPing, LibDebugLogger, LibChatMessage (ESOLL).",
		"6. Smoke: viewer, suggestion overlay mouse, /cgpos poi, one wayshrine green.",
		"7. Zip and upload to ESOUI / GitHub yourself (agents do not push).",
		"",
		"When ready: bump versions, then package.",
	}, "\n")
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(text, "Upload-day checklist")
	end
	d("|cfd5b02CGESO:|r upload checklist opened — bump version when YOU upload.")
	return text
end

-----------------------------------------
-- NEXT-XPAC MAPDATA SCAFFOLD
-----------------------------------------

function Features:ShowMapDataScaffold()
	local lastId = 0
	local MD = CGV.MapData
	if MD then
		for _, block in pairs(MD) do
			if type(block) == "table" then
				for k, row in pairs(block) do
					if type(row) == "table" and type(row.id) == "number" and row.id > lastId then
						lastId = row.id
					elseif type(k) == "number" and type(row) == "string" and k > lastId then
						lastId = k
					end
				end
			end
		end
	end
	local nextId = lastId + 1
	local text = table.concat({
		"Next-xpac MapData scaffold",
		"",
		("Highest MapData id found: %d"):format(lastId),
		("Next new minimap name should use id: %d"):format(nextId),
		"",
		"Rules (preferences):",
		"- Same minimap name → reuse same id.",
		"- New name → last id + 1.",
		"- DDS names from UESP esofiles update-N/maps.zip (full xpac folder, not QoL).",
		"- Wire offsets from /cgpos gps; Shawn hand-tunes instance/door entrances only.",
		"- Do not invent overland offsets.",
		"",
		"Stub example (paste into Travel/MapData.lua when chapter lands):",
		"",
		"-- CHAPTERNAME",
		'["Zone Display Name"] = [[texname_base]],',
		'["texname_base"] = { name = "Zone Display Name", id = '
			.. tostring(nextId) .. ", xoffset = 0, yoffset = 0, scale = 0, },",
		("  [%d] = \"Zone Display Name\","):format(nextId),
		"",
		"Latest content dump note: update-51 (as of 2026-11-14). Re-check before next chapter.",
		"Run /cgpos pack in-zone after maps exist to fill real offsets.",
	}, "\n")
	if CGV.BugReport and CGV.BugReport.ShowDump then
		CGV.BugReport:ShowDump(text, "MapData scaffold")
	end
	d(("|cfd5b02CGESO:|r MapData next id ≈ %d — see dump."):format(nextId))
	return text
end

-----------------------------------------
-- SUGGESTION-READY CHAT PING
-----------------------------------------

function Features:PingSuggestionReady(guide)
	if self:IsQuietMode() then return end
	if not OptBool("suggest_ready_ping", true) then return end
	local name = guide and (guide.title_short or guide.title) or "a guide"
	d(("|cfd5b02CGESO:|r suggestion ready — open the Guide Viewer (%s)"):format(tostring(name)))
end

-----------------------------------------
-- JUMP TO ZONE / CATCH-UP / NOTE BADGE / EXTRAS
-----------------------------------------

function Features:JumpToZoneGuide()
	if not CGV.GetBestSuggestedGuide then
		d("|cfd5b02CGESO:|r zone guide lookup unavailable.")
		return
	end
	local best = CGV:GetBestSuggestedGuide()
	if not best then
		d("|cfd5b02CGESO:|r no guide matched this zone.")
		return
	end
	local zone = GetZoneNameByIndex(GetCurrentMapZoneIndex()) or ""
	local target = (CGV.GetPreferredGuideVariant and CGV:GetPreferredGuideVariant(best)) or best
	self:RecordUndoPoint()
	CGV:SetGuide(target)
	d(("|cfd5b02CGESO:|r loaded zone guide — %s (%s)"):format(
		target.title_short or target.title or "?", zone ~= "" and zone or "?"))
end

function Features:CatchUpSkip()
	local guide = CGV.CurrentGuide
	if not guide or not CGV.CurrentStep then
		d("|cfd5b02CGESO:|r load a guide first.")
		return
	end
	self:RecordUndoPoint()
	-- User-invoked catch-up: record through the login quiet window.
	self._skipAheadForce = true
	local moved = 0
	local safety = 0
	while safety < 500 do
		safety = safety + 1
		local step = CGV.CurrentStep
		if not step then break end
		if step.finish then break end
		local complete = step.IsComplete and select(1, step:IsComplete())
		if not complete then break end
		local before = CGV.CurrentStepNum
		if CGV.SkipStep then
			CGV:SkipStep(true, true)
		else
			break
		end
		moved = moved + 1
		if CGV.CurrentStepNum == before then break end
	end
	if moved == 0 then
		d("|cfd5b02CGESO:|r nothing to catch up — current step isn’t complete.")
	else
		d(("|cfd5b02CGESO:|r caught up %d completed step(s) → step %s"):format(
			moved, tostring(CGV.CurrentStepNum or "?")))
		self:FlushSkipAheadSummary(true)
	end
	self._skipAheadForce = nil
end

local function WhyL(key, fallback, ...)
	local s = (CGV.L and CGV.L[key]) or fallback
	if select("#", ...) > 0 then
		return s:format(...)
	end
	return s
end

-- CGV:Print string.formats its first argument. Any finished message that may
-- contain a literal % (e.g. "0%", "71%") must go through "%s" or it errors.
local function SafePrint(msg)
	CGV:Print("%s", tostring(msg or ""))
end

-- Diagnostic chat only when /cgv debug (or Esc Addons → debug) is on.
-- Default profile.debug is false — normal play stays quiet.
local function DebugChatEnabled()
	local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
	return p and p.debug and true or false
end

local function DebugPrint(msg)
	if not DebugChatEnabled() then return end
	SafePrint(msg)
end

-- Classify what an incomplete goal is waiting on (for /cgv why).
function Features:DescribeGoalWait(goal)
	if not goal then return WhyL("msg_why_unknown", "unknown") end
	if self:IsTravelGoal(goal) then
		local ft = RecentFastTravel(self)
		local want = self:ExtractTravelPlace(goal)
		if ft and ZoneMatchesTravelWant(ft.dest, want) then
			return WhyL("msg_why_arrival_pending",
				"Travel selected — waiting to arrive at destination (not shrine Use)")
		end
		return WhyL("msg_why_arrival",
			"arrive at destination (pad / zone after Travel — not Transitus Use alone)")
	end
	if self:IsBoatGoal(goal) then
		return WhyL("msg_why_boat", "boat/ship Use, Travel, or Board interact")
	end
	-- Dot-check existence; colon alone is a parse error ("function arguments expected").
	if self.IsTravelPairedOpenMap and self:IsTravelPairedOpenMap(goal) then
		return WhyL("msg_why_paired_map", "paired Open Map — waits for Travel arrival (never greens first)")
	end
	if self.IsTravelPairedPlainUse and self:IsTravelPairedPlainUse(goal) then
		return WhyL("msg_why_paired_use", "paired Use wayshrine — waits for Travel arrival (never greens first)")
	end
	if self:IsOpenMapGoal(goal) then
		return WhyL("msg_why_open_map", "open that zone map")
	end
	do
		local label = NormDoorPlace(goal.text or "")
		if IsAreaEnterLabel(label) then
			return WhyL("msg_why_area_enter",
				"walk into that area — journal Enter condition (not a door interact)")
		end
		if self:IsOpenEnterDoorGoal(goal) then
			if label:find("unlock", 1, true) then
				return WhyL("msg_why_unlock", "Unlock interact (stays orange through pick)")
			end
			if label:find("approach", 1, true) then
				return WhyL("msg_why_approach",
					"Approach Portal — walk into the portal (or Use/Enter); not journal Wait")
			end
			if IsLightOfMeridiaPortalLabel(label) then
				return WhyL("msg_why_meridia_portal",
					"Light of Meridia portal — Use that portal; advances across the zone load while armed")
			end
			return WhyL("msg_why_door", "door/portal Open, Enter, or Use interact")
		end
	end
	if goal.lorebook_book then
		return WhyL("msg_why_lorebook",
			"read that lorebook (|lorebook id) — greens when that book is known")
	end
	if self:IsSearchAncientRuinsExamineGoal(goal) then
		return WhyL("msg_why_examine_ancient_ruins",
			"Examine Wood Elf Worker — dialogue/CHATTER finishes this step (journal stays open for Broken Cart)")
	end
	if self:IsNamedExamineGoal(goal) and goal.quest and not goal.optional then
		return WhyL("msg_why_examine_q",
			"Examine that object — waits for journal |q (not interact alone)")
	end
	if self:IsNamedActivateGoal(goal) then
		return WhyL("msg_why_activate",
			"Activate/Light that object (Activate/Use/Light reticle; shared |q may stay 0/1)")
	end
	if self:IsNamedDestroyGoal(goal) then
		return WhyL("msg_why_destroy",
			"Destroy that object (Destroy/Activate/Use interact; shared |q may stay open)")
	end
	if self:IsRetrieveForkCollectGoal(goal) then
		return WhyL("msg_why_fork_held",
			"Collect Fork — greens when The Fork of Horripilation is held (or journal Retrieve the Fork completes)")
	end
	if self:IsNamedCollectGoal(goal) then
		return WhyL("msg_why_collect",
			"Collect that object (Collect/Take/Pick reticle; shared |q hint may stay 0/1)")
	end
	if self:IsNamedSearchGoal(goal) then
		return WhyL("msg_why_search",
			"Search that object at this step’s nearest goto (one body = one step)")
	end
	if goal.action == "talk" then
		return WhyL("msg_why_talk",
			"finish dialogue with that NPC (CHATTER_END) or live |q")
	end
	if self:IsHideGoal(goal) then
		return WhyL("msg_why_hide", "enter hideyhole / leave after arm")
	end
	if goal.action == "kill" then
		local step = goal.parentStep
		local need, have = 0, 0
		if step and step.goals then
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and g.action == "kill" and not g.force_nocomplete
					and not g.optional and g.status ~= "hidden" then
					need = need + 1
					if g.status == "complete" or g.kill_done
						or self:IsKillGoalFinished(g) then
						have = have + 1
					end
				end
			end
		end
		if need > 1 then
			return WhyL("msg_why_kill_multi",
				"multi-kill step — %d/%d required kills done (waits for every Kill)"):format(have, need)
		end
		return WhyL("msg_why_kill", "named kill for this step")
	end
	if goal.optional and goal.quest then
		return WhyL("msg_why_opt_q", "|opt journal hint complete or vanish")
	end
	if self:IsCampaignEnterGoal(goal) then
		return WhyL("msg_why_campaign",
			"Enter Campaign / arrive in Cyrodiil (Alliance War teleport)")
	end
	if self:IsLearnSkillGoal(goal) then
		local want = self:ExtractLearnSkillWant(goal)
		if want ~= "" then
			return WhyL("msg_why_learn_skill",
				"buy \"%s\" in Skills — advances only when purchased"):format(want)
		end
		return WhyL("msg_why_learn_skill_generic",
			"buy that skill in Skills — advances only when purchased")
	end
	if goal.future and goal.quest then
		return WhyL("msg_why_future", "|future — quest/condition not ready yet (or wait for interact)")
	end
	if goal.quest then
		return WhyL("msg_why_journal", "journal |q condition")
	end
	if goal.action == "goto" then
		return WhyL("msg_why_goto", "reach waypoint / goto")
	end
	if goal.action == "wayshrine" then
		return WhyL("msg_why_wayshrine", "discover / stand on that wayshrine")
	end
	return WhyL("msg_why_unknown", "unknown / other completion rule")
end

-- Guide authoring linter (report-only; never edits Guides/*.lua).
-- Runs when Creator Mode turns on (/cgv creator).
function Features:LintCurrentGuideAuthoring()
	local guide = CGV.CurrentGuide
	if not guide or not guide.steps then
		CGV:Print(WhyL("msg_lint_no_guide", "Creator lint: load a parsed guide first."))
		return
	end
	local issues = {}
	local function add(si, msg)
		issues[#issues + 1] = WhyL("msg_lint_line", "  step %d: %s"):format(si, msg)
	end
	for si = 1, #guide.steps do
		local step = guide.steps[si]
		if step and step.goals then
			local hasTravel, hasOpenMap, hasPlainUse = false, false, false
			for gi = 1, #step.goals do
				local g = step.goals[gi]
				if g then
					local label = NormDoorPlace(g.text or "")
					if self:IsTravelGoal(g) then
						hasTravel = true
						-- Boatish wording still classified as wayshrine Travel.
						if label:find("boat", 1, true) or label:find("ferry", 1, true)
							or label:find("rowboat", 1, true) or label:find("skiff", 1, true)
							or (label:find("ship", 1, true) and not label:find("shipyard", 1, true)
								and not label:find("shipwreck", 1, true)) then
							add(si, WhyL("msg_lint_boat_as_travel",
								"boat/ship Travel looks misclassified as wayshrine Travel — check wording"))
						end
					elseif self:IsBoatTravelGoal(g) then
						-- ok: boat Travel
					elseif self:IsOpenMapGoal(g) then
						hasOpenMap = true
					elseif label:find("^use%s+") and not self:IsBoatUseGoal(g)
						and not self:IsOpenEnterDoorGoal(g) and not self:IsOpenMapGoal(g) then
						hasPlainUse = true
					end
					if g.optional and not g.quest then
						add(si, WhyL("msg_lint_opt_no_q",
							"|opt without |q hint — optional journal vanish will not apply"))
					end
					if label:find("unlock", 1, true) and not self:IsOpenEnterDoorGoal(g) then
						add(si, WhyL("msg_lint_unlock_not_door",
							"Unlock line is not door-class — will not arm/finish like Open Door"))
					end
				end
			end
			if hasPlainUse and hasTravel and not hasOpenMap then
				add(si, WhyL("msg_lint_use_travel_no_map",
					"Use + Travel pair with no Open Map (Use stays optional; Travel owns arrival)"))
			end
		end
	end
	local title = guide.title_short or guide.title or "?"
	if #issues == 0 then
		SafePrint(WhyL("msg_lint_clean", "Creator lint: %s — no odd shapes flagged."):format(tostring(title)))
		return
	end
	SafePrint(WhyL("msg_lint_header",
		"Creator lint: %s — %d note(s) (report only, guides not edited):"):format(tostring(title), #issues))
	local maxShow = 40
	for i = 1, math.min(#issues, maxShow) do
		SafePrint(issues[i])
	end
	if #issues > maxShow then
		SafePrint(WhyL("msg_lint_more", "  …and %d more."):format(#issues - maxShow))
	end
end

-- /cgv why — print why the current step has not completed.
function Features:ExplainCurrentStepWhy()
	local step = CGV.CurrentStep
	local num = CGV.CurrentStepNum or "?"
	if not step or not step.goals then
		SafePrint(WhyL("msg_why_no_step", "No current step — load a guide first."))
		return
	end
	-- Refresh statuses.
	if step.IsComplete then step:IsComplete() end
	local complete = step.cachedcomplete and step.cachedcomplete[1]
	if complete then
		SafePrint(WhyL("msg_why_complete", "Step %s looks complete — it should advance shortly."):format(tostring(num)))
		return
	end
	SafePrint(WhyL("msg_why_header", "Step %s still waiting:"):format(tostring(num)))
	local any = false
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g then
			local status = g.status
			if status ~= "complete" and status ~= "hidden" then
				any = true
				local label = g.text or g.action or ("goal "..i)
				if type(label) ~= "string" then label = tostring(label) end
				label = label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
				if #label > 72 then label = label:sub(1, 69) .. "..." end
				local tags = ""
				if g.optional then tags = tags .. " |opt" end
				if g.future then tags = tags .. " |future" end
				if g.quest then tags = tags .. " |q" end
				SafePrint(("  • %s%s — %s"):format(label, tags, self:DescribeGoalWait(g)))
			end
		end
	end
	if not any then
		SafePrint(WhyL("msg_why_no_incomplete", "No incomplete goals found — check requirements (|only) or try /reloadui."))
	end
end

-----------------------------------------
-- /cgv snapshot (guide files via Cursor on this PC)
-- Overwrites fixed folders: CGESO-snapshots/guides/<GuideName>/.
-- In-game slash prints the exact commands; the self-hosted agent runs
-- GuideSnapshot.ps1. Restore never runs unless Shawn asks explicitly.
-----------------------------------------

function Features:SnapshotSlash(rest)
	rest = tostring(rest or ""):match("^%s*(.-)%s*$") or ""
	local sub, args = rest:match("^(%S+)%s*(.-)$")
	sub = (sub or ""):lower()
	args = args or ""
	if sub == "" or sub == "help" then
		SafePrint(WhyL("msg_snap_help1",
			"/cgv snapshot save Legacy — overwrite CGESO-snapshots/guides/Legacy"))
		SafePrint(WhyL("msg_snap_help2",
			"/cgv snapshot save Legacy MainQuestsOnly — overwrite each guide folder"))
		SafePrint(WhyL("msg_snap_help3",
			"/cgv snapshot save all — overwrite every guides/<Name> folder"))
		SafePrint(WhyL("msg_snap_help4",
			"/cgv snapshot list — list guides/<Name> folders and last-saved time"))
		SafePrint(WhyL("msg_snap_help5",
			"/cgv snapshot restore Legacy — explicit restore from guides/Legacy only"))
		SafePrint(WhyL("msg_snap_help6",
			"Say that command in Cursor chat (self-hosted) — ESO cannot write those folders."))
		return
	end
	if sub == "save" then
		local names = args ~= "" and args or "all"
		SafePrint(WhyL("msg_snap_ask_save",
			"Ask Cursor: /cgv snapshot save %s"):format(names))
		return
	end
	if sub == "list" then
		SafePrint(WhyL("msg_snap_ask_list", "Ask Cursor: /cgv snapshot list"))
		return
	end
	if sub == "restore" then
		if args == "" then
			SafePrint(WhyL("msg_snap_restore_need",
				"Restore needs a guide name. Example: /cgv snapshot restore Legacy"))
			return
		end
		SafePrint(WhyL("msg_snap_ask_restore",
			"Ask Cursor explicitly: /cgv snapshot restore %s"):format(args))
		return
	end
	SafePrint(WhyL("msg_snap_unknown",
		"Unknown snapshot action. Try /cgv snapshot help"))
end

-----------------------------------------
-- /cgv progress — per-guide progress readout
-- Percent is current step / total steps (where you are in the guide).
-- Guide:GetCompletionText live-heuristic can read 0% mid-guide when past
-- journal conditions have left the quest log — not useful for this command.
-----------------------------------------

function Features:PrintGuideProgress(rest)
	rest = tostring(rest or ""):match("^%s*(.-)%s*$") or ""
	local guide = CGV.CurrentGuide
	if rest ~= "" then
		local want = rest:lower()
		local hit
		for _, g in ipairs(CGV.registeredguides or {}) do
			if g and g.title then
				local t = (g.title_short or g.title or ""):lower()
				local full = (g.title or ""):lower()
				if t == want or full == want or t:find(want, 1, true) or full:find(want, 1, true) then
					hit = g
					break
				end
			end
		end
		if not hit then
			SafePrint(WhyL("msg_progress_no_guide",
				"No guide matching \"%s\"."):format(rest))
			return
		end
		guide = hit
		if guide.Parse and not guide.fully_parsed then
			pcall(function() guide:Parse(true) end)
		end
	end
	if not guide then
		SafePrint(WhyL("msg_progress_none", "No guide loaded. /cgv progress or /cgv progress <name>"))
		return
	end
	local title = guide.title_short or guide.title or "?"
	local step = CGV.CurrentGuide == guide and (CGV.CurrentStepNum or 0) or (guide.CurrentStepNum or 0)
	local total = guide.steps and #guide.steps or 0
	local pct = 0
	if total > 0 and step > 0 then
		pct = math.floor((step / total) * 100)
	end
	-- %% → literal % in the finished string; SafePrint avoids a second format pass.
	SafePrint(WhyL("msg_progress_line",
		"Progress — %s: %d%% (step %s/%s)"):format(
			tostring(title),
			pct,
			tostring(step > 0 and step or "?"),
			tostring(total > 0 and total or "?")))
	if total > 0 and step >= total then
		SafePrint(WhyL("msg_progress_done", "This guide looks complete."))
	end
end

-----------------------------------------
-- Skip-ahead summary (in-play multi-step bursts)
-- Dual setting skipahead_summary; toggle with /cgv skipahead.
-- Silent during reload / login / PLAYER_ACTIVATED catch-up. Prints only
-- when 2+ steps advance in one burst (several-step jumps).
-----------------------------------------

Features._skipBurst = nil
Features._skipAheadQuietUntil = 0
Features._skipAheadForce = nil

local function SkipAheadEnabled()
	local p = CGV.db and CGV.db.profile
	if p and p.skipahead_summary ~= nil then return p.skipahead_summary end
	return true
end

function Features:BeginSkipAheadQuiet(seconds)
	local now = (_G.GetFrameTimeSeconds and _G.GetFrameTimeSeconds()) or 0
	local untilT = now + (tonumber(seconds) or 10)
	if untilT > (self._skipAheadQuietUntil or 0) then
		self._skipAheadQuietUntil = untilT
	end
	-- Drop any burst started during load so it cannot flush after quiet ends.
	self._skipBurst = nil
end

function Features:IsSkipAheadQuiet()
	if self._skipAheadForce then return false end
	local now = (_G.GetFrameTimeSeconds and _G.GetFrameTimeSeconds()) or 0
	return now < (self._skipAheadQuietUntil or 0)
end

function Features:ToggleSkipAheadSummary()
	local p = CGV.db and CGV.db.profile
	if not p then return end
	local on = not SkipAheadEnabled()
	p.skipahead_summary = on
	SafePrint(WhyL("msg_skipahead_toggle",
		"Skip-ahead summary is now %s (also Home / Esc Addons)."):format(on and "ON" or "OFF"))
end

function Features:NoteSkipAhead(fromStep)
	if not SkipAheadEnabled() then return end
	if self:IsSkipAheadQuiet() then return end
	fromStep = tonumber(fromStep) or CGV.CurrentStepNum
	local b = self._skipBurst
	if not b or not b.active then
		self._skipBurst = {
			active = true,
			from = fromStep,
			count = 1,
			guide = CGV.CurrentGuide and (CGV.CurrentGuide.title_short or CGV.CurrentGuide.title),
		}
		return
	end
	b.count = (b.count or 0) + 1
end

-- Creator Mode: one chat line per auto-skip jump (from → to + reason).
-- Not gated by /cgv debug. Silent during reload/login quiet window.
-- Does not change whether a jump happens — logging only.
function Features:LogSkipAheadJump(fromStep, toStep, reason)
	if not CGV.Creator then return end
	if self:IsSkipAheadQuiet() then return end
	local guide = CGV.CurrentGuide
	local gname = guide and (guide.title_short or guide.title) or ""
	SafePrint(WhyL("msg_skipahead_jump",
		"Skip-ahead jump: %s → %s (%s)%s",
		tostring(fromStep or "?"),
		tostring(toStep or "?"),
		tostring(reason or "auto-advance"),
		gname ~= "" and (" — "..tostring(gname)) or ""))
end

-- force=true: print even during login quiet (explicit /cgv catchup).
function Features:FlushSkipAheadSummary(force)
	local b = self._skipBurst
	self._skipBurst = nil
	if not b or not b.active then return end
	if not SkipAheadEnabled() then return end
	if not force and self:IsSkipAheadQuiet() then return end
	-- Several-step jumps only — a single 53→54 on load/play is noise.
	if (b.count or 0) < 2 then return end
	local to = CGV.CurrentStepNum or "?"
	SafePrint(WhyL("msg_skipahead_summary",
		"Skip-ahead: advanced %d step(s) (%s → %s)%s"):format(
			b.count,
			tostring(b.from or "?"),
			tostring(to),
			b.guide and (" — "..tostring(b.guide)) or ""))
end

function Features:UpdateNoteBadge()
	local viewer = CGV.Viewer
	local frame = viewer and viewer.Frame
	local titlebar = frame and frame.titlebar
	local btn = titlebar and titlebar.note
	if not btn then return end
	local text = self:GetGuideNote()
	local has = text and text ~= ""
	btn:SetHidden(not has and OptBool("note_badge_only_when_set", true))
	if has then
		btn:SetAlpha(1)
		if btn.SetEnabled then btn:SetEnabled(true) end
	else
		btn:SetAlpha(0.35)
	end
end

function Features:FindZoneExtrasGuides()
	local zone = GetZoneNameByIndex(GetCurrentMapZoneIndex()) or ""
	local zoneLower = zone:lower()
	if zoneLower == "" then return {} end
	local hits = {}
	for _, guide in ipairs(CGV.registeredguides or {}) do
		if guide and guide.title then
			local title = guide.title
			local isExtra = title:find("Skyshards", 1, true)
				or title:find("Lorebook", 1, true)
				or title:find("Lorebooks", 1, true)
			if isExtra then
				local short = (guide.title_short or ""):lower()
				local tlow = title:lower()
				if short:find(zoneLower, 1, true) or tlow:find(zoneLower, 1, true) then
					local status = guide.GetStatus and guide:GetStatus() or ""
					if status ~= "COMPLETE" and status ~= "INVALID" then
						tinsert(hits, guide)
					end
				end
			end
		end
	end
	return hits
end

function Features:MaybeExtrasNudge()
	if self:IsQuietMode() then return end
	if not OptBool("extras_nudge", true) then return end
	if GetFrameTimeSeconds() < (self._extrasNudgeCooldownUntil or 0) then return end
	local zone = GetZoneNameByIndex(GetCurrentMapZoneIndex()) or ""
	local zoneLower = zone:lower()
	if zoneLower == "" then return end
	if self._lastExtrasZone == zoneLower then return end

	local hits = self:FindZoneExtrasGuides()
	if #hits == 0 then
		self._lastExtrasZone = zoneLower
		return
	end

	-- Don't nag if already on one of those extras.
	local cur = CGV.CurrentGuide
	if cur and cur.title then
		for _, g in ipairs(hits) do
			if g.title == cur.title then
				self._lastExtrasZone = zoneLower
				return
			end
		end
	end

	self._lastExtrasZone = zoneLower
	self._extrasNudgeCooldownUntil = GetFrameTimeSeconds() + 300
	local names = {}
	for i, g in ipairs(hits) do
		if i > 3 then break end
		tinsert(names, g.title_short or g.title)
	end
	d(("|cfd5b02CGESO:|r this zone has unfinished extras — %s%s"):format(
		table.concat(names, ", "),
		#hits > 3 and (" (+%d more)"):format(#hits - 3) or ""))
	d("|cfd5b02CGESO:|r soft tip only — open Home → Extras when you want them.")
end

-----------------------------------------
-- VIEWER FIND OVERLAY (non-modal)
-----------------------------------------

function Features:ToggleViewerFind()
	local viewer = CGV.Frame or (CGV.Viewer and CGV.Viewer.Frame)
	if not viewer then
		d("|cfd5b02CGESO:|r open the Guide Viewer first.")
		return
	end
	local ui, CHAIN = CGV.UI, CGV.Utils.ChainCall
	local name = "CGESO_ViewerFindOverlay"
	local frame = self.FindOverlay
	if frame and not frame:IsHidden() then
		frame:SetHidden(true)
		if frame.edit and frame.edit.LoseFocus then pcall(function() frame.edit:LoseFocus() end) end
		if _G.SetGameCameraUIMode then pcall(function() _G.SetGameCameraUIMode(false) end) end
		return
	end
	if not frame then
		frame = CHAIN(ui:Create("Frame", viewer:GetParent() or _G.GuiRoot, name, true))
			:SetSize(280, 54)
			:SetPoint(_G.TOP, viewer, _G.TOP, 0, -58)
			:SetMouseEnabled(true)
			.__END
		frame.label = CHAIN(ui:Create("Label", frame, name.."_L", 12))
			:SetPoint(_G.TOPLEFT, frame, 8, 4)
			:SetText("Find in guide — Enter = search")
			.__END
		frame.edit = CHAIN(ui:Create("EditBox", frame, name.."_E"))
			:SetPoint(_G.TOPLEFT, frame, 8, 22)
			:SetDimensions(200, 22)
			:SetMaxInputChars(80)
			.__END
		frame.go = CHAIN(ui:Create("Button", frame, name.."_Go"))
			:SetSize(56, 22)
			:SetText("Go")
			:SetPoint(_G.LEFT, frame.edit, _G.RIGHT, 6, 0)
			:SetHandler("OnClicked", function()
				local q = frame.edit:GetText() or ""
				if frame.edit.LoseFocus then frame.edit:LoseFocus() end
				frame:SetHidden(true)
				if _G.SetGameCameraUIMode then pcall(function() _G.SetGameCameraUIMode(false) end) end
				Features:SearchCurrentGuide(q)
			end)
			.__END
		frame.edit:SetHandler("OnEnter", function(me)
			local q = me:GetText() or ""
			me:LoseFocus()
			frame:SetHidden(true)
			if _G.SetGameCameraUIMode then pcall(function() _G.SetGameCameraUIMode(false) end) end
			Features:SearchCurrentGuide(q)
		end)
		frame.edit:SetHandler("OnEscape", function(me)
			me:LoseFocus()
			frame:SetHidden(true)
			if _G.SetGameCameraUIMode then pcall(function() _G.SetGameCameraUIMode(false) end) end
			return true
		end)
		self.FindOverlay = frame
	end
	frame:SetHidden(false)
	if frame.edit.TakeFocus then frame.edit:TakeFocus() end
end

-----------------------------------------
-- KILL (lowercase guide action): one death → one current kill goal.
-- Shared |q (e.g. Defend Lyris Titanborn) only flips after every Baunekyn is
-- dead — that left the first kill step stuck. Finish the current kill goal on
-- that named death; the next identical step stays open until the next kill.
-- Never cascade two steps from one EVENT_COMBAT_EVENT.
-- A required Kill stays on its step until that named death. Bare |q and
-- |future must not send GetNext to +1 first (Savage Book). 2+ required Kill
-- lines on one step wait for every Kill. |opt Kill unchanged.
-----------------------------------------

local function NormKillName(s)
	s = tostring(s or "")
	-- "Ukaezai^F" / "Gators Atemplar^Mx": zo_strformat("<<1>>") drops the gender mark.
	if s ~= "" and _G.zo_strformat then
		local ok, out = pcall(_G.zo_strformat, "<<1>>", s)
		if ok and type(out) == "string" and out ~= "" then
			s = out
		end
	end
	s = s:lower()
		:gsub("|c%x%x%x%x%x%x", "")
		:gsub("|r", "")
		:gsub("%^.*$", "")
		:gsub("^[Tt]he%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return s
end

local function KillNameHit(got, want)
	got, want = NormKillName(got), NormKillName(want)
	if got == "" or want == "" then return false end
	if got == want then return true end
	if #want >= 4 and got:find(want, 1, true) then return true end
	if #got >= 4 and want:find(got, 1, true) then return true end
	return false
end

local function KillGoalMatchesTarget(goal, targetName)
	if not goal or not targetName or targetName == "" then return false end
	if goal.targets then
		for i = 1, #goal.targets do
			local t = goal.targets[i]
			local name = type(t) == "table" and (t[1] or t.tar) or t
			if KillNameHit(targetName, name) then return true end
		end
	end
	return KillNameHit(targetName, goal.target)
end

function Features:IsKillGoalFinished(goal)
	if not goal or goal.action ~= "kill" then return false end
	if goal.kill_done then return true end
	if goal.count and tonumber(goal.count) and tonumber(goal.count) > 1 then
		local need = tonumber(goal.count)
		local have = tonumber(goal.kill_count) or 0
		if have >= need then
			goal.kill_done = true
			return true
		end
	end
	return false
end

-- Savage Book only. Chat line when /cgv debug is on, and only when the text changes.
Features._savageBookLastMsg = nil
Features._savageBookStep = nil
Features._savageBookLastDeath = nil
Features._savageBookLastResult = nil
Features._savageBookDeathHit = false
Features._savageBookIds = {}

local function IsSavageBookGoal(goal)
	if not goal or goal.action ~= "kill" then return false end
	local name = NormKillName(goal.target or "")
	return name:find("savage book", 1, true) ~= nil
end

local function CurrentSavageBookGoal()
	local step = CGV.CurrentStep
	if not step or not step.goals then return nil, nil end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if IsSavageBookGoal(g) then
			return step, g
		end
	end
	return nil, nil
end

function Features:NoteSavageBookKill()
	local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
	if not (p and p.debug) then return end
	local step, goal = CurrentSavageBookGoal()
	if not step or not goal then return end
	if self._savageBookStep ~= step.num then
		self._savageBookStep = step.num
		self._savageBookLastDeath = nil
		self._savageBookLastResult = nil
		self._savageBookLastSig = nil
		self._savageBookDeathHit = false
		self._savageBookIds = {}
		self._bookReticleAlive = nil
		self._bookReticleName = nil
		self._bookSwingOther = nil
		self._savageBookSrc = nil
		self._savageBookTgt = nil
		self._savageBookTag = nil
		self._savageBookId = nil
		self._savageBookAbility = nil
	end
	local done = goal.kill_done or self:IsKillGoalFinished(goal)
	local active = goal:IsVisible() and not done
	local nxt = step.next
	local why
	if done then
		why = ("signal=%s GetNext %s returns +1"):format(
			tostring(self._savageBookSignal or self._savageBookLastResult or "?"), tostring(nxt))
	else
		why = ("signal=%s GetNext %s would return +1 but held (kill not done)"):format(
			tostring(self._savageBookSignal or ""), tostring(nxt))
	end
	local msg = ("Savage Book step %s active=%s death=%s result=%s source=%q target=%q tag=%q id=%s ability=%q %s"):format(
		tostring(step.num),
		active and "yes" or "no",
		self._savageBookDeathHit and "yes" or "no",
		tostring(self._savageBookLastResult or ""),
		tostring(self._savageBookSrc or ""),
		tostring(self._savageBookTgt or ""),
		tostring(self._savageBookTag or ""),
		tostring(self._savageBookId or ""),
		tostring(self._savageBookAbility or ""),
		why)
	if msg == self._savageBookLastMsg then return end
	self._savageBookLastMsg = msg
	d("|cfd5b02CGESO:|r " .. msg)
end

-----------------------------------------
-- TALK (CHATTER END)
-----------------------------------------

Features.talkArmedGoal = nil
Features.talkLastNpc = nil
Features.talkSuppressUntil = 0
-- Hold suppress while Take/loot/harvest/book interact is still playing (bend-down
-- → stand-up can outlast a fixed 2.5s). Cleared when interaction ends + grace.
Features.talkSuppressHoldInteract = false

local function NormTalkNpc(s)
	s = StripColors(s or ""):lower()
		:gsub("['’`´]", "")
		:gsub("^%s*the%s+", "")
		:match("^%s*(.-)%s*$") or ""
	return s
end

local function TalkNowSeconds()
	if _G.GetFrameTimeSeconds then
		return _G.GetFrameTimeSeconds()
	end
	return 0
end

-- True while a non-conversation world interact is active (loot / harvest / book /
-- quest give). Take Deployment Plans stays in this state from bend-down to stand-up.
local function IsNonConversationInteractPlaying()
	local getTyp = _G.GetInteractionType
	if not getTyp then return false end
	local ok, typ = pcall(getTyp)
	if not ok or typ == nil then return false end
	if _G.INTERACTION_NONE and typ == _G.INTERACTION_NONE then return false end
	-- Real NPC dialogue must be allowed to arm/finish Talk (Rurelion after Open).
	if _G.INTERACTION_CONVERSATION and typ == _G.INTERACTION_CONVERSATION then
		return false
	end
	-- Hideyhole is Hide's concern, not Take→Talk suppress.
	if _G.INTERACTION_HIDEYHOLE and typ == _G.INTERACTION_HIDEYHOLE then
		return false
	end
	return true
end

-- Arm Talk only from a real conversation (or a Talk reticle), never loot/harvest chatter.
function Features:IsTalkArmableInteraction()
	if IsNonConversationInteractPlaying() then
		return false
	end
	local getTyp = _G.GetInteractionType
	if getTyp then
		local ok, typ = pcall(getTyp)
		if ok and _G.INTERACTION_CONVERSATION and typ == _G.INTERACTION_CONVERSATION then
			return true
		end
	end
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if getInteract then
		local ok, action = pcall(getInteract)
		if ok and action and NormTalkNpc(action):find("talk", 1, true) then
			return true
		end
	end
	return false
end

function Features:IsTalkSuppressed()
	-- Pickup still playing (Take Plans bend-down → stand-up): keep blocking.
	if self.talkSuppressHoldInteract then
		if IsNonConversationInteractPlaying() then
			return true
		end
		-- Interact ended (stood up / loot closed) → short grace, then release hold.
		self.talkSuppressHoldInteract = false
		local grace = TalkNowSeconds() + 1.25
		if (tonumber(self.talkSuppressUntil) or 0) < grace then
			self.talkSuppressUntil = grace
		end
	end
	local untilT = tonumber(self.talkSuppressUntil) or 0
	return untilT > 0 and TalkNowSeconds() < untilT
end

-- After Open/Enter door OR named Take finish: block loot/harvest/zone bark from
-- finishing the next Talk. Hold while the non-conversation interact is still
-- playing (Take stand-up), then +1.25s grace. Matching conversation NPC clears it.
function Features:SuppressTalkAfterDoor()
	self.talkSuppressUntil = TalkNowSeconds() + 2.5
	self.talkSuppressHoldInteract = true
	local armed = self.talkArmedGoal
	if armed then
		armed._talk_armed = nil
	end
	self.talkArmedGoal = nil
	self.talkLastNpc = nil
end

function Features:ClearTalkSuppress()
	self.talkSuppressUntil = 0
	self.talkSuppressHoldInteract = false
end

function Features:NoteTalkFinish(goal, reason)
	-- Diagnostic only — silent unless /cgv debug is on.
	if not DebugChatEnabled() then return end
	local npc = (goal and goal.npc) or "?"
	DebugPrint(WhyL("msg_talk_finish_diag",
		"CGESO Talk finished: %s via %s"):format(tostring(npc), tostring(reason or "?")))
end

function Features:MarkTalkDone(goal, reason)
	if not goal or goal.talk_done then return end
	goal.talk_done = true
	goal._talk_armed = nil
	if self.talkArmedGoal == goal then
		self.talkArmedGoal = nil
	end
	if not goal._talk_finish_noted then
		goal._talk_finish_noted = true
		self:NoteTalkFinish(goal, reason)
	end
end

function Features:GetInteractNpcName()
	local name = nil
	if _G.GetUnitName then
		name = _G.GetUnitName("interact")
		if (not name or name == "") and _G.DoesUnitExist and _G.DoesUnitExist("interact") then
			name = _G.GetUnitName("interact")
		end
	end
	if (not name or name == "") then
		local title = _G.ZO_InteractWindowTargetAreaTitle
		if title and title.GetText then
			local ok, t = pcall(function() return title:GetText() end)
			if ok and t and t ~= "" then name = t end
		end
	end
	if (not name or name == "") then
		local getInteract = _G.GetGameCameraInteractableActionInfo
		if getInteract then
			local action, n = getInteract()
			local a = NormTalkNpc(action)
			if a:find("talk", 1, true) and n and n ~= "" then
				name = n
			end
		end
	end
	return name
end

function Features:TalkNpcMatches(goal, npcName)
	if not goal or goal.action ~= "talk" then return false end
	local want = NormTalkNpc(goal.npc or "")
	local got = NormTalkNpc(npcName or "")
	if want == "" or got == "" then return false end
	if got == want then return true end
	if #want >= 4 and got:find(want, 1, true) then return true end
	if #got >= 4 and want:find(got, 1, true) then return true end
	-- Possession: Rurelion ↔ Uldor (name flips mid-encounter / first reticle).
	if (want == "rurelion" and got == "uldor")
		or (want == "uldor" and got == "rurelion") then
		return true
	end
	return false
end

function Features:FindCurrentTalkGoal(npcName)
	local step = CGV.CurrentStep
	if not step or not step.goals then return nil end
	local sole = nil
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and g.action == "talk" and not g.talk_done and not g.force_nocomplete then
			if npcName and npcName ~= "" then
				if self:TalkNpcMatches(g, npcName) then
					return g
				end
			else
				if sole then
					sole = false -- more than one Talk
				elseif sole == nil then
					sole = g
				end
			end
		end
	end
	if sole and sole ~= false then return sole end
	return nil
end

function Features:IsTalkGoalFinished(goal)
	return goal and goal.action == "talk" and goal.talk_done
end

function Features:OnTalkChatterBegin()
	local npc = self:GetInteractNpcName()
	-- Loot / harvest / book chatter (Take Plans pickup): never arm Talk.
	if IsNonConversationInteractPlaying() then
		return
	end
	-- Door / Take suppress: empty / wrong NPC / non-conversation stays blocked.
	-- Real conversation with the step NPC (Rurelion) clears suppress and arms.
	if self:IsTalkSuppressed() then
		if self:IsTalkArmableInteraction() and npc and npc ~= ""
			and self:FindCurrentTalkGoal(npc) then
			self:ClearTalkSuppress()
		else
			return
		end
	end
	if not self:IsTalkArmableInteraction() then
		return
	end
	if npc and npc ~= "" then
		self.talkLastNpc = npc
	end
	local armed = self.talkArmedGoal
	-- Stale arm from a previous step / already-done Talk.
	if armed and (armed.talk_done or armed.parentStep ~= CGV.CurrentStep) then
		armed = nil
		self.talkArmedGoal = nil
	end
	if npc and npc ~= "" then
		local g = self:FindCurrentTalkGoal(npc)
		if g then
			g._talk_armed = true
			self.talkArmedGoal = g
			return
		end
		-- Different NPC than the current Talk — clear arm.
		if armed and not self:TalkNpcMatches(armed, npc) then
			armed._talk_armed = nil
			self.talkArmedGoal = nil
		end
		return
	end
	-- Empty NPC (option pages / last choice): keep a still-valid arm.
	if armed and armed._talk_armed and not armed.talk_done then
		return
	end
	-- Recover via last NPC name (same conversation, not door bark / loot).
	if self.talkLastNpc then
		local g = self:FindCurrentTalkGoal(self.talkLastNpc)
		if g then
			g._talk_armed = true
			self.talkArmedGoal = g
		end
	end
end

function Features:OnTalkChatterEnd()
	local liveNpc = self:GetInteractNpcName()
	-- Loot / harvest stand-up CHATTER_END: never finish Talk.
	if IsNonConversationInteractPlaying() then
		local armed = self.talkArmedGoal
		if armed then
			armed._talk_armed = nil
		end
		self.talkArmedGoal = nil
		return
	end
	-- Suppress (door bark / Take pickup + grace): only a matching conversation NPC
	-- may clear it (Rurelion). Otherwise drop any accidental arm and ignore END.
	if self:IsTalkSuppressed() then
		if self:IsTalkArmableInteraction() and liveNpc and liveNpc ~= ""
			and self:FindCurrentTalkGoal(liveNpc) then
			self:ClearTalkSuppress()
		else
			local armed = self.talkArmedGoal
			if armed then
				armed._talk_armed = nil
			end
			self.talkArmedGoal = nil
			return
		end
	end
	local goal = self.talkArmedGoal
	if goal and (goal.talk_done or goal.parentStep ~= CGV.CurrentStep) then
		goal = nil
	end
	-- Require a real arm from conversation CHATTER_BEGIN. Never sole-finish an
	-- unarmed Talk (Take Plans stand-up / empty zone bark after Open Mistral).
	if not goal or not goal._talk_armed then
		self.talkArmedGoal = nil
		return
	end
	-- Armed from BEGIN: finish even if the live name flipped mid-dialogue
	-- (Rurelion ↔ Uldor possession).
	self:MarkTalkDone(goal, "CHATTER_END armed conversation")
end

local function IsBookUnitName(name)
	local n = NormKillName(name)
	if n == "" then return false end
	if n:find("savage book", 1, true) then return true end
	if n:find("fragment", 1, true) then return true end
	if n:find("tome", 1, true) and n:find("book", 1, true) then return true end
	return false
end

local function IsPlayerCombatName(name)
	local n = NormKillName(name)
	if n == "" then return false end
	local pn = _G.GetUnitName and _G.GetUnitName("player") or ""
	local rn = _G.GetRawUnitName and _G.GetRawUnitName("player") or ""
	if n == NormKillName(pn) then return true end
	if rn ~= "" and n == NormKillName(rn) then return true end
	return false
end

local function IsUkaezaiName(name)
	return NormKillName(name):find("ukaezai", 1, true) ~= nil
end

local function IsUkaezaiUnitId(id)
	return type(id) == "number" and id ~= 0
		and Features._ukaezaiIds and Features._ukaezaiIds[id] == true
end

function Features:RememberUkaezaiUnit(name, id)
	if not IsUkaezaiName(name) then return end
	if type(id) ~= "number" or id == 0 then return end
	self._ukaezaiIds = self._ukaezaiIds or {}
	self._ukaezaiIds[id] = true
end

-- New kill step starts clean. Ukaezai's unit ids stay, so the book can
-- ignore him. Book fragment ids and the alive flag do not carry over.
function Features:ArmCurrentKillStep()
	local step = CGV.CurrentStep
	local num = step and step.num
	if not num or num == self._killArmStep then return end
	self._killArmStep = num
	self._killArmFrame = self._killFrame or 0
	self._savageBookIds = {}
	self._bookReticleAlive = nil
	self._bookReticleName = nil
	self._bookSwingOther = nil
	self._savageBookDeathHit = false
	self._savageBookLastSig = nil
	self._savageBookSignal = nil
	self._ukaAlive = nil
	self._ukaAliveTag = nil
	self._ukaGonePolls = nil
end

function Features:KillStepReady()
	if not self._killArmStep then return false end
	return (self._killFrame or 0) > (self._killArmFrame or 0)
end

-- One signal finishes one step. The next rep may end the same way, so the
-- claim is per step. A floor left over from the previous rep does not count.
function Features:ClaimKillSignal(sig)
	if not sig or sig == "" then return true end
	local step = CGV.CurrentStep
	local key = tostring(step and step.num or 0) .. "|" .. sig
	if key == self._claimedKillSig then return false end
	self._claimedKillSig = key
	return true
end

function Features:UkaezaiRep()
	local absorb = tonumber(self._heartHintCur) or 0
	if absorb < 0 then absorb = 0 end
	if absorb > 2 then absorb = 2 end
	return absorb + 1
end

function Features:PushUkaezaiHp(pct)
	if type(pct) ~= "number" then return end
	if pct == self._ukaHistLast then return end
	self._ukaHistLast = pct
	local piece = tostring(pct)
	local hist = self._ukaHpHist or ""
	if hist == "" then
		self._ukaHpHist = piece
	else
		hist = hist .. ">" .. piece
		if #hist > 48 then
			hist = hist:sub(-48)
		end
		self._ukaHpHist = hist
	end
end

local function CurrentUkaezaiGoal()
	local step = CGV.CurrentStep
	if not step or not step.goals then return nil, nil end
	for i = 1, #step.goals do
		local g = step.goals[i]
		if g and g.action == "kill" and IsUkaezaiName(g.target) then
			return step, g
		end
	end
	return nil, nil
end

function Features:NoteUkaezaiKill()
	local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
	if not (p and p.debug) then return end
	local step, goal = CurrentUkaezaiGoal()
	if not step or not goal then return end
	if self._ukaezaiStep ~= step.num then
		self._ukaezaiStep = step.num
		self._ukaezaiDeathHit = false
		self._ukaezaiResult = nil
		self._ukaezaiSignal = nil
		self._ukaezaiSrc = nil
		self._ukaezaiTgt = nil
		self._ukaezaiTag = nil
		self._ukaezaiId = nil
		self._ukaezaiAbility = nil
		self._ukaezaiSig = nil
		self._ukaezaiHp = nil
		self._ukaAlive = nil
		self._ukaBossSeen = nil
		self._ukaBossPct = nil
		self._ukaGonePolls = nil
		self._ukaSawCombat = nil
		self._ukaHeartAtEngage = nil
		self._ukaAbsorbBase = nil
		self._ukaHpHigh = nil
		self._ukaHpLow = nil
		self._ukaZeroPolls = nil
		self._ukaHadReticle = nil
		self._ukaReticlePct = nil
		self._ukaSplitIds = nil
		self._ukaSplitFrame = nil
		self._ukaIdByTag = nil
		self._ukaBlankSeen = nil
		self._ukaHpHist = nil
		self._ukaHistLast = nil
		self._ukaPctSince = nil
		self._ukaStuckNoted = nil
	end
	local done = goal.kill_done
	local active = goal:IsVisible() and not done
	local why
	if done then
		why = ("signal=%s returns +1"):format(tostring(self._ukaezaiSignal or self._ukaezaiResult or "?"))
	else
		why = ("signal=%s held (Ukaezai still up)"):format(tostring(self._ukaezaiSignal or self._ukaezaiResult or ""))
	end
	local hp = self._ukaezaiHp
	if (hp == nil or hp == "") and type(self._ukaReticlePct) == "number" then
		hp = tostring(self._ukaReticlePct) .. "%"
	end
	local msg = ("Ukaezai step %s rep=%s absorb=%s active=%s death=%s result=%s source=%q target=%q id=%s hp=%s hist=%s tag=%s ability=%q %s"):format(
		tostring(step.num),
		tostring(self:UkaezaiRep()),
		tostring(tonumber(self._heartHintCur) or 0),
		active and "yes" or "no",
		(self._ukaezaiDeathHit or done) and "yes" or "no",
		tostring(self._ukaezaiResult or ""),
		tostring(self._ukaezaiSrc or ""),
		tostring(self._ukaezaiTgt or ""),
		tostring(self._ukaezaiId or ""),
		tostring(hp or ""),
		tostring(self._ukaHpHist or ""),
		tostring(self._ukaezaiTag or ""),
		tostring(self._ukaezaiAbility or ""),
		why)
	if msg == self._ukaezaiLastMsg then return end
	self._ukaezaiLastMsg = msg
	d("|cfd5b02CGESO:|r " .. msg)
end

local function IsFracturedEnergy(name)
	return NormKillName(name):find("fractured energy", 1, true) ~= nil
end

local function RememberPlayerUnit(name, id)
	if type(id) == "number" and id ~= 0 and IsPlayerCombatName(name) then
		Features._playerUnitId = id
	end
end

local function IsPlayerUnitId(id)
	return type(id) == "number" and id ~= 0 and id == Features._playerUnitId
end

-- Empty name is a nameless floor fragment. The player and Ukaezai are not.
local function BookFragmentCounts(name)
	if IsPlayerCombatName(name) or IsUkaezaiName(name) then return false end
	local n = NormKillName(name)
	if n == "" then return true end
	return IsBookUnitName(name)
end

local KILL_RESULT_CONSTS = {
	"ACTION_RESULT_DAMAGE", "ACTION_RESULT_CRITICAL_DAMAGE",
	"ACTION_RESULT_DOT_TICK", "ACTION_RESULT_DOT_TICK_CRITICAL",
	"ACTION_RESULT_HEAL", "ACTION_RESULT_CRITICAL_HEAL", "ACTION_RESULT_HOT_TICK",
	"ACTION_RESULT_EFFECT_GAINED", "ACTION_RESULT_EFFECT_FADED",
	"ACTION_RESULT_POWER_ENERGIZE", "ACTION_RESULT_POWER_DRAIN",
	"ACTION_RESULT_DIED", "ACTION_RESULT_DIED_XP",
	"ACTION_RESULT_KILLING_BLOW", "ACTION_RESULT_TARGET_DEAD",
	"ACTION_RESULT_MISS", "ACTION_RESULT_DODGED", "ACTION_RESULT_BLOCKED",
	"ACTION_RESULT_BLOCKED_DAMAGE", "ACTION_RESULT_RESIST", "ACTION_RESULT_IMMUNE",
	"ACTION_RESULT_ABSORBED", "ACTION_RESULT_DAMAGE_SHIELDED",
	"ACTION_RESULT_INTERRUPT", "ACTION_RESULT_STUNNED", "ACTION_RESULT_KNOCKBACK",
	"ACTION_RESULT_FALL_DAMAGE", "ACTION_RESULT_BEGIN", "ACTION_RESULT_COMPLETE",
	"ACTION_RESULT_REFLECTED", "ACTION_RESULT_PARRIED", "ACTION_RESULT_WRECKING_DAMAGE",
	"ACTION_RESULT_PRECISE_DAMAGE",
}

local function BookResultLabel(result)
	for i = 1, #KILL_RESULT_CONSTS do
		local constName = KILL_RESULT_CONSTS[i]
		local value = _G[constName]
		if value ~= nil and result == value then
			local short = constName:gsub("^ACTION_RESULT_", "")
			return tostring(result) .. " " .. short
		end
	end
	return tostring(result)
end

-- Defined here on purpose. FinishSavageBook runs before the later kill
-- helpers, and a local function is not visible above its own line.
local function MarkCurrentKill(goal)
	-- One death. A count above 1 is the only multi-kill. Savage Book is one
	-- book from the set on the floor, not every book.
	if goal.count and tonumber(goal.count) and tonumber(goal.count) > 1 then
		goal.kill_count = (tonumber(goal.kill_count) or 0) + 1
		if goal.kill_count >= tonumber(goal.count) then
			goal.kill_done = true
		end
	else
		goal.kill_done = true
	end
end

function Features:FinishUkaezai(why, unitName, sig)
	if not self:KillStepReady() then return end
	local _, goal = CurrentUkaezaiGoal()
	if not goal or goal.kill_done then return end
	if not self:ClaimKillSignal(sig or why) then return end
	MarkCurrentKill(goal)
	self._ukaezaiDeathHit = true
	self._ukaezaiSignal = why or self._ukaezaiSignal
	if why and why ~= "" and (not self._ukaezaiResult or self._ukaezaiResult == "" or self._ukaezaiResult == "alive") then
		self._ukaezaiResult = why
	end
	if unitName and unitName ~= "" and not IsPlayerCombatName(unitName) then
		self._ukaezaiTgt = unitName
	end
	self:NoteUkaezaiKill()
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
	self:ArmCurrentKillStep()
end

local function UnitTagId(tag)
	local fn = _G.GetUnitId
	if type(fn) ~= "function" then return nil end
	local ok, id = pcall(fn, tag)
	id = ok and tonumber(id) or nil
	if id and id ~= 0 then return id end
	return nil
end

local function UnitHealthPct(tag)
	local powerFn = _G.GetUnitPower
	if type(powerFn) ~= "function" or not _G.POWERTYPE_HEALTH then return nil end
	local hp, mx = powerFn(tag, _G.POWERTYPE_HEALTH)
	if type(hp) ~= "number" or type(mx) ~= "number" or mx <= 0 then return nil end
	if hp < 0 then hp = 0 end
	return math.floor((hp / mx) * 100 + 0.5)
end

function Features:MarkUkaezaiEngaged()
	if self._ukaSawCombat then return end
	self._ukaSawCombat = true
	self._ukaAbsorbBase = self._heartHintCur or 0
	self._ukaHeartAtEngage = self:UkaezaiHeartPrompt()
end

function Features:UkaezaiHeartPrompt()
	local getInteract = _G.GetGameCameraInteractableActionInfo
	if type(getInteract) ~= "function" then return false end
	local action, name, _blocked, _owned, extra = getInteract()
	local blob = NormKillName(tostring(action or "") .. " " .. tostring(name or "") .. " " .. tostring(extra or ""))
	if blob:find("anumaril", 1, true) or blob:find("heart of", 1, true) then
		return true, name
	end
	return false
end

function Features:NoteUkaezaiCombat(result, sourceName, targetName, sourceUnitId, targetUnitId, abilityName)
	local _, goal = CurrentUkaezaiGoal()
	if not goal or goal.kill_done then return end
	local named = IsUkaezaiName(targetName) or IsUkaezaiName(sourceName) or IsUkaezaiName(abilityName)
	local idHit = IsUkaezaiUnitId(targetUnitId) or IsUkaezaiUnitId(sourceUnitId)
	if not named and not idHit then return end
	self:RememberUkaezaiUnit(targetName, targetUnitId)
	self:RememberUkaezaiUnit(sourceName, sourceUnitId)
	self:MarkUkaezaiEngaged()
	local id = targetUnitId
	if type(id) ~= "number" or id == 0 then id = sourceUnitId end
	local label = BookResultLabel(result)
	local sig = "uka|" .. tostring(result) .. "|" .. tostring(sourceName) .. "|"
		.. tostring(targetName) .. "|" .. tostring(id) .. "|" .. tostring(abilityName)
	if sig ~= self._ukaezaiSig then
		self._ukaezaiSig = sig
		self._ukaezaiResult = label
		self._ukaezaiSignal = label
		self._ukaezaiSrc = sourceName or ""
		self._ukaezaiTgt = targetName or ""
		self._ukaezaiId = id or 0
		self._ukaezaiAbility = abilityName or ""
		self._ukaezaiTag = ""
		self:NoteUkaezaiKill()
	end
	local deathResult = result == _G.ACTION_RESULT_DIED
		or result == _G.ACTION_RESULT_DIED_XP
		or result == _G.ACTION_RESULT_KILLING_BLOW
		or (_G.ACTION_RESULT_TARGET_DEAD and result == _G.ACTION_RESULT_TARGET_DEAD)
	if deathResult and (named or idHit) and self:KillStepReady() then
		local shown = IsUkaezaiName(targetName) and targetName or sourceName or targetName
		self._ukaezaiResult = label
		self:FinishUkaezai("death-" .. label, shown,
			"uka-death|" .. tostring(result) .. "|" .. tostring(id))
		return
	end
	-- She does not die. A fragment-like effect on her id after her health
	-- has already fallen is the breakup.
	local gained = result == 2240 or (_G.ACTION_RESULT_EFFECT_GAINED and result == _G.ACTION_RESULT_EFFECT_GAINED)
	local fadedHer = result == 2250 or (_G.ACTION_RESULT_EFFECT_FADED and result == _G.ACTION_RESULT_EFFECT_FADED)
	if (gained or fadedHer) and idHit and self._ukaHpLow and self:KillStepReady() then
		local ability = NormKillName(abilityName)
		if ability:find("fragment", 1, true) or ability:find("shatter", 1, true)
			or ability:find("splinter", 1, true) or ability:find("defeat", 1, true)
			or ability:find("beaten", 1, true) or ability:find("downed", 1, true) then
			self:RememberUkaezaiSplit(id)
			self:FinishUkaezai(gained and "effect-gained" or "effect-faded", abilityName or "",
				"uka-effect|" .. tostring(result) .. "|" .. tostring(id) .. "|" .. ability)
		end
	end
end

function Features:RememberUkaezaiSplit(id)
	self._ukaSplitIds = self._ukaSplitIds or {}
	if type(id) == "number" and id ~= 0 and not IsUkaezaiUnitId(id) then
		self._ukaSplitIds[id] = true
	end
	self._ukaSplitFrame = self._killFrame or 0
end

function Features:UkaezaiSplitBlocks(id)
	if type(id) ~= "number" or not self._ukaSplitIds or not self._ukaSplitIds[id] then
		return false
	end
	return (self._killFrame or 0) <= (self._ukaSplitFrame or 0) + 1
end

-- Blank unit seen while she is the step. Printed always. Completes only after
-- her health has fallen, and that id is consumed so the book step waits.
function Features:NoteUkaezaiBlankUnit(result, name, id, abilityName)
	local _, goal = CurrentUkaezaiGoal()
	if not goal or goal.kill_done then return end
	if type(id) ~= "number" or id == 0 then return end
	if name ~= nil and name ~= "" then return end
	if IsPlayerUnitId(id) or IsUkaezaiUnitId(id) or IsPlayerCombatName(name) then return end
	local gained = result == 2240 or (_G.ACTION_RESULT_EFFECT_GAINED and result == _G.ACTION_RESULT_EFFECT_GAINED)
	local faded = result == 2250 or (_G.ACTION_RESULT_EFFECT_FADED and result == _G.ACTION_RESULT_EFFECT_FADED)
	self._ukaBlankSeen = self._ukaBlankSeen or {}
	local first = not self._ukaBlankSeen[id]
	if first then self._ukaBlankSeen[id] = true end
	if first or gained or faded then
		local sig = "blank|" .. tostring(result) .. "|" .. tostring(id) .. "|" .. tostring(abilityName)
		if sig ~= self._ukaezaiSig then
			self._ukaezaiSig = sig
			self._ukaezaiResult = "blank " .. BookResultLabel(result)
			if faded then
				self._ukaezaiSignal = "blank-fade"
			elseif gained then
				self._ukaezaiSignal = "blank-gained"
			else
				self._ukaezaiSignal = "blank-unit"
			end
			self._ukaezaiSrc = ""
			self._ukaezaiTgt = ""
			self._ukaezaiId = id
			self._ukaezaiAbility = abilityName or ""
			self._ukaezaiTag = ""
			self:NoteUkaezaiKill()
		end
	end
	-- Blank units spawn during the fight (id 65206 at 58%). That is not the end.
end

-- Boss bar health, reticle on his unit id, or the heart prompt after the pull.
-- A fade of his buff is not a death. No boss bar is normal for this fight.
function Features:PollUkaezaiPresence()
	local _, goal = CurrentUkaezaiGoal()
	if not goal or goal.kill_done then
		self._ukaAlive = nil
		return
	end
	if not self:KillStepReady() then return end
	local existsFn = _G.DoesUnitExist
	local deadFn = _G.IsUnitDead
	local nameFn = _G.GetUnitName
	if not existsFn or not nameFn then return end
	local playerDead = deadFn and deadFn("player")
	local sawBoss = false
	for n = 1, 6 do
		local tag = "boss" .. tostring(n)
		if existsFn(tag) then
			local name = nameFn(tag) or ""
			local id = UnitTagId(tag)
			if IsUkaezaiName(name) or IsUkaezaiUnitId(id) then
				sawBoss = true
				self._ukaBossSeen = true
				self._ukaAlive = true
				self._ukaAliveTag = tag
				if id then self:RememberUkaezaiUnit(name ~= "" and name or "Ukaezai", id) end
				local pct = UnitHealthPct(tag)
				self._ukaezaiTag = tag
				self._ukaezaiTgt = name ~= "" and name or (self._ukaezaiTgt or "Ukaezai")
				if id then self._ukaezaiId = id end
				if type(pct) == "number" then
					if pct >= 30 then
						self._ukaHpHigh = true
					elseif self._ukaHpHigh and pct <= 15 then
						self._ukaHpLow = true
					end
				end
				if type(pct) == "number" then
					self:PushUkaezaiHp(pct)
				end
				if pct ~= self._ukaBossPct then
					self._ukaBossPct = pct
					self._ukaezaiHp = pct and (tostring(pct) .. "%") or ""
					self._ukaezaiResult = "boss-hp"
					self._ukaezaiSignal = "boss-hp"
					self._ukaezaiSrc = ""
					self._ukaezaiAbility = ""
					self:NoteUkaezaiKill()
				end
				local dead = (pct == 0) or (deadFn and deadFn(tag) and pct ~= nil and pct <= 0)
				if dead and self._ukaHpHigh and not playerDead then
					self._ukaezaiResult = "boss-health-0"
					self:FinishUkaezai("boss-health-0", self._ukaezaiTgt, "boss-health-0|" .. tag)
					return
				end
			end
		end
	end
	if self._ukaBossSeen and not sawBoss then
		self._ukaGonePolls = (self._ukaGonePolls or 0) + 1
		if self._ukaGonePolls == 3 then
			local last = self._ukaBossPct
			self._ukaezaiResult = "boss-gone"
			self._ukaezaiSignal = "boss-gone"
			self._ukaezaiHp = last and (tostring(last) .. "%") or ""
			self._ukaezaiAbility = ""
			self:NoteUkaezaiKill()
			if not playerDead and type(last) == "number" and last <= 5 then
				self:FinishUkaezai("boss-gone-low", self._ukaezaiTgt or "Ukaezai",
					"boss-gone|" .. tostring(last))
				return
			end
		end
	else
		self._ukaGonePolls = nil
	end
	local tag = "reticleover"
	if existsFn(tag) then
		local name = nameFn(tag) or ""
		local id = UnitTagId(tag)
		if IsUkaezaiName(name) or IsUkaezaiUnitId(id) then
			if IsUkaezaiName(name) and id then
				self:RememberUkaezaiUnit(name, id)
			end
			local pct = UnitHealthPct(tag)
			self._ukaHadReticle = true
			self._ukaezaiTag = tag
			if id then
				self._ukaezaiId = id
				self._ukaIdByTag = self._ukaIdByTag or {}
				self._ukaIdByTag[tag] = id
			end
			if name ~= "" then self._ukaezaiTgt = name end
			if type(pct) == "number" then
				if pct >= 30 then
					self._ukaHpHigh = true
					self._ukaZeroPolls = nil
				elseif self._ukaHpHigh and pct <= 15 then
					self._ukaHpLow = true
				end
				self:PushUkaezaiHp(pct)
				if pct ~= self._ukaReticlePct then
					self._ukaReticlePct = pct
					self._ukaPctSince = (_G.GetFrameTimeSeconds and _G.GetFrameTimeSeconds()) or 0
					self._ukaStuckNoted = nil
					self._ukaezaiHp = tostring(pct) .. "%"
					self._ukaezaiResult = "hp"
					self._ukaezaiSignal = (pct <= 10) and "hp-low" or "hp"
					self._ukaezaiSrc = ""
					self._ukaezaiAbility = ""
					self:NoteUkaezaiKill()
				else
					local now = (_G.GetFrameTimeSeconds and _G.GetFrameTimeSeconds()) or 0
					if self._ukaStuckNoted ~= pct and self._ukaPctSince and now >= self._ukaPctSince + 1.5 then
						self._ukaStuckNoted = pct
						self._ukaezaiHp = tostring(pct) .. "%"
						self._ukaezaiResult = "hp-stuck"
						self._ukaezaiSignal = "hp-stuck"
						self._ukaezaiSrc = ""
						self._ukaezaiAbility = ""
						self:NoteUkaezaiKill()
					end
				end
				if self._ukaHpHigh and pct <= 5 and not playerDead then
					self._ukaZeroPolls = (self._ukaZeroPolls or 0) + 1
					if self._ukaZeroPolls >= 3 then
						self._ukaezaiResult = "hp-floor"
						self:FinishUkaezai("hp-floor", name ~= "" and name or "Ukaezai",
							"hp-floor|" .. tostring(pct))
						return
					end
				end
			end
		end
	end
	if self._ukaHadReticle and not existsFn(tag) and self._ukaHpLow and not playerDead then
		self._ukaHadReticle = nil
		self._ukaezaiResult = "unit-vanished"
		self._ukaezaiSignal = "unit-vanished"
		self:NoteUkaezaiKill()
		self:FinishUkaezai("unit-vanished", self._ukaezaiTgt or "Ukaezai",
			"unit-vanished|" .. tostring(self._ukaezaiId or ""))
		return
	end
	if self._ukaSawCombat then
		local up, iname = self:UkaezaiHeartPrompt()
		if up and not self._ukaHeartAtEngage then
			self._ukaezaiResult = "heart-interact"
			self:FinishUkaezai("heart-interact", iname or "Heart of Anumaril", "heart-interact")
		end
	end
end

function Features:FinishSavageBook(resultLabel, unitName, sig)
	if not self:KillStepReady() then return end
	local step, goal = CurrentSavageBookGoal()
	if not step or not goal or goal.kill_done then return end
	if not self:ClaimKillSignal(sig or tostring(resultLabel)) then return end
	if self._savageBookStep ~= step.num then
		self._savageBookStep = step.num
		self._savageBookIds = {}
	end
	MarkCurrentKill(goal)
	self._savageBookDeathHit = true
	self._savageBookSignal = tostring(resultLabel)
	self._savageBookLastResult = BookResultLabel(resultLabel)
	if unitName and unitName ~= "" and not IsPlayerCombatName(unitName) then
		self._savageBookTgt = unitName
	end
	self:NoteSavageBookKill()
	if CGV.TryToCompleteStep then
		CGV:TryToCompleteStep(true)
	end
	self:ArmCurrentKillStep()
end

-- Glowing fragments have no nameplate. The one under the reticle going from
-- alive to dead is that book disappearing. One fragment, current step only.
function Features:PollSavageBookFragment()
	local _, goal = CurrentSavageBookGoal()
	if not goal or goal.kill_done then
		self._bookReticleAlive = nil
		return
	end
	local existsFn = _G.DoesUnitExist
	local deadFn = _G.IsUnitDead
	local nameFn = _G.GetUnitName
	local powerFn = _G.GetUnitPower
	local tag = "reticleover"
	if not existsFn or not existsFn(tag) then
		local now = (_G.GetFrameTimeSeconds and _G.GetFrameTimeSeconds()) or 0
		if self:KillStepReady() and self._bookReticleAlive and self._bookSwingOther
			and (now - (self._bookSwingAt or 0)) <= 1.25
			and (self._bookReticleName or "") == "" then
			local name = ""
			self._bookReticleAlive = false
			self._bookSwingOther = nil
			self._savageBookLastResult = "gone"
			self._savageBookSrc = ""
			self._savageBookTgt = name
			self._savageBookTag = tag
			self:FinishSavageBook("fragment-gone", "(no name)", "fragment-gone")
		end
		return
	end
	local name = nameFn and nameFn(tag) or ""
	if name ~= (self._bookReticleName or "") then
		self._bookReticleName = name
		self._bookReticleAlive = false
	end
	local hp = powerFn and powerFn(tag, _G.POWERTYPE_HEALTH) or nil
	local dead = deadFn and deadFn(tag)
	if not dead and (type(hp) ~= "number" or hp > 0) then
		-- Fractured Energy is the heart target, not a Savage Book.
		if IsFracturedEnergy(name) or IsUkaezaiName(name) or IsPlayerCombatName(name) then
			self._bookReticleAlive = false
			self._bookReticleName = name
			return
		end
		self._bookReticleAlive = true
		self._bookReticleName = name
		local shown = name ~= "" and name or ""
		local sig = "reticle|" .. shown
		if sig ~= self._savageBookLastSig and BookFragmentCounts(name) then
			self._savageBookLastSig = sig
			self._savageBookLastResult = "reticle"
			self._savageBookSrc = ""
			self._savageBookTgt = shown
			self._savageBookTag = tag
			self._savageBookAbility = ""
			self:NoteSavageBookKill()
		end
		return
	end
	if self:KillStepReady() and self._bookReticleAlive and dead and (name or "") == "" then
		if self:UkaezaiSplitBlocks(UnitTagId(tag)) then return end
		self._bookReticleAlive = false
		self:FinishSavageBook("fragment-dead", "(no name)", "fragment-reticle-dead")
	end
end

function Features:OnSavageBookEffect(changeType, effectName, unitTag, unitName, unitId)
	local _, goal = CurrentSavageBookGoal()
	if not goal or goal.kill_done then return end
	local faded = changeType == _G.EFFECT_RESULT_FADED or changeType == 2
	if unitTag == "player" and not faded then return end
	if not faded and unitTag ~= "reticleover" then return end
	local sig = "eff|" .. tostring(changeType) .. "|" .. tostring(unitTag) .. "|"
		.. tostring(unitName) .. "|" .. tostring(effectName) .. "|" .. tostring(unitId)
	if sig ~= self._savageBookLastSig then
		self._savageBookLastSig = sig
		self._savageBookLastResult = faded and "EFFECT_FADED" or ("effect " .. tostring(changeType))
		self._savageBookSrc = ""
		self._savageBookTgt = unitName or ""
		self._savageBookTag = unitTag or ""
		self._savageBookId = unitId or 0
		self._savageBookAbility = effectName or ""
		self:NoteSavageBookKill()
	end
	if not faded then return end
	local bossTag = type(unitTag) == "string" and unitTag:sub(1, 4) == "boss"
	if unitTag == "player" or IsPlayerUnitId(unitId) or IsPlayerCombatName(unitName)
		or IsUkaezaiName(unitName) or IsUkaezaiName(effectName) or IsUkaezaiUnitId(unitId)
		or bossTag or IsFracturedEnergy(unitName) or IsFracturedEnergy(effectName) then
		if IsUkaezaiName(unitName) or IsUkaezaiName(effectName) or IsUkaezaiUnitId(unitId) or bossTag then
			self._savageBookSignal = "ignored-ukaezai"
			self:NoteSavageBookKill()
		end
		return
	end
	-- Blank-name fragment only, and only after this book step is already current.
	if self:KillStepReady() and (not unitName or unitName == "") then
		if self.UkaezaiSplitBlocks and self:UkaezaiSplitBlocks(unitId) then return end
		self:FinishSavageBook("fragment-fade", "(no name)",
			"fragment-fade|" .. tostring(unitId))
	end
end

local function IsKillDeathResult(result)
	if not result then return false end
	if result == _G.ACTION_RESULT_DIED then return true end
	if result == _G.ACTION_RESULT_DIED_XP then return true end
	if result == _G.ACTION_RESULT_KILLING_BLOW then return true end
	if _G.ACTION_RESULT_TARGET_DEAD and result == _G.ACTION_RESULT_TARGET_DEAD then
		return true
	end
	return false
end

local function RememberBookUnit(self, name, unitId)
	if not IsBookUnitName(name) then return false end
	if type(unitId) == "number" and unitId ~= 0 then
		self._savageBookIds = self._savageBookIds or {}
		self._savageBookIds[unitId] = true
	end
	return true
end

-- One matching kill goal on CurrentStep only. One Savage Book death finishes
-- only that step. The other books in the set stay up for the later steps.
function Features:OnCombatKillEvent(result, sourceName, targetName, sourceUnitId, targetUnitId, abilityName)
	RememberPlayerUnit(sourceName, sourceUnitId)
	RememberPlayerUnit(targetName, targetUnitId)
	self:RememberUkaezaiUnit(sourceName, sourceUnitId)
	self:RememberUkaezaiUnit(targetName, targetUnitId)
	self:ArmCurrentKillStep()
	local death = IsKillDeathResult(result)
	local eventIsUka = IsUkaezaiName(targetName) or IsUkaezaiName(sourceName)
		or IsUkaezaiName(abilityName) or IsUkaezaiUnitId(targetUnitId)
		or IsUkaezaiUnitId(sourceUnitId)
	local namedBook = RememberBookUnit(self, targetName, targetUnitId)
		or RememberBookUnit(self, sourceName, sourceUnitId)
	local _, bookGoal = CurrentSavageBookGoal()
	-- 2250 is EFFECT_FADED. His own buffs use his name and a blank target.
	-- Print source and target separately. Never treat that as a book.
	if bookGoal and not bookGoal.kill_done then
		local id = targetUnitId
		if type(id) ~= "number" or id == 0 then id = sourceUnitId end
		local sig = tostring(result) .. "|" .. tostring(sourceName) .. "|"
			.. tostring(targetName) .. "|" .. tostring(id) .. "|" .. tostring(abilityName)
		if sig ~= self._savageBookLastSig then
			self._savageBookLastSig = sig
			self._savageBookLastResult = BookResultLabel(result)
			self._savageBookSrc = sourceName or ""
			self._savageBookTgt = targetName or ""
			self._savageBookTag = ""
			self._savageBookId = id or 0
			self._savageBookAbility = abilityName or ""
			self:NoteSavageBookKill()
		end
		local faded = _G.ACTION_RESULT_EFFECT_FADED and result == _G.ACTION_RESULT_EFFECT_FADED
		-- Burning Light fading on the player (target id 38156) is not a book.
		local playerTarget = IsPlayerUnitId(targetUnitId) or IsPlayerCombatName(targetName)
		local function considerFragment(name, id)
			if not self:KillStepReady() then return false end
			if self.UkaezaiSplitBlocks and self:UkaezaiSplitBlocks(id) then return false end
			if type(id) ~= "number" or id == 0 then return false end
			if IsPlayerUnitId(id) or IsPlayerCombatName(name) then return false end
			if IsUkaezaiName(name) or IsUkaezaiUnitId(id) or IsFracturedEnergy(name) then
				return false
			end
			-- Only a blank-named fragment. Ukaezai and named units are not one.
			if name ~= nil and name ~= "" then return false end
			return true
		end
		-- Blank-name unit 56805 was the fragment beside the reticle.
		-- Finish only when that unit dies or its own effect fades,
		-- after this book step is already the current step.
		local fragment = false
		if (faded or death) and eventIsUka then
			self._savageBookSignal = "ignored-ukaezai"
			self:NoteSavageBookKill()
		elseif faded and not playerTarget then
			fragment = considerFragment(targetName, targetUnitId)
		elseif death then
			fragment = considerFragment(targetName, targetUnitId)
				or considerFragment(sourceName, sourceUnitId)
		end
		if fragment then
			local shownId = targetUnitId
			if type(shownId) ~= "number" or shownId == 0 then shownId = sourceUnitId end
			self:FinishSavageBook("fragment-fade", "unit " .. tostring(shownId),
				"fragment|" .. tostring(result) .. "|" .. tostring(shownId))
			return
		end
	end
	self:NoteUkaezaiCombat(result, sourceName, targetName, sourceUnitId, targetUnitId, abilityName)
	self:NoteUkaezaiBlankUnit(result, targetName, targetUnitId, abilityName)
	self:NoteUkaezaiBlankUnit(result, sourceName, sourceUnitId, abilityName)
	local _, ukaGoal = CurrentUkaezaiGoal()
	if ukaGoal and ukaGoal.kill_done then return end
	if not death and not namedBook then return end

	local name = targetName or ""
	if (name == "" or IsPlayerCombatName(name)) and sourceName and not IsPlayerCombatName(sourceName) then
		name = sourceName
	end

	local step = CGV.CurrentStep
	local knownBook = false
	local ids = self._savageBookIds
	if ids then
		if type(targetUnitId) == "number" and ids[targetUnitId] then knownBook = true end
		if type(sourceUnitId) == "number" and ids[sourceUnitId] then knownBook = true end
	end

	local hit = false
	local bookGoal = nil
	if step and step.goals then
		for i = 1, #step.goals do
			local g = step.goals[i]
			if IsSavageBookGoal(g) then
				bookGoal = g
			end
			if self:KillStepReady() and not eventIsUka
				and death and g and g.action == "kill" and not g.kill_done and not g.force_nocomplete
				and name ~= ""
				and not IsSavageBookGoal(g)
				and (KillGoalMatchesTarget(g, name)
					or (sourceName and sourceName ~= "" and sourceName ~= name
						and KillGoalMatchesTarget(g, sourceName))) then
				hit = true
				MarkCurrentKill(g)
				break
			end
		end
		-- A named Savage Book death can finish this step. Ukaezai's unit,
		-- and a fragment id remembered before this step, cannot.
		if self:KillStepReady() and not eventIsUka
			and death and not hit and bookGoal and not bookGoal.kill_done
			and namedBook then
			hit = true
			self._savageBookSignal = "death-named-book"
			MarkCurrentKill(bookGoal)
		end
	end

	if bookGoal then
		if self._savageBookStep ~= step.num then
			self._savageBookStep = step.num
			self._savageBookDeathHit = false
			self._savageBookLastDeath = nil
			self._savageBookLastResult = nil
			self._savageBookIds = {}
			if namedBook then
				RememberBookUnit(self, targetName, targetUnitId)
				RememberBookUnit(self, sourceName, sourceUnitId)
			end
		end
		if namedBook or knownBook or hit or death then
			self._savageBookLastResult = BookResultLabel(result)
			if name ~= "" and not IsPlayerCombatName(name) then
				self._savageBookTgt = name
			end
		end
		if hit then
			self._savageBookDeathHit = true
		end
		self:NoteSavageBookKill()
	end

	if hit and CGV.TryToCompleteStep then
		local finished = false
		if step and step.goals then
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and g.action == "kill" and g.kill_done then
					finished = true
					break
				end
			end
		end
		if finished then
			CGV:TryToCompleteStep(true)
			self:ArmCurrentKillStep()
		end
	end
end

-----------------------------------------
-- TICK / EVENTS / SLASH
-----------------------------------------

function Features:OnViewerUpdate()
	self:CheckStuckStep()
	self:UpdateNoteBadge()
	self:PollHideState()
	self._killFrame = (self._killFrame or 0) + 1
	if self.ArmCurrentKillStep then
		self:ArmCurrentKillStep()
	end
	if self.NoteSavageBookKill then
		self:NoteSavageBookKill()
	end
	if self.PollSavageBookFragment then
		self:PollSavageBookFragment()
	end
	if self.NoteUkaezaiKill then
		self:NoteUkaezaiKill()
	end
	if self.PollUkaezaiPresence then
		self:PollUkaezaiPresence()
	end
	-- Learn Skill: poll purchase state (skills UI may not fire every event promptly).
	local step = CGV.CurrentStep
	if step and step.goals then
		for i = 1, #step.goals do
			local g = step.goals[i]
			if g and self:IsLearnSkillGoal(g) and not g.learn_done
				and self:IsLearnSkillFinished(g) then
				if CGV.TryToCompleteStep then
					CGV:TryToCompleteStep(true)
				end
				break
			end
		end
	end
end

local function registerSlash()
	local slash = _G.SLASH_COMMANDS
	local prev = slash["/cgpos"]
	slash["/cgpos"] = function(args)
		args = (args or ""):match("^%s*(.-)%s*$") or ""
		local cmd = args:lower()
		if cmd == "history" then
			Features:PrintCgposHistory()
			return
		end
		if cmd == "template" or cmd == "step" then
			Features:CopyStepTemplate()
			return
		end
		if cmd == "pack" or cmd == "mapdata" then
			Features:CopyMapDataPack()
			return
		end
		if cmd == "poi" or cmd == "wayshrines" or cmd == "doors" then
			Features:ListZoneWayshrinesAndDoors()
			return
		end
		-- Run original, then record.
		if prev then prev(args) end
		local kind = (cmd == "gps") and "gps" or "pos"
		local dump = Features:FormatCgposDump(kind)
		Features:RecordCgpos(dump)
	end
end

tinsert(CGV.startups, function()
	registerSlash()

	-- Hook FocusStep to reset stuck timer + step history ring.
	if CGV.FocusStep then
		local orig = CGV.FocusStep
		CGV.FocusStep = function(self, num, quiet)
			local r1, r2, r3 = orig(self, num, quiet)
			Features:NotifyStepFocused()
			local g = CGV.CurrentGuide
			local s = CGV.CurrentStep
			if g and s then
				Features:PushStepHistory(g.title, s.num)
			end
			return r1, r2, r3
		end
	end

	-- Quiet skip-ahead chat through reload / login catch-up.
	Features:BeginSkipAheadQuiet(12)

	-- Undo point before skip / mark done; feed skip-ahead burst counter.
	-- Creator Mode: log each auto-skip jump with from → to + reason.
	if CGV.SkipStep then
		local origSkip = CGV.SkipStep
		CGV.SkipStep = function(self, fast, quiet, ...)
			Features:RecordUndoPoint()
			local fromStep = Features._pendingSkipFrom or CGV.CurrentStepNum
			local reason = Features._pendingSkipReason
			Features._pendingSkipFrom = nil
			Features._pendingSkipReason = nil
			-- Auto / catch-up skips (fast) feed the skip-ahead summary.
			if fast and SkipAheadEnabled() then
				Features:NoteSkipAhead(fromStep)
			end
			local r1, r2, r3 = origSkip(self, fast, quiet, ...)
			if fast then
				Features:LogSkipAheadJump(fromStep, CGV.CurrentStepNum,
					reason or (quiet and "catch-up" or "fast skip"))
			end
			return r1, r2, r3
		end
	end

	-- When auto-skip burst ends, print skip-ahead summary (if enabled).
	if CGV.TryToCompleteStep then
		local origTry = CGV.TryToCompleteStep
		CGV.TryToCompleteStep = function(self, force)
			local r1, r2, r3 = origTry(self, force)
			if not self.fastforward then
				Features:FlushSkipAheadSummary()
			end
			return r1, r2, r3
		end
	end

	-- Zone change → soft nudge.
	if CGV.Events and _G.EVENT_ZONE_CHANGED then
		CGV.Events:AddEvent(_G.EVENT_ZONE_CHANGED, function()
			Features:OnZoneChanged()
		end)
	end
	if CGV.Events and _G.EVENT_PLAYER_ACTIVATED then
		CGV.Events:AddEvent(_G.EVENT_PLAYER_ACTIVATED, function()
			-- Reload / zone load catch-up often advances 1 step — stay quiet briefly.
			Features:BeginSkipAheadQuiet(8)
			-- Walk-in / zoning portals: finish door-armed goals across the load.
			Features:FinishArmedDoorOnZone()
			Features:OnZoneChanged()
		end)
	end

	-- Kill steps. Each death result needs its own event name. Stacking
	-- REGISTER_FILTER_COMBAT_RESULT on one name kept only KILLING_BLOW, so
	-- the floor books' DIED events never arrived and last stayed empty.
	-- Player hits are separate so a Savage Book name still shows in debug
	-- if the death result is something else.
	do
		local EM = _G.EVENT_MANAGER
		local ev = _G.EVENT_COMBAT_EVENT
		if EM and ev then
			local function onCombat(_, result, _, abilityName, _, _, sourceName, _, targetName, _, _, _, _, _, sourceUnitId, targetUnitId)
				Features:OnCombatKillEvent(result, sourceName, targetName, sourceUnitId, targetUnitId, abilityName)
			end
			local results = {
				_G.ACTION_RESULT_DIED,
				_G.ACTION_RESULT_DIED_XP,
				_G.ACTION_RESULT_KILLING_BLOW,
				_G.ACTION_RESULT_TARGET_DEAD,
			}
			if _G.REGISTER_FILTER_COMBAT_RESULT then
				for i = 1, #results do
					local result = results[i]
					if result then
						local ns = "CGESO_KillResult" .. tostring(result)
						EM:RegisterForEvent(ns, ev, onCombat)
						EM:AddFilterForEvent(ns, ev, _G.REGISTER_FILTER_COMBAT_RESULT, result)
					end
				end
			end
			if _G.REGISTER_FILTER_SOURCE_COMBAT_UNIT_TYPE and _G.COMBAT_UNIT_TYPE_PLAYER then
				local ns = "CGESO_KillPlayerSource"
				EM:RegisterForEvent(ns, ev, onCombat)
				EM:AddFilterForEvent(ns, ev, _G.REGISTER_FILTER_SOURCE_COMBAT_UNIT_TYPE, _G.COMBAT_UNIT_TYPE_PLAYER)
			end
			-- Hits on a nameless fragment are not DIED. Hear damage too so the
			-- debug line can show that result, and so a followed health drop
			-- still belongs to the thing he just struck.
			local hits = {
				_G.ACTION_RESULT_DAMAGE,
				_G.ACTION_RESULT_CRITICAL_DAMAGE,
				_G.ACTION_RESULT_DOT_TICK,
				_G.ACTION_RESULT_DOT_TICK_CRITICAL,
				_G.ACTION_RESULT_EFFECT_FADED,
			}
			if _G.REGISTER_FILTER_COMBAT_RESULT then
				for i = 1, #hits do
					local result = hits[i]
					if result then
						local ns = "CGESO_KillHit" .. tostring(result)
						EM:RegisterForEvent(ns, ev, onCombat)
						EM:AddFilterForEvent(ns, ev, _G.REGISTER_FILTER_COMBAT_RESULT, result)
					end
				end
			end
			EM:RegisterForEvent("CGESO_UkaezaiAny", ev, function(_, result, _, abilityName, _, _, sourceName, _, targetName, _, _, _, _, _, sourceUnitId, targetUnitId)
				Features:NoteUkaezaiCombat(result, sourceName, targetName, sourceUnitId, targetUnitId, abilityName)
				Features:NoteUkaezaiBlankUnit(result, targetName, targetUnitId, abilityName)
				Features:NoteUkaezaiBlankUnit(result, sourceName, sourceUnitId, abilityName)
			end)
			if _G.EVENT_UNIT_DEATH_STATE_CHANGED then
				EM:RegisterForEvent("CGESO_UkaezaiUnitDead", _G.EVENT_UNIT_DEATH_STATE_CHANGED, function(_, unitTag, isDead)
					if not unitTag then return end
					local name = _G.GetUnitName and _G.GetUnitName(unitTag) or ""
					local id = UnitTagId(unitTag)
					if not IsUkaezaiName(name) and not IsUkaezaiUnitId(id) then return end
					if IsUkaezaiName(name) and id then
						Features:RememberUkaezaiUnit(name, id)
					end
					Features._ukaezaiTag = unitTag
					Features._ukaezaiTgt = name
					if id then Features._ukaezaiId = id end
					Features._ukaezaiResult = isDead and "UNIT_DEAD" or "UNIT_ALIVE"
					Features._ukaezaiSignal = Features._ukaezaiResult
					Features._ukaezaiSrc = ""
					Features._ukaezaiAbility = ""
					Features:NoteUkaezaiKill()
					if isDead and Features._ukaHpLow then
						Features:FinishUkaezai("unit-downed", name ~= "" and name or "Ukaezai",
							"unit-downed|" .. tostring(id or unitTag))
					end
				end)
				local function onUkaezaiUnit(kind, unitTag)
					if not unitTag then return end
					local name = _G.GetUnitName and _G.GetUnitName(unitTag) or ""
					local id = UnitTagId(unitTag)
					if not id and Features._ukaIdByTag then id = Features._ukaIdByTag[unitTag] end
					local hers = IsUkaezaiName(name) or IsUkaezaiUnitId(id)
					local blank = name == nil or name == ""
					if not hers and not blank then return end
					local _, goal = CurrentUkaezaiGoal()
					if not goal or goal.kill_done then return end
					Features._ukaezaiResult = kind
					Features._ukaezaiSignal = kind
					Features._ukaezaiTgt = name or ""
					Features._ukaezaiId = id or 0
					Features._ukaezaiTag = unitTag
					Features._ukaezaiAbility = ""
					Features._ukaezaiSrc = ""
					Features:NoteUkaezaiKill()
					if kind == "unit-destroyed" and hers and Features._ukaHpLow then
						Features:FinishUkaezai("unit-destroyed", name ~= "" and name or "Ukaezai",
							"destroyed|" .. tostring(id or unitTag))
					end
					-- A blank unit created mid-fight is an add, not the end.
				end
				if _G.EVENT_UNIT_CREATED then
					EM:RegisterForEvent("CGESO_UkaezaiUnitCreated", _G.EVENT_UNIT_CREATED, function(_, unitTag)
						onUkaezaiUnit("unit-created", unitTag)
					end)
				end
				if _G.EVENT_UNIT_DESTROYED then
					EM:RegisterForEvent("CGESO_UkaezaiUnitDestroyed", _G.EVENT_UNIT_DESTROYED, function(_, unitTag)
						onUkaezaiUnit("unit-destroyed", unitTag)
					end)
				end
				EM:RegisterForEvent("CGESO_BookUnitDead", _G.EVENT_UNIT_DEATH_STATE_CHANGED, function(_, unitTag, isDead)
					if unitTag ~= "reticleover" then return end
					local name = _G.GetUnitName and _G.GetUnitName("reticleover") or ""
					if IsPlayerCombatName(name) or IsUkaezaiName(name) then return end
					if not isDead then
						if name == "" then
							Features._bookReticleAlive = true
							Features._bookReticleName = name
						end
						return
					end
					if not Features:KillStepReady() then return end
					if Features:UkaezaiSplitBlocks(UnitTagId("reticleover")) then return end
					if name ~= "" or IsUkaezaiName(name) then return end
					if not Features._bookReticleAlive then return end
					Features._bookReticleAlive = false
					Features:FinishSavageBook("fragment-dead", "(no name)", "unit-dead-blank")
				end)
			end
			if _G.EVENT_RETICLE_TARGET_CHANGED then
				EM:RegisterForEvent("CGESO_BookReticle", _G.EVENT_RETICLE_TARGET_CHANGED, function()
					local _, goal = CurrentSavageBookGoal()
					if not goal or goal.kill_done then return end
					local name = _G.GetUnitName and _G.GetUnitName("reticleover") or ""
					local exists = _G.DoesUnitExist and _G.DoesUnitExist("reticleover")
					if not exists and name == "" then return end
					local shown = name ~= "" and name or ""
					if IsPlayerCombatName(shown) or IsUkaezaiName(shown) then return end
					local sig = "reticle|" .. shown
					if sig == Features._savageBookLastSig then return end
					Features._savageBookLastSig = sig
					Features._savageBookLastResult = "reticle"
					Features._savageBookSrc = ""
					Features._savageBookTgt = shown
					Features._savageBookTag = "reticleover"
					Features._savageBookAbility = ""
					Features:NoteSavageBookKill()
				end)
			end
			if _G.EVENT_BOSSES_CHANGED then
				EM:RegisterForEvent("CGESO_UkaezaiBosses", _G.EVENT_BOSSES_CHANGED, function()
					if Features.PollUkaezaiPresence then
						Features:PollUkaezaiPresence()
					end
				end)
			end
			if _G.EVENT_EFFECT_CHANGED then
				EM:RegisterForEvent("CGESO_BookEffect", _G.EVENT_EFFECT_CHANGED, function(_, changeType, _, effectName, unitTag, _, _, _, _, _, _, _, _, unitName, unitId)
					Features:OnSavageBookEffect(changeType, effectName, unitTag, unitName, unitId)
				end)
			end
			if _G.EVENT_POWER_UPDATE and _G.REGISTER_FILTER_UNIT_TAG and _G.POWERTYPE_HEALTH then
				EM:RegisterForEvent("CGESO_BookHealth", _G.EVENT_POWER_UPDATE, function(_, unitTag, _, powerType, value, maxv)
					Features:OnSavageBookHealth(unitTag, powerType, value, maxv)
				end)
				local filterPower = _G.REGISTER_FILTER_POWER_TYPE
				if filterPower then
					EM:AddFilterForEvent("CGESO_BookHealth", _G.EVENT_POWER_UPDATE,
						_G.REGISTER_FILTER_UNIT_TAG, "reticleover",
						filterPower, _G.POWERTYPE_HEALTH)
				else
					EM:AddFilterForEvent("CGESO_BookHealth", _G.EVENT_POWER_UPDATE,
						_G.REGISTER_FILTER_UNIT_TAG, "reticleover")
				end
			end
		end
	end

function Features:OnSavageBookHealth(unitTag, powerType, value, maxv)
	if unitTag ~= "reticleover" then return end
	if _G.POWERTYPE_HEALTH and powerType and powerType ~= _G.POWERTYPE_HEALTH then return end
	local _, goal = CurrentSavageBookGoal()
	if not goal or goal.kill_done then return end
	local name = _G.GetUnitName and _G.GetUnitName("reticleover") or ""
	if IsUkaezaiName(name) or IsPlayerCombatName(name) or IsFracturedEnergy(name) then
		self._bookReticleAlive = false
		return
	end
	if name ~= "" then return end
	if type(value) == "number" and value > 0 then
		self._bookReticleAlive = true
		self._bookReticleName = ""
		return
	end
	local deadNow = _G.IsUnitDead and _G.IsUnitDead("reticleover")
	if deadNow == false and not (type(value) == "number" and value <= 0) then return end
	if self:KillStepReady() and self._bookReticleAlive and type(maxv) == "number" and maxv > 0 then
		if self:UkaezaiSplitBlocks(UnitTagId("reticleover")) then return end
		self._bookReticleAlive = false
		self:FinishSavageBook("fragment-dead", "(no name)", "fragment-health0")
	end
end

	-- Boss essence aura: surrounds the player after Collect. Not a bag item.
	if CGV.Events and _G.EVENT_EFFECT_CHANGED then
		CGV.Events:AddEvent(_G.EVENT_EFFECT_CHANGED, function(_, _ev, changeType, effectSlot,
			effectName, unitTag, beginTime, endTime, stackCount, iconName, buffType, effectType,
			abilityType, statusEffectType, unitName, unitId, abilityId)
			if Features.OnBossEssenceEffectChanged then
				Features:OnBossEssenceEffectChanged(changeType, effectSlot, effectName, unitTag,
					beginTime, endTime, stackCount, iconName, buffType, effectType, abilityType,
					statusEffectType, unitName, unitId, abilityId)
			end
		end)
	end

	-- Place-named Open (Eagle's Strand): finish on CLIENT_INTERACT, not look.
	-- Boss essence orb Collect also finishes here when name matches.
	if CGV.Events and _G.EVENT_CLIENT_INTERACT_RESULT then
		CGV.Events:AddEvent(_G.EVENT_CLIENT_INTERACT_RESULT, function(_, _ev, result, targetName)
			Features:OnArmedDoorInteract(result, targetName)
			if Features.OnHeartUseCountInteract then
				Features:OnHeartUseCountInteract(result, targetName)
			end
			if Features.OnBossEssenceInteract then
				Features:OnBossEssenceInteract(result, targetName)
			end
		end)
	end

	-- Talk: finish on CHATTER_END with that NPC (not mismatched |q alone).
	-- Ancient Ruins Examine (Wood Elf Worker): same chatter events force-complete
	-- that one step only — journal Search the Ancient Ruins stays live.
	if CGV.Events and _G.EVENT_CHATTER_BEGIN then
		CGV.Events:AddEvent(_G.EVENT_CHATTER_BEGIN, function()
			Features:OnAncientRuinsExamineChatterBegin()
			Features:OnTalkChatterBegin()
		end)
	end
	if CGV.Events and _G.EVENT_CHATTER_END then
		CGV.Events:AddEvent(_G.EVENT_CHATTER_END, function()
			Features:OnHideEventEnd()
			Features:OnAncientRuinsExamineChatterEnd()
			Features:OnTalkChatterEnd()
		end)
	end

	-- Take / loot stand-up: release interact-held Talk suppress into grace.
	-- Named Search: LOOT_CLOSED may finish ONLY if already armed for THIS step
	-- before loot (Search press). Never arm here — that double-advanced N+1
	-- when bodies are close and loot followed the first Search.
	if CGV.Events and _G.EVENT_LOOT_CLOSED then
		CGV.Events:AddEvent(_G.EVENT_LOOT_CLOSED, function()
			local search = Features.searchArmedGoal
			if search and search._search_armed and not search.interact_assist_done
				and Features:IsNamedSearchGoal(search)
				and not Features:IsSearchFinishLocked() then
				FinishNamedSearchGoal(Features, search)
			end
			if not Features.talkSuppressHoldInteract then return end
			Features.talkSuppressHoldInteract = false
			local now = _G.GetFrameTimeSeconds and _G.GetFrameTimeSeconds() or 0
			local grace = now + 1.25
			if (tonumber(Features.talkSuppressUntil) or 0) < grace then
				Features.talkSuppressUntil = grace
			end
		end)
	end

	-- Named Collect: bag loot (non-quest) by item name.
	-- ZoS: receivedBy, itemName/link, quantity, sound, lootType, isSelf, …
	-- Boss essence: same event may deliver the orb loot name.
	if CGV.Events and _G.EVENT_LOOT_RECEIVED then
		CGV.Events:AddEvent(_G.EVENT_LOOT_RECEIVED, function(_, _ev,
			_receivedBy, itemName, quantity, _sound, _lootType, receivedBySelf)
			Features:OnNamedCollectLootReceived(receivedBySelf, itemName, quantity)
			if Features.OnBossEssenceLootReceived then
				Features:OnBossEssenceLootReceived(receivedBySelf, itemName, quantity)
			end
		end)
	end

	-- Named Collect: quest items (Red Crystal) land via QUEST_TOOL_UPDATED.
	-- ZoS: journalIndex, questName, countDelta, icon, questItemId, name
	-- Boss essence: re-eval held tools when the quest tool bag updates.
	if CGV.Events and _G.EVENT_QUEST_TOOL_UPDATED then
		CGV.Events:AddEvent(_G.EVENT_QUEST_TOOL_UPDATED, function(_, _ev,
			journalIndex, questName, countDelta, icon, questItemId, questItemName)
			Features:OnNamedCollectQuestToolUpdated(journalIndex, questName, countDelta,
				icon, questItemId, questItemName)
			if Features.OnBossEssenceQuestToolUpdated then
				Features:OnBossEssenceQuestToolUpdated(journalIndex, questName, countDelta,
					icon, questItemId, questItemName)
			end
		end)
	end

	-- Named Collect: inventory slot updates (debug + BAG_VIRTUAL / backpack fallback).
	if CGV.Events and _G.EVENT_INVENTORY_SINGLE_SLOT_UPDATE then
		CGV.Events:AddEvent(_G.EVENT_INVENTORY_SINGLE_SLOT_UPDATE, function(_, _ev,
			bagId, slotId, isNewItem, itemSound, reason, stackChange)
			Features:OnNamedCollectInventorySlot(bagId, slotId, isNewItem, itemSound,
				reason, stackChange)
			if Features.OnBossEssenceInventorySlot then
				Features:OnBossEssenceInventorySlot(bagId, slotId, isNewItem, stackChange)
			end
			if Features.CurrentStepHasBossEssenceCollect
				and Features:CurrentStepHasBossEssenceCollect()
				and Features.SyncBossEssenceFromHeld then
				Features:SyncBossEssenceFromHeld()
			end
		end)
	end

	-- Named Collect debug: quest advanced / condition counter while step is current.
	-- Boss essence: journal advance (Seal) after pickup → re-check complete.
	if CGV.Events and _G.EVENT_QUEST_ADVANCED then
		CGV.Events:AddEvent(_G.EVENT_QUEST_ADVANCED, function(_, _ev, journalIndex)
			Features:OnNamedCollectQuestDebug("EVENT_QUEST_ADVANCED",
				("journalIndex=%s"):format(tostring(journalIndex)))
			if Features.CurrentStepHasBossEssenceCollect
				and Features:CurrentStepHasBossEssenceCollect() then
				BossEssenceDebug(("EVENT_QUEST_ADVANCED journalIndex=%s"):format(
					tostring(journalIndex)), true)
				if Features.SyncBossEssenceFromHeld then
					Features:SyncBossEssenceFromHeld()
				end
				if CGV.TryToCompleteStep then
					CGV:TryToCompleteStep(true)
				end
			end
		end)
	end

	-- Hide: INTERACT_BUSY only while actually in a hideyhole (not Examine at range).
	if CGV.Events and _G.EVENT_INTERACT_BUSY then
		CGV.Events:AddEvent(_G.EVENT_INTERACT_BUSY, function()
			Features:OnHideInteractBusy()
		end)
	end

	-- Learn Skill: finish when the ability is actually purchased (not shared |q).
	if CGV.Events and _G.EVENT_SKILL_POINTS_CHANGED then
		CGV.Events:AddEvent(_G.EVENT_SKILL_POINTS_CHANGED, function()
			Features:OnSkillLearnEvent()
		end)
	end
	if CGV.Events and _G.EVENT_ABILITY_PROGRESSION_RESULT then
		CGV.Events:AddEvent(_G.EVENT_ABILITY_PROGRESSION_RESULT, function()
			Features:OnSkillLearnEvent()
		end)
	end
	-- Hide: matching journal after a real hide arm.
	-- Events:AddEvent calls hand(Events, event, ...zoArgs). ZoS order:
	-- journalIndex, questName, conditionText, conditionType, curr, new, max,
	-- isFail, stepOverride, isPushed, isComplete, isConditionComplete, isStepHidden.
	if CGV.Events and _G.EVENT_QUEST_CONDITION_COUNTER_CHANGED then
		CGV.Events:AddEvent(_G.EVENT_QUEST_CONDITION_COUNTER_CHANGED, function(_, _ev,
			journalIndex, questName, conditionText, _conditionType, _curr, newVal, maxValue,
			_isFail, _stepOverride, _isPushed, isComplete, isConditionComplete, _isStepHidden)
			Features:OnHideQuestConditionChanged(_, journalIndex, questName, conditionText,
				_curr, newVal, maxValue, isConditionComplete or isComplete)
			if Features.OnBossEssenceQuestCondition then
				Features:OnBossEssenceQuestCondition(questName, conditionText, _curr, newVal,
					maxValue, isComplete, isConditionComplete)
			end
			if Features.OnHeartAbsorbQuest then
				local absorbText = conditionText
				if not Features:HeartAbsorbTextHit(absorbText) then
					absorbText = _stepOverride
				end
				Features:OnHeartAbsorbQuest(questName, absorbText, _curr, newVal,
					maxValue, isConditionComplete or isComplete)
			end
			if Features.OnKeyRitualOrbQuest then
				local orbText = conditionText
				if Features.KeyRitualOrbPlain and Features:KeyRitualOrbPlain(orbText) ~= "wait for the tomb to open" then
					orbText = _stepOverride
				end
				Features:OnKeyRitualOrbQuest(questName, orbText, isConditionComplete or isComplete)
			end
			Features:OnNamedCollectQuestDebug("EVENT_QUEST_CONDITION_COUNTER_CHANGED",
				("quest=%s cond='%s' %s→%s/%s"):format(
					tostring(questName), tostring(conditionText),
					tostring(_curr), tostring(newVal), tostring(maxValue)))
			-- If the journal condition text itself matches the Collect want, credit.
			if Features:CurrentStepHasNamedCollect() and (tonumber(newVal) or 0) > (tonumber(_curr) or 0) then
				local delta = (tonumber(newVal) or 0) - (tonumber(_curr) or 0)
				Features:TryCreditNamedCollectByItemName(conditionText, delta, "quest_cond")
			end
		end)
	end

	-- "Completed: Absorb Ukaezai's Essence with the Heart" is the center banner.
	-- One banner is one absorb. Debounced against the quest-condition event.
	if not Features._heartCsaHooked then
		local csa = _G.CENTER_SCREEN_ANNOUNCE
		local orig = csa and csa.AddMessage
		if type(orig) == "function" then
			Features._heartCsaHooked = true
			csa.AddMessage = function(self, ...)
				if Features.OnHeartAbsorbAnnounce then
					pcall(Features.OnHeartAbsorbAnnounce, Features, ...)
				end
				if Features.OnKeyRitualOrbAnnounce then
					pcall(Features.OnKeyRitualOrbAnnounce, Features, ...)
				end
				return orig(self, ...)
			end
		end
	end

	-- Travel: remember FastTravel destination; confirm arrival after load.
	if _G.FastTravelToNode and not Features._fastTravelHooked then
		Features._fastTravelHooked = true
		local origFT = _G.FastTravelToNode
		_G.FastTravelToNode = function(nodeIndex, ...)
			Features:RememberFastTravelNode(nodeIndex)
			return origFT(nodeIndex, ...)
		end
	end
	if CGV.Events and _G.EVENT_PLAYER_ACTIVATED then
		CGV.Events:AddEvent(_G.EVENT_PLAYER_ACTIVATED, function()
			local step = CGV.CurrentStep
			if not step or not step.goals then return end
			for i = 1, #step.goals do
				local g = step.goals[i]
				if g and Features:IsTravelGoal(g) then
					Features:HasArrivedAtTravelPlace(g)
				end
			end
		end)
	end

	Features:NotifyStepFocused()
	CGV:Debug("&startup Features QoL ready")
end)
