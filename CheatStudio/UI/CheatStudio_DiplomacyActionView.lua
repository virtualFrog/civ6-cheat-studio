-- The game's own leader screen. It stays closed while "Trade luxuries" asks a leader for a price; every other talk
-- opens it as always, also a deal that the same leader offers at that moment.
include("DiplomacyActionView_Expansion2");

local AFTERWARDS, GIVE_UP = 3, 60;		-- seconds: for answers in a talk just closed, and for one that never came
-- Talks asked for by CheatStudio_Auto.lua. One may come when it has stopped waiting. Shown then, it would put a trade
-- window in front of the player that nobody closes, so it is closed here.
local function IsOurTalk(from, to, session)
	local kTalks, me = ExposedMembers.CheatStudio_Talks, Game.GetLocalPlayer();
	if kTalks == nil or (from ~= me and to ~= me) then return false; end
	local state = kTalks.Sessions[session];
	if state == true or (state ~= nil and os.clock() - state < AFTERWARDS) then return true; end
	local with = from == me and to or from;
	local since = kTalks.Late[with];
	if since == nil then return false; end
	kTalks.Late[with] = nil;
	if os.clock() - since > GIVE_UP then return false; end
	kTalks.Sessions[session] = os.clock();
	print("closing a talk with player " .. with .. " that came too late");
	DiplomacyManager.CloseSession(session);
	return true;
end

-- The game can deliver a statement long after the talk was closed. A trade window for it would have no way out: its
-- "Nevermind" only closes talks that are still open.
local function IsOver(session)
	return session ~= ms_ActiveSessionID and not DiplomacyManager.IsSessionIDOpen(session);
end

local BASE_OnDiplomacyStatement = OnDiplomacyStatement;
function OnDiplomacyStatement(from, to, values, ...)
	if values ~= nil and DiplomacyManager.GetKeyName(values.StatementType) == "MAKE_DEAL" then
		if IsOver(values.SessionID) then
			print("a trade that is already over stays hidden, player " .. tostring(from) .. " to " .. tostring(to));
			return;
		end
		local info = DiplomacyManager.GetSessionInfo(values.SessionID);
		if info == nil or info.FromPlayer == nil or info.FromPlayer == Game.GetLocalPlayer() then
			local kShared = ExposedMembers.CheatStudio;
			local with = kShared ~= nil and kShared.DealingWith or nil;
			if IsOurTalk(from, to, values.SessionID) or (with ~= nil and (from == with or to == with)) then return; end
		end
	end
	return BASE_OnDiplomacyStatement(from, to, values, ...);
end
-- A way out if the leader is ever left without any buttons: Escape closes the screen
local BASE_CloseFocusedState = CloseFocusedState;
function CloseFocusedState(...)
	ValidateActiveSession();
	if ms_ActiveSessionID == nil and Controls.OverviewContainer:IsHidden() and Controls.ConversationContainer:IsHidden()
		and Controls.VoiceoverTextContainer:IsHidden() then
		Close();
		return;
	end
	return BASE_CloseFocusedState(...);
end

ExposedMembers.CheatStudio_QuietTalks = true;
