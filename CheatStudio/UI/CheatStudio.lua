-- Cheat Studio: the window, the quick bar, map placement and hotkeys.
-- Nothing here changes the game directly. Every cheat goes through Send(),
-- which asks the gameplay script to do the work.
--
-- Every tab works the same way: it supplies a list of items (shown as hex
-- tiles), the options for the slip, and the actions for the picked item.

include("InstanceManager");

local ICON_SIZES	= { 50, 64, 42, 38 };
local DOCK_SIZES	= { 38, 32, 45, 42, 50 };
local COLUMNS		= 6;
local TILE_W		= 104;
local TILE_H		= 120;
local HEADING_H	= 36;
local TRAY_H		= 502;		-- visible height of the tray
local STEP_X		= 102;
local STEP_Y		= 89;		-- three quarters of a hex, so rows interlock
local MAX_ACTIONS	= 6;

-- Order of the paints in CheatStudio_Tiles.dds
local CLAY, OCEAN, SLATE, PLAINS, VIOLET, GRASS, COAST = 0, 1, 2, 3, 4, 5, 6;

local LIGHT_TEXT	= UI.GetColorValueFromHexLiteral(0xFFB2DCF0);	-- ABGR
local DARK_TEXT		= UI.GetColorValueFromHexLiteral(0xFF081424);
local NAME_TEXT		= UI.GetColorValueFromHexLiteral(0xFFE8F8FF);
local DIM_TEXT		= UI.GetColorValueFromHexLiteral(0xFF8EB6CD);

local Tabs			= {};		-- key -> definition, see the tab sections below
local TAB_ORDER		= { "Units", "Resources", "Research", "City", "Map", "Empire" };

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

-- ===========================================================================
-- Helpers
-- ===========================================================================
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
	params = params or {};
	params.command = command;
	params.OnStart = "CheatStudio_Command";
	print("sending " .. command);
	UI.RequestPlayerOperation(Game.GetLocalPlayer(), PlayerOperations.EXECUTE_SCRIPT, params);
end

local function OnClick(button, fn)
	button:RegisterCallback(Mouse.eLClick, function()
		UI.PlaySound("Play_UI_Click");
		fn();
	end);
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
	if formation == 1 then return isNaval and " Fleet" or " Corps"; end
	return isNaval and " Armada" or " Army";
end

local function PlayerName(playerID)
	local name = Locale.Lookup(PlayerConfigurations[playerID]:GetCivilizationShortDescription());
	if playerID == Game.GetLocalPlayer() then return name .. " (you)"; end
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
		inst.Text:SetText(entry[2]);
		inst.Button:SetSizeX(entry[3]);
		inst.Button:SetToolTipString(entry[4] or "");
		OnClick(inst.Button, function() onSelect(entry[1]); end);
		chips.Items[entry[1]] = inst;
	end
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
	inst.Text:SetText(action.Label);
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
		SetIcon(Controls.PickIcon, item.Icons);
		Controls.PickGlyph:SetText(item.Glyph or "");
		Controls.PickName:SetText(tab.Title ~= nil and tab.Title(item) or item.Name);
		Controls.PickInfo:SetText(tab.Info(item));
	end

	local wanted = {};
	for _, key in ipairs(tab.Options) do wanted[key] = true; end
	for key, option in pairs(m_options) do
		option.Inst.Group:SetHide(not wanted[key]);
		if wanted[key] then option.Refresh(item); end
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

local function UseCity(pCity)
	m_cityOwner = pCity ~= nil and pCity:GetOwner() or -1;
	m_cityID = pCity ~= nil and pCity:GetID() or -1;
end

local function BuildSlip()
	AddOption("Size", "Size", {
		{ 0, "Single", 62 },
		{ 1, "Corps", 65, "Two units in one. Ships form a fleet." },
		{ 2, "Army", 65, "Three units in one. Ships form an armada." },
	}, function(value) m_formation = value; end, function(chips, item)
		local canForm = item == nil or CanFormUp(item.Row);
		local isNaval = item ~= nil and item.Row.Domain == "DOMAIN_SEA";
		if not canForm then m_formation = 0; end
		chips.Items[1].Text:SetText(isNaval and "Fleet" or "Corps");
		chips.Items[2].Text:SetText(isNaval and "Armada" or "Army");
		for i = 1, 2 do
			chips.Items[i].Button:SetDisabled(not canForm);
			chips.Items[i].Text:SetAlpha(canForm and 1 or 0.5);
		end
		chips.Select(m_formation);
	end);

	AddOption("Count", "How many", { { 1, "1", 37 }, { 2, "2", 37 }, { 3, "3", 37 }, { 5, "5", 37 }, { 10, "10", 37 } },
		function(value) m_count = value; end,
		function(chips) chips.Select(m_count); end);

	local amount = AddOption("Amount", "Amount", {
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

	AddOption("Chain", "Complete", {
		{ 0, "Only this one", 200 },
		{ 1, "This and all before it", 200, "Also completes everything it depends on." },
	}, function(value) m_chain = value; end, function(chips) chips.Select(m_chain); end);

	AddOption("City", "City", { { "Next", "", 200, "Click for the next city, or select a city on the map." } },
		function()
			local cities, current = {}, 0;
			for _, pCity in Players[m_target]:GetCities():Members() do
				table.insert(cities, pCity);
				if m_cityOwner == m_target and pCity:GetID() == m_cityID then current = #cities; end
			end
			UseCity(cities[current % math.max(#cities, 1) + 1]);
			RefreshTiles(true);
		end,
		function(chips)
			local pCity = FindCity();
			chips.Items.Next.Text:SetText(pCity ~= nil and Locale.Lookup(pCity:GetName()) or "No city yet");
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
				inst.Text:SetText(action.Confirm);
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
		if (tab.Filter == "All" or item.Group == tab.Filter)
			and (needle == "" or string.find(item.Search, needle, 1, true) ~= nil) then
			local look = GetLook(item, eraNow);
			if item.Section ~= section then
				local y = EndOfSection();
				section = item.Section;
				headings = headings + 1;
				ShowHeading(headings, section, look, y);
				if look == PAST or look == NOW then nowY = y; end	-- the latest era that has come
				top, index = y + HEADING_H, 0;
			end
			shown = shown + 1;
			local tile = m_pool[shown] or AddTile();
			local inst = tile.Inst;
			if tile.Item ~= item or tile.Look ~= look then
				tile.Item, tile.Look = item, look;
				SetPaint(inst.Paint, item.Paint, look);
				SetIcon(inst.Icon, item.Icons);
				inst.Icon:SetAlpha(look.Icon);
				inst.Glyph:SetText(item.Glyph or "");
				inst.Name:SetText(item.Name);
				inst.Name:SetColor(look.Text);
				inst.Button:SetToolTipString(item.Name .. (section ~= nil and "[NEWLINE]" .. section.Name or ""));
			end
			local row = math.floor(index / COLUMNS);
			inst.Tile:SetOffsetVal((index % COLUMNS) * STEP_X + (row % 2) * STEP_X / 2, top + row * STEP_Y);
			index = index + 1;
			inst.Owned:SetHide(not (tab.IsOwned ~= nil and Try(function() return tab.IsOwned(item); end) or false));
			inst.Ring:SetHide(item ~= tab.Pick);
			inst.Tile:SetHide(false);
		end
	end
	for i = shown + 1, #m_pool do m_pool[i].Inst.Tile:SetHide(true); end
	for i = headings + 1, #m_headings do m_headings[i].Group:SetHide(true); end

	Controls.TilesEmpty:SetHide(shown > 0);
	Controls.TilesEmpty:SetText("Nothing here matches \"" .. typed .. "\".");
	local height = math.max(EndOfSection(), 1);
	Controls.TileField:SetSizeVal(COLUMNS * STEP_X + STEP_X / 2 + 2, height);
	Controls.TileScroll:CalculateSize();
	if not keepScroll then
		-- Start at the current era, or at the top while searching
		local hidden = height - TRAY_H;
		Controls.TileScroll:SetScrollValue((needle == "" and hidden > 0) and math.min(nowY / hidden, 1) or 0);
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
end

local function CloseWindow()
	DropFocus();
	Controls.Window:SetHide(true);
end

local function StopPlacing(reopen)
	if not m_isPlacing then return; end
	m_isPlacing = false;
	m_placeCommand = nil;
	Controls.PlacingBanner:SetHide(true);
	if UI.GetInterfaceMode() == InterfaceModeTypes.WB_SELECT_PLOT then
		UI.SetInterfaceMode(InterfaceModeTypes.SELECTION);
	end
	if reopen then OpenWindow(); end
end

local function StartPlacing(label, command, isOnce)
	CloseWindow();
	UI.DeselectAllUnits();
	UI.DeselectAllCities();
	SetStatus(isOnce and "Click a tile. Right-click or Esc to cancel."
		or "Click as many tiles as you like. Right-click or Esc when you are done.", true);
	Controls.PlacingLabel:SetText(label);
	Controls.PlacingBanner:SetHide(false);
	UI.SetInterfaceMode(InterfaceModeTypes.WB_SELECT_PLOT);
	-- Set last: changing the mode above raises InterfaceModeChanged
	m_placeCommand = command;
	m_placeOnce = isOnce or false;
	m_isPlacing = true;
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
		StopPlacing(false);
	end
end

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
	local dater = { Any = { Order = 0, Name = "Any era" }, First = nil };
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
	table.sort(items, function(a, b)
		if a.Section.Order ~= b.Section.Order then return a.Section.Order < b.Section.Order; end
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
local function UnitParams(item, x, y)
	return { target = m_target, unitType = item.Row.UnitType, count = m_count, formation = m_formation, x = x, y = y };
end

Tabs.Units = {
	Label = "Units", Hint = "Search units", Prompt = "Pick a unit", Filter = "All",
	Filters = { { "All", "All", 40 }, { "Land", "Land", 62, nil, CLAY }, { "Naval", "Naval", 68, nil, OCEAN }, { "Air", "Air", 52, nil, SLATE },
		{ "Civilian", "Civilian", 82, nil, PLAINS }, { "Religious", "Religious", 90, nil, VIOLET } },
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
				table.insert(items, item);
			end
		end
		return SortByEra(items);
	end,
	Title = function(item) return item.Name .. FormationName(item.Row, m_formation); end,
	Info = function(item)
		local row = item.Row;
		local text = row.Combat > 0 and ("Combat " .. row.Combat .. ", moves " .. row.BaseMoves) or ("Moves " .. row.BaseMoves);
		if row.RangedCombat > 0 then text = text .. "[NEWLINE]Ranged " .. row.RangedCombat; end
		if row.Bombard > 0 then text = text .. "[NEWLINE]Bombard " .. row.Bombard; end
		return item.Section.Name .. "[NEWLINE]" .. text;
	end,
	Actions = function(item)
		return {
			{ Label = "Place on map", Enabled = item ~= nil, Do = function()
				local name = item.Name .. FormationName(item.Row, m_formation);
				StartPlacing("Placing " .. m_count .. " x " .. name .. " for " .. PlayerName(m_target),
					function(x, y) Send("SpawnUnit", UnitParams(item, x, y)); end);
			end },
			{ Label = "Spawn at capital", Enabled = item ~= nil, Do = function() Send("SpawnUnit", UnitParams(item)); end },
		};
	end,
};

-- ===========================================================================
-- Resources tab
-- ===========================================================================
local RESOURCE_PAINT = { RESOURCECLASS_STRATEGIC = CLAY, RESOURCECLASS_LUXURY = VIOLET, RESOURCECLASS_BONUS = GRASS };
local RESOURCE_NOTE = {
	RESOURCECLASS_STRATEGIC = "Strategic resource. Your stockpile has a limit.",
	RESOURCECLASS_LUXURY = "Luxury resource",
	RESOURCECLASS_BONUS = "Bonus resource. It only works on the map.",
};

Tabs.Resources = {
	Label = "Resources", Hint = "Search resources", Prompt = "Pick a resource", Filter = "All",
	Filters = { { "All", "All", 50 }, { "RESOURCECLASS_STRATEGIC", "Strategic", 90, nil, CLAY },
		{ "RESOURCECLASS_LUXURY", "Luxury", 76, nil, VIOLET }, { "RESOURCECLASS_BONUS", "Bonus", 72, nil, GRASS } },
	Options = { "Amount" },
	Build = function()
		local items = {};
		for row in GameInfo.Resources() do
			local paint = RESOURCE_PAINT[row.ResourceClassType];
			if paint ~= nil then
				table.insert(items, MakeItem(Locale.Lookup(row.Name), row.ResourceClassType, paint, { "ICON_" .. row.ResourceType }, row));
			end
		end
		return SortByName(items);
	end,
	Info = function(item) return RESOURCE_NOTE[item.Row.ResourceClassType]; end,
	Actions = function(item)
		local function AddClass(class)
			return function() Send("AddResourceClass", { target = m_target, class = class, amount = m_amount }); end;
		end
		local isBonus = item ~= nil and item.Row.ResourceClassType == "RESOURCECLASS_BONUS";
		return {
			{ Label = "Add to stockpile", Enabled = item ~= nil and not isBonus, Do = function()
				Send("AddResource", { target = m_target, resourceType = item.Row.ResourceType, amount = m_amount });
			end },
			{ Label = "Place on map", Enabled = item ~= nil, Do = function()
				StartPlacing("Placing " .. item.Name, function(x, y)
					Send("PlaceResource", { resourceType = item.Row.ResourceType, x = x, y = y });
				end);
			end },
			{ Label = "Add every strategic", Do = AddClass("RESOURCECLASS_STRATEGIC"), Tip = "Adds the amount above of each strategic resource." },
			{ Label = "Add every luxury", Do = AddClass("RESOURCECLASS_LUXURY"), Tip = "Adds the amount above of each luxury." },
		};
	end,
};

-- ===========================================================================
-- Research tab
-- ===========================================================================
-- What is in progress, and how much is missing, can only be read on the UI side
local function FinishCurrent(kind, playerID)
	local pPlayer = Players[playerID];
	if kind == "Tech" then
		local pTechs = pPlayer:GetTechs();
		local eTech = pTechs:GetResearchingTech();
		if eTech == nil or eTech < 0 then SetStatus("That player is not researching anything.", false); return; end
		Send("FinishTech", { target = playerID, index = eTech, amount = pTechs:GetResearchCost(eTech) - pTechs:GetResearchProgress(eTech) });
	else
		local pCulture = pPlayer:GetCulture();
		local eCivic = pCulture:GetProgressingCivic();
		if eCivic == nil or eCivic < 0 then SetStatus("That player is not working on a civic.", false); return; end
		Send("FinishCivic", { target = playerID, index = eCivic, amount = pCulture:GetCultureCost(eCivic) - pCulture:GetCulturalProgress(eCivic) });
	end
end

Tabs.Research = {
	Label = "Research", Hint = "Search techs and civics", Prompt = "Pick a tech or civic", Filter = "Tech",
	Filters = { { "Tech", "Techs", 80, nil, OCEAN }, { "Civic", "Civics", 80, nil, VIOLET } },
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
		return items;
	end,
	IsOwned = function(item)
		local pPlayer = Players[m_target];
		if item.Kind == "Tech" then return pPlayer:GetTechs():HasTech(item.Row.Index); end
		return pPlayer:GetCulture():HasCivic(item.Row.Index);
	end,
	Info = function(item)
		local isOwned = Try(function() return Tabs.Research.IsOwned(item); end);
		return item.Section.Name .. "[NEWLINE]" .. (isOwned and "Complete" or "Not complete yet");
	end,
	Actions = function(item)
		local kind = Tabs.Research.Filter;
		local function Params()
			return { target = m_target, kind = item.Kind, typeName = item.TypeName, chain = m_chain };
		end
		return {
			{ Label = "Complete", Enabled = item ~= nil, Do = function() Send("LearnResearch", Params()); end },
			{ Label = "Remove", Enabled = item ~= nil, Do = function() Send("ForgetResearch", Params()); end },
			{ Label = kind == "Tech" and "Finish current tech" or "Finish current civic", Do = function()
				FinishCurrent(kind, m_target);
			end },
			{ Label = kind == "Tech" and "Complete all techs" or "Complete all civics", Do = function()
				Send("LearnAll", { target = m_target, kind = kind });
			end },
		};
	end,
};

-- ===========================================================================
-- City tab
-- ===========================================================================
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
local function LoseCity(command)
	return function()
		local params = CityParams({});
		UI.DeselectAllCities();
		UseCity(nil);
		Send(command, params);
	end
end

local function WithCityFate(actions)
	local hasCity = FindCity() ~= nil;
	table.insert(actions, { Label = "Make free city", Confirm = "Really give it up?", Enabled = hasCity,
		Tip = "The city leaves its empire. Asks for a second click.", Do = LoseCity("FreeCity") });
	table.insert(actions, { Label = "Raze city", Confirm = "Really raze it?", Enabled = hasCity,
		Tip = "Destroys the whole city. Asks for a second click.", Do = LoseCity("RazeCity") });
	return actions;
end

Tabs.City = {
	Label = "City", Hint = "Search buildings", Prompt = "Pick a building, district or wonder", Filter = "Building",
	Filters = { { "Building", "Buildings", 88 }, { "District", "Districts", 84 }, { "Wonder", "Wonders", 84 } },
	Options = { "City" },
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
		return SortByEra(items);
	end,
	IsOwned = function(item)
		local pCity = FindCity();
		if pCity == nil then return false; end
		if item.Kind == "District" then return pCity:GetDistricts():HasDistrict(item.Row.Index); end
		return pCity:GetBuildings():HasBuilding(item.Row.Index);
	end,
	Info = function(item)
		local era = item.Section.Name .. "[NEWLINE]";
		if item.Kind == "District" then return era .. "District"; end
		if item.Kind == "Wonder" then return era .. "Wonder. You choose the tile."; end
		local kDistrict = GameInfo.Districts[item.Row.PrereqDistrict or ""];
		return era .. (kDistrict ~= nil and "Goes in: " .. Locale.Lookup(kDistrict.Name) or "Building");
	end,
	Actions = function(item)
		local kind = item ~= nil and item.Kind or "Building";
		local canAct = item ~= nil and FindCity() ~= nil;
		if kind == "Building" then
			return WithCityFate({
				{ Label = "Add building", Enabled = canAct, Do = function() Send("AddBuilding", CityParams({ buildingType = item.Row.BuildingType })); end },
				{ Label = "Remove building", Enabled = canAct, Do = function() Send("RemoveBuilding", CityParams({ buildingType = item.Row.BuildingType })); end },
			});
		end
		local actions = { { Label = "Place on map", Enabled = canAct, Do = function()
			StartPlacing("Placing " .. item.Name .. " for " .. Locale.Lookup(FindCity():GetName()), function(x, y)
				if kind == "Wonder" then
					Send("PlaceWonder", CityParams({ buildingType = item.Row.BuildingType, x = x, y = y }));
				else
					Send("PlaceDistrict", CityParams({ districtType = item.Row.DistrictType, x = x, y = y }));
				end
			end, true);
		end } };
		if kind == "District" then
			table.insert(actions, { Label = "Remove district", Enabled = canAct, Tip = "Also removes the buildings inside it.",
				Do = function() Send("RemoveDistrict", CityParams({ districtType = item.Row.DistrictType })); end });
		end
		return WithCityFate(actions);
	end,
};

-- ===========================================================================
-- Map tab
-- ===========================================================================
local ERASERS = {
	{ "EraseFeature", "Erase feature", "ICON_UNITOPERATION_REMOVE_FEATURE", "Clears woods, marsh and the like." },
	{ "EraseImprovement", "Erase improvement", "ICON_UNITOPERATION_REMOVE_IMPROVEMENT", "Clears farms, mines and the like." },
	{ "EraseRoute", "Erase road", "ICON_UNITOPERATION_BUILD_ROUTE", "Clears roads and railroads." },
	{ "EraseResource", "Erase resource", "ICON_UNITOPERATION_REMOVE_FEATURE", "Clears the resource." },
	{ "EraseUnits", "Remove units", "ICON_UNITCOMMAND_DELETE", "Removes every unit on the tile, yours or not." },
	{ "Repair", "Repair", "ICON_UNITOPERATION_REPAIR", "Repairs a pillaged improvement." },
};

Tabs.Map = {
	Label = "Map", Hint = "Search map edits", Prompt = "Pick what to put on the map", Filter = "Feature",
	Filters = { { "Feature", "Features", 86, nil, GRASS }, { "Improvement", "Improvements", 120, nil, PLAINS }, { "Route", "Roads", 70, nil, SLATE },
		{ "Terrain", "Terrain", 78, nil, COAST }, { "Erase", "Erase", 68, nil, CLAY } },
	Options = {},
	HidesPlayer = true,
	Build = function()
		local items = {};
		local function Add(row, group, paint, typeName, icons)
			local item = MakeItem(Locale.Lookup(row.Name), group, paint, icons, row);
			item.Edit, item.TypeName = group, typeName;
			table.insert(items, item);
		end
		for row in GameInfo.Features() do
			local isUnsafe = row.NaturalWonder or row.FeatureType == "FEATURE_VOLCANO"
				or string.find(row.FeatureType, "BURN", 1, true) ~= nil;
			if not isUnsafe then Add(row, "Feature", GRASS, row.FeatureType, { "ICON_" .. row.FeatureType }); end
		end
		for row in GameInfo.Improvements() do
			if not row.BarbarianCamp then
				Add(row, "Improvement", PLAINS, row.ImprovementType, { row.Icon or "", "ICON_" .. row.ImprovementType });
			end
		end
		for row in GameInfo.Routes() do
			Add(row, "Route", SLATE, row.RouteType, { "ICON_UNITOPERATION_BUILD_ROUTE" });
		end
		for row in GameInfo.Terrains() do
			if not row.Water and not row.Mountain then
				Add(row, "Terrain", COAST, row.TerrainType, { "ICON_" .. row.TerrainType });
			end
		end
		SortByName(items);
		for _, def in ipairs(ERASERS) do
			local item = MakeItem(def[2], "Erase", CLAY, { def[3] });
			item.Edit, item.Note = def[1], def[4];
			table.insert(items, item);
		end
		return items;
	end,
	Info = function(item)
		if item.Note ~= nil then return item.Note; end
		if item.Group == "Terrain" then return "The map may only redraw after you save and reload."; end
		if item.Group == "Improvement" then return "Belongs to whoever owns the tile."; end
		return "";
	end,
	Actions = function(item)
		return { { Label = "Use on map", Enabled = item ~= nil, Do = function()
			StartPlacing(item.Name, function(x, y)
				Send("EditTile", { edit = item.Edit, typeName = item.TypeName, x = x, y = y });
			end);
		end },
		{ Label = Game.GetLocalObserver() == PlayerTypes.OBSERVER and "Back to my view" or "Show whole map",
			Tip = "Lifts the fog without exploring anything. Click again to go back.",
			Do = function() Send("ToggleObserver", { owner = Game.GetLocalPlayer() }); end } };
	end,
};

-- ===========================================================================
-- Empire tab
-- ===========================================================================
local EMPIRE_ITEMS = {
	{ "Gold", "Gold", PLAINS, "[ICON_GoldLarge]", 1000, function(p) return p:GetTreasury():GetGoldBalance(); end },
	{ "Faith", "Faith", SLATE, "[ICON_FaithLarge]", 1000, function(p) return p:GetReligion():GetFaithBalance(); end },
	{ "Favor", "Diplomatic favor", COAST, "[ICON_FAVOR_LARGE]", 100, function(p) return p:GetFavor(); end },
	{ "Envoys", "Envoys", OCEAN, "[ICON_Envoy]", 1, function(p) return p:GetInfluence():GetTokensToGive(); end },
	{ "Governors", "Governor titles", VIOLET, "[ICON_Governor]", 1,
		function(p) return p:GetGovernors():GetGovernorPoints() - p:GetGovernors():GetGovernorPointsSpent(); end },
	{ "EraScore", "Era score", CLAY, "[ICON_GLORY_NORMAL_AGE]", 10,
		function(p) return Game.GetEras():GetPlayerCurrentScore(p:GetID()); end },
};
local CAN_TAKE = { Gold = true, Faith = true, Favor = true, EraScore = true };

Tabs.Empire = {
	Label = "Empire", Hint = "Search", Prompt = "Pick what to add", Filter = "All",
	Filters = { { "All", "All", 50 }, { "Treasury", "Treasury", 80 }, { "GreatPeople", "Great People", 104 } },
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
		for row in GameInfo.GreatPersonClasses() do
			local item = MakeItem(Locale.Lookup(row.Name), "GreatPeople", GRASS, { "ICON_" .. row.UnitType .. "_PORTRAIT" }, row, "GreatPeople");
			item.Amount = 100;
			item.Get = function(p) return p:GetGreatPeoplePoints():GetPointsTotal(row.Index); end;
			table.insert(items, item);
		end
		return items;
	end,
	Info = function(item)
		local value = Try(function() return item.Get(Players[m_target]); end);
		local unit = item.Kind == "GreatPeople" and " points" or "";
		return value ~= nil and ("Now: " .. math.floor(value) .. unit) or "";
	end,
	Actions = function(item)
		local function Change(sign)
			if item.Kind == "GreatPeople" then
				Send("GreatPeople", { target = m_target, classType = item.Row.GreatPersonClassType, amount = m_amount });
			else
				Send("Empire", { target = m_target, kind = item.Kind, amount = sign * m_amount, label = item.Name });
			end
		end
		local function ForAll(command) return function() Send(command, { target = m_target }); end; end
		return {
			{ Label = "Add", Enabled = item ~= nil, Do = function() Change(1); end },
			{ Label = "Take away", Enabled = item ~= nil and CAN_TAKE[item.Kind] == true, Do = function() Change(-1); end },
			{ Label = "Heal all units", Do = ForAll("HealAllUnits") },
			{ Label = "Restore all moves", Do = ForAll("RestoreAllMoves"), Tip = "Every unit can move and attack again." },
			{ Label = "Repair all cities", Do = ForAll("HealAllCities") },
			{ Label = "Reveal map", Do = ForAll("RevealMap"), Tip = "Explores the whole map. This cannot be undone." },
		};
	end,
};

-- ===========================================================================
-- Window
-- ===========================================================================
local function BuildPlayerPullDown()
	local ids = { Game.GetLocalPlayer() };
	for _, list in ipairs({ PlayerManager.GetAliveMajorIDs(), PlayerManager.GetAliveMinorIDs() }) do
		for _, playerID in ipairs(list) do
			if playerID ~= ids[1] then table.insert(ids, playerID); end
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
			UseCity(Players[playerID]:GetCities():GetCapitalCity());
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
	Controls.SearchHint:SetText(tab.Hint);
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
	BuildPlayerPullDown();
	if FindCity() == nil then UseCity(Players[m_target]:GetCities():GetCapitalCity()); end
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
		tab.Inst.Text:SetText(tab.Label);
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
	if pUnit == nil then SetStatus("Select a unit first.", false); return; end
	local params = extra or {};
	params.owner, params.unitID = pUnit:GetOwner(), pUnit:GetID();
	Send(command, params);
end

local function SendForCity(command, extra)
	local pCity = UI.GetHeadSelectedCity();
	if pCity == nil then SetStatus("Select a city first.", false); return; end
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
	m_deleteButton.Text:SetText("Delete");
end

local function RefreshQuickBar()
	ResetDeleteButton();
	local pUnit = UI.GetHeadSelectedUnit();
	local pCity = UI.GetHeadSelectedCity();
	Controls.QuickBar:SetHide(m_isBarOff or (pUnit == nil and pCity == nil));
	Controls.QuickUnitActions:SetHide(pUnit == nil);
	Controls.QuickCityActions:SetHide(pUnit ~= nil or pCity == nil);
	Controls.DockUnit:SetHide(pUnit == nil);
	Controls.DockCity:SetHide(pUnit ~= nil or pCity == nil);
	Controls.DockHint:SetHide(pUnit ~= nil or pCity ~= nil);
	local name, info, more = "", "", "";
	if pUnit ~= nil then
		local kUnit = GameInfo.Units[pUnit:GetUnitType()];
		local maxHP = pUnit:GetMaxDamage();
		name = Locale.Lookup(pUnit:GetName()) .. FormationName(kUnit, GetFormation(pUnit));
		info = "Health " .. (maxHP - pUnit:GetDamage()) .. "/" .. maxHP;
		more = ", moves " .. pUnit:GetMovementMovesRemaining() .. "/" .. pUnit:GetMaxMoves();
	elseif pCity ~= nil then
		name = Locale.Lookup(pCity:GetName());
		info = "Population " .. pCity:GetPopulation();
	end
	Controls.QuickName:SetText(name);
	Controls.QuickInfo:SetText(info .. more);
	Controls.DockName:SetText(name);
	Controls.DockInfo:SetText(info);
end

local function SetBarOff(isOff)
	m_isBarOff = isOff;
	Controls.LaunchButton:SetToolTipString("Cheat Studio (Ctrl+K)[NEWLINE]Right-click to "
		.. (isOff and "show" or "hide") .. " the bar for the selected unit or city.");
	RefreshQuickBar();
	SaveSetting("BarOff", isOff);
	print("quick bar " .. (isOff and "off" or "on"));
end

local function OpenCityTab(filter)
	m_tab = "City";
	Tabs.City.Filter = filter;
	Tabs.City.Chips.Select(filter);
	if IsWindowOpen() then ShowTab("City"); else OpenWindow(); end
end

-- Shared by the quick bar and the docked menu. Icon, Glyph, Foot and Paint are for the docked tiles.
local UNIT_ACTIONS = {
	{ Label = "Heal", Tip = "Back to full health.", Icon = "ICON_UNITOPERATION_HEAL",
		Do = function() SendForUnit("HealUnit"); end },
	{ Label = "Restore moves", Tip = "Move and attack again this turn.", Icon = "ICON_UNITOPERATION_MOVE_TO",
		Do = function() SendForUnit("RestoreMoves"); end },
	{ Label = "+5 moves", Tip = "Five extra moves this turn.", Icon = "ICON_UNITOPERATION_MOVE_TO", Foot = "+5",
		Do = function() SendForUnit("AddMoves", { amount = 5 }); end },
	{ Label = "Level up", Tip = "Enough experience for the next promotion.", Icon = "ICON_UNITCOMMAND_PROMOTE",
		Do = function() SendForUnit("LevelUp"); end },
	{ Label = "Corps", Tip = "Turns it into a corps, or a fleet for ships.", Icon = "ICON_UNITCOMMAND_FORM_CORPS",
		Do = function() SendForUnit("SetFormation", { formation = 1 }); end },
	{ Label = "Army", Tip = "Turns it into an army, or an armada for ships.", Icon = "ICON_UNITCOMMAND_FORM_ARMY",
		Do = function() SendForUnit("SetFormation", { formation = 2 }); end },
	{ Label = "Duplicate", Tip = "Creates another of this unit next to it.", Icon = "ICON_UNITCOMMAND_GIFT",
		Do = function()
			local pUnit = UI.GetHeadSelectedUnit();
			SendForUnit("DuplicateUnit", { formation = pUnit ~= nil and GetFormation(pUnit) or 0 });
		end },
	{ Label = "Delete", Tip = "Removes the unit. Asks for a second click.", Icon = "ICON_UNITCOMMAND_DELETE", Paint = SLATE,
		Do = function()
			if m_confirmDelete then
				ResetDeleteButton();
				SendForUnit("DeleteUnit");
			else
				m_confirmDelete = true;
				m_deleteButton.Text:SetText("Really delete?");
				SetStatus("Click Delete again to remove this unit.", false);
			end
		end },
};

local CITY_ACTIONS = {
	{ Label = "Repair", Tip = "Full health for the city, its walls and encampment.", Icon = "ICON_UNITOPERATION_REPAIR",
		Do = function() SendForCity("HealCity"); end },
	{ Label = "Finish build", Tip = "Completes whatever is being built.", Glyph = "[ICON_ProductionLarge]",
		Do = function() SendForCity("FinishProduction"); end },
	{ Label = "Full loyalty", Tip = "Restores the city's loyalty.", Icon = "ICON_CIVILOPEDIA_GOVERNORS",
		Do = function() SendForCity("FullLoyalty"); end },
	{ Label = "Buildings", Tip = "Add or remove buildings in this city.", Icon = "ICON_CIVILOPEDIA_BUILDINGS", Paint = SLATE,
		Do = function() OpenCityTab("Building"); end },
	{ Label = "+1 population", Tip = "Adds one citizen.", Icon = "ICON_CITIZEN", Foot = "+1",
		Do = function() SendForCity("AddPopulation", { amount = 1 }); end },
	{ Label = "+5 population", Tip = "Adds five citizens.", Icon = "ICON_CITIZEN", Foot = "+5",
		Do = function() SendForCity("AddPopulation", { amount = 5 }); end },
	{ Label = "-1 population", Tip = "Removes one citizen.", Icon = "ICON_CITIZEN", Foot = "-1",
		Do = function() SendForCity("AddPopulation", { amount = -1 }); end },
	{ Label = "Districts", Tip = "Add or remove districts in this city.", Icon = "ICON_CIVILOPEDIA_DISTRICTS", Paint = SLATE,
		Do = function() OpenCityTab("District"); end },
};

local function BuildQuickBar()
	local function Add(stack, action)
		local inst = {};
		ContextPtr:BuildInstanceForControl("QuickInstance", inst, stack);
		inst.Text:SetText(action.Label);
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
-- Docked menu in the World Tracker, above research. Always acts on the player.
-- ===========================================================================
local DOCK_HEIGHT, DOCK_FOLDED = 270, 30;
local DOCK_STEP_X, DOCK_STEP_Y = 47, 41;

local function GetEmpireActions()
	local me = Game.GetLocalPlayer();
	local actions = {};
	for _, item in ipairs(Tabs.Empire.Items) do
		if item.Kind ~= "GreatPeople" then
			local function Change(sign)
				return function() Send("Empire", { target = me, kind = item.Kind, amount = sign * item.Amount, label = item.Name }); end;
			end
			local canTake = CAN_TAKE[item.Kind] == true;
			table.insert(actions, { Label = "+" .. item.Amount .. " " .. item.Name, Foot = "+" .. item.Amount, Glyph = item.Glyph,
				Paint = item.Paint, Do = Change(1), Undo = canTake and Change(-1) or nil,
				Tip = canTake and "Right-click to take it away." or "" });
		end
	end
	table.insert(actions, { Label = "Finish current tech", Tip = "", Glyph = "[ICON_ScienceLarge]", Paint = OCEAN,
		Do = function() FinishCurrent("Tech", me); end });
	table.insert(actions, { Label = "Finish current civic", Tip = "", Glyph = "[ICON_CultureLarge]", Paint = VIOLET,
		Do = function() FinishCurrent("Civic", me); end });
	table.insert(actions, { Label = "+10 of every strategic", Tip = "Up to the stockpile limit.", Icon = "ICON_RESOURCE_IRON", Foot = "+10", Paint = CLAY,
		Do = function() Send("AddResourceClass", { target = me, class = "RESOURCECLASS_STRATEGIC", amount = 10 }); end });
	table.insert(actions, { Label = "Heal all units", Tip = "", Icon = "ICON_UNITOPERATION_HEAL", Foot = "All", Paint = GRASS,
		Do = function() Send("HealAllUnits", { target = me }); end });
	table.insert(actions, { Label = "Show or hide whole map", Tip = "Lifts the fog without exploring anything. Click again to go back.",
		Icon = "ICON_UNITOPERATION_AUTO_EXPLORE", Paint = COAST,
		Do = function() Send("ToggleObserver", { owner = me }); end });
	return actions;
end

-- Rows interlock like the big tiles. isShort leaves one tile out of every second row.
local function BuildDockTiles(parent, actions, columns, isShort, paint)
	local column, row = 0, 0;
	for _, action in ipairs(actions) do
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
	end
end

local function RefreshDock()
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
	BuildDockTiles(Controls.DockUnit, UNIT_ACTIONS, 4, false, CLAY);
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
local function CheckForResult()
	local kShared = ExposedMembers.CheatStudio;
	if kShared == nil or kShared.Seq == nil or kShared.Seq == m_lastSeq then return; end
	m_lastSeq = kShared.Seq;
	if m_isPlacing and m_placeOnce and kShared.Ok then StopPlacing(true); end
	RefreshQuickBar();
	SetStatus(tostring(kShared.Message), kShared.Ok);
	if IsWindowOpen() then
		RefreshTiles(true);
		RefreshSlip();
	end
end

local function OnSelectionChanged()
	RefreshQuickBar();
	local pCity = UI.GetHeadSelectedCity();
	if pCity == nil then return; end
	UseCity(pCity);
	if IsWindowOpen() and m_tab == "City" then
		RefreshTiles(true);
		RefreshSlip();
	end
end

-- Keeps health and moves on the bar current while the unit acts
local function OnUnitChanged(playerID, unitID)
	local pUnit = UI.GetHeadSelectedUnit();
	if pUnit ~= nil and pUnit:GetOwner() == playerID and pUnit:GetID() == unitID then RefreshQuickBar(); end
end

local function OnInputAction(actionId)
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
	{ "GameCoreEventPublishComplete", CheckForResult },
	{ "LoadGameViewStateDone", AttachToHud },
};

local function OnShutdown()
	LuaEvents.WorldInput_WBSelectPlot.Remove(OnMapPlotSelected);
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

local function Initialize()
	if GameConfiguration.IsAnyMultiplayer() or Game.GetLocalPlayer() < 0 then
		Controls.LaunchHolder:SetHide(true);
		print("CheatStudio: disabled (multiplayer or no local player)");
		return;
	end

	m_target = Game.GetLocalPlayer();
	m_lastSeq = ExposedMembers.CheatStudio ~= nil and ExposedMembers.CheatStudio.Seq or nil;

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
	OnClick(Controls.PlacingDone, function() StopPlacing(true); end);

	ContextPtr:SetInputHandler(OnInput, true);
	ContextPtr:SetShutdown(OnShutdown);
	-- LoadGameViewStateDone only comes once per game, so attach again when the game reloads our files
	ContextPtr:SetInitHandler(function(isReload)
		if isReload then AttachToHud(); end
	end);
	LuaEvents.WorldInput_WBSelectPlot.Add(OnMapPlotSelected);
	for _, entry in ipairs(EVENT_HANDLERS) do Events[entry[1]].Add(entry[2]); end

	local counts = {};
	for _, key in ipairs(TAB_ORDER) do table.insert(counts, key .. " " .. #Tabs[key].Items); end
	print("CheatStudio: UI loaded. " .. table.concat(counts, ", "));
end

Initialize();
