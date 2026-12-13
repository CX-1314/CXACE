--==========================================================
-- 圣诞商店 自动购买（紧凑面板 · 中文商品名）
-- 只针对圣诞商店：ReplicatedStorage.packages.Net["RF/ChristmasShop"]
-- 勾选哪个买哪个，没勾的完全不发请求。
-- 回包：{ Ok = bool, Reason = "SoldOut"|"Throttled"|"NotInGym" }
-- 停止：_G.Buy:Stop()      缩放：_G.Buy:Scale(0.8)
--==========================================================
if _G.Buy then pcall(function() _G.Buy:Stop() end) end

local Players = game:GetService("Players")
local RS      = game:GetService("ReplicatedStorage")
local lp      = Players.LocalPlayer
local pg      = lp:WaitForChild("PlayerGui", 30) or lp:FindFirstChild("PlayerGui")

--========================= 配置区 =========================
local CONFIG = {
	ITEMS = {
		"CinnamonStrengthShake",
		"CookieCrumbleAura",
		"FestiveTrait",
		"GildedGingerbreadBench",
		"GingerbreadBarbell",
		"PeppermintPup",
		"SugarStarAscensionAura",
		"SugarplumPhoenix",
	},
	CD          = 1.2,
	GAP         = 0.2,
	POLL        = 0.5,
	RESET_EVERY = 20,
	BACKOFF     = 1.5,
	BACKOFF_MAX = 8,
	WIDTH_PCT   = 0.40, -- 面板宽度占屏幕比例
	HEIGHT_PCT  = 0.62, -- 面板高度占屏幕比例
}

-- 商品中文名（购买时仍用英文原名）
local LABEL = {
	["CinnamonStrengthShake"]  = "肉桂力量奶昔",
	["CookieCrumbleAura"]      = "曲奇碎光环",
	["FestiveTrait"]           = "节日特质",
	["GildedGingerbreadBench"] = "镀金姜饼长椅",
	["GingerbreadBarbell"]     = "姜饼杠铃",
	["PeppermintPup"]          = "薄荷幼犬",
	["SugarStarAscensionAura"] = "糖星升腾光环",
	["SugarplumPhoenix"]       = "糖梅凤凰",
}
--=========================================================

local C_BG     = Color3.fromRGB(16, 17, 22)
local C_ROW    = Color3.fromRGB(32, 33, 42)
local C_TEXT   = Color3.fromRGB(232, 233, 240)
local C_DIM    = Color3.fromRGB(130, 132, 145)
local C_GREEN  = Color3.fromRGB(88, 205, 120)
local C_ORANGE = Color3.fromRGB(255, 176, 80)
local C_RED    = Color3.fromRGB(255, 105, 105)
local C_BLUE   = Color3.fromRGB(96, 178, 255)

local state = {
	running       = true,
	selected      = {},
	done          = {},
	lastTry       = {},
	throttleUntil = 0,
	backoff       = CONFIG.BACKOFF,
	lastReset     = os.clock(),
	okCount       = 0,
	stats         = {},
	loop          = nil,
}

for i = 1, #CONFIG.ITEMS do
	state.selected[CONFIG.ITEMS[i]] = true
end

local function log(...)
	print("[Buy]", ...)
end

local function note(k)
	state.stats[k] = (state.stats[k] or 0) + 1
end

local function nameOf(id)
	return LABEL[id] or id
end

--==================== remote ====================
local cachedRF

local function getRF()
	if cachedRF and cachedRF.Parent then return cachedRF end
	local pk = RS:FindFirstChild("packages")
	local net = pk and pk:FindFirstChild("Net")
	if not net then return nil end
	local r = net:FindFirstChild("RF/ChristmasShop")
	if r and r:IsA("RemoteFunction") then
		cachedRF = r
	end
	return cachedRF
end

local function buy(name)
	local r = getRF()
	if not r then return false, "NO_REMOTE" end
	local called, ret = pcall(function()
		return r:InvokeServer(name)
	end)
	if not called then return false, "CALL_ERR" end
	if typeof(ret) == "table" then
		if ret.Ok == true then return true, nil end
		return false, tostring(ret.Reason or "UNKNOWN")
	end
	return false, "RAW_" .. tostring(ret)
end

--==================== 尺寸自适应 ====================
local function viewport()
	local cam = workspace.CurrentCamera
	local vs = cam and cam.ViewportSize
	if not vs or vs.X < 100 or vs.Y < 100 then
		vs = Vector2.new(800, 400)
	end
	return vs
end

--==================== 界面 ====================
local UI = { rows = {} }

local function corner(parent, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r or 5)
	c.Parent = parent
	return c
end

local function buildUI()
	local W = 384
	local ITEM_H = 46
	local H = 40 + #CONFIG.ITEMS * (ITEM_H + 3) + 58

	local sg = Instance.new("ScreenGui")
	sg.Name = "ChristmasAutoBuy"
	sg.ResetOnSpawn = false
	sg.IgnoreGuiInset = true
	pcall(function()
		sg.DisplayOrder = 1000000
		sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	end)
	local ok = pcall(function() sg.Parent = game:GetService("CoreGui") end)
	if not ok and pg then sg.Parent = pg end
	if not sg.Parent then
		log("界面挂不上，只能看控制台")
		return false
	end

	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(0, W, 0, H)
	frame.Position = UDim2.new(0, 24, 0, 90)
	frame.BackgroundColor3 = C_BG
	frame.BackgroundTransparency = 0.05
	frame.BorderSizePixel = 0
	frame.Active = true
	frame.Parent = sg
	corner(frame, 12)
	local uiscale = Instance.new("UIScale")
	uiscale.Scale = 1
	uiscale.Parent = frame
	UI.scale = uiscale
	UI.frame = frame

	local titleBar = Instance.new("Frame")
	titleBar.Size = UDim2.new(1, 0, 0, 40)
	titleBar.BackgroundTransparency = 1
	titleBar.Parent = frame

	local title = Instance.new("TextLabel")
	title.Text = "圣诞商店 · 自动购买"
	title.Font = Enum.Font.GothamBold
	title.TextSize = 14
	title.TextColor3 = C_TEXT
	title.BackgroundTransparency = 1
	title.Position = UDim2.new(0, 12, 0, 0)
	title.Size = UDim2.new(1, -110, 1, 0)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Parent = titleBar
	UI.title = title

	local dot = Instance.new("Frame")
	dot.Size = UDim2.fromOffset(7, 7)
	dot.Position = UDim2.new(1, -96, 0.5, -3)
	dot.BackgroundColor3 = C_GREEN
	dot.BorderSizePixel = 0
	dot.Parent = titleBar
	corner(dot, 3)
	UI.dot = dot

	local mini = Instance.new("TextButton")
	mini.Text = "—"
	mini.Font = Enum.Font.GothamBold
	mini.TextSize = 16
	mini.TextColor3 = C_DIM
	mini.BackgroundTransparency = 1
	mini.Position = UDim2.new(1, -64, 0, 6)
	mini.Size = UDim2.fromOffset(26, 28)
	mini.Parent = titleBar

	local close = Instance.new("TextButton")
	close.Text = "×"
	close.Font = Enum.Font.GothamBold
	close.TextSize = 20
	close.TextColor3 = C_DIM
	close.BackgroundTransparency = 1
	close.Position = UDim2.new(1, -36, 0, 6)
	close.Size = UDim2.fromOffset(28, 28)
	close.Parent = titleBar

	local ball = Instance.new("TextButton")
	ball.Text = "商店"
	ball.Font = Enum.Font.GothamBold
	ball.TextSize = 14
	ball.TextColor3 = C_TEXT
	ball.BackgroundColor3 = Color3.fromRGB(48, 176, 110)
	ball.BorderSizePixel = 0
	ball.Position = UDim2.new(0, 20, 0, 220)
	ball.Size = UDim2.fromOffset(58, 58)
	ball.Visible = false
	ball.Parent = sg
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(1, 0)
	bc.Parent = ball
	local bs = Instance.new("UIStroke")
	bs.Color = Color3.fromRGB(20, 22, 30)
	bs.Thickness = 2
	bs.Parent = ball

	local list = Instance.new("ScrollingFrame")
	list.Position = UDim2.new(0, 8, 0, 40)
	list.Size = UDim2.new(1, -16, 1, -98)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 2
	list.CanvasSize = UDim2.new(0, 0, 0, #CONFIG.ITEMS * (ITEM_H + 3) + 4)
	list.Parent = frame

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 3)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local function makeRow(id, order)
		local row = Instance.new("TextButton")
		row.Size = UDim2.new(1, -4, 0, ITEM_H)
		row.BackgroundColor3 = C_ROW
		row.BackgroundTransparency = 0.15
		row.BorderSizePixel = 0
		row.Text = ""
		row.AutoButtonColor = false
		row.LayoutOrder = order
		row.Parent = list
		corner(row, 8)

		local box = Instance.new("Frame")
		box.Size = UDim2.fromOffset(18, 18)
		box.Position = UDim2.new(0, 8, 0, 14)
		box.BorderSizePixel = 0
		box.Parent = row
		corner(box, 4)

		local tick = Instance.new("TextLabel")
		tick.Size = UDim2.new(1, 0, 1, 0)
		tick.BackgroundTransparency = 1
		tick.Font = Enum.Font.GothamBold
		tick.TextSize = 13
		tick.TextColor3 = Color3.fromRGB(10, 30, 15)
		tick.Text = "✓"
		tick.Parent = box

		local label = Instance.new("TextLabel")
		label.Size = UDim2.new(1, -140, 0, 18)
		label.Position = UDim2.new(0, 34, 0, 3)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamBold
		label.TextSize = 12
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.TextTruncate = Enum.TextTruncate.AtEnd
		label.Text = nameOf(id)
		label.TextColor3 = C_TEXT
		label.Parent = row

		local status = Instance.new("TextLabel")
		status.Size = UDim2.new(0, 96, 0, 18)
		status.Position = UDim2.new(1, -104, 0, 3)
		status.BackgroundTransparency = 1
		status.Font = Enum.Font.GothamMedium
		status.TextSize = 11
		status.TextXAlignment = Enum.TextXAlignment.Right
		status.TextColor3 = C_DIM
		status.Text = "待机"
		status.Parent = row

		local sub = Instance.new("TextLabel")
		sub.Size = UDim2.new(1, -46, 0, 14)
		sub.Position = UDim2.new(0, 34, 0, 26)
		sub.BackgroundTransparency = 1
		sub.Font = Enum.Font.Code
		sub.TextSize = 10
		sub.TextColor3 = C_DIM
		sub.TextXAlignment = Enum.TextXAlignment.Left
		sub.Text = id
		sub.Parent = row

		local function refresh()
			if state.selected[id] then
				box.BackgroundColor3 = C_GREEN
				tick.Visible = true
				label.TextColor3 = C_TEXT
			else
				box.BackgroundColor3 = Color3.fromRGB(62, 63, 74)
				tick.Visible = false
				label.TextColor3 = C_DIM
			end
		end

		local busy = false
		local function toggle()
			if busy then return end
			busy = true
			state.selected[id] = not state.selected[id]
			refresh()
			task.delay(0.12, function() busy = false end)
		end

		row.MouseButton1Click:Connect(toggle)
		pcall(function() row.Activated:Connect(toggle) end)

		refresh()
		return { row = row, status = status, refresh = refresh }
	end

	for i = 1, #CONFIG.ITEMS do
		UI.rows[CONFIG.ITEMS[i]] = makeRow(CONFIG.ITEMS[i], i)
	end

	local foot = Instance.new("TextLabel")
	foot.Size = UDim2.new(1, -24, 0, 16)
	foot.Position = UDim2.new(0, 12, 1, -54)
	foot.BackgroundTransparency = 1
	foot.Font = Enum.Font.GothamMedium
	foot.TextSize = 10
	foot.TextColor3 = C_DIM
	foot.TextXAlignment = Enum.TextXAlignment.Left
	foot.Text = "就绪"
	foot.Parent = frame
	UI.foot = foot

	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Text = state.running and "自动购买：开" or "自动购买：关"
	toggleBtn.Font = Enum.Font.GothamBold
	toggleBtn.TextSize = 13
	toggleBtn.TextColor3 = C_TEXT
	toggleBtn.BackgroundColor3 = state.running and Color3.fromRGB(48, 176, 110) or Color3.fromRGB(60, 64, 80)
	toggleBtn.BorderSizePixel = 0
	toggleBtn.Position = UDim2.new(0, 12, 1, -34)
	toggleBtn.Size = UDim2.new(1, -24, 0, 28)
	toggleBtn.Parent = frame
	corner(toggleBtn, 8)

	toggleBtn.MouseButton1Click:Connect(function()
		state.running = not state.running
		if state.loop then pcall(task.cancel, state.loop) end
		if state.running then
			state.loop = task.spawn(loopBody)
		end
		toggleBtn.Text = state.running and "自动购买：开" or "自动购买：关"
		toggleBtn.BackgroundColor3 = state.running and Color3.fromRGB(48, 176, 110)
			or Color3.fromRGB(60, 64, 80)
		if UI.dot then
			UI.dot.BackgroundColor3 = state.running and C_GREEN or C_RED
		end
	end)

	close.MouseButton1Click:Connect(function()
		state.running = false
		if state.loop then pcall(task.cancel, state.loop) end
		pcall(function() sg:Destroy() end)
	end)

	mini.MouseButton1Click:Connect(function()
		frame.Visible = false
		ball.Visible = true
	end)

	local drag, dragStart, dragPos
	ball.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			drag = true
			dragStart = input.Position
			dragPos = ball.Position
		end
	end)
	ball.InputChanged:Connect(function(input)
		if drag and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - dragStart
			ball.Position = UDim2.new(dragPos.X.Scale, dragPos.X.Offset + d.X,
				dragPos.Y.Scale, dragPos.Y.Offset + d.Y)
		end
	end)
	ball.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			if drag and dragStart and (input.Position - dragStart).Magnitude < 8 then
				ball.Visible = false
				frame.Visible = true
			end
			drag = false
		end
	end)

	local dragPanel, pStart, pPos
	titleBar.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch then
			dragPanel = true
			pStart = input.Position
			pPos = frame.Position
		end
	end)
	titleBar.InputChanged:Connect(function(input)
		if dragPanel and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			local d = input.Position - pStart
			frame.Position = UDim2.new(pPos.X.Scale, pPos.X.Offset + d.X,
				pPos.Y.Scale, pPos.Y.Offset + d.Y)
		end
	end)
	titleBar.InputEnded:Connect(function() dragPanel = false end)

	return true
end

local function setStatus(id, text, color)
	local r = UI.rows[id]
	if not r then return end
	r.status.Text = text
	r.status.TextColor3 = color or C_DIM
end

local function setFoot(text, color)
	if UI.foot then
		UI.foot.Text = text
		UI.foot.TextColor3 = color or C_DIM
	end
end

--==================== 主逻辑 ====================
local function tick()
	local now = os.clock()

	if now - state.lastReset >= CONFIG.RESET_EVERY then
		if next(state.done) ~= nil then
			table.clear(state.done)
			state.backoff = CONFIG.BACKOFF
			for i = 1, #CONFIG.ITEMS do
				setStatus(CONFIG.ITEMS[i], "待机", C_DIM)
			end
		end
		state.lastReset = now
	end

	if now < state.throttleUntil then return end

	for i = 1, #CONFIG.ITEMS do
		local name = CONFIG.ITEMS[i]
		local on = state.selected[name]
		local blocked = state.done[name]
		if on and not blocked
			and now - (state.lastTry[name] or 0) >= CONFIG.CD then
			state.lastTry[name] = now
			local ok, reason = buy(name)
			task.wait(CONFIG.GAP)

			if ok then
				state.done[name] = "OK"
				state.okCount = state.okCount + 1
				note("OK")
				setStatus(name, "成功", C_GREEN)
				setFoot(("成功 %d 次"):format(state.okCount), C_GREEN)
				log(("%s 购买成功，累计 %d"):format(nameOf(name),
					state.okCount))
				state.backoff = CONFIG.BACKOFF
			elseif reason == "SoldOut" then
				state.done[name] = "SOLD"
				note("SoldOut")
				setStatus(name, "售罄", C_ORANGE)
			elseif reason == "Throttled" then
				note("Throttled")
				state.throttleUntil = os.clock() + state.backoff
				state.backoff = math.min(
					state.backoff * 1.5, CONFIG.BACKOFF_MAX)
				setStatus(name, "限速", C_RED)
				setFoot(("限速冷却 %.1fs"):format(state.backoff), C_RED)
				return
			elseif reason == "NotInGym" then
				note("NotInGym")
				state.throttleUntil = os.clock() + 2
				setFoot("不在商店区域，走进去", C_RED)
				return
			else
				note(tostring(reason))
				setStatus(name, "失败", C_RED)
				log(("%s -> %s"):format(nameOf(name), tostring(reason)))
			end
		end
	end
end

function loopBody()
	while state.running do
		pcall(tick)
		task.wait(CONFIG.POLL)
	end
end

--==================== 接口 ====================
local api = {}

function api:Stop()
	state.running = false
	if state.loop then pcall(task.cancel, state.loop) end
	if UI.dot then UI.dot.BackgroundColor3 = C_RED end
	log("已停止")
end

function api:One(name)
	local ok, reason = buy(name)
	if ok then
		state.okCount = state.okCount + 1
		setStatus(name, "成功", C_GREEN)
		log(("OK %s"):format(nameOf(name)))
	else
		setStatus(name, tostring(reason), C_RED)
		log(("%s -> %s"):format(nameOf(name), tostring(reason)))
	end
	return ok, reason
end

function api:Select(name, on)
	if state.selected[name] == nil then return end
	state.selected[name] = on and true or false
	if UI.rows[name] then UI.rows[name].refresh() end
end

function api:Set(names)
	for i = 1, #CONFIG.ITEMS do
		state.selected[CONFIG.ITEMS[i]] = false
	end
	for i = 1, #names do
		if state.selected[names[i]] ~= nil then
			state.selected[names[i]] = true
		end
	end
	for _, v in pairs(UI.rows) do
		v.refresh()
	end
	log("已选择 " .. #names .. " 个商品")
end

function api:CD(v)
	CONFIG.CD = tonumber(v) or CONFIG.CD
	log("CD = " .. CONFIG.CD)
end

function api:Scale(v)
	v = tonumber(v)
	if not v or not UI.scale then return end
	UI.scale.Scale = math.clamp(v, 0.5, 2)
	log(("缩放 = %.2f"):format(UI.scale.Scale))
end

function api:Reset()
	table.clear(state.done)
	state.lastReset = os.clock()
	state.backoff = CONFIG.BACKOFF
	for i = 1, #CONFIG.ITEMS do
		setStatus(CONFIG.ITEMS[i], "待机", C_DIM)
	end
	log("已重置")
end

function api:Stats()
	local parts = {}
	for k, v in pairs(state.stats) do
		parts[#parts + 1] = ("%s=%d"):format(k, v)
	end
	local line = ("成功 %d  %s"):format(state.okCount,
		table.concat(parts, " "))
	print("[Buy] " .. line)
	setFoot(line, C_BLUE)
end

_G.Buy = api

--==================== 启动 ====================
if buildUI() then
	setFoot("就绪，勾选要买的商品", C_DIM)
end

if not getRF() then
	log("未找到 RF/ChristmasShop，先开一次商店界面")
else
	log("remote 就绪: " .. getRF():GetFullName())
end

state.loop = task.spawn(loopBody)

log(("已启动  CD=%.1fs  刷新重置=%ds"):format(CONFIG.CD,
	CONFIG.RESET_EVERY))
