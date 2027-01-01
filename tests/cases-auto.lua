local pass=0
local function eq(a,b,m) assert(a==b, "auto: "..m..": expected "..tostring(b)..", got "..tostring(a)); pass=pass+1 end
local P=Players[0]; local shared=ExposedMembers.CheatStudio
local function send(c,p) p.command=c; p.OnStart="CheatStudio_Command"; UI.RequestPlayerOperation(0,99,p) end
local function switch(k,on) send("SetSwitch",{target=0,key=k,on=on}) end
local function turn() m=0; TURN=(TURN or 60)+1; ASKED={}; Events.LocalPlayerTurnBegin.fire(); Events.GameCoreEventPublishComplete.fire() end
Game.GetCurrentGameTurn=function() return TURN or 60 end
LOCAL=0; AUTO.on=false; REFUSE=nil; P.gone=nil; P.units={}; P.techs={}; P.civics={}; P.boosts={}; P.env=0; P.met={}; P.war={}; shared.Did={[0]={}}
switch("Moves",0)
turn(); eq(#ASKED,0,"nothing without a switch"); switch("Research",1); eq(#ASKED,0,"nothing while the game loads"); switch("Research",0); Events.LoadScreenClose.fire(); eq(#ASKED,0,"ready")
-- research
switch("Research",1); eq(#ASKED,1,"a running tech stays"); eq(ASKED[1].what,350,"only the civic was missing")
NOWTECH=-1; turn(); eq(ASKED[1].what,301,"cheapest tech"); eq(#ASKED,2,"one tech, one civic"); Events.GameCoreEventPublishComplete.fire(); Events.EndTurnBlockingChanged.fire(); eq(#ASKED,2,"not asked twice")
P.techs={[7]=true}; NOWTECH=7; turn(); eq(ASKED[1].what,302,"a finished one does not count as running")
P.techs={[7]=true,[8]=true,[9]=true,[11]=true}; turn(); eq(ASKED[1].what,304,"repeatable last"); assert(shared.Did[0][1]); eq(shared.Did[0][2],TURN..": Pick research: Future Tech","remembered")
TURNACTIVE=false; turn(); eq(#ASKED,0,"not outside the own turn"); TURNACTIVE=true; AUTO.on=true; turn(); eq(#ASKED,0,"not while the AI plays"); AUTO.on=false
Modding={IsModActive=function(id) return id=="6f2f0c3e-51f4-4b0b-9a53-8d0c7e1ab942" end}; turn(); eq(#ASKED,0,"left to Auto Empire"); Modding={IsModActive=function() return false end}; switch("Research",0)
-- envoys
P.env=4; switch("Envoys",1); eq(P.env,4,"nobody met yet"); P.met[2]=true; turn(); eq(P.env,0,"all sent"); eq(Players[2].tokens[0],4,"to the one who takes them"); switch("Envoys",0)
-- upgrades: 50 gold, the price is 80 each, one unit abroad
local function unit(x,cost) UnitManager.InitUnit(0,"UNIT_WARRIOR",x); local u=P.units[#P.units]; u.GetUpgradeCost=function() return cost end; return u end
local a,b,c=unit(2,80),unit(5,80),unit(6,80); a.can,b.can,c.can=true,true,true; P.gold=50
UnitManager.CanStartCommand=function(u,k,visible,results) if k==72 then if u.list then return true,{list=u.list} end return false end
  assert(k==71); if visible then return u.can==true end return u.can and P.gold>=80,{unit=0} end
UnitManager.RequestCommand=function(u,k,t) if k==71 then P.gold=P.gold-80; u.up=true; u.can=false; u.moves=0; Events.UnitUpgraded.fire(0,u.id) else u.learned=t.promo; u.list=nil; u.moves=0; Events.UnitPromoted.fire(0,u.id) end end
switch("Upgrade",1); eq(a.up and b.up,true,"both upgraded"); eq(c.up,nil,"not abroad"); eq(P.gold,50,"for free"); Events.GameCoreEventPublishComplete.fire(); assert(a.moves>0,"moves back"); pass=pass+1
a.can=true; UnitManager.RequestCommand=function() error("no") end; Events.GameCoreEventPublishComplete.fire(); eq(P.gold,50,"once a turn"); switch("Upgrade",0); a.can=false
-- a price nobody can use is taken back
local can=UnitManager.CanStartCommand; UnitManager.CanStartCommand=function(u,k,visible) if k==71 then return visible and u==c end return false end; c.x=5; turn(); switch("Upgrade",1); eq(P.gold,50,"loan returned"); switch("Upgrade",0); UnitManager.CanStartCommand=can; c.can=false
-- promotions
GameInfo.UnitPromotions={[40]={Index=40,UnitPromotionType="A",Name="Alpha",Level=1},[41]={Index=41,UnitPromotionType="B",Name="Beta",Level=2}}; a.list={40,41}
UnitManager.RequestCommand=function(u,k,t) eq(k,72,"promote"); u.learned=t.promo; u.list=nil; u.moves=0; Events.UnitPromoted.fire(0,u.id) end
turn(); switch("Promote",1); eq(a.learned,41,"the most advanced one"); Events.GameCoreEventPublishComplete.fire(); assert(a.moves>0); switch("Promote",0)
-- exploring units are left alone
do local act=UnitManager.GetActivityType; local doing=6; UnitManager.GetActivityType=function(u) return u==a and doing or 1 end; a.list={40,41}; a.learned=nil; turn(); switch("Promote",1); eq(a.learned,nil,"busy with an order"); doing=1; a.IsReadyToMove=function() return false end; a.moves=2; turn(); eq(a.learned,nil,"awake, but not waiting for orders"); a.IsReadyToMove=nil; a.IsAutomated=function() return true end; turn(); eq(a.learned,nil,"automated"); a.IsAutomated=nil; turn(); eq(a.learned,41,"once it is free"); switch("Promote",0)
doing=6; a.can=true; a.up=nil; local cs=UnitManager.CanStartCommand; UnitManager.CanStartCommand=function(u,k,visible) return k==71 and u.can==true,{unit=0} end; local rc=UnitManager.RequestCommand; UnitManager.RequestCommand=function(u,k) if k==71 then u.up=true; u.can=false end end; turn(); switch("Upgrade",1); eq(a.up,nil,"no upgrade either"); switch("Upgrade",0); a.can=false; UnitManager.CanStartCommand,UnitManager.RequestCommand,UnitManager.GetActivityType=cs,rc,act end
-- production
local queue={GetCurrentProductionTypeHash=function() return NOWBUILDING or 0 end,GetSize=function() return CITYSIZE end,GetBuildingCost=function(_,i) return i==1 and 50 or 100 end,CanProduce=function(_,what,first) if type(what)=="table" then return WANTTRADER==true end return CANBUILD[what]==true end}
P.city.GetBuildQueue=function() return queue end; for i,r in ipairs({"BUILDING_LIBRARY","BUILDING_MONUMENT","BUILDING_ORACLE","BUILDING_GOV","BUILDING_POWER_PLANT"}) do GameInfo.Buildings[r].Hash=400+i end
GameInfo.MutuallyExclusiveBuildings=setmetatable({},{__call=function() local n=0; return function() n=n+1; if n==1 then return {Building="BUILDING_POWER_PLANT"} end end end}); P.GetTrade=function() return {GetOutgoingRouteCapacity=function() return 1 end} end
CANBUILD={[401]=true,[402]=true,[403]=true,[404]=true,[405]=true}; CITYSIZE=1; turn(); switch("Production",1); eq(#ASKED,0,"busy city left alone")
CITYSIZE=0; turn(); eq(ASKED[1].what,401,"most for its cost"); eq(#ASKED,1,"one order"); eq(shared.Did[0][1],TURN..": Rome: Library","remembered by city")
CANBUILD={[403]=true,[404]=true,[405]=true}; CITYSIZE=0; turn(); eq(#ASKED,0,"wonders and choices stay with the player"); switch("Production",0)
-- wonders: 2 is improved, 5 is best, 7 has a resource
queue.GetCurrentProductionTypeHash=function() return NOWBUILDING or 0 end; queue.GetTurnsLeft=function() return WTURNS end; GameInfo.Buildings[403]=GameInfo.Buildings.BUILDING_ORACLE
CityManager.GetOperationTargets=function(c,op,t) assert(t.b==403); return {plots={2,5,7}} end; for _,p in ipairs(PLOTS) do p.GetYield=function() return p.x==7 and 0 or 3 end; p.imp,p.res=-1,-1 end; PLOTS[2].imp=0; PLOTS[7].res=0
WTURNS=21; CANBUILD={[401]=true,[403]=true}; turn(); switch("Wonders",1); eq(#ASKED,0,"takes too long"); WTURNS=20; switch("Production",1); ASKED={}; CITYSIZE=0; turn(); eq(#ASKED,1,"one order for the city"); eq(ASKED[1].what,403,"the wonder"); eq(ASKED[1].x,5,"on the tile missed least")
NOWBUILDING=403; CITYSIZE=0; turn(); eq(ASKED[1].what,401,"one wonder at a time"); NOWBUILDING=nil; CityManager.GetOperationTargets=function() return {} end; switch("Production",0); CITYSIZE=0; turn(); eq(#ASKED,0,"no tile, no wonder"); switch("Wonders",0)
-- fewer windows
POPUPS=true; switch("Quiet",1); eq(POPUPS,false,"quiet"); POPUPS=true; turn(); eq(POPUPS,false,"again every turn"); switch("Quiet",0); eq(POPUPS,true,"back")
-- land
for _,p in ipairs(PLOTS) do p.imp,p.feat,p.res,p.wonder=-1,-1,-1,-1; p.dist=p.o.city and 0 or -1; p.terr=p.o.water and 2 or (p.o.imp and 3 or 0); p.IsHills=function() return p.hills==true end; p.IsImprovementPillaged=function() return p.pill==true end; if not p.o.owner or p.x~=6 then p.o.owner=0 end end
GameInfo.Improvements.IMPROVEMENT_MINE={Index=20,ImprovementType="IMPROVEMENT_MINE",Name="Mine",PrereqTech="TECH_POTTERY"}; GameInfo.Improvements[20]=GameInfo.Improvements.IMPROVEMENT_MINE
GameInfo.Improvement_ValidResources=function() local n=0; return function() n=n+1; if n==1 then return {ResourceType="RESOURCE_IRON",ImprovementType="IMPROVEMENT_MINE"} end end end
P.techs={}; send("SetSwitch",{target=0,key="Improve",on=1})
local start=function() GameEvents.PlayerTurnStarted.fire(0) end
start(); eq(PLOTS[2].imp,0,"farm"); eq(PLOTS[3].imp,-1,"not on water"); eq(PLOTS[4].imp,-1,"not on a mountain"); eq(PLOTS[1].imp,-1,"not in the city")
PLOTS[2].res=0; start(); eq(PLOTS[2].imp,0,"iron not known yet"); P.techs={[7]=true,[9]=true}; start(); eq(PLOTS[2].imp,20,"a mine replaces the farm once iron is known")
PLOTS[2].pill=true; start(); eq(PLOTS[2].pill,false,"repaired"); eq(shared.Did[0][1],TURN..": 1 tiles improved or repaired","remembered"); local n=#shared.Did[0]; start(); eq(#shared.Did[0],n,"nothing left to do")
-- PARTS OF VERSION 9
for _,k in ipairs({"Improve"}) do switch(k,0) end
do
local function T2(rows,key) local m={}; for _,r in ipairs(rows) do m[r[key]]=r; if r.Index then m[r.Index]=r end end; return setmetatable(m,{__call=function() local i=0; return function() i=i+1; return rows[i] end end}) end
local function iter(l) return function() local i=0; return function() i=i+1; if l[i] then return i,l[i] end end end end
local ops=PlayerOperations; for i,n in ipairs({"RECRUIT_GREAT_PERSON","FOUND_PANTHEON","FOUND_RELIGION","ADD_BELIEF","COMMEMORATE","APPOINT_GOVERNOR","PROMOTE_GOVERNOR","ASSIGN_GOVERNOR"}) do ops[n]=n; end
for _,n in ipairs({"GREAT_PERSON_INDIVIDUAL_TYPE","BELIEF_TYPE","RELIGION_TYPE","COMMEMORATION_TYPE","GOVERNOR_TYPE","GOVERNOR_PROMOTION_TYPE","CITY_DEST"}) do ops["PARAM_"..n]=n end
UnitOperationTypes=UnitOperationTypes or {}; for _,n in ipairs({"PARAM_X","PARAM_Y","PARAM_X0","PARAM_Y0","PARAM_X1","PARAM_Y1","PARAM_MODIFIERS","MOVE_TO","MAKE_TRADE_ROUTE","TELEPORT_TO_CITY","SPY_TRAVEL_NEW_CITY","SPY_COUNTERSPY"}) do UnitOperationTypes[n]=n end
UnitOperationMoveModifiers={NONE=0}; UnitOperationResults=UnitOperationResults or {}; UnitOperationResults.PLOTS="plots"; InterfaceModeTypes.MAKE_TRADE_ROUTE=77; DirectionTypes={NUM_DIRECTION_TYPES=2}
Map.GetAdjacentPlot=function(x,y,d) return PLOTS[x+(d==0 and 1 or -1)] end
GameInfo.UnitOperations=T2({{Index=1,Hash=501,OperationType="UNITOPERATION_SPREAD_RELIGION"},{Index=2,Hash=502,OperationType="UNITOPERATION_REMOVE_HERESY"},{Index=3,Hash=503,OperationType="UNITOPERATION_TOURISM_BOMB"},{Index=4,Hash=504,OperationType="UNITOPERATION_DESIGNATE_PARK"},{Index=5,Hash=505,OperationType="UNITOPERATION_FOUND_RELIGION"},
 {Index=6,Hash=506,OperationType="UNITOPERATION_SPY_COUNTERSPY",Description="Counterspy"},{Index=7,Hash=507,OperationType="UNITOPERATION_SPY_STEAL_TECH_BOOST",Description="Steal"},{Index=8,Hash=508,OperationType="UNITOPERATION_SPY_LISTENING_POST",Description="Listen"},{Index=9,Hash=509,OperationType="UNITOPERATION_SLEEP"}},"OperationType")
GameInfo.UnitCommands={UNITCOMMAND_ACTIVATE_GREAT_PERSON={Hash=600}}
GameInfo.DiplomaticStates={[2]={StateType="DIPLO_STATE_NEUTRAL"},[3]={StateType="DIPLO_STATE_ALLIED"}}
PromiseTypes={DONT_SPY_ON_ME=1,DONT_CONVERT_MY_CITIES=2}
local savedCS,savedRC,savedUnits=UnitManager.CanStartCommand,UnitManager.RequestCommand,P.units
local REACH={}; UnitManager.GetMoveToPathEx=function(u,i) local d=math.abs(u.x-i); if REACH[i]==false then return {plots={},turns={}} end return {plots={1,2},turns={1,d}} end
local DONE; local CAN={}
UnitManager.CanStartOperation=function(u,op,where,p,results) if type(CAN[op])=="function" then return CAN[op](u,where,p) end return CAN[op]==true end
UnitManager.RequestOperation=function(u,op,p) DONE[#DONE+1]={u=u,op=op,x=p and (p.PARAM_X0 or p.PARAM_X)}; if op=="MOVE_TO" then u.x=p.PARAM_X; Events.UnitMoveComplete.fire(0,u.id) end; Events.GameCoreEventPublishComplete.fire() end
UnitManager.CanStartCommand=function(u,k) if k==72 then return u.list~=nil,{list=u.list} end return k==600 and u.canuse==u.x end
UnitManager.RequestCommand=function(u,k,t) DONE[#DONE+1]={u=u,op=k,x=u.x}; if k==72 then u.list=nil; u.learned=t.promo; Events.UnitPromoted.fire(0,u.id) end end
local function make(row,x) UnitManager.InitUnit(0,"UNIT_WARRIOR",x); local u=P.units[#P.units]; GameInfo.Units[900+u.id]=setmetatable(row,{__index={Combat=0,RangedCombat=0,Bombard=0}}); u.GetUnitType=function() return 900+u.id end; u.GetMovesRemaining=function() return u.moves end; u.GetGreatPerson=function() return u.person end; u.GetReligionType=function() return u.rel end; u.GetSpyOperation=function() return u.spy or -1 end; return u end
local function clear() for i=#P.units,1,-1 do P.units[i]=nil end; DONE={}; CAN={} end
local function go(k) DONE={}; turn(); switch(k,1); return DONE end
P.gone=nil
-- trade: two targets, the richer one wins; elsewhere only when clearly better
clear(); local tr=make({MakeTradeRoute=true},1); local other=Players[1].city; Cities=Cities or {}; local inplot=Cities.GetCityInPlot
local home2={GetID=function() return 6 end,GetOwner=function() return 0 end,GetX=function() return 7 end,GetY=function() return 0 end,GetName=function() return "Ostia" end}
Cities.GetCityInPlot=function(x) return x==1 and P.city or x==7 and home2 or x==6 and other or nil end; local cities=P.GetCities
P.GetCities=function(s) local c=cities(s); c.Members=iter({P.city,home2}); return c end; PlayerManager.GetAlive=function() return {P,Players[1]} end
local WORTHS={["5>1"]=6,["5>0"]=2,["6>1"]=7,["6>0"]=1}
local function y(a,b,c) return {WORTHS[b..">"..c] or 0} end; local none=function() return {0} end
Game.GetTradeManager=function() return {CanStartRoute=function(_,o,oc,d,dc) return not (o==d and oc==dc) end,CalculateOriginYieldsFromPotentialRoute=function(_,a,b,c) return y(a,b,c) end,CalculateOriginYieldsFromPath=none,CalculateOriginYieldsFromModifiers=none,CalculateDestinationYieldsFromPotentialRoute=none,CalculateDestinationYieldsFromPath=none,CalculateDestinationYieldsFromModifiers=none} end
other.GetX=function() return 6 end; CAN.MAKE_TRADE_ROUTE=true; CAN.TELEPORT_TO_CITY=true
go("Trade"); eq(#DONE,1,"one route"); eq(DONE[1].op,"MAKE_TRADE_ROUTE","from here"); eq(DONE[1].x,6,"to the richer city"); eq(shared.Did[0][1],TURN..": Trade routes: Rome, Rome","route remembered"); Events.GameCoreEventPublishComplete.fire(); eq(#DONE,1,"once")
WORTHS["6>1"]=30; DONE={}; turn(); eq(DONE[1].op,"TELEPORT_TO_CITY","moves for much more"); eq(DONE[1].x,7,"to Ostia"); DONE={}; turn(); eq(DONE[1].op,"MAKE_TRADE_ROUTE","then stays a while"); switch("Trade",0); P.GetCities=cities
-- policy cards
clear(); local SLOTS={{1,-1},{4,-1}}; local ASK,DONECARD; GameInfo.GovernmentSlots={[1]={GovernmentSlotType="SLOT_ECONOMIC"},[4]={GovernmentSlotType="SLOT_WILDCARD"}}; GameInfo.Policies_XP1=T2({{PolicyType="POLICY_ISOLATIONISM",RequiresDarkAge=true}},"PolicyType")
local cards={}; for i,c in ipairs({{"URBAN_PLANNING","ECONOMIC"},{"ILKUM","ECONOMIC"},{"DISCIPLINE","MILITARY"},{"ISOLATIONISM","WILDCARD"},{"NEW_DEAL","ECONOMIC"}}) do cards[i]={Index=i,Hash=700+i,PolicyType="POLICY_"..c[1],Name=c[1],GovernmentSlotType="SLOT_"..c[2]} end
local pol=GameInfo.Policies; GameInfo.Policies=T2(cards,"PolicyType"); local LOCKED={[705]=true}; local FREE=false; local cul=P.GetCulture
P.city.GetTrade=function() return {GetOutgoingRoutes=function() return {} end} end; local dists=P.city.GetDistricts; P.city.GetDistricts=function(s) local d=dists(s); d.Members=iter({}); return d end
P.GetCulture=function(s) local t=cul(s); t.GetNumPolicySlots=function() return #SLOTS end; t.GetNumPolicySlotsOpen=function() local n=0; for _,v in ipairs(SLOTS) do if v[2]<0 then n=n+1 end end return n end; t.GetSlotType=function(_,i) return SLOTS[i+1][1] end; t.GetSlotPolicy=function(_,i) return SLOTS[i+1][2] end; t.CivicCompletedThisTurn=function() return FREE end; t.PolicyChangeMade=function() return DONECARD==TURN end
 t.IsPolicyUnlocked=function(_,h) assert(h>700); return not LOCKED[h] end; t.IsPolicyObsolete=function() return false end; t.IsPolicyBanned=function() return false end; t.RequestPolicyChanges=function(_,c,a) ASK={c=c,a=a}; DONECARD=TURN; for _,i in ipairs(c) do SLOTS[i+1][2]=-1 end; for i,h in pairs(a) do SLOTS[i+1][2]=h-700 end end; return t end
Game.IsAllowStrategicCommands=function() return true end
go("Policies"); eq(SLOTS[1][2],1,"best economic card"); eq(SLOTS[2][2],2,"next best in the wildcard, no dark one"); eq(#ASK.c,2,"every slot is sent, as the game does"); AUTOUPDATE(3); eq(AUTOUPDATE,nil,"they are in")
do local keep=P.GetCulture; P.GetCulture=function(s) local t=keep(s); t.RequestPolicyChanges=function(_,c,a) REFUSED=(REFUSED or 0)+1 end; return t end; local a,b=SLOTS[1][2],SLOTS[2][2]; SLOTS[2][2]=-1; DONECARD=nil; turn(); eq(REFUSED,1,"asked"); Events.GameCoreEventPublishComplete.fire(); eq(REFUSED,1,"waits"); AUTOUPDATE(3); eq(REFUSED,2,"asks again"); AUTOUPDATE(3); AUTOUPDATE(3); AUTOUPDATE(3); eq(REFUSED,4,"gives up for this turn"); eq(AUTOUPDATE,nil,"quiet"); SLOTS[1][2],SLOTS[2][2]=a,b; P.GetCulture=keep end; LOCKED={}; ASK=nil; turn(); eq(ASK,nil,"no change that costs"); FREE=true; turn(); eq(SLOTS[1][2]+SLOTS[2][2],6,"new card in for the weakest"); eq(#ASK.c,2,"both slots cleared first"); ASK=nil; turn(); eq(ASK,nil,"no swinging back and forth"); if AUTOUPDATE then AUTOUPDATE(9) end; FREE=false; switch("Policies",0); GameInfo.Policies=pol; P.GetCulture=cul
-- governors
clear(); GameInfo.GovernorsCannotAssign=T2({{GovernorType="GOVERNOR_OWLS",CannotAssign=true}},"GovernorType"); local gv=GameInfo.Governors; GameInfo.Governors=T2({{Index=0,Hash=800,GovernorType="GOVERNOR_THE_DEFENDER",Name="Victor"},{Index=1,Hash=801,GovernorType="GOVERNOR_THE_EDUCATOR",Name="Pingala"},{Index=2,Hash=802,GovernorType="GOVERNOR_OWLS",Name="Owls"}},"GovernorType")
GameInfo.GovernorPromotions=T2({{Index=0,Hash=810,GovernorPromotionType="A",Level=1,Name="Grants"},{Index=1,Hash=811,GovernorPromotionType="B",Level=2,Name="Researcher"}},"GovernorPromotionType"); GameInfo.GovernorPromotionSets=T2({{GovernorType="GOVERNOR_THE_EDUCATOR",GovernorPromotion="A"},{GovernorType="GOVERNOR_THE_EDUCATOR",GovernorPromotion="B"}},"GovernorPromotion")
local HAS,SPENT,PLACED={},0,nil; local gg=P.GetGovernors
P.GetGovernors=function() return {GetGovernorPoints=function() return SPENT+1 end,GetGovernorPointsSpent=function() return SPENT end,CanAppoint=function() return true end,CanEverAppointGovernor=function() return true end,HasGovernor=function(_,h) return HAS[h]==true end,CanPromoteGovernor=function() return true end,CanEarnPromotion=function() return true end,GetAssignedGovernor=function() return PLACED end,CanAssignGovernor=function() return true end,
 GetGovernorList=function() local l={}; for i=0,2 do if HAS[800+i] then l[#l+1]={GetType=function() return i end,GetAssignedCity=function() return PLACED end,GetNeutralizedTurns=function() return 0 end} end end return true,l end} end
go("Governors"); eq(#ASKED,1,"one title"); eq(ASKED[1].op,"APPOINT_GOVERNOR","appoint"); eq(ASKED[1].params.GOVERNOR_TYPE,1,"Pingala first"); HAS[801]=true; SPENT=1; turn(); eq(ASKED[1].op,"PROMOTE_GOVERNOR","one per city is enough"); eq(ASKED[1].params.GOVERNOR_PROMOTION_TYPE,1,"the most advanced"); eq(ASKED[2].op,"ASSIGN_GOVERNOR","sent off"); eq(ASKED[2].params.CITY_DEST,5,"to Rome"); eq(#ASKED,2,"nothing else")
PLACED=P.city; turn(); eq(#ASKED,1,"already has one"); switch("Governors",0); P.GetGovernors=gg; GameInfo.Governors=gv
-- great people
clear(); local gpc,gpi=GameInfo.GreatPersonClasses,GameInfo.GreatPersonIndividuals; GameInfo.GreatPersonClasses={[0]={GreatPersonClassType="GREAT_PERSON_CLASS_GENERAL"},[1]={GreatPersonClassType="GREAT_PERSON_CLASS_WRITER"}}; GameInfo.GreatPersonIndividuals={[3]={Name="Homer"},[4]={Name="Ovid"}}
Game.GetGreatPeople=function() return {GetTimeline=function() return {{Individual=3},{Individual=4},{}} end,CanRecruitPerson=function(_,p,i) return i==3 end} end
local function person(c,plots) return {IsGreatPerson=function() return true end,GetClass=function() return c end,GetActivationHighlightPlots=function() return plots end} end
local w=make({},2); w.person=person(1,{6,5}); w.canuse=5; local g=make({},2); g.person=person(0,{5}); CAN.MOVE_TO=true; go("People"); eq(ASKED[1].op,"RECRUIT_GREAT_PERSON","recruited"); eq(ASKED[1].params.GREAT_PERSON_INDIVIDUAL_TYPE,3,"Homer"); eq(#ASKED,1,"only who is earned")
eq(DONE[1].op,"MOVE_TO","walks"); eq(DONE[1].x,5,"to the nearest place"); eq(DONE[2].op,600,"and is used on arrival"); eq(#DONE,2,"the general stays"); w.canuse=nil; w.x=5; DONE={}; turn(); eq(DONE[1].x,6,"another place when this one is no use"); w.x=99; DONE={}; turn(); eq(#DONE,0,"off the map"); switch("People",0); GameInfo.GreatPersonClasses,GameInfo.GreatPersonIndividuals=gpc,gpi
-- beliefs
clear(); local bel,rel=GameInfo.Beliefs,GameInfo.Religions; local rows={}; for i,b in ipairs({{"DIVINE_SPARK","PANTHEON"},{"STONE_CIRCLES","PANTHEON"},{"TITHE","FOUNDER"},{"WORK_ETHIC","FOLLOWER"},{"CHORAL_MUSIC","FOLLOWER"},{"WAT","WORSHIP"}}) do rows[i]={Index=i,Hash=820+i,BeliefType="BELIEF_"..b[1],Name=b[1],BeliefClassType="BELIEF_CLASS_"..b[2]} end
GameInfo.Beliefs=T2(rows,"BeliefType"); GameInfo.Religions=T2({{Index=0,Hash=830,ReligionType="P",Name="P",Pantheon=true},{Index=1,Hash=831,ReligionType="A",Name="Islam"},{Index=2,Hash=832,ReligionType="B",Name="Taoism"},{Index=3,Hash=833,ReligionType="C",Name="Own",RequiresCustomName=true}},"ReligionType"); GameInfo.FavoredReligions=T2({{LeaderType="ME",ReligionType="B"}},"LeaderType")
local PAN,OURS,EARNED,HAVE=-1,-1,0,{}; local pr,wr=P.GetReligion,Game.GetReligion; P.GetReligion=function() return {GetPantheon=function() return PAN end,CanCreatePantheon=function() return true end,GetReligionTypeCreated=function() return OURS end,GetNumBeliefsEarned=function() return EARNED end} end
Game.GetReligion=function() return {IsInSomePantheon=function() return false end,IsInSomeReligion=function() return false end,IsTooManyForReligion=function() return false end,HasBeenFounded=function() return false end,GetReligions=function() return {{Founder=0,Beliefs=HAVE}} end} end; PlayerConfigurations[0].GetLeaderTypeName=function() return "ME" end
Map.GetCityPlots=function() return {GetPurchasedPlots=function() return {2,5} end} end; GameInfo.CommemorationTypes=nil
go("Beliefs"); eq(#ASKED,1,"one pantheon"); eq(ASKED[1].params.BELIEF_TYPE,821,"no quarries here"); PAN=1; EARNED=2; turn(); eq(ASKED[1].op,"FOUND_RELIGION","founds"); eq(ASKED[1].params.RELIGION_TYPE,832,"the leader's own"); eq(ASKED[2].params.BELIEF_TYPE,824,"for the followers"); eq(ASKED[3].params.BELIEF_TYPE,823,"for the founder"); eq(#ASKED,3,"two beliefs")
OURS=2; HAVE={1,2}; turn(); eq(#ASKED,0,"all chosen")
EndTurnBlockingTypes=EndTurnBlockingTypes or {}; EndTurnBlockingTypes.ENDTURN_BLOCKING_COMMEMORATION_AVAILABLE=9; local BLOCK={9}; NotificationManager.GetAllEndTurnBlocking=function() return BLOCK end; GameInfo.CommemorationTypes={[1]={Index=1,CommemorationType="COMMEMORATION_MILITARY",CategoryDescription="War"},[2]={Index=2,CommemorationType="COMMEMORATION_SCIENTIFIC",CategoryDescription="Free Inquiry"}}
Game.GetEras=function() return {GetPlayerCommemorateChoices=function() return {1,2} end,GetPlayerNumAllowedCommemorations=function() return 1 end} end; turn(); eq(#ASKED,1,"one dedication"); eq(ASKED[1].params.COMMEMORATION_TYPE,2,"the better one"); BLOCK={}; turn(); eq(#ASKED,0,"only when asked"); switch("Beliefs",0); P.GetReligion,Game.GetReligion=pr,wr; GameInfo.Beliefs,GameInfo.Religions=bel,rel; GameInfo.CommemorationTypes=nil
-- religious units
clear(); local m=make({SpreadCharges=3,ReligionEvictPercent=10},2); m.rel=2; P.met[1]=true; local MAJ={[0]=2,[1]=1}; for _,id in ipairs({0,1}) do Players[id].IsBarbarian=function() return false end; Players[id].city.GetReligion=function() return {GetMajorityReligion=function() return MAJ[id] end} end end
PlayersVisibility={[0]={IsRevealed=function() return true end}}; Cities.GetPlotPurchaseCity=function() return nil end; CAN.MOVE_TO=true; CAN[501]=function(u) return u.x==5 or u.x==2 end
go("Missionaries"); eq(DONE[1].x,5,"next to the foreign city"); eq(DONE[2].op,501,"spreads there"); MAJ[0]=1; m.x=2; DONE={}; turn(); eq(DONE[1].op,501,"own cities first"); MAJ[0]=2; m.x=2; local dai=Players[1].GetDiplomaticAI; Players[1].GetDiplomaticAI=function() return {GetDiplomaticStateIndex=function() return 3 end} end; DONE={}; turn(); eq(#DONE,0,"allies are spared"); CAN[509]=true; DONE={}; turn(); eq(DONE[1].op,509,"sleeps without work"); eq(#DONE,1,"and only that"); m.asleep=true; DONE={}; turn(); eq(#DONE,0,"stays asleep"); Players[1].GetDiplomaticAI=dai; DONE={}; turn(); eq(DONE[1].op,"MOVE_TO","led again once there is work"); eq(DONE[2].op,501,"and spreads"); m.asleep=nil; CAN[509]=nil; DONE={}
m.list={40,41}; turn(); eq(DONE[1].op,72,"learns first"); clear(); local q=make({SpreadCharges=3,ReligionEvictPercent=100,RequiresInquisition=true},2); q.rel=2; CAN.MOVE_TO=true; CAN[501]=true; CAN[502]=true; DONE={}; turn(); eq(#DONE,0,"an Inquisitor stays out of other countries"); MAJ[0]=1; TURN=TURN+11; DONE={}; turn(); eq(DONE[1].op,502,"and cleans up at home"); MAJ[0]=2; switch("Missionaries",0)
-- bands and parks
clear(); local b=make({UnitType="UNIT_ROCK_BAND"},5); b.GetRockBand=function() return {GetActivationHighlightPlots=function() return {2,6} end} end; local n=make({UnitType="UNIT_NATURALIST",ParkCharges=1},2); CAN.MOVE_TO=true; CAN[503]=true; CAN[504]=true; Game.GetNationalParks=function() return {GetPossibleParkTiles=function() return {2} end} end; PLOTS[2].GetAppeal=function() return 4 end
go("Tourism"); eq(DONE[1].x,6,"not at home"); eq(DONE[2].op,503,"plays"); eq(DONE[3].op,504,"founds a park"); eq(#DONE,3,"no more"); switch("Tourism",0)
-- spies: three of them, one guards
clear(); local spies={make({Spy=true},1),make({Spy=true},1),make({Spy=true},6)}; PlayerManager.GetAliveMajors=function() return {P,Players[1]} end; PLOTS[1].dist=1; local ODDS={ESPIONAGE_SUCCESS_UNDETECTED=0.5,ESPIONAGE_SUCCESS_MUST_ESCAPE=0.2,ESPIONAGE_FAIL_CAPTURED=0.1}
CAN[506]=function() return true,{plots={1}} end; CAN[507]=function() return true,{plots={6}} end; CAN[508]=true; CAN.SPY_TRAVEL_NEW_CITY=true; UnitManager.GetResultProbability=function(i) assert(i==7); return ODDS end
go("Spies"); eq(DONE[1].op,"SPY_COUNTERSPY","guards at home"); eq(DONE[2].op,"SPY_TRAVEL_NEW_CITY","travels"); eq(DONE[2].x,6,"abroad"); eq(#DONE,2,"one per city"); spies[1].spy,spies[2].spy=6,6; DONE={}; turn(); eq(DONE[1].op,507,"steals"); ODDS={ESPIONAGE_SUCCESS_UNDETECTED=0.4}; DONE={}; turn(); eq(DONE[1].op,508,"nothing risky"); switch("Spies",0); PLOTS[1].dist=0
-- districts
clear(); local ADJ={[2]=0,[5]=3,[7]=9}; for _,p in ipairs(PLOTS) do p.imp,p.res=-1,-1; p.GetAdjacencyYield=function(_,o,c,d) return d==1 and ADJ[p.x] or 0 end end; PLOTS[7].res=0
for _,r in ipairs({{"DISTRICT_CAMPUS",851},{"DISTRICT_HARBOR",852},{"DISTRICT_CANAL",853}}) do GameInfo.Districts[r[1]].Hash=r[2] end; for r in GameInfo.Districts() do r.Hash=r.Hash or 899 end
CANBUILD={[851]=true,[853]=true,[401]=true}; WTURNS=10; CITYSIZE=0; CityManager.GetOperationTargets=function(c,op,t) return {plots={2,5,7}} end; P.city.GetGrowth=function() return {GetHousing=function() return 9 end,GetAmenities=function() return 1 end,GetAmenitiesNeeded=function() return 1 end} end
turn(); switch("Production",1); ASKED={}; CITYSIZE=0; switch("Districts",1); ASKED={}; CITYSIZE=0; turn(); eq(#ASKED,1,"one order for the city"); eq(ASKED[1].what,851,"the campus"); eq(ASKED[1].x,5,"best bonus without a resource"); WTURNS=40; CITYSIZE=0; turn(); eq(ASKED[1].what,401,"too long, so a building"); switch("Districts",0); switch("Production",0)
-- movies
if AUTOUPDATE then CITYSIZE=1; AUTOUPDATE(9) end
LuaEvents.HistoricMoments_Opened.fire(); eq(AUTOUPDATE,nil,"timeline left alone"); switch("Movies",1); local CLOSED=0; LuaEvents.HistoricMoments_Close.Add(function() CLOSED=CLOSED+1; LuaEvents.HistoricMoments_Closed.fire() end); LuaEvents.HistoricMoments_Opened.fire(); AUTOUPDATE(); eq(CLOSED,1,"closed again"); AUTOUPDATE(); eq(AUTOUPDATE,nil,"done")
LuaEvents.HistoricMoments_Opened.fire(); LuaEvents.PrideMoments_ToggleTimeline.fire(); AUTOUPDATE(); eq(CLOSED,1,"not when the player asked"); 
Swapped=nil; local shown=0; function OnWonderCompleted() shown=shown+1 end; Events.WonderCompleted.Add(OnWonderCompleted); Events.WonderCompleted.Remove=function(f) assert(f==OnWonderCompleted); local h=Events.WonderCompleted.h; h[#h]=nil end; CheatStudio_Follow("WonderBuiltPopup"); Events.WonderCompleted.fire(); eq(shown,0,"no movie"); switch("Movies",0); Events.WonderCompleted.fire(); eq(shown,1,"movie again")
OnSpyMissionCompleted=function() shown=shown+1 end; Events.SpyMissionCompleted.Add(OnSpyMissionCompleted); Events.SpyMissionCompleted.Remove=function() local h=Events.SpyMissionCompleted.h; h[#h]=nil end; CheatStudio_Follow("EspionagePopup"); switch("Movies",1); P:GetDiplomacy().GetMission=function() return {Operation=7} end; GetMissionOutcomeDetails=function() return {Description="Stole it."} end; Events.SpyMissionCompleted.fire(0,1); eq(shown,1,"no window"); eq(shared.Did[0][1],TURN..": Steal, Stole it.","but remembered"); switch("Movies",0)
clear(); for _,u in ipairs(savedUnits) do P.units[#P.units+1]=u end; UnitManager.CanStartCommand,UnitManager.RequestCommand=savedCS,savedRC; Cities.GetCityInPlot=inplot; P.city.GetDistricts=dists
for _,l in ipairs(LOG) do assert(not l:find("ERROR in",1,true),l) end
end
-- END PARTS
-- GOAL, ASK, SKIP, GREAT WORKS, BUY, DEALS, CONGRESS
do
local function T2(rows,key) local m={}; for _,r in ipairs(rows) do m[r[key]]=r; if r.Index then m[r.Index]=r end end; return setmetatable(m,{__call=function() local i=0; return function() i=i+1; return rows[i] end end}) end
local function none() for _,k in ipairs({"Research","Production","Wonders","Districts","Ask","Buy","Deals","GreatWorks","Congress","Missionaries"}) do if shared.IsSwitchedOn(0,k) then switch(k,0) end end; if AUTOUPDATE then CITYSIZE=1; AUTOUPDATE(9) end end
local function pump() Events.GameCoreEventPublishComplete.fire() end
none(); P.units={}; GameInfo.Yields=T2({{Index=0,YieldType="YIELD_FOOD"},{Index=1,YieldType="YIELD_PRODUCTION"},{Index=2,YieldType="YIELD_GOLD"},{Index=3,YieldType="YIELD_SCIENCE"},{Index=5,YieldType="YIELD_FAITH"}},"YieldType")
-- goal
local civ=PlayerConfigurations[0].GetCivilizationTypeName; PlayerConfigurations[0].GetCivilizationTypeName=function() return "CIVILIZATION_KOREA" end
eq(shared.GetGoal(0,true),"NONE","no goal"); send("SetGoal",{target=0,goal="LEADER"}); eq(shared.GetGoal(0),"LEADER","kept as chosen"); eq(shared.GetGoal(0,true),"SCIENCE","what Korea is best at"); PlayerConfigurations[0].GetCivilizationTypeName=civ; eq(shared.GetGoal(0,true),"NONE","nothing special")
send("SetGoal",{target=1,goal="WAR"}); eq(shared.Ok,false,"only for oneself")
send("SetGoal",{target=0,goal="NONE"}); P.techs={[7]=true,[8]=true}; NOWTECH=-1; local ind=GameInfo.Technologies.TECH_INDUSTRIALIZATION; ind.Cost=130; go=nil
turn(); switch("Research",1); eq(ASKED[1].what,305,"cheaper without a goal"); send("SetGoal",{target=0,goal="SCIENCE"}); turn(); eq(ASKED[1].what,303,"leads to the library"); switch("Research",0); ind.Cost=700
-- fighters for conquest
local infantry={}; CityManager.GetOperationTargets=function() return {plots={2,5,7}} end; WANTTRADER=true; CANBUILD={[401]=true}; CITYSIZE=0; local wh=GameInfo.Units.UNIT_WARRIOR.Hash; GameInfo.Units.UNIT_WARRIOR.Hash=950
send("SetGoal",{target=0,goal="WAR"}); switch("Production",1); ASKED={}; CITYSIZE=0; turn(); eq(ASKED[1].what,950,"a fighter first"); for i=1,3 do UnitManager.InitUnit(0,"UNIT_WARRIOR",1) end; WANTTRADER=false; CITYSIZE=0; turn(); eq(ASKED[1].what,401,"three are enough for one city")
P.units={}; send("SetGoal",{target=0,goal="NONE"}); GameInfo.Units.UNIT_WARRIOR.Hash=wh
-- nothing to build in the first turns
GameInfo.Units.UNIT_WARRIOR.Hash=950; GameInfo.Units.UNIT_SETTLER.Hash=951; for r in GameInfo.Units() do r.Hash=r.Hash or 960+r.Index end; CANBUILD={}; local cp=queue.CanProduce; queue.CanProduce=function(_,w) return type(w)=="table" and (w.UnitType==950 or w.UnitType==951) end; P.pop=1
CITYSIZE=0; turn(); eq(ASKED[1].what,950,"a guard"); for i=1,2 do UnitManager.InitUnit(0,"UNIT_WARRIOR",1) end; CITYSIZE=0; turn(); eq(ASKED[1].what,950,"too few people for a Settler, but never idle"); P.pop=2; CITYSIZE=0; turn(); eq(ASKED[1].what,951,"then a Settler"); UnitManager.InitUnit(0,"UNIT_SETTLER",1); CITYSIZE=0; turn(); eq(ASKED[1].what,950,"one Settler at a time"); P.units={}; UnitManager.InitUnit(0,"UNIT_WARRIOR",1); UnitManager.InitUnit(0,"UNIT_WARRIOR",1); local ut=P.units[2].GetUnitType; GameInfo.Units[990]=setmetatable({PromotionClass="PROMOTION_CLASS_RECON"},{__index=GameInfo.Units.UNIT_WARRIOR}); P.units[2].GetUnitType=function() return 990 end; CITYSIZE=0; turn(); eq(ASKED[1].what,950,"a scout is no guard"); CITYSIZE=0; turn(); CITYSIZE=0; pump(); eq(#ASKED,1,"one order at a time"); AUTOUPDATE(1); eq(#ASKED,1,"waits a moment"); AUTOUPDATE(2); eq(#ASKED,2,"asks again when the city did not start"); AUTOUPDATE(3); eq(AUTOUPDATE,nil,"it did"); queue.CanProduce=cp; P.units={}; CANBUILD={[401]=true}
-- a city left out
send("LeaveCityOut",{owner=0,cityID=5,on=1}); eq(shared.Message,"Rome: On: Leave to me.","says so"); CITYSIZE=0; turn(); eq(#ASKED,0,"left alone"); send("LeaveCityOut",{owner=1,cityID=5,on=1}); eq(shared.Ok,false,"only own cities"); send("LeaveCityOut",{owner=0,cityID=5,on=0}); CITYSIZE=0; turn(); eq(ASKED[1].what,401,"back again"); switch("Production",0)
-- ask first
WTURNS=10; CANBUILD={[401]=true,[403]=true}; switch("Ask",1); CITYSIZE=0; turn(); switch("Wonders",1); switch("Production",1); ASKED={}; CITYSIZE=0; turn(); eq(#ASKED,0,"waits for the answer"); eq(Controls.Question._hidden,false,"question shown"); eq(Controls.QuestionText._text,"Rome: build Oracle?","what for")
pump(); eq(#ASKED,0,"still waits"); Click(Controls.QuestionNo); eq(Controls.Question._hidden,true,"gone"); pump(); eq(ASKED[1].what,401,"something else after a no"); CITYSIZE=0; turn(); eq(ASKED[1].what,401,"not asked again soon"); eq(Controls.Question._hidden,true,"no question"); TURN=TURN+10; CITYSIZE=0; turn(); eq(Controls.Question._hidden,false,"asked again later")
Click(Controls.QuestionYes); eq(ASKED[1].what,403,"built after a yes"); CITYSIZE=0; turn(); eq(Controls.Question._hidden,false,"next one"); eq(Controls.QuestionText._text,"Rome: build Oracle?","a single one is not counted"); do local id=P.city.GetID; P.city.GetID=function() return 6 end; CITYSIZE=0; turn(); eq(Controls.QuestionText._text,"1/2   Rome: build Oracle?","two to answer"); Click(Controls.QuestionYes); eq(Controls.QuestionText._text,"2/2   Rome: build Oracle?","the second"); P.city.GetID=id end; Events.LocalPlayerTurnEnd.fire(); eq(Controls.Question._hidden,true,"not over the end of the turn"); CITYSIZE=0; turn(); switch("Ask",0); eq(Controls.Question._hidden,true,"nor when switched off"); none()
send("SetSwitch",{target=0,key="Ask",on=1}); send("SetSwitches",{target=0,keys=""}); eq(shared.IsSwitchedOn(0,"Ask"),true,"presets leave it"); none()
-- great works: three landscapes by different people belong together
local gb=P.city.GetBuildings; GameInfo.Building_GreatWorks=T2({{BuildingType="BUILDING_LIBRARY",NumSlots=3,ThemingUniquePerson=true,ThemingSameObjectType=true},{BuildingType="BUILDING_MONUMENT",NumSlots=2}},"BuildingType")
GameInfo.GreatWorkSlotTypes={[0]={GreatWorkSlotType="ART"}}; GameInfo.GreatWork_ValidSubTypes=T2({{GreatWorkSlotType="ART",GreatWorkObjectType="GREATWORKOBJECT_LANDSCAPE"},{GreatWorkSlotType="ART",GreatWorkObjectType="GREATWORKOBJECT_PORTRAIT"}},"GreatWorkObjectType"); GlobalParameters.GREATWORK_ART_LOCK_TIME=10
GameInfo.GreatWorks={[0]={Name="Lake",GreatWorkObjectType="GREATWORKOBJECT_LANDSCAPE"},[1]={Name="Face",GreatWorkObjectType="GREATWORKOBJECT_PORTRAIT"}}
local SLOT={[1]={10,11,12},[2]={13,14}}; local KIND={[10]=0,[11]=0,[12]=1,[13]=0,[14]=0}; local WHO={[10]="Monet",[11]="Turner",[12]="Klimt",[13]="Monet",[14]="Hokusai"}; local BORN=0; Game.GetGreatWorkPlayer=function() return 0 end; P.blds={[1]=true,[2]=true}
P.city.GetBuildings=function(s) local b=gb(s); b.GetNumGreatWorkSlots=function(_,i) return #SLOT[i] end; b.GetGreatWorkInSlot=function(_,i,n) return SLOT[i][n+1] end; b.GetGreatWorkSlotType=function() return 0 end; b.GetGreatWorkTypeFromIndex=function(_,w) return KIND[w] end; b.GetCreatorNameFromIndex=function(_,w) return WHO[w] end; b.GetTurnFromIndex=function() return BORN end
 b.IsBuildingThemedCorrectly=function(_,i) if i~=1 then return false end; local seen={}; for _,w in ipairs(SLOT[1]) do if w<0 or KIND[w]~=0 or seen[WHO[w]] then return false end; seen[WHO[w]]=true end; return true end; return b end
BORN=TURN; turn(); switch("GreatWorks",1); eq(#ASKED,0,"new art stays for a while"); BORN=0; turn(); eq(#ASKED,1,"one move"); local mv=ASKED[1].params; eq(mv.PARAM_GREAT_WORK_INDEX,14,"not another Monet"); eq(mv.PARAM_BUILDING_DEST,1,"to the museum"); eq(mv.PARAM_SLOT,2,"in place of the portrait"); eq(shared.Did[0][1],TURN..": Sort great works: Lake, Rome","remembered")
pump(); eq(#ASKED,1,"on its way"); SLOT[1][3],SLOT[2][2]=14,12; Events.GreatWorkMoved.fire(); pump(); eq(#ASKED,1,"themed, so done"); turn(); eq(#ASKED,0,"stays"); none(); P.city.GetBuildings=gb
-- purchases
CityCommandTypes=CityCommandTypes or {}; for _,n in ipairs({"PURCHASE","PARAM_BUILDING_TYPE","PARAM_UNIT_TYPE","PARAM_YIELD_TYPE","PARAM_MILITARY_FORMATION_TYPE","PARAM_PLOT_PURCHASE","PARAM_X","PARAM_Y"}) do CityCommandTypes[n]=n end; CityCommandResults={PLOTS="plots"}; UI.GetInterfaceModeParameter=function() return 1 end
for r in GameInfo.Buildings() do r.Hash=r.Hash or 480+r.Index end; local COST={[401]=300,[402]=100}; P.city.GetGold=function() return {GetPurchaseCost=function(_,y,h) return y==2 and COST[h] or 0 end,GetPlotPurchaseCost=function(_,i) assert(i==7); return 90 end} end
local BOUGHT={}; local UNKNOWN; CityManager.CanStartCommand=function(c,k,b,t) return k=="PURCHASE" and not (b and t.PARAM_BUILDING_TYPE==UNKNOWN and UNKNOWN~=nil) end; for r in GameInfo.Buildings() do r.PurchaseYield=r.PurchaseYield or "YIELD_GOLD" end; CityManager.GetCommandTargets=function() return {plots={5,7}} end; CityManager.RequestCommand=function(c,k,t) BOUGHT[#BOUGHT+1]=t.PARAM_BUILDING_TYPE or t.PARAM_UNIT_TYPE or t.PARAM_X end
local INCOME=5; local tre=P.GetTreasury; P.GetTreasury=function(s) local t=tre(s); t.GetGoldYield=function() return INCOME end; t.GetTotalMaintenance=function() return 0 end; return t end; P.GetEra=function() return 1 end; P.GetTrade=function() return {GetOutgoingRouteCapacity=function() return 0 end} end
local HOLD={}; local gr=P.GetResources; P.GetResources=function(s) local r=gr(s); r.IsResourceVisible=function() return true end; r.GetResourceAmount=function(_,i) return HOLD[i] or 0 end; return r end
P.blds={}; P.gold=380; turn(); switch("Buy",1); for _,l in ipairs(LOG) do assert(not l:find("ERROR in",1,true),l) end; eq(#BOUGHT,0,"keeps 300 in the second era"); P.gold=395; turn(); eq(BOUGHT[1],7,"the tile with iron"); P.gold=1000; BOUGHT={}; turn(); eq(#BOUGHT,1,"one thing for each city"); UNKNOWN=402; P.techs={}; BOUGHT={}; COST[401]=nil; turn(); eq(BOUGHT[1],7,"not what is still unknown"); COST[401]=300; UNKNOWN=nil; P.gold=10; BOUGHT={}; turn(); eq(#BOUGHT,0,"no gold yet"); P.gold=1000; Events.TreasuryChanged.fire(0); pump(); eq(#BOUGHT,1,"once the refill is there"); Events.TreasuryChanged.fire(0); pump(); eq(#BOUGHT,1,"but only once a turn"); INCOME=-40; BOUGHT={}; turn(); eq(#BOUGHT,0,"careful while gold is being lost"); INCOME=5
send("LeaveCityOut",{owner=0,cityID=5,on=1}); BOUGHT={}; turn(); eq(#BOUGHT,0,"nothing for a city left out"); send("LeaveCityOut",{owner=0,cityID=5,on=0})
-- missionaries are bought only for work
do local r,mr,c0,c1,gg,al=P.GetReligion,GameInfo.Units.UNIT_MISSIONARY,P.city.GetReligion,Players[1].city.GetReligion,P.city.GetGold,PlayerManager.GetAlive; local GOES=1; P.gold=0; P.units={}
local mu={Index=77,Hash=977,UnitType="UNIT_MISSIONARY",Name="Missionary",SpreadCharges=3,ReligionEvictPercent=10}; GameInfo.Units.UNIT_MISSIONARY=mu; MilitaryFormationTypes=MilitaryFormationTypes or {}; MilitaryFormationTypes.STANDARD_MILITARY_FORMATION=MilitaryFormationTypes.STANDARD_MILITARY_FORMATION or 0
P.GetReligion=function() return {GetReligionTypeCreated=function() return 2 end,GetFaithBalance=function() return 500 end} end; P.city.GetReligion=function() return {GetMajorityReligion=function() return 2 end} end; Players[1].city.GetReligion=function() return {GetMajorityReligion=function() return GOES end} end
P.city.GetGold=function() return {GetPurchaseCost=function(_,y,h) return y==5 and h==977 and 100 or 0 end,GetPlotPurchaseCost=function() return 0 end} end; PlayerManager.GetAlive=function() return {P,Players[1]} end; P.met[1]=true
BOUGHT={}; turn(); eq(#BOUGHT,0,"nobody to lead them"); switch("Missionaries",1); BOUGHT={}; turn(); eq(BOUGHT[1],977,"one to convert the neighbour"); GOES=2; BOUGHT={}; turn(); eq(#BOUGHT,0,"none when all believe already")
GOES=1; UnitManager.InitUnit(0,"UNIT_WARRIOR",2); local u=P.units[#P.units]; GameInfo.Units[977]=mu; u.GetUnitType=function() return 977 end; u.GetMovesRemaining=function() return 2 end; u.GetReligionType=function() return 2 end; local way,cs=UnitManager.GetMoveToPathEx,UnitManager.CanStartOperation; UnitManager.GetMoveToPathEx=function() return {plots={},turns={}} end; UnitManager.CanStartOperation=function() return false end; BOUGHT={}; turn(); eq(#BOUGHT,0,"none while one finds no way"); UnitManager.GetMoveToPathEx,UnitManager.CanStartOperation=way,cs; P.units={}; GameInfo.Units[977]=nil
for _,l in ipairs(LOG) do assert(not l:find("ERROR in",1,true),l) end; switch("Missionaries",0); P.GetReligion,GameInfo.Units.UNIT_MISSIONARY,P.city.GetReligion,Players[1].city.GetReligion,P.city.GetGold,PlayerManager.GetAlive=r,mr,c0,c1,gg,al end
none()
-- deals: one spare silk against gold
local function PASS(s) for _=1,s*10+1 do if AUTOUPDATE==nil then return end; AUTOUPDATE(0.1) end end
local res=GameInfo.Resources; GameInfo.Resources=T2({{Index=21,ResourceType="RESOURCE_SILK",Name="Silk",ResourceClassType="RESOURCECLASS_LUXURY"},{Index=22,ResourceType="RESOURCE_IRON",Name="Iron",ResourceClassType="RESOURCECLASS_STRATEGIC"}},"ResourceType"); HOLD={[21]=2,[22]=9}
Players[1].GetResources=function() return {GetResourceAmount=function() return 0 end} end; Players[1].IsHuman=function() return false end; PlayerManager.GetAliveMajors=function() return {P,Players[1]} end; P.met[1]=true; P.war={}
DealItemTypes={RESOURCES=1,GOLD=2,FAVOR=3}; DealDirection={OUTGOING=1,INCOMING=2}; DealProposalAction={INSPECT=11,EQUALIZE=12,ADJUSTED=13,ACCEPTED=14,REJECTED=15}; TALKS={}
local function item(k,from,v,n,d) local i={k=k,from=from,v=v,n=n,d=d or 0}; return {SetValueType=function(_,x) i.v=x end,SetAmount=function(_,x) i.n=x end,SetDuration=function(_,x) i.d=x end,IsValid=function() return true end,GetType=function() return i.k end,GetFromPlayerID=function() return i.from end,GetAmount=function() return i.n end,GetDuration=function() return i.d end,GetValueType=function() return i.v end} end
local OUT,INC,SENT={},{},{}; local function deal(l) return {AddItemOfType=function(_,k,from) l[#l+1]=item(k,from); return l[#l] end,Items=function() local i=0; return function() i=i+1; return l[i] end end} end
DealManager={HasPendingDeal=function() return false end,ClearWorkingDeal=function() for i=#OUT,1,-1 do OUT[i]=nil end end,GetWorkingDeal=function(d) return deal(d==1 and OUT or INC) end,CopyIncomingToOutgoingWorkingDeal=function() end,SendWorkingDeal=function(a) SENT[#SENT+1]=a end,
 GetPossibleDealItems=function(from) return from==0 and {{ForType=21,MaxAmount=2,IsValid=true},{ForType=22,MaxAmount=9,IsValid=true}} or {} end}
DiplomacyManager.RequestSession=function(a,b,k) eq(k,"MAKE_DEAL","asks for a deal"); SID=(SID or 76)+1; TALKS[b]=SID; Events.DiplomacyStatement.fire(b,a,{SessionID=SID,StatementType="MAKE_DEAL"}) end
local function answer(to,action,sub) Events.DiplomacyStatement.fire(1,0,{SessionID=SID,StatementType="MAKE_DEAL",StatementSubType=sub or "NONE",RespondingToDealAction=to,DealAction=action}) end
turn(); switch("Deals",1); eq(SENT[1],11,"shown first"); eq(#OUT,1,"one thing offered"); eq(OUT[1]:GetValueType(),21,"the silk"); SHOWN=0; OnDiplomacyStatement(1,0,{SessionID=77,StatementType="MAKE_DEAL"}); eq(SHOWN,0,"trade screen stays closed"); OnDiplomacyStatement(1,0,{SessionID=178,StatementType="DENOUNCE"}); eq(SHOWN,1,"other talks open it")
SESSIONBY=1; OnDiplomacyStatement(1,0,{SessionID=179,StatementType="MAKE_DEAL"}); eq(SHOWN,2,"a deal they offer is shown"); SESSIONBY=nil
answer(11); eq(SENT[2],12,"asks what is fair"); INC[1],INC[2]=item(1,0,21,1,30),item(2,1,nil,5,30); answer(12,13); eq(SENT[3],14,"150 gold is fine"); answer(14,14,"AI_ACCEPT_DEAL"); eq(TALKS[1],nil,"talk over"); eq(shared.Did[0][1],TURN..": Trade luxuries: Egypt, Silk","remembered")
PASS(1); eq(shared.DealingWith,nil,"screen free again"); eq(AUTOUPDATE,nil,"no more updates"); SENT={}; turn(); eq(#SENT,0,"not asked again so soon")
TURN=TURN+10; turn(); INC[2]=item(2,1,nil,1,30); answer(11); answer(12,13); eq(#SENT,2,"24 gold is not enough"); eq(TALKS[1],nil,"talk closed"); PASS(1); SENT={}; TURN=TURN+10; turn(); INC[2]=item(2,1,nil,9,30); INC[3]=item(1,0,22,1,30); answer(11); answer(12,13); eq(#SENT,2,"nothing else is given away"); PASS(1); INC[3]=nil
SENT={}; TURN=TURN+10; turn(); eq(TALKS[1],SID,"talking"); PASS(6); eq(TALKS[1],nil,"no answer, so closed"); PASS(1); eq(AUTOUPDATE,nil,"tidy"); TURN=TURN+10; turn(); Events.LocalPlayerTurnEnd.fire(); eq(TALKS[1],nil,"nothing open at the end of the turn"); eq(shared.DealingWith,nil,"nor held back")
TURN=TURN+10; TALKS[1]=180; SENT={}; turn(); eq(#SENT,0,"not while the player talks"); TALKS={}; none(); GameInfo.Resources=res
-- deals: a session that comes after the waiting is over
local res2,ask=GameInfo.Resources,DiplomacyManager.RequestSession; GameInfo.Resources=T2({{Index=21,ResourceType="RESOURCE_SILK",Name="Silk",ResourceClassType="RESOURCECLASS_LUXURY"}},"ResourceType"); HOLD={[21]=2}; SESSIONBY=0
DiplomacyManager.RequestSession=function() end; TALKS={}; TURN=TURN+10; turn(); switch("Deals",1); eq(shared.DealingWith,1,"waits for them"); AUTOUPDATE(30); eq(shared.DealingWith,1,"a long picture after loading is not five seconds"); PASS(6); eq(shared.DealingWith,nil,"gave up")
local function come(id) TALKS[1]=id; SENT={}; SHOWN=0; Events.DiplomacyStatement.fire(1,0,{SessionID=id,StatementType="MAKE_DEAL"}); OnDiplomacyStatement(1,0,{SessionID=id,StatementType="MAKE_DEAL"}); OnDiplomacyStatement(1,0,{SessionID=id,StatementType="MAKE_DEAL"}) end
come(190); eq(SHOWN,0,"no trade window for a late talk"); eq(TALKS[1],nil,"late talk closed"); eq(#SENT,0,"nothing sent")
come(191); eq(SHOWN,2,"the trade of the player opens"); eq(TALKS[1],191,"and stays"); TALKS={}
TURN=TURN+10; turn(); eq(shared.DealingWith,1,"waits again"); LuaEvents.DiplomacyActionView_HideIngameUI.fire(); eq(shared.DealingWith,nil,"steps back for the leader screen"); come(192); eq(SHOWN,0,"late there too"); eq(TALKS[1],nil,"closed there too"); come(193); eq(SHOWN,2,"own trade right after"); TALKS={}; PASS(2)
-- the talk is open at once, but the game tells the screens only long after it was closed again
do local clock,late=os.clock,0; os.clock=function() return clock()+late end; DiplomacyManager.RequestSession=function(_,b) TALKS[b]=195 end; TURN=TURN+10; turn(); PASS(6); eq(TALKS[1],nil,"closed after waiting"); late=100; SHOWN=0
OnDiplomacyStatement(1,0,{SessionID=195,StatementType="MAKE_DEAL"}); eq(SHOWN,0,"no window for a trade that is over"); ms_ActiveSessionID=195; OnDiplomacyStatement(1,0,{SessionID=195,StatementType="MAKE_DEAL"}); eq(SHOWN,1,"the talk on the screen gets its last words"); ms_ActiveSessionID=nil; OnDiplomacyStatement(1,0,{SessionID=196,StatementType="MAKE_DEAL"}); eq(SHOWN,2,"an open trade is shown")
local seen={}; for _,n in ipairs({"OverviewContainer","ConversationContainer","VoiceoverTextContainer"}) do seen[n]=true; Controls[n]={IsHidden=function() return seen[n] end} end; LEFT,BASECLOSE=0,0
ms_ActiveSessionID=195; CloseFocusedState(false); eq(LEFT,1,"Escape leaves a screen without buttons"); ms_ActiveSessionID=196; CloseFocusedState(false); eq(LEFT,1,"not while a trade is open"); eq(BASECLOSE,1,"as the game does it"); ms_ActiveSessionID=nil; seen.OverviewContainer=false; CloseFocusedState(false); eq(BASECLOSE,2,"overview as always"); os.clock=clock; PASS(2) end
DiplomacyManager.RequestSession=ask; GameInfo.Resources=res2; SESSIONBY=nil; none()
-- congress
GameInfo.Resolutions={[1]={Index=1,Hash=901,ResolutionType="WC_RES_DIPLOVICTORY",Name="Victory"},[2]={Index=2,Hash=902,ResolutionType="WC_RES_LUXURY",Name="Luxury"},[3]={Index=3,Hash=903,ResolutionType="WC_RES_NEW",Name="New"}}; GameInfo.VotingBlockers={[5]={NoDownvote=true}}
local LISTS={{Type=1,TargetType="PlayerType",PossibleTargets={"1","0"}},{Type=2,TargetType="X",PossibleTargets={"Iron","Silk"}},{Type=3,TargetType="X",PossibleTargets={"A"}},Stage=1}; local PROPS={}
GameInfo.Resources=T2({{Index=21,ResourceType="RESOURCE_SILK",Name="Silk",ResourceClassType="RESOURCECLASS_LUXURY"}},"ResourceType"); HOLD={[21]=2}
Game.GetWorldCongress=function() return {GetResolutions=function() return LISTS end,GetVotesandFavorCost=function() return {[0]=0,[1]=10,[2]=30,[3]=60,MaxVotes=4} end,GetProposals=function() return {Proposals={{ProposalsOfType=PROPS}}} end} end; P.favor=80; P.GetScore=function() return 1 end; Players[1].GetScore=function() return 1 end
CHOICES=true; SEGMENT="TURNSEG_WORLDCONGRESS_1"; ASKED={}; eq(HasChoices(),true,"the player votes"); eq(#ASKED,0,"nothing sent"); switch("Congress",1); ASKED={}; eq(HasChoices(),false,"nothing left to choose"); eq(#ASKED,3,"every resolution"); eq(HasChoices(),false,"the same"); eq(#ASKED,3,"voted once")
local v=ASKED[1].params; eq(v.PARAM_RESOLUTION_TYPE,901,"most important first"); eq(v.PARAM_RESOLUTION_OPTION,1,"for"); eq(v.PARAM_RESOLUTION_SELECTION,1,"oneself, the second in the list"); eq(v.PARAM_WORLD_CONGRESS_VOTES,3,"30 of 40 favor"); v=ASKED[2].params; eq(v.PARAM_RESOLUTION_SELECTION,1,"silk"); eq(v.PARAM_WORLD_CONGRESS_VOTES,2,"with the last ten")
SEGMENT="TURNSEG_WORLDCONGRESS_2"; PROPS[1]={Sender=1,Target=1,TypeName="EMERGENCY"}; PROPS[2]={Sender=1,Target=1,TypeName="EMERGENCY",VotingRestriction=5}; ASKED={}; eq(HasChoices(),false,"special session"); eq(#ASKED,1,"no resolutions there, and nothing that is blocked"); eq(ASKED[1].params.PARAM_WORLD_CONGRESS_VOTES,-1,"no war for others")
P.war[1]=true; TURN=TURN+1; ASKED={}; HasChoices(); eq(ASKED[1].params.PARAM_WORLD_CONGRESS_VOTES,1,"already at war"); P.war={}; local opened=0; LuaEvents.WorldCongressIntro_ShowWorldCongress.Add(function() opened=opened+1 end); Events.WorldCongressStage1.fire(0); eq(opened,0,"a moment later"); AUTOUPDATE(0.1); eq(opened,1,"goes on without the welcome"); eq(AUTOUPDATE,nil,"once")
Events.LoadScreenClose.fire(); AUTOUPDATE(0.1); eq(opened,2,"also after loading"); local w=Game.GetWorldCongress; Game.GetWorldCongress=nil; TURN=TURN+1; eq(HasChoices(),true,"the player votes after an error"); Game.GetWorldCongress=w; for i=#LOG,1,-1 do if LOG[i]:find("ERROR in Congress",1,true) then table.remove(LOG,i) end end
SEGMENT=nil; eq(HasChoices(),true,"no session"); none(); CHOICES=nil; GameInfo.Resources=res; P.GetResources=gr; P.GetTreasury=tre
for _,l in ipairs(LOG) do assert(not l:find("ERROR in",1,true),l) end
end
-- presets
send("SetSwitches",{target=0,keys="Research,Promote,Quiet"}); eq(shared.IsSwitchedOn(0,"Quiet"),true,"named on"); eq(shared.IsSwitchedOn(0,"Improve"),false,"others off"); eq(shared.Message,"Automatic cheats set.","message"); send("SetSwitches",{target=0,keys=""}); eq(shared.IsSwitchedOn(0,"Research"),false,"all off")
send("SetSwitches",{target=1,keys="Quiet"}); eq(shared.Ok,false,"only for oneself")
-- the window
local function text(i) return (i.Name or i.Text or i.Title)._text end
local function find(name,t) for _,b in ipairs(BUILT) do if b.name==name and text(b.inst)==t and not b.inst[b.inst.Button and "Button" or "Group"]._hidden then return b.inst end end error("no "..name.." '"..t.."'") end
local function pick(t) for _,b in ipairs(BUILT) do if b.name=="TileInstance" and b.inst.Name._text==t and not b.inst.Tile._hidden then Click(b.inst.Button); return end end error("no tile "..t) end
if Controls.Window._hidden then Click(Controls.LaunchButton) end
Click(find("TabInstance","Empire").Button); Click(find("FilterInstance","Automatic").Button)
pick("Presets"); Click(find("SecondaryInstance","The routine").Button); eq(shared.IsSwitchedOn(0,"Production"),true,"preset from the window"); eq(shared.IsSwitchedOn(0,"Gold"),false,"but no gold"); find("SecondaryInstance","Almost everything"); Click(find("SecondaryInstance","All off").Button); eq(shared.IsSwitchedOn(0,"Production"),false,"off again")
shared.Did={[0]={TURN..": 1 tiles improved or repaired"}}; pick("Recent actions"); assert(Controls.PickInfo._text:find("tiles improved",1,true)); shared.Did={[0]={}}; pick("Presets"); pick("Recent actions"); eq(Controls.PickInfo._text,"Nothing yet. Turn on an automatic cheat first.","empty list")
pick("Fewer windows"); Click(find("PrimaryInstance","Turn on").Button); eq(POPUPS,false,"from the window")
send("SetSwitches",{target=0,keys=""})
-- goal, a city left out and good spots in the window
pick("Goal"); Click(find("SecondaryInstance","Conquest").Button); eq(shared.GetGoal(0),"WAR","goal from the window"); Click(find("PrimaryInstance","No goal").Button); eq(shared.GetGoal(0),"NONE","and none again"); find("SecondaryInstance","What my leader is best at")
Click(find("TabInstance","City").Button); Click(find("FilterInstance","Manage").Button); pick("Leave to me"); Click(find("PrimaryInstance","Turn on").Button); eq(shared.IsCityLeftOut(0,5),true,"left out"); Click(find("PrimaryInstance","Turn off").Button); eq(shared.IsCityLeftOut(0,5),false,"and back")
GameInfo.Yields=setmetatable({YIELD_FOOD={Index=0},YIELD_PRODUCTION={Index=1}},getmetatable(GameInfo.Yields)); for _,p in ipairs(PLOTS) do p.GetYield=function() return p.x==5 and 5 or 1 end; p.res=-1; p.terr=p.x==3 and 2 or p.x==4 and 3 or 0 end; Players[1].city.GetX=function() return 1 end; P.GetResources=function() return {IsResourceVisible=function() return true end} end; PlayerManager.GetAlive=function() return {P,Players[1]} end; PlayersVisibility={[0]={IsRevealed=function() return true end}}
pick("Found a city"); MARKED=nil; Click(find("SecondaryInstance","Show good spots").Button); eq(MARKED,"5","the best one, far enough from the others"); eq(Controls.Window._hidden,true,"window out of the way"); Click(Controls.LaunchButton); Click(find("SecondaryInstance","Hide good spots").Button); eq(MARKED,nil,"gone")
-- the turn ends by itself, once nothing is left to do
do local ended=0; local AUTOEND,SENDED,SKIP,READY,CITYSHOT=true,false,false,nil,nil; EndTurnBlockingTypes.NO_ENDTURN_BLOCKING=0; local blocking=0
NotificationManager.GetFirstEndTurnBlocking=function() return blocking end; NotificationManager.FindType=function() return CITYSHOT end; NotificationTypes=NotificationTypes or {}; NotificationTypes.CITY_RANGE_ATTACK=77
UserConfiguration=UserConfiguration or {}; UserConfiguration.IsAutoEndTurn=function() return AUTOEND end; UserConfiguration.IsCityRangeAttackTurnBlocking=function() return true end
ActionTypes=ActionTypes or {}; ActionTypes.ACTION_ENDTURN=5; UI.RequestAction=function(a) eq(a,5,"ends the turn"); ended=ended+1; SENDED=true end; UI.HasSentTurnComplete=function() return SENDED end; UI.CanEndTurn=function() return true end; UI.SkipNextAutoEndTurn=function() return SKIP end
local gu=P.GetUnits; P.GetUnits=function(s) local u=gu(s); u.GetFirstReadyUnit=function() return READY end; return u end
local gc=Game.GetWorldCongress; local SESSION=false; Game.GetWorldCongress=function() return {IsInSession=function() return SESSION end} end
if not Controls.Window._hidden then Click(Controls.CloseButton) end; UI.SetInterfaceMode(InterfaceModeTypes.SELECTION); UI.DeselectAllCities()
local function wait(s) for i=1,s*2 do if AUTOUPDATE then AUTOUPDATE(0.5) end end end
local function begin() ended=0; SENDED=false; Events.LocalPlayerTurnEnd.fire(); turn() end
begin(); wait(10); eq(ended,0,"never without an automatic choice"); switch("Research",1); begin(); wait(2); eq(ended,0,"a moment to step in"); wait(2); eq(ended,1,"ended"); wait(10); eq(ended,1,"only once"); Events.LocalPlayerTurnEnd.fire(); eq(AUTOUPDATE,nil,"no more updates")
AUTOEND=false; begin(); wait(10); eq(ended,0,"not when the game's option is off"); AUTOEND=true
local function holds(name,on,off) begin(); on(); wait(10); eq(ended,0,"waits for "..name); off(); wait(4); eq(ended,1,"goes on after "..name) end
holds("a blocker",function() blocking=3 end,function() blocking=0 end); holds("a unit",function() READY={} end,function() READY=nil end); holds("a city that can shoot",function() CITYSHOT={IsDismissed=function() return false end} end,function() CITYSHOT=nil end)
holds("a popup",function() POPUPSTACK={{ID="GovernmentScreen"}} end,function() POPUPSTACK={} end); holds("a panel",function() PANELS["/InGame/TechTree"]={IsHidden=function() return false end} end,function() PANELS["/InGame/TechTree"]={IsHidden=function() return true end} end)
holds("the congress",function() SESSION=true end,function() SESSION=false end); holds("our window",function() Click(Controls.LaunchButton) end,function() Click(Controls.CloseButton) end); holds("a selected city",function() SELCITY=P.city end,function() SELCITY=nil end)
do local act=UnitManager.GetActivityType; local doing=2; UnitManager.GetActivityType=function() return doing end; local u={GetMovementMovesRemaining=function() return 3 end}; holds("a unit in the player's hand",function() SEL=u end,function() SEL=nil end); begin(); SEL=u; doing=6; wait(4); eq(ended,1,"not for one on its way"); SEL=nil; UnitManager.GetActivityType=act end
-- the game's own check stays out of it meanwhile
begin(); eq(AllowAutoEndTurn_Expansion(),false,"ended here, not by the game"); eq(ALLOWED,nil,"not even asked"); GameConfiguration.IsAnyMultiplayer,ALLOWED=(function(f) MULTI=f; return function() return true end end)(GameConfiguration.IsAnyMultiplayer),nil; eq(AllowAutoEndTurn_Expansion(),true,"as always with others"); GameConfiguration.IsAnyMultiplayer=MULTI
switch("Research",0); eq(AllowAutoEndTurn_Expansion(),true,"as always without automatic choices"); begin(); ended=0; switch("Research",1); eq(AllowAutoEndTurn_Expansion(),false,"switched on during a turn"); wait(4); eq(ended,1,"ends it too")
holds("another mode",function() UI.SetInterfaceMode(99) end,function() UI.SetInterfaceMode(InterfaceModeTypes.SELECTION) end); holds("the AI",function() AUTO.on=true end,function() AUTO.on=false end)
SKIP=true; begin(); wait(4); eq(ended,0,"the game wants a pause"); wait(3); eq(ended,1,"but only one"); SKIP=false; local can=UI.CanEndTurn; UI.CanEndTurn=function() return false end; begin(); wait(4); eq(ended,0,"not ready yet"); wait(3); eq(ended,1,"then like the game"); UI.CanEndTurn=can; UI.RequestAction=function() ended=ended+1 end; begin(); wait(60); eq(ended,3,"gives up when the turn does not end"); eq(AllowAutoEndTurn_Expansion(),true,"and leaves it to the game"); TURN=TURN+1
local stack=UIManager.GetPopupStack; UIManager.GetPopupStack=nil; begin(); wait(10); eq(ended,0,"left alone after an error"); eq(AllowAutoEndTurn_Expansion(),true,"the game decides"); TURN=TURN+1; UIManager.GetPopupStack=stack; for i=#LOG,1,-1 do if LOG[i]:find("ERROR in EndTurn",1,true) then table.remove(LOG,i) end end
switch("Research",0); AUTOEND=false; Events.LocalPlayerTurnEnd.fire(); P.GetUnits=gu; Game.GetWorldCongress=gc end
-- hotseat: two players take turns, with the game's own screen in between
do local from=#LOG; local look,human,active=ContextPtr.LookUpControl,HUMANS,Players[1].IsTurnActive; local up=false; MODE="HOTSEAT"; HUMANS={0,1}; AUTOEND=false; ExposedMembers.CheatStudio_IsHotseat=true
ContextPtr.LookUpControl=function(s,path) if path=="/InGame/PlayerChange" then return {IsHidden=function() return not up end} end return look(s,path) end
Players[1].IsTurnActive=function() return LOCAL==1 end; PANELS["/InGame/PlayerChange"]={IsHidden=function() return not up end}
eq(CheatStudio_IsAllowed(),true,"hotseat"); eq(CheatStudio_IsHandingOver(),false,"nobody waits")
-- the window does not outlive a turn
if Controls.Window._hidden then Click(Controls.LaunchButton) end; eq(Controls.Window._hidden,false,"open"); Events.LocalPlayerTurnEnd.fire(); eq(Controls.Window._hidden,true,"closed for the next one")
up=true; Click(Controls.LaunchButton); eq(Controls.Window._hidden,true,"not over the screen in between"); up=false
-- choices wait for the click
switch("Research",1); TURN=TURN+1; up=true; ASKED={}; Events.LocalPlayerTurnBegin.fire(); AUTOUPDATE(1); Events.GameCoreEventPublishComplete.fire(); eq(#ASKED,0,"waits for the player"); up=false; AUTOUPDATE(1); assert(#ASKED>0,"then chooses")
local mine=#shared.Did[0]; assert(mine>0,"remembered")
-- the next player: own switches, own list, own target
Events.LocalPlayerTurnEnd.fire(); LOCAL=1; shared.Did[1]=nil; ASKED={}; Events.LocalPlayerChanged.fire(1,0); Events.LocalPlayerTurnBegin.fire(); if AUTOUPDATE then AUTOUPDATE(1) end; Events.GameCoreEventPublishComplete.fire()
eq(#ASKED,0,"the switch of the other player does not count"); eq(#(shared.Did[1] or {}),0,"own list"); eq(#shared.Did[0],mine,"the other list is kept")
local sent=nil; local request=UI.RequestPlayerOperation; UI.RequestPlayerOperation=function(p,op,params) sent={p,params} end
local quick={}; for _,b in ipairs(BUILT) do if b.name=="DockTileInstance" then sent=nil; Click(b.inst.Button); if sent and (sent[2].target or sent[2].owner)~=nil then quick[#quick+1]=sent[2].target or sent[2].owner end end end; assert(#quick>5,"quick buttons"); for _,who in ipairs(quick) do eq(who,1,"quick buttons are for the second") end
Click(Controls.CloseButton); Click(Controls.LaunchButton); eq(Controls.Window._hidden,false,"opens for the second"); Click(find("TabInstance","Empire").Button); pick("Pick research"); Click(find("PrimaryInstance","Turn on").Button); eq(sent[1],1,"sent by the second"); eq(sent[2].target,1,"and for the second"); UI.RequestPlayerOperation=request
AUTO.on=false; Events.LocalPlayerTurnEnd.fire(); eq(Controls.Window._hidden,true,"closed again")
-- and back
LOCAL=0; TURN=TURN+1; ASKED={}; Events.LocalPlayerChanged.fire(0,1); Events.LocalPlayerTurnBegin.fire(); AUTOUPDATE(1); assert(#ASKED>0,"the first one's choices go on")
for i=from+1,#LOG do assert(not LOG[i]:find("ERROR in",1,true),LOG[i]) end
switch("Research",0); Events.LocalPlayerTurnEnd.fire(); Events.LocalPlayerTurnBegin.fire(); if AUTOUPDATE then AUTOUPDATE(1) end
MODE=nil; ExposedMembers.CheatStudio_IsHotseat=false; HUMANS=human; Players[1].IsTurnActive=active; ContextPtr.LookUpControl=look; PANELS["/InGame/PlayerChange"]=nil end
AUTOSHUTDOWN(); switch("Research",1); ASKED={}; Events.GameCoreEventPublishComplete.fire(); eq(#ASKED,0,"silent after shutdown"); switch("Research",0)
return CHECKED+pass
