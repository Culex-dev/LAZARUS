local SRC=[==[
do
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
KEY=Enum.KeyCode.K, -- tombol ON/OFF di keyboard (nil = tidak ada)
AFK=true,
AFK_MIN=40,AFK_MAX=90,
REJOIN=true,REJOIN_FILE="autofish_all.lua",
}
local gui,status
pcall(function()
gui=Instance.new("ScreenGui")
gui.Name="AutofishUI" gui.ResetOnSpawn=false gui.DisplayOrder=999 gui.IgnoreGuiInset=true
gui.Parent=pg
status=Instance.new("TextButton")
status.AutoButtonColor=false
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
local taps,rounds,hits,t0=0,0,0,os.clock()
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
pcall(function() if env.AFMENU_KILL then env.AFMENU_KILL() end end)
env.AF=nil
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
if why=="hilang" then rounds=rounds+1 end
hadGauge=false oz,wz=nil,nil
forceRelease()
end
local function setEnabled(v)
enabled=v
if not v then forceRelease() oz,wz,hadGauge=nil,nil,false else lastSeen=os.clock() end
applyCursor()
log(v and "ON" or "OFF")
end
pcall(function() status.Activated:Connect(function() setEnabled(not enabled) end) end)
if C.KEY then cn(UIS.InputBegan,function(i,gp) if not gp and i.KeyCode==C.KEY then setEnabled(not enabled) end end) end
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
hits=hits+1 log("Zona pindah")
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
tapped,lastTap,tapBusy=true,now,true taps=taps+1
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
if C.AFK then afkPulse() end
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
env.AF={C=C,set=setEnabled,apply=applyCursor,rejoin=rejoin,kill=env.AUTOFISH_KILL,log=log,status=status,
get=function() return {on=enabled,gauge=hadGauge,taps=taps,rounds=rounds,hits=hits,t0=t0} end}
forceRelease()
end)
if not okMain then log("ERROR FATAL:",errMain) end
end
do
local Players=game:GetService("Players")
local RS=game:GetService("RunService")
local UIS=game:GetService("UserInputService")
local lp=Players.LocalPlayer
local pg=lp:WaitForChild("PlayerGui")
local env=(typeof(getgenv)=="function" and getgenv()) or _G
pcall(function() if env.AFMENU_KILL then env.AFMENU_KILL() end end)
pcall(function() local o=pg:FindFirstChild("AutofishMenu") if o then o:Destroy() end end)
local AF=env.AF
if not AF then
warn("[Autofish] Inti gagal dimuat, menu dibatalkan")
pcall(function()
local g=Instance.new("ScreenGui") g.Name="AutofishMenu" g.Parent=pg
local l=Instance.new("TextLabel")
l.Size=UDim2.fromOffset(300,24) l.Position=UDim2.new(0.5,-150,0,60)
l.Text="Inti autofish gagal dimuat" l.TextColor3=Color3.new(1,0.4,0.4) l.BackgroundColor3=Color3.new(0,0,0)
l.Parent=g
task.delay(5,function() g:Destroy() end)
end)
return
end

local C=AF.C
-- KONFIGURASI MENU
local M={S=42,K=1.25,COLOR=Color3.new(0,0,0),ASSET=""} -- S ukuran logo, K skala menu, COLOR warna logo (putih jika kurang jelas)
local dead,conns=false,{}
local function cn(s,f) local c=s:Connect(f) conns[#conns+1]=c return c end

local LOGO=[=[
iVBORw0KGgoAAAANSUhEUgAAAEgAAABIAQMAAABvIyEEAAAABlBMVEUAAAD///+l2Z/dAAAAAnRSTlMA/1uRIrUAAAHOSURBVHja
bdIxixQHFAfw37xZd04YvCUcxwirLsQ0pplySSC7BEv9AlaCwtU2YhHM2lhKbFLlW+QDZMIux4kQD4Q0WgyiuOAhq+zheszeWLhN
IK/6Fa/4/3mP/5+srTf6tT39iqQxqsB2JV1A8gh3JlAhJaV3wJk1okAxRpbbUtZCdoLyNx3njvXm9QrDRKHqC0MTSfURtf3ilkyo
rd3UiIT1g4qJdGL8IpVUUm7e6FJFB68wSNO18v2btQUM7nYR6F3vIrKFI7ntOu3fS6rd7558OmuYNdn9elTnSqPp22kjD2Y/vGxm
KLg0XVHE0qiWNQaytMmm9aiqo/+0s6X395+vlY1fpj+5lCtH7Ye3z9omDzO/+8aMkn47JA9ccHuT6sre9xvd9sdGbWGj/eSfCUGS
X50jtjZH6UWNyy2NQlq0RaUImEEsN3uDtHty5uy/75aHOxH4EeNY6S7mDi0ikbOam0Sj6FSW6jAp7Q5OEknyl2u9nef322jTcXNU
r3/GK4XCnlR7kC+b5sXncKDQcU54jZW+8FEpDJEZC7WOpjJOklo4HVROH1ZC+5h2awLffs2fcrzm9FDQvefiIR3yrHUelNvtIt80
LP77t18ARxGfDevvhFsAAAAASUVORK5CYII=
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
if M.ASSET~="" then return M.ASSET end
if typeof(writefile)=="function" and typeof(getcustomasset)=="function" then
local ok,r=pcall(function() writefile("autofish_logo2.png",dec(LOGO)) return getcustomasset("autofish_logo2.png") end)
if ok then return r end
end
end

local okM,errM=pcall(function()
local E=Enum
local gui=Instance.new("ScreenGui")
gui.Name="AutofishMenu" gui.ResetOnSpawn=false gui.DisplayOrder=998 gui.IgnoreGuiInset=true
gui.Parent=pg
env.AFMENU_KILL=function()
dead=true
for _,c in ipairs(conns) do pcall(function() c:Disconnect() end) end
pcall(function() gui:Destroy() end)
end

local function mk(c,p,par)
local o=Instance.new(c)
for k,v in pairs(p) do o[k]=v end
o.Parent=par
return o
end
local function rnd(o,r) mk("UICorner",{CornerRadius=UDim.new(0,r)},o) end
local WH,BG,SB,CD,AC,DIM=Color3.new(1,1,1),Color3.fromRGB(8,12,22),Color3.fromRGB(14,19,32),Color3.fromRGB(24,30,46),Color3.fromRGB(0,170,255),Color3.fromRGB(150,160,180)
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
p.Font=p.Font or E.Font.Gotham p.TextSize=p.TextSize or 13
p.TextXAlignment=p.TextXAlignment or E.TextXAlignment.Left
return mk("TextLabel",p,par)
end

local S,K,W,H=M.S,M.K,520,320
local h=math.ceil(S/K)
local logo=logoAsset()

-- satu kesatuan: logo = tombol buka/tutup, menu tumbuh dari logo
local root=mk("Frame",{Size=UDim2.fromOffset(S,S),AnchorPoint=Vector2.new(1,0),Position=UDim2.new(1,-8,0.3,0),BackgroundTransparency=1},gui)
local body=mk("Frame",{Size=UDim2.fromOffset(W,H),BackgroundColor3=BG,BackgroundTransparency=0.1,BorderSizePixel=0,Visible=false},root)
rnd(body,8)
mk("UIScale",{Scale=K},body)
mk("ImageLabel",{Size=UDim2.fromOffset(190,190),AnchorPoint=Vector2.new(0.5,0.5),Position=UDim2.fromOffset(325,178),BackgroundTransparency=1,Image=logo or "",ImageTransparency=0.9},body)
local btn=mk("ImageButton",{Size=UDim2.fromOffset(S,S),BackgroundTransparency=1,AutoButtonColor=false,BorderSizePixel=0,Image=logo or "",ZIndex=3},root)
if not logo then lbl(btn,{Size=UDim2.fromScale(1,1),Text="AF",Font=E.Font.GothamBold,TextSize=14,TextColor3=M.COLOR,TextXAlignment=E.TextXAlignment.Center,ZIndex=4}) end
local lab=lbl(root,{Size=UDim2.fromOffset(S+16,12),Position=UDim2.new(0,-8,0,S+2),Font=E.Font.GothamBold,TextSize=9,TextStrokeTransparency=0.5,TextXAlignment=E.TextXAlignment.Center})

-- header
local tb=mk("Frame",{Position=UDim2.fromOffset(h+4,0),Size=UDim2.new(1,-(h+4),0,h),BackgroundTransparency=1},body)
lbl(tb,{Position=UDim2.fromOffset(6,0),Size=UDim2.new(1,-40,1,0),Text="CULEX AUTOFISH  [v2.0]",Font=E.Font.GothamBold,TextSize=14,TextColor3=AC})
mk("Frame",{Position=UDim2.fromOffset(0,h),Size=UDim2.new(1,0,0,2),BackgroundColor3=AC,BackgroundTransparency=0.35,BorderSizePixel=0},body)
local side=mk("Frame",{Position=UDim2.fromOffset(0,h+2),Size=UDim2.new(0,130,1,-(h+2)),BackgroundColor3=SB,BackgroundTransparency=0.2,BorderSizePixel=0},body)
rnd(side,8)

-- halaman & tab
local pages,tabs,nt={}, {},0
local function show(n)
for k,p in pairs(pages) do p.Visible=(k==n) end
for k,t in pairs(tabs) do t.b.BackgroundTransparency=(k==n) and 0 or 1 t.a.Visible=(k==n) end
end
local function newPage(name,title)
nt=nt+1
local b=mk("TextButton",{Size=UDim2.new(1,-10,0,34),Position=UDim2.fromOffset(5,8+(nt-1)*40),BackgroundColor3=CD,BorderSizePixel=0,Text="   "..name,Font=E.Font.GothamBold,TextSize=14,TextColor3=WH,TextXAlignment=E.TextXAlignment.Left,AutoButtonColor=false},side)
rnd(b,6)
local a=mk("Frame",{Size=UDim2.fromOffset(3,20),Position=UDim2.fromOffset(4,7),BackgroundColor3=AC,BorderSizePixel=0},b)
tabs[name]={b=b,a=a}
local f=mk("ScrollingFrame",{Position=UDim2.fromOffset(138,h+8),Size=UDim2.new(1,-146,1,-(h+14)),BackgroundTransparency=1,BorderSizePixel=0,ScrollBarThickness=3,AutomaticCanvasSize=E.AutomaticSize.Y,CanvasSize=UDim2.new(),Visible=false},body)
mk("UIListLayout",{Padding=UDim.new(0,6),SortOrder=E.SortOrder.LayoutOrder},f)
pages[name]=f
b.Activated:Connect(function() show(name) end)
local P={f=f,n=0}
local function add(c,p) P.n=P.n+1 p.LayoutOrder=P.n return mk(c,p,f) end
P.add=add
add("TextLabel",{Size=UDim2.new(1,0,0,30),BackgroundTransparency=1,Text=title,Font=E.Font.GothamBold,TextSize=20,TextColor3=WH,TextXAlignment=E.TextXAlignment.Left})
return P
end
local function head(P,t)
P.add("TextLabel",{Size=UDim2.new(1,0,0,20),BackgroundTransparency=1,Text=t,Font=E.Font.GothamBold,TextSize=13,TextColor3=AC,TextXAlignment=E.TextXAlignment.Left})
end
local function card(P,label,ht)
local c=P.add("Frame",{Size=UDim2.new(1,-6,0,ht or 38),BackgroundColor3=CD,BackgroundTransparency=0.1,BorderSizePixel=0})
rnd(c,6)
if label then lbl(c,{Position=UDim2.fromOffset(10,0),Size=UDim2.new(1,-130,1,0),Text=label}) end
return c
end
local sync={}
local function sw(P,label,get,set)
local c=card(P,label)
local b=mk("TextButton",{AnchorPoint=Vector2.new(1,0.5),Position=UDim2.new(1,-8,0.5,0),Size=UDim2.fromOffset(56,24),BorderSizePixel=0,Font=E.Font.GothamBold,TextSize=12,TextColor3=WH,AutoButtonColor=false},c)
rnd(b,12)
local function r()
local v=get()
b.Text=v and "ON" or "OFF"
b.BackgroundColor3=v and Color3.fromRGB(30,150,85) or Color3.fromRGB(95,40,48)
end
b.Activated:Connect(function() set(not get()) r() end)
r() sync[#sync+1]=r
end
local function stp(P,label,key,d,lo,hi,fmt)
local c=card(P,label)
local v=lbl(c,{AnchorPoint=Vector2.new(1,0.5),Position=UDim2.new(1,-40,0.5,0),Size=UDim2.fromOffset(56,24),TextXAlignment=E.TextXAlignment.Center,Font=E.Font.Code})
local function r() v.Text=string.format(fmt,C[key]) end
local function bt(t,x,dd)
local b=mk("TextButton",{AnchorPoint=Vector2.new(1,0.5),Position=UDim2.new(1,x,0.5,0),Size=UDim2.fromOffset(26,24),BackgroundColor3=SB,BorderSizePixel=0,Text=t,Font=E.Font.GothamBold,TextSize=16,TextColor3=AC,AutoButtonColor=false},c)
rnd(b,6)
b.Activated:Connect(function()
local n=math.floor((C[key]+dd)/d+0.5)*d
C[key]=math.max(lo,math.min(hi,n)) r()
end)
end
bt("-",-100,-d) bt("+",-8,d)
r()
end
local function act(P,label,txt,fn)
local c=card(P,label)
local b=mk("TextButton",{AnchorPoint=Vector2.new(1,0.5),Position=UDim2.new(1,-8,0.5,0),Size=UDim2.fromOffset(84,24),BackgroundColor3=AC,BorderSizePixel=0,Text=txt,Font=E.Font.GothamBold,TextSize=12,TextColor3=WH,AutoButtonColor=false},c)
rnd(b,6)
b.Activated:Connect(function() pcall(fn) end)
end
local info={}
local function row(P,k)
local c=card(P,k)
info[k]=lbl(c,{AnchorPoint=Vector2.new(1,0.5),Position=UDim2.new(1,-10,0.5,0),Size=UDim2.fromOffset(170,24),TextXAlignment=E.TextXAlignment.Right,Font=E.Font.Code,TextColor3=AC})
end

-- PROFIL
local P1=newPage("Profil","Profil")
local pc=card(P1,nil,96)
local av=mk("ImageLabel",{Position=UDim2.fromOffset(10,10),Size=UDim2.fromOffset(76,76),BackgroundColor3=BG,BorderSizePixel=0},pc)
rnd(av,38)
task.spawn(function()
pcall(function() av.Image=Players:GetUserThumbnailAsync(lp.UserId,E.ThumbnailType.HeadShot,E.ThumbnailSize.Size150x150) end)
end)
local ex="?"
pcall(function() ex=identifyexecutor() end)
lbl(pc,{Position=UDim2.fromOffset(96,6),Size=UDim2.new(1,-100,1,-10),Font=E.Font.Code,TextSize=12,TextYAlignment=E.TextYAlignment.Top,
Text=string.format("%s\n@%s\nID    : %d\nUmur  : %d hari\nExec  : %s\nDevice: %s",lp.DisplayName,lp.Name,lp.UserId,lp.AccountAge,tostring(ex),(UIS.TouchEnabled and not UIS.KeyboardEnabled) and "Mobile" or "PC")})
head(P1,"Tentang")
local pt=card(P1,nil,58)
lbl(pt,{Position=UDim2.fromOffset(10,0),Size=UDim2.new(1,-20,1,0),Font=E.Font.Gotham,TextSize=12,TextWrapped=true,TextColor3=DIM,
Text="Autofish otomatis: bar putih mengikuti zona oranye, tap PERFECT di tengah zona, anti-AFK dan auto rejoin."})

-- AUTOMATICALLY
local P2=newPage("Automatically","Automatically")
head(P2,"Auto Fish")
sw(P2,"Script (ON/OFF)",function() return AF.get().on end,function(v) AF.set(v) end)
sw(P2,"Auto-tap PERFECT",function() return C.TAP end,function(v) C.TAP=v end)
sw(P2,"Auto start fishing",function() return C.AUTO_START end,function(v) C.AUTO_START=v end)
sw(P2,"Auto recast (macet)",function() return C.RECAST>0 end,function(v) C.RECAST=v and 45 or 0 end)
sw(P2,"Balik arah kemudi",function() return C.INVERT end,function(v) C.INVERT=v end)
head(P2,"Kalibrasi")
stp(P2,"Tap lead (detik)","TAP_LEAD",0.005,0,0.15,"%.3f")
stp(P2,"Kemudi lead (detik)","LEAD",0.01,0,0.2,"%.2f")
stp(P2,"Lebar zona tap","TAP_RATIO",0.01,0.02,0.3,"%.2f")
head(P2,"Sistem")
sw(P2,"Sembunyikan kursor",function() return C.HIDE_CURSOR end,function(v) C.HIDE_CURSOR=v AF.apply() end)
sw(P2,"Anti-AFK",function() return C.AFK end,function(v) C.AFK=v end)
sw(P2,"Auto rejoin",function() return C.REJOIN end,function(v) C.REJOIN=v end)
sw(P2,"Label status",function() return AF.status.Visible end,function(v) AF.status.Visible=v end)
act(P2,"Pindah server","Rejoin",function() AF.rejoin() end)
act(P2,"Matikan script","Tutup",function() AF.kill() end)

-- INFO
local P3=newPage("Info","Info")
head(P3,"Akun & Game")
row(P3,"Gold") row(P3,"Permata") row(P3,"Luck") row(P3,"Cooler")
head(P3,"Sesi")
row(P3,"Status") row(P3,"Uptime") row(P3,"Tangkapan") row(P3,"Hit zona") row(P3,"Tap otomatis") row(P3,"FPS") row(P3,"Ping")

local function vis(o)
local c=o
while c and c~=pg do
if c:IsA("GuiObject") and not c.Visible then return false end
c=c.Parent
end
return true
end
local function fm(v)
if type(v)=="number" then
local t=tostring(math.floor(v)):reverse():gsub("(%d%d%d)","%1,"):reverse()
return (t:gsub("^,",""))
end
return tostring(v)
end
local function fromStats()
local g,m,l
local ls=lp:FindFirstChild("leaderstats")
if ls then
for _,v in ipairs(ls:GetChildren()) do
local n=v.Name:lower()
if n:find("coin") or n:find("gold") or n:find("cash") or n:find("money") then g=g or v.Value
elseif n:find("gem") or n:find("diamond") then m=m or v.Value
elseif n:find("luck") then l=l or v.Value end
end
end
for k,v in pairs(lp:GetAttributes()) do
local n=k:lower()
if n:find("luck") then l=l or v elseif n:find("gold") or n:find("coin") then g=g or v elseif n:find("gem") then m=m or v end
end
return g,m,l
end
local function fromHud()
local L,luck,cool,full={}
for _,d in ipairs(pg:GetDescendants()) do
if d:IsA("TextLabel") and d.Text~="" and not d:IsDescendantOf(gui) and vis(d) then
local t=d.Text
if d.AbsolutePosition.Y<110 and t:match("^[%d,%.]+[KMBkmb]?$") then L[#L+1]=d
elseif not luck and t:lower():find("luck") then luck=t
elseif not cool and t:match("^%d+/%d+$") then cool=t
elseif t:lower():find("cooler full") then full=true end
end
end
table.sort(L,function(a,b) return a.AbsolutePosition.X<b.AbsolutePosition.X end)
return {g=L[1] and L[1].Text,m=L[2] and L[2].Text,l=luck,c=cool,f=full}
end
local fps,acc,fr,lm,hud=60,0,0,-9,{}
local function refreshInfo()
local s=AF.get()
if os.clock()-lm>2 then lm=os.clock() hud=fromHud() end
local g,m,l=fromStats()
info.Gold.Text=fm(g or hud.g or "?")
info.Permata.Text=fm(m or hud.m or "?")
info.Luck.Text=fm(l or hud.l or "?")
info.Cooler.Text=hud.f and "PENUH" or fm(hud.c or "?")
info.Cooler.TextColor3=hud.f and Color3.fromRGB(255,110,110) or AC
info.Status.Text=s.on and (s.gauge and "Menangkap" or "Menunggu") or "OFF"
local u=math.floor(os.clock()-s.t0)
info.Uptime.Text=string.format("%d:%02d:%02d",math.floor(u/3600),math.floor(u%3600/60),u%60)
info.Tangkapan.Text=tostring(s.rounds)
info["Hit zona"].Text=tostring(s.hits)
info["Tap otomatis"].Text=tostring(s.taps)
info.FPS.Text=tostring(fps)
local ok,p=pcall(function() return math.floor(lp:GetNetworkPing()*1000) end)
info.Ping.Text=ok and (p.." ms") or "?"
end

local function refresh()
local on=AF.get().on
btn.ImageColor3=body.Visible and WH or M.COLOR
btn.ImageTransparency=on and 0 or 0.6
lab.Text=on and "ON" or "OFF"
lab.TextColor3=on and Color3.fromRGB(120,255,160) or Color3.fromRGB(255,120,120)
end
cn(RS.Heartbeat,function(dt)
acc=acc+dt fr=fr+1
if acc>=0.5 then
fps=math.floor(fr/acc+0.5) acc,fr=0,0
pcall(refresh)
if body.Visible then
for _,f in ipairs(sync) do f() end
pcall(refreshInfo)
end
end
end)

local function toggle()
local o=not body.Visible
body.Visible=o lab.Visible=not o
root.Size=o and UDim2.fromOffset(W*K,H*K) or UDim2.fromOffset(S,S)
refresh()
if o then pcall(refreshInfo) end
end
local mn=mk("TextButton",{Size=UDim2.fromOffset(30,24),Position=UDim2.new(1,-34,0,(h-24)/2),BackgroundTransparency=1,Text="-",Font=E.Font.GothamBold,TextSize=22,TextColor3=DIM},tb)
mn.Activated:Connect(toggle)
show("Profil")
dragify(tb,root)
dragify(btn,root,toggle)
refresh()
AF.log("menu siap")
end)
if not okM then AF.log("MENU ERROR:",errM) end
end
]==]
pcall(function() writefile("autofish_all.lua",SRC) end)
local f,e=loadstring(SRC)
if f then f() else warn("[Autofish] "..tostring(e)) end
