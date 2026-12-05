--[[
	CULEX AUTOFISH  v2.6

	auto reel + auto tap for the orange/white bar minigame, with a small
	hub-style menu (profile / automatically / info).

	v2.6
	  - pembelajar otomatis v2.5 dibuang (bikin koreksi lari ke batas dan
	    klik jadi nggak ngefek). diganti koreksi tetap: perintah klik
	    digeser 59 px ke bawah karena di emulator ini klik mendarat ~59 px
	    di atas titik. ubah C.TAP_OFF_Y kalau perlu
	  - kursor diparkir di titik tap begitu gauge muncul, jadi klik
	    pertama nggak mendarat di posisi lama

	v2.3
	  - auto tap, auto start fishing, auto recast jadi satu: semuanya ikut
	    tombol "Script (ON/OFF)"
	  - "Balik arah kemudi" dihapus dari menu
	  - titik tap bisa diatur sendiri: Automatically > Titik tap > Atur,
	    lalu tap di layar. tersimpan di autofish_tap.txt
	  - bug tap nyasar ke tombol kiri (Stop Fishing / hotbar) diperbaiki:
	    kursor selalu dikembalikan ke titik tap setelah klik tombol GUI

	usage
	  - run this file once. it saves itself as autofish_all.lua so the
	    rejoin hook can bring it back after a disconnect
	  - K toggles on/off, the logo opens the menu
]]

local SRC = [==[
-- services
local Players, RS, VIM, VU, GS, UIS, TP = game:GetService("Players"),
	game:GetService("RunService"),
	game:GetService("VirtualInputManager"),
	game:GetService("VirtualUser"),
	game:GetService("GuiService"),
	game:GetService("UserInputService"),
	game:GetService("TeleportService")
local lp = Players.LocalPlayer
local pg = lp:WaitForChild("PlayerGui")
local env = (typeof(getgenv) == "function" and getgenv()) or _G

-- shorthands
local E, U, O, V2, RGB = Enum, UDim2.new, UDim2.fromOffset, Vector2.new, Color3.fromRGB
local FB, FN, FC, XL, XC, XR = E.Font.GothamBold,
	E.Font.Gotham,
	E.Font.Code,
	E.TextXAlignment.Left,
	E.TextXAlignment.Center,
	E.TextXAlignment.Right

-- ------------------------------------------------------------
-- core: the autofish engine
-- ------------------------------------------------------------
do
	-- one instance at a time: stop the previous run first
	pcall(function() if env.AUTOFISH_KILL then env.AUTOFISH_KILL() end end)
	pcall(function()
		local o = pg:FindFirstChild("AutofishUI")
		if o then o:Destroy() end
	end)
	local dead, conns = false, {}

	local function cn(s, f)
		local c = s:Connect(f)
		conns[#conns + 1] = c
		return c
	end

	-- settings
	local C = {
		MAX_X = 0.45,
		MIN_BAND = 1.5, BAND = 0.05,
		LEAD = 0.07,
		SMOOTH = 0.6, JUMP = 30,
		TAP = true, TAP_RATIO = 0.07, TAP_MIN = 5,
		TAP_LEAD = 0.03, -- naikkan jika tap telat
		TAP_CD = 0.12,
		RESCAN = 0.1,
		INVERT = false,
		SAFE_X = 0.5, SAFE_Y = 0.5, -- titik tap (rasio layar), diatur dari menu
		TAP_OFF_X = 0, TAP_OFF_Y = 59, -- klik mendarat ~59 px di atas titik, jadi perintah digeser turun
		TAP_FILE = "autofish_tap.txt",
		AUTO_START = true, START_WAIT = 2.5, START_RETRY = 4,
		RECAST = 45, STUCK = 8,
		HIDE_CURSOR = true,
		KEY = E.KeyCode.K, -- tombol ON/OFF di keyboard (nil = tidak ada)
		AFK = true,
		LABEL = true,
		MENU = 0.9, -- ukuran menu (0.6-1.4), bisa diubah juga dari menu
		AFK_MIN = 40, AFK_MAX = 90,
		REJOIN = true, REJOIN_FILE = "autofish_all.lua",
	}

	-- load saved tap point
	pcall(function()
		if typeof(isfile) == "function" and isfile(C.TAP_FILE) then
			local n = {}
			for v in readfile(C.TAP_FILE):gmatch("[%-%d%.]+") do n[#n + 1] = tonumber(v) end
			if n[1] and n[2] and n[1] > 0 and n[1] < 1 and n[2] > 0 and n[2] < 1 then
				C.SAFE_X, C.SAFE_Y = n[1], n[2]
			end
		end
	end)

	-- on-screen status label (errors end up here too)
	local gui, status
	pcall(function()
		gui = Instance.new("ScreenGui")
		gui.Name = "AutofishUI"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 999
		gui.IgnoreGuiInset = true
		gui.Parent = pg
		status = Instance.new("TextButton")
		status.AutoButtonColor = false
		status.AnchorPoint = V2(0.5, 0)
		status.Position = U(0.5, 0, 0, 40)
		status.Size = O(230, 15)
		status.BackgroundColor3 = RGB(0, 0, 0)
		status.BackgroundTransparency = 0.6
		status.TextColor3 = RGB(255, 255, 255)
		status.Font = FN
		status.TextSize = 10
		status.Text = "Autofish: memuat..."
		status.Parent = gui
	end)

	local function setStatus(t)
		pcall(function() status.Text = "Autofish: " .. tostring(t) end)
	end

	local function log(...)
		local p = {}
		for _, v in ipairs({...}) do p[#p + 1] = tostring(v) end
		local t = table.concat(p, " ")
		warn("[Autofish] " .. t)
		setStatus(t)
	end
	local okMain, errMain = pcall(function()
		local enabled, holding, holdVia = true, false, nil
		local oz, wz, root, rootMiss, hadGauge
		local now0 = os.clock()
		local lastScan, lastSeen, lastStart, lastRecast, lastMoved = 0, now0, 0, 0, now0
		local lastOY, lastWY, oPrev, wPrev, wVel, lastRise = 0, 0, 0, 0, 0, 0
		local holdStart, lastMouse, lastTap, lastInj = 0, 0, 0, 0
		local tapped, tapBusy, prevRel = false, false, nil
		local atSafe = false
		local origIcon = UIS.MouseIconEnabled
		local taps, rounds, hits, t0 = 0, 0, 0, os.clock()
		rootMiss = 0

		local function isOrange(c)
			return c.R >= 0.65 and c.G >= 0.2 and c.G <= 0.85 and c.B <= 0.35
		end

		local function isWhite(c) return c.R >= 0.9 and c.G >= 0.9 and c.B >= 0.9 end

		local function visible(o)
			local c = o
			while c and c ~= pg do
				if c:IsA("GuiObject") and not c.Visible then return false end
				if c:IsA("ScreenGui") and not c.Enabled then return false end
				c = c.Parent
			end
			return c == pg
		end

		-- cursor
		local function applyCursor()
			if C.HIDE_CURSOR and enabled then
				if UIS.MouseIconEnabled then UIS.MouseIconEnabled = false end
			elseif UIS.MouseIconEnabled ~= origIcon then
				UIS.MouseIconEnabled = origIcon
			end
		end
		cn(UIS:GetPropertyChangedSignal("MouseIconEnabled"), function()
			if C.HIDE_CURSOR and enabled and UIS.MouseIconEnabled then
				UIS.MouseIconEnabled = false
			end
		end)

		local function safePt()
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or V2(1920, 1080)
			return vp.X * C.SAFE_X + C.TAP_OFF_X, vp.Y * C.SAFE_Y + C.TAP_OFF_Y
		end

		-- input: every click lands on the tap point, never on a HUD button
		local function pressDown()
			lastInj = os.clock()
			local x, y = safePt()
			if typeof(mousemoveabs) == "function" and (not atSafe or os.clock() - lastMouse > 0.5) then
				lastMouse = os.clock()
				atSafe = true
				pcall(mousemoveabs, x, y)
			end
			if typeof(mouse1press) == "function" and typeof(mouse1release) == "function" then
				pcall(mouse1press)
				holdVia = "exec"
			else
				pcall(function() VIM:SendMouseButtonEvent(x, y, 0, true, game, 1) end)
				holdVia = "vim"
			end
		end

		local function pressUp()
			lastInj = os.clock()
			local x, y = safePt()
			if holdVia == "exec" or (holdVia == nil and typeof(mouse1release) == "function") then
				pcall(mouse1release)
			else
				pcall(function() VIM:SendMouseButtonEvent(x, y, 0, false, game, 1) end)
			end
		end

		local function setHold(s)
			if s == holding then return end
			holding = s
			if s then
				holdStart = os.clock()
				pressDown()
			else
				pressUp()
			end
		end

		local function forceRelease()
			holding = false
			pressUp()
			holdVia = nil
		end
		env.AUTOFISH_KILL = function()
			dead = true
			pcall(function() if env.AFMENU_KILL then env.AFMENU_KILL() end end)
			env.AF = nil
			for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
			pcall(forceRelease)
			pcall(function() UIS.MouseIconEnabled = origIcon end)
			pcall(function() gui:Destroy() end)
		end

		-- give chat focus back if a synthetic click stole it
		cn(UIS.TextBoxFocused, function(t)
			local c
			c = t.FocusLost:Connect(function(en)
				c:Disconnect()
				if not en and not dead and os.clock() - lastInj < 0.25 then
					task.defer(function() pcall(function() t:CaptureFocus() end) end)
				end
			end)
		end)

		-- gui buttons (start / stop fishing)
		local function findBtn(exact)
			for _, d in ipairs(pg:GetDescendants()) do
				if (d:IsA("TextButton") or d:IsA("TextLabel")) and visible(d) then
					local t = string.lower((d.Text:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")))
					if t == exact then
						return (d:IsA("GuiButton") and d) or d:FindFirstAncestorWhichIsA("GuiButton") or d
					end
				end
			end
		end

		local function clickGui(o)
			forceRelease()
			atSafe = false -- kursor akan pindah ke tombol, nanti dikembalikan
			if typeof(firesignal) == "function" and o:IsA("GuiButton") then
				if pcall(function()
					firesignal(o.MouseButton1Down)
					firesignal(o.MouseButton1Click)
					firesignal(o.Activated)
					end) then
					return
				end
			end
			local p, s = o.AbsolutePosition, o.AbsoluteSize
			if s.X < 4 or s.Y < 4 then return end
			local x, y = p.X + s.X / 2, p.Y + s.Y / 2 + GS:GetGuiInset().Y
			if typeof(mousemoveabs) == "function" then pcall(mousemoveabs, x, y) end
			pcall(function()
				VIM:SendMouseButtonEvent(x, y, 0, true, game, 1)
				task.wait(0.06)
				VIM:SendMouseButtonEvent(x, y, 0, false, game, 1)
			end)
			-- balikin kursor ke titik tap supaya tap berikutnya tidak kena tombol
			local sx, sy = safePt()
			if typeof(mousemoveabs) == "function" then
				task.wait(0.05)
				pcall(mousemoveabs, sx, sy)
				atSafe = true
				lastMouse = os.clock()
			end
		end

		local function startFishing()
			if findBtn("stop fishing") then return end
			local b = findBtn("start fishing")
			if b then
				log("Start Fishing")
				clickGui(b)
			end
		end

		local function recast()
			local b = findBtn("stop fishing")
			if b then
				log("Recast")
				clickGui(b)
				task.wait(1.2)
				startFishing()
			end
		end

		-- gauge detection
		local function scan(r, sw)
			local os_, ws = {}, {}
			for _, d in ipairs(r:GetDescendants()) do
				if d:IsA("Frame") and d.BackgroundTransparency < 0.5 then
					local s, p = d.AbsoluteSize, d.AbsolutePosition
					if s.X >= 6 and s.Y >= 2 and (p.X + s.X / 2) <= sw * C.MAX_X then
						local c = d.BackgroundColor3
						if s.Y >= 20 and isOrange(c) and visible(d) then
							os_[#os_ + 1] = d
						elseif s.Y <= 16 and isWhite(c) and visible(d) then
							ws[#ws + 1] = d
						end
					end
				end
			end
			for _, o in ipairs(os_) do
				local ox, ow = o.AbsolutePosition.X, o.AbsoluteSize.X
				for _, w in ipairs(ws) do
					local wx = w.AbsolutePosition.X + w.AbsoluteSize.X / 2
					if wx >= ox - 20 and wx <= ox + ow + 20 then return o, w end
				end
			end
		end

		local function valid(o) return o and o.Parent and o.AbsoluteSize.X > 0 and visible(o) end

		local function dropGauge(why)
			if hadGauge then log("Gauge lepas:", why) end
			if why == "hilang" then rounds = rounds + 1 end
			hadGauge = false
			oz, wz = nil, nil
			forceRelease()
		end

		local function setEnabled(v)
			enabled = v
			if not v then
				forceRelease()
				oz, wz, hadGauge = nil, nil, false
			else
				lastSeen = os.clock()
			end
			applyCursor()
			log(v and "ON" or "OFF")
		end
		pcall(function() status.Activated:Connect(function() setEnabled(not enabled) end) end)
		if C.KEY then
			cn(UIS.InputBegan, function(i, gp)
				if not gp and i.KeyCode == C.KEY then setEnabled(not enabled) end
			end)
		end

		-- main loop
		local function step(dt)
			if not enabled then return end
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or V2(1920, 1080)
			local now = os.clock()
			if not (valid(oz) and valid(wz)) then
				if oz or wz then dropGauge("hilang") end
				if holding then forceRelease() end
				if now - lastScan < C.RESCAN then return end
				lastScan = now
				local r = (root and root.Parent) and root or pg
				oz, wz = scan(r, vp.X)
				if not oz and r ~= pg then
					rootMiss = rootMiss + 1
					if rootMiss >= 8 then root, rootMiss = nil, 0 end
				end
				if oz then
					rootMiss = 0
					root = oz:FindFirstAncestorWhichIsA("ScreenGui") or root
					hadGauge = true
					lastSeen = now
					lastMoved = now
					lastOY, lastWY = oz.AbsolutePosition.Y, wz.AbsolutePosition.Y
					oPrev = lastOY + oz.AbsoluteSize.Y / 2
					wPrev = lastWY + wz.AbsoluteSize.Y / 2
					wVel, lastRise = 0, now
					tapped, tapBusy, prevRel = false, false, nil
					pcall(function()
						if typeof(mousemoveabs) == "function" then
							local px, py = safePt()
							mousemoveabs(px, py)
							atSafe, lastMouse = true, now
						end
					end)
					log("Gauge ditemukan")
					return
				end
				local idle = now - lastSeen
				if C.AUTO_START and idle >= C.START_WAIT and now - lastStart >= C.START_RETRY then
					lastStart = now
					task.spawn(startFishing)
				end
				if C.RECAST > 0 and idle >= C.RECAST and now - lastRecast >= C.RECAST then
					lastRecast = now
					lastSeen = now
					task.spawn(recast)
				end
				return
			end
			lastSeen = now
			local oY, wY = oz.AbsolutePosition.Y, wz.AbsolutePosition.Y
			if math.abs(oY - lastOY) > 0.5 or math.abs(wY - lastWY) > 0.5 then
				lastMoved = now
				lastOY, lastWY = oY, wY
			elseif now - lastMoved > C.STUCK then
				dropGauge("macet")
				lastMoved = now
				return
			end
			local oH = oz.AbsoluteSize.Y
			local oC = oY + oH / 2
			local wC = wY + wz.AbsoluteSize.Y / 2
			wVel = wVel + ((wC - wPrev) / math.max(dt, 1 / 240) - wVel) * C.SMOOTH
			if math.abs(oC - oPrev) > math.max(C.JUMP, oH * 0.5) then
				lastRise = now
				tapped, prevRel = false, nil
				hits = hits + 1
				log("Zona pindah")
			end
			oPrev, wPrev = oC, wC

			-- steering
			local ep = (wC + wVel * C.LEAD) - oC
			local band = math.max(C.MIN_BAND, oH * C.BAND)
			local up, down = ep > band, ep < -band
			if C.INVERT then up, down = down, up end
			if not tapBusy then
				if up then
					setHold(true)
				elseif down then
					setHold(false)
				end
			end

			-- auto-tap
			if C.TAP then
				local rel = (wC + wVel * C.TAP_LEAD) - oC
				local tb = math.max(C.TAP_MIN, oH * C.TAP_RATIO)
				local crossed = prevRel ~= nil and prevRel * rel <= 0
				prevRel = rel
				local inside = math.abs(wC - oC) <= oH / 2
				if inside and (math.abs(rel) <= tb or crossed) and not tapped and not tapBusy and now - lastTap >= C.TAP_CD then
					tapped, lastTap, tapBusy = true, now, true
					taps = taps + 1
					task.spawn(function()
						if holding then
							pressUp()
							task.wait(0.02)
							pressDown()
						else
							pressDown()
							task.wait(0.03)
							pressUp()
						end
						tapBusy = false
					end)
				elseif math.abs(wC - oC) > oH / 2 + 6 then
					tapped = false
				end
			end

			-- click got swallowed, press again
			if holding and not C.INVERT then
				if wVel < -20 then lastRise = now end
				if (wC - oC) > (oH / 2 + band) and now - holdStart > 0.5 and now - lastRise > 0.5 then
					log("Klik tak merespons, ulang")
					forceRelease()
					holding = true
					pressDown()
					holdStart, lastRise = now, now
				end
			end
		end

		local function applyAll()
			applyCursor()
			pcall(function() status.Visible = C.LABEL end)
		end
		local lastErr, lastCur = nil, 0
		cn(RS.Heartbeat, function(dt)
			local ok, e = pcall(step, dt)
			if not ok and e ~= lastErr then
				lastErr = e
				log("ERROR:", e)
			end
			lastCur = lastCur + dt
			if lastCur > 1 then
				lastCur = 0
				pcall(applyAll)
			end
		end)

		-- anti-afk
		local function afkPulse()
			pcall(function()
				VU:CaptureController()
				VU:ClickButton2(V2())
			end)
			pcall(function()
				local x, y = safePt()
				local j = math.random(-4, 4)
				VIM:SendMouseMoveEvent(x + j, y - j, game)
			end)
			pcall(function()
				VIM:SendKeyEvent(true, E.KeyCode.F13, false, game)
				task.wait(0.05)
				VIM:SendKeyEvent(false, E.KeyCode.F13, false, game)
			end)
			pcall(function()
				local cam = workspace.CurrentCamera
				local cf = cam and cam.CFrame or CFrame.new()
				VU:CaptureController()
				VU:Button2Down(V2(0, 0), cf)
				task.wait(0.1)
				VU:Button2Up(V2(0, 0), cf)
			end)
		end
		cn(lp.Idled, function() task.spawn(afkPulse) end)
		task.spawn(function()
			while not dead do
				task.wait(math.random(C.AFK_MIN, C.AFK_MAX))
				if dead then break end
				if C.AFK then afkPulse() end
			end
		end)

		-- auto rejoin
		local rejoining = false

		local function rejoin()
			if dead or rejoining or not C.REJOIN then return end
			rejoining = true
			log("Terputus, rejoin...")
			local q = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
			if q and typeof(isfile) == "function" and isfile(C.REJOIN_FILE) then
				pcall(q, 'loadstring(readfile("' .. C.REJOIN_FILE .. '"))()')
			end
			task.wait(3)
			pcall(function() TP:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp) end)
			task.wait(10)
			pcall(function() TP:Teleport(game.PlaceId, lp) end)
			task.wait(15)
			rejoining = false
		end
		task.spawn(function()
			pcall(function()
				cn(GS.ErrorMessageChanged, function()
					local m = GS:GetErrorMessage()
					if m and m ~= "" then task.spawn(rejoin) end
				end)
			end)
			pcall(function()
				local g = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 15)
				local ov = g and g:WaitForChild("promptOverlay", 15)
				if ov then
					cn(ov.ChildAdded, function(c) if c.Name == "ErrorPrompt" then task.spawn(rejoin) end end)
				end
			end)
		end)

		-- api used by the menu
		env.AF = {C = C, set = setEnabled, apply = applyAll, rejoin = rejoin, kill = env.AUTOFISH_KILL, log = log, status = status,
			get = function()
				return {on = enabled, gauge = hadGauge, taps = taps, rounds = rounds, hits = hits, t0 = t0}
		end}
		applyAll()
		forceRelease()
		task.delay(2, function()
			if dead then return end
			log("siap | kursor " .. (UIS.MouseIconEnabled and "TERLIHAT" or "tersembunyi") .. " | AFK " .. (C.AFK and "on" or "off") .. " | rejoin " .. (C.REJOIN and "on" or "off"))
		end)
	end)
	if not okMain then log("ERROR FATAL:", errMain) end
end

-- ------------------------------------------------------------
-- menu: ui, tabs and hud info
-- ------------------------------------------------------------
do
	local AF = env.AF
	local C = AF.C
	C.MENU = C.MENU or 0.9
	local M = {COLOR = C.LOGO_COLOR or Color3.new(0, 0, 0), ASSET = ""}
	local dead, conns = false, {}

	local function cn(s, f)
		local c = s:Connect(f)
		conns[#conns + 1] = c
		return c
	end
	pcall(function()
		local o = pg:FindFirstChild("AutofishMenu")
		if o then o:Destroy() end
	end)

	-- logo (1-bit png, base64)
	local LOGO = [=[
iVBORw0KGgoAAAANSUhEUgAAAEgAAABIAQMAAABvIyEEAAAABlBMVEUAAAD///+l2Z/dAAAAAnRSTlMA/1uRIrUAAAHOSURBVHja
bdIxixQHFAfw37xZd04YvCUcxwirLsQ0pplySSC7BEv9AlaCwtU2YhHM2lhKbFLlW+QDZMIux4kQD4Q0WgyiuOAhq+zheszeWLhN
IK/6Fa/4/3mP/5+srTf6tT39iqQxqsB2JV1A8gh3JlAhJaV3wJk1okAxRpbbUtZCdoLyNx3njvXm9QrDRKHqC0MTSfURtf3ilkyo
rd3UiIT1g4qJdGL8IpVUUm7e6FJFB68wSNO18v2btQUM7nYR6F3vIrKFI7ntOu3fS6rd7558OmuYNdn9elTnSqPp22kjD2Y/vGxm
KLg0XVHE0qiWNQaytMmm9aiqo/+0s6X395+vlY1fpj+5lCtH7Ye3z9omDzO/+8aMkn47JA9ccHuT6sre9xvd9sdGbWGj/eSfCUGS
X50jtjZH6UWNyy2NQlq0RaUImEEsN3uDtHty5uy/75aHOxH4EeNY6S7mDi0ikbOam0Sj6FSW6jAp7Q5OEknyl2u9nef322jTcXNU
r3/GK4XCnlR7kC+b5sXncKDQcU54jZW+8FEpDJEZC7WOpjJOklo4HVROH1ZC+5h2awLffs2fcrzm9FDQvefiIR3yrHUelNvtIt80
LP77t18ARxGfDevvhFsAAAAASUVORK5CYII=
]=]
	local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

	local function dec(d)
		d = d:gsub("[^" .. B64 .. "=]", "")
		local o, b, n = {}, 0, 0
		for i = 1, #d do
			local c = d:sub(i, i)
			if c == "=" then break end
			b = b * 64 + (B64:find(c, 1, true) - 1)
			n = n + 6
			if n >= 8 then
				n = n - 8
				local v = 2 ^ n
				o[#o + 1] = string.char(math.floor(b / v) % 256)
				b = b % v
			end
		end
		return table.concat(o)
	end

	local function logoAsset()
		if M.ASSET ~= "" then return M.ASSET end
		if typeof(writefile) == "function" and typeof(getcustomasset) == "function" then
			local ok, r = pcall(function()
				writefile("autofish_logo2.png", dec(LOGO))
				return getcustomasset("autofish_logo2.png")
			end)
			if ok then return r end
		end
	end
	local okM, errM = pcall(function()
		local gui = Instance.new("ScreenGui")
		gui.Name = "AutofishMenu"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 998
		gui.IgnoreGuiInset = true
		gui.Parent = pg
		status = Instance.new("TextButton")
		status.AutoButtonColor = false
		status.AnchorPoint = V2(0.5, 0)
		status.Position = U(0.5, 0, 0, 40)
		status.Size = O(230, 15)
		status.BackgroundColor3 = RGB(0, 0, 0)
		status.BackgroundTransparency = 0.6
		status.TextColor3 = RGB(255, 255, 255)
		status.Font = FN
		status.TextSize = 10
		status.Text = "Autofish: memuat..."
		status.Parent = gui
	end)

	local function setStatus(t)
		pcall(function() status.Text = "Autofish: " .. tostring(t) end)
	end

	local function log(...)
		local p = {}
		for _, v in ipairs({...}) do p[#p + 1] = tostring(v) end
		local t = table.concat(p, " ")
		warn("[Autofish] " .. t)
		setStatus(t)
	end
	local okMain, errMain = pcall(function()
		local enabled, holding, holdVia = true, false, nil
		local oz, wz, root, rootMiss, hadGauge
		local now0 = os.clock()
		local lastScan, lastSeen, lastStart, lastRecast, lastMoved = 0, now0, 0, 0, now0
		local lastOY, lastWY, oPrev, wPrev, wVel, lastRise = 0, 0, 0, 0, 0, 0
		local holdStart, lastMouse, lastTap, lastInj = 0, 0, 0, 0
		local tapped, tapBusy, prevRel = false, false, nil
		local atSafe = false
		local origIcon = UIS.MouseIconEnabled
		local taps, rounds, hits, t0 = 0, 0, 0, os.clock()
		rootMiss = 0

		local function isOrange(c)
			return c.R >= 0.65 and c.G >= 0.2 and c.G <= 0.85 and c.B <= 0.35
		end

		local function isWhite(c) return c.R >= 0.9 and c.G >= 0.9 and c.B >= 0.9 end

		local function visible(o)
			local c = o
			while c and c ~= pg do
				if c:IsA("GuiObject") and not c.Visible then return false end
				if c:IsA("ScreenGui") and not c.Enabled then return false end
				c = c.Parent
			end
			return c == pg
		end

		-- cursor
		local function applyCursor()
			if C.HIDE_CURSOR and enabled then
				if UIS.MouseIconEnabled then UIS.MouseIconEnabled = false end
			elseif UIS.MouseIconEnabled ~= origIcon then
				UIS.MouseIconEnabled = origIcon
			end
		end
		cn(UIS:GetPropertyChangedSignal("MouseIconEnabled"), function()
			if C.HIDE_CURSOR and enabled and UIS.MouseIconEnabled then
				UIS.MouseIconEnabled = false
			end
		end)

		local function safePt()
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or V2(1920, 1080)
			return vp.X * C.SAFE_X + C.TAP_OFF_X, vp.Y * C.SAFE_Y + C.TAP_OFF_Y
		end

		-- input: every click lands on the tap point, never on a HUD button
		local function pressDown()
			lastInj = os.clock()
			local x, y = safePt()
			if typeof(mousemoveabs) == "function" and (not atSafe or os.clock() - lastMouse > 0.5) then
				lastMouse = os.clock()
				atSafe = true
				pcall(mousemoveabs, x, y)
			end
			if typeof(mouse1press) == "function" and typeof(mouse1release) == "function" then
				pcall(mouse1press)
				holdVia = "exec"
			else
				pcall(function() VIM:SendMouseButtonEvent(x, y, 0, true, game, 1) end)
				holdVia = "vim"
			end
		end

		local function pressUp()
			lastInj = os.clock()
			local x, y = safePt()
			if holdVia == "exec" or (holdVia == nil and typeof(mouse1release) == "function") then
				pcall(mouse1release)
			else
				pcall(function() VIM:SendMouseButtonEvent(x, y, 0, false, game, 1) end)
			end
		end

		local function setHold(s)
			if s == holding then return end
			holding = s
			if s then
				holdStart = os.clock()
				pressDown()
			else
				pressUp()
			end
		end

		local function forceRelease()
			holding = false
			pressUp()
			holdVia = nil
		end
		env.AUTOFISH_KILL = function()
			dead = true
			pcall(function() if env.AFMENU_KILL then env.AFMENU_KILL() end end)
			env.AF = nil
			for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
			pcall(forceRelease)
			pcall(function() UIS.MouseIconEnabled = origIcon end)
			pcall(function() gui:Destroy() end)
		end

		-- give chat focus back if a synthetic click stole it
		cn(UIS.TextBoxFocused, function(t)
			local c
			c = t.FocusLost:Connect(function(en)
				c:Disconnect()
				if not en and not dead and os.clock() - lastInj < 0.25 then
					task.defer(function() pcall(function() t:CaptureFocus() end) end)
				end
			end)
		end)

		-- gui buttons (start / stop fishing)
		local function findBtn(exact)
			for _, d in ipairs(pg:GetDescendants()) do
				if (d:IsA("TextButton") or d:IsA("TextLabel")) and visible(d) then
					local t = string.lower((d.Text:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")))
					if t == exact then
						return (d:IsA("GuiButton") and d) or d:FindFirstAncestorWhichIsA("GuiButton") or d
					end
				end
			end
		end

		local function clickGui(o)
			forceRelease()
			atSafe = false -- kursor akan pindah ke tombol, nanti dikembalikan
			if typeof(firesignal) == "function" and o:IsA("GuiButton") then
				if pcall(function()
					firesignal(o.MouseButton1Down)
					firesignal(o.MouseButton1Click)
					firesignal(o.Activated)
					end) then
					return
				end
			end
			local p, s = o.AbsolutePosition, o.AbsoluteSize
			if s.X < 4 or s.Y < 4 then return end
			local x, y = p.X + s.X / 2, p.Y + s.Y / 2 + GS:GetGuiInset().Y
			if typeof(mousemoveabs) == "function" then pcall(mousemoveabs, x, y) end
			pcall(function()
				VIM:SendMouseButtonEvent(x, y, 0, true, game, 1)
				task.wait(0.06)
				VIM:SendMouseButtonEvent(x, y, 0, false, game, 1)
			end)
			-- balikin kursor ke titik tap supaya tap berikutnya tidak kena tombol
			local sx, sy = safePt()
			if typeof(mousemoveabs) == "function" then
				task.wait(0.05)
				pcall(mousemoveabs, sx, sy)
				atSafe = true
				lastMouse = os.clock()
			end
		end

		local function startFishing()
			if findBtn("stop fishing") then return end
			local b = findBtn("start fishing")
			if b then
				log("Start Fishing")
				clickGui(b)
			end
		end

		local function recast()
			local b = findBtn("stop fishing")
			if b then
				log("Recast")
				clickGui(b)
				task.wait(1.2)
				startFishing()
			end
		end

		-- gauge detection
		local function scan(r, sw)
			local os_, ws = {}, {}
			for _, d in ipairs(r:GetDescendants()) do
				if d:IsA("Frame") and d.BackgroundTransparency < 0.5 then
					local s, p = d.AbsoluteSize, d.AbsolutePosition
					if s.X >= 6 and s.Y >= 2 and (p.X + s.X / 2) <= sw * C.MAX_X then
						local c = d.BackgroundColor3
						if s.Y >= 20 and isOrange(c) and visible(d) then
							os_[#os_ + 1] = d
						elseif s.Y <= 16 and isWhite(c) and visible(d) then
							ws[#ws + 1] = d
						end
					end
				end
			end
			for _, o in ipairs(os_) do
				local ox, ow = o.AbsolutePosition.X, o.AbsoluteSize.X
				for _, w in ipairs(ws) do
					local wx = w.AbsolutePosition.X + w.AbsoluteSize.X / 2
					if wx >= ox - 20 and wx <= ox + ow + 20 then return o, w end
				end
			end
		end

		local function valid(o) return o and o.Parent and o.AbsoluteSize.X > 0 and visible(o) end

		local function dropGauge(why)
			if hadGauge then log("Gauge lepas:", why) end
			if why == "hilang" then rounds = rounds + 1 end
			hadGauge = false
			oz, wz = nil, nil
			forceRelease()
		end

		local function setEnabled(v)
			enabled = v
			if not v then
				forceRelease()
				oz, wz, hadGauge = nil, nil, false
			else
				lastSeen = os.clock()
			end
			applyCursor()
			log(v and "ON" or "OFF")
		end
		pcall(function() status.Activated:Connect(function() setEnabled(not enabled) end) end)
		if C.KEY then
			cn(UIS.InputBegan, function(i, gp)
				if not gp and i.KeyCode == C.KEY then setEnabled(not enabled) end
			end)
		end

		-- main loop
		local function step(dt)
			if not enabled then return end
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or V2(1920, 1080)
			local now = os.clock()
			if not (valid(oz) and valid(wz)) then
				if oz or wz then dropGauge("hilang") end
				if holding then forceRelease() end
				if now - lastScan < C.RESCAN then return end
				lastScan = now
				local r = (root and root.Parent) and root or pg
				oz, wz = scan(r, vp.X)
				if not oz and r ~= pg then
					rootMiss = rootMiss + 1
					if rootMiss >= 8 then root, rootMiss = nil, 0 end
				end
				if oz then
					rootMiss = 0
					root = oz:FindFirstAncestorWhichIsA("ScreenGui") or root
					hadGauge = true
					lastSeen = now
					lastMoved = now
					lastOY, lastWY = oz.AbsolutePosition.Y, wz.AbsolutePosition.Y
					oPrev = lastOY + oz.AbsoluteSize.Y / 2
					wPrev = lastWY + wz.AbsoluteSize.Y / 2
					wVel, lastRise = 0, now
					tapped, tapBusy, prevRel = false, false, nil
					pcall(function()
						if typeof(mousemoveabs) == "function" then
							local px, py = safePt()
							mousemoveabs(px, py)
							atSafe, lastMouse = true, now
						end
					end)
					log("Gauge ditemukan")
					return
				end
				local idle = now - lastSeen
				if C.AUTO_START and idle >= C.START_WAIT and now - lastStart >= C.START_RETRY then
					lastStart = now
					task.spawn(startFishing)
				end
				if C.RECAST > 0 and idle >= C.RECAST and now - lastRecast >= C.RECAST then
					lastRecast = now
					lastSeen = now
					task.spawn(recast)
				end
				return
			end
			lastSeen = now
			local oY, wY = oz.AbsolutePosition.Y, wz.AbsolutePosition.Y
			if math.abs(oY - lastOY) > 0.5 or math.abs(wY - lastWY) > 0.5 then
				lastMoved = now
				lastOY, lastWY = oY, wY
			elseif now - lastMoved > C.STUCK then
				dropGauge("macet")
				lastMoved = now
				return
			end
			local oH = oz.AbsoluteSize.Y
			local oC = oY + oH / 2
			local wC = wY + wz.AbsoluteSize.Y / 2
			wVel = wVel + ((wC - wPrev) / math.max(dt, 1 / 240) - wVel) * C.SMOOTH
			if math.abs(oC - oPrev) > math.max(C.JUMP, oH * 0.5) then
				lastRise = now
				tapped, prevRel = false, nil
				hits = hits + 1
				log("Zona pindah")
			end
			oPrev, wPrev = oC, wC

			-- steering
			local ep = (wC + wVel * C.LEAD) - oC
			local band = math.max(C.MIN_BAND, oH * C.BAND)
			local up, down = ep > band, ep < -band
			if C.INVERT then up, down = down, up end
			if not tapBusy then
				if up then
					setHold(true)
				elseif down then
					setHold(false)
				end
			end

			-- auto-tap
			if C.TAP then
				local rel = (wC + wVel * C.TAP_LEAD) - oC
				local tb = math.max(C.TAP_MIN, oH * C.TAP_RATIO)
				local crossed = prevRel ~= nil and prevRel * rel <= 0
				prevRel = rel
				local inside = math.abs(wC - oC) <= oH / 2
				if inside and (math.abs(rel) <= tb or crossed) and not tapped and not tapBusy and now - lastTap >= C.TAP_CD then
					tapped, lastTap, tapBusy = true, now, true
					taps = taps + 1
					task.spawn(function()
						if holding then
							pressUp()
							task.wait(0.02)
							pressDown()
						else
							pressDown()
							task.wait(0.03)
							pressUp()
						end
						tapBusy = false
					end)
				elseif math.abs(wC - oC) > oH / 2 + 6 then
					tapped = false
				end
			end

			-- click got swallowed, press again
			if holding and not C.INVERT then
				if wVel < -20 then lastRise = now end
				if (wC - oC) > (oH / 2 + band) and now - holdStart > 0.5 and now - lastRise > 0.5 then
					log("Klik tak merespons, ulang")
					forceRelease()
					holding = true
					pressDown()
					holdStart, lastRise = now, now
				end
			end
		end

		local function applyAll()
			applyCursor()
			pcall(function() status.Visible = C.LABEL end)
		end
		local lastErr, lastCur = nil, 0
		cn(RS.Heartbeat, function(dt)
			local ok, e = pcall(step, dt)
			if not ok and e ~= lastErr then
				lastErr = e
				log("ERROR:", e)
			end
			lastCur = lastCur + dt
			if lastCur > 1 then
				lastCur = 0
				pcall(applyAll)
			end
		end)

		-- anti-afk
		local function afkPulse()
			pcall(function()
				VU:CaptureController()
				VU:ClickButton2(V2())
			end)
			pcall(function()
				local x, y = safePt()
				local j = math.random(-4, 4)
				VIM:SendMouseMoveEvent(x + j, y - j, game)
			end)
			pcall(function()
				VIM:SendKeyEvent(true, E.KeyCode.F13, false, game)
				task.wait(0.05)
				VIM:SendKeyEvent(false, E.KeyCode.F13, false, game)
			end)
			pcall(function()
				local cam = workspace.CurrentCamera
				local cf = cam and cam.CFrame or CFrame.new()
				VU:CaptureController()
				VU:Button2Down(V2(0, 0), cf)
				task.wait(0.1)
				VU:Button2Up(V2(0, 0), cf)
			end)
		end
		cn(lp.Idled, function() task.spawn(afkPulse) end)
		task.spawn(function()
			while not dead do
				task.wait(math.random(C.AFK_MIN, C.AFK_MAX))
				if dead then break end
				if C.AFK then afkPulse() end
			end
		end)

		-- auto rejoin
		local rejoining = false

		local function rejoin()
			if dead or rejoining or not C.REJOIN then return end
			rejoining = true
			log("Terputus, rejoin...")
			local q = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
			if q and typeof(isfile) == "function" and isfile(C.REJOIN_FILE) then
				pcall(q, 'loadstring(readfile("' .. C.REJOIN_FILE .. '"))()')
			end
			task.wait(3)
			pcall(function() TP:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp) end)
			task.wait(10)
			pcall(function() TP:Teleport(game.PlaceId, lp) end)
			task.wait(15)
			rejoining = false
		end
		task.spawn(function()
			pcall(function()
				cn(GS.ErrorMessageChanged, function()
					local m = GS:GetErrorMessage()
					if m and m ~= "" then task.spawn(rejoin) end
				end)
			end)
			pcall(function()
				local g = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 15)
				local ov = g and g:WaitForChild("promptOverlay", 15)
				if ov then
					cn(ov.ChildAdded, function(c) if c.Name == "ErrorPrompt" then task.spawn(rejoin) end end)
				end
			end)
		end)

		-- api used by the menu
		env.AF = {C = C, set = setEnabled, apply = applyAll, rejoin = rejoin, kill = env.AUTOFISH_KILL, log = log, status = status,
			get = function()
				return {on = enabled, gauge = hadGauge, taps = taps, rounds = rounds, hits = hits, t0 = t0}
		end}
		applyAll()
		forceRelease()
		task.delay(2, function()
			if dead then return end
			log("siap | kursor " .. (UIS.MouseIconEnabled and "TERLIHAT" or "tersembunyi") .. " | AFK " .. (C.AFK and "on" or "off") .. " | rejoin " .. (C.REJOIN and "on" or "off"))
		end)
	end)
	if not okMain then log("ERROR FATAL:", errMain) end
end

-- ------------------------------------------------------------
-- menu: ui, tabs and hud info
-- ------------------------------------------------------------
do
	local AF = env.AF
	local C = AF.C
	C.MENU = C.MENU or 0.9
	local M = {COLOR = C.LOGO_COLOR or Color3.new(0, 0, 0), ASSET = ""}
	local dead, conns = false, {}

	local function cn(s, f)
		local c = s:Connect(f)
		conns[#conns + 1] = c
		return c
	end
	pcall(function()
		local o = pg:FindFirstChild("AutofishMenu")
		if o then o:Destroy() end
	end)

	-- logo (1-bit png, base64)
	local LOGO = [=[
iVBORw0KGgoAAAANSUhEUgAAAEgAAABIAQMAAABvIyEEAAAABlBMVEUAAAD///+l2Z/dAAAAAnRSTlMA/1uRIrUAAAHOSURBVHja
bdIxixQHFAfw37xZd04YvCUcxwirLsQ0pplySSC7BEv9AlaCwtU2YhHM2lhKbFLlW+QDZMIux4kQD4Q0WgyiuOAhq+zheszeWLhN
IK/6Fa/4/3mP/5+srTf6tT39iqQxqsB2JV1A8gh3JlAhJaV3wJk1okAxRpbbUtZCdoLyNx3njvXm9QrDRKHqC0MTSfURtf3ilkyo
rd3UiIT1g4qJdGL8IpVUUm7e6FJFB68wSNO18v2btQUM7nYR6F3vIrKFI7ntOu3fS6rd7558OmuYNdn9elTnSqPp22kjD2Y/vGxm
KLg0XVHE0qiWNQaytMmm9aiqo/+0s6X395+vlY1fpj+5lCtH7Ye3z9omDzO/+8aMkn47JA9ccHuT6sre9xvd9sdGbWGj/eSfCUGS
X50jtjZH6UWNyy2NQlq0RaUImEEsN3uDtHty5uy/75aHOxH4EeNY6S7mDi0ikbOam0Sj6FSW6jAp7Q5OEknyl2u9nef322jTcXNU
r3/GK4XCnlR7kC+b5sXncKDQcU54jZW+8FEpDJEZC7WOpjJOklo4HVROH1ZC+5h2awLffs2fcrzm9FDQvefiIR3yrHUelNvtIt80
LP77t18ARxGfDevvhFsAAAAASUVORK5CYII=
]=]
	local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

	local function dec(d)
		d = d:gsub("[^" .. B64 .. "=]", "")
		local o, b, n = {}, 0, 0
		for i = 1, #d do
			local c = d:sub(i, i)
			if c == "=" then break end
			b = b * 64 + (B64:find(c, 1, true) - 1)
			n = n + 6
			if n >= 8 then
				n = n - 8
				local v = 2 ^ n
				o[#o + 1] = string.char(math.floor(b / v) % 256)
				b = b % v
			end
		end
		return table.concat(o)
	end

	local function logoAsset()
		if M.ASSET ~= "" then return M.ASSET end
		if typeof(writefile) == "function" and typeof(getcustomasset) == "function" then
			local ok, r = pcall(function()
				writefile("autofish_logo2.png", dec(LOGO))
				return getcustomasset("autofish_logo2.png")
			end)
			if ok then return r end
		end
	end
	local okM, errM = pcall(function()
		local gui = Instance.new("ScreenGui")
		gui.Name = "AutofishMenu"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 998
		gui.IgnoreGuiInset = true
		gui.Parent = pg
		env.AFMENU_KILL = function()
			dead = true
			for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
			pcall(function() gui:Destroy() end)
		end

		-- ui helpers
		local function mk(c, p, par)
			local o = Instance.new(c)
			for k, v in pairs(p) do o[k] = v end
			o.Parent = par
			return o
		end

		local function rnd(o, r) mk("UICorner", {CornerRadius = UDim.new(0, r)}, o) end
		local WH, BG, SB, CD, AC, DIM = Color3.new(1, 1, 1),
			RGB(8, 12, 22),
			RGB(14, 19, 32),
			RGB(24, 30, 46),
			RGB(0, 170, 255),
			RGB(150, 160, 180)

		local function isIn(i)
			return i.UserInputType == E.UserInputType.MouseButton1 or i.UserInputType == E.UserInputType.Touch
		end

		local function dragify(h, t, tap)
			local d, ds, sp, mv = false, nil, nil, false
			h.InputBegan:Connect(function(i)
				if isIn(i) then
					d, mv = true, false
					ds, sp = i.Position, t.Position
				end
			end)
			cn(UIS.InputChanged, function(i)
				if d and (i.UserInputType == E.UserInputType.MouseMovement or i.UserInputType == E.UserInputType.Touch) then
					local v = i.Position - ds
					if v.Magnitude > 8 then mv = true end
					if mv then
						t.Position = U(sp.X.Scale, sp.X.Offset + v.X, sp.Y.Scale, sp.Y.Offset + v.Y)
					end
				end
			end)
			cn(UIS.InputEnded, function(i) if d and isIn(i) then d = false if not mv and tap then tap() end end end)
		end

		local function lbl(par, p)
			p.BackgroundTransparency = 1
			p.TextColor3 = p.TextColor3 or WH
			p.Font = p.Font or FN
			p.TextSize = p.TextSize or 13
			p.TextXAlignment = p.TextXAlignment or XL
			return mk("TextLabel", p, par)
		end

		local function tbtn(par, p)
			local x, r = p.X or -8, p.R or 6
			p.X = nil
			p.R = nil
			p.BorderSizePixel = 0
			p.AutoButtonColor = false
			p.Font = FB
			p.TextSize = p.TextSize or 12
			p.TextColor3 = p.TextColor3 or WH
			p.AnchorPoint = V2(1, 0.5)
			p.Position = U(1, x, 0.5, 0)
			local b = mk("TextButton", p, par)
			rnd(b, r)
			return b
		end

		-- layout
		local K, W, H, h = C.MENU, 480, 300, 44

		local function SZ() return math.floor(h * K + 0.5) end
		local applyScale
		local logo = logoAsset()
		local root = mk("Frame", {
			Size = O(SZ(), SZ()),
			AnchorPoint = V2(1, 0),
			Position = U(1, -8, 0.3, 0),
			BackgroundTransparency = 1
		}, gui)
		local body = mk("Frame", {
			Size = O(W, H),
			BackgroundColor3 = BG,
			BackgroundTransparency = 0.1,
			BorderSizePixel = 0,
			Visible = false
		}, root)
		rnd(body, 8)
		local sc = mk("UIScale", {Scale = K}, body)
		mk("ImageLabel", {
			Size = O(170, 170),
			AnchorPoint = V2(0.5, 0.5),
			Position = O(138 + (W - 146) / 2, h + 8 + (H - h - 14) / 2),
			BackgroundTransparency = 1,
			Image = logo or "",
			ImageTransparency = 0.9
		}, body)
		local btn = mk("ImageButton", {
			Size = O(SZ(), SZ()),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			BorderSizePixel = 0,
			Image = logo or "",
			ZIndex = 3
		}, root)
		if not logo then
			lbl(btn, {
				Size = U(1, 0, 1, 0),
				Text = "AF",
				Font = FB,
				TextSize = 14,
				TextColor3 = M.COLOR,
				TextXAlignment = XC,
				ZIndex = 4
			})
		end
		local lab = lbl(root, {
			Size = O(SZ() + 16, 12),
			Position = U(0, -8, 0, SZ() + 2),
			Font = FB,
			TextSize = 9,
			TextStrokeTransparency = 0.5,
			TextXAlignment = XC
		})
		local tb = mk("Frame", {
			Position = O(h + 4, 0),
			Size = U(1, -(h + 4), 0, h),
			BackgroundTransparency = 1
		}, body)
		lbl(tb, {
			Position = O(6, 0),
			Size = U(1, -40, 1, 0),
			Text = "CULEX AUTOFISH  [v2.6]",
			Font = FB,
			TextSize = 14,
			TextColor3 = AC
		})
		mk("Frame", {
			Position = O(0, h),
			Size = U(1, 0, 0, 2),
			BackgroundColor3 = AC,
			BackgroundTransparency = 0.35,
	auto reel + auto tap for the orange/white bar minigame, with a small
	hub-style menu (profile / automatically / info).

	v2.6
	  - pembelajar otomatis v2.5 dibuang (bikin koreksi lari ke batas dan
	    klik jadi nggak ngefek). diganti koreksi tetap: perintah klik
	    digeser 59 px ke bawah karena di emulator ini klik mendarat ~59 px
	    di atas titik. ubah C.TAP_OFF_Y kalau perlu
	  - kursor diparkir di titik tap begitu gauge muncul, jadi klik
	    pertama nggak mendarat di posisi lama

	v2.3
	  - auto tap, auto start fishing, auto recast jadi satu: semuanya ikut
	    tombol "Script (ON/OFF)"
	  - "Balik arah kemudi" dihapus dari menu
	  - titik tap bisa diatur sendiri: Automatically > Titik tap > Atur,
	    lalu tap di layar. tersimpan di autofish_tap.txt
	  - bug tap nyasar ke tombol kiri (Stop Fishing / hotbar) diperbaiki:
	    kursor selalu dikembalikan ke titik tap setelah klik tombol GUI

	usage
	  - run this file once. it saves itself as autofish_all.lua so the
	    rejoin hook can bring it back after a disconnect
	  - K toggles on/off, the logo opens the menu
]]

local SRC = [==[
-- services
local Players, RS, VIM, VU, GS, UIS, TP = game:GetService("Players"),
	game:GetService("RunService"),
	game:GetService("VirtualInputManager"),
	game:GetService("VirtualUser"),
	game:GetService("GuiService"),
	game:GetService("UserInputService"),
	game:GetService("TeleportService")
local lp = Players.LocalPlayer
local pg = lp:WaitForChild("PlayerGui")
local env = (typeof(getgenv) == "function" and getgenv()) or _G

-- shorthands
local E, U, O, V2, RGB = Enum, UDim2.new, UDim2.fromOffset, Vector2.new, Color3.fromRGB
local FB, FN, FC, XL, XC, XR = E.Font.GothamBold,
	E.Font.Gotham,
	E.Font.Code,
	E.TextXAlignment.Left,
	E.TextXAlignment.Center,
	E.TextXAlignment.Right

-- ------------------------------------------------------------
-- core: the autofish engine
-- ------------------------------------------------------------
do
	-- one instance at a time: stop the previous run first
	pcall(function() if env.AUTOFISH_KILL then env.AUTOFISH_KILL() end end)
	pcall(function()
		local o = pg:FindFirstChild("AutofishUI")
		if o then o:Destroy() end
	end)
	local dead, conns = false, {}

	local function cn(s, f)
		local c = s:Connect(f)
		conns[#conns + 1] = c
		return c
	end

	-- settings
	local C = {
		MAX_X = 0.45,
		MIN_BAND = 1.5, BAND = 0.05,
		LEAD = 0.07,
		SMOOTH = 0.6, JUMP = 30,
		TAP = true, TAP_RATIO = 0.07, TAP_MIN = 5,
		TAP_LEAD = 0.03, -- naikkan jika tap telat
		TAP_CD = 0.12,
		RESCAN = 0.1,
		INVERT = false,
		SAFE_X = 0.5, SAFE_Y = 0.5, -- titik tap (rasio layar), diatur dari menu
		TAP_OFF_X = 0, TAP_OFF_Y = 59, -- klik mendarat ~59 px di atas titik, jadi perintah digeser turun
		TAP_FILE = "autofish_tap.txt",
		AUTO_START = true, START_WAIT = 2.5, START_RETRY = 4,
		RECAST = 45, STUCK = 8,
		HIDE_CURSOR = true,
		KEY = E.KeyCode.K, -- tombol ON/OFF di keyboard (nil = tidak ada)
		AFK = true,
		LABEL = true,
		MENU = 0.9, -- ukuran menu (0.6-1.4), bisa diubah juga dari menu
		AFK_MIN = 40, AFK_MAX = 90,
		REJOIN = true, REJOIN_FILE = "autofish_all.lua",
	}

	-- load saved tap point
	pcall(function()
		if typeof(isfile) == "function" and isfile(C.TAP_FILE) then
			local n = {}
			for v in readfile(C.TAP_FILE):gmatch("[%-%d%.]+") do n[#n + 1] = tonumber(v) end
			if n[1] and n[2] and n[1] > 0 and n[1] < 1 and n[2] > 0 and n[2] < 1 then
				C.SAFE_X, C.SAFE_Y = n[1], n[2]
			end
		end
	end)

	-- on-screen status label (errors end up here too)
	local gui, status
	pcall(function()
		gui = Instance.new("ScreenGui")
		gui.Name = "AutofishUI"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 999
		gui.IgnoreGuiInset = true
		gui.Parent = pg
		status = Instance.new("TextButton")
		status.AutoButtonColor = false
		status.AnchorPoint = V2(0.5, 0)
		status.Position = U(0.5, 0, 0, 40)
		status.Size = O(230, 15)
		status.BackgroundColor3 = RGB(0, 0, 0)
		status.BackgroundTransparency = 0.6
		status.TextColor3 = RGB(255, 255, 255)
		status.Font = FN
		status.TextSize = 10
		status.Text = "Autofish: memuat..."
		status.Parent = gui
	end)

	local function setStatus(t)
		pcall(function() status.Text = "Autofish: " .. tostring(t) end)
	end

	local function log(...)
		local p = {}
		for _, v in ipairs({...}) do p[#p + 1] = tostring(v) end
		local t = table.concat(p, " ")
		warn("[Autofish] " .. t)
		setStatus(t)
	end
	local okMain, errMain = pcall(function()
		local enabled, holding, holdVia = true, false, nil
		local oz, wz, root, rootMiss, hadGauge
		local now0 = os.clock()
		local lastScan, lastSeen, lastStart, lastRecast, lastMoved = 0, now0, 0, 0, now0
		local lastOY, lastWY, oPrev, wPrev, wVel, lastRise = 0, 0, 0, 0, 0, 0
		local holdStart, lastMouse, lastTap, lastInj = 0, 0, 0, 0
		local tapped, tapBusy, prevRel = false, false, nil
		local atSafe = false
		local origIcon = UIS.MouseIconEnabled
		local taps, rounds, hits, t0 = 0, 0, 0, os.clock()
		rootMiss = 0

		local function isOrange(c)
			return c.R >= 0.65 and c.G >= 0.2 and c.G <= 0.85 and c.B <= 0.35
		end

		local function isWhite(c) return c.R >= 0.9 and c.G >= 0.9 and c.B >= 0.9 end

		local function visible(o)
			local c = o
			while c and c ~= pg do
				if c:IsA("GuiObject") and not c.Visible then return false end
				if c:IsA("ScreenGui") and not c.Enabled then return false end
				c = c.Parent
			end
			return c == pg
		end

		-- cursor
		local function applyCursor()
			if C.HIDE_CURSOR and enabled then
				if UIS.MouseIconEnabled then UIS.MouseIconEnabled = false end
			elseif UIS.MouseIconEnabled ~= origIcon then
				UIS.MouseIconEnabled = origIcon
			end
		end
		cn(UIS:GetPropertyChangedSignal("MouseIconEnabled"), function()
			if C.HIDE_CURSOR and enabled and UIS.MouseIconEnabled then
				UIS.MouseIconEnabled = false
			end
		end)

		local function safePt()
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or V2(1920, 1080)
			return vp.X * C.SAFE_X + C.TAP_OFF_X, vp.Y * C.SAFE_Y + C.TAP_OFF_Y
		end

		-- input: every click lands on the tap point, never on a HUD button
		local function pressDown()
			lastInj = os.clock()
			local x, y = safePt()
			if typeof(mousemoveabs) == "function" and (not atSafe or os.clock() - lastMouse > 0.5) then
				lastMouse = os.clock()
				atSafe = true
				pcall(mousemoveabs, x, y)
			end
			if typeof(mouse1press) == "function" and typeof(mouse1release) == "function" then
				pcall(mouse1press)
				holdVia = "exec"
			else
				pcall(function() VIM:SendMouseButtonEvent(x, y, 0, true, game, 1) end)
				holdVia = "vim"
			end
		end

		local function pressUp()
			lastInj = os.clock()
			local x, y = safePt()
			if holdVia == "exec" or (holdVia == nil and typeof(mouse1release) == "function") then
				pcall(mouse1release)
			else
				pcall(function() VIM:SendMouseButtonEvent(x, y, 0, false, game, 1) end)
			end
		end

		local function setHold(s)
			if s == holding then return end
			holding = s
			if s then
				holdStart = os.clock()
				pressDown()
			else
				pressUp()
			end
		end

		local function forceRelease()
			holding = false
			pressUp()
			holdVia = nil
		end
		env.AUTOFISH_KILL = function()
			dead = true
			pcall(function() if env.AFMENU_KILL then env.AFMENU_KILL() end end)
			env.AF = nil
			for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
			pcall(forceRelease)
			pcall(function() UIS.MouseIconEnabled = origIcon end)
			pcall(function() gui:Destroy() end)
		end

		-- give chat focus back if a synthetic click stole it
		cn(UIS.TextBoxFocused, function(t)
			local c
			c = t.FocusLost:Connect(function(en)
				c:Disconnect()
				if not en and not dead and os.clock() - lastInj < 0.25 then
					task.defer(function() pcall(function() t:CaptureFocus() end) end)
				end
			end)
		end)

		-- gui buttons (start / stop fishing)
		local function findBtn(exact)
			for _, d in ipairs(pg:GetDescendants()) do
				if (d:IsA("TextButton") or d:IsA("TextLabel")) and visible(d) then
					local t = string.lower((d.Text:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")))
					if t == exact then
						return (d:IsA("GuiButton") and d) or d:FindFirstAncestorWhichIsA("GuiButton") or d
					end
				end
			end
		end

		local function clickGui(o)
			forceRelease()
			atSafe = false -- kursor akan pindah ke tombol, nanti dikembalikan
			if typeof(firesignal) == "function" and o:IsA("GuiButton") then
				if pcall(function()
					firesignal(o.MouseButton1Down)
					firesignal(o.MouseButton1Click)
					firesignal(o.Activated)
					end) then
					return
				end
			end
			local p, s = o.AbsolutePosition, o.AbsoluteSize
			if s.X < 4 or s.Y < 4 then return end
			local x, y = p.X + s.X / 2, p.Y + s.Y / 2 + GS:GetGuiInset().Y
			if typeof(mousemoveabs) == "function" then pcall(mousemoveabs, x, y) end
			pcall(function()
				VIM:SendMouseButtonEvent(x, y, 0, true, game, 1)
				task.wait(0.06)
				VIM:SendMouseButtonEvent(x, y, 0, false, game, 1)
			end)
			-- balikin kursor ke titik tap supaya tap berikutnya tidak kena tombol
			local sx, sy = safePt()
			if typeof(mousemoveabs) == "function" then
				task.wait(0.05)
				pcall(mousemoveabs, sx, sy)
				atSafe = true
				lastMouse = os.clock()
			end
		end

		local function startFishing()
			if findBtn("stop fishing") then return end
			local b = findBtn("start fishing")
			if b then
				log("Start Fishing")
				clickGui(b)
			end
		end

		local function recast()
			local b = findBtn("stop fishing")
			if b then
				log("Recast")
				clickGui(b)
				task.wait(1.2)
				startFishing()
			end
		end

		-- gauge detection
		local function scan(r, sw)
			local os_, ws = {}, {}
			for _, d in ipairs(r:GetDescendants()) do
				if d:IsA("Frame") and d.BackgroundTransparency < 0.5 then
					local s, p = d.AbsoluteSize, d.AbsolutePosition
					if s.X >= 6 and s.Y >= 2 and (p.X + s.X / 2) <= sw * C.MAX_X then
						local c = d.BackgroundColor3
						if s.Y >= 20 and isOrange(c) and visible(d) then
							os_[#os_ + 1] = d
						elseif s.Y <= 16 and isWhite(c) and visible(d) then
							ws[#ws + 1] = d
						end
					end
				end
			end
			for _, o in ipairs(os_) do
				local ox, ow = o.AbsolutePosition.X, o.AbsoluteSize.X
				for _, w in ipairs(ws) do
					local wx = w.AbsolutePosition.X + w.AbsoluteSize.X / 2
					if wx >= ox - 20 and wx <= ox + ow + 20 then return o, w end
				end
			end
		end

		local function valid(o) return o and o.Parent and o.AbsoluteSize.X > 0 and visible(o) end

		local function dropGauge(why)
			if hadGauge then log("Gauge lepas:", why) end
			if why == "hilang" then rounds = rounds + 1 end
			hadGauge = false
			oz, wz = nil, nil
			forceRelease()
		end

		local function setEnabled(v)
			enabled = v
			if not v then
				forceRelease()
				oz, wz, hadGauge = nil, nil, false
			else
				lastSeen = os.clock()
			end
			applyCursor()
			log(v and "ON" or "OFF")
		end
		pcall(function() status.Activated:Connect(function() setEnabled(not enabled) end) end)
		if C.KEY then
			cn(UIS.InputBegan, function(i, gp)
				if not gp and i.KeyCode == C.KEY then setEnabled(not enabled) end
			end)
		end

		-- main loop
		local function step(dt)
			if not enabled then return end
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or V2(1920, 1080)
			local now = os.clock()
			if not (valid(oz) and valid(wz)) then
				if oz or wz then dropGauge("hilang") end
				if holding then forceRelease() end
				if now - lastScan < C.RESCAN then return end
				lastScan = now
				local r = (root and root.Parent) and root or pg
				oz, wz = scan(r, vp.X)
				if not oz and r ~= pg then
					rootMiss = rootMiss + 1
					if rootMiss >= 8 then root, rootMiss = nil, 0 end
				end
				if oz then
					rootMiss = 0
					root = oz:FindFirstAncestorWhichIsA("ScreenGui") or root
					hadGauge = true
					lastSeen = now
					lastMoved = now
					lastOY, lastWY = oz.AbsolutePosition.Y, wz.AbsolutePosition.Y
					oPrev = lastOY + oz.AbsoluteSize.Y / 2
					wPrev = lastWY + wz.AbsoluteSize.Y / 2
					wVel, lastRise = 0, now
					tapped, tapBusy, prevRel = false, false, nil
					pcall(function()
						if typeof(mousemoveabs) == "function" then
							local px, py = safePt()
							mousemoveabs(px, py)
							atSafe, lastMouse = true, now
						end
					end)
					log("Gauge ditemukan")
					return
				end
				local idle = now - lastSeen
				if C.AUTO_START and idle >= C.START_WAIT and now - lastStart >= C.START_RETRY then
					lastStart = now
					task.spawn(startFishing)
				end
				if C.RECAST > 0 and idle >= C.RECAST and now - lastRecast >= C.RECAST then
					lastRecast = now
					lastSeen = now
					task.spawn(recast)
				end
				return
			end
			lastSeen = now
			local oY, wY = oz.AbsolutePosition.Y, wz.AbsolutePosition.Y
			if math.abs(oY - lastOY) > 0.5 or math.abs(wY - lastWY) > 0.5 then
				lastMoved = now
				lastOY, lastWY = oY, wY
			elseif now - lastMoved > C.STUCK then
				dropGauge("macet")
				lastMoved = now
				return
			end
			local oH = oz.AbsoluteSize.Y
			local oC = oY + oH / 2
			local wC = wY + wz.AbsoluteSize.Y / 2
			wVel = wVel + ((wC - wPrev) / math.max(dt, 1 / 240) - wVel) * C.SMOOTH
			if math.abs(oC - oPrev) > math.max(C.JUMP, oH * 0.5) then
				lastRise = now
				tapped, prevRel = false, nil
				hits = hits + 1
				log("Zona pindah")
			end
			oPrev, wPrev = oC, wC

			-- steering
			local ep = (wC + wVel * C.LEAD) - oC
			local band = math.max(C.MIN_BAND, oH * C.BAND)
			local up, down = ep > band, ep < -band
			if C.INVERT then up, down = down, up end
			if not tapBusy then
				if up then
					setHold(true)
				elseif down then
					setHold(false)
				end
			end

			-- auto-tap
			if C.TAP then
				local rel = (wC + wVel * C.TAP_LEAD) - oC
				local tb = math.max(C.TAP_MIN, oH * C.TAP_RATIO)
				local crossed = prevRel ~= nil and prevRel * rel <= 0
				prevRel = rel
				local inside = math.abs(wC - oC) <= oH / 2
				if inside and (math.abs(rel) <= tb or crossed) and not tapped and not tapBusy and now - lastTap >= C.TAP_CD then
					tapped, lastTap, tapBusy = true, now, true
					taps = taps + 1
					task.spawn(function()
						if holding then
							pressUp()
							task.wait(0.02)
							pressDown()
						else
							pressDown()
							task.wait(0.03)
							pressUp()
						end
						tapBusy = false
					end)
				elseif math.abs(wC - oC) > oH / 2 + 6 then
					tapped = false
				end
			end

			-- click got swallowed, press again
			if holding and not C.INVERT then
				if wVel < -20 then lastRise = now end
				if (wC - oC) > (oH / 2 + band) and now - holdStart > 0.5 and now - lastRise > 0.5 then
					log("Klik tak merespons, ulang")
					forceRelease()
					holding = true
					pressDown()
					holdStart, lastRise = now, now
				end
			end
		end

		local function applyAll()
			applyCursor()
			pcall(function() status.Visible = C.LABEL end)
		end
		local lastErr, lastCur = nil, 0
		cn(RS.Heartbeat, function(dt)
			local ok, e = pcall(step, dt)
			if not ok and e ~= lastErr then
				lastErr = e
				log("ERROR:", e)
			end
			lastCur = lastCur + dt
			if lastCur > 1 then
				lastCur = 0
				pcall(applyAll)
			end
		end)

		-- anti-afk
		local function afkPulse()
			pcall(function()
				VU:CaptureController()
				VU:ClickButton2(V2())
			end)
			pcall(function()
				local x, y = safePt()
				local j = math.random(-4, 4)
				VIM:SendMouseMoveEvent(x + j, y - j, game)
			end)
			pcall(function()
				VIM:SendKeyEvent(true, E.KeyCode.F13, false, game)
				task.wait(0.05)
				VIM:SendKeyEvent(false, E.KeyCode.F13, false, game)
			end)
			pcall(function()
				local cam = workspace.CurrentCamera
				local cf = cam and cam.CFrame or CFrame.new()
				VU:CaptureController()
				VU:Button2Down(V2(0, 0), cf)
				task.wait(0.1)
				VU:Button2Up(V2(0, 0), cf)
			end)
		end
		cn(lp.Idled, function() task.spawn(afkPulse) end)
		task.spawn(function()
			while not dead do
				task.wait(math.random(C.AFK_MIN, C.AFK_MAX))
				if dead then break end
				if C.AFK then afkPulse() end
			end
		end)

		-- auto rejoin
		local rejoining = false

		local function rejoin()
			if dead or rejoining or not C.REJOIN then return end
			rejoining = true
			log("Terputus, rejoin...")
			local q = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
			if q and typeof(isfile) == "function" and isfile(C.REJOIN_FILE) then
				pcall(q, 'loadstring(readfile("' .. C.REJOIN_FILE .. '"))()')
			end
			task.wait(3)
			pcall(function() TP:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp) end)
			task.wait(10)
			pcall(function() TP:Teleport(game.PlaceId, lp) end)
			task.wait(15)
			rejoining = false
		end
		task.spawn(function()
			pcall(function()
				cn(GS.ErrorMessageChanged, function()
					local m = GS:GetErrorMessage()
					if m and m ~= "" then task.spawn(rejoin) end
				end)
			end)
			pcall(function()
				local g = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 15)
				local ov = g and g:WaitForChild("promptOverlay", 15)
				if ov then
					cn(ov.ChildAdded, function(c) if c.Name == "ErrorPrompt" then task.spawn(rejoin) end end)
				end
			end)
		end)

		-- api used by the menu
		env.AF = {C = C, set = setEnabled, apply = applyAll, rejoin = rejoin, kill = env.AUTOFISH_KILL, log = log, status = status,
			get = function()
				return {on = enabled, gauge = hadGauge, taps = taps, rounds = rounds, hits = hits, t0 = t0}
		end}
		applyAll()
		forceRelease()
		task.delay(2, function()
			if dead then return end
			log("siap | kursor " .. (UIS.MouseIconEnabled and "TERLIHAT" or "tersembunyi") .. " | AFK " .. (C.AFK and "on" or "off") .. " | rejoin " .. (C.REJOIN and "on" or "off"))
		end)
	end)
	if not okMain then log("ERROR FATAL:", errMain) end
end

-- ------------------------------------------------------------
-- menu: ui, tabs and hud info
-- ------------------------------------------------------------
do
	local AF = env.AF
	local C = AF.C
	C.MENU = C.MENU or 0.9
	local M = {COLOR = C.LOGO_COLOR or Color3.new(0, 0, 0), ASSET = ""}
	local dead, conns = false, {}

	local function cn(s, f)
		local c = s:Connect(f)
		conns[#conns + 1] = c
		return c
	end
	pcall(function()
		local o = pg:FindFirstChild("AutofishMenu")
		if o then o:Destroy() end
	end)

	-- logo (1-bit png, base64)
	local LOGO = [=[
iVBORw0KGgoAAAANSUhEUgAAAEgAAABIAQMAAABvIyEEAAAABlBMVEUAAAD///+l2Z/dAAAAAnRSTlMA/1uRIrUAAAHOSURBVHja
bdIxixQHFAfw37xZd04YvCUcxwirLsQ0pplySSC7BEv9AlaCwtU2YhHM2lhKbFLlW+QDZMIux4kQD4Q0WgyiuOAhq+zheszeWLhN
IK/6Fa/4/3mP/5+srTf6tT39iqQxqsB2JV1A8gh3JlAhJaV3wJk1okAxRpbbUtZCdoLyNx3njvXm9QrDRKHqC0MTSfURtf3ilkyo
rd3UiIT1g4qJdGL8IpVUUm7e6FJFB68wSNO18v2btQUM7nYR6F3vIrKFI7ntOu3fS6rd7558OmuYNdn9elTnSqPp22kjD2Y/vGxm
KLg0XVHE0qiWNQaytMmm9aiqo/+0s6X395+vlY1fpj+5lCtH7Ye3z9omDzO/+8aMkn47JA9ccHuT6sre9xvd9sdGbWGj/eSfCUGS
X50jtjZH6UWNyy2NQlq0RaUImEEsN3uDtHty5uy/75aHOxH4EeNY6S7mDi0ikbOam0Sj6FSW6jAp7Q5OEknyl2u9nef322jTcXNU
r3/GK4XCnlR7kC+b5sXncKDQcU54jZW+8FEpDJEZC7WOpjJOklo4HVROH1ZC+5h2awLffs2fcrzm9FDQvefiIR3yrHUelNvtIt80
LP77t18ARxGfDevvhFsAAAAASUVORK5CYII=
]=]
	local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

	local function dec(d)
		d = d:gsub("[^" .. B64 .. "=]", "")
		local o, b, n = {}, 0, 0
		for i = 1, #d do
			local c = d:sub(i, i)
			if c == "=" then break end
			b = b * 64 + (B64:find(c, 1, true) - 1)
			n = n + 6
			if n >= 8 then
				n = n - 8
				local v = 2 ^ n
				o[#o + 1] = string.char(math.floor(b / v) % 256)
				b = b % v
			end
		end
		return table.concat(o)
	end

	local function logoAsset()
		if M.ASSET ~= "" then return M.ASSET end
		if typeof(writefile) == "function" and typeof(getcustomasset) == "function" then
			local ok, r = pcall(function()
				writefile("autofish_logo2.png", dec(LOGO))
				return getcustomasset("autofish_logo2.png")
			end)
			if ok then return r end
		end
	end
	local okM, errM = pcall(function()
		local gui = Instance.new("ScreenGui")
		gui.Name = "AutofishMenu"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 998
		gui.IgnoreGuiInset = true
		gui.Parent = pg
		env.AFMENU_KILL then env.AFMENU_KILL() end end)
			env.AF = nil
			for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
			pcall(forceRelease)
			pcall(function() UIS.MouseIconEnabled = origIcon end)
			pcall(function() gui:Destroy() end)
		end

		-- give chat focus back if a synthetic click stole it
		cn(UIS.TextBoxFocused, function(t)
			local c
			c = t.FocusLost:Connect(function(en)
				c:Disconnect()
				if not en and not dead and os.clock() - lastInj < 0.25 then
					task.defer(function() pcall(function() t:CaptureFocus() end) end)
				end
			end)
		end)

		-- gui buttons (start / stop fishing)
		local function findBtn(exact)
			for _, d in ipairs(pg:GetDescendants()) do
				if (d:IsA("TextButton") or d:IsA("TextLabel")) and visible(d) then
					local t = string.lower((d.Text:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")))
					if t == exact then
						return (d:IsA("GuiButton") and d) or d:FindFirstAncestorWhichIsA("GuiButton") or d
					end
				end
			end
		end

		local function clickGui(o)
			forceRelease()
			atSafe = false -- kursor akan pindah ke tombol, nanti dikembalikan
			if typeof(firesignal) == "function" and o:IsA("GuiButton") then
				if pcall(function()
					firesignal(o.MouseButton1Down)
					firesignal(o.MouseButton1Click)
					firesignal(o.Activated)
					end) then
					return
				end
			end
			local p, s = o.AbsolutePosition, o.AbsoluteSize
			if s.X < 4 or s.Y < 4 then return end
			local x, y = p.X + s.X / 2, p.Y + s.Y / 2 + GS:GetGuiInset().Y
			if typeof(mousemoveabs) == "function" then pcall(mousemoveabs, x, y) end
			pcall(function()
				VIM:SendMouseButtonEvent(x, y, 0, true, game, 1)
				task.wait(0.06)
				VIM:SendMouseButtonEvent(x, y, 0, false, game, 1)
			end)
			-- balikin kursor ke titik tap supaya tap berikutnya tidak kena tombol
			local sx, sy = safePt()
			if typeof(mousemoveabs) == "function" then
				task.wait(0.05)
				pcall(mousemoveabs, sx, sy)
				atSafe = true
				lastMouse = os.clock()
			end
		end

		local function startFishing()
			if findBtn("stop fishing") then return end
			local b = findBtn("start fishing")
			if b then
				log("Start Fishing")
				clickGui(b)
			end
		end

		local function recast()
			local b = findBtn("stop fishing")
			if b then
				log("Recast")
				clickGui(b)
				task.wait(1.2)
				startFishing()
			end
		end

		-- gauge detection
		local function scan(r, sw)
			local os_, ws = {}, {}
			for _, d in ipairs(r:GetDescendants()) do
				if d:IsA("Frame") and d.BackgroundTransparency < 0.5 then
					local s, p = d.AbsoluteSize, d.AbsolutePosition
					if s.X >= 6 and s.Y >= 2 and (p.X + s.X / 2) <= sw * C.MAX_X then
						local c = d.BackgroundColor3
						if s.Y >= 20 and isOrange(c) and visible(d) then
							os_[#os_ + 1] = d
						elseif s.Y <= 16 and isWhite(c) and visible(d) then
							ws[#ws + 1] = d
						end
					end
				end
			end
			for _, o in ipairs(os_) do
				local ox, ow = o.AbsolutePosition.X, o.AbsoluteSize.X
				for _, w in ipairs(ws) do
					local wx = w.AbsolutePosition.X + w.AbsoluteSize.X / 2
					if wx >= ox - 20 and wx <= ox + ow + 20 then return o, w end
				end
			end
		end

		local function valid(o) return o and o.Parent and o.AbsoluteSize.X > 0 and visible(o) end

		local function dropGauge(why)
			if hadGauge then log("Gauge lepas:", why) end
			if why == "hilang" then rounds = rounds + 1 end
			hadGauge = false
			oz, wz = nil, nil
			forceRelease()
		end

		local function setEnabled(v)
			enabled = v
			if not v then
				forceRelease()
				oz, wz, hadGauge = nil, nil, false
			else
				lastSeen = os.clock()
			end
			applyCursor()
			log(v and "ON" or "OFF")
		end
		pcall(function() status.Activated:Connect(function() setEnabled(not enabled) end) end)
		if C.KEY then
			cn(UIS.InputBegan, function(i, gp)
				if not gp and i.KeyCode == C.KEY then setEnabled(not enabled) end
			end)
		end

		-- main loop
		local function step(dt)
			if not enabled then return end
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or V2(1920, 1080)
			local now = os.clock()
			if not (valid(oz) and valid(wz)) then
				if oz or wz then dropGauge("hilang") end
				if holding then forceRelease() end
				if now - lastScan < C.RESCAN then return end
				lastScan = now
				local r = (root and root.Parent) and root or pg
				oz, wz = scan(r, vp.X)
				if not oz and r ~= pg then
					rootMiss = rootMiss + 1
					if rootMiss >= 8 then root, rootMiss = nil, 0 end
				end
				if oz then
					rootMiss = 0
					root = oz:FindFirstAncestorWhichIsA("ScreenGui") or root
					hadGauge = true
					lastSeen = now
					lastMoved = now
					lastOY, lastWY = oz.AbsolutePosition.Y, wz.AbsolutePosition.Y
					oPrev = lastOY + oz.AbsoluteSize.Y / 2
					wPrev = lastWY + wz.AbsoluteSize.Y / 2
					wVel, lastRise = 0, now
					tapped, tapBusy, prevRel = false, false, nil
					pcall(function()
						if typeof(mousemoveabs) == "function" then
							local px, py = safePt()
							mousemoveabs(px, py)
							atSafe, lastMouse = true, now
						end
					end)
					log("Gauge ditemukan")
					return
				end
				local idle = now - lastSeen
				if C.AUTO_START and idle >= C.START_WAIT and now - lastStart >= C.START_RETRY then
					lastStart = now
					task.spawn(startFishing)
				end
				if C.RECAST > 0 and idle >= C.RECAST and now - lastRecast >= C.RECAST then
					lastRecast = now
					lastSeen = now
					task.spawn(recast)
				end
				return
			end
			lastSeen = now
			local oY, wY = oz.AbsolutePosition.Y, wz.AbsolutePosition.Y
			if math.abs(oY - lastOY) > 0.5 or math.abs(wY - lastWY) > 0.5 then
				lastMoved = now
				lastOY, lastWY = oY, wY
			elseif now - lastMoved > C.STUCK then
				dropGauge("macet")
				lastMoved = now
				return
			end
			local oH = oz.AbsoluteSize.Y
			local oC = oY + oH / 2
			local wC = wY + wz.AbsoluteSize.Y / 2
			wVel = wVel + ((wC - wPrev) / math.max(dt, 1 / 240) - wVel) * C.SMOOTH
			if math.abs(oC - oPrev) > math.max(C.JUMP, oH * 0.5) then
				lastRise = now
				tapped, prevRel = false, nil
				hits = hits + 1
				log("Zona pindah")
			end
			oPrev, wPrev = oC, wC

			-- steering
			local ep = (wC + wVel * C.LEAD) - oC
			local band = math.max(C.MIN_BAND, oH * C.BAND)
			local up, down = ep > band, ep < -band
			if C.INVERT then up, down = down, up end
			if not tapBusy then
				if up then
					setHold(true)
				elseif down then
					setHold(false)
				end
			end

			-- auto-tap
			if C.TAP then
				local rel = (wC + wVel * C.TAP_LEAD) - oC
				local tb = math.max(C.TAP_MIN, oH * C.TAP_RATIO)
				local crossed = prevRel ~= nil and prevRel * rel <= 0
				prevRel = rel
				local inside = math.abs(wC - oC) <= oH / 2
				if inside and (math.abs(rel) <= tb or crossed) and not tapped and not tapBusy and now - lastTap >= C.TAP_CD then
					tapped, lastTap, tapBusy = true, now, true
					taps = taps + 1
					task.spawn(function()
						if holding then
							pressUp()
							task.wait(0.02)
							pressDown()
						else
							pressDown()
							task.wait(0.03)
							pressUp()
						end
						tapBusy = false
					end)
				elseif math.abs(wC - oC) > oH / 2 + 6 then
					tapped = false
				end
			end

			-- click got swallowed, press again
			if holding and not C.INVERT then
				if wVel < -20 then lastRise = now end
				if (wC - oC) > (oH / 2 + band) and now - holdStart > 0.5 and now - lastRise > 0.5 then
					log("Klik tak merespons, ulang")
					forceRelease()
					holding = true
					pressDown()
					holdStart, lastRise = now, now
				end
			end
		end

		local function applyAll()
			applyCursor()
			pcall(function() status.Visible = C.LABEL end)
		end
		local lastErr, lastCur = nil, 0
		cn(RS.Heartbeat, function(dt)
			local ok, e = pcall(step, dt)
			if not ok and e ~= lastErr then
				lastErr = e
				log("ERROR:", e)
			end
			lastCur = lastCur + dt
			if lastCur > 1 then
				lastCur = 0
				pcall(applyAll)
			end
		end)

		-- anti-afk
		local function afkPulse()
			pcall(function()
				VU:CaptureController()
				VU:ClickButton2(V2())
			end)
			pcall(function()
				local x, y = safePt()
				local j = math.random(-4, 4)
				VIM:SendMouseMoveEvent(x + j, y - j, game)
			end)
			pcall(function()
				VIM:SendKeyEvent(true, E.KeyCode.F13, false, game)
				task.wait(0.05)
				VIM:SendKeyEvent(false, E.KeyCode.F13, false, game)
			end)
			pcall(function()
				local cam = workspace.CurrentCamera
				local cf = cam and cam.CFrame or CFrame.new()
				VU:CaptureController()
				VU:Button2Down(V2(0, 0), cf)
				task.wait(0.1)
				VU:Button2Up(V2(0, 0), cf)
			end)
		end
		cn(lp.Idled, function() task.spawn(afkPulse) end)
		task.spawn(function()
			while not dead do
				task.wait(math.random(C.AFK_MIN, C.AFK_MAX))
				if dead then break end
				if C.AFK then afkPulse() end
			end
		end)

		-- auto rejoin
		local rejoining = false

		local function rejoin()
			if dead or rejoining or not C.REJOIN then return end
			rejoining = true
			log("Terputus, rejoin...")
			local q = queue_on_teleport or (syn and syn.queue_on_teleport) or (fluxus and fluxus.queue_on_teleport)
			if q and typeof(isfile) == "function" and isfile(C.REJOIN_FILE) then
				pcall(q, 'loadstring(readfile("' .. C.REJOIN_FILE .. '"))()')
			end
			task.wait(3)
			pcall(function() TP:TeleportToPlaceInstance(game.PlaceId, game.JobId, lp) end)
			task.wait(10)
			pcall(function() TP:Teleport(game.PlaceId, lp) end)
			task.wait(15)
			rejoining = false
		end
		task.spawn(function()
			pcall(function()
				cn(GS.ErrorMessageChanged, function()
					local m = GS:GetErrorMessage()
					if m and m ~= "" then task.spawn(rejoin) end
				end)
			end)
			pcall(function()
				local g = game:GetService("CoreGui"):WaitForChild("RobloxPromptGui", 15)
				local ov = g and g:WaitForChild("promptOverlay", 15)
				if ov then
					cn(ov.ChildAdded, function(c) if c.Name == "ErrorPrompt" then task.spawn(rejoin) end end)
				end
			end)
		end)

		-- api used by the menu
		env.AF = {C = C, set = setEnabled, apply = applyAll, rejoin = rejoin, kill = env.AUTOFISH_KILL, log = log, status = status,
			get = function()
				return {on = enabled, gauge = hadGauge, taps = taps, rounds = rounds, hits = hits, t0 = t0}
		end}
		applyAll()
		forceRelease()
		task.delay(2, function()
			if dead then return end
			log("siap | kursor " .. (UIS.MouseIconEnabled and "TERLIHAT" or "tersembunyi") .. " | AFK " .. (C.AFK and "on" or "off") .. " | rejoin " .. (C.REJOIN and "on" or "off"))
		end)
	end)
	if not okMain then log("ERROR FATAL:", errMain) end
end

-- ------------------------------------------------------------
-- menu: ui, tabs and hud info
-- ------------------------------------------------------------
do
	local AF = env.AF
	local C = AF.C
	C.MENU = C.MENU or 0.9
	local M = {COLOR = C.LOGO_COLOR or Color3.new(0, 0, 0), ASSET = ""}
	local dead, conns = false, {}

	local function cn(s, f)
		local c = s:Connect(f)
		conns[#conns + 1] = c
		return c
	end
	pcall(function()
		local o = pg:FindFirstChild("AutofishMenu")
		if o then o:Destroy() end
	end)

	-- logo (1-bit png, base64)
	local LOGO = [=[
iVBORw0KGgoAAAANSUhEUgAAAEgAAABIAQMAAABvIyEEAAAABlBMVEUAAAD///+l2Z/dAAAAAnRSTlMA/1uRIrUAAAHOSURBVHja
bdIxixQHFAfw37xZd04YvCUcxwirLsQ0pplySSC7BEv9AlaCwtU2YhHM2lhKbFLlW+QDZMIux4kQD4Q0WgyiuOAhq+zheszeWLhN
IK/6Fa/4/3mP/5+srTf6tT39iqQxqsB2JV1A8gh3JlAhJaV3wJk1okAxRpbbUtZCdoLyNx3njvXm9QrDRKHqC0MTSfURtf3ilkyo
rd3UiIT1g4qJdGL8IpVUUm7e6FJFB68wSNO18v2btQUM7nYR6F3vIrKFI7ntOu3fS6rd7558OmuYNdn9elTnSqPp22kjD2Y/vGxm
KLg0XVHE0qiWNQaytMmm9aiqo/+0s6X395+vlY1fpj+5lCtH7Ye3z9omDzO/+8aMkn47JA9ccHuT6sre9xvd9sdGbWGj/eSfCUGS
X50jtjZH6UWNyy2NQlq0RaUImEEsN3uDtHty5uy/75aHOxH4EeNY6S7mDi0ikbOam0Sj6FSW6jAp7Q5OEknyl2u9nef322jTcXNU
r3/GK4XCnlR7kC+b5sXncKDQcU54jZW+8FEpDJEZC7WOpjJOklo4HVROH1ZC+5h2awLffs2fcrzm9FDQvefiIR3yrHUelNvtIt80
LP77t18ARxGfDevvhFsAAAAASUVORK5CYII=
]=]
	local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

	local function dec(d)
		d = d:gsub("[^" .. B64 .. "=]", "")
		local o, b, n = {}, 0, 0
		for i = 1, #d do
			local c = d:sub(i, i)
			if c == "=" then break end
			b = b * 64 + (B64:find(c, 1, true) - 1)
			n = n + 6
			if n >= 8 then
				n = n - 8
				local v = 2 ^ n
				o[#o + 1] = string.char(math.floor(b / v) % 256)
				b = b % v
			end
		end
		return table.concat(o)
	end

	local function logoAsset()
		if M.ASSET ~= "" then return M.ASSET end
		if typeof(writefile) == "function" and typeof(getcustomasset) == "function" then
			local ok, r = pcall(function()
				writefile("autofish_logo2.png", dec(LOGO))
				return getcustomasset("autofish_logo2.png")
			end)
			if ok then return r end
		end
	end
	local okM, errM = pcall(function()
		local gui = Instance.new("ScreenGui")
		gui.Name = "AutofishMenu"
		gui.ResetOnSpawn = false
		gui.DisplayOrder = 998
		gui.IgnoreGuiInset = true
		gui.Parent = pg
		env.AFMENU_KILL = function()
			dead = true
			for _, c in ipairs(conns) do pcall(function() c:Disconnect() end) end
			pcall(function() gui:Destroy() end)
		end

		-- ui helpers
		local function mk(c, p, par)
			local o = Instance.new(c)
			for k, v in pairs(p) do o[k] = v end
			o.Parent = par
			return o
		end

		local function rnd(o, r) mk("UICorner", {CornerRadius = UDim.new(0, r)}, o) end
		local WH, BG, SB, CD, AC, DIM = Color3.new(1, 1, 1),
			RGB(8, 12, 22),
			RGB(14, 19, 32),
			RGB(24, 30, 46),
			RGB(0, 170, 255),
			RGB(150, 160, 180)

		local function isIn(i)
			return i.UserInputType == E.UserInputType.MouseButton1 or i.UserInputType == E.UserInputType.Touch
		end

		local function dragify(h, t, tap)
			local d, ds, sp, mv = false, nil, nil, false
			h.InputBegan:Connect(function(i)
				if isIn(i) then
					d, mv = true, false
					ds, sp = i.Position, t.Position
				end
			end)
			cn(UIS.InputChanged, function(i)
				if d and (i.UserInputType == E.UserInputType.MouseMovement or i.UserInputType == E.UserInputType.Touch) then
					local v = i.Position - ds
					if v.Magnitude > 8 then mv = true end
					if mv then
						t.Position = U(sp.X.Scale, sp.X.Offset + v.X, sp.Y.Scale, sp.Y.Offset + v.Y)
					end
				end
			end)
			cn(UIS.InputEnded, function(i) if d and isIn(i) then d = false if not mv and tap then tap() end end end)
		end

		local function lbl(par, p)
			p.BackgroundTransparency = 1
			p.TextColor3 = p.TextColor3 or WH
			p.Font = p.Font or FN
			p.TextSize = p.TextSize or 13
			p.TextXAlignment = p.TextXAlignment or XL
			return mk("TextLabel", p, par)
		end

		local function tbtn(par, p)
			local x, r = p.X or -8, p.R or 6
			p.X = nil
			p.R = nil
			p.BorderSizePixel = 0
			p.AutoButtonColor = false
			p.Font = FB
			p.TextSize = p.TextSize or 12
			p.TextColor3 = p.TextColor3 or WH
			p.AnchorPoint = V2(1, 0.5)
			p.Position = U(1, x, 0.5, 0)
			local b = mk("TextButton", p, par)
			rnd(b, r)
			return b
		end

		-- layout
		local K, W, H, h = C.MENU, 480, 300, 44

		local function SZ() return math.floor(h * K + 0.5) end
		local applyScale
		local logo = logoAsset()
		local root = mk("Frame", {
			Size = O(SZ(), SZ()),
			AnchorPoint = V2(1, 0),
			Position = U(1, -8, 0.3, 0),
			BackgroundTransparency = 1
		}, gui)
		local body = mk("Frame", {
			Size = O(W, H),
			BackgroundColor3 = BG,
			BackgroundTransparency = 0.1,
			BorderSizePixel = 0,
			Visible = false
		}, root)
		rnd(body, 8)
		local sc = mk("UIScale", {Scale = K}, body)
		mk("ImageLabel", {
			Size = O(170, 170),
			AnchorPoint = V2(0.5, 0.5),
			Position = O(138 + (W - 146) / 2, h + 8 + (H - h - 14) / 2),
			BackgroundTransparency = 1,
			Image = logo or "",
			ImageTransparency = 0.9
		}, body)
		local btn = mk("ImageButton", {
			Size = O(SZ(), SZ()),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			BorderSizePixel = 0,
			Image = logo or "",
			ZIndex = 3
		}, root)
		if not logo then
			lbl(btn, {
				Size = U(1, 0, 1, 0),
				Text = "AF",
				Font = FB,
				TextSize = 14,
				TextColor3 = M.COLOR,
				TextXAlignment = XC,
				ZIndex = 4
			})
		end
		local lab = lbl(root, {
			Size = O(SZ() + 16, 12),
			Position = U(0, -8, 0, SZ() + 2),
			Font = FB,
			TextSize = 9,
			TextStrokeTransparency = 0.5,
			TextXAlignment = XC
		})
		local tb = mk("Frame", {
			Position = O(h + 4, 0),
			Size = U(1, -(h + 4), 0, h),
			BackgroundTransparency = 1
		}, body)
		lbl(tb, {
			Position = O(6, 0),
			Size = U(1, -40, 1, 0),
			Text = "CULEX AUTOFISH  [v2.6]",
			Font = FB,
			TextSize = 14,
			TextColor3 = AC
		})
		mk("Frame", {
			Position = O(0, h),
			Size = U(1, 0, 0, 2),
			BackgroundColor3 = AC,
			
			BorderSizePixel = 0
		}, body)
		local side = mk("Frame", {
			Position = O(0, h + 2),
			Size = U(0, 130, 1, -(h + 2)),
			BackgroundColor3 = SB,
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0
		}, body)
		rnd(side, 8)

		-- pages and tabs
		local pages, tabs, nt = {}, {}, 0

		local function show(n)
			for k, p in pairs(pages) do p.Visible = (k == n) end
			for k, t in pairs(tabs) do
				t.b.BackgroundTransparency = (k == n) and 0 or 1
				t.a.Visible = (k == n)
			end
		end

		local function newPage(name)
			nt = nt + 1
			local b = mk("TextButton", {
				Size = U(1, -10, 0, 34),
				Position = O(5, 8 + (nt - 1) * 40),
				BackgroundColor3 = CD,
				BorderSizePixel = 0,
				Text = "   " .. name,
				Font = FB,
				TextSize = 14,
				TextColor3 = WH,
				TextXAlignment = XL,
				AutoButtonColor = false
			}, side)
			rnd(b, 6)
			tabs[name] = {b = b, a = mk("Frame", {
				Size = O(3, 20),
				Position = O(4, 7),
				BackgroundColor3 = AC,
				BorderSizePixel = 0
			}, b)}
			local f = mk("ScrollingFrame", {
				Position = O(138, h + 8),
				Size = U(1, -146, 1, -(h + 14)),
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ScrollBarThickness = 3,
				AutomaticCanvasSize = E.AutomaticSize.Y,
				CanvasSize = U(),
				Visible = false
			}, body)
			mk("UIListLayout", {Padding = UDim.new(0, 6), SortOrder = E.SortOrder.LayoutOrder}, f)
			pages[name] = f
			b.Activated:Connect(function() show(name) end)
			local P = {n = 0}

			function P.add(c, p)
				P.n = P.n + 1
				p.LayoutOrder = P.n
				return mk(c, p, f)
			end
			P.add("TextLabel", {
				Size = U(1, 0, 0, 30),
				BackgroundTransparency = 1,
				Text = name,
				Font = FB,
				TextSize = 20,
				TextColor3 = WH,
				TextXAlignment = XL
			})
			return P
		end

		local function head(P, t)
			P.add("TextLabel", {
				Size = U(1, 0, 0, 20),
				BackgroundTransparency = 1,
				Text = t,
				Font = FB,
				TextSize = 13,
				TextColor3 = AC,
				TextXAlignment = XL
			})
		end

		local function card(P, label, ht)
			local c = P.add("Frame", {
				Size = U(1, -6, 0, ht or 38),
				BackgroundColor3 = CD,
				BackgroundTransparency = 0.1,
				BorderSizePixel = 0
			})
			rnd(c, 6)
			if label then
				lbl(c, {Position = O(10, 0), Size = U(1, -130, 1, 0), Text = label})
			end
			return c
		end
		local sync = {}

		local function sw(P, label, get, set)
			local b = tbtn(card(P, label), {Size = O(56, 24), R = 12})

			local function r()
				local v = get()
				b.Text = v and "ON" or "OFF"
				b.BackgroundColor3 = v and RGB(30, 150, 85) or RGB(95, 40, 48)
			end
			b.Activated:Connect(function()
				set(not get())
				r()
			end)
			r()
			sync[#sync + 1] = r
			pcall(function() set(get()) end)
		end

		local function stp(P, label, key, d, lo, hi, fmt, fn)
			local c = card(P, label)
			local v = lbl(c, {
				AnchorPoint = V2(1, 0.5),
				Position = U(1, -40, 0.5, 0),
				Size = O(56, 24),
				TextXAlignment = XC,
				Font = FC
			})

			local function r() v.Text = string.format(fmt, C[key]) end

			local function bt(t, x, dd)
				local b = tbtn(c, {
					X = x,
					Size = O(26, 24),
					BackgroundColor3 = SB,
					Text = t,
					TextSize = 16,
					TextColor3 = AC
				})
				b.Activated:Connect(function()
					local n = math.floor((C[key] + dd) / d + 0.5) * d
					C[key] = math.max(lo, math.min(hi, n))
					r()
					if fn then fn() end
				end)
			end
			bt("-", -100, -d)
			bt("+", -8, d)
			r()
		end

		local function act(P, label, txt, fn)
			local b = tbtn(card(P, label), {
				Size = O(76, 24),
				BackgroundColor3 = AC,
				Text = txt
			})
			b.Activated:Connect(function()
				-- kedip hijau tiap ditekan (kecuali tombol yang lagi "aktif")
				b.BackgroundColor3 = RGB(30, 150, 85)
				task.delay(0.3, function()
					if b.Parent and not b:GetAttribute("hold") then b.BackgroundColor3 = AC end
				end)
				pcall(fn)
			end)
			return b
		end

		-- profile
		local P1 = newPage("Profil")
		local pc = card(P1, nil, 96)
		local av = mk("ImageLabel", {
			Position = O(10, 10),
			Size = O(76, 76),
			BackgroundColor3 = BG,
			BorderSizePixel = 0
		}, pc)
		rnd(av, 38)
		task.spawn(function()
			pcall(function()
				av.Image = Players:GetUserThumbnailAsync(lp.UserId, E.ThumbnailType.HeadShot, E.ThumbnailSize.Size150x150)
			end)
		end)
		local ex = "?"
		pcall(function() ex = identifyexecutor() end)
		lbl(pc, {Position = O(96, 6), Size = U(1, -100, 1, -10), Font = FC, TextSize = 12, TextYAlignment = E.TextYAlignment.Top,
			Text = string.format("%s\n@%s\nID    : %d\nUmur  : %d hari\nExec  : %s\nDevice: %s", lp.DisplayName, lp.Name, lp.UserId, lp.AccountAge, tostring(ex), (UIS.TouchEnabled and not UIS.KeyboardEnabled) and "Mobile" or "PC")})

		-- titik tap: tekan "Atur", lalu tap di layar
		local pickingTap, atBtn = false, nil

		local function pickState(on)
			pickingTap = on
			if atBtn then
				atBtn:SetAttribute("hold", on)
				atBtn.BackgroundColor3 = on and RGB(255, 150, 0) or AC
				atBtn.Text = on and "Tap..." or "Atur"
			end
		end

		cn(UIS.InputBegan, function(i)
			if not pickingTap then return end
			local okType = i.UserInputType == E.UserInputType.Touch or (not UIS.TouchEnabled and i.UserInputType == E.UserInputType.MouseButton1)
			if not okType then return end
			pickState(false)
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or V2(1920, 1080)
			local x = math.clamp(i.Position.X / vp.X, 0.02, 0.98)
			local y = math.clamp((i.Position.Y + GS:GetGuiInset().Y) / vp.Y, 0.02, 0.98)
			C.SAFE_X, C.SAFE_Y = x, y
			pcall(function() writefile(C.TAP_FILE, string.format("%.4f,%.4f", x, y)) end)
			AF.log(string.format("titik tap disimpan (%.0f%%, %.0f%%)", x * 100, y * 100))
		end)

		-- automatically
		local P2 = newPage("Automatically")
		head(P2, "Auto Fish")
		-- satu tombol: reel + auto tap + auto start + auto recast
		sw(P2, "Script (ON/OFF)", function() return AF.get().on end, function(v) AF.set(v) end)
		atBtn = act(P2, "Titik tap", "Atur", function()
			if pickingTap then
				pickState(false)
				AF.log("atur titik tap dibatalkan")
			else
				pickState(true)
				AF.log("tap di layar untuk titik tap...")
			end
		end)
		head(P2, "Kalibrasi")
		stp(P2, "Tap lead (detik)", "TAP_LEAD", 0.005, 0, 0.15, "%.3f")
		stp(P2, "Kemudi lead (detik)", "LEAD", 0.01, 0, 0.2, "%.2f")
		stp(P2, "Lebar zona tap", "TAP_RATIO", 0.01, 0.02, 0.3, "%.2f")
		stp(P2, "Ukuran menu", "MENU", 0.05, 0.6, 1.4, "%.2f", function() applyScale() end)
		head(P2, "Sistem")
		sw(P2, "Sembunyikan kursor", function() return C.HIDE_CURSOR end, function(v)
			C.HIDE_CURSOR = v
			AF.apply()
		end)
		sw(P2, "Anti-AFK", function() return C.AFK end, function(v) C.AFK = v end)
		sw(P2, "Auto rejoin", function() return C.REJOIN end, function(v) C.REJOIN = v end)
		sw(P2, "Label status", function() return C.LABEL end, function(v)
			C.LABEL = v
			AF.apply()
		end)
		act(P2, "Pindah server", "Rejoin", function() AF.rejoin() end)
		act(P2, "Matikan script", "Tutup", function() AF.kill() end)

		-- info
		local P3 = newPage("Info")
		local info, picks, picking, saved = {}, {}, nil, {}

		local function path(d)
			local t = {}
			while d and d ~= pg do
				local k = 0
				for _, c in ipairs(d.Parent:GetChildren()) do
					if c.Name == d.Name then k = k + 1 end
					if c == d then break end
				end
				table.insert(t, 1, d.Name .. "#" .. k)
				d = d.Parent
			end
			return table.concat(t, "/")
		end

		local function resolve(p)
			local o = pg
			for n, k in p:gmatch("([^/#]+)#(%d+)") do
				local i, f = 0
				for _, c in ipairs(o:GetChildren()) do
					if c.Name == n then
						i = i + 1
						if i == tonumber(k) then
							f = c
							break
						end
					end
				end
				o = f
				if not o then return end
			end
			return o
		end
		pcall(function()
			if isfile("autofish_pick.txt") then
				for k, p in readfile("autofish_pick.txt"):gmatch("(%a)=([^\n]+)") do
					saved[k] = p
				end
			end
		end)

		local function savePicks()
			pcall(function()
				local t = {}
				for k, p in pairs(saved) do t[#t + 1] = k .. "=" .. p end
				writefile("autofish_pick.txt", table.concat(t, "\n"))
			end)
		end

		local function row(k, pk)
			local c = card(P3, k)
			info[k] = lbl(c, {
				AnchorPoint = V2(1, 0.5),
				Position = U(1, pk and -62 or -10, 0.5, 0),
				Size = O(120, 24),
				TextXAlignment = XR,
				Font = FC,
				TextColor3 = AC
			})
			if pk then
				local b = tbtn(c, {
					Size = O(46, 22),
					BackgroundColor3 = SB,
					Text = "Atur",
					TextSize = 11,
					TextColor3 = AC
				})
				b.Activated:Connect(function()
					picking = pk
					AF.log("tap angka " .. k .. " di layar...")
				end)
			end
		end
		head(P3, "Akun & Game")
		row("Gold", "g")
		row("Permata", "m")
		row("Luck", "l")
		row("Cooler")
		head(P3, "Sesi")
		row("Status")
		row("Uptime")
		row("Tangkapan")
		row("Hit zona")
		row("Tap otomatis")
		row("FPS")
		row("Ping")

		-- manual pick: press "Atur", then tap the number on screen
		cn(UIS.InputBegan, function(i)
			if not picking or not isIn(i) then return end
			for _, dy in ipairs({0, 36, -36}) do
				local best
				for _, d in ipairs(pg:GetGuiObjectsAtPosition(i.Position.X, i.Position.Y + dy)) do
					if d:IsA("TextLabel") and d.Text ~= "" and not d:IsDescendantOf(gui) and (not best or d.AbsoluteSize.X < best.AbsoluteSize.X) then
						best = d
					end
				end
				if best then
					picks[picking] = best
					saved[picking] = path(best)
					savePicks()
					picking = nil
					AF.log("dipilih & disimpan: " .. best.Text)
					return
				end
			end
			AF.log("tidak ada teks di titik itu, tekan Atur lagi")
			picking = nil
		end)

		local function vis(o)
			local c = o
			while c and c ~= pg do
				if c:IsA("GuiObject") and not c.Visible then return false end
				c = c.Parent
			end
			return true
		end

		-- hud scan: gold and gems are told apart by the capsule colour
		local function hue(d)
			for _ = 1, 5 do
				d = d.Parent
				if not d or d == pg then return end
				local c
				if d:IsA("GuiObject") and d.BackgroundTransparency < 0.9 then
					c = d.BackgroundColor3
				end
				if d:IsA("ImageLabel") and d.ImageTransparency < 0.9 then c = d.ImageColor3 end
				local g = d:FindFirstChildWhichIsA("UIGradient")
				if g then c = g.Color.Keypoints[1].Value end
				if c then
					local hh, s, v = c:ToHSV()
					if s > 0.45 and v > 0.6 then return hh end
				end
			end
		end
		local hud = {}

		local function scanHud()
			local L, r, full = {}, {}, nil
			for _, d in ipairs(pg:GetDescendants()) do
				if d:IsA("TextLabel") and d.Text ~= "" and not d:IsDescendantOf(gui) and vis(d) then
					local t = d.Text
					if d.AbsolutePosition.Y < 130 and t:match("^[%d,%.]+[KMBTkmbt]?$") then
						L[#L + 1] = d
					elseif not r.l and t:lower():find("luck") then
						r.l = d
					elseif not r.c and t:match("^%d+/%d+$") then
						r.c = d
					elseif t:lower():find("cooler full") then
						full = true
					end
				end
			end
			table.sort(L, function(a, b) return a.AbsolutePosition.X < b.AbsolutePosition.X end)
			for _, d in ipairs(L) do
				local x = hue(d)
				if x and x > 0.08 and x < 0.19 then
					r.g = r.g or d
				elseif x and x > 0.7 and x < 0.96 then
					r.m = r.m or d
				end
			end
			r.f = full
			return r
		end

		local function fm(t)
			local n = tonumber((tostring(t):gsub(",", "")))
			if n and n >= 1000 and n == math.floor(n) then
				return (tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
			end
			return tostring(t)
		end
		local fps, acc, fr, lm = 60, 0, 0, -9

		local function vt(k, d)
			local p = picks[k] or d
			return (p and p.Parent) and p.Text or "?"
		end

		local function refreshInfo()
			local s = AF.get()
			if os.clock() - lm > 2 then
				lm = os.clock()
				hud = scanHud()
				for k, p in pairs(saved) do
					if not (picks[k] and picks[k].Parent) then picks[k] = resolve(p) end
				end
			end
			info.Gold.Text = fm(vt("g", hud.g))
			info.Permata.Text = fm(vt("m", hud.m))
			info.Luck.Text = vt("l", hud.l)
			info.Cooler.Text = hud.f and "PENUH" or vt("c", hud.c)
			info.Cooler.TextColor3 = hud.f and RGB(255, 110, 110) or AC
			info.Status.Text = s.on and (s.gauge and "Menangkap" or "Menunggu") or "OFF"
			local u = math.floor(os.clock() - s.t0)
			info.Uptime.Text = string.format("%d:%02d:%02d", math.floor(u / 3600), math.floor(u % 3600 / 60), u % 60)
			info.Tangkapan.Text = tostring(s.rounds)
			info["Hit zona"].Text = tostring(s.hits)
			info["Tap otomatis"].Text = tostring(s.taps)
			info.FPS.Text = tostring(fps)
			local ok, p = pcall(function() return math.floor(lp:GetNetworkPing() * 1000) end)
			info.Ping.Text = ok and (p .. " ms") or "?"
		end

		local function refresh()
			local on = AF.get().on
			btn.ImageColor3 = body.Visible and WH or M.COLOR
			btn.ImageTransparency = on and 0 or 0.6
			lab.Text = on and "ON" or "OFF"
			lab.TextColor3 = on and RGB(120, 255, 160) or RGB(255, 120, 120)
		end
		cn(RS.Heartbeat, function(dt)
			acc = acc + dt
			fr = fr + 1
			if acc >= 0.5 then
				fps = math.floor(fr / acc + 0.5)
				acc, fr = 0, 0
				pcall(refresh)
				if body.Visible then
					for _, f in ipairs(sync) do f() end
					pcall(refreshInfo)
				end
			end
		end)

		local function toggle()
			local o = not body.Visible
			body.Visible = o
			lab.Visible = not o
			root.Size = o and O(W * K, H * K) or O(SZ(), SZ())
			refresh()
			if o then
				for _, f in ipairs(sync) do f() end
				pcall(refreshInfo)
			end
		end
		local mn = mk("TextButton", {
			Size = O(30, 24),
			Position = U(1, -34, 0, (h - 24) / 2),
			BackgroundTransparency = 1,
			Text = "-",
			Font = FB,
			TextSize = 22,
			TextColor3 = DIM
		}, tb)
		mn.Activated:Connect(toggle)
		applyScale = function()
			K = C.MENU
			sc.Scale = K
			btn.Size = O(SZ(), SZ())
			lab.Size = O(SZ() + 16, 12)
			lab.Position = U(0, -8, 0, SZ() + 2)
			root.Size = body.Visible and O(W * K, H * K) or O(SZ(), SZ())
		end
		show("Profil")
		dragify(tb, root)
		dragify(btn, root, toggle)
		refresh()
		AF.log("menu siap")
	end)
	if not okM then AF.log("MENU ERROR:", errM) end
end
]==]

pcall(function()
	writefile("autofish_all.lua", SRC)
end)

local fn, err = loadstring(SRC)
if fn then
	fn()
else
	warn("[Autofish] " .. tostring(err))
end
