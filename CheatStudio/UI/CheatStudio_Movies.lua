-- Cheat Studio: what our versions of the game's windows share.
-- Keeps the big windows of the game closed while "Skip movies" is on.
-- Each of them is loaded as always and then calls CheatStudio_Follow with its own name.
include("CheatStudio_Allowed");

local function IsSkipped()
	local ran, isOn = pcall(function() return CheatStudio_IsAllowed() and ExposedMembers.CheatStudio.IsSwitchedOn(Game.GetLocalPlayer(), "Movies"); end);
	return ran and isOn == true;
end

-- For the choices that Auto Empire makes itself when it is on
function CheatStudio_IsOn(key)
	local ran, isOn = pcall(function()
		return CheatStudio_IsAllowed() and not Modding.IsModActive("6f2f0c3e-51f4-4b0b-9a53-8d0c7e1ab942")
			and not (AutoplayManager ~= nil and AutoplayManager.IsActive()) and ExposedMembers.CheatStudio.IsSwitchedOn(Game.GetLocalPlayer(), key);
	end);
	return ran and isOn == true;
end

function CheatStudio_Remember(text)
	local all, me = ExposedMembers.CheatStudio.Did, Game.GetLocalPlayer();
	local did = all[me] or {};
	all[me] = did;
	table.insert(did, 1, Game.GetCurrentGameTurn() .. ": " .. text);
	did[31] = nil;
end

local function Unless(base) return function(...) if not IsSkipped() then return base(...); end end; end

-- For a function that already listens to an event of the game
local function Swap(event, base, new)
	if base == nil then return; end
	event.Remove(base);
	event.Add(new or Unless(base));
end

-- The result of a mission goes to the list of recent actions instead
local function RememberMission(playerID, missionID)
	if playerID ~= Game.GetLocalPlayer() then return; end
	local mission = Players[playerID]:GetDiplomacy():GetMission(playerID, missionID);
	if mission == nil or mission == 0 then return; end
	local row = GameInfo.UnitOperations[mission.Operation];
	local outcome = GetMissionOutcomeDetails(mission);
	if row == nil or outcome == nil or outcome.Description == nil or row.Hash == UnitOperationTypes.SPY_COUNTERSPY then return; end
	CheatStudio_Remember(Locale.Lookup(row.Description) .. ", " .. outcome.Description);
end

local WINDOWS = {
	WonderBuiltPopup = function() Swap(Events.WonderCompleted, OnWonderCompleted); end,
	NaturalWonderPopup = function() Swap(Events.NaturalWonderRevealed, OnNaturalWonderRevealed); end,
	ProjectBuiltPopup = function() Swap(Events.CityProjectCompletedNarrative, OnProjectComplete); end,
	RockBandMoviePopup = function() Swap(Events.PostTourismBomb, OnRockBandConcert); end,
	NaturalDisasterPopup = function() if ShowRandomEvent ~= nil then ShowRandomEvent = Unless(ShowRandomEvent); end end,
	EraCompletePopup = function() if StartEraShow ~= nil then StartEraShow = Unless(StartEraShow); end end,
	GreatWorkShowcase = function() if DisplayGreatWorkCreated ~= nil then DisplayGreatWorkCreated = Unless(DisplayGreatWorkCreated); end end,
	EspionagePopup = function()
		local base = OnSpyMissionCompleted;
		Swap(Events.SpyMissionCompleted, base, function(playerID, missionID, ...)
			if not IsSkipped() then return base(playerID, missionID, ...); end
			local ran, message = pcall(RememberMission, playerID, missionID);
			if not ran then print("ERROR in SpyMissionCompleted: " .. tostring(message)); end
		end);
	end,
};
function CheatStudio_Follow(name) WINDOWS[name](); end
