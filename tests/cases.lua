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
chip("Terrain"); eq(tile("Mountain"),nil,"no mountains"); pick("Desert"); act("Use on map")
place(5); eq(PLOTS[5].terr,0,"woods in the way"); place(7); eq(PLOTS[7].terr,1,"desert"); place(4); eq(PLOTS[4].terr,3,"mountain kept"); done()
-- land to water, the one way the game copes with
do local p=PLOTS[7]; local function no(why,m) place(7); eq(p.terr,1,m); assert(Controls.PlacingStatus._text:find(why,1,true),m..": "..Controls.PlacingStatus._text) end
pick("Coast"); act("Use on map"); place(4); eq(PLOTS[4].terr,3,"never a mountain")
p.river=true; no("river","not at a river"); p.river=nil; p.low=0; no("rising sea","not where the sea rises"); p.low=nil
p.imp=0; no("improvement","improvement first"); p.imp=-1; p.feat=0; no("feature","feature first"); p.feat=-1; p.res=1; no("resource","resource first"); p.res=-1
p.route=0; p.cliffNE=true; PLOTS[6].cliffW=true; local n=AREAS or 0; place(7); eq(p.terr,2,"water"); eq(p.route,-1,"road gone"); eq(p.cliffNE or PLOTS[6].cliffW,false,"cliffs gone"); eq(AREAS,n+1,"areas counted anew"); eq(p.lake,true,"a lake")
place(7); eq(AREAS,n+1,"once is enough"); done(); pick("Desert"); act("Use on map"); place(7); eq(p.terr,2,"no way back"); done(); p.terr=1; p.lake=nil end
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
local C="QuickCityActions"; PLOTS[4].dist=3; quick(C,"Repair"); eq(P.garrison,0,"repair"); eq(P.outpost,0,"outer district repaired"); PLOTS[4].dist=-1; quick(C,"+5 population"); eq(P.pop,9,"pop"); quick(C,"-1 population"); eq(P.pop,8,"minus")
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
-- claiming tiles: free ones only, and nothing breaks when the game refuses
P.gone=nil; SELCITY=P.city; Events.CitySelectionChanged.fire(); PLOTS[2].o.owner=-1; PLOTS[6].o.owner=-1; PLOTS[7].o.owner=-1; PLOTS[5].o.owner=1
tab("City"); REFUSE=true; act("Claim tiles around city"); eq(status(),"The game did not hand over the tiles.","refused"); REFUSE=nil
act("Claim tiles around city"); eq(status(),"Tiles claimed: 2.","claimed"); eq(PLOTS[2]:GetOwner(),0,"near tile"); eq(PLOTS[6]:GetOwner(),0,"fifth ring"); eq(PLOTS[7]:GetOwner(),-1,"sixth stays free"); eq(PLOTS[5]:GetOwner(),1,"foreign tile stays")
act("Claim tiles around city"); eq(status(),"No free tiles left within 5 tiles.","none left"); PLOTS[2].o.owner=-1; tab("Empire"); act("Claim tiles for all cities"); eq(PLOTS[2]:GetOwner(),0,"all cities")
PLOTS[5].o.owner=0; PLOTS[6].o.owner=1; PLOTS[7].o.owner=0; Click(Controls.CloseButton)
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
Click(dock("DockUnit",1).Button); eq(SEL.dmg,0,"dock heal"); Click(dock("DockUnit",11).Button); eq(#P.units,1,"dock delete asks"); eq(Controls.DockStatus._text,"Click Delete again to remove this unit.","says so"); Click(dock("DockUnit",11).Button); eq(#P.units,0,"dock delete")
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
ERA=1; tab("Research"); chip("Techs"); eq(look("Pottery"),0,"old tech"); eq(look("Currency"),1,"current tech"); eq(look("Future Tech"),2,"future tech"); eq(heading("Classical").Now._hidden,false,"research heading") eq(tile("Industrialization").Name._font,11,"a long word gets smaller type"); eq(tile("Future Tech").Name._font,12,"others keep theirs");
tab("City"); chip("Buildings"); eq(look("Monument"),0,"monument is ancient"); eq(look("Library"),1,"library now"); eq(look("Wat"),"plain","worship building any era"); eq(look("Gov Hall"),1,"earliest government of its tier")
pick("Library"); eq(Controls.PickInfo._text,"Classical[NEWLINE]Goes in: Campus","era on slip"); pick("Gov Hall"); eq(Controls.PickInfo._text,"Classical[NEWLINE]Building","no district")
chip("Wonders"); eq(look("Oracle"),2,"future wonder"); chip("Districts"); assert(heading("Ancient"),"district heading")
SHUTDOWN()
assert(not CRASHED,"a script asked for a government or policy by hash, which crashes the game")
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
local real=P:GetDiplomacy(); local set=real.SetHasAllied; local get=P.GetDiplomacy; real.SetHasAllied=function() end; P.GetDiplomacy=function() return real end; act("End Alliance"); eq(status(),"They agreed on this alliance themselves. It only ends when it runs out.","a real alliance stays"); real.SetHasAllied=set; P.GetDiplomacy=get; act("End Alliance"); eq(P.ally[1] or E.ally[0],false,"over"); eq(paint("Egypt"),5,"green again")
chip("At War"); eq(tile("Egypt"),nil,"filter"); eq(Controls.TilesEmpty._text,"Nothing here.","empty filter"); chip("All")
act("Meet everyone"); eq(P.met[2],true,"all met"); eq(status(),"New contacts: 1.","count"); pick("Geneva"); eq(info(),"At Peace","city-state has no opinion"); eq(pcall(act,"Form alliance"),false,"nor alliances"); act("Declare War"); eq(Players[2].war[0],true,"war on city-state")
Click(Controls.PlayerPullDown._entries[2].Button); eq(tile("Egypt"),nil,"now everyone but Egypt"); assert(tile("Rome")); eq(paint("Geneva"),2,"their own relations"); act("Meet"); act("Declare War"); eq(E.war[2],true,"others can fight too")
Click(Controls.PlayerPullDown._entries[3].Button); eq(Controls.PickName._text,"Pick a civilization or city-state","pick cleared when it becomes the player"); pick("Egypt"); eq(info(),"At War","city-state side"); Click(Controls.PlayerPullDown._entries[1].Button)
Players[2].dead=true; chip("All"); eq(tile("Geneva"),nil,"dead ones disappear"); Players[2].dead=nil
local rel=ExposedMembers.CheatStudio.GetRelation; ExposedMembers.CheatStudio.GetRelation=nil; chip("All"); eq(paint("Geneva"),0,"falls back to the interface"); ExposedMembers.CheatStudio.GetRelation=rel
LuaEvents.DiplomacyActionView_HideIngameUI.fire(); eq(Controls.Window._hidden,true,"makes room for leaders"); LuaEvents.DiplomacyActionView_ShowIngameUI.fire(); eq(Controls.Window._hidden,false,"and returns")
-- switches
if Controls.Window._hidden then Click(Controls.LaunchButton) end
local function ticked(t) return not tile(t).Owned._hidden end
tab("Empire"); chip("Automatic"); eq(tile("Gold"),nil,"own filter"); eq(ticked("Heal units"),false,"off at first"); pick("Heal units"); eq(info(),"Heals all units at the start of every turn.","note")
act("Turn on"); eq(status(),"On: Heal units.","on"); eq(ticked("Heal units"),true,"tick"); pick("Finish builds"); act("Turn on"); pick("Refill gold"); act("Turn on")
P.units={}; UnitManager.InitUnit(0,"UNIT_WARRIOR",1); P.gold=5; P.built=nil; E.gold=5; E.units={}; UnitManager.InitUnit(1,"UNIT_WARRIOR",5); GameEvents.PlayerTurnStarted.fire(1); eq(E.gold,5,"others untouched"); eq(E.units[1].dmg,40,"nor healed")
GameEvents.PlayerTurnStarted.fire(0); eq(P.units[1].dmg,0,"healed"); eq(P.gold,10000,"gold"); eq(P.built,true,"built"); P.gold=20000; GameEvents.PlayerTurnStarted.fire(0); eq(P.gold,20000,"never takes gold away")
act("Turn off"); eq(ticked("Refill gold"),false,"tick gone"); P.gold=5; GameEvents.PlayerTurnStarted.fire(0); eq(P.gold,5,"off")
Click(Controls.PlayerPullDown._entries[2].Button); eq(ticked("Heal units"),false,"each player has their own"); pick("Heal units"); act("Turn on"); eq(status(),"Egypt: On: Heal units.","names the other player"); act("Turn off"); Click(Controls.PlayerPullDown._entries[1].Button)
-- saving before big cheats
eq(ticked("Save first"),true,"on by default"); assert(#SAVES>0,"earlier big cheats saved"); eq(SAVES[1],"Cheat Studio Rome 1","save name"); eq(#SAVES,1,"one save per turn")
local realTurn,day=Game.GetCurrentGameTurn,60; Game.GetCurrentGameTurn=function() return day end
local function nextTurn() day=day+1 end; nextTurn()
local n=#SAVES; tab("Research"); chip("Techs"); P.techs={}; SLOWSAVE=true; act("Complete all techs"); eq(P.techs[9],nil,"waits for the save"); eq(status(),"Saving the game first...","says so"); Events.SaveComplete.fire(); eq(P.techs[9],true,"then goes ahead")
P.techs={}; Events.SaveComplete.fire(); eq(P.techs[9],nil,"only once"); nextTurn(); act("Complete all techs"); nextTurn(); Events.SaveComplete.fire(); eq(P.techs[9],nil,"not in a later turn"); SLOWSAVE=nil
for i=1,12 do nextTurn(); act("Complete all techs"); act("Complete all techs") end; local names,different={},0; for _,v in ipairs(SAVES) do if not names[v] then names[v]=true; different=different+1 end end; eq(different,5,"never more than five saves"); P.techs={}; nextTurn()
NOSAVE=true; act("Complete all techs"); eq(P.techs[9],nil,"no save, no cheat"); assert(status():find("Could not save",1,true),"says why"); n=#SAVES
tab("Empire"); pick("Save first"); act("Turn off"); eq(CONFIG.CheatStudio_SaveFirst,0,"remembered"); tab("Research"); act("Complete all techs"); eq(P.techs[9],true,"goes ahead without"); eq(#SAVES,n,"no save"); NOSAVE=nil; tab("Empire"); act("Turn on")
-- autoplay
pick("Autoplay"); act("Play 10 turns"); eq(#SAVES,n+1,"always saves first"); eq(AUTO.on,true,"runs"); eq(AUTO.turns,10,"turns"); eq(AUTO.back,0,"gives back"); eq(Controls.Window._hidden,true,"window away"); eq(Controls.PlacingBanner._hidden,false,"banner"); eq(Controls.PlacingDoneText._text,"Stop","stop button"); eq(Controls.PlacingLabel._text,"Autoplay, turns left: 10","countdown"); do local now=Game.GetCurrentGameTurn; Game.GetCurrentGameTurn=function() return now()+3 end; Events.TurnBegin.fire(); eq(Controls.PlacingLabel._text,"Autoplay, turns left: 7","counts down"); Game.GetCurrentGameTurn=now end
Click(Controls.LaunchButton); eq(Controls.Window._hidden,true,"no window while the AI plays"); Events.InputActionTriggered.fire("CheatStudio_Tech"); Click(Controls.PlacingDone); eq(AUTO.on,false,"stopped"); eq(Controls.Window._hidden,false,"window back"); eq(Controls.PlacingDoneText._text,"Done","button text back"); eq(Controls.PlacingBanner._hidden,true,"banner gone")
chip("1000"); act("Play 200 turns"); eq(AUTO.turns,200,"has a limit"); AutoplayManager.SetActive(false); LuaEvents.AutoPlayEnd.fire(); eq(Controls.Window._hidden,false,"ends by itself"); eq(status(),"Autoplay is over. It is your turn.","says so")
local am=AutoplayManager; AutoplayManager=nil; act("Play 200 turns"); eq(status(),"Autoplay is not available.","missing"); eq(Controls.Window._hidden,false,"stays open"); AutoplayManager=am
MODE="HOTSEAT"; HUMANS={0,1}; local find0=ContextPtr.LookUpControl; ContextPtr.LookUpControl=function() return nil end; AUTO.on=false; local saved=#SAVES; act("Play 200 turns"); eq(#SAVES,saved,"no save for nothing"); eq(status(),"Autoplay only works if you are the only human.","not over the heads of others"); eq(AUTO.on,false,"not started"); ContextPtr.LookUpControl=find0; HUMANS={0}; MODE=nil
-- favorites
tab("Units"); chip("All"); eq(heading("Favorites"),nil,"none yet"); pick("BOMBER"); act("Add to favorites"); eq(heading("Favorites").Group._y,0,"at the top"); eq(tile("BOMBER").Tile._y,36,"listed there"); eq(look("BOMBER"),2,"keeps its era look")
local function copies(t) local n=0; for _,b in ipairs(BUILT) do if b.name=="TileInstance" and b.inst.Name._text==t and not b.inst.Tile._hidden then n=n+1 end end return n end
eq(copies("BOMBER"),2,"and in its era"); Controls.Search._text="bomb"; Controls.Search._changed(Controls.Search); eq(copies("BOMBER"),1,"once while searching"); Click(Controls.SearchClear)
Click(Controls.CloseButton); Click(Controls.LaunchButton); eq(Controls.TileScroll._scroll,0,"opens at the top"); pick("BOMBER"); assert(info():find("Future",1,true),"era on slip"); act("Spawn at capital"); eq(status(),"Spawned 1 x BOMBER.","works like the original")
act("Remove from favorites"); eq(copies("BOMBER"),1,"gone"); eq(heading("Favorites"),nil,"heading gone"); find("SecondaryInstance",nil,"Add to favorites"); eq(Controls.PickName._text,"BOMBER","still picked")
-- disasters
LuaEvents.NaturalDisasterPopup_Shown.fire(); eq(Controls.Window._hidden,true,"makes room for a disaster"); LuaEvents.NaturalDisasterPopup_Closed.fire(); eq(Controls.Window._hidden,false,"back after it")
nextTurn(); n=#SAVES; tab("Map"); chip("Disasters"); eq(tile("Phase I"),nil,"no climate phases"); eq(copies("Eruption"),1,"one tile for eruptions"); eq(copies("Forest Fire"),1,"and for fires"); eq(tile("Tornado").Icon._tex,"ClimateEventStat_X","picture"); eq(tile("Meltdown").Icon._tex,"sheet","icon")
pick("Major Flood"); eq(info(),"Starts on: Floodplains.","where"); pick("Forest Fire"); eq(info(),"Starts on: Woods.","fire"); pick("Solar Flare"); eq(info(),"Starts anywhere.","anywhere"); pick("Meltdown"); eq(info(),"Starts on: Nuclear Power Plant.","reactor")
local function strike(t,x) pick(t); act("Use on map"); place(x); return STRUCK[#STRUCK] end
for _,p in ipairs(PLOTS) do p.feat=-1 end
eq(strike("Tornado",2).EventType,3,"tornado"); eq(STRUCK[1].Location,2,"place"); eq(#SAVES,n+1,"saved first"); eq(status(),"Set off: Tornado.","text"); eq(Controls.Window._hidden,false,"window back"); eq(Controls.PlacingBanner._hidden,true,"one at a time")
strike("Tornado",3); eq(#STRUCK,1,"not at sea"); eq(Controls.PlacingStatus._text,"Tornado cannot start on this tile.","says so"); eq(Controls.PlacingBanner._hidden,false,"try another tile"); place(5); eq(#STRUCK,2,"which works")
PLOTS[2].feat=2; local s=strike("Eruption",2); eq(s.EventType,2,"volcano"); eq(s.NamedVolcano,31,"which one"); PLOTS[5].feat=3; s=strike("Eruption",5); eq(s.EventType,1,"wonder"); eq(s.FeatureType,"FEATURE_EVEREST","which wonder")
PLOTS[2].feat=1; s=strike("Major Flood",2); eq(s.NamedRiver,22,"the river of the floodplain"); PLOTS[2].feat=0; eq(strike("Forest Fire",2).EventType,8,"the fire that fits"); eq(strike("Meltdown",1).Location,2,"a click on the city finds the reactor"); eq(strike("Solar Flare",3).EventType,9,"flare")
pick("Tornado"); act("Use on map"); UI.SetInterfaceMode(3); LuaEvents.NaturalDisasterPopup_Shown.fire(); eq(Controls.PlacingBanner._hidden,true,"scene first"); LuaEvents.NaturalDisasterPopup_Closed.fire(); eq(Controls.Window._hidden,false,"then the window"); UI.SetInterfaceMode(1)
for _,p in ipairs(PLOTS) do p.feat=-1 end
-- the tiles that will do are marked
for _,p in ipairs(PLOTS) do p.feat=-1 end; PLOTS[2].feat=1; PLOTS[6].feat=1
pick("Major Flood"); act("Use on map"); eq(MARKED,"2,6","floodplains"); eq(status(),"Click a highlighted tile. Right-click or Esc to cancel.","says so"); eq(CAMERA,2,"camera stays when one is in view"); place(5); eq(MARKED,"2,6","marks stay after a miss"); done(); eq(MARKED,nil,"gone when cancelled")
CAMERA=20; act("Use on map"); eq(CAMERA,6,"camera goes to the nearest"); place(6); eq(MARKED,nil,"gone when done"); HIDDEN=6; act("Use on map"); eq(MARKED,"2","nothing undiscovered is given away"); done(); PLOTS[2].feat=-1
n=#SAVES; act("Use on map"); eq(status(),"Major Flood: no suitable tile discovered yet.","none"); eq(Controls.Window._hidden,false,"stays open"); eq(#SAVES,n,"no save for nothing"); HIDDEN=nil
pick("Meltdown"); act("Use on map"); eq(MARKED,"1,2","city and reactor"); UI.SetInterfaceMode(3); eq(MARKED,nil,"gone for a scene"); UI.SetInterfaceMode(1); Click(Controls.LaunchButton)
pick("Solar Flare"); act("Use on map"); eq(MARKED,nil,"no marks when any tile will do"); eq(status(),"Click a tile. Right-click or Esc to cancel.","plain text"); done()
local gdt=ExposedMembers.CheatStudio.GetDisasterTiles; ExposedMembers.CheatStudio.GetDisasterTiles=nil; pick("Tornado"); act("Use on map"); eq(Controls.PlacingBanner._hidden,false,"works without marks"); done(); ExposedMembers.CheatStudio.GetDisasterTiles=gdt
for _,p in ipairs(PLOTS) do p.feat=-1 end
-- tribal villages
PLOTS[2].imp=-1; chip("Improvements"); pick("Tribal Village"); eq(info():find("Belongs",1,true),nil,"no owner on the slip"); act("Use on map"); place(2); eq(PLOTS[2].imp,3,"village"); eq(PLOTS[2].impOwner,-1,"belongs to nobody"); done(); PLOTS[2].imp=-1
pick("Farm"); act("Use on map"); place(2); eq(PLOTS[2].impOwner,0,"a farm has an owner"); done(); PLOTS[2].imp=-1
-- unlimited moves
P.units={}; UnitManager.InitUnit(0,"UNIT_WARRIOR",1); local u=P.units[1]; local function use(unit,left) unit.moves=left; Events.UnitMovementPointsChanged.fire(unit.owner,unit.id); SETTLE() end
use(u,0); eq(u.moves,0,"off at first"); tab("Empire"); chip("Automatic"); pick("Unlimited moves"); act("Turn on"); eq(u.moves,7,"starts at once"); eq(status(),"On: Unlimited moves.","on"); u.attacks=0; use(u,0); eq(u.moves,12,"moves back"); eq(u.attacks,1,"attack back"); eq(status(),"On: Unlimited moves.","without a word")
u.moves=0; Events.UnitMovementPointsCleared.fire(0,u.id); SETTLE(); eq(u.moves,12,"also when cleared"); GIVES=1; CLAMP=true; use(u,0); eq(u.moves,1,"less than the maximum does not go round in circles"); local r=RESTORES; Events.UnitMovementPointsChanged.fire(0,u.id); SETTLE(); eq(RESTORES,r,"nor when the event comes late"); use(u,0.5); eq(u.moves,1,"and still works"); GIVES=nil; CLAMP=nil
UnitManager.InitUnit(1,"UNIT_WARRIOR",5); local foe=E.units[#E.units]; use(foe,0); eq(foe.moves,0,"not for others"); Events.UnitMovementPointsChanged.fire(0,9999)
for i=1,300 do use(u,0) end; eq(u.moves,0,"has a limit"); local gt=Game.GetCurrentGameTurn; Game.GetCurrentGameTurn=function() return 61 end; use(u,0); eq(u.moves,12,"new turn, new start"); Game.GetCurrentGameTurn=gt
GameEvents.PlayerTurnStarted.fire(0); Click(Controls.PlayerPullDown._entries[2].Button); act("Turn on"); eq(status(),"This only works for your own civilization.","never for the AI"); Click(Controls.PlayerPullDown._entries[1].Button)
pick("Autoplay"); act("Play 10 turns"); use(u,0); eq(u.moves,0,"nor while the AI plays"); Click(Controls.PlacingDone); pick("Unlimited moves");
-- the unit stays selected
do
local turnWas=Game.GetCurrentGameTurn; Game.GetCurrentGameTurn=function() return 62 end
UnitManager.InitUnit(0,"UNIT_WARRIOR",2); local v=Players[0].units[#Players[0].units]
local function drop(unit) SEL=nil; Events.UnitSelectionChanged.fire(0,unit:GetID(),0,0,0,false,true) end
local function choose(unit) SEL=unit; Events.UnitSelectionChanged.fire(0,unit:GetID(),0,0,0,true,true) end
local function wait() if UPDATE then UPDATE(0.2) end; if UPDATE then UPDATE(0.5) end end
local function click() INPUT({GetMessageType=function() return 6 end}) end
local function out(unit) NOW=NOW+20; SEL=unit; use(unit,0) end
v.moves=2; choose(v); SETTLE(); eq(v.moves,12,"spare moves as soon as it is selected"); u.moves=2; Events.UnitMovementPointsChanged.fire(0,u.id); SETTLE(); eq(u.moves,2,"not for all the others")
r=RESTORES; for i=1,100 do NOW=NOW+3; SEL=u; u.moves=0; for k=1,4 do Events.UnitMovementPointsChanged.fire(0,u.id) end; SETTLE(); SETTLE(); SETTLE(); assert(u.moves==12,"attack "..i) end; eq(RESTORES-r,100,"100 attacks, one request each")
NOW=NOW+20; SEL=u; use(u,9); eq(u.moves,12,"topped up after a move"); drop(u); wait(); eq(SEL,nil,"the player may let go of it")
out(u); drop(u); eq(SEL,u,"selected again at once"); drop(u); eq(SEL,u,"and when dropped twice"); for i=1,5 do drop(u) end; eq(SEL,nil,"but not for ever")
out(u); wait(); NOW=NOW+3; drop(u); eq(SEL,u,"also after a fight"); NOW=NOW+40; drop(u); eq(SEL,nil,"later it is the player's doing")
NOW=NOW+20; SEL=u; drop(u); use(u,0); wait(); eq(SEL,u,"also when dropped before the moves are known")
NOW=NOW+20; SEL=nil; use(u,0); wait(); eq(SEL,nil,"a unit travelling on its own is not picked up")
out(u); NOW=NOW+1; click(); drop(u); wait(); eq(SEL,nil,"not when the player clicked")
out(u); NOW=NOW+1; click(); SEL=v; Events.UnitSelectionChanged.fire(0,u.id,0,0,0,false,true); wait(); eq(SEL,v,"not when the player picked another")
out(u); drop(u); SEL=v; Events.CycleUnitSelectionRequest.fire(); eq(SEL,u,"back when the game goes on to the next")
out(u); drop(u); NOW=NOW+10; SEL=v; Events.CycleUnitSelectionRequest.fire(); eq(SEL,v,"not much later")
out(u); u.asleep=true; drop(u); wait(); eq(SEL,nil,"a sleeping unit is left alone"); u.asleep=nil
out(u); Events.LocalPlayerTurnEnd.fire(); drop(u); wait(); eq(SEL,nil,"not after the turn")
-- a way longer than its moves
function u:GetAttacksRemaining() return self.noattack and 0 or 1 end
local function settle() for i=1,20 do SETTLE() end end
LEG=6; u.x=1; u.queued=7; out(u); settle(); eq(u.x,7,"gets there"); eq(ORDERS,3,"in three legs"); eq(SEL,u,"still selected"); NOW=NOW+15; drop(u); eq(SEL,u,"also when the walk takes long to show")
-- as logged in the real game: dropped after each leg, the legs take longer to show than to work out
Events.LocalPlayerTurnEnd.fire(); u.x=1; u.queued=7; out(u); drop(u); eq(SEL,u,"first leg"); settle(); for i=1,3 do NOW=NOW+12; drop(u); eq(SEL,u,"leg "..i) end
NOW=NOW+12; SEL=v; Events.UnitSelectionChanged.fire(0,u.id,0,0,0,false,true); eq(SEL,u,"also when the game went on to the next unit"); NOW=NOW+5; click(); SEL=v; Events.UnitSelectionChanged.fire(0,u.id,0,0,0,false,true); eq(SEL,v,"but the player may pick another on the way")
Events.LocalPlayerTurnEnd.fire()
ORDERS=0; u.x=1; u.queued=7; u.noattack=true; out(u); settle(); eq(ORDERS,0,"no new order after a fight"); u.noattack=nil
u.stuck=true; out(u); settle(); eq(ORDERS,1,"one try when the way is blocked"); u.stuck=nil; ORDERS=0; Events.LocalPlayerTurnEnd.fire()
LEG=5; u.x=1; u.queued=7; NOW=NOW+20; SEL=u; use(u,2); settle(); eq(u.x,7,"also with too few moves for the next tile"); ORDERS=0; u.x=1
LEG=100; u.queued=5; out(u); settle(); eq(ORDERS,1,"does not try again without getting anywhere"); u.queued=nil; ORDERS=0; out(u); settle(); eq(ORDERS,0,"nothing without a destination")
out(u); eq(u.moves,12,"spare moves"); act("Turn off"); eq(u.moves,2,"gone when switched off"); out(u); eq(u.moves,0,"off again"); drop(u); wait(); eq(SEL,nil,"dropped as usual")
Game.GetCurrentGameTurn=turnWas
end
Game.GetCurrentGameTurn=realTurn
-- every kind of unit goes, also those the game's own list leaves out
do
local full=Units.GetUnitsInPlot; Units.GetUnitsInPlot=function() return {} end; local n=#P.units; table.insert(P.units,1,P.units[1]); P.units[1]={id=9001,owner=0,x=5,GetX=function() return 5 end,GetY=function() return 0 end,GetID=function() return 9001 end}
tab("Map"); chip("Erase"); pick("Remove units"); act("Use on map"); place(5); assert(status():find("Units removed",1,true),status()); done(); Units.GetUnitsInPlot=full
end
-- religion
do
P.religion=-1; P.pop=10; P.props={}
local function people(r) return P.city:GetReligion():GetNumFollowers(r) end
tab("Religion"); eq(tile("Buddhism"),nil,"none founded yet"); chip("Not founded"); eq(tile("Custom 1"),nil,"nameless ones are left out"); eq(tile("Pantheon"),nil,"a pantheon is no religion")
REFUSE=true; pick("Buddhism"); act("Found Religion"); assert(status():find("did not accept",1,true),status()); REFUSE=nil
act("Found Religion"); eq(P.religion,1,"founded"); eq(status(),"Rome has founded a religion: Buddhism.","says so"); eq(people(1),10,"the holy city follows")
pick("Islam"); act("Found Religion"); eq(status(),"That player already has a religion: Buddhism.","only one")
FOUNDED[2]=1; FOUNDED[4]=1; chip("Religions"); assert(tile("Buddhism") and tile("Islam")); assert(tile("Pastafarianism"),"the name given to it"); eq(tile("Buddhism").Owned._hidden,false,"main religion ticked"); eq(tile("Islam").Owned._hidden,true,"others not")
P.none=500; P.press={[1]=300,[2]=200}; pick("Islam"); eq(info(),"Rome: 2 of 10[NEWLINE]All cities: 2","counts")
chip("+1"); chip("+5"); act("Set followers to 8"); eq(people(2),8,"exactly"); eq(people(1),2,"the others make room"); eq(status(),"Rome, Islam: 8 followers.","text")
chip("-5"); act("Set followers to 3"); eq(people(2),3,"fewer"); eq(people(1),2,"others stay"); chip("+5"); chip("+5"); act("Set followers to 10"); eq(people(2),10,"everyone"); eq(people(1),0,"nobody else")
chip("-5"); chip("-5"); act("Set followers to 0"); eq(people(2),0,"nobody"); P.none=1; P.press={[1]=99}; pick("Buddhism"); chip("-1"); act("Set followers to 9"); eq(people(1),9,"hardly any pressure without a religion")
for want=0,10 do P.none=700; P.press={[1]=350,[2]=123,[4]=77}; GameEvents.CheatStudio_Command.fire(0,{command="SetFollowers",owner=0,cityID=5,religion=2,count=want}); eq(people(2),want,"followers") end
P.none=500; P.press={[1]=300,[2]=200}; pick("Islam"); act("Remove from city"); eq(people(2),0,"removed"); eq(status(),"Cities changed: 1.","count"); act("Remove from all cities"); eq(status(),"There was nothing to change.","twice")
act("Convert city"); eq(people(2),10,"converted"); act("Remove from all cities"); eq(people(2),0,"also when it was the only one"); act("Convert all cities"); eq(people(2),10,"all converted")
P.none=0; P.press={[1]=300,[2]=200,[4]=500}; pick("Buddhism"); act("Keep only this in city"); eq(people(1),10,"only this"); P.press={[2]=200,[4]=500}; act("Keep only this everywhere"); eq(people(2)+people(4),0,"clean, even without followers of its own")
chip("Beliefs"); assert(heading("Pantheon").Group._y<heading("Founder").Group._y,"in the order of choosing"); pick("River Goddess"); eq(info(),"Housing.","what it does"); act("Add belief"); eq(P.pantheon,1,"pantheon"); eq(tile("River Goddess").Owned._hidden,false,"taken")
act("Add belief"); eq(status(),"This belief is already taken: River Goddess.","twice"); pick("Fire God"); act("Add belief"); eq(status(),"That player already has a pantheon.","one pantheon")
pick("Tithe"); act("Add belief"); eq(P.beliefs[1],0,"belief"); eq(status(),"Rome has a new belief: Tithe.","text")
Click(Controls.PlayerPullDown._entries[2].Button); Players[1].religion=-1; act("Add belief"); Click(Controls.PlayerPullDown._entries[1].Button)
tab("Empire"); P.none=500; P.press={[1]=300,[2]=200}; pick("One religion"); act("Turn on"); eq(people(2),0,"cleaned at once"); P.press={[1]=300,[2]=900}; GameEvents.PlayerTurnStarted.fire(0); eq(people(2),0,"and every turn"); act("Turn off"); P.press={[2]=900}; GameEvents.PlayerTurnStarted.fire(0); assert(people(2)>0,"not when off")
end
-- religious units come with the religion of choice
tab("Units"); chip("All"); pick("MISSIONARY"); P.units={}; local function faith() for i,b in ipairs(BUILT) do if b.name=="OptionInstance" and b.inst.Title._text=="Religion" then return BUILT[i+1].inst end end end
eq(faith().Text._text,"Buddhism","own religion first"); act("Spawn at capital"); eq(P.units[1].rel,1,"gets it"); Click(faith().Button); eq(faith().Text._text,"Islam","next"); act("Spawn at capital"); eq(P.units[2].rel,2,"gets the chosen one"); Click(faith().Button); eq(faith().Text._text,"Pastafarianism","custom name"); Click(faith().Button); eq(faith().Text._text,"Buddhism","round again")
local f=FOUNDED; FOUNDED={}; P.religion=-1; pick("WARRIOR"); pick("MISSIONARY"); eq(faith().Text._text,"Not founded","none"); act("Spawn at capital"); eq(#P.units,2,"no blank ones"); FOUNDED=f; P.religion=1; P.units={}
-- a leader who talks just as autoplay ends
do
local function tick(s) for i=1,s*2 do if UPDATE then UPDATE(0.5) end end end
local hide=LuaEvents.DiplomacyActionView_HideIngameUI
tab("Empire"); pick("Autoplay"); act("Play 10 turns"); TALKS={[1]=70}; hide.fire(); LOCAL=-1; LuaEvents.AutoPlayEnd.fire(); eq(TALKS[1],nil,"talk closed"); eq(Controls.Window._hidden,true,"waits for the player"); LOCAL=0; tick(1); eq(Controls.Window._hidden,false,"then opens")
TALKS={[1]=71}; hide.fire(); eq(Controls.Window._hidden,true,"a talk right after"); tick(1); eq(TALKS[1],nil,"closed too"); eq(Controls.Window._hidden,false,"window back"); tick(5); TALKS={[1]=72}; hide.fire(); tick(5); eq(TALKS[1],72,"later talks are left alone"); LuaEvents.DiplomacyActionView_ShowIngameUI.fire(); TALKS={}
-- the game loses the talk without bringing the interface back
local shown,look=0,ContextPtr.LookUpControl; LuaEvents.DiplomacyActionView_ShowIngameUI.Add(function() shown=shown+1 end); ContextPtr.LookUpControl=function(c,path) if path=="/InGame/DiplomacyActionView" then return {IsHidden=function() return true end} end return look(c,path) end
STUCK=true; pick("Autoplay"); act("Play 10 turns"); AutoplayManager.SetActive(false); LuaEvents.AutoPlayEnd.fire(); TALKS={[1]=73}; hide.fire(); tick(9); eq(shown,1,"interface brought back once"); eq(Controls.Window._hidden,false,"window too"); STUCK=nil; ContextPtr.LookUpControl=look
end
-- an enemy's zone of control holds a unit apart from its moves
do
local function send(c,u) GameEvents.CheatStudio_Command.fire(0,{command=c,owner=0,unitID=u.id,target=0}) end
P.units={}; UnitManager.InitUnit(0,"UNIT_WARRIOR",1); local u=P.units[1] function u:GetAttacksRemaining() return u.attacks or 1 end
for _,c in ipairs({"RestoreMoves","RestoreAllMoves","KeepMoves"}) do u.zoc=true; u.moves=0; u.attacks=0; send(c,u); eq(u.zoc,false,c.." frees it"); eq(u.attacks,1,c.." attacks"); assert(u.moves>=2,c) end
local r=RESTORES; send("KeepMoves",u); eq(RESTORES,r,"nothing to restore")
-- a used unit ignores attack orders unless it has more than its normal 2 moves
u.moves=0; send("RestoreMoves",u); eq(u.moves,7,"normal moves and 5 more"); u.moves=0; send("RestoreAllMoves",u); eq(u.moves,7,"for all units too"); u.moves=2; send("RestoreAllMoves",u); eq(u.moves,2,"fresh units keep theirs")
end
-- the calendar of the mod "Prehistoric Era" while and after the AI plays
do local label={t="4000 BC",GetText=function(s) return s.t end,SetText=function(s,v) s.t=v end}; local look,inc=ContextPtr.LookUpControl,include
ContextPtr.LookUpControl=function(c,path) if path=="/InGame/TopPanel/CurrentDate" then return label end return look(c,path) end
Events.TurnBegin.fire(); eq(label.t,"4000 BC","without that mod nothing changes")
local mods={["a5c8e3d1-9b42-4f7e-8a16-2c5d9e0f3b7a"]=true,["fb013591-1ab0-4527-8224-0c36e2ea35d2"]=true}; Modding={IsModActive=function(id) return mods[id]==true end}
include=function(f) if f=="PrehistoricCalendarSupport" then PRCalendar={IsPrehistoricStart=function() return true end,GetExitTurn=function(p) return p==0 and 41 or nil end,MakeYearStr=function(t,p) return p==0 and "3300 BC" or "wrong" end} end end
local has=GameCapabilities; GameCapabilities={HasCapability=function() return false end}
Events.TurnBegin.fire(); eq(label.t,"4000 BC","Kalendae writes its own dates"); mods["fb013591-1ab0-4527-8224-0c36e2ea35d2"]=nil
tab("Empire"); pick("Autoplay"); act("Play 10 turns"); eq(LOCAL,-1,"nobody plays"); Events.TurnBegin.fire(); eq(label.t,"3300 BC","right while the AI plays")
label.t="wrong"; AutoplayManager.SetActive(false); LuaEvents.AutoPlayEnd.fire(); eq(label.t,"3300 BC","right when it ends")
label.t="wrong"; Events.TurnBegin.fire(); eq(label.t,"3300 BC","and in later turns"); for i=1,50 do if UPDATE then UPDATE(0.1) end end
ContextPtr.LookUpControl,include,GameCapabilities,Modding=look,inc,has,nil
end
-- loyalty and what spies do
do
local E=Players[1]
local function player(i) Click(Controls.PlayerPullDown._entries[i].Button) end
local function info() return Controls.PickInfo._text end
player(1); tab("City"); chip("Manage"); pick("Loyalty"); if info():find("Rome",1,true)==nil then chip("Rome") end
P.loyalty=60; pick("Loyalty"); eq(info(),"Rome: loyalty 60 of 100[NEWLINE]At 0 the city leaves its empire.","loyalty shown")
act("Loyalty +25"); eq(P.loyalty,85,"up"); eq(status(),"Rome: loyalty +25.","says so"); act("Loyalty -50"); eq(P.loyalty,35,"down"); act("Full loyalty"); eq(P.loyalty,100,"full")
P.loyalty=5; act("Full loyalty, all cities"); eq(P.loyalty,100,"all"); eq(status(),"Loyalty restored in all cities.","text")
tab("Empire"); pick("Full loyalty"); P.loyalty=5; act("Turn on"); eq(P.loyalty,100,"at once"); P.loyalty=5; GameEvents.PlayerTurnStarted.fire(0); eq(P.loyalty,100,"every turn"); act("Turn off"); P.loyalty=5; GameEvents.PlayerTurnStarted.fire(0); eq(P.loyalty,5,"off")
tab("City"); chip("Manage"); eq(tile("Loyalty").Icon._hidden,false,"loyalty icon"); chip("Spy"); for _,n in ipairs({"SIPHON_FUNDS","STEAL_TECH_BOOST","SABOTAGE_PRODUCTION","RECRUIT_PARTISANS","FOMENT_UNREST"}) do eq(tile(n).Icon._hidden,false,n.." icon") end eq(tile("DISRUPT_ROCKETRY"),nil,"no spaceports"); eq(tile("BREACH_DAM"),nil,"no dams")
pick("SIPHON_FUNDS"); eq(find("PrimaryInstance",nil,"Do it now").Button._disabled,true,"not from oneself"); chip("Pick a city of another player."); eq(find("PrimaryInstance",nil,"Do it now").Button._disabled,false,"the button offers foreign cities")
local function mouse(m,x) MOUSE={x or 0,0}; INPUT({GetMessageType=function() return m end}) end
local function shown() return Controls.PlayerPullDown:GetButton()._text end
local theirs=E:GetCities():GetCapitalCity(); local them=shown(); player(1); eq(shown()~=them,true,"back to me")
CLICKCITY=theirs; OVERWORLD=false; mouse(8); mouse(6); eq(shown()~=them,true,"not through a window"); OVERWORLD=true; mouse(8); mouse(6,50); eq(shown()~=them,true,"dragging the map picks nothing")
mouse(8); mouse(6); eq(shown(),them,"a click takes the city and its owner"); eq(find("PrimaryInstance",nil,"Do it now").Button._disabled,false,"ready")
player(1); LuaEvents.CityBannerManager_TalkToLeader(1); eq(find("PrimaryInstance",nil,"Do it now").Button._disabled,false,"its name works too")
CLICKCITY=P:GetCities():GetCapitalCity(); mouse(8); mouse(6); eq(find("PrimaryInstance",nil,"Do it now").Button._disabled,false,"own cities are left to the game"); CLICKCITY=nil
player(2); P.gold=0; E.gold=700; pick("SIPHON_FUNDS"); act("Do it now"); eq(E.gold,0,"all there is"); eq(P.gold,700,"to me"); act("Do it now"); eq(P.gold,700,"no debts"); assert(status():find("has no gold",1,true),"reason")
E.gold=700; chip("100"); act("Do it now"); eq(E.gold,600,"chosen amount")
P.techs={[8]=true}; P.boosts={}; E.techs={[7]=true,[8]=true,[9]=true}; pick("STEAL_TECH_BOOST"); act("Do it now"); eq(P.boosts[9],true,"boost"); eq(P.boosts[8],nil,"not for known techs"); eq(P.boosts[7],nil,"nor for those without one"); eq(status(),"Tech boosts gained: 1.","text"); act("Do it now"); assert(status():find("no tech",1,true),"none left")
local d2=PLOTS[2].dist; PLOTS[2].dist=-1; E.blds={[2]=true,[8]=true}; pick("SABOTAGE_PRODUCTION"); act("Do it now"); eq(status(),"The city does not have this: Industrial Zone.","none there"); PLOTS[2].dist=7; UNDONE=2; act("Do it now"); eq(E.pillD[2],nil,"not while it is being built"); UNDONE=nil; act("Do it now"); eq(E.pillD[2],true,"unique district"); eq(E.pillB[8],true,"its building"); eq(E.pillB[2],nil,"no other"); eq(status(),"Rome: Hansa pillaged.","text")
act("Do it now"); eq(status(),"This is already pillaged: Hansa.","twice"); PLOTS[3].dist=7; E.pillD[3]=true; act("Repair"); eq(E.pillD[2],false,"repaired"); eq(E.pillD[3],false,"the second of its kind too"); eq(E.pillB[8],false,"building too"); PLOTS[2].dist=d2; PLOTS[3].dist=-1
E.units={}; P.units={}; Players[63].units={}; pick("RECRUIT_PARTISANS"); act("Do it now"); local b=Players[63].units; assert(#b>0 and #b<=3,"partisans "..#b); for _,u in ipairs(b) do eq(u:GetName(),"UNIT_WARRIOR","unit"); assert(u.x~=1 and u.x~=3 and u.x~=4,"on free land") end
E.loyalty=60; pick("FOMENT_UNREST"); act("Do it now"); eq(E.loyalty,25,"unrest"); eq(P.loyalty,5,"only theirs"); act("Do it now"); eq(E.loyalty,0,"down to nothing"); eq(find("PrimaryInstance",nil,"Do it now").Button._disabled,true,"the window lets go of the city"); player(1)
end
-- version 8: governments, promotions, teleport, charges, names, giving cities, Great People by name, heroes, weapons, friends
do local E=Players[1]; local function player(i) Click(Controls.PlayerPullDown._entries[i].Button) end; local function info() return Controls.PickInfo._text end; if Controls.Window._hidden then Click(Controls.LaunchButton) end; player(1); SEL=nil; P.civics={}; P.techs={}; P.boosts={}
tab("Research"); chip("Governments"); pick("Democracy"); act("Switch to it"); eq(P.current,1,"switched"); eq(P.gov8[1],true,"and unlocked"); eq(tile("Democracy").Owned._hidden,false,"marked"); eq(tile("Monarchy").Owned._hidden,true,"the other is not"); pick("Monarchy"); eq(info(),"Bonus.","what it does"); act("Unlock"); eq(P.gov8[0],true,"unlock only"); eq(P.current,1,"stays")
chip("Policies"); act("Unlock all"); eq(P.pol8[0],true,"policies, though a government was picked"); eq(P.gov8[0],true,"unlocked before"); P.pol8={}; pick("Agoge"); eq(info(),"Cheaper units.","policy text"); REFUSE=true; act("Unlock"); eq(status(),"The game did not accept this: Agoge.","refused"); REFUSE=nil; act("Unlock all"); eq(P.pol8[0],true,"all"); eq(P.pol8[1],nil,"but no dark age cards"); eq(status(),"Unlocked: 1.","text")
chip("Techs"); pick("Writing"); act("Trigger boost"); eq(P.boosts[8],true,"boost"); act("Trigger boost"); eq(status(),"Writing has no boost, or already got it.","once"); pick("Pottery"); act("Trigger boost"); eq(P.boosts[7],nil,"none for pottery"); P.techs={}; P.boosts={[8]=true}; act("Boost all"); eq(P.boosts[9],true,"the rest"); eq(POPUPS,false,"no popups meanwhile"); Events.NotificationAdded.fire(0,31); Events.NotificationAdded.fire(0,32); Events.NotificationAdded.fire(1,33); UPDATE(0.6); eq(NOTES[31],"boost","waits for more"); UPDATE(0.6); eq(NOTES[31],nil,"boost dismissed"); eq(NOTES[32],"other","others stay"); eq(POPUPS,true,"popups are back"); Events.NotificationAdded.fire(0,34); eq(NOTES[34],"boost","later ones are left alone"); eq(tile("Currency").Owned._hidden,false,"boosted is marked"); eq(tile("Currency").Owned._tex,"CheatStudio_Boosted.dds","with its own mark"); eq(tile("Pottery").Owned._hidden,true,"nothing here"); pick("Currency"); assert(info():find("Boosted, not complete yet",1,true),"and said"); P.techs={[9]=true}; chip("Civics"); chip("Techs"); eq(tile("Currency").Owned._tex,"CheatStudio_Owned.dds","complete wins"); P.techs={}; eq(P.boosts[7],nil,"only what has one"); eq(status(),"Boosted: 1.","counts new ones"); eq(P.techs[9],nil,"not completed"); P.boosts={}; P.techs={[9]=true}; act("Boost all"); eq(P.boosts[9],nil,"not what is complete"); eq(P.boosts[8],true,"but this"); P.techs={}; chip("Civics"); pick("Code of Laws"); act("Trigger boost"); eq(P.cboost[3],true,"civic boost")
-- the selected unit
P.units={}; E.units={}; UnitManager.InitUnit(0,"UNIT_WARRIOR",2); local u=P.units[1]; SEL=u; Events.UnitSelectionChanged.fire(); eq(Controls.QuickBar._h,148,"three rows"); eq(tile("Battlecry"),nil,"not on other tabs")
quick("QuickUnitActions","Promotions"); assert(tile("Battlecry"),"fits"); eq(tile("Ranger"),nil,"another class"); eq(tile("WARRIOR"),nil,"no units here"); pick("Battlecry"); eq(info(),"+7 against infantry.","says what it does"); act("Give promotion"); eq(u.promo,4,"promoted"); eq(tile("Battlecry").Owned._hidden,false,"marked"); act("Give promotion"); eq(status(),"The unit already has this: Battlecry.","twice")
chip("All"); eq(tile("Battlecry"),nil,"units only"); quick("QuickUnitActions","Rename unit"); eq(Controls.PickName._text,"Rename unit","picked"); act("Rename unit"); eq(status(),"Type a name","needs one"); for _,b in ipairs(BUILT) do if b.name=="OptionInstance" and not b.inst.NameBox._hidden then b.inst.NameEdit._text="Bob" end end; act("Rename unit"); eq(u.title,"Bob","named"); eq(RENAMED,nil,"no game events from here, they froze the game"); eq(SEL,u,"still selected"); UnitCommandTypes.PARAM_NAME=78; UnitManager.CanStartCommand=function(x,k,b) assert(x==u and k==77 and b==true); return true end; UnitManager.RequestCommand=function(x,k,t) assert(x==u and k==77); BYGAME=t[78] end; act("Rename unit"); eq(BYGAME,"Bob","the game's own command where it works"); eq(status(),"New name: Bob.","text"); UnitManager.CanStartCommand=function() return false end
SEL=nil; Events.UnitSelectionChanged.fire(); eq(tile("Rename unit"),nil,"nothing without a unit"); chip("All"); SEL=u; Events.UnitSelectionChanged.fire(); Click(Controls.CloseButton)
quick("QuickUnitActions","Teleport"); place(3); eq(u.x,2,"not into the sea"); place(5); eq(u.x,5,"moved"); eq(SEL,u,"selected again"); eq(Controls.Window._hidden,true,"window stays shut"); eq(Controls.PlacingBanner._hidden,true,"done"); UnitManager.InitUnit(1,"UNIT_WARRIOR",7); quick("QuickUnitActions","Teleport"); place(7); eq(u.x,5,"not onto others"); eq(Controls.PlacingStatus._text,"Move the units off that tile first.","why"); done(); eq(Controls.Window._hidden,true,"still shut")
SEL=u; Events.UnitSelectionChanged.fire(); quick("QuickUnitActions","Refill charges"); assert(Controls.DockStatus._text:find("no charges",1,true),"warriors have none"); P.units={}; UnitManager.InitUnit(0,"UNIT_BUILDER",5); local b=P.units[1]; SEL=b; Events.UnitSelectionChanged.fire(); quick("QuickUnitActions","Refill charges"); eq(#P.units,1,"one builder"); assert(P.units[1]~=b,"a new one"); eq(P.units[1].x,5,"same tile"); eq(SEL,P.units[1],"selected")
P.units={}; UnitManager.InitUnit(0,"UNIT_MISSIONARY",5); SEL=P.units[1]; Events.UnitSelectionChanged.fire(); quick("QuickUnitActions","Refill charges"); eq(SEL.spread,3,"full, not more"); SEL=nil; Events.UnitSelectionChanged.fire(); eq(Controls.QuickBar._hidden,true,"bar gone")
-- cities
Click(Controls.LaunchButton); player(1); tab("City"); chip("Manage"); pick("Amenities"); eq(info(),"Now: 4[NEWLINE]What you add stays for good.","amenities"); act("Amenities +3"); eq(P.modifier,"GREATPERSON_CITY_AMENITIES_LARGE","large"); act("Amenities +1"); eq(P.modifier,"GREATPERSON_CITY_AMENITIES_SMALL","small")
pick("Change owner"); P.capital=nil; act("Change owner"); eq(GIVEN,nil,"not the capital"); eq(status(),"A capital cannot change its owner.","says so"); player(1); P.capital={GetID=function() return 9 end,GetOwner=function() return 0 end}; act("Change owner"); eq(GIVEN,1,"given"); eq(status(),"Rome now belongs to Egypt.","text"); PLOTS[1].o.owner=nil; P.capital=nil; player(1)
LuaEvents.CityBannerManager_TalkToLeader(3); pick("Change owner"); GIVEN=nil; PLOTS[1].o.owner=3; act("Change owner"); eq(GIVEN,0,"a free city, its so-called capital, to me"); eq(status(),"Rome now belongs to Rome.","text"); PLOTS[1].o.owner=nil; LuaEvents.CityBannerManager_TalkToLeader(3); chip("Buildings"); pick("Library"); act("Raze city"); act("Really raze it?"); eq(Players[3].gone,"razed","razed"); Players[3].gone=nil; player(1); chip("Manage"); P.capital=nil
Players[63].units={}; player(1); pick("Found a city"); act("Place on map"); place(3); eq(PLOTS[3].o.city,nil,"not at sea"); place(2); eq(PLOTS[2].o.city,nil,"too close"); eq(Controls.PlacingStatus._text,"Another city is too close. Leave 3 tiles between them.","why"); place(6); eq(PLOTS[6].o.city,nil,"foreign"); local was=PLOTS[7].terr; PLOTS[7].terr=0; E.units={}; place(7); eq(PLOTS[7].o.city,true,"founded"); PLOTS[7].o.city=nil; PLOTS[7].terr=was; eq(Controls.Window._hidden,false,"back to the window")
-- empire
player(1); tab("Empire"); chip("All"); eq(tile("Albert Einstein"),nil,"names stay out of the way"); Controls.Search._text="einst"; Controls.Search._changed(Controls.Search); assert(tile("Albert Einstein"),"but can be found"); Click(Controls.SearchClear)
chip("By name"); eq(tile("Sun Tzu").Owned._hidden,false,"taken"); pick("Sun Tzu"); eq(info(),"Ancient[NEWLINE]Great General[NEWLINE]Egypt","by whom"); eq(find("PrimaryInstance",nil,"Recruit").Button._disabled,true,"no second one"); P.units={}; pick("Albert Einstein"); act("Recruit"); eq(#P.units,1,"recruited"); eq(status(),"Albert Einstein joins: Rome.","text"); eq(tile("Albert Einstein").Owned._hidden,false,"marked")
chip("Heroes"); pick("Maui"); act("Discover"); eq(HEROES[0],0,"discovered"); act("Discover"); eq(status(),"Already discovered: Maui.","twice"); chip("Treasury"); pick("Nuclear Device"); chip("50"); act("Add"); eq(P.wmd,50,"bombs"); chip("100"); act("Take away"); eq(P.wmd,0,"no less than none"); eq(status(),"Took away 50 Nuclear Device.","text"); pick("Light-years"); act("Add"); eq(P.light,1,"light-years"); eq(find("SecondaryInstance",nil,"Take away").Button._disabled,true,"no way back")
P.war={}; E.war={}; P.ally={}; E.ally={}; P.met={[1]=true}; E.met={[0]=true}; tab("Diplomacy"); chip("All"); pick("Egypt"); act("Declare Friendship"); eq(P.friends[1] and E.friends[0],true,"both"); assert(info():find("Declared Friend",1,true),"shown"); eq(find("SecondaryInstance",nil,"Declare Friendship").Button._disabled,true,"once")
do FOUNDED={[2]=0}; local F=Players[3]; F.nocap=true; F.press={}; F.none=500; tab("Religion"); chip("Religions"); player(4); pick("Islam"); assert(info():find("Rome",1,true),"a free city is shown: "..info()); act("Convert all cities"); assert(F.press[2]>0,"all free cities convert at once"); F.nocap=nil; player(1) end
do local C,F=Players[2],Players[3]; FOUNDED={[2]=0}; for _,q in ipairs({P,E,C,F}) do q.press={}; q.none=500 end; tab("Religion"); chip("Religions"); player(3); pick("Islam"); act("Convert all city-states"); assert((C.press[2] or 0)>0,"city-state converted"); for _,q in ipairs({P,E,F}) do eq(q.press[2],nil,"not a civilization or free city") end
tab("City"); chip("Manage"); pick("Change owner"); GIVEN=nil; PLOTS[1].o.owner=2; act("Change owner"); eq(GIVEN,0,"a city-state can be taken over"); PLOTS[1].o.owner=nil; player(3); act("Raze city"); act("Really raze it?"); eq(C.gone,"razed","and razed"); C.gone=nil; player(1)
tab("Units"); FOUNDER=2; C.dead=true; tab("City"); player(3); player(1); pick("Change owner"); GIVEN=nil; P.capital={GetID=function() return 9 end,GetOwner=function() return 0 end}; local cc,can,req,asked=CLICKCITY,CityManager.CanStartCommand,CityManager.RequestCommand,0; CLICKCITY=P.city; CityCommandTypes=CityCommandTypes or {}; local d=CityCommandTypes.DESTROY; CityCommandTypes.DESTROY="destroy"; CityDestroyDirectives={LIBERATE_FOUNDER=8}; UnitOperationTypes.PARAM_FLAGS=UnitOperationTypes.PARAM_FLAGS or "flags"
local allowed=false; CityManager.CanStartCommand=function(city,k,t) assert(city==P.city and k=="destroy" and t[UnitOperationTypes.PARAM_FLAGS]==8); return allowed end; CityManager.RequestCommand=function() asked=asked+1; C.dead=nil; PLOTS[1].o.owner=2 end; local wascity=PLOTS[1].o.city; PLOTS[1].o.city=true
act("Change owner"); eq(asked,0,"not allowed"); eq(GIVEN,0,"taken back from the dead"); eq(PLOTS[1].o.owner,0,"still mine"); eq(status(),"The game did not accept this: Rome.","says so")
P.capital=nil; PLOTS[1].o.owner=nil; player(3); player(1); pick("Change owner"); P.capital={GetID=function() return 9 end,GetOwner=function() return 0 end}; allowed=true; GIVEN=nil; act("Change owner"); eq(asked,1,"the game liberates it"); eq(GIVEN,nil,"no second transfer"); eq(C.dead,nil,"alive again"); eq(status(),"Rome now belongs to Geneva.","says so")
PLOTS[1].o.city=wascity; CLICKCITY,CityManager.CanStartCommand,CityManager.RequestCommand,CityCommandTypes.DESTROY=cc,can,req,d
PLOTS[1].o.owner=nil; P.capital=nil; FOUNDER=nil; player(3); pick("Change owner"); player(1); pick("Change owner"); GIVEN=nil; P.capital={GetID=function() return 9 end,GetOwner=function() return 0 end}; act("Change owner"); eq(GIVEN,1,"else a civilization first"); PLOTS[1].o.owner=nil; P.capital=nil; player(1); pick("Change owner"); Click(find("ChipInstance",nil,"Egypt").Button); GIVEN=nil; P.capital={GetID=function() return 9 end,GetOwner=function() return 0 end}; act("Change owner"); eq(GIVEN,2,"a city-state is next, no free city"); PLOTS[1].o.owner=nil; P.capital=nil; P.capital=nil; player(1) end
tab("Map"); chip("Erase"); FALLOUT[1]=true; pick("Clean up fallout"); act("Use on map"); place(1); eq(FALLOUT[1],nil,"even in a city"); place(1); assert(Controls.PlacingStatus._text:find("There is no",1,true),"clean"); done()
end
-- multiplayer: only a LAN game without other humans. The gameplay script counts them itself.
do local was={}; for i=0,1 do was[i]=Players[i].IsHuman; Players[i].IsHuman=function() for _,id in ipairs(HUMANS) do if id==i then return true end end return false end end
local sent,request=0,UI.RequestPlayerOperation; UI.RequestPlayerOperation=function(...) sent=sent+1; return request(...) end
local off="Cheats are off while another human is in the game."
local function try() sent=0; tab("Empire"); act("Heal all units"); return status() end
eq(CheatStudio_IsAllowed(),true,"single-player"); MODE="LAN"; eq(CheatStudio_IsAllowed(),true,"LAN against bots"); assert(try()~=off,"cheats in LAN"); eq(sent,1,"sent in LAN")
HUMANS={0,1}; eq(CheatStudio_IsAllowed(),false,"a second human"); eq(try(),off,"says so"); eq(sent,0,"nothing sent")
GameEvents.CheatStudio_Command.fire(0,{command="NoSuchThing"}); eq(ExposedMembers.CheatStudio.Message,off,"the gameplay script refuses too"); eq(ExposedMembers.CheatStudio.Ok,false,"as a failure")
HUMANS={0}; MODE="INTERNET"; eq(CheatStudio_IsAllowed(),false,"online")
MODE="HOTSEAT"; HUMANS={0,1}; eq(CheatStudio_IsAllowed(),true,"hotseat"); HUMANS={0}; MODE=nil; assert(try()~=off,"back to normal"); UI.RequestPlayerOperation=request; for i=0,1 do Players[i].IsHuman=was[i] end end
assert(not CRASHED,"a script asked for a government or policy by hash, which crashes the game")
for _,l in ipairs(LOG) do assert(not l:find("Error in"), l) end
CHECKED=pass
