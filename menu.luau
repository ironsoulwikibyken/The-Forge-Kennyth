--!nocheck
-- Menu simpel: toggle Auto Farm Mob (Above/Front) + Mob ESP + Auto Retry + Auto Reveal raid.
-- Versi AutoExec: taruh di folder AutoExec Real, otomatis jalan tiap inject/join.
-- Tekan RightShift (bisa diganti di panel) untuk buka/tutup panel.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local lp = Players.LocalPlayer or Players:WaitForChild("LocalPlayer")

-- keybind buka/tutup panel: bisa diganti dari panel, disimpan ke file biar tetap
-- kepakai di sesi/join berikutnya
local CONFIG_PATH = "MobMenu.cfg"
local toggleKey = Enum.KeyCode.RightShift
local rebinding = false
local savedKPos = nil

local function loadConfig()
	pcall(function()
		if isfile and readfile and isfile(CONFIG_PATH) then
			local txt = readfile(CONFIG_PATH) or ""
			local name = string.match(txt, "toggleKey=([%w_]+)")
			local k = name and Enum.KeyCode[name]
			if k then toggleKey = k end
			local px, py = string.match(txt, "kPos=(%-?%d+),(%-?%d+)")
			if px and py then savedKPos = Vector2.new(tonumber(px), tonumber(py)) end
		end
	end)
end

local function saveConfig()
	pcall(function()
		if writefile then
			local lines = { "toggleKey=" .. toggleKey.Name }
			if savedKPos then
				lines[#lines + 1] = "kPos=" .. math.floor(savedKPos.X) .. "," .. math.floor(savedKPos.Y)
			end
			writefile(CONFIG_PATH, table.concat(lines, "\n") .. "\n")
		end
	end)
end

loadConfig()

-- anti-dobel: kalau script ini ke-inject dua kali, matikan dulu instance lama
local prev = _G.MobMenu
if prev then
	if prev.unload then pcall(prev.unload) end
	if prev.stopFarm then pcall(prev.stopFarm) end
	if prev.stopESP then pcall(prev.stopESP) end
	_G.MobMenu = nil
end

----------------------------------------------------------------------
-- ESP (mob di workspace.Living)
----------------------------------------------------------------------
local ESP_CFG = {
	maxDistance = 900,
	boxThickness = 1.5,
	textSize = 14,
	infoSize = 12,
	healthBarWidth = 3,
	healthBarGap = 6,
}

local ESP_COLORS = {
	default = Color3.fromRGB(255, 70, 70),
	Delver  = Color3.fromRGB(80, 170, 255),
	Elite   = Color3.fromRGB(255, 165, 40),
	Brute   = Color3.fromRGB(195, 95, 255),
}

local function mobColor(name)
	for key, color in pairs(ESP_COLORS) do
		if key ~= "default" and string.find(name, key, 1, true) then
			return color
		end
	end
	return ESP_COLORS.default
end

local espOn = false
local espCache = {}
local espAll = {}
local espScanAcc = 0

local function espTrack(obj)
	table.insert(espAll, obj)
	return obj
end

local function espNewLine(color)
	local l = espTrack(Drawing.new("Line"))
	l.Color = color
	l.Thickness = ESP_CFG.boxThickness
	l.Transparency = 1
	l.Visible = false
	return l
end

local function espNewText(size, color)
	local t = espTrack(Drawing.new("Text"))
	t.Size = size
	t.Color = color
	t.Center = true
	t.Outline = true
	t.Transparency = 1
	t.Visible = false
	return t
end

local function espNewSquare(color, filled)
	local s = espTrack(Drawing.new("Square"))
	s.Color = color
	s.Filled = filled ~= false
	s.Thickness = 1
	s.Transparency = 1
	s.Visible = false
	return s
end

local function espCreateVisual(name)
	local color = mobColor(name)
	local set = {
		box = {},
		color = color,
		name = espNewText(ESP_CFG.textSize, color),
		info = espNewText(ESP_CFG.infoSize, Color3.fromRGB(235, 235, 235)),
		hpBg = espNewSquare(Color3.fromRGB(0, 0, 0), true),
		hpFg = espNewSquare(Color3.fromRGB(60, 220, 120), true),
	}
	for i = 1, 4 do
		set.box[i] = espNewLine(color)
	end
	set.objs = {
		set.box[1], set.box[2], set.box[3], set.box[4],
		set.name, set.info, set.hpBg, set.hpFg,
	}
	return set
end

local function espDestroySet(set)
	for _, obj in ipairs(set.objs) do
		if obj then obj:Remove() end
	end
end

local function espComputeCorners(model)
	local pp = model.PrimaryPart or model:FindFirstChildWhichIsA("BasePart", true)
	if not pp then return nil, nil end

	local inv = pp.CFrame:Inverse()
	local minV = Vector3.new(math.huge, math.huge, math.huge)
	local maxV = Vector3.new(-math.huge, -math.huge, -math.huge)

	for _, part in ipairs(model:GetDescendants()) do
		if part:IsA("BasePart") then
			local size, cf = part.Size, part.CFrame
			for xi = -1, 1, 2 do
				for yi = -1, 1, 2 do
					for zi = -1, 1, 2 do
						local localPos = inv * (cf * Vector3.new(size.X * xi / 2, size.Y * yi / 2, size.Z * zi / 2))
						minV = Vector3.new(math.min(minV.X, localPos.X), math.min(minV.Y, localPos.Y), math.min(minV.Z, localPos.Z))
						maxV = Vector3.new(math.max(maxV.X, localPos.X), math.max(maxV.Y, localPos.Y), math.max(maxV.Z, localPos.Z))
					end
				end
			end
		end
	end

	if minV.X == math.huge then return nil, nil end

	local corners = {}
	for _, x in ipairs({ minV.X, maxV.X }) do
		for _, y in ipairs({ minV.Y, maxV.Y }) do
			for _, z in ipairs({ minV.Z, maxV.Z }) do
				table.insert(corners, Vector3.new(x, y, z))
			end
		end
	end

	return pp, corners
end

local function espHide(set)
	for _, l in ipairs(set.box) do l.Visible = false end
	set.name.Visible = false
	set.info.Visible = false
	set.hpBg.Visible = false
	set.hpFg.Visible = false
end

local function espScan()
	local playerChars = {}
	for _, plr in ipairs(Players:GetPlayers()) do
		if plr.Character then playerChars[plr.Character] = true end
	end

	local seen = {}
	local folder = workspace:FindFirstChild("Living")
	if folder then
		for _, model in ipairs(folder:GetChildren()) do
			local hum = model:FindFirstChildOfClass("Humanoid")
			if hum and not playerChars[model] then
				seen[model] = true
				local entry = espCache[model]
				if not entry then
					local pp, corners = espComputeCorners(model)
					if pp and corners then
						espCache[model] = {
							hum = hum,
							refPart = pp,
							corners = corners,
							set = espCreateVisual(model.Name),
						}
					end
				elseif entry.hum.Parent ~= model then
					entry.hum = hum
				end
			end
		end
	end

	for model, entry in pairs(espCache) do
		if not seen[model] then
			espDestroySet(entry.set)
			espCache[model] = nil
		end
	end
end

local function espDraw()
	local char = lp.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local cam = workspace.CurrentCamera
	if not root or not cam then return end
	local myPos = root.Position
	local viewport = cam.ViewportSize

	for model, entry in pairs(espCache) do
		local hum, set, pp = entry.hum, entry.set, entry.refPart
		local valid = model.Parent and pp and pp.Parent and hum and hum.Parent
			and hum.Health > 0 and model:IsDescendantOf(workspace)

		local dist = valid and (pp.Position - myPos).Magnitude or math.huge
		if not valid or dist > ESP_CFG.maxDistance then
			espHide(set)
		else
			local cf = pp.CFrame
			local minX, minY = math.huge, math.huge
			local maxX, maxY = -math.huge, -math.huge
			local any = false

			for _, c in ipairs(entry.corners) do
				local sp, onScreen = cam:WorldToViewportPoint(cf * c)
				if onScreen and sp.Z > 0 then
					minX = math.min(minX, sp.X)
					maxX = math.max(maxX, sp.X)
					minY = math.min(minY, sp.Y)
					maxY = math.max(maxY, sp.Y)
					any = true
				end
			end

			local w, h = maxX - minX, maxY - minY
			if not any or w < 2 or h < 2 then
				espHide(set)
			else
				local x1, y1, x2, y2 = minX, minY, maxX, maxY
				local tl, tr, bl, br = set.box[1], set.box[2], set.box[3], set.box[4]
				tl.Visible, tr.Visible, bl.Visible, br.Visible = true, true, true, true
				tl.From = Vector2.new(x1, y1); tl.To = Vector2.new(x2, y1)
				tr.From = Vector2.new(x2, y1); tr.To = Vector2.new(x2, y2)
				bl.From = Vector2.new(x2, y2); bl.To = Vector2.new(x1, y2)
				br.From = Vector2.new(x1, y2); br.To = Vector2.new(x1, y1)

				set.name.Visible = true
				set.name.Position = Vector2.new((x1 + x2) / 2, y1 - ESP_CFG.textSize - 4)
				set.name.Text = model.Name

				local ratio = math.clamp(hum.Health / math.max(hum.MaxHealth, 1), 0, 1)
				local bw = ESP_CFG.healthBarWidth
				local hx = x1 - ESP_CFG.healthBarGap - bw
				set.hpBg.Visible = true
				set.hpBg.Position = Vector2.new(hx, y1)
				set.hpBg.Size = Vector2.new(bw, h)
				local fh = math.max(h * ratio, 1)
				set.hpFg.Visible = true
				set.hpFg.Position = Vector2.new(hx, y1 + (h - fh))
				set.hpFg.Size = Vector2.new(bw, fh)

				set.info.Visible = true
				set.info.Text = string.format("%d/%d  %dm", math.floor(hum.Health), math.floor(hum.MaxHealth), math.floor(dist))
				set.info.Position = Vector2.new((x1 + x2) / 2, y2 + 3)
			end
		end
	end
end

local function startESP()
	if espOn then return end
	espOn = true
	espCache = {}
	espAll = {}
	espScanAcc = 0
	espScan()
	print("[MENU] ESP ON")
end

local function stopESP()
	if not espOn then return end
	espOn = false
	for _, entry in pairs(espCache) do
		espDestroySet(entry.set)
	end
	espCache = {}
	for _, obj in ipairs(espAll) do
		if obj then obj:Remove() end
	end
	espAll = {}
	print("[MENU] ESP OFF")
end

----------------------------------------------------------------------
-- Auto farm mob (terbang ke atas mob, telungkup, serang)
----------------------------------------------------------------------
local FARM_CFG = {
	flySpeed = 45,
	mode = "above",           -- "above" = telungkup di atas mob, "front" = berdiri di depan mob
	aboveHeight = 2.5,
	aboveRadius = 3,
	attackInterval = 0.1,      -- sama seperti hold LMB di game (recursive task.wait(0.1))
	maxTargetDistance = 2000,
	lockRotation = true,
	freezeAnimations = true,
	debug = true,
}

-- remote serang Weapon, dicari saat dipakai (autoexec bisa jalan sebelum ReplicatedStorage
-- selesai replicate, jadi jangan di-index di awal script)
local function getToolRemote()
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local packages = shared and shared:FindFirstChild("Packages")
	local knit = packages and packages:FindFirstChild("Knit")
	local services = knit and knit:FindFirstChild("Services")
	local toolService = services and services:FindFirstChild("ToolService")
	local rf = toolService and toolService:FindFirstChild("RF")
	return rf and rf:FindFirstChild("ToolActivated")
end

local farmOn = false
local attachment, mover, align
local farmState = "travel"
local farmTarget = nil
local lastAttack = 0
local savedCollide = {}
local topCache = {}
local lastFlat = Vector3.new(1, 0, 0)
local animatorConn, animatorRef = nil, nil
local attackTask = nil
local attackCount = 0
local noclipAcc, animAcc = 0, 0
local stuckPos, stuckTime, unstuckUntil = nil, 0, 0

local function farmLog(...)
	if FARM_CFG.debug then print("[FARM]", ...) end
end

local function getChar()
	local c = lp.Character
	if not c then return nil end
	local hrp = c:FindFirstChild("HumanoidRootPart")
	local hum = c:FindFirstChildOfClass("Humanoid")
	if hrp and hum then return c, hrp, hum end
	return nil
end

local function noclipOnce()
	local c = lp.Character
	if not c then return end
	for _, d in ipairs(c:GetDescendants()) do
		if d:IsA("BasePart") and d.CanCollide then
			if savedCollide[d] == nil then savedCollide[d] = true end
			d.CanCollide = false
		end
	end
end

local function setCollide(char, off)
	if off then
		for _, d in ipairs(char:GetDescendants()) do
			if d:IsA("BasePart") then
				savedCollide[d] = d.CanCollide
				d.CanCollide = false
			end
		end
	else
		for part, cc in pairs(savedCollide) do
			if part.Parent then part.CanCollide = cc end
		end
		savedCollide = {}
	end
end

local function ensureMover(hrp)
	if not attachment or attachment.Parent ~= hrp then
		if attachment then attachment:Destroy() end
		attachment = Instance.new("Attachment")
		attachment.Name = "MobFarmAttach"
		attachment.Parent = hrp
	end
	if not mover or mover.Parent ~= hrp then
		if mover then mover:Destroy() end
		mover = Instance.new("LinearVelocity")
		mover.Name = "MobFarmMover"
		mover.Attachment0 = attachment
		mover.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
		mover.RelativeTo = Enum.ActuatorRelativeTo.World
		mover.MaxForce = 1e7
		mover.VectorVelocity = Vector3.zero
		mover.Parent = hrp
	end
	if not align or align.Parent ~= hrp then
		if align then align:Destroy() end
		align = Instance.new("AlignOrientation")
		align.Name = "MobFarmAlign"
		align.Mode = Enum.OrientationAlignmentMode.OneAttachment
		align.Attachment0 = attachment
		align.RigidityEnabled = true
		align.CFrame = CFrame.new()
		align.Parent = hrp
	end
end

local function setVelocity(v)
	if mover then mover.VectorVelocity = v end
end

local function getMobs()
	local list, chars = {}, {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then chars[p.Character] = true end
	end
	local living = workspace:FindFirstChild("Living")
	if living then
		for _, m in ipairs(living:GetChildren()) do
			local hum = m:FindFirstChildOfClass("Humanoid")
			local pp = m.PrimaryPart
			if hum and hum.Health > 0 and pp and not chars[m] then
				table.insert(list, { model = m, hum = hum, part = pp })
			end
		end
	end
	return list
end

local function nearestMob(myPos)
	local best, bestDist
	for _, m in ipairs(getMobs()) do
		local d = (m.part.Position - myPos).Magnitude
		if d <= FARM_CFG.maxTargetDistance and (not bestDist or d < bestDist) then
			best, bestDist = m, d
		end
	end
	return best, bestDist
end

local function mobTopY(mob)
	local now = os.clock()
	local cached = topCache[mob.model]
	if cached and now - cached.t < 0.5 then
		return cached.y
	end
	local ok, cf, size = pcall(function()
		local a, b = mob.model:GetBoundingBox()
		return a, b
	end)
	local y
	if ok and cf and size then
		y = cf.Position.Y + size.Y * 0.5
	else
		y = mob.part.Position.Y + 3
	end
	topCache[mob.model] = { y = y, t = now }
	return y
end

local function aimPoint(mob)
	local mp = mob.part.Position
	return Vector3.new(mp.X, mobTopY(mob) + FARM_CFG.aboveHeight, mp.Z)
end

local function facePoint(hrp, point, lookDown)
	if not align then return end
	local dir = point - hrp.Position
	local flat = Vector3.new(dir.X, 0, dir.Z)
	if flat.Magnitude >= 0.5 then
		lastFlat = flat.Unit
	end
	local base = CFrame.lookAt(Vector3.zero, lastFlat)
	if lookDown then
		align.CFrame = base * CFrame.Angles(-math.rad(90), 0, 0)
	else
		align.CFrame = base
	end
end

local function freezeAnims(hum)
	if not FARM_CFG.freezeAnimations then return end
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then return end
	for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
		track:Stop(0)
	end
end

local function hookAnimator(hum)
	if not FARM_CFG.freezeAnimations then return end
	local animator = hum:FindFirstChildOfClass("Animator")
	if not animator then return end
	if animatorRef == animator and animatorConn then return end
	if animatorConn then animatorConn:Disconnect() end
	animatorRef = animator
	animatorConn = animator.AnimationPlayed:Connect(function(track)
		if farmState ~= "attack" then
			track:Stop(0)
		end
	end)
end

local attemptEquipWeapon

local function attackMob()
	lastAttack = os.clock()

	local c = lp.Character
	local tool = c and c:FindFirstChildWhichIsA("Tool")
	if not tool or tool.Name ~= "Weapon" then
		attemptEquipWeapon()
		return
	end

	local remote = getToolRemote()
	if not remote then return end

	pcall(function()
		remote:InvokeServer("Weapon", false)
		attackCount += 1
	end)
end

function attemptEquipWeapon()
	local c, _, hum = getChar()
	if not c or not hum then return end
	if c:FindFirstChild("Weapon") then return end
	local bp = lp:FindFirstChild("Backpack")
	local wpn = bp and bp:FindFirstChild("Weapon")
	if wpn then
		pcall(function() hum:EquipTool(wpn) end)
	end
end

-- loop serangan terpisah supaya cadence-nya stabil ~0.1s (sama seperti hold LMB)
local function startAttackLoop()
	if attackTask then return end
	attackTask = task.spawn(function()
		while farmOn do
			if farmState == "attack" then
				attackMob()
			end
			task.wait(FARM_CFG.attackInterval)
		end
		attackTask = nil
	end)
end

local function startFarm()
	if farmOn then return end
	farmOn = true
	farmState = "travel"
	farmTarget = nil
	noclipAcc, animAcc = 0, 0
	stuckPos, stuckTime, unstuckUntil = nil, 0, 0

	local c, hrp, hum = getChar()
	if c then
		hum.PlatformStand = true
		hum.AutoRotate = false
		setCollide(c, true)
		ensureMover(hrp)
		hookAnimator(hum)
	end
	print("[MENU] FARM ON")
end

local function stopFarm()
	if not farmOn then return end
	farmOn = false
	farmState = "travel"
	farmTarget = nil
	setVelocity(Vector3.zero)

	local c, _, hum = getChar()
	if c then setCollide(c, false) end
	if hum then hum.PlatformStand = false; hum.AutoRotate = true end
	if align then align:Destroy(); align = nil end
	if animatorConn then animatorConn:Disconnect(); animatorConn = nil end
	animatorRef = nil
	if mover then mover:Destroy(); mover = nil end
	if attachment then attachment:Destroy(); attachment = nil end
	topCache = {}
	print("[MENU] FARM OFF")
end

local function farmStep(dt)
	local c, hrp, hum = getChar()
	if not c then return end
	if not mover or mover.Parent ~= hrp then
		ensureMover(hrp)
		hum.PlatformStand = true
		hum.AutoRotate = false
		setCollide(c, true)
		hookAnimator(hum)
	end

	noclipAcc += dt
	if noclipAcc >= 0.25 then
		noclipAcc = 0
		noclipOnce()
	end

	if hum.Health <= 0 then
		setVelocity(Vector3.zero)
		return
	end

	if os.clock() < unstuckUntil then
		setVelocity(Vector3.new(0, FARM_CFG.flySpeed, 0))
		return
	end

	if farmTarget then
		local mh = farmTarget.hum
		if not farmTarget.model.Parent or not mh or not mh.Parent or mh.Health <= 0 then
			farmLog("mob mati:", farmTarget.model.Name)
			farmTarget = nil
			farmState = "travel"
		end
	end
	if not farmTarget then
		farmTarget = nearestMob(hrp.Position)
		if not farmTarget then
			setVelocity(Vector3.zero)
			if FARM_CFG.lockRotation then facePoint(hrp, hrp.Position + hrp.CFrame.LookVector * 10, false) end
			return
		end
		farmState = "travel"
		farmLog("target:", farmTarget.model.Name)
	end

	local mobPos = farmTarget.part.Position
	local mode = FARM_CFG.mode
	local aim, reach, prone

	if mode == "front" then
		-- titik di depan mob, setinggi mob, sejauh setting "jarak ke mob"
		local flat = Vector3.new(hrp.Position.X - mobPos.X, 0, hrp.Position.Z - mobPos.Z)
		if flat.Magnitude < 0.5 then flat = Vector3.new(1, 0, 0) end
		local side = mobPos + flat.Unit * FARM_CFG.aboveHeight
		aim = Vector3.new(side.X, mobPos.Y, side.Z)
		reach = 2.5
		prone = false
	else
		-- di ATAS kepala mob (telungkup)
		aim = aimPoint(farmTarget)
		reach = FARM_CFG.aboveRadius
		prone = true
	end

	local aimDist = (aim - hrp.Position).Magnitude

	if aimDist <= reach then
		if farmState ~= "attack" then
			farmLog("serang:", mode, farmTarget.model.Name, math.floor(aimDist))
		end
		farmState = "attack"
		if aimDist > 0.8 then
			setVelocity((aim - hrp.Position).Unit * math.min(FARM_CFG.flySpeed, aimDist * 4))
		else
			setVelocity(Vector3.zero)
		end
		if FARM_CFG.lockRotation then
			facePoint(hrp, mobPos, prone)
		end
		if not attackTask then
			startAttackLoop()
		end
		return
	end

	farmState = "travel"

	if FARM_CFG.freezeAnimations then
		animAcc += dt
		if animAcc >= 0.2 then
			animAcc = 0
			freezeAnims(hum)
		end
	end
	if FARM_CFG.lockRotation then
		-- di mode Above badan selalu telungkup (menghadap bawah), termasuk saat terbang menuju mob
		facePoint(hrp, mobPos, prone)
	end

	if stuckPos and (hrp.Position - stuckPos).Magnitude < 1.0 then
		stuckTime += dt
	else
		stuckPos = hrp.Position
		stuckTime = 0
	end
	if stuckTime > 1.2 then
		farmLog("nyangkut, naik dulu")
		unstuckUntil = os.clock() + 0.5
		stuckTime = 0
		stuckPos = nil
		return
	end

	local move = aim - hrp.Position
	if move.Magnitude < 0.5 then
		setVelocity(Vector3.zero)
	else
		local step = math.min(FARM_CFG.flySpeed, move.Magnitude * 4)
		setVelocity(move.Unit * step)
	end
end

----------------------------------------------------------------------
-- Auto Reveal + Auto Retry (layar akhir raid)
----------------------------------------------------------------------
local RETRY_CFG = {
	revealDelay = 1.0,   -- detik setelah layar end muncul sebelum auto reveal
	afterReveal = 4.0,   -- detik SETELAH reveal sebelum auto retry (bisa diatur di panel)
	cooldown = 5,        -- jeda pengaman antar retry
}

local retryOn = false
local revealOn = true
local screenOpen = false
local screenSeenAt = nil
local revealedAt = nil
local retryAttempts = 0
local retryLastAt = nil
local RETRY_MAX_ATTEMPTS = 3
local retryCount = 0
local revealCount = 0
local retryLast = "-"
local revealLast = "-"

local function getRewardFrame()
	local pg = lp:FindFirstChild("PlayerGui")
	local rr = pg and pg:FindFirstChild("RaidRewards")
	if not rr or not rr:IsA("ScreenGui") or not rr.Enabled then return nil end
	local main = rr:FindFirstChild("Mainframe")
	if not main or not main.Visible then return nil end
	return main:FindFirstChild("Frame")
end

local function getRetryButton()
	local frame = getRewardFrame()
	local btn = frame and frame:FindFirstChild("Retry")
	if not btn or not btn.Visible or not btn.Interactable then return nil end
	return btn
end

local function getRevealButton()
	local frame = getRewardFrame()
	local btn = frame and frame:FindFirstChild("RevealAll")
	if not btn or not btn.Visible then return nil end
	return btn
end

local function fireAutoReveal(btn)
	local ok, err = pcall(function()
		local InputAction = require(ReplicatedStorage.Shared.InputAction)
		local UIKeybinds = require(ReplicatedStorage.Shared.Data.UIKeybinds)
		-- InputAction:Button di-cache per GuiButton, jadi ini action object yang sama
		-- dengan milik RaidController. Signal-nya murni Lua (bukan RBXScriptSignal),
		-- jadi :Fire() benar-benar memanggil revealEverything.
		local action = InputAction:Button(btn, UIKeybinds.Close)
		action.Activated:Fire(btn)
	end)

	if ok then
		revealCount += 1
		revealLast = os.date("%H:%M:%S")
		print("[REVEAL] reveal terkirim (total " .. revealCount .. ")")
	else
		revealLast = "gagal"
		warn("[REVEAL] gagal:", err)
	end
end

local function fireAutoRetry()
	local ok, err = pcall(function()
		local Knit = require(ReplicatedStorage.Shared.Packages.Knit)
		local raid = Knit.GetService("RaidService")

		local voteMode = false
		pcall(function()
			local RaidVote = require(ReplicatedStorage.Shared.Data.RaidVote)
			voteMode = RaidVote.IsOn and RaidVote.IsOn() or false
		end)

		if voteMode then
			raid:Vote("Retry")
		else
			raid:Retry()
		end
	end)

	if ok then
		retryCount += 1
		retryLast = os.date("%H:%M:%S")
		print("[RETRY] retry terkirim (total " .. retryCount .. ")")
	else
		retryLast = "gagal"
		warn("[RETRY] gagal:", err)
	end
end

local function resetScreen()
	screenOpen = false
	screenSeenAt = nil
	revealedAt = nil
	retryAttempts = 0
	retryLastAt = nil
end

local function retryStep()
	local now = os.clock()
	local frame = getRewardFrame()

	-- reset hanya kalau layar end benar-benar tertutup, bukan saat tombolnya transisi
	if not frame then
		if screenOpen then resetScreen() end
		return
	end

	local btn = getRetryButton()
	local revealBtn = getRevealButton()

	if not screenOpen then
		screenOpen = true
		screenSeenAt = now
		revealedAt = nil
		retryAttempts = 0
		retryLastAt = nil
		print("[RETRY] layar end terdeteksi - reveal " .. RETRY_CFG.revealDelay .. "s, retry " .. RETRY_CFG.afterReveal .. "s setelah reveal")
	end

	-- 1) auto reveal dulu
	if revealOn and revealBtn and not revealedAt and now - screenSeenAt >= RETRY_CFG.revealDelay then
		fireAutoReveal(revealBtn)
		revealedAt = now
	end

	-- 2) retry dihitung dari reveal (kalau reveal jalan), bukan dari layar muncul
	if retryOn and btn and retryAttempts < RETRY_MAX_ATTEMPTS then
		local base = if retryLastAt
			then retryLastAt + RETRY_CFG.cooldown
			else (revealedAt or screenSeenAt) + RETRY_CFG.afterReveal
		if now >= base then
			fireAutoRetry()
			retryAttempts += 1
			retryLastAt = now
		end
	end
end

local function startAutoRetry()
	if retryOn then return end
	retryOn = true
	resetScreen()
	print("[MENU] AUTO RETRY ON")
end

local function stopAutoRetry()
	if not retryOn then return end
	retryOn = false
	resetScreen()
	print("[MENU] AUTO RETRY OFF")
end

local function startAutoReveal()
	if revealOn then return end
	revealOn = true
	resetScreen()
	print("[MENU] AUTO REVEAL ON")
end

local function stopAutoReveal()
	if not revealOn then return end
	revealOn = false
	resetScreen()
	print("[MENU] AUTO REVEAL OFF")
end

local function setRetryAfter(v)
	RETRY_CFG.afterReveal = math.clamp(tonumber(v) or RETRY_CFG.afterReveal, 0, 60)
end

----------------------------------------------------------------------
-- GUI
----------------------------------------------------------------------
local function round(obj, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = obj
	return c
end

local playerGui = lp:WaitForChild("PlayerGui")

local oldGui = playerGui:FindFirstChild("MobMenu")
if oldGui then oldGui:Destroy() end

local sg = Instance.new("ScreenGui")
sg.Name = "MobMenu"
sg.ResetOnSpawn = false
sg.IgnoreGuiInset = true
sg.DisplayOrder = 999999
sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
sg.Parent = playerGui

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Size = UDim2.fromOffset(252, 434)
panel.Position = UDim2.fromOffset(24, 150)
panel.BackgroundColor3 = Color3.fromRGB(17, 17, 21)
panel.BackgroundTransparency = 0.05
panel.BorderSizePixel = 0
panel.Parent = sg
round(panel, 12)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(58, 58, 70)
stroke.Thickness = 1
stroke.Parent = panel

-- logo K: tombol buka panel lagi saat panel di-minimize (kepake juga di mobile)
local kBtn = Instance.new("TextButton")
kBtn.Name = "KLogo"
kBtn.Size = UDim2.fromOffset(46, 46)
kBtn.Position = UDim2.fromOffset(24, 150)
kBtn.BackgroundColor3 = Color3.fromRGB(17, 17, 21)
kBtn.AutoButtonColor = false
kBtn.Font = Enum.Font.GothamBlack
kBtn.TextSize = 20
kBtn.TextColor3 = Color3.fromRGB(80, 220, 140)
kBtn.Text = "K"
kBtn.Visible = false
kBtn.Parent = sg
round(kBtn, 23)

local kStroke = Instance.new("UIStroke")
kStroke.Color = Color3.fromRGB(48, 190, 110)
kStroke.Thickness = 1.5
kStroke.Parent = kBtn

-- posisi K bisa digeser kemana-mana (PC & mobile) dan disimpan
if savedKPos then
	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1920, 1080)
	kBtn.Position = UDim2.fromOffset(
		math.clamp(savedKPos.X, 0, viewport.X - 46),
		math.clamp(savedKPos.Y, 0, viewport.Y - 46)
	)
end

local draggingK, kDragInput, kDragStart, kStartPos, kMoved = false, nil, nil, nil, false

kBtn.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingK = true
		kDragInput = input
		kDragStart = input.Position
		kStartPos = kBtn.Position
		kMoved = false
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if not draggingK then return end
	-- mouse: event yang datang beda InputObject dari klik, jadi jangan dibandingkan identity-nya.
	-- touch: InputObject-nya sama terus, jadi bandingkan biar jari lain tidak ikut menggeser.
	if input.UserInputType == Enum.UserInputType.Touch and input ~= kDragInput then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		local delta = input.Position - kDragStart
		if delta.Magnitude > 4 then kMoved = true end
		local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1920, 1080)
		local nx = math.clamp(kStartPos.X.Offset + delta.X, 0, viewport.X - kBtn.AbsoluteSize.X)
		local ny = math.clamp(kStartPos.Y.Offset + delta.Y, 0, viewport.Y - kBtn.AbsoluteSize.Y)
		kBtn.Position = UDim2.fromOffset(nx, ny)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if not draggingK then return end
	if input.UserInputType == Enum.UserInputType.MouseButton1
		or (input.UserInputType == Enum.UserInputType.Touch and input == kDragInput) then
		draggingK = false
		kDragInput = nil
		savedKPos = Vector2.new(kBtn.Position.X.Offset, kBtn.Position.Y.Offset)
		saveConfig()
	end
end)

local function setPanelOpen(open)
	panel.Visible = open
	kBtn.Visible = not open
	if not open then rebinding = false end
end

kBtn.MouseButton1Click:Connect(function()
	if kMoved then
		kMoved = false
		return
	end
	setPanelOpen(true)
end)

local title = Instance.new("Frame")
title.Size = UDim2.new(1, 0, 0, 32)
title.BackgroundTransparency = 1
title.Parent = panel

local dot = Instance.new("Frame")
dot.Size = UDim2.fromOffset(7, 7)
dot.Position = UDim2.fromOffset(14, 13)
dot.BackgroundColor3 = Color3.fromRGB(60, 200, 120)
dot.BorderSizePixel = 0
dot.Parent = title
round(dot, 4)

local titleLabel = Instance.new("TextLabel")
titleLabel.Size = UDim2.new(1, -60, 1, 0)
titleLabel.Position = UDim2.fromOffset(28, 0)
titleLabel.BackgroundTransparency = 1
titleLabel.Font = Enum.Font.GothamBold
titleLabel.TextSize = 12
titleLabel.TextColor3 = Color3.fromRGB(235, 235, 240)
titleLabel.TextXAlignment = Enum.TextXAlignment.Left
titleLabel.Text = "Kennyth Studio"
titleLabel.Parent = title

local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(24, 24)
closeBtn.Position = UDim2.new(1, -32, 0, 4)
closeBtn.BackgroundTransparency = 1
closeBtn.Font = Enum.Font.GothamBold
closeBtn.TextSize = 16
closeBtn.TextColor3 = Color3.fromRGB(160, 160, 175)
closeBtn.Text = "–"
closeBtn.Parent = title

local function makeRow(y, label)
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -24, 0, 38)
	row.Position = UDim2.fromOffset(12, y)
	row.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
	row.BorderSizePixel = 0
	row.Parent = panel
	round(row, 9)

	local text = Instance.new("TextLabel")
	text.Size = UDim2.new(1, -78, 1, 0)
	text.Position = UDim2.fromOffset(12, 0)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.GothamMedium
	text.TextSize = 13
	text.TextColor3 = Color3.fromRGB(232, 232, 238)
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.Text = label
	text.Parent = row

	local tg = Instance.new("Frame")
	tg.Size = UDim2.fromOffset(44, 22)
	tg.Position = UDim2.new(1, -56, 0.5, -11)
	tg.BackgroundColor3 = Color3.fromRGB(58, 58, 68)
	tg.BorderSizePixel = 0
	tg.Parent = row
	round(tg, 11)

	local knob = Instance.new("Frame")
	knob.Size = UDim2.fromOffset(18, 18)
	knob.Position = UDim2.fromOffset(2, 2)
	knob.BackgroundColor3 = Color3.fromRGB(240, 240, 245)
	knob.BorderSizePixel = 0
	knob.Parent = tg
	round(knob, 9)

	local hit = Instance.new("TextButton")
	hit.Size = UDim2.fromScale(1, 1)
	hit.BackgroundTransparency = 1
	hit.Text = ""
	hit.AutoButtonColor = false
	hit.Parent = row

	return hit, tg, knob
end

-- ---------- pilih mode farm ----------
local modeRow = Instance.new("Frame")
modeRow.Size = UDim2.new(1, -24, 0, 34)
modeRow.Position = UDim2.fromOffset(12, 38)
modeRow.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
modeRow.BorderSizePixel = 0
modeRow.Parent = panel
round(modeRow, 9)

local MODE_ON = Color3.fromRGB(48, 190, 110)
local MODE_OFF = Color3.fromRGB(36, 36, 44)

local function makeModeBtn(text, pos)
	local b = Instance.new("TextButton")
	b.Size = UDim2.new(0.5, -7, 1, -6)
	b.Position = pos
	b.BackgroundColor3 = MODE_OFF
	b.BorderSizePixel = 0
	b.AutoButtonColor = false
	b.Font = Enum.Font.GothamBold
	b.TextSize = 12
	b.TextColor3 = Color3.fromRGB(200, 200, 210)
	b.Text = text
	b.Parent = modeRow
	round(b, 7)
	return b
end

local aboveBtn = makeModeBtn("Above", UDim2.fromOffset(4, 3))
local frontBtn = makeModeBtn("Front", UDim2.new(0.5, 3, 0, 3))

local function paintMode()
	local above = FARM_CFG.mode ~= "front"
	aboveBtn.BackgroundColor3 = above and MODE_ON or MODE_OFF
	aboveBtn.TextColor3 = above and Color3.fromRGB(14, 20, 14) or Color3.fromRGB(200, 200, 210)
	frontBtn.BackgroundColor3 = (not above) and MODE_ON or MODE_OFF
	frontBtn.TextColor3 = (not above) and Color3.fromRGB(14, 20, 14) or Color3.fromRGB(200, 200, 210)
end

local function setMode(m)
	FARM_CFG.mode = (m == "front") and "front" or "above"
	farmState = "travel"
	paintMode()
	print("[MENU] mode:", FARM_CFG.mode)
end

aboveBtn.MouseButton1Click:Connect(function() setMode("above") end)
frontBtn.MouseButton1Click:Connect(function() setMode("front") end)
paintMode()

local farmHit, farmTg, farmKnob = makeRow(78, "Auto Farm Mob")
local espHit, espTg, espKnob = makeRow(122, "Mob ESP")
local retryHit, retryTg, retryKnob = makeRow(166, "Auto Retry Raid")
local revealHit, revealTg, revealKnob = makeRow(210, "Auto Reveal Raid")

-- ---------- slider delay retry setelah reveal ----------
local retryDelayRow = Instance.new("Frame")
retryDelayRow.Size = UDim2.new(1, -24, 0, 50)
retryDelayRow.Position = UDim2.fromOffset(12, 254)
retryDelayRow.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
retryDelayRow.BorderSizePixel = 0
retryDelayRow.Parent = panel
round(retryDelayRow, 9)

local retryDelayLabel = Instance.new("TextLabel")
retryDelayLabel.Size = UDim2.new(1, -90, 0, 18)
retryDelayLabel.Position = UDim2.fromOffset(12, 5)
retryDelayLabel.BackgroundTransparency = 1
retryDelayLabel.Font = Enum.Font.GothamMedium
retryDelayLabel.TextSize = 13
retryDelayLabel.TextColor3 = Color3.fromRGB(232, 232, 238)
retryDelayLabel.TextXAlignment = Enum.TextXAlignment.Left
retryDelayLabel.Text = "Retry setelah reveal"
retryDelayLabel.Parent = retryDelayRow

local retryDelayValue = Instance.new("TextLabel")
retryDelayValue.Size = UDim2.fromOffset(66, 18)
retryDelayValue.Position = UDim2.new(1, -78, 0, 5)
retryDelayValue.BackgroundTransparency = 1
retryDelayValue.Font = Enum.Font.GothamBold
retryDelayValue.TextSize = 12
retryDelayValue.TextColor3 = Color3.fromRGB(120, 220, 160)
retryDelayValue.TextXAlignment = Enum.TextXAlignment.Right
retryDelayValue.Text = "0.0s"
retryDelayValue.Parent = retryDelayRow

local retryTrack = Instance.new("Frame")
retryTrack.Size = UDim2.new(1, -24, 0, 4)
retryTrack.Position = UDim2.fromOffset(12, 34)
retryTrack.BackgroundColor3 = Color3.fromRGB(52, 52, 62)
retryTrack.BorderSizePixel = 0
retryTrack.Parent = retryDelayRow
round(retryTrack, 2)

local retryFill = Instance.new("Frame")
retryFill.Size = UDim2.new(0, 0, 1, 0)
retryFill.BackgroundColor3 = Color3.fromRGB(48, 190, 110)
retryFill.BorderSizePixel = 0
retryFill.Parent = retryTrack
round(retryFill, 2)

local retryKnobSlider = Instance.new("Frame")
retryKnobSlider.Size = UDim2.fromOffset(14, 14)
retryKnobSlider.AnchorPoint = Vector2.new(0.5, 0.5)
retryKnobSlider.Position = UDim2.new(0, 0, 0.5, 0)
retryKnobSlider.BackgroundColor3 = Color3.fromRGB(240, 240, 245)
retryKnobSlider.BorderSizePixel = 0
retryKnobSlider.Parent = retryTrack
round(retryKnobSlider, 7)

local retrySliderHit = Instance.new("TextButton")
retrySliderHit.Size = UDim2.new(1, 0, 0, 24)
retrySliderHit.Position = UDim2.fromOffset(0, 24)
retrySliderHit.BackgroundTransparency = 1
retrySliderHit.Text = ""
retrySliderHit.AutoButtonColor = false
retrySliderHit.Parent = retryDelayRow

local RETRY_MIN, RETRY_MAX = 0, 30

local function setRetryAfterUI(v)
	setRetryAfter(v)
	v = RETRY_CFG.afterReveal
	local ratio = (v - RETRY_MIN) / (RETRY_MAX - RETRY_MIN)
	retryKnobSlider.Position = UDim2.new(ratio, 0, 0.5, 0)
	retryFill.Size = UDim2.new(ratio, 0, 1, 0)
	retryDelayValue.Text = string.format("%.1fs", v)
end

local draggingRetry = false

local function updateRetryFromX(absX)
	local rel = (absX - retryTrack.AbsolutePosition.X) / math.max(retryTrack.AbsoluteSize.X, 1)
	setRetryAfterUI(RETRY_MIN + (RETRY_MAX - RETRY_MIN) * math.clamp(rel, 0, 1))
end

retrySliderHit.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingRetry = true
		updateRetryFromX(input.Position.X)
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if not draggingRetry then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		updateRetryFromX(input.Position.X)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingRetry = false
	end
end)

setRetryAfterUI(RETRY_CFG.afterReveal)

-- ---------- slider jarak ke mob ----------
local DIST_MIN, DIST_MAX = 1, 10
local currentDistance = FARM_CFG.aboveHeight

local sliderRow = Instance.new("Frame")
sliderRow.Size = UDim2.new(1, -24, 0, 50)
sliderRow.Position = UDim2.fromOffset(12, 308)
sliderRow.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
sliderRow.BorderSizePixel = 0
sliderRow.Parent = panel
round(sliderRow, 9)

local sliderLabel = Instance.new("TextLabel")
sliderLabel.Size = UDim2.new(1, -90, 0, 18)
sliderLabel.Position = UDim2.fromOffset(12, 5)
sliderLabel.BackgroundTransparency = 1
sliderLabel.Font = Enum.Font.GothamMedium
sliderLabel.TextSize = 13
sliderLabel.TextColor3 = Color3.fromRGB(232, 232, 238)
sliderLabel.TextXAlignment = Enum.TextXAlignment.Left
sliderLabel.Text = "Jarak ke Mob"
sliderLabel.Parent = sliderRow

local sliderValue = Instance.new("TextLabel")
sliderValue.Size = UDim2.fromOffset(66, 18)
sliderValue.Position = UDim2.new(1, -78, 0, 5)
sliderValue.BackgroundTransparency = 1
sliderValue.Font = Enum.Font.GothamBold
sliderValue.TextSize = 12
sliderValue.TextColor3 = Color3.fromRGB(120, 220, 160)
sliderValue.TextXAlignment = Enum.TextXAlignment.Right
sliderValue.Text = "0.0 stud"
sliderValue.Parent = sliderRow

local track = Instance.new("Frame")
track.Size = UDim2.new(1, -24, 0, 4)
track.Position = UDim2.fromOffset(12, 34)
track.BackgroundColor3 = Color3.fromRGB(52, 52, 62)
track.BorderSizePixel = 0
track.Parent = sliderRow
round(track, 2)

local fill = Instance.new("Frame")
fill.Size = UDim2.new(0, 0, 1, 0)
fill.BackgroundColor3 = Color3.fromRGB(48, 190, 110)
fill.BorderSizePixel = 0
fill.Parent = track
round(fill, 2)

local knob = Instance.new("Frame")
knob.Size = UDim2.fromOffset(14, 14)
knob.AnchorPoint = Vector2.new(0.5, 0.5)
knob.Position = UDim2.new(0, 0, 0.5, 0)
knob.BackgroundColor3 = Color3.fromRGB(240, 240, 245)
knob.BorderSizePixel = 0
knob.Parent = track
round(knob, 7)

local sliderHit = Instance.new("TextButton")
sliderHit.Size = UDim2.new(1, 0, 0, 24)
sliderHit.Position = UDim2.fromOffset(0, 24)
sliderHit.BackgroundTransparency = 1
sliderHit.Text = ""
sliderHit.AutoButtonColor = false
sliderHit.Parent = sliderRow

local function setDistance(v)
	v = math.clamp(tonumber(v) or currentDistance, DIST_MIN, DIST_MAX)
	v = math.floor(v * 2 + 0.5) / 2
	currentDistance = v
	FARM_CFG.aboveHeight = v
	FARM_CFG.aboveRadius = math.clamp(v * 0.6, 1.5, 3)
	local ratio = (v - DIST_MIN) / (DIST_MAX - DIST_MIN)
	knob.Position = UDim2.new(ratio, 0, 0.5, 0)
	fill.Size = UDim2.new(ratio, 0, 1, 0)
	sliderValue.Text = string.format("%.1f stud", v)
end

local draggingDist = false

local function updateDistanceFromX(absX)
	local rel = (absX - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1)
	setDistance(DIST_MIN + (DIST_MAX - DIST_MIN) * math.clamp(rel, 0, 1))
end

sliderHit.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingDist = true
		updateDistanceFromX(input.Position.X)
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if not draggingDist then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		updateDistanceFromX(input.Position.X)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		draggingDist = false
	end
end)

setDistance(currentDistance)

-- ---------- keybind buka/tutup panel ----------
local keyRow = Instance.new("TextButton")
keyRow.Size = UDim2.new(1, -24, 0, 38)
keyRow.Position = UDim2.fromOffset(12, 362)
keyRow.BackgroundColor3 = Color3.fromRGB(28, 28, 35)
keyRow.AutoButtonColor = false
keyRow.Text = ""
keyRow.Parent = panel
round(keyRow, 9)

local keyLabel = Instance.new("TextLabel")
keyLabel.Size = UDim2.new(1, -120, 1, 0)
keyLabel.Position = UDim2.fromOffset(12, 0)
keyLabel.BackgroundTransparency = 1
keyLabel.Font = Enum.Font.GothamMedium
keyLabel.TextSize = 13
keyLabel.TextColor3 = Color3.fromRGB(232, 232, 238)
keyLabel.TextXAlignment = Enum.TextXAlignment.Left
keyLabel.Text = "Tombol Panel"
keyLabel.Parent = keyRow

local keyValue = Instance.new("TextLabel")
keyValue.Size = UDim2.fromOffset(104, 24)
keyValue.AnchorPoint = Vector2.new(1, 0.5)
keyValue.Position = UDim2.new(1, -8, 0.5, 0)
keyValue.BackgroundColor3 = Color3.fromRGB(22, 22, 28)
keyValue.BorderSizePixel = 0
keyValue.Font = Enum.Font.GothamBold
keyValue.TextSize = 12
keyValue.TextColor3 = Color3.fromRGB(120, 220, 160)
keyValue.Text = toggleKey.Name
keyValue.Parent = keyRow
round(keyValue, 7)

local function paintKey()
	keyValue.Text = if rebinding then "tekan tombol..." else toggleKey.Name
	keyValue.TextColor3 = if rebinding then Color3.fromRGB(255, 200, 80) else Color3.fromRGB(120, 220, 160)
end

keyRow.MouseButton1Click:Connect(function()
	rebinding = not rebinding
	paintKey()
end)

local hint = Instance.new("TextLabel")
hint.Size = UDim2.new(1, -24, 0, 18)
hint.Position = UDim2.fromOffset(12, 406)
hint.BackgroundTransparency = 1
hint.Font = Enum.Font.Gotham
hint.TextSize = 11
hint.TextColor3 = Color3.fromRGB(120, 120, 135)
hint.TextXAlignment = Enum.TextXAlignment.Left
hint.Text = "– = minimize, logo K = buka lagi"
hint.Parent = panel

local function paintToggle(tg, knob, on)
	tg.BackgroundColor3 = on and Color3.fromRGB(48, 190, 110) or Color3.fromRGB(58, 58, 68)
	TweenService:Create(knob, TweenInfo.new(0.14), {
		Position = UDim2.fromOffset(on and 24 or 2, 2),
	}):Play()
end

farmHit.MouseButton1Click:Connect(function()
	if farmOn then
		stopFarm()
	else
		startFarm()
	end
	paintToggle(farmTg, farmKnob, farmOn)
end)

espHit.MouseButton1Click:Connect(function()
	if espOn then
		stopESP()
	else
		startESP()
	end
	paintToggle(espTg, espKnob, espOn)
end)

retryHit.MouseButton1Click:Connect(function()
	if retryOn then
		stopAutoRetry()
	else
		startAutoRetry()
	end
	paintToggle(retryTg, retryKnob, retryOn)
end)

revealHit.MouseButton1Click:Connect(function()
	if revealOn then
		stopAutoReveal()
	else
		startAutoReveal()
	end
	paintToggle(revealTg, revealKnob, revealOn)
end)

-- drag panel lewat title bar
local dragging, dragStart, startPos = false, nil, nil
title.InputBegan:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = true
		dragStart = input.Position
		startPos = panel.Position
	end
end)
UserInputService.InputChanged:Connect(function(input)
	if not dragging then return end
	if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
		local delta = input.Position - dragStart
		panel.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
	end
end)
UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		dragging = false
	end
end)

closeBtn.MouseButton1Click:Connect(function()
	setPanelOpen(false)
	paintKey()
end)

UserInputService.InputBegan:Connect(function(input, processed)
	-- lagi nunggu tombol baru buat panel
	if rebinding and input.UserInputType == Enum.UserInputType.Keyboard then
		if input.KeyCode == Enum.KeyCode.Escape then
			rebinding = false
		elseif input.KeyCode ~= Enum.KeyCode.Unknown then
			toggleKey = input.KeyCode
			rebinding = false
			saveConfig()
		end
		paintKey()
		return
	end

	if processed then return end
	if input.UserInputType == Enum.UserInputType.Keyboard and input.KeyCode == toggleKey then
		setPanelOpen(not panel.Visible)
	end
end)

----------------------------------------------------------------------
-- loop utama (selalu jalan, fitur digate oleh toggle)
----------------------------------------------------------------------
local heartbeatConn = RunService.Heartbeat:Connect(function(dt)
	if farmOn then
		farmStep(dt)
	end
end)

local renderConn = RunService.RenderStepped:Connect(function(dt)
	retryStep(dt)
	if espOn then
		espScanAcc += dt
		if espScanAcc >= 1 then
			espScanAcc = 0
			espScan()
		end
		espDraw()
	end
end)

-- akses cepat dari console: _G.MobMenu.startFarm() / stopFarm() / startESP() / stopESP()
local api = {}

api.startFarm = function() startFarm(); paintToggle(farmTg, farmKnob, true) end
api.stopFarm = function() stopFarm(); paintToggle(farmTg, farmKnob, false) end
api.startESP = function() startESP(); paintToggle(espTg, espKnob, true) end
api.stopESP = function() stopESP(); paintToggle(espTg, espKnob, false) end
api.startAutoRetry = function() startAutoRetry(); paintToggle(retryTg, retryKnob, true) end
api.stopAutoRetry = function() stopAutoRetry(); paintToggle(retryTg, retryKnob, false) end
api.startAutoReveal = function() startAutoReveal(); paintToggle(revealTg, revealKnob, true) end
api.stopAutoReveal = function() stopAutoReveal(); paintToggle(revealTg, revealKnob, false) end
api.setRetryDelay = function(v) setRetryAfterUI(v) end
api.getRetryDelay = function() return RETRY_CFG.afterReveal end
api.setRevealDelay = function(v) RETRY_CFG.revealDelay = math.clamp(tonumber(v) or RETRY_CFG.revealDelay, 0, 60) end
api.getRevealDelay = function() return RETRY_CFG.revealDelay end
api.setDistance = function(v) setDistance(v) end
api.getDistance = function() return currentDistance end
api.setToggleKey = function(name)
	local k = typeof(name) == "EnumItem" and name or Enum.KeyCode[tostring(name)]
	if not k then return false end
	toggleKey = k
	saveConfig()
	paintKey()
	return true
end
api.getToggleKey = function() return toggleKey.Name end
api.openPanel = function() setPanelOpen(true) end
api.closePanel = function() setPanelOpen(false) end
api.setKPosition = function(x, y)
	savedKPos = Vector2.new(tonumber(x) or 0, tonumber(y) or 0)
	kBtn.Position = UDim2.fromOffset(savedKPos.X, savedKPos.Y)
	saveConfig()
end
api.getKPosition = function() return { x = kBtn.Position.X.Offset, y = kBtn.Position.Y.Offset } end
api.setMode = function(m) setMode(m) end
api.getMode = function() return FARM_CFG.mode end
api.stats = function() return { attacks = attackCount } end
api.resetStats = function() attackCount = 0 end
api.retryInfo = function() return { retries = retryCount, last = retryLast, delay = RETRY_CFG.afterReveal, revealDelay = RETRY_CFG.revealDelay, waiting = screenOpen and retryAttempts == 0 } end
api.revealInfo = function() return { reveals = revealCount, last = revealLast, delay = RETRY_CFG.revealDelay } end
api.state = function() return { farm = farmOn, esp = espOn, retry = retryOn, reveal = revealOn, distance = currentDistance, mode = FARM_CFG.mode } end
api.unload = function()
	stopFarm()
	stopESP()
	stopAutoRetry()
	heartbeatConn:Disconnect()
	renderConn:Disconnect()
	pcall(function() sg:Destroy() end)
	if _G.MobMenu == api then
		_G.MobMenu = nil
	end
end

_G.MobMenu = api

print("[MENU] autoexec siap - Auto Farm Mob / Mob ESP / Auto Retry + Auto Reveal Raid, " .. toggleKey.Name .. " untuk buka/tutup panel")
