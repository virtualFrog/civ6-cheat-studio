-- The game's own welcome to the congress. Nobody has to be welcomed while "World Congress" votes by itself,
-- so CheatStudio_Auto.lua goes on to the next window instead.
include("WorldCongressIntro");
include("CheatStudio_Movies");

local BASE_OnOpen = OnOpen;
function OnOpen(...)
	if CheatStudio_IsOn("Congress") then return; end
	return BASE_OnOpen(...);
end