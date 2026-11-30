-----------------------------------------
-- INFORMATION
-----------------------------------------
--[[
	Each quest has many different Main steps
	Each Main step can have many steps
	each step can have many conditions

	Main steps are not actually created by ZOS
--]]

-----------------------------------------
-- LOCALIZED GLOBAL VARIABLES
-----------------------------------------

local CGV = _G.CGV
local tinsert,type, ipairs = table.insert, type, ipairs
local Data = CGV.Data

local d = _G.d
local GetJournalQuestNumSteps = _G.GetJournalQuestNumSteps
local GetJournalQuestStepInfo = _G.GetJournalQuestStepInfo
local EMPTY_STRING = CGV.EMPTY_STRING
local GetJournalQuestNumConditions = _G.GetJournalQuestNumConditions
local GetJournalQuestConditionInfo = _G.GetJournalQuestConditionInfo
local GetJournalQuestInfo = _G.GetJournalQuestInfo

-- Saved Variables initialized at startup
local svchardata, savedquests, svcompletedquests

-- Classes
local Quest = CGV.Class:New("Quest")
local Quest_mt = { __index = Quest }
local Quests = CGV.Class:New("Quests")
local Quests_mt = { __index = Quest }
local QuestStep = CGV.Class:New("QuestStep")
local QuestStep_mt = { __index = QuestStep }
local QuestCondition = CGV.Class:New("QuestCondition")
local QuestCondition_mt = { __index = QuestCondition }
local QuestReward = CGV.Class:New("QuestReward")
local QuestReward_mt = { __index = QuestReward }

local PrefixPairs = CGV.PrefixPairs
local MAX_JOURNAL_QUESTS = _G.MAX_JOURNAL_QUESTS
local IsValidQuestIndex = _G.IsValidQuestIndex
local GetJournalQuestName = _G.GetJournalQuestName

-- Enums
local questTypes = {}
for k,v in PrefixPairs("QUEST_TYPE") do
	questTypes[v] = k:gsub("QUEST_TYPE_","")
end

local questStepTypes = {}
for k,v in PrefixPairs("QUEST_STEP_TYPE") do
	questStepTypes[v] = k:gsub("QUEST_STEP_TYPE_","")
end

local questConditionTypes = {}
for k,v in PrefixPairs("QUEST_CONDITION_TYPE") do
	questConditionTypes[v] = k:gsub("QUEST_CONDITION_TYPE_","")
end

local questRewardTypes = {}
for k,v in PrefixPairs("REWARD_TYPE") do
	questRewardTypes[v] = k:gsub("REWARD_TYPE_","")
end

local stepVisibilityTypes = {}
for k,v in PrefixPairs("QUEST_STEP_VISIBILITY") do
	stepVisibilityTypes[v] = k:gsub("QUEST_STEP_VISIBILITY_","")
end

-----------------------------------------
-- SAVED REFERENCES
-----------------------------------------

CGV.Quests = Quests
CGV.QuestProto = Quest
CGV.completedQuests = {}

Quests.questTypes = questTypes
Quests.questStepTypes = questStepTypes
Quests.questConditionTypes = questConditionTypes
Quests.questRewardTypes = questRewardTypes
Quests.stepVisibilityTypes = stepVisibilityTypes

CGV.ZQuest=Quest
CGV.ZQuestStep=QuestStep
CGV.ZQuestCondition=QuestCondition

-----------------------------------------
-- LOAD TIME SETUP
-----------------------------------------

-- Setup a metatable for easier access to completed quests.
setmetatable(CGV.completedQuests,{
		__index = function(self,ind) return Quests:IsQuestComplete(ind) end,
		__call = function(self,...) return Quests:IsQuestComplete(...) end
	})

-----------------------------------------
-- QUESTS FUNCTIONS
-----------------------------------------

-- These are supposed to be the ONLY public functions, since there's virtually zero need to interface
-- with all the Step/Condition mechanics from outside.

Quests.journal = {}

function Quests:FindQuest(questName)
	if not questName then return end

	for i = 1,MAX_JOURNAL_QUESTS do
		if IsValidQuestIndex(i) then
			local name = GetJournalQuestName(i)
			if name == questName then
				return i
			end
		end
	end
end

function Quests:HasQuest(id)
	return not not self:FindQuest(id)
end

function Quests:RemoveQuest(journalIndex)
	if type(journalIndex)=="string" then
		journalIndex = self:FindQuest(journalIndex)
	end
	self.journal[journalIndex]=nil
end

function Quests:Clear()
	CGV.Utils.table_wipe_keys(Quests.journal)
end

-- Load quest from journal into Quests, so that we can update and check its progress and shit.
-- Used on startup and in "quest added" events.
function Quests:GetQuest(journalIndex,is_retry) -- or questname
	local questname
	if type(journalIndex) == "string" then
		questname = journalIndex
		journalIndex = self:FindQuest(questname)
	end
	if not journalIndex then return end
	local quest = self.journal[journalIndex]
	if quest and questname and quest.name~=questname then -- Whoa, journal changed, title mismatch!
		if is_retry then
			return nil
		end  -- failed to retry
		self:UpdateJournal()
		return self:GetQuest(questname,"retry")
	end
	if not quest then
		-- Quest isn't in our table for this session, lets try to get it from our data first. If not in data (include SV) then create new.
		quest = Quest:New(journalIndex)
		self.journal[journalIndex] = quest
	end
	return quest
end

function Quests:UpdateQuest(journalIndex)
	local quest = Quests:GetQuest(journalIndex)
	if quest then
		quest:FillFromJournal()
	end
end

--PUBLIC
function Quests:SetConditionCoords(journalIndex,stepnum,condnum, typ,m,x,y,r,b1,b2)
	local GetByPrefix = CGV.GetByPrefix
	if not journalIndex or not stepnum or not condnum then
		error("Quests:SetConditionCoords without journalIndex, stepnum or condnum")
	end
	local quest = Quests:GetQuest(journalIndex)
	if not quest or not quest.steps then return end  -- shouldn't happen!
	if quest.steps[stepnum] ~= nil then
		local step = quest.steps[stepnum]
		if not step then return end
		local cond = step.conditions[condnum]
		if not cond then return end
		cond.coords = { pinType = GetByPrefix("MAP_PIN_TYPE",typ) or typ, map = m, x = x, y = y, r = r, b1 = b1, b2 = b2 }
		--CGV:Debug(("&quest Got coords for quest |cffffff%s|r step |cffffff%d|r cond |cffffff%d|r: %d %.3f %.3f %.3f %s %s"):format(quest.name,step.num,cond.num,typ,x,y,r, tostring(b1),tostring(b2)))
	end
end

--PUBLIC though legacy
function Quests:IsQuestComplete(questid)
	return CGV.QuestTracker:IsQuestComplete(questid)
end

--PUBLIC
-- This is the powerhorse. Returns: complete,possible,explanation,...

-- MUST be declared before ClassifyQuestCond / GetCompletionStatus — those
-- close over this local. Defining it later made `textmatch` resolve to a nil
-- global and crashed Talk / Collect / any |q path that hit the rematch loop.
local function textmatch(subject, test)
	if not subject or not test then
		return false
	end
	if subject == test then
		return true
	end
	-- Prefer ZoS helper; fall back to plain find so a nil zo_plainstrfind
	-- cannot crash every regex |q (.*Collect Essence.*).
	local zo_plainstrfind = _G.zo_plainstrfind
	local hasStar = (zo_plainstrfind and zo_plainstrfind(test, "*"))
		or (test:find("*", 1, true) ~= nil)
	if hasStar and subject:match(test) then
		return true
	end
	return false
end

-- v1.1 stripped
-- Classify a |q condition for Goal decisioning (plain |q vs repeat guards).
-- Returns state, curv, maxv, debug detail:
--   quest_done | not_in_journal | live_incomplete | live_complete |
--   recently_done | not_matched | unknown
function Quests:ClassifyQuestCond(qname, condtxt)
	if self:IsQuestComplete(qname) then
		return "quest_done"
	end
	local quest = self:GetQuest(qname)
	if not quest then
		return "not_in_journal"
	end
	local stepnum, condnum = quest:FindStepCond(condtxt)
	if stepnum then
		local step = quest.steps[stepnum]
		local cond = (condnum and condnum > 0 and step and step.conditions and step.conditions[condnum]) or nil
		if cond then
			local complete, _, curv, maxv = cond:GetCompletion()
			if not complete and type(curv) == "number" and type(maxv) == "number"
				and maxv > 0 and curv >= maxv then
				complete = true
			end
			if complete then
				return "live_complete", curv, maxv
			end
			return "live_incomplete", curv, maxv
		end
		-- Tracker-only match
		local complete, possible = step and step:IsComplete()
		if complete then return "live_complete" end
		if possible then return "live_incomplete" end
	end
	if quest:HasRecentlyCompletedCondition(condtxt) then
		return "recently_done"
	end
	-- Seen in oldsteps (any presence) — catch-up when journal moved on but
	-- c.complete was wiped / never snapshotted (already-dead Draugr).
	if quest.oldsteps then
		for _, s in ipairs(quest.oldsteps) do
			if s.conditions then
				for _, c in ipairs(s.conditions) do
					if textmatch(c.text, condtxt) then
						return "recently_done"
					end
				end
			end
			if textmatch(s.trackerText, condtxt) then
				return "recently_done"
			end
		end
	end
	if not stepnum then
		return "not_matched"
	end
	return "unknown"
end

function Quests:GetCompletionStatus(qname,condtxt)
	CGV:Debug("&quest GetCompletionS |cffeeaa%s|r / |cffaaee%s|r",qname or "", condtxt or "")

	-- QUEST: COMPLETE? Perhaps it's all done?
	local isComplete = self:IsQuestComplete(qname)
	if isComplete then
		return true,true,"quest complete"
	end  -- Whole quest is complete. Cheers.
	-- ... if not, keep checking.

	-- Check quest in journal.
	local quest = self:GetQuest(qname)
	if not quest then
		return false,false,"not in journal"
	end

	if quest:HasRecentlyCompletedCondition(condtxt) then
		return true,true,"cond recently completed"
	end
	--

	-- STEP: PINPOINT. Use condtxt if need be.
	local stepnum,condnum = quest:FindStepCond(condtxt)

	if not stepnum then
		return false,false,"no step matched",condtxt
	end  -- no step? too bad.

	local step = quest.steps[stepnum]
	if not step then
		return false,false,"no step found"
	end

	-- Tracker-only match (condnum 0): pin a real condition when we can.
	-- Shared objectives like Disrupt the Temple Wards must follow condition
	-- progress (0/2 or every ward), not journal step OR (one ward done ≠ done).
	if (not condnum or condnum == 0) and step.conditions and #step.conditions > 0 then
		for cnum, c in ipairs(step.conditions) do
			if c and textmatch(c.text, condtxt) then
				condnum = cnum
				break
			end
		end
		if (not condnum or condnum == 0) and #step.conditions == 1 then
			condnum = 1
		end
	end

	local cond = (condnum and condnum > 0 and step.conditions and step.conditions[condnum]) or nil
	if cond then
		local complete,possible,curv,maxv = cond:GetCompletion()
		return complete,possible,"cond completion",curv,maxv,
			("|c00aaff%s|cffffff step |c00ffaa%d|cffffff cond |c00ffaa%d |c00aaff%s|r"):format(
				qname, stepnum, condnum, condtxt or "?")
	end

	-- Tracker match with several conditions (Spider + Scorpion wards, …):
	-- require every condition — do not use step OR (first ward would green the rest).
	if step.conditions and #step.conditions > 1 then
		local allDone, anyPossible = true, false
		local curvSum, maxSum = 0, 0
		local haveCounts = false
		for _, c in ipairs(step.conditions) do
			local complete, possible, curv, maxv = c:GetCompletion()
			if possible then anyPossible = true end
			if not complete then allDone = false end
			if type(curv) == "number" and type(maxv) == "number" and maxv > 0 then
				curvSum = curvSum + curv
				maxSum = maxSum + maxv
				haveCounts = true
			end
		end
		if allDone then
			return true, true, "step completion"
		end
		if haveCounts then
			return false, anyPossible, "cond completion", curvSum, maxSum
		end
		return false, anyPossible, "cond completion"
	end

	-- No usable condition — fall back to whole-step completion.
	local complete,possible = step:IsComplete()
	if complete then
		return complete,possible,"step completion"
	end
	return complete,possible,"step overrides cond"
end

function Quests:UpdateJournal()
	self:Clear()
	for ji = 1,MAX_JOURNAL_QUESTS do
		if IsValidQuestIndex(ji) then
			self:GetQuest(ji)		-- This loads all our current quests into CGV.Quests
		end
	end
end

-----------------------------------------
-- QUEST DATA FUNCTIONS
-----------------------------------------

function Quest:New(journalIndex)
	if not journalIndex then
		error("Quest:New(nil) !?")
	end
	local name = GetJournalQuestName(journalIndex)
	local quest={
		name=name,
		id=Data:GetQuestIdByName(name),
		steps={},
	}
	setmetatable(quest,Quest_mt)

	quest:FillFromJournal(journalIndex)

	return quest
end

-- /dump CGV.Quests:GetCompletionStatus("Finding the Family",nil,1)

local ShowFloatingMessage = CGV.Utils.ShowFloatingMessage

-- Create a new Quest object (from current journal data) to put in CGV.Quests.
function Quest:FillFromJournal(journalIndex)
	if not journalIndex then
		journalIndex = self:GetJournalIndex()
		if not journalIndex then
			self.steps = nil
			return
		end
	end

	local questName, backgroundText, activeStepText, activeStepType, activeStepTrackerOverrideText, completed, tracked, questLevel, pushed, questType = GetJournalQuestInfo(journalIndex)
	if questName == "" then
		return false
	end
	if questName ~= self.name then
		if CGV.DEV then
			d("What..? Quest journalIndex="..journalIndex.." has name "..questName..", expected "..(self.name or "?"))
		end
		return
	end

	self.name = questName
	self.level = questLevel
	self.bgtext = backgroundText
	self.questType = questTypes[questType] or questType

	if self.steps and self.activeStepText ~= activeStepText then  -- make "new" step
		-- Refresh live completion onto conditions before freezing oldsteps.
		-- Only escalate to complete — never clear a true flag. When the journal
		-- flips in the same event, GetCompletion can already read the NEW row
		-- and would falsely wipe Defeat / Collect Essence before HasRecently
		-- can credit them (Simply Misplaced Draugr / Essences stuck grey).
		for _, s in ipairs(self.steps) do
			if s.conditions then
				for _, c in ipairs(s.conditions) do
					local done = select(1, c:GetCompletion())
					if done then
						c.complete = true
					end
				end
			end
		end
		self.oldsteps = self.steps
	end

	-- fill
	self.steps = {}
	for stepnum=1,GetJournalQuestNumSteps(journalIndex) do
		local step = self.steps[stepnum] or QuestStep:New()
		local ok = step:FillFromJournal(journalIndex,stepnum)
		if ok and (not self.steps[stepnum] or self.steps[stepnum].text~=step.text) then
			step.parentQuest = self
			self.steps[stepnum]=step
		end
	end
	self.activeStepText = activeStepText
	-- Tracker UI often shows this (Explore Vuldngrav) rather than activeStepText.
	self.activeStepTrackerText = activeStepTrackerOverrideText

	return self
end

-- Journal keeps every step. GetJournalQuestConditionInfo often still reports
-- an earlier step's objective incomplete after the tracker has moved on
-- (Explore the Hall of Might while the player is on Investigate the Reliquary).
-- Only the active step is "live".
function Quest:GetActiveStepNum()
	if not self.steps or #self.steps == 0 then return nil end
	local function lastIndex(pred)
		local found
		for i, s in ipairs(self.steps) do
			if pred(s) then found = i end
		end
		return found
	end
	local tracker = self.activeStepTrackerText
	if tracker and tracker ~= "" then
		-- Latest incomplete row. A repeated objective (Talk to Laranalda,
		-- Collect Essence) must pin the current copy, not the first.
		local inc = lastIndex(function(s)
			if not s.conditions then return false end
			for _, c in ipairs(s.conditions) do
				if c.text == tracker then
					local done = select(1, c:GetCompletion())
					if not done then return true end
				end
			end
			return false
		end)
		if inc then return inc end
		local any = lastIndex(function(s)
			if s.text == tracker or s.trackerText == tracker then return true end
			if s.conditions then
				for _, c in ipairs(s.conditions) do
					if c.text == tracker then return true end
				end
			end
			return false
		end)
		if any then return any end
	end
	local active = self.activeStepText
	if active and active ~= "" then
		local n = lastIndex(function(s)
			return s.text == active or s.trackerText == active
		end)
		if n then return n end
	end
	for i = #self.steps, 1, -1 do
		local s = self.steps[i]
		if s and s.visibility ~= "HIDDEN" and s.stepType ~= "END" then
			return i
		end
	end
	return #self.steps
end

-- Check which CURRENT step/condition this textual objective belongs to.
-- Prefer condition text over trackerText so shared step labels
-- (e.g. Disrupt the Temple Wards) pin a real countable cond when possible.
--
-- CRITICAL: when the same text appears twice (Simply Misplaced Collect Essence
-- completed prior step + live 0/4 again), prefer the INCOMPLETE match on the
-- ACTIVE step. A past step that still looks incomplete is not live.
function Quest:FindStepCond(condtxt)
	local activeNum = self:GetActiveStepNum()
	local fallbackS, fallbackC = nil, nil
	local function scan(snum, s)
		if not s then return end
		if s.conditions then
			for cnum, c in ipairs(s.conditions) do
				if textmatch(c.text, condtxt) then
					local done = select(1, c:GetCompletion())
					if not done then
						fallbackS, fallbackC = snum, cnum
						return true
					end
					if not fallbackS then
						fallbackS, fallbackC = snum, cnum
					end
				end
			end
		end
		if textmatch(s.trackerText, condtxt) or textmatch(s.text, condtxt) then
			if not fallbackS then
				fallbackS, fallbackC = snum, 0
			end
		end
		return false
	end
	if activeNum and self.steps[activeNum] then
		scan(activeNum, self.steps[activeNum])
		return fallbackS, fallbackC
	end
	for snum, s in ipairs(self.steps) do
		if scan(snum, s) then
			return fallbackS, fallbackC
		end
	end
	return fallbackS, fallbackC
end

-- Prior journal stage had this objective AND it was complete there.
-- Live-again: only LIVE INCOMPLETE counts as "repeat stage". A completed
-- Collect still listed in journal steps must NOT block catch-up
-- (Shawn confirmed: Rashomta Collect live-again while done → stuck).
-- Require c.complete on oldsteps so incomplete OR siblings do not count.
--
-- Defeat Draugr plain |q (Shawn sequence):
-- (a) Chest current / Defeat not offered yet → stay open (never green).
-- (b) Defeat row live incomplete → follow that row; green when it completes.
-- (c) Already-dead: Defeat never appeared or is gone + Explore current → catch-up.
-- "Row absent" alone is NOT superseded — absent during (a) chest phase too.
local _hasRecentLastMsg = nil
local function HasRecentlyDebug(msg)
	local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
	if not (p and p.debug) then return end
	msg = tostring(msg)
	-- Steady "still incomplete" is checked every frame. Print only when the
	-- line changes, not once per tick.
	if msg == _hasRecentLastMsg then return end
	_hasRecentLastMsg = msg
	d("|cfd5b02CGESO:|r HasRecently: "..msg)
end

local function IsDefeatQuestCond(condtxt)
	local t = (condtxt or ""):lower()
	return t:find("defeat", 1, true) ~= nil
end

local function IsChestOrSurviveJournalText(active)
	local al = (active or ""):lower()
	if al == "" then return false end
	if al:find("survive", 1, true) then return true end
	if al:find("examining", 1, true) then return true end
	if al:find("examine the chest", 1, true) then return true end
	if al:find("chest", 1, true) and not al:find("explore", 1, true) then
		return true
	end
	return false
end

local function IsLaterStageAfterDefeat(active)
	local al = (active or ""):lower()
	if al == "" then return false end
	-- Confirmed already-dead: Explore Vuldngrav (and Explore * after Draugr).
	if al:find("explore", 1, true) then return true end
	return false
end

-- (c) already-dead / stage-advanced only — never (a) chest phase.
function Quest:IsDefeatCondSuperseded(condtxt)
	if not IsDefeatQuestCond(condtxt) then return false end
	local sawLiveIncompleteDefeat = false
	local sawLiveCompleteDefeat = false
	local sawOtherLive = false
	local otherLiveText = nil
	if self.steps then
		for _, s in ipairs(self.steps) do
			if s.conditions then
				for _, c in ipairs(s.conditions) do
					if c.text and c.text ~= "" then
						if textmatch(c.text, condtxt) then
							local done = select(1, c:GetCompletion())
							if not done then
								sawLiveIncompleteDefeat = true
							else
								sawLiveCompleteDefeat = true
							end
						else
							sawOtherLive = true
							otherLiveText = otherLiveText or c.text
						end
					end
				end
			end
			if s.trackerText and s.trackerText ~= ""
				and not textmatch(s.trackerText, condtxt) then
				sawOtherLive = true
				otherLiveText = otherLiveText or s.trackerText
			end
		end
	end
	-- Remember Defeat was offered this session (distinguishes post-fight from chest).
	if sawLiveIncompleteDefeat or sawLiveCompleteDefeat then
		self._defeatCondSeenLive = true
	end
	-- (b) Defeat live incomplete → plain |q; do not supersede.
	if sawLiveIncompleteDefeat then
		return false
	end
	-- Live complete Defeat → normal HasRecently live-complete path, not superseded.
	if sawLiveCompleteDefeat then
		return false
	end
	-- Defeat absent. Prefer tracker override for phase detection.
	local active = self.activeStepTrackerText
	if not active or active == "" then active = self.activeStepText end
	if not active or active == "" then active = otherLiveText end
	-- (a) Chest / survive phase — Defeat not offered yet → stay open.
	if IsChestOrSurviveJournalText(active) then
		HasRecentlyDebug(("defeat not superseded (chest/survive phase) active=%s"):format(
			tostring(active)))
		return false
	end
	-- (c) Later-stage Explore while Defeat never appeared or already cleared.
	if IsLaterStageAfterDefeat(active) then
		return true
	end
	-- Defeat was seen live earlier and is now gone → stage advanced after fight.
	if self._defeatCondSeenLive and sawOtherLive
		and not IsChestOrSurviveJournalText(active) then
		return true
	end
	return false
end

function Quest:HasRecentlyCompletedCondition(condtxt)
	-- (c) already-dead / post-Defeat stage only. (a) chest phase stays open.
	if self:IsDefeatCondSuperseded(condtxt) then
		HasRecentlyDebug(("defeat superseded → true cond=%s active=%s tracker=%s"):format(
			tostring(condtxt), tostring(self.activeStepText),
			tostring(self.activeStepTrackerText)))
		return true
	end
	-- Live INCOMPLETE on the ACTIVE step only. An earlier journal step can
	-- still report Explore the Hall of Might incomplete after the tracker
	-- has moved to Investigate the Reliquary. That is not "live again".
	local activeNum = self:GetActiveStepNum()
	local sawOnPastStep = false
	if self.steps then
		for _, s in ipairs(self.steps) do
			local onActive = (not activeNum) or s.num == activeNum
			if s.conditions then
				for _, c in ipairs(s.conditions) do
					if textmatch(c.text, condtxt) then
						local done = select(1, c:GetCompletion())
						if not done then
							if onActive then
								HasRecentlyDebug(("live-again incomplete → false cond=%s live=%s"):format(
									tostring(condtxt), tostring(c.text)))
								return false
							end
							-- Condition text on an earlier step only. Do not
							-- treat a long step blurb match as left behind.
							sawOnPastStep = true
						end
						-- live but complete: keep scanning (may also have incomplete)
					end
				end
			end
			if onActive and (textmatch(s.trackerText, condtxt) or textmatch(s.text, condtxt))
				and not s.complete then
				HasRecentlyDebug(("live-again tracker incomplete → false cond=%s"):format(
					tostring(condtxt)))
				return false
			end
		end
	end
	if sawOnPastStep then
		-- Steps 81/85: the journal flips to Activate Spider/Scorpion Seal while
		-- the orb is still on the ground. That leftover Collect row is not done.
		-- Bookcase (Explore the Hall of Might) still counts as left behind.
		local low = (condtxt or ""):lower()
		local bossEssence = not low:find("*", 1, true)
			and low:find("essence", 1, true)
			and (low:find("rashomta", 1, true) or low:find("sahdina", 1, true))
		if not bossEssence then
			HasRecentlyDebug(("past step left behind → true cond=%s active=%s"):format(
				tostring(condtxt), tostring(self.activeStepTrackerText or self.activeStepText)))
			return true
		end
		HasRecentlyDebug(("boss essence leftover not done → false cond=%s active=%s"):format(
			tostring(condtxt), tostring(self.activeStepTrackerText or self.activeStepText)))
	end
	if self.oldsteps then
		for _, s in ipairs(self.oldsteps) do
			if s.conditions then
				for _, c in ipairs(s.conditions) do
					if textmatch(c.text, condtxt) and c.complete then
						HasRecentlyDebug(("oldsteps complete → true cond=%s old=%s"):format(
							tostring(condtxt), tostring(c.text)))
						return true
					end
				end
			end
			if s.complete and (textmatch(s.text, condtxt) or textmatch(s.trackerText, condtxt)) then
				return true
			end
		end
	end
	-- Live complete still in journal, never made it into oldsteps (reload /
	-- already-dead Draugr): count as recently done so plain |q can past.
	if self.steps then
		for _, s in ipairs(self.steps) do
			if s.conditions then
				for _, c in ipairs(s.conditions) do
					if textmatch(c.text, condtxt) then
						local done = select(1, c:GetCompletion())
						if done then
							HasRecentlyDebug(("live complete → true cond=%s live=%s"):format(
								tostring(condtxt), tostring(c.text)))
							return true
						end
					end
				end
			end
		end
	end
	return false
end

-----------------------------------------
-- QUEST CLASS FUNCTIONS
-----------------------------------------

function Quest:GetJournalIndex()
	return Quests:FindQuest(self.name or "") or (CGV:Debug("Journal for quest "..(self.name or "?").." unknown!?") and nil)
end

function Quest:GetText()
	return self.steps and self.steps[1] and self.steps[1].text or "NO TEXT??"
end

function Quest:tostring()
	return "Quest: "..(self.name or "")
end

-----------------------------------------
-- QUESTSTEP CLASS FUNCTIONS
-----------------------------------------

function QuestStep:New()
	local step = {
		conditions = {},
	}
	setmetatable(step,QuestStep_mt)
	return step
end

function QuestStep:FillFromJournal(journalIndex, stepIndex)  -- MAKE SURE WE'RE ON THAT STAGE!
	journalIndex = journalIndex or self.parentQuest:GetJournalIndex()
	stepIndex = stepIndex or self.num
	if not journalIndex or not stepIndex then
		error("Step:FillFromJournal() no journalindex or stepnum given or found")
	end
	local steptext, visibility, stepType, trackerOverrideText, numConditions = GetJournalQuestStepInfo(journalIndex, stepIndex)
	if steptext == EMPTY_STRING then
		steptext = "NO TEXT"
	end
	if trackerOverrideText == EMPTY_STRING then
		trackerOverrideText = nil
	end

	self.num = stepIndex
	self.text = steptext
	self.stepType = questStepTypes[stepType] or stepType
	self.visibility = stepVisibilityTypes[visibility] or visibility
	self.trackerText = trackerOverrideText
	self.num = stepIndex

	self:FillConditionsFromJournal(journalIndex,self.num)

	-- Snapshot step completion for HasRecentlyCompletedCondition. An OR step can
	-- advance after one condition (e.g. one Scarab Seal) — incomplete siblings
	-- in oldsteps must NOT count as "recently completed".
	local anyComplete, allComplete = false, true
	local nCond = 0
	if self.conditions then
		for _, c in ipairs(self.conditions) do
			nCond = nCond + 1
			if c.complete then
				anyComplete = true
			else
				allComplete = false
			end
		end
	end
	if nCond == 0 then
		self.complete = false
	elseif self.stepType == "OR" then
		self.complete = anyComplete
	else
		self.complete = allComplete
	end

	return self
end

function QuestStep:FillConditionsFromJournal(journalIndex, stepIndex)  -- indexes optional, step may already know them
	if (not journalIndex or not stepIndex) then
		if not self.parentQuest then return end
		journalIndex = self.parentQuest:GetJournalIndex() -- REGARDLESS whether the stage is current or not!!!
		if not journalIndex then
			error("We don't have the quest!?")
		end -- we don't have that quest?? WTF?
	end
	stepIndex = stepIndex or self.num
	self.num = stepIndex

	for condNum=1,GetJournalQuestNumConditions(journalIndex, stepIndex) do
		local condition = self.conditions[condNum] or QuestCondition:New()
		local ok = condition:FillFromJournal(journalIndex, stepIndex, condNum)
		if ok then
			condition.parentStep = self
			self.conditions[condNum]=condition
		end
	end

	return self
end

function QuestStep:GetQuestJournalIndex()
	return self.parentQuest and self.parentQuest:GetJournalIndex()
end

function QuestStep:IsComplete()
	if self.stepType=="END" and self.visibility=="HIDDEN" and #self.conditions==0 then
		return true,true
	end
	if self.stepType=="END" then
		return false,true
	end
	for ci,cond in ipairs(self.conditions) do
		local complete,possible=cond:GetCompletion()
		if complete and self.stepType=="OR" then
			return true,true
		end
		if not complete and self.stepType=="AND" then
			return false,true
		end
	end
	return self.stepType == "AND",true
end

function QuestStep:tostring()
	return "Step: "..(self.text or "")
end

-----------------------------------------
-- QUESTCONDITION CLASS FUNCTIONS
-----------------------------------------

function QuestCondition:New()
	local condition = {}
	setmetatable(condition,QuestCondition_mt)
	return condition
end

function QuestCondition:FillFromJournal(journalIndex, stepIndex, conditionIndex)  -- MAY NOT BE CURRENT STAGE. Use with caution.
	if not journalIndex or not stepIndex and self.num and self.parentStep then
		journalIndex = self:GetQuestJournalIndex()
		if not journalIndex then return end -- we don't have that quest...
		conditionIndex = self.num
		stepIndex = self.parentStep.num
	end
	self.num=conditionIndex

	local conditionText, current, maxval, isFailCondition, isComplete, isCreditShared = GetJournalQuestConditionInfo(journalIndex, stepIndex, conditionIndex)
	conditionText = conditionText:gsub(CGV.Utils.quest_cond_counts,"")
	local condType = _G.GetJournalQuestConditionType(journalIndex, stepIndex, conditionIndex)
	if conditionText=="" and current==0 and maxval==0 then
		return false
	end

	self.text = conditionText
	self.condType = questConditionTypes[condType] or condType
	self.current = current
	self.maxval = maxval
	-- Snapshot for HasRecentlyCompletedCondition: only "recent" if it was done.
	self.complete = not not isComplete

	return self
end

function QuestCondition:GetCompletion()  -- returns: isComplete,isCurrent,curVal,maxVal
	local journalIndex = self:GetQuestJournalIndex()
	if not journalIndex then
		return false,false,"WTF #1"
	end  -- strange...

	local conditionText, current, maxval, isFailCondition, isComplete, isCreditShared = GetJournalQuestConditionInfo(journalIndex,self.parentStep.num,self.num)
	return isComplete,true,current,maxval
end

function QuestCondition:GetQuestJournalIndex()
	return self.parentStep and self.parentStep:GetQuestJournalIndex()
end

function QuestCondition:RequestCoords()
	local complete,possible,curr,need = self:GetCompletion()
	if not possible then return end

	local journalIndex = self:GetQuestJournalIndex()
	if not journalIndex then
		return false,"WTF #2"
	end  -- strange...

	local RequestJournalQuestConditionAssistance = _G.RequestJournalQuestConditionAssistance
	RequestJournalQuestConditionAssistance(self:GetQuestJournalIndex(),self.parentStep.num,self.num)
	-- the event is handled in QuestTracker
end

function QuestCondition:tostring()
	return "Cond: " .. (self.text or "")
end


-----------------------------------------
-- DEBUG
-----------------------------------------

function Quests:Debug(...)
	local str = ...
	CGV:Debug("&quest "..str, select(2,...) )
end

-----------------------------------------
-- STARTUP
-----------------------------------------

tinsert(CGV.startups,function(self)
	end)
