-- Mock Civ VI environment. METHODS (names seen in the game's own Lua) and IDS come from the runner.
LOG = {}
local function log(s) LOG[#LOG+1] = s end
print = function(...) local t={...}; for i=1,#t do t[i]=tostring(t[i]) end; log(table.concat(t," ")) end
function include() end
function Event() local e=setmetatable({h={}},{__call=function(e,...) e.fire(...) end}); function e.Add(f) assert(type(f)=="function","Add needs function"); e.h[#e.h+1]=f end
  function e.Remove() end; function e.fire(...) for _,f in ipairs(e.h) do f(...) end end; return e end
local function lazy(mk) return setmetatable({}, {__index=function(t,k) local v=mk(k); rawset(t,k,v); return v end}) end
Events=lazy(Event); GameEvents=lazy(Event); LuaEvents=lazy(Event)
ExposedMembers={}

-- Controls
function NewControl(id, hidden)
  local c={_id=id,_hidden=hidden or false,_text="",_cb={}}
  local impl={
    SetHide=function(s,v) assert(type(v)=="boolean",id..":SetHide needs boolean"); s._hidden=v end, IsHidden=function(s) return s._hidden end,
    SetText=function(s,v) assert(type(v)=="string",id..":SetText needs string"); s._text=v end, GetText=function(s) return s._text end,
    SetToolTipString=function(s,v) assert(type(v)=="string") end,
    SetTexture=function(s,x,y,t) assert(type(x)=="number" and type(y)=="number" and t); s._tx,s._ty,s._tex=x,y,t end, SetAlpha=function(s,v) assert(type(v)=="number"); s._alpha=v end, SetScrollValue=function(s,v) assert(v>=0 and v<=1,"scroll out of range"); s._scroll=v end,
    SetDisabled=function(s,v) assert(type(v)=="boolean",id..":SetDisabled needs boolean"); s._disabled=v end,
    SetOffsetVal=function(s,x,y) assert(type(x)=="number" and type(y)=="number"); s._x,s._y=x,y end,
    ChangeParent=function(s,p) assert(p,id..":ChangeParent needs a parent") end,
    RegisterCallback=function(s,e,f) assert(e~=nil and type(f)=="function"); s._cb[e]=f end,
    RegisterStringChangedCallback=function(s,f) assert(type(f)=="function"); s._changed=f end,
    ClearString=function(s) s._text=""; if s._changed then s._changed(s) end end,
    SetFontSize=function(s,v) assert(type(v)=="number"); s._font=v end, GetSizeY=function(s) local f=s._font or 12; return s._h or math.ceil(#s._text*5.5*f/12/90)*f end,
    GetSizeX=function(s) return s._w or #s._text*6 end, SetSizeX=function(s,v) assert(type(v)=="number"); s._w=v end, GetParent=function() return NewControl("parent") end, SetCheck=function(s,v) assert(type(v)=="boolean"); s._check=v end, RegisterCheckHandler=function(s,f) assert(type(f)=="function"); s._onCheck=f end, SetSizeY=function(s,v) s._h=v end, AddChildAtIndex=function(s,c,i) assert(c and i); s._kids=(s._kids or 0)+1 end, GetButton=function(s) s._btn=s._btn or NewControl(id..".btn"); return s._btn end,
    BuildEntry=function(s,n,inst) assert(n=="InstanceOne"); inst.Button=NewControl("entry"); s._entries=s._entries or {}; table.insert(s._entries,inst) end,
    ClearEntries=function(s) s._entries={} end,
  }
  return setmetatable(c,{__index=function(t,k)
    if impl[k] then return impl[k] end
    if string.sub(k,1,1)=='_' then return nil end
    assert(METHODS[k], "control method not used anywhere in game code: "..tostring(k)); return function() end end})
end
function Click(c) assert(not c._disabled, c._id.." is disabled"); c._cb[1](c) end
Controls=setmetatable({}, {__index=function(t,k) assert(IDS[k]~=nil,"no such control ID in XML: "..tostring(k)); local c=NewControl(k,IDS[k]); rawset(t,k,c); return c end})
BUILT={}
ContextPtr={ _hidden=true, SetHide=function(s,v) assert(type(v)=="boolean"); s._hidden=v end, IsHidden=function(s) return s._hidden end, BuildInstanceForControl=function(s,name,inst,parent) assert(INSTANCES[name],"no instance "..name); assert(parent)
    for id,h in pairs(INSTANCES[name]) do inst[id]=NewControl(name.."."..id,h) end
    setmetatable(inst,{__index=function(_,k) if k~="Name" and k~="Text" and k~="Title" and k~="Button" then error("no "..tostring(k).." in "..name) end end})
    BUILT[#BUILT+1]={name=name,inst=inst,parent=parent._id} end,
  SetUpdate=function(s,f) assert(type(f)=="function"); UPDATE=f end, ClearUpdate=function() UPDATE=nil end, SetInputHandler=function(s,f) INPUT=f end, SetShutdown=function(s,f) SHUTDOWN=f end, SetInitHandler=function(s,f) INIT=f end, LookUpControl=function(_,p) return NewControl(p) end }

-- Enums and database
Mouse={eLClick=1,eRClick=4,eMouseEnter=2,eMouseExit=3}; Keys={VK_ESCAPE=27}; KeyEvents={KeyUp=5}; MouseEvents={LButtonUp=6,LButtonDown=8}; Drag={eDrag=1,eDrop=2,eDown=3}; MOUSE={0,0}; UIManager={GetMousePos=function() return MOUSE[1],MOUSE[2] end,GetScreenSizeVal=function() return 1920,1080 end}
MilitaryFormationTypes={STANDARD_FORMATION=0,CORPS_FORMATION=1,ARMY_FORMATION=2}
DefenseTypes={DISTRICT_GARRISON=0,DISTRICT_OUTER=1}; PlayerOperations={EXECUTE_SCRIPT=99}
InterfaceModeTypes={SELECTION=1,WB_SELECT_PLOT=2,CINEMATIC=3}; RouteTypes={NONE=-1}
local function U(i,t,d,f,x) local r={Index=i,UnitType=t,Name=t:sub(6),Domain=d,FormationClass=f,Combat=20,RangedCombat=0,Bombard=0,BaseMoves=2,SpreadCharges=0,ReligiousHealCharges=0,ReligiousStrength=0,MakeTradeRoute=false,Spy=false}
  for k,v in pairs(x or {}) do r[k]=v end; return r end
local function Table(rows,key) local m={}; for _,r in ipairs(rows) do m[r[key]]=r; if r.Index then m[r.Index]=r end end
  return setmetatable(m,{__call=function() local i=0; return function() i=i+1; return rows[i] end end}) end
local LAND,CIV="FORMATION_CLASS_LAND_COMBAT","FORMATION_CLASS_CIVILIAN"
GameInfo={ Units_XP2={}, Governors={},
 Units=Table({U(0,"UNIT_WARRIOR","DOMAIN_LAND",LAND),U(1,"UNIT_GALLEY","DOMAIN_SEA","FORMATION_CLASS_NAVAL",{PrereqTech="TECH_CURRENCY"}),
  U(6,"UNIT_SETTLER","DOMAIN_LAND",CIV,{FoundCity=true,Combat=0}),U(2,"UNIT_BUILDER","DOMAIN_LAND",CIV,{BuildCharges=3}),U(3,"UNIT_BOMBER","DOMAIN_AIR","FORMATION_CLASS_AIR",{PrereqTech="TECH_FUTURE"}),
  U(4,"UNIT_MISSIONARY","DOMAIN_LAND",CIV,{SpreadCharges=3,TrackReligion=true}),U(5,"UNIT_GREAT_GENERAL","DOMAIN_LAND",CIV)},"UnitType"),
 GreatPersonClasses=Table({{Index=0,GreatPersonClassType="G",Name="Great General",UnitType="UNIT_GREAT_GENERAL"}},"GreatPersonClassType"),
 Resources=Table({{Index=0,ResourceType="RESOURCE_IRON",Name="Iron",ResourceClassType="RESOURCECLASS_STRATEGIC",SeaFrequency=0,Frequency=1,PrereqTech="TECH_CURRENCY"},
  {Index=1,ResourceType="RESOURCE_FISH",Name="Fish",ResourceClassType="RESOURCECLASS_BONUS",SeaFrequency=5,Frequency=0},
  {Index=2,ResourceType="RESOURCE_ANTIQUITY_SITE",Name="Site",ResourceClassType="RESOURCECLASS_ARTIFACT",SeaFrequency=0,Frequency=0}},"ResourceType"),
 UnitReplaces=Table({},"CivUniqueUnitType"), Eras=Table({{Index=0,EraType="A",Name="Ancient",ChronologyIndex=1},{Index=1,EraType="B",Name="Classical",ChronologyIndex=2},{Index=2,EraType="C",Name="Future",ChronologyIndex=3}},"EraType"),
 Technologies=Table({{Index=7,TechnologyType="TECH_POTTERY",Name="Pottery",EraType="A",Cost=25,Repeatable=false},{Index=8,TechnologyType="TECH_WRITING",Name="Writing",EraType="A",Cost=50,Repeatable=false},
  {Index=9,TechnologyType="TECH_CURRENCY",Name="Currency",EraType="B",Cost=120,Repeatable=false},{Index=10,TechnologyType="TECH_FUTURE",Name="Future Tech",EraType="C",Cost=999,Repeatable=true},{Index=11,TechnologyType="TECH_INDUSTRIALIZATION",Name="Industrialization",EraType="C",Cost=700,Repeatable=false}},"TechnologyType"),
 TechnologyPrereqs=Table({{Technology="TECH_WRITING",PrereqTech="TECH_POTTERY"},{Technology="TECH_CURRENCY",PrereqTech="TECH_WRITING"}},"Technology"),
 Civics=Table({{Index=3,CivicType="CIVIC_LAWS",Name="Code of Laws",EraType="A",Cost=20,Repeatable=false}},"CivicType"), CivicPrereqs=Table({},"Civic"),
 Districts=Table({{Index=0,DistrictType="DISTRICT_CITY_CENTER",Name="City Center",CityCenter=true,HitPoints=200,RequiresPlacement=false},{Index=1,DistrictType="DISTRICT_CAMPUS",Name="Campus",HitPoints=0,RequiresPlacement=true,OnePerCity=true},
  {Index=2,DistrictType="DISTRICT_SEOWON",Name="Seowon",HitPoints=0,RequiresPlacement=true,OnePerCity=true},{Index=3,DistrictType="DISTRICT_HARBOR",Name="Harbor",HitPoints=100,RequiresPlacement=true,OnePerCity=true,Coast=true},
  {Index=6,DistrictType="DISTRICT_INDUSTRIAL_ZONE",Name="Industrial Zone",HitPoints=0,RequiresPlacement=true},{Index=7,DistrictType="DISTRICT_HANSA",Name="Hansa",HitPoints=0,RequiresPlacement=true},{Index=4,DistrictType="DISTRICT_CANAL",Name="Canal",RequiresPlacement=true},{Index=5,DistrictType="DISTRICT_MBANZA",Name="Mbanza",HitPoints=0,RequiresPlacement=true}},"DistrictType"),
 District_RequiredFeatures=Table({{DistrictType="DISTRICT_MBANZA",FeatureType="FEATURE_FOREST"}},"DistrictType"),
 Governments=Table({{Index=1,Hash=901,Name="Democracy",PrereqCivic=nil,GovernmentType="G2",Tier="Tier1",PrereqTech="TECH_FUTURE"},{Index=0,Hash=900,Name="Monarchy",InherentBonusDesc="Bonus.",GovernmentType="G1",Tier="Tier1",PrereqTech="TECH_CURRENCY"}},"GovernmentType"),
 DistrictReplaces=Table({{CivUniqueDistrictType="DISTRICT_HANSA",ReplacesDistrictType="DISTRICT_INDUSTRIAL_ZONE"},{CivUniqueDistrictType="DISTRICT_SEOWON",ReplacesDistrictType="DISTRICT_CAMPUS"}},"CivUniqueDistrictType"),
 Buildings=Table({{Index=0,BuildingType="BUILDING_PALACE",Name="Palace"},{Index=1,BuildingType="BUILDING_LIBRARY",Name="Library",PrereqTech="TECH_CURRENCY",PrereqDistrict="DISTRICT_CAMPUS"},
  {Index=8,BuildingType="BUILDING_WORKSHOP",Name="Workshop",PrereqDistrict="DISTRICT_INDUSTRIAL_ZONE"},{Index=2,BuildingType="BUILDING_MONUMENT",Name="Monument",PrereqDistrict="DISTRICT_CITY_CENTER"},{Index=3,BuildingType="BUILDING_ORACLE",Name="Oracle",IsWonder=true,PrereqTech="TECH_FUTURE"},{Index=5,BuildingType="BUILDING_WAT",Name="Wat",PurchaseYield="YIELD_FAITH",PrereqDistrict="DISTRICT_CAMPUS"},{Index=7,BuildingType="BUILDING_POWER_PLANT",Name="Nuclear Power Plant",PrereqDistrict="DISTRICT_CAMPUS"},{Index=6,BuildingType="BUILDING_GOV",Name="Gov Hall",GovernmentTierRequirement="Tier1"},
  {Index=4,BuildingType="BUILDING_LIGHTHOUSE",Name="Great Lighthouse",IsWonder=true}},"BuildingType"),
 Building_ValidTerrains=Table({{BuildingType="BUILDING_LIGHTHOUSE",TerrainType="TERRAIN_COAST"}},"BuildingType"),
 Terrains=Table({{Index=0,TerrainType="TERRAIN_GRASS",Name="Grassland",Water=false,Mountain=false},{Index=1,TerrainType="TERRAIN_DESERT",Name="Desert",Water=false,Mountain=false},
  {Index=2,TerrainType="TERRAIN_COAST",Name="Coast",Water=true,Mountain=false},{Index=3,TerrainType="TERRAIN_MOUNTAIN",Name="Mountain",Water=false,Mountain=true}},"TerrainType"),
 Features=Table({{Index=0,FeatureType="FEATURE_FOREST",Name="Woods"},{Index=1,FeatureType="FEATURE_FLOODPLAINS",Name="Floodplains",RequiresRiver=true},
  {Index=2,FeatureType="FEATURE_VOLCANO",Name="Volcano"},{Index=3,FeatureType="FEATURE_EVEREST",Name="Everest",NaturalWonder=true}},"FeatureType"),
 Feature_ValidTerrains=Table({{FeatureType="FEATURE_FOREST",TerrainType="TERRAIN_GRASS"},{FeatureType="FEATURE_FLOODPLAINS",TerrainType="TERRAIN_DESERT"}},"FeatureType"),
 Improvements=Table({{Index=0,ImprovementType="IMPROVEMENT_FARM",Name="Farm",Icon="ICON_IMPROVEMENT_FARM"},{Index=2,ImprovementType="IMPROVEMENT_AIRSTRIP",Name="Airstrip",Icon="ICON_IMPROVEMENT_AIRSTRIP",PrereqTech="TECH_FUTURE"},{Index=1,ImprovementType="IMPROVEMENT_BARBARIAN_CAMP",Name="Camp",BarbarianCamp=true},{Index=3,ImprovementType="IMPROVEMENT_GOODY_HUT",Name="Tribal Village",Goody=true}},"ImprovementType"),
 Routes=Table({{Index=0,RouteType="ROUTE_ANCIENT_ROAD",Name="Ancient Road"},{Index=1,RouteType="ROUTE_CLASSICAL",Name="Classical Road",PrereqEra="B"},{Index=2,RouteType="ROUTE_RAILROAD",Name="Railroad"}},"RouteType"), Routes_XP2=Table({{RouteType="ROUTE_RAILROAD",PrereqTech="TECH_FUTURE"}},"RouteType") }
-- TEXT holds the real English texts. A tag without a text is an error.
Locale={Lookup=function(s,...) assert(type(s)=="string"); if s:sub(1,4)~="LOC_" then return s end
  local t=TEXT[s]; assert(t,"no text for "..s); local args={...}
  return (t:gsub("{(%d)_%w+}",function(n) local v=args[tonumber(n)]; assert(type(v)=="string" or (v~=nil and s:sub(1,15)~="LOC_CHEATSTUDIO"),s.." needs argument "..n); return tostring(v) end)) end,ToLower=string.lower,Compare=function(a,b) if a<b then return -1 elseif a>b then return 1 end return 0 end}
IconManager={FindIconAtlas=function(s,n,z) assert(type(n)=="string"); if (n:find("OPERATION_SPY_",1,true) and z~=40) or (n:find("ICON_CIVILOPEDIA_",1,true) and z~=32) then return 0,0,"" end return 0,0,"sheet" end}

-- World: plots by x. 1=city 2=land 3=water 4=mountain 5=land 6=foreign land 7=land far from the city
local function Plot(x,o) local p={x=x,o=o,res=-1,feat=-1,imp=-1,route=-1,terr=o.water and 2 or (o.imp and 3 or 0),dist=o.city and 0 or -1,wonder=-1}
  function p:GetX() return x end function p:GetY() return 0 end function p:GetIndex() return x end function p:GetOwner() return o.owner or 0 end function p:SetOwner(id,city) assert(city==5); if not REFUSE then o.owner=id end end
  function p:IsCity() return o.city or false end function p:IsWater() return o.water or p.terr==2 end function p:IsLake() return p.lake==true end function p:IsWOfCliff() return p.cliffW==true end function p:IsNWOfCliff() return p.cliffNW==true end function p:IsNEOfCliff() return p.cliffNE==true end function p:IsImpassable() return o.imp or false end
  function p:IsMountain() return o.imp or false end function p:IsCoastalLand() return o.coast or false end function p:IsNaturalWonder() return false end function p:IsRiver() return p.river==true end
  function p:GetDistrictType() return p.dist end function p:GetWonderType() return p.wonder end function p:GetImprovementType() return p.imp end
  function p:GetFeatureType() return p.feat end function p:GetResourceType() return p.res end function p:GetRouteType() return p.route end function p:GetTerrainType() return p.terr end return p end
PLOTS={Plot(1,{city=true,coast=true}),Plot(2,{}),Plot(3,{water=true}),Plot(4,{imp=true}),Plot(5,{}),Plot(6,{owner=1}),Plot(7,{})}
-- plot 3 sits next to the city, so distance 2 is fine there
Map={GetNeighborPlots=function(x,y,r) assert(r>=1 and r<=12); local n={}; for _,p in ipairs(PLOTS) do if math.abs(p.x-x)<=r then n[#n+1]=p end end return n end,GetPlot=function(x) return PLOTS[x] end,GetPlotByIndex=function(i) return PLOTS[i] end,GetPlotDistance=function(a,b,c,d) assert(d); return math.abs(a-c) end}
local function Members(list) return function() local i=0; return function() i=i+1; if list[i] then return i,list[i] end end end end
local nextID=100
local function NewUnit(owner,t,x) nextID=nextID+1; local u={id=nextID,t=t,x=x,dmg=40,form=0,owner=owner,rel=-1,xp=5}
  function u:GetID() return u.id end function u:GetOwner() return owner end function u:GetX() return u.x end function u:GetY() return 0 end
  function u:GetType() return GameInfo.Units[t].Index end u.GetUnitType=u.GetType function u:GetName() return t end
  function u:SetDamage(d) u.dmg=d end function u:GetDamage() return u.dmg end function u:GetMaxDamage() return 100 end
  function u:SetMilitaryFormation(f) assert(f); u.form=f end function u:GetMilitaryFormation() return u.form end
  u.moves=2 function u:GetMovementMovesRemaining() return u.moves end function u:GetMaxMoves() return 2 end
  -- ZOC: the marker stays through RestoreMovement, as in the game. RestoreMovementToFormation clears it.
  function u:HasMovedIntoZOC() return u.zoc==true end
  function u:GetExperience() return {GetExperienceForNextLevel=function() return 15 end,GetExperiencePoints=function() return u.xp end,ChangeExperience=function(_,n) u.xp=u.xp+n end,HasPromotion=function(_,i) assert(type(i)=="number"); return u.promo==i end,SetPromotion=function(_,i) if not REFUSE then u.promo=i end end,SetVeteranName=function(_,n) assert(type(n)=="string"); u.title=n end} end
  u.spread=1 function u:GetSpreadCharges() return u.spread end function u:GetActionCharges() return u.acts or 0 end function u:ChangeActionCharges(n) u.acts=u.acts+n end
  function u:GetReligion() return {SetReligionType=function(_,r) u.rel=r end,GetReligionType=function() return u.rel end,ChangeSpreadCharges=function(_,n) u.spread=u.spread+n end} end return u end
Players={}
local function MakePlayer(id) local p={units={},gold=50,faith=0,favor=0,env=0,gov=0,era=0,res={},religion=-1,tech=3,pop=4,garrison=50,loyalty=60,boosts={},pillB={},pillD={},techs={},civics={},gpp={},blds={},dists={[0]=true}}; Players[id]=p
  local city={GetID=function() return 5 end,GetOwner=function() return id end,GetX=function() return 1 end,GetY=function() return 0 end,GetName=function() return "Rome" end,GetPopulation=function() return p.pop end,
    ChangePopulation=function(_,n) p.pop=p.pop+n end,ChangeLoyalty=function(_,n) assert(type(n)=="number"); p.loyal=true; p.loyalty=math.max(0,math.min(100,p.loyalty+n)) end,GetCulturalIdentity=function() return {GetLoyalty=function() return p.loyalty end,GetMaxLoyalty=function() return 100 end} end,
    GetBuildQueue=function() return {FinishProgress=function() p.built=true end,
      CreateIncompleteBuilding=function(_,i,a,b) if b then assert(b==100); PLOTS[a].wonder=i else assert(a==100) end; p.blds[i]=true end,
      CreateIncompleteDistrict=function(_,i,plot,pc) assert(pc==100); p.dists[i]=true; PLOTS[plot].dist=i end,
      RemoveBuilding=function() end,RemoveDistrict=function() end} end,
    GetBuildings=function() return {HasBuilding=function(_,i) assert(i); return p.blds[i]==true end,RemoveBuilding=function(_,i) p.blds[i]=nil end,IsPillaged=function(_,i) return p.pillB[i]==true end,SetPillaged=function(_,i,v) assert(p.blds[i] and type(v)=="boolean"); p.pillB[i]=v end} end,
    GetDistricts=function() return {GetDistrictAtLocation=function(_,x) if PLOTS[x].dist<0 then return nil end return {SetDamage=function(_,t,v) assert(t); if x==1 then p.garrison=v else p.outpost=v end end,IsComplete=function() return UNDONE~=x end,IsPillaged=function() return p.pillD[x]==true end,SetPillaged=function(_,v) assert(type(v)=="boolean"); p.pillD[x]=v end} end,
      HasDistrict=function(_,i) assert(i); return p.dists[i]==true end,RemoveDistrict=function(_,i) p.dists[i]=nil end} end}
  p.city=city
  function p:GetID() return id end p.props={} function p:SetProperty(k,v) assert(type(k)=="string" and v~=nil); p.props[k]=v end function p:GetProperty(k) return p.props[k] end
  function p:GetUnits() return {Members=function() return Members(p.units)() end} end
  function p:GetCities() return {FindID=function(_,i) return i==5 and not p.gone and city or nil end,GetCapitalCity=function() if p.nocap then return nil end return p.capital or city end,Members=Members({city})} end
  function p:GetTreasury() return {ChangeGoldBalance=function(_,n) p.gold=p.gold+n end,GetGoldBalance=function() return p.gold end} end
  function p:GetReligion() return {ChangeFaithBalance=function(_,n) p.faith=p.faith+n end,GetFaithBalance=function() return p.faith end,GetReligionTypeCreated=function() return p.religion end,GetReligionInMajorityOfCities=function() return -1 end} end
  p.met,p.war,p.ally,p.deleg={},{},{},{}
  local diplo={ChangeFavor=function(_,n) p.favor=p.favor+n end,HasMet=function(_,o) return p.met[o]==true end,SetHasMet=function(_,o) p.met[o]=true; Players[o].met[id]=true end,
    IsAtWarWith=function(_,o) return p.war[o]==true end,DeclareWarOn=function(_,o,w,f) assert(w==7 and f==true); p.war[o]=true; Players[o].war[id]=true end,
    GetAtWarChangeTurn=function() return BEGAN end,MakePeaceWith=function(_,o) if STUBBORN then return end p.war[o]=nil; Players[o].war[id]=nil end,HasAllied=function(_,o) return p.ally[o]==true end,SetHasAllied=function(_,o,v) assert(type(v)=="boolean"); p.ally[o]=v end,
    HasDelegationAt=function(_,o) return p.deleg[o]==true end,SetHasDelegationAt=function(_,o,v) p.deleg[o]=v end,RecheckVisibilityOnAll=function() end}
  function p:GetDiplomacy() return diplo end function p:IsAlive() return not p.dead end function p:IsMajor() return id<2 end
  function p:GetDiplomaticAI() return {GetDiplomaticModifiers=function() return {{Score=9,Text="a"},{Score=-3,Text="b"}} end,GetDiplomaticStateIndex=function() return 2 end} end function p:GetFavor() return p.favor end
  function p:GetInfluence() return {ChangeTokensToGive=function(_,n) p.env=p.env+n end,GetTokensToGive=function() return p.env end} end
  function p:GetGovernors() return {ChangeGovernorPoints=function(_,n) p.gov=p.gov+n end,GetGovernorPoints=function() return p.gov end,GetGovernorPointsSpent=function() return 0 end} end
  function p:GetResources() return {ChangeResourceAmount=function(_,i,n) p.res[i]=(p.res[i] or 0)+n end} end
  function p:GetGreatPeoplePoints() return {ChangePointsTotal=function(_,i,n) p.gpp[i]=(p.gpp[i] or 0)+n end,GetPointsTotal=function(_,i) return p.gpp[i] or 0 end} end
  function p:GetTechs() return {HasBoostBeenTriggered=function(_,i) return p.boosts[i]==true end,TriggerBoost=function(_,i,n) assert(n==1); p.boosts[i]=true end,HasTech=function(_,i) return p.techs[i]==true end,SetTech=function(_,i,v) assert(type(v)=="boolean"); p.techs[i]=v end,
    GetResearchingTech=function() return 7 end,GetResearchCost=function() return 25 end,GetResearchProgress=function() return p.tech end,ChangeCurrentResearchProgress=function(_,n) p.tech=p.tech+n end} end
  function p:GetCulture() return {HasCivic=function(_,i) return p.civics[i]==true end,SetCivic=function(_,i,v) assert(type(v)=="boolean"); p.civics[i]=v end,GetProgressingCivic=function() return -1 end} end
end; MakePlayer(0); MakePlayer(1); MakePlayer(2); MakePlayer(3); WarTypes={FORMAL_WAR=7}; BEGAN=40; GlobalParameters={DIPLOMACY_WAR_MIN_TURNS=10,PLOT_INFLUENCE_MAX_ACQUIRE_DISTANCE=5}; GameInfo.DiplomaticStates={[2]={Name="Friendly"}}
Units={GetUnitsInPlot=function(pl) local r={}; for i=0,1 do for _,u in ipairs(Players[i].units) do if u.x==pl.x then r[#r+1]=u end end end return r end}
UnitManager={GetUnit=function(o,id) for _,u in ipairs(Players[o].units) do if u.id==id then return u end end end,
 -- CLOSED: the game refuses the tile, FULL: its neighbours too. It then leaves the unit off the map, as seen in the real game.
 InitUnit=function(o,t,x) table.insert(Players[o].units,NewUnit(o,t,CLOSED and -9999 or x)) end, InitUnitValidAdjacentHex=function(o,t,x) table.insert(Players[o].units,NewUnit(o,t,FULL and -9999 or 9)) end,
 RestoreMovement=function(u) u.moved=true; RESTORES=(RESTORES or 0)+1; assert(RESTORES<5000,"restoring never ends"); u.moves=GIVES or 2; Events.UnitMovementPointsChanged.fire(u.owner,u.id) end,RestoreMovementToFormation=function(u) u.zoc=false end,RestoreUnitAttacks=function(u) u.attacks=1 end,ChangeMovesRemaining=function(u,n) u.extra=(u.extra or 0)+n; if not CLAMP then u.moves=u.moves+n end; Events.UnitMovementPointsChanged.fire(u.owner,u.id) end,
 Kill=function(u) for i,v in ipairs(Players[u.owner].units) do if v==u then table.remove(Players[u.owner].units,i) return end end end}
ResourceBuilder={SetResourceType=function(p,r,n) p.res=r end}
AreaBuilder={Recalculate=function() AREAS=(AREAS or 0)+1; for _,p in ipairs(PLOTS) do p.lake=p.terr==2 and not p.o.water end end}; TerrainManager={GetCoastalLowlandType=function(p) return p.low or -1 end}; DirectionTypes={DIRECTION_WEST=-1,DIRECTION_NORTHWEST=-20,DIRECTION_NORTHEAST=20}; Map.GetAdjacentPlot=function(x,y,d) assert(d); return PLOTS[x+d] end
TerrainBuilder={SetWOfCliff=function(p,v) p.cliffW=v end,SetNWOfCliff=function(p,v) p.cliffNW=v end,SetNEOfCliff=function(p,v) p.cliffNE=v end,SetFeatureType=function(p,i) p.feat=i end,SetTerrainType=function(p,i) p.terr=i end}
ImprovementBuilder={CanHaveImprovement=function(p) return p.feat==-1 end,SetImprovementType=function(p,i,o) p.imp=i; p.impOwner=o end,SetImprovementPillaged=function(p,v) p.pill=v end}
RouteBuilder={SetRouteType=function(p,i) assert(i); p.route=i end}
PlayersVisibility={[0]={RevealAllPlots=function() REVEALED=true end,IsRevealed=function(_,i) assert(type(i)=="number"); return i~=HIDDEN end}}
PlayerManager={GetAliveIDs=function() return {0,1,2,3} end,GetAliveMajorIDs=function() return {0,1} end,GetAliveMinorIDs=function() return {2,3} end}
PlayerConfigurations={}; for i,n in pairs({[0]="Rome",[1]="Egypt",[2]="Geneva",[3]="FREE_CITIES"}) do PlayerConfigurations[i]={GetCivilizationShortDescription=function() return n end,GetLeaderTypeName=function() return "LEADER_"..n end,GetCivilizationTypeName=function() return "CIVILIZATION_"..n end} end
PlayerTypes={OBSERVER=1000}; OBS=0; PlayerManager.SetLocalObserverTo=function(i) OBS=i end
CityManager={TransferCityToFreeCities=function() Players[0].gone="free" end}; Cities={DestroyCity=function(c) Players[c:GetOwner()].gone="razed" end}
ERA=1; Game={GetCurrentGameTurn=function() return 60 end,GetLocalObserver=function() return OBS end,GetLocalPlayer=function() return LOCAL end,GetEras=function() return {GetCurrentEra=function() return ERA end,ChangePlayerEraScore=function(_,p,n) Players[p].era=Players[p].era+n end,GetPlayerCurrentScore=function(_,p) return Players[p].era end} end}
CONFIG={}; GameConfiguration={SetValue=function(k,v) CONFIG[k]=v end,GetValue=function(k) return CONFIG[k] end,IsAnyMultiplayer=function() return MODE~=nil end,IsLANMultiplayer=function() return MODE=="LAN" end,IsHotseat=function() return MODE=="HOTSEAT" end,GetHumanPlayerIDs=function() return HUMANS end}; HUMANS={0}
-- SLOWSAVE: the save is not done yet, NOSAVE: saving fails
LOCAL=0; SAVES={}; SaveLocations={LOCAL_STORAGE=1}; Network={GetGameConfigurationSaveType=function() return 1 end,SaveGame=function(s) assert(s.Name and s.Location and s.Type and not NOSAVE,"save"); SAVES[#SAVES+1]=s.Name; if not SLOWSAVE then Events.SaveComplete.fire() end end}
AUTO={}; AutoplayManager={SetTurns=function(n) AUTO.turns=n end,SetReturnAsPlayer=function(p) AUTO.back=p end,SetObserveAsPlayer=function(p) AUTO.see=p end,SetActive=function(v) AUTO.on=v; LOCAL=v and -1 or 0 end}
Input={GetActionId=function(n) return n end}
local mode=1
UI={GetColorValueFromHexLiteral=function(v) return v end,PlaySound=function() end,GetInterfaceMode=function() return mode end,SetInterfaceMode=function(m) local o=mode; mode=m; Events.InterfaceModeChanged.fire(o,m) end,
 DeselectAllUnits=function() SEL=nil end,DeselectAllCities=function() SELCITY=nil end,GetHeadSelectedUnit=function() return SEL end,GetHeadSelectedCity=function() return SELCITY end,
 RequestPlayerOperation=function(p,op,params) assert(op==99); GameEvents[params.OnStart].fire(p,params); Events.GameCoreEventPublishComplete.fire() end}

-- Disasters. The game wants an index for the event, and the type of the river or volcano.
local function E(i,t,n,op,x) local r={Index=i,RandomEventType="RANDOM_EVENT_"..t,Name=n,EffectOperatorType=op,IconSmall="ClimateEventStat_X"}; for k,v in pairs(x or {}) do r[k]=v end; return r end
GameInfo.RandomEvents=Table({E(0,"FLOOD_MAJOR","Major Flood","FLOODPLAIN"),E(1,"VESUVIUS","Eruption","FEATURE",{NaturalWonder="FEATURE_EVEREST"}),E(2,"VOLCANO","Eruption","VOLCANO"),E(3,"TORNADO","Tornado","STORM"),
 E(4,"NUCLEAR","Meltdown","NUCLEAR_ACCIDENT",{IconSmall="ICON_NOTIFICATION_NUCLEAR"}),E(5,"SEA_LEVEL_RISE1","Phase I","SEA_LEVEL"),E(6,"FOREST_FIRE_TRIGGERED","Forest Fire","FIRE"),E(7,"JUNGLE_FIRE","Forest Fire","FIRE"),E(8,"FOREST_FIRE","Forest Fire","FIRE"),E(9,"SOLAR_FLARE","Solar Flare","SOLAR_FLARE")},"RandomEventType")
GameInfo.RandomEvent_Terrains=Table({{RandomEventType="RANDOM_EVENT_TORNADO",TerrainType="TERRAIN_GRASS"}},"RandomEventType")
GameInfo.RandomEvent_Features=Table({{RandomEventType="RANDOM_EVENT_FOREST_FIRE",FeatureType="FEATURE_FOREST"}},"RandomEventType")
GameInfo.NamedVolcanoes={[31]={}}; GameInfo.NamedRivers={[21]={},[22]={}}
MapFeatureManager={GetVolcanoType=function(p) assert(p.feat==2); return 31 end}
RiverManager={GetRiverForFloodplain=function(x,y) assert(y); return PLOTS[x].feat==1 and 22 or -1 end}
Game.GetFalloutManager=function() return {GetReactorCount=function() return 1 end,GetReactorByIndex=function(_,i) assert(i==0); return {Owner=0,CityID=5,PlotIndex=2} end} end
STRUCK={}; GameRandomEvents={ApplyEvent=function(e) assert(type(e.EventType)=="number" and type(e.Location)=="number"); STRUCK[#STRUCK+1]=e end,GetCurrentTurnEventAtPlot=function() return nil end}
Map.GetPlotCount=function() return 8 end
-- The highlight and the camera. MARKED is nil while nothing is highlighted.
UILens={CreateLensLayerHash=function(n) assert(n=="Hex_Coloring_Placement"); return 77 end,ToggleLayerOn=function(l) assert(l==77) end,ToggleLayerOff=function(l) assert(l==77) end,ClearLayerHexes=function(l) assert(l==77); MARKED=nil end,SetLayerHexesArea=function(l,p,t) assert(l==77 and p==0); MARKED=table.concat(t,",") end}
CAMERA=2; UI.GetMapLookAtWorldTarget=function() return CAMERA*10,0 end; UI.GetPlotCoordFromWorld=function(x,y) assert(y); return x/10,0 end; UI.LookAtPlot=function(x,y) assert(y); CAMERA=x end
UI.SelectUnit=function(u) assert(SEL==nil,"two units selected"); SEL=u end
NOW=100; os={clock=function() return NOW end,time=os and os.time}; ActivityTypes={ACTIVITY_AWAKE=1,ACTIVITY_SLEEP=2,ACTIVITY_HEAL=3,ACTIVITY_HOLD=4,ACTIVITY_SENTRY=5,ACTIVITY_OPERATION=6}; UnitManager.GetActivityType=function(u) return u.asleep and 2 or 1 end
function SETTLE() if UPDATE then UPDATE(0.15) end end
Map.IsPlot=function(i) return PLOTS[i]~=nil end
UnitOperationTypes=UnitOperationTypes or {}; UnitOperationTypes.PARAM_X="x"; UnitOperationTypes.PARAM_Y="y"; UnitOperationTypes.PARAM_MODIFIERS="m"; UnitOperationTypes.MOVE_TO="move"
UnitOperationMoveModifiers={MOVE_IGNORE_UNEXPLORED_DESTINATION=8,ATTACK=1}
UnitManager.GetQueuedDestination=function(u) return u.queued end
UnitManager.CanStartOperation=function(u,op,_,p) return false end
-- Walks as far as the moves go, one tile costs LEG of them
ORDERS=0; UnitManager.RequestOperation=function(u,op,p) assert(op=="move" and p.m==8 and p.x and p.y); ORDERS=ORDERS+1; local n=u.stuck and 0 or math.min(math.floor(u.moves/LEG),p.x-u.x); u.x=u.x+n; u.moves=u.moves-n*LEG; u.queued=u.x~=p.x and p.x or nil; Events.UnitMovementPointsChanged.fire(u.owner,u.id) end

-- Religion. People without one have a pressure of their own (none). Followers are shares of all pressure.
GameInfo.Religions=Table({{Index=0,ReligionType="RELIGION_PANTHEON",Name="Pantheon",Pantheon=true},{Index=1,ReligionType="RELIGION_BUDDHISM",Name="Buddhism"},{Index=2,ReligionType="RELIGION_ISLAM",Name="Islam"},{Index=3,ReligionType="RELIGION_TAOISM",Name="Taoism"},{Index=4,ReligionType="RELIGION_CUSTOM_1",Name="Custom 1",RequiresCustomName=true}},"ReligionType")
GameInfo.BeliefClasses=Table({{BeliefClassType="BELIEF_CLASS_FOUNDER",Name="Founder",AdoptionOrder=3},{BeliefClassType="BELIEF_CLASS_PANTHEON",Name="Pantheon",AdoptionOrder=1}},"BeliefClassType")
GameInfo.Beliefs=Table({{Index=0,BeliefType="BELIEF_TITHE",Name="Tithe",Description="Gold for followers.",BeliefClassType="BELIEF_CLASS_FOUNDER"},{Index=1,BeliefType="BELIEF_RIVER",Name="River Goddess",Description="Housing.",BeliefClassType="BELIEF_CLASS_PANTHEON"},{Index=2,BeliefType="BELIEF_FIRE",Name="Fire God",Description="Faith.",BeliefClassType="BELIEF_CLASS_PANTHEON"}},"BeliefType")
FOUNDED={}
local gr={GetReligions=function() local l={}; for r,p in pairs(FOUNDED) do l[#l+1]={Religion=r,Founder=p,Beliefs=Players[p].beliefs or {}} end return l end,
 GetName=function(_,r) return r==4 and "Pastafarianism" or GameInfo.Religions[r].Name end,
 FoundReligion=function(_,p,r) assert(Players[p].holy,"holy city first"); if not REFUSE then Players[p].religion=r; FOUNDED[r]=p end end,
 FoundPantheon=function(_,p,b) Players[p].pantheon=b end,AddBelief=function(_,p,b) Players[p].beliefs=Players[p].beliefs or {}; table.insert(Players[p].beliefs,b) end}
Game.GetReligion=function() return gr end
local function AddFaith(p) p.press={}; p.none=500; local old=p.GetReligion
  local r={}; for k,v in pairs(old()) do r[k]=v end; r.GetPantheon=function() return p.pantheon or -1 end; r.SetHolyCity=function(_,c) assert(c==p.city); p.holy=true end
  function p:GetReligion() return r end
  -- whole people by largest remainder, as nobody can be split
  local function share() local all=p.none; for _,v in pairs(p.press) do all=all+v end; local n,left={},p.pop; local rows={}
    if all==0 then return n end
    for k,v in pairs(p.press) do rows[#rows+1]={k=k,v=p.pop*v/all} end; rows[#rows+1]={k=-1,v=p.pop*p.none/all}
    for _,w in ipairs(rows) do n[w.k]=math.floor(w.v); left=left-n[w.k] end
    table.sort(rows,function(a,b) local x,y=a.v%1,b.v%1; if x~=y then return x>y end return a.k<b.k end); for j=1,left do n[rows[j].k]=n[rows[j].k]+1 end return n end
  local cr={GetNumFollowers=function(_,k) assert(k); return share()[k] or 0 end,GetMajorityReligion=function() for k,n in pairs(share()) do if k>=0 and n*2>p.pop then return k end end return -1 end,
    AddReligiousPressure=function(_,e,k,n,who) assert(e==0 and who==-1 and n>0 and n<=8388607 and n==math.floor(n)); p.press[k]=(p.press[k] or 0)+n end,
    RemovePressureOneReligion=function(_,k,n,who) assert(who==-1 and k>=0); p.press[k]=math.max(0,(p.press[k] or 0)-n) end,
    SetAllCityToReligion=function(_,k) p.press={}; if k>=0 then p.press[k]=1000; p.none=0 else p.none=500 end end}
  p.city.GetReligion=function() return cr end end
for i=0,3 do AddFaith(Players[i]) end
-- Talks with leaders: other player -> session
TALKS={}; CLOSED_TALKS=0; DiplomacyManager={FindOpenSessionID=function(a,b) return TALKS[a==0 and b or a] end,CloseSession=function(id) for k,v in pairs(TALKS) do if v==id then TALKS[k]=nil; CLOSED_TALKS=CLOSED_TALKS+1; if not STUCK then LuaEvents.DiplomacyActionView_ShowIngameUI.fire() end end end end}
-- Spies. No spaceport and no dam in these rules. 63 are the barbarians.
do local ops={}; for i,n in ipairs({"SIPHON_FUNDS","STEAL_TECH_BOOST","SABOTAGE_PRODUCTION","DISRUPT_ROCKETRY","BREACH_DAM","RECRUIT_PARTISANS","FOMENT_UNREST"}) do ops[i]={OperationType="UNITOPERATION_SPY_"..n,Description=n,Icon="ICON_UNITOPERATION_SPY_"..n} end
GameInfo.UnitOperations=Table(ops,"OperationType") end
GameInfo.Units.UNIT_WARRIOR.PromotionClass="PROMOTION_CLASS_MELEE"
Game.GetRandNum=function(n,s) assert(n>=1 and s); return n-1 end
MakePlayer(63)
GameInfo.Boosts=Table({{BoostID=1,TechnologyType="TECH_WRITING"},{BoostID=2,TechnologyType="TECH_CURRENCY"},{BoostID=3,CivicType="CIVIC_LAWS"}},"BoostID")
-- The mouse is over the map, unless a window covers it. CLICKCITY is what stands there.
OVERWORLD=true; UIManager.GetMouseOverWorld=function() return OVERWORLD end; UI.GetCursorPlotCoord=function() return 1,0 end
Cities=Cities or {}; Cities.GetCityInPlot=function(x,y) assert(x and y); return CLICKCITY end

-- Governments, promotions, Great People by name, heroes, weapons, giving cities away. Hashes differ from indexes on purpose.
GameInfo.Policies=Table({{Index=0,Hash=800,PolicyType="POLICY_AGOGE",Name="Agoge",Description="Cheaper units.",PrereqCivic="CIVIC_LAWS"},{Index=1,Hash=801,PolicyType="POLICY_DARK",Name="Isolationism",Description="Dark."}},"PolicyType")
GameInfo.UnitPromotionClasses=Table({{PromotionClassType="PROMOTION_CLASS_MELEE",Name="Melee"},{PromotionClassType="PROMOTION_CLASS_RECON",Name="Recon"}},"PromotionClassType")
GameInfo.UnitPromotions=Table({{Index=4,UnitPromotionType="PROMOTION_BATTLECRY",Name="Battlecry",Description="+7 against infantry.",Level=1,PromotionClass="PROMOTION_CLASS_MELEE"},{Index=5,UnitPromotionType="PROMOTION_RANGER",Name="Ranger",Description="Woods.",Level=1,PromotionClass="PROMOTION_CLASS_RECON"},{Index=6,UnitPromotionType="PROMOTION_ODD",Name="Odd",Description="",Level=1}},"UnitPromotionType")
GameInfo.WMDs=Table({{Index=0,WeaponType="WMD_NUCLEAR_DEVICE",Name="Nuclear Device"}},"WeaponType")
GameInfo.GreatPersonClasses.G.Hash=70; GameInfo.Eras.A.Hash=60; GameInfo.Eras.C.Hash=62
GameInfo.GreatPersonIndividuals=Table({{Index=0,Hash=500,GreatPersonIndividualType="GP_EINSTEIN",Name="Albert Einstein",GreatPersonClassType="G",EraType="C"},{Index=1,Hash=501,GreatPersonIndividualType="GP_SUNTZU",Name="Sun Tzu",GreatPersonClassType="G",EraType="A"}},"GreatPersonIndividualType")
GameInfo.HeroClasses=Table({{Index=0,HeroClassType="HEROCLASS_MAUI",UnitType="UNIT_WARRIOR",Name="Maui"}},"HeroClassType")
PAST={{Individual=1,Claimant=1}}; Game.GetGreatPeople=function() return {GetPastTimeline=function() return PAST end,GrantPerson=function(_,i,c,e,cost,p,b) assert(i==500 and c==70 and e==62 and cost==0 and b==false); if not REFUSE then UnitManager.InitUnit(p,"UNIT_GREAT_GENERAL",1); PAST[#PAST+1]={Individual=0,Claimant=p} end end} end
HEROES={}; Game.GetHeroesManager=function() return {IsHeroDiscovered=function(_,p,i) assert(p and i); return HEROES[i]==p end,SetHeroDiscovered=function(_,p,i,v) assert(v==true); HEROES[i]=p end} end
for id,p in pairs(Players) do p.city.GetOriginalOwner=function() return FOUNDER or id end end; CityTransferTypes={BY_GIFT=3,BY_LIBERATION=4}; CityManager.TransferCity=function(c,p,t) assert(t==(Players[p]:IsAlive() and 3 or 4)); GIVEN=p; if not REFUSE then PLOTS[1].o.owner=p end end
CityManager.SetAsCapital=function(c) local p=Players[c:GetOwner()]; if not REFUSE and (not NEEDPALACE or (p.blds[0] and not p.oldpalace)) then p.capital=c end end
UnitManager.PlaceUnit=function(u,x,y) assert(y); if not REFUSE then u.x=x end end
FALLOUT={}; do local old=Game.GetFalloutManager; Game.GetFalloutManager=function() local f=old(); f.HasFallout=function(_,i) return FALLOUT[i]==true end; f.RemoveFallout=function(_,i) FALLOUT[i]=nil end; return f end end
local function Extend(p)
  p.wmd,p.light,p.gov8,p.pol8,p.friends,p.cboost,p.current=0,0,{},{},{},{},0
  function p:GetWMDs() return {GetWeaponCount=function(_,i) assert(i==0); return p.wmd end,ChangeWeaponCount=function(_,i,n) assert(i==0); p.wmd=p.wmd+n end} end
  function p:GetStats() return {GetScienceVictoryPoints=function() return p.light end,ChangeScienceVictoryPoints=function(_,n) p.light=p.light+n end} end
  local culture=p.GetCulture; function p:GetCulture() local c=culture(p)
    c.IsGovernmentUnlocked=function(_,i) CRASHED=CRASHED or i>=9; return p.gov8[i]==true end; c.UnlockGovernment=function(_,i) assert(i<9,"index"); p.gov8[i]=true end
    c.IsPolicyUnlocked=function(_,i) CRASHED=CRASHED or i>=9; return p.pol8[i]==true end; c.UnlockPolicy=function(_,i) assert(i<9,"index"); if not REFUSE then p.pol8[i]=true end end
    c.SetCurrentGovernment=function(_,i) assert(p.gov8[i],"locked"); p.current=i end; c.GetCurrentGovernment=function() return p.current end
    c.HasBoostBeenTriggered=function(_,i) return p.cboost[i]==true end; c.TriggerBoost=function(_,i,n) assert(n==1); p.cboost[i]=true end; return c end
  local d=p:GetDiplomacy(); d.HasDeclaredFriendship=function(_,o) return p.friends[o]==true end; d.SetHasDeclaredFriendship=function(_,o,v) assert(v==true); p.friends[o]=true end
  p.city.AttachModifierByID=function(_,m) p.modifier=m end; p.city.GetGrowth=function() return {GetAmenities=function() return 4 end} end
  local cities=p.GetCities; function p:GetCities() local c=cities(p); c.Create=function(_,x,y) assert(y); PLOTS[x].o.city=true end; return c end
end
for _,id in ipairs({0,1,2,3,63}) do Extend(Players[id]) end
UnitCommandTypes=UnitCommandTypes or {}; UnitCommandTypes.NAME_UNIT=77; Events.UnitCommandStarted=setmetatable({},{__call=function(_,p,u,c) assert(c==77); RENAMED=u end})
-- Notifications
POPUPS=true; NOTES={[31]="boost",[32]="other",[33]="boost",[34]="boost"}; NotificationTypes={TECH_BOOST=501,CIVIC_BOOST=502,OTHER=503}
LuaEvents.TutorialUIRoot_DisableTechAndCivicPopups=setmetatable({},{__call=function() POPUPS=false end}); LuaEvents.TutorialUIRoot_EnableTechAndCivicPopups=setmetatable({},{__call=function() POPUPS=true end})
NotificationManager={Find=function(p,i) assert(p and i); return NOTES[i] and {GetType=function() return NOTES[i]=="boost" and 501 or 503 end} or nil end,Dismiss=function(p,i) assert(p==0); NOTES[i]=nil end}
