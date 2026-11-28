local Players=game:GetService("Players")
local RS=game:GetService("RunService")
local VIM=game:GetService("VirtualInputManager")
local VU=game:GetService("VirtualUser")
local GS=game:GetService("GuiService")
local UIS=game:GetService("UserInputService")
local TP=game:GetService("TeleportService")
local lp=Players.LocalPlayer
local pg=lp:WaitForChild("PlayerGui")
local env=(typeof(getgenv)=="function" and getgenv()) or _G
pcall(function() if env.AUTOFISH_KILL then env.AUTOFISH_KILL() end end)
pcall(function() local o=pg:FindFirstChild("AutofishUI") if o then o:Destroy() end end)
local dead,conns=false,{}
local function cn(s,f) local c=s:Connect(f) conns[#conns+1]=c return c end
local C={
MAX_X=0.45,
MIN_BAND=1.5,BAND=0.05,
LEAD=0.07,
SMOOTH=0.6,JUMP=30,
TAP=true,TAP_RATIO=0.07,TAP_MIN=5,
TAP_LEAD=0.03, -- naikkan jika tap telat
TAP_CD=0.12,
RESCAN=0.1,
INVERT=false,  -- true jika arah terbalik
SAFE_X=0.55,SAFE_Y=0.62,
AUTO_START=true,START_WAIT=2.5,START_RETRY=4,
RECAST=45,STUCK=8,
HIDE_CURSOR=true,
KEY=Enum.KeyCode.K, -- tombol ON/OFF (nil = tidak ada)
UI_SIZE=42,UI_ALPHA=0.35,
STATUS_SHOW=true,
LOGO_ASSET="",
AFK_MIN=40,AFK_MAX=90,
REJOIN=true,REJOIN_FILE="autofish.lua",
}
local gui,status
pcall(function()
gui=Instance.new("ScreenGui")
gui.Name="AutofishUI" gui.ResetOnSpawn=false gui.DisplayOrder=999 gui.IgnoreGuiInset=true
gui.Parent=pg
status=Instance.new("TextLabel")
status.AnchorPoint=Vector2.new(0.5,0)
status.Position=UDim2.new(0.5,0,0,40)
status.Size=UDim2.fromOffset(230,15)
status.BackgroundColor3=Color3.fromRGB(0,0,0)
status.BackgroundTransparency=0.6
status.TextTransparency=0.15
status.TextColor3=Color3.fromRGB(255,255,255)
status.Font=Enum.Font.Gotham
status.TextSize=10
status.TextTruncate=Enum.TextTruncate.AtEnd
status.Text="Autofish: memuat..."
status.Visible=C.STATUS_SHOW
status.Parent=gui
end)
local function setStatus(t) pcall(function() status.Text="Autofish: "..tostring(t) end) end
local function log(...)
local p={}
for _,v in ipairs({...}) do p[#p+1]=tostring(v) end
local t=table.concat(p," ")
warn("[Autofish] "..t)
setStatus(t)
end
local okMain,errMain=pcall(function()
local enabled,holding,holdVia=true,false,nil
local oz,wz,root,rootMiss,hadGauge
local now0=os.clock()
local lastScan,lastSeen,lastStart,lastRecast,lastMoved=0,now0,0,0,now0
local lastOY,lastWY,oPrev,wPrev,wVel,lastRise=0,0,0,0,0,0
local holdStart,lastMouse,lastTap,lastInj=0,0,0,0
local tapped,tapBusy,prevRel=false,false,nil
local origIcon=UIS.MouseIconEnabled
rootMiss=0
local function isOrange(c) return c.R>=0.65 and c.G>=0.2 and c.G<=0.85 and c.B<=0.35 end
local function isWhite(c) return c.R>=0.9 and c.G>=0.9 and c.B>=0.9 end
local function visible(o)
local c=o
while c and c~=pg do
if c:IsA("GuiObject") and not c.Visible then return false end
if c:IsA("ScreenGui") and not c.Enabled then return false end
c=c.Parent
end
return c==pg
end
local function applyCursor()
if C.HIDE_CURSOR and enabled then
if UIS.MouseIconEnabled then UIS.MouseIconEnabled=false end
elseif UIS.MouseIconEnabled~=origIcon then
UIS.MouseIconEnabled=origIcon
end
end
cn(UIS:GetPropertyChangedSignal("MouseIconEnabled"),function()
if C.HIDE_CURSOR and enabled and UIS.MouseIconEnabled then UIS.MouseIconEnabled=false end
end)
local function safePt()
local cam=workspace.CurrentCamera
local vp=cam and cam.ViewportSize or Vector2.new(1920,1080)
return vp.X*C.SAFE_X,vp.Y*C.SAFE_Y
end
local function pressDown()
lastInj=os.clock()
local x,y=safePt()
if typeof(mousemoveabs)=="function" and os.clock()-lastMouse>0.5 then
lastMouse=os.clock()
pcall(mousemoveabs,x,y)
end
if typeof(mouse1press)=="function" and typeof(mouse1release)=="function" then
pcall(mouse1press) holdVia="exec"
else
pcall(function() VIM:SendMouseButtonEvent(x,y,0,true,game,1) end) holdVia="vim"
end
end
local function pressUp()
lastInj=os.clock()
local x,y=safePt()
if holdVia=="exec" or (holdVia==nil and typeof(mouse1release)=="function") then
pcall(mouse1release)
else
pcall(function() VIM:SendMouseButtonEvent(x,y,0,false,game,1) end)
end
end
local function setHold(s)
if s==holding then return end
holding=s
if s then holdStart=os.clock() pressDown() else pressUp() end
end
local function forceRelease() holding=false pressUp() holdVia=nil end
env.AUTOFISH_KILL=function()
dead=true
for _,c in ipairs(conns) do pcall(function() c:Disconnect() end) end
pcall(forceRelease)
pcall(function() UIS.MouseIconEnabled=origIcon end)
pcall(function() gui:Destroy() end)
end
cn(UIS.TextBoxFocused,function(t)
local c
c=t.FocusLost:Connect(function(en)
c:Disconnect()
if not en and not dead and os.clock()-lastInj<0.25 then
task.defer(function() pcall(function() t:CaptureFocus() end) end)
end
end)
end)
local function findBtn(exact)
for _,d in ipairs(pg:GetDescendants()) do
if (d:IsA("TextButton") or d:IsA("TextLabel")) and visible(d) then
local t=string.lower((d.Text:gsub("%s+"," "):gsub("^%s+",""):gsub("%s+$","")))
if t==exact then
return (d:IsA("GuiButton") and d) or d:FindFirstAncestorWhichIsA("GuiButton") or d
end
end
end
end
local function clickGui(o)
forceRelease()
if typeof(firesignal)=="function" and o:IsA("GuiButton") then
if pcall(function() firesignal(o.MouseButton1Down) firesignal(o.MouseButton1Click) firesignal(o.Activated) end) then return end
end
local p,s=o.AbsolutePosition,o.AbsoluteSize
if s.X<4 or s.Y<4 then return end
local x,y=p.X+s.X/2,p.Y+s.Y/2+GS:GetGuiInset().Y
if typeof(mousemoveabs)=="function" then pcall(mousemoveabs,x,y) end
pcall(function()
VIM:SendMouseButtonEvent(x,y,0,true,game,1)
task.wait(0.06)
VIM:SendMouseButtonEvent(x,y,0,false,game,1)
end)
end
local function startFishing()
if findBtn("stop fishing") then return end
local b=findBtn("start fishing")
if b then log("Start Fishing") clickGui(b) end
end
local function recast()
local b=findBtn("stop fishing")
if b then
log("Recast")
clickGui(b)
task.wait(1.2)
startFishing()
end
end
local function scan(r,sw)
local os_,ws={},{}
for _,d in ipairs(r:GetDescendants()) do
if d:IsA("Frame") and d.BackgroundTransparency<0.5 then
local s,p=d.AbsoluteSize,d.AbsolutePosition
if s.X>=6 and s.Y>=2 and (p.X+s.X/2)<=sw*C.MAX_X then
local c=d.BackgroundColor3
if s.Y>=20 and isOrange(c) and visible(d) then os_[#os_+1]=d
elseif s.Y<=16 and isWhite(c) and visible(d) then ws[#ws+1]=d end
end
end
end
for _,o in ipairs(os_) do
local ox,ow=o.AbsolutePosition.X,o.AbsoluteSize.X
for _,w in ipairs(ws) do
local wx=w.AbsolutePosition.X+w.AbsoluteSize.X/2
if wx>=ox-20 and wx<=ox+ow+20 then return o,w end
end
end
end
local function valid(o) return o and o.Parent and o.AbsoluteSize.X>0 and visible(o) end
local function dropGauge(why)
if hadGauge then log("Gauge lepas:",why) end
hadGauge=false oz,wz=nil,nil
forceRelease()
end
local function step(dt)
if not enabled then return end
local cam=workspace.CurrentCamera
local vp=cam and cam.ViewportSize or Vector2.new(1920,1080)
local now=os.clock()
if not (valid(oz) and valid(wz)) then
if oz or wz then dropGauge("hilang") end
if holding then forceRelease() end
if now-lastScan<C.RESCAN then return end
lastScan=now
local r=(root and root.Parent) and root or pg
oz,wz=scan(r,vp.X)
if not oz and r~=pg then
rootMiss=rootMiss+1
if rootMiss>=8 then root,rootMiss=nil,0 end
end
if oz then
rootMiss=0
root=oz:FindFirstAncestorWhichIsA("ScreenGui") or root
hadGauge=true lastSeen=now lastMoved=now
lastOY,lastWY=oz.AbsolutePosition.Y,wz.AbsolutePosition.Y
oPrev=lastOY+oz.AbsoluteSize.Y/2
wPrev=lastWY+wz.AbsoluteSize.Y/2
wVel,lastRise=0,now
tapped,tapBusy,prevRel=false,false,nil
log("Gauge ditemukan")
return
end
local idle=now-lastSeen
if C.AUTO_START and idle>=C.START_WAIT and now-lastStart>=C.START_RETRY then
lastStart=now task.spawn(startFishing)
end
if C.RECAST>0 and idle>=C.RECAST and now-lastRecast>=C.RECAST then
lastRecast=now lastSeen=now task.spawn(recast)
end
return
end
lastSeen=now
local oY,wY=oz.AbsolutePosition.Y,wz.AbsolutePosition.Y
if math.abs(oY-lastOY)>0.5 or math.abs(wY-lastWY)>0.5 then
lastMoved=now lastOY,lastWY=oY,wY
elseif now-lastMoved>C.STUCK then
dropGauge("macet") lastMoved=now
return
end
local oH=oz.AbsoluteSize.Y
local oC=oY+oH/2
local wC=wY+wz.AbsoluteSize.Y/2
wVel=wVel+((wC-wPrev)/math.max(dt,1/240)-wVel)*C.SMOOTH
if math.abs(oC-oPrev)>math.max(C.JUMP,oH*0.5) then
lastRise=now tapped,prevRel=false,nil
log("Zona pindah")
end
oPrev,wPrev=oC,wC
local ep=(wC+wVel*C.LEAD)-oC
local band=math.max(C.MIN_BAND,oH*C.BAND)
local up,down=ep>band,ep<-band
if C.INVERT then up,down=down,up end
if not tapBusy then
if up then setHold(true) elseif down then setHold(false) end
end
if C.TAP then
local rel=(wC+wVel*C.TAP_LEAD)-oC
local tb=math.max(C.TAP_MIN,oH*C.TAP_RATIO)
local crossed=prevRel~=nil and prevRel*rel<=0
prevRel=rel
local inside=math.abs(wC-oC)<=oH/2
if inside and (math.abs(rel)<=tb or crossed) and not tapped and not tapBusy and now-lastTap>=C.TAP_CD then
tapped,lastTap,tapBusy=true,now,true
task.spawn(function()
if holding then pressUp() task.wait(0.02) pressDown()
else pressDown() task.wait(0.03) pressUp() end
tapBusy=false
end)
elseif math.abs(wC-oC)>oH/2+6 then
tapped=false
end
end
if holding and not C.INVERT then
if wVel<-20 then lastRise=now end
if (wC-oC)>(oH/2+band) and now-holdStart>0.5 and now-lastRise>0.5 then
log("Klik tak merespons, ulang")
forceRelease() holding=true pressDown()
holdStart,lastRise=now,now
end
end
end
local lastErr
cn(RS.Heartbeat,function(dt)
local ok,e=pcall(step,dt)
if not ok and e~=lastErr then lastErr=e log("ERROR:",e) end
end)
local function afkPulse()
pcall(function() VU:CaptureController() VU:ClickButton2(Vector2.new()) end)
pcall(function()
local x,y=safePt()
local j=math.random(-4,4)
VIM:SendMouseMoveEvent(x+j,y-j,game)
end)
pcall(function()
VIM:SendKeyEvent(true,Enum.KeyCode.F13,false,game)
task.wait(0.05)
VIM:SendKeyEvent(false,Enum.KeyCode.F13,false,game)
end)
pcall(function()
local cam=workspace.CurrentCamera
local cf=cam and cam.CFrame or CFrame.new()
VU:CaptureController()
VU:Button2Down(Vector2.new(0,0),cf)
task.wait(0.1)
VU:Button2Up(Vector2.new(0,0),cf)
end)
end
cn(lp.Idled,function() task.spawn(afkPulse) end)
task.spawn(function()
while not dead do
task.wait(math.random(C.AFK_MIN,C.AFK_MAX))
if dead then break end
afkPulse()
end
end)
local rejoining=false
local function rejoin()
if dead or rejoining or not C.REJOIN then return end
rejoining=true
log("Terputus, rejoin...")
local q=queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
if q and typeof(isfile)=="function" and isfile(C.REJOIN_FILE) then
pcall(q,'loadstring(readfile("'..C.REJOIN_FILE..'"))()')
end
task.wait(3)
pcall(function() TP:TeleportToPlaceInstance(game.PlaceId,game.JobId,lp) end)
task.wait(10)
pcall(function() TP:Teleport(game.PlaceId,lp) end)
task.wait(15)
rejoining=false
end
task.spawn(function()
pcall(function()
cn(GS.ErrorMessageChanged,function()
local m=GS:GetErrorMessage()
if m and m~="" then task.spawn(rejoin) end
end)
end)
pcall(function()
local g=game:GetService("CoreGui"):WaitForChild("RobloxPromptGui",15)
local ov=g and g:WaitForChild("promptOverlay",15)
if ov then cn(ov.ChildAdded,function(c) if c.Name=="ErrorPrompt" then task.spawn(rejoin) end end) end
end)
end)
local LOGO=[=[
iVBORw0KGgoAAAANSUhEUgAAAEAAAABAAQAAAACCEkxzAAABkUlEQVR42k2Sz2oTURhHz/1mTIKEdqQbhUDSN3BZEJxZunDhG9hH
KLgSlVwR6yu4a8CXcNerbiKIyQOUZsRKstLR+GfG3szPRSl4Vmd9OE5cYPwnzl1Ik4QRIJVSVzLaJZwEUJSkXIZ5UAE6P5Y2Mxmr
EbQ1xlkGcYAx7eHrLYwsirKLMemUcZ5iKsgi5q0l7dUjguFJKxw0ivUw15EB6Qgq+4tBQWF9eHIfbhLHunUi5ZROL2/Id5mVww87
dXfNQu7TC69zZqp3pkOt7Trdqi75af2NA1es7MovhUR37nG63SZhXD1MDq7uVr+fdx6zqJI3z8J2w5GU9aSGhdrR4ViNQfv+WgCr
2JRxHzNgdgh1CvbqXXIZswKD+vZbgKXWe4Nv+mOQJgEqgwpqsD60IWNlsJKPkHaYP/3cIRhM0t2EzBIV8uYnRuutcAHaBzqO+jhG
ufKoKKOkMCLGgcA3GHt4xw+MQQvhDGPLwf4UFB9Jp7kMew1fC5CW0lIy+AJ3wWCefe8AUg5RQlI9lOQut/kHWMPY+w7s7mgAAAAA
SUVORK5CYII=
]=]
local B64="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function dec(d)
d=d:gsub("[^"..B64.."=]","")
local o,b,n={},0,0
for i=1,#d do
local c=d:sub(i,i)
if c=="=" then break end
b=b*64+(B64:find(c,1,true)-1)
n=n+6
if n>=8 then n=n-8 local v=2^n o[#o+1]=string.char(math.floor(b/v)%256) b=b%v end
end
return table.concat(o)
end
local function logoAsset()
if C.LOGO_ASSET~="" then return C.LOGO_ASSET end
if typeof(writefile)=="function" and typeof(getcustomasset)=="function" then
local ok,r=pcall(function() writefile("autofish_logo.png",dec(LOGO)) return getcustomasset("autofish_logo.png") end)
if ok then return r end
end
end

pcall(function()
local E=Enum
local function mk(c,p,par)
local o=Instance.new(c)
for k,v in pairs(p) do o[k]=v end
o.Parent=par
return o
end
local function rnd(o,r) mk("UICorner",{CornerRadius=UDim.new(0,r)},o) end
local WH,BG,PN,DIM=Color3.new(1,1,1),Color3.fromRGB(14,14,14),Color3.fromRGB(32,32,32),Color3.fromRGB(150,150,150)
local function isIn(i) return i.UserInputType==E.UserInputType.MouseButton1 or i.UserInputType==E.UserInputType.Touch end
local function dragify(h,t,tap)
local d,ds,sp,mv=false,nil,nil,false
h.InputBegan:Connect(function(i) if isIn(i) then d,mv=true,false ds,sp=i.Position,t.Position end end)
cn(UIS.InputChanged,function(i)
if d and (i.UserInputType==E.UserInputType.MouseMovement or i.UserInputType==E.UserInputType.Touch) then
local v=i.Position-ds
if v.Magnitude>8 then mv=true end
if mv then t.Position=UDim2.new(sp.X.Scale,sp.X.Offset+v.X,sp.Y.Scale,sp.Y.Offset+v.Y) end
end
end)
cn(UIS.InputEnded,function(i) if d and isIn(i) then d=false if not mv and tap then tap() end end end)
end
local function lbl(par,p)
p.BackgroundTransparency=1 p.TextColor3=p.TextColor3 or WH
p.Font=p.Font or E.Font.Gotham p.TextSize=p.TextSize or 12
p.TextXAlignment=p.TextXAlignment or E.TextXAlignment.Left
return mk("TextLabel",p,par)
end

local S,W,H=C.UI_SIZE,330,206
local logo=logoAsset()
-- satu kesatuan: logo = tombol buka/tutup menu, menu tumbuh dari logo
local root=mk("Frame",{Size=UDim2.fromOffset(S,S),AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,-8,0.3,0),BackgroundTransparency=1},gui)
local body=mk("Frame",{Size=UDim2.fromScale(1,1),BackgroundColor3=BG,BackgroundTransparency=0.04,BorderSizePixel=0,Visible=false},root)
rnd(body,10)
local btn=mk("ImageButton",{Size=UDim2.fromOffset(S,S),BackgroundColor3=WH,AutoButtonColor=false,BorderSizePixel=0,Image=logo or "",ZIndex=3},root)
mk("UICorner",{CornerRadius=UDim.new(1,0)},btn)
if not logo then lbl(btn,{Size=UDim2.fromScale(1,1),Text="AF",Font=E.Font.GothamBold,TextSize=14,TextColor3=Color3.new(0,0,0),TextXAlignment=E.TextXAlignment.Center,ZIndex=4}) end
local ring=mk("UIStroke",{Thickness=2},btn)
local lab=lbl(root,{Size=UDim2.fromOffset(S+16,12),Position=UDim2.new(0,-8,0,S+2),Font=E.Font.GothamBold,TextSize=9,TextStrokeTransparency=0.5,TextXAlignment=E.TextXAlignment.Center})
local tb=mk("Frame",{Position=UDim2.fromOffset(S+4,0),Size=UDim2.new(1,-(S+4),0,S),BackgroundTransparency=1},body)
lbl(tb,{Position=UDim2.fromOffset(6,0),Size=UDim2.new(1,-36,1,0),Text="CULEX AUTOFISH",Font=E.Font.GothamBold,TextSize=13})

local pages,tabs,sync={},{},{}
local function show(n)
for k,p in pairs(pages) do p.Visible=(k==n) end
for k,b in pairs(tabs) do b.BackgroundColor3=(k==n) and PN or BG end
end
local function page(n,i)
local b=mk("TextButton",{Size=UDim2.fromOffset(84,28),Position=UDim2.fromOffset(6,S+6+(i-1)*32),BackgroundColor3=BG,BorderSizePixel=0,Text=n,Font=E.Font.GothamBold,TextSize=12,TextColor3=WH,AutoButtonColor=false},body)
rnd(b,6) tabs[n]=b
local p=mk("Frame",{Position=UDim2.fromOffset(96,S+6),Size=UDim2.new(1,-102,1,-(S+12)),BackgroundColor3=PN,BorderSizePixel=0,Visible=false},body)
rnd(p,8) pages[n]=p
b.Activated:Connect(function() show(n) end)
return p
end
local function sw(par,y,name,get,set)
lbl(par,{Position=UDim2.fromOffset(8,y),Size=UDim2.new(1,-70,0,22),Text=name})
local b=mk("TextButton",{Position=UDim2.new(1,-56,0,y),Size=UDim2.fromOffset(48,22),BorderSizePixel=0,Font=E.Font.GothamBold,TextSize=11,TextColor3=WH,AutoButtonColor=false},par)
rnd(b,11)
local function r()
local v=get()
b.Text=v and "ON" or "OFF"
b.BackgroundColor3=v and Color3.fromRGB(34,160,90) or Color3.fromRGB(110,40,40)
end
b.Activated:Connect(function() set(not get()) r() end)
r() sync[#sync+1]=r
end

local function refresh()
if enabled then
ring.Color=Color3.fromRGB(60,220,120) lab.Text="ON" lab.TextColor3=Color3.fromRGB(120,255,160)
btn.ImageTransparency=C.UI_ALPHA btn.BackgroundTransparency=C.UI_ALPHA
else
ring.Color=Color3.fromRGB(220,70,70) lab.Text="OFF" lab.TextColor3=Color3.fromRGB(255,120,120)
btn.ImageTransparency=0.5 btn.BackgroundTransparency=0.5
end
end
local function setEnabled(v)
enabled=v
if not v then forceRelease() oz,wz,hadGauge=nil,nil,false else lastSeen=os.clock() end
applyCursor() refresh()
for _,f in ipairs(sync) do f() end
log(v and "ON" or "OFF")
end

-- tab Profil
local P1=page("Profil",1)
local av=mk("ImageLabel",{Position=UDim2.fromOffset(8,8),Size=UDim2.fromOffset(56,56),BackgroundColor3=BG,BorderSizePixel=0},P1)
rnd(av,28)
task.spawn(function()
pcall(function() av.Image=Players:GetUserThumbnailAsync(lp.UserId,E.ThumbnailType.HeadShot,E.ThumbnailSize.Size100x100) end)
end)
local ex="?"
pcall(function() ex=identifyexecutor() end)
lbl(P1,{Position=UDim2.fromOffset(72,6),Size=UDim2.new(1,-76,1,-10),Font=E.Font.Code,TextSize=11,TextYAlignment=E.TextYAlignment.Top,
Text=string.format("%s\n@%s\nID  : %d\nUmur: %d hari\nMember: %s\nExec: %s\nOS  : %s",lp.DisplayName,lp.Name,lp.UserId,lp.AccountAge,lp.MembershipType.Name,tostring(ex),(UIS.TouchEnabled and not UIS.KeyboardEnabled) and "Mobile" or "PC")})

-- tab Status (+ opsi)
local P2=page("Status",2)
sw(P2,6,"Script",function() return enabled end,setEnabled)
sw(P2,30,"Auto-tap",function() return C.TAP end,function(v) C.TAP=v end)
sw(P2,54,"Sembunyi kursor",function() return C.HIDE_CURSOR end,function(v) C.HIDE_CURSOR=v applyCursor() end)
sw(P2,78,"Auto rejoin",function() return C.REJOIN end,function(v) C.REJOIN=v end)
local st=lbl(P2,{Position=UDim2.fromOffset(8,106),Size=UDim2.new(1,-12,0,34),Font=E.Font.Code,TextSize=11,TextYAlignment=E.TextYAlignment.Top})
local fps,acc,fr,lm,coin,gem=60,0,0,-9,"?","?"
local function money()
local c,g
local ls=lp:FindFirstChild("leaderstats")
if ls then
for _,v in ipairs(ls:GetChildren()) do
local n=v.Name:lower()
if not c and (n:find("coin") or n:find("cash") or n:find("money") or n:find("gold")) then c=v.Value end
if not g and (n:find("gem") or n:find("diamond") or n:find("crystal")) then g=v.Value end
end
end
if not (c and g) then
local L={}
for _,d in ipairs(pg:GetDescendants()) do
if d:IsA("TextLabel") and d.Visible and d.AbsolutePosition.Y<110 and d.Text:match("^[%d,%.]+[KMBkmb]?$") and not d:IsDescendantOf(gui) then L[#L+1]=d end
end
table.sort(L,function(a,b) return a.AbsolutePosition.X<b.AbsolutePosition.X end)
c=c or (L[1] and L[1].Text) g=g or (L[2] and L[2].Text)
end
return c,g
end
local function stats()
if os.clock()-lm>2 then
lm=os.clock()
local c,g=money()
coin,gem=c or "?",g or "?"
end
st.Text=string.format("FPS %d   Gauge %s\nKoin %s   Permata %s",fps,hadGauge and "aktif" or "idle",tostring(coin),tostring(gem))
end
cn(RS.Heartbeat,function(dt)
acc=acc+dt fr=fr+1
if acc>=0.5 then
fps=math.floor(fr/acc+0.5) acc,fr=0,0
if body.Visible then pcall(stats) end
end
end)

local function toggle()
local o=not body.Visible
body.Visible=o lab.Visible=not o
root.Size=o and UDim2.fromOffset(W,H) or UDim2.fromOffset(S,S)
if o then pcall(stats) end
end
local mn=mk("TextButton",{Size=UDim2.fromOffset(30,24),Position=UDim2.new(1,-34,0,(S-24)/2),BackgroundTransparency=1,Text="-",Font=E.Font.GothamBold,TextSize=22,TextColor3=DIM},tb)
mn.Activated:Connect(toggle)
show("Profil")
dragify(tb,root)
dragify(btn,root,toggle)
if C.KEY then cn(UIS.InputBegan,function(i,gp) if not gp and i.KeyCode==C.KEY then setEnabled(not enabled) end end) end
refresh() applyCursor()
setStatus("siap (ON)")
end)

forceRelease()
end)
if not okMain then log("ERROR FATAL:",errMain) end
