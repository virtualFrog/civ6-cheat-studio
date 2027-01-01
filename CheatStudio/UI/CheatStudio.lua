-- Cheat Studio: the window, the quick bar, map placement and hotkeys.
-- Nothing here changes the game directly. Every cheat goes through Send(),
-- which asks the gameplay script to do the work.
--
-- Every tab works the same way: it supplies a list of items (shown as hex
-- tiles), the options for the slip, and the actions for the picked item.

-- The game allows about 200 variables at the top level of a file and refuses to load it beyond that.
-- What only one section needs goes in a "do -- Name" block. The tests count.

include("InstanceManager");
include("CheatStudio_Allowed");

local ICON_SIZES	= { 50, 64, 42, 38, 40, 32 };	-- spy missions only come in 40, Civilopedia chapters in 32
local DOCK_SIZES	= { 38, 32, 45, 42, 50 };
local COLUMNS		= 6;
local TILE_W		= 104;
local TILE_H		= 120;
local HEADING_H	= 36;
local TRAY_H		= 502;		-- visible height of the tray
local FILTERS_W	= 456;		-- room for the filters next to the search box
local STEP_X		= 102;
local STEP_Y		= 89;		-- three quarters of a hex, so rows interlock
local MAX_ACTIONS	= 7;

-- Order of the paints in CheatStudio_Tiles.dds
local CLAY, OCEAN, SLATE, PLAINS, VIOLET, GRASS, COAST = 0, 1, 2, 3, 4, 5, 6;

local LIGHT_TEXT	= UI.GetColorValueFromHexLiteral(0xFFB2DCF0);	-- ABGR
local DARK_TEXT		= UI.GetColorValueFromHexLiteral(0xFF081424);
local NAME_TEXT		= UI.GetColorValueFromHexLiteral(0xFFE8F8FF);
local DIM_TEXT		= UI.GetColorValueFromHexLiteral(0xFF8EB6CD);

local Tabs			= {};		-- key -> definition, see the tab sections below
local TAB_ORDER		= { "Units", "Resources", "Research", "City", "Map", "Empire", "Religion", "Diplomacy" };

local m_tab			= "Units";
local m_pool		= {};		-- tile instances, reused by every tab
local m_headings	= {};		-- era headings, reused like the tiles
local m_options		= {};		-- key -> { Inst, Chips }
local m_primary		= nil;
local m_secondary	= {};
local m_actions		= {};		-- what the slip's buttons currently do

local m_target		= -1;
local m_cityOwner	= -1;
local m_cityID		= -1;
local m_formation	= 0;		-- 0 single, 1 corps, 2 army
local m_count		= 1;
local m_amount		= 10;
local m_chain		= 0;		-- 1 also completes what comes before

local m_isAttached		= false;
local m_isPlacing		= false;
local m_placeCommand	= nil;	-- function(x, y) while placing
local m_placeOnce		= false;
local m_lastSeq			= nil;
local m_confirmDelete	= false;
local m_deleteButton	= nil;
local m_isDocked		= true;		-- show the menu in the World Tracker
local m_isFolded		= false;
local m_tracker			= nil;		-- the World Tracker's stack, once found
local m_status			= { "", true };
local m_confirmAction	= nil;		-- slip action waiting for its second click
local m_isBarOff		= false;	-- the player hid the quick bar
local m_windowX			= 0;
local m_windowY			= 0;
local m_drag			= nil;		-- window position minus mouse position while dragging
local m_reopenAfter		= false;	-- the window made room for an animation
local m_afterSave		= nil;		-- { Do, Turn }: a big cheat waiting for the game to be saved
local UnitFaith			= {};		-- Target, Religion: chosen for religious units
local m_savedTurn		= -1;		-- the turn of the last save, as one per turn is enough
local Autoplay			= { Max = 200, IsOn = false, Scenes = 0 };	-- see Autoplay below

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

local function Try(fn)
	local ok, value = pcall(fn);
	if ok then return value; end
	return nil;
end

-- Kept with the saved game
local function SaveSetting(key, isOn)
	Try(function() GameConfiguration.SetValue("CheatStudio_" .. key, isOn and 1 or 0); end);
end

local function LoadSetting(key, default)
	local value = Try(function() return GameConfiguration.GetValue("CheatStudio_" .. key); end);
	if value == nil then return default; end
	return value == 1;
end

local function SetStatus(message, isOk)
	m_status = { message, isOk };
	local color = isOk and "StatGoodCS" or "StatBadCS";
	for _, label in ipairs({ Controls.StatusLabel, Controls.PlacingStatus, Controls.DockStatus }) do
		label:SetText(message);
		label:SetColorByName(color);
	end
end

local function Send(command, params)
	if Game.GetLocalPlayer() < 0 then return; end	-- the AI is playing
	if not CheatStudio_IsAllowed() then SetStatus(T("E_HUMANS"), false); return; end
	params = params or {};
	params.command = command;
	params.OnStart = "CheatStudio_Command";
	print("sending " .. command .. (params.owner ~= nil and ", city of player " .. params.owner or ""));
	UI.RequestPlayerOperation(Game.GetLocalPlayer(), PlayerOperations.EXECUTE_SCRIPT, params);
end

-- Saves the game, then does something big. Saving takes a moment, so the cheat waits for the
-- game to report that it is done, or the save would already contain it.
-- One save per turn is enough, and the names go round, so there are never more than a few per civilization.
local function SaveThen(fn, isAlways)
	local turn = Game.GetCurrentGameTurn();
	if not LoadSetting("SaveFirst", true) or (turn == m_savedTurn and not isAlways) then fn(); return; end
	local SAVE_SLOTS = 5;
	local last = tonumber(Try(function() return GameConfiguration.GetValue("CheatStudio_SaveSlot"); end)) or 0;
	local slot = last % SAVE_SLOTS + 1;
	Try(function() GameConfiguration.SetValue("CheatStudio_SaveSlot", slot); end);
	local civ = Locale.Lookup(PlayerConfigurations[Game.GetLocalPlayer()]:GetCivilizationShortDescription());
	m_afterSave = { Do = fn, Turn = turn };
	SetStatus(T("SAVING"), true);
	local isAsked = pcall(function()
		Network.SaveGame({
			Name = "Cheat Studio " .. string.gsub(civ, "[^%w \128-\255]", "") .. " " .. slot,
			Location = SaveLocations.LOCAL_STORAGE,
			Type = Network.GetGameConfigurationSaveType(),
			IsAutosave = false,
			IsQuicksave = false,
		});
	end);
	if not isAsked then
		m_afterSave = nil;
		SetStatus(T("E_SAVE"), false);
	end
end

-- Also comes for the game's own saves. A cheat left over from an earlier turn is dropped.
local function OnSaveComplete()
	local waiting = m_afterSave;
	m_afterSave = nil;
	if waiting ~= nil and waiting.Turn == Game.GetCurrentGameTurn() then
		m_savedTurn = waiting.Turn;
		waiting.Do();
	end
end

local function AskIsSwitchedOn(key)
	if key == "Save" then return LoadSetting("SaveFirst", true); end
	return Try(function() return ExposedMembers.CheatStudio.IsSwitchedOn(m_target, key); end) or false;
end

-- Whether something is complete or built, straight from the gameplay script. Its answer is
-- right at once, while the interface's own may stay out of date. nil when there is no answer.
local function AskIsOwned(kind, playerID, index, cityID)
	return Try(function() return ExposedMembers.CheatStudio.IsOwned(kind, playerID, index, cityID); end);
end

local function OnClick(button, fn)
	button:RegisterCallback(Mouse.eLClick, function()
		UI.PlaySound("Play_UI_Click");
		fn();
	end);
end

-- Translations differ in length, so text that is too wide for its place gets smaller type
local m_isSmall = {};
local function SetFitted(label, text, width, size)
	if m_isSmall[label] then label:SetFontSize(size); m_isSmall[label] = nil; end
	label:SetText(text);
	for smaller = size - 2, size - 4, -2 do
		if label:GetSizeX() <= width then return; end
		label:SetFontSize(smaller);
		m_isSmall[label] = true;
	end
end

-- Names on tiles wrap between words. One long word would break in the middle, which shows as a second
-- line when it stands alone, so such names get smaller type. Chinese, Japanese and Korean may break anywhere.
local function SetTileName(label, item)
	if item.SizedName ~= item.Name then
		local LONG, SMALLEST = 11, 8;
		item.SizedName, item.NameSize = item.Name, 12;
		local longest = "";
		for word in string.gmatch(item.Name, "[^ %-]+") do
			if #word > #longest then longest = word; end
		end
		if #longest >= LONG and not string.find(longest, "[\227-\237]") then
			label:SetFontSize(12);
			label:SetText("I");
			local line = label:GetSizeY();
			label:SetText(longest);
			while item.NameSize > SMALLEST and label:GetSizeY() > line * 1.5 * item.NameSize / 12 do
				item.NameSize = item.NameSize - 1;
				label:SetFontSize(item.NameSize);
			end
		end
	end
	label:SetFontSize(item.NameSize);
	label:SetText(item.Name);
end

local function SetIcon(control, names, sizes)
	for _, name in ipairs(names or {}) do
		for _, size in ipairs(sizes or ICON_SIZES) do
			local x, y, sheet = IconManager:FindIconAtlas(name, size);
			if sheet ~= nil and sheet ~= "" then
				control:SetSizeVal(size, size);
				control:SetTexture(x, y, sheet);
				control:SetHide(false);
				return;
			end
		end
	end
	control:SetHide(true);
end

-- The first items of the Empire tab have their own pictures in CheatStudio_Empire.dds
local EMPIRE_ART		= { Gold = 0, Faith = 1, Favor = 2, Envoys = 3, Governors = 4, EraScore = 5 };
local EMPIRE_ART_SIZE	= 48;
-- The game has one icon for all governments, so these have a sheet of their own
local GOVERNMENT_ART	= { GOVERNMENT_CHIEFDOM = 0, GOVERNMENT_AUTOCRACY = 1, GOVERNMENT_OLIGARCHY = 2, GOVERNMENT_CLASSICAL_REPUBLIC = 3,
	GOVERNMENT_MONARCHY = 4, GOVERNMENT_THEOCRACY = 5, GOVERNMENT_MERCHANT_REPUBLIC = 6, GOVERNMENT_FASCISM = 7, GOVERNMENT_COMMUNISM = 8,
	GOVERNMENT_DEMOCRACY = 9, GOVERNMENT_CORPORATE_LIBERTARIANISM = 10, GOVERNMENT_DIGITAL_DEMOCRACY = 11, GOVERNMENT_SYNTHETIC_TECHNOCRACY = 12 };

local function SetItemIcon(control, item)
	if item.Texture ~= nil then
		control:SetSizeVal(64, 64);
		control:SetTexture(0, 0, item.Texture);
		control:SetHide(false);
		return;
	end
	local government = GOVERNMENT_ART[item.TypeName or ""];
	local art = government or EMPIRE_ART[item.Art or item.Kind or ""];
	if art == nil then SetIcon(control, item.Icons, item.IconSizes); return; end
	control:SetSizeVal(EMPIRE_ART_SIZE, EMPIRE_ART_SIZE);
	control:SetTexture(EMPIRE_ART_SIZE * art, 0, government ~= nil and "CheatStudio_Governments.dds" or "CheatStudio_Empire.dds");
	control:SetHide(false);
end

-- Looks for items that belong to an era. Row is the row in CheatStudio_TilesEra.dds.
local PAST			= { Row = 0, Icon = 0.55, Text = DIM_TEXT };
local NOW			= { Row = 1, Icon = 1, Text = NAME_TEXT };
local FUTURE		= { Row = 2, Icon = 0.8, Text = LIGHT_TEXT };
local ANY_ERA		= { Icon = 1, Text = NAME_TEXT };

local function SetPaint(control, paint, look)
	if look ~= nil and look.Row ~= nil then
		control:SetTexture(TILE_W * paint, TILE_H * look.Row, "CheatStudio_TilesEra.dds");
	else
		control:SetTexture(TILE_W * paint, 0, "CheatStudio_Tiles.dds");
	end
end

-- The era the world is in, which is what the game announces. Without expansions, the player's own.
local function GetEraNow()
	local kEra = Try(function()
		if Game.GetEras ~= nil then return GameInfo.Eras[Game.GetEras():GetCurrentEra()]; end
		return GameInfo.Eras[Players[Game.GetLocalPlayer()]:GetEra()];
	end);
	return kEra ~= nil and kEra.ChronologyIndex or nil;
end

local function GetLook(item, eraNow)
	local section = item.Section;
	if section == nil or section.Order == 0 or eraNow == nil then return ANY_ERA; end
	if section.Order < eraNow then return PAST; end
	return section.Order == eraNow and NOW or FUTURE;
end

local function CanFormUp(kUnit)
	return kUnit ~= nil and (kUnit.FormationClass == "FORMATION_CLASS_LAND_COMBAT"
		or kUnit.FormationClass == "FORMATION_CLASS_NAVAL");
end

local function FormationName(kUnit, formation)
	if formation == 0 or not CanFormUp(kUnit) then return ""; end
	local isNaval = kUnit.Domain == "DOMAIN_SEA";
	if formation == 1 then return T(isNaval and "FLEET" or "CORPS"); end
	return T(isNaval and "ARMADA" or "ARMY");
end

local function WithFormation(name, kUnit, formation)
	local suffix = FormationName(kUnit, formation);
	return suffix ~= "" and name .. " " .. suffix or name;
end

local function PlayerName(playerID)
	local name = Locale.Lookup(PlayerConfigurations[playerID]:GetCivilizationShortDescription());
	if playerID == Game.GetLocalPlayer() then return T("PLAYER_YOU", name); end
	return name;
end

local function MakeItem(name, group, paint, icons, row, kind)
	return { Name = name, Search = Locale.ToLower(name), Group = group, Paint = paint, Icons = icons, Row = row, Kind = kind };
end

local function SortByName(items)
	table.sort(items, function(a, b) return Locale.Compare(a.Name, b.Name) == -1; end);
	return items;
end

local function Picked()
	return Tabs[m_tab].Pick;
end

-- ===========================================================================
-- Chips: a row of buttons where one is active
-- ===========================================================================
local function SetMarked(inst, isMarked, isQuiet)
	inst.Marker:SetHide(not isMarked);
	if isQuiet then
		inst.Text:SetColor(isMarked and LIGHT_TEXT or DIM_TEXT);
	else
		inst.Text:SetColor(isMarked and DARK_TEXT or LIGHT_TEXT);
	end
end

-- A chip is at least minWidth wide, and wider when its text needs it
local function SetChipText(inst, text, minWidth)
	if minWidth >= 200 then
		SetFitted(inst.Text, text, 188, 14);
		inst.Button:SetSizeX(minWidth);
	else
		inst.Text:SetText(text);
		inst.Button:SetSizeX(math.max(minWidth, inst.Text:GetSizeX() + inst.Pad));
	end
end

-- The filters share one line with the search box, so long translations get smaller type,
-- and lose their colour marks when that is not enough
local function FitFilters(chips, entries)
	local total = 4 * (#entries - 1);
	for _, entry in ipairs(entries) do total = total + chips.Items[entry[1]].Button:GetSizeX(); end
	if total <= FILTERS_W then return; end
	for _, entry in ipairs(entries) do
		local inst = chips.Items[entry[1]];
		inst.Text:SetFontSize(12);
		inst.Button:SetSizeX(inst.Text:GetSizeX() + (entry[5] ~= nil and 25 or 12));
	end
	total = 4 * (#entries - 1);
	for _, entry in ipairs(entries) do total = total + chips.Items[entry[1]].Button:GetSizeX(); end
	if total <= FILTERS_W then return; end
	for _, entry in ipairs(entries) do
		local inst = chips.Items[entry[1]];
		inst.Pip:SetHide(true);
		inst.Button:SetSizeX(inst.Text:GetSizeX() + 10);
	end
end

-- entries: { { Key, Label, Width, ToolTip } }, for filters { { Key, Label, Width, nil, Paint } }
local function BuildChips(stack, entries, onSelect, isFilter)
	local chips = { Items = {} };
	function chips.Select(key)
		for itemKey, inst in pairs(chips.Items) do SetMarked(inst, itemKey == key, isFilter); end
	end
	for _, entry in ipairs(entries) do
		local inst = {};
		ContextPtr:BuildInstanceForControl(isFilter and "FilterInstance" or "ChipInstance", inst, stack);
		if isFilter then
			inst.Pip:SetHide(entry[5] == nil);
			if entry[5] ~= nil then inst.Pip:SetTexture(14 * entry[5], 0, "CheatStudio_Pips.dds"); end
		end
		inst.Pad = isFilter and (entry[5] ~= nil and 31 or 16) or 12;
		SetChipText(inst, entry[2], entry[3]);
		inst.Button:SetToolTipString(entry[4] or "");
		OnClick(inst.Button, function() onSelect(entry[1]); end);
		chips.Items[entry[1]] = inst;
	end
	if isFilter then FitFilters(chips, entries); end
	chips.Select(nil);
	stack:CalculateSize();
	return chips;
end

-- ===========================================================================
-- The slip
-- ===========================================================================
local function SetAction(inst, action)
	inst.Button:SetHide(action == nil);
	if action == nil then return; end
	local isDisabled = action.Enabled == false;
	SetFitted(inst.Text, action.Label, 188, inst == m_primary and 16 or 14);
	inst.Text:SetAlpha(isDisabled and 0.5 or 1);
	inst.Button:SetDisabled(isDisabled);
	inst.Button:SetToolTipString(action.Tip or "");
end

local function RefreshSlip()
	local tab = Tabs[m_tab];
	local item = tab.Pick;

	Controls.PickTile:SetHide(item == nil);
	if item == nil then
		Controls.PickName:SetText(tab.Prompt);
		Controls.PickInfo:SetText("");
	else
		local look = GetLook(item, GetEraNow());
		SetPaint(Controls.PickPaint, item.Paint, look);
		SetItemIcon(Controls.PickIcon, item);
		Controls.PickName:SetText(tab.Title ~= nil and tab.Title(item) or item.Name);
		Controls.PickInfo:SetText(tab.Info(item));
	end

	local wanted = {};
	for _, key in ipairs(item ~= nil and item.Options or tab.Options) do wanted[key] = true; end
	for key, option in pairs(m_options) do
		option.Inst.Group:SetHide(not wanted[key]);
		if wanted[key] then option.Refresh(item); end
		option.Inst.Chips:CalculateSize();
		option.Inst.Group:CalculateSize();
	end
	Controls.OptionStack:CalculateSize();

	-- The first action is the main one and gets the brass button
	m_actions = tab.Actions(item);
	m_confirmAction = nil;
	SetAction(m_primary, m_actions[1]);
	for i, inst in ipairs(m_secondary) do SetAction(inst, m_actions[i + 1]); end
	Controls.ActionStack:CalculateSize();
end

local function AddOption(key, title, entries, onSelect, refresh)
	local inst = {};
	ContextPtr:BuildInstanceForControl("OptionInstance", inst, Controls.OptionStack);
	inst.Title:SetText(title);
	local chips = BuildChips(inst.Chips, entries, function(value)
		onSelect(value);
		RefreshSlip();
	end);
	m_options[key] = { Inst = inst, Chips = chips, Refresh = function(item) refresh(chips, item, inst); end };
	return inst;
end

local function FindCity()
	local pPlayer = Players[m_cityOwner];
	return pPlayer ~= nil and pPlayer:GetCities():FindID(m_cityID) or nil;
end

-- On the tabs that work on a city, the player at the top follows it
local function UseCity(pCity)
	m_cityOwner = pCity ~= nil and pCity:GetOwner() or -1;
	m_cityID = pCity ~= nil and pCity:GetID() or -1;
	if pCity ~= nil and m_cityOwner ~= m_target and (m_tab == "City" or m_tab == "Religion") then
		m_target = m_cityOwner;
		Controls.PlayerPullDown:GetButton():SetText(PlayerName(m_target));
	end
end

-- Choosing a city. Spies only work in the cities of others.
local CityPick = {};
function CityPick.IsSpy()
	local item = Tabs[m_tab].Pick;
	return item ~= nil and item.Kind == "Spy";
end

function CityPick.IsCityState(playerID)
	return not Players[playerID]:IsMajor() and PlayerConfigurations[playerID]:GetCivilizationTypeName() ~= "CIVILIZATION_FREE_CITIES";
end

-- The capital, or any city of a player without one, such as the free cities
function CityPick.GetFirst(playerID)
	local pCities = Players[playerID]:GetCities();
	local pCapital = pCities:GetCapitalCity();
	if pCapital ~= nil then return pCapital; end
	for _, pCity in pCities:Members() do return pCity; end
	return nil;
end

function CityPick.HasTarget() return FindCity() ~= nil and m_cityOwner ~= Game.GetLocalPlayer(); end

function CityPick.Next()
	local owners = { m_target };
	if CityPick.IsSpy() then
		owners = {};
		for _, list in ipairs({ PlayerManager.GetAliveMajorIDs(), PlayerManager.GetAliveMinorIDs() }) do
			for _, playerID in ipairs(list) do
				if playerID ~= Game.GetLocalPlayer() then table.insert(owners, playerID); end
			end
		end
	end
	local cities, current = {}, 0;
	for _, playerID in ipairs(owners) do
		for _, pCity in Players[playerID]:GetCities():Members() do
			table.insert(cities, pCity);
			if m_cityOwner == playerID and pCity:GetID() == m_cityID then current = #cities; end
		end
	end
	UseCity(cities[current % math.max(#cities, 1) + 1]);
	RefreshTiles(true);
end

function CityPick.GetLabel()
	local pCity = FindCity();
	if CityPick.IsSpy() then
		if not CityPick.HasTarget() then return T("E_SPY_OWN"); end
		return Locale.Lookup(pCity:GetName()) .. ", " .. PlayerName(m_cityOwner);
	end
	return pCity ~= nil and Locale.Lookup(pCity:GetName()) or T("NO_CITY");
end

-- Who gets a city that changes its owner. For cities of others that is the player, until another one is chosen.
-- The founder comes first, also when defeated. Then the civilizations, then the city-states.
function CityPick.GetReceiver(isNext)
	local key = m_cityOwner .. " " .. m_cityID;
	if CityPick.ReceiverFor ~= key then
		CityPick.ReceiverFor, CityPick.Receiver = key, Game.GetLocalPlayer();
	end
	local list, current, seen = {}, 1, { [m_cityOwner] = true };
	local function Add(playerID)
		if seen[playerID] or not (Players[playerID]:IsMajor() or CityPick.IsCityState(playerID)) then return; end
		seen[playerID] = true;
		table.insert(list, playerID);
		if playerID == CityPick.Receiver then current = #list; end
	end
	local pCity = FindCity();
	local founder = pCity ~= nil and pCity:GetOriginalOwner() or -1;
	if founder >= 0 and Players[founder] ~= nil then Add(founder); end
	for _, playerID in ipairs(PlayerManager.GetAliveMajorIDs()) do Add(playerID); end
	for _, playerID in ipairs(PlayerManager.GetAliveMinorIDs()) do Add(playerID); end
	if isNext then current = current % math.max(#list, 1) + 1; end
	CityPick.Receiver = list[current];
	return CityPick.Receiver;
end

-- Brings a defeated founder back to life. The game only allows it for cities of the player.
function CityPick.Liberate(pCity, receiver)
	if not CheatStudio_IsAllowed() or receiver ~= pCity:GetOriginalOwner() or Players[receiver]:IsAlive() then return; end
	local params = { [UnitOperationTypes.PARAM_FLAGS] = CityDestroyDirectives.LIBERATE_FOUNDER };
	local isAllowed = pCity:GetOwner() == Game.GetLocalPlayer() and CityManager.CanStartCommand(pCity, CityCommandTypes.DESTROY, params);
	print("liberate for " .. receiver .. ", allowed: " .. tostring(isAllowed));
	if isAllowed then CityManager.RequestCommand(pCity, CityCommandTypes.DESTROY, params); end
end

local function BuildSlip()
	AddOption("Size", T("SIZE"), {
		{ 0, T("SINGLE"), 62 },
		{ 1, T("CORPS"), 65, T("SIZE_CORPS_TIP") },
		{ 2, T("ARMY"), 65, T("SIZE_ARMY_TIP") },
	}, function(value) m_formation = value; end, function(chips, item)
		local canForm = item == nil or CanFormUp(item.Row);
		local isNaval = item ~= nil and item.Row.Domain == "DOMAIN_SEA";
		if not canForm then m_formation = 0; end
		SetChipText(chips.Items[1], T(isNaval and "FLEET" or "CORPS"), 65);
		SetChipText(chips.Items[2], T(isNaval and "ARMADA" or "ARMY"), 65);
		for i = 1, 2 do
			chips.Items[i].Button:SetDisabled(not canForm);
			chips.Items[i].Text:SetAlpha(canForm and 1 or 0.5);
		end
		chips.Select(m_formation);
	end);

	AddOption("Count", T("HOW_MANY"), { { 1, "1", 37 }, { 2, "2", 37 }, { 3, "3", 37 }, { 5, "5", 37 }, { 10, "10", 37 } },
		function(value) m_count = value; end,
		function(chips) chips.Select(m_count); end);

	local amount = AddOption("Amount", T("AMOUNT"), {
		{ 1, "1", 64 }, { 10, "10", 64 }, { 50, "50", 64 }, { 100, "100", 64 }, { 1000, "1000", 64 }, { 10000, "10000", 64 },
	}, function(value) m_amount = value; m_options.Amount.Inst.Edit:ClearString(); end,
		function(chips) chips.Select(m_amount); end);
	amount.TypeBox:SetHide(false);
	amount.Edit:RegisterStringChangedCallback(function()
		local typed = amount.Edit:GetText() or "";
		amount.TypeHint:SetHide(typed ~= "");
		local value = tonumber(typed);
		if value ~= nil and value >= 1 then
			m_amount = math.floor(value);
			RefreshSlip();
		end
	end);

	AddOption("Chain", T("CHAIN"), {
		{ 0, T("CHAIN_ONE"), 200 },
		{ 1, T("CHAIN_ALL"), 200, T("CHAIN_ALL_TIP") },
	}, function(value) m_chain = value; end, function(chips) chips.Select(m_chain); end);

	AddOption("City", T("CITY"), { { "Next", "", 200, T("CITY_NEXT_TIP") } },
		CityPick.Next,
		function(chips) SetChipText(chips.Items.Next, CityPick.GetLabel(), 200); end);

	AddOption("Faith", Locale.Lookup("LOC_UI_RELIGION_TITLE"), { { "Next", "", 200, T("FAITH_NEXT_TIP") } },
		function() UnitFaith.Next(); end,
		function(chips)
			local religion = UnitFaith.Get();
			local name = religion ~= nil and Try(function() return Locale.Lookup(Game.GetReligion():GetName(religion)); end);
			SetFitted(chips.Items.Next.Text, name or T("NOT_FOUNDED"), 188, 14);
		end);

	AddOption("Receiver", T("RECEIVER"), { { "Next", "", 200, T("RECEIVER_TIP") } },
		function() CityPick.GetReceiver(true); end,
		function(chips)
			local playerID = CityPick.GetReceiver();
			SetFitted(chips.Items.Next.Text, playerID ~= nil and PlayerName(playerID) or "", 188, 14);
		end);

	local name = AddOption("Name", T("RENAME"), {}, function() end, function() end);
	name.NameBox:SetHide(false);
	name.NameEdit:RegisterStringChangedCallback(function()
		name.NameHint:SetHide((name.NameEdit:GetText() or "") ~= "");
	end);

	-- A stepper: the middle shows the number, the others change it
	AddOption("Followers", Locale.Lookup("LOC_UI_PEDIA_FOLLOWERS"), { { -5, "-5", 37 }, { -1, "-1", 37 }, { 0, "0", 37 }, { 1, "+1", 37 }, { 5, "+5", 37 } },
		function(value) Tabs.Religion.Step(value); end,
		function(chips, item)
			chips.Select(0);
			SetChipText(chips.Items[0], tostring(Tabs.Religion.GetWanted(item)), 37);
		end);

	m_primary = {};
	ContextPtr:BuildInstanceForControl("PrimaryInstance", m_primary, Controls.ActionStack);
	OnClick(m_primary.Button, function() m_actions[1].Do(); end);
	for i = 2, MAX_ACTIONS do
		local inst = {};
		ContextPtr:BuildInstanceForControl("SecondaryInstance", inst, Controls.ActionStack);
		OnClick(inst.Button, function()
			local action = m_actions[i];
			if action.Confirm ~= nil and m_confirmAction ~= action then
				m_confirmAction = action;
				SetFitted(inst.Text, action.Confirm, 188, 14);
				return;
			end
			action.Do();
		end);
		table.insert(m_secondary, inst);
	end
end

-- ===========================================================================
-- The tile tray
-- ===========================================================================
local function PickItem(item)
	Tabs[m_tab].Pick = item;
	if item.Amount ~= nil then
		m_amount = item.Amount;
		m_options.Amount.Inst.Edit:ClearString();
	end
	for _, tile in ipairs(m_pool) do tile.Inst.Ring:SetHide(tile.Item ~= item); end
	RefreshSlip();
end

local function AddTile()
	local inst = {};
	ContextPtr:BuildInstanceForControl("TileInstance", inst, Controls.TileField);
	local tile = { Inst = inst, Item = nil };
	inst.Button:RegisterCallback(Mouse.eMouseEnter, function() inst.Hover:SetHide(false); end);
	inst.Button:RegisterCallback(Mouse.eMouseExit, function() inst.Hover:SetHide(true); end);
	OnClick(inst.Button, function() PickItem(tile.Item); end);
	table.insert(m_pool, tile);
	return tile;
end

local function ShowHeading(index, section, look, y)
	local inst = m_headings[index];
	if inst == nil then
		inst = {};
		ContextPtr:BuildInstanceForControl("SectionInstance", inst, Controls.TileField);
		m_headings[index] = inst;
	end
	inst.Title:SetText(section.Name);
	inst.Title:SetColor(look == PAST and DIM_TEXT or LIGHT_TEXT);
	inst.Now:SetHide(look ~= NOW);
	inst.Group:SetOffsetVal(0, y);
	inst.Group:SetHide(false);
end

-- Items with a Section are listed under headings and must already be in section order
function RefreshTiles(keepScroll)
	local tab = Tabs[m_tab];
	if tab.Update ~= nil then tab.Update(); end
	local typed = Controls.Search:GetText() or "";
	local needle = Locale.ToLower(typed);
	local eraNow = GetEraNow();
	Controls.SearchHint:SetHide(typed ~= "");
	Controls.SearchClear:SetHide(typed == "");

	local shown, headings = 0, 0;
	local section = nil;
	local top, index = 0, 0;		-- where the current section starts, and how many tiles it has so far
	local nowY = 0;
	local function EndOfSection()
		return index == 0 and top or top + math.ceil(index / COLUMNS) * STEP_Y + 31;
	end
	for _, item in ipairs(tab.Items) do
		-- A favorite is listed twice, except while searching
		if not item.IsHidden and not (item.Heading ~= nil and needle ~= "") and (tab.Filter == "All" or item.Group == tab.Filter)
			and (needle == "" or string.find(item.Search, needle, 1, true) ~= nil) then
			local look = GetLook(item, eraNow);
			if (item.Heading or item.Section) ~= section then
				local y = EndOfSection();
				section = item.Heading or item.Section;
				headings = headings + 1;
				local headingLook = item.Heading == nil and look or ANY_ERA;
				ShowHeading(headings, section, headingLook, y);
				if headingLook == PAST or headingLook == NOW then nowY = y; end	-- the latest era that has come
				top, index = y + HEADING_H, 0;
			end
			shown = shown + 1;
			local tile = m_pool[shown] or AddTile();
			local inst = tile.Inst;
			if tile.Item ~= item or tile.Look ~= look or tile.Paint ~= item.Paint or tile.Name ~= item.Name then
				tile.Item, tile.Look, tile.Paint, tile.Name = item, look, item.Paint, item.Name;
				SetPaint(inst.Paint, item.Paint, look);
				SetItemIcon(inst.Icon, item);
				inst.Icon:SetAlpha(look.Icon);
				SetTileName(inst.Name, item);
				inst.Name:SetColor(look.Text);
				inst.Button:SetToolTipString(item.Name .. (item.Section ~= nil and "[NEWLINE]" .. item.Section.Name or "")
					.. (item.Text ~= nil and "[NEWLINE]" .. item.Text or ""));
			end
			local row = math.floor(index / COLUMNS);
			inst.Tile:SetOffsetVal((index % COLUMNS) * STEP_X + (row % 2) * STEP_X / 2, top + row * STEP_Y);
			index = index + 1;
			local owned = tab.IsOwned ~= nil and Try(function() return tab.IsOwned(item); end) or false;
			inst.Owned:SetHide(not owned);
			inst.Owned:SetTexture(0, 0, owned == "Boosted" and "CheatStudio_Boosted.dds" or "CheatStudio_Owned.dds");
			inst.Ring:SetHide(item ~= tab.Pick);
			inst.Tile:SetHide(false);
		end
	end
	for i = shown + 1, #m_pool do m_pool[i].Inst.Tile:SetHide(true); end
	for i = headings + 1, #m_headings do m_headings[i].Group:SetHide(true); end

	Controls.TilesEmpty:SetHide(shown > 0);
	Controls.TilesEmpty:SetText(typed == "" and T("NOTHING_HERE") or T("NO_MATCH", typed));
	local height = math.max(EndOfSection(), 1);
	Controls.TileField:SetSizeVal(COLUMNS * STEP_X + STEP_X / 2 + 2, height);
	Controls.TileScroll:CalculateSize();
	if not keepScroll then
		-- Start at the current era, or at the top while searching
		local hidden = height - TRAY_H;
		Controls.TileScroll:SetScrollValue((needle == "" and hidden > 0 and not tab.StartsAtTop) and math.min(nowY / hidden, 1) or 0);
	end
end
-- ===========================================================================
-- Click-to-place
-- ===========================================================================
local function IsWindowOpen()
	return not Controls.Window:IsHidden();
end

local function DropFocus()
	Controls.Search:DropFocus();
	m_options.Amount.Inst.Edit:DropFocus();
	m_options.Name.Inst.NameEdit:DropFocus();
end

-- Moving the window by its title strip. Offsets count from the middle of the screen.
local function StopDragging()
	if m_drag == nil then return; end
	m_drag = nil;
	LuaEvents.Tutorial_DisableMapDrag(false);
end

local function OnDragWindow()
	local WINDOW_W, WINDOW_H	= 980, 690;
	local KEEP_W, KEEP_H		= 200, 50;		-- this much of the title strip stays on screen
	local mouseX, mouseY = UIManager:GetMousePos();
	if m_drag == nil then
		m_drag = { X = m_windowX - mouseX, Y = m_windowY - mouseY };
		LuaEvents.Tutorial_DisableMapDrag(true);	-- or the map scrolls along
	end
	local screenW, screenH = UIManager:GetScreenSizeVal();
	local maxX = (screenW + WINDOW_W) / 2 - KEEP_W;
	local minY = math.min((WINDOW_H - screenH) / 2, 0);
	local maxY = (screenH + WINDOW_H) / 2 - KEEP_H;
	m_windowX = math.floor(math.max(-maxX, math.min(maxX, m_drag.X + mouseX)));
	m_windowY = math.floor(math.max(minY, math.min(maxY, m_drag.Y + mouseY)));
	Controls.Window:SetOffsetVal(m_windowX, m_windowY);
end

local function CloseWindow()
	StopDragging();
	DropFocus();
	Controls.Window:SetHide(true);
end

-- Marks tiles the way the game does for airlifts. nil or an empty list takes the marks away.
local function MarkTiles(plots)
	Tabs.City.Marked = plots;
	Try(function()
		local layer = UILens.CreateLensLayerHash("Hex_Coloring_Placement");
		UILens.ToggleLayerOff(layer);
		UILens.ClearLayerHexes(layer);
		if plots == nil or #plots == 0 then return; end
		UILens.ToggleLayerOn(layer);
		UILens.SetLayerHexesArea(layer, Game.GetLocalPlayer(), plots);
	end);
end

-- Moves the camera to the nearest of these tiles, unless one is already in view
local function ShowNearest(plots)
	local IN_VIEW = 7;
	Try(function()
		local x, y = UI.GetPlotCoordFromWorld(UI.GetMapLookAtWorldTarget());
		local nearest, best = nil, nil;
		for _, plotID in ipairs(plots) do
			local pPlot = Map.GetPlotByIndex(plotID);
			local distance = Map.GetPlotDistance(x, y, pPlot:GetX(), pPlot:GetY());
			if best == nil or distance < best then nearest, best = pPlot, distance; end
		end
		if best > IN_VIEW then UI.LookAtPlot(nearest:GetX(), nearest:GetY()); end
	end);
end

local function StopPlacing(reopen)
	if not m_isPlacing then return; end
	m_isPlacing = false;
	m_placeCommand = nil;
	MarkTiles(nil);
	Controls.PlacingBanner:SetHide(true);
	if UI.GetInterfaceMode() == InterfaceModeTypes.WB_SELECT_PLOT then
		UI.SetInterfaceMode(InterfaceModeTypes.SELECTION);
	end
	if reopen and m_placeOnce ~= "FromBar" then OpenWindow(); end		-- the bar works without the window
end

-- plots: the tiles to mark, when only some of them will do
local function StartPlacing(label, command, isOnce, plots)
	CloseWindow();
	UI.DeselectAllUnits();
	UI.DeselectAllCities();
	SetStatus(T(plots ~= nil and "PLACE_MARKED" or isOnce and "PLACE_ONE" or "PLACE_MANY"), true);
	SetFitted(Controls.PlacingLabel, label, 500, 18);
	Controls.PlacingBanner:SetHide(false);
	UI.SetInterfaceMode(InterfaceModeTypes.WB_SELECT_PLOT);
	-- Set last: changing the mode above raises InterfaceModeChanged
	m_placeCommand = command;
	m_placeOnce = isOnce or false;
	m_isPlacing = true;
	if plots ~= nil then
		MarkTiles(plots);
		ShowNearest(plots);
	end
end

-- Autoplay: the AI takes over the player for some turns. Uses the banner for its stop button.
-- A leader who wants to talk just as the player takes over can leave the interface hidden for good,
-- as nobody can answer. So those talks are closed, and the window waits until the player is back.
function Autoplay.Watch()
	Autoplay.Time, Autoplay.NextClose, Autoplay.HasForced = 0, 0, false;
	Autoplay.HandOver(0);
end

function Autoplay.CloseTalks()
	for _, otherID in ipairs(PlayerManager.GetAliveMajorIDs()) do
		if otherID ~= Autoplay.Me then
			Try(function()
				local sessionID = DiplomacyManager.FindOpenSessionID(Autoplay.Me, otherID)
					or DiplomacyManager.FindOpenSessionID(otherID, Autoplay.Me);
				if sessionID == nil then return; end
				print("autoplay: closing a talk with player " .. otherID);
				DiplomacyManager.CloseSession(sessionID);
			end);
		end
	end
end

-- The mod "Prehistoric Era" has a calendar of its own, which depends on when the local player left the
-- Stone Age. The AI plays without a local player, so the top bar then shows a wrong date. This asks that
-- mod's calendar for the date of the player who started autoplay, and puts it there.
-- Kalendae writes dates in its own way, so with that mod the date is left alone.
function Autoplay.HasOwnCalendar()
	if not Autoplay.IsPrehistoric then
		Autoplay.IsPrehistoric = Try(function()
			if not Modding.IsModActive("a5c8e3d1-9b42-4f7e-8a16-2c5d9e0f3b7a") then return false; end
			if Modding.IsModActive("fb013591-1ab0-4527-8224-0c36e2ea35d2") then return false; end
			include("PrehistoricCalendarSupport");
			return PRCalendar.IsPrehistoricStart();
		end) == true;
	end
	return Autoplay.IsPrehistoric;
end

function Autoplay.FixDate()
	if not Autoplay.HasOwnCalendar() then return; end
	Try(function()
		local me = Game.GetLocalPlayer();
		if me < 0 then me = Autoplay.Me; end
		local label = ContextPtr:LookUpControl("/InGame/TopPanel/CurrentDate");
		if me == nil or label == nil then return; end
		local turn = Game.GetCurrentGameTurn();
		if GameCapabilities.HasCapability("CAPABILITY_DISPLAY_NORMALIZED_TURN") then
			turn = turn - GameConfiguration.GetStartTurn() + 1;		-- as the top bar counts
		end
		local date, shown = PRCalendar.MakeYearStr(turn, me), label:GetText();
		if shown == date then return; end
		label:SetText(date);
		print("date corrected on turn " .. turn .. ": " .. tostring(shown) .. " -> " .. date .. ". Player " .. me
			.. ", local " .. Game.GetLocalPlayer() .. ", left the Stone Age on " .. tostring(PRCalendar.GetExitTurn(me)));
	end);
end

-- Called with the seconds since the last call, until everything is in order
function Autoplay.HandOver(seconds)
	Autoplay.Time = Autoplay.Time + seconds;
	local time = Autoplay.Time;
	local isBack = Game.GetLocalPlayer() >= 0;
	if time >= Autoplay.NextClose then
		Autoplay.NextClose = time + 0.5;
		Autoplay.CloseTalks();
		Autoplay.FixDate();
	end
	if Autoplay.Scenes > 0 and time > 3 and not Autoplay.HasForced then
		-- Any large popup makes the game close a talk that is still showing
		Autoplay.HasForced = true;
		print("autoplay: a talk is still open, asking the game to close it");
		LuaEvents.WonderBuiltPopup_Shown();
		LuaEvents.WonderBuiltPopup_Closed();
	end
	if Autoplay.Scenes > 0 and time > 6 then
		local view = ContextPtr:LookUpControl("/InGame/DiplomacyActionView");
		if view == nil or view:IsHidden() then
			print("autoplay: the talk is gone, bringing the interface back");
			LuaEvents.DiplomacyActionView_ShowIngameUI();
		end
	end
	if Autoplay.IsWaiting and isBack and Autoplay.Scenes <= 0 and not CheatStudio_IsHandingOver() then
		Autoplay.IsWaiting = false;
		OpenWindow();
	end
	if time > 3 and Autoplay.Scenes <= 0 and (isBack or Autoplay.IsOn) then Autoplay.Time = nil; end
	if time > 20 then
		print("autoplay: gave up. Player: " .. Game.GetLocalPlayer() .. ", talks: " .. Autoplay.Scenes);
		Autoplay.Time, Autoplay.IsWaiting = nil, false;
	end
end

function Autoplay.OnTalkShown()
	Autoplay.Scenes = Autoplay.Scenes + 1;
	if Autoplay.IsOn then Autoplay.Watch(); Autoplay.KeepWatching(); end
end

function Autoplay.OnTalkClosed()
	Autoplay.Scenes = math.max(Autoplay.Scenes - 1, 0);
end

function Autoplay.OnEnd()
	if not Autoplay.IsOn then return; end
	Autoplay.IsOn = false;
	Autoplay.IsWaiting = true;
	Controls.PlacingBanner:SetHide(true);
	SetFitted(Controls.PlacingDoneText, T("DONE"), 76, 14);
	SetStatus(T("M_AUTOPLAY_OVER"), true);
	print("autoplay over. Player: " .. Game.GetLocalPlayer() .. ", talks: " .. Autoplay.Scenes);
	Autoplay.Watch();
	Autoplay.KeepWatching();
end

function Autoplay.Stop()
	AutoplayManager.SetActive(false);
	Autoplay.OnEnd();
end

-- Counts down in the banner
function Autoplay.ShowTurnsLeft()
	if not Autoplay.IsOn then return; end
	local left = math.max(Autoplay.LastTurn - Game.GetCurrentGameTurn(), 0);
	SetFitted(Controls.PlacingLabel, T("TURNS_LEFT", left), 500, 18);
end

-- Why it cannot run now, if so. Asked before the game is saved for it.
function Autoplay.GetObstacle()
	if AutoplayManager == nil then return T("E_AUTOPLAY"); end
	if not CheatStudio_IsAllowed() then return T("E_HUMANS"); end
	-- The AI would play the turns of the others too
	if GameConfiguration.IsHotseat() and #GameConfiguration.GetHumanPlayerIDs() > 1 then return T("E_AUTOPLAY_HUMANS"); end
end

function Autoplay.Start(turns)
	local me = Game.GetLocalPlayer();
	CloseWindow();
	UI.DeselectAllUnits();
	UI.DeselectAllCities();
	SetStatus(T("AUTO_PLAY_NOTE"), true);
	SetFitted(Controls.PlacingDoneText, T("STOP"), 76, 14);
	Controls.PlacingBanner:SetHide(false);
	Autoplay.IsOn, Autoplay.Me, Autoplay.LastTurn = true, me, Game.GetCurrentGameTurn() + turns;
	Autoplay.ShowTurnsLeft();
	print("autoplay for " .. turns .. " turns");
	AutoplayManager.SetTurns(turns);
	AutoplayManager.SetReturnAsPlayer(me);
	AutoplayManager.SetObserveAsPlayer(me);
	AutoplayManager.SetActive(true);
end
local function OnMapPlotSelected(plotID, edge, isDown, isRightButton)
	if not m_isPlacing or isDown then return; end
	if isRightButton then
		StopPlacing(true);
		return;
	end
	local pPlot = Map.GetPlotByIndex(plotID);
	if pPlot ~= nil then m_placeCommand(pPlot:GetX(), pPlot:GetY()); end
end

local function OnInterfaceModeChanged(eOldMode, eNewMode)
	if m_isPlacing and eNewMode ~= InterfaceModeTypes.WB_SELECT_PLOT then
		if eNewMode == InterfaceModeTypes.CINEMATIC then m_reopenAfter = true; end
		StopPlacing(false);
	end
end

-- The game plays animations for new wonders and the like, and leaders appear for a talk.
-- The window makes room and returns afterwards.
local function OnAnimationShown()
	if not IsWindowOpen() then return; end
	m_reopenAfter = true;
	CloseWindow();
end

local function OnAnimationClosed()
	if not m_reopenAfter then return; end
	m_reopenAfter = false;
	if not IsWindowOpen() then OpenWindow(); end
end

local ANIMATIONS = {
	{ "WonderBuiltPopup_Shown", "WonderBuiltPopup_Closed" },
	{ "NaturalWonderPopup_Shown", "NaturalWonderPopup_Closed" },
	{ "ProjectBuiltPopup_Shown", "ProjectBuiltPopup_Closed" },
	{ "NaturalDisasterPopup_Shown", "NaturalDisasterPopup_Closed" },
	{ "DiplomacyActionView_HideIngameUI", "DiplomacyActionView_ShowIngameUI" },
};

-- ===========================================================================
-- Units tab
-- ===========================================================================
local function UnitGroup(kUnit)
	if kUnit.SpreadCharges > 0 or kUnit.ReligiousStrength > 0 or kUnit.ReligiousHealCharges > 0 then return "Religious", VIOLET; end
	if kUnit.Domain == "DOMAIN_AIR" then return "Air", SLATE; end
	if kUnit.FormationClass == "FORMATION_CLASS_CIVILIAN" then return "Civilian", PLAINS; end
	if kUnit.Domain == "DOMAIN_SEA" then return "Naval", OCEAN; end
	return "Land", CLAY;
end

-- Dates units, buildings and the like by the tech or civic that unlocks them
local function MakeDater()
	local dater = { Any = { Order = 0, Name = T("ANY_ERA") }, First = nil };
	local sections = {};
	for row in GameInfo.Eras() do
		local section = { Order = row.ChronologyIndex, Name = Locale.Lookup(row.Name) };
		sections[row.EraType] = section;
		if dater.First == nil or section.Order < dater.First.Order then dater.First = section; end
	end
	function dater.OfEra(eraType) return sections[eraType]; end
	-- nil when nothing unlocks it
	function dater.OfUnlock(row)
		local kUnlock = GameInfo.Technologies[row.PrereqTech or ""] or GameInfo.Civics[row.PrereqCivic or ""];
		return kUnlock ~= nil and sections[kUnlock.EraType] or nil;
	end
	return dater;
end

local function SortByEra(items)
	local function Order(item) return item.Section ~= nil and item.Section.Order or 0; end
	table.sort(items, function(a, b)
		if Order(a) ~= Order(b) then return Order(a) < Order(b); end
		return Locale.Compare(a.Name, b.Name) == -1;
	end);
	return items;
end

-- Settlers, missionaries, spies and the like never go out of date
local function MakeUnitDater()
	local dater = MakeDater();
	local replaces = {};
	for row in GameInfo.UnitReplaces() do replaces[row.CivUniqueUnitType] = row.ReplacesUnitType; end
	return function(kUnit, group)
		if kUnit.MakeTradeRoute or kUnit.Spy or group == "Religious" then return dater.Any; end
		local section = dater.OfUnlock(kUnit) or dater.OfUnlock(GameInfo.Units[replaces[kUnit.UnitType] or ""] or {});
		if section ~= nil then return section; end
		if group == "Civilian" or kUnit.PurchaseYield == "YIELD_FAITH" then return dater.Any; end
		return dater.First;
	end
end

-- Worship buildings depend on a religion, not an era. Government buildings come with their tier.
local function MakeCityDater()
	local dater = MakeDater();
	local tiers = {};
	Try(function()
		for row in GameInfo.Governments() do
			local section = dater.OfUnlock(row);
			if row.Tier ~= nil and section ~= nil and (tiers[row.Tier] == nil or section.Order < tiers[row.Tier].Order) then
				tiers[row.Tier] = section;
			end
		end
	end);
	return function(row)
		local section = dater.OfUnlock(row) or tiers[row.GovernmentTierRequirement or ""];
		if section ~= nil then return section; end
		return row.PurchaseYield == "YIELD_FAITH" and dater.Any or dater.First;
	end
end

-- Roads name their era, except railroads, which come with a tech
local function MakeRouteDater()
	local dater = MakeDater();
	return function(row)
		local kExtra = GameInfo.Routes_XP2 ~= nil and GameInfo.Routes_XP2[row.RouteType] or nil;
		return dater.OfEra(row.PrereqEra or "") or dater.OfUnlock(kExtra or {}) or dater.First;
	end
end

-- Favorites are listed once more at the top of the tray. Kept with the saved game.
local FAVORITES = { Order = 0, Name = T("FAVORITES") };

local function IsFavorite(item)
	return item.Kind == nil and LoadSetting("Fav_" .. item.Row.UnitType, false);
end

local function ListFavorites(tab)
	tab.AllUnits = tab.AllUnits or tab.Items;
	local items = {};
	for _, item in ipairs(tab.AllUnits) do
		if IsFavorite(item) then
			if item.Copy == nil then
				item.Copy = { Heading = FAVORITES, Original = item };
				for key, value in pairs(item) do
					if key ~= "Copy" then item.Copy[key] = value; end
				end
			end
			table.insert(items, item.Copy);
		end
	end
	tab.StartsAtTop = #items > 0;
	for _, item in ipairs(tab.AllUnits) do table.insert(items, item); end
	tab.Items = items;
end

local function ToggleFavorite(item)
	local isFavorite = not IsFavorite(item);
	SaveSetting("Fav_" .. item.Row.UnitType, isFavorite);
	Tabs.Units.Pick = item.Original or item;
	RefreshTiles(true);
	RefreshSlip();
	SetStatus(T(isFavorite and "M_FAV_ADDED" or "M_FAV_REMOVED", item.Name), true);
end

-- The religion new missionaries and the like get: the one chosen for this player, else the player's main one
function UnitFaith.Get()
	local kShared = ExposedMembers.CheatStudio;
	local list = {};
	Try(function()
		for religion in pairs(kShared.GetReligions().Founder) do table.insert(list, religion); end
	end);
	table.sort(list);
	local chosen = Try(function() return kShared.GetMainReligion(m_target); end) or list[1];
	if UnitFaith.Target == m_target then
		for _, religion in ipairs(list) do
			if religion == UnitFaith.Religion then chosen = religion; end
		end
	end
	return chosen, list;
end

function UnitFaith.Next()
	local chosen, list = UnitFaith.Get();
	local current = 0;
	for i, religion in ipairs(list) do if religion == chosen then current = i; end end
	UnitFaith.Target, UnitFaith.Religion = m_target, list[current % math.max(#list, 1) + 1];
end

local function UnitParams(item, x, y)
	return { religion = item.Row.TrackReligion and UnitFaith.Get() or nil, target = m_target, unitType = item.Row.UnitType, count = m_count, formation = m_formation, x = x, y = y };
end

do -- Units tab
-- The filter "Selected" is about the unit selected on the map: its name, and the promotions of its class
local function AddSelectedItems(items)
	local item = MakeItem(T("RENAME"), "Selected", SLATE, { "ICON_UNITCOMMAND_NAME_UNIT" }, nil, "Rename");
	item.Options = { "Name" };
	table.insert(items, item);
	local promotions = {};
	for row in GameInfo.UnitPromotions() do
		local kClass = GameInfo.UnitPromotionClasses[row.PromotionClass or ""];
		if kClass ~= nil then
			item = MakeItem(Locale.Lookup(row.Name), "Selected", CLAY, { "ICON_UNITCOMMAND_PROMOTE" }, row, "Promotion");
			item.Options, item.Section = {}, { Order = 0, Name = Locale.Lookup(kClass.Name) };
			table.insert(promotions, item);
		end
	end
	table.sort(promotions, function(a, b)
		if a.Row.PromotionClass ~= b.Row.PromotionClass then return a.Row.PromotionClass < b.Row.PromotionClass; end
		if a.Row.Level ~= b.Row.Level then return a.Row.Level < b.Row.Level; end
		return a.Name < b.Name;
	end);
	local section = nil;		-- one heading per class
	for _, promotion in ipairs(promotions) do
		if section == nil or section.Name ~= promotion.Section.Name then section = promotion.Section; end
		promotion.Section = section;
		table.insert(items, promotion);
	end
end

local function HideUnfitting(tab)
	local pUnit = UI.GetHeadSelectedUnit();
	local kUnit = pUnit ~= nil and GameInfo.Units[pUnit:GetUnitType()] or nil;
	for _, item in ipairs(tab.Items) do
		if item.Kind ~= nil then
			item.IsHidden = tab.Filter ~= "Selected" or kUnit == nil
				or (item.Kind == "Promotion" and item.Row.PromotionClass ~= kUnit.PromotionClass);
			if item.IsHidden and tab.Pick == item then tab.Pick = nil; end
		end
	end
end

local function GetSelectedActions(item)
	local pUnit = UI.GetHeadSelectedUnit();
	local function ForUnit(command, extra)
		if pUnit == nil then SetStatus(T("SELECT_UNIT"), false); return; end
		extra.owner, extra.unitID = pUnit:GetOwner(), pUnit:GetID();
		Send(command, extra);
	end
	if item.Kind == "Promotion" then
		return { { Label = T("PROMOTE"), Enabled = pUnit ~= nil, Do = function()
			ForUnit("Promote", { promotionType = item.Row.UnitPromotionType });
		end } };
	end
	return { { Label = T("RENAME"), Enabled = pUnit ~= nil, Do = function()
		local name = m_options.Name.Inst.NameEdit:GetText() or "";
		if name == "" then SetStatus(T("TYPE_NAME"), false); return; end
		-- The game's own command also updates its panels, but it only takes some units
		local canStart = pUnit ~= nil and Try(function() return UnitManager.CanStartCommand(pUnit, UnitCommandTypes.NAME_UNIT, true); end) == true;
		print("rename, by the game itself: " .. tostring(canStart));
		if canStart then
			UnitManager.RequestCommand(pUnit, UnitCommandTypes.NAME_UNIT, { [UnitCommandTypes.PARAM_NAME] = name });
			SetStatus(T("M_RENAMED", name), true);
			return;
		end
		ForUnit("Rename", { name = name });
	end } };
end

Tabs.Units = {
	Label = Locale.Lookup("LOC_PEDIA_UNITS_TITLE"), Hint = T("SEARCH_UNITS"), Prompt = T("PICK_UNIT"), Filter = "All",
	Filters = { { "All", T("ALL"), 40 }, { "Land", T("LAND"), 62, nil, CLAY }, { "Naval", T("NAVAL"), 68, nil, OCEAN }, { "Air", T("AIR"), 52, nil, SLATE },
		{ "Civilian", T("CIVILIAN"), 82, nil, PLAINS }, { "Religious", T("RELIGIOUS"), 90, nil, VIOLET }, { "Selected", T("SELECTED"), 70 } },
	Options = { "Size", "Count" },
	Build = function()
		-- Great People need a named individual behind them, so the plain unit is useless
		local isGreatPerson = {};
		for row in GameInfo.GreatPersonClasses() do isGreatPerson[row.UnitType] = true; end
		local GetSection = MakeUnitDater();
		local items = {};
		for row in GameInfo.Units() do
			if not isGreatPerson[row.UnitType] then
				local group, paint = UnitGroup(row);
				local item = MakeItem(Locale.Lookup(row.Name), group, paint,
					{ "ICON_" .. row.UnitType .. "_PORTRAIT", "ICON_" .. row.UnitType }, row);
				item.Section = GetSection(row, group);
				if row.TrackReligion then item.Options = { "Count", "Faith" }; end
				table.insert(items, item);
			end
		end
		SortByEra(items);
		AddSelectedItems(items);
		return items;
	end,
	Update = function()
		ListFavorites(Tabs.Units);
		HideUnfitting(Tabs.Units);
	end,
	IsOwned = function(item)
		return item.Kind == "Promotion" and UI.GetHeadSelectedUnit():GetExperience():HasPromotion(item.Row.Index);
	end,
	Title = function(item) return WithFormation(item.Name, item.Row, m_formation); end,
	Info = function(item)
		if item.Kind == "Promotion" then return Locale.Lookup(item.Row.Description); end
		if item.Kind == "Rename" then return T("RENAME_TIP"); end
		local row = item.Row;
		local text = T("STAT_MOVES", row.BaseMoves);
		if row.Combat > 0 then text = T("STAT_COMBAT", row.Combat) .. ", " .. text; end
		if row.RangedCombat > 0 then text = text .. "[NEWLINE]" .. T("STAT_RANGED", row.RangedCombat); end
		if row.Bombard > 0 then text = text .. "[NEWLINE]" .. T("STAT_BOMBARD", row.Bombard); end
		return item.Section.Name .. "[NEWLINE]" .. text;
	end,
	Actions = function(item)
		if item ~= nil and item.Kind ~= nil then return GetSelectedActions(item); end
		return {
			{ Label = T("PLACE_ON_MAP"), Enabled = item ~= nil, Do = function()
				local name = WithFormation(item.Name, item.Row, m_formation);
				StartPlacing(T("PLACING_UNITS", m_count, name, PlayerName(m_target)),
					function(x, y) Send("SpawnUnit", UnitParams(item, x, y)); end);
			end },
			{ Label = T("SPAWN_CAPITAL"), Enabled = item ~= nil, Do = function() Send("SpawnUnit", UnitParams(item)); end },
			{ Label = T(item ~= nil and IsFavorite(item) and "FAV_REMOVE" or "FAV_ADD"), Enabled = item ~= nil,
				Do = function() ToggleFavorite(item); end },
		};
	end,
};
end -- Units tab

-- ===========================================================================
-- Resources tab
-- ===========================================================================
do -- Resources tab
local RESOURCE_PAINT = { RESOURCECLASS_STRATEGIC = CLAY, RESOURCECLASS_LUXURY = VIOLET, RESOURCECLASS_BONUS = GRASS };
local RESOURCE_NOTE = {
	RESOURCECLASS_STRATEGIC = T("STRATEGIC_NOTE"),
	RESOURCECLASS_LUXURY = T("LUXURY_NOTE"),
	RESOURCECLASS_BONUS = T("BONUS_NOTE"),
};

Tabs.Resources = {
	Label = Locale.Lookup("LOC_PEDIA_RESOURCES_TITLE"), Hint = T("SEARCH_RESOURCES"), Prompt = T("PICK_RESOURCE"), Filter = "All",
	Filters = { { "All", T("ALL"), 50 }, { "RESOURCECLASS_STRATEGIC", Locale.Lookup("LOC_RESOURCECLASS_STRATEGIC_NAME"), 90, nil, CLAY },
		{ "RESOURCECLASS_LUXURY", Locale.Lookup("LOC_RESOURCECLASS_LUXURY_NAME"), 76, nil, VIOLET },
		{ "RESOURCECLASS_BONUS", Locale.Lookup("LOC_RESOURCECLASS_BONUS_NAME"), 72, nil, GRASS } },
	Options = { "Amount" },
	StartsAtTop = true,		-- most resources belong to no era, and those come first
	Build = function()
		local dater = MakeDater();
		local items = {};
		for row in GameInfo.Resources() do
			local paint = RESOURCE_PAINT[row.ResourceClassType];
			if paint ~= nil then
				local item = MakeItem(Locale.Lookup(row.Name), row.ResourceClassType, paint, { "ICON_" .. row.ResourceType }, row);
				item.Section = dater.OfUnlock(row) or dater.Any;	-- by the tech that reveals it
				table.insert(items, item);
			end
		end
		return SortByEra(items);
	end,
	Info = function(item) return item.Section.Name .. "[NEWLINE]" .. RESOURCE_NOTE[item.Row.ResourceClassType]; end,
	Actions = function(item)
		local function AddClass(class)
			return function() Send("AddResourceClass", { target = m_target, class = class, amount = m_amount }); end;
		end
		local isBonus = item ~= nil and item.Row.ResourceClassType == "RESOURCECLASS_BONUS";
		return {
			{ Label = T("ADD_STOCKPILE"), Enabled = item ~= nil and not isBonus, Do = function()
				Send("AddResource", { target = m_target, resourceType = item.Row.ResourceType, amount = m_amount });
			end },
			{ Label = T("PLACE_ON_MAP"), Enabled = item ~= nil, Do = function()
				StartPlacing(T("PLACING", item.Name), function(x, y)
					Send("PlaceResource", { resourceType = item.Row.ResourceType, x = x, y = y });
				end);
			end },
			{ Label = T("ADD_STRATEGIC"), Do = AddClass("RESOURCECLASS_STRATEGIC"), Tip = T("ADD_STRATEGIC_TIP") },
			{ Label = T("ADD_LUXURY"), Do = AddClass("RESOURCECLASS_LUXURY"), Tip = T("ADD_LUXURY_TIP") },
		};
	end,
};
end -- Resources tab

-- ===========================================================================
-- Research tab
-- ===========================================================================
-- What is in progress, and how much is missing, can only be read on the UI side
local function FinishCurrent(kind, playerID)
	if Autoplay.IsOn or CheatStudio_IsHandingOver() then return; end
	local pPlayer = Players[playerID];
	if kind == "Tech" then
		local pTechs = pPlayer:GetTechs();
		local eTech = pTechs:GetResearchingTech();
		if eTech == nil or eTech < 0 then SetStatus(T("NO_TECH"), false); return; end
		Send("FinishTech", { target = playerID, index = eTech, amount = pTechs:GetResearchCost(eTech) - pTechs:GetResearchProgress(eTech) });
	else
		local pCulture = pPlayer:GetCulture();
		local eCivic = pCulture:GetProgressingCivic();
		if eCivic == nil or eCivic < 0 then SetStatus(T("NO_CIVIC"), false); return; end
		Send("FinishCivic", { target = playerID, index = eCivic, amount = pCulture:GetCultureCost(eCivic) - pCulture:GetCulturalProgress(eCivic) });
	end
end

Tabs.Research = {
	Label = T("RESEARCH"), Hint = T("SEARCH_RESEARCH"), Prompt = T("PICK_RESEARCH"), Filter = "Tech",
	Filters = { { "Tech", T("TECHS"), 80, nil, OCEAN }, { "Civic", T("CIVICS"), 80, nil, VIOLET },
		{ "Government", Locale.Lookup("LOC_PEDIA_GOVERNMENTS_PAGEGROUP_GOVERNMENTS_NAME"), 100, nil, PLAINS }, { "Policy", T("POLICIES"), 80, nil, CLAY } },
	Options = { "Chain" },
	Build = function()
		local dater = MakeDater();
		local items = {};
		local function AddAll(iterator, kind, typeKey, paint)
			for row in iterator do
				local item = MakeItem(Locale.Lookup(row.Name), kind, paint, { "ICON_" .. row[typeKey] }, row, kind);
				item.TypeName = row[typeKey];
				item.Section = dater.OfEra(row.EraType);
				table.insert(items, item);
			end
		end
		AddAll(GameInfo.Technologies(), "Tech", "TechnologyType", OCEAN);
		AddAll(GameInfo.Civics(), "Civic", "CivicType", VIOLET);
		-- In the order they come up in a game
		table.sort(items, function(a, b)
			if a.Section.Order ~= b.Section.Order then return a.Section.Order < b.Section.Order; end
			if a.Row.Cost ~= b.Row.Cost then return a.Row.Cost < b.Row.Cost; end
			return a.TypeName < b.TypeName;
		end);
		local function AddOthers(iterator, kind, typeKey, paint)
			local list = {};
			for row in iterator do
				local item = MakeItem(Locale.Lookup(row.Name), kind, paint, { "ICON_" .. row[typeKey] }, row, kind);
				item.TypeName, item.Section, item.Options = row[typeKey], dater.OfUnlock(row) or dater.Any, {};
				if kind == "Government" then item.IconSizes = { 32 }; end		-- the sheet for 50 only holds one of them
				table.insert(list, item);
			end
			for _, item in ipairs(SortByEra(list)) do table.insert(items, item); end
		end
		AddOthers(GameInfo.Governments(), "Government", "GovernmentType", PLAINS);
		AddOthers(GameInfo.Policies(), "Policy", "PolicyType", CLAY);
		return items;
	end,
	-- A government that is still picked would turn "Unlock all" on the policies into the one for governments
	Update = function()
		local tab = Tabs.Research;
		if tab.Pick ~= nil and tab.Pick.Kind ~= tab.Filter then tab.Pick = nil; end
	end,
	IsOwned = function(item)
		local isOwned = AskIsOwned(item.Kind, m_target, item.Row.Index);
		if isOwned == false and (item.Kind == "Tech" or item.Kind == "Civic") then
			return Try(function() return ExposedMembers.CheatStudio.IsBoosted(item.Kind, m_target, item.Row.Index); end) and "Boosted" or false;
		end
		if isOwned ~= nil then return isOwned; end
		local pPlayer = Players[m_target];
		if item.Kind == "Tech" then return pPlayer:GetTechs():HasTech(item.Row.Index); end
		if item.Kind == "Government" then return pPlayer:GetCulture():IsGovernmentUnlocked(item.Row.Hash); end
		if item.Kind == "Policy" then return pPlayer:GetCulture():IsPolicyUnlocked(item.Row.Hash); end
		return pPlayer:GetCulture():HasCivic(item.Row.Index);
	end,
	Info = function(item)
		if item.Kind == "Policy" then return Locale.Lookup(item.Row.Description or ""); end
		if item.Kind == "Government" then return Locale.Lookup(item.Row.InherentBonusDesc or ""); end
		local isOwned = Try(function() return Tabs.Research.IsOwned(item); end);
		return item.Section.Name .. "[NEWLINE]" .. (isOwned == "Boosted" and T("STATE_BOOSTED") or isOwned and T("STATE_COMPLETE") or T("STATE_INCOMPLETE"));
	end,
	Actions = function(item)
		local kind = Tabs.Research.Filter;
		local function Params()
			return { target = m_target, kind = item.Kind, typeName = item.TypeName, chain = m_chain };
		end
		if kind == "Government" or kind == "Policy" then
			local actions = {
				{ Label = T("UNLOCK"), Enabled = item ~= nil, Do = function() Send("Unlock", Params()); end },
				{ Label = T("UNLOCK_ALL"), Do = function()
					SaveThen(function() Send("UnlockAll", { target = m_target, kind = kind }); end);
				end },
			};
			if kind == "Government" then
				table.insert(actions, 1, { Label = T("SET_GOVERNMENT"), Enabled = item ~= nil, Do = function()
					local params = Params();
					SaveThen(function() Send("SetGovernment", params); end);
				end });
			end
			return actions;
		end
		return {
			{ Label = T("COMPLETE"), Enabled = item ~= nil, Do = function() Send("LearnResearch", Params()); end },
			{ Label = T("BOOST"), Enabled = item ~= nil, Do = function() Send("Boost", Params()); end },
			{ Label = T("BOOST_ALL"), Do = function()
				SaveThen(function()
					if m_target == Game.GetLocalPlayer() then Tabs.Research.Hush(); end
					Send("BoostAll", { target = m_target, kind = kind });
				end);
			end },
			{ Label = T("REMOVE"), Enabled = item ~= nil, Do = function() Send("ForgetResearch", Params()); end },
			{ Label = T(kind == "Tech" and "FINISH_TECH" or "FINISH_CIVIC"), Do = function()
				FinishCurrent(kind, m_target);
			end },
			{ Label = T(kind == "Tech" and "ALL_TECHS" or "ALL_CIVICS"), Do = function()
				SaveThen(function() Send("LearnAll", { target = m_target, kind = kind }); end);
			end },
		};
	end,
};

-- ===========================================================================
-- City tab
-- ===========================================================================
do -- City tab
local DISTRICT_PAINT = {
	DISTRICT_CAMPUS = OCEAN, DISTRICT_THEATER = VIOLET, DISTRICT_HOLY_SITE = SLATE, DISTRICT_ENCAMPMENT = CLAY,
	DISTRICT_COMMERCIAL_HUB = PLAINS, DISTRICT_INDUSTRIAL_ZONE = PLAINS, DISTRICT_HARBOR = COAST,
	DISTRICT_WATER_ENTERTAINMENT_COMPLEX = COAST, DISTRICT_AERODROME = SLATE,
};

local function CityParams(extra)
	extra.owner, extra.cityID = m_cityOwner, m_cityID;
	return extra;
end

-- Lets go of the city first, since it is about to change hands or disappear
local function LoseCity(command, extra)
	return function()
		local params = CityParams(extra or {});
		local pCity = FindCity();
		if pCity ~= nil then params.x, params.y = pCity:GetX(), pCity:GetY(); end
		SaveThen(function()
			UI.DeselectAllCities();
			UseCity(nil);
			if params.receiver ~= nil and pCity ~= nil then Try(function() CityPick.Liberate(pCity, params.receiver); end); end
			Send(command, params);
		end);
	end
end

local function WithCityFate(actions)
	local hasCity = FindCity() ~= nil;
	table.insert(actions, { Label = T("CLAIM"), Enabled = hasCity, Tip = T("CLAIM_TIP"),
		Do = function()
			local params = CityParams({});
			SaveThen(function() Send("ClaimTiles", params); end);
		end });
	table.insert(actions, { Label = T("FREE_CITY"), Confirm = T("FREE_CITY_ASK"), Enabled = hasCity,
		Tip = T("FREE_CITY_TIP"), Do = LoseCity("FreeCity") });
	table.insert(actions, { Label = T("RAZE"), Confirm = T("RAZE_ASK"), Enabled = hasCity,
		Tip = T("RAZE_TIP"), Do = LoseCity("RazeCity") });
	return actions;
end


local CITY_FILTERS = { { "Building", Locale.Lookup("LOC_PEDIA_BUILDINGS_TITLE"), 88 }, { "District", Locale.Lookup("LOC_PEDIA_DISTRICTS_TITLE"), 84 },
	{ "Wonder", Locale.Lookup("LOC_HUD_CITY_WONDERS"), 84 } };
table.insert(CITY_FILTERS, { "Manage", T("MANAGE"), 70 });
table.insert(CITY_FILTERS, { "Spy", Locale.Lookup("LOC_UNIT_SPY_NAME"), 60 });

local UNREST = 35;	-- what the best spies achieve
local SPY_ITEMS = {
	{ Action = "Gold", Operation = "SIPHON_FUNDS", Paint = PLAINS, Note = T("SPY_GOLD_NOTE"), Amount = 1000 },
	{ Action = "Boost", Operation = "STEAL_TECH_BOOST", Paint = OCEAN, Note = T("SPY_BOOST_NOTE") },
	{ Action = "Pillage", Operation = "SABOTAGE_PRODUCTION", Paint = CLAY, District = "DISTRICT_INDUSTRIAL_ZONE" },
	{ Action = "Pillage", Operation = "DISRUPT_ROCKETRY", Paint = CLAY, District = "DISTRICT_SPACEPORT" },
	{ Action = "Pillage", Operation = "BREACH_DAM", Paint = COAST, District = "DISTRICT_DAM" },
	{ Action = "Rebels", Operation = "RECRUIT_PARTISANS", Paint = SLATE, Note = T("SPY_PARTISANS_NOTE") },
	{ Action = "Unrest", Operation = "FOMENT_UNREST", Paint = VIOLET, Note = T("SPY_UNREST_NOTE", UNREST), Amount = -UNREST },
};

-- The names of the missions are the game's own. Those the rules in play do not have are left out.
local function AddCityActions(items)
	-- Loyalty came with the first expansion, dams with the second
	if GameInfo.Governors ~= nil then
		table.insert(items, MakeItem(Locale.Lookup("LOC_CULTURAL_IDENTITY_LOYALTY_SUBSECTION"), "Manage", GRASS, { "ICON_CIVILOPEDIA_GOVERNORS" }, nil, "Loyalty"));
	end
	local function AddManage(kind, name, paint, icon, note, options)
		local item = MakeItem(name, "Manage", paint, { icon }, nil, kind);
		item.Note, item.Options = note, options;
		table.insert(items, item);
	end
	AddManage("Amenities", Locale.Lookup("LOC_HUD_CITY_AMENITIES"), VIOLET, "ICON_DISTRICT_ENTERTAINMENT_COMPLEX", T("AMENITIES_NOTE"));
	AddManage("LeaveOut", T("LEAVE_OUT"), SLATE, "ICON_UNITOPERATION_SKIP_TURN", T("LEAVE_OUT_NOTE"));
	AddManage("GiveCity", T("GIVE_CITY"), CLAY, "ICON_UNITCOMMAND_GIFT", T("GIVE_NOTE"), { "City", "Receiver" });
	AddManage("FoundCity", T("FOUND_CITY"), OCEAN, "ICON_UNITOPERATION_FOUND_CITY", T("FOUND_NOTE"), {});
	for _, def in ipairs(SPY_ITEMS) do
		local kOperation = GameInfo.UnitOperations["UNITOPERATION_SPY_" .. def.Operation];
		local kDistrict = GameInfo.Districts[def.District or ""];
		if kOperation ~= nil and (def.District == nil or kDistrict ~= nil) then
			local item = MakeItem(Locale.Lookup(kOperation.Description), "Spy", def.Paint, { kOperation.Icon }, nil, "Spy");
			item.Spy = def;
			item.Note = def.Note or T("SPY_PILLAGE_NOTE", Locale.Lookup(kDistrict.Name));
			if def.Action == "Gold" then item.Amount, item.Options = def.Amount, { "City", "Amount" }; end
			table.insert(items, item);
		end
	end
end

-- Lower loyalty can cost a city its empire, so the game is saved first
local function LowerLoyalty(command, params)
	local loyalty = Try(function() return FindCity():GetCulturalIdentity():GetLoyalty(); end);
	if loyalty == nil or loyalty + params.amount <= 0 then LoseCity(command, params)(); return; end
	CityParams(params);
	SaveThen(function() Send(command, params); end);
end

local function GetLoyaltyInfo()
	local pCity = FindCity();
	local now = pCity ~= nil and Try(function()
		local pIdentity = pCity:GetCulturalIdentity();
		return T("LOYALTY_NOW", Locale.Lookup(pCity:GetName()), math.floor(pIdentity:GetLoyalty() + 0.5), pIdentity:GetMaxLoyalty()) .. "[NEWLINE]";
	end) or "";
	return now .. T("LOYALTY_NOTE");
end

local function GetLoyaltyActions(hasCity)
	local function Change(amount)
		return { Label = T("LOYALTY_BY", (amount > 0 and "+" or "") .. amount), Enabled = hasCity,
			Do = function()
				if amount < 0 then LowerLoyalty("ChangeLoyalty", { amount = amount }); return; end
				Send("ChangeLoyalty", CityParams({ amount = amount }));
			end };
	end
	return {
		{ Label = T("LOYALTY"), Enabled = hasCity, Do = function() Send("FullLoyalty", CityParams({})); end },
		{ Label = T("LOYALTY_ALL"), Do = function() Send("FullLoyaltyAll", { target = m_target }); end },
		Change(50), Change(25), Change(-25), Change(-50),
		{ Label = T("FREE_CITY"), Confirm = T("FREE_CITY_ASK"), Enabled = hasCity, Tip = T("FREE_CITY_TIP"), Do = LoseCity("FreeCity") },
	};
end

-- Good places for a new city: fresh water, rich land and at least four tiles away from every other one
local Spots = { REACH = 12, APART = 4, MOST = 8, Plots = nil };
function Spots.IsShown() return Spots.Plots ~= nil and Tabs.City.Marked == Spots.Plots; end
function Spots.Rate(pPlot)
	local score = 0;
	local hasWater = pPlot:IsRiver() or Try(function() return pPlot:IsFreshWater(); end) == true;
	if hasWater then score = 14; elseif pPlot:IsCoastalLand() then score = 6; end
	for _, pNear in ipairs(Map.GetNeighborPlots(pPlot:GetX(), pPlot:GetY(), 3)) do
		if pNear:GetOwner() ~= -1 and pNear:GetOwner() ~= m_target then
			score = score - 2;
		else
			local isFar = Map.GetPlotDistance(pPlot:GetX(), pPlot:GetY(), pNear:GetX(), pNear:GetY()) > 2;
			local worth = pNear:GetYield(GameInfo.Yields.YIELD_FOOD.Index) + 1.2 * pNear:GetYield(GameInfo.Yields.YIELD_PRODUCTION.Index);
			local kResource = GameInfo.Resources[pNear:GetResourceType()];
			if kResource ~= nil and Players[m_target]:GetResources():IsResourceVisible(kResource.Hash) then
				worth = worth + (kResource.ResourceClassType == "RESOURCECLASS_BONUS" and 1 or 4);
			end
			score = score + (isFar and 0.5 or 1) * worth;
		end
	end
	return score;
end

function Spots.Find()
	local cities, seen, found = {}, {}, {};
	for _, pPlayer in ipairs(PlayerManager.GetAlive()) do
		for _, pCity in pPlayer:GetCities():Members() do table.insert(cities, pCity); end
	end
	local function IsFree(x, y, list)
		for _, other in ipairs(list) do if Map.GetPlotDistance(x, y, other:GetX(), other:GetY()) < Spots.APART then return false; end end
		return true;
	end
	for _, pCity in ipairs(cities) do
		if pCity:GetOwner() == m_target then
			for _, pPlot in ipairs(Map.GetNeighborPlots(pCity:GetX(), pCity:GetY(), Spots.REACH)) do
				local x, y, owner = pPlot:GetX(), pPlot:GetY(), pPlot:GetOwner();
				if not seen[pPlot:GetIndex()] then
					seen[pPlot:GetIndex()] = true;
					if not pPlot:IsWater() and not pPlot:IsImpassable() and (owner == -1 or owner == m_target)
						and PlayersVisibility[Game.GetLocalPlayer()]:IsRevealed(x, y) and IsFree(x, y, cities) then
						table.insert(found, { Plot = pPlot, Score = Spots.Rate(pPlot) });
					end
				end
			end
		end
	end
	table.sort(found, function(a, b)
		if a.Score ~= b.Score then return a.Score > b.Score; end
		return a.Plot:GetIndex() < b.Plot:GetIndex();
	end);
	local best, plots = {}, {};
	for _, entry in ipairs(found) do
		if #best < Spots.MOST and IsFree(entry.Plot:GetX(), entry.Plot:GetY(), best) then
			table.insert(best, entry.Plot);
			table.insert(plots, entry.Plot:GetIndex());
		end
	end
	return plots;
end

-- The marks stay on the map while the game goes on, until they are switched off or another cheat marks tiles
function Spots.Toggle()
	if Spots.IsShown() then
		MarkTiles(nil);
		RefreshSlip();
		return;
	end
	local plots = Spots.Find();
	if #plots == 0 then SetStatus(T("SPOTS_NOTHING"), false); return; end
	Spots.Plots = plots;
	MarkTiles(plots);
	CloseWindow();
	ShowNearest(plots);
	RefreshSlip();
end

-- nil for kinds that are not in here
local function GetManageActions(kind, hasCity)
	if kind == "Amenities" then
		local function Add(amount)
			return { Label = T("AMENITIES_BY", "+" .. amount), Enabled = hasCity,
				Do = function() Send("AddAmenities", CityParams({ amount = amount })); end };
		end
		return { Add(1), Add(3) };
	elseif kind == "GiveCity" then
		return { { Label = T("GIVE_CITY"), Enabled = hasCity and CityPick.GetReceiver() ~= nil,
			Do = function() LoseCity("GiveCity", { receiver = CityPick.GetReceiver() })(); end } };
	elseif kind == "FoundCity" then
		return { { Label = T("PLACE_ON_MAP"), Do = function()

			StartPlacing(T("FOUND_CITY") .. ": " .. PlayerName(m_target), function(x, y)
				Send("FoundCity", { target = m_target, x = x, y = y });
			end, true);
		end }, { Label = T(Spots.IsShown() and "SPOTS_HIDE" or "SPOTS_SHOW"), Tip = T("SPOTS_TIP"), Do = Spots.Toggle } };
	elseif kind == "LeaveOut" then
		local isOut = hasCity and Tabs.City.IsLeftOut();
		return { { Label = T(isOut and "TURN_OFF" or "TURN_ON"), Enabled = hasCity and m_cityOwner == Game.GetLocalPlayer(),
			Do = function() Send("LeaveCityOut", CityParams({ on = isOut and 0 or 1 })); end } };
	end
	return nil;
end

local function GetSpyActions(item, hasCity)
	local actions = { { Label = T("SPY_DO"), Enabled = hasCity, Do = function()
		if item.Spy.Action == "Unrest" then LowerLoyalty("SpyAction", { action = "Unrest", amount = item.Spy.Amount }); return; end
		local amount = item.Spy.Action == "Gold" and m_amount or item.Spy.Amount;
		Send("SpyAction", CityParams({ action = item.Spy.Action, districtType = item.Spy.District, amount = amount }));
	end } };
	if item.Spy.District ~= nil then
		table.insert(actions, { Label = T("REPAIR"), Enabled = hasCity, Tip = T("REPAIR_CITY_TIP"),
			Do = function() Send("HealCity", CityParams({})); end });
	end
	return actions;
end

Tabs.City = {
	Label = T("CITY"), Hint = T("SEARCH_CITY"), Prompt = T("PICK_CITY"), Filter = "Building",
	Filters = CITY_FILTERS,
	Options = { "City" },
	IsLeftOut = function() return Try(function() return ExposedMembers.CheatStudio.IsCityLeftOut(m_cityOwner, m_cityID); end) == true; end,
	Build = function()
		local replaces = {};
		for row in GameInfo.DistrictReplaces() do replaces[row.CivUniqueDistrictType] = row.ReplacesDistrictType; end
		local GetSection = MakeCityDater();
		local items = {};
		local function Add(row, group, paint, icon)
			local item = MakeItem(Locale.Lookup(row.Name), group, paint, { icon }, row, group);
			item.Section = GetSection(row);
			table.insert(items, item);
		end
		for row in GameInfo.Buildings() do
			if not row.InternalOnly and row.BuildingType ~= "BUILDING_PALACE" then
				local group = row.IsWonder and "Wonder" or "Building";
				local paint = row.IsWonder and PLAINS or DISTRICT_PAINT[row.PrereqDistrict] or GRASS;
				Add(row, group, paint, "ICON_" .. row.BuildingType);
			end
		end
		for row in GameInfo.Districts() do
			-- Canals take their shape from their neighbours, which only the normal build order works out
			if row.RequiresPlacement and not row.InternalOnly and row.DistrictType ~= "DISTRICT_CANAL" then
				local paint = DISTRICT_PAINT[replaces[row.DistrictType] or row.DistrictType] or GRASS;
				Add(row, "District", paint, "ICON_" .. row.DistrictType);
			end
		end
		SortByEra(items);
		AddCityActions(items);
		return items;
	end,
	IsOwned = function(item)
		local pCity = FindCity();
		if pCity ~= nil and item.Kind == "LeaveOut" then return Tabs.City.IsLeftOut(); end
		if pCity == nil or item.Row == nil then return false; end
		local isOwned = AskIsOwned(item.Kind, m_cityOwner, item.Row.Index, m_cityID);
		if isOwned ~= nil then return isOwned; end
		if item.Kind == "District" then return pCity:GetDistricts():HasDistrict(item.Row.Index); end
		return pCity:GetBuildings():HasBuilding(item.Row.Index);
	end,
	Info = function(item)
		if item.Kind == "Loyalty" then return GetLoyaltyInfo(); end
		if item.Kind == "Amenities" then
			local value = Try(function() return FindCity():GetGrowth():GetAmenities(); end);
			return (value ~= nil and T("NOW_VALUE", value) .. "[NEWLINE]" or "") .. item.Note;
		end
		if item.Note ~= nil then return item.Note; end
		local era = item.Section.Name .. "[NEWLINE]";
		if item.Kind == "District" then return era .. Locale.Lookup("LOC_DISTRICT_NAME"); end
		if item.Kind == "Wonder" then return era .. T("WONDER_NOTE"); end
		local kDistrict = GameInfo.Districts[item.Row.PrereqDistrict or ""];
		return era .. (kDistrict ~= nil and T("GOES_IN", Locale.Lookup(kDistrict.Name)) or T("BUILDING"));
	end,
	Actions = function(item)
		local kind = item ~= nil and item.Kind or "Building";
		local canAct = item ~= nil and FindCity() ~= nil;
		if kind == "Loyalty" then return GetLoyaltyActions(canAct); end
		local actions = GetManageActions(kind, canAct);
		if actions ~= nil then return kind == "GiveCity" and WithCityFate(actions) or actions; end
		if kind == "Spy" then return GetSpyActions(item, CityPick.HasTarget()); end
		if kind == "Building" then
			return WithCityFate({
				{ Label = T("ADD_BUILDING"), Enabled = canAct, Do = function() Send("AddBuilding", CityParams({ buildingType = item.Row.BuildingType })); end },
				{ Label = T("REMOVE_BUILDING"), Enabled = canAct, Do = function() Send("RemoveBuilding", CityParams({ buildingType = item.Row.BuildingType })); end },
			});
		end
		actions = { { Label = T("PLACE_ON_MAP"), Enabled = canAct, Do = function()
			StartPlacing(T("PLACING_FOR", item.Name, Locale.Lookup(FindCity():GetName())), function(x, y)
				if kind == "Wonder" then
					Send("PlaceWonder", CityParams({ buildingType = item.Row.BuildingType, x = x, y = y }));
				else
					Send("PlaceDistrict", CityParams({ districtType = item.Row.DistrictType, x = x, y = y }));
				end
			end, true);
		end } };
		if kind == "District" then
			table.insert(actions, { Label = T("REMOVE_DISTRICT"), Enabled = canAct, Tip = T("REMOVE_DISTRICT_TIP"),
				Do = function() Send("RemoveDistrict", CityParams({ districtType = item.Row.DistrictType })); end });
		end
		return WithCityFate(actions);
	end,
};
end -- City tab

-- ===========================================================================
-- Map tab
-- ===========================================================================
do -- Map tab
local ERASERS = {
	{ "EraseFeature", T("ERASE_FEATURE"), "ICON_UNITOPERATION_REMOVE_FEATURE", T("ERASE_FEATURE_TIP") },
	{ "EraseImprovement", T("ERASE_IMPROVEMENT"), "ICON_UNITOPERATION_REMOVE_IMPROVEMENT", T("ERASE_IMPROVEMENT_TIP") },
	{ "EraseRoute", T("ERASE_ROUTE"), "ICON_UNITOPERATION_BUILD_ROUTE", T("ERASE_ROUTE_TIP") },
	{ "EraseResource", T("ERASE_RESOURCE"), "ICON_UNITOPERATION_REMOVE_FEATURE", T("ERASE_RESOURCE_TIP") },
	{ "EraseUnits", T("ERASE_UNITS"), "ICON_UNITCOMMAND_DELETE", T("ERASE_UNITS_TIP") },
	{ "EraseFallout", T("ERASE_FALLOUT"), "ICON_UNITOPERATION_CLEAR_CONTAMINATION", T("ERASE_FALLOUT_TIP") },
	{ "Repair", T("REPAIR"), "ICON_UNITOPERATION_REPAIR", T("REPAIR_TIP") },
};

-- The disasters of Gathering Storm. Several can share a name, such as the eruption of a volcano and
-- that of Vesuvius. They get one tile, and the gameplay script picks the one that fits the map tile.
local function MakeDisasters()
	local items, byName = {}, {};
	if GameInfo.RandomEvents == nil then return items; end
	local function AddPlaces(item, tableName, key, source)
		if GameInfo[tableName] == nil then return; end
		for row in GameInfo[tableName]() do
			local kPlace = row.RandomEventType == item.Row.RandomEventType and source[row[key]] or nil;
			if kPlace ~= nil and not kPlace.Hills then table.insert(item.Places, Locale.Lookup(kPlace.Name)); end
		end
	end
	for row in GameInfo.RandomEvents() do
		local name = Locale.Lookup(row.Name);
		local effect = row.EffectOperatorType;
		-- Climate phases have no place on the map, and the soothsayer has copies of his own
		local isHidden = effect == nil or effect == "SEA_LEVEL" or string.find(row.RandomEventType, "TRIGGERED", 1, true) ~= nil;
		if not isHidden and byName[name] == nil then
			local icon = row.IconSmall or "";
			local isIcon = string.sub(icon, 1, 5) == "ICON_";
			local item = MakeItem(name, "Disaster", VIOLET, isIcon and { icon } or {}, row);
			if icon ~= "" and not isIcon then item.Texture = icon; end
			item.Places = {};
			if effect == "FLOODPLAIN" then
				table.insert(item.Places, Locale.Lookup(GameInfo.Features.FEATURE_FLOODPLAINS.Name));
			elseif effect == "VOLCANO" or effect == "FEATURE" then
				table.insert(item.Places, Locale.Lookup(GameInfo.Features.FEATURE_VOLCANO.Name));
			elseif effect == "NUCLEAR_ACCIDENT" then
				table.insert(item.Places, Locale.Lookup(GameInfo.Buildings.BUILDING_POWER_PLANT.Name));
			end
			AddPlaces(item, "RandomEvent_Terrains", "TerrainType", GameInfo.Terrains);
			byName[name] = item;
			table.insert(items, item);
		end
		if byName[name] ~= nil and not isHidden and effect == "FIRE" then
			byName[name].Row = row;
			AddPlaces(byName[name], "RandomEvent_Features", "FeatureType", GameInfo.Features);
		end
	end
	for _, item in ipairs(items) do
		item.Note = #item.Places > 0 and T("STARTS_ON", table.concat(item.Places, ", ")) or T("ANYWHERE");
	end
	return items;
end

-- The tiles a disaster can start on, as far as the player has discovered them. nil when any tile will do.
local function GetDisasterTiles(eventType)
	local tiles = Try(function() return ExposedMembers.CheatStudio.GetDisasterTiles(eventType); end);
	if tiles == nil then return nil; end
	local pVisibility = PlayersVisibility[Game.GetLocalPlayer()];
	local isAllShown = Game.GetLocalObserver() == PlayerTypes.OBSERVER;
	local known = {};
	for _, plotID in ipairs(tiles) do
		if isAllShown or pVisibility:IsRevealed(plotID) then table.insert(known, plotID); end
	end
	print("tiles for " .. eventType .. ": " .. #tiles .. ", discovered: " .. #known);
	return known;
end

local function StartDisaster(item)
	local eventType = item.Row.RandomEventType;
	local tiles = GetDisasterTiles(eventType);
	if tiles ~= nil and #tiles == 0 then SetStatus(T("E_NO_SUITABLE", item.Name), false); return; end
	SaveThen(function()
		StartPlacing(item.Name, function(x, y) Send("Disaster", { eventType = eventType, x = x, y = y }); end, true, tiles);
	end);
end

local MAP_FILTERS = {
	{ "Feature", Locale.Lookup("LOC_WORLDBUILDER_PLACEMENT_MODE_FEATURES"), 86, nil, GRASS },
	{ "Improvement", Locale.Lookup("LOC_TECH_FILTER_IMPROVEMENTS"), 110, nil, PLAINS },
	{ "Route", Locale.Lookup("LOC_PEDIA_CONCEPTS_PAGE_MOVEMENT_2_CHAPTER_CONTENT_TITLE"), 70, nil, SLATE },
	{ "Terrain", Locale.Lookup("LOC_OPTIONS_TERRAIN"), 78, nil, COAST },
	{ "Erase", T("ERASE"), 68, nil, CLAY },
};
if GameInfo.RandomEvents ~= nil then table.insert(MAP_FILTERS, { "Disaster", T("DISASTERS"), 78, nil, VIOLET }); end

Tabs.Map = {
	Label = T("MAP"), Hint = T("SEARCH_MAP"), Prompt = T("PICK_MAP"), Filter = "Feature",
	Filters = MAP_FILTERS,
	Options = {},
	HidesPlayer = true,
	-- Only improvements and roads have an era
	Build = function()
		local dater = MakeDater();
		local GetRouteSection = MakeRouteDater();
		local items = {};
		local function Add(row, group, paint, typeName, icons)
			local item = MakeItem(Locale.Lookup(row.Name), group, paint, icons, row);
			item.Edit, item.TypeName = group, typeName;
			table.insert(items, item);
			return item;
		end
		for row in GameInfo.Features() do
			local isUnsafe = row.NaturalWonder or row.FeatureType == "FEATURE_VOLCANO"
				or string.find(row.FeatureType, "BURN", 1, true) ~= nil;
			if not isUnsafe then Add(row, "Feature", GRASS, row.FeatureType, { "ICON_" .. row.FeatureType }); end
		end
		for row in GameInfo.Improvements() do
			if not row.BarbarianCamp then
				local item = Add(row, "Improvement", PLAINS, row.ImprovementType, { row.Icon or "", "ICON_" .. row.ImprovementType });
				item.Section = dater.OfUnlock(row) or dater.Any;
			end
		end
		for row in GameInfo.Routes() do
			Add(row, "Route", SLATE, row.RouteType, { "ICON_UNITOPERATION_BUILD_ROUTE" }).Section = GetRouteSection(row);
		end
		for row in GameInfo.Terrains() do
			if not row.Water and not row.Mountain then
				Add(row, "Terrain", COAST, row.TerrainType, { "ICON_" .. row.TerrainType });
			elseif row.TerrainType == "TERRAIN_COAST" then
				local item = Add(row, "Terrain", OCEAN, row.TerrainType, { "ICON_" .. row.TerrainType });
				item.Edit, item.Note = "Water", T("WATER_NOTE");
			end
		end
		SortByEra(items);
		for _, def in ipairs(ERASERS) do
			local item = MakeItem(def[2], "Erase", CLAY, { def[3] });
			item.Edit, item.Note = def[1], def[4];
			table.insert(items, item);
		end
		for _, item in ipairs(MakeDisasters()) do table.insert(items, item); end
		return items;
	end,
	Info = function(item)
		if item.Note ~= nil then return item.Note; end
		if item.Group == "Terrain" then return T("TERRAIN_NOTE"); end
		if item.Group == "Improvement" then
			return item.Section.Name .. (item.Row.Goody and "" or "[NEWLINE]" .. T("IMPROVEMENT_NOTE"));
		end
		if item.Section ~= nil then return item.Section.Name; end
		return "";
	end,
	Actions = function(item)
		return { { Label = T("USE_ON_MAP"), Enabled = item ~= nil, Do = function()
			if item.Group == "Disaster" then StartDisaster(item); return; end
			StartPlacing(item.Name, function(x, y)
				Send("EditTile", { edit = item.Edit, typeName = item.TypeName, x = x, y = y });
			end);
		end },
		{ Label = T(Game.GetLocalObserver() == PlayerTypes.OBSERVER and "MY_VIEW" or "WHOLE_MAP"),
			Tip = T("WHOLE_MAP_TIP"),
			Do = function() Send("ToggleObserver", { owner = Game.GetLocalPlayer() }); end } };
	end,
};
end -- Map tab

-- ===========================================================================
-- Empire tab
-- ===========================================================================
local EMPIRE_ITEMS = {
	{ "Gold", Locale.Lookup("LOC_YIELD_GOLD_NAME"), PLAINS, "[ICON_GoldLarge]", 1000, function(p) return p:GetTreasury():GetGoldBalance(); end },
	{ "Faith", Locale.Lookup("LOC_YIELD_FAITH_NAME"), SLATE, "[ICON_FaithLarge]", 1000, function(p) return p:GetReligion():GetFaithBalance(); end },
	{ "Favor", Locale.Lookup("LOC_DIPLOMATIC_FAVOR_NAME"), COAST, "[ICON_FAVOR_LARGE]", 100, function(p) return p:GetFavor(); end },
	{ "Envoys", Locale.Lookup("LOC_CITY_STATES_ENVOYS"), OCEAN, "[ICON_Envoy]", 1, function(p) return p:GetInfluence():GetTokensToGive(); end },
	{ "Governors", Locale.Lookup("LOC_ACTION_PANEL_GOVERNOR_OPPORTUNITY"), VIOLET, "[ICON_Governor]", 1,
		function(p) return p:GetGovernors():GetGovernorPoints() - p:GetGovernors():GetGovernorPointsSpent(); end },
	{ "EraScore", Locale.Lookup("LOC_CATEGORY_ERA_SCORE_NAME"), CLAY, "[ICON_GLORY_NORMAL_AGE]", 10,
		function(p) return Game.GetEras():GetPlayerCurrentScore(p:GetID()); end },
};
local CAN_TAKE = { Gold = true, Faith = true, Favor = true, EraScore = true, WMD = true };

do -- Empire tab
-- Art borrows a picture from the first items. All but Save belong to the chosen player.
local SWITCHES = {
	{ Key = "Heal", Name = T("AUTO_HEAL"), Note = T("AUTO_HEAL_NOTE"), Icon = "ICON_UNITOPERATION_HEAL", Paint = GRASS },
	{ Key = "Build", Name = T("AUTO_BUILD"), Note = T("AUTO_BUILD_NOTE"), Icon = "ICON_DISTRICT_INDUSTRIAL_ZONE", Paint = CLAY },
	{ Key = "Gold", Name = T("AUTO_GOLD"), Note = T("AUTO_GOLD_NOTE"), Art = "Gold", Paint = PLAINS },
	{ Key = "Moves", Name = T("AUTO_MOVES"), Note = T("AUTO_MOVES_NOTE"), Icon = "ICON_UNITOPERATION_MOVE_TO", Paint = VIOLET },
	{ Key = "Faith", Name = T("AUTO_FAITH"), Note = T("AUTO_FAITH_NOTE"), Art = "Faith", Paint = OCEAN },
	{ Key = "Loyalty", Name = T("AUTO_LOYALTY"), Note = T("AUTO_LOYALTY_NOTE"), Icon = "ICON_CIVILOPEDIA_GOVERNORS", Paint = COAST },
	{ Key = "Research", Name = T("AUTO_RESEARCH"), Note = T("AUTO_RESEARCH_NOTE"), Icon = "ICON_DISTRICT_CAMPUS", Paint = COAST, IsShared = true },
	{ Key = "Production", Name = T("AUTO_PRODUCTION"), Note = T("AUTO_PRODUCTION_NOTE"), Icon = "ICON_CIVILOPEDIA_BUILDINGS", Paint = CLAY, IsShared = true },
	{ Key = "Districts", Name = T("AUTO_DISTRICTS"), Note = T("AUTO_DISTRICTS_NOTE"), Icon = "ICON_CIVILOPEDIA_DISTRICTS", Paint = CLAY, IsShared = true },
	{ Key = "Wonders", Name = T("AUTO_WONDERS"), Note = T("AUTO_WONDERS_NOTE"), Icon = "ICON_CIVILOPEDIA_WONDERS", Paint = VIOLET, IsShared = true },
	{ Key = "Improve", Name = T("AUTO_IMPROVE"), Note = T("AUTO_IMPROVE_NOTE"), Icon = "ICON_CIVILOPEDIA_IMPROVEMENTS", Paint = GRASS },
	{ Key = "Upgrade", Name = T("AUTO_UPGRADE"), Note = T("AUTO_UPGRADE_NOTE"), Icon = "ICON_CIVILOPEDIA_UNITS", Paint = PLAINS, IsShared = true },
	{ Key = "Promote", Name = T("AUTO_PROMOTE"), Note = T("AUTO_PROMOTE_NOTE"), Icon = "ICON_CIVILOPEDIA_UNITPROMOTIONS", Paint = GRASS, IsShared = true },
	{ Key = "Envoys", Name = T("AUTO_ENVOYS"), Note = T("AUTO_ENVOYS_NOTE"), Icon = "ICON_CIVILOPEDIA_CITYSTATES", Paint = VIOLET, IsShared = true },
	{ Key = "Trade", Name = T("AUTO_TRADE"), Note = T("AUTO_TRADE_NOTE"), Icon = "ICON_UNITOPERATION_MAKE_TRADE_ROUTE", Paint = PLAINS, IsShared = true },
	{ Key = "Policies", Name = T("AUTO_POLICIES"), Note = T("AUTO_POLICIES_NOTE"), Icon = "ICON_CIVILOPEDIA_GOVERNMENTS", Paint = VIOLET, IsShared = true },
	{ Key = "Governors", Name = T("AUTO_GOVERNORS"), Note = T("AUTO_GOVERNORS_NOTE"), Icon = "ICON_CIVILOPEDIA_GOVERNORS", Paint = COAST, IsShared = true },
	{ Key = "People", Name = T("AUTO_PEOPLE"), Note = T("AUTO_PEOPLE_NOTE"), Icon = "ICON_CIVILOPEDIA_GREATPEOPLE", Paint = GRASS, IsShared = true },
	{ Key = "Beliefs", Name = T("AUTO_BELIEFS"), Note = T("AUTO_BELIEFS_NOTE"), Icon = "ICON_CIVILOPEDIA_RELIGIONS", Paint = OCEAN, IsShared = true },
	{ Key = "Missionaries", Name = T("AUTO_MISSIONARIES"), Note = T("AUTO_MISSIONARIES_NOTE"), Icon = "ICON_UNITOPERATION_SPREAD_RELIGION", Paint = OCEAN, IsShared = true },
	{ Key = "Tourism", Name = T("AUTO_TOURISM"), Note = T("AUTO_TOURISM_NOTE"), Icon = "ICON_UNITOPERATION_DESIGNATE_PARK", Paint = GRASS, IsShared = true },
	{ Key = "Spies", Name = T("AUTO_SPIES"), Note = T("AUTO_SPIES_NOTE"), Icon = "ICON_UNITOPERATION_SPY_COUNTERSPY", Paint = SLATE, IsShared = true },
	{ Key = "Quiet", Name = T("AUTO_QUIET"), Note = T("AUTO_QUIET_NOTE"), Icon = "ICON_CIVILOPEDIA_CONCEPTS", Paint = SLATE },
	{ Key = "Movies", Name = T("AUTO_MOVIES"), Note = T("AUTO_MOVIES_NOTE"), Icon = "ICON_CIVILOPEDIA_FEATURES", Paint = SLATE, IsShared = true },
	{ Key = "GreatWorks", Name = T("AUTO_GREATWORKS"), Note = T("AUTO_GREATWORKS_NOTE"), Icon = "ICON_DISTRICT_THEATER", Paint = VIOLET, IsShared = true },
	{ Key = "Congress", Name = T("AUTO_CONGRESS"), Note = T("AUTO_CONGRESS_NOTE"), Icon = "ICON_STAT_RESOLUTIONS", Paint = COAST, IsShared = true, IsXP2 = true },
	{ Key = "Deals", Name = T("AUTO_DEALS"), Note = T("AUTO_DEALS_NOTE"), Icon = "ICON_DISTRICT_COMMERCIAL_HUB", Paint = PLAINS, IsShared = true, IsXP2 = true },
	{ Key = "Buy", Name = T("AUTO_BUY"), Note = T("AUTO_BUY_NOTE"), Icon = "ICON_UNITCOMMAND_GIFT", Paint = PLAINS, IsShared = true },
	{ Key = "Ask", Name = T("AUTO_ASK"), Note = T("AUTO_ASK_NOTE"), Icon = "ICON_CIVILOPEDIA_CONCEPTS", Paint = SLATE, IsShared = true },
	{ Key = "Save", Name = T("AUTO_SAVE"), Note = T("AUTO_SAVE_NOTE"), Icon = "ICON_UNITOPERATION_FORTIFY", Paint = SLATE },
};

-- Sets of switches. Unlimited moves, One religion and Save first are left out on purpose.
local PRESETS = {
	{ T("PRESET_LITTLE"), "Research,Promote,Quiet" },
	{ T("PRESET_ROUTINE"), "Research,Promote,Quiet,Envoys,Upgrade,Improve,Production,Trade,Policies,Governors,People,GreatWorks" },
	{ T("PRESET_MOST"), "Research,Promote,Quiet,Envoys,Upgrade,Improve,Production,Trade,Policies,Governors,People,GreatWorks,Congress,Deals,Buy,"
		.. "Beliefs,Missionaries,Tourism,Spies,Districts,Wonders,Movies,Heal,Build,Gold,Loyalty" },
	{ T("PRESET_OFF"), "" },
};

-- Auto Empire is another mod that makes the same choices. Then ours leave them to it.
local function IsLeftToAutoEmpire()
	return Try(function() return Modding.IsModActive("6f2f0c3e-51f4-4b0b-9a53-8d0c7e1ab942"); end) == true;
end

local function GetRecent()
	local did = Try(function() return ExposedMembers.CheatStudio.Did[Game.GetLocalPlayer()]; end) or {};
	if #did == 0 then return T("RECENT_NONE"); end
	return table.concat(did, "[NEWLINE]", 1, math.min(#did, 10));
end

local function ToggleSwitch(item)
	local isOn = not AskIsSwitchedOn(item.Key);
	if item.Key ~= "Save" then
		Send("SetSwitch", { target = m_target, key = item.Key, on = isOn and 1 or 0 });
		return;
	end
	SaveSetting("SaveFirst", isOn);
	SetStatus(T(isOn and "M_ON" or "M_OFF", item.Name), true);
	RefreshTiles(true);
	RefreshSlip();
end

local function AddHeroes(items)
	if GameInfo.HeroClasses == nil or Try(function() return Game.GetHeroesManager() ~= nil; end) ~= true then return; end
	table.insert(Tabs.Empire.Filters, 5, { "Hero", T("HEROES"), 60 });
	local list = {};
	for row in GameInfo.HeroClasses() do
		local item = MakeItem(Locale.Lookup(row.Name), "Hero", VIOLET, { "ICON_" .. row.UnitType .. "_PORTRAIT", "ICON_" .. row.UnitType }, row, "Hero");
		item.Options, item.Note = {}, T("HERO_NOTE");
		table.insert(list, item);
	end
	for _, item in ipairs(SortByName(list)) do table.insert(items, item); end
end

-- Last in the list, as only these have eras
local function AddPeople(items)
	local dater, list = MakeDater(), {};
	for row in GameInfo.GreatPersonIndividuals() do
		local kClass = GameInfo.GreatPersonClasses[row.GreatPersonClassType];
		local section = dater.OfEra(row.EraType);
		if kClass ~= nil and section ~= nil then
			local item = MakeItem(Locale.Lookup(row.Name), "Person", GRASS, { "ICON_" .. kClass.UnitType .. "_PORTRAIT" }, row, "Person");
			item.Options, item.Section, item.ClassName = {}, section, Locale.Lookup(kClass.Name);
			table.insert(list, item);
		end
	end
	for _, item in ipairs(SortByEra(list)) do table.insert(items, item); end
end

-- index -> player. The gameplay script is asked first, as it is up to date.
local function GetClaimed()
	local claimed = Try(function() return ExposedMembers.CheatStudio.GetClaimedPeople(); end);
	if claimed ~= nil then return claimed; end
	claimed = {};
	for _, entry in ipairs(Game.GetGreatPeople():GetPastTimeline()) do
		local row = GameInfo.GreatPersonIndividuals[entry.Individual];
		if row ~= nil and entry.Claimant ~= nil then claimed[row.Index] = entry.Claimant; end
	end
	return claimed;
end

Tabs.Empire = {
	-- What the automatic choices lean towards
	GOALS = {
		{ "NONE", T("GOAL_NONE") },
		{ "LEADER", T("GOAL_LEADER") },
		{ "SCIENCE", Locale.Lookup("LOC_YIELD_SCIENCE_NAME") },
		{ "CULTURE", Locale.Lookup("LOC_YIELD_CULTURE_NAME") },
		{ "FAITH", Locale.Lookup("LOC_UI_RELIGION_TITLE") },
		{ "DIPLOMACY", Locale.Lookup("LOC_HUD_REPORTS_TRADE_DIPLOMACY") },
		{ "WAR", T("GOAL_WAR") },
	},
	Label = Locale.Lookup("LOC_HUD_EMPIRE_LENS"), Hint = T("SEARCH"), Prompt = T("PICK_EMPIRE"), Filter = "All",
	Filters = { { "All", T("ALL"), 50 }, { "Treasury", T("TREASURY"), 80 }, { "GreatPeople", Locale.Lookup("LOC_PEDIA_GREATPEOPLE_TITLE"), 104 },
		{ "Person", T("PERSONS"), 70 }, { "Auto", T("AUTOMATIC"), 80 } },
	Options = { "Amount" },
	Build = function()
		local isAvailable = {
			Favor     = GameInfo.Units_XP2 ~= nil,
			Governors = GameInfo.Governors ~= nil,
			EraScore  = Game.GetEras ~= nil,
		};
		local items = {};
		for _, def in ipairs(EMPIRE_ITEMS) do
			if isAvailable[def[1]] ~= false then
				local item = MakeItem(def[2], "Treasury", def[3], nil, nil, def[1]);
				item.Glyph, item.Amount, item.Get = def[4], def[5], def[6];
				table.insert(items, item);
			end
		end
		if GameInfo.WMDs ~= nil then
			for row in GameInfo.WMDs() do
				local item = MakeItem(Locale.Lookup(row.Name), "Treasury", CLAY, { "ICON_UNITOPERATION_WMD_STRIKE" }, row, "WMD");
				item.Amount = 1;
				item.Get = function(p) return p:GetWMDs():GetWeaponCount(row.Index); end;
				table.insert(items, item);
			end
		end
		if GameInfo.Units_XP2 ~= nil then
			local item = MakeItem(T("LIGHT_YEARS"), "Treasury", OCEAN, { "ICON_DISTRICT_SPACEPORT" }, nil, "Science");
			item.Amount, item.More = 1, T("LIGHT_YEARS_NOTE");
			item.Get = function(p) return p:GetStats():GetScienceVictoryPoints(); end;
			table.insert(items, item);
		end
		for row in GameInfo.GreatPersonClasses() do
			local item = MakeItem(Locale.Lookup(row.Name), "GreatPeople", GRASS, { "ICON_" .. row.UnitType .. "_PORTRAIT" }, row, "GreatPeople");
			item.Amount = 100;
			item.Get = function(p) return p:GetGreatPeoplePoints():GetPointsTotal(row.Index); end;
			table.insert(items, item);
		end
		for _, def in ipairs(SWITCHES) do
			local item = MakeItem(def.Name, "Auto", def.Paint, { def.Icon }, nil, "Switch");
			item.Key, item.Note, item.Art, item.Options = def.Key, def.Note, def.Art, {};
			if def.IsShared and IsLeftToAutoEmpire() then item.Note = T("AUTO_EMPIRE_ON"); end
			local isThere = (def.Key ~= "Loyalty" and def.Key ~= "Governors") or GameInfo.Governors ~= nil;
			if isThere and (not def.IsXP2 or GameInfo.Units_XP2 ~= nil) then table.insert(items, item); end
		end
		local goal = MakeItem(T("GOAL"), "Auto", CLAY, { "ICON_CIVILOPEDIA_LEADERS" }, nil, "Goal");
		goal.Note, goal.Options = IsLeftToAutoEmpire() and T("AUTO_EMPIRE_ON") or T("GOAL_NOTE"), {};
		table.insert(items, goal);
		local presets = MakeItem(T("PRESETS"), "Auto", PLAINS, { "ICON_CIVILOPEDIA_CIVICS" }, nil, "Presets");
		presets.Note, presets.Options = T("PRESETS_NOTE"), {};
		table.insert(items, presets);
		local recent = MakeItem(T("RECENT"), "Auto", SLATE, { "ICON_CIVILOPEDIA_LEADERS" }, nil, "Recent");
		recent.Options = {};
		table.insert(items, recent);
		local item = MakeItem(T("AUTO_PLAY"), "Auto", OCEAN, { "ICON_UNITOPERATION_SKIP_TURN" }, nil, "Autoplay");
		item.Note, item.Amount = T("AUTO_PLAY_NOTE"), 10;
		table.insert(items, item);
		AddHeroes(items);
		AddPeople(items);
		return items;
	end,
	-- Hundreds of names would bury the rest, so under "All" they only come up in a search
	Update = function()
		local tab = Tabs.Empire;
		local isListed = tab.Filter ~= "All" or (Controls.Search:GetText() or "") ~= "";
		for _, item in ipairs(tab.Items) do
			if item.Kind == "Person" or item.Kind == "Hero" then item.IsHidden = not isListed; end
		end
		tab.Claimed = Try(GetClaimed) or {};
	end,
	IsOwned = function(item)
		if item.Kind == "Person" then return Tabs.Empire.Claimed[item.Row.Index] ~= nil; end
		if item.Kind == "Hero" then return Game.GetHeroesManager():IsHeroDiscovered(m_target, item.Row.Index); end
		return item.Kind == "Switch" and AskIsSwitchedOn(item.Key);
	end,
	Info = function(item)
		if item.Kind == "Recent" then return GetRecent(); end
		if item.Note ~= nil then return item.Note; end
		if item.Kind == "Person" then
			local claimant = Tabs.Empire.Claimed[item.Row.Index];
			return item.Section.Name .. "[NEWLINE]" .. item.ClassName .. (claimant ~= nil and "[NEWLINE]" .. PlayerName(claimant) or "");
		end
		local value = Try(function() return item.Get(Players[m_target]); end);
		return (value ~= nil and T("NOW_VALUE", math.floor(value)) or "") .. (item.More ~= nil and "[NEWLINE]" .. item.More or "");
	end,
	Actions = function(item)
		if item ~= nil and item.Kind == "Switch" then
			return { { Label = T(AskIsSwitchedOn(item.Key) and "TURN_OFF" or "TURN_ON"), Do = function() ToggleSwitch(item); end } };
		elseif item ~= nil and item.Kind == "Goal" then
			local now, actions = Try(function() return ExposedMembers.CheatStudio.GetGoal(m_target); end), {};
			for _, goal in ipairs(Tabs.Empire.GOALS) do
				table.insert(actions, { Label = goal[2], Enabled = goal[1] ~= now, Do = function() Send("SetGoal", { target = m_target, goal = goal[1] }); end });
			end
			return actions;
		elseif item ~= nil and item.Kind == "Recent" then
			return {};
		elseif item ~= nil and item.Kind == "Presets" then
			local actions = {};
			for _, preset in ipairs(PRESETS) do
				table.insert(actions, { Label = preset[1], Do = function() Send("SetSwitches", { target = m_target, keys = preset[2] }); end });
			end
			return actions;
		elseif item ~= nil and item.Kind == "Autoplay" then
			local turns = math.min(m_amount, Autoplay.Max);
			return { { Label = T("PLAY_TURNS", turns), Do = function()
				local obstacle = Autoplay.GetObstacle();
				if obstacle ~= nil then SetStatus(obstacle, false); return; end
				SaveThen(function() Autoplay.Start(turns); end, true);
			end } };
		end
		if item ~= nil and item.Kind == "Person" then
			return { { Label = T("RECRUIT"), Enabled = Tabs.Empire.Claimed[item.Row.Index] == nil, Do = function()
				Send("Recruit", { target = m_target, personType = item.Row.GreatPersonIndividualType });
			end } };
		elseif item ~= nil and item.Kind == "Hero" then
			return {
				{ Label = T("DISCOVER"), Do = function() Send("DiscoverHero", { target = m_target, heroType = item.Row.HeroClassType }); end },
				{ Label = T("SPAWN_CAPITAL"), Do = function() Send("SpawnUnit", { target = m_target, unitType = item.Row.UnitType, count = 1 }); end },
			};
		end
		local function Change(sign)
			if item.Kind == "WMD" then
				Send("Weapons", { target = m_target, weaponType = item.Row.WeaponType, amount = sign * m_amount });
			elseif item.Kind == "Science" then		-- can win the game
				local params = { target = m_target, kind = "Science", amount = m_amount };
				SaveThen(function() Send("Empire", params); end);
			elseif item.Kind == "GreatPeople" then
				Send("GreatPeople", { target = m_target, classType = item.Row.GreatPersonClassType, amount = m_amount });
			else
				Send("Empire", { target = m_target, kind = item.Kind, amount = sign * m_amount });
			end
		end
		local function ForAll(command) return function() Send(command, { target = m_target }); end; end
		return {
			{ Label = T("ADD"), Enabled = item ~= nil, Do = function() Change(1); end },
			{ Label = T("TAKE"), Enabled = item ~= nil and CAN_TAKE[item.Kind] == true, Do = function() Change(-1); end },
			{ Label = T("HEAL_ALL"), Do = ForAll("HealAllUnits") },
			{ Label = T("MOVES_ALL"), Do = ForAll("RestoreAllMoves"), Tip = T("MOVES_ALL_TIP") },
			{ Label = T("REPAIR_ALL"), Do = ForAll("HealAllCities") },
			{ Label = T("CLAIM_ALL"), Do = function() SaveThen(ForAll("ClaimAllTiles")); end, Tip = T("CLAIM_TIP") },
			{ Label = T("REVEAL"), Do = ForAll("RevealMap"), Tip = T("REVEAL_TIP") },
		};
	end,
};
end -- Empire tab

-- ===========================================================================
-- Religion tab: followers in one city or all of them, new religions, and beliefs
-- ===========================================================================
do -- Religion tab
local BELIEF_PAINT = { BELIEF_CLASS_PANTHEON = SLATE, BELIEF_CLASS_FOLLOWER = GRASS, BELIEF_CLASS_WORSHIP = PLAINS,
	BELIEF_CLASS_FOUNDER = OCEAN, BELIEF_CLASS_ENHANCER = VIOLET };
local m_world	= { Founder = {}, Taken = {} };		-- which religions and beliefs are in use
local m_wanted	= { Key = "", Count = 0 };			-- the number on the stepper, for one religion in one city

-- Followers of a religion in the chosen city and in all cities of the chosen player
local function AskFollowers(item)
	return Try(function() return ExposedMembers.CheatStudio.GetFollowers(m_cityOwner, m_cityID, m_target, item.Row.Index); end)
		or { City = 0, Population = 0, Total = 0 };
end

-- Starts at the current number, and does so again when that changes
local function GetWanted(item)
	if item == nil or item.Group ~= "Founded" then return 0; end
	local count = AskFollowers(item);
	local key = table.concat({ item.Row.Index, m_cityOwner, m_cityID, count.City }, ",");
	if m_wanted.Key ~= key then m_wanted.Key, m_wanted.Count = key, count.City; end
	m_wanted.Count = math.max(0, math.min(m_wanted.Count, count.Population));
	return m_wanted.Count;
end

Tabs.Religion = {
	Label = Locale.Lookup("LOC_UI_RELIGION_TITLE"), Hint = T("SEARCH"), Prompt = T("PICK_RELIGION"), Filter = "Founded",
	Filters = { { "Founded", Locale.Lookup("LOC_PEDIA_RELIGIONS_TITLE"), 84 }, { "New", T("NOT_FOUNDED"), 84 }, { "Belief", T("BELIEFS"), 84 } },
	Options = { "City" },
	StartsAtTop = true,
	GetWanted = GetWanted,
	Step = function(change) m_wanted.Count = m_wanted.Count + change; end,
	Build = function()
		local religions, beliefs, classes = {}, {}, {};
		for row in GameInfo.Religions() do
			if not row.Pantheon then
				table.insert(religions, MakeItem(Locale.Lookup(row.Name), "New", SLATE, { "ICON_" .. row.ReligionType }, row, "Religion"));
			end
		end
		SortByName(religions);
		for row in GameInfo.BeliefClasses() do
			table.insert(classes, { Type = row.BeliefClassType, Order = row.AdoptionOrder, Section = { Order = 0, Name = Locale.Lookup(row.Name) } });
		end
		table.sort(classes, function(a, b)
			if a.Order ~= b.Order then return a.Order < b.Order; end
			return a.Type < b.Type;
		end);
		for row in GameInfo.Beliefs() do
			local item = MakeItem(Locale.Lookup(row.Name), "Belief", BELIEF_PAINT[row.BeliefClassType] or COAST, { "ICON_" .. row.BeliefType }, row, "Belief");
			item.Text, item.Options = Locale.Lookup(row.Description), {};
			table.insert(beliefs, item);
		end
		SortByName(beliefs);
		for _, class in ipairs(classes) do
			for _, item in ipairs(beliefs) do
				if item.Row.BeliefClassType == class.Type then
					item.Section = class.Section;
					table.insert(religions, item);
				end
			end
		end
		return religions;
	end,
	-- Religions are founded and named during the game
	Update = function()
		m_world = Try(function() return ExposedMembers.CheatStudio.GetReligions(); end) or m_world;
		for _, item in ipairs(Tabs.Religion.Items) do
			if item.Kind == "Religion" then
				local isFounded = m_world.Founder[item.Row.Index] ~= nil;
				item.Group = isFounded and "Founded" or "New";
				item.Paint = isFounded and VIOLET or SLATE;
				item.Options = isFounded and { "City", "Followers" } or { "City" };
				-- The nameless ones are for the player to name, which only the game's own screen can do
				item.IsHidden = not isFounded and item.Row.RequiresCustomName == true;
				local name = isFounded and Try(function() return Locale.Lookup(Game.GetReligion():GetName(item.Row.Index)); end) or Locale.Lookup(item.Row.Name);
				if name ~= item.Name then item.Name, item.Search = name, Locale.ToLower(name); end
			end
		end
	end,
	-- A tick means the religion most of the city follows, or a belief that is taken
	IsOwned = function(item)
		if item.Kind == "Belief" then return m_world.Taken[item.Row.Index] == true; end
		return item.Group == "Founded" and AskFollowers(item).IsMain == true;
	end,
	Info = function(item)
		if item.Kind == "Belief" then return item.Text; end
		if item.Group == "New" then return T("NOT_FOUNDED"); end
		local pCity, count = FindCity(), AskFollowers(item);
		local total = T("FAITH_TOTAL", count.Total);
		if pCity == nil then return total; end
		return T("FAITH_CITY", Locale.Lookup(pCity:GetName()), count.City, count.Population) .. "[NEWLINE]" .. total;
	end,
	Actions = function(item)
		if item ~= nil and item.Kind == "Belief" then
			return { { Label = T("ADD_BELIEF"), Do = function() Send("AddBelief", { target = m_target, belief = item.Row.Index }); end } };
		end
		local hasCity = FindCity() ~= nil;
		if item ~= nil and item.Group == "New" then
			return { { Label = Locale.Lookup("LOC_UNITOPERATION_FOUND_RELIGION_DESCRIPTION"), Tip = T("FOUND_RELIGION_TIP"), Do = function()
				Send("FoundReligion", { target = m_target, religion = item.Row.Index, owner = m_cityOwner, cityID = m_cityID });
			end } };
		end
		local wanted = GetWanted(item);
		-- A city-state has one city, so there "all" means all city-states
		local isState = CityPick.IsCityState(m_target);
		local function Edit(label, edit, isAll)
			return { Label = label, Enabled = item ~= nil and (isAll or hasCity), Tip = edit ~= "Convert" and T("FAITH_TIP") or "", Do = function()
				local params = { edit = edit, religion = item.Row.Index, target = m_target, states = isAll and isState };
				if not isAll then params.owner, params.cityID = m_cityOwner, m_cityID; end
				Send("EditFaith", params);
			end };
		end
		return {
			{ Label = T("SET_FOLLOWERS", wanted), Enabled = item ~= nil and hasCity, Do = function()
				Send("SetFollowers", { owner = m_cityOwner, cityID = m_cityID, religion = item.Row.Index, count = wanted });
			end },
			Edit(T("CONVERT"), "Convert"),
			Edit(isState and T("CONVERT_STATES") or T("CONVERT_ALL"), "Convert", true),
			Edit(T("FAITH_REMOVE"), "Remove"),
			Edit(isState and T("REMOVE_STATES") or T("FAITH_REMOVE_ALL"), "Remove", true),
			Edit(T("FAITH_ONLY"), "KeepOnly"),
			Edit(isState and T("ONLY_STATES") or T("FAITH_ONLY_ALL"), "KeepOnly", true),
		};
	end,
};
end -- Religion tab

-- ===========================================================================
-- Diplomacy tab: what the chosen player is to everyone else
-- ===========================================================================
local GetTurnsToPeace;	-- also needed by the events
do -- Diplomacy tab
local RELATION_PAINT	= { War = CLAY, Peace = GRASS, Allied = OCEAN, Unmet = SLATE };
local RELATION_NAME		= {
	War = Locale.Lookup("LOC_DIPLO_STATE_WAR_NAME"), Peace = Locale.Lookup("LOC_DIPLOPANEL_AT_PEACE"),
	Allied = Locale.Lookup("LOC_DIPLO_STATE_ALLIED_NAME"), Unmet = T("NOT_MET"),
};

-- Asks the gameplay script first, like AskIsOwned. Returns the relation, whether there is a delegation and whether they are friends.
local function AskRelation(playerID, otherID)
	local relation, hasDelegation, isFriend = nil, false, false;
	Try(function() relation, hasDelegation, isFriend = ExposedMembers.CheatStudio.GetRelation(playerID, otherID); end);
	if relation ~= nil then return relation, hasDelegation, isFriend; end
	local pDiplomacy = Players[playerID]:GetDiplomacy();
	if pDiplomacy:IsAtWarWith(otherID) then return "War", false; end
	return pDiplomacy:HasMet(otherID) and "Peace" or "Unmet", false;
end

-- The game's rules keep a war going for a number of turns
function GetTurnsToPeace(playerID, otherID)
	return Try(function()
		local began = Players[playerID]:GetDiplomacy():GetAtWarChangeTurn(otherID);
		return GlobalParameters.DIPLOMACY_WAR_MIN_TURNS + began - Game.GetCurrentGameTurn();
	end) or 0;
end

-- What a leader thinks of a player: the name of the state and the sum of the reasons the game lists
local function GetOpinion(leaderID, playerID)
	return Try(function()
		local pAI = Players[leaderID]:GetDiplomaticAI();
		local score = 0;
		for _, reason in ipairs(pAI:GetDiplomaticModifiers(playerID) or {}) do score = score + reason.Score; end
		score = math.floor(score + 0.5);
		local name = Locale.Lookup(GameInfo.DiplomaticStates[pAI:GetDiplomaticStateIndex(playerID)].Name);
		return name .. " (" .. (score > 0 and "+" or "") .. score .. ")";
	end);
end

Tabs.Diplomacy = {
	Label = Locale.Lookup("LOC_HUD_REPORTS_TRADE_DIPLOMACY"), Hint = T("SEARCH"), Prompt = T("PICK_DIPLOMACY"), Filter = "All",
	Filters = { { "All", T("ALL"), 40 }, { "War", RELATION_NAME.War, 68, nil, CLAY }, { "Peace", RELATION_NAME.Peace, 76, nil, GRASS },
		{ "Allied", RELATION_NAME.Allied, 68, nil, OCEAN }, { "Unmet", RELATION_NAME.Unmet, 76, nil, SLATE } },
	Options = {},
	StartsAtTop = true,
	Build = function()
		local items = {};
		local function AddAll(ids, sectionName, iconMethod, isMajor)
			local section = { Order = 0, Name = sectionName };
			local list = {};
			for _, playerID in ipairs(ids) do
				local pConfig = PlayerConfigurations[playerID];
				-- The game counts free cities as a city-state at war with everyone
				if pConfig:GetCivilizationTypeName() ~= "CIVILIZATION_FREE_CITIES" then
					local item = MakeItem(Locale.Lookup(pConfig:GetCivilizationShortDescription()), "Unmet", SLATE,
						{ "ICON_" .. pConfig[iconMethod](pConfig) });
					item.PlayerID, item.IsMajor, item.Section = playerID, isMajor, section;
					table.insert(list, item);
				end
			end
			for _, item in ipairs(SortByName(list)) do table.insert(items, item); end
		end
		AddAll(PlayerManager.GetAliveMajorIDs(), Locale.Lookup("LOC_CITY_STATES_CIVILIZATION_HEADER"), "GetLeaderTypeName", true);
		AddAll(PlayerManager.GetAliveMinorIDs(), Locale.Lookup("LOC_CITY_STATES_TITLE"), "GetCivilizationTypeName", false);
		return items;
	end,
	-- Relations change all the time, so every refresh starts here
	Update = function()
		local tab = Tabs.Diplomacy;
		for _, item in ipairs(tab.Items) do
			item.IsHidden = item.PlayerID == m_target or not Players[item.PlayerID]:IsAlive();
			if not item.IsHidden then
				item.Group, item.HasDelegation, item.IsFriend = AskRelation(m_target, item.PlayerID);
				item.Paint = RELATION_PAINT[item.Group];
			elseif tab.Pick == item then
				tab.Pick = nil;
			end
		end
	end,
	Info = function(item)
		local text = RELATION_NAME[item.Group];
		if item.Group == "War" then
			local turns = GetTurnsToPeace(m_target, item.PlayerID);
			if turns > 0 then text = Locale.Lookup("LOC_DIPLOPANEL_AT_WAR_TURNS", turns); end
		end
		if not item.IsMajor or item.Group == "Unmet" or not Players[m_target]:IsMajor() then return text; end
		local opinion = GetOpinion(item.PlayerID, m_target);
		if opinion ~= nil then text = text .. "[NEWLINE]" .. T("OPINION", opinion); end
		if item.IsFriend then text = text .. ", " .. Locale.Lookup("LOC_DIPLO_STATE_DECLARED_FRIEND_NAME"); end
		if item.HasDelegation then text = text .. "[NEWLINE]" .. T("DELEGATION_SENT"); end
		return text;
	end,
	Actions = function(item)
		local relation = item ~= nil and item.Group or "Unmet";
		local function Do(command, relationWanted)
			return function() Send(command, { target = m_target, other = item.PlayerID, relation = relationWanted }); end;
		end
		local actions = {};
		if relation == "Unmet" then
			table.insert(actions, { Label = T("MEET"), Enabled = item ~= nil, Do = Do("Meet") });
		elseif relation == "War" then
			table.insert(actions, { Label = Locale.Lookup("LOC_DIPLOACTION_MAKE_PEACE_NAME"), Do = Do("SetRelation", "Peace") });
		else
			local isAllied = relation == "Allied";
			table.insert(actions, { Label = Locale.Lookup("LOC_DIPLOACTION_DECLARE_FORMAL_WAR_NAME"), Enabled = not isAllied,
				Tip = isAllied and T("E_ALLIED") or "", Do = Do("SetRelation", "War") });
			-- City-states know neither delegations nor alliances
			if item.IsMajor and Players[m_target]:IsMajor() then
				table.insert(actions, isAllied
					and { Label = Locale.Lookup("LOC_DIPLO_RENEW_ALLIANCE_BUTTON_REJECT"), Do = Do("SetRelation", "EndAlliance") }
					or { Label = T("ALLY"), Do = Do("SetRelation", "Ally") });
				table.insert(actions, { Label = Locale.Lookup("LOC_DIPLOACTION_DECLARE_FRIENDSHIP_NAME"),
					Enabled = not item.IsFriend, Do = Do("Befriend") });
				table.insert(actions, { Label = Locale.Lookup("LOC_DIPLOACTION_DIPLOMATIC_DELEGATION_NAME"),
					Enabled = not item.HasDelegation, Do = Do("SendDelegation") });
			end
		end
		table.insert(actions, { Label = T("MEET_ALL"), Tip = T("MEET_ALL_TIP"),
			Do = function() Send("MeetAll", { target = m_target }); end });
		return actions;
	end,
};
end -- Diplomacy tab

-- ===========================================================================
-- Window
-- ===========================================================================
local function BuildPlayerPullDown()
	local ids = { Game.GetLocalPlayer() };
	for _, list in ipairs({ PlayerManager.GetAliveMajorIDs(), PlayerManager.GetAliveMinorIDs() }) do
		for _, playerID in ipairs(list) do
			-- Free Cities is always in the game, even while there are none
			local isEmpty = not Players[playerID]:IsMajor() and not CityPick.IsCityState(playerID) and CityPick.GetFirst(playerID) == nil;
			if playerID ~= ids[1] and not isEmpty then table.insert(ids, playerID); end
		end
	end

	local isTargetAlive = false;
	Controls.PlayerPullDown:ClearEntries();
	for _, playerID in ipairs(ids) do
		if playerID == m_target then isTargetAlive = true; end
		local inst = {};
		Controls.PlayerPullDown:BuildEntry("InstanceOne", inst);
		inst.Button:SetText(PlayerName(playerID));
		inst.Button:RegisterCallback(Mouse.eLClick, function()
			m_target = playerID;
			UseCity(CityPick.GetFirst(playerID));
			Controls.PlayerPullDown:GetButton():SetText(PlayerName(playerID));
			RefreshTiles(true);
			RefreshSlip();
		end);
	end
	Controls.PlayerPullDown:CalculateInternals();
	if not isTargetAlive then m_target = ids[1]; end
	Controls.PlayerPullDown:GetButton():SetText(PlayerName(m_target));
end

local function ShowTab(key)
	local tab = Tabs[key];
	m_tab = key;
	DropFocus();
	Controls.Search:ClearString();
	SetFitted(Controls.SearchHint, tab.Hint, 175, 14);
	for tabKey, other in pairs(Tabs) do
		SetMarked(other.Inst, tabKey == key);
		for _, inst in pairs(other.Chips.Items) do inst.Button:SetHide(tabKey ~= key); end
	end
	Controls.FilterStack:CalculateSize();
	Controls.TargetArea:SetHide(tab.HidesPlayer or false);
	RefreshTiles();
	RefreshSlip();
end

function OpenWindow()
	if Autoplay.IsOn or Game.GetLocalPlayer() < 0 or CheatStudio_IsHandingOver() then return; end
	BuildPlayerPullDown();
	if FindCity() == nil then UseCity(CityPick.GetFirst(m_target)); end
	Controls.Window:SetHide(false);
	ShowTab(m_tab);
	print("window opened on " .. m_tab .. ". Layer hidden: " .. tostring(ContextPtr:IsHidden())
		.. ", position: " .. tostring(Try(function() local x, y = Controls.Window:GetScreenOffset(); return x .. "," .. y; end)));
end

local function ToggleWindow()
	if m_isPlacing then
		StopPlacing(true);
	elseif IsWindowOpen() then
		CloseWindow();
	else
		OpenWindow();
	end
end

local function BuildTabs()
	for _, key in ipairs(TAB_ORDER) do
		local tab = Tabs[key];
		tab.Items = tab.Build();
		tab.Inst = {};
		ContextPtr:BuildInstanceForControl("TabInstance", tab.Inst, Controls.TabStack);
		SetFitted(tab.Inst.Text, tab.Label, 79, 18);
		OnClick(tab.Inst.Button, function() ShowTab(key); end);
		tab.Chips = BuildChips(Controls.FilterStack, tab.Filters, function(filter)
			tab.Filter = filter;
			tab.Chips.Select(filter);
			RefreshTiles();
			RefreshSlip();
		end, true);
		tab.Chips.Select(tab.Filter);
	end
	Controls.TabStack:CalculateSize();
end

-- ===========================================================================
-- Quick bar for the selected unit or city
-- ===========================================================================
local function SendForUnit(command, extra)
	local pUnit = UI.GetHeadSelectedUnit();
	if pUnit == nil then SetStatus(T("SELECT_UNIT"), false); return; end
	local params = extra or {};
	params.owner, params.unitID = pUnit:GetOwner(), pUnit:GetID();
	Send(command, params);
end

local function SendForCity(command, extra)
	local pCity = UI.GetHeadSelectedCity();
	if pCity == nil then SetStatus(T("SELECT_CITY"), false); return; end
	local params = extra or {};
	params.owner, params.cityID = pCity:GetOwner(), pCity:GetID();
	Send(command, params);
end

local function GetFormation(pUnit)
	local eFormation = pUnit:GetMilitaryFormation();
	if eFormation == MilitaryFormationTypes.CORPS_FORMATION then return 1; end
	if eFormation == MilitaryFormationTypes.ARMY_FORMATION then return 2; end
	return 0;
end

local function ResetDeleteButton()
	if m_confirmDelete then SetStatus("", true); end
	m_confirmDelete = false;
	SetFitted(m_deleteButton.Text, T("DELETE"), 102, 14);
end

local function RefreshQuickBar()
	ResetDeleteButton();
	local pUnit = UI.GetHeadSelectedUnit();
	local pCity = UI.GetHeadSelectedCity();
	Controls.QuickBar:SetHide(m_isBarOff or (pUnit == nil and pCity == nil));
	Controls.QuickUnitActions:SetHide(pUnit == nil);
	Controls.QuickCityActions:SetHide(pUnit ~= nil or pCity == nil);
	Controls.QuickBar:SetSizeY(pUnit ~= nil and 148 or 114);		-- three rows of buttons, or two
	Controls.DockUnit:SetHide(pUnit == nil);
	Controls.DockCity:SetHide(pUnit ~= nil or pCity == nil);
	Controls.DockHint:SetHide(pUnit ~= nil or pCity ~= nil);
	local name, info, more = "", "", "";
	if pUnit ~= nil then
		local kUnit = GameInfo.Units[pUnit:GetUnitType()];
		local maxHP = pUnit:GetMaxDamage();
		local given = Try(function() return ExposedMembers.CheatStudio.GetUnitName(pUnit:GetOwner(), pUnit:GetID()); end) or pUnit:GetName();
		if given ~= pUnit:GetName() then print("the window still has the old name: " .. pUnit:GetName()); end
		name = WithFormation(Locale.Lookup(given), kUnit, GetFormation(pUnit));
		info = T("STAT_HEALTH", (maxHP - pUnit:GetDamage()) .. "/" .. maxHP);
		more = ", " .. T("STAT_MOVES", pUnit:GetMovementMovesRemaining() .. "/" .. pUnit:GetMaxMoves());
	elseif pCity ~= nil then
		name = Locale.Lookup(pCity:GetName());
		info = T("STAT_POPULATION", pCity:GetPopulation());
	end
	Controls.QuickName:SetText(name);
	Controls.QuickInfo:SetText(info .. more);
	Controls.DockName:SetText(name);
	Controls.DockInfo:SetText(info);
end

local function SetBarOff(isOff)
	m_isBarOff = isOff;
	Controls.LaunchButton:SetToolTipString(T(isOff and "LAUNCH_SHOW" or "LAUNCH_HIDE"));
	RefreshQuickBar();
	SaveSetting("BarOff", isOff);
	print("quick bar " .. (isOff and "off" or "on"));
end

local function OpenTab(key, filter, kind)
	local tab = Tabs[key];
	m_tab = key;
	tab.Filter = filter;
	tab.Chips.Select(filter);
	for _, item in ipairs(tab.Items) do
		if kind ~= nil and item.Kind == kind then tab.Pick = item; end
	end
	if IsWindowOpen() then ShowTab(key); else OpenWindow(); end
end

-- Shared by the quick bar and the docked menu, which leaves out BarOnly. Icon, Glyph, Foot and Paint are for the docked tiles.
local UNIT_ACTIONS = {
	{ Label = T("HEAL"), Tip = T("HEAL_TIP"), Icon = "ICON_UNITOPERATION_HEAL",
		Do = function() SendForUnit("HealUnit"); end },
	{ Label = T("MOVES"), Tip = T("MOVES_TIP"), Icon = "ICON_UNITOPERATION_MOVE_TO",
		Do = function() SendForUnit("RestoreMoves"); end },
	{ Label = T("MOVES5"), Tip = T("MOVES5_TIP"), Icon = "ICON_UNITOPERATION_MOVE_TO", Foot = "+5",
		Do = function() SendForUnit("AddMoves", { amount = 5 }); end },
	{ Label = T("LEVELUP"), Tip = T("LEVELUP_TIP"), Icon = "ICON_UNITCOMMAND_PROMOTE",
		Do = function() SendForUnit("LevelUp"); end },
	{ Label = T("PROMOTIONS"), Tip = T("PROMOTIONS_TIP"), Icon = "ICON_CIVILOPEDIA_UNITPROMOTIONS", Paint = SLATE,
		Do = function() OpenTab("Units", "Selected"); end },
	{ Label = T("CHARGES"), Tip = T("CHARGES_TIP"), Icon = "ICON_UNITOPERATION_BUILD_IMPROVEMENT",
		Do = function() SendForUnit("RefillCharges"); end },
	{ Label = T("TELEPORT"), Tip = T("TELEPORT_TIP"), Icon = "ICON_UNITOPERATION_TELEPORT_TO_CITY",
		Do = function()
			local pUnit = UI.GetHeadSelectedUnit();
			if pUnit == nil then SetStatus(T("SELECT_UNIT"), false); return; end
			local owner, unitID = pUnit:GetOwner(), pUnit:GetID();		-- placing deselects it
			StartPlacing(T("TELEPORT") .. ": " .. Locale.Lookup(pUnit:GetName()), function(x, y)
				Send("Teleport", { owner = owner, unitID = unitID, x = x, y = y });
			end, "FromBar");
		end },
	{ Label = T("RENAME"), Tip = T("RENAME_TIP"), BarOnly = true,
		Do = function() OpenTab("Units", "Selected", "Rename"); end },
	{ Label = T("CORPS"), Tip = T("CORPS_TIP"), Icon = "ICON_UNITCOMMAND_FORM_CORPS",
		Do = function() SendForUnit("SetFormation", { formation = 1 }); end },
	{ Label = T("ARMY"), Tip = T("ARMY_TIP"), Icon = "ICON_UNITCOMMAND_FORM_ARMY",
		Do = function() SendForUnit("SetFormation", { formation = 2 }); end },
	{ Label = T("DUPLICATE"), Tip = T("DUPLICATE_TIP"), Icon = "ICON_UNITCOMMAND_GIFT",
		Do = function()
			local pUnit = UI.GetHeadSelectedUnit();
			SendForUnit("DuplicateUnit", { formation = pUnit ~= nil and GetFormation(pUnit) or 0 });
		end },
	{ Label = T("DELETE"), Tip = T("DELETE_TIP"), Icon = "ICON_UNITCOMMAND_DELETE", Paint = SLATE,
		Do = function()
			if m_confirmDelete then
				ResetDeleteButton();
				SendForUnit("DeleteUnit");
			else
				m_confirmDelete = true;
				SetFitted(m_deleteButton.Text, T("DELETE_ASK"), 102, 14);
				SetStatus(T("DELETE_STATUS"), false);
			end
		end },
};

local CITY_ACTIONS = {
	{ Label = T("REPAIR"), Tip = T("REPAIR_CITY_TIP"), Icon = "ICON_UNITOPERATION_REPAIR",
		Do = function() SendForCity("HealCity"); end },
	{ Label = T("BUILD"), Tip = T("BUILD_TIP"), Glyph = "[ICON_ProductionLarge]",
		Do = function() SendForCity("FinishProduction"); end },
	{ Label = T("LOYALTY"), Tip = T("LOYALTY_TIP"), Icon = "ICON_CIVILOPEDIA_GOVERNORS",
		Do = function() SendForCity("FullLoyalty"); end },
	{ Label = Locale.Lookup("LOC_PEDIA_BUILDINGS_TITLE"), Tip = T("BUILDINGS_TIP"), Icon = "ICON_CIVILOPEDIA_BUILDINGS", Paint = SLATE,
		Do = function() OpenTab("City", "Building"); end },
	{ Label = T("POPULATION", "+1"), Tip = "", Icon = "ICON_CITIZEN", Foot = "+1",
		Do = function() SendForCity("AddPopulation", { amount = 1 }); end },
	{ Label = T("POPULATION", "+5"), Tip = "", Icon = "ICON_CITIZEN", Foot = "+5",
		Do = function() SendForCity("AddPopulation", { amount = 5 }); end },
	{ Label = T("POPULATION", "-1"), Tip = "", Icon = "ICON_CITIZEN", Foot = "-1",
		Do = function() SendForCity("AddPopulation", { amount = -1 }); end },
	{ Label = Locale.Lookup("LOC_PEDIA_DISTRICTS_TITLE"), Tip = T("DISTRICTS_TIP"), Icon = "ICON_CIVILOPEDIA_DISTRICTS", Paint = SLATE,
		Do = function() OpenTab("City", "District"); end },
};

local function BuildQuickBar()
	local function Add(stack, action)
		local inst = {};
		ContextPtr:BuildInstanceForControl("QuickInstance", inst, stack);
		SetFitted(inst.Text, action.Label, 102, 14);
		inst.Button:SetToolTipString(action.Tip);
		OnClick(inst.Button, action.Do);
		return inst;
	end
	-- Delete comes last, and its button has to change its text
	for _, action in ipairs(UNIT_ACTIONS) do m_deleteButton = Add(Controls.QuickUnitActions, action); end
	for _, action in ipairs(CITY_ACTIONS) do Add(Controls.QuickCityActions, action); end
	Controls.QuickUnitActions:CalculateSize();
	Controls.QuickCityActions:CalculateSize();
end

-- ===========================================================================
-- Docked menu in the World Tracker, above research. Always acts on the player whose turn it is, which changes in hotseat.
-- ===========================================================================
local function GetEmpireActions()
	local actions = {};
	for _, item in ipairs(Tabs.Empire.Items) do
		if item.Group == "Treasury" and item.Glyph ~= nil then
			local function Change(sign)
				return function() Send("Empire", { target = Game.GetLocalPlayer(), kind = item.Kind, amount = sign * item.Amount }); end;
			end
			local canTake = CAN_TAKE[item.Kind] == true;
			table.insert(actions, { Label = "+" .. item.Amount .. " " .. item.Name, Foot = "+" .. item.Amount, Glyph = item.Glyph,
				Paint = item.Paint, Do = Change(1), Undo = canTake and Change(-1) or nil,
				Tip = canTake and T("TAKE_TIP") or "" });
		end
	end
	table.insert(actions, { Label = T("FINISH_TECH"), Tip = "", Glyph = "[ICON_ScienceLarge]", Paint = OCEAN,
		Do = function() FinishCurrent("Tech", Game.GetLocalPlayer()); end });
	table.insert(actions, { Label = T("FINISH_CIVIC"), Tip = "", Glyph = "[ICON_CultureLarge]", Paint = VIOLET,
		Do = function() FinishCurrent("Civic", Game.GetLocalPlayer()); end });
	table.insert(actions, { Label = T("STRATEGIC10"), Tip = T("STOCK_TIP"), Icon = "ICON_RESOURCE_IRON", Foot = "+10", Paint = CLAY,
		Do = function() Send("AddResourceClass", { target = Game.GetLocalPlayer(), class = "RESOURCECLASS_STRATEGIC", amount = 10 }); end });
	table.insert(actions, { Label = T("HEAL_ALL"), Tip = "", Icon = "ICON_UNITOPERATION_HEAL", Foot = T("ALL"), Paint = GRASS,
		Do = function() Send("HealAllUnits", { target = Game.GetLocalPlayer() }); end });
	table.insert(actions, { Label = T("WHOLE_MAP_TOGGLE"), Tip = T("WHOLE_MAP_TIP"),
		Icon = "ICON_UNITOPERATION_AUTO_EXPLORE", Paint = COAST,
		Do = function() Send("ToggleObserver", { owner = Game.GetLocalPlayer() }); end });
	return actions;
end

-- Rows interlock like the big tiles. isShort leaves one tile out of every second row.
local function BuildDockTiles(parent, actions, columns, isShort, paint)
	local DOCK_STEP_X, DOCK_STEP_Y = 47, 41;
	local column, row = 0, 0;
	for _, action in ipairs(actions) do if not action.BarOnly then
		local inst = {};
		ContextPtr:BuildInstanceForControl("DockTileInstance", inst, parent);
		inst.Tile:SetOffsetVal(column * DOCK_STEP_X + (row % 2) * math.floor(DOCK_STEP_X / 2), row * DOCK_STEP_Y);
		inst.Paint:SetTexture(48 * (action.Paint or paint), 0, "CheatStudio_TilesSmall.dds");
		SetIcon(inst.Icon, { action.Icon }, DOCK_SIZES);
		inst.Glyph:SetText(action.Glyph or "");
		inst.Foot:SetText(action.Foot or "");
		if action.Foot ~= nil then
			inst.Icon:SetOffsetVal(0, -8);
			inst.Glyph:SetOffsetVal(0, -8);
		end
		inst.Button:SetToolTipString(action.Label .. (action.Tip ~= "" and "[NEWLINE]" .. action.Tip or ""));
		OnClick(inst.Button, action.Do);
		if action.Undo ~= nil then
			inst.Button:RegisterCallback(Mouse.eRClick, function()
				UI.PlaySound("Play_UI_Click");
				action.Undo();
			end);
		end
		-- The line at the bottom names the tile under the mouse, then goes back to the last result
		inst.Button:RegisterCallback(Mouse.eMouseEnter, function()
			inst.Hover:SetHide(false);
			Controls.DockStatus:SetText(action.Label);
			Controls.DockStatus:SetColor(LIGHT_TEXT);
		end);
		inst.Button:RegisterCallback(Mouse.eMouseExit, function()
			inst.Hover:SetHide(true);
			SetStatus(m_status[1], m_status[2]);
		end);
		column = column + 1;
		if column == columns - ((isShort and row % 2 == 1) and 1 or 0) then column, row = 0, row + 1; end
	end end
end

local function RefreshDock()
	local DOCK_HEIGHT, DOCK_FOLDED = 270, 30;
	local isShown = m_isDocked and m_tracker ~= nil;
	Controls.DockPanel:SetHide(not isShown);
	Controls.DockBody:SetHide(m_isFolded);
	Controls.DockFoldMark:SetText(m_isFolded and "+" or "-");
	Controls.DockPanel:SetSizeY(m_isFolded and DOCK_FOLDED or DOCK_HEIGHT);
	Controls.DockCheck:SetCheck(m_isDocked);
	SetMarked({ Marker = Controls.DockMarker, Text = Controls.DockText }, m_isDocked, true);
	if m_tracker ~= nil then
		m_tracker:CalculateSize();
		m_tracker:ReprocessAnchoring();
	end
end

local function ToggleDocked()
	m_isDocked = not m_isDocked;
	SaveSetting("Docked", m_isDocked);
	RefreshDock();
	print("docked menu " .. (m_isDocked and "on" or "off"));
end

local function ToggleFolded()
	m_isFolded = not m_isFolded;
	SaveSetting("Folded", m_isFolded);
	RefreshDock();
end

local function BuildDock()
	m_isDocked = LoadSetting("Docked", true);
	m_isFolded = LoadSetting("Folded", false);
	BuildDockTiles(Controls.DockEmpire, GetEmpireActions(), 6, true);
	BuildDockTiles(Controls.DockUnit, UNIT_ACTIONS, 6, true, CLAY);
	BuildDockTiles(Controls.DockCity, CITY_ACTIONS, 4, false, GRASS);
	OnClick(Controls.DockHeader, ToggleFolded);
	OnClick(Controls.DockOpen, function() if not IsWindowOpen() then ToggleWindow(); end end);
	OnClick(Controls.DockToggle, ToggleDocked);
	Controls.DockCheck:RegisterCheckHandler(ToggleDocked);
end

local function AttachDock()
	m_tracker = ContextPtr:LookUpControl("/InGame/WorldTracker/PanelStack");
	if m_tracker ~= nil then
		Controls.DockPanel:ChangeParent(m_tracker);
		m_tracker:AddChildAtIndex(Controls.DockPanel, 1);	-- right below the tracker's heading
	end
	local sibling = ContextPtr:LookUpControl("/InGame/WorldTracker/ResearchCheckButton");
	if sibling ~= nil then
		local list = sibling:GetParent();
		Controls.DockCheckHolder:ChangeParent(list);
		Controls.DockCheckHolder:SetHide(false);
		list:CalculateSize();
	end
	RefreshDock();
	print("dock attached. Tracker found: " .. tostring(m_tracker ~= nil) .. ", list found: " .. tostring(sibling ~= nil));
end
-- ===========================================================================
-- Events
-- ===========================================================================
local OnMovesChanged;		-- see Unlimited moves below
local Stay = {};			-- keeps the unit selected, same place

-- What the game tells the interface about techs, buildings and districts can lag behind
-- the result of a command, so ticks and states are read again a moment later.
-- There is one update function for the whole window, so both waits share it.
function Stay.OnUpdate(seconds)
	if Autoplay.Time ~= nil then Autoplay.HandOver(seconds); end
	if Stay.Wait ~= nil then
		Stay.Wait = Stay.Wait - seconds;
		if Stay.Wait <= 0 then Stay.Wait = nil; Stay.OnSettled(); end
	end
	if Stay.RefreshWait ~= nil then
		Stay.RefreshWait = Stay.RefreshWait - seconds;
		if Stay.RefreshWait <= 0 then
			Stay.RefreshWait = nil;
			Stay.OnSettled();
			RefreshQuickBar();
			if IsWindowOpen() then
				RefreshTiles(true);
				RefreshSlip();
			end
		end
	end
	if Stay.HushWait ~= nil then
		Stay.HushWait = Stay.HushWait - seconds;
		if Stay.HushWait <= 0 then Stay.EndHush(); end
	end
	if Stay.Wait == nil and Stay.RefreshWait == nil and Stay.HushWait == nil and Autoplay.Time == nil then ContextPtr:ClearUpdate(); end
end

function Autoplay.KeepWatching() ContextPtr:SetUpdate(Stay.OnUpdate); end

-- Boosting everything would bring a popup and a notification for each tech. The popups stay off until
-- no more boosts come in, and then the notifications are dismissed together.
function Tabs.Research.Hush()
	Stay.Hushed, Stay.HushWait = {}, 3;
	LuaEvents.TutorialUIRoot_DisableTechAndCivicPopups();
	ContextPtr:SetUpdate(Stay.OnUpdate);
end

function Stay.OnNotification(playerID, notificationID)
	if Stay.HushWait == nil or playerID ~= Game.GetLocalPlayer() then return; end
	local pNotification = NotificationManager.Find(playerID, notificationID);
	local kind = pNotification ~= nil and pNotification:GetType() or nil;
	if kind ~= nil and (kind == NotificationTypes.TECH_BOOST or kind == NotificationTypes.CIVIC_BOOST) then
		table.insert(Stay.Hushed, notificationID);
		Stay.HushWait = 1;
	end
end

function Stay.EndHush()
	if Stay.HushWait == nil then return; end
	Stay.HushWait = nil;
	for _, id in ipairs(Stay.Hushed) do
		Try(function()
			if NotificationManager.Find(Game.GetLocalPlayer(), id) ~= nil then NotificationManager.Dismiss(Game.GetLocalPlayer(), id); end
		end);
	end
	print("boost notifications dismissed: " .. #Stay.Hushed);
	-- "Fewer windows" keeps them off
	if Try(function() return ExposedMembers.CheatStudio.IsSwitchedOn(Game.GetLocalPlayer(), "Quiet"); end) ~= true then
		LuaEvents.TutorialUIRoot_EnableTechAndCivicPopups();
	end
end

local function RefreshSoon()
	Stay.RefreshWait = 0.4;
	ContextPtr:SetUpdate(Stay.OnUpdate);
end

function Stay.CheckSoon(delay)
	Stay.Wait = delay;
	ContextPtr:SetUpdate(Stay.OnUpdate);
end

local function CheckForResult()
	local kShared = ExposedMembers.CheatStudio;
	if kShared == nil or kShared.Seq == nil or kShared.Seq == m_lastSeq then return; end
	m_lastSeq = kShared.Seq;
	if m_isPlacing and m_placeOnce and kShared.Ok then StopPlacing(true); end
	local kSelect = kShared.Select;
	kShared.Select = nil;
	if kSelect ~= nil and kSelect.Owner == Game.GetLocalPlayer() then
		Try(function()
			UI.DeselectAllUnits();
			UI.SelectUnit(UnitManager.GetUnit(kSelect.Owner, kSelect.ID));
		end);
	end
	RefreshQuickBar();
	SetStatus(tostring(kShared.Message), kShared.Ok);
	if IsWindowOpen() then
		RefreshTiles(true);
		RefreshSlip();
		local pick = Tabs.Diplomacy.Pick;
		if not kShared.Ok and m_tab == "Diplomacy" and pick ~= nil and pick.Group == "War" then
			local turns = GetTurnsToPeace(m_target, pick.PlayerID);
			if turns > 0 then SetStatus(Locale.Lookup("LOC_DIPLOPANEL_AT_WAR_TURNS", turns), false); end
		end
	end
	if kShared.Ok then RefreshSoon(); end
end

-- The game only selects the player's own cities, so clicks on other cities are looked at here
function CityPick.Take(pCity)
	if pCity == nil or pCity:GetOwner() == Game.GetLocalPlayer() then return; end
	UI.DeselectAllCities();
	UseCity(pCity);
	RefreshTiles(true);
	RefreshSlip();
end

function CityPick.IsReady()
	return IsWindowOpen() and not m_isPlacing and (m_tab == "City" or m_tab == "Religion");
end

-- A press that moves on before it ends drags the map
function CityPick.OnMouse(message)
	local CLICK_RANGE = 10;
	if message == MouseEvents.LButtonDown then CityPick.X, CityPick.Y = UIManager:GetMousePos(); return; end
	if message ~= MouseEvents.LButtonUp then return; end
	local downX, downY = CityPick.X, CityPick.Y;
	CityPick.X, CityPick.Y = nil, nil;
	if not CityPick.IsReady() or m_drag ~= nil or UI.GetInterfaceMode() ~= InterfaceModeTypes.SELECTION then return; end
	Try(function()
		local x, y = UIManager:GetMousePos();
		if downX ~= nil and math.abs(x - downX) + math.abs(y - downY) > CLICK_RANGE then return; end
		if not UIManager:GetMouseOverWorld() then return; end
		CityPick.Take(Cities.GetCityInPlot(UI.GetCursorPlotCoord()));
	end);
end

-- A click on the name of a foreign city opens its leader or city-state and only tells whose it is
function CityPick.OnBanner(playerID)
	if not CityPick.IsReady() then return; end
	Try(function()
		local x, y = UI.GetCursorPlotCoord();
		local nearest, best = nil, nil;
		for _, pCity in Players[playerID]:GetCities():Members() do
			local distance = Map.GetPlotDistance(x, y, pCity:GetX(), pCity:GetY());
			if best == nil or distance < best then nearest, best = pCity, distance; end
		end
		CityPick.Take(nearest);
	end);
end

local function OnSelectionChanged()
	RefreshQuickBar();
	if IsWindowOpen() and m_tab == "Units" and Tabs.Units.Filter == "Selected" then
		RefreshTiles(true);
		RefreshSlip();
	end
	local pCity = UI.GetHeadSelectedCity();
	if pCity == nil then return; end
	UseCity(pCity);
	if IsWindowOpen() and (m_tab == "City" or m_tab == "Religion") then
		RefreshTiles(true);
		RefreshSlip();
	end
end

-- Keeps health and moves on the bar current while the unit acts
local function OnUnitChanged(playerID, unitID)
	local pUnit = UI.GetHeadSelectedUnit();
	if pUnit ~= nil and pUnit:GetOwner() == playerID and pUnit:GetID() == unitID then RefreshQuickBar(); end
end

-- Unlimited moves: whenever one of the player's units has used some, it gets them back. Restoring
-- raises the same events, the first of them still with the old number of moves. So the units are only
-- noted down, and looked at when things have settled.
do -- Unlimited moves
-- The game drops a unit that has used its last move. That is why KeepMoves gives a few more than the
-- unit has by nature: most moves then never use them up. A fight or an enemy's zone of control still
-- does, so a unit dropped by the game rather than by the player is selected again.
local MAX_RESTORES	= 200;		-- for one unit in one turn, in case something keeps it moving by itself
local MAX_RESELECTS	= 5;		-- for one time without moves
local JUST_NOW		= 0.5;		-- seconds
local COSTLY_TILE	= 4;		-- with fewer moves than this the next tile may be out of reach
local SETTLE_TIME	= 0.1;		-- seconds
local STAY_TIME		= { First = 30, Later = 6, Travelling = 90 };	-- seconds. A long way takes a while to be shown.
local m_restores	= { Turn = -1 };
local m_changed		= {};		-- unit ID -> true, to be looked at
local m_stay		= nil;		-- { ID, Count: times selected again, Time } of the unit that ran out of moves
local m_dropped		= { Time = -10 };	-- the unit deselected last
local m_inputTime	= -10;		-- when the player last clicked or pressed a key

function Stay.IsSelected(unitID)
	local pSelected = UI.GetHeadSelectedUnit();
	return pSelected ~= nil and pSelected:GetID() == unitID;
end

function Stay.IsResting(pUnit)
	local activity = UnitManager.GetActivityType(pUnit);
	return activity == ActivityTypes.ACTIVITY_SLEEP or activity == ActivityTypes.ACTIVITY_HEAL
		or activity == ActivityTypes.ACTIVITY_HOLD or activity == ActivityTypes.ACTIVITY_SENTRY;
end

-- isCycling: the game has just gone on to the next unit by itself
function Stay.SelectAgain(isCycling)
	if m_stay == nil or Stay.IsSelected(m_stay.ID) then return; end
	local pUnit = Stay.GetTireless(m_stay.ID);
	local reason = nil;
	if pUnit == nil then reason = "unit is gone or the cheat is off";
	elseif m_isPlacing or Autoplay.IsOn then reason = "busy";
	elseif m_inputTime > m_stay.Time and os.clock() - m_inputTime < JUST_NOW then reason = "player's doing";
	elseif os.clock() - m_stay.Time > (m_stay.IsTravelling and STAY_TIME.Travelling or m_stay.Count == 0 and STAY_TIME.First or STAY_TIME.Later) then reason = "too late";
	elseif UI.GetHeadSelectedCity() ~= nil then reason = "city selected";
	elseif UI.GetHeadSelectedUnit() ~= nil and m_stay.Count > 0 and not m_stay.IsTravelling and not isCycling then reason = "other unit selected";
	elseif Stay.IsResting(pUnit) then reason = "resting";
	elseif m_stay.Count >= MAX_RESELECTS then reason = "too often"; end
	if reason ~= nil then
		print("unit " .. m_stay.ID .. " let go: " .. reason);
		m_stay = nil;
		return;
	end
	if UI.GetInterfaceMode() == InterfaceModeTypes.CINEMATIC then Stay.CheckSoon(0.5); return; end
	m_stay.Count = m_stay.Count + 1;
	m_stay.Time = os.clock();
	print("unit " .. m_stay.ID .. " selected again, time " .. m_stay.Count);
	UI.DeselectAllUnits();
	UI.SelectUnit(pUnit);
end

function Stay.OnSelection(playerID, unitID, x, y, z, isSelected)
	if playerID ~= Game.GetLocalPlayer() then return; end
	if isSelected then
		OnMovesChanged(playerID, unitID);		-- gets its spare moves before the first step
	else
		m_dropped = { ID = unitID, Time = os.clock() };
		if m_stay ~= nil and unitID == m_stay.ID then Stay.SelectAgain(); end
	end
end

function Stay.OnCycle() Stay.SelectAgain(true); end
function Stay.OnPlayerInput() m_inputTime = os.clock(); end
function Stay.Stop() m_stay = nil; Stay.Trips = {}; end

-- The unit, if it is one that gets its moves back
function Stay.GetTireless(unitID)
	local playerID = Game.GetLocalPlayer();
	if Autoplay.IsOn or playerID < 0 then return nil; end
	if not Try(function() return ExposedMembers.CheatStudio.IsSwitchedOn(playerID, "Moves"); end) then return nil; end
	local pUnit = UnitManager.GetUnit(playerID, unitID);
	if pUnit == nil then return nil; end
	-- Traders and spies travel by themselves
	local kUnit = GameInfo.Units[pUnit:GetUnitType()];
	if kUnit == nil or kUnit.MakeTradeRoute or kUnit.Spy then return nil; end
	return pUnit;
end

function OnMovesChanged(playerID, unitID)
	if playerID ~= Game.GetLocalPlayer() then return; end
	local pUnit = Stay.GetTireless(unitID);
	if pUnit == nil then return; end
	-- Units that travel on their own are not picked up
	local now = os.clock();
	local wasSelected = Stay.IsSelected(unitID) or (m_dropped.ID == unitID and now - m_dropped.Time < JUST_NOW);
	if pUnit:GetMovementMovesRemaining() <= 0 and wasSelected and (m_stay == nil or m_stay.ID ~= unitID or now - m_stay.Time > 2) then
		m_stay = { ID = unitID, Count = 0, Time = now };
	end
	m_changed[unitID] = true;
	Stay.CheckSoon(SETTLE_TIME);
end

-- A way longer than the moves ends halfway. With the moves back, the unit is sent on to where it was going.
Stay.Trips = {};		-- unit ID -> { To = plot ID, From = plot ID where it was last sent on }
function Stay.NoteTrip(pUnit)
	local unitID = pUnit:GetID();
	local plotID = UnitManager.GetQueuedDestination(pUnit);
	-- After a fight the order to attack is still there, but it has been carried out
	if plotID == nil or not Map.IsPlot(plotID) or pUnit:GetAttacksRemaining() <= 0 then Stay.Trips[unitID] = nil; return; end
	local kTrip = Stay.Trips[unitID];
	if kTrip == nil or kTrip.To ~= plotID then kTrip = { To = plotID }; Stay.Trips[unitID] = kTrip; end
	kTrip.IsWaiting = true;
end

function Stay.GoOn(pUnit)
	local kTrip = Stay.Trips[pUnit:GetID()];
	if kTrip == nil or not kTrip.IsWaiting then return; end
	kTrip.IsWaiting = false;
	local queued = UnitManager.GetQueuedDestination(pUnit);
	local here = Map.GetPlot(pUnit:GetX(), pUnit:GetY()):GetIndex();
	-- Another order since, there already, or no step further than the last time
	if (queued ~= nil and queued ~= kTrip.To) or here == kTrip.To or here == kTrip.From then
		print("unit " .. pUnit:GetID() .. " stays at " .. here .. ", was going to " .. kTrip.To .. ", queued " .. tostring(queued) .. ", last sent on from " .. tostring(kTrip.From));
		return;
	end
	kTrip.From = here;
	local pPlot = Map.GetPlotByIndex(kTrip.To);
	-- Without the ATTACK modifier: it only walks
	local params = {
		[UnitOperationTypes.PARAM_X] = pPlot:GetX(),
		[UnitOperationTypes.PARAM_Y] = pPlot:GetY(),
		[UnitOperationTypes.PARAM_MODIFIERS] = UnitOperationMoveModifiers.MOVE_IGNORE_UNEXPLORED_DESTINATION,
	};
	-- CanStartOperation says no while the same order is still queued, so it is not asked. Neither does the game.
	print("unit " .. pUnit:GetID() .. " goes on from " .. here .. " to " .. kTrip.To);
	-- Every leg starts afresh. The game may drop the unit at the end of each, long after it was worked out.
	if Stay.IsSelected(pUnit:GetID()) or (m_stay ~= nil and m_stay.ID == pUnit:GetID()) then
		m_stay = { ID = pUnit:GetID(), Count = 0, Time = os.clock(), IsTravelling = true };
	end
	UnitManager.RequestOperation(pUnit, UnitOperationTypes.MOVE_TO, params);
end

function Stay.Restore(unitID)
	local pUnit = Stay.GetTireless(unitID);
	if pUnit == nil then return; end
	local left = pUnit:GetMovementMovesRemaining();
	if left == ExposedMembers.CheatStudio.MovesGiven[unitID] then Stay.GoOn(pUnit); return; end
	if left >= pUnit:GetMaxMoves() and not Stay.IsSelected(unitID) then return; end
	if left < COSTLY_TILE then Stay.NoteTrip(pUnit); end
	-- Moved on by the player. One that was sent on is still being shown on its way.
	if left > 0 and m_stay ~= nil and m_stay.ID == unitID and not m_stay.IsTravelling then m_stay = nil; end
	local turn = Game.GetCurrentGameTurn();
	if m_restores.Turn ~= turn then m_restores = { Turn = turn }; end
	m_restores[unitID] = (m_restores[unitID] or 0) + 1;
	if m_restores[unitID] > MAX_RESTORES then
		if m_restores[unitID] == MAX_RESTORES + 1 then print("unit " .. unitID .. " gets no more moves this turn"); end
		return;
	end
	Send("KeepMoves", { owner = Game.GetLocalPlayer(), unitID = unitID });
end

function Stay.OnSettled()
	if UI.GetHeadSelectedUnit() == nil then Stay.SelectAgain(); end
	local changed = m_changed;
	m_changed = {};
	local pSelected = UI.GetHeadSelectedUnit();
	if pSelected ~= nil and pSelected:GetOwner() == Game.GetLocalPlayer() then changed[pSelected:GetID()] = true; end
	for unitID in pairs(changed) do Stay.Restore(unitID); end
end

-- Hotseat: nothing of one player is left for the next one
function Stay.LeaveSeat()
	if not GameConfiguration.IsHotseat() or Autoplay.IsOn then return; end
	if m_isPlacing then StopPlacing(false); end
	m_reopenAfter = false;
	CloseWindow();
end

function Stay.TakeSeat()
	local me = Game.GetLocalPlayer();
	if not GameConfiguration.IsHotseat() or me < 0 or me == Stay.Seat or Autoplay.IsOn then return; end
	print("player " .. me .. " takes over from " .. tostring(Stay.Seat));
	Stay.LeaveSeat();
	Stay.Seat, m_target, m_cityOwner, m_cityID, CityPick.ReceiverFor = me, me, -1, -1, nil;
	m_savedTurn, m_afterSave, m_confirmAction = -1, nil, nil;
	m_restores, m_changed, m_stay, m_dropped, Stay.Trips = { Turn = -1 }, {}, nil, { Time = -10 }, {};
	local kShared = ExposedMembers.CheatStudio;
	if kShared ~= nil then kShared.MovesGiven, kShared.Select, m_lastSeq = {}, nil, kShared.Seq; end
	SetStatus("", true);
	RefreshQuickBar();
end
end -- Unlimited moves

local function OnInputAction(actionId)
	if Autoplay.IsOn or CheatStudio_IsHandingOver() then return; end
	if actionId == Input.GetActionId("CheatStudio_Toggle") then
		ToggleWindow();
	elseif actionId == Input.GetActionId("CheatStudio_Heal") then
		if UI.GetHeadSelectedUnit() ~= nil then SendForUnit("HealUnit"); else SendForCity("HealCity"); end
	elseif actionId == Input.GetActionId("CheatStudio_Moves") then
		SendForUnit("RestoreMoves");
	elseif actionId == Input.GetActionId("CheatStudio_LevelUp") then
		SendForUnit("LevelUp");
	elseif actionId == Input.GetActionId("CheatStudio_Build") then
		SendForCity("FinishProduction");
	elseif actionId == Input.GetActionId("CheatStudio_Tech") then
		FinishCurrent("Tech", Game.GetLocalPlayer());
	elseif actionId == Input.GetActionId("CheatStudio_Civic") then
		FinishCurrent("Civic", Game.GetLocalPlayer());
	elseif actionId == Input.GetActionId("CheatStudio_Bar") then
		SetBarOff(not m_isBarOff);
	end
end

local function OnInput(pInputStruct)
	if pInputStruct:GetMessageType() == MouseEvents.LButtonUp or pInputStruct:GetMessageType() == KeyEvents.KeyUp then Stay.OnPlayerInput(); end
	CityPick.OnMouse(pInputStruct:GetMessageType());
	if pInputStruct:GetMessageType() == MouseEvents.LButtonUp then StopDragging(); end
	if pInputStruct:GetMessageType() == KeyEvents.KeyUp and pInputStruct:GetKey() == Keys.VK_ESCAPE then
		if m_isPlacing then StopPlacing(true); return true; end
		if IsWindowOpen() then CloseWindow(); return true; end
	end
	return false;
end

-- Same sums as RealizeBacking in the game's LaunchBar.lua, which has no hook for mods
local function ResizeLaunchBar(row)
	row:CalculateSize();
	local width = row:GetSizeX();
	local sizes = { LaunchBacking = width + 116, LaunchBackingTile = width - 20, LaunchBarDropShadow = width };
	for id, size in pairs(sizes) do
		local control = ContextPtr:LookUpControl("/InGame/LaunchBar/" .. id);
		if control ~= nil then control:SetSizeX(size); end
	end
	LuaEvents.LaunchBar_Resize(width);
end

-- Hands the button to the row at the top left and the quick bar to the HUD, so both
-- disappear with them during diplomacy and full-screen views.
local function AttachToHud()
	if m_isAttached then return; end
	m_isAttached = true;
	-- InGame.lua loads every mod's UI hidden and leaves it to the mod to show itself
	ContextPtr:SetHide(false);
	local row = ContextPtr:LookUpControl("/InGame/LaunchBar/ButtonStack");
	if row ~= nil then
		Controls.LaunchButton:ChangeParent(row);
		Controls.LaunchPip:ChangeParent(row);
		ResizeLaunchBar(row);
	end
	local hud = ContextPtr:LookUpControl("/InGame/HUD");
	if hud ~= nil then Controls.QuickBar:ChangeParent(hud); end
	AttachDock();
	RefreshQuickBar();
	print("attached. Button row found: " .. tostring(row ~= nil) .. ", HUD found: " .. tostring(hud ~= nil));
end

local EVENT_HANDLERS = {
	{ "InterfaceModeChanged", OnInterfaceModeChanged },
	{ "InputActionTriggered", OnInputAction },
	{ "UnitSelectionChanged", OnSelectionChanged },
	{ "CitySelectionChanged", OnSelectionChanged },
	{ "UnitDamageChanged", OnUnitChanged },
	{ "UnitMovementPointsChanged", OnUnitChanged },
	{ "UnitMovementPointsChanged", OnMovesChanged },
	{ "UnitMovementPointsCleared", OnMovesChanged },
	{ "GameCoreEventPublishComplete", CheckForResult },
	{ "SaveComplete", OnSaveComplete },
	{ "NotificationAdded", Stay.OnNotification },
	{ "UnitSelectionChanged", Stay.OnSelection },
	{ "CycleUnitSelectionRequest", Stay.OnCycle },
	{ "LocalPlayerTurnEnd", Stay.Stop },
	{ "LocalPlayerTurnEnd", Stay.LeaveSeat },
	{ "LocalPlayerTurnBegin", Stay.TakeSeat },
	{ "LocalPlayerChanged", Stay.TakeSeat },
	{ "TurnBegin", Autoplay.FixDate },
	{ "TurnBegin", Autoplay.ShowTurnsLeft },
	{ "LocalPlayerTurnBegin", Autoplay.FixDate },
	{ "LocalPlayerChanged", Autoplay.FixDate },
	{ "LoadGameViewStateDone", AttachToHud },
};

local function OnShutdown()
	Stay.EndHush();
	MarkTiles(nil);
	StopDragging();
	LuaEvents.WorldInput_WBSelectPlot.Remove(OnMapPlotSelected);
	LuaEvents.CityBannerManager_TalkToLeader.Remove(CityPick.OnBanner);
	LuaEvents.CityBannerManager_RaiseMinorCivPanel.Remove(CityPick.OnBanner);
	LuaEvents.AutoPlayEnd.Remove(Autoplay.OnEnd);
	LuaEvents.DiplomacyActionView_HideIngameUI.Remove(Autoplay.OnTalkShown);
	LuaEvents.DiplomacyActionView_ShowIngameUI.Remove(Autoplay.OnTalkClosed);
	for _, pair in ipairs(ANIMATIONS) do
		LuaEvents[pair[1]].Remove(OnAnimationShown);
		LuaEvents[pair[2]].Remove(OnAnimationClosed);
	end
	for _, entry in ipairs(EVENT_HANDLERS) do Events[entry[1]].Remove(entry[2]); end
	-- These live in other contexts now, so they have to be taken back by hand
	if m_isAttached then
		Controls.LaunchButton:ChangeParent(Controls.LaunchHolder);
		Controls.LaunchPip:ChangeParent(Controls.LaunchHolder);
		Controls.QuickBar:ChangeParent(Controls.LaunchHolder);
		Controls.DockPanel:ChangeParent(Controls.LaunchHolder);
		Controls.DockCheckHolder:ChangeParent(Controls.LaunchHolder);
	end
end

local function FitStaticTexts()
	SetFitted(Controls.DockText, T("DOCK_TOGGLE"), 216, 14);
	SetFitted(Controls.DockOpenText, T("OPEN"), 60, 14);
	SetFitted(Controls.PlacingDoneText, T("DONE"), 76, 14);
end

local function Initialize()
	ExposedMembers.CheatStudio_IsHotseat = GameConfiguration.IsHotseat();		-- for the gameplay script
	if GameConfiguration.IsAnyMultiplayer() then
		print("CheatStudio: multiplayer, hotseat: " .. tostring(GameConfiguration.IsHotseat()) .. ", LAN: " .. tostring(GameConfiguration.IsLANMultiplayer()) .. ", humans: " .. #GameConfiguration.GetHumanPlayerIDs());
	end
	if not CheatStudio_IsAllowed() or Game.GetLocalPlayer() < 0 then
		Controls.LaunchHolder:SetHide(true);
		print("CheatStudio: disabled (other humans, online or no local player)");
		return;
	end

	m_target = Game.GetLocalPlayer();
	Stay.Seat = m_target;
	m_lastSeq = ExposedMembers.CheatStudio ~= nil and ExposedMembers.CheatStudio.Seq or nil;

	ExposedMembers.CheatStudio_IsWindowOpen = IsWindowOpen;		-- the turn does not end by itself meanwhile
	FitStaticTexts();
	BuildSlip();
	BuildTabs();
	BuildQuickBar();
	BuildDock();

	Controls.Search:RegisterStringChangedCallback(function() RefreshTiles(); end);
	OnClick(Controls.SearchClear, function() Controls.Search:ClearString(); RefreshTiles(); end);
	OnClick(Controls.LaunchButton, ToggleWindow);
	Controls.LaunchButton:RegisterCallback(Mouse.eRClick, function()
		UI.PlaySound("Play_UI_Click");
		SetBarOff(not m_isBarOff);
	end);
	OnClick(Controls.QuickClose, function() SetBarOff(true); end);
	SetBarOff(LoadSetting("BarOff", false));
	OnClick(Controls.CloseButton, CloseWindow);
	OnClick(Controls.PlacingDone, function()
		if Autoplay.IsOn then Autoplay.Stop(); else StopPlacing(true); end
	end);

	ContextPtr:SetInputHandler(OnInput, true);
	ContextPtr:SetShutdown(OnShutdown);
	-- LoadGameViewStateDone only comes once per game, so attach again when the game reloads our files
	ContextPtr:SetInitHandler(function(isReload)
		if isReload then AttachToHud(); end
	end);
	LuaEvents.WorldInput_WBSelectPlot.Add(OnMapPlotSelected);
	LuaEvents.CityBannerManager_TalkToLeader.Add(CityPick.OnBanner);
	LuaEvents.CityBannerManager_RaiseMinorCivPanel.Add(CityPick.OnBanner);
	LuaEvents.AutoPlayEnd.Add(Autoplay.OnEnd);
	LuaEvents.DiplomacyActionView_HideIngameUI.Add(Autoplay.OnTalkShown);
	LuaEvents.DiplomacyActionView_ShowIngameUI.Add(Autoplay.OnTalkClosed);
	for _, pair in ipairs(ANIMATIONS) do
		LuaEvents[pair[1]].Add(OnAnimationShown);
		LuaEvents[pair[2]].Add(OnAnimationClosed);
	end
	Controls.TitleDrag:RegisterCallback(Drag.eDrag, OnDragWindow);
	Controls.TitleDrag:RegisterCallback(Drag.eDrop, StopDragging);
	for _, entry in ipairs(EVENT_HANDLERS) do Events[entry[1]].Add(entry[2]); end

	local counts = {};
	for _, key in ipairs(TAB_ORDER) do table.insert(counts, key .. " " .. #Tabs[key].Items); end
	print("CheatStudio: UI loaded. " .. table.concat(counts, ", "));
end

Initialize();
