-- Cheat Studio: automatic choices for the local player.
-- The switches are kept by the gameplay script. What is here has to be ordered from the interface,
-- the same way a click does it. The rest of the automatic cheats is in CheatStudio_Gameplay.lua.
include("CheatStudio_Allowed");

local ContextPtr = ContextPtr;
local AUTO_EMPIRE = "6f2f0c3e-51f4-4b0b-9a53-8d0c7e1ab942";	-- a mod that decides the same things
local Auto = {};			-- the parts, by the key of their switch
local m_isDirty = {};		-- the parts that have to look again
local m_asked = {};			-- orders already given this turn. The game carries them out later.
local m_switches = nil;		-- number of the last change of a switch
local m_isQuiet = false;
local m_loan = nil;			-- gold lent for upgrades
local m_loanWait = 0;
local m_own = {};			-- units upgraded or promoted here, which get their moves back
local m_spent = {};

-- A promotion or an upgrade ends what a unit is doing. One that explores by itself or is on its way is left alone.
local function IsBusy(pUnit, why)
	local activity = UnitManager.GetActivityType(pUnit);
	local isAutomated = pUnit.IsAutomated ~= nil and pUnit:IsAutomated() == true;
	local isReady = pUnit.IsReadyToMove == nil or pUnit:IsReadyToMove() == true;
	local isBusy = isAutomated or activity == ActivityTypes.ACTIVITY_OPERATION
		or (activity == ActivityTypes.ACTIVITY_AWAKE and not isReady and pUnit:GetMovementMovesRemaining() > 0);
	print(why .. ": " .. Locale.Lookup(pUnit:GetName()) .. " " .. pUnit:GetID() .. (isBusy and " is busy" or " is free") .. ", activity "
		.. tostring(activity) .. ", ready " .. tostring(isReady) .. ", automated " .. tostring(pUnit.IsAutomated ~= nil and isAutomated or nil));
	return isBusy;
end

local m_isReady = false;	-- the game drops orders given while it still loads
local LookNow = nil;		-- set at the end

-- What has to be known for longer than a turn, kept for each player, as several can share the computer in hotseat
local m_memory = {};
local function Mine(name)
	local me = Game.GetLocalPlayer() or -1;
	if m_memory[me] == nil then m_memory[me] = {}; end
	if m_memory[me][name] == nil then m_memory[me][name] = {}; end
	return m_memory[me][name];
end

-- Another player has sat down
local m_seat = nil;
local function TakeSeat(me)
	if m_seat == me then return; end
	if m_seat ~= nil then
		print("player " .. me .. " takes over from " .. m_seat);
		m_memory[m_seat] = m_memory[m_seat] or {};
		m_memory[m_seat].Asked = m_asked;
		m_asked, m_switches, m_isDirty, m_own, m_spent, m_loan, m_loanWait = Mine("Asked"), nil, {}, {}, {}, nil, 0;
	end
	m_seat = me;
end

local function T(key, ...) return Locale.Lookup("LOC_CHEATSTUDIO_" .. key, ...); end

local function Rows(tableName)
	if GameInfo[tableName] == nil then return function() end; end
	return GameInfo[tableName]();
end

local function Send(command, params)
	params.command, params.OnStart = command, "CheatStudio_Command";
	UI.RequestPlayerOperation(Game.GetLocalPlayer(), PlayerOperations.EXECUTE_SCRIPT, params);
end

-- The list under Automatic, "What did it do?"
local function Remember(text)
	print(text);
	local all, me = ExposedMembers.CheatStudio.Did, Game.GetLocalPlayer();
	local did = all[me] or {};
	all[me] = did;
	table.insert(did, 1, Game.GetCurrentGameTurn() .. ": " .. text);
	did[31] = nil;
end

local function IsOn(key) return ExposedMembers.CheatStudio.IsSwitchedOn(Game.GetLocalPlayer(), key); end

-- True once per turn for the same order
local function IsNew(order)
	local turn = Game.GetCurrentGameTurn();
	if m_asked.Turn ~= turn then m_asked = { Turn = turn }; end
	if m_asked[order] then return false; end
	m_asked[order] = true;
	return true;
end

-- Cities the player keeps to himself
local function IsLeftOut(pCity) return ExposedMembers.CheatStudio.IsCityLeftOut(pCity:GetOwner(), pCity:GetID()); end

-- One update for everything that has to wait a moment, as a context has only one
local Ticks = {};
local function SetTick(key, fn)
	Ticks[key] = fn;
	if next(Ticks) == nil then ContextPtr:ClearUpdate(); return; end
	ContextPtr:SetUpdate(function(seconds)
		local running = {};
		for _, tick in pairs(Ticks) do table.insert(running, tick); end
		for _, tick in ipairs(running) do tick(seconds); end
	end);
end

-- Unique districts count as the ones they replace
local m_replaces = nil;
local function GetBase(row)
	if m_replaces == nil then
		m_replaces = {};
		for entry in Rows("DistrictReplaces") do m_replaces[entry.CivUniqueDistrictType] = entry.ReplacesDistrictType; end
	end
	return m_replaces[row.DistrictType] or row.DistrictType;
end

-- ===========================================================================
-- The goal chosen by the player. Research, buildings, districts, trade, cards and governors lean towards it.
-- ===========================================================================
local Goal = { Now = "NONE" };
Goal.DISTRICTS = {
	SCIENCE = "DISTRICT_CAMPUS", CULTURE = "DISTRICT_THEATER", FAITH = "DISTRICT_HOLY_SITE", DIPLOMACY = "DISTRICT_COMMERCIAL_HUB", WAR = "DISTRICT_INDUSTRIAL_ZONE",
};
Goal.YIELDS = {
	SCIENCE = { YIELD_SCIENCE = 1.6, YIELD_PRODUCTION = 1.2 }, CULTURE = { YIELD_CULTURE = 1.6, YIELD_FAITH = 1.2 }, FAITH = { YIELD_FAITH = 2.5 },
	DIPLOMACY = { YIELD_GOLD = 1.5, YIELD_CULTURE = 1.2 }, WAR = { YIELD_PRODUCTION = 1.4, YIELD_GOLD = 1.3, YIELD_SCIENCE = 1.2 },
};
function Goal.Read(me)
	Goal.Now, Goal.Unlocks = ExposedMembers.CheatStudio.GetGoal(me, true), nil;
end

function Goal.Weigh(yieldType) return (Goal.YIELDS[Goal.Now] or {})[yieldType] or 1; end
function Goal.IsFor(districtType)
	local row = districtType ~= nil and GameInfo.Districts[districtType] or nil;
	return row ~= nil and Goal.DISTRICTS[Goal.Now] == GetBase(row);
end

-- The techs and civics that open something for the goal
function Goal.IsOnTheWay(unlockType)
	if Goal.Unlocks == nil then
		Goal.Unlocks = {};
		local function Add(row)
			if row.PrereqTech ~= nil then Goal.Unlocks[row.PrereqTech] = true; end
			if row.PrereqCivic ~= nil then Goal.Unlocks[row.PrereqCivic] = true; end
		end
		for row in Rows("Districts") do if Goal.IsFor(row.DistrictType) then Add(row); end end
		for row in Rows("Buildings") do if Goal.IsFor(row.PrereqDistrict) then Add(row); end end
		if Goal.Now == "WAR" then
			for row in Rows("Units") do if row.Combat > 0 or row.RangedCombat > 0 or row.Bombard > 0 then Add(row); end end
		end
	end
	return Goal.Unlocks[unlockType] == true;
end

-- ===========================================================================
-- Ask first: beliefs, wonders and districts wait for a yes. A no is respected for ten turns, and what is not answered
-- by the end of the turn is asked again.
-- ===========================================================================
local Ask = { List = {}, PAUSE = 10, Answered = 0 };
function Ask.Show()
	local question = Ask.List[1];
	Controls.Question:SetHide(question == nil);
	if question == nil then Ask.Answered = 0; return; end
	-- Several in a row look alike, so they are counted
	local total = Ask.Answered + #Ask.List;
	Controls.QuestionText:SetText(total > 1 and (Ask.Answered + 1) .. "/" .. total .. "   " .. question.Text or question.Text);
end

function Ask.IsRefused(key) return IsOn("Ask") and Game.GetCurrentGameTurn() < (Mine("Refused")[key] or 0); end

-- act is carried out now, or after a yes. onNo makes room for other choices.
function Ask.First(key, text, act, onNo)
	if not IsOn("Ask") then act(); return; end
	if Ask.IsRefused(key) then return; end
	for _, question in ipairs(Ask.List) do if question.Key == key then return; end end
	table.insert(Ask.List, { Key = key, Text = text, Act = act, OnNo = onNo });
	Ask.Show();
end

function Ask.Answer(isYes)
	if #Ask.List == 0 then return; end
	local question = table.remove(Ask.List, 1);
	Ask.Answered = Ask.Answered + 1;
	local ran, message = pcall(function()
		if isYes then question.Act(); return; end
		Mine("Refused")[question.Key] = Game.GetCurrentGameTurn() + Ask.PAUSE;
		if question.OnNo ~= nil then question.OnNo(); end
	end);
	if not ran then print("ERROR in an answer: " .. tostring(message)); end
	Ask.Show();
end

function Ask.Clear()
	Ask.List = {};
	Ask.Show();
end

-- For something a city is to build. It is held free until the answer, and a no gives it to the other parts.
function Ask.Build(kind, pCity, row, act)
	local city, id = Locale.Lookup(pCity:GetName()), pCity:GetID();
	Ask.First(kind .. " " .. id, T("ASK_BUILD", city, Locale.Lookup(row.Name)), function()
		if pCity:GetBuildQueue():GetSize() > 0 then return; end		-- the player was faster
		Remember(city .. ": " .. Locale.Lookup(row.Name));
		act();
	end, function()
		m_asked["Busy city " .. id], m_asked[kind] = nil, nil;
		for _, key in ipairs({ "Districts", "Wonders", "Production" }) do m_isDirty[key] = true; end
	end);
end
-- ===========================================================================
-- Research: whatever is finished soonest. One that can still be boosted waits a little.
-- ===========================================================================
local WAIT_FOR_BOOST, ADVICE, FITS_GOAL = 1.4, 0.75, 0.6;
local TREES = {
	{ Table = "Technologies", Type = "TechnologyType", Operation = "RESEARCH", Param = "PARAM_TECH_TYPE", Hash = "TechHash",
		Get = function(p) return p:GetTechs(); end, Now = function(t) return t:GetResearchingTech(); end,
		Has = function(t, i) return t:HasTech(i); end, Can = function(t, i) return t:CanResearch(i); end,
		Left = function(t, i) return t:GetResearchCost(i) - t:GetResearchProgress(i); end,
		Advice = function(ai) return ai:GetTechRecommendations(); end },
	{ Table = "Civics", Type = "CivicType", Operation = "PROGRESS_CIVIC", Param = "PARAM_CIVIC_TYPE", Hash = "CivicHash",
		Get = function(p) return p:GetCulture(); end, Now = function(t) return t:GetProgressingCivic(); end,
		Has = function(t, i) return t:HasCivic(i); end, Can = function(t, i) return t:CanProgress(i); end,
		Left = function(t, i) return t:GetCultureCost(i) - t:GetCulturalProgress(i); end,
		Advice = function(ai) return ai:GetCivicsRecommendations(); end },
};

local function ChooseResearch(def, pPlayer, tree)
	local canBoost, isAdvised = {}, {};
	for row in Rows("Boosts") do
		if row[def.Type] ~= nil then canBoost[row[def.Type]] = true; end
	end
	pcall(function()
		for _, advice in pairs(def.Advice(pPlayer:GetGrandStrategicAI())) do isAdvised[advice[def.Hash]] = true; end
	end);
	local best, least, repeatable = nil, nil, nil;
	for row in GameInfo[def.Table]() do
		if not def.Has(tree, row.Index) and def.Can(tree, row.Index) then
			if row.Repeatable then
				repeatable = row;
			else
				local effort = math.max(def.Left(tree, row.Index), 1);
				if canBoost[row[def.Type]] and not tree:HasBoostBeenTriggered(row.Index) then effort = effort * WAIT_FOR_BOOST; end
				if isAdvised[row.Hash] then effort = effort * ADVICE; end
				if Goal.IsOnTheWay(row[def.Type]) then effort = effort * FITS_GOAL; end
				if least == nil or effort < least then best, least = row, effort; end
			end
		end
	end
	return best or repeatable;
end

function Auto.Research(me, pPlayer)
	for _, def in ipairs(TREES) do
		local tree = def.Get(pPlayer);
		local now = def.Now(tree);
		-- Right after it is finished the old one can still be reported
		if now == nil or now < 0 or def.Has(tree, now) then
			local row = ChooseResearch(def, pPlayer, tree);
			if row ~= nil and IsNew(row[def.Type]) then
				UI.RequestPlayerOperation(me, PlayerOperations[def.Operation], {
					[PlayerOperations[def.Param]] = row.Hash,
					[PlayerOperations.PARAM_INSERT_MODE] = PlayerOperations.VALUE_EXCLUSIVE,
				});
				Remember(T("AUTO_RESEARCH") .. ": " .. Locale.Lookup(row.Name));
			end
		end
	end
end

-- ===========================================================================
-- Envoys: one at a time, as each one changes the picture
-- ===========================================================================
local function RateCityState(own, others, left)
	local isSuzerain = own >= 3 and own > others;
	local missing = math.max(3, others + 1) - own;
	if not isSuzerain and missing <= left then return 100 - missing; end		-- can be won now
	if own == 0 then return 60; end												-- the first one brings a bonus at once
	if isSuzerain and own - others == 1 then return 50; end						-- could be lost
	if own < 3 then return 40 + own; end
	if own < 6 then return 30 + own; end
	return isSuzerain and 1 or 20 - math.min(missing, 19);
end

function Auto.Envoys(me, pPlayer)
	local left = pPlayer:GetInfluence():GetTokensToGive();
	if left <= 0 then return; end
	local best, most, bestOwn = nil, nil, 0;
	for _, id in ipairs(PlayerManager.GetAliveMinorIDs()) do
		local influence = Players[id]:GetInfluence();
		if influence ~= nil and influence:CanReceiveInfluence() and pPlayer:GetDiplomacy():HasMet(id) and not pPlayer:GetDiplomacy():IsAtWarWith(id) then
			local own, others = influence:GetTokensReceived(me), 0;
			for _, otherID in ipairs(PlayerManager.GetAliveMajorIDs()) do
				if otherID ~= me then others = math.max(others, influence:GetTokensReceived(otherID)); end
			end
			local score = RateCityState(own, others, left);
			if most == nil or score > most then best, most, bestOwn = id, score, own; end
		end
	end
	if best == nil or not IsNew("Envoy " .. best .. " " .. bestOwn .. " " .. left) then return; end
	Remember(T("AUTO_ENVOYS") .. ": " .. Locale.Lookup(PlayerConfigurations[best]:GetCivilizationShortDescription()));
	UI.RequestPlayerOperation(me, PlayerOperations.GIVE_INFLUENCE_TOKEN, { [PlayerOperations.PARAM_PLAYER_ONE] = best });
end

-- ===========================================================================
-- Units, at the start of the turn
-- ===========================================================================
local function IsFighter(row) return row.Combat > 0 or row.RangedCombat > 0 or row.Bombard > 0; end

-- The game wants its gold, so what is missing is lent first and the price is given back afterwards.
function Auto.Upgrade(me, pPlayer)
	local units, price = {}, 0;
	for _, pUnit in pPlayer:GetUnits():Members() do
		local pPlot = Map.GetPlot(pUnit:GetX(), pUnit:GetY());
		if pPlot ~= nil and pPlot:GetOwner() == me and pUnit:GetMovementMovesRemaining() > 0
			and UnitManager.CanStartCommand(pUnit, UnitCommandTypes.UPGRADE, true) and not IsBusy(pUnit, "Upgrade") then
			table.insert(units, pUnit);
			price = price + (pUnit:GetUpgradeCost() or 0);
		end
	end
	local gold = math.floor(pPlayer:GetTreasury():GetGoldBalance());
	if m_loan == nil then
		if #units == 0 or not IsNew("Upgrade") then return; end
		if price > gold then
			m_loan, m_loanWait = math.ceil(price - gold), 0;
			m_isDirty.Upgrade = true;
			Send("AutoGold", { target = me, amount = m_loan });
			return;
		end
	elseif price > gold and m_loanWait < 20 then		-- not here yet
		m_loanWait = m_loanWait + 1;
		m_isDirty.Upgrade = true;
		return;
	end

	local loan, paid, orders = m_loan or 0, 0, {};
	m_loan = nil;
	for _, pUnit in ipairs(units) do
		local canStart, results = UnitManager.CanStartCommand(pUnit, UnitCommandTypes.UPGRADE, false, true);
		if canStart then
			local row = results ~= nil and GameInfo.Units[results[UnitCommandResults.UNIT_TYPE]] or nil;
			paid = paid + (pUnit:GetUpgradeCost() or 0);
			m_own[pUnit:GetID()] = true;
			table.insert(orders, pUnit);
			Remember(T("AUTO_UPGRADE") .. ": " .. Locale.Lookup(row ~= nil and row.Name or pUnit:GetName()));
		end
	end
	for _, pUnit in ipairs(orders) do UnitManager.RequestCommand(pUnit, UnitCommandTypes.UPGRADE); end
	if paid ~= loan then Send("AutoGold", { target = me, amount = paid - loan }); end
end

-- The most advanced promotion, and among equals the one that opens the way to more others
function Auto.Promote(me, pPlayer)
	local opens, orders = {}, {};
	for row in Rows("UnitPromotionPrereqs") do opens[row.PrereqUnitPromotion] = (opens[row.PrereqUnitPromotion] or 0) + 1; end
	for _, pUnit in pPlayer:GetUnits():Members() do
		if IsFighter(GameInfo.Units[pUnit:GetUnitType()]) then
			local canStart, results = UnitManager.CanStartCommand(pUnit, UnitCommandTypes.PROMOTE, true, true);
			local best, most = nil, nil;
			for _, index in pairs(canStart and results ~= nil and results[UnitCommandResults.PROMOTIONS] or {}) do
				local row = GameInfo.UnitPromotions[index];
				local score = row.Level * 100 + (opens[row.UnitPromotionType] or 0) - row.Index / 10000;
				if most == nil or score > most then best, most = row, score; end
			end
			if best ~= nil and IsNew("Promote " .. pUnit:GetID()) and not IsBusy(pUnit, "Promote") then table.insert(orders, { Unit = pUnit, Row = best }); end
		end
	end
	for _, order in ipairs(orders) do
		m_own[order.Unit:GetID()] = true;
		Remember(T("AUTO_PROMOTE") .. ": " .. Locale.Lookup(order.Unit:GetName()) .. ", " .. Locale.Lookup(order.Row.Name));
		UnitManager.RequestCommand(order.Unit, UnitCommandTypes.PROMOTE, { [UnitCommandTypes.PARAM_PROMOTION_TYPE] = order.Row.Index });
	end
end

-- Both take the unit's turn, which is given back here
local function OnUnitChanged(playerID, unitID)
	if playerID ~= Game.GetLocalPlayer() or not m_own[unitID] then return; end
	m_own[unitID] = nil;
	table.insert(m_spent, unitID);
end

-- ===========================================================================
-- Production: only for cities with nothing to do. Districts and wonders have their own switches. Anything that rules out
-- something else (museums, power plants, government buildings) stay with the player.
-- ===========================================================================
local m_left = nil;			-- buildings left to the player
local m_worth = {};			-- what a building brings
local function LoadBuildings()
	if m_left ~= nil then return; end
	m_left, m_worth = {}, {};
	for row in Rows("MutuallyExclusiveBuildings") do m_left[row.Building] = true; end
	for row in Rows("Building_YieldChanges") do m_worth[row.BuildingType] = (m_worth[row.BuildingType] or 0) + 4 * row.YieldChange * Goal.Weigh(row.YieldType); end
end

local function CanBuild(queue, what) return queue:CanProduce(what, true) and queue:CanProduce(what, false, true) == true; end

local function NeedsTrader(pPlayer)
	local count = 0;
	for _, pUnit in pPlayer:GetUnits():Members() do
		if GameInfo.Units[pUnit:GetUnitType()].MakeTradeRoute then count = count + 1; end
	end
	return count < pPlayer:GetTrade():GetOutgoingRouteCapacity();
end

local function IsPlain(row)		-- a building that rules nothing else out
	return not row.IsWonder and not row.RequiresPlacement and not m_left[row.BuildingType] and (row.GovernmentTierRequirement or "") == "";
end

local function RateBuilding(row)
	if (row.OuterDefenseHitPoints or 0) > 0 then return 3; end
	return 10 + (m_worth[row.BuildingType] or 0) + 2 * (row.Housing or 0) + 3 * (row.Entertainment or 0) + (Goal.IsFor(row.PrereqDistrict) and 8 or 0);
end

-- For conquest: the strongest land unit, until there are three for each city
local ARMY_PER_CITY = 3;
local function IsGuard(row) return IsFighter(row) and row.PromotionClass ~= "PROMOTION_CLASS_RECON" and row.Domain == "DOMAIN_LAND"; end
local function ChooseFighter(pPlayer, queue, isEndless)
	local count, cities, best, most = 0, 0, nil, 0;
	for _, pUnit in pPlayer:GetUnits():Members() do if IsGuard(GameInfo.Units[pUnit:GetUnitType()]) then count = count + 1; end end
	for _ in pPlayer:GetCities():Members() do cities = cities + 1; end
	if not isEndless and count >= ARMY_PER_CITY * cities then return nil; end
	for row in GameInfo.Units() do
		local strength = math.max(row.Combat, row.RangedCombat, row.Bombard);
		if strength > most and row.Domain == "DOMAIN_LAND" and row.FormationClass == "FORMATION_CLASS_LAND_COMBAT"
			and CanBuild(queue, { UnitType = row.Hash, MilitaryFormationType = MilitaryFormationTypes.STANDARD_MILITARY_FORMATION }) then
			best, most = row, strength;
		end
	end
	return best;
end

-- When there is no building left, as in the first turns: a fighter for each city and one more, a Builder unless
-- "Improve land" does that work, and a Settler for the player to lead. One of each at a time in the whole empire.
local MOST_CITIES, SETTLER_PEOPLE = 8, 2;
local function ChooseUnit(pPlayer, queue, people)
	local fighters, cities, builders, settlers = m_asked.Fighters or 0, 0, 0, 0;
	local function Count(row)
		if row == nil then return; end
		if IsGuard(row) then fighters = fighters + 1; elseif row.FoundCity then settlers = settlers + 1; elseif (row.BuildCharges or 0) > 0 then builders = builders + 1; end
	end
	for _, pUnit in pPlayer:GetUnits():Members() do Count(GameInfo.Units[pUnit:GetUnitType()]); end
	for _, pCity in pPlayer:GetCities():Members() do
		cities = cities + 1;
		local busy = pCity:GetBuildQueue();		-- an idle one answers 0, which is also the first unit
		if busy:GetSize() > 0 then Count(GameInfo.Units[busy:GetCurrentProductionTypeHash()]); end
	end
	local function Find(order, isWanted)
		if m_asked[order] then return nil; end
		for row in GameInfo.Units() do
			if isWanted(row) and CanBuild(queue, { UnitType = row.Hash, MilitaryFormationType = MilitaryFormationTypes.STANDARD_MILITARY_FORMATION }) then return row, order; end
		end
	end
	if fighters < cities + 1 then
		local row = ChooseFighter(pPlayer, queue, true);
		if row ~= nil then return row, "Fighters"; end
	end
	local row, order = nil, nil;
	if builders == 0 and not IsOn("Improve") then row, order = Find("Builder", function(unit) return (unit.BuildCharges or 0) > 0; end); end
	if row == nil and settlers == 0 and cities < MOST_CITIES and people >= SETTLER_PEOPLE then row, order = Find("Settler", function(unit) return unit.FoundCity == true; end); end
	return row, order;
end

local function ChooseProduction(pPlayer, queue, people)
	local fighter = Goal.Now == "WAR" and ChooseFighter(pPlayer, queue) or nil;
	if fighter ~= nil then return fighter, "PARAM_UNIT_TYPE"; end
	local trader = GameInfo.Units.UNIT_TRADER;
	if trader ~= nil and not m_asked.Trader and NeedsTrader(pPlayer)
		and CanBuild(queue, { UnitType = trader.Hash, MilitaryFormationType = MilitaryFormationTypes.STANDARD_MILITARY_FORMATION }) then
		return trader, "PARAM_UNIT_TYPE";
	end
	local best, most = nil, 0;
	for row in GameInfo.Buildings() do
		if IsPlain(row) and not row.MustPurchase and CanBuild(queue, row.Hash) then
			local score = RateBuilding(row) / math.max(queue:GetBuildingCost(row.Index), 1);
			if score > most then best, most = row, score; end
		end
	end
	if best ~= nil then return best, "PARAM_BUILDING_TYPE"; end
	local unit, order = ChooseUnit(pPlayer, queue, people);
	if unit ~= nil then
		m_asked[order] = order == "Fighters" and (m_asked.Fighters or 0) + 1 or true;
		return unit, "PARAM_UNIT_TYPE";
	end
	for points in Rows("Project_GreatPersonPoints") do
		local row = GameInfo.Projects[points.ProjectType];
		if row ~= nil and not row.SpaceRace and CanBuild(queue, row.Hash) then return row, "PARAM_PROJECT_TYPE"; end
	end
	local last = ChooseFighter(pPlayer, queue, true);		-- better than an idle city
	if last ~= nil then return last, "PARAM_UNIT_TYPE"; end
end

-- The tile that is missed least. Tiles with a resource are never used up.
local function ChooseTile(pCity, row)
	local results = CityManager.GetOperationTargets(pCity, CityOperationTypes.BUILD, { [CityOperationTypes.PARAM_BUILDING_TYPE] = row.Hash });
	local best, least = nil, nil;
	for _, plotID in ipairs(results ~= nil and results[CityOperationResults.PLOTS] or {}) do
		local pPlot = Map.GetPlotByIndex(plotID);
		if pPlot:GetResourceType() == -1 then
			local loss = pPlot:GetImprovementType() ~= -1 and 2 or 0;
			for yield in GameInfo.Yields() do loss = loss + pPlot:GetYield(yield.Index); end
			if least == nil or loss < least then best, least = pPlot, loss; end
		end
	end
	return best;
end

-- One wonder at a time in the whole empire, in the idle city that is done with it first
local WONDER_TURNS = 20;
function Auto.Wonders(me, pPlayer)
	IsNew("");		-- a new turn forgets the old orders
	for _, pCity in pPlayer:GetCities():Members() do
		local kNow = GameInfo.Buildings[pCity:GetBuildQueue():GetCurrentProductionTypeHash()];
		if kNow ~= nil and kNow.IsWonder then return; end
	end
	local best = nil;
	for _, pCity in pPlayer:GetCities():Members() do
		local queue = pCity:GetBuildQueue();
		if queue:GetSize() == 0 and not m_asked["Busy city " .. pCity:GetID()] and not IsLeftOut(pCity) and not Ask.IsRefused("Wonder " .. pCity:GetID()) then
			for row in GameInfo.Buildings() do
				if row.IsWonder and CanBuild(queue, row.Hash) then
					local turns = queue:GetTurnsLeft(row.Hash);
					if turns >= 0 and turns <= WONDER_TURNS and (best == nil or turns < best.Turns) then
						local pPlot = ChooseTile(pCity, row);
						if pPlot ~= nil then best = { City = pCity, Row = row, Plot = pPlot, Turns = turns }; end
					end
				end
			end
		end
	end
	if best == nil or not IsNew("Wonder") then return; end
	m_asked["Busy city " .. best.City:GetID()] = true;		-- so that it is not given other work as well
	Ask.Build("Wonder", best.City, best.Row, function()
		CityManager.RequestOperation(best.City, CityOperationTypes.BUILD, {
			[CityOperationTypes.PARAM_BUILDING_TYPE] = best.Row.Hash,
			[CityOperationTypes.PARAM_X] = best.Plot:GetX(),
			[CityOperationTypes.PARAM_Y] = best.Plot:GetY(),
			[CityOperationTypes.PARAM_INSERT_MODE] = CityOperationTypes.VALUE_APPEND,
		});
	end);
end

-- Looks a moment later whether the cities really started. If not, the order is given again.
local START_WAIT, START_TRIES = 2, 3;
local function CheckStarted(pPlayer)
	if Ticks.Production ~= nil then return; end
	local waited = 0;
	SetTick("Production", function(seconds)
		waited = waited + seconds;
		if waited < START_WAIT then return; end
		SetTick("Production", nil);
		local isIdle = false;
		for _, pCity in pPlayer:GetCities():Members() do
			local id = pCity:GetID();
			local tries = m_asked["Tries " .. id] or 0;
			if m_asked["Ordered " .. id] and pCity:GetBuildQueue():GetSize() == 0 and tries < START_TRIES then
				print("Production: " .. Locale.Lookup(pCity:GetName()) .. " is still idle, asks again");
				m_asked["Tries " .. id], m_asked["Ordered " .. id], isIdle = tries + 1, nil, true;
			end
		end
		if not isIdle then return; end
		m_asked.Settler, m_asked.Builder, m_asked.Fighters, m_asked.Trader = nil, nil, nil, nil;
		m_isDirty.Production = true;
		LookNow();
	end);
end

function Auto.Production(me, pPlayer)
	LoadBuildings();
	IsNew("");		-- a new turn forgets the old orders
	for _, pCity in pPlayer:GetCities():Members() do
		local queue = pCity:GetBuildQueue();
		if queue:GetSize() == 0 and m_asked["Ordered " .. pCity:GetID()] then
			CheckStarted(pPlayer);
		elseif queue:GetSize() == 0 and not m_asked["Busy city " .. pCity:GetID()] and not IsLeftOut(pCity) then
			local row, param = ChooseProduction(pPlayer, queue, pCity:GetPopulation());
			if row ~= nil then
				m_asked["Ordered " .. pCity:GetID()], m_asked["City " .. pCity:GetID() .. " " .. row.Hash] = true, true;
				if param == "PARAM_UNIT_TYPE" and row.UnitType == "UNIT_TRADER" then m_asked.Trader = true; end
				Remember(Locale.Lookup(pCity:GetName()) .. ": " .. Locale.Lookup(row.Name));
				CityManager.RequestOperation(pCity, CityOperationTypes.BUILD, {
					[CityOperationTypes[param]] = row.Hash,
					[CityOperationTypes.PARAM_INSERT_MODE] = CityOperationTypes.VALUE_APPEND,
				});
				CheckStarted(pPlayer);
			else
				print("Production: nothing to build in " .. Locale.Lookup(pCity:GetName()));
			end
		elseif queue:GetSize() == 0 then
			print("Production: skips " .. Locale.Lookup(pCity:GetName()) .. (IsLeftOut(pCity) and ", left to the player" or ", other order given"));
		end
	end
end

-- ===========================================================================
-- Helpers for the parts below
-- ===========================================================================
local function Asked()			-- the orders of this turn
	IsNew("");
	return m_asked;
end

local function Name(what) return Locale.Lookup(what:GetName()); end

local function At(x, y) return { [UnitOperationTypes.PARAM_X] = x, [UnitOperationTypes.PARAM_Y] = y }; end

local function Order(pUnit, operation, params)
	if not UnitManager.CanStartOperation(pUnit, operation, nil, params) then return false; end
	UnitManager.RequestOperation(pUnit, operation, params);
	return true;
end

-- Orders that need nothing but the unit where it stands
local function Act(pUnit, operationType)
	local row = GameInfo.UnitOperations[operationType];
	if row == nil or not UnitManager.CanStartOperation(pUnit, row.Hash, nil, false, true) then return false; end
	UnitManager.RequestOperation(pUnit, row.Hash);
	return true;
end

-- How another civilization stands to the player: "ALLIED", "DECLARED_FRIEND", "WAR" and so on
local function GetStance(me, id)
	local row = GameInfo.DiplomaticStates[Players[id]:GetDiplomaticAI():GetDiplomaticStateIndex(me)];
	return row ~= nil and string.gsub(row.StateType, "^DIPLO_STATE_", "") or "";
end

local function HasPromised(me, id, promise)
	local ran, isMade = pcall(function() return Players[me]:GetDiplomacy():IsPromiseMade(id, PromiseTypes[promise]); end);
	return ran and isMade == true;
end

-- Units with something to do somewhere: go to the best place that is not too far, and do it there.
-- places = list of { Index = plot index, Worth = number }, act = function(pUnit) that returns true when it was ordered
-- The second result is true when it looked everywhere and found nothing to do.
local PATHS, RETRY = 12, 10;	-- places to look at per unit, and turns until a place that did not work is tried again

local function Lead(pUnit, places, maxTurns, act, paths)
	local id, turn, asked = pUnit:GetID(), Game.GetCurrentGameTurn(), Asked();
	local pHere = Map.GetPlot(pUnit:GetX(), pUnit:GetY());
	if pHere == nil then return false; end		-- units on a journey can be off the map
	local here = pHere:GetIndex();
	if pUnit:GetMovesRemaining() <= 0 or not IsNew("Lead " .. id .. " " .. here) then return false; end
	local open = {};
	for _, place in ipairs(places) do
		local pPlot = Map.GetPlotByIndex(place.Index);
		local refused = Mine("Places")[id .. " " .. place.Index];
		if (refused == nil or turn - refused >= RETRY) and (asked["Place " .. place.Index] or id) == id then
			table.insert(open, { Index = place.Index, Plot = pPlot, Worth = place.Worth,
				Distance = Map.GetPlotDistance(pUnit:GetX(), pUnit:GetY(), pPlot:GetX(), pPlot:GetY()) });
		end
	end
	table.sort(open, function(a, b)
		if a.Distance ~= b.Distance then return a.Distance < b.Distance; end
		return a.Index < b.Index;
	end);
	for i = 1, math.min(#open, paths or PATHS) do
		local place = open[i];
		if place.Index == here then
			place.Turns = 0;
		else
			local path = UnitManager.GetMoveToPathEx(pUnit, place.Index);
			if path ~= nil and path.plots ~= nil and #path.plots > 1 then place.Turns = math.max(path.turns[#path.turns] or 1, 1); end
		end
		place.Score = place.Turns ~= nil and place.Turns <= maxTurns and place.Worth / (place.Turns + 2) or 0;
	end
	table.sort(open, function(a, b)
		if (a.Score or 0) ~= (b.Score or 0) then return (a.Score or 0) > (b.Score or 0); end
		return a.Index < b.Index;
	end);
	for _, place in ipairs(open) do
		if (place.Score or 0) <= 0 then return false, true; end
		local isDone = nil;
		if place.Turns == 0 then
			isDone = act(pUnit);
		else
			local params = At(place.Plot:GetX(), place.Plot:GetY());
			params[UnitOperationTypes.PARAM_MODIFIERS] = UnitOperationMoveModifiers.NONE;
			isDone = Order(pUnit, UnitOperationTypes.MOVE_TO, params);
		end
		if isDone then
			asked["Place " .. place.Index] = id;
			return true;
		end
		Mine("Places")[id .. " " .. place.Index] = turn;
	end
	return false, true;
end

-- Promotions of units that do not fight. True while one is on its way.
local function Learn(pUnit, preferred)
	local canStart, results = UnitManager.CanStartCommand(pUnit, UnitCommandTypes.PROMOTE, true, true);
	local best = nil;
	for _, index in pairs(canStart and results ~= nil and results[UnitCommandResults.PROMOTIONS] or {}) do
		local row = GameInfo.UnitPromotions[index];
		if best == nil or (preferred[row.UnitPromotionType] or 99) < (preferred[best.UnitPromotionType] or 99) then best = row; end
	end
	if best == nil then return false; end
	if IsNew("Promote " .. pUnit:GetID()) then
		Remember(T("AUTO_PROMOTE") .. ": " .. Name(pUnit) .. ", " .. Locale.Lookup(best.Name));
		UnitManager.RequestCommand(pUnit, UnitCommandTypes.PROMOTE, { [UnitCommandTypes.PARAM_PROMOTION_TYPE] = best.Index });
	end
	return true;
end

-- ===========================================================================
-- Trade routes: idle Traders take the route that brings most. They change city only when that is clearly better.
-- ===========================================================================
do -- Trade
local WORTH = { YIELD_FOOD = 1, YIELD_PRODUCTION = 1.2, YIELD_GOLD = 0.5, YIELD_SCIENCE = 1, YIELD_CULTURE = 1.1, YIELD_FAITH = 0.6 };
local MOVE_GAIN, MOVE_REST = 1.5, 5;

local function RateRoute(pFrom, pTo)
	local trade, score = Game.GetTradeManager(), 0;
	local a, b, c, d = pFrom:GetOwner(), pFrom:GetID(), pTo:GetOwner(), pTo:GetID();
	local function Count(yields)
		for i, amount in ipairs(yields or {}) do
			local row = GameInfo.Yields[i - 1];
			if row ~= nil then score = score + amount * (WORTH[row.YieldType] or 0) * Goal.Weigh(row.YieldType); end
		end
	end
	Count(trade:CalculateOriginYieldsFromPotentialRoute(a, b, c, d));
	Count(trade:CalculateOriginYieldsFromPath(a, b, c, d));
	Count(trade:CalculateOriginYieldsFromModifiers(a, b, c, d));
	if a == c then		-- the other city is the player's own as well
		Count(trade:CalculateDestinationYieldsFromPotentialRoute(a, b, c, d));
		Count(trade:CalculateDestinationYieldsFromPath(a, b, c, d));
		Count(trade:CalculateDestinationYieldsFromModifiers(a, b, c, d));
	end
	return score;
end

local function RouteKey(pFrom, pTo) return "Route " .. pFrom:GetID() .. " " .. pTo:GetOwner() .. " " .. pTo:GetID(); end

local function GetBestRoute(me, pFrom, isAway, known)
	local key = pFrom:GetID() .. (isAway and " away" or "");
	if known[key] ~= nil then return known[key] or nil; end
	local best = nil;
	for _, pOther in ipairs(PlayerManager.GetAlive()) do
		for _, pTo in pOther:GetCities():Members() do
			if not Asked()[RouteKey(pFrom, pTo)] and Game.GetTradeManager():CanStartRoute(me, pFrom:GetID(), pOther:GetID(), pTo:GetID(), isAway) then
				local score = RateRoute(pFrom, pTo);
				if best == nil or score > best.Score then best = { From = pFrom, To = pTo, Score = score }; end
			end
		end
	end
	known[key] = best or false;
	return best;
end

-- The game opens its route window for a selected Trader, and that window fails when the Trader is gone
local function LetGo(pUnit)
	local pSelected = UI.GetHeadSelectedUnit();
	if pSelected == nil or pSelected:GetID() ~= pUnit:GetID() or pSelected:GetOwner() ~= pUnit:GetOwner() then return; end
	UI.DeselectUnit(pSelected);
	if UI.GetInterfaceMode() == InterfaceModeTypes.MAKE_TRADE_ROUTE then UI.SetInterfaceMode(InterfaceModeTypes.SELECTION); end
end

function Auto.Trade(me, pPlayer)
	local turn = Game.GetCurrentGameTurn();
	for _, pUnit in pPlayer:GetUnits():Members() do
		local id, x, y = pUnit:GetID(), pUnit:GetX(), pUnit:GetY();
		if GameInfo.Units[pUnit:GetUnitType()].MakeTradeRoute and pUnit:GetMovesRemaining() > 0 and IsNew("Trader " .. id .. " " .. x .. " " .. y) then
			local known = {};
			local pHere = Cities.GetCityInPlot(x, y);
			local here = pHere ~= nil and pHere:GetOwner() == me and GetBestRoute(me, pHere, false, known) or nil;
			local away = nil;
			if here == nil or Mine("Moved")[id] == nil or turn - Mine("Moved")[id] >= MOVE_REST then
				for _, pCity in pPlayer:GetCities():Members() do
					if (pHere == nil or pCity:GetID() ~= pHere:GetID())
						and UnitManager.CanStartOperation(pUnit, UnitOperationTypes.TELEPORT_TO_CITY, nil, At(pCity:GetX(), pCity:GetY())) then
						local route = GetBestRoute(me, pCity, true, known);
						if route ~= nil and (away == nil or route.Score > away.Score) then away = route; end
					end
				end
			end
			if away ~= nil and (here == nil or away.Score > here.Score * MOVE_GAIN + 1) then
				LetGo(pUnit);
				if Order(pUnit, UnitOperationTypes.TELEPORT_TO_CITY, At(away.From:GetX(), away.From:GetY())) then Mine("Moved")[id] = turn; end
			elseif here ~= nil then
				local params = {
					[UnitOperationTypes.PARAM_X0] = here.To:GetX(), [UnitOperationTypes.PARAM_Y0] = here.To:GetY(),
					[UnitOperationTypes.PARAM_X1] = here.From:GetX(), [UnitOperationTypes.PARAM_Y1] = here.From:GetY(),
				};
				if UnitManager.CanStartOperation(pUnit, UnitOperationTypes.MAKE_TRADE_ROUTE, nil, params) then
					Asked()[RouteKey(here.From, here.To)] = true;
					Remember(T("AUTO_TRADE") .. ": " .. Name(here.From) .. ", " .. Name(here.To));
					LetGo(pUnit);
					UnitManager.RequestOperation(pUnit, UnitOperationTypes.MAKE_TRADE_ROUTE, params);
				end
			end
		end
	end
end
end -- Trade

-- ===========================================================================
-- Policy cards: only when the game allows a change for free. Empty slots are always filled, others only for a clear gain.
-- ===========================================================================
do -- Policies
local KEEP, GAIN = 1.2, 1.15;
-- Worth of a card: a fixed part, and one that grows with what the empire has
local FIXED = {
	URBAN_PLANNING = 5, GOD_KING = 3, ILKUM = 3, SERFDOM = 5, PUBLIC_WORKS = 4, COLONIZATION = 3, LAND_SURVEYORS = 1.5, EXPROPRIATION = 2.5,
	MEDINA_QUARTER = 4, LIBERALISM = 4, NEW_DEAL = 6, GOTHIC_ARCHITECTURE = 3, SKYSCRAPERS = 3, CORVEE = 2, COLLECTIVIZATION = 3,
	DISCIPLINE = 3, SURVEY = 2, RETAINERS = 2, RETINUES = 2, PROFESSIONAL_ARMY = 2.5, FORCE_MODERNIZATION = 2.5,
	CHARISMATIC_LEADER = 4, DIPLOMATIC_LEAGUE = 4, MERCHANT_CONFEDERATION = 5, CONTAINMENT = 5, RAJ = 5, GUNBOAT_DIPLOMACY = 6,
	INTERNATIONAL_SPACE_AGENCY = 6, COLLECTIVE_ACTIVISM = 5, WISSELBANKEN = 5, ARSENAL_OF_DEMOCRACY = 3, MACHIAVELLIANISM = 1.5,
	INSPIRATION = 3, REVELATION = 2, LITERARY_TRADITION = 2.5, NAVIGATION = 1.5, TRAVELING_MERCHANTS = 2.5, INVENTION = 4, FRESCOES = 3,
	STRATEGOS = 1, LAISSEZ_FAIRE = 4, NOBEL_PRIZE = 4, SYMPHONIES = 3, MILITARY_ORGANIZATION = 1.5,
};
local PER_DISTRICT = {
	NATURAL_PHILOSOPHY = { "DISTRICT_CAMPUS", 2 }, RATIONALISM = { "DISTRICT_CAMPUS", 3 }, FIVE_YEAR_PLAN = { "DISTRICT_CAMPUS", 4 },
	SCRIPTURE = { "DISTRICT_HOLY_SITE", 1.5 }, SIMULTANEUM = { "DISTRICT_HOLY_SITE", 2 }, CRAFTSMEN = { "DISTRICT_INDUSTRIAL_ZONE", 2.5 },
	TOWN_CHARTERS = { "DISTRICT_COMMERCIAL_HUB", 1.2 }, FREE_MARKET = { "DISTRICT_COMMERCIAL_HUB", 2 }, NAVAL_INFRASTRUCTURE = { "DISTRICT_HARBOR", 1.5 },
	ECONOMIC_UNION = { "DISTRICT_COMMERCIAL_HUB", 3 }, AESTHETICS = { "DISTRICT_THEATER", 1.5 }, GRAND_OPERA = { "DISTRICT_THEATER", 3 },
};
local PER_ROUTE = { CARAVANSARIES = 1.2, TRIANGULAR_TRADE = 2.5, MARKET_ECONOMY = 2.5, ECOMMERCE = 5, TRADE_CONFEDERATION = 1.5, COLLECTIVISM = 1 };
local PER_CITY = { INSULAE = 0.6, CIVIL_PRESTIGE = 0.8, PRAETORIUM = 0.5, COLONIAL_OFFICES = 0.4, COMMUNICATIONS_OFFICE = 0.4 };
local PER_UNIT = { CONSCRIPTION = 0.4, LEVEE_EN_MASSE = 0.8 };
local WARTIME = {		-- worth something only then
	AGOGE = 3, FEUDAL_CONTRACT = 4, GRANDE_ARMEE = 4, MILITARY_FIRST = 5, MANEUVER = 2, CHIVALRY = 3, LIGHTNING_WARFARE = 4, LOGISTICS = 4,
	BASTIONS = 3, LIMES = 2, WARS_OF_RELIGION = 2, TOTAL_WAR = 2, NATIONAL_IDENTITY = 4, FINEST_HOUR = 4, STRATEGIC_AIR_FORCE = 3, VETERANCY = 1.5,
};

local FOR_GOAL = {		-- count double then
	SCIENCE = "INVENTION,NOBEL_PRIZE,INTERNATIONAL_SPACE_AGENCY,INTEGRATED_SPACE_CELL,NATURAL_PHILOSOPHY,RATIONALISM,FIVE_YEAR_PLAN",
	CULTURE = "FRESCOES,LITERARY_TRADITION,SYMPHONIES,HERITAGE_TOURISM,SATELLITE_BROADCASTS,ONLINE_COMMUNITIES,AESTHETICS,GRAND_OPERA",
	FAITH = "REVELATION,SCRIPTURE,SIMULTANEUM,RELIGIOUS_ORDERS,GOD_KING",
	DIPLOMACY = "CHARISMATIC_LEADER,DIPLOMATIC_LEAGUE,MERCHANT_CONFEDERATION,CONTAINMENT,RAJ,GUNBOAT_DIPLOMACY,COLLECTIVE_ACTIVISM,WISSELBANKEN",
	WAR = "CONSCRIPTION,LEVEE_EN_MASSE,PROFESSIONAL_ARMY,FORCE_MODERNIZATION,DISCIPLINE,RETAINERS",
};

local function ReadEmpire(me, pPlayer)
	local own = { Districts = {}, Cities = 0, Routes = 0, Fighters = 0, IsAtWar = false };
	for _, pCity in pPlayer:GetCities():Members() do
		own.Cities = own.Cities + 1;
		own.Routes = own.Routes + #(pCity:GetTrade():GetOutgoingRoutes() or {});
		for _, pDistrict in pCity:GetDistricts():Members() do
			local base = GetBase(GameInfo.Districts[pDistrict:GetType()]);
			own.Districts[base] = (own.Districts[base] or 0) + 1;
		end
	end
	for _, pUnit in pPlayer:GetUnits():Members() do
		if IsFighter(GameInfo.Units[pUnit:GetUnitType()]) then own.Fighters = own.Fighters + 1; end
	end
	for _, id in ipairs(PlayerManager.GetAliveMajorIDs()) do
		if id ~= me and pPlayer:GetDiplomacy():IsAtWarWith(id) then own.IsAtWar = true; end
	end
	return own;
end

local function RateCard(row, own)
	local key = string.gsub(row.PolicyType, "^POLICY_", "");
	local district = PER_DISTRICT[key];
	local worth = 1 + (FIXED[key] or 0) + (PER_ROUTE[key] or 0) * own.Routes + (PER_CITY[key] or 0) * own.Cities + (PER_UNIT[key] or 0) * own.Fighters;
	if district ~= nil then worth = worth + (own.Districts[district[1]] or 0) * district[2]; end
	if WARTIME[key] ~= nil then worth = (own.IsAtWar or Goal.Now == "WAR") and worth + WARTIME[key] or 0.5; end
	if string.find("," .. (FOR_GOAL[Goal.Now] or "") .. ",", "," .. key .. ",", 1, true) then worth = 2 * worth + 2; end
	return worth;
end

-- The best cards for the slots, first those with a kind of their own, then the wildcards, which take any
local function Fill(slots, cards)
	local plan, used, total = {}, {}, 0;
	for _, isWild in ipairs({ false, true }) do
		for _, slot in ipairs(slots) do
			if (slot.Kind == "SLOT_WILDCARD") == isWild then
				for _, card in ipairs(cards) do
					if not used[card.Row.Index] and (isWild or card.Row.GovernmentSlotType == slot.Kind) then
						used[card.Row.Index], plan[slot.Index] = true, card.Row;
						total = total + card.Worth;
						break;
					end
				end
			end
		end
	end
	return plan, total;
end

-- Looks a moment later whether the cards are in. If not, the order is given again.
local CARD_WAIT, CARD_TRIES = 2, 3;
local function CheckCards(pPlayer, open)
	if Ticks.Policies ~= nil then return; end
	local waited = 0;
	SetTick("Policies", function(seconds)
		waited = waited + seconds;
		if waited < CARD_WAIT then return; end
		SetTick("Policies", nil);
		local left, tries = pPlayer:GetCulture():GetNumPolicySlotsOpen(), m_asked["Policy tries"] or 0;
		print("Policies: open slots before " .. open .. ", now " .. left);
		if open == 0 or left < open or tries >= CARD_TRIES then return; end
		m_asked["Policy tries"], m_asked["Policies " .. open] = tries + 1, nil;
		m_isDirty.Policies = true;
		LookNow();
	end);
end

function Auto.Policies(me, pPlayer)
	local culture = pPlayer:GetCulture();
	local open = culture:GetNumPolicySlotsOpen();
	if (open <= 0 and not culture:CivicCompletedThisTurn()) or culture:PolicyChangeMade() or not Game.IsAllowStrategicCommands(me) then return; end

	local isDark = {};		-- cards of a dark age cost as much as they bring, so they stay with the player
	for row in Rows("Policies_XP1") do isDark[row.PolicyType] = row.RequiresDarkAge; end
	local slots, isActive, clear, add = {}, {}, {}, {};
	for i = 0, culture:GetNumPolicySlots() - 1 do
		local now = culture:GetSlotPolicy(i);
		local slot = { Index = i, Kind = GameInfo.GovernmentSlots[culture:GetSlotType(i)].GovernmentSlotType, Now = now >= 0 and GameInfo.Policies[now] or nil };
		-- As the game's own screen does it: every slot is cleared, empty ones too, and what stays is put in again
		table.insert(clear, i);
		if slot.Now ~= nil then isActive[slot.Now.Index], add[i] = true, slot.Now.Hash; end
		if slot.Now == nil or not isDark[slot.Now.PolicyType] then table.insert(slots, slot); end
	end
	local own, all, new, before = ReadEmpire(me, pPlayer), {}, {}, 0;
	for row in GameInfo.Policies() do
		if not isDark[row.PolicyType] and culture:IsPolicyUnlocked(row.Hash) and not culture:IsPolicyObsolete(row.Hash)
			and not (culture.IsPolicyBanned ~= nil and culture:IsPolicyBanned(row.Hash)) then
			local worth = RateCard(row, own);
			if isActive[row.Index] then before = before + worth; end
			table.insert(all, { Row = row, Worth = worth, Score = isActive[row.Index] and worth * KEEP or worth });
			if not isActive[row.Index] then table.insert(new, all[#all]); end
		end
	end
	local function ByScore(a, b)
		if a.Score ~= b.Score then return a.Score > b.Score; end
		return a.Row.Index < b.Row.Index;
	end
	table.sort(all, ByScore);
	table.sort(new, ByScore);

	local empty = {};
	for _, slot in ipairs(slots) do if slot.Now == nil then table.insert(empty, slot); end end
	local names = {};
	local plan, gained = Fill(empty, new);
	local better, total = Fill(slots, all);
	if total > (before + gained) * GAIN + 1 then
		plan = better;
		for _, slot in ipairs(slots) do add[slot.Index] = nil; end
	end
	for index, row in pairs(plan) do
		add[index] = row.Hash;
		if not isActive[row.Index] then table.insert(names, Locale.Lookup(row.Name)); end
	end
	if #names == 0 or not IsNew("Policies " .. open) then return; end
	table.sort(names);
	Remember(T("AUTO_POLICIES") .. ": " .. table.concat(names, ", "));
	culture:RequestPolicyChanges(clear, add);
	CheckCards(pPlayer, open);
end
end -- Policies

-- ===========================================================================
-- Governors: up to three first, then their promotions. The free ones go to the largest city without one.
-- ===========================================================================
do -- Governors
local FIRST = { EDUCATOR = 1, RESOURCE_MANAGER = 2, MERCHANT = 3, BUILDER = 4, CARDINAL = 5, DEFENDER = 6, AMBASSADOR = 7 };
local ENOUGH = 3;

local FOR_GOAL = { SCIENCE = "EDUCATOR", CULTURE = "EDUCATOR", FAITH = "CARDINAL", DIPLOMACY = "AMBASSADOR", WAR = "DEFENDER" };

local function GetPlace(row)
	local key = string.gsub(row.GovernorType, "^GOVERNOR_THE_", "");
	return key == FOR_GOAL[Goal.Now] and 0 or FIRST[key] or 8;
end

local function GetNextTitle(governors, rows, count, cities)
	local candidate, promotion, promoted = nil, nil, nil;
	if governors:CanAppoint() then
		for _, row in ipairs(rows) do
			if not governors:HasGovernor(row.Hash) and governors:CanEverAppointGovernor(row.Hash) then candidate = row; break; end
		end
	end
	if candidate ~= nil and count < math.min(ENOUGH, cities) then return candidate; end
	for _, row in ipairs(rows) do
		if promotion == nil and governors:HasGovernor(row.Hash) and governors:CanPromoteGovernor(row.Hash) then
			for set in GameInfo.GovernorPromotionSets() do
				local kPromotion = set.GovernorType == row.GovernorType and GameInfo.GovernorPromotions[set.GovernorPromotion] or nil;
				if kPromotion ~= nil and governors:CanEarnPromotion(row.Hash, kPromotion.Hash) and (promotion == nil or kPromotion.Level > promotion.Level) then
					promotion, promoted = kPromotion, row;
				end
			end
		end
	end
	if promotion ~= nil then return promoted, promotion; end
	return candidate;
end

function Auto.Governors(me, pPlayer)
	if GameInfo.Governors == nil then return; end
	local governors, cities = pPlayer:GetGovernors(), {};
	if governors == nil then return; end
	for _, pCity in pPlayer:GetCities():Members() do table.insert(cities, pCity); end

	local stays = {};		-- secret societies
	for row in Rows("GovernorsCannotAssign") do stays[row.GovernorType] = row.CannotAssign; end
	local rows, count = {}, 0;
	for row in GameInfo.Governors() do
		if not stays[row.GovernorType] then
			table.insert(rows, row);
			if governors:HasGovernor(row.Hash) then count = count + 1; end
		end
	end
	table.sort(rows, function(a, b)
		if GetPlace(a) ~= GetPlace(b) then return GetPlace(a) < GetPlace(b); end
		return a.Index < b.Index;
	end);

	local spent = governors:GetGovernorPointsSpent();
	if governors:GetGovernorPoints() > spent then
		local row, kPromotion = GetNextTitle(governors, rows, count, #cities);
		if row ~= nil and IsNew("Title " .. spent) then
			Remember(T("AUTO_GOVERNORS") .. ": " .. Locale.Lookup(row.Name) .. (kPromotion ~= nil and ", " .. Locale.Lookup(kPromotion.Name) or ""));
			local params = { [PlayerOperations.PARAM_GOVERNOR_TYPE] = row.Index };
			if kPromotion ~= nil then params[PlayerOperations.PARAM_GOVERNOR_PROMOTION_TYPE] = kPromotion.Index; end
			UI.RequestPlayerOperation(me, kPromotion ~= nil and PlayerOperations.PROMOTE_GOVERNOR or PlayerOperations.APPOINT_GOVERNOR, params);
		end
	end

	local _, list = governors:GetGovernorList();
	for _, pGovernor in ipairs(list or {}) do
		local row = GameInfo.Governors[pGovernor:GetType()];
		if not stays[row.GovernorType] and pGovernor:GetAssignedCity() == nil and pGovernor:GetNeutralizedTurns() == 0 then
			local best, most = nil, nil;
			for _, pCity in ipairs(cities) do
				if governors:GetAssignedGovernor(pCity) == nil and not Asked()["Governor city " .. pCity:GetID()] and governors:CanAssignGovernor(row.Hash, pCity) then
					-- The defender helps most where the city might leave
					local score = row.GovernorType == "GOVERNOR_THE_DEFENDER" and -pCity:GetCulturalIdentity():GetLoyalty() or pCity:GetPopulation();
					if most == nil or score > most then best, most = pCity, score; end
				end
			end
			if best ~= nil and IsNew("Governor " .. row.GovernorType) then
				Asked()["Governor city " .. best:GetID()] = true;
				Remember(T("AUTO_GOVERNORS") .. ": " .. Locale.Lookup(row.Name) .. ", " .. Name(best));
				UI.RequestPlayerOperation(me, PlayerOperations.ASSIGN_GOVERNOR, {
					[PlayerOperations.PARAM_GOVERNOR_TYPE] = row.Index,
					[PlayerOperations.PARAM_PLAYER_ONE] = me,
					[PlayerOperations.PARAM_CITY_DEST] = best:GetID(),
				});
			end
		end
	end
end
end -- Governors

-- ===========================================================================
-- Great People: recruited as soon as the points are there, and used where the game marks a place for them.
-- Generals and Admirals help just by being near, so they are left alone. Prophets belong to Beliefs.
-- ===========================================================================
local function ToPlaces(plots, rate)
	local places = {};
	for _, index in ipairs(plots or {}) do
		local worth = rate == nil and 1 or rate(Map.GetPlotByIndex(index));
		if worth ~= nil then table.insert(places, { Index = index, Worth = worth }); end
	end
	return places;
end

do -- People
local KEPT = { GREAT_PERSON_CLASS_GENERAL = true, GREAT_PERSON_CLASS_ADMIRAL = true, GREAT_PERSON_CLASS_PROPHET = true, GREAT_PERSON_CLASS_COMANDANTE_GENERAL = true };
local TURNS = 15;

local function Use(pUnit)
	local row = GameInfo.UnitCommands.UNITCOMMAND_ACTIVATE_GREAT_PERSON;
	if row == nil or not UnitManager.CanStartCommand(pUnit, row.Hash, false, true) then return false; end
	Remember(T("AUTO_PEOPLE") .. ": " .. Name(pUnit));
	UnitManager.RequestCommand(pUnit, row.Hash);
	return true;
end

function Auto.People(me, pPlayer)
	local people = Game.GetGreatPeople();
	for _, entry in ipairs(people:GetTimeline() or {}) do
		local row = entry.Individual ~= nil and GameInfo.GreatPersonIndividuals[entry.Individual] or nil;
		if row ~= nil and people:CanRecruitPerson(me, entry.Individual) and IsNew("Recruit " .. entry.Individual) then
			Remember(T("AUTO_PEOPLE") .. ": " .. Locale.Lookup(row.Name));
			UI.RequestPlayerOperation(me, PlayerOperations.RECRUIT_GREAT_PERSON, { [PlayerOperations.PARAM_GREAT_PERSON_INDIVIDUAL_TYPE] = entry.Individual });
		end
	end
	for _, pUnit in pPlayer:GetUnits():Members() do
		local pPerson = pUnit:GetGreatPerson();
		local kClass = pPerson ~= nil and pPerson:IsGreatPerson() and GameInfo.GreatPersonClasses[pPerson:GetClass()] or nil;
		if kClass ~= nil and not KEPT[kClass.GreatPersonClassType] then
			local places = ToPlaces(pPerson:GetActivationHighlightPlots());
			local pHere = Map.GetPlot(pUnit:GetX(), pUnit:GetY());
			if #places == 0 and pHere ~= nil then places = ToPlaces({ pHere:GetIndex() }); end
			Lead(pUnit, places, TURNS, Use);
		end
	end
end
end -- People

-- ===========================================================================
-- Beliefs: pantheon, religion and dedications, when the game asks for them
-- ===========================================================================
do -- Beliefs
local PANTHEON = {		-- worth for each fitting tile, or a fixed number
	GOD_OF_THE_OPEN_SKY = { "IMPROVEMENT_PASTURE", 2 }, GODDESS_OF_THE_HUNT = { "IMPROVEMENT_CAMP", 2.5 }, STONE_CIRCLES = { "IMPROVEMENT_QUARRY", 3 },
	GODDESS_OF_FESTIVALS = { "IMPROVEMENT_PLANTATION", 2 }, GOD_OF_THE_SEA = { "IMPROVEMENT_FISHING_BOATS", 1.5 }, RELIGIOUS_IDOLS = { "IMPROVEMENT_MINE", 2.5 },
	SACRED_PATH = { "FEATURE_JUNGLE", 0.8 }, DESERT_FOLKLORE = { "DESERT", 0.7 }, DANCE_OF_THE_AURORA = { "TUNDRA", 0.7 },
	LADY_OF_THE_REEDS_AND_MARSHES = { "WET", 1.5 }, GODDESS_OF_FIRE = { "FIRE", 1.5 },
	DIVINE_SPARK = 6, RELIGIOUS_SETTLEMENTS = 5.5, EARTH_GODDESS = 5, FERTILITY_RITES = 4, GOD_OF_CRAFTSMEN = 4, CITY_PATRON_GODDESS = 4,
	MONUMENT_TO_THE_GODS = 3.5, RIVER_GODDESS = 3, GOD_OF_THE_FORGE = 3,
};
local WET = { FEATURE_MARSH = true, FEATURE_OASIS = true, FEATURE_FLOODPLAINS = true, FEATURE_FLOODPLAINS_GRASSLAND = true, FEATURE_FLOODPLAINS_PLAINS = true };
local FIRE = { FEATURE_GEOTHERMAL_FISSURE = true, FEATURE_VOLCANIC_SOIL = true };
-- Best first. One of each class is allowed, so the classes are mixed in the order they matter.
local RELIGION = {
	"WORK_ETHIC", "CHORAL_MUSIC", "CROSS_CULTURAL_DIALOGUE", "TITHE", "WORLD_CHURCH", "JESUIT_EDUCATION", "FEED_THE_WORLD", "STEWARDSHIP", "LAY_MINISTRY",
	"RELIGIOUS_COMMUNITY", "PILGRIMAGE", "RELIQUARIES", "ZEN_MEDITATION", "DIVINE_INSPIRATION", "MEETING_HOUSE", "CATHEDRAL", "GURDWARA", "WAT", "SYNAGOGUE", "PAGODA",
	"MOSQUE", "STUPA", "DAR_E_MEHR", "HOLY_ORDER", "ITINERANT_PREACHERS", "SCRIPTURE", "MISSIONARY_ZEAL", "MONASTIC_ISOLATION",
};
local DEDICATIONS = { "INFRASTRUCTURE", "SCIENTIFIC", "INDUSTRIAL", "CULTURAL", "ECONOMIC", "EXPLORATION", "RELIGIOUS", "TOURISM", "AERONAUTICAL", "AUTOMATON", "MILITARY", "ESPIONAGE" };
local PROPHET_TURNS = 30;

local function Rank(list)
	local ranks = {};
	for i, key in ipairs(list) do ranks[key] = i; end
	return ranks;
end
local m_religionRank, m_dedicationRank = Rank(RELIGION), Rank(DEDICATIONS);

-- What the land of the cities is made of. Strategic resources are left out, as some are not known yet.
local function ReadLand(pPlayer)
	local count, uses = {}, {};
	for row in Rows("Improvement_ValidResources") do uses[row.ResourceType] = uses[row.ResourceType] or row.ImprovementType; end
	local function Add(key) if key ~= nil then count[key] = (count[key] or 0) + 1; end end
	for _, pCity in pPlayer:GetCities():Members() do
		for _, index in ipairs(Map.GetCityPlots():GetPurchasedPlots(pCity) or {}) do
			local pPlot = Map.GetPlotByIndex(index);
			local kResource, kFeature, kTerrain = GameInfo.Resources[pPlot:GetResourceType()], GameInfo.Features[pPlot:GetFeatureType()], GameInfo.Terrains[pPlot:GetTerrainType()];
			if kResource ~= nil and kResource.ResourceClassType ~= "RESOURCECLASS_STRATEGIC" then Add(uses[kResource.ResourceType]); end
			if kFeature ~= nil then
				Add(kFeature.FeatureType);
				if WET[kFeature.FeatureType] then Add("WET"); end
				if FIRE[kFeature.FeatureType] then Add("FIRE"); end
			end
			if kTerrain ~= nil then
				if string.find(kTerrain.TerrainType, "DESERT", 1, true) then Add("DESERT"); end
				if string.find(kTerrain.TerrainType, "TUNDRA", 1, true) then Add("TUNDRA"); end
			end
		end
	end
	return count;
end

local function IsFree(row, ours)
	local world = Game.GetReligion();
	return not world:IsInSomePantheon(row.Index) and not world:IsInSomeReligion(row.Index)
		and (ours == nil or not world:IsTooManyForReligion(row.Index, ours));
end

local function RequestBelief(me, operation, row)
	Remember(T("AUTO_BELIEFS") .. ": " .. Locale.Lookup(row.Name));
	UI.RequestPlayerOperation(me, operation, {
		[PlayerOperations.PARAM_BELIEF_TYPE] = row.Hash,
		[PlayerOperations.PARAM_INSERT_MODE] = PlayerOperations.VALUE_EXCLUSIVE,
	});
end

local function ChoosePantheon(me, pPlayer)
	local land, best, most = ReadLand(pPlayer), nil, nil;
	for row in GameInfo.Beliefs() do
		if row.BeliefClassType == "BELIEF_CLASS_PANTHEON" and IsFree(row) then
			local def = PANTHEON[(string.gsub(row.BeliefType, "^BELIEF_", ""))] or 2;
			local worth = type(def) == "table" and (land[def[1]] or 0) * def[2] or def;
			if most == nil or worth > most then best, most = row, worth; end
		end
	end
	if best ~= nil and IsNew("Pantheon") then
		Ask.First("Pantheon", T("ASK_BELIEF", Locale.Lookup(best.Name)), function() RequestBelief(me, PlayerOperations.FOUND_PANTHEON, best); end);
	end
end

-- The religion the leader favors, or the first free one with a name of its own
local function ChooseReligion(me)
	local world, favored, leader = Game.GetReligion(), nil, PlayerConfigurations[me]:GetLeaderTypeName();
	for row in Rows("FavoredReligions") do
		if row.LeaderType == leader then favored = row.ReligionType; end
	end
	local best = nil;
	for row in GameInfo.Religions() do
		if not row.Pantheon and not row.RequiresCustomName and not world:HasBeenFounded(row.Index) and (best == nil or row.ReligionType == favored) then best = row; end
	end
	return best;
end

local function CountBeliefs(me)
	for _, religion in ipairs(Game.GetReligion():GetReligions() or {}) do
		if religion.Founder == me then return #religion.Beliefs; end
	end
	return 0;
end

local function AddBeliefs(me, religion)
	local ours, count = religion:GetReligionTypeCreated(), CountBeliefs(me);
	local missing = religion:GetNumBeliefsEarned() - count;
	if religion:GetPantheon() < 0 or missing <= 0 then return; end
	local rows, classes, chosen = {}, {}, {};
	for row in GameInfo.Beliefs() do
		if row.BeliefClassType ~= "BELIEF_CLASS_PANTHEON" and IsFree(row, ours) then table.insert(rows, row); end
	end
	local function GetRank(row) return m_religionRank[(string.gsub(row.BeliefType, "^BELIEF_", ""))] or 99; end
	table.sort(rows, function(a, b)
		if GetRank(a) ~= GetRank(b) then return GetRank(a) < GetRank(b); end
		return a.Index < b.Index;
	end);
	for _, row in ipairs(rows) do
		-- The first choice of a new religion always includes one for the followers
		local isAllowed = count > 0 or #chosen > 0 or row.BeliefClassType == "BELIEF_CLASS_FOLLOWER";
		if #chosen < missing and isAllowed and not classes[row.BeliefClassType] then
			classes[row.BeliefClassType] = true;
			table.insert(chosen, row);
		end
	end
	if #chosen == 0 then return; end
	local kReligion = nil;
	if ours < 0 then
		kReligion = ChooseReligion(me);
		if kReligion == nil then return; end		-- only ones that need a name are left, so the player decides
	end
	if not IsNew("Beliefs " .. count) then return; end
	local names = {};
	if kReligion ~= nil then table.insert(names, Locale.Lookup(kReligion.Name)); end
	for _, row in ipairs(chosen) do table.insert(names, Locale.Lookup(row.Name)); end
	Ask.First("Beliefs", T("ASK_BELIEF", table.concat(names, ", ")), function()
		if kReligion ~= nil then
			Remember(T("AUTO_BELIEFS") .. ": " .. Locale.Lookup(kReligion.Name));
			UI.RequestPlayerOperation(me, PlayerOperations.FOUND_RELIGION, {
				[PlayerOperations.PARAM_INSERT_MODE] = PlayerOperations.VALUE_EXCLUSIVE,
				[PlayerOperations.PARAM_RELIGION_TYPE] = kReligion.Hash,
			});
		end
		for _, row in ipairs(chosen) do RequestBelief(me, PlayerOperations.ADD_BELIEF, row); end
	end);
end

local function LeadProphets(me, pPlayer)
	for _, pUnit in pPlayer:GetUnits():Members() do
		if GameInfo.Units[pUnit:GetUnitType()].FoundReligion then
			local plots = {};
			for _, pCity in pPlayer:GetCities():Members() do
				for _, pDistrict in pCity:GetDistricts():Members() do
					if GetBase(GameInfo.Districts[pDistrict:GetType()]) == "DISTRICT_HOLY_SITE" and pDistrict:IsComplete() then
						table.insert(plots, Map.GetPlot(pDistrict:GetX(), pDistrict:GetY()):GetIndex());
					end
				end
			end
			Lead(pUnit, ToPlaces(plots), PROPHET_TURNS, function(pProphet) return Act(pProphet, "UNITOPERATION_FOUND_RELIGION"); end);
		end
	end
end

local function Dedicate(me)
	local isDue = false;
	for _, kind in ipairs(NotificationManager.GetAllEndTurnBlocking(me) or {}) do
		if kind == EndTurnBlockingTypes.ENDTURN_BLOCKING_COMMEMORATION_AVAILABLE then isDue = true; end
	end
	if not isDue or not IsNew("Dedication") then return; end
	local rows = {};
	for _, index in ipairs(Game.GetEras():GetPlayerCommemorateChoices(me) or {}) do table.insert(rows, GameInfo.CommemorationTypes[index]); end
	local function GetRank(row) return m_dedicationRank[(string.gsub(row.CommemorationType, "^COMMEMORATION_", ""))] or 99; end
	table.sort(rows, function(a, b)
		if GetRank(a) ~= GetRank(b) then return GetRank(a) < GetRank(b); end
		return a.Index < b.Index;
	end);
	local count, names = math.min(Game.GetEras():GetPlayerNumAllowedCommemorations(me), #rows), {};
	for i = 1, count do table.insert(names, Locale.Lookup(rows[i].CategoryDescription)); end
	if count == 0 then return; end
	Ask.First("Dedication", T("ASK_BELIEF", table.concat(names, ", ")), function()
		for i = 1, count do
			Remember(T("AUTO_BELIEFS") .. ": " .. names[i]);
			UI.RequestPlayerOperation(me, PlayerOperations.COMMEMORATE, { [PlayerOperations.PARAM_COMMEMORATION_TYPE] = rows[i].Index });
		end
	end);
end

function Auto.Beliefs(me, pPlayer)
	local religion = pPlayer:GetReligion();
	if religion:GetPantheon() < 0 and religion:CanCreatePantheon() then ChoosePantheon(me, pPlayer); end
	AddBeliefs(me, religion);
	if religion:GetReligionTypeCreated() < 0 then LeadProphets(me, pPlayer); end
	if GameInfo.CommemorationTypes ~= nil then Dedicate(me); end
end
end -- Beliefs

-- ===========================================================================
-- Missionaries, Apostles and Inquisitors: own cities first, then city-states, then civilizations that are neither
-- friends nor were promised to be left alone
-- ===========================================================================
local Missions = {};		-- Mine("Converted")[religion] = the turn in which a unit of it found nothing to convert
do -- Missionaries
local TURNS, PATHS_TO_TRY, REACH, OWN, STATE, CIVILIZATION = 30, 60, 40, 10, 5, 3;
local LEARN = { PROMOTION_PROSELYTIZER = 1, PROMOTION_TRANSLATOR = 2 };

local function RateOwner(me, pPlayer, pOther)
	local id = pOther:GetID();
	if id == me then return OWN; end
	if not pPlayer:GetDiplomacy():HasMet(id) then return nil; end
	if not pOther:IsMajor() then return STATE; end
	local stance = GetStance(me, id);
	if stance == "ALLIED" or stance == "DECLARED_FRIEND" or HasPromised(me, id, "DONT_CONVERT_MY_CITIES") then return nil; end
	return CIVILIZATION;
end

-- Is a new Missionary from this city of any use?
function Missions.HasWork(me, pPlayer, pFrom, faith)
	if Mine("Converted")[faith] == Game.GetCurrentGameTurn() then return false; end
	for _, pOther in ipairs(PlayerManager.GetAlive()) do
		if not pOther:IsBarbarian() and RateOwner(me, pPlayer, pOther) ~= nil then
			for _, pCity in pOther:GetCities():Members() do
				local x, y = pCity:GetX(), pCity:GetY();
				if PlayersVisibility[me]:IsRevealed(x, y) and pCity:GetReligion():GetMajorityReligion() ~= faith
					and Map.GetPlotDistance(pFrom:GetX(), pFrom:GetY(), x, y) <= REACH then return true; end
			end
		end
	end
	return false;
end

function Auto.Missionaries(me, pPlayer)
	for _, pUnit in pPlayer:GetUnits():Members() do
		local row = GameInfo.Units[pUnit:GetUnitType()];
		local isInquisitor = row.RequiresInquisition == true or row.RequiresInquisition == 1;		-- the others can remove religions too, but badly
		local faith = pUnit:GetReligionType();
		if ((row.SpreadCharges or 0) > 0 or isInquisitor) and faith > 0 and pUnit:GetMovesRemaining() > 0 and not Learn(pUnit, LEARN) then
			local places = {};
			for _, pOther in ipairs(PlayerManager.GetAlive()) do
				local worth = not pOther:IsBarbarian() and (pOther:GetID() == me or not isInquisitor) and RateOwner(me, pPlayer, pOther) or nil;
				for _, pCity in pOther:GetCities():Members() do
					local x, y = pCity:GetX(), pCity:GetY();
					local key = "Convert " .. pOther:GetID() .. " " .. pCity:GetID();
					if worth ~= nil and PlayersVisibility[me]:IsRevealed(x, y) and pCity:GetReligion():GetMajorityReligion() ~= faith and (Asked()[key] or pUnit:GetID()) == pUnit:GetID() then
						for direction = 0, DirectionTypes.NUM_DIRECTION_TYPES - 1 do
							local pPlot = Map.GetAdjacentPlot(x, y, direction);
							if pPlot ~= nil and not pPlot:IsWater() and not pPlot:IsImpassable() then
								table.insert(places, { Index = pPlot:GetIndex(), Worth = worth, Key = key });
							end
						end
					end
				end
			end
			local where = nil;
			local isLed, isIdle = Lead(pUnit, places, TURNS, function(pMissionary)
				if not Act(pMissionary, isInquisitor and "UNITOPERATION_REMOVE_HERESY" or "UNITOPERATION_SPREAD_RELIGION") then return false; end
				local pCity = Cities.GetPlotPurchaseCity(Map.GetPlot(pMissionary:GetX(), pMissionary:GetY()));
				Remember(T("AUTO_MISSIONARIES") .. ": " .. Name(pMissionary) .. (pCity ~= nil and ", " .. Name(pCity) or ""));
				return true;
			end, PATHS_TO_TRY);
			if isIdle then		-- sleeps until there is work, so that it does not ask the player. It is led from there all the same.
				if not isInquisitor then Mine("Converted")[faith] = Game.GetCurrentGameTurn(); end
				if UnitManager.GetActivityType(pUnit) ~= ActivityTypes.ACTIVITY_SLEEP then
					if UI.GetHeadSelectedUnit() == pUnit then UI.DeselectAllUnits(); end
					print("Spread religion: nothing to do for " .. Name(pUnit) .. ", sleeps: " .. tostring(Act(pUnit, "UNITOPERATION_SLEEP")) .. ", places: " .. #places);
				end
			elseif isLed then
				for _, place in ipairs(places) do		-- one unit per city and turn
					if where == nil and Asked()["Place " .. place.Index] == pUnit:GetID() then where = place.Key; end
				end
				if where ~= nil then Asked()[where] = pUnit:GetID(); end
			end
		end
	end
end
end -- Missionaries

-- ===========================================================================
-- Rock Bands play where the game marks a stage abroad, Naturalists found parks where the land is most beautiful
-- ===========================================================================
do -- Tourism
local TURNS = 20;
local LEARN = { PROMOTION_POP = 1, PROMOTION_ALBUM_COVER_ART = 2, PROMOTION_ARENA_ROCK = 3, PROMOTION_GLAM_ROCK = 4 };

local function Perform(operationType)
	return function(pUnit)
		if not Act(pUnit, operationType) then return false; end
		Remember(T("AUTO_TOURISM") .. ": " .. Name(pUnit));
		return true;
	end;
end

function Auto.Tourism(me, pPlayer)
	for _, pUnit in pPlayer:GetUnits():Members() do
		local row = GameInfo.Units[pUnit:GetUnitType()];
		if row.UnitType == "UNIT_ROCK_BAND" and pUnit:GetMovesRemaining() > 0 and not Learn(pUnit, LEARN) then
			local places = ToPlaces(pUnit:GetRockBand():GetActivationHighlightPlots(), function(pPlot)
				local owner = pPlot:GetOwner();
				if owner < 0 or owner == me or not Players[owner]:IsMajor() or pPlayer:GetDiplomacy():IsAtWarWith(owner) then return nil; end
				return pPlot:GetWonderType() ~= -1 and 2 or 1;
			end);
			Lead(pUnit, places, TURNS, Perform("UNITOPERATION_TOURISM_BOMB"));
		elseif (row.ParkCharges or 0) > 0 and pUnit:GetMovesRemaining() > 0 then
			local places = ToPlaces(Game.GetNationalParks():GetPossibleParkTiles(me), function(pPlot) return 5 + math.max(pPlot:GetAppeal(), 0); end);
			Lead(pUnit, places, TURNS, Perform("UNITOPERATION_DESIGNATE_PARK"));
		end
	end
end
end -- Tourism

-- ===========================================================================
-- Spies: every third one guards a district at home, the others steal boosts, gold and great works. Missions that mostly
-- hurt others stay with the player, and so do allies, friends and anyone promised to be left alone.
-- ===========================================================================
do -- Spies
local MISSIONS = {
	UNITOPERATION_SPY_STEAL_TECH_BOOST = 10, UNITOPERATION_SPY_GREAT_WORK_HEIST = 8, UNITOPERATION_SPY_SIPHON_FUNDS = 5,
	UNITOPERATION_SPY_GAIN_SOURCES = 1.5, UNITOPERATION_SPY_LISTENING_POST = 1,
};
local IS_SAFE = { UNITOPERATION_SPY_GAIN_SOURCES = true, UNITOPERATION_SPY_LISTENING_POST = true };
local GUARDED = { DISTRICT_SPACEPORT = 5, DISTRICT_CAMPUS = 4, DISTRICT_COMMERCIAL_HUB = 3, DISTRICT_THEATER = 3, DISTRICT_INDUSTRIAL_ZONE = 2 };
local LEARN = {
	PROMOTION_SPY_LINGUIST = 1, PROMOTION_SPY_TECHNOLOGIST = 2, PROMOTION_SPY_DISGUISE = 3, PROMOTION_SPY_ACE_DRIVER = 4, PROMOTION_SPY_CAT_BURGLAR = 5, PROMOTION_SPY_CON_ARTIST = 6,
};
local LOWEST_CHANCE, LOSS = 0.55, 6;

local function GetTargets(me, pPlayer)
	local cities = {};
	for _, pOther in ipairs(PlayerManager.GetAliveMajors()) do
		local id = pOther:GetID();
		if id ~= me and pPlayer:GetDiplomacy():HasMet(id) then
			local stance = GetStance(me, id);
			if stance ~= "ALLIED" and stance ~= "DECLARED_FRIEND" and not HasPromised(me, id, "DONT_SPY_ON_ME") then
				for _, pCity in pOther:GetCities():Members() do
					if PlayersVisibility[me]:IsRevealed(pCity:GetX(), pCity:GetY()) then table.insert(cities, pCity); end
				end
			end
		end
	end
	return cities;
end

local function GetMissions(pSpy, pCity)
	local pCityPlot = Map.GetPlot(pCity:GetX(), pCity:GetY());
	local best = nil;
	for operationType, worth in pairs(MISSIONS) do
		local row = GameInfo.UnitOperations[operationType];
		local canStart, results = false, nil;
		if row ~= nil then canStart, results = UnitManager.CanStartOperation(pSpy, row.Hash, pCityPlot, false, true); end
		if canStart then
			local chance, danger = 1, 0;
			if not IS_SAFE[operationType] then
				local plots = results ~= nil and results[UnitOperationResults.PLOTS] or {};
				local odds = UnitManager.GetResultProbability(row.Index, pSpy, plots[1] ~= nil and Map.GetPlotByIndex(plots[1]) or pCityPlot) or {};
				chance = (odds.ESPIONAGE_SUCCESS_UNDETECTED or 0) + (odds.ESPIONAGE_SUCCESS_MUST_ESCAPE or 0);
				for key, share in pairs(odds) do
					if string.find(key, "KILLED", 1, true) or string.find(key, "CAPTURED", 1, true) then danger = danger + share; end
				end
			end
			local score = worth * chance - LOSS * danger;
			if chance >= LOWEST_CHANCE and score > 0 and (best == nil or score > best.Score or (score == best.Score and row.Index < best.Row.Index)) then
				best = { City = pCity, Row = row, Score = score };
			end
		end
	end
	return best;
end

local function Guard(pSpy, pCity)
	local row = GameInfo.UnitOperations.UNITOPERATION_SPY_COUNTERSPY;
	local canStart, results = UnitManager.CanStartOperation(pSpy, row.Hash, Map.GetPlot(pCity:GetX(), pCity:GetY()), false, true);
	local best, most = nil, 0;
	for _, index in ipairs(canStart and results ~= nil and results[UnitOperationResults.PLOTS] or {}) do
		local kDistrict = GameInfo.Districts[Map.GetPlotByIndex(index):GetDistrictType()];
		local worth = kDistrict ~= nil and GUARDED[GetBase(kDistrict)] or 1;
		if worth > most and not Asked()["Guard " .. index] then best, most = index, worth; end
	end
	if best == nil then return false; end
	Asked()["Guard " .. best] = true;
	Remember(T("AUTO_SPIES") .. ": " .. Name(pSpy) .. ", " .. Locale.Lookup(row.Description) .. ", " .. Name(pCity));
	local pPlot = Map.GetPlotByIndex(best);
	UnitManager.RequestOperation(pSpy, UnitOperationTypes.SPY_COUNTERSPY, At(pPlot:GetX(), pPlot:GetY()));
	return true;
end

function Auto.Spies(me, pPlayer)
	local idle, count, guards, busy = {}, 0, 0, {};
	local counterspy = GameInfo.UnitOperations.UNITOPERATION_SPY_COUNTERSPY;
	for _, pUnit in pPlayer:GetUnits():Members() do
		if GameInfo.Units[pUnit:GetUnitType()].Spy then
			count = count + 1;
			local operation = pUnit:GetSpyOperation();
			local pCity = Cities.GetCityInPlot(pUnit:GetX(), pUnit:GetY());
			if operation == -1 then
				table.insert(idle, pUnit);
			elseif counterspy ~= nil and operation == counterspy.Index then
				guards = guards + 1;
			elseif pCity ~= nil then
				busy[pCity:GetOwner() .. " " .. pCity:GetID()] = true;
			end
		end
	end
	local targets = nil;
	for _, pSpy in ipairs(idle) do
		local pHere = Cities.GetCityInPlot(pSpy:GetX(), pSpy:GetY());
		if pHere ~= nil and pSpy:GetMovesRemaining() > 0 and not Learn(pSpy, LEARN) and IsNew("Spy " .. pSpy:GetID() .. " " .. pHere:GetOwner() .. " " .. pHere:GetID()) then
			if pHere:GetOwner() == me and guards < math.floor(count / 3) and Guard(pSpy, pHere) then
				guards = guards + 1;
			else
				targets = targets or GetTargets(me, pPlayer);
				local best = nil;
				for _, pCity in ipairs(targets) do
					local isHere = pCity:GetOwner() == pHere:GetOwner() and pCity:GetID() == pHere:GetID();
					if not busy[pCity:GetOwner() .. " " .. pCity:GetID()] and (isHere or UnitManager.CanStartOperation(pSpy, UnitOperationTypes.SPY_TRAVEL_NEW_CITY,
						Map.GetPlot(pCity:GetX(), pCity:GetY()), At(pCity:GetX(), pCity:GetY()))) then
						local mission = GetMissions(pSpy, pCity);
						if mission ~= nil then
							if isHere then mission.Score = mission.Score * 1.5; end		-- travelling takes turns too
							if best == nil or mission.Score > best.Score then best, mission.IsHere = mission, isHere; end
						end
					end
				end
				if best ~= nil then
					busy[best.City:GetOwner() .. " " .. best.City:GetID()] = true;
					Remember(T("AUTO_SPIES") .. ": " .. Name(pSpy) .. ", " .. (best.IsHere and Locale.Lookup(best.Row.Description) .. ", " or "") .. Name(best.City));
					if best.IsHere then
						UnitManager.RequestOperation(pSpy, best.Row.Hash);
					else
						UnitManager.RequestOperation(pSpy, UnitOperationTypes.SPY_TRAVEL_NEW_CITY, At(best.City:GetX(), best.City:GetY()));
					end
				end
			end
		end
	end
end
end -- Spies

-- ===========================================================================
-- Districts: for cities with nothing to do, where the neighboring tiles help most. Once placed they cannot be moved, so
-- the ones whose place depends on a plan (government, space, canals, dams, encampments) stay with the player.
-- ===========================================================================
do -- Districts
local WORTH = {
	DISTRICT_CAMPUS = 6, DISTRICT_THEATER = 5, DISTRICT_COMMERCIAL_HUB = 5, DISTRICT_HARBOR = 5, DISTRICT_INDUSTRIAL_ZONE = 4, DISTRICT_HOLY_SITE = 3,
	DISTRICT_ENTERTAINMENT_COMPLEX = 0, DISTRICT_WATER_ENTERTAINMENT_COMPLEX = 0, DISTRICT_AQUEDUCT = 0, DISTRICT_NEIGHBORHOOD = 0,
};
local IS_FUN = { DISTRICT_ENTERTAINMENT_COMPLEX = true, DISTRICT_WATER_ENTERTAINMENT_COMPLEX = true };
local IS_HOME = { DISTRICT_AQUEDUCT = true, DISTRICT_NEIGHBORHOOD = true };
local IS_MARKET = { DISTRICT_COMMERCIAL_HUB = true, DISTRICT_HARBOR = true };
local NEEDED, TURNS, FOR_GOAL, UNIQUE = 7, 25, 4, 2;

local function RateDistrict(pCity, base)
	local growth = pCity:GetGrowth();
	if IS_FUN[base] then return growth:GetAmenities() < growth:GetAmenitiesNeeded() and NEEDED or 0; end
	if IS_HOME[base] then return growth:GetHousing() - pCity:GetPopulation() < 1 and NEEDED or 0; end
	local worth = WORTH[base] or 0;
	if IS_MARKET[base] then		-- only the first of the two brings a trade route
		for _, pDistrict in pCity:GetDistricts():Members() do
			if IS_MARKET[GetBase(GameInfo.Districts[pDistrict:GetType()])] then worth = worth - 3; end
		end
	end
	return worth > 0 and Goal.IsFor(base) and worth + FOR_GOAL or worth;
end

local function FindTile(me, pCity, row)
	local results = CityManager.GetOperationTargets(pCity, CityOperationTypes.BUILD, { [CityOperationTypes.PARAM_DISTRICT_TYPE] = row.Hash });
	local best, most = nil, nil;
	for _, index in ipairs(results ~= nil and results[CityOperationResults.PLOTS] or {}) do
		local pPlot = Map.GetPlotByIndex(index);
		if pPlot:GetResourceType() == -1 and not Asked()["Tile " .. index] then
			local score = pPlot:GetImprovementType() ~= -1 and -1 or 0;
			for yield in GameInfo.Yields() do
				score = score + 2 * (pPlot:GetAdjacencyYield(me, pCity:GetID(), row.Index, yield.Index) or 0) * (yield.YieldType == "YIELD_GOLD" and 0.5 or 1) * Goal.Weigh(yield.YieldType)
					- 0.5 * pPlot:GetYield(yield.Index);
			end
			if most == nil or score > most then best, most = pPlot, score; end
		end
	end
	return best, most;
end

function Auto.Districts(me, pPlayer)
	for _, pCity in pPlayer:GetCities():Members() do
		local queue, best = pCity:GetBuildQueue(), nil;
		if queue:GetSize() == 0 and not Asked()["Busy city " .. pCity:GetID()] and not IsLeftOut(pCity) and not Ask.IsRefused("District " .. pCity:GetID()) then
			for row in GameInfo.Districts() do
				local worth = WORTH[GetBase(row)] ~= nil and CanBuild(queue, row.Hash) and RateDistrict(pCity, GetBase(row)) or 0;
				if worth > 0 and GetBase(row) ~= row.DistrictType then worth = worth + UNIQUE; end		-- the civilization is good at it
				local turns = worth > 0 and queue:GetTurnsLeft(row.Hash) or -1;
				if turns >= 0 and turns <= TURNS then
					local pPlot, score = FindTile(me, pCity, row);
					if pPlot ~= nil and (best == nil or worth + score > best.Score) then best = { Row = row, Plot = pPlot, Score = worth + score }; end
				end
			end
		end
		if best ~= nil then
			Asked()["Busy city " .. pCity:GetID()] = true;
			Asked()["Tile " .. best.Plot:GetIndex()] = true;
			Ask.Build("District", pCity, best.Row, function()
				CityManager.RequestOperation(pCity, CityOperationTypes.BUILD, {
					[CityOperationTypes.PARAM_DISTRICT_TYPE] = best.Row.Hash,
					[CityOperationTypes.PARAM_X] = best.Plot:GetX(),
					[CityOperationTypes.PARAM_Y] = best.Plot:GetY(),
					[CityOperationTypes.PARAM_INSERT_MODE] = CityOperationTypes.VALUE_APPEND,
				});
			end);
		end
	end
end
end -- Districts

-- ===========================================================================
-- Great works: moved together where a museum doubles what they bring once they match. One move at a time, as the game
-- needs a moment for each. A set is only started when all of its works are there.
-- ===========================================================================
do -- Works
local IS_ART = { GREATWORKOBJECT_SCULPTURE = true, GREATWORKOBJECT_LANDSCAPE = true, GREATWORKOBJECT_PORTRAIT = true, GREATWORKOBJECT_RELIGIOUS = true };
local ARTIFACT, TRIES = "GREATWORKOBJECT_ARTIFACT", 2;
local m_fits = nil;

local function Fits(work, slot)
	if m_fits == nil then
		m_fits = {};
		for row in Rows("GreatWork_ValidSubTypes") do m_fits[row.GreatWorkSlotType .. " " .. row.GreatWorkObjectType] = true; end
	end
	return m_fits[slot.Kind .. " " .. work.Object] == true;
end

local function ReadWork(pBuildings, index)
	local row = GameInfo.GreatWorks[pBuildings:GetGreatWorkTypeFromIndex(index)];
	return { Index = index, Name = row.Name, Object = row.GreatWorkObjectType, Era = row.EraType or "", Person = pBuildings:GetCreatorNameFromIndex(index),
		Civ = Game.GetGreatWorkPlayer(index), Since = pBuildings:GetTurnFromIndex(index) or 0 };
end

local function ReadBuildings(pPlayer)
	local rules, places = {}, {};
	for row in Rows("Building_GreatWorks") do
		if rules[row.BuildingType] == nil or row.ThemingBonusDescription ~= nil then rules[row.BuildingType] = row; end
	end
	for _, pCity in pPlayer:GetCities():Members() do
		local pBuildings = pCity:GetBuildings();
		for row in GameInfo.Buildings() do
			if rules[row.BuildingType] ~= nil and pBuildings:HasBuilding(row.Index) then
				local place = { City = pCity, Row = row, Rule = rules[row.BuildingType], Slots = {}, IsFull = true, IsThemed = pBuildings:IsBuildingThemedCorrectly(row.Index) == true };
				for i = 0, (pBuildings:GetNumGreatWorkSlots(row.Index) or 0) - 1 do
					local index = pBuildings:GetGreatWorkInSlot(row.Index, i);
					local slot = { Place = place, Index = i, Kind = GameInfo.GreatWorkSlotTypes[pBuildings:GetGreatWorkSlotType(row.Index, i)].GreatWorkSlotType };
					if index ~= -1 then slot.Work = ReadWork(pBuildings, index); else place.IsFull = false; end
					table.insert(place.Slots, slot);
				end
				table.insert(places, place);
			end
		end
	end
	return places;
end

-- The game's own rules: artifacts leave only a full museum, and new art stays for a while
local function CanLeave(slot)
	if slot.Work.Object == ARTIFACT then return slot.Place.IsFull; end
	return not IS_ART[slot.Work.Object] or Game.GetCurrentGameTurn() >= slot.Work.Since + (GlobalParameters.GREATWORK_ART_LOCK_TIME or 10);
end

local function CanSwap(from, to)
	if not Fits(from.Work, to) or not CanLeave(from) then return false; end
	if to.Work == nil then return from.Work.Object ~= ARTIFACT; end
	return Fits(to.Work, from) and CanLeave(to);
end

-- The works that would match in this place, those already there first. nil when there are not enough.
local function FindSet(place, places)
	local groups = {};
	for _, other in ipairs(places) do
		for _, slot in ipairs(other.Slots) do
			if slot.Work ~= nil and Fits(slot.Work, place.Slots[1]) and (other == place or (not other.IsThemed and CanLeave(slot))) then
				local key = (place.Rule.ThemingSameObjectType and slot.Work.Object or "") .. " " .. (place.Rule.ThemingSameEras and slot.Work.Era or "");
				groups[key] = groups[key] or {};
				table.insert(groups[key], slot);
			end
		end
	end
	local best = nil;
	for _, slots in pairs(groups) do
		table.sort(slots, function(a, b)
			if (a.Place == place) ~= (b.Place == place) then return a.Place == place; end
			return a.Work.Index < b.Work.Index;
		end);
		local set, used, missing = {}, {}, 0;
		for _, slot in ipairs(slots) do
			local person = place.Rule.ThemingUniquePerson and "Person " .. tostring(slot.Work.Person) or "";
			local civ = place.Rule.ThemingUniqueCivs and "Civ " .. tostring(slot.Work.Civ) or "";
			if #set < #place.Slots and not used[person] and not used[civ] then
				if person ~= "" then used[person] = true; end
				if civ ~= "" then used[civ] = true; end
				table.insert(set, slot);
				if slot.Place ~= place then missing = missing + 1; end
			end
		end
		if #set == #place.Slots and missing > 0 and (best == nil or missing < best.Missing) then best = { Place = place, Set = set, Missing = missing }; end
	end
	return best;
end

local function FindMove(plan)
	local stays = {};
	for _, slot in ipairs(plan.Set) do if slot.Place == plan.Place then stays[slot.Index] = true; end end
	for _, from in ipairs(plan.Set) do
		if from.Place ~= plan.Place then
			for _, to in ipairs(plan.Place.Slots) do
				local key = from.Work.Index .. " " .. plan.Place.City:GetID() .. " " .. plan.Place.Row.Index .. " " .. to.Index;
				if not stays[to.Index] and CanSwap(from, to) and (Mine("Swaps")[key] or 0) < TRIES then return from, to, key; end
			end
		end
	end
end

function Auto.GreatWorks(me, pPlayer)
	local places, plans = ReadBuildings(pPlayer), {};
	for i, place in ipairs(places) do
		local rule = place.Rule;
		if #place.Slots > 1 and not place.IsThemed and (rule.ThemingUniquePerson or rule.ThemingSameObjectType or rule.ThemingUniqueCivs or rule.ThemingSameEras) then
			local plan = FindSet(place, places);
			if plan ~= nil then plan.Order = i; table.insert(plans, plan); end
		end
	end
	table.sort(plans, function(a, b)
		if a.Missing ~= b.Missing then return a.Missing < b.Missing; end
		return a.Order < b.Order;
	end);
	for _, plan in ipairs(plans) do
		local from, to, key = FindMove(plan);
		if from ~= nil then
			if not IsNew("Work " .. key) then return; end		-- on its way
			Mine("Swaps")[key] = (Mine("Swaps")[key] or 0) + 1;
			Remember(T("AUTO_GREATWORKS") .. ": " .. Locale.Lookup(from.Work.Name) .. ", " .. Name(to.Place.City));
			UI.RequestPlayerOperation(me, PlayerOperations.MOVE_GREAT_WORK, {
				[PlayerOperations.PARAM_PLAYER_ONE] = me,
				[PlayerOperations.PARAM_CITY_SRC] = from.Place.City:GetID(), [PlayerOperations.PARAM_CITY_DEST] = to.Place.City:GetID(),
				[PlayerOperations.PARAM_BUILDING_SRC] = from.Place.Row.Index, [PlayerOperations.PARAM_BUILDING_DEST] = to.Place.Row.Index,
				[PlayerOperations.PARAM_GREAT_WORK_INDEX] = from.Work.Index, [PlayerOperations.PARAM_SLOT] = to.Index,
			});
			return;
		end
	end
end
end -- Works

-- ===========================================================================
-- Purchases, once at the start of a turn. Some gold is never touched, more in later eras and when gold is being lost.
-- Faith buys religious buildings, and Missionaries when "Spread religion" is there to lead them.
-- ===========================================================================
do -- Buy
local KEPT, KEPT_PER_ERA, LOSS_TURNS, MOST = 200, 100, 20, 5;
local LAND = { RESOURCECLASS_LUXURY = 30, RESOURCECLASS_STRATEGIC = 24, RESOURCECLASS_BONUS = 8 };
local MISSIONARIES = 2;

-- Is it on offer at all, and can it be bought now? The second answer alone says yes to things not researched yet.
local function CanBuy(pCity, params)
	return CityManager.CanStartCommand(pCity, CityCommandTypes.PURCHASE, true, params, false) == true
		and CityManager.CanStartCommand(pCity, CityCommandTypes.PURCHASE, false, params, true) == true;
end

local function Params(param, row, yieldName)
	local params = { [CityCommandTypes[param]] = row.Hash, [CityCommandTypes.PARAM_YIELD_TYPE] = GameInfo.Yields[yieldName].Index };
	if param == "PARAM_UNIT_TYPE" then params[CityCommandTypes.PARAM_MILITARY_FORMATION_TYPE] = MilitaryFormationTypes.STANDARD_MILITARY_FORMATION; end
	return params;
end

local function GetPrice(pCity, param, row, yieldName)
	local gold, yield = pCity:GetGold(), GameInfo.Yields[yieldName].Index;
	if param == "PARAM_UNIT_TYPE" then return gold:GetPurchaseCost(yield, row.Hash, MilitaryFormationTypes.STANDARD_MILITARY_FORMATION); end
	return gold:GetPurchaseCost(yield, row.Hash);
end

-- Everything one city could buy, as { City, Name, Params, Price, Score }
local function AddOffers(offers, pPlayer, pCity, yieldName, left)
	local function Add(param, row, worth)
		local price = GetPrice(pCity, param, row, yieldName) or 0;
		if price <= 0 or price > left then return; end
		local params = Params(param, row, yieldName);
		if CanBuy(pCity, params) then table.insert(offers, { City = pCity, Name = row.Name, Params = params, Price = price, Score = worth / price, Type = row.UnitType }); end
	end
	local isFaith, pBuildings, queue = yieldName == "YIELD_FAITH", pCity:GetBuildings(), pCity:GetBuildQueue();
	local now = queue:GetCurrentProductionTypeHash();
	for row in GameInfo.Buildings() do
		if IsPlain(row) and row.PurchaseYield == yieldName and (isFaith or not row.MustPurchase) and not pBuildings:HasBuilding(row.Index)
			and row.Hash ~= now and not m_asked["City " .. pCity:GetID() .. " " .. row.Hash] then
			Add("PARAM_BUILDING_TYPE", row, RateBuilding(row));
		end
	end
	if not isFaith then
		local trader = GameInfo.Units.UNIT_TRADER;
		if trader ~= nil and not m_asked.Trader and NeedsTrader(pPlayer) then Add("PARAM_UNIT_TYPE", trader, 60); end
	end
end

local function AddLand(offers, pPlayer, pCity, left)
	local key = CityCommandTypes.PARAM_PLOT_PURCHASE;
	local results = CityManager.GetCommandTargets(pCity, CityCommandTypes.PURCHASE, { [key] = UI.GetInterfaceModeParameter(key) });
	for _, index in pairs(results ~= nil and results[CityCommandResults.PLOTS] or {}) do
		local pPlot = Map.GetPlotByIndex(index);
		local kResource = GameInfo.Resources[pPlot:GetResourceType()];
		local worth = kResource ~= nil and pPlayer:GetResources():IsResourceVisible(kResource.Hash) and LAND[kResource.ResourceClassType] or nil;
		local price = worth ~= nil and pCity:GetGold():GetPlotPurchaseCost(index) or 0;
		if price > 0 and price <= left then
			local params = { [key] = UI.GetInterfaceModeParameter(key), [CityCommandTypes.PARAM_X] = pPlot:GetX(), [CityCommandTypes.PARAM_Y] = pPlot:GetY() };
			if CanBuy(pCity, params) then table.insert(offers, { City = pCity, Name = kResource.Name, Params = params, Price = price, Score = worth / price }); end
		end
	end
end

local function AddMissionary(me, offers, pPlayer, pCity, left)
	local row, faith = GameInfo.Units.UNIT_MISSIONARY, pPlayer:GetReligion():GetReligionTypeCreated();
	if row == nil or faith < 0 or not IsOn("Missionaries") or pCity:GetReligion():GetMajorityReligion() ~= faith
		or not Missions.HasWork(me, pPlayer, pCity, faith) then return; end
	local count = 0;
	for _, pUnit in pPlayer:GetUnits():Members() do if (GameInfo.Units[pUnit:GetUnitType()].SpreadCharges or 0) > 0 then count = count + 1; end end
	local price = GetPrice(pCity, "PARAM_UNIT_TYPE", row, "YIELD_FAITH") or 0;
	local params = Params("PARAM_UNIT_TYPE", row, "YIELD_FAITH");
	if count < MISSIONARIES and price > 0 and price <= left and CanBuy(pCity, params) then
		table.insert(offers, { City = pCity, Name = row.Name, Params = params, Price = price, Score = 15 / price, Type = "UNIT_MISSIONARY" });
	end
end

function Auto.Buy(me, pPlayer)
	if m_loan ~= nil then m_isDirty.Buy = true; return; end		-- the gold is not all his own
	IsNew("");		-- a new turn forgets the old orders
	if m_asked.Bought then return; end
	LoadBuildings();
	local treasury = pPlayer:GetTreasury();
	local income = treasury:GetGoldYield() - treasury:GetTotalMaintenance();
	local left = {
		YIELD_GOLD = treasury:GetGoldBalance() - KEPT - KEPT_PER_ERA * math.max(pPlayer:GetEra(), 0) - LOSS_TURNS * math.max(-income, 0),
		YIELD_FAITH = pPlayer:GetReligion():GetFaithBalance(),
	};
	for _, yieldName in ipairs({ "YIELD_GOLD", "YIELD_FAITH" }) do
		local offers = {};
		if left[yieldName] > 0 then
			for _, pCity in pPlayer:GetCities():Members() do
				if not IsLeftOut(pCity) then
					AddOffers(offers, pPlayer, pCity, yieldName, left[yieldName]);
					if yieldName == "YIELD_GOLD" then AddLand(offers, pPlayer, pCity, left[yieldName]); else AddMissionary(me, offers, pPlayer, pCity, left[yieldName]); end
				end
			end
		end
		table.sort(offers, function(a, b) return a.Score > b.Score; end);
		local count, isUsed = 0, {};		-- one thing for each city and one of each unit
		for _, offer in ipairs(offers) do
			local city = "City " .. offer.City:GetID();
			if count < MOST and offer.Price <= left[yieldName] and not isUsed[city] and not isUsed[offer.Type or ""] then
				count, isUsed[city], m_asked.Bought = count + 1, true, true;
				if offer.Type ~= nil then isUsed[offer.Type] = true; end
				if offer.Type == "UNIT_TRADER" then m_asked.Trader = true; end
				left[yieldName] = left[yieldName] - offer.Price;
				Remember(T("AUTO_BUY") .. ": " .. Name(offer.City) .. ", " .. Locale.Lookup(offer.Name));
				CityManager.RequestCommand(offer.City, CityCommandTypes.PURCHASE, offer.Params);
			end
		end
	end
end
end -- Buy

-- ===========================================================================
-- Deals: spare luxuries for gold or for one that is missing, and missing ones for gold. The other leader is asked the way
-- the trade screen does it, which stays closed meanwhile (CheatStudio_DiplomacyActionView.lua). One talk at a time.
-- ===========================================================================
local Deals = { Queue = {}, Talk = nil };
do -- Deals
local REST, MOST, TIMEOUT, LINGER = 10, 4, 5, 0.5;		-- turns until the same is asked again, talks per turn, and seconds
local LEAST, HIGHEST, SWAP_LOSS, KEPT = 60, 240, 60, 200;	-- in gold, for the whole time a deal lasts
local LATER = 0.8;						-- gold per turn is worth a little less than gold now
local LONGEST_FRAME = 0.1;				-- a picture that takes longer, as after loading, does not count as waiting
local AFTERWARDS = 3;						-- seconds in which answers may still come in a talk just closed

local function IsTalking(me)
	for _, pOther in ipairs(PlayerManager.GetAliveMajors()) do
		if pOther:GetID() ~= me and DiplomacyManager.FindOpenSessionID(me, pOther:GetID()) ~= nil then return true; end
	end
	return false;
end

local function IsLeaderShown()
	local view = ContextPtr:LookUpControl("/InGame/DiplomacyActionView");
	return view ~= nil and not view:IsHidden();
end

-- Luxuries that "from" can give away and "to" has none of
local function GetSpare(from, to, deal)
	local spare = {};
	for _, entry in ipairs(DealManager.GetPossibleDealItems(from, to, DealItemTypes.RESOURCES, deal) or {}) do
		local row = GameInfo.Resources[entry.ForType];
		if row ~= nil and row.ResourceClassType == "RESOURCECLASS_LUXURY" and entry.IsValid ~= false and (entry.MaxAmount or 0) > 0
			and Players[from]:GetResources():GetResourceAmount(row.Index) > 1 and Players[to]:GetResources():GetResourceAmount(row.Index) == 0 then
			table.insert(spare, row);
		end
	end
	return spare;
end

function Auto.Deals(me, pPlayer)
	if ExposedMembers.CheatStudio_QuietTalks ~= true or Deals.Talk ~= nil or IsLeaderShown() or not IsNew("Deals") or IsTalking(me) then return; end
	local turn, taken = Game.GetCurrentGameTurn(), {};
	Deals.Queue = {};
	local function PickFrom(list, id)
		for _, row in ipairs(list) do
			local key = id .. " " .. row.Index;
			if not taken[row.Index] and (Mine("Offers")[key] == nil or turn - Mine("Offers")[key] >= REST) then
				taken[row.Index], Mine("Offers")[key] = true, turn;
				return row;
			end
		end
	end
	for _, pOther in ipairs(PlayerManager.GetAliveMajors()) do
		local id = pOther:GetID();
		if id ~= me and #Deals.Queue < MOST and not pOther:IsHuman() and pPlayer:GetDiplomacy():HasMet(id) and not pPlayer:GetDiplomacy():IsAtWarWith(id)
			and GetStance(me, id) ~= "DENOUNCED" and not DealManager.HasPendingDeal(me, id) then
			local deal = DealManager.GetWorkingDeal(DealDirection.OUTGOING, me, id);
			local give, want = PickFrom(GetSpare(me, id, deal), id), PickFrom(GetSpare(id, me, deal), id);
			if give ~= nil or want ~= nil then table.insert(Deals.Queue, { Me = me, With = id, Give = give, Want = want }); end
		end
	end
	Deals.Next();
end

-- Shared with the leader screen, which must not show these talks. A session can come long after it was asked for.
local kTalks = { Sessions = {}, Late = {} };		-- session -> true or the time it was closed; leader -> when we gave up waiting
ExposedMembers.CheatStudio_Talks = kTalks;

function Deals.Next()
	if #Deals.Queue == 0 then return; end
	local talk = table.remove(Deals.Queue, 1);
	if IsTalking(talk.Me) then Deals.Queue = {}; return; end		-- the player talks to somebody
	talk.Step, talk.Wait = "Open", 0;
	Deals.Talk = talk;
	ExposedMembers.CheatStudio.DealingWith = talk.With;
	kTalks.Late[talk.With] = nil;
	SetTick("Deals", Deals.Update);
	local ran, message = pcall(DiplomacyManager.RequestSession, talk.Me, talk.With, "MAKE_DEAL");
	if not ran then
		print("ERROR in Deals: " .. tostring(message));
		Deals.Close();
	end
end

local function IsOurs(me, session)
	local info = DiplomacyManager.GetSessionInfo(session);
	return info == nil or info.FromPlayer == nil or info.FromPlayer == me;
end

-- The trade screen stays held back a moment longer, as the last answers come late
function Deals.Close()
	local talk = Deals.Talk;
	if talk == nil or talk.Step == "Closed" then return; end
	talk.Step, talk.Wait = "Closed", 0;
	ExposedMembers.CheatStudio.DealingWith = nil;		-- from here on only this one talk is hidden
	pcall(function()
		DealManager.ClearWorkingDeal(DealDirection.OUTGOING, talk.Me, talk.With);
		local session = talk.Session or DiplomacyManager.FindOpenSessionID(talk.Me, talk.With);
		if session ~= nil and IsOurs(talk.Me, session) then
			kTalks.Sessions[session] = os.clock();
			DiplomacyManager.CloseSession(session);
		else
			kTalks.Late[talk.With] = os.clock();		-- the leader screen closes it when it comes
		end
	end);
end

function Deals.Finish()
	Deals.Talk = nil;
	ExposedMembers.CheatStudio.DealingWith = nil;
	SetTick("Deals", nil);
end

function Deals.Update(seconds)
	local talk = Deals.Talk;
	if talk == nil then Deals.Finish(); return; end
	talk.Wait = talk.Wait + math.min(seconds, LONGEST_FRAME);
	if talk.Step == "Closed" then
		if talk.Wait >= LINGER then
			Deals.Finish();
			Deals.Next();
		end
	elseif talk.Wait >= TIMEOUT then
		print("Deals: no answer from player " .. talk.With .. " in step " .. talk.Step);
		Deals.Close();
	end
end

function Deals.Stop()		-- at the end of the turn nothing may stay open
	Deals.Queue = {};
	if Deals.Talk == nil then return; end
	Deals.Close();
	Deals.Finish();
end

local function SendDeal(talk, action, step)
	talk.Step, talk.Wait = step, 0;
	DealManager.SendWorkingDeal(action, talk.Me, talk.With);
end

local function PutInDeal(deal, from, row)
	if row == nil then return true; end
	local item = deal:AddItemOfType(DealItemTypes.RESOURCES, from);
	if item == nil then return false; end
	item:SetValueType(row.Index);
	item:SetAmount(1);
	item:SetDuration(30);
	return item:IsValid();
end

-- What their answer is worth in gold. nil when it is not about the goods that were asked for, or wants something else too.
local function Judge(talk)
	local deal = DealManager.GetWorkingDeal(DealDirection.INCOMING, talk.Me, talk.With);
	if deal == nil then return nil; end
	local value, now, perTurn, given, gotten = 0, 0, 0, 0, 0;
	for item in deal:Items() do
		local isMine, kind, amount = item:GetFromPlayerID() == talk.Me, item:GetType(), item:GetAmount() or 0;
		if kind == DealItemTypes.GOLD then
			local duration = item:GetDuration() or 0;
			value = value + (isMine and -1 or 1) * (duration > 0 and amount * duration * LATER or amount);
			if isMine and duration > 0 then perTurn = perTurn + amount; elseif isMine then now = now + amount; end
		elseif kind == DealItemTypes.RESOURCES and isMine and talk.Give ~= nil and item:GetValueType() == talk.Give.Index then
			given = given + amount;
		elseif kind == DealItemTypes.RESOURCES and not isMine and talk.Want ~= nil and item:GetValueType() == talk.Want.Index then
			gotten = gotten + amount;
		elseif isMine then
			return nil;
		end
	end
	if given ~= (talk.Give ~= nil and 1 or 0) or gotten ~= (talk.Want ~= nil and 1 or 0) then return nil; end
	local treasury = Players[talk.Me]:GetTreasury();
	local income = treasury:GetGoldYield() - treasury:GetTotalMaintenance();
	if (now > 0 and treasury:GetGoldBalance() - now < KEPT) or (perTurn > 0 and perTurn > income / 3) then return nil; end
	return value;
end

local function IsGood(talk, value)
	if value == nil then return false; end
	if talk.Want == nil then return value >= LEAST; end
	return value >= (talk.Give ~= nil and -SWAP_LOSS or -HIGHEST);
end

local function OnAnswer(talk, values)
	local to, action = values.RespondingToDealAction, values.DealAction;
	if talk.Step == "Open" and (to == nil or to == 0) then
		talk.Session = values.SessionID;
		kTalks.Sessions[talk.Session] = true;
		DealManager.ClearWorkingDeal(DealDirection.OUTGOING, talk.Me, talk.With);
		local deal = DealManager.GetWorkingDeal(DealDirection.OUTGOING, talk.Me, talk.With);
		if PutInDeal(deal, talk.Me, talk.Give) and PutInDeal(deal, talk.With, talk.Want) then SendDeal(talk, DealProposalAction.INSPECT, "Inspect"); else Deals.Close(); end
	elseif talk.Step == "Inspect" and to == DealProposalAction.INSPECT then
		SendDeal(talk, DealProposalAction.EQUALIZE, "Equalize");		-- what would make it fair?
	elseif talk.Step == "Equalize" and to == DealProposalAction.EQUALIZE then
		if (action == DealProposalAction.ADJUSTED or action == DealProposalAction.ACCEPTED) and IsGood(talk, Judge(talk)) then
			DealManager.CopyIncomingToOutgoingWorkingDeal(talk.Me, talk.With);
			SendDeal(talk, DealProposalAction.ACCEPTED, "Accept");
		else
			Deals.Close();
		end
	elseif talk.Step == "Accept" then
		local answer = DiplomacyManager.GetKeyName(values.StatementSubType);
		if answer == "HUMAN_ACCEPT_DEAL" or answer == "AI_ACCEPT_DEAL" then
			local names = {};
			for _, row in ipairs({ talk.Give or false, talk.Want or false }) do if row then table.insert(names, Locale.Lookup(row.Name)); end end
			Remember(T("AUTO_DEALS") .. ": " .. Locale.Lookup(PlayerConfigurations[talk.With]:GetCivilizationShortDescription()) .. ", " .. table.concat(names, ", "));
			Deals.Close();
		elseif answer == "HUMAN_REFUSE_DEAL" or answer == "AI_REFUSE_DEAL" then
			Deals.Close();
		end
	end
end

function Deals.OnStatement(from, to, values)
	local talk = Deals.Talk;
	local me = Game.GetLocalPlayer();
	local closed = kTalks.Sessions[values.SessionID];
	if type(closed) == "number" and (os.clock() - closed < AFTERWARDS or not DiplomacyManager.IsSessionIDOpen(values.SessionID)) then return; end		-- a last answer in a talk that is over
	if kTalks.Late[from == me and to or from] ~= nil and IsOurs(me, values.SessionID) then return; end
	if talk == nil or talk.Step == "Closed" or (from ~= talk.Me and to ~= talk.Me) then return; end
	if (from == talk.Me and to or from) == talk.With and DiplomacyManager.GetKeyName(values.StatementType) == "MAKE_DEAL" and IsOurs(talk.Me, values.SessionID) then
		if from == talk.Me then return; end
		local ran, message = pcall(OnAnswer, talk, values);
		if not ran then
			print("ERROR in Deals: " .. tostring(message));
			Deals.Close();
		end
	else		-- somebody wants to talk to the player
		Deals.Queue = {};
		Deals.Close();
	end
end

function Deals.OnClosed(session)
	if kTalks.Sessions[session] == true then kTalks.Sessions[session] = os.clock(); end
	if Deals.Talk ~= nil and Deals.Talk.Session == session and Deals.Talk.Step ~= "Closed" then Deals.Talk.Step, Deals.Talk.Wait = "Closed", 0; end
end

-- The player opens the leader screen: nothing of ours may come up there
function Deals.StepBack()
	Deals.Queue = {};
	Deals.Close();
end
end -- Deals

-- ===========================================================================
-- Fewer windows: the switch the game's tutorial uses for finished and boosted techs and civics
-- ===========================================================================
local function ApplyQuiet()
	local isQuiet = IsOn("Quiet");
	if isQuiet then
		LuaEvents.TutorialUIRoot_DisableTechAndCivicPopups();
	elseif m_isQuiet then
		LuaEvents.TutorialUIRoot_EnableTechAndCivicPopups();
	end
	m_isQuiet = isQuiet;
end

-- ===========================================================================
-- Skip movies: most windows are held back in CheatStudio_Movies.lua. The timeline of historic moments cannot be reached
-- that way, so it is closed again when it opened by itself. Who opened it is known only one frame later.
-- ===========================================================================
local Timeline = { IsOpen = false, IsAsked = false };
function Timeline.Update()
	if Timeline.IsAsked or not Timeline.IsOpen then
		Timeline.IsOpen, Timeline.IsAsked = false, false;
		SetTick("Timeline", nil);
	else
		LuaEvents.HistoricMoments_Close();		-- does nothing until the window is really there
	end
end
function Timeline.OnOpened()
	if not IsOn("Movies") then return; end
	Timeline.IsOpen = true;
	SetTick("Timeline", Timeline.Update);
end
function Timeline.OnClosed() Timeline.IsOpen = false; end
function Timeline.OnAsked()
	Timeline.IsAsked = true;
	SetTick("Timeline", Timeline.Update);
end
function Timeline.OnNotification(playerID, notificationID, isByUser) if isByUser then Timeline.OnAsked(); end end

-- ===========================================================================
-- When to look
-- ===========================================================================
local ORDER = {
	"Research", "Policies", "Governors", "Envoys", "Beliefs", "Promote", "Upgrade", "Trade", "People", "Missionaries", "Tourism", "Spies",
	"Districts", "Wonders", "Production", "GreatWorks", "Buy", "Deals",
};
local TRAVELLERS = { "Trade", "People", "Beliefs", "Missionaries", "Tourism" };

local function LookAgain(keys) for _, key in ipairs(keys) do m_isDirty[key] = true; end end
local function LookAtAll() LookAgain(ORDER); end

local function IsAutoEmpireOn()
	local ran, isOn = pcall(function() return Modding.IsModActive(AUTO_EMPIRE); end);
	return ran and isOn == true;
end

-- Auto Empire does all of these itself. Comes after every batch of changes in the game. Usually there is nothing to do.
local EndTurn = {};
-- Hotseat: goes on once the next player has clicked the screen in between away
local function WaitForSeat()
	SetTick("Seat", function()
		if CheatStudio_IsHandingOver() then return; end
		SetTick("Seat", nil);
		LookNow();
	end);
end

local function OnChangesDone()
	if not m_isReady then return; end
	local me = Game.GetLocalPlayer();
	local kShared = ExposedMembers.CheatStudio;
	if me == nil or me < 0 or kShared == nil or kShared.SwitchSeq == nil or not CheatStudio_IsAllowed() then return; end
	if AutoplayManager ~= nil and AutoplayManager.IsActive() then return; end
	local pPlayer = Players[me];
	if not pPlayer:IsTurnActive() then return; end
	if Ticks.Seat ~= nil then return; end
	if CheatStudio_IsHandingOver() then WaitForSeat(); return; end
	TakeSeat(me);

	if m_switches ~= kShared.SwitchSeq then
		m_switches = kShared.SwitchSeq;
		Goal.Read(me);
		local on = {};
		for _, key in ipairs(ORDER) do if IsOn(key) then table.insert(on, key); end end
		print("Switches on: " .. table.concat(on, ", ") .. ". Goal: " .. Goal.Now .. (IsAutoEmpireOn() and ". Left to Auto Empire" or ""));
		m_left = nil;		-- what a building is worth depends on the goal
		if not IsOn("Ask") then Ask.Clear(); end
		ApplyQuiet();
		LookAtAll();
		if Ticks.EndTurn == nil and Mine("EndTurn").LeftAt ~= Game.GetCurrentGameTurn() then EndTurn.Start(); end
	end
	if #m_spent > 0 then
		local spent = m_spent;
		m_spent = {};
		for _, unitID in ipairs(spent) do Send("AutoMoves", { owner = me, unitID = unitID }); end
	end
	for _, key in ipairs(ORDER) do
		if m_isDirty[key] then
			m_isDirty[key] = nil;
			-- An open loan is always settled, also when the switch was turned off meanwhile
			if (key == "Upgrade" and m_loan ~= nil) or (IsOn(key) and not IsAutoEmpireOn()) then
				local ran, message = pcall(Auto[key], me, pPlayer);
				if not ran then print("ERROR in " .. key .. ": " .. tostring(message)); end
			end
		end
	end
end

LookNow = OnChangesDone;

-- ===========================================================================
-- "Auto End Turn" of the game only looks when the last thing that needs the player is done. With our choices there is
-- often nothing to begin with, and the turn would stay open. So look again, and end it once all has been calm for a while.
-- ===========================================================================
do -- EndTurn
local CALM, TRIES = 3, 3;		-- seconds, and requests per turn
-- Panels that are not in the game's list of popups
local PANELS = {
	"CityStates", "EspionageOverview", "WorldRankings", "TradeOverview", "ReportsList", "ProductionPanel", "ResearchChooser", "CivicsChooser",
	"TradeRouteChooser", "TradeOriginChooser", "EspionageChooser", "PantheonChooser", "ModalLensPanel", "TechTree", "CivicsTree", "Civilopedia",
	"DiplomacyActionView", "DiplomacyDealView", "TopOptionsMenu",
};

-- The name of what the player has open, if anything
local function GetOpenWindow()
	local isOurs = ExposedMembers.CheatStudio_IsWindowOpen;
	if isOurs == nil or isOurs() then return "Cheat Studio"; end
	local popup = UIManager:GetPopupStack()[1];
	if popup ~= nil then return tostring(popup.ID); end
	for _, name in ipairs(PANELS) do
		local panel = ContextPtr:LookUpControl("/InGame/" .. name);
		if panel ~= nil and not panel:IsHidden() then return name; end
	end
	return nil;
end

local function HasCityToShoot(me)
	if not UserConfiguration.IsCityRangeAttackTurnBlocking() then return false; end
	local pNotification = NotificationManager.FindType(NotificationTypes.CITY_RANGE_ATTACK, me);
	return pNotification ~= nil and not pNotification:IsDismissed();
end

local function IsAnyOn()
	if IsAutoEmpireOn() then return false; end
	for _, key in ipairs(ORDER) do if IsOn(key) then return true; end end
	return false;
end

-- Asked by CheatStudio_ActionPanel.lua: is the turn ended here, and not by the game's own check?
ExposedMembers.CheatStudio_EndsTurn = function()
	if not m_isReady or not CheatStudio_IsAllowed() or (AutoplayManager ~= nil and AutoplayManager.IsActive()) then return false; end
	return Mine("EndTurn").LeftAt ~= Game.GetCurrentGameTurn() and IsAnyOn();
end

-- The player may be about to use the unit, also one that was fortified or asleep
local function IsUnitInHand()
	local pUnit = UI.GetHeadSelectedUnit();
	return pUnit ~= nil and pUnit:GetMovementMovesRemaining() > 0 and UnitManager.GetActivityType(pUnit) ~= ActivityTypes.ACTIVITY_OPERATION;
end

-- Nothing for the player to do, and nothing of ours on its way
local function IsCalm(me)
	local pPlayer = Players[me];
	if not m_isReady or not pPlayer:IsTurnActive() or not UserConfiguration.IsAutoEndTurn() or not IsAnyOn() then return false; end
	if not CheatStudio_IsAllowed() or (AutoplayManager ~= nil and AutoplayManager.IsActive()) then return false; end
	if #Ask.List > 0 or Deals.Talk ~= nil or next(m_isDirty) ~= nil then return false; end
	for key in pairs(Ticks) do if key ~= "EndTurn" then return false; end end
	if NotificationManager.GetFirstEndTurnBlocking(me) ~= EndTurnBlockingTypes.NO_ENDTURN_BLOCKING or HasCityToShoot(me) then return false; end
	if pPlayer:GetUnits():GetFirstReadyUnit() ~= nil or UI.GetHeadSelectedCity() ~= nil then return false; end
	if UI.GetInterfaceMode() ~= InterfaceModeTypes.SELECTION then return false; end
	local congress = Game.GetWorldCongress ~= nil and Game.GetWorldCongress() or nil;
	if congress ~= nil and congress:IsInSession() then return false; end
	local window = IsUnitInHand() and "the selected unit" or GetOpenWindow();
	if window ~= nil and EndTurn.Window ~= window then print("End turn: waits for " .. window); end
	EndTurn.Window = window;
	return window == nil;
end

function EndTurn.Update(seconds)
	local me = Game.GetLocalPlayer();
	if me < 0 or UI.HasSentTurnComplete() then return; end
	local ran, isCalm = pcall(IsCalm, me);
	if not ran then		-- better a click too many than a turn that ends too early
		print("ERROR in EndTurn: " .. tostring(isCalm));
		EndTurn.Leave();
		return;
	end
	EndTurn.Calm = isCalm and EndTurn.Calm + seconds or 0;
	if EndTurn.Calm < CALM then return; end
	EndTurn.Calm = 0;
	-- The game may ask for a pause, once. Its own check goes on without asking CanEndTurn.
	local isSkipped, canEnd = UI.SkipNextAutoEndTurn(), UI.CanEndTurn();
	if (isSkipped or not canEnd) and not EndTurn.HasPaused then
		EndTurn.HasPaused = true;
		print("End turn: one more moment. Skipped: " .. tostring(isSkipped) .. ", can end: " .. tostring(canEnd));
		return;
	end
	EndTurn.Tries = EndTurn.Tries + 1;
	if EndTurn.Tries > TRIES then
		print("End turn: left to the player. Skipped: " .. tostring(isSkipped) .. ", can end: " .. tostring(canEnd));
		EndTurn.Leave();
		return;
	end
	print("End turn: nothing left to do");
	UI.RequestAction(ActionTypes.ACTION_ENDTURN);
end

function EndTurn.Start()
	EndTurn.Calm, EndTurn.Tries, EndTurn.Window, EndTurn.HasPaused = 0, 0, nil, false;
	if m_isReady and UserConfiguration.IsAutoEndTurn() then SetTick("EndTurn", EndTurn.Update); end
end
function EndTurn.Stop() SetTick("EndTurn", nil); end

-- For the rest of this turn the game's own check decides
function EndTurn.Leave()
	EndTurn.Stop();
	Mine("EndTurn").LeftAt = Game.GetCurrentGameTurn();
end
end -- EndTurn

local function OnTurnBegin()
	if Game.GetLocalPlayer() < 0 then return; end
	TakeSeat(Game.GetLocalPlayer());
	EndTurn.Start();
	m_own = {};
	LookAtAll();
	if GameConfiguration.IsHotseat() then WaitForSeat(); end
	if ExposedMembers.CheatStudio ~= nil and ExposedMembers.CheatStudio.IsSwitchedOn ~= nil then ApplyQuiet(); end
end

local function OnTurnEnd()
	EndTurn.Stop();
	Ask.Clear();
	Deals.Stop();
	SetTick("Production", nil);
	SetTick("Policies", nil);
	if m_loan == nil then return; end
	Send("AutoGold", { target = m_seat or Game.GetLocalPlayer(), amount = -m_loan });
	m_loan = nil;
end

-- The congress window waits for the click on its welcome, which is not shown when we vote. One moment later, as the
-- window has to hear of the congress first.
local function OnCongress(playerID)
	if playerID ~= Game.GetLocalPlayer() or not IsOn("Congress") or IsAutoEmpireOn() or not CheatStudio_IsAllowed() then return; end
	if AutoplayManager ~= nil and AutoplayManager.IsActive() then return; end
	SetTick("Congress", function()
		if CheatStudio_IsHandingOver() then return; end
		SetTick("Congress", nil);
		LuaEvents.WorldCongressIntro_ShowWorldCongress();
	end);
end

-- A save made during a session goes on with it
local function OnLoaded()
	m_isReady = true;
	Mine("EndTurn").LeftAt = Game.GetCurrentGameTurn();
	LookAtAll();
	if GameConfiguration.IsHotseat() then WaitForSeat(); end
	OnChangesDone();
	local stage = Game.GetCurrentTurnSegment();
	if stage == DB.MakeHash("TURNSEG_WORLDCONGRESS_1") or stage == DB.MakeHash("TURNSEG_WORLDCONGRESS_2") then OnCongress(Game.GetLocalPlayer()); end
end

local function ForMe(keys)
	return function(playerID) if playerID == Game.GetLocalPlayer() then LookAgain(keys); end end;
end

local EVENTS = {
	{ "GameCoreEventPublishComplete", OnChangesDone },
	{ "LocalPlayerTurnBegin", OnTurnBegin },
	{ "LocalPlayerTurnEnd", OnTurnEnd },
	{ "ResearchCompleted", ForMe({ "Research", "Districts", "Wonders", "Production" }) },
	{ "CivicCompleted", ForMe({ "Research", "Policies", "Governors", "Districts", "Wonders", "Production" }) },
	{ "InfluenceChanged", function() LookAgain({ "Envoys" }); end },
	{ "InfluenceGiven", function() LookAgain({ "Envoys" }); end },
	{ "CityProductionCompleted", ForMe({ "Districts", "Wonders", "Production" }) },
	{ "CityAddedToMap", ForMe({ "Production", "Research" }) },
	{ "EndTurnBlockingChanged", function() LookAgain({ "Policies", "Governors", "Beliefs" }); end },
	{ "GovernorPointsChanged", ForMe({ "Governors" }) },
	{ "GovernorAppointed", ForMe({ "Governors" }) },
	{ "GovernmentChanged", ForMe({ "Policies" }) },
	{ "GreatPeoplePointsChanged", ForMe({ "People" }) },
	{ "UnitAddedToMap", ForMe(TRAVELLERS) },
	{ "UnitMoveComplete", ForMe(TRAVELLERS) },
	{ "UnitTeleported", ForMe(TRAVELLERS) },
	{ "UnitPromoted", ForMe({ "Missionaries", "Tourism", "Spies" }) },
	{ "SpyMissionCompleted", ForMe({ "Spies" }) },
	{ "TreasuryChanged", ForMe({ "Buy" }) },		-- "Refill gold" comes after the turn has begun
	{ "GreatWorkCreated", ForMe({ "GreatWorks" }) },
	{ "GreatWorkMoved", function() LookAgain({ "GreatWorks" }); end },
	{ "DiplomacyStatement", Deals.OnStatement },
	{ "DiplomacySessionClosed", Deals.OnClosed },
	{ "WorldCongressStage1", OnCongress },
	{ "WorldCongressStage2", OnCongress },
	{ "LoadScreenClose", OnLoaded },
	{ "NotificationActivated", Timeline.OnNotification },
	{ "UnitUpgraded", OnUnitChanged },
	{ "UnitPromoted", OnUnitChanged },
};
local LUA_EVENTS = {
	{ "DiplomacyActionView_HideIngameUI", Deals.StepBack },
	{ "HistoricMoments_Opened", Timeline.OnOpened },
	{ "HistoricMoments_Closed", Timeline.OnClosed },
	{ "PrideMoments_ToggleTimeline", Timeline.OnAsked },
	{ "Advisor_ToggleTimeline", Timeline.OnAsked },
	{ "EndGameMenu_OpenHistoricMoments", Timeline.OnAsked },
};
for _, entry in ipairs(EVENTS) do if Events[entry[1]] ~= nil then Events[entry[1]].Add(entry[2]); end end
for _, entry in ipairs(LUA_EVENTS) do LuaEvents[entry[1]].Add(entry[2]); end
Controls.QuestionYes:RegisterCallback(Mouse.eLClick, function() Ask.Answer(true); end);
Controls.QuestionNo:RegisterCallback(Mouse.eLClick, function() Ask.Answer(false); end);
ContextPtr:SetInitHandler(function(isReload) if isReload then m_isReady = true; end end);
ContextPtr:SetHide(false);		-- a hidden one gets no updates
ContextPtr:SetShutdown(function()
	Deals.Stop();
	ExposedMembers.CheatStudio_EndsTurn = nil;
	for _, entry in ipairs(EVENTS) do if Events[entry[1]] ~= nil then Events[entry[1]].Remove(entry[2]); end end
	for _, entry in ipairs(LUA_EVENTS) do LuaEvents[entry[1]].Remove(entry[2]); end
end);
