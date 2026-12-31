-- The game's own congress window. While "World Congress" is on it votes by itself: the votes are sent the way the window
-- does it, and then it hears that there is nothing left to choose, which makes it end the session as usual.
include("WorldCongressPopup");
include("CheatStudio_Movies");

local STAGE_1, STAGE_2 = DB.MakeHash("TURNSEG_WORLDCONGRESS_1"), DB.MakeHash("TURNSEG_WORLDCONGRESS_2");
local SHARE = 0.5;			-- of the favor, for votes beyond the first one, which is free
local PLAYER = "PlayerType";
local GOAL_PERSON = { SCIENCE = "SCIENTIST", CULTURE = "WRITER", FAITH = "PROPHET", DIPLOMACY = "MERCHANT", WAR = "GENERAL" };
local GOAL_DISTRICT = { SCIENCE = "CAMPUS", CULTURE = "THEATER", FAITH = "HOLY_SITE", DIPLOMACY = "COMMERCIAL_HUB", WAR = "INDUSTRIAL_ZONE" };
local m_votedAt = nil;

local function GetGoal(me) return ExposedMembers.CheatStudio.GetGoal(me, true); end

-- The luxury he has most of
local function GetMainLuxury(me)
	local best, most = nil, 0;
	for row in GameInfo.Resources() do
		local amount = row.ResourceClassType == "RESOURCECLASS_LUXURY" and Players[me]:GetResources():GetResourceAmount(row.Index) or 0;
		if amount > most then best, most = row, amount; end
	end
	return best;
end

-- What to vote for: Option 1 or 2, Row = the target, or Is = "Me" or "Rival" for players. Worth above 3 is worth favor.
local WISHES = {
	WC_RES_DIPLOVICTORY = function(me, goal) return { Option = 1, Is = "Me", Worth = goal == "DIPLOMACY" and 20 or 10 }; end,
	WC_RES_TRADE_TREATY = function() return { Option = 1, Is = "Me", Worth = 5 }; end,
	WC_RES_BORDER_CONTROL = function() return { Option = 1, Is = "Me", Worth = 3 }; end,
	WC_RES_MIGRATION_TREATY = function() return { Option = 1, Is = "Me", Worth = 1 }; end,
	WC_RES_PUBLIC_RELATIONS = function() return { Option = 2, Is = "Me", Worth = 2 }; end,
	WC_RES_ARMS_CONTROL = function() return { Option = 2, Is = "Rival", Worth = 2 }; end,
	WC_RES_LUXURY = function(me) return { Option = 1, Row = GetMainLuxury(me), Worth = 4 }; end,
	WC_RES_WORLD_RELIGION = function(me)
		local faith = Players[me]:GetReligion():GetReligionTypeCreated();
		return { Option = 1, Row = faith > 0 and GameInfo.Religions[faith] or nil, Worth = faith > 0 and 4 or 1 };
	end,
	WC_RES_WORLD_IDEOLOGY = function(me) return { Option = 1, Row = GameInfo.Governments[Players[me]:GetCulture():GetCurrentGovernment()], Worth = 8 }; end,
	WC_RES_URBAN_DEVELOPMENT = function(me, goal) return { Option = 1, Row = GameInfo.Districts["DISTRICT_" .. (GOAL_DISTRICT[goal] or "CAMPUS")], Worth = 3 }; end,
	WC_RES_PATRONAGE = function(me, goal) return { Option = 1, Row = GameInfo.GreatPersonClasses["GREAT_PERSON_CLASS_" .. (GOAL_PERSON[goal] or "SCIENTIST")], Worth = 4 }; end,
	WC_RES_HERITAGE_ORG = function(me, goal) return { Option = 1, Row = GameInfo.GreatWorkObjectTypes.GREATWORKOBJECT_WRITING, Worth = goal == "CULTURE" and 6 or 1 }; end,
	WC_RES_MERCENARY_COMPANIES = function() return { Option = 2, Row = GameInfo.Yields.YIELD_PRODUCTION, Worth = 2 }; end,
	WC_RES_GLOBAL_ENERGY_TREATY = function() return { Option = 2, Worth = 1 }; end,
	WC_RES_DEFORESTATION_TREATY = function() return { Option = 2, Worth = 1 }; end,
	WC_RES_ESPIONAGE_PACT = function() return { Option = 1, Row = GameInfo.UnitOperations.UNITOPERATION_SPY_STEAL_TECH_BOOST, Worth = 1 }; end,
	WC_RES_MILITARY_ADVISORY = function() return { Option = 1, Row = GameInfo.UnitPromotionClasses.PROMOTION_CLASS_RANGED, Worth = 2 }; end,
};

local function GetStanding(me, id)
	local row = GameInfo.DiplomaticStates[Players[id]:GetDiplomaticAI():GetDiplomaticStateIndex(me)];
	return row ~= nil and row.StateType or "";
end

-- The strongest civilization that is no friend
local function IsRivalBefore(me, a, b)
	local function Rate(id)
		local standing = GetStanding(me, id);
		local isFriend = standing == "DIPLO_STATE_ALLIED" or standing == "DIPLO_STATE_DECLARED_FRIEND";
		return Players[id]:GetScore() - (isFriend and 10000 or 0);
	end
	return b == nil or Rate(a) > Rate(b);
end

-- The place of the wanted target in the list. Targets that are not players are listed by name.
local function FindTarget(me, wish, resolution)
	local rival, place = nil, nil;
	for i, target in pairs(resolution.PossibleTargets) do
		if resolution.TargetType == PLAYER then
			local id = tonumber(target);
			if wish.Is == "Me" and id == me then return i; end
			if id ~= me and IsRivalBefore(me, id, rival) then rival, place = id, i; end
		elseif wish.Row ~= nil and Locale.Lookup(target) == Locale.Lookup(wish.Row.Name) then
			return i;
		end
	end
	return place, true;
end

local function GetPlans(me)
	local goal, plans = GetGoal(me), {};
	for i, resolution in pairs(Game.GetWorldCongress():GetResolutions(me)) do
		local row = type(i) == "number" and GameInfo.Resolutions[resolution.Type] or nil;
		if row ~= nil then
			local wish = WISHES[row.ResolutionType] ~= nil and WISHES[row.ResolutionType](me, goal) or { Option = 1, Worth = 0 };
			local place, isOther = FindTarget(me, wish, resolution);
			if isOther then
				wish.Worth = math.min(wish.Worth, 1);
				-- What was meant for the player would help a rival, so the opposite is wanted there
				if place ~= nil and wish.Is == "Me" then wish.Option = 3 - wish.Option; end
			end
			table.insert(plans, { Row = row, Option = wish.Option, Place = place or 1, Worth = wish.Worth, Votes = 1 });
		end
	end
	table.sort(plans, function(a, b)
		if a.Worth ~= b.Worth then return a.Worth > b.Worth; end
		return a.Row.Index < b.Row.Index;
	end);
	return plans;
end

-- For or against an emergency or a competition. Whoever votes for an emergency can end up at war with its target.
local function GetDirection(me, proposal)
	local target = proposal.Target;
	local isPlayer = target ~= nil and target >= 0 and Players[target] ~= nil and Players[target]:IsMajor();
	local isAid = string.find(proposal.TypeName or "", "AID", 1, true) ~= nil;
	if not isPlayer then return 1; end
	if target == me then return isAid and 1 or -1; end
	local isAtWar = Players[me]:GetDiplomacy():IsAtWarWith(target);
	if isAid then return isAtWar and -1 or 1; end
	return isAtWar and 1 or -1;
end

local function GetProposals(me)
	local list = {};
	for _, category in pairs(Game.GetWorldCongress():GetProposals(me).Proposals or {}) do
		for _, proposal in pairs(category.ProposalsOfType or {}) do
			local direction = GetDirection(me, proposal);
			local blocker = proposal.VotingRestriction ~= nil and GameInfo.VotingBlockers[proposal.VotingRestriction] or nil;
			local isBlocked = proposal.Disabled or (blocker ~= nil and ((direction > 0 and blocker.NoUpvote) or (direction < 0 and blocker.NoDownvote)));
			if not isBlocked then
				table.insert(list, { Data = proposal, Direction = direction, Worth = proposal.Target == me and 9 or 0, Votes = 1 });
			end
		end
	end
	return list;
end

-- More votes for what matters, the most important first. costs[n - 1] is the favor for n votes.
local function Spend(lists, costs, favor)
	local all = {};
	for _, list in ipairs(lists) do for _, plan in ipairs(list) do if plan.Worth > 3 then table.insert(all, plan); end end end
	table.sort(all, function(a, b) return a.Worth > b.Worth; end);
	local left = math.floor(favor * SHARE);
	for _, plan in ipairs(all) do
		local paid = costs[0] or 0;
		while plan.Votes < (costs.MaxVotes or 1) and costs[plan.Votes] ~= nil and costs[plan.Votes] - paid <= left do
			left, paid = left - (costs[plan.Votes] - paid), costs[plan.Votes];
			plan.Votes = plan.Votes + 1;
		end
	end
end

local function Vote(isRegular)
	local me = Game.GetLocalPlayer();
	local plans, proposals = isRegular and GetPlans(me) or {}, GetProposals(me);
	Spend({ plans, proposals }, Game.GetWorldCongress():GetVotesandFavorCost(me), Players[me]:GetFavor());
	for _, plan in ipairs(plans) do
		UI.RequestPlayerOperation(me, PlayerOperations.WORLD_CONGRESS_RESOLUTION_VOTE, {
			[PlayerOperations.PARAM_RESOLUTION_TYPE] = plan.Row.Hash,
			[PlayerOperations.PARAM_WORLD_CONGRESS_VOTES] = plan.Votes,
			[PlayerOperations.PARAM_RESOLUTION_OPTION] = plan.Option,
			[PlayerOperations.PARAM_RESOLUTION_SELECTION] = plan.Place - 1,
		});
		CheatStudio_Remember(Locale.Lookup(plan.Row.Name) .. ": " .. (plan.Option == 1 and "A" or "B") .. ", " .. plan.Votes);
	end
	for _, plan in ipairs(proposals) do
		UI.RequestPlayerOperation(me, PlayerOperations.WORLD_CONGRESS_DISCUSSION_VOTE, {
			[PlayerOperations.PARAM_PLAYER_ONE] = plan.Data.Sender,
			[PlayerOperations.PARAM_PLAYER_TWO] = plan.Data.Target,
			[PlayerOperations.PARAM_WORLD_CONGRESS_VOTES] = plan.Votes * plan.Direction,
		});
	end
end

local BASE_HasChoices = HasChoices;
function HasChoices()
	local stage = Game.GetCurrentTurnSegment();
	if (stage ~= STAGE_1 and stage ~= STAGE_2) or not CheatStudio_IsOn("Congress") or not BASE_HasChoices() then return BASE_HasChoices(); end
	local session = Game.GetCurrentGameTurn() .. " " .. stage;
	if m_votedAt ~= session then
		local ran, message = pcall(Vote, stage == STAGE_1);
		if not ran then		-- then the player votes
			print("ERROR in Congress: " .. tostring(message));
			return true;
		end
		m_votedAt = session;
	end
	return false;
end
