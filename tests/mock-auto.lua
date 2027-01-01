-- What CheatStudio_Auto.lua needs on top of mock.lua. ASKED collects what it asks the game to do.
local real=ContextPtr
ContextPtr={SetShutdown=function(_,f) AUTOSHUTDOWN=f; ContextPtr=real end,SetHide=function(_,v) assert(v==false) end,SetInitHandler=function(_,f) f(false) end,SetUpdate=function(_,f) AUTOUPDATE=f end,ClearUpdate=function() AUTOUPDATE=nil end,LookUpControl=function(_,path) return PANELS[path] end}
UserConfiguration=UserConfiguration or {}; UserConfiguration.IsAutoEndTurn=function() return false end
PANELS={}; POPUPSTACK={}; UIManager=UIManager or {}; UIManager.GetPopupStack=function() return POPUPSTACK end
ASKED={}; CITYSIZE=0; TURNACTIVE=true
AutoplayManager.IsActive=function() return AUTO.on==true end
for _,p in pairs(Players) do p.IsTurnActive=function() return TURNACTIVE end end
local ops=PlayerOperations; ops.RESEARCH=201; ops.PROGRESS_CIVIC=202; ops.GIVE_INFLUENCE_TOKEN=203; ops.PARAM_TECH_TYPE="tech"; ops.PARAM_CIVIC_TYPE="civic"; ops.PARAM_INSERT_MODE="mode"; ops.VALUE_EXCLUSIVE="only"; ops.PARAM_PLAYER_ONE="to"
local request=UI.RequestPlayerOperation
UI.RequestPlayerOperation=function(p,op,params) for k in pairs(params) do assert(k~=nil) end
  if op==99 then return request(p,op,params) end
  if op==203 then local m=Players[params.to]; m.tokens[p]=(m.tokens[p] or 0)+1; Players[p].env=Players[p].env-1; Events.InfluenceGiven.fire() end
  ASKED[#ASKED+1]={op=op,what=params.tech or params.civic or params.to,params=params}; Events.GameCoreEventPublishComplete.fire() end
local P=Players[0]
for i,r in ipairs({"TECH_POTTERY","TECH_WRITING","TECH_CURRENCY","TECH_FUTURE","TECH_INDUSTRIALIZATION"}) do GameInfo.Technologies[r].Hash=300+i end
GameInfo.Civics.CIVIC_LAWS.Hash=350
local techs,culture=P.GetTechs,P.GetCulture
NOWTECH=7
P.GetTechs=function(s) local t=techs(s); t.GetResearchingTech=function() return NOWTECH end; t.CanResearch=function(_,i) return true end; t.GetResearchCost=function(_,i) return GameInfo.Technologies[i].Cost end; return t end
P.GetCulture=function(s) local t=culture(s); t.CanProgress=function() return true end; t.GetCultureCost=function() return 20 end; t.GetCulturalProgress=function() return 0 end; t.HasBoostBeenTriggered=function() return false end; return t end
for _,id in ipairs({2,3}) do local m=Players[id]; m.tokens={}; m.GetInfluence=function() return {CanReceiveInfluence=function() return id==2 end,GetTokensReceived=function(_,p) return m.tokens[p] or 0 end} end end
UnitCommandTypes=UnitCommandTypes or {}; UnitCommandTypes.UPGRADE=71; UnitCommandTypes.PROMOTE=72; UnitCommandTypes.PARAM_PROMOTION_TYPE="promo"; UnitCommandResults=UnitCommandResults or {}; UnitCommandResults.UNIT_TYPE="unit"; UnitCommandResults.PROMOTIONS="list"
CityOperationTypes={BUILD=1,PARAM_BUILDING_TYPE="b",PARAM_UNIT_TYPE="u",PARAM_PROJECT_TYPE="p",PARAM_INSERT_MODE="mode",VALUE_APPEND="end",PARAM_X="x",PARAM_Y="y"}; CityOperationResults={PLOTS="plots"}; CityOperationTypes.PARAM_DISTRICT_TYPE="d"; do local y={Index=0,YieldType="YIELD_FOOD"}; GameInfo.Yields=setmetatable({[0]=y},{__call=function() local n=0; return function() n=n+1; if n==1 then return y end end end}) end
CityManager.RequestOperation=function(c,op,t) assert(op==1 and t.mode=="end"); CITYSIZE=1; ASKED[#ASKED+1]={op="city",what=t.b or t.u or t.p or t.d,x=t.x} end
MilitaryFormationTypes.STANDARD_MILITARY_FORMATION=0
-- For the windows of the game that the mod wraps, and for talks, purchases and the congress
function HasChoices() return CHOICES==true end
function OnDiplomacyStatement() SHOWN=(SHOWN or 0)+1 end
DB={MakeHash=function(s) return s end}; SEGMENT=nil; Game.GetCurrentTurnSegment=function() return SEGMENT end
CLOSEDIDS={}; do local close=DiplomacyManager.CloseSession; DiplomacyManager.CloseSession=function(id) CLOSEDIDS[id]=true; close(id) end end; DiplomacyManager.IsSessionIDOpen=function(id) return not CLOSEDIDS[id] end
function ValidateActiveSession() if ms_ActiveSessionID~=nil and CLOSEDIDS[ms_ActiveSessionID] then ms_ActiveSessionID=nil end end; function Close() LEFT=(LEFT or 0)+1 end; function CloseFocusedState() BASECLOSE=(BASECLOSE or 0)+1 end
DiplomacyManager.GetKeyName=function(k) return k end; DiplomacyManager.GetSessionInfo=function(s) return {FromPlayer=SESSIONBY or 0} end
for _,n in ipairs({"MOVE_GREAT_WORK","WORLD_CONGRESS_RESOLUTION_VOTE","WORLD_CONGRESS_DISCUSSION_VOTE","PARAM_CITY_SRC","PARAM_BUILDING_SRC","PARAM_BUILDING_DEST","PARAM_GREAT_WORK_INDEX","PARAM_SLOT","PARAM_PLAYER_TWO","PARAM_RESOLUTION_TYPE","PARAM_WORLD_CONGRESS_VOTES","PARAM_RESOLUTION_OPTION","PARAM_RESOLUTION_SELECTION"}) do ops[n]=n end
function AllowAutoEndTurn_Expansion() ALLOWED=true; return true end
