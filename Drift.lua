-- Drift V1.5.0 | Christmas SnowToken detector | Continuous post-control steering
-- Full standalone replacement. Starts OFF.
local G = getgenv()
if G.DriftFarm and type(G.DriftFarm.Destroy)=="function" then pcall(function() G.DriftFarm:Destroy() end) end
-- Compatibility with a session running the previous release.
if G.FisherCandyFarm and type(G.FisherCandyFarm.Destroy)=="function" then pcall(function() G.FisherCandyFarm:Destroy() end) end
local Players=game:GetService("Players")
local RS=game:GetService("RunService")
local WS=game:GetService("Workspace")
local PF=game:GetService("PathfindingService")
local UIS=game:GetService("UserInputService")
local P=Players.LocalPlayer
local PG=P:WaitForChild("PlayerGui")
local C={FlingHorizontalLimit=90,FlingUpwardLimit=95,FlingAngularLimit=35,FlySpeed=36,FlyTimeout=15,FlyAltitudeTolerance=1.25,FlyFloorTolerance=1.25,FlyRouteMargin=1.5,CollectRadius=1.1,RetargetRadius=10,RetargetInterval=.25,RetargetCooldown=.65,WaypointRadius=1.35,SteerRate=22,StuckSeconds=2.6,MoveThreshold=.65,RecoverySeconds=2.4,RecoveryJumpLimit=2,JumpCooldown=.85,TargetTimeout=30,SurvivalTimeout=20,PathInterval=.55,FailedCoinTTL=20,FailedPointTTL=20,MaxAttempts=5,MaxDistance=165,ScanRadius=75,ScanSpacing=14,ScanLimit=110,DangerRadius=14,KnifeRadius=45,ThreatClearance=24,EvadeRadius=20,MapGrace=2.5}
local B={Alive=true,Enabled=false,MovementMode="WALK",Flight=nil,ShowPath=true,RoleESP=false,AntiAFK=true,AntiFling=true,LastFlingLog=-math.huge,AfkPulses=0,AfkLastAttempt=-math.huge,AfkError=nil,Mode="IDLE",Status="Ready",Serial=0,Map=nil,Coins=nil,Round=false,MissingAt=nil,Full=false,Count=nil,BagInfo="Unknown",BadCoins={},BadPoints={},Points={},Scanned=nil,Scanning=false,ScanSerial=0,LastPath=0,PathBusy=false,Desired=Vector3.zero,Moving=false,LastDangerCheck=0,Danger=nil,LastDangerChange=0,Logs={},Connections={},Stats={Routes=0,Rejected=0,Reached=0,Lost=0,Stuck=0,Repath=0,Survival=0,Resets=0},Gui=nil,Visuals=nil}
G.DriftFarm=B;G.FisherCandyFarm=B
local fname="Drift/Movement_V150_"..os.time()..".txt"
if type(makefolder)=="function" then pcall(function() if type(isfolder)~="function" or not isfolder("Drift") then makefolder("Drift") end end) end
local function log(tag,info)
 local s=("[%.2f] %s %s"):format(os.clock(),tag,tostring(info or ""))
 table.insert(B.Logs,s)
 if #B.Logs>6000 then table.remove(B.Logs,1) end
 if tag=="ERROR" or tag=="MODE_CHANGE" or tag=="BAG_FULL" or tag=="AFK_PULSE" or tag=="AFK_ERROR" then print("[Drift V1.5.0]",s) end
end
local function save()
 if type(writefile)=="function" then pcall(function() writefile(fname,table.concat(B.Logs,"\n")) end) end
end
-- Idle handling is independent of the round and collection state.
local virtualUser
local gotVirtualUser,service=pcall(function() return game:GetService("VirtualUser") end)
if gotVirtualUser then virtualUser=service else B.AfkError=tostring(service);log("AFK_ERROR",B.AfkError) end
local function idlePulse(idleSeconds)
 if not B.Alive or not B.AntiAFK or os.clock()-B.AfkLastAttempt<45 then return end
 B.AfkLastAttempt=os.clock()
 if not virtualUser then
  B.AfkError="VirtualUser unavailable";log("AFK_ERROR",B.AfkError);return
 end
 local ok,err=pcall(function()
  pcall(function() virtualUser:CaptureController() end)
  virtualUser:ClickButton2(Vector2.new(0,0))
 end)
 if ok then
  B.AfkPulses+=1;B.AfkError=nil
  log("AFK_PULSE",("Idle %.0fs; pulse %d"):format(tonumber(idleSeconds) or 0,B.AfkPulses))
 else
  B.AfkError=tostring(err);log("AFK_ERROR",B.AfkError)
 end
end
table.insert(B.Connections,P.Idled:Connect(idlePulse))
local function character()
 local ch=P.Character
 if not ch then return end
 local h=ch:FindFirstChildOfClass("Humanoid")
 local r=ch:FindFirstChild("HumanoidRootPart")
 if h and r and h.Health>0 then return h,r,ch end
end
-- Protective velocity limits affect only the local character, never health or damage.
table.insert(B.Connections,RS.Heartbeat:Connect(function()
 if not B.Alive or not B.AntiFling then return end
 local _,root=character()
 if not root then return end
 local velocity=root.AssemblyLinearVelocity
 local angular=root.AssemblyAngularVelocity
 local horizontal=Vector3.new(velocity.X,0,velocity.Z).Magnitude
 local excessiveHorizontal=horizontal>C.FlingHorizontalLimit
 local excessiveUp=velocity.Y>C.FlingUpwardLimit
 local excessiveSpin=angular.Magnitude>C.FlingAngularLimit
 if not (excessiveHorizontal or excessiveUp or excessiveSpin) then return end
 if excessiveHorizontal or excessiveUp then
  root.AssemblyLinearVelocity=Vector3.new(excessiveHorizontal and 0 or velocity.X,excessiveUp and 0 or velocity.Y,excessiveHorizontal and 0 or velocity.Z)
 end
 if excessiveSpin then root.AssemblyAngularVelocity=Vector3.zero end
 if os.clock()-B.LastFlingLog>=1 then
  B.LastFlingLog=os.clock()
  log("ANTI_FLING",("horizontal=%.1f upward=%.1f spin=%.1f"):format(horizontal,velocity.Y,angular.Magnitude))
 end
end))
local function flat(v) return Vector3.new(v.X,0,v.Z) end
local function dist(a,b) return flat(a-b).Magnitude end
local function roleOf(player)
 local role=player and player:GetAttribute("Role")
 return type(role)=="string" and role:lower() or nil
end
local function inRound(player)
 local alive=player and player:GetAttribute("Alive")
 if type(alive)=="boolean" then return alive end
 local role=roleOf(player)
 return role~="dead" and role~="lobby" and role~="spectator"
end
local function live(s) return B.Alive and B.Enabled and B.Serial==s and inRound(P) end
local function restoreFlight()
 local flight=B.Flight
 if not flight then return end
 B.Flight=nil
 for part,original in pairs(flight.Collisions) do
  if part.Parent then pcall(function() part.CanCollide=original end) end
 end
 if flight.Root and flight.Root.Parent then pcall(function() flight.Root.AssemblyLinearVelocity=Vector3.zero end) end
end
local function applyFlightCollisions(flight)
 if not flight or flight.Character~=P.Character then return end
 if not flight.Scanned then
  flight.Scanned=true
  for _,part in ipairs(flight.Character:GetDescendants()) do
   if part:IsA("BasePart") then flight.Collisions[part]=part.CanCollide end
  end
 end
 for part in pairs(flight.Collisions) do
  if part.Parent and part.CanCollide then part.CanCollide=false end
 end
end
table.insert(B.Connections,RS.Stepped:Connect(function()
 if B.Alive and B.Flight then applyFlightCollisions(B.Flight) end
end))
local function halt()
 restoreFlight()
 B.Moving=false; B.Desired=Vector3.zero
 local h=character()
 if h then h:Move(Vector3.zero,false) end
end
-- The working test used BindToRenderStep AFTER the default character controller.
-- All steering commands are applied here; navigation only updates B.Desired.
local bindName="DriftSteerV150"
RS:BindToRenderStep(bindName,Enum.RenderPriority.Character.Value+1,function()
 if not B.Alive then return end
 local h=character()
 if h then
  if B.Enabled and B.Moving and B.Desired.Magnitude>.01 then
   h:Move(B.Desired,false)
  elseif B.Moving then
   h:Move(Vector3.zero,false)
  end
 end
end)
local function mode(name,why)
 if B.Mode==name then return end
 B.Serial+=1;halt();B.Mode=name;log("MODE_CHANGE",name.." "..tostring(why))
end
local visuals=Instance.new("Folder");visuals.Name="DriftV150Visuals";visuals.Parent=WS;B.Visuals=visuals
local function clearVisual() visuals:ClearAllChildren() end
local function draw(points,survival)
 clearVisual();if not B.ShowPath then return end
 for i=2,math.min(#points,65) do
  local a=points[i-1].Position+Vector3.new(0,.6,0)
  local b=points[i].Position+Vector3.new(0,.6,0)
  local d=b-a
  if d.Magnitude>.1 then
   local part=Instance.new("Part")
   part.Name="Route";part.Anchored=true;part.CanCollide=false;part.CanTouch=false;part.CanQuery=false;part.Material=Enum.Material.Neon
   part.Color=survival and Color3.fromRGB(185,95,255) or Color3.fromRGB(35,235,130)
   part.Size=Vector3.new(.13,.13,d.Magnitude);part.CFrame=CFrame.lookAt((a+b)/2,b);part.Parent=visuals
  end
 end
end
-- Only the active Christmas bag is relevant. Hidden labels retain their text.
local function actuallyVisible(obj)
 local node=obj
 while node and node~=PG do
  if node:IsA("GuiObject") and not node.Visible then return false end
  if node:IsA("LayerCollector") and not node.Enabled then return false end
  node=node.Parent
 end
 return node==PG
end
local function bag()
 local main=PG:FindFirstChild("MainGUI")
 local gameUI=main and main:FindFirstChild("Game")
 local bags=gameUI and gameUI:FindFirstChild("CoinBags")
 local holder=bags and bags:FindFirstChild("Container")
 local snow=holder and holder:FindFirstChild("SnowToken")
 if not snow then return false,nil,"SnowToken UI missing" end
 if not actuallyVisible(snow) then return false,nil,"SnowToken UI hidden" end
 local frame=snow:FindFirstChild("CurrencyFrame")
 local icon=frame and frame:FindFirstChild("Icon")
 local counter=icon and icon:FindFirstChild("Coins")
 local count,capacity
 if counter and (counter:IsA("TextLabel") or counter:IsA("TextButton")) then
  local txt=counter.Text:gsub(",","")
  local a,b=txt:match("^%s*(%d+)%s*/%s*(%d+)%s*$")
  if a and b then count,capacity=tonumber(a),tonumber(b)
  else count=tonumber(txt:match("^%s*(%d+)%s*$")) end
 end
 local full=snow:FindFirstChild("Full")
 local labelFull=full and (full:IsA("TextLabel") or full:IsA("TextButton")) and actuallyVisible(full) and full.Text:gsub("%s+",""):lower()=="full!"
 if labelFull then return true,count,"Visible SnowToken Full!" end
 if count~=nil and capacity and capacity>0 and count>=capacity then return true,count,"SnowToken capacity reached" end
 return false,count,count~=nil and "SnowToken Coins" or "SnowToken counter missing"
end
local function coinOK(coin,holder)
 return coin and coin:IsA("BasePart") and coin.Name=="Coin_Server" and coin.Parent==holder and coin:IsDescendantOf(WS)
end
local function findMap(root)
 local chosen,holder,best=nil,nil,math.huge
 for _,m in ipairs(WS:GetChildren()) do
  if m:IsA("Model") then
   local co=m:FindFirstChild("CoinContainer")
   if co then
    local score=0
    for _,coin in ipairs(co:GetChildren()) do
     if coinOK(coin,co) then score=math.min(score==0 and math.huge or score,(coin.Position-root.Position).Magnitude) end
    end
    if not chosen or (score>0 and score<best) then chosen,holder,best=m,co,score end
   end
  end
 end
 return chosen,holder
end
local function resetRound(reason)
 B.Serial+=1;halt();B.Full=false;B.FullCount=nil;B.Count=nil;B.KnownMurderer=nil;B.Danger=nil;B.LastDangerCheck=0;B.LastEquipTry=0;B.FlightExpectedY=nil;B.PriorityCoin=nil;B.LastSwitch=0;B.BadCoins={};B.BadPoints={};B.Points={};B.Scanned=nil;B.ScanSerial+=1;B.Scanning=false;clearVisual();B.Stats.Resets+=1
 B.Mode=B.Enabled and "COLLECT" or "IDLE";B.Status="New round";log("ROUND_RESET",reason)
end
table.insert(B.Connections,P:GetAttributeChangedSignal("Alive"):Connect(function()
 if not inRound(P) then
  B.Round=false;B.Map=nil;B.Coins=nil
  resetRound("Alive=false")
  B.Status="Waiting for next round"
  log("ROLE_STATE","Alive=false")
 elseif B.Enabled then
  B.Status="Waiting for map"
  log("ROLE_STATE","Alive=true role="..tostring(roleOf(P)))
 end
end))
local function lineClear(a,b,holder)
 if math.abs(a.Y-b.Y)>3.5 then return false end
 local params=RaycastParams.new();params.FilterType=Enum.RaycastFilterType.Exclude
 local excludes={P.Character,visuals};if holder then table.insert(excludes,holder) end
 params.FilterDescendantsInstances=excludes
 params.RespectCanCollide=true
 local delta=b-a
 local horizontal=flat(delta)
 if horizontal.Magnitude<.05 then return false end
 local side=Vector3.new(-horizontal.Z,0,horizontal.X).Unit
 -- Test the width of the character, not just a single center line.
 for _,x in ipairs({-1.25,0,1.25}) do
  for _,y in ipairs({-.65,.45,1.3}) do
   if WS:Raycast(a+side*x+Vector3.new(0,y,0),delta,params) then return false end
  end
 end
 return true
end
local function direct(a,b)
 return {{Position=a,Action=Enum.PathWaypointAction.Walk},{Position=b,Action=Enum.PathWaypointAction.Walk}}
end
local function route(a,b,s,wideOnly)
 while B.PathBusy and live(s) do task.wait(.08) end
 if not live(s) then return nil,"cancelled" end
 B.PathBusy=true
 local waitFor=C.PathInterval-(os.clock()-B.LastPath)
 if waitFor>0 then task.wait(waitFor) end
 if not live(s) then B.PathBusy=false;return nil,"cancelled" end
 B.LastPath=os.clock()
 local points
 -- Prefer extra clearance for corners and furniture. Use the narrow route only
 -- if the wider navmesh is genuinely unavailable (e.g. a narrow doorway).
 for _,radius in ipairs(wideOnly and {3} or {3,2}) do
  if not live(s) then break end
  local path=PF:CreatePath({AgentRadius=radius,AgentHeight=5,AgentCanJump=true,WaypointSpacing=2})
  local ok=pcall(function() path:ComputeAsync(a,b) end)
  if ok and path.Status==Enum.PathStatus.Success then
   local candidate=path:GetWaypoints()
   if #candidate>=2 then
    points=candidate
    if radius==2 then log("PATH_NARROW","Wide route unavailable") end
    break
   end
  end
 end
 B.PathBusy=false
 if not live(s) then return nil,"cancelled" end
 if not points then B.Stats.Rejected+=1;return nil,"path failed" end
 local length=0
 for i=2,#points do length+=(points[i].Position-points[i-1].Position).Magnitude end
 local straight=(a-b).Magnitude
 -- Stairs can make a legitimate route substantially longer than its apparent distance.
 if length>math.max(120,straight*6) or length-straight>145 then B.Stats.Rejected+=1;return nil,"detour" end
 return points
end
local function scanMap(root,holder)
 if B.Scanning or B.Scanned==holder then return end
 B.Scanning=true;B.ScanSerial+=1;local id=B.ScanSerial;local origin=root.Position
 task.spawn(function()
  local params=RaycastParams.new();params.FilterType=Enum.RaycastFilterType.Exclude;params.FilterDescendantsInstances={P.Character,holder,visuals};params.IgnoreWater=true
  local points={};local steps=0
  for x=-C.ScanRadius,C.ScanRadius,C.ScanSpacing do
   for z=-C.ScanRadius,C.ScanRadius,C.ScanSpacing do
    if not B.Alive or id~=B.ScanSerial then return end
    local offset=Vector3.new(x,0,z)
    if offset.Magnitude<=C.ScanRadius then
     local hit=WS:Raycast(origin+offset+Vector3.new(0,25,0),Vector3.new(0,-75,0),params)
     if hit and hit.Normal.Y>.65 then table.insert(points,hit.Position+Vector3.new(0,3,0)) end
     steps+=1;if steps%7==0 then task.wait() end
    end
    if #points>=C.ScanLimit then break end
   end
   if #points>=C.ScanLimit then break end
  end
  if id==B.ScanSerial then B.Points=points;B.Scanned=holder;B.Scanning=false;log("MAP_SCANNED",#points) end
 end)
end
-- Identify the murderer only after seeing an equipped knife in the active round.
local function weaponKind(tool)
 if not tool or not tool:IsA("Tool") then return nil end
 local n=tool.Name:lower()
 if n:find("knife",1,true) or n:find("blade",1,true) then return "Knife" end
 if n:find("gun",1,true) or n:find("revolver",1,true) or n:find("pistol",1,true) then return "Gun" end
end
local function danger(root)
 if roleOf(P)=="murderer" then return nil end
 local known=B.KnownMurderer
 if known and (not known.Parent or not inRound(known) or (roleOf(known)~=nil and roleOf(known)~="murderer")) then
  B.KnownMurderer=nil;known=nil
 end
 if not known and os.clock()-B.LastDangerCheck>=.35 then
  B.LastDangerCheck=os.clock()
  -- Prefer the confirmed replicated role attribute, even if the knife is holstered.
  for _,other in ipairs(Players:GetPlayers()) do
   if other~=P and inRound(other) and roleOf(other)=="murderer" then
    known=other;B.KnownMurderer=other;log("MURDERER_IDENTIFIED",other.Name.." (Role attribute)");break
   end
  end
  if not known then
   for _,other in ipairs(Players:GetPlayers()) do
    if other~=P and inRound(other) and roleOf(other)==nil and other.Character then
     for _,tool in ipairs(other.Character:GetChildren()) do
      if weaponKind(tool)=="Knife" then
       known=other;B.KnownMurderer=other;log("MURDERER_SEEN",other.Name.." (weapon fallback)");break
      end
     end
    end
    if known then break end
   end
  end
 end
 local ch=known and known.Character
 local r=ch and ch:FindFirstChild("HumanoidRootPart")
 local h=ch and ch:FindFirstChildOfClass("Humanoid")
 if not r or not h or h.Health<=0 then return nil end
 return {Position=r.Position,Distance=(r.Position-root.Position).Magnitude,Knife=true,Name=known.Name}
end
local function targetSafe(root,position)
 local threat=danger(root)
 if not threat then return true end
 local d=(position-threat.Position).Magnitude
 if d<C.ThreatClearance then return false end
 if threat.Distance<C.EvadeRadius and d<threat.Distance+5 then return false end
 return true
end
local function stepSafe(root,position)
 local threat=danger(root)
 if not threat then return true end
 local d=(position-threat.Position).Magnitude
 return not (threat.Distance<C.ThreatClearance and d<threat.Distance-.75)
end
local function equipWhenFull()
 local h,_,ch=character()
 if not h or not inRound(P) then return nil end
 local role=roleOf(P)
 local desired=role=="murderer" and "Knife" or ((role=="sheriff" or role=="hero") and "Gun" or nil)
 if role and not desired then return nil end
 for _,obj in ipairs(ch:GetChildren()) do
  local kind=weaponKind(obj)
  if kind and (not desired or kind==desired) then return kind end
 end
 if os.clock()-(B.LastEquipTry or 0)<1 then return nil end
 B.LastEquipTry=os.clock()
 local backpack=P:FindFirstChildOfClass("Backpack")
 if backpack then
  for _,obj in ipairs(backpack:GetChildren()) do
   local kind=weaponKind(obj)
   if kind and (not desired or kind==desired) then
    local ok,err=pcall(function() h:EquipTool(obj) end)
    if ok then log("FULL_EQUIP",kind);return obj.Parent==ch and kind or nil end
    log("ERROR","Equip "..tostring(err));return nil
   end
  end
 end
 return nil
end
local function nearbyCoin(root,holder,current)
 local currentDistance=dist(root.Position,current.Position)
 if currentDistance<3 then return end
 local best,bestDistance=nil,math.huge
 for _,coin in ipairs(holder:GetChildren()) do
  if coin~=current and coinOK(coin,holder) and os.clock()>=(B.BadCoins[coin] or 0) and targetSafe(root,coin.Position) then
   local delta=coin.Position-root.Position
   local d=flat(delta).Magnitude
   if d<=C.RetargetRadius and math.abs(delta.Y)<=3.5 and d+2.5<currentDistance and d<bestDistance then
    local forward=B.Desired.Magnitude<.01 or d<3.5 or (d>.01 and flat(delta).Unit:Dot(B.Desired)>.1)
    if forward and lineClear(root.Position,coin.Position,holder) then best,bestDistance=coin,d end
   end
  end
 end
 return best
end
local function pauseFlight(reason)
 log("FLIGHT_PAUSE",reason)
 B.Enabled=false;mode("IDLE","Flight safety stop")
 B.Status="Flight paused: altitude changed"
end
local function mapFloor(position)
 if not B.Map then return nil end
 local params=RaycastParams.new()
 params.FilterType=Enum.RaycastFilterType.Include
 params.FilterDescendantsInstances={B.Map}
 params.RespectCanCollide=true;params.IgnoreWater=true
 local hit=WS:Raycast(position+Vector3.new(0,.25,0),Vector3.new(0,-9,0),params)
 return hit and hit.Normal.Y>.55 and hit.Position.Y or nil
end
local function planFlight(root,goal,originFloor,targetFloor,clearance,s)
 local start=root.Position
 -- Direct flight is allowed on a supported floor only. Check for gaps in the map.
 if math.abs(originFloor-targetFloor)<=C.FlyFloorTolerance then
  local steps=math.max(1,math.ceil((goal-start).Magnitude/4))
  local inside=true
  for i=0,steps do
   local p=start:Lerp(goal,i/steps)
   local floor=mapFloor(p)
   if not floor or math.abs(floor-originFloor)>C.FlyFloorTolerance then inside=false;break end
  end
  if inside then return direct(start,goal) end
 end
 -- For level changes, use the map's navigable stair/landing route, but fly along it.
 local path=route(start,goal,s)
 if not path then return nil end
 local minY=math.min(start.Y,goal.Y)-C.FlyRouteMargin
 local maxY=math.max(start.Y,goal.Y)+C.FlyRouteMargin
 local result={{Position=start,Action=Enum.PathWaypointAction.Walk}}
 for i=2,#path-1 do
  local p=path[i].Position
  local floor=mapFloor(p+Vector3.new(0,.8,0))
  if not floor then return nil end
  local adjusted=Vector3.new(p.X,floor+clearance,p.Z)
  if adjusted.Y<minY or adjusted.Y>maxY then return nil end
  table.insert(result,{Position=adjusted,Action=Enum.PathWaypointAction.Walk})
 end
 table.insert(result,{Position=goal,Action=Enum.PathWaypointAction.Walk})
 return result
end
local function selectCoin(root,holder,s)
 if B.MovementMode=="FLY" then
  local expected=B.FlightExpectedY
  if expected and math.abs(root.Position.Y-expected)>C.FlyAltitudeTolerance then
   pauseFlight(("Between targets: expectedY=%.2f actualY=%.2f"):format(expected,root.Position.Y))
   return
  end
  local floor=mapFloor(root.Position)
  if not floor then return end
  local clearance=root.Position.Y-floor
  if clearance<1 or clearance>5.5 then return end
  local candidates={}
  for _,coin in ipairs(holder:GetChildren()) do
   if coinOK(coin,holder) and os.clock()>=(B.BadCoins[coin] or 0) and targetSafe(root,coin.Position) then
    local d=(coin.Position-root.Position).Magnitude
    if d<C.MaxDistance then table.insert(candidates,{coin=coin,d=d}) end
   end
  end
  table.sort(candidates,function(a,b) return a.d<b.d end)
  for i=1,math.min(#candidates,C.MaxAttempts) do
   if not live(s) then return end
   local coin=candidates[i].coin
   if coinOK(coin,holder) then
    local targetFloor=mapFloor(coin.Position+Vector3.new(0,.35,0))
    if targetFloor and coin.Position.Y>=targetFloor-.5 and coin.Position.Y<=targetFloor+4 then
     local goal=Vector3.new(coin.Position.X,targetFloor+clearance,coin.Position.Z)
     local points=planFlight(root,goal,floor,targetFloor,clearance,s)
     if points and live(s) and coinOK(coin,holder) then
      B.FlightExpectedY=root.Position.Y
      log("FLIGHT_PLAN",("startY=%.2f goalY=%.2f points=%d"):format(root.Position.Y,goal.Y,#points))
      return coin,points,true
     end
    end
    B.BadCoins[coin]=os.clock()+3
   end
  end
  return
 end
 local preferred=B.PriorityCoin
 B.PriorityCoin=nil
 if coinOK(preferred,holder) and os.clock()>=(B.BadCoins[preferred] or 0) and targetSafe(root,preferred.Position) and lineClear(root.Position,preferred.Position,holder) then
  return preferred,direct(root.Position,preferred.Position)
 end
 local list={}
 for _,coin in ipairs(holder:GetChildren()) do
  if coinOK(coin,holder) and os.clock()>=(B.BadCoins[coin] or 0) and targetSafe(root,coin.Position) then
   local delta=coin.Position-root.Position
   local d=delta.Magnitude
   -- Prefer reachable tokens on the current floor over stacked tokens.
   if d<C.MaxDistance then table.insert(list,{coin=coin,d=d+math.abs(delta.Y)*2}) end
  end
 end
 table.sort(list,function(a,b) return a.d<b.d end)
 local tries=0
 for _,entry in ipairs(list) do
  if not live(s) then return end
  local coin=entry.coin
  if (root.Position-coin.Position).Magnitude<=6 and math.abs(root.Position.Y-coin.Position.Y)<=2.5 and lineClear(root.Position,coin.Position,holder) then return coin,direct(root.Position,coin.Position) end
  if tries>=C.MaxAttempts then break end
  tries+=1
  local points,why=route(root.Position,coin.Position,s)
  if points then return coin,points end
  if why~="cancelled" then B.BadCoins[coin]=os.clock()+C.FailedCoinTTL;log("PATH_REJECTED",why.." coin="..coin:GetFullName()) end
 end
end
local function flyFollow(points,target,s,opt)
 local h,r,ch=character()
 if not h then return "NO_CHARACTER" end
 halt()
 local expectedY=r.Position.Y
 local flight={Character=ch,Root=r,Collisions={}}
 B.Flight=flight
 applyFlightCollisions(flight)
 local started=os.clock()
 local arrivedAt=nil
 local index=2
 local finalGoal=points[#points].Position
 local lowY=math.min(expectedY,finalGoal.Y)-C.FlyRouteMargin
 local highY=math.max(expectedY,finalGoal.Y)+C.FlyRouteMargin
 draw(points,false)
 while live(s) and B.MovementMode=="FLY" and B.Mode=="COLLECT" do
  local dt=RS.Heartbeat:Wait()
  if not live(s) or B.MovementMode~="FLY" or B.Mode~="COLLECT" then break end
  local nh,nr,nc=character()
  if not nh or nc~=ch or nr~=r then halt();return "CHARACTER_CHANGED" end
  local actualY=r.Position.Y
  if math.abs(actualY-expectedY)>C.FlyAltitudeTolerance or actualY<lowY-C.FlyAltitudeTolerance or actualY>highY+C.FlyAltitudeTolerance then
   pauseFlight(("During flight: expectedY=%.2f actualY=%.2f"):format(expectedY,actualY))
   return "ALTITUDE_CHANGED"
  end
  if not coinOK(opt.Coin,opt.Holder) then halt();B.Stats.Lost+=1;return "COIN_DISAPPEARED" end
  if os.clock()-started>C.FlyTimeout then halt();return "TIMEOUT" end
  applyFlightCollisions(flight)
  local goal=points[index].Position
  if not targetSafe(r,opt.Coin.Position) or not stepSafe(r,goal) then halt();log("EVADE","Unsafe flight target");return "DANGER" end
  local delta=goal-r.Position
  local distance=delta.Magnitude
  r.AssemblyLinearVelocity=Vector3.zero
  r.AssemblyAngularVelocity=Vector3.zero
  if distance<=.25 then
   if index<#points then
    index+=1;arrivedAt=nil
   else
    arrivedAt=arrivedAt or os.clock()
    if os.clock()-arrivedAt>.4 then halt();return "REACHED" end
   end
  else
   arrivedAt=nil
   local step=math.min(distance,C.FlySpeed*math.clamp(dt,0,.1),3.5)
   local nextPosition=r.Position+delta.Unit*step
   if nextPosition.Y<lowY or nextPosition.Y>highY then
    pauseFlight(("Route exceeded altitude bounds: %.2f"):format(nextPosition.Y));return "HEIGHT_LIMIT"
   end
   expectedY=nextPosition.Y;B.FlightExpectedY=expectedY
   r.CFrame=r.CFrame+delta.Unit*step
  end
 end
 halt();return "CANCELLED"
end
local function follow(points,target,s,opt)
 opt=opt or {}
 if B.MovementMode=="FLY" and opt.Flight and not opt.Survival then return flyFollow(points,target,s,opt) end
 local h,r,ch=character();if not h then return "NO_CHARACTER" end
 local index=2;local started=os.clock();local lastProgress=os.clock();local progressIndex=-1;local bestDistance=math.huge;local recovering=nil;local jumped={};local smoothed=Vector3.zero;local lastJump=0;local lastRetargetScan=0;local recoveryJumps=0
 local function tryJump(reason)
  local now=os.clock()
  if now-lastJump<C.JumpCooldown or h.FloorMaterial==Enum.Material.Air then return false end
  local state=h:GetState()
  if state==Enum.HumanoidStateType.Jumping or state==Enum.HumanoidStateType.Freefall or state==Enum.HumanoidStateType.Seated or state==Enum.HumanoidStateType.Dead then return false end
  h.Jump=true
  h:ChangeState(Enum.HumanoidStateType.Jumping)
  lastJump=now
  log("JUMP",reason.." waypoint="..index)
  return true
 end
 draw(points,opt.Survival);B.Moving=true
 while live(s) do
  local dt=RS.Heartbeat:Wait()
  if not live(s) then break end
  local nh,nr,nc=character();if not nh or nc~=ch then halt();return "CHARACTER_CHANGED" end
  h,r=nh,nr
  if opt.Evade then
   if B.Mode~="COLLECT" then halt();return "MODE_CHANGED" end
   local threat=danger(r)
   if not threat or threat.Distance>=C.ThreatClearance+5 then halt();return "SAFE" end
  elseif B.Mode~="COLLECT" then halt();return "MODE_CHANGED"
  elseif not coinOK(opt.Coin,opt.Holder) then halt();B.Stats.Lost+=1;return "COIN_DISAPPEARED"
  elseif not targetSafe(r,opt.Coin.Position) then halt();log("EVADE","Unsafe walking target");return "DANGER" end
  if dist(r.Position,target)<(opt.Survival and 5 or C.CollectRadius) and math.abs(r.Position.Y-target.Y)<4 then
   halt()
   if not opt.Survival then
    task.wait(.25)
    if not live(s) then return "CANCELLED" end
    if not coinOK(opt.Coin,opt.Holder) then return "COIN_DISAPPEARED" end
   end
   return "REACHED"
  end
  if not opt.Survival and os.clock()-lastRetargetScan>=C.RetargetInterval and os.clock()-(B.LastSwitch or 0)>=C.RetargetCooldown then
   lastRetargetScan=os.clock()
   local candidate=nearbyCoin(r,opt.Holder,opt.Coin)
   if candidate then
    B.LastSwitch=os.clock();halt()
    log("RETARGET",("old=%.1f new=%.1f"):format(dist(r.Position,target),dist(r.Position,candidate.Position)))
    return "RETARGET",candidate
   end
  end
  if os.clock()-started>(opt.Survival and C.SurvivalTimeout or C.TargetTimeout) then halt();return "TIMEOUT" end
  -- Follow the path in order. Never skip a stair, jump or corner waypoint.
  local wp=points[index]
  if wp and wp.Action==Enum.PathWaypointAction.Jump and not jumped[index] and dist(r.Position,wp.Position)<4.5 and math.abs(r.Position.Y-wp.Position.Y)<6 then
   if tryJump("Path waypoint") then jumped[index]=true end
  end
  while index<=#points do
   local nextPoint=points[index]
   if dist(r.Position,nextPoint.Position)>=C.WaypointRadius or math.abs(r.Position.Y-nextPoint.Position.Y)>=4.5 then break end
   if nextPoint.Action==Enum.PathWaypointAction.Jump and not jumped[index] and h.FloorMaterial~=Enum.Material.Air then break end
   index+=1
  end
  wp=points[index]
  local aim=wp and wp.Position or target
  if not opt.Evade and not stepSafe(r,aim) then halt();log("EVADE","Murderer near route");return "DANGER" end
  local delta=flat(aim-r.Position)
  if delta.Magnitude>.05 then
   local direction=delta.Unit
   -- Turn decisively at corners rather than continuing into the previous wall.
   if smoothed.Magnitude<.01 or smoothed.Unit:Dot(direction)<.9 then smoothed=direction
   else smoothed=smoothed:Lerp(direction,math.clamp(dt*C.SteerRate,0,1)) end
   if smoothed.Magnitude>.01 then B.Desired=smoothed.Unit;B.Moving=true end
  else
   B.Desired=Vector3.zero;smoothed=Vector3.zero
  end
  -- Measure horizontal progress so a vertical jump alone cannot hide a stuck route.
  local distance=dist(r.Position,aim)
  if progressIndex~=index then
   progressIndex=index;bestDistance=distance;lastProgress=os.clock();recovering=nil;recoveryJumps=0
  elseif distance<bestDistance-C.MoveThreshold then
   bestDistance=distance;lastProgress=os.clock();recovering=nil;recoveryJumps=0
  end
  if os.clock()-lastProgress>C.StuckSeconds then
   if not recovering then
    recovering=os.clock();recoveryJumps=0;B.Stats.Stuck+=1
    log("RECOVERY",("waypoint=%d distance=%.2f height=%.2f"):format(index,distance,aim.Y-r.Position.Y))
   end
   if delta.Magnitude>.01 then
    B.Desired=delta.Unit;B.Moving=true
   end
   -- Try again after landing if the first normal jump did not clear the obstruction.
   if recoveryJumps<C.RecoveryJumpLimit and tryJump("Obstacle recovery") then recoveryJumps+=1 end
   if os.clock()-recovering>C.RecoverySeconds then halt();return "STUCK" end
  end
 end
 halt();return "CANCELLED"
end
local function selectEscape(root,s)
 local threat=danger(root)
 local floor=mapFloor(root.Position)
 if not threat or not floor then return end
 local candidates={}
 for _,radius in ipairs({14,24}) do
  for i=0,7 do
   local angle=i*math.pi/4
   local pos=root.Position+Vector3.new(math.cos(angle)*radius,0,math.sin(angle)*radius)
   local surface=mapFloor(pos)
   local safeDistance=(pos-threat.Position).Magnitude
   local away=flat(root.Position-threat.Position)
   local move=flat(pos-root.Position)
   if surface and math.abs(surface-floor)<2 and safeDistance>threat.Distance+6 and (away.Magnitude<.1 or move.Unit:Dot(away.Unit)>.15) then
    table.insert(candidates,{Point=pos,Score=safeDistance})
   end
  end
 end
 table.sort(candidates,function(a,b) return a.Score>b.Score end)
 for i=1,math.min(#candidates,4) do
  if not live(s) then return end
  local point=candidates[i].Point
  if lineClear(root.Position,point,B.Coins) then return point,direct(root.Position,point) end
  local points=route(root.Position,point,s)
  if points then return point,points end
 end
end
-- Independent round / bag monitor
 task.spawn(function()
 local lastHolder=nil;local lastBag=0;local lastMap=0;local lowSamples=0
 while B.Alive do
  if B.Enabled and inRound(P) then
   local _,root=character()
   if root then
    if os.clock()-lastMap>.7 then
     lastMap=os.clock()
     local map,holder=findMap(root)
     if holder then
      B.MissingAt=nil
      if not B.Round or lastHolder~=holder then
       B.Round=true;lastHolder=holder;B.Map=map;B.Coins=holder;lowSamples=0;resetRound("Map entered "..map.Name)
      else B.Map=map;B.Coins=holder end
      scanMap(root,holder)
     elseif B.Round then
      B.MissingAt=B.MissingAt or os.clock()
      if os.clock()-B.MissingAt>C.MapGrace then
       B.Round=false;B.Map=nil;B.Coins=nil;lastHolder=nil;resetRound("Map ended");B.Status="Waiting for round"
      end
     end
    end
    if os.clock()-lastBag>.4 then
     lastBag=os.clock();local full,count,info=bag();B.BagInfo=info
     if count~=nil then B.Count=count end
     if B.Round and full and not B.Full then
      B.Full=true;B.FullCount=count;mode("SURVIVAL","Bag full "..info);B.Status="Survival";log("BAG_FULL",info);save()
     elseif B.Round and B.Full and not full and count~=nil and (count==0 or (B.FullCount~=nil and count<B.FullCount)) then
      lowSamples+=1
      if lowSamples>=4 then resetRound("Bag counter reset");lowSamples=0 end
     else lowSamples=0 end
    end
   end
  end
  task.wait(.2)
 end
end)
-- Main worker
 task.spawn(function()
 while B.Alive do
  if not B.Enabled then task.wait(.4)
  elseif not inRound(P) then halt();B.Status="Waiting for next round";task.wait(.6)
  else
   local _,root=character()
   if not root then B.Status="Waiting for character";task.wait(.6)
   elseif not B.Round or not B.Coins then B.Status="Waiting for round";task.wait(.5)
   else
    local s=B.Serial
    if B.Mode=="SURVIVAL" then
     halt()
     local weapon=equipWhenFull()
     B.Status=weapon and ("Bag full - "..weapon.." equipped") or "Bag full - waiting"
     task.wait(.6)
    elseif B.Mode=="COLLECT" then
     local coin,points,flightRoute=selectCoin(root,B.Coins,s)
     if coin and live(s) then
      B.Stats.Routes+=1;B.Status=flightRoute and "Flying to snow tokens" or "Collecting snow tokens";log("TARGET_SELECTED",("distance=%.1f movement=%s rootY=%.1f coinY=%.1f"):format(dist(root.Position,coin.Position),flightRoute and "FLY" or "WALK",root.Position.Y,coin.Position.Y))
      local ok,result,nextCoin=pcall(follow,points,coin.Position,s,{Coin=coin,Holder=B.Coins,Flight=flightRoute})
      if ok and result=="STUCK" and not flightRoute and live(s) and coinOK(coin,B.Coins) then
       local _,retryRoot=character()
       if retryRoot then
        B.Stats.Repath+=1;B.Status="Recalculating route";log("REPATH","Stuck; retrying current token")
        local retryPoints=route(retryRoot.Position,coin.Position,s,true)
        if retryPoints and live(s) and coinOK(coin,B.Coins) then
         ok,result,nextCoin=pcall(follow,retryPoints,coin.Position,s,{Coin=coin,Holder=B.Coins})
        end
       end
      end
      if ok then
       log("NAV_END",result)
       if result=="RETARGET" then
        if live(s) and coinOK(nextCoin,B.Coins) then B.PriorityCoin=nextCoin end
       elseif result=="REACHED" then B.Stats.Reached+=1;B.BadCoins[coin]=os.clock()+2
       elseif result=="DANGER" then B.BadCoins[coin]=os.clock()+3
       elseif result=="HEIGHT_LIMIT" then B.BadCoins[coin]=os.clock()+3
       elseif result=="STUCK" or result=="TIMEOUT" then B.BadCoins[coin]=os.clock()+C.FailedCoinTTL end
      else halt();log("ERROR",result) end
      clearVisual()
     else
      local threat=danger(root)
      if live(s) and threat and threat.Distance<C.EvadeRadius then
       local target,escapePoints=selectEscape(root,s)
       if target and live(s) then
        B.FlightExpectedY=nil;B.Status="Avoiding murderer";log("EVADE","Moving away")
        local ok,result=pcall(follow,escapePoints,target,s,{Survival=true,Evade=true})
        if ok then log("EVADE_END",result) else halt();log("ERROR",result) end
        clearVisual()
       else B.Status="Murderer nearby - waiting";task.wait(.45) end
      else
       if B.Enabled then B.Status=B.MovementMode=="FLY" and "No safe flight route" or "Searching for snow tokens" end
       task.wait(.6)
      end
     end
    else task.wait(.3) end
   end
  end
  task.wait(.03)
 end
end)
task.spawn(function() while B.Alive do task.wait(15);save() end end)
-- Optional client-only role overlay. Independent of collection and path visuals.
local roleColors={
 murderer=Color3.fromRGB(255,75,75),
 sheriff=Color3.fromRGB(85,155,255),
 hero=Color3.fromRGB(255,205,65),
 innocent=Color3.fromRGB(80,225,135)
}
local espItems={}
local function removeESP(player)
 local item=espItems[player]
 if item then
  item.Highlight:Destroy()
  item.Label:Destroy()
  espItems[player]=nil
 end
end
local function clearRoleESP()
 for player in pairs(espItems) do removeESP(player) end
end
local function updateRoleESP()
 local seen={}
 for _,player in ipairs(Players:GetPlayers()) do
  local role=roleOf(player)
  local color=role and roleColors[role]
  local ch=player.Character
  local head=ch and ch:FindFirstChild("Head")
  local h=ch and ch:FindFirstChildOfClass("Humanoid")
  if player~=P and color and inRound(player) and ch and head and h and h.Health>0 then
   seen[player]=true
   local item=espItems[player]
   if item and item.Character~=ch then removeESP(player);item=nil end
   if not item then
    local highlight=Instance.new("Highlight")
    highlight.Name="DriftRoleESP";highlight.Adornee=ch
    highlight.DepthMode=Enum.HighlightDepthMode.AlwaysOnTop
    highlight.FillTransparency=.8;highlight.OutlineTransparency=.1;highlight.Parent=ch
    local billboard=Instance.new("BillboardGui")
    billboard.Name="DriftRoleLabel";billboard.Adornee=head;billboard.AlwaysOnTop=true
    billboard.Size=UDim2.fromOffset(170,34);billboard.StudsOffsetWorldSpace=Vector3.new(0,1.9,0);billboard.MaxDistance=300;billboard.Parent=PG
    local textLabel=Instance.new("TextLabel")
    textLabel.Size=UDim2.fromScale(1,1);textLabel.BackgroundTransparency=1
    textLabel.Font=Enum.Font.GothamBold;textLabel.TextSize=12;textLabel.TextStrokeTransparency=.25
    textLabel.TextWrapped=true;textLabel.Parent=billboard
    item={Character=ch,Highlight=highlight,Label=billboard,Text=textLabel}
    espItems[player]=item
   end
   item.Highlight.FillColor=color;item.Highlight.OutlineColor=color
   item.Text.TextColor3=color
   item.Text.Text=player.Name.." | "..role:sub(1,1):upper()..role:sub(2)
  end
 end
 for player in pairs(espItems) do if not seen[player] then removeESP(player) end end
end
task.spawn(function()
 while B.Alive do
  if B.RoleESP then updateRoleESP() end
  task.wait(.35)
 end
end)
-- GUI
local gui=Instance.new("ScreenGui");gui.Name="DriftV150";gui.ResetOnSpawn=false;gui.Parent=PG;B.Gui=gui
local panel=Instance.new("Frame");panel.Size=UDim2.fromOffset(290,392);panel.Position=UDim2.new(.5,-145,.5,-196);panel.BackgroundColor3=Color3.fromRGB(23,27,39);panel.BorderSizePixel=0;panel.Active=true;panel.Parent=gui
Instance.new("UICorner",panel).CornerRadius=UDim.new(0,10)
local function label(t,y,size)
 local l=Instance.new("TextLabel");l.BackgroundTransparency=1;l.Size=UDim2.new(1,-20,0,24);l.Position=UDim2.fromOffset(10,y);l.Text=t;l.TextColor3=Color3.new(1,1,1);l.TextSize=size or 13;l.Font=Enum.Font.Gotham;l.Parent=panel;return l
end
local title=label("Drift V1.5.0",8,19);title.Font=Enum.Font.GothamBold
local function button(t,y,color)
 local b=Instance.new("TextButton");b.Size=UDim2.new(1,-20,0,38);b.Position=UDim2.fromOffset(10,y);b.Text=t;b.TextColor3=Color3.new(1,1,1);b.TextSize=13;b.Font=Enum.Font.GothamBold;b.BackgroundColor3=color;b.Parent=panel;Instance.new("UICorner",b).CornerRadius=UDim.new(0,8);return b
end
local toggle=button("AUTO COLLECT: OFF",43,Color3.fromRGB(160,50,50))
local movementButton=button("MODE: LEGIT",87,Color3.fromRGB(45,95,150))
local show=button("SHOW PATH: ON",131,Color3.fromRGB(45,95,150))
local afkButton=button("ANTI-AFK: ON",175,Color3.fromRGB(35,145,80))
local flingButton=button("ANTI-FLING: ON",219,Color3.fromRGB(35,145,80))
local espButton=button("ROLE ESP: OFF",263,Color3.fromRGB(160,50,50))
local status=label("Ready",307,12)
local saveButton=button("SAVE LOG",343,Color3.fromRGB(55,75,110))
local drag=false;local start,origin
local header=Instance.new("Frame");header.BackgroundTransparency=1;header.Size=UDim2.new(1,0,0,40);header.Parent=panel
local function dragStart(input)
 if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then drag=true;start=input.Position;origin=panel.Position end
end
table.insert(B.Connections,header.InputBegan:Connect(dragStart))
table.insert(B.Connections,UIS.InputEnded:Connect(function(input) if input.UserInputType==Enum.UserInputType.MouseButton1 or input.UserInputType==Enum.UserInputType.Touch then drag=false end end))
table.insert(B.Connections,UIS.InputChanged:Connect(function(input)
 if not drag or (input.UserInputType~=Enum.UserInputType.MouseMovement and input.UserInputType~=Enum.UserInputType.Touch) then return end
 local d=input.Position-start;panel.Position=UDim2.new(origin.X.Scale,origin.X.Offset+d.X,origin.Y.Scale,origin.Y.Offset+d.Y)
end))
table.insert(B.Connections,toggle.MouseButton1Click:Connect(function()
 B.Enabled=not B.Enabled
 B.FlightExpectedY=nil
 if B.Enabled then
  local full,count=bag();B.Count=count
  if B.Full and not full then B.Full=false;B.FullCount=nil end
  mode(B.Full and "SURVIVAL" or "COLLECT","User enabled");B.Status="Starting"
 else mode("IDLE","User disabled");B.Status="Paused";clearVisual() end
 log("TOGGLE",B.Enabled and "ON" or "OFF")
end))
table.insert(B.Connections,movementButton.MouseButton1Click:Connect(function()
 B.Serial+=1;halt();clearVisual();B.FlightExpectedY=nil;B.PriorityCoin=nil;B.BadCoins={};B.LastSwitch=0
 B.MovementMode=B.MovementMode=="WALK" and "FLY" or "WALK"
 B.Status=B.Enabled and "Switching movement mode" or "Ready"
 log("MOVEMENT_MODE",B.MovementMode)
end))
table.insert(B.Connections,show.MouseButton1Click:Connect(function() B.ShowPath=not B.ShowPath;if not B.ShowPath then clearVisual() end end))
table.insert(B.Connections,afkButton.MouseButton1Click:Connect(function()
 B.AntiAFK=not B.AntiAFK
 log("AFK_TOGGLE",B.AntiAFK and "ON" or "OFF")
end))
table.insert(B.Connections,flingButton.MouseButton1Click:Connect(function()
 B.AntiFling=not B.AntiFling
 log("FLING_TOGGLE",B.AntiFling and "ON" or "OFF")
end))
table.insert(B.Connections,espButton.MouseButton1Click:Connect(function()
 B.RoleESP=not B.RoleESP
 if B.RoleESP then updateRoleESP() else clearRoleESP() end
 log("ROLE_ESP_TOGGLE",B.RoleESP and "ON" or "OFF")
end))
table.insert(B.Connections,saveButton.MouseButton1Click:Connect(function() log("MANUAL_SAVE","Requested");save() end))
task.spawn(function()
 while B.Alive do
  status.Text=B.Status
  toggle.Text=not B.Enabled and "AUTO COLLECT: OFF" or (B.Mode=="SURVIVAL" and "BAG FULL: WAITING" or "AUTO COLLECT: ON")
  toggle.BackgroundColor3=not B.Enabled and Color3.fromRGB(160,50,50) or (B.Mode=="SURVIVAL" and Color3.fromRGB(145,75,180) or Color3.fromRGB(35,145,80))
  movementButton.Text=B.MovementMode=="FLY" and "MODE: NON-LEGIT (FLIGHT)" or "MODE: LEGIT (WALK)"
  movementButton.BackgroundColor3=B.MovementMode=="FLY" and Color3.fromRGB(160,95,35) or Color3.fromRGB(45,95,150)
  show.Text=B.ShowPath and "SHOW PATH: ON" or "SHOW PATH: OFF"
  afkButton.Text=not B.AntiAFK and "ANTI-AFK: OFF" or (B.AfkError and "ANTI-AFK: ERROR | CHECK LOG" or "ANTI-AFK: ON")
  afkButton.BackgroundColor3=not B.AntiAFK and Color3.fromRGB(160,50,50) or (B.AfkError and Color3.fromRGB(160,95,35) or Color3.fromRGB(35,145,80))
  flingButton.Text=B.AntiFling and "ANTI-FLING: ON" or "ANTI-FLING: OFF"
  flingButton.BackgroundColor3=B.AntiFling and Color3.fromRGB(35,145,80) or Color3.fromRGB(160,50,50)
  espButton.Text=B.RoleESP and "ROLE ESP: ON" or "ROLE ESP: OFF"
  espButton.BackgroundColor3=B.RoleESP and Color3.fromRGB(35,145,80) or Color3.fromRGB(160,50,50)
  task.wait(.4)
 end
end)
function B:Destroy()
 if not self.Alive then return end
 self.Alive=false;self.Enabled=false;self.Serial+=1;self.ScanSerial+=1;halt()
 pcall(function() RS:UnbindFromRenderStep(bindName) end)
 for _,c in ipairs(self.Connections) do pcall(function() c:Disconnect() end) end
 log("SHUTDOWN","V1.5.0 stopped");save()
 clearRoleESP()
 if self.Visuals then self.Visuals:Destroy() end
 if self.Gui then self.Gui:Destroy() end
 if G.DriftFarm==self then G.DriftFarm=nil end
 if G.FisherCandyFarm==self then G.FisherCandyFarm=nil end
end
log("BOT_START","V1.5.0 ready; starts OFF; steering priority Character+1")
print("[Drift V1.5.0] Ready; enable AUTO COLLECT in the GUI")
print("[Drift V1.5.0] Log:",fname)
