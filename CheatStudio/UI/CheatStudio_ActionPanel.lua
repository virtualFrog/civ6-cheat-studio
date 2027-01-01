-- The game's own button for the next turn. "Auto End Turn" looks whether anything is left to do whenever a choice was
-- made. The automatic choices are all made in the first moment of a turn, so it would end before the player sees it.
-- While they are on, the turn is ended by CheatStudio_Auto.lua instead, which waits a little.
include("ActionPanel_Expansion2");

local BASE_AllowAutoEndTurn_Expansion = AllowAutoEndTurn_Expansion;
function AllowAutoEndTurn_Expansion()
	local endsTurn = ExposedMembers.CheatStudio_EndsTurn;
	if endsTurn ~= nil then
		local ran, isOurs = pcall(endsTurn);
		if ran and isOurs == true then return false; end
	end
	return BASE_AllowAutoEndTurn_Expansion();
end