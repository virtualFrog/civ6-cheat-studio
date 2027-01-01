-- Cheat Studio: in which games it works. Single-player, hotseat, and LAN games where everyone else is a bot.
-- With other humans on a LAN every computer would have to come to the same result, which the cheats are not made for.
function CheatStudio_IsAllowed()
	if not GameConfiguration.IsAnyMultiplayer() or GameConfiguration.IsHotseat() then return true; end
	return GameConfiguration.IsLANMultiplayer() and #GameConfiguration.GetHumanPlayerIDs() <= 1;
end

-- Hotseat: the screen between two players is up. The game is paused then, and the next one may not be there yet.
function CheatStudio_IsHandingOver()
	if not GameConfiguration.IsHotseat() then return false; end
	local screen = ContextPtr:LookUpControl("/InGame/PlayerChange");
	return screen ~= nil and not screen:IsHidden();
end
