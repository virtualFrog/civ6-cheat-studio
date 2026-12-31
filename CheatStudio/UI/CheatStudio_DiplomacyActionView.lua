-- The game's own leader screen. It stays closed while "Trade luxuries" asks a leader for a price; every other talk
-- opens it as always, also a deal that the same leader offers at that moment.
include("DiplomacyActionView_Expansion2");

local BASE_OnDiplomacyStatement = OnDiplomacyStatement;
function OnDiplomacyStatement(from, to, values, ...)
	local kShared = ExposedMembers.CheatStudio;
	local with = kShared ~= nil and kShared.DealingWith or nil;
	if with ~= nil and (from == with or to == with) and values ~= nil and DiplomacyManager.GetKeyName(values.StatementType) == "MAKE_DEAL" then
		local info = DiplomacyManager.GetSessionInfo(values.SessionID);
		if info == nil or info.FromPlayer == nil or info.FromPlayer == Game.GetLocalPlayer() then return; end
	end
	return BASE_OnDiplomacyStatement(from, to, values, ...);
end
ExposedMembers.CheatStudio_QuietTalks = true;