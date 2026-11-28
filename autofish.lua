local Players=game:GetService("Players")
local RS=game:GetService("RunService")
local VIM=game:GetService("VirtualInputManager")
local VU=game:GetService("VirtualUser")
local GS=game:GetService("GuiService")
local UIS=game:GetService("UserInputService")
local TP=game:GetService("TeleportService")
local lp=Players.LocalPlayer
local pg=lp:WaitForChild("PlayerGui")

-- KONFIGURASI
local C={
MAX_X=0.45,      -- gauge ada di sisi kiri layar
MIN_BAND=1.5,BAND=0.05, -- toleransi kemudi (px / fraksi tinggi zona)
LEAD=0.07,       -- prediksi kemudi (detik)
SMOOTH=0.6,JUMP=30,
TAP=true,        -- auto-tap PERFECT di tengah zona
TAP_RATIO=0.07,TAP_MIN=5,
TAP_LEAD=0.03,   -- naikkan jika tap telat
TAP_CD=0.12,
RESCAN=0.1,
INVERT=false,    -- true jika arah terbalik
SAFE_X=0.55,SAFE_Y=0.62, -- titik klik aman (rasio layar)
AUTO_START=true,START_WAIT=2.5,START_RETRY=4,
RECAST=45,       -- detik tanpa gauge -> Stop lalu Start (0=mati)
STUCK=8,
HIDE_CURSOR=true,
KEY=Enum.KeyCode.K, -- tombol ON/OFF (nil = tidak ada)
UI_SIZE=34,      -- ukuran tombol (px), dulu 64
UI_ALPHA=0.35,   -- transparansi tombol saat ON (0=solid)
STATUS_SHOW=true,-- false = sembunyikan label status di atas
LOGO_ASSET="",
AFK_MIN=40,AFK_MAX=90, -- detik, jeda acak antar anti-idle
REJOIN=true,REJOIN_FILE="autofish.lua",
}

-- label status (error tampil di layar)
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
local holdStart,lastMouse,lastTap=0,0,0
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
UIS:GetPropertyChangedSignal("MouseIconEnabled"):Connect(function()
if C.HIDE_CURSOR and enabled and UIS.MouseIconEnabled then UIS.MouseIconEnabled=false end
end)

-- INPUT (selalu di titik aman)
local function safePt()
local cam=workspace.CurrentCamera
local vp=cam and cam.ViewportSize or Vector2.new(1920,1080)
return vp.X*C.SAFE_X,vp.Y*C.SAFE_Y
end
local function pressDown()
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

-- KLIK GUI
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
if findBtn("stop fishing") then return end -- sudah memancing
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

-- DETEKSI GAUGE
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

-- LOOP UTAMA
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

-- kemudi: bang-bang menuju tengah zona
local ep=(wC+wVel*C.LEAD)-oC
local band=math.max(C.MIN_BAND,oH*C.BAND)
local up,down=ep>band,ep<-band
if C.INVERT then up,down=down,up end
if not tapBusy then
if up then setHold(true) elseif down then setHold(false) end
end

-- auto-tap PERFECT saat melintas tengah zona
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

-- klik tertelan -> tekan ulang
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
RS.Heartbeat:Connect(function(dt)
local ok,e=pcall(step,dt)
if not ok and e~=lastErr then lastErr=e log("ERROR:",e) end
end)

-- ANTI-AFK (berlapis, jeda acak)
-- 1) VirtualUser klik kanan  2) gerak mouse kecil  3) tombol F13 (jarang di-bind)
-- 4) drag kamera klik kanan. Jalan terus walau autofish OFF.
local lastAfk=0
local function afkPulse()
lastAfk=os.clock()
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
lp.Idled:Connect(function() task.spawn(afkPulse) end)
task.spawn(function()
while true do
task.wait(math.random(C.AFK_MIN,C.AFK_MAX))
afkPulse()
end
end)

-- REJOIN
local rejoining=false
local function rejoin()
if rejoining or not C.REJOIN then return end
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
GS.ErrorMessageChanged:Connect(function()
local m=GS:GetErrorMessage()
if m and m~="" then task.spawn(rejoin) end
end)
end)
pcall(function()
local g=game:GetService("CoreGui"):WaitForChild("RobloxPromptGui",15)
local ov=g and g:WaitForChild("promptOverlay",15)
if ov then ov.ChildAdded:Connect(function(c) if c.Name=="ErrorPrompt" then task.spawn(rejoin) end end) end
end)
end)

-- UI ON/OFF
local LOGO=[=[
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
]=]
local B64="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local function dec(d)
if typeof(base64_decode)=="function" then return base64_decode(d) end
if typeof(crypt)=="table" and crypt.base64decode then return crypt.base64decode(d) end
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
local btn=Instance.new("ImageButton")
btn.Size=UDim2.fromOffset(C.UI_SIZE,C.UI_SIZE)
btn.Position=UDim2.new(1,-(C.UI_SIZE/2+8),0.3,0)
btn.AnchorPoint=Vector2.new(0.5,0.5)
btn.BackgroundColor3=Color3.fromRGB(15,15,15)
btn.AutoButtonColor=false
btn.BorderSizePixel=0
btn.Parent=gui
Instance.new("UICorner",btn).CornerRadius=UDim.new(1,0)
local img=logoAsset()
if img then btn.Image=img
else
local t=Instance.new("TextLabel")
t.BackgroundTransparency=1 t.Size=UDim2.fromScale(1,1) t.Text="AF"
t.Font=Enum.Font.GothamBold t.TextScaled=true t.TextColor3=Color3.new(1,1,1)
t.Parent=btn
end
local ring=Instance.new("UIStroke",btn)
ring.Thickness=2
local lab=Instance.new("TextLabel")
lab.BackgroundTransparency=1
lab.Size=UDim2.fromOffset(C.UI_SIZE+16,12)
lab.Position=UDim2.new(0.5,0,1,2)
lab.AnchorPoint=Vector2.new(0.5,0)
lab.Font=Enum.Font.GothamBold lab.TextSize=9 lab.TextStrokeTransparency=0.5
lab.Parent=btn

local function refresh()
if enabled then
ring.Color=Color3.fromRGB(60,220,120) lab.Text="ON"
lab.TextColor3=Color3.fromRGB(120,255,160)
btn.ImageColor3=Color3.new(1,1,1) btn.ImageTransparency=C.UI_ALPHA
btn.BackgroundTransparency=C.UI_ALPHA
else
ring.Color=Color3.fromRGB(220,70,70) lab.Text="OFF"
lab.TextColor3=Color3.fromRGB(255,120,120)
btn.ImageColor3=Color3.fromRGB(120,120,120) btn.ImageTransparency=0.5
btn.BackgroundTransparency=0.5
end
end
local function setEnabled(v)
enabled=v
if not v then forceRelease() oz,wz,hadGauge=nil,nil,false else lastSeen=os.clock() end
applyCursor() refresh()
log(v and "ON" or "OFF")
end

-- tap = ON/OFF, geser = pindahkan
local drag,ds,sp,moved=false,nil,nil,false
btn.InputBegan:Connect(function(i)
if i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch then
drag,moved=true,false ds,sp=i.Position,btn.Position
end
end)
UIS.InputChanged:Connect(function(i)
if drag and (i.UserInputType==Enum.UserInputType.MouseMovement or i.UserInputType==Enum.UserInputType.Touch) then
local d=i.Position-ds
if d.Magnitude>8 then moved=true end
if moved then btn.Position=UDim2.new(sp.X.Scale,sp.X.Offset+d.X,sp.Y.Scale,sp.Y.Offset+d.Y) end
end
end)
UIS.InputEnded:Connect(function(i)
if drag and (i.UserInputType==Enum.UserInputType.MouseButton1 or i.UserInputType==Enum.UserInputType.Touch) then
drag=false
if not moved then setEnabled(not enabled) end
end
end)
if C.KEY then
UIS.InputBegan:Connect(function(i,gp)
if not gp and i.KeyCode==C.KEY then setEnabled(not enabled) end
end)
end
refresh() applyCursor()
setStatus("siap (ON)")
end)

forceRelease()
end)
if not okMain then log("ERROR FATAL:",errMain) end
