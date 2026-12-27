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
local function GetUnitFromParams(params)
	local pUnit = UnitManager.GetUnit(params.owner, params.unitID);
	if pUnit == nil then return nil, "Select one of your units first."; end
	return pUnit;
end

local function GetCityFromParams(params)
	local pPlayer = Players[params.owner];
	local pCity = pPlayer and pPlayer:GetCities():FindID(params.cityID) or nil;
	if pCity == nil then return nil, "Select one of your cities first."; end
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
		or kUnitDef.ReligiousStrength > 0;
end

-- Returns nil when the unit may be created on the plot, otherwise the reason.
local function GetSpawnProblem(kUnitDef, pPlot)
	local isBase = pPlot:IsCity();
	if kUnitDef.Domain == "DOMAIN_AIR" then
		if not isBase then return "Aircraft can only be placed on a city center."; end
		return nil;
	end
	if kUnitDef.MakeTradeRoute or kUnitDef.Spy then
		if not isBase then return UnitName(kUnitDef) .. " can only be placed on a city center."; end
		return nil;
	end
	if pPlot:IsImpassable() then return "That tile is impassable."; end
	if kUnitDef.Domain == "DOMAIN_SEA" then
		if not pPlot:IsWater() and not (isBase and pPlot:IsCoastalLand()) then
			return "Ships need a water tile or a coastal city.";
		end
	elseif pPlot:IsWater() then
		return "Land units need a land tile.";
	end
	return nil;
end

local function CollectUnitIDs(pPlayer)
	local ids = {};
	for _, pUnit in pPlayer:GetUnits():Members() do
		ids[pUnit:GetID()] = true;
	end
	return ids;
end

-- Creates one unit and returns it. Occupied tiles fall back to a neighbour.
local function CreateUnit(iPlayer, kUnitDef, iX, iY)
	local pPlayer = Players[iPlayer];
	local before = CollectUnitIDs(pPlayer);
	local kOccupants = Units.GetUnitsInPlot(Map.GetPlot(iX, iY));
	if kOccupants ~= nil and #kOccupants > 0 then
		UnitManager.InitUnitValidAdjacentHex(iPlayer, kUnitDef.UnitType, iX, iY, 1);
	else
		UnitManager.InitUnit(iPlayer, kUnitDef.UnitType, iX, iY);
	end
	for _, pUnit in pPlayer:GetUnits():Members() do
		if not before[pUnit:GetID()] then return pUnit; end
	end
	return nil;
end

local function HealCity(pCity)
	-- Gameplay scripts cannot list a city's districts, so look them up tile by tile
	local pDistricts = pCity:GetDistricts();
	local function HealAt(iX, iY)
		local pDistrict = pDistricts:GetDistrictAtLocation(iX, iY);
		if pDistrict == nil then return; end
		pDistrict:SetDamage(DefenseTypes.DISTRICT_GARRISON, 0);
		pDistrict:SetDamage(DefenseTypes.DISTRICT_OUTER, 0);
	end
	HealAt(pCity:GetX(), pCity:GetY());
	for _, pPlot in ipairs(Map.GetNeighborPlots(pCity:GetX(), pCity:GetY(), 3)) do
		local kDistrict = GameInfo.Districts[pPlot:GetDistrictType()];
		if kDistrict ~= nil and not kDistrict.CityCenter and kDistrict.HitPoints > 0 then
			HealAt(pPlot:GetX(), pPlot:GetY());
		end
	end
end

-- ===========================================================================
-- Units
-- ===========================================================================
function Handlers.SpawnUnit(params)
	local kUnitDef = GameInfo.Units[params.unitType];
	local pPlayer = Players[params.target];
	if kUnitDef == nil or pPlayer == nil then return nil, "Unknown unit or player."; end

	local iX, iY = params.x, params.y;
	if iX == nil then
		local pCapital = pPlayer:GetCities():GetCapitalCity();
		if pCapital == nil then return nil, "That player has no capital. Use Place on map instead."; end
		iX, iY = pCapital:GetX(), pCapital:GetY();
	end
	local pPlot = Map.GetPlot(iX, iY);
	if pPlot == nil then return nil, "That is not a valid tile."; end

	local problem = GetSpawnProblem(kUnitDef, pPlot);
	if problem ~= nil then return nil, problem; end

	local eReligion = nil;
	if NeedsReligion(kUnitDef) then
		eReligion = params.religion or FindReligionForPlayer(pPlayer);
		if eReligion == nil then
			return nil, UnitName(kUnitDef) .. " needs a religion, and that player has none.";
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
	if created == 0 then return nil, "No room for " .. UnitName(kUnitDef) .. " there."; end
	return "Spawned " .. created .. " x " .. UnitName(kUnitDef) .. ".";
end

function Handlers.HealUnit(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	pUnit:SetDamage(0);
	return "Unit healed.";
end

function Handlers.RestoreMoves(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	UnitManager.RestoreMovement(pUnit);
	UnitManager.RestoreUnitAttacks(pUnit);
	return "Moves and attacks restored.";
end

function Handlers.AddMoves(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	UnitManager.ChangeMovesRemaining(pUnit, params.amount);
	return "Added " .. params.amount .. " moves for this turn.";
end

function Handlers.LevelUp(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	local pExperience = pUnit:GetExperience();
	local needed = pExperience:GetExperienceForNextLevel() - pExperience:GetExperiencePoints();
	if needed <= 0 then return nil, "This unit already has a promotion waiting, or cannot earn one."; end
	pExperience:ChangeExperience(needed);
	UnitManager.ChangeMovesRemaining(pUnit, 1);	-- a unit without moves cannot take its promotion
	return "Unit can now be promoted.";
end

function Handlers.SetFormation(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	if not CanFormUp(GameInfo.Units[pUnit:GetType()]) then
		return nil, "Only land and naval combat units can form up.";
	end
	pUnit:SetMilitaryFormation(params.formation == 2 and FORMATION_ARMY or FORMATION_CORPS);
	return "Formation changed.";
end

function Handlers.DuplicateUnit(params)
	local pUnit, err = GetUnitFromParams(params);
	if pUnit == nil then return nil, err; end
	local kUnitDef = GameInfo.Units[pUnit:GetType()];
	for row in GameInfo.GreatPersonClasses() do
		if row.UnitType == kUnitDef.UnitType then return nil, "Great People cannot be duplicated."; end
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
	return "Unit removed.";
end

function Handlers.HealAllUnits(params)
	local n = 0;
	for _, pUnit in Players[params.target]:GetUnits():Members() do
		if pUnit:GetDamage() > 0 then
			pUnit:SetDamage(0);
			n = n + 1;
		end
	end
	return "Healed " .. n .. " damaged units.";
end

function Handlers.RestoreAllMoves(params)
	local n = 0;
	for _, pUnit in Players[params.target]:GetUnits():Members() do
		UnitManager.RestoreMovement(pUnit);
		UnitManager.RestoreUnitAttacks(pUnit);
		n = n + 1;
	end
	return "Restored moves for " .. n .. " units.";
end

-- ===========================================================================
-- Resources
-- ===========================================================================
function Handlers.AddResource(params)
	local kResource = GameInfo.Resources[params.resourceType];
	if kResource == nil then return nil, "Unknown resource."; end
	Players[params.target]:GetResources():ChangeResourceAmount(kResource.Index, params.amount);
	return "Added " .. params.amount .. " " .. Locale.Lookup(kResource.Name) .. " (up to the stockpile limit).";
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
	return "Added " .. params.amount .. " each of " .. n .. " resources (up to the stockpile limit).";
end

function Handlers.PlaceResource(params)
	local kResource = GameInfo.Resources[params.resourceType];
	local pPlot = Map.GetPlot(params.x, params.y);
	if kResource == nil or pPlot == nil then return nil, "Unknown resource or tile."; end
	if pPlot:IsCity() or pPlot:GetDistrictType() ~= -1 or pPlot:GetWonderType() ~= -1 then
		return nil, "Resources cannot be placed under a city, district or wonder.";
	end
	if pPlot:IsNaturalWonder() or pPlot:IsImpassable() then
		return nil, "Resources cannot be placed on that tile.";
	end
	if pPlot:GetImprovementType() ~= -1 then
		return nil, "That tile already has an improvement.";
	end
	if pPlot:IsWater() and kResource.SeaFrequency == 0 then
		return nil, Locale.Lookup(kResource.Name) .. " needs a land tile.";
	end
	if not pPlot:IsWater() and kResource.SeaFrequency > 0 and kResource.Frequency == 0 then
		return nil, Locale.Lookup(kResource.Name) .. " needs a water tile.";
	end
	ResourceBuilder.SetResourceType(pPlot, kResource.Index, 1);
	return "Placed " .. Locale.Lookup(kResource.Name) .. ".";
end

-- ===========================================================================
-- Empire
-- ===========================================================================
local EmpireChange = {
	Gold      = function(pPlayer, n) pPlayer:GetTreasury():ChangeGoldBalance(n); end,
	Faith     = function(pPlayer, n) pPlayer:GetReligion():ChangeFaithBalance(n); end,
	Favor     = function(pPlayer, n) pPlayer:GetDiplomacy():ChangeFavor(n); end,
	Envoys    = function(pPlayer, n) pPlayer:GetInfluence():ChangeTokensToGive(n); end,
	Governors = function(pPlayer, n) pPlayer:GetGovernors():ChangeGovernorPoints(n); end,
	EraScore  = function(pPlayer, n) Game.GetEras():ChangePlayerEraScore(pPlayer:GetID(), n); end,
};

function Handlers.Empire(params)
	EmpireChange[params.kind](Players[params.target], params.amount);
	if params.amount < 0 then return "Took away " .. -params.amount .. " " .. params.label .. "."; end
	return "Added " .. params.amount .. " " .. params.label .. ".";
end

function Handlers.GreatPeople(params)
	local kClass = GameInfo.GreatPersonClasses[params.classType];
	if kClass == nil then return nil, "Unknown Great Person type."; end
	Players[params.target]:GetGreatPeoplePoints():ChangePointsTotal(kClass.Index, params.amount);
	return "Added " .. params.amount .. " " .. Locale.Lookup(kClass.Name) .. " points.";
end

function Handlers.FinishTech(params)
	Players[params.target]:GetTechs():ChangeCurrentResearchProgress(params.amount);
	return "Finished " .. Locale.Lookup(GameInfo.Technologies[params.index].Name) .. ".";
end

function Handlers.FinishCivic(params)
	Players[params.target]:GetCulture():ChangeCurrentCulturalProgress(params.amount);
	return "Finished " .. Locale.Lookup(GameInfo.Civics[params.index].Name) .. ".";
end

function Handlers.RevealMap(params)
	PlayersVisibility[params.target]:RevealAllPlots();
	return "Map revealed.";
end

-- Switches between the player's own view and the observer's, which has no fog
function Handlers.ToggleObserver(params)
	if Game.GetLocalObserver() == PlayerTypes.OBSERVER then
		PlayerManager.SetLocalObserverTo(params.owner);
		return "Back to your own view.";
	end
	PlayerManager.SetLocalObserverTo(PlayerTypes.OBSERVER);
	return "Showing the whole map.";
end

function Handlers.HealAllCities(params)
	for _, pCity in Players[params.target]:GetCities():Members() do
		HealCity(pCity);
	end
	return "All cities and walls repaired.";
end

-- ===========================================================================
-- Selected city
-- ===========================================================================
function Handlers.HealCity(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	HealCity(pCity);
	return "City and walls repaired.";
end

function Handlers.FinishProduction(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	pCity:GetBuildQueue():FinishProgress();
	return "Production finished.";
end

function Handlers.AddPopulation(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if pCity:GetPopulation() + params.amount < 1 then return nil, "A city needs at least 1 population."; end
	pCity:ChangePopulation(params.amount);
	return "Population is now " .. pCity:GetPopulation() .. ".";
end

function Handlers.FullLoyalty(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if pCity.ChangeLoyalty == nil then return nil, "Loyalty needs Rise and Fall or Gathering Storm."; end
	pCity:ChangeLoyalty(100);
	return "Loyalty restored.";
end

local function IsCapital(pCity)
	local pCapital = Players[pCity:GetOwner()]:GetCities():GetCapitalCity();
	return pCapital ~= nil and pCapital:GetID() == pCity:GetID();
end

function Handlers.FreeCity(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if IsCapital(pCity) then return nil, "A capital cannot become a free city."; end
	if CityManager.TransferCityToFreeCities == nil then return nil, "Free cities need Rise and Fall or Gathering Storm."; end
	local name = Locale.Lookup(pCity:GetName());
	CityManager.TransferCityToFreeCities(pCity);
	return name .. " is now a free city.";
end

function Handlers.RazeCity(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	if IsCapital(pCity) then return nil, "A capital cannot be razed."; end
	local name = Locale.Lookup(pCity:GetName());
	Cities.DestroyCity(pCity);
	if GetCityFromParams(params) ~= nil then return nil, "The game did not raze " .. name .. "."; end
	return "Razed " .. name .. ".";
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
	if row == nil then return nil, "Unknown tech or civic."; end
	local list = {};
	if params.chain == 1 then
		CollectChain(def, params.typeName, list, {});
	else
		list = { params.typeName };
	end
	local n = Learn(def, Players[params.target], list);
	local name = Locale.Lookup(row.Name);
	if n == 0 then return nil, name .. " is already complete."; end
	if n == 1 then return "Completed " .. name .. "."; end
	return "Completed " .. name .. " and " .. (n - 1) .. " before it.";
end

function Handlers.ForgetResearch(params)
	local def = Research[params.kind];
	local row = GameInfo[def.Table][params.typeName];
	if row == nil then return nil, "Unknown tech or civic."; end
	local pPlayer = Players[params.target];
	local name = Locale.Lookup(row.Name);
	if not def.Has(pPlayer, row.Index) then return nil, name .. " is not complete yet."; end
	def.Set(pPlayer, row.Index, false);
	return "Removed " .. name .. ".";
end

function Handlers.LearnAll(params)
	local def = Research[params.kind];
	local list = {};
	for row in GameInfo[def.Table]() do
		if not row.Repeatable then table.insert(list, row[def.Type]); end
	end
	local n = Learn(def, Players[params.target], list);
	return "Completed " .. n .. (params.kind == "Tech" and " techs." or " civics.");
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
	if pPlot:IsCity() then return "That tile is a city center."; end
	if pPlot:GetWonderType() ~= -1 then return "That tile has a wonder."; end
	if pPlot:GetDistrictType() ~= -1 then return "That tile has a district."; end
	if pPlot:IsNaturalWonder() then return "Natural wonders cannot be changed."; end
	local kFeature = GameInfo.Features[pPlot:GetFeatureType()];
	if kFeature ~= nil and kFeature.FeatureType == "FEATURE_VOLCANO" then return "Volcanoes cannot be changed."; end
	return nil;
end

-- Checks shared by districts and wonders
local function GetBuildSiteProblem(pCity, pPlot)
	local reason = GetProtectedReason(pPlot);
	if reason ~= nil then return reason; end
	if pPlot:GetOwner() ~= pCity:GetOwner() then return "Pick a tile inside your borders."; end
	if Map.GetPlotDistance(pCity:GetX(), pCity:GetY(), pPlot:GetX(), pPlot:GetY()) > 3 then
		return "Pick a tile within 3 tiles of " .. Locale.Lookup(pCity:GetName()) .. ".";
	end
	if pPlot:IsImpassable() then return "That tile is impassable."; end
	return nil;
end

function Handlers.AddBuilding(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kBuilding = GameInfo.Buildings[params.buildingType];
	if kBuilding == nil then return nil, "Unknown building."; end
	local name = Locale.Lookup(kBuilding.Name);
	if pCity:GetBuildings():HasBuilding(kBuilding.Index) then return nil, "The city already has " .. name .. "."; end
	if kBuilding.PrereqDistrict ~= nil and FindDistrict(pCity, kBuilding.PrereqDistrict) == nil then
		return nil, name .. " needs this district first: " .. Locale.Lookup(GameInfo.Districts[kBuilding.PrereqDistrict].Name) .. ".";
	end
	pCity:GetBuildQueue():CreateIncompleteBuilding(kBuilding.Index, 100);
	if not pCity:GetBuildings():HasBuilding(kBuilding.Index) then
		return nil, "The game did not accept " .. name .. " in this city.";
	end
	return "Added " .. name .. ".";
end

function Handlers.RemoveBuilding(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kBuilding = GameInfo.Buildings[params.buildingType];
	if kBuilding == nil then return nil, "Unknown building."; end
	if kBuilding.IsWonder then return nil, "Wonders cannot be removed."; end
	local name = Locale.Lookup(kBuilding.Name);
	if not pCity:GetBuildings():HasBuilding(kBuilding.Index) then return nil, "The city does not have " .. name .. "."; end
	pCity:GetBuildings():RemoveBuilding(kBuilding.Index);
	pCity:GetBuildQueue():RemoveBuilding(kBuilding.Index);
	return "Removed " .. name .. ".";
end

function Handlers.PlaceWonder(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kBuilding = GameInfo.Buildings[params.buildingType];
	local pPlot = Map.GetPlot(params.x, params.y);
	if kBuilding == nil or pPlot == nil then return nil, "Unknown wonder or tile."; end
	local name = Locale.Lookup(kBuilding.Name);
	for _, iPlayer in ipairs(PlayerManager.GetAliveIDs()) do
		for _, pOther in Players[iPlayer]:GetCities():Members() do
			if pOther:GetBuildings():HasBuilding(kBuilding.Index) then return nil, name .. " already exists."; end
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
	if needsWater and not pPlot:IsWater() then return nil, name .. " needs a water tile."; end
	if needsLand and pPlot:IsWater() then return nil, name .. " needs a land tile."; end
	pCity:GetBuildQueue():CreateIncompleteBuilding(kBuilding.Index, pPlot:GetIndex(), 100);
	if not pCity:GetBuildings():HasBuilding(kBuilding.Index) then
		return nil, "The game did not accept " .. name .. " there.";
	end
	return "Built " .. name .. ".";
end

function Handlers.PlaceDistrict(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kDistrict = GameInfo.Districts[params.districtType];
	local pPlot = Map.GetPlot(params.x, params.y);
	if kDistrict == nil or pPlot == nil then return nil, "Unknown district or tile."; end
	local name = Locale.Lookup(kDistrict.Name);
	if kDistrict.OnePerCity and FindDistrict(pCity, kDistrict.DistrictType) ~= nil then
		return nil, "The city already has this district: " .. name .. ".";
	end
	local problem = GetBuildSiteProblem(pCity, pPlot);
	if problem ~= nil then return nil, problem; end
	if kDistrict.Coast and not pPlot:IsWater() then return nil, name .. " needs a coast tile."; end
	if not kDistrict.Coast and pPlot:IsWater() then return nil, name .. " needs a land tile."; end
	if kDistrict.Aqueduct and Map.GetPlotDistance(pCity:GetX(), pCity:GetY(), pPlot:GetX(), pPlot:GetY()) > 1 then
		return nil, name .. " must touch the city center.";
	end
	if kDistrict.DistrictType == "DISTRICT_DAM" then
		local kFeature = GameInfo.Features[pPlot:GetFeatureType()];
		if kFeature == nil or string.find(kFeature.FeatureType, "FLOODPLAINS", 1, true) == nil then
			return nil, name .. " needs a floodplains tile.";
		end
	end
	pCity:GetBuildQueue():CreateIncompleteDistrict(kDistrict.Index, pPlot:GetIndex(), 100);
	if pPlot:GetDistrictType() ~= kDistrict.Index then
		return nil, "The game did not accept " .. name .. " there.";
	end
	return "Built " .. name .. ".";
end

function Handlers.RemoveDistrict(params)
	local pCity, err = GetCityFromParams(params);
	if pCity == nil then return nil, err; end
	local kDistrict = GameInfo.Districts[params.districtType];
	if kDistrict == nil then return nil, "Unknown district."; end
	local name = Locale.Lookup(kDistrict.Name);
	if not pCity:GetDistricts():HasDistrict(kDistrict.Index) then return nil, "The city does not have this district: " .. name .. "."; end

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
	return "Removed " .. name .. " and its buildings.";
end

-- ===========================================================================
-- Map editing. Each edit returns a message, or nil plus a reason.
-- ===========================================================================
local Edits = {};

function Edits.Feature(pPlot, typeName)
	local row = GameInfo.Features[typeName];
	local name = Locale.Lookup(row.Name);
	if pPlot:GetImprovementType() ~= -1 then return nil, "Erase the improvement first."; end
	if pPlot:GetFeatureType() == row.Index then return nil, "That tile already has " .. name .. "."; end
	local isValid, hasRows = IsTerrainIn("Feature_ValidTerrains", "FeatureType", typeName, pPlot);
	if hasRows and not isValid then return nil, name .. " cannot grow on this terrain."; end
	if not hasRows and (pPlot:IsWater() or pPlot:IsImpassable()) then return nil, name .. " needs an open land tile."; end
	if row.RequiresRiver and not pPlot:IsRiver() then return nil, name .. " needs a tile next to a river."; end
	if row.Impassable then
		local kUnits = Units.GetUnitsInPlot(pPlot);
		if kUnits ~= nil and #kUnits > 0 then return nil, "Move the units off that tile first."; end
	end
	TerrainBuilder.SetFeatureType(pPlot, row.Index);
	return "Placed " .. name .. ".";
end

function Edits.Terrain(pPlot, typeName)
	local row = GameInfo.Terrains[typeName];
	-- Turning mountains or water into land breaks the AI's map data
	if pPlot:IsWater() or pPlot:IsMountain() then return nil, "Only flat land and hills can be changed."; end
	if pPlot:GetTerrainType() == row.Index then return nil, "That tile is already " .. Locale.Lookup(row.Name) .. "."; end
	if pPlot:GetImprovementType() ~= -1 then return nil, "Erase the improvement first."; end
	if pPlot:GetFeatureType() ~= -1 then return nil, "Erase the feature first."; end
	if pPlot:GetResourceType() ~= -1 then return nil, "Erase the resource first."; end
	TerrainBuilder.SetTerrainType(pPlot, row.Index);
	return "Changed to " .. Locale.Lookup(row.Name) .. ".";
end

function Edits.Improvement(pPlot, typeName)
	local row = GameInfo.Improvements[typeName];
	local name = Locale.Lookup(row.Name);
	if pPlot:GetImprovementType() ~= -1 then return nil, "Erase the old improvement first."; end
	if not ImprovementBuilder.CanHaveImprovement(pPlot, row.Index, -1) then
		return nil, name .. " does not fit this tile's terrain, feature or resource.";
	end
	ImprovementBuilder.SetImprovementType(pPlot, row.Index, pPlot:GetOwner());
	return "Built " .. name .. ".";
end

function Edits.Route(pPlot, typeName)
	if pPlot:IsWater() or pPlot:IsImpassable() then return nil, "Roads need an open land tile."; end
	RouteBuilder.SetRouteType(pPlot, GameInfo.Routes[typeName].Index);
	return "Built " .. Locale.Lookup(GameInfo.Routes[typeName].Name) .. ".";
end

function Edits.EraseFeature(pPlot)
	if pPlot:GetFeatureType() == -1 then return nil, "There is no feature on that tile."; end
	TerrainBuilder.SetFeatureType(pPlot, -1);
	return "Feature erased.";
end

function Edits.EraseImprovement(pPlot)
	if pPlot:GetImprovementType() == -1 then return nil, "There is no improvement on that tile."; end
	ImprovementBuilder.SetImprovementType(pPlot, -1);
	return "Improvement erased.";
end

function Edits.EraseResource(pPlot)
	if pPlot:GetResourceType() == -1 then return nil, "There is no resource on that tile."; end
	if pPlot:GetImprovementType() ~= -1 then return nil, "Erase the improvement first."; end
	ResourceBuilder.SetResourceType(pPlot, -1, 0);
	return "Resource erased.";
end

function Edits.EraseRoute(pPlot)
	if pPlot.GetRouteType ~= nil and pPlot:GetRouteType() == -1 then return nil, "There is no road on that tile."; end
	RouteBuilder.SetRouteType(pPlot, RouteTypes.NONE);
	return "Road erased.";
end

function Edits.Repair(pPlot)
	if pPlot:GetImprovementType() == -1 then return nil, "There is no improvement on that tile."; end
	ImprovementBuilder.SetImprovementPillaged(pPlot, false);
	return "Improvement repaired.";
end

-- Units may stand anywhere, so these skip the protected tile check
local ANY_TILE = { EraseUnits = true };

function Edits.EraseUnits(pPlot)
	local doomed = {};
	for _, pUnit in ipairs(Units.GetUnitsInPlot(pPlot) or {}) do table.insert(doomed, pUnit); end
	if #doomed == 0 then return nil, "There are no units on that tile."; end
	for _, pUnit in ipairs(doomed) do UnitManager.Kill(pUnit, false); end
	return "Removed " .. #doomed .. (#doomed == 1 and " unit." or " units.");
end

function Handlers.EditTile(params)
	local pPlot = Map.GetPlot(params.x, params.y);
	if pPlot == nil then return nil, "That is not a valid tile."; end
	if not ANY_TILE[params.edit] then
		local reason = GetProtectedReason(pPlot);
		if reason ~= nil then return nil, reason; end
	end
	return Edits[params.edit](pPlot, params.typeName);
end

-- ===========================================================================
-- Dispatch
-- ===========================================================================
local function Report(isOk, message)
	local kShared = ExposedMembers.CheatStudio;
	kShared.Ok = isOk;
	kShared.Message = message;
	kShared.Seq = (kShared.Seq or 0) + 1;
	print("CheatStudio: " .. (isOk and "OK: " or "FAILED: ") .. tostring(message));
end

function OnCheatStudioCommand(ePlayer, params)
	local handler = Handlers[params.command];
	if handler == nil then
		Report(false, "Unknown command: " .. tostring(params.command));
		return;
	end
	if pcall == nil then
		local message, reason = handler(params);
		Report(message ~= nil, message or reason);
		return;
	end
	local ran, message, reason = pcall(handler, params);
	if not ran then
		Report(false, "Error in " .. params.command .. ": " .. tostring(message));
	else
		Report(message ~= nil, message or reason);
	end
end

if ExposedMembers.CheatStudio == nil then ExposedMembers.CheatStudio = {}; end
GameEvents.CheatStudio_Command.Add(OnCheatStudioCommand);
print("CheatStudio: gameplay script loaded");
