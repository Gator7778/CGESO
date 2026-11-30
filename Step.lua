-----------------------------------------
-- LOCALIZED GLOBAL VARIABLES
-----------------------------------------

local CGV = _G.CGV
local tinsert,type = table.insert,type

local StepProto = {}
local Step = CGV.Class:New("Step")
local StepProto_mt = { __index=Step }
local STEPTAGS = {}

CGV.STEPTAGS = STEPTAGS
-- for the future, just in case


-----------------------------------------
-- SAVED REFERENCES
-----------------------------------------

CGV.StepProto = StepProto

-----------------------------------------
-- LOAD TIME SETUP
-----------------------------------------

-----------------------------------------
-- LOCAL FUNCTIONS
-----------------------------------------

-----------------------------------------
-- STEPPROTO FUNCTIONS
-----------------------------------------

function StepProto:New()
	local step = { goals = {} }
	setmetatable(step,StepProto_mt)

	return step
end


-----------------------------------------
-- STEP CLASS FUNCTIONS
-----------------------------------------

function Step:AddGoal(goal)
	local goals = self.goals
	local goalNumber = #goals + 1

	goal.num = goalNumber
	goal.parentStep = self
	goals[goalNumber] = goal
end

function Step:SetAsCurrent()
	if not CGV.CurrentGuide then return end
	CGV.CurrentStepNum = self.num
	CGV.sv.char.step = self.num
	CGV.CurrentStep = CGV.CurrentGuide.steps[self.num]
	CGV.CurrentGuide.CurrentStepNum = self.num

	local goals = self.goals	
	for i = 1, #goals do
		local goal = goals[i]
		goal.sticky_complete = nil
		goal.was_complete = nil
		goal.was_visited = nil
		goal.clicked = nil
		goal.kill_done = nil
		goal.kill_count = nil
		goal.talk_done = nil
		goal._talk_armed = nil
		goal._talk_finish_noted = nil
		goal.hide_done = nil
		goal._hide_armed = nil
		goal.interact_assist_done = nil
		goal._door_armed = nil
		goal._examine_armed = nil
		goal._take_armed = nil
		goal._activate_armed = nil
		goal._destroy_armed = nil
		goal._use_armed = nil
		goal._collect_armed = nil
		goal._named_collect_armed = nil
		goal._named_collect_loot_watch = nil
		goal.named_collect_count = nil
		goal._search_armed = nil
		goal._boat_armed = nil
		goal.travel_arrived = nil
		goal._opt_q_baseline = nil
		goal.learn_done = nil
	end
	if CGV.Features then
		CGV.Features.doorArmedGoal = nil
		CGV.Features.doorArmedAt = nil
		CGV.Features.examineArmedGoal = nil
		CGV.Features.takeArmedGoal = nil
		CGV.Features.activateArmedGoal = nil
		CGV.Features.destroyArmedGoal = nil
		CGV.Features.useArmedGoal = nil
		CGV.Features.boatArmedGoal = nil
		CGV.Features.collectArmedGoal = nil
		CGV.Features.namedCollectArmedGoal = nil
		CGV.Features.searchArmedGoal = nil
		-- Keep searchFinishLockUntil, activateFinishLockUntil, collectFinishLockUntil
		-- across step advance (same interact must not green N+1).
		CGV.Features.talkArmedGoal = nil
		CGV.Features.hideArmedGoal = nil
		CGV.Features.hideWasInHole = false
		CGV.Features.hideSawBusy = false
		-- Keep talkSuppressUntil / talkSuppressHoldInteract across Take/Open→Talk.
	end
	self.current_waypoint_goal = nil
end

-- Required kill is still open: the step must stay. A goto on the same step,
-- a bare |q, or |future must not make GetNext fall through to +1 first.
-- |opt kills and a fully complete quest (catch-up) do not hold.
function Step:HasUnfinishedRequiredKill()
	local goals = self.goals
	if not goals then return false end
	for i = 1, #goals do
		local goal = goals[i]
		if goal and goal.action == "kill" and not goal.force_nocomplete
			and not goal.optional and goal:IsVisible() then
			-- Only bare kills (Savage Book, no objective text) are held here.
			-- kill Ukaezai |q Defeat Ukaezai follows that journal row.
			local target = (goal.target or ""):lower()
			local bare = target:find("savage book", 1, true) ~= nil
				or not goal.questcondtxt or goal.questcondtxt == ""
			if bare then
				local done = goal.kill_done
					or (CGV.Features and CGV.Features.IsKillGoalFinished
						and CGV.Features:IsKillGoalFinished(goal))
				if not done then
					local questDone = goal.quest and CGV.Quests and CGV.Quests.IsQuestComplete
						and CGV.Quests:IsQuestComplete(goal.quest)
					if not questDone then
						return true
					end
				end
			end
		end
	end
	return false
end

function Step:IsComplete(cache)
	if not self:AreRequirementsMet() then
		return false
	end

	if cache and self.cachedcomplete then
		return self.cachedcomplete[1], self.cachedcomplete[2]
	end

	local goals = self.goals
	local orneeded = 0
	local orcount = 0
	local completable = false
	local allhidden = true

	for i = 1, #goals do
		local goal = goals[i]
		local status = goal:UpdateStatus()

		if goal.action == "confirm" and status == "complete" then
			self.cachedcomplete = { true, true }
			return true, true
		end

		if status ~= "hidden" then
			if goal.override and status == "complete" then
				self.cachedcomplete = { true, true }
				return true, true
			end

			if goal.orlogic then
				orneeded = goal.orlogic

				if status == "complete" then
					orcount = orcount + 1
				end
			end
		end

		if status ~= "hidden" and goal.action and not goal.temporary then
			allhidden = false
		end
	end

	if allhidden then
		self.cachedcomplete = { true, true }
		return true, true
	end

	local orcomplete = orneeded > 0 and orcount >= orneeded
	local complete = true
	local steppossible = false
	local alloptional = true
	local optionalIncomplete = false

	for i = 1, #goals do
		local goal = goals[i]
		local status = goal.status

		if status == "complete" or status == "incomplete" then
			completable = true

			if goal.orlogic and orcomplete then
				status = "complete"
			end

			if not goal.optional then
				alloptional = false

				if status ~= "complete" then
					complete = false
				end
			elseif status ~= "complete" then
				-- |opt Use Inkwell: still open until journal ticks.
				optionalIncomplete = true
			end

			if status == "incomplete" then
				steppossible = true
			end
		end
	end

	if alloptional then
		-- Goto is often "passive" when a Use/Talk shares the step, so the only
		-- completable goals are |opt. Old rule (not alloptional) never finished
		-- those steps — Inkwell stayed current after Forge a Letter completed.
		-- Advance when every |opt is done; stay while any |opt is still open
		-- (manual skip still works for hints the player leaves alone).
		complete = completable and not optionalIncomplete
	else
		complete = completable and complete
	end

	-- Required kill (one Savage Book, or every Kill on a multi-kill step) stays
	-- until that death. Do not treat the step as done or impossible before then,
	-- or GetNext's nil next falls through to +1 and the step never stays.
	if self:HasUnfinishedRequiredKill() then
		complete = false
		steppossible = true
	end

	self.cachedcomplete = { complete, steppossible }
	return complete, steppossible
end

function Step:AreRequirementsMet()
	if self.requirement then
		return CGV.Utils.RaceClassMatch(self.requirement)
	end

	if self.condition_visible then
		CGV.Parser.ConditionEnv._SetLocal(self.parentGuide,self,nil)
		local ok,ret = pcall(self.condition_visible)
		if ok then
			return ret
		else
			CGV:Error("Error in step %s, only if %s: %s", self.num, self.condition_visible_raw or "", ret:gsub("\n.*",""))
		end
	end

	return true
end

function Step:GetJumpDestination(jump)
	jump = jump or self:GetNext()
	assert(jump, "no jump!")

	if type(jump) == "number" then
		return jump
	end

	local sign = jump:sub(1, 1)
	local numericJump = tonumber(jump)

	-- Absolute step number: "123"
	if numericJump and sign ~= "+" and sign ~= "-" then
		return numericJump
	end

	-- Relative step number: "+7" or "-7"
	if sign == "+" or sign == "-" then
		jump = jump:sub(2)

		local delta = tonumber(jump)
		if delta then
			return self.num + delta * (sign == "-" and -1 or 1)
		end
	end

	if jump:find("/", 1, true) or jump:find("\\", 1, true) then
		-- "folder/guide::5"
		local guide,tag = jump:match("^(.-)::(.+)$")
		if not tag then
			guide = jump
		end

		guide = CGV:SanitizeGuideTitle(guide)
		tag = tonumber(tag) or tag or 1

		return tag,guide
	else
		local labs = self.parentGuide.steplabels and self.parentGuide.steplabels[jump]

		if not labs then return end

		local closest_back,closest_fore
		for i = 1, #labs do
			local num = labs[i]

			if num < self.num then
				closest_back = num
			elseif num > self.num then
				closest_fore = num
				break
			end
		end

		if sign == "+" then
			CGV:Debug("Step:GetJumpD: step %d jumping to \"%s\", fore = %d",self.num,jump,tostring(closest_fore))
			return closest_fore
		elseif sign == "-" then
			CGV:Debug("Step:GetJumpD: step %d jumping to \"%s\", back = %d",self.num,jump,tostring(closest_back))
			return closest_back
		elseif not closest_fore or (closest_back and closest_fore and self.num-closest_back < closest_fore-self.num) then
			CGV:Debug("Step:GetJumpD: step %d jumping to \"%s\", closest (back) = %d",self.num,jump,tostring(closest_back))
			return closest_back
		else
			CGV:Debug("Step:GetJumpD: step %d jumping to \"%s\", closest (fore) = %d",self.num,jump,tostring(closest_fore))
			return closest_fore
		end
	end
end

-- True when |next points at another guide (path), not a step label / +1.
local function IsGuideJumpNext(n)
	if type(n) ~= "string" or n == "" or n == "+1" or n == "-1" then
		return false
	end
	if tonumber(n) then
		return false
	end
	-- Guide paths use \ or / (e.g. LEVELING\Auridon, Extras\...\Zone)
	return n:find("/", 1, true) ~= nil or n:find("\\", 1, true) ~= nil
end

function Step:GetNext()
	if self:AreRequirementsMet() then
		local goals = self.goals
		local guideNext, labelNext

		for i = 1, #goals do
			local goal = goals[i]
			if goal.next and goal:IsVisible() then
				local n = goal.next
				-- Guide jumps must win when leaving the step — even if that goal is still
				-- |future / incomplete. Old logic required the |next goal itself complete,
				-- so end-of-zone turnins fell through to zone "suggestion" instead of |next.
				if IsGuideJumpNext(n) then
					guideNext = guideNext or n
					StepProto:Debug(
						"Step:GetNext: step %d goal %d guide-jump \"%s\"",
						self.num,
						i,
						tostring(n)
					)
				elseif not goal:IsCompletable() or goal:IsComplete() then
					labelNext = labelNext or n
				end
			end
		end

		if guideNext then
			return guideNext
		end
		if labelNext then
			return labelNext
		end
	end

	StepProto:Debug(
		"Step:GetNext: step %d says %s so going with %s",
		self.num,
		tostring(self.next),
		self.next or "+1"
	)

	return self.next or "+1"
end

function Step:GetNextStep(nextlabel)
	nextlabel = nextlabel or self:GetNext()  -- always something.

	-- special next tag
	local step,guide = self:GetJumpDestination(nextlabel)
	if not guide then
		-- normal next
		local stepobj = self.parentGuide:GetStep(step)
		-- step is not validated, validate now
		if not stepobj and nextlabel ~= "+1" then
			CGV:Print("|cff4400ERROR!|r Cannot jump from step |cffff88"..self.num.."|r to label '|cffff88"..tostring(nextlabel).."|r'. This is guide |cffff88"..self.parentGuide.title_short.."|r. Please report this.") --, providing a generated Bug Report.")
			CGV:Print("Meanwhile, try to navigate to the next step manually, by holding |c55ff00CTRL+ALT|r and skipping the step.")
			return self
		end
		return stepobj
	else
		-- Always hand guide jumps to SkipStep → AdvanceToNextGuide (SetGuide).
		-- Do not return self on a missing title — that stuck the player and let suggestion win.
		return nil, step, guide
	end
end

function Step:IsTravel()
	local goals = self.goals
	for i = 1, #goals do
		local goal = goals[i]
		if goal.action and goal.action~="goto" and goal.action~="text" then
			return false
		end
	end
	return true
end

-- Auxiliary = tip/text fluff only. Steps with any goto (blue beacon / marker) are NOT aux.
function Step:IsAuxiliary()
	local goals = self.goals
	if not goals or #goals == 0 then return false end
	for i = 1, #goals do
		local goal = goals[i]
		if goal.action == "goto" then
			return false -- marker/beacon travel must never be treated as aux
		end
		if goal.action and not goal:IsAuxiliary() then
			return false
		end
	end
	return true
end

-- Skip only tip/text fluff when a later real objective is already done/impossible.
-- Never skips goto beacon ("reach next marker") steps.
function Step:IsAuxiliarySkippable()
	-- Current step must be true aux (no gotos). Beacon travel is never skippable here.
	if not self:IsAuxiliary() then
		return false
	end

	local guide = self.parentGuide
	if not guide or not guide.steps then return false end

	local travelfor = self.travelfor
	local count = 0
	local i = self.num
	local step = self

	while step do
		if step:IsAuxiliary() or not step:AreRequirementsMet() then
			-- keep looking past fellow tip/text fluff / unmet-requirement steps
		else
			if step == self then
				return false
			end
			local complete, possible = step:IsComplete()
			local profile = CGV.db and CGV.db.profile
			local wouldskip = complete
				or (profile and profile.skipimpossible and not possible)
			if wouldskip and travelfor then
				-- still within travelfor window — keep looking
			else
				return wouldskip
			end
		end

		i = i + 1
		step = guide.steps[i]
		count = count + 1

		if travelfor and count > travelfor then
			-- Only auto-expire travelfor windows for tip/text chains (current step is aux).
			return true
		end
	end

	-- Ran out of steps within travelfor — safe to skip tip/text fluff only.
	return travelfor and count <= travelfor
end

function Step:IsIncomplete()
	local goals = self.goals

	for i = 1, #goals do
		if goals[i].status == "incomplete" then
			return true
		end
	end

	return false
end

function Step:GetNextValidStep()
	local step = self
	local stepnum,guide
	local numskips = 0

	StepProto:Debug("Getting Next Valid Step")

	repeat
		numskips = numskips + 1
		assert(numskips <= 2000, "2000 skips and no valid next step found!")

		step,stepnum,guide = step:GetNextStep()
	until not step or step:AreRequirementsMet()

	return step,stepnum,guide -- or nil if none.
end

local visited_steps = {}
local visited_path = {}

function Step:GetNextCompletableStep()
	local step = self
	local stepcomplete,steppossible
	local stepnum,guide
	local numskips = 0

	StepProto:Debug("Getting Next Completable Step")
	CGV.Utils.table_wipe_keys(visited_steps)
	CGV.Utils.table_wipe_keys(visited_path)
	visited_steps[step] = 1

	repeat
		numskips = numskips + 1
		assert(numskips <= 2000, "2000 skips and no completable step found!")

		step,stepnum,guide = step:GetNextStep()

		if step then
			assert(
				not visited_steps[step],
				"LOOPING! started in step "..self.num..
				", detected in "..step.num..
				" , see CGV.debug_VPATH"
			)

			stepcomplete,steppossible = step:IsComplete()
			visited_steps[step] = 1
			tinsert(visited_path,step.num)
		end
	until not step or (step:AreRequirementsMet() and not stepcomplete and steppossible)

	return step,stepnum,guide
end

function Step:tostring()
	return tostring(self:IsComplete())
end

-----------------------------------------
-- DEBUG
-----------------------------------------

function StepProto:Debug(formatString,...)
	CGV:Debug("&step "..formatString,...)
end
