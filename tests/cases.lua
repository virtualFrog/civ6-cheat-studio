local pass=0
local function eq(a,b,m) assert(a==b, m..": expected "..tostring(b)..", got "..tostring(a)); pass=pass+1 end
local function text(i) return (i.Name or i.Text or i.Title)._text end
local function find(name,parent,t) for _,b in ipairs(BUILT) do if b.name==name and (parent==nil or b.parent==parent) and text(b.inst)==t and not b.inst[b.inst.Button and "Button" or "Group"]._hidden then return b.inst end end error("no "..name.." '"..t.."'") end
local function tile(t) for _,b in ipairs(BUILT) do if b.name=="TileInstance" and b.inst.Name._text==t and not b.inst.Tile._hidden then return b.inst end end return nil end
local function pick(t) local i=tile(t); assert(i,"no tile "..t); Click(i.Button) end
local function tab(t) Click(find("TabInstance",nil,t).Button) end
local function chip(t) local ok,i=pcall(find,"FilterInstance",nil,t); if not ok then i=find("ChipInstance",nil,t) end; Click(i.Button) end
local function act(t) for _,n in ipairs({"PrimaryInstance","SecondaryInstance"}) do for _,b in ipairs(BUILT) do if b.name==n and b.inst.Text._text==t and not b.inst.Button._hidden then Click(b.inst.Button) return end end end error("no action "..t) end
local function quick(p,t) Click(find("QuickInstance",p,t).Button) end
local function status() return Controls.StatusLabel._text end
local click=LuaEvents.WorldInput_WBSelectPlot.fire
local function place(x) click(x,0,true,false); click(x,0,false,false) end
local function done() click(2,0,false,true) end
local P=Players[0]
INIT(false); eq(ContextPtr._hidden,true,"normal start waits for the game")
Events.LoadGameViewStateDone.fire()
eq(Controls.Window._hidden,true,"starts closed"); eq(Controls.QuickBar._hidden,true,"no quick bar without selection")
Click(Controls.LaunchButton); eq(Controls.Window._hidden,false,"opens"); eq(ContextPtr._hidden,false,"mod layer is visible"); eq(#Controls.PlayerPullDown._entries,4,"players")
eq(Controls.PickName._text,"Pick a unit","prompt"); eq(tile("GREAT_GENERAL"),nil,"no great people units")
-- search and filter reuse tiles
Controls.Search._text="WaR"; Controls.Search._changed(Controls.Search); eq(tile("GALLEY"),nil,"search hides"); assert(tile("WARRIOR"))
Controls.Search._text="zzz"; Controls.Search._changed(Controls.Search); eq(Controls.TilesEmpty._hidden,false,"empty text")
Click(Controls.SearchClear); assert(tile("GALLEY")); chip("Naval"); eq(tile("WARRIOR"),nil,"filter"); chip("All")
-- units
pick("WARRIOR"); chip("Army"); chip("3"); eq(Controls.PickName._text,"WARRIOR Army","title"); act("Spawn at capital")
eq(#P.units,3,"3 spawned"); for _,u in ipairs(P.units) do eq(u.form,2,"army") end; eq(status(),"Spawned 3 x WARRIOR.","status")
chip("1"); pick("GALLEY"); chip("Fleet"); act("Place on map"); eq(Controls.Window._hidden,true,"hides"); eq(Controls.PlacingBanner._hidden,false,"banner")
place(3); eq(P.units[4].form,1,"fleet"); place(2); eq(#P.units,4,"refused on land"); done(); eq(Controls.Window._hidden,false,"reopens"); eq(UI.GetInterfaceMode(),1,"mode")
pick("BUILDER"); eq(Controls.PickName._text,"BUILDER","civilian single"); pick("MISSIONARY"); act("Spawn at capital"); eq(#P.units,4,"needs religion")
P.religion=4; act("Spawn at capital"); eq(P.units[5].rel,4,"religion")
Click(Controls.PlayerPullDown._entries[2].Button); pick("WARRIOR"); act("Spawn at capital"); eq(#Players[1].units,1,"for egypt"); eq(status(),"Egypt: Spawned 1 x WARRIOR.","names the other player")
Players[1].units={}; CLOSED=true; act("Spawn at capital"); eq(#Players[1].units,1,"closed tile, one unit"); eq(Players[1].units[1].x,9,"goes next door")
FULL=true; act("Spawn at capital"); eq(#Players[1].units,1,"nothing left off the map"); eq(status(),"Egypt: No room for WARRIOR there.","says so"); CLOSED=nil; FULL=nil
Click(Controls.PlayerPullDown._entries[1].Button)
-- resources
tab("Resources"); eq(tile("WARRIOR"),nil,"tab swaps tiles"); eq(tile("Site"),nil,"no artifacts"); pick("Iron")
local edit; for _,b in ipairs(BUILT) do if b.name=="OptionInstance" and b.inst.Title._text=="Amount" then edit=b.inst.Edit end end
edit._text="250"; edit._changed(edit); act("Add to stockpile"); eq(P.res[0],250,"typed"); chip("50"); act("Add to stockpile"); eq(P.res[0],300,"chip")
pick("Fish"); eq(find("PrimaryInstance",nil,"Add to stockpile").Button._disabled,true,"bonus has no stockpile")
act("Place on map"); place(2); eq(PLOTS[2].res,-1,"fish on land"); place(3); eq(PLOTS[3].res,1,"fish"); place(1); eq(PLOTS[1].res,-1,"city")
eq(INPUT({GetMessageType=function() return 5 end,GetKey=function() return 27 end}),true,"esc"); eq(Controls.Window._hidden,false,"reopened")
-- research
tab("Research"); eq(tile("Code of Laws"),nil,"techs first"); pick("Currency"); chip("This and all before it"); act("Complete")
eq(P.techs[7] and P.techs[8] and P.techs[9],true,"chain"); eq(status(),"Completed Currency and 2 before it.","chain text")
eq(tile("Pottery").Owned._hidden,false,"tick"); eq(tile("Future Tech").Owned._hidden,true,"no tick")
act("Remove"); eq(P.techs[9],false,"removed"); eq(P.techs[8],true,"earlier kept"); eq(tile("Currency").Owned._hidden,true,"tick gone")
chip("Only this one"); act("Remove"); eq(status(),"Currency is not complete yet.","remove twice")
-- ticks follow the gameplay script even when the interface's own copy is out of date
local ask=ExposedMembers.CheatStudio.IsOwned; ExposedMembers.CheatStudio.IsOwned=function(kind,p,i) return kind=="Tech" and i==9 end; chip("Techs"); eq(tile("Currency").Owned._hidden,false,"asks gameplay"); eq(tile("Pottery").Owned._hidden,true,"only gameplay counts"); eq(Controls.PickInfo._text:find("Complete",1,true)~=nil,true,"slip agrees")
ExposedMembers.CheatStudio.IsOwned=nil; chip("Techs"); eq(tile("Pottery").Owned._hidden,false,"falls back to the interface"); ExposedMembers.CheatStudio.IsOwned=ask; chip("Techs")
act("Complete all techs"); eq(P.techs[9],true,"all"); eq(P.techs[10],nil,"repeatable skipped"); act("Finish current tech"); eq(P.tech,25,"current")
chip("Civics"); pick("Code of Laws"); act("Complete"); eq(P.civics[3],true,"civic")
act("Finish current civic"); eq(status(),"That player is not working on a civic.","civic reason"); act("Complete all civics")
-- city
tab("City"); eq(tile("Palace"),nil,"no palace"); pick("Library"); act("Add building"); eq(P.blds[1],nil,"needs campus"); eq(status(),"Library needs this district first: Campus.","reason")
pick("Monument"); act("Add building"); eq(P.blds[2],true,"monument"); eq(tile("Monument").Owned._hidden,false,"built tick"); act("Remove building"); eq(P.blds[2],nil,"removed")
chip("Districts"); eq(tile("Canal"),nil,"no canal"); eq(tile("City Center"),nil,"no center"); pick("Seowon"); act("Place on map")
place(6); eq(PLOTS[6].dist,-1,"foreign tile"); place(4); eq(PLOTS[4].dist,-1,"mountain"); place(7); eq(PLOTS[7].dist,-1,"too far"); eq(Controls.Window._hidden,true,"still placing")
place(2); eq(PLOTS[2].dist,2,"seowon"); eq(Controls.Window._hidden,false,"window returns after one"); eq(status(),"Built Seowon.","status kept")
pick("Campus"); act("Place on map"); place(4); eq(Controls.PlacingStatus._text,"The city already has this: Campus.","replacement counts"); done()
chip("Buildings"); pick("Library"); act("Add building"); eq(P.blds[1],true,"library in seowon")
chip("Districts"); pick("Seowon"); act("Remove district"); eq(P.dists[2],nil,"district gone"); eq(P.blds[1],nil,"its buildings gone"); PLOTS[2].dist=-1
-- a district that needs a feature
pick("Mbanza"); act("Place on map"); place(2); eq(P.dists[5],nil,"mbanza needs woods"); assert(string.find(Controls.StatusLabel._text,"does not fit",1,true),"says why"); done()
PLOTS[2].feat=0; pick("Mbanza"); act("Place on map"); place(2); eq(P.dists[5],true,"mbanza on woods")
P.dists[5]=nil; PLOTS[2].feat=-1; PLOTS[2].dist=-1
-- the interface hears about a change late, so ticks are read again a moment later
assert(UPDATE,"refresh is waiting"); eq(tile("Mbanza").Owned._hidden,false,"tick before")
UPDATE(0.1); assert(UPDATE,"still waiting"); eq(tile("Mbanza").Owned._hidden,false,"not read again yet")
UPDATE(0.4); eq(UPDATE,nil,"refresh done"); eq(tile("Mbanza").Owned._hidden,true,"tick read again")
pick("Harbor"); act("Place on map"); place(2); eq(P.dists[3],nil,"harbor on land"); done()
chip("Wonders"); pick("Great Lighthouse"); act("Place on map"); place(2); eq(P.blds[4],nil,"needs water"); place(3); eq(P.blds[4],true,"wonder")
act("Place on map"); place(3); eq(Controls.PlacingStatus._text,"Great Lighthouse already exists.","one per world"); done(); PLOTS[3].wonder=-1
-- map
tab("Map"); eq(Controls.TargetArea._hidden,true,"no player on map tab"); eq(tile("Volcano"),nil,"no volcano"); eq(tile("Everest"),nil,"no natural wonder")
pick("Woods"); act("Use on map"); place(5); eq(PLOTS[5].feat,0,"woods"); place(3); eq(PLOTS[3].feat,-1,"not on water"); place(1); eq(PLOTS[1].feat,-1,"not in city"); done()
chip("Improvements"); eq(tile("Camp"),nil,"no camp"); pick("Farm"); act("Use on map"); place(5); eq(PLOTS[5].imp,-1,"farm on woods"); place(2); eq(PLOTS[2].imp,0,"farm"); done()
chip("Terrain"); eq(tile("Mountain"),nil,"no mountains"); eq(tile("Coast"),nil,"no water"); pick("Desert"); act("Use on map")
place(5); eq(PLOTS[5].terr,0,"woods in the way"); place(7); eq(PLOTS[7].terr,1,"desert"); place(4); eq(PLOTS[4].terr,3,"mountain kept"); done()
chip("Roads"); pick("Ancient Road"); act("Use on map"); place(5); eq(PLOTS[5].route,0,"road"); done()
chip("Erase")
local function erase(label,key,x) pick(label); act("Use on map"); place(x); eq(PLOTS[x][key],-1,label); place(x); assert(Controls.PlacingStatus._text:find("There is no"),label); done() end
erase("Erase feature","feat",5); erase("Erase road","route",5); erase("Erase improvement","imp",2); erase("Erase resource","res",3)
local n=#P.units; pick("Remove units"); act("Use on map"); place(1); assert(#P.units<n,"units removed"); done()
-- empire
tab("Empire")
local function give(label,key,want) pick(label); act("Add"); eq(P[key],want,label) end
give("Gold","gold",1050); give("Faith","faith",1000); give("Diplomatic Favor","favor",100); give("Envoys","env",1); give("Governor Title","gov",1); give("Era Score","era",10)
pick("Gold"); eq(tile("Gold").Icon._tex,"CheatStudio_Empire.dds","large gold icon"); eq(Controls.PickIcon._tex,"CheatStudio_Empire.dds","on the slip too"); eq(tile("Great General").Icon._tex,"sheet","portraits stay"); eq(Controls.PickInfo._text,"Now: 1050","value"); act("Take away"); eq(P.gold,50,"taken"); eq(status(),"Took away 1000 Gold.","take text")
pick("Great General"); act("Add"); eq(P.gpp[0],100,"points"); eq(find("SecondaryInstance",nil,"Take away").Button._disabled,true,"no taking points")
P.units={}; tab("Units"); pick("WARRIOR"); act("Spawn at capital"); tab("Empire"); act("Heal all units"); eq(P.units[1].dmg,0,"healed")
act("Reveal map"); eq(REVEALED,true,"reveal"); act("Repair all cities"); eq(P.garrison,0,"cities"); act("Restore all moves")
Click(Controls.CloseButton)
-- quick bar
SEL=P.units[1]; SEL.dmg=30; SEL.form=0; Events.UnitSelectionChanged.fire(); eq(Controls.QuickBar._hidden,false,"bar shows"); eq(Controls.QuickInfo._text,"Health 70/100, Moves 2/2","info")
local U="QuickUnitActions"; quick(U,"Heal"); eq(SEL.dmg,0,"heal"); quick(U,"Corps"); eq(SEL.form,1,"corps"); quick(U,"Duplicate"); eq(P.units[2].form,1,"copies corps"); quick(U,"Army"); eq(SEL.form,2,"army")
quick(U,"Level up"); eq(SEL.xp,15,"xp"); quick(U,"Restore moves"); quick(U,"+5 moves"); quick(U,"Delete"); eq(#P.units,2,"confirm"); quick(U,"Really delete?"); eq(#P.units,1,"deleted")
SEL=nil; SELCITY=P.city; P.garrison=50; Events.CitySelectionChanged.fire(); eq(Controls.QuickCityActions._hidden,false,"city bar")
local C="QuickCityActions"; PLOTS[5].dist=3; quick(C,"Repair"); eq(P.garrison,0,"repair"); eq(P.outpost,0,"outer district repaired"); PLOTS[5].dist=-1; quick(C,"+5 population"); eq(P.pop,9,"pop"); quick(C,"-1 population"); eq(P.pop,8,"minus")
P.pop=1; quick(C,"-1 population"); eq(P.pop,1,"keeps last citizen"); quick(C,"Finish build"); eq(P.built,true,"built"); quick(C,"Full loyalty"); eq(P.loyal,true,"loyal")
quick(C,"Buildings"); eq(Controls.Window._hidden,false,"opens city tab")
Events.InputActionTriggered.fire("CheatStudio_Toggle"); eq(Controls.Window._hidden,true,"hotkey")
SEL=P.units[1]; SEL.dmg=9; Events.InputActionTriggered.fire("CheatStudio_Heal"); eq(SEL.dmg,0,"hotkey heal")
Events.UnitSelectionChanged.fire(); eq(Controls.QuickBar._hidden,false,"bar on"); Click(Controls.QuickClose); eq(Controls.QuickBar._hidden,true,"x hides bar")
Events.UnitSelectionChanged.fire(); eq(Controls.QuickBar._hidden,true,"stays hidden on new selection")
local win=Controls.Window._hidden; Controls.LaunchButton._cb[4](); eq(Controls.QuickBar._hidden,false,"right-click shows"); eq(Controls.Window._hidden,win,"window untouched"); Controls.LaunchButton._cb[4](); eq(Controls.QuickBar._hidden,true,"right-click hides")
P.techs={}; P.tech=3; Events.InputActionTriggered.fire("CheatStudio_Tech"); eq(P.tech,25,"tech key")
Events.InputActionTriggered.fire("CheatStudio_Bar"); eq(Controls.QuickBar._hidden,false,"bar key")
SEL.xp=5; SEL.extra=0; Events.InputActionTriggered.fire("CheatStudio_LevelUp"); eq(SEL.xp,15,"level key"); eq(SEL.extra,1,"move to promote with")
P.religion=4; P.units={}; Click(Controls.LaunchButton); tab("Units"); pick("MISSIONARY"); act("Spawn at capital"); SEL=P.units[1]; SEL.rel=7; quick("QuickUnitActions","Duplicate"); eq(P.units[2].rel,7,"copy keeps religion"); SEL=nil
tab("Resources"); local iron=P.res[0]; act("Add every strategic"); assert(P.res[0]>iron,"class added"); eq(P.res[1],nil,"other classes untouched")
tab("Empire"); pick("Era Score"); act("Add"); local e=P.era; act("Take away"); eq(P.era,e-10,"era score down")
tab("Map"); act("Show whole map"); eq(OBS,1000,"observer"); act("Back to my view"); eq(OBS,0,"own view")
tab("City"); act("Raze city"); eq(P.gone,nil,"first click only asks"); act("Really raze it?"); eq(P.gone,nil,"capital safe"); eq(status(),"A capital cannot be razed.","reason")
P.capital={GetID=function() return 9 end}; Events.CitySelectionChanged.fire(); SELCITY=P.city; Events.CitySelectionChanged.fire()
act("Raze city"); tab("City"); act("Raze city"); eq(P.gone,nil,"switching tabs cancels the question"); act("Really raze it?"); eq(P.gone,"razed","razed"); eq(status(),"Razed Rome.","text")
P.gone=nil; SELCITY=P.city; Events.CitySelectionChanged.fire(); act("Make free city"); act("Really give it up?"); eq(P.gone,"free","freed")
-- docked menu
P.gone=nil; P.capital=nil; SEL=nil; SELCITY=nil; Events.UnitSelectionChanged.fire(); if not Controls.Window._hidden then Click(Controls.CloseButton) end
local function dock(p,n) local k=0; for _,b in ipairs(BUILT) do if b.name=="DockTileInstance" and b.parent==p then k=k+1; if k==n then return b.inst end end end error("no dock tile "..n) end
eq(Controls.DockPanel._hidden,false,"docked by default"); eq(Controls.DockHint._hidden,false,"hint without selection"); eq(Controls.DockUnit._hidden,true,"no unit tiles")
local g=P.gold; Click(dock("DockEmpire",1).Button); eq(P.gold,g+1000,"dock gold"); dock("DockEmpire",1).Button._cb[4](); eq(P.gold,g,"right-click takes"); eq(dock("DockEmpire",4).Button._cb[4],nil,"envoys cannot be taken")
P.tech=3; Click(dock("DockEmpire",7).Button); eq(P.tech,25,"dock tech"); Click(dock("DockEmpire",11).Button); eq(OBS,1000,"dock map"); Click(dock("DockEmpire",11).Button); eq(OBS,0,"dock map back")
eq(dock("DockEmpire",7).Tile._y,41,"second row"); eq(dock("DockEmpire",7).Tile._x,23,"interlocks")
local h=dock("DockEmpire",2).Button; h._cb[2](); eq(Controls.DockStatus._text,"+1000 Faith","names tile"); h._cb[3](); eq(Controls.DockStatus._text,"Back to your own view.","last result back")
Players[1].gold=0; Click(Controls.LaunchButton); Click(Controls.PlayerPullDown._entries[2].Button); Click(dock("DockEmpire",1).Button); eq(Players[1].gold,0,"dock acts on you only"); Click(Controls.PlayerPullDown._entries[1].Button); Click(Controls.CloseButton)
P.units={}; UnitManager.InitUnit(0,"UNIT_WARRIOR",1); SEL=P.units[1]; Events.UnitSelectionChanged.fire(); eq(Controls.DockUnit._hidden,false,"unit tiles"); eq(Controls.DockName._text,"UNIT_WARRIOR","name")
Click(dock("DockUnit",1).Button); eq(SEL.dmg,0,"dock heal"); Click(dock("DockUnit",8).Button); eq(#P.units,1,"dock delete asks"); eq(Controls.DockStatus._text,"Click Delete again to remove this unit.","says so"); Click(dock("DockUnit",8).Button); eq(#P.units,0,"dock delete")
SEL=nil; SELCITY=P.city; Events.CitySelectionChanged.fire(); eq(Controls.DockCity._hidden,false,"city tiles"); local pop=P.pop; Click(dock("DockCity",6).Button); eq(P.pop,pop+5,"dock population")
Click(Controls.DockHeader); eq(Controls.DockBody._hidden,true,"folds"); eq(Controls.DockPanel._h,30,"folded height"); eq(CONFIG.CheatStudio_Folded,1,"fold remembered"); Click(Controls.DockHeader)
Click(Controls.DockToggle); eq(Controls.DockPanel._hidden,true,"option off"); eq(CONFIG.CheatStudio_Docked,0,"off remembered"); eq(Controls.DockCheck._check,false,"tracker list agrees"); Controls.DockCheck._onCheck(); eq(Controls.DockPanel._hidden,false,"back on from the list")
Click(Controls.DockOpen); eq(Controls.Window._hidden,false,"opens window")
-- eras
tab("Units"); chip("All")
local function heading(t) for _,b in ipairs(BUILT) do if b.name=="SectionInstance" and b.inst.Title._text==t and not b.inst.Group._hidden then return b.inst end end return nil end
local function look(t) local i=tile(t); return i.Paint._tex=="CheatStudio_TilesEra.dds" and i.Paint._ty/120 or "plain" end
eq(look("WARRIOR"),0,"past"); eq(look("GALLEY"),1,"now"); eq(look("BOMBER"),2,"future"); eq(look("BUILDER"),"plain","builder has no era"); eq(look("MISSIONARY"),"plain","nor missionary")
eq(heading("Classical").Now._hidden,false,"now plate"); eq(heading("Ancient").Now._hidden,true,"only one"); assert(tile("WARRIOR").Icon._alpha<1,"faded")
eq(heading("Any era").Group._y,0,"first"); eq(tile("BUILDER").Tile._y,36,"below its heading"); eq(heading("Ancient").Group._y,36+89+31,"next section"); eq(tile("WARRIOR").Tile._y,36+89+31+36,"tile follows")
assert(Controls.TileScroll._scroll>0,"opens at current era"); pick("GALLEY"); assert(Controls.PickInfo._text:find("Classical"),"era on slip"); eq(Controls.PickPaint._ty,120,"slip look")
chip("Naval"); eq(heading("Ancient"),nil,"empty eras have no heading"); chip("All"); ERA=2; Click(Controls.CloseButton); Click(Controls.LaunchButton); eq(look("GALLEY"),0,"ages with the world"); eq(look("BOMBER"),1,"future arrives")
tab("Resources"); eq(look("Iron"),0,"iron ages"); eq(look("Fish"),"plain","fish has no era"); eq(heading("Any era").Group._y,0,"no era first"); eq(Controls.TileScroll._scroll,0,"resources open at the top"); pick("Iron"); assert(Controls.PickInfo._text:find("Classical[NEWLINE]",1,true),"resource era on slip")
ERA=1; tab("Map"); chip("Improvements"); eq(look("Farm"),"plain","farm any era"); eq(look("Airstrip"),2,"future improvement"); chip("Roads"); eq(look("Ancient Road"),0,"old road"); eq(look("Classical Road"),1,"road now"); eq(look("Railroad"),2,"railroad by its tech")
chip("Features"); eq(look("Woods"),"plain","features have no era"); eq(heading("Any era"),nil,"nor a heading"); tab("Empire"); eq(look("Gold"),"plain","nor the empire tab"); eq(heading("Any era"),nil,"no headings there")
ERA=1; tab("Research"); chip("Techs"); eq(look("Pottery"),0,"old tech"); eq(look("Currency"),1,"current tech"); eq(look("Future Tech"),2,"future tech"); eq(heading("Classical").Now._hidden,false,"research heading")
tab("City"); chip("Buildings"); eq(look("Monument"),0,"monument is ancient"); eq(look("Library"),1,"library now"); eq(look("Wat"),"plain","worship building any era"); eq(look("Gov Hall"),1,"earliest government of its tier")
pick("Library"); eq(Controls.PickInfo._text,"Classical[NEWLINE]Goes in: Campus","era on slip"); pick("Gov Hall"); eq(Controls.PickInfo._text,"Classical[NEWLINE]Building","no district")
chip("Wonders"); eq(look("Oracle"),2,"future wonder"); chip("Districts"); assert(heading("Ancient"),"district heading")
SHUTDOWN()
for _,l in ipairs(LOG) do assert(not l:find("Error in"), l) end

-- moving the window
local mapLocked; LuaEvents.Tutorial_DisableMapDrag.Add(function(v) mapLocked=v end)
if Controls.Window._hidden then Click(Controls.LaunchButton) end
local bar=Controls.TitleDrag; MOUSE={500,100}; bar._cb[1](); eq(Controls.Window._x,0,"no jump"); eq(mapLocked,true,"map stays still"); MOUSE={600,160}; bar._cb[1](); eq(Controls.Window._x,100,"moves right"); eq(Controls.Window._y,60,"moves down")
bar._cb[2](); eq(mapLocked,false,"map free again"); MOUSE={10,10}; bar._cb[1](); eq(Controls.Window._x,100,"second drag starts where it was"); MOUSE={-9000,-9000}; bar._cb[1](); eq(Controls.Window._x,-1250,"stays reachable"); eq(Controls.Window._y,-195,"title never above the screen")
INPUT({GetMessageType=function() return 6 end}); eq(mapLocked,false,"letting go anywhere ends it"); Click(Controls.CloseButton); Click(Controls.LaunchButton); eq(Controls.Window._x,-1250,"keeps its place")
-- wonder animation: after the window came back, or while still placing
LuaEvents.WonderBuiltPopup_Shown.fire(); eq(Controls.Window._hidden,true,"makes room"); LuaEvents.WonderBuiltPopup_Closed.fire(); eq(Controls.Window._hidden,false,"comes back")
tab("Units"); pick("WARRIOR"); act("Place on map"); UI.SetInterfaceMode(3); LuaEvents.WonderBuiltPopup_Shown.fire(); eq(Controls.Window._hidden,true,"stays away"); LuaEvents.WonderBuiltPopup_Closed.fire(); eq(Controls.Window._hidden,false,"back after placing"); UI.SetInterfaceMode(1)
Click(Controls.CloseButton); LuaEvents.WonderBuiltPopup_Shown.fire(); LuaEvents.WonderBuiltPopup_Closed.fire(); eq(Controls.Window._hidden,true,"stays closed if it was")
-- diplomacy
Click(Controls.LaunchButton); tab("Diplomacy"); local E=Players[1]
local function paint(t) return tile(t).Paint._tx/104 end
local function info() return Controls.PickInfo._text end
eq(Controls.PickName._text,"Pick a civilization or city-state","prompt"); eq(tile("Rome"),nil,"not yourself"); eq(tile("FREE_CITIES"),nil,"free cities are no city-state"); eq(paint("Egypt"),2,"unmet is grey"); assert(heading("City-States") and heading("Civilizations"),"two groups")
eq(look("Egypt"),"plain","no era look"); eq(find("PrimaryInstance",nil,"Meet").Button._disabled,true,"needs a pick")
pick("Egypt"); eq(info(),"Not met","state"); act("Meet"); eq(P.met[1] and E.met[0],true,"met both ways"); eq(status(),"Rome has met Egypt.","meet text"); eq(paint("Egypt"),5,"turns green at once")
eq(info(),"At Peace[NEWLINE]Their opinion: Friendly (+6)","opinion")
act("Declare War"); eq(E.war[0],true,"war"); eq(paint("Egypt"),0,"red"); eq(status(),"Rome, Egypt: At War.","war text")
STUBBORN=true; act("Make Peace"); eq(status(),"The game did not accept this: Make Peace.","refusal is told"); eq(paint("Egypt"),0,"still red"); BEGAN=57; act("Make Peace"); assert(status():find("peace possible in 7 turns",1,true),"tells the wait"); assert(info():find("in 7 turns",1,true),"on the slip too"); BEGAN=40; STUBBORN=nil; act("Make Peace"); eq(P.war[1],nil,"peace")
act("Send Delegation"); eq(P.deleg[1],true,"delegation"); eq(E.deleg[0],nil,"one way"); assert(info():find("Delegation sent",1,true),"shown"); eq(find("SecondaryInstance",nil,"Send Delegation").Button._disabled,true,"only once")
act("Form alliance"); eq(P.ally[1] and E.ally[0],true,"allied both ways"); eq(paint("Egypt"),1,"blue"); eq(find("PrimaryInstance",nil,"Declare War").Button._disabled,true,"no war on an ally")
UI.RequestPlayerOperation(0,99,{command="SetRelation",OnStart="CheatStudio_Command",target=0,other=1,relation="War"}); eq(P.war[1],nil,"nor from the script"); eq(status(),"End the alliance first.","says why")
act("End Alliance"); eq(P.ally[1] or E.ally[0],false,"over"); eq(paint("Egypt"),5,"green again")
chip("At War"); eq(tile("Egypt"),nil,"filter"); eq(Controls.TilesEmpty._text,"Nothing here.","empty filter"); chip("All")
act("Meet everyone"); eq(P.met[2],true,"all met"); eq(status(),"New contacts: 1.","count"); pick("Geneva"); eq(info(),"At Peace","city-state has no opinion"); eq(pcall(act,"Form alliance"),false,"nor alliances"); act("Declare War"); eq(Players[2].war[0],true,"war on city-state")
Click(Controls.PlayerPullDown._entries[2].Button); eq(tile("Egypt"),nil,"now everyone but Egypt"); assert(tile("Rome")); eq(paint("Geneva"),2,"their own relations"); act("Meet"); act("Declare War"); eq(E.war[2],true,"others can fight too")
Click(Controls.PlayerPullDown._entries[3].Button); eq(Controls.PickName._text,"Pick a civilization or city-state","pick cleared when it becomes the player"); pick("Egypt"); eq(info(),"At War","city-state side"); Click(Controls.PlayerPullDown._entries[1].Button)
Players[2].dead=true; chip("All"); eq(tile("Geneva"),nil,"dead ones disappear"); Players[2].dead=nil
local rel=ExposedMembers.CheatStudio.GetRelation; ExposedMembers.CheatStudio.GetRelation=nil; chip("All"); eq(paint("Geneva"),0,"falls back to the interface"); ExposedMembers.CheatStudio.GetRelation=rel
LuaEvents.DiplomacyActionView_HideIngameUI.fire(); eq(Controls.Window._hidden,true,"makes room for leaders"); LuaEvents.DiplomacyActionView_ShowIngameUI.fire(); eq(Controls.Window._hidden,false,"and returns")
for _,l in ipairs(LOG) do assert(not l:find("Error in"), l) end
return pass
