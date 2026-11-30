-----------------------------------------
-- INFORMATION
-- Guide events and actions (e.g. "goto")
-----------------------------------------

-----------------------------------------
-- LOCALIZED GLOBAL VARIABLES
-----------------------------------------

local CGV = _G.CGV
local GetCurrentMapIndex = _G.GetCurrentMapIndex
local GuideViewer = CGV.GuideViewer
local GetNumPOIs = _G.GetNumPOIs
local IsPOIWayshrine = _G.IsPOIWayshrine
local GetPOIInfo = _G.GetPOIInfo
local zo_plainstrfind = _G.zo_plainstrfind
local GetPOIMapInfo = _G.GetPOIMapInfo
local GetMapPlayerPosition = _G.GetMapPlayerPosition
local MAP_PIN_TYPE_POI_COMPLETE = _G.MAP_PIN_TYPE_POI_COMPLETE
local GetLoreBookInfo = _G.GetLoreBookInfo
local GetAchievementInfo = _G.GetAchievementInfo
local GetAchievementCriterion = _G.GetAchievementCriterion
local zo_loadstring = _G.zo_loadstring
local zo_max = _G.zo_max
local GoalProto = {}
local Goal = CGV.Class:New("Goal")
local GoalProto_mt = { __index=Goal }
local GOALTYPES = {}
local empty_table = {}
local tinsert, min, type, ipairs = table.insert, math.min, type, ipairs
local L = CGV.L
local split = _G.zo_strsplit

-- Parser functions
local ParseMapXYDist = CGV.Parser.ParseMapXYDist
local MakeCondition = CGV.Parser.MakeCondition
local ParseQuest = CGV.Parser.ParseQuest
local ParseId = CGV.Parser.ParseId

local INDENT = ""

-----------------------------------------
-- SAVED REFERENCES
-----------------------------------------

CGV.GoalProto = GoalProto
CGV.GOALTYPES = GOALTYPES

-----------------------------------------
-- LOAD TIME SETUP
-----------------------------------------

setmetatable( GOALTYPES, { __index = function() return empty_table end } )

-----------------------------------------
-- LOCAL FUNCTIONS
-----------------------------------------

local function COLOR_LOC(s)			return "|cffee77"..tostring(s).."|r" end
local function COLOR_COUNT(s)		return "|cffffcc"..tostring(s).."|r" end
local function COLOR_ITEM(s)		return "|caaeeff"..tostring(s).."|r" end
local function COLOR_QUEST(s)		return "|ceebbff"..tostring(s).."|r" end
local function COLOR_NPC(s)			return "|caaffaa"..tostring(s).."|r" end
local function COLOR_TIP(s)			return "|ceeeecc"..tostring(s).."|r" end

-- Brace helpers for nested {cond??a::b} / {expr} in goal text.
local function MatchBrace(s, open)
	local depth = 0
	for i = open, #s do
		local ch = s:byte(i)
		if ch == 123 then -- {
			depth = depth + 1
		elseif ch == 125 then -- }
			depth = depth - 1
			if depth == 0 then return i end
		end
	end
end

local function FindTopLevel(s, token, start)
	local depth = 0
	local tlen = #token
	local i = start or 1
	while i <= #s do
		local ch = s:byte(i)
		if ch == 123 then
			depth = depth + 1
			i = i + 1
		elseif ch == 125 then
			depth = depth - 1
			i = i + 1
		elseif depth == 0 and s:sub(i, i + tlen - 1) == token then
			return i
		else
			i = i + 1
		end
	end
end

-----------------------------------------
-- GOALHANDLERS
-----------------------------------------
-- Pretty much Goal Types, but not exactly.

GOALTYPES['only'] = {  -- |only, |only if
	parse = function(self,params,step,data)
		local chunkcount = data.chunkcount

		local cond = params:match("^if%s+(.*)$")
		if cond then
			-- condition match and is a |only if
			local subject = chunkcount == 1 and step or self -- If this is the first chunk for this line, then it is a |only if for a step.

			local fun,err = MakeCondition(cond,true)
			if not fun then return err end

			subject.condition_visible_raw = cond
			subject.condition_visible = fun

			return false,"cancel goal"
		else
			self.requirement = params
		end
	end,
}

GOALTYPES['complete'] = {
	parse = function(self,params)
		--local chunkcount = data.chunkcount

		local cond = params:match("^if%s+(.*)$")
		if cond then
			-- condition match and is a |only if
			local subject = self -- If this is the first chunk for this line, then it is a |only if for a step.

			local fun,err = MakeCondition(cond,true)
			if not fun then return err end

			subject.condition_complete_raw = cond
			subject.condition_complete = fun
		else
			CGV:Error("||complete needs 'if'. because.")
			self.action = nil -- rip in peace goal. wipe out because this is a command for steps.
		end
	end,
}

GOALTYPES['next'] = {
	parse = function(self,params)
		params = params:gsub("^\"(.-)\"$","%1")
		if params == "" then
			params = "+1"
		end
		self.next = params
	end,
}

GOALTYPES['nextreload'] = {
	parse = function(self,params)
		params = params:gsub("^\"(.-)\"$","%1")
		if params == "" then
			params = "+1"
		end
		self.nextreload = params
	end,
}

GOALTYPES['sticky'] = {
	parse = function(self)
		self.sticky = true
	end,
}

GOALTYPES['n'] = {
	parse = function(self)
		self.force_nocomplete = true
	end,
}

GOALTYPES['c'] = {
	parse = function(self)
		self.force_complete = true
	end,
}

GOALTYPES['opt'] = {
	parse = function(self)
		self.optional = true
	end,
}

GOALTYPES['future'] = {
	parse = function(self)
		self.future = true
	end,
}

GOALTYPES['noway'] = {
	parse = function(self)
		self.force_noway = true
	end,
}

GOALTYPES['or'] = {
	parse = function(self,params)
		self.orlogic = params and tonumber(params) or 1
	end,
}

GOALTYPES['override'] = {
	parse = function(self)
		self.override = true
	end,
}

GOALTYPES['tip'] = {
	parse = function(self,params)
		self.tooltip = params
	end,
}

GOALTYPES['q'] = {
	parse = function(self,params)
		self.quest, self.questcondtxt = ParseQuest(params)
		if not self.quest then return "no quest in parameter" end
	end,
}

GOALTYPES['_item'] = {
	parse = function(self,params)
		local count,objinfo,objid
		local obj = ""

		-- 4 Itemname##id
		count,objinfo = params:match("^([0-9]*)%s*(.*)$")
		if not count then
			objinfo = params
		end

		local function parse(str)
			-- check for plural
			local name,plural = str:match("^(.+)(%+)$")
			if plural then
				str = name
			end

			local tar, tarid = ParseId(str)

			if plural and tar then
				tar = GuideViewer("Specials").plural(tar)
			end

			return tar,tarid
		end

		self.count = tonumber(count) or 0

		local mult = {split(",",objinfo)}
		if #mult > 1 then
			local targets = {}
			self.targets = targets
			for i,info in ipairs(mult) do
				-- Name##Id are split, parse each individually and then put it in the targets table.
				local tar,tarid = parse(info)
				tinsert(targets,{tar,tarid})
				objid = objid or tarid	-- Multi-target goals only keep the first target id in objid.
				if tar then
					obj = obj .. tar .. (i<#mult and ", " or "")	-- Append the target name to the obj, if not the last one then include a ,
				end
			end
		else
			obj, objid = parse(objinfo)
		end

		-- now object##id
		self.target,self.targetid = obj,objid

		-- something missing?
		if not self.targetid and not self.target then
			return "no parameter"
		end
	end
}

GOALTYPES['count'] = {
	parse = function(self,params)
		self.count = tonumber(params)
	end
}
-----------------------------------------
-- GOALTYPES
-----------------------------------------

GOALTYPES['goto'] = {
	parse = function(self,params,step,data) -- Called on the game's initial load
		local prevmap = data.prevmap
		local params2,title = params:match('^(.-)%s*"(.*)"')
		if title then
			params = params2
		end

		local map,x,y,dist,err = ParseMapXYDist(params)
		if err then
			return err
		end

		self.map = (map or self.map or step.map or prevmap)
		if not self.map then
			return "'".. (self.action or "?") .."' has no map parameter, neither has one been given before."
		end

		self.x = x or self.x
		self.y = y or self.y

		-- Adjusting the speed between zone maps and non-zone maps
		self.dist = CGV.Utils.DistanceOffsetForGoto(dist,self.dist)

		self.waytitle = title
	end,
	iscompletable = function(self) -- Called repeatedly

		local step = self.parentStep
		local all_gotos = true

		for _,goal in ipairs(step.goals) do
			if goal.action ~= "goto" -- A non-goto step or a goto step that is force_complete
			or goal.force_complete then
				all_gotos = false
				break
			end
		end

		return (self.force_complete or all_gotos) -- If the goto has a |c then it is completable. Or if there are only gotos present in this step.
	end,
	iscomplete = function(self) -- Called repeatedly

		self.dist = CGV.Utils.DistanceOffsetForIsComplete()

		local dist = CGV.Pointer:GetDistToCoords(self.map,self.x,self.y)

		if self.dist and (
			( self.dist > 0 and dist < self.dist ) or
			( self.dist < 0 and dist > self.dist )
			) then
			return true,true
		end

		return false,true
	end,
}

GOALTYPES['buy'] = 			GOALTYPES['collect']
GOALTYPES['gather'] = 		GOALTYPES['collect']
GOALTYPES['collect'] = 		{ parse = GOALTYPES['_item'].parse, }
-- Kill: finish on that named death (EVENT_COMBAT_EVENT), one current step at a
-- time — even when a shared |q only flips after every enemy is dead (Baunekyn /
-- Defend Lyris Titanborn). Journal alone must not hold the first step open.
GOALTYPES['kill'] = {
	parse = GOALTYPES['_item'].parse,
	iscompletable = function(self)
		return true
	end,
	iscomplete = function(self)
		if CGV.Features and CGV.Features.IsKillGoalFinished
			and CGV.Features:IsKillGoalFinished(self) then
			return true, true
		end
		if self.kill_done then return true, true end
		return false, true
	end,
}
GOALTYPES['wayshrine'] = 	{ parse = function(self,params,_,_)

								local mapid, map = string.match(params,"([^/]+)/([^/]+)")

								if tonumber(mapid) then
									self.wayshrine_zoneid = tonumber(mapid)
									self.wayshrine = map
								elseif mapid then -- string
									self.wayshrine_zoneid = CGV.Pointer.Zones[mapid] and CGV.Pointer.Zones[mapid].id
									self.wayshrine = map
								else
									self.wayshrine = params
								end
								-- Guide lines are "wayshrine Rampart Camp" — strip a trailing
								-- " Wayshrine" so we don't search/display "… Wayshrine Wayshrine".
								if self.wayshrine then
									self.wayshrine = tostring(self.wayshrine)
										:gsub("%s+[Ww]ayshrine%s*$", "")
										:match("^%s*(.-)%s*$")
								end
							end,

							iscomplete = function(self)

							local function NormalizePOIName(s)
								s = tostring(s or "")
									:gsub("|c%x%x%x%x%x%x", "")
									:gsub("|r", "")
									:gsub("^%s*[Tt]he%s+", "")
									:gsub("%s+[Ww]ayshrine%s*$", "")
									:match("^%s*(.-)%s*$") or ""
								return s:lower()
							end

							local function IsShrinePOI(zid, i, text)
								if IsPOIWayshrine and IsPOIWayshrine(zid, i) then return true end
								return tostring(text or ""):lower():find("wayshrine", 1, true) ~= nil
							end

							-- Invalidate a cached city/place POI (Mistral / Firsthold) so we
							-- re-bind to the real … Wayshrine pin.
							if self.wayshrine_zoneid and self.wayshrine_POIIndex
								and self.wayshrine_POIIndex > 0 then
								local cached = GetPOIInfo(self.wayshrine_zoneid, self.wayshrine_POIIndex)
								if cached and cached ~= "" and not IsShrinePOI(self.wayshrine_zoneid, self.wayshrine_POIIndex, cached) then
									self.wayshrine_POIIndex = nil
									self._wayshrine_next_try = nil
								end
							end

							-- Retry lookup if we never found a POI (0) or timed out.
							local needSearch = not self.wayshrine_POIIndex
								or self.wayshrine_POIIndex == 0
							local now = _G.GetFrameTimeSeconds and _G.GetFrameTimeSeconds()
							if needSearch and self._wayshrine_next_try and now
								and now < self._wayshrine_next_try then
								needSearch = false
							end

							if needSearch then
								self.wayshrine_POIIndex = nil

								local want = NormalizePOIName(self.wayshrine)
								local function NameMatches(poiText)
									local got = NormalizePOIName(poiText)
									if got == "" or want == "" then return false end
									if got == want then return true end
									if got:sub(1, #want) == want then return true end
									if want:sub(1, #got) == got then return true end
									local raw = tostring(poiText or "")
									local fb, fi = zo_plainstrfind(raw, self.wayshrine)
									return fb and fi == 1
								end

								-- Pass 1: shrine pins only. Pass 2: exact place-name fallback.
								-- Bare "Mistral"/"Firsthold" city POIs must not win over Wayshrine.
								local function TryZone(zid, shrineOnly)
									if not zid or zid <= 0 then return end
									local num = GetNumPOIs(zid)
									if not num or num < 1 then return end
									for i = 1, num do
										local text = GetPOIInfo(zid, i)
										if text and text ~= "" and NameMatches(text) then
											local flagged = IsShrinePOI(zid, i, text)
											if shrineOnly then
												if not flagged then
													-- skip city/place pin
												else
													self.wayshrine_zoneid = zid
													self.wayshrine_POIIndex = i
													if CGV.db.profile.debug_wayshrines then
														CGV:Debug("Found wayshrine '%s' zone %d POI %d (%s).",
															self.wayshrine, zid, i, text)
													end
													return true
												end
											else
												local exact = NormalizePOIName(text) == want
												if flagged or exact then
													self.wayshrine_zoneid = zid
													self.wayshrine_POIIndex = i
													if CGV.db.profile.debug_wayshrines then
														CGV:Debug("Found wayshrine '%s' zone %d POI %d (%s) [fallback].",
															self.wayshrine, zid, i, text)
													end
													return true
												end
											end
										end
									end
								end

								local function Search(shrineOnly)
									local curZ = _G.GetCurrentMapZoneIndex and _G.GetCurrentMapZoneIndex()
									if TryZone(curZ, shrineOnly) then return true end
									if self.wayshrine_zoneid and TryZone(self.wayshrine_zoneid, shrineOnly) then
										return true
									end
									for zid = 1, 2000 do
										if zid ~= curZ and zid ~= self.wayshrine_zoneid then
											if TryZone(zid, shrineOnly) then return true end
										end
									end
								end

								if not Search(true) then
									Search(false)
								end

								if not self.wayshrine_POIIndex then
									CGV:Debug("Wayshrine '%s' not found (will retry).", tostring(self.wayshrine))
									self.wayshrine_POIIndex = 0
									if _G.GetFrameTimeSeconds then
										self._wayshrine_next_try = _G.GetFrameTimeSeconds() + 5
									end
								end
							end

							if not self.wayshrine_zoneid or not self.wayshrine_POIIndex or self.wayshrine_POIIndex == 0 then
								return false, false
							end

							local poiX,poiY,typ,_ = GetPOIMapInfo( self.wayshrine_zoneid, self.wayshrine_POIIndex, true ) --true=truthful call! don't be fooled by our own Pointer.lua and its foglight!

							-- Discovered/unlocked pin → permanent green (known across the zone).
							if typ == MAP_PIN_TYPE_POI_COMPLETE then
								return true,true
							end

							-- Undiscovered: complete only when standing on the shrine pad
							-- (pin lag after walk-up). Also match FastTravel node coords when
							-- POI map space differs from the current submap (mistral_base).
							local nearOn = not (CGV.db and CGV.db.profile and CGV.db.profile.wayshrine_nearby == false)
							if nearOn and GetMapPlayerPosition then
								local px, py = GetMapPlayerPosition("player")
								-- Pad radius: on the shrine, not zone-wide (0.018 was too loose).
								local pad2 = 0.0035 * 0.0035
								if px and py and poiX and poiY then
									local dx, dy = px - poiX, py - poiY
									if (dx * dx + dy * dy) <= pad2 then
										return true, true
									end
								end
								-- FastTravel node pad (same-map normalized coords).
								local getInfo = _G.GetFastTravelNodeInfo
								local num = _G.GetNumFastTravelNodes and _G.GetNumFastTravelNodes() or 0
								local want = NormalizePOIName(self.wayshrine)
								if getInfo and num > 0 and px and py and want ~= "" then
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
												local n = NormalizePOIName(name)
												if n == want or n:sub(1, #want) == want or want:sub(1, #n) == n then
													local dx, dy = px - x, py - y
													if (dx * dx + dy * dy) <= pad2 then
														return true, true
													end
												end
											end
										end
									end
								end
							end

							return false,self.wayshrine_POIIndex > 0
						end,
						}

-- Restored from pre-0033950 (guides rarely use the bare command; `'Learn _X_ Skill`
-- text goals are handled in Features). Completes when that ability is purchased.
GOALTYPES['learnskill'] = {
	parse = function(self, params)
		self.skillname = params
	end,
	iscompletable = function()
		return true
	end,
	iscomplete = function(self)
		if CGV.Features and CGV.Features.IsLearnSkillFinished
			and CGV.Features:IsLearnSkillFinished(self) then
			return true, true
		end
		return false, true
	end,
}

GOALTYPES['Use'] = {
	parse = GOALTYPES['_item'].parse,
}

GOALTYPES['Examine'] = {
	parse = GOALTYPES['_item'].parse,
}

GOALTYPES['accept'] = {
	parse = function(self,params)
		if not params then
			return "no quest parameter"
		end
		self.quest = ParseId(params)  -- legacy. Get rid of the ID.

		if not self.quest then
			return "no quest parameter"
		end
	end,
	iscomplete = function(self)
		return (CGV.Quests:HasQuest(self.quest) or CGV.Quests:IsQuestComplete(self.quest)) , true
	end,
}

GOALTYPES['turnin'] = {
	parse = GOALTYPES['accept'].parse,
	iscomplete = function(self)
		local completed = CGV.Quests:IsQuestComplete(self.quest)
		local hasQuest = CGV.Quests:HasQuest(self.quest)
		return completed,hasQuest
	end,
}

GOALTYPES['talk'] = {
	parse = function(self,params)
		self.npc,self.npcid = ParseId(params)
		if not self.npc and not self.npcid then
			return "no npc"
		end
	end,
}

GOALTYPES['equip'] = {
	parse = GOALTYPES['_item'].parse,
}

GOALTYPES['confirm'] = {
	parse = function(self,params)
		self.action = self.action or "confirm"
		self.always = (params == "always")
	end,
	iscomplete = function(self)
		local complete = not not self.clicked
		return complete,true
	end,
	onclick = function(self)
		-- Confirm hyperlink: mark clicked, then switch guides live (no ReloadUI).
		self.clicked = true
		if self.nextreload then
			local raw = self.nextreload
			local title = CGV:SanitizeGuideTitle(raw)
			-- Remember Full vs MQO when the player picks from a fork (e.g. end of Wailing Prison).
			if CGV.SetGuideStylePreference then
				if title:find("Main Quests Only", 1, true) then
					CGV:SetGuideStylePreference("mqo")
				elseif tostring(raw):find("Leveling Guides", 1, true)
					or (title:match("^LEVELING/")
						and not title:find("Cyrodiil", 1, true)
						and not title:find("Wailing Prison", 1, true)) then
					CGV:SetGuideStylePreference("full")
				end
			end
			CGV:SetGuide(title, 1)
			return true -- halt auto next-step; SetGuide already loaded the guide
		end
	end,
}

GOALTYPES['lorebook'] = {
	parse = function(self,params,_,_)
		if not params then
			return "no lorebook parameter"
		end
		local _,cat,col,book = params:match("^(.-)(%d+)/(%d+)/(%d+)$")
		self.lorebook_cat = tonumber(cat)
		self.lorebook_col = tonumber(col)
		self.lorebook_book = tonumber(book)

		if not self.lorebook_book then
			return "no lorebook cat/col/book parameter"
		end
	end,
	iscomplete = function(self)
		local _,_,known = GetLoreBookInfo(self.lorebook_cat,self.lorebook_col,self.lorebook_book)
		return known , true
	end,
	gettext = function(self)
		local title = GetLoreBookInfo(self.lorebook_cat,self.lorebook_col,self.lorebook_book)
		return L['stepgoal_lorebook']:format(title)
	end
}

GOALTYPES['achieve'] = {
	parse = function(self,params)
		if not params then
			return "no achieve parameter"
		end
		self.achieve_id,self.achieve_crit = params:match("(%d+)/(%d+)$")
		if not self.achieve_crit then
			self.achieve_id = params:match("(%d+)$")
		end
		self.achieve_id = tonumber(self.achieve_id)
		self.achieve_crit = tonumber(self.achieve_crit)
		if not self.achieve_id then
			return "no achieve id"
		end
	end,
	iscomplete = function(self,override_achieve_id,override_achieve_crit)
		local aid = override_achieve_id or self.achieve_id
		local crit = override_achieve_crit or self.achieve_crit
		-- Skyshards: achievement criteria are account-wide. Prefer character discovery API
		-- (GetSkyshardDiscoveryStatus) when we can resolve a skyshard id (U52+ helper or skip).
		local GetAchievementCriterionSkyshardId = _G.GetAchievementCriterionSkyshardId
		local GetSkyshardDiscoveryStatus = _G.GetSkyshardDiscoveryStatus
		if crit and GetSkyshardDiscoveryStatus and GetAchievementCriterionSkyshardId then
			local ok, sid = pcall(GetAchievementCriterionSkyshardId, aid, crit)
			if ok and sid and sid > 0 then
				local ok2, status = pcall(GetSkyshardDiscoveryStatus, sid)
				local und = _G.SKYSHARD_DISCOVERY_STATUS_UNDISCOVERED
				if ok2 and status and status ~= 0 and (not und or status ~= und) then
					return true, true
				end
				-- This character has not collected it — ignore account-wide criterion.
				return false, true
			end
		end
		local _,_,_,_,isCompleted,_,_ = GetAchievementInfo(aid)
		if isCompleted or not crit then
			return isCompleted , true
		else
			local _,numcom,numreq = GetAchievementCriterion(aid, crit)
			return numcom == numreq, true, (numcom/zo_max(1,(numreq or 1)))
		end
	end,
	gettext = function(self)
		local name
		if not self.achieve_crit then
			name = GetAchievementInfo(self.achieve_id)
		else
			name = GetAchievementCriterion(self.achieve_id,self.achieve_crit)
		end
		return L['stepgoal_achieve']:format(name)
	end
}

GOALTYPES['text'] = {
	parse = function(self,params)
		-- highlight _text_
		params = params:gsub("_(.-)_","|cffee88%1|r")
		self.text = params
	end,
}


-----------------------------------------
-- GUIDEPROTO FUNCTIONS
-----------------------------------------

function GoalProto:New()
	local goal = {}

	setmetatable(goal,GoalProto_mt)
	return goal
end

-----------------------------------------
-- GOAL CLASS FUNCTIONS
-----------------------------------------

function Goal:GetQuest()
	if not self.quest then return end
	return CGV.Quests:GetQuest(self.quest)
end

function Goal:GetQuestGoalStatus()
	if not self.quest then
		return false,"no quest"
	end
	return CGV.Quests:GetCompletionStatus(self.quest,self.questcondtxt)
end

function Goal:GetQuestGoalCounts()
	-- Use Heart of Anumaril |count 1, 2, or 3: show the journal hint
	-- "Absorb Ukaezai's Essence with the Heart" as (0/3) .. (3/3).
	if CGV.Features and CGV.Features.IsHeartUseCountGoal
		and CGV.Features:IsHeartUseCountGoal(self)
		and CGV.Features.HeartEssenceHintCounts then
		local curv, maxv = CGV.Features:HeartEssenceHintCounts(self)
		return curv or 0, maxv or (self.count or 3), nil
	end

	-- Named Collect + |count N (Red Crystal 0/2): local pickup tally — journal
	-- hint stays 0/1 and never ticks.
	if CGV.Features and CGV.Features.IsNamedCollectGoal
		and CGV.Features:IsNamedCollectGoal(self)
		and self.count and self.count > 1 then
		local goalcountnow = CGV.Features:GetNamedCollectHave(self)
		local goalcountneeded = CGV.Features:GetNamedCollectNeed(self)
		local remaining = goalcountneeded - goalcountnow
		if remaining <= 0 then remaining = goalcountneeded end
		return goalcountnow, goalcountneeded, remaining
	end

	local _,_,expl,curv,maxv,_ = self:GetQuestGoalStatus()

	if expl ~= "cond completion" then return end
	if not curv then return end

	local goalcountnow,goalcountneeded,remaining

	goalcountnow = curv or 0
	goalcountneeded = min(self.count or 9999,maxv or 9999)	-- If limit is < maxvalue then prefer that to allow guide to dictate only collecting a certain number in a single area.
	remaining = goalcountneeded-goalcountnow

	if remaining <= 0 then
		remaining = goalcountneeded
	end
	if goalcountneeded == 1 then
		remaining = nil
	end	-- If we only need 1 then don't need to explictly show a number. Nil this out to not show a num

	return goalcountnow,goalcountneeded,remaining
end

function Goal:GetText()
	local GOALTYPE = GOALTYPES[self.action]
	local text = "?"
	local progtext
	local _done
	local complete,ext
	local goalcountnow,goalcountneeded,remaining
	local base, data

	if self.quest then	-- Is there a quest to go with this step?
		goalcountnow,goalcountneeded,remaining = self:GetQuestGoalCounts()
	elseif CGV.Features and CGV.Features.IsHeartUseCountGoal
		and CGV.Features:IsHeartUseCountGoal(self) then
		goalcountnow,goalcountneeded,remaining = self:GetQuestGoalCounts()
	end

	complete,ext = self:IsComplete()

	_done = complete and "_done" or ""

	if self.text then
		-- Scriptable goal text: {expr} and nested {cond??true::false}.
		-- Brace matching (not [^}]- gsub) so inner ternaries work.
		if not self.textsubs then
			self.textsubs = {}
		end
		local textsubs = self.textsubs
		local guide = self.parentStep and self.parentStep.parentGuide
		local step = self.parentStep

		local function cache_get(key, builder)
			local f = textsubs[key]
			if f == nil then
				f = builder()
				textsubs[key] = f
			end
			return f
		end

		local function run_cached(f)
			if type(f) == "function" then
				CGV.Parser.ConditionEnv._SetLocal(guide, step, self)
				return tostring(f())
			end
			return tostring(f)
		end

		local expand

		local function eval_brace(content)
			local qpos = FindTopLevel(content, "??", 1)
			local cpos = qpos and FindTopLevel(content, "::", qpos + 2)
			if qpos and cpos then
				local condcode = content:sub(1, qpos - 1)
				local a = content:sub(qpos + 2, cpos - 1)
				local b = content:sub(cpos + 2)
				local f = cache_get("T:" .. content, function()
					local condfun, err = zo_loadstring(condcode:find("return") and condcode or "return " .. condcode)
					if not condfun then
						return "(" .. tostring(err) .. ")"
					end
					setfenv(condfun, CGV.Parser.ConditionEnv)
					return function()
						CGV.Parser.ConditionEnv._SetLocal(guide, step, self)
						if condfun() then
							return expand(a)
						else
							return expand(b)
						end
					end
				end)
				return run_cached(f)
			end

			local f = cache_get("S:" .. content, function()
				local fun, err = zo_loadstring(content:find("return") and content or "return " .. content)
				if fun then
					setfenv(fun, CGV.Parser.ConditionEnv)
					return fun
				end
				return "(" .. tostring(err) .. ")"
			end)
			return run_cached(f)
		end

		expand = function(s)
			local out = {}
			local i = 1
			local len = #s
			while i <= len do
				local open = s:find("{", i, true)
				if not open then
					out[#out + 1] = s:sub(i)
					break
				end
				if open > i then
					out[#out + 1] = s:sub(i, open - 1)
				end
				local close = MatchBrace(s, open)
				if not close then
					out[#out + 1] = s:sub(open)
					break
				end
				out[#out + 1] = eval_brace(s:sub(open + 1, close - 1))
				i = close + 1
			end
			return table.concat(out)
		end

		text = expand(self.text):gsub("#(%d+)#", COLOR_COUNT(remaining))

	elseif self.action == "tip" then
		text = self.tooltip

	elseif self.action == "accept" then
		base = L["stepgoal_accept".._done]
		data = COLOR_QUEST(L["questtitle"]:format(self.quest or "?quest?"))

	elseif self.action == "turnin" then
		base = L["stepgoal_turnin".._done]
		data = COLOR_QUEST(L["questtitle"]:format(self.quest or "?quest?"))

	elseif self.action == "talk" then
		base = L["stepgoal_talk".._done]
		data = COLOR_NPC(self.npc)

	elseif self.action == "kill" then
		base = L["stepgoal_kill".._done]
		-- Savage Book stays on the kill line in the hostile nameplate color
		-- so the red names on the floor are the obvious target. One death
		-- still finishes only this step.
		local killName = tostring(self.target or "")
		if killName:lower():find("savage book", 1, true) then
			local r, g, b = 1, 0.25, 0.25
			local getColor = _G.GetInterfaceColor
			local plate = _G.INTERFACE_COLOR_TYPE_NAME_PLATE
			local hostile = _G.UNIT_NAMEPLATE_COLOR_HOSTILE or _G.UNIT_REACTION_COLOR_HOSTILE
			if getColor and plate and hostile then
				local ok, cr, cg, cb = pcall(getColor, plate, hostile)
				if ok and type(cr) == "number" and type(cg) == "number" and type(cb) == "number" then
					r, g, b = cr, cg, cb
				end
			end
			data = ("|c%02x%02x%02x%s|r"):format(
				math.floor(r * 255 + 0.5),
				math.floor(g * 255 + 0.5),
				math.floor(b * 255 + 0.5),
				killName)
		else
			data = COLOR_NPC(self.target)
		end

	elseif self.action == "confirm" then
		text = L["stepgoal_confirm"]

	elseif self.action == "wayshrine" then
		base = L["stepgoal_wayshrine".._done]
		data = COLOR_NPC(self.wayshrine)

	elseif self.action == "goto" then
		local curZone = _G.GetMapName()
		local mapname = CGV.Pointer.Zones[self.map] and CGV.Pointer.Zones[self.map].name or self.map or curZone.."(?)"

		if mapname ~= curZone then
			if self.x and self.y then -- different map
				text = COLOR_LOC(L['map_coords']:format(CGV.Utils.Delocalize(mapname),self.x * 100,self.y * 100)) -- and coords
			else
				text = COLOR_LOC(CGV.Utils.Delocalize(mapname))	-- just the map
			end
		else
			if self.x and self.y then
				text = COLOR_LOC(L['coords']:format(self.x*100,self.y * 100)) -- same map
			else
				text = COLOR_LOC(CGV.Utils.Delocalize(mapname))	-- just the map
			end
		end
		if self.waytitle then
			text = self.waytitle.." ("..text..")"
		end
		text = ( L["stepgoal_goto"]):format( text )
	end

	if base and data then
		local num = remaining or self.count
		if num and num > 1 then
			data = num .. " " .. data
		end
		text = base:format(data)
	end

	if text == "?" and GOALTYPE.gettext then
		text = GOALTYPE.gettext(self)
	end

	if text == "?" and L["stepgoal_"..self.action] then  -- fallback: just plain text in L
		text = L["stepgoal_"..self.action]
	end

	-- Add the indent!
	local indent = INDENT:rep(self.indent or 0)
	text = text and indent..text

	-- apply the (2/4) totals now, or not
	if goalcountnow and goalcountneeded and goalcountneeded>0 then
		progtext=L["completion_goal"]:format(goalcountnow,goalcountneeded)
	end

	if progtext then
		local col1,col2

		if complete then
			col1,col2 = "",""
		elseif ext then
			col1,col2 = " |cffbbbb","|r"
		else
			col1,col2 = " |caaaaaa","|r"
		end

		text = text .. col1 .. progtext .. col2
	end

	return text
end

function Goal:tostring()
	return self:GetText()
end

function Goal:GetTipText()
	if not self.tooltip then return end
	local indent = INDENT:rep(self.indent or 0)
	local text = indent..COLOR_TIP(self.tooltip)

	return text
end

function Goal:IsVisible()
	if self.hidden then return false end
	if self.condition_visible then
		if self.condition_visible_raw == "default" then
			-- oo, special case: show this only if no others are visible!
			for _,goal in ipairs(self.parentStep.goals) do
				if goal ~= self and goal.condition_visible and goal:IsVisible() then return false end
			end
			return true
		else
			CGV.Parser.ConditionEnv._SetLocal(self.parentStep.parentGuide,self.parentStep,self)
			local ok,ret = pcall(self.condition_visible)
			if ok then
				return ret
			else
				CGV:Error("Error in step %s, goal %s, only if %s: %s", self.parentStep.num, self.num, self.condition_visible_raw or "", ret:gsub("\n.*",""))
			end
		end
	end
	if self.requirement then
		return CGV.Utils.RaceClassMatch(self.requirement)
	end
	return true
end

-- returns: true = complete, false = incomplete
-- second return: true = completable, false = incompletable
function Goal:IsComplete()
	-- is now a wrapper for sticky reasons.
	if self.sticky_complete then
		return true,true
	end
	local iscomplete,ispossible,v1,v2,v3 = self:IsCompleteCheck()
	if iscomplete and self.sticky then
		self.sticky_complete=true
	end
	if self:IsCompletable() then
		if iscomplete and not self.was_complete then
			self:OnComplete()
		elseif not iscomplete and self.was_complete then
			self:OnDiscomplete()
		end
		self.was_complete=iscomplete
	end

	if self.map then
		self:CheckVisited()
	end

	return iscomplete,ispossible,v1,v2,v3
end

function Goal:OnComplete()
	if self.parentStep.current_waypoint_goal == self.num then
		CGV.Pointer:CycleWaypoint(1,"no cycle")
	end
end

function Goal:OnDiscomplete()
end

function Goal:CheckVisited()
	if self.map then
		if self.status == "incomplete" then return end
		local isvisited = GOALTYPES['goto'].iscomplete(self)  -- "test as if it's a goto step"
		if isvisited and not self.was_visited then
			self:OnVisited()
		elseif not isvisited and self.was_visited then
			self:OnDevisited()
		end
		self.was_visited=isvisited
	end
end

function Goal:OnVisited()
	self.parentStep.current_waypoint_goal = self.num
	CGV.Pointer:CycleWaypoint(1,"no cycle")
end

function Goal:OnDevisited()
end

function Goal:IsCompleteCheck()
	-- If the quest is complete then all related goals are complete.
	local iscomplete,ispossible,explanation,curv,maxv,debugs

	-- Travel FIRST: greens only on arrival (FastTravel / wayshrine pad), never from
	-- map-open or live |q alone. Paired Open Map + wayshrine Use stay optional.
	-- Boat Travel is separate (use-on-interact). Speed-past when |q already done.
	local isTravel = CGV.Features and CGV.Features.IsTravelGoal
		and CGV.Features:IsTravelGoal(self)
	local isBoat = CGV.Features and CGV.Features.IsBoatGoal
		and CGV.Features:IsBoatGoal(self)
	if isTravel then
		CGV.Features:MarkSiblingOpenMapsOptional(self)
		CGV.Features:MarkSiblingPlainUsesOptional(self)
		if self.travel_arrived or CGV.Features:TryTravelComplete(self) then
			return true, true
		end
		-- Guide/journal already past this |q → skip without waiting for arrival.
		if CGV.Features:QuestGoalShouldSpeedPast(self) then
			return "past", true
		end
		-- Do not fall into the |q loop — arrival only while the step is still open.
		return false, true
	elseif isBoat then
		-- `'Travel _Rowboat_` / `'Use _Boat to Skywatch_`: Use/Travel/Board press only.
		if self.interact_assist_done or (CGV.Features.IsBoatGoalFinished
			and CGV.Features:IsBoatGoalFinished(self)) then
			return true, true
		end
		CGV.Features:TryArmBoatGoal(self)
		if CGV.Features:QuestGoalShouldSpeedPast(self) then
			return "past", true
		end
		return false, true
	elseif CGV.Features and CGV.Features.IsOpenMapGoal and CGV.Features:IsOpenMapGoal(self) then
		-- Paired with Travel: never green first (even before Travel's MarkSibling runs).
		if CGV.Features.IsTravelPairedOpenMap and CGV.Features:IsTravelPairedOpenMap(self) then
			self.optional = true
			if CGV.Features.TryTravelPairedOpenMapPast
				and CGV.Features:TryTravelPairedOpenMapPast(self) then
				return "past", true
			end
			return false, true
		end
		if CGV.Features:TryTravelComplete(self) then
			return true, true
		end
		if CGV.Features:QuestGoalShouldSpeedPast(self) then
			return "past", true
		end
		return false, true
	elseif CGV.Features and CGV.Features.IsTravelPairedPlainUse
		and CGV.Features:IsTravelPairedPlainUse(self) then
		-- `'Use _Vulkhel Guard_` next to Travel: never greens on walk-up / Use press.
		if CGV.Features:TryTravelPairedUsePast(self) then
			return "past", true
		end
		return false, true
	end

	-- Alliance War Enter Campaign (Cyrodiil Tutorial): complete on arrival in
	-- Cyrodiil so Press L / Choose Home / Enter Campaign do not hang for a
	-- manual skip after a successful campaign teleport.
	if CGV.Features and CGV.Features.IsCampaignEnterFinished
		and CGV.Features:IsCampaignEnterFinished(self) then
		return true, true
	end

	-- `'Learn _Persuasive Will_ Skill` / Intimidating Presence: purchased only.
	-- Without this, text+goto steps look impossible and skipimpossible advances
	-- before the player opens the Skills window.
	if CGV.Features and CGV.Features.IsLearnSkillGoal
		and CGV.Features:IsLearnSkillGoal(self) then
		if CGV.Features:IsLearnSkillFinished(self) then
			return true, true
		end
		return false, true
	end

	-- Examine/Take + |lorebook Title/cat/col/book (Creator emits the same ids):
	-- complete when THAT book is known. Must run before the shared |q loop so a
	-- multi-object condition coded as (0/1) does not hold every lorebook step
	-- open until the journal finally flips. Unique cat/col/book — no proximity.
	-- Examine without |lorebook is unchanged (journal / Named Examine rules below).
	if self.lorebook_book and GOALTYPES['lorebook'] and GOALTYPES['lorebook'].iscomplete then
		local loreDone = GOALTYPES['lorebook'].iscomplete(self)
		if loreDone then
			return true, true
		end
	end

	-- Use Heart of Anumaril |count 1, 2, or 3: advance when the journal hint
	-- Absorb Ukaezai's Essence with the Heart reaches this step's count.
	-- Stay on this Use until then. Not a checked objective. Kill steps are
	-- not this path.
	if CGV.Features and CGV.Features.IsHeartUseCountGoal
		and CGV.Features:IsHeartUseCountGoal(self) then
		CGV.Features:TryArmHeartUseCount(self)
		if CGV.Features:HeartUseCountReached(self) then
			return true, true
		end
		if self.quest and CGV.Quests and CGV.Quests.IsQuestComplete
			and CGV.Quests:IsQuestComplete(self.quest) then
			return "past", true
		end
		return false, true
	end

	if self.condition_complete then
		CGV.Parser.ConditionEnv._SetLocal(self.parentStep.parentGuide, self.parentStep, self)
		local ok,iscomplete = pcall(self.condition_complete)
		if ok then
			if iscomplete then
				return true,true
			else
				-- fall through!
			end
		else
			CGV:Error("Error in step %s, goal %s, complete if %s: %s", self.parentStep.num, self.num, self.condition_complete_raw or "", iscomplete:gsub("\n.*",""))
		end
	end

	-- |opt + |q hint: complete when the journal condition completes/ticks, or when
	-- the hint vanishes after we saw it (quest advanced/dropped). Not-yet-taken
	-- stays possible (not gray). Used by Talk/Kill |opt and the shared |q loop.
	local function OptionalHintStatus()
		if not self.optional or not self.quest then return nil end
		local qdone, qposs, qwhy, curv = CGV.Quests:GetCompletionStatus(self.quest, self.questcondtxt)
		if qdone and (qwhy == "cond completion" or qwhy == "cond recently completed"
			or qwhy == "step completion" or qwhy == "quest complete" or qwhy == "past stage") then
			if qwhy == "quest complete" or qwhy == "past stage" then return "past" end
			return "done"
		end
		if qposs and (qwhy == "cond completion" or qwhy == "step completion"
			or qwhy == "step overrides cond") then
			if self._opt_q_baseline == nil then
				self._opt_q_baseline = (curv ~= nil) and curv or true
			elseif type(self._opt_q_baseline) == "number" and curv and curv > self._opt_q_baseline then
				return "done"
			end
		end
		-- Saw the hint earlier; condition gone / unmatched / quest left journal.
		if self._opt_q_baseline ~= nil
			and (qwhy == "no step matched" or qwhy == "not in journal" or not qposs) then
			return "done"
		end
		return "stay"
	end

	-- Kill: Savage Book stays until one fragment dies after that step is
	-- current. Defeat Ukaezai stays open until the quest ends, so that row
	-- must not finish him. His named death, boss-bar health at 0, or the
	-- Absorb banner does. His fades do not, and they do not count as a book.
	if self.action == "kill" then
		if CGV.Features and CGV.Features.IsKillGoalFinished
			and CGV.Features:IsKillGoalFinished(self) then
			return true, true
		end
		if self.kill_done then return true, true end
		if self.optional and self.quest then
			local opt = OptionalHintStatus()
			if opt == "done" or opt == "past" then return opt == "past" and "past" or true, true end
			return false, true
		end
		if self.quest and CGV.Quests and CGV.Quests.IsQuestComplete
			and CGV.Quests:IsQuestComplete(self.quest) then
			return "past", true
		end
		local target = (self.target or ""):lower()
		local bare = target:find("savage book", 1, true) ~= nil
			or not self.questcondtxt or self.questcondtxt == ""
		-- Defeat Ukaezai does not check off until the quest is over.
		local ukaezai = target:find("ukaezai", 1, true) ~= nil
		if not bare and not ukaezai and self.quest and self.questcondtxt
			and CGV.Quests and CGV.Quests.ClassifyQuestCond then
			local state = CGV.Quests:ClassifyQuestCond(self.quest, self.questcondtxt)
			if state == "live_complete" then
				return true, true
			end
			if state == "quest_done" then
				return "past", true
			end
		end
		return false, true
	end

	-- Talk: greens on CHATTER_END after a real conversation arm (talk_done), or when
	-- this step's live |q condition actually completes. Never from "cond recently
	-- completed" (first Talk Norion earlier in Ensuring Security) and never from
	-- Take/loot stand-up chatter (Features suppress + conversation-only arm).
	-- |opt Talk+|q also greens when that optional hint completes or vanishes.
	if self.action == "talk" then
		if self.talk_done then return true, true end
		if CGV.Features and CGV.Features.IsTalkGoalFinished
			and CGV.Features:IsTalkGoalFinished(self) then
			return true, true
		end
		if self.optional and self.quest then
			local opt = OptionalHintStatus()
			if opt == "done" or opt == "past" then return opt == "past" and "past" or true, true end
			return false, true
		end
		if self.quest then
			local qdone, _, qwhy = CGV.Quests:GetCompletionStatus(self.quest, self.questcondtxt)
			if qdone and (qwhy == "quest complete" or qwhy == "past stage") then
				if not self._talk_finish_noted and CGV.Features and CGV.Features.NoteTalkFinish then
					self._talk_finish_noted = true
					CGV.Features:NoteTalkFinish(self, "journal "..tostring(qwhy))
				end
				return "past", true
			end
			-- Live |q tick only (Talk to Advisor Norion after the real talk).
			-- Not "cond recently completed" — that is the earlier Talk reuse.
			if qdone and qwhy == "cond completion" then
				if not self._talk_finish_noted and CGV.Features and CGV.Features.NoteTalkFinish then
					self._talk_finish_noted = true
					CGV.Features:NoteTalkFinish(self, "journal cond completion")
				end
				return true, true
			end
		end
		return false, true
	end

	-- Hide: finish on leave-hideyhole / eavesdrop end after a real arm, or matching
	-- journal after arm. Never from Examine / journal alone (Stake Out skip).
	local isHide = CGV.Features and CGV.Features.IsHideGoal
		and CGV.Features:IsHideGoal(self)
	if isHide then
		if self.hide_done then return true, true end
		if CGV.Features.IsHideGoalFinished and CGV.Features:IsHideGoalFinished(self) then
			return true, true
		end
		CGV.Features:PollHideState()
		if self.hide_done then return true, true end
		if self.quest then
			local qdone, _, qwhy = CGV.Quests:GetCompletionStatus(self.quest, self.questcondtxt)
			-- Whole quest only without a hide arm — never cond recently / past stage alone.
			if qdone and qwhy == "quest complete" then
				return "past", true
			end
			-- Matching journal after a real hide arm (eavesdrop done).
			if self._hide_armed and qdone
				and (qwhy == "cond completion" or qwhy == "cond recently completed"
					or qwhy == "step completion") then
				self.hide_done = true
				return true, true
			end
		end
		return false, true
	end

	-- Named Examine (Spider Ward / Wood Elf Worker / Lanath's Journal): finish on
	-- CLIENT_INTERACT. After Examine, |q text like "Spider Ward" often leaves the
	-- journal → gray (impossible) instead of green; interact_assist_done wins first
	-- for |opt / no-|q. Non-|opt Examine+|q (Scorpion Ward / Disrupt the Temple
	-- Wards): journal owns completion — do not green on interact while |q is open.
	-- Exception (narrow): Honor of the Queen Examine Wood Elf Worker |q Search the
	-- Ancient Ruins — journal stays live incomplete (Broken Cart); Examine opens a
	-- dialogue, so interact/CHATTER force-completes THIS step only (Talk-like).
	-- No-|q Examine must stay incomplete (not fall through) or skipimpossible /
	-- "passive" status auto-skips the step and blocks stepping back onto it.
	local namedExamine = CGV.Features and CGV.Features.IsNamedExamineGoal
		and CGV.Features:IsNamedExamineGoal(self)
	local ancientRuinsExamine = namedExamine and CGV.Features.IsSearchAncientRuinsExamineGoal
		and CGV.Features:IsSearchAncientRuinsExamineGoal(self)
	if namedExamine then
		if self.interact_assist_done then
			if self.optional or not self.quest or ancientRuinsExamine then
				return true, true
			end
			-- else fall through to the |q loop below
		else
			CGV.Features:TryArmNamedExamine(self)
			if self.optional or not self.quest then
				return false, true
			end
			-- Ancient Ruins: stay orange while quest is still open (journal stays
			-- live-incomplete for Broken Cart; interact/CHATTER owns THIS step).
			-- Whole-quest done / turned in must still fall through to |q → past
			-- (do not block catch-up when far from the goto).
			if ancientRuinsExamine then
				local questDone = CGV.Quests and CGV.Quests.IsQuestComplete
					and CGV.Quests:IsQuestComplete(self.quest)
				if not questDone then
					return false, true
				end
				-- quest complete: fall through to |q loop below
			end
		end
	end

	-- Named Activate (Moons / Scarab Seal): finish on CLIENT_INTERACT even when a
	-- shared |q is still 0/1. Live journal "complete" must NOT green without
	-- interact (second Scarab Seal after the first). Catch-up past/quest-complete
	-- / recently-completed still allowed in the |q loop below.
	local namedActivate = CGV.Features and CGV.Features.IsNamedActivateGoal
		and CGV.Features:IsNamedActivateGoal(self)
	if namedActivate then
		if self.interact_assist_done then return true, true end
		CGV.Features:TryArmNamedActivate(self)
	end

	-- Named Destroy (Guardian Crystal): same — interact greens THIS step; no live
	-- journal-green without interact. Catch-up past still allowed below.
	local namedDestroy = CGV.Features and CGV.Features.IsNamedDestroyGoal
		and CGV.Features:IsNamedDestroyGoal(self)
	if namedDestroy then
		if self.interact_assist_done then return true, true end
		CGV.Features:TryArmNamedDestroy(self)
	end

	-- Named Search (Worm Cultist bodies): same — interact + nearest goto; no live
	-- journal-green without interact.
	local namedSearch = CGV.Features and CGV.Features.IsNamedSearchGoal
		and CGV.Features:IsNamedSearchGoal(self)
	if namedSearch then
		if self.interact_assist_done then return true, true end
		CGV.Features:TryArmNamedSearch(self)
	end

	-- Named Take: non-|opt can still finish on CLIENT_INTERACT. |opt Take+|q uses
	-- journal complete/vanish only (same class as |opt Use/Collect — not doors).
	local namedTake = CGV.Features and CGV.Features.IsNamedTakeGoal
		and CGV.Features:IsNamedTakeGoal(self)
	local takeInteract = namedTake and not self.optional
	if takeInteract then
		if self.interact_assist_done then return true, true end
		CGV.Features:TryArmNamedTake(self)
	end

	-- Simply Misplaced Collect Fork |q Retrieve the Fork: journal can stay
	-- live-incomplete while "The Fork of Horripilation" is already held.
	-- Narrow held-item green — not Named Collect, not Rashomta/Essences.
	if CGV.Features and CGV.Features.IsRetrieveForkHeld
		and CGV.Features:IsRetrieveForkHeld(self) then
		do
			local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
			if p and p.debug then
				d("|cfd5b02CGESO:|r Fork held: Retrieve the Fork complete via quest tool")
			end
		end
		return true, true
	end

	-- Steps 81/85: Collect Rashomta's / Scorpion's Essence — journal often never
	-- lists "Collect … Essence"; complete when held / pickup noted / interact.
	-- Do NOT past on later Spider/Scorpion Seal alone (Seal appears after kill
	-- before the ground loot is picked up).
	if CGV.Features and CGV.Features.IsNamedBossEssenceCollectGoal
		and CGV.Features:IsNamedBossEssenceCollectGoal(self) then
		if CGV.Features.IsBossEssenceComplete and CGV.Features:IsBossEssenceComplete(self) then
			do
				local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
				if p and p.debug then
					d("|cfd5b02CGESO:|r Boss essence held: complete via quest tool/pickup")
				end
			end
			return true, true
		end
	end

	-- Regex multi-batch Collect Essences (|q .../.*Collect Essence.*) only —
	-- NOT Rashomta/Sahdina named boss essences (steps 81/85).
	local function IsRegexBatchEssenceGoal(goal)
		local label = (goal.text or ""):lower()
		local cond = goal.questcondtxt or ""
		local cl = cond:lower()
		if not label:find("collect", 1, true) then return false end
		if not cond:find(".*", 1, true) then return false end
		if not cl:find("essence", 1, true) then return false end
		if cl:find("rashomta", 1, true) or cl:find("sahdina", 1, true)
			or cl:find("scorpion", 1, true) then
			return false
		end
		return true
	end
	-- Plain |q Collect Rashomta's / Scorpion's (Sahdina) Essence — never grey.
	local function IsNamedBossEssenceGoal(goal)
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
			or label:find("scorpion", 1, true)
	end
	-- Regex |q + |count (Deactivate Lens 0/4 hint). Not Named Collect (regex
	-- excluded) and not the step 76 essence batch. The hint is a counter on
	-- the current objective; at max it disappears while the step text stays,
	-- so oldsteps never records it and GetCompletionStatus returns
	-- false,false ("no step matched") — gray. Remember the live tally and
	-- complete when that hint finishes.
	local function IsCountedRegexHintGoal(goal)
		local cond = goal.questcondtxt or ""
		if not cond:find("*", 1, true) then return false end
		if not (goal.count and goal.count > 0) then return false end
		if IsRegexBatchEssenceGoal(goal) or IsNamedBossEssenceGoal(goal) then
			return false
		end
		return true
	end
	local function NamedBossEssenceFromClassify()
		-- Held / pickup already handled above; re-check for |q fallthrough.
		-- Never past on later Seal alone (Seal can be current before loot).
		if CGV.Features and CGV.Features.IsBossEssenceComplete
			and CGV.Features:IsBossEssenceComplete(self) then
			return true, true
		end
		if not (self.quest and CGV.Quests and CGV.Quests.ClassifyQuestCond) then
			return false, true
		end
		local state, curv, maxv = CGV.Quests:ClassifyQuestCond(self.quest, self.questcondtxt)
		-- Only advance on a real Collect-row complete (live or journal past).
		-- not_matched / Seal-current without held tool → stay orange.
		if state == "live_complete" then
			do
				local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
				if p and p.debug then
					d(("|cfd5b02CGESO:|r Boss essence complete: state=%s"):format(tostring(state)))
				end
			end
			return true, true
		end
		-- Whole quest done is catch-up. recently_done is the Seal taking the
		-- tracker while the orb is still on the ground. That is not a pickup.
		if state == "quest_done" then
			do
				local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
				if p and p.debug then
					d(("|cfd5b02CGESO:|r Boss essence past: state=%s cond=%s"):format(
						tostring(state), tostring(self.questcondtxt)))
				end
			end
			return "past", true
		end
		if state == "live_incomplete" then
			return false, true, (maxv and maxv > 0 and curv and (curv / maxv)) or 0
		end
		-- not_matched while Kill still current / essence not held: stay orange.
		-- heldTools lists quest-cache / tool / item names from the check above.
		do
			local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
			if p and p.debug then
				local tools = (CGV.Features and CGV.Features.BossEssenceHeldNames
					and CGV.Features:BossEssenceHeldNames()) or "(none)"
				local blob = tostring(state) .. "|" .. tostring(tools)
				local now = (GetFrameTimeSeconds and GetFrameTimeSeconds()) or 0
				local feat = CGV.Features
				if not feat or blob ~= feat._bossStayBlob or (feat._bossStayAt or 0) + 2 <= now then
					if feat then
						feat._bossStayBlob = blob
						feat._bossStayAt = now
					end
					d(("|cfd5b02CGESO:|r Boss essence stay (not grey): state=%s heldTools=%s"):format(
						tostring(state), tostring(tools)))
				end
			end
		end
		return false, true
	end

	-- Step 76-class ONLY: regex Collect Essences after Scarab Seal #1.
	-- Block batch #1 oldsteps past BEFORE a live 0/4 was seen. Named boss
	-- essences (81/85) never enter this guard.
	if IsRegexBatchEssenceGoal(self) and self.quest
		and CGV.Quests and CGV.Quests.ClassifyQuestCond then
		local step = self.parentStep
		local guide = step and step.parentGuide
		local prevIsSeal = false
		if step and guide and guide.steps and step.num and step.num >= 2 then
			local prev = guide.steps[step.num - 1]
			if prev and prev.goals then
				for i = 1, #prev.goals do
					local t = (prev.goals[i].text or ""):lower()
					if t:find("scarab", 1, true) and t:find("seal", 1, true) then
						prevIsSeal = true
						break
					end
				end
			end
		end
		if prevIsSeal then
			local state, curv, maxv = CGV.Quests:ClassifyQuestCond(self.quest, self.questcondtxt)
			if state == "live_incomplete" or state == "live_complete" then
				self._essenceAfterSealSeenLive = true
			end
			if state == "quest_done" then
				-- whole quest done: allow catch-up past
			elseif state == "live_incomplete" then
				do
					local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
					if p and p.debug then
						d(("|cfd5b02CGESO:|r Essence stay: live incomplete after seal (need 4/4) q=%s %s/%s"):format(
							tostring(self.quest or "?"), tostring(curv), tostring(maxv)))
					end
				end
				return false, true, (maxv and maxv > 0 and curv and (curv / maxv)) or 0
			elseif state == "live_complete" then
				do
					local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
					if p and p.debug then
						d(("|cfd5b02CGESO:|r Essence past: live 4/4 state=%s %s/%s"):format(
							tostring(state), tostring(curv), tostring(maxv)))
					end
				end
			elseif self._essenceAfterSealSeenLive then
				do
					local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
					if p and p.debug then
						d(("|cfd5b02CGESO:|r Essence past: after-seal seen-live then %s"):format(
							tostring(state)))
					end
				end
			else
				do
					local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
					if p and p.debug then
						d(("|cfd5b02CGESO:|r Essence stay: after Scarab Seal (skip-ahead block) state=%s"):format(
							tostring(state)))
					end
				end
				return false, true
			end
			-- Fall through so |q can green/past
		end
	end

	-- Named Collect (Red Crystal): finish on CLIENT_INTERACT even when |q hint
	-- "Collect Red Crystals" stays 0/1. `|count N` uses local pickups (0/N).
	-- Regex Essences stay out of IsNamedCollectGoal. Journal complete still OK.
	local namedCollect = CGV.Features and CGV.Features.IsNamedCollectGoal
		and CGV.Features:IsNamedCollectGoal(self)
	if namedCollect then
		if self.interact_assist_done then return true, true end
		-- Already holding Dwarven Crystals from earlier looting → sync count now.
		if CGV.Features.SyncNamedCollectFromHeld then
			CGV.Features:SyncNamedCollectFromHeld()
			if self.interact_assist_done then return true, true end
		end
		CGV.Features:TryArmNamedCollect(self)
		-- Mid-|count pickups fall through so GetText can show (1/2) etc.
	end

	-- |opt Use+|q (Inkwell) / Collect|Search / other |opt text: journal complete or
	-- hint-vanish via OptionalQuestStayPossible below. Door-class Use stays on doors.

	-- Open/Enter/Unlock doors (Eagle's Strand, Undercroft, Locked Chest, |future):
	-- arm before |q early-outs so CLIENT_INTERACT can finish while |q is still open.
	-- Unlock stays orange through the pick; greens on unlock success only.
	local openDoor = CGV.Features and CGV.Features.IsOpenEnterDoorGoal
		and CGV.Features:IsOpenEnterDoorGoal(self)
	if openDoor then
		if self.interact_assist_done then return true, true end
		CGV.Features:TryArmOpenDoor(self)
	end

	-- talk / hide / Learn Skill: own paths above (never journal-alone in the shared |q loop).
	-- Learn Skill already returned above; keep it out of |q here too if that moves.
	if self.quest and self.action~="accept" and self.action~="turnin" and self.action ~= "kill"
		and self.action ~= "talk" and self.action ~= "learnskill" and not isHide
		and not (CGV.Features and CGV.Features.IsLearnSkillGoal
			and CGV.Features:IsLearnSkillGoal(self)) then
		repeat
			CGV:Debug("&goal completing..............")
			iscomplete,ispossible,explanation,curv,maxv,debugs = CGV.Quests:GetCompletionStatus(self.quest, self.questcondtxt)
			CGV:Debug("&goal completion: complete:|cffffff%s|r, possible:|cffffff%s|r, why:|cffffff%s|r ... match: |cffaaee%s|r",tostring(iscomplete),tostring(ispossible),tostring(explanation),tostring(debugs))

			local _ = CGV.Quests:GetQuest(self.quest)

			-- Examine Bookcase: the journal row is "Objective Hint: Examine the
			-- Bookcase", not only Explore the Hall of Might. Stay while that
			-- hint is incomplete. Past when it completes or leaves.
			if CGV.Features and CGV.Features.BookcaseExamineHintStatus then
				local hintStatus = CGV.Features:BookcaseExamineHintStatus(self)
				if hintStatus == "stay" then
					return false, true
				end
				if hintStatus == "done" then
					do
						local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
						if p and p.debug then
							d("|cfd5b02CGESO:|r Bookcase hint left: Objective Hint: Examine the Bookcase")
						end
					end
					return "past", true
				end
			end

			-- Use Key Ritual Orb: the live line is "Completed: Wait For the Tomb
			-- to Open", then Retrieve the Staff. The |q never matches that.
			if CGV.Features and CGV.Features.KeyRitualOrbStatus then
				local orbStatus = CGV.Features:KeyRitualOrbStatus(self)
				if orbStatus == "stay" then
					return false, true
				end
				if orbStatus == "done" then
					do
						local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
						if p and p.debug then
							d("|cfd5b02CGESO:|r Ritual orb past: Wait For the Tomb to Open")
						end
					end
					return "past", true
				end
			end

			-- Collect Staff: journal row is "Objective: Retrieve the Staff",
			-- not the |q text. Stay orange while that row is current.
			if CGV.Features and CGV.Features.CollectStaffJournalStatus then
				local staffStatus = CGV.Features:CollectStaffJournalStatus(self)
				if staffStatus == "stay" then
					return false, true
				end
				if staffStatus == "done" then
					do
						local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
						if p and p.debug then
							d("|cfd5b02CGESO:|r Staff journal left: Objective: Retrieve the Staff")
						end
					end
					return "past", true
				end
			end

			-- Steps 81/85 named boss essences: never grey (false,false) on brief
			-- unmatched / not-in-journal. Classify drives past/complete/stay.
			if IsNamedBossEssenceGoal(self) and not iscomplete
				and (not ispossible or explanation == "no step matched"
					or explanation == "not in journal" or explanation == "no step found") then
				return NamedBossEssenceFromClassify()
			end

			-- Non-|opt Take finished via interact while |q still unmatched / open.
			if takeInteract and self.interact_assist_done then
				return true, true
			end
			-- Named Activate: interact wins over shared |q still at 0/1 (Moons Stones).
			if namedActivate and self.interact_assist_done then
				return true, true
			end
			-- Named Destroy: interact wins over shared |q still open (Guardian Crystal).
			if namedDestroy and self.interact_assist_done then
				return true, true
			end
			-- Named Search: interact wins over shared 0/1 (Worm Cultists).
			if namedSearch and self.interact_assist_done then
				return true, true
			end
			-- Named Collect: interact wins over |q hint stuck at 0/1 (Red Crystal).
			if namedCollect and self.interact_assist_done then
				return true, true
			end

			-- |opt + |q hints: stay possible (never gray); done on complete or vanish
			-- after we saw the hint. Examine still arms/finishes on CLIENT_INTERACT.
			local function OptionalQuestStayPossible()
				if namedExamine then
					-- |opt Examine (Spider Ward) / Examine with no |q: interact = done.
					-- Ancient Ruins Examine Wood Elf Worker: interact/CHATTER = done
					-- (journal Search the Ancient Ruins stays live for Broken Cart).
					-- Other non-|opt Examine+|q (Scorpion / Disrupt): journal owns.
					if self.interact_assist_done and (self.optional or not self.quest
						or ancientRuinsExamine) then
						return "done"
					end
					CGV.Features:TryArmNamedExamine(self)
					-- |opt Examine: also allow hint-vanish if they skip the interact.
					if self.optional and self._opt_q_baseline ~= nil
						and (explanation == "no step matched" or explanation == "not in journal") then
						return "done"
					end
					return "stay"
				end
				if namedActivate then
					if self.interact_assist_done then return "done" end
					CGV.Features:TryArmNamedActivate(self)
					return "stay"
				end
				if namedDestroy then
					if self.interact_assist_done then return "done" end
					CGV.Features:TryArmNamedDestroy(self)
					return "stay"
				end
				if namedSearch then
					if self.interact_assist_done then return "done" end
					CGV.Features:TryArmNamedSearch(self)
					return "stay"
				end
				if namedCollect then
					if self.interact_assist_done then return "done" end
					CGV.Features:TryArmNamedCollect(self)
					return "stay"
				end
				if takeInteract then
					if self.interact_assist_done then return "done" end
					CGV.Features:TryArmNamedTake(self)
					return "stay"
				end
				-- |opt Take / Use / Collect / Search / Light / Visit / … + |q
				if self.optional then
					if explanation == "cond completion" or explanation == "step completion"
						or explanation == "step overrides cond" then
						if self._opt_q_baseline == nil then
							self._opt_q_baseline = (curv ~= nil) and curv or true
						end
					end
					if self._opt_q_baseline ~= nil
						and (explanation == "no step matched" or explanation == "not in journal") then
						return "done"
					end
					return "stay"
				end
				return false
			end

			-- Travel arrived while |q still open (e.g. Investigate Shattered Shoals).
			if isTravel and CGV.Features:TryTravelComplete(self) then
				return true, true
			end

			-- Open door finished via interact while |q still open.
			if openDoor and self.interact_assist_done then
				return true, true
			end

			-- Shared-|q Named Activate/Destroy/Search: live journal complete must
			-- not green without THIS step's CLIENT_INTERACT (Moons Stones, etc.).
			-- Scarab Seal is plain |q (Shawn): journal complete greens; Essence
			-- repeat guard below stops Seal #1 from pasting the next Collect.
			local function IsPlainScarabSeal()
				local label = (self.text or ""):lower()
				return label:find("scarab", 1, true) and label:find("seal", 1, true)
			end
			local function NamedInteractStay()
				if namedActivate and not self.interact_assist_done and not IsPlainScarabSeal() then
					CGV.Features:TryArmNamedActivate(self)
					return true
				end
				if namedDestroy and not self.interact_assist_done then
					CGV.Features:TryArmNamedDestroy(self)
					return true
				end
				if namedSearch and not self.interact_assist_done then
					CGV.Features:TryArmNamedSearch(self)
					return true
				end
				return false
			end

			if iscomplete then

				-- complete means complete, leave it at that!
				if explanation == "quest complete"
					or explanation == "quest POI complete"
					or explanation == "past stage"
					or explanation == "cond recently completed" then
					-- Approach Portal / Open door: "Wait for the Prophet" can
					-- recently-complete while still at the skyshard — must not
					-- past before walk-in / CLIENT_INTERACT. Whole quest done
					-- still speed-pasts for catch-up.
					if openDoor and not self.interact_assist_done then
						if explanation == "quest complete" then
							return "past", true
						end
						CGV.Features:TryArmOpenDoor(self)
						return false, true
					end
					-- Named Take may journal-complete without CLIENT_INTERACT;
					-- still suppress next Talk (Deployment Plans → Talk Norion).
					if takeInteract and CGV.Features and CGV.Features.SuppressTalkAfterDoor then
						CGV.Features:SuppressTalkAfterDoor()
					end
					-- Named Activate/Destroy/Search (non-plain shared |q):
					-- quest-complete / past-stage catch-up OK. NOT
					-- "cond recently completed" alone without interact.
					if NamedInteractStay() then
						if explanation == "quest complete" or explanation == "past stage" then
							return "past", true
						end
						return false, true
					end
					-- Steps 81/85: Seal becomes current before the orb is picked
					-- up. "Left behind" / recently completed is not a pickup.
					-- Stay orange until the aura or the orb. Whole quest still pasts.
					if IsNamedBossEssenceGoal(self) then
						if explanation == "quest complete" then
							return "past", true
						end
						if CGV.Features and CGV.Features.IsBossEssenceComplete
							and CGV.Features:IsBossEssenceComplete(self) then
							return true, true
						end
						do
							local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
							if p and p.debug then
								d(("|cfd5b02CGESO:|r Boss essence stay: seal before pickup (%s)"):format(
									tostring(explanation)))
							end
						end
						return false, true
					end
					-- Step 76 regex batch only (not Rashomta/Sahdina 81/85): block
					-- "cond recently completed" before a live 0/4 was seen after Seal.
					if explanation == "cond recently completed"
						and IsRegexBatchEssenceGoal(self)
						and CGV.Quests and CGV.Quests.ClassifyQuestCond then
						local function PrevStepIsScarabSeal()
							local step = self.parentStep
							local guide = step and step.parentGuide
							if not step or not guide or not guide.steps
								or not step.num or step.num < 2 then
								return false
							end
							local prev = guide.steps[step.num - 1]
							if not prev or not prev.goals then return false end
							for i = 1, #prev.goals do
								local t = (prev.goals[i].text or ""):lower()
								if t:find("scarab", 1, true)
									and t:find("seal", 1, true) then
									return true
								end
							end
							return false
						end
						local state, curv, maxv = CGV.Quests:ClassifyQuestCond(self.quest, self.questcondtxt)
						if state == "live_incomplete" or state == "live_complete" then
							self._essenceAfterSealSeenLive = true
						end
						if state == "live_incomplete" then
							do
								local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
								if p and p.debug then
									d(("|cfd5b02CGESO:|r Essence stay: live incomplete after seal (need 4/4) q=%s %s/%s"):format(
										tostring(self.quest or "?"), tostring(curv), tostring(maxv)))
								end
							end
							return false, true, (maxv and maxv > 0 and curv and (curv / maxv)) or 0
						end
						if PrevStepIsScarabSeal() and not self._essenceAfterSealSeenLive
							and state ~= "live_complete" then
							do
								local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
								if p and p.debug then
									d(("|cfd5b02CGESO:|r Essence stay: after Scarab Seal (skip-ahead block) state=%s"):format(
										tostring(state)))
								end
							end
							return false, true
						end
						do
							local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
							if p and p.debug then
								d(("|cfd5b02CGESO:|r Essence past: recently-done state=%s seenLive=%s"):format(
									tostring(state), tostring(self._essenceAfterSealSeenLive and true or false)))
							end
						end
					end
					return "past",true
				end
				-- Open/Enter/Unlock: live |q must not green before CLIENT_INTERACT
				-- (Unlock stays orange through the pick).
				if openDoor and not self.interact_assist_done then
					CGV.Features:TryArmOpenDoor(self)
					return false, true
				end
				-- Scarab Seal / Moons / Worm bodies: live |q complete ≠ own interact.
				if NamedInteractStay() then
					return false, true
				end
				if takeInteract and CGV.Features and CGV.Features.SuppressTalkAfterDoor then
					CGV.Features:SuppressTalkAfterDoor()
				end
				return true,true,self.count and 1

			elseif explanation == "not in journal" then
				local optStay = OptionalQuestStayPossible()
				if optStay == "done" then return true, true end
				if optStay == "stay" then return false, true end
				-- Plain |q catch-up (Defeat already done, quest dropped): past when
				-- Classify says recently_done. |future not-yet-offered stays orange.
				if CGV.Quests and CGV.Quests.ClassifyQuestCond and self.questcondtxt then
					local state = CGV.Quests:ClassifyQuestCond(self.quest, self.questcondtxt)
					if state == "recently_done" or state == "quest_done" then
						do
							local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
							if p and p.debug then
								d(("|cfd5b02CGESO:|r Plain |q catch-up: %s state=%s"):format(
									tostring(self.questcondtxt), tostring(state)))
							end
						end
						return "past", true
					end
					if state == "not_in_journal" and self.future then
						return false, true
					end
				end
				if self.future and GOALTYPES[self.action].iscomplete then break end  -- fall through if can complete
				if self.future and not GOALTYPES[self.action].iscomplete then -- pretend completable. EVIL. SHAME.
					-- |future Open Eagle's Strand / Catacombs — arm + finish on interact.
					if self:TryDoorAssistComplete() then
						return true, true
					end
					if openDoor then
						CGV.Features:TryArmOpenDoor(self)
						return false, true, "future open door? arm and wait for interact"
					end
					return false,true, "future step? pretend completable. shame!"
				end
				if IsNamedBossEssenceGoal(self) then
					return NamedBossEssenceFromClassify()
				end
				return false,false

			elseif explanation == "step completion" or explanation == "step overrides cond" then
				if openDoor then
					CGV.Features:TryArmOpenDoor(self)
					if self.interact_assist_done then return true, true end
					-- Stay incomplete until Unlock/Open interact (orange through pick).
					return false, true
				end
				-- OR journal step can complete after one Scarab Seal — do not green
				-- the other seal / shared Activate without interact.
				if NamedInteractStay() then
					return false, true
				end
				if ispossible and self:IsCompletable("by type") then break end  -- fall through
				if not ispossible then
					local optStay = OptionalQuestStayPossible()
					if optStay == "done" then return true, true end
					if optStay == "stay" then return false, true end
				end
				return iscomplete,ispossible

			elseif explanation == "cond completion" then  -- possible, countable
				-- Collect Staff: journal row "Retrieve the Staff" is still the
				-- objective. Stay on this path (orange) until that row leaves.
				if self.questcondtxt == "Retrieve the Staff" then
					self._staffSeenLive = true
					self._staffGonePolls = nil
				end
				if IsCountedRegexHintGoal(self) and type(curv) == "number" then
					self._qCountSeenLive = true
					self._qCountCur = curv
					self._qCountVanishPolls = nil
					if type(maxv) == "number" then
						self._qCountMax = maxv
					end
				end
				if self.count and self.count > 0 and curv then -- If we only want a specific amount of items at this point then allow them to collect 1/5 and complete this step.
					if curv >= self.count then
						iscomplete = true
					end
				end
				-- Journal tally full (Collect Essence 4/4, Defeat 1/1) even when
				-- ZoS briefly leaves isComplete false — still green.
				if not iscomplete and type(curv) == "number" and type(maxv) == "number"
					and maxv > 0 and curv >= maxv then
					iscomplete = true
				end
				-- |opt + |q: remember we saw the hint; curv tick finishes.
				if self.optional and curv ~= nil then
					if self._opt_q_baseline == nil then
						self._opt_q_baseline = curv
					elseif type(self._opt_q_baseline) == "number" and curv > self._opt_q_baseline then
						return true, true, (maxv and curv / maxv) or 1
					end
				end
				-- Open Catacombs / Unlock: keep arming; never journal-green before interact.
				if openDoor then
					CGV.Features:TryArmOpenDoor(self)
					if self.interact_assist_done then return true, true end
					return false, ispossible, (curv and curv / (self.count or maxv or 1))
				end
				-- Shared Activate/Destroy/Search |q: never journal-green mid-cond.
				if NamedInteractStay() then
					return false, ispossible, (curv and curv / (self.count or maxv or 1))
				end
				-- Named Collect (|count N only): keep arming while |q hint is stuck
				-- at 0/1; local pickups green. Live journal complete still allowed.
				if namedCollect and not self.interact_assist_done then
					CGV.Features:TryArmNamedCollect(self)
					if not iscomplete then
						local need = CGV.Features:GetNamedCollectNeed(self)
						local have = CGV.Features:GetNamedCollectHave(self)
						return false, true, (need > 0 and (have / need)) or 0
					end
				end
				if iscomplete then
					return true, ispossible, (curv and curv / (self.count or maxv or 1))
				end
				if self:IsCompletable("by type") then break end -- let the goto complete it!
				return false, ispossible, (curv and curv / (self.count or maxv or 1))

			elseif self.future and not GOALTYPES[self.action].iscomplete then -- simulate completability. EVIL.
				if self:TryDoorAssistComplete() then
					return true, true
				end
				if openDoor then
					CGV.Features:TryArmOpenDoor(self)
				end
				return false,true, "future step? pretend completable"

			elseif self.future then -- how did we end up here?
				break

			else
				-- "no step matched" etc. — |opt Torchbug / Examine must stay possible (not gray).
				if not ispossible then
					local optStay = OptionalQuestStayPossible()
					if optStay == "done" then return true, true end
					if optStay == "stay" then return false, true end
					-- Steps 81/85 named boss essences: never grey.
					if IsNamedBossEssenceGoal(self) then
						return NamedBossEssenceFromClassify()
					end
					-- Plain |q: already-done catch-up (Defeat Draugr dead, journal on
					-- Explore Vuldngrav — HasRecently defeat-superseded). Essence
					-- live-incomplete stay is under "cond recently completed" above.
					if CGV.Quests and CGV.Quests.ClassifyQuestCond and self.questcondtxt then
						local state, curv, maxv = CGV.Quests:ClassifyQuestCond(self.quest, self.questcondtxt)
						if state == "recently_done" or state == "quest_done"
							or state == "live_complete" then
							do
								local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
								if p and p.debug then
									d(("|cfd5b02CGESO:|r Plain |q catch-up (no match): %s state=%s"):format(
										tostring(self.questcondtxt), tostring(state)))
								end
							end
							return state == "live_complete" and true or "past", true
						end
						if state == "live_incomplete" then
							return false, true, (maxv and maxv > 0 and curv and (curv / maxv)) or 0
						end
						-- not_matched: |future not-yet-offered stays orange.
						-- Defeat already-dead with journal moved on → recently_done above
						-- (defeat superseded), not this stay.
						-- Do NOT stay all Collect on not_matched (blocked Fork catch-up).
						if self.future and state == "not_matched" then
							return false, true
						end
					elseif (self.text or ""):lower():find("^take%s+")
						or (self.text or ""):lower():find("%stake%s+") then
						return false, true
					end
					-- Counted regex hint (Lens 0/4): row was live, then dropped
					-- off Find Behelir when the counter finished. Last seen is
					-- often need-1 because the 4/4 row is removed in that same
					-- journal update. Stay orange if it vanished early.
					if IsCountedRegexHintGoal(self) and self._qCountSeenLive then
						local seen = self._qCountCur or 0
						local need = self.count or 0
						if need > 0 and (seen >= need
							or (seen > 0 and seen >= need - 1)) then
							-- GetStatus and the viewer both call IsComplete in one
							-- frame. Wait until the hint is still gone next frame
							-- so a one-frame mismatch at 3/4 does not skip.
							self._qCountVanishPolls = (self._qCountVanishPolls or 0) + 1
							if self._qCountVanishPolls < 3 then
								return false, true
							end
							do
								local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
								if p and p.debug then
									d(("|cfd5b02CGESO:|r Counted |q complete: %s seen %s/%s need %s"):format(
										tostring(self.questcondtxt), tostring(seen),
										tostring(self._qCountMax), tostring(need)))
								end
							end
							return true, true
						end
						self._qCountVanishPolls = nil
						return false, true
					end
					-- Collect Staff: row was live, then left the journal (picked up
					-- or the stage moved). Do not past while it is still listed.
					if self.questcondtxt == "Retrieve the Staff" and self._staffSeenLive then
						self._staffGonePolls = (self._staffGonePolls or 0) + 1
						if self._staffGonePolls < 3 then
							return false, true
						end
						do
							local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
							if p and p.debug then
								d("|cfd5b02CGESO:|r Staff journal left: Retrieve the Staff")
							end
						end
						return "past", true
					end
					-- Plain |q (Examine Bookcase / Explore the Hall of Might):
					-- the goto pin is not the completion. When the journal has
					-- moved on to a later objective in this same quest, past.
					if CGV.Features and CGV.Features.LaterSameQuestCondIsCurrent then
						local moved, later = CGV.Features:LaterSameQuestCondIsCurrent(self)
						if moved then
							do
								local p = (CGV.sv and CGV.sv.profile) or (CGV.db and CGV.db.profile)
								if p and p.debug then
									d(("|cfd5b02CGESO:|r Journal moved past |q: %s now %s"):format(
										tostring(self.questcondtxt), tostring(later)))
								end
							end
							return "past", true
						end
					end
				end
				if openDoor then
					CGV.Features:TryArmOpenDoor(self)
					if self.interact_assist_done then return true, true end
				end
				if IsNamedBossEssenceGoal(self) and not iscomplete then
					return NamedBossEssenceFromClassify()
				end
				return iscomplete,ispossible

			end

			-- letting possibles through. They'll be either current-stages-only, or incomplete vague objectives.
		until false
	end

	if self.achieve_id then
		iscomplete,ispossible = GOALTYPES['achieve'].iscomplete(self)
		if iscomplete then
			return true,true
		end
	end

	if self.lorebook_book then  -- it's lore-based, then?
		iscomplete,ispossible = GOALTYPES['lorebook'].iscomplete(self)
		if iscomplete then
			return true,true
		end
	end

	local giscomplete,gispossible
	local GOALTYPE = GOALTYPES[self.action]
	if GOALTYPE and GOALTYPE.iscomplete then
		giscomplete,gispossible = GOALTYPE.iscomplete(self)
	end

	-- Door/portal nearby assist (optional): standing at matching POI / Open reticle.
	-- Use self.text only — never GetText() here (GetText calls IsComplete → stack overflow).
	if not (giscomplete or iscomplete) and self:TryDoorAssistComplete() then
		return true, true
	end

	return giscomplete or iscomplete,gispossible or ispossible
end

-- Open/Enter door assist without GetText recursion. Used from the main path and
-- from |future text goals that would otherwise return before door assist ran
-- (Eagle's Strand / Storm on the Horizon |future).
-- Place-named Open arms on reticle and finishes only after CLIENT_INTERACT
-- (interact_assist_done) — never look-only.
function Goal:TryDoorAssistComplete()
	if not (CGV.Features and CGV.Features.IsNearMatchingDoorPOI) then return false end
	if self.interact_assist_done then return true end
	local label = self.text or self.wayshrine or ""
	if label == "" then return false end
	-- Pass self so place-named Open can arm; returns true only when finished.
	return not not CGV.Features:IsNearMatchingDoorPOI(label, self)
end

function Goal:IsCompletable(by_type)
	local GOALTYPE = GOALTYPES[self.action] -- All goals have goaltypes

	if self.force_nocomplete then return false end -- the almighty |n
	if self.condition_complete then return true end -- we have a script, so obey

	if not by_type and self.action ~= "goto" then
		-- lorebook goals store lorebook_book (not lorebook) — match that so Examine|lorebook steps complete
		if self.quest or self.lorebook_book or self.achieve_id then
			return true
		end	-- there is a quest/lore/achieve associated with this goal so can be completed. Unless it's a goto. These are only completed by |c.
		-- Named Activate without |q (Moons Stones): completable via CLIENT_INTERACT.
		if CGV.Features and CGV.Features.IsNamedActivateGoal
			and CGV.Features:IsNamedActivateGoal(self) then
			return true
		end
		-- Named Destroy (Guardian Crystal): completable via Destroy/Activate/Use interact.
		if CGV.Features and CGV.Features.IsNamedDestroyGoal
			and CGV.Features:IsNamedDestroyGoal(self) then
			return true
		end
		-- Named Search (Worm Cultist): completable via Search interact.
		if CGV.Features and CGV.Features.IsNamedSearchGoal
			and CGV.Features:IsNamedSearchGoal(self) then
			return true
		end
		-- Named Examine without |q / |lorebook (Lanath's Journal): CLIENT_INTERACT.
		-- Without this, action "text" stays passive → skipimpossible auto-advances
		-- and stepping back immediately re-skips.
		if CGV.Features and CGV.Features.IsNamedExamineGoal
			and CGV.Features:IsNamedExamineGoal(self) then
			return true
		end
		-- Named Take without |q: same interact-complete class as Examine.
		if CGV.Features and CGV.Features.IsNamedTakeGoal
			and CGV.Features:IsNamedTakeGoal(self) then
			return true
		end
		-- Named Collect (Red Crystal): completable via Collect/Take interact.
		if CGV.Features and CGV.Features.IsNamedCollectGoal
			and CGV.Features:IsNamedCollectGoal(self) then
			return true
		end
		-- Press L / Choose Home Campaign (no |q): completable when in Cyrodiil.
		if CGV.Features and CGV.Features.IsCampaignEnterGoal
			and CGV.Features:IsCampaignEnterGoal(self) then
			return true
		end
		-- `'Learn _Persuasive Will_ Skill` (text): wait for real purchase.
		if CGV.Features and CGV.Features.IsLearnSkillGoal
			and CGV.Features:IsLearnSkillGoal(self) then
			return true
		end
		-- Travel / Open Map (often action "text", no |q on Open Map): completable
		-- so paired Open Map can be optional-incomplete while Travel owns arrival.
		if CGV.Features and CGV.Features.IsTravelGoal
			and CGV.Features:IsTravelGoal(self) then
			return true
		end
		if CGV.Features and CGV.Features.IsOpenMapGoal
			and CGV.Features:IsOpenMapGoal(self) then
			return true
		end
	end

	if GOALTYPE.iscompletable then
		return GOALTYPE.iscompletable(self)
	end -- This may or maynot be there if it is only sometimes completable.

	if GOALTYPE.iscomplete then return true end	-- There is a way to complete this goal

	-- Nothing above? Okay can't complete.
	return false
end

function Goal:UpdateStatus()
	self.status = self:GetStatus()
	return self.status
end

-- True fluff only (used by aux-step skip). Never treat goto / beacon "reach next
-- marker" travel as auxiliary — those are required waypoint steps.
-- Travel / Open Map / Boat are also real objectives (action is often "text").
function Goal:IsAuxiliary()
	if self.action ~= "text" and self.action ~= "tip" then
		return false
	end
	if CGV.Features then
		if CGV.Features.IsTravelGoal and CGV.Features:IsTravelGoal(self) then
			return false
		end
		if CGV.Features.IsOpenMapGoal and CGV.Features:IsOpenMapGoal(self) then
			return false
		end
		if CGV.Features.IsBoatGoal and CGV.Features:IsBoatGoal(self) then
			return false
		end
	end
	return true
end

function Goal:GetQuest()
	if self.quest then
		return CGV.Quests:GetQuest(self.quest)
	end
end

function Goal:GetStatus()

	-- a good place to check for quest coordinates as any...
	if self.action == "goto" and self.quest and self.questcondtxt then
		local quest = CGV.Quests:GetQuest(self.quest)
		if quest and quest.steps then
			local snum,cnum = quest:FindStepCond(self.questcondtxt)
			if snum then
				local cond = quest.steps[snum] and quest.steps[snum].conditions and quest.steps[snum].conditions[cnum]
				if cond and cond.x and cond.x ~= self.x then
					self.x,self.y = cond.x,cond.y
					self.m = CGV.Pointer:GetMapTex()
					CGV:SetWaypoint() -- update, really
				end
			end
		end
	end

	if not self:IsVisible() then
		return "hidden"
	end
	if not self:IsCompletable() then
		return "passive"
	end
	local iscomplete,_,progress,_ = self:IsComplete()
	if iscomplete then
		return "complete"
	end

	return "incomplete",progress
end

function Goal:OnClick()
	if GOALTYPES[self.action].onclick then
		return GOALTYPES[self.action].onclick(self)
	end
end

-----------------------------------------
-- DEBUG
-----------------------------------------

function GoalProto:Debug(...)
	local str = ...
	CGV:Debug("&goal "..str, select(2,...) )
end
