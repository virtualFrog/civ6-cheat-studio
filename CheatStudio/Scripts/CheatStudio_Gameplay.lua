-- Cheat Studio: gameplay side.
-- The UI sends every cheat as an EXECUTE_SCRIPT player operation, which raises
-- GameEvents.CheatStudio_Command here. Each handler returns a message on success,
-- or nil plus a reason on failure. The outcome is handed back via ExposedMembers.

local FORMATION_CORPS = MilitaryFormationTypes.CORPS_FORMATION;
local FORMATION_ARMY  = MilitaryFormationTypes.ARMY_FORMATION;

local Handlers = {};

-- ===========================================================================
-- Helpers
-- ===========================================================================
-- Texts are in Text\CheatStudio_Text_*.xml. Numbers go in as text so that they always look the same.
local function T(key, a, b, c)
	local tag = "LOC_CHEATSTUDIO_" .. key;
	if c ~= nil then return Locale.Lookup(tag, tostring(a), tostring(b), tostring(c)); end
	if b ~= nil then return Locale.Lookup(tag, tostring(a), tostring(b)); end
	if a ~= nil then return Locale.Lookup(tag, tostring(a)); end
	return Locale.Lookup(tag);
end

local function CivName(iPlayer)
	return Locale.Lookup(PlayerConfigurations[iPlayer]:GetCivilizationShortDescription());
end

local function GetUnitFromParams(params)
	local pUnit = UnitManager.GetUnit(params.owner, params.unitID);
	if pUnit == nil then return nil, T("SELECT_UNIT"); end
	return pUnit;
end

local function GetCityFromParams(params)
	local pPlayer = Players[params.owner];
	local pCity = pPlayer and pPlayer:GetCities():FindID(params.cityID) or nil;
	if pCity == nil then return nil, T("SELECT_CITY"); end
	return pCity;
end

local function UnitName(kUnitDef)
	return Locale.Lookup(kUnitDef.Name);
end

local function CanFormUp(kUnitDef)
	return kUnitDef.FormationClass == "FORMATION_CLASS_LAND_COMBAT"
		or kUnitDef.FormationClass == "FORMATION_CLASS_NAVAL";
end

-- Religious units are unusable without a religion, so find one for the owner.
local function FindReligionForPlayer(pPlayer)
	local pReligion = pPlayer:GetReligion();
	local eReligion = pReligion:GetReligionTypeCreated();
	if eReligion == nil or eReligion <= 0 then
		eReligion = pReligion:GetReligionInMajorityOfCities();
	end
	if eReligion == nil or eReligion <= 0 then return nil; end	-- 0 is a pantheon
	return eReligion;
end

local function NeedsReligion(kUnitDef)
	return kUnitDef.SpreadCharges > 0 or kUnitDef.ReligiousHealCharges > 0
		or kUnitDef.ReligiousStrength > 0 or kUnitDef.TrackReligion == true;
end

-- Returns nil when the unit may be created on the plot, otherwise the reason.
local function GetSpawnProblem(kUnitDef, pPlot)
	local isBase = pPlot:IsCity();
	if kUnitDef.Domain == "DOMAIN_AIR" then
		if not isBase then return T("E_CITY_CENTER", UnitName(kUnitDef)); end
		return nil;
	end
	if kUnitDef.MakeTradeRoute or kUnitDef.Spy then
		if not isBase then return T("E_CITY_CENTER", UnitName(kUnitDef)); end
		return nil;
	end
	if pPlot:IsImpassable() then return T("E_IMPASSABLE"); end
	if kUnitDef.Domain == "DOMAIN_SEA" then
		if not pPlot:IsWater() and not (isBase and pPlot:IsCoastalLand()) then
			return T("E_SHIP");
		end
	elseif pPlot:IsWater() then
		return T("E_LAND_UNIT");
	end
	return nil;
end

-- Everyone on a tile. Units.GetUnitsInPlot leaves out religious units, traders and spies, which stand in layers of their own.
local function GetAllUnitsAt(pPlot)
	local found = {};
	local iX, iY = pPlot:GetX(), pPlot:GetY();
	for playerID = 0, 63 do
		local pPlayer = Players[playerID];
		if pPlayer ~= nil and pPlayer.GetUnits ~= nil and pPlayer:GetUnits() ~= nil then
			for _, pUnit in pPlayer:GetUnits():Members() do
				if pUnit:GetX() == iX and pUnit:GetY() == iY then table.insert(found, pUnit); end
			end
		end
	end
	return found;
end

local function CollectUnitIDs(pPlayer)
	local ids = {};
	for _, pUnit in pPlayer:GetUnits():Members() do
		ids[pUnit:GetID()] = true;
	end
	return ids;
end

-- The game creates a unit it cannot place too, but leaves it off the map. Those are removed again.
local function TakeNewUnit(pPlayer, before)
	local pPlaced, lost = nil, {};
	for _, pUnit in pPlayer:GetUnits():Members() do
		if not before[pUnit:GetID()] then
			if pUnit:GetX() >= 0 and pUnit:GetY() >= 0 then
				pPlaced = pUnit;
			else
				table.insert(lost, pUnit);
			end
		end
	end
	for _, pUnit in ipairs(lost) do UnitManager.Kill(pUnit, false); end
	return pPlaced;
end

-- Creates one unit and returns it. Tiles that are taken or closed to the player fall back to a neighbour.
local function CreateUnit(iPlayer, kUnitDef, iX, iY)
	local pPlayer = Players[iPlayer];
	local before = CollectUnitIDs(pPlayer);
	local kOccupants = Units.GetUnitsInPlot(Map.GetPlot(iX, iY));
	if kOccupants == nil or #kOccupants == 0 then
		UnitManager.InitUnit(iPlayer, kUnitDef.UnitType, iX, iY);
		local pUnit = TakeNewUnit(pPlayer, before);
		if pUnit ~= nil then return pUnit; end
	end
	UnitManager.InitUnitValidAdjacentHex(iPlayer, kUnitDef.UnitType, iX, iY, 1);
	return TakeNewUnit(pPlayer, before);
end
-- Gameplay scripts cannot list a city's districts, so look them up tile by tile.
-- Calls fn(pDistrict, kDistrict) for each one but the city center, until it returns true.
local function ForEachDistrict(pCity, fn)
	for _, pPlot in ipairs(Map.GetNeighborPlots(pCity:GetX(), pCity:GetY(), 3)) do
		local kDistrict = GameInfo.Districts[pPlot:GetDistrictType()];
		if kDistrict ~= nil and not kDistrict.CityCenter then
			local pDistrict = pCity:GetDistricts():GetDistrictAtLocation(pPlot:GetX(), pPlot:GetY());
			if pDistrict ~= nil and fn(pDistrict, kDistrict) then return; end
		end
	end
end

local function HealCity(pCity)
	local function Heal(pDistrict)
		pDistrict:SetDamage(DefenseTypes.DISTRICT_GARRISON, 0);
		pDistrict:SetDamage(DefenseTypes.DISTRICT_OUTER, 0);
	end
	local pCenter = pCity:GetDistricts():GetDistrictAtLocation(pCity:GetX(), pCity:GetY());
	if pCenter ~= nil then Heal(pCenter); end
	ForEachDistrict(pCity, function(pDistrict, kDistrict)
		if kDistrict.HitPoints > 0 then Heal(pDistrict); end
	end);
	-- Then whatever was pillaged
	ForEachDistrict(pCity, function(pDistrict)
		if pDistrict:IsPillaged() then pDistrict:SetPillaged(false); end
	end);
	local pBuildings = pCity:GetBuildings();
	for kBuilding in GameInfo.Buildings() do
		if pBuildings:HasBuilding(kBuilding.Index) and pBuildings:IsPillaged(kBuilding.Index) then
			pBuildings:SetPillaged(kBuilding.Index, false);
		end
	end
end

-- ===========================================================================
-- Units
-- ===========================================================================
function Handlers.SpawnUnit(params)
	local kUnitDef = GameInfo.Units[params.unitType];
	local pPlayer = Players[params.target];
	if kUnitDef == nil or pPlayer == nil then return nil, T("E_UNKNOWN"); end

	local iX, iY = params.x, params.y;
	if iX == nil then
		local pCapital = pPlayer:GetCities():GetCapitalCity();
		if pCapital == nil then return nil, T("E_NO_CAPITAL"); end
		iX, iY = pCapital:GetX(), pCapital:GetY();
	end
	local pPlot = Map.GetPlot(iX, iY);
	if pPlot == nil then return nil, T("E_BAD_TILE"); end

	local problem = GetSpawnProblem(kUnitDef, pPlot);
	if problem ~= nil then return nil, problem; end

	local eReligion = nil;
	if NeedsReligion(kUnitDef) then
		eReligion = params.religion or FindReligionForPlayer(pPlayer);
		if eReligion == nil then
			return nil, T("E_RELIGION", UnitName(kUnitDef));
		end
	end

	local created = 0;
	for i = 1, (params.count or 1) do
		local pUnit = CreateUnit(params.target, kUnitDef, iX, iY);
		if pUnit == nil then break; end
		created = created + 1;
		if CanFormUp(kUnitDef) then
			if params.formation == 1 then
				pUnit:SetMilitaryFormation(FORMATION_CORPS);
			elseif params.formation == 2 then
				pUnit:SetMilitaryFormation(FORMATION_ARMY);
			end
		end
		if eReligion ~= nil then
			pUnit:GetReligion():SetReligionType(eReligion);
		end
	end
	-- Name the other player, so a unit for the wrong one is noticed
	local owner = params.target ~= Game.GetLocalPlayer() and CivName(params.target) .. ": " or "";
	if created == 0 then return nil, owner .. T("E_NO_ROOM", UnitName(kUnitDef)); end
	return owner .. T("M_SPAWNED", created, UnitName(kUnitDef));
end

function Handlers.HealUnit(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	pUnit:SetDamage(0);
	return T("M_HEALED");
end

-- RestoreMovement alone only gives the moves back. The unit still counts as having moved: an enemy's
-- zone of control keeps holding it. RestoreMovementToFormation ends that.
local function RefreshUnit(pUnit)
	UnitManager.RestoreMovement(pUnit);
	UnitManager.RestoreMovementToFormation(pUnit);
	UnitManager.RestoreUnitAttacks(pUnit);
end

-- That is not enough: seen in the game, a used unit back at its normal moves still ignores orders to attack,
-- even a ship with 5 moves and a target one move away. With 5 moves on top of its normal ones it obeys.
local EXTRA_MOVES = 5;
local function RefreshUsedUnit(pUnit)
	RefreshUnit(pUnit);
	local missing = pUnit:GetMaxMoves() + EXTRA_MOVES - pUnit:GetMovementMovesRemaining();
	if missing > 0 and GameInfo.Units[pUnit:GetType()].Domain ~= "DOMAIN_AIR" then
		UnitManager.ChangeMovesRemaining(pUnit, missing);
	end
end

function Handlers.RestoreMoves(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	RefreshUsedUnit(pUnit);
	return T("M_MOVES");
end

function Handlers.AddMoves(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	UnitManager.ChangeMovesRemaining(pUnit, params.amount);
	return T("M_ADDED_MOVES", params.amount);
end

function Handlers.LevelUp(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	local pExperience = pUnit:GetExperience();
	local needed = pExperience:GetExperienceForNextLevel() - pExperience:GetExperiencePoints();
	if needed <= 0 then return nil, T("E_PROMOTION"); end
	pExperience:ChangeExperience(needed);
	UnitManager.ChangeMovesRemaining(pUnit, 1);	-- a unit without moves cannot take its promotion
	return T("M_PROMOTION");
end

function Handlers.SetFormation(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	if not CanFormUp(GameInfo.Units[pUnit:GetType()]) then
		return nil, T("E_FORMATION");
	end
	pUnit:SetMilitaryFormation(params.formation == 2 and FORMATION_ARMY or FORMATION_CORPS);
	return T("M_FORMATION");
end

function Handlers.DuplicateUnit(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	local kUnitDef = GameInfo.Units[pUnit:GetType()];
	for row in GameInfo.GreatPersonClasses() do
		if row.UnitType == kUnitDef.UnitType then return nil, T("E_GREAT_PERSON"); end
	end
	local eReligion = nil;
	if NeedsReligion(kUnitDef) then
		eReligion = pUnit:GetReligion():GetReligionType();
		if eReligion ~= nil and eReligion <= 0 then eReligion = nil; end
	end
	return Handlers.SpawnUnit({
		religion = eReligion,
		target = params.owner, unitType = kUnitDef.UnitType, count = 1,
		x = pUnit:GetX(), y = pUnit:GetY(), formation = params.formation });
end

function Handlers.DeleteUnit(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	UnitManager.Kill(pUnit, false);
	return T("M_UNIT_REMOVED");
end

function Handlers.HealAllUnits(params)
	local n = 0;
	for _, pUnit in Players[params.target]:GetUnits():Members() do
		if pUnit:GetDamage() > 0 then
			pUnit:SetDamage(0);
			n = n + 1;
		end
	end
	return T("M_HEALED_ALL", n);
end

function Handlers.RestoreAllMoves(params)
	local n = 0;
	for _, pUnit in Players[params.target]:GetUnits():Members() do
		local isUsed = pUnit:GetMovementMovesRemaining() < pUnit:GetMaxMoves();
		if isUsed then RefreshUsedUnit(pUnit); else RefreshUnit(pUnit); end
		n = n + 1;
	end
	return T("M_MOVES_ALL", n);
end

-- The window selects this unit again, as the game let go of it
local function SelectAgain(pUnit)
	ExposedMembers.CheatStudio.Select = { Owner = pUnit:GetOwner(), ID = pUnit:GetID() };
end

function Handlers.Teleport(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	local pPlot = Map.GetPlot(params.x, params.y);
	if pPlot == nil then return nil, T("E_BAD_TILE"); end
	local kUnitDef = GameInfo.Units[pUnit:GetType()];
	if kUnitDef.MakeTradeRoute then return nil, T("E_REFUSED", UnitName(kUnitDef)); end	-- on its way along a route
	local problem = GetSpawnProblem(kUnitDef, pPlot);
	if problem ~= nil then return nil, problem; end
	if pPlot:IsCity() and pPlot:GetOwner() ~= params.owner then return nil, T("E_TILE_OWNER"); end
	for _, pOther in ipairs(GetAllUnitsAt(pPlot)) do
		if pOther:GetOwner() ~= params.owner
			or GameInfo.Units[pOther:GetType()].FormationClass == kUnitDef.FormationClass then return nil, T("E_UNITS"); end
	end
	UnitManager.PlaceUnit(pUnit, params.x, params.y);
	if pUnit:GetX() ~= params.x or pUnit:GetY() ~= params.y then return nil, T("E_REFUSED", UnitName(kUnitDef)); end
	SelectAgain(pUnit);
	return T("M_TELEPORT");
end

function Handlers.Promote(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	local row = GameInfo.UnitPromotions[params.promotionType];
	if row == nil then return nil, T("E_UNKNOWN"); end
	local name = Locale.Lookup(row.Name);
	if GameInfo.Units[pUnit:GetType()].PromotionClass ~= row.PromotionClass then return nil, T("E_REFUSED", name); end
	local pExperience = pUnit:GetExperience();
	local canAsk = pExperience.HasPromotion ~= nil;
	if canAsk and pExperience:HasPromotion(row.Index) then return nil, T("E_HAS_PROMOTION", name); end
	pExperience:SetPromotion(row.Index);
	if canAsk and not pExperience:HasPromotion(row.Index) then return nil, T("E_REFUSED", name); end
	return T("M_PROMOTED", name);
end

function Handlers.Rename(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	pUnit:GetExperience():SetVeteranName(params.name);
	print("CheatStudio: the unit is now called " .. tostring(pUnit:GetName()));
	-- The game's panels only read the name again when something else about the unit changes
	UnitManager.ChangeMovesRemaining(pUnit, 1);
	UnitManager.ChangeMovesRemaining(pUnit, -1);
	SelectAgain(pUnit);
	return T("M_RENAMED", params.name);
end

local RELIGIOUS_CHARGES = {
	{ "SpreadCharges", "GetSpreadCharges", "ChangeSpreadCharges" },
	{ "ReligiousHealCharges", "GetReligiousHealCharges", "ChangeReligiousHealCharges" },
};
function Handlers.RefillCharges(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	local kUnitDef = GameInfo.Units[pUnit:GetType()];
	-- Scripts cannot change build charges, so a new unit takes the place of the old one
	if (kUnitDef.BuildCharges or 0) > 0 then
		local iX, iY = pUnit:GetX(), pUnit:GetY();
		UnitManager.Kill(pUnit, false);
		local pPlayer = Players[params.owner];
		local before = CollectUnitIDs(pPlayer);
		UnitManager.InitUnit(params.owner, kUnitDef.UnitType, iX, iY);
		local pNew = TakeNewUnit(pPlayer, before);
		if pNew == nil then
			UnitManager.InitUnitValidAdjacentHex(params.owner, kUnitDef.UnitType, iX, iY, 1);
			pNew = TakeNewUnit(pPlayer, before);
		end
		if pNew == nil then return nil, T("E_NO_ROOM", UnitName(kUnitDef)); end
		SelectAgain(pNew);
		return T("M_CHARGES");
	end
	local isDone = false;
	for _, def in ipairs(RELIGIOUS_CHARGES) do
		local most = kUnitDef[def[1]] or 0;
		if most > 0 then
			local left = pUnit[def[2]] ~= nil and pUnit[def[2]](pUnit) or 0;
			local pReligion = pUnit:GetReligion();
			if left < most then pReligion[def[3]](pReligion, most - left); end
			isDone = true;
		end
	end
	-- Heroes and Great People. Their full number is not known here.
	if not isDone and pUnit.GetActionCharges ~= nil and pUnit:GetActionCharges() > 0 then
		pUnit:ChangeActionCharges(1);
		isDone = true;
	end
	if not isDone then return nil, T("E_CHARGES"); end
	return T("M_CHARGES");
end

-- ===========================================================================
-- Resources
-- ===========================================================================
function Handlers.AddResource(params)
	local kResource = GameInfo.Resources[params.resourceType];
	if kResource == nil then return nil, T("E_UNKNOWN"); end
	Players[params.target]:GetResources():ChangeResourceAmount(kResource.Index, params.amount);
	return T("M_ADDED_STOCK", params.amount, Locale.Lookup(kResource.Name));
end

function Handlers.AddResourceClass(params)
	local pResources = Players[params.target]:GetResources();
	local n = 0;
	for row in GameInfo.Resources() do
		if row.ResourceClassType == params.class then
			pResources:ChangeResourceAmount(row.Index, params.amount);
			n = n + 1;
		end
	end
	return T("M_ADDED_EACH", params.amount, n);
end

function Handlers.PlaceResource(params)
	local kResource = GameInfo.Resources[params.resourceType];
	local pPlot = Map.GetPlot(params.x, params.y);
	if kResource == nil or pPlot == nil then return nil, T("E_UNKNOWN"); end
	if pPlot:IsCity() or pPlot:GetDistrictType() ~= -1 or pPlot:GetWonderType() ~= -1 then
		return nil, T("E_RESOURCE_CITY");
	end
	if pPlot:IsNaturalWonder() or pPlot:IsImpassable() then
		return nil, T("E_RESOURCE_TILE");
	end
	if pPlot:GetImprovementType() ~= -1 then
		return nil, T("E_ERASE_IMPROVEMENT");
	end
	if pPlot:IsWater() and kResource.SeaFrequency == 0 then
		return nil, T("E_NEEDS_LAND", Locale.Lookup(kResource.Name));
	end
	if not pPlot:IsWater() and kResource.SeaFrequency > 0 and kResource.Frequency == 0 then
		return nil, T("E_NEEDS_WATER", Locale.Lookup(kResource.Name));
	end
	ResourceBuilder.SetResourceType(pPlot, kResource.Index, 1);
	return T("M_PLACED", Locale.Lookup(kResource.Name));
end

-- ===========================================================================
-- Empire
-- ===========================================================================
local EMPIRE_NAMES = {
	Gold = "LOC_YIELD_GOLD_NAME", Faith = "LOC_YIELD_FAITH_NAME", Favor = "LOC_DIPLOMATIC_FAVOR_NAME",
	Envoys = "LOC_CITY_STATES_ENVOYS", Governors = "LOC_ACTION_PANEL_GOVERNOR_OPPORTUNITY", EraScore = "LOC_CATEGORY_ERA_SCORE_NAME",
	Science = "LOC_CHEATSTUDIO_LIGHT_YEARS",
};
local EmpireChange = {
	Gold      = function(pPlayer, n) pPlayer:GetTreasury():ChangeGoldBalance(n); end,
	Faith     = function(pPlayer, n) pPlayer:GetReligion():ChangeFaithBalance(n); end,
	Favor     = function(pPlayer, n) pPlayer:GetDiplomacy():ChangeFavor(n); end,
	Envoys    = function(pPlayer, n) pPlayer:GetInfluence():ChangeTokensToGive(n); end,
	Governors = function(pPlayer, n) pPlayer:GetGovernors():ChangeGovernorPoints(n); end,
	EraScore  = function(pPlayer, n) Game.GetEras():ChangePlayerEraScore(pPlayer:GetID(), n); end,
	Science   = function(pPlayer, n) pPlayer:GetStats():ChangeScienceVictoryPoints(n); end,
};

function Handlers.Empire(params)
	EmpireChange[params.kind](Players[params.target], params.amount);
	if params.amount < 0 then return T("M_TAKEN", -params.amount, Locale.Lookup(EMPIRE_NAMES[params.kind])); end
	return T("M_ADDED", params.amount, Locale.Lookup(EMPIRE_NAMES[params.kind]));
end

function Handlers.GreatPeople(params)
	local kClass = GameInfo.GreatPersonClasses[params.classType];
	if kClass == nil then return nil, T("E_UNKNOWN"); end
	Players[params.target]:GetGreatPeoplePoints():ChangePointsTotal(kClass.Index, params.amount);
	return T("M_ADDED_POINTS", params.amount, Locale.Lookup(kClass.Name));
end

function Handlers.Weapons(params)
	local row = GameInfo.WMDs[params.weaponType];
	if row == nil then return nil, T("E_UNKNOWN"); end
	local pWeapons, amount = Players[params.target]:GetWMDs(), params.amount;
	if amount < 0 and pWeapons.GetWeaponCount ~= nil then amount = -math.min(-amount, pWeapons:GetWeaponCount(row.Index)); end
	pWeapons:ChangeWeaponCount(row.Index, amount);
	return T(amount < 0 and "M_TAKEN" or "M_ADDED", math.abs(amount), Locale.Lookup(row.Name));
end

-- Which Great People are taken: index -> player. nil when scripts cannot tell.
local function GetClaimedPeople()
	local pGreatPeople = Game.GetGreatPeople();
	if pGreatPeople.GetPastTimeline == nil then return nil; end
	local claimed = {};
	for _, entry in ipairs(pGreatPeople:GetPastTimeline()) do
		local row = GameInfo.GreatPersonIndividuals[entry.Individual];
		if row ~= nil and entry.Claimant ~= nil then claimed[row.Index] = entry.Claimant; end
	end
	return claimed;
end

function Handlers.Recruit(params)
	local row = GameInfo.GreatPersonIndividuals[params.personType];
	local pPlayer = Players[params.target];
	if row == nil then return nil, T("E_UNKNOWN"); end
	if not pPlayer:IsMajor() then return nil, T("E_MAJOR_ONLY"); end
	if pPlayer:GetCities():GetCapitalCity() == nil then return nil, T("E_NEEDS_CAPITAL"); end
	local name = Locale.Lookup(row.Name);
	if (GetClaimedPeople() or {})[row.Index] ~= nil then return nil, T("E_RECRUITED", name); end
	local before = CollectUnitIDs(pPlayer);
	Game.GetGreatPeople():GrantPerson(row.Hash, GameInfo.GreatPersonClasses[row.GreatPersonClassType].Hash,
		GameInfo.Eras[row.EraType].Hash, 0, params.target, false);
	local isHere = false;
	for unitID in pairs(CollectUnitIDs(pPlayer)) do if not before[unitID] then isHere = true; end end
	if not isHere then return nil, T("E_REFUSED", name); end
	return T("M_RECRUITED", name, CivName(params.target));
end

function Handlers.DiscoverHero(params)
	local row = GameInfo.HeroClasses[params.heroType];
	if not Players[params.target]:IsMajor() then return nil, T("E_MAJOR_ONLY"); end
	local pHeroes, name = Game.GetHeroesManager(), Locale.Lookup(row.Name);
	local canAsk = pHeroes.IsHeroDiscovered ~= nil;
	if canAsk and pHeroes:IsHeroDiscovered(params.target, row.Index) then return nil, T("E_DISCOVERED", name); end
	pHeroes:SetHeroDiscovered(params.target, row.Index, true);
	if canAsk and not pHeroes:IsHeroDiscovered(params.target, row.Index) then return nil, T("E_REFUSED", name); end
	return T("M_DISCOVERED", name);
end

function Handlers.FinishTech(params)
	Players[params.target]:GetTechs():ChangeCurrentResearchProgress(params.amount);
	return T("M_COMPLETED", Locale.Lookup(GameInfo.Technologies[params.index].Name));
end

function Handlers.FinishCivic(params)
	Players[params.target]:GetCulture():ChangeCurrentCulturalProgress(params.amount);
	return T("M_COMPLETED", Locale.Lookup(GameInfo.Civics[params.index].Name));
end

function Handlers.RevealMap(params)
	PlayersVisibility[params.target]:RevealAllPlots();
	return T("M_REVEALED");
end

-- Switches between the player's own view and the observer's, which has no fog
function Handlers.ToggleObserver(params)
	if Game.GetLocalObserver() == PlayerTypes.OBSERVER then
		PlayerManager.SetLocalObserverTo(params.owner);
		return T("M_MY_VIEW");
	end
	PlayerManager.SetLocalObserverTo(PlayerTypes.OBSERVER);
	return T("M_WHOLE_MAP");
end

function Handlers.HealAllCities(params)
	for _, pCity in Players[params.target]:GetCities():Members() do
		HealCity(pCity);
	end
	return T("M_REPAIRED_ALL");
end

-- ===========================================================================
-- Selected city
-- ===========================================================================
function Handlers.HealCity(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	HealCity(pCity);
	return T("M_REPAIRED_CITY");
end

function Handlers.FinishProduction(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	pCity:GetBuildQueue():FinishProgress();
	return T("M_BUILD");
end

function Handlers.AddPopulation(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if pCity:GetPopulation() + params.amount < 1 then return nil, T("E_LAST_CITIZEN"); end
	pCity:ChangePopulation(params.amount);
	return T("M_POPULATION", pCity:GetPopulation());
end

function Handlers.FullLoyalty(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if pCity.ChangeLoyalty == nil then return nil, T("E_EXPANSION"); end
	pCity:ChangeLoyalty(100);
	return T("M_LOYALTY");
end

function Handlers.ChangeLoyalty(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if pCity.ChangeLoyalty == nil then return nil, T("E_EXPANSION"); end
	pCity:ChangeLoyalty(params.amount);
	return T("M_LOYALTY_BY", Locale.Lookup(pCity:GetName()), (params.amount > 0 and "+" or "") .. params.amount);
end

function Handlers.FullLoyaltyAll(params)
	for _, pCity in Players[params.target]:GetCities():Members() do
		if pCity.ChangeLoyalty == nil then return nil, T("E_EXPANSION"); end
		pCity:ChangeLoyalty(100);
	end
	return T("M_LOYALTY_ALL");
end

-- Borders stop growing at this distance in the game's rules as well
local CLAIM_RANGE = tonumber(GlobalParameters.PLOT_INFLUENCE_MAX_ACQUIRE_DISTANCE) or 5;

local function ClaimPlot(pCity, pPlot)
	local iOwner = pCity:GetOwner();
	if WorldBuilder ~= nil and WorldBuilder.CityManager ~= nil then
		WorldBuilder.CityManager():SetPlotOwner(pPlot:GetX(), pPlot:GetY(), iOwner, pCity:GetID());
	end
	if pPlot:GetOwner() ~= iOwner then pPlot:SetOwner(iOwner, pCity:GetID()); end
	return pPlot:GetOwner() == iOwner;
end

-- Works outwards ring by ring, so that a tile between two cities goes to the nearer one
local function ClaimTiles(cities)
	local claimed, refused = 0, 0;
	for range = 1, CLAIM_RANGE do
		for _, pCity in ipairs(cities) do
			for _, pPlot in ipairs(Map.GetNeighborPlots(pCity:GetX(), pCity:GetY(), range)) do
				if pPlot:GetOwner() == -1 then
					if ClaimPlot(pCity, pPlot) then claimed = claimed + 1; else refused = refused + 1; end
				end
			end
		end
	end
	print("CheatStudio: tiles claimed: " .. claimed .. ", refused: " .. refused);
	if claimed == 0 then return nil, T(refused > 0 and "E_CLAIM" or "E_NO_TILES", CLAIM_RANGE); end
	return T("M_CLAIMED", claimed);
end

function Handlers.ClaimTiles(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	return ClaimTiles({ pCity });
end

function Handlers.ClaimAllTiles(params)
	local cities = {};
	for _, pCity in Players[params.target]:GetCities():Members() do table.insert(cities, pCity); end
	return ClaimTiles(cities);
end

local function IsCapital(pCity)
	local pCapital = Players[pCity:GetOwner()]:GetCities():GetCapitalCity();
	return pCapital ~= nil and pCapital:GetID() == pCity:GetID();
end

-- Free cities belong to a player of their own. The game calls one of them its capital, which means nothing.
local function IsFreeCity(pCity)
	return PlayerConfigurations[pCity:GetOwner()]:GetCivilizationTypeName() == "CIVILIZATION_FREE_CITIES";
end

-- City-states may be taken over or razed as well, as in a war
local function IsRealCapital(pCity)
	return Players[pCity:GetOwner()]:IsMajor() and IsCapital(pCity);
end

function Handlers.FreeCity(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if IsFreeCity(pCity) then return nil, T("E_FREE_CITY"); end
	if IsCapital(pCity) then return nil, T("E_CAPITAL_FREE"); end
	if CityManager.TransferCityToFreeCities == nil then return nil, T("E_EXPANSION"); end
	local name = Locale.Lookup(pCity:GetName());
	CityManager.TransferCityToFreeCities(pCity);
	return T("M_FREE", name);
end

-- A defeated founder only lives again through the game's own liberation, which the window asks for before this runs
function Handlers.GiveCity(params)
	local pReceiver, pPlot = Players[params.receiver], Map.GetPlot(params.x, params.y);
	if pPlot:IsCity() and pPlot:GetOwner() == params.receiver then
		local name = Locale.Lookup(Cities.GetCityInPlot(params.x, params.y):GetName());
		print("CheatStudio: " .. name .. " was liberated. Owner alive: " .. tostring(pReceiver:IsAlive()));
		return T("M_GIVEN", name, CivName(params.receiver));
	end
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if IsRealCapital(pCity) then return nil, T("E_CAPITAL_GIVE"); end
	local name = Locale.Lookup(pCity:GetName());
	CityManager.TransferCity(pCity, params.receiver, pReceiver:IsAlive() and CityTransferTypes.BY_GIFT or CityTransferTypes.BY_LIBERATION);
	print("CheatStudio: gave " .. name .. " to " .. params.receiver .. ", now belongs to " .. pPlot:GetOwner() .. ", alive: " .. tostring(pReceiver:IsAlive()));
	if pPlot:GetOwner() ~= params.receiver then return nil, T("E_REFUSED", name); end
	if not pReceiver:IsAlive() then		-- a city of the dead is of no use to anyone
		CityManager.TransferCity(Cities.GetCityInPlot(params.x, params.y), params.owner, CityTransferTypes.BY_GIFT);
		print("CheatStudio: taken back, now belongs to " .. pPlot:GetOwner());
		return nil, T("E_REFUSED", name);
	end
	return T("M_GIVEN", name, CivName(params.receiver));
end

-- The effects come from Great People of the base game, so saved games do not depend on this mod
function Handlers.AddAmenities(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	pCity:AttachModifierByID(params.amount == 3 and "GREATPERSON_CITY_AMENITIES_LARGE" or "GREATPERSON_CITY_AMENITIES_SMALL");
	return T("M_AMENITIES", Locale.Lookup(pCity:GetName()), params.amount);
end

function Handlers.RazeCity(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if IsRealCapital(pCity) then return nil, T("E_CAPITAL_RAZE"); end
	local name = Locale.Lookup(pCity:GetName());
	Cities.DestroyCity(pCity);
	if GetCityFromParams(params) ~= nil then return nil, T("E_REFUSED", name); end
	return T("M_RAZED", name);
end

-- ===========================================================================
-- Techs and civics
-- ===========================================================================
local Research = {
	Tech = {
		Table = "Technologies", Type = "TechnologyType",
		Prereqs = "TechnologyPrereqs", From = "Technology", Needs = "PrereqTech",
		Has = function(pPlayer, i) return pPlayer:GetTechs():HasTech(i); end,
		Set = function(pPlayer, i, isKnown) pPlayer:GetTechs():SetTech(i, isKnown); end,
	},
	Civic = {
		Table = "Civics", Type = "CivicType",
		Prereqs = "CivicPrereqs", From = "Civic", Needs = "PrereqCivic",
		Has = function(pPlayer, i) return pPlayer:GetCulture():HasCivic(i); end,
		Set = function(pPlayer, i, isKnown) pPlayer:GetCulture():SetCivic(i, isKnown); end,
	},
};

-- Lists a tech or civic after everything it depends on
local function CollectChain(def, typeName, list, seen)
	if seen[typeName] then return; end
	seen[typeName] = true;
	for row in GameInfo[def.Prereqs]() do
		if row[def.From] == typeName then CollectChain(def, row[def.Needs], list, seen); end
	end
	table.insert(list, typeName);
end

local function Learn(def, pPlayer, typeNames)
	local n = 0;
	for _, typeName in ipairs(typeNames) do
		local row = GameInfo[def.Table][typeName];
		if not def.Has(pPlayer, row.Index) then
			def.Set(pPlayer, row.Index, true);
			n = n + 1;
		end
	end
	return n;
end

function Handlers.LearnResearch(params)
	local def = Research[params.kind];
	local row = GameInfo[def.Table][params.typeName];
	if row == nil then return nil, T("E_UNKNOWN"); end
	local list = {};
	if params.chain == 1 then
		CollectChain(def, params.typeName, list, {});
	else
		list = { params.typeName };
	end
	local n = Learn(def, Players[params.target], list);
	local name = Locale.Lookup(row.Name);
	if n == 0 then return nil, T("E_ALREADY_COMPLETE", name); end
	if n == 1 then return T("M_COMPLETED", name); end
	return T("M_COMPLETED_CHAIN", name, n - 1);
end

-- Whether a tech or civic already got its boost
function Research.IsBoosted(kind, pPlayer, index)
	local pOwner = kind == "Tech" and pPlayer:GetTechs() or pPlayer:GetCulture();
	local Ask = pOwner.HasBoostBeenTriggered or pOwner.HasBeenBoosted;
	return Ask ~= nil and Ask(pOwner, index) == true;
end

-- Boosts those of the listed techs or civics that have a boost in the game's list and did not get it yet
local function TriggerBoosts(kind, pPlayer, rows)
	local def, hasBoost, n = Research[kind], {}, 0;
	for kBoost in GameInfo.Boosts() do
		if kBoost[def.Type] ~= nil then hasBoost[kBoost[def.Type]] = true; end
	end
	local pOwner = kind == "Tech" and pPlayer:GetTechs() or pPlayer:GetCulture();
	for _, row in ipairs(rows) do
		if hasBoost[row[def.Type]] and not def.Has(pPlayer, row.Index) and not Research.IsBoosted(kind, pPlayer, row.Index) then
			pOwner:TriggerBoost(row.Index, 1);
			n = n + 1;
		end
	end
	return n;
end

function Handlers.Boost(params)
	local def = Research[params.kind];
	local row = GameInfo[def.Table][params.typeName];
	if row == nil then return nil, T("E_UNKNOWN"); end
	local pPlayer, name = Players[params.target], Locale.Lookup(row.Name);
	if def.Has(pPlayer, row.Index) then return nil, T("E_ALREADY_COMPLETE", name); end
	if TriggerBoosts(params.kind, pPlayer, { row }) == 0 then return nil, T("E_BOOST", name); end
	return T("M_BOOST", name);
end

function Handlers.BoostAll(params)
	local rows = {};
	for row in GameInfo[Research[params.kind].Table]() do table.insert(rows, row); end
	return T("M_BOOST_ALL", TriggerBoosts(params.kind, Players[params.target], rows));
end

-- Governments and policies. Has returns nil when scripts cannot tell.
-- In scripts these take the index. With a hash, which the window needs, IsGovernmentUnlocked crashes the game.
local Govern = {
	Government = {
		Table = "Governments",
		Has = function(pCulture, row) if pCulture.IsGovernmentUnlocked ~= nil then return pCulture:IsGovernmentUnlocked(row.Index); end end,
		Unlock = function(pCulture, row) pCulture:UnlockGovernment(row.Index); end,
	},
	Policy = {
		Table = "Policies",
		Has = function(pCulture, row) if pCulture.IsPolicyUnlocked ~= nil then return pCulture:IsPolicyUnlocked(row.Index); end end,
		Unlock = function(pCulture, row) pCulture:UnlockPolicy(row.Index); end,
	},
};

function Handlers.Unlock(params)
	local def = Govern[params.kind];
	if not Players[params.target]:IsMajor() then return nil, T("E_MAJOR_ONLY"); end
	local pCulture = Players[params.target]:GetCulture();
	local row = GameInfo[def.Table][params.typeName];
	if row == nil then return nil, T("E_UNKNOWN"); end
	def.Unlock(pCulture, row);
	if def.Has(pCulture, row) == false then return nil, T("E_REFUSED", Locale.Lookup(row.Name)); end
	return T("M_UNLOCKED", Locale.Lookup(row.Name));
end

-- Leaves out what no tech or civic unlocks, such as the cards of dark ages
function Handlers.UnlockAll(params)
	local def = Govern[params.kind];
	if not Players[params.target]:IsMajor() then return nil, T("E_MAJOR_ONLY"); end
	local pCulture, n = Players[params.target]:GetCulture(), 0;
	for row in GameInfo[def.Table]() do
		if (row.PrereqCivic ~= nil or row.PrereqTech ~= nil) and def.Has(pCulture, row) ~= true then
			def.Unlock(pCulture, row);
			n = n + 1;
		end
	end
	return T("M_UNLOCKED_ALL", n);
end

function Handlers.SetGovernment(params)
	local message, reason = Handlers.Unlock({ target = params.target, kind = "Government", typeName = params.typeName });
	if message == nil then return nil, reason; end
	local pCulture, row = Players[params.target]:GetCulture(), GameInfo.Governments[params.typeName];
	pCulture:SetCurrentGovernment(row.Index);
	if pCulture.GetCurrentGovernment ~= nil and pCulture:GetCurrentGovernment() ~= row.Index then
		return nil, T("E_REFUSED", Locale.Lookup(row.Name));
	end
	return T("M_GOVERNMENT", Locale.Lookup(row.Name));
end

function Handlers.ForgetResearch(params)
	local def = Research[params.kind];
	local row = GameInfo[def.Table][params.typeName];
	if row == nil then return nil, T("E_UNKNOWN"); end
	local pPlayer = Players[params.target];
	local name = Locale.Lookup(row.Name);
	if not def.Has(pPlayer, row.Index) then return nil, T("E_NOT_COMPLETE", name); end
	def.Set(pPlayer, row.Index, false);
	return T("M_REMOVED", name);
end

function Handlers.LearnAll(params)
	local def = Research[params.kind];
	local list = {};
	for row in GameInfo[def.Table]() do
		if not row.Repeatable then table.insert(list, row[def.Type]); end
	end
	local n = Learn(def, Players[params.target], list);
	return T(params.kind == "Tech" and "M_ALL_TECHS" or "M_ALL_CIVICS", n);
end

-- ===========================================================================
-- Buildings, districts and wonders
-- ===========================================================================
-- Unique districts stand in for the common one that buildings ask for
local function FindDistrict(pCity, districtType)
	local pDistricts = pCity:GetDistricts();
	if pDistricts:HasDistrict(GameInfo.Districts[districtType].Index) then return districtType; end
	for row in GameInfo.DistrictReplaces() do
		if row.ReplacesDistrictType == districtType
			and pDistricts:HasDistrict(GameInfo.Districts[row.CivUniqueDistrictType].Index) then
			return row.CivUniqueDistrictType;
		end
	end
	return nil;
end

local function IsTerrainIn(tableName, key, typeName, pPlot)
	local kTerrain = GameInfo.Terrains[pPlot:GetTerrainType()];
	local hasRows = false;
	for row in GameInfo[tableName]() do
		if row[key] == typeName then
			hasRows = true;
			if row.TerrainType == kTerrain.TerrainType then return true, true; end
		end
	end
	return false, hasRows;
end

-- Tiles the map editor must leave alone. Changing these can crash the game.
local function GetProtectedReason(pPlot)
	if pPlot:IsCity() then return T("E_TILE_CITY"); end
	if pPlot:GetWonderType() ~= -1 then return T("E_TILE_WONDER"); end
	if pPlot:GetDistrictType() ~= -1 then return T("E_TILE_DISTRICT"); end
	if pPlot:IsNaturalWonder() then return T("E_NATURAL_WONDER"); end
	local kFeature = GameInfo.Features[pPlot:GetFeatureType()];
	if kFeature ~= nil and kFeature.FeatureType == "FEATURE_VOLCANO" then return T("E_VOLCANO"); end
	return nil;
end

-- Checks shared by districts and wonders
local function GetBuildSiteProblem(pCity, pPlot)
	local reason = GetProtectedReason(pPlot);
	if reason ~= nil then return reason; end
	if pPlot:GetOwner() ~= pCity:GetOwner() then return T("E_BORDERS"); end
	if Map.GetPlotDistance(pCity:GetX(), pCity:GetY(), pPlot:GetX(), pPlot:GetY()) > 3 then
		return T("E_DISTANCE", Locale.Lookup(pCity:GetName()));
	end
	if pPlot:IsImpassable() then return T("E_IMPASSABLE"); end
	return nil;
end

function Handlers.FoundCity(params)
	local pPlot = Map.GetPlot(params.x, params.y);
	if pPlot == nil then return nil, T("E_BAD_TILE"); end
	local reason = GetProtectedReason(pPlot);
	if reason ~= nil then return nil, reason; end
	if pPlot:IsWater() then return nil, T("E_BAD_TILE"); end
	if pPlot:IsImpassable() then return nil, T("E_IMPASSABLE"); end
	if pPlot:GetOwner() ~= -1 and pPlot:GetOwner() ~= params.target then return nil, T("E_TILE_OWNER"); end
	for _, pUnit in ipairs(GetAllUnitsAt(pPlot)) do
		if pUnit:GetOwner() ~= params.target then return nil, T("E_UNITS"); end
	end
	local range = tonumber(GlobalParameters.CITY_MIN_RANGE) or 3;
	for _, pNear in ipairs(Map.GetNeighborPlots(params.x, params.y, range)) do
		if pNear:IsCity() then return nil, T("E_CITY_NEAR", range); end
	end
	Players[params.target]:GetCities():Create(params.x, params.y);
	if not pPlot:IsCity() then return nil, T("E_REFUSED", T("FOUND_CITY")); end
	return T("M_CITY_FOUNDED", CivName(params.target));
end

function Handlers.AddBuilding(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kBuilding = GameInfo.Buildings[params.buildingType];
	if kBuilding == nil then return nil, T("E_UNKNOWN"); end
	local name = Locale.Lookup(kBuilding.Name);
	if pCity:GetBuildings():HasBuilding(kBuilding.Index) then return nil, T("E_CITY_HAS", name); end
	if kBuilding.PrereqDistrict ~= nil and FindDistrict(pCity, kBuilding.PrereqDistrict) == nil then
		return nil, T("E_NEEDS_DISTRICT", name, Locale.Lookup(GameInfo.Districts[kBuilding.PrereqDistrict].Name));
	end
	pCity:GetBuildQueue():CreateIncompleteBuilding(kBuilding.Index, 100);
	if not pCity:GetBuildings():HasBuilding(kBuilding.Index) then
		return nil, T("E_REFUSED", name);
	end
	return T("M_BUILT", name);
end

function Handlers.RemoveBuilding(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kBuilding = GameInfo.Buildings[params.buildingType];
	if kBuilding == nil then return nil, T("E_UNKNOWN"); end
	if kBuilding.IsWonder then return nil, T("E_WONDER_REMOVE"); end
	local name = Locale.Lookup(kBuilding.Name);
	if not pCity:GetBuildings():HasBuilding(kBuilding.Index) then return nil, T("E_CITY_LACKS", name); end
	pCity:GetBuildings():RemoveBuilding(kBuilding.Index);
	pCity:GetBuildQueue():RemoveBuilding(kBuilding.Index);
	return T("M_REMOVED", name);
end

function Handlers.PlaceWonder(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kBuilding = GameInfo.Buildings[params.buildingType];
	local pPlot = Map.GetPlot(params.x, params.y);
	if kBuilding == nil or pPlot == nil then return nil, T("E_UNKNOWN"); end
	local name = Locale.Lookup(kBuilding.Name);
	for _, iPlayer in ipairs(PlayerManager.GetAliveIDs()) do
		for _, pOther in Players[iPlayer]:GetCities():Members() do
			if pOther:GetBuildings():HasBuilding(kBuilding.Index) then return nil, T("E_WONDER_EXISTS", name); end
		end
	end
	local problem = GetBuildSiteProblem(pCity, pPlot);
	if problem ~= nil then return nil, problem; end
	-- Only land against water is enforced. The finer placement rules are fair game.
	local needsWater, needsLand = false, true;
	for row in GameInfo.Building_ValidTerrains() do
		if row.BuildingType == kBuilding.BuildingType then
			if GameInfo.Terrains[row.TerrainType].Water then
				needsWater, needsLand = true, false;
			end
		end
	end
	if needsWater and not pPlot:IsWater() then return nil, T("E_NEEDS_WATER", name); end
	if needsLand and pPlot:IsWater() then return nil, T("E_NEEDS_LAND", name); end
	pCity:GetBuildQueue():CreateIncompleteBuilding(kBuilding.Index, pPlot:GetIndex(), 100);
	if not pCity:GetBuildings():HasBuilding(kBuilding.Index) then
		return nil, T("E_REFUSED", name);
	end
	return T("M_BUILT", name);
end

-- Some districts only go on certain features, such as the Mbanza on woods or rainforest
local function HasRequiredFeature(kDistrict, pPlot)
	local kFeature = GameInfo.Features[pPlot:GetFeatureType()];
	local isPicky = false;
	for row in GameInfo.District_RequiredFeatures() do
		if row.DistrictType == kDistrict.DistrictType then
			if kFeature ~= nil and row.FeatureType == kFeature.FeatureType then return true; end
			isPicky = true;
		end
	end
	return not isPicky;
end

function Handlers.PlaceDistrict(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kDistrict = GameInfo.Districts[params.districtType];
	local pPlot = Map.GetPlot(params.x, params.y);
	if kDistrict == nil or pPlot == nil then return nil, T("E_UNKNOWN"); end
	local name = Locale.Lookup(kDistrict.Name);
	if kDistrict.OnePerCity and FindDistrict(pCity, kDistrict.DistrictType) ~= nil then
		return nil, T("E_CITY_HAS", name);
	end
	local problem = GetBuildSiteProblem(pCity, pPlot);
	if problem ~= nil then return nil, problem; end
	if kDistrict.Coast and not pPlot:IsWater() then return nil, T("E_COAST", name); end
	if not kDistrict.Coast and pPlot:IsWater() then return nil, T("E_NEEDS_LAND", name); end
	if kDistrict.Aqueduct and Map.GetPlotDistance(pCity:GetX(), pCity:GetY(), pPlot:GetX(), pPlot:GetY()) > 1 then
		return nil, T("E_CENTER", name);
	end
	if kDistrict.DistrictType == "DISTRICT_DAM" then
		local kFeature = GameInfo.Features[pPlot:GetFeatureType()];
		if kFeature == nil or string.find(kFeature.FeatureType, "FLOODPLAINS", 1, true) == nil then
			return nil, T("E_FLOODPLAINS", name);
		end
	elseif not HasRequiredFeature(kDistrict, pPlot) then
		return nil, T("E_NO_FIT", name);
	end
	pCity:GetBuildQueue():CreateIncompleteDistrict(kDistrict.Index, pPlot:GetIndex(), 100);
	if pPlot:GetDistrictType() ~= kDistrict.Index then
		return nil, T("E_REFUSED", name);
	end
	return T("M_BUILT", name);
end

function Handlers.RemoveDistrict(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kDistrict = GameInfo.Districts[params.districtType];
	if kDistrict == nil then return nil, T("E_UNKNOWN"); end
	local name = Locale.Lookup(kDistrict.Name);
	if not pCity:GetDistricts():HasDistrict(kDistrict.Index) then return nil, T("E_CITY_LACKS", name); end

	-- Its buildings go first so none are left without a home
	local baseType = kDistrict.DistrictType;
	for row in GameInfo.DistrictReplaces() do
		if row.CivUniqueDistrictType == baseType then baseType = row.ReplacesDistrictType; end
	end
	for kBuilding in GameInfo.Buildings() do
		if kBuilding.PrereqDistrict == baseType and pCity:GetBuildings():HasBuilding(kBuilding.Index) then
			pCity:GetBuildings():RemoveBuilding(kBuilding.Index);
			pCity:GetBuildQueue():RemoveBuilding(kBuilding.Index);
		end
	end
	pCity:GetBuildQueue():RemoveDistrict(kDistrict.Index);
	pCity:GetDistricts():RemoveDistrict(kDistrict.Index);
	return T("M_DISTRICT_REMOVED", name);
end

-- ===========================================================================
-- What spies do, at once and without a spy. The local player gets the gains.
-- ===========================================================================
local Spy = { Partisans = 3, Barbarians = 63 };

function Spy.Gold(pCity, params)
	local pOwner = Players[params.owner];
	local amount = math.min(params.amount, math.floor(pOwner:GetTreasury():GetGoldBalance()));
	if amount <= 0 then return nil, T("E_SPY_GOLD", CivName(params.owner)); end
	pOwner:GetTreasury():ChangeGoldBalance(-amount);
	Players[Game.GetLocalPlayer()]:GetTreasury():ChangeGoldBalance(amount);
	return T("M_SPY_GOLD", CivName(params.owner), amount);
end

-- The first techs have no boost, so the list of boosts decides
function Spy.Boost(pCity, params)
	local pTheirs, pMine = Players[params.owner]:GetTechs(), Players[Game.GetLocalPlayer()]:GetTechs();
	-- Which of the two gameplay scripts have depends on the rules in play
	local IsBoosted = pMine.HasBoostBeenTriggered or pMine.HasBeenBoosted;
	if IsBoosted == nil then print("CheatStudio: cannot tell which techs are boosted"); end
	local n = 0;
	for kBoost in GameInfo.Boosts() do
		local row = kBoost.TechnologyType ~= nil and GameInfo.Technologies[kBoost.TechnologyType] or nil;
		if row ~= nil and pTheirs:HasTech(row.Index) and not pMine:HasTech(row.Index)
			and not (IsBoosted ~= nil and IsBoosted(pMine, row.Index)) then
			pMine:TriggerBoost(row.Index, 1);
			n = n + 1;
		end
	end
	if n == 0 then return nil, T("E_SPY_BOOST", CivName(params.owner)); end
	return T("M_SPY_BOOST", n);
end

-- Pillages one finished district of the kind, or the unique one that stands in for it
function Spy.Pillage(pCity, params)
	local kWanted = GameInfo.Districts[params.districtType];
	if kWanted == nil then return nil, T("E_UNKNOWN"); end
	local fits = { [params.districtType] = true };
	for row in GameInfo.DistrictReplaces() do
		if row.ReplacesDistrictType == params.districtType then fits[row.CivUniqueDistrictType] = true; end
	end
	local name, isDone = nil, false;
	ForEachDistrict(pCity, function(pDistrict, kDistrict)
		if not fits[kDistrict.DistrictType] or not pDistrict:IsComplete() then return false; end
		name = Locale.Lookup(kDistrict.Name);
		if pDistrict:IsPillaged() then return false; end
		pDistrict:SetPillaged(true);
		isDone = true;
		print("CheatStudio: pillaged " .. kDistrict.DistrictType .. ", now " .. tostring(pDistrict:IsPillaged()));
		return true;
	end);
	if name == nil then return nil, T("E_CITY_LACKS", Locale.Lookup(kWanted.Name)); end
	if not isDone then return nil, T("E_SPY_PILLAGED", name); end
	local pBuildings = pCity:GetBuildings();
	for kBuilding in GameInfo.Buildings() do
		if kBuilding.PrereqDistrict == params.districtType and pBuildings:HasBuilding(kBuilding.Index) then
			pBuildings:SetPillaged(kBuilding.Index, true);
		end
	end
	return T("M_SPY_PILLAGED", Locale.Lookup(pCity:GetName()), name);
end

-- The strongest common foot soldier the city's owner could have
function Spy.FindPartisan(pOwner)
	local kBest = nil;
	for kUnit in GameInfo.Units() do
		local kTech = kUnit.PrereqTech ~= nil and GameInfo.Technologies[kUnit.PrereqTech] or nil;
		if kUnit.PromotionClass == "PROMOTION_CLASS_MELEE" and kUnit.Domain == "DOMAIN_LAND" and kUnit.TraitType == nil
			and kUnit.PrereqCivic == nil and kUnit.CanTrain ~= false
			and (kUnit.PrereqTech == nil or (kTech ~= nil and pOwner:GetTechs():HasTech(kTech.Index)))
			and (kBest == nil or kUnit.Combat > kBest.Combat) then
			kBest = kUnit;
		end
	end
	return kBest;
end

function Spy.Rebels(pCity, params)
	local kUnitDef = Spy.FindPartisan(Players[params.owner]);
	if kUnitDef == nil or Players[Spy.Barbarians] == nil then return nil, T("E_UNKNOWN"); end
	local free = {};
	for _, pPlot in ipairs(Map.GetNeighborPlots(pCity:GetX(), pCity:GetY(), 2)) do
		local kOccupants = Units.GetUnitsInPlot(pPlot);
		if not pPlot:IsCity() and not pPlot:IsWater() and not pPlot:IsImpassable() and pPlot:GetDistrictType() == -1
			and (kOccupants == nil or #kOccupants == 0) then
			table.insert(free, pPlot);
		end
	end
	local created = 0;
	for i = 1, math.min(Spy.Partisans, #free) do
		local pPlot = table.remove(free, Game.GetRandNum(#free, "Cheat Studio partisans") + 1);
		if CreateUnit(Spy.Barbarians, kUnitDef, pPlot:GetX(), pPlot:GetY()) ~= nil then created = created + 1; end
	end
	if created == 0 then return nil, T("E_NO_ROOM", UnitName(kUnitDef)); end
	return T("M_SPY_PARTISANS", Locale.Lookup(pCity:GetName()), created);
end

function Handlers.SpyAction(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if (params.action == "Gold" or params.action == "Boost") and params.owner == Game.GetLocalPlayer() then
		return nil, T("E_SPY_OWN");
	end
	if params.action == "Unrest" then return Handlers.ChangeLoyalty(params); end
	return Spy[params.action](pCity, params);
end

-- ===========================================================================
-- Map editing. Each edit returns a message, or nil plus a reason.
-- ===========================================================================
local Edits = {};

function Edits.Feature(pPlot, typeName)
	local row = GameInfo.Features[typeName];
	local name = Locale.Lookup(row.Name);
	if pPlot:GetImprovementType() ~= -1 then return nil, T("E_ERASE_IMPROVEMENT"); end
	if pPlot:GetFeatureType() == row.Index then return nil, T("E_TILE_HAS", name); end
	local isValid, hasRows = IsTerrainIn("Feature_ValidTerrains", "FeatureType", typeName, pPlot);
	if hasRows and not isValid then return nil, T("E_GROW", name); end
	if not hasRows and (pPlot:IsWater() or pPlot:IsImpassable()) then return nil, T("E_NEEDS_LAND", name); end
	if row.RequiresRiver and not pPlot:IsRiver() then return nil, T("E_RIVER", name); end
	if row.Impassable and #GetAllUnitsAt(pPlot) > 0 then return nil, T("E_UNITS"); end
	TerrainBuilder.SetFeatureType(pPlot, row.Index);
	return T("M_PLACED", name);
end

function Edits.Terrain(pPlot, typeName)
	local row = GameInfo.Terrains[typeName];
	-- New mountains, and land where mountains or water were, crash the game on an AI turn much later
	if pPlot:IsWater() or pPlot:IsMountain() then return nil, T("E_TERRAIN"); end
	if pPlot:GetTerrainType() == row.Index then return nil, T("E_TILE_HAS", Locale.Lookup(row.Name)); end
	if pPlot:GetImprovementType() ~= -1 then return nil, T("E_ERASE_IMPROVEMENT"); end
	if pPlot:GetFeatureType() ~= -1 then return nil, T("E_ERASE_FEATURE"); end
	if pPlot:GetResourceType() ~= -1 then return nil, T("E_ERASE_RESOURCE"); end
	TerrainBuilder.SetTerrainType(pPlot, row.Index);
	return T("M_CHANGED", Locale.Lookup(row.Name));
end

-- Cliffs only stand between land and water. Three edges belong to the tile, three to its neighbours.
local function RemoveCliffs(pPlot)
	local x, y = pPlot:GetX(), pPlot:GetY();
	for _, edge in ipairs({
		{ pPlot, "W" }, { pPlot, "NW" }, { pPlot, "NE" },
		{ Map.GetAdjacentPlot(x, y, DirectionTypes.DIRECTION_WEST), "W" },
		{ Map.GetAdjacentPlot(x, y, DirectionTypes.DIRECTION_NORTHWEST), "NW" },
		{ Map.GetAdjacentPlot(x, y, DirectionTypes.DIRECTION_NORTHEAST), "NE" },
	}) do
		local pOwner, side = edge[1], edge[2];
		if pOwner ~= nil and pOwner["Is" .. side .. "OfCliff"](pOwner) then
			TerrainBuilder["Set" .. side .. "OfCliff"](pOwner, false);
		end
	end
end

-- Land to water is the one direction the game copes with: rising seas do the same. There is no way back.
function Edits.Water(pPlot, typeName)
	local row = GameInfo.Terrains[typeName];
	if pPlot:IsWater() then return nil, T("E_TILE_HAS", Locale.Lookup(row.Name)); end
	if pPlot:IsMountain() then return nil, T("E_TERRAIN"); end
	if pPlot:IsRiver() then return nil, T("E_WATER_RIVER"); end
	-- The game still means to flood these tiles
	if TerrainManager ~= nil and TerrainManager.GetCoastalLowlandType ~= nil
		and TerrainManager.GetCoastalLowlandType(pPlot) ~= -1 then return nil, T("E_WATER_LOWLAND"); end
	if #GetAllUnitsAt(pPlot) > 0 then return nil, T("E_UNITS"); end
	if pPlot:GetImprovementType() ~= -1 then return nil, T("E_ERASE_IMPROVEMENT"); end
	if pPlot:GetFeatureType() ~= -1 then return nil, T("E_ERASE_FEATURE"); end
	if pPlot:GetResourceType() ~= -1 then return nil, T("E_ERASE_RESOURCE"); end
	if pPlot:GetRouteType() ~= -1 then RouteBuilder.SetRouteType(pPlot, RouteTypes.NONE); end
	RemoveCliffs(pPlot);
	TerrainBuilder.SetTerrainType(pPlot, row.Index);
	if not pPlot:IsWater() then return nil, T("E_REFUSED", Locale.Lookup(row.Name)); end
	AreaBuilder.Recalculate();		-- which tiles belong together, and what is a lake
	print("CheatStudio: water at " .. pPlot:GetX() .. "," .. pPlot:GetY() .. ", lake: " .. tostring(pPlot:IsLake()));
	return T("M_CHANGED", Locale.Lookup(row.Name));
end

function Edits.Improvement(pPlot, typeName)
	local row = GameInfo.Improvements[typeName];
	local name = Locale.Lookup(row.Name);
	if pPlot:GetImprovementType() ~= -1 then return nil, T("E_ERASE_IMPROVEMENT"); end
	if not ImprovementBuilder.CanHaveImprovement(pPlot, row.Index, -1) then
		print("CheatStudio: refused " .. typeName .. ", mountain: " .. tostring(pPlot:IsMountain()));
		return nil, T("E_NO_FIT", name);
	end
	-- Tribal villages belong to nobody, wherever they stand
	ImprovementBuilder.SetImprovementType(pPlot, row.Index, row.Goody and -1 or pPlot:GetOwner());
	return T("M_BUILT", name);
end

function Edits.Route(pPlot, typeName)
	if pPlot:IsWater() or pPlot:IsImpassable() then return nil, T("E_ROAD"); end
	RouteBuilder.SetRouteType(pPlot, GameInfo.Routes[typeName].Index);
	return T("M_BUILT", Locale.Lookup(GameInfo.Routes[typeName].Name));
end

function Edits.EraseFeature(pPlot)
	if pPlot:GetFeatureType() == -1 then return nil, T("E_NOTHING"); end
	TerrainBuilder.SetFeatureType(pPlot, -1);
	return T("M_ERASED");
end

function Edits.EraseImprovement(pPlot)
	if pPlot:GetImprovementType() == -1 then return nil, T("E_NOTHING"); end
	ImprovementBuilder.SetImprovementType(pPlot, -1);
	return T("M_ERASED");
end

function Edits.EraseResource(pPlot)
	if pPlot:GetResourceType() == -1 then return nil, T("E_NOTHING"); end
	if pPlot:GetImprovementType() ~= -1 then return nil, T("E_ERASE_IMPROVEMENT"); end
	ResourceBuilder.SetResourceType(pPlot, -1, 0);
	return T("M_ERASED");
end

function Edits.EraseRoute(pPlot)
	if pPlot.GetRouteType ~= nil and pPlot:GetRouteType() == -1 then return nil, T("E_NOTHING"); end
	RouteBuilder.SetRouteType(pPlot, RouteTypes.NONE);
	return T("M_ERASED");
end

function Edits.Repair(pPlot)
	if pPlot:GetImprovementType() == -1 then return nil, T("E_NOTHING"); end
	ImprovementBuilder.SetImprovementPillaged(pPlot, false);
	return T("M_REPAIRED");
end

-- Units and fallout may be anywhere, so these skip the protected tile check
local ANY_TILE = { EraseUnits = true, EraseFallout = true };

function Edits.EraseFallout(pPlot)
	local pFallout = Game.GetFalloutManager();
	if pFallout == nil or not pFallout:HasFallout(pPlot:GetIndex()) then return nil, T("E_NOTHING"); end
	pFallout:RemoveFallout(pPlot:GetIndex());
	return T("M_ERASED");
end

function Edits.EraseUnits(pPlot)
	local doomed = GetAllUnitsAt(pPlot);
	if #doomed == 0 then return nil, T("E_NOTHING"); end
	for _, pUnit in ipairs(doomed) do UnitManager.Kill(pUnit, false); end
	return T("M_UNITS_REMOVED", #doomed);
end

function Handlers.EditTile(params)
	local pPlot = Map.GetPlot(params.x, params.y);
	if pPlot == nil then return nil, T("E_BAD_TILE"); end
	if not ANY_TILE[params.edit] then
		local reason = GetProtectedReason(pPlot);
		if reason ~= nil then return nil, reason; end
	end
	return Edits[params.edit](pPlot, params.typeName);
end

-- ===========================================================================
-- Disasters. The fields of an event are those in Debug\Random Events.ltp, Firaxis' own debug panel.
-- Each function fills in what its kind of event needs, and returns false when the tile does not fit.
-- ===========================================================================
-- Remembers its answers, as it is asked for every tile of the map
local m_listed = {};
local function IsListed(tableName, key, typeName, eventType)
	if GameInfo[tableName] == nil then return false; end
	local list = m_listed[eventType];
	if list == nil then
		list = {};
		for row in GameInfo[tableName]() do
			if row.RandomEventType == eventType then list[row[key]] = true; end
		end
		m_listed[eventType] = list;
	end
	return list[typeName] == true;
end

local function StartsOnTerrain(kEvent, row, pPlot)
	local kTerrain = GameInfo.Terrains[pPlot:GetTerrainType()];
	return kTerrain ~= nil and IsListed("RandomEvent_Terrains", "TerrainType", kTerrain.TerrainType, row.RandomEventType);
end

local EventNeeds = {
	STORM = StartsOnTerrain, DROUGHT = StartsOnTerrain, METEOR_SHOWER = StartsOnTerrain, COMET_STRIKE = StartsOnTerrain,
	SOLAR_FLARE = function() return true; end,
	FIRE = function(kEvent, row, pPlot)
		local kFeature = GameInfo.Features[pPlot:GetFeatureType()];
		return kFeature ~= nil and IsListed("RandomEvent_Features", "FeatureType", kFeature.FeatureType, row.RandomEventType);
	end,
	FEATURE = function(kEvent, row, pPlot)
		local kFeature = GameInfo.Features[pPlot:GetFeatureType()];
		kEvent.FeatureType = row.NaturalWonder;
		return kFeature ~= nil and kFeature.FeatureType == row.NaturalWonder;
	end,
	VOLCANO = function(kEvent, row, pPlot)
		local kFeature = GameInfo.Features[pPlot:GetFeatureType()];
		if kFeature == nil or kFeature.FeatureType ~= "FEATURE_VOLCANO" then return false; end
		kEvent.NamedVolcano = MapFeatureManager.GetVolcanoType(pPlot);
		return GameInfo.NamedVolcanoes[kEvent.NamedVolcano] ~= nil;
	end,
	FLOODPLAIN = function(kEvent, row, pPlot)
		local eRiver = RiverManager.GetRiverForFloodplain(pPlot:GetX(), pPlot:GetY());
		if eRiver == nil or eRiver < 0 then return false; end
		kEvent.NamedRiver = eRiver;
		return true;
	end,
	-- Takes a click on the power plant or on its city
	NUCLEAR_ACCIDENT = function(kEvent, row, pPlot)
		local pFallout = Game.GetFalloutManager();
		if pFallout == nil or pFallout.GetReactorCount == nil then return false; end
		for i = 0, pFallout:GetReactorCount() - 1 do
			local kReactor = pFallout:GetReactorByIndex(i);
			local pCity = Players[kReactor.Owner]:GetCities():FindID(kReactor.CityID);
			if kReactor.PlotIndex == pPlot:GetIndex()
				or (pCity ~= nil and pCity:GetX() == pPlot:GetX() and pCity:GetY() == pPlot:GetY()) then
				kEvent.Location = kReactor.PlotIndex;
				return true;
			end
		end
		return false;
	end,
};

-- The events that share the name of this one, without the soothsayer's copies
local function GetNamesakes(eventType)
	local name, rows = Locale.Lookup(GameInfo.RandomEvents[eventType].Name), {};
	for row in GameInfo.RandomEvents() do
		if EventNeeds[row.EffectOperatorType or ""] ~= nil and Locale.Lookup(row.Name) == name
			and string.find(row.RandomEventType, "TRIGGERED", 1, true) == nil then
			table.insert(rows, row);
		end
	end
	return rows, name;
end

local function MakeEvent(rows, pPlot)
	for _, row in ipairs(rows) do
		local kEvent = { EventType = row.Index, Location = pPlot:GetIndex() };
		if EventNeeds[row.EffectOperatorType](kEvent, row, pPlot) then return kEvent, row; end
	end
	return nil;
end

-- nil when any tile will do
local function GetDisasterTiles(eventType)
	if GameInfo.RandomEvents[eventType].EffectOperatorType == "SOLAR_FLARE" then return nil; end
	local rows, tiles = GetNamesakes(eventType), {};
	for plotID = 0, Map.GetPlotCount() - 1 do
		local pPlot = Map.GetPlotByIndex(plotID);
		if pPlot ~= nil and MakeEvent(rows, pPlot) ~= nil then table.insert(tiles, plotID); end
	end
	return tiles;
end

function Handlers.Disaster(params)
	local pPlot = Map.GetPlot(params.x, params.y);
	if pPlot == nil then return nil, T("E_BAD_TILE"); end
	if GameRandomEvents == nil or GameRandomEvents.ApplyEvent == nil then return nil, T("E_UNKNOWN"); end
	local rows, name = GetNamesakes(params.eventType);
	local kEvent, row = MakeEvent(rows, pPlot);
	if kEvent == nil then
		print("CheatStudio: " .. params.eventType .. " does not fit tile " .. pPlot:GetIndex() .. ", terrain "
			.. pPlot:GetTerrainType() .. ", feature " .. pPlot:GetFeatureType());
		return nil, T("E_DISASTER", name);
	end
	GameRandomEvents.ApplyEvent(kEvent);
	print("CheatStudio: disaster " .. row.RandomEventType .. " at " .. kEvent.Location .. ", river " .. tostring(kEvent.NamedRiver)
		.. ", volcano " .. tostring(kEvent.NamedVolcano) .. ". Listed by the game: "
		.. tostring(GameRandomEvents.GetCurrentTurnEventAtPlot(kEvent.Location) ~= nil));
	return T("M_DISASTER", name);
end

-- ===========================================================================
-- Diplomacy between any two players
-- ===========================================================================


local function IsAllied(pDiplomacy, iOther)
	return pDiplomacy.HasAllied ~= nil and pDiplomacy:HasAllied(iOther);
end

local function AreFriends(iPlayer, iOther)
	local pDiplomacy = Players[iPlayer]:GetDiplomacy();
	return pDiplomacy.HasDeclaredFriendship ~= nil and pDiplomacy:HasDeclaredFriendship(iOther);
end

-- "War", "Unmet", "Allied" or "Peace", whether the first player has a delegation at the second, and whether they are friends
local function GetRelation(iPlayer, iOther)
	local pDiplomacy = Players[iPlayer]:GetDiplomacy();
	local hasDelegation = pDiplomacy.HasDelegationAt ~= nil and pDiplomacy:HasDelegationAt(iOther);
	if pDiplomacy:IsAtWarWith(iOther) then return "War", hasDelegation; end
	if not pDiplomacy:HasMet(iOther) then return "Unmet", hasDelegation; end
	return IsAllied(pDiplomacy, iOther) and "Allied" or "Peace", hasDelegation, AreFriends(iPlayer, iOther);
end

local function Introduce(iPlayer, iOther)
	if not Players[iPlayer]:GetDiplomacy():HasMet(iOther) then Players[iPlayer]:GetDiplomacy():SetHasMet(iOther); end
	if not Players[iOther]:GetDiplomacy():HasMet(iPlayer) then Players[iOther]:GetDiplomacy():SetHasMet(iPlayer); end
	return Players[iPlayer]:GetDiplomacy():HasMet(iOther);
end

local function SetAllied(iPlayer, iOther, isAllied)
	local pDiplomacy = Players[iPlayer]:GetDiplomacy();
	if pDiplomacy.SetHasAllied == nil then return; end
	pDiplomacy:SetHasAllied(iOther, isAllied);
	local pTheirs = Players[iOther]:GetDiplomacy();
	if IsAllied(pTheirs, iPlayer) ~= isAllied then pTheirs:SetHasAllied(iPlayer, isAllied); end
end

-- What to do, and the relation it has to lead to
local Relations = {
	War = { Label = "LOC_DIPLOACTION_DECLARE_FORMAL_WAR_NAME", State = "LOC_DIPLO_STATE_WAR_NAME", Result = "War",
		Do = function(iPlayer, iOther) Players[iPlayer]:GetDiplomacy():DeclareWarOn(iOther, WarTypes.FORMAL_WAR, true); end },
	Peace = { Label = "LOC_DIPLOACTION_MAKE_PEACE_NAME", State = "LOC_DIPLOPANEL_AT_PEACE", Result = "Peace",
		-- true skips the usual limits when declaring war. Whether peace knows it too is not documented.
		Do = function(iPlayer, iOther) Players[iPlayer]:GetDiplomacy():MakePeaceWith(iOther, true); end },
	Ally = { Label = "LOC_DIPLOACTION_ALLIANCE_NAME", State = "LOC_DIPLO_STATE_ALLIED_NAME", Result = "Allied",
		Do = function(iPlayer, iOther) SetAllied(iPlayer, iOther, true); end },
	EndAlliance = { Label = "LOC_DIPLO_RENEW_ALLIANCE_BUTTON_REJECT", State = "LOC_DIPLOPANEL_AT_PEACE", Result = "Peace",
		Do = function(iPlayer, iOther) SetAllied(iPlayer, iOther, false); end },
};

function Handlers.SetRelation(params)
	local def = Relations[params.relation];
	if params.relation == "War" and GetRelation(params.target, params.other) == "Allied" then return nil, T("E_ALLIED"); end
	def.Do(params.target, params.other);
	-- The game has the last word, so look at what came of it
	local relation = GetRelation(params.target, params.other);
	-- Alliances the players agreed on themselves run for their term. Nothing scripts can do ends them.
	if params.relation == "EndAlliance" and relation == "Allied" then return nil, T("E_ALLIANCE_TERM"); end
	if relation ~= def.Result then return nil, T("E_REFUSED", Locale.Lookup(def.Label)); end
	return T("M_RELATION", CivName(params.target), CivName(params.other), Locale.Lookup(def.State));
end

function Handlers.Befriend(params)
	for _, pair in ipairs({ { params.target, params.other }, { params.other, params.target } }) do
		if not AreFriends(pair[1], pair[2]) then Players[pair[1]]:GetDiplomacy():SetHasDeclaredFriendship(pair[2], true); end
	end
	if not AreFriends(params.target, params.other) then return nil, T("E_REFUSED", Locale.Lookup("LOC_DIPLOACTION_DECLARE_FRIENDSHIP_NAME")); end
	return T("M_RELATION", CivName(params.target), CivName(params.other), Locale.Lookup("LOC_DIPLO_STATE_DECLARED_FRIEND_NAME"));
end

function Handlers.Meet(params)
	if not Introduce(params.target, params.other) then return nil, T("E_REFUSED", T("MEET")); end
	return T("M_MET", CivName(params.target), CivName(params.other));
end

function Handlers.MeetAll(params)
	local n = 0;
	for _, list in ipairs({ PlayerManager.GetAliveMajorIDs(), PlayerManager.GetAliveMinorIDs() }) do
		for _, iOther in ipairs(list) do
			if iOther ~= params.target and PlayerConfigurations[iOther]:GetCivilizationTypeName() ~= "CIVILIZATION_FREE_CITIES"
				and not Players[params.target]:GetDiplomacy():HasMet(iOther)
				and Introduce(params.target, iOther) then
				n = n + 1;
			end
		end
	end
	return T("M_MET_ALL", n);
end

function Handlers.SendDelegation(params)
	local pDiplomacy = Players[params.target]:GetDiplomacy();
	pDiplomacy:SetHasDelegationAt(params.other, true);
	pDiplomacy:RecheckVisibilityOnAll();
	if pDiplomacy.HasDelegationAt ~= nil and not pDiplomacy:HasDelegationAt(params.other) then
		return nil, T("E_REFUSED", Locale.Lookup("LOC_DIPLOACTION_DIPLOMATIC_DELEGATION_NAME"));
	end
	return T("M_DELEGATION", CivName(params.other));
end

-- ===========================================================================
-- Religion. The game counts followers from the pressure of every religion in the city, so that is what
-- changes here. People without a religion count too: they have a pressure of their own, out of reach.
-- ===========================================================================
local Faith = { Most = 8388607 };	-- the largest pressure the game can hold

function Faith.GetName(religion)
	local pReligions = Game.GetReligion();
	local name = pReligions.GetName ~= nil and pReligions:GetName(religion) or nil;
	return Locale.Lookup(name or GameInfo.Religions[religion].Name);
end

-- Which religions exist, with their founder, and which beliefs are taken
function Faith.GetWorld()
	local world = { Founder = {}, Taken = {} };
	for _, row in ipairs(Game.GetReligion():GetReligions()) do
		local kReligion = GameInfo.Religions[row.Religion];
		if kReligion ~= nil and not kReligion.Pantheon then world.Founder[row.Religion] = row.Founder; end
		for _, belief in pairs(row.Beliefs or {}) do world.Taken[belief] = true; end
	end
	for _, playerID in ipairs(PlayerManager.GetAliveMajorIDs()) do
		local pReligion = Players[playerID]:GetReligion();
		local pantheon = pReligion.GetPantheon ~= nil and pReligion:GetPantheon() or -1;
		if pantheon >= 0 then world.Taken[pantheon] = true; end
	end
	return world;
end

-- religion -> followers, and the sum of them
function Faith.Count(pCity)
	local counts, sum = {}, 0;
	for row in GameInfo.Religions() do
		if not row.Pantheon then
			local n = pCity:GetReligion():GetNumFollowers(row.Index);
			if n > 0 then counts[row.Index] = n; sum = sum + n; end
		end
	end
	return counts, sum;
end

-- Takes all pressure of a religion out of a city
function Faith.Clear(pCity, religion)
	pCity:GetReligion():RemovePressureOneReligion(religion, Faith.Most, -1);
end

-- Returns whether anyone had followed it
function Faith.Remove(pCity, religion)
	local counts, sum = Faith.Count(pCity);
	Faith.Clear(pCity, religion);
	if counts[religion] == nil then return false; end
	-- With nobody else to turn to, some may hold on to it
	if sum == counts[religion] and pCity:GetReligion():GetNumFollowers(religion) > 0 then
		pCity:GetReligion():SetAllCityToReligion(-1);
	end
	return pCity:GetReligion():GetNumFollowers(religion) < counts[religion];
end

function Faith.KeepOnly(pCity, religion)
	local isChanged = false;
	for other in pairs(Faith.GetWorld().Founder) do
		if other ~= religion and Faith.Remove(pCity, other) then isChanged = true; end
	end
	return isChanged;
end

function Faith.Convert(pCity, religion)
	local before = pCity:GetReligion():GetNumFollowers(religion);
	pCity:GetReligion():SetAllCityToReligion(religion);
	return pCity:GetReligion():GetNumFollowers(religion) > before;
end

-- Gives every religion in wanted its number of followers. How much pressure that takes depends on the
-- people without a religion, so this tries: more pressure when too few follow, less when too many do.
function Faith.SetCounts(pCity, wanted)
	local pReligion = pCity:GetReligion();
	local goal = 0;
	for _, n in pairs(wanted) do goal = goal + n; end
	local function Apply(scale)
		for religion in pairs(Faith.GetWorld().Founder) do Faith.Clear(pCity, religion); end
		for religion, n in pairs(wanted) do
			if n > 0 then pReligion:AddReligiousPressure(0, religion, n * scale, -1); end
		end
		local _, sum = Faith.Count(pCity);
		return sum;
	end
	if goal == 0 then Apply(0); return; end
	local most = math.max(1, math.floor(Faith.Most / pCity:GetPopulation()));
	local low, high, scale = 0, nil, math.min(100, most);
	local best, bestMiss = scale, nil;
	for _ = 1, 40 do
		local miss = Apply(scale) - goal;
		if miss == 0 then return; end
		if bestMiss == nil or math.abs(miss) < bestMiss then best, bestMiss = scale, math.abs(miss); end
		if miss < 0 then low = scale; else high = scale; end
		local nextScale = high ~= nil and math.floor((low + high) / 2) or math.min(scale * 4, most);
		if nextScale == scale or nextScale <= low then break; end
		scale = nextScale;
	end
	Apply(best);
end

function Handlers.SetFollowers(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local wanted, sum = Faith.Count(pCity);
	local religion = params.religion;
	local room = pCity:GetPopulation() - params.count;
	if room < 0 or params.count < 0 then return nil, T("E_FOLLOWERS", pCity:GetPopulation()); end
	sum = sum - (wanted[religion] or 0);
	wanted[religion] = nil;
	-- People without a religion join first, then those of the largest other religion
	while sum > room do
		local largest = nil;
		for other, n in pairs(wanted) do
			if largest == nil or n > wanted[largest] or (n == wanted[largest] and other < largest) then largest = other; end
		end
		wanted[largest] = wanted[largest] - 1;
		sum = sum - 1;
	end
	wanted[religion] = params.count;
	Faith.SetCounts(pCity, wanted);
	return T("M_FOLLOWERS", Locale.Lookup(pCity:GetName()), Faith.GetName(religion), pCity:GetReligion():GetNumFollowers(religion));
end

-- For one city, for all city-states, or for all cities of the target
function Handlers.EditFaith(params)
	local cities = {};
	if params.cityID ~= nil then
		local pCity, err = GetCityFromParams(params);
		if pCity == nil then return nil, err; end
		cities[1] = pCity;
	else
		for _, playerID in ipairs(params.states and PlayerManager.GetAliveIDs() or { params.target }) do
			local pPlayer = Players[playerID];
			for _, pCity in pPlayer:GetCities():Members() do
				if not params.states or not (pPlayer:IsMajor() or IsFreeCity(pCity)) then table.insert(cities, pCity); end
			end
		end
	end
	print("CheatStudio: religion in " .. #cities .. " cities");
	local changed = 0;
	for _, pCity in ipairs(cities) do
		if Faith[params.edit](pCity, params.religion) then changed = changed + 1; end
	end
	if changed == 0 then return nil, T("E_FAITH"); end
	return T("M_FAITH", changed);
end

function Handlers.FoundReligion(params)
	local pPlayer = Players[params.target];
	if not pPlayer:IsMajor() then return nil, T("E_MAJOR"); end
	local pReligion = pPlayer:GetReligion();
	local name = Faith.GetName(params.religion);
	local own = pReligion:GetReligionTypeCreated();
	if own ~= nil and own > 0 then return nil, T("E_HAS_RELIGION", Faith.GetName(own)); end
	if Faith.GetWorld().Founder[params.religion] ~= nil then return nil, T("E_REFUSED", name); end
	-- The chosen city becomes the holy city if it is the player's own, otherwise the capital
	local pCity = params.owner == params.target and GetCityFromParams(params) or pPlayer:GetCities():GetCapitalCity();
	if pCity == nil then return nil, T("E_NO_CAPITAL"); end
	pReligion:SetHolyCity(pCity);
	Game.GetReligion():FoundReligion(params.target, params.religion);
	if pReligion:GetReligionTypeCreated() ~= params.religion then return nil, T("E_REFUSED", name); end
	Faith.Convert(pCity, params.religion);
	return T("M_FOUNDED", CivName(params.target), name);
end

function Handlers.AddBelief(params)
	local kBelief = GameInfo.Beliefs[params.belief];
	local pPlayer = Players[params.target];
	if not pPlayer:IsMajor() then return nil, T("E_MAJOR"); end
	local name = Locale.Lookup(kBelief.Name);
	if Faith.GetWorld().Taken[params.belief] then return nil, T("E_BELIEF_TAKEN", name); end
	local pReligion = pPlayer:GetReligion();
	if kBelief.BeliefClassType == "BELIEF_CLASS_PANTHEON" then
		if pReligion.GetPantheon ~= nil and pReligion:GetPantheon() >= 0 then return nil, T("E_HAS_PANTHEON"); end
		Game.GetReligion():FoundPantheon(params.target, params.belief);
	else
		local own = pReligion:GetReligionTypeCreated();
		if own == nil or own <= 0 then return nil, T("E_NO_RELIGION"); end
		Game.GetReligion():AddBelief(params.target, params.belief);
	end
	if not Faith.GetWorld().Taken[params.belief] then return nil, T("E_REFUSED", name); end
	return T("M_BELIEF", CivName(params.target), name);
end

-- ===========================================================================
-- Switches: cheats that run by themselves at the start of a player's turn.
-- Kept as properties of the player, so they are part of the saved game.
-- ===========================================================================
-- Improves the land without Builders, a few tiles per city and turn, resources first
local Land = { PerCity = 2, Range = 3, Plain = { "IMPROVEMENT_LUMBER_MILL", "IMPROVEMENT_MINE", "IMPROVEMENT_FARM" } };

function Land.IsUnlocked(pPlayer, row)
	local kTech, kCivic = GameInfo.Technologies[row.PrereqTech or ""], GameInfo.Civics[row.PrereqCivic or ""];
	return (kTech == nil or pPlayer:GetTechs():HasTech(kTech.Index)) and (kCivic == nil or pPlayer:GetCulture():HasCivic(kCivic.Index));
end

-- The improvement a tile should get, and whether it is for a resource
function Land.Choose(pPlayer, pPlot)
	local kResource = GameInfo.Resources[pPlot:GetResourceType()];
	if kResource ~= nil and Land.IsUnlocked(pPlayer, kResource) then
		for row in GameInfo.Improvement_ValidResources() do
			local kImprovement = row.ResourceType == kResource.ResourceType and GameInfo.Improvements[row.ImprovementType] or nil;
			if kImprovement ~= nil and kImprovement.TraitType == nil and Land.IsUnlocked(pPlayer, kImprovement) then return kImprovement, true; end
		end
		return nil;		-- keeps the tile free until the right improvement is known
	end
	if pPlot:IsWater() then return nil; end
	local kFeature = GameInfo.Features[pPlot:GetFeatureType()];
	local isForest = kFeature ~= nil and kFeature.FeatureType == "FEATURE_FOREST";
	local kImprovement = GameInfo.Improvements[Land.Plain[isForest and 1 or pPlot:IsHills() and 2 or 3]];
	if kImprovement == nil or not Land.IsUnlocked(pPlayer, kImprovement) then return nil; end
	return kImprovement, false;
end

function Land.Improve(pPlot, kImprovement)
	local old = pPlot:GetImprovementType();
	-- A resource found later under a farm, mine or lumber mill gets what it needs
	if old ~= -1 then ImprovementBuilder.SetImprovementType(pPlot, -1); end
	if ImprovementBuilder.CanHaveImprovement(pPlot, kImprovement.Index, -1) then
		ImprovementBuilder.SetImprovementType(pPlot, kImprovement.Index, pPlot:GetOwner());
		return true;
	end
	if old ~= -1 then ImprovementBuilder.SetImprovementType(pPlot, old, pPlot:GetOwner()); end
	return false;
end

function Land.Run(pPlayer)
	local isPlain, count = {}, 0;
	for _, typeName in ipairs(Land.Plain) do
		if GameInfo.Improvements[typeName] ~= nil then isPlain[GameInfo.Improvements[typeName].Index] = true; end
	end
	for _, pCity in pPlayer:GetCities():Members() do
		local wanted = { [true] = {}, [false] = {} };
		for _, pPlot in ipairs(Map.GetNeighborPlots(pCity:GetX(), pCity:GetY(), Land.Range)) do
			if pPlot:GetOwner() == pPlayer:GetID() and GetProtectedReason(pPlot) == nil and not pPlot:IsImpassable() then
				local old = pPlot:GetImprovementType();
				if old ~= -1 and pPlot:IsImprovementPillaged() then
					ImprovementBuilder.SetImprovementPillaged(pPlot, false);
					count = count + 1;
				elseif old == -1 or isPlain[old] then
					local kImprovement, isForResource = Land.Choose(pPlayer, pPlot);
					if kImprovement ~= nil and kImprovement.Index ~= old and (old == -1 or isForResource) then
						table.insert(wanted[isForResource], { Plot = pPlot, Row = kImprovement });
					end
				end
			end
		end
		local left = Land.PerCity;
		for _, isForResource in ipairs({ true, false }) do
			for _, entry in ipairs(wanted[isForResource]) do
				if left > 0 and Land.Improve(entry.Plot, entry.Row) then left, count = left - 1, count + 1; end
			end
		end
	end
	if count > 0 then
		local all, me = ExposedMembers.CheatStudio.Did, pPlayer:GetID();
		local did = all[me] or {};
		all[me] = did;
		table.insert(did, 1, Game.GetCurrentGameTurn() .. ": " .. T("M_IMPROVED", count));
		did[31] = nil;
	end
end

local GOLD_LEVEL = 10000;
local Switches = {
	Heal  = { Name = "AUTO_HEAL", Run = function(pPlayer) Handlers.HealAllUnits({ target = pPlayer:GetID() }); end },
	Build = { Name = "AUTO_BUILD", Run = function(pPlayer)
		for _, pCity in pPlayer:GetCities():Members() do pCity:GetBuildQueue():FinishProgress(); end
	end },
	Gold  = { Name = "AUTO_GOLD", Run = function(pPlayer)
		local missing = GOLD_LEVEL - pPlayer:GetTreasury():GetGoldBalance();
		if missing > 0 then pPlayer:GetTreasury():ChangeGoldBalance(missing); end
	end },
	Faith = { Name = "AUTO_FAITH", Run = function(pPlayer)
		local religion = FindReligionForPlayer(pPlayer);
		if religion == nil then return; end
		for _, pCity in pPlayer:GetCities():Members() do Faith.KeepOnly(pCity, religion); end
	end },
	Loyalty = { Name = "AUTO_LOYALTY", Run = function(pPlayer) Handlers.FullLoyaltyAll({ target = pPlayer:GetID() }); end },
	Improve = { Name = "AUTO_IMPROVE", Run = Land.Run },
	-- These are carried out by CheatStudio_Auto.lua, as only the interface can order them
	Research   = { Name = "AUTO_RESEARCH", IsOwnOnly = true },
	Envoys     = { Name = "AUTO_ENVOYS", IsOwnOnly = true },
	Upgrade    = { Name = "AUTO_UPGRADE", IsOwnOnly = true },
	Promote    = { Name = "AUTO_PROMOTE", IsOwnOnly = true },
	Production = { Name = "AUTO_PRODUCTION", IsOwnOnly = true },
	Wonders    = { Name = "AUTO_WONDERS", IsOwnOnly = true },
	Quiet      = { Name = "AUTO_QUIET", IsOwnOnly = true },
	Trade        = { Name = "AUTO_TRADE", IsOwnOnly = true },
	Policies     = { Name = "AUTO_POLICIES", IsOwnOnly = true },
	Governors    = { Name = "AUTO_GOVERNORS", IsOwnOnly = true },
	People       = { Name = "AUTO_PEOPLE", IsOwnOnly = true },
	Beliefs      = { Name = "AUTO_BELIEFS", IsOwnOnly = true },
	Missionaries = { Name = "AUTO_MISSIONARIES", IsOwnOnly = true },
	Tourism      = { Name = "AUTO_TOURISM", IsOwnOnly = true },
	Spies        = { Name = "AUTO_SPIES", IsOwnOnly = true },
	Districts    = { Name = "AUTO_DISTRICTS", IsOwnOnly = true },
	Movies       = { Name = "AUTO_MOVIES", IsOwnOnly = true },
	GreatWorks   = { Name = "AUTO_GREATWORKS", IsOwnOnly = true },
	Congress     = { Name = "AUTO_CONGRESS", IsOwnOnly = true },
	Deals        = { Name = "AUTO_DEALS", IsOwnOnly = true },
	Buy          = { Name = "AUTO_BUY", IsOwnOnly = true },
	Ask          = { Name = "AUTO_ASK", IsOwnOnly = true, IsKept = true },		-- the sets of switches leave it as it is
	-- The window asks for KeepMoves after every move. An AI with endless moves might never end its turn.
	Moves = { Name = "AUTO_MOVES", IsOwnOnly = true, Start = function(pPlayer) Handlers.RestoreAllMoves({ target = pPlayer:GetID() }); end,
		Stop = function(pPlayer)		-- the spare moves go
			for _, pUnit in pPlayer:GetUnits():Members() do
				local extra = pUnit:GetMovementMovesRemaining() - pUnit:GetMaxMoves();
				if extra > 0 then UnitManager.ChangeMovesRemaining(pUnit, -extra); end
			end
			ExposedMembers.CheatStudio.MovesGiven = {};
		end },
};

-- More moves than the unit has by nature, as the game deselects units that have used their last one.
-- The empty message means there is nothing to report.
local SPARE_MOVES = 10;
function Handlers.KeepMoves(params)
	local pUnit = GetUnitFromParams(params);
	if pUnit == nil then return ""; end		-- lost in the fight that used up its moves
	-- Restoring makes the game select the unit anew, which can be seen. So only when it is needed.
	local isSpent = pUnit:GetMovementMovesRemaining() <= 0
		or pUnit.GetAttacksRemaining == nil or pUnit:GetAttacksRemaining() <= 0
		or (pUnit.HasMovedIntoZOC ~= nil and pUnit:HasMovedIntoZOC());
	if isSpent then RefreshUnit(pUnit); end
	local spare = GameInfo.Units[pUnit:GetType()].Domain ~= "DOMAIN_AIR" and SPARE_MOVES or 0;
	local missing = pUnit:GetMaxMoves() + spare - pUnit:GetMovementMovesRemaining();
	if missing > 0 then UnitManager.ChangeMovesRemaining(pUnit, missing); end
	ExposedMembers.CheatStudio.MovesGiven[params.unitID] = pUnit:GetMovementMovesRemaining();
	return "";
end
local function IsSwitchedOn(playerID, key)
	local pPlayer = Players[playerID];
	return pPlayer ~= nil and pPlayer:GetProperty("CheatStudio_Auto_" .. key) == 1;
end

function Handlers.SetSwitch(params)
	local def = Switches[params.key];
	if def == nil then return nil, T("E_UNKNOWN"); end
	if def.IsOwnOnly and params.target ~= Game.GetLocalPlayer() then return nil, T("E_OWN_ONLY"); end
	Players[params.target]:SetProperty("CheatStudio_Auto_" .. params.key, params.on);
	if (params.key == "Faith" or params.key == "Loyalty") and params.on == 1 then def.Run(Players[params.target]); end
	if def.Start ~= nil and params.on == 1 then def.Start(Players[params.target]); end
	if def.Stop ~= nil and params.on ~= 1 then def.Stop(Players[params.target]); end
	ExposedMembers.CheatStudio.SwitchSeq = ExposedMembers.CheatStudio.SwitchSeq + 1;		-- CheatStudio_Auto.lua looks again
	local owner = params.target ~= Game.GetLocalPlayer() and CivName(params.target) .. ": " or "";
	return owner .. T(params.on == 1 and "M_ON" or "M_OFF", T(def.Name));
end

-- All switches at once: those named in keys, separated by commas, go on and the others off
function Handlers.SetSwitches(params)
	if params.target ~= Game.GetLocalPlayer() then return nil, T("E_OWN_ONLY"); end
	for key, def in pairs(Switches) do
		local isOn = string.find("," .. params.keys .. ",", "," .. key .. ",", 1, true) ~= nil;
		if not def.IsKept and isOn ~= IsSwitchedOn(params.target, key) then Handlers.SetSwitch({ target = params.target, key = key, on = isOn and 1 or 0 }); end
	end
	print("CheatStudio: switches now on: " .. params.keys);
	return T("M_PRESET");
end

-- The goal the automatic choices lean towards.
-- What each civilization is best at. Those not listed are good at a bit of everything.
local STRENGTHS = {
	SCIENCE = "KOREA,BABYLON_STK,MAYA,ARABIA,AUSTRALIA,SCOTLAND,NETHERLANDS,GERMANY",
	CULTURE = "GREECE,FRANCE,AMERICA,BRAZIL,CHINA,ETHIOPIA,EGYPT,PERSIA,ENGLAND",
	FAITH = "INDIA,SPAIN,RUSSIA,KHMER,BYZANTIUM,POLAND,INDONESIA,MALI",
	DIPLOMACY = "CANADA,SWEDEN,HUNGARY,GEORGIA,CREE,PORTUGAL,PHOENICIA",
	WAR = "AZTEC,SCYTHIA,ZULU,MONGOLIA,MACEDON,NORWAY,OTTOMAN,GAUL,GRAN_COLOMBIA,SUMERIA,NUBIA,VIETNAM,JAPAN,ROME,MAPUCHE",
};

local function GetStrength(playerID)
	local civilization = string.gsub(PlayerConfigurations[playerID]:GetCivilizationTypeName(), "^CIVILIZATION_", "");
	for goal, list in pairs(STRENGTHS) do
		if string.find("," .. list .. ",", "," .. civilization .. ",", 1, true) then return goal; end
	end
	return "NONE";
end

local function GetGoal(playerID, isPlain)
	local goal = Players[playerID]:GetProperty("CheatStudio_Goal") or "NONE";
	if isPlain and goal == "LEADER" then return GetStrength(playerID); end
	return goal;
end

function Handlers.SetGoal(params)
	if params.target ~= Game.GetLocalPlayer() then return nil, T("E_OWN_ONLY"); end
	Players[params.target]:SetProperty("CheatStudio_Goal", params.goal);
	ExposedMembers.CheatStudio.SwitchSeq = ExposedMembers.CheatStudio.SwitchSeq + 1;
	return T("M_GOAL");
end

-- Cities the automatic choices leave alone
local function IsCityLeftOut(playerID, cityID) return Players[playerID]:GetProperty("CheatStudio_LeftOut_" .. cityID) == 1; end

function Handlers.LeaveCityOut(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if params.owner ~= Game.GetLocalPlayer() then return nil, T("E_OWN_ONLY"); end
	Players[params.owner]:SetProperty("CheatStudio_LeftOut_" .. params.cityID, params.on);
	ExposedMembers.CheatStudio.SwitchSeq = ExposedMembers.CheatStudio.SwitchSeq + 1;
	return Locale.Lookup(pCity:GetName()) .. ": " .. T(params.on == 1 and "M_ON" or "M_OFF", T("LEAVE_OUT"));
end

-- For CheatStudio_Auto.lua, without a message
function Handlers.AutoGold(params)
	Players[params.target]:GetTreasury():ChangeGoldBalance(params.amount);
	return "";
end

function Handlers.AutoMoves(params)
	local pUnit = GetUnitFromParams(params);
	if pUnit ~= nil then RefreshUsedUnit(pUnit); end
	return "";
end

-- The interface also checks the kind of game. Here only the humans at other computers count: each runs the
-- cheats itself, and with a second one they could end up with different games.
local function HasOtherHumans()
	if not GameConfiguration.IsAnyMultiplayer() or ExposedMembers.CheatStudio_IsHotseat then return false; end
	local count = 0;
	for _, playerID in ipairs(PlayerManager.GetAliveMajorIDs()) do
		if Players[playerID]:IsHuman() then count = count + 1; end
	end
	return count > 1;
end

local function OnTurnStarted(playerID)
	if HasOtherHumans() then return; end
	for key, def in pairs(Switches) do
		if def.Run ~= nil and IsSwitchedOn(playerID, key) then
			print("CheatStudio: automatic: " .. key .. " for player " .. playerID);
			def.Run(Players[playerID]);
		end
	end
end

-- ===========================================================================
-- Dispatch
-- ===========================================================================
local function Report(isOk, message, command)
	if isOk and message == "" then return; end
	local kShared = ExposedMembers.CheatStudio;
	kShared.Ok = isOk;
	kShared.Message = message;
	kShared.Seq = (kShared.Seq or 0) + 1;
	print("CheatStudio: " .. (isOk and "OK: " or "FAILED: ") .. tostring(command) .. ": " .. tostring(message));
end

function OnCheatStudioCommand(ePlayer, params)
	if HasOtherHumans() then Report(false, T("E_HUMANS"), params.command); return; end
	local handler = Handlers[params.command];
	if handler == nil then
		print("CheatStudio: Error, unknown command " .. tostring(params.command));
		Report(false, T("E_ERROR"), params.command);
		return;
	end
	if pcall == nil then
		local message, reason = handler(params);
		Report(message ~= nil, message or reason, params.command);
		return;
	end
	local ran, message, reason = pcall(handler, params);
	if not ran then
		print("CheatStudio: Error in " .. params.command .. ": " .. tostring(message));
		Report(false, T("E_ERROR"), params.command);
	else
		Report(message ~= nil, message or reason, params.command);
	end
end

if ExposedMembers.CheatStudio == nil then ExposedMembers.CheatStudio = {}; end
ExposedMembers.CheatStudio.SwitchSeq = 0;
ExposedMembers.CheatStudio.Did = {};			-- player ID -> what the automatic choices did, newest first
ExposedMembers.CheatStudio.MovesGiven = {};		-- unit ID -> moves after the last KeepMoves

-- The interface's own copy follows changes made by a script late, and for techs not at all
-- within a turn, so the window asks here whether something is complete or built.
ExposedMembers.CheatStudio.IsOwned = function(kind, playerID, index, cityID)
	local pPlayer = Players[playerID];
	if pPlayer == nil then return false; end
	if Research[kind] ~= nil then return Research[kind].Has(pPlayer, index); end
	if Govern[kind] ~= nil then return Govern[kind].Has(pPlayer:GetCulture(), GameInfo[Govern[kind].Table][index]); end
	local pCity = pPlayer:GetCities():FindID(cityID);
	if pCity == nil then return false; end
	if kind == "District" then return pCity:GetDistricts():HasDistrict(index); end
	return pCity:GetBuildings():HasBuilding(index);
end
ExposedMembers.CheatStudio.IsBoosted = function(kind, playerID, index) return Research.IsBoosted(kind, Players[playerID], index); end
-- The window can be behind with names given by a script
ExposedMembers.CheatStudio.GetUnitName = function(playerID, unitID) return UnitManager.GetUnit(playerID, unitID):GetName(); end
ExposedMembers.CheatStudio.GetRelation = GetRelation;
ExposedMembers.CheatStudio.GetClaimedPeople = GetClaimedPeople;
ExposedMembers.CheatStudio.GetDisasterTiles = GetDisasterTiles;
ExposedMembers.CheatStudio.IsSwitchedOn = IsSwitchedOn;
ExposedMembers.CheatStudio.GetGoal = GetGoal;
ExposedMembers.CheatStudio.IsCityLeftOut = IsCityLeftOut;
ExposedMembers.CheatStudio.DealingWith = nil;		-- a talk that was open when a save was loaded
ExposedMembers.CheatStudio.GetReligions = Faith.GetWorld;
ExposedMembers.CheatStudio.GetMainReligion = function(playerID) return FindReligionForPlayer(Players[playerID]); end
ExposedMembers.CheatStudio.GetFollowers = function(cityOwner, cityID, playerID, religion)
	local result = { City = 0, Population = 0, Total = 0 };
	for _, pCity in Players[playerID]:GetCities():Members() do
		result.Total = result.Total + pCity:GetReligion():GetNumFollowers(religion);
	end
	local pCity = Players[cityOwner] ~= nil and Players[cityOwner]:GetCities():FindID(cityID) or nil;
	if pCity ~= nil then
		result.City, result.Population = pCity:GetReligion():GetNumFollowers(religion), pCity:GetPopulation();
		result.IsMain = pCity:GetReligion():GetMajorityReligion() == religion;
	end
	return result;
end
GameEvents.PlayerTurnStarted.Add(OnTurnStarted);
GameEvents.CheatStudio_Command.Add(OnCheatStudioCommand);
print("CheatStudio: gameplay script loaded");
