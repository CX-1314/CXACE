--==========================================================
-- 自动进化（圣诞商店同款面板 · 方块勾选 · 可拖动 · 可折叠）
-- 逻辑沿用原版：监听宠物数量，勾选且数量 > NEED 就进化
-- 停止：_G.Evo:Stop()   缩放：_G.Evo:Scale(0.85)
--==========================================================
if _G.Evo then pcall(function() _G.Evo:Stop() end) end

local Players = game:GetService("Players")
local RS      = game:GetService("ReplicatedStorage")
local UIS     = game:GetService("UserInputService")
local LP      = Players.LocalPlayer

--========================= 配置 ==========================
local NEED = 5 -- 数量必须「大于」这个值才能进化（>5 即 ≥6）

local DATA = {
	{ cn = "棉花糖鼠",   en = "Marshmallow Mouse",   kind = "宠物" },
	{ cn = "糖分狂欢",   en = "Sugar Rush",          kind = "光环" },
	{ cn = "糖霜饼干狐", en = "Frosted Cookie Fox",  kind = "宠物" },
	{ cn = "极地鸮",     en = "Polar Owl",           kind = "宠物" },
	{ cn = "冰封光环",   en = "Frozen Halo",         kind = "光环" },
	{ cn = "冰川翼龙",   en = "Glacier Wyrm",        kind = "宠物" },
	{ cn = "暗影公羊",   en = "Shadow Ram",          kind = "宠物" },
	{ cn = "诅咒锁链",   en = "Cursed Chains",       kind = "光环" },
	{ cn = "链牙飞龙",   en = "Chainfang Wyvern",    kind = "宠物" },
	{ cn = "星界星狮",   en = "Astral Starlion",     kind = "宠物" },
	{ cn = "天界升华",   en = "Celestial Ascension", kind = "光环" },
	{ cn = "凛冬炽天使", en = "Winter Seraph",       kind = "宠物" },
	{ cn = "发条雄鹿",   en = "Wind-Up Stag",        kind = "宠物" },
	{ cn = "薄荷巡游",   en = "Peppermint Parade",   kind = "光环" },
	{ cn = "薄荷狮鹫",   en = "Peppermint Griffin",  kind = "宠物" },
}

local CONFIG = {
	SCAN_EVERY = 1.0, -- 扫描间隔
	GAP        = 1.3, -- 每次进化后等待
	WIDTH_PCT  = 0.42,
	HEIGHT_PCT = 0.66,
}
--=========================================================

local C_BG     = Color3.fromRGB(16, 17, 22)
local C_ROW    = Color3.fromRGB(32, 33, 42)
local C_ROW_ON = Color3.fromRGB(40, 44, 54)
local C_TEXT   = Color3.fromRGB(232, 233, 240)
local C_DIM    = Color3.fromRGB(130, 132, 145)
local C_GREEN  = Color3.fromRGB(88, 205, 120)
local C_YELLOW = Color3.fromRGB(225, 195, 120)
local C_RED    = Color3.fromRGB(255, 105, 105)
local C_ORANGE = Color3.fromRGB(255, 176, 80)

local state = {
	running = false,
	selected = {},
	counts = {},
	sent = 0,
	loop = nil,
}

--==================== 远程 ====================
local function getEvo()
	local re = RS:FindFirstChild("rEvents")
	if not re then return nil end
	local ev = re:FindFirstChild("petEvolveEvent")
	if ev then return ev end
	for _, o in ipairs(re:GetChildren()) do
		if o:IsA("RemoteEvent") and o.Name:lower():find("evolve") then
			return o
		end
	end
	return nil
end

local function scanCounts()
	local c = {}
	for _, key in ipairs({ "petsFolder", "powerUpsFolder" }) do
		local f = LP:FindFirstChild(key)
		if f then
			for _, q in ipairs(f:GetChildren()) do
				if q:IsA("Folder") then
					for _, pet in ipairs(q:GetChildren()) do
						local e = pet:FindFirstChild("evolved")
						if not (e and e:IsA("BoolValue") and e.Value) then
							c[pet.Name] = (c[pet.Name] or 0) + 1
						end
					end
				end
			end
		end
	end
	return c
end

local function fire(name)
	local ev = getEvo()
	if not ev then
		print("[进化] 找不到 petEvolveEvent")
		return false
	end
	local ok = pcall(function() ev:FireServer("evolvePet", name) end)
	state.sent = state.sent + 1
	print("[进化] " .. (ok and "发送" or "失败") .. " -> " .. name)
	return ok
end

--==================== 尺寸 ====================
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
	local visibleRows = math.min(#DATA, 8)
	local H = 40 + visibleRows * (ITEM_H + 3) + 58

	local sg = Instance.new("ScreenGui")
	sg.Name = "AutoEvolveUI"
	sg.ResetOnSpawn = false
	sg.IgnoreGuiInset = true
	pcall(function()
		sg.DisplayOrder = 1000000
		sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	end)
	local parent
	if type(gethui) == "function" then
		local ok, h = pcall(gethui)
		if ok and h then parent = h end
	end
	if not parent then parent = game:GetService("CoreGui") end
	pcall(function() sg.Parent = parent end)
	if sg.Parent == nil then
		sg.Parent = LP:WaitForChild("PlayerGui")
	end
	if not sg.Parent then
		print("[进化] 界面挂不上")
		return false
	end

	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(0, W, 0, H)
	frame.Position = UDim2.new(0, 24, 0, 120)
	frame.BackgroundColor3 = C_BG
	frame.BackgroundTransparency = 0.05
	frame.BorderSizePixel = 0
	frame.Active = true
	frame.Parent = sg
	corner(frame, 12)
	UI.frame = frame

	local titleBar = Instance.new("Frame")
	titleBar.Size = UDim2.new(1, 0, 0, 40)
	titleBar.BackgroundTransparency = 1
	titleBar.Parent = frame

	local title = Instance.new("TextLabel")
	title.Text = "自动进化 · 数量 > " .. NEED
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
	dot.BackgroundColor3 = C_DIM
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
	ball.Text = "进化"
	ball.Font = Enum.Font.GothamBold
	ball.TextSize = 14
	ball.TextColor3 = C_TEXT
	ball.BackgroundColor3 = Color3.fromRGB(255, 210, 80)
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
	list.CanvasSize = UDim2.new(0, 0, 0, #DATA * (ITEM_H + 3) + 4)
	list.Parent = frame

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 3)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local function makeRow(item, order)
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
		label.Text = item.cn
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
		status.Text = "0"
		status.Parent = row

		local sub = Instance.new("TextLabel")
		sub.Size = UDim2.new(1, -46, 0, 14)
		sub.Position = UDim2.new(0, 34, 0, 26)
		sub.BackgroundTransparency = 1
		sub.Font = Enum.Font.Code
		sub.TextSize = 10
		sub.TextColor3 = C_DIM
		sub.TextXAlignment = Enum.TextXAlignment.Left
		sub.Text = item.en .. "  ·  " .. item.kind
		sub.Parent = row

		local function refresh()
			if state.selected[item.en] then
				box.BackgroundColor3 = C_GREEN
				tick.Visible = true
				label.TextColor3 = C_TEXT
			else
				box.BackgroundColor3 = Color3.fromRGB(62, 63, 74)
				tick.Visible = false
				label.TextColor3 = C_DIM
			end
			local n = state.counts[item.en] or 0
			status.Text = tostring(n)
			if n > NEED then
				status.TextColor3 = C_GREEN
			elseif n > 0 then
				status.TextColor3 = C_YELLOW
			else
				status.TextColor3 = C_DIM
			end
		end

		local busy = false
		local function toggle()
			if busy then return end
			busy = true
			state.selected[item.en] = not state.selected[item.en]
			refresh()
			task.delay(0.12, function() busy = false end)
		end

		row.MouseButton1Click:Connect(toggle)
		pcall(function() row.Activated:Connect(toggle) end)

		refresh()
		return { row = row, status = status, refresh = refresh }
	end

	for i, item in ipairs(DATA) do
		UI.rows[item.en] = makeRow(item, i)
	end

	local foot = Instance.new("TextLabel")
	foot.Size = UDim2.new(1, -24, 0, 16)
	foot.Position = UDim2.new(0, 12, 1, -54)
	foot.BackgroundTransparency = 1
	foot.Font = Enum.Font.GothamMedium
	foot.TextSize = 10
	foot.TextColor3 = C_DIM
	foot.TextXAlignment = Enum.TextXAlignment.Left
	foot.Text = "监听中…"
	foot.Parent = frame
	UI.foot = foot

	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Text = state.running and "自动进化：开" or "自动进化：关"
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
		toggleBtn.Text = state.running and "自动进化：开" or "自动进化：关"
		toggleBtn.BackgroundColor3 = state.running and Color3.fromRGB(48, 176, 110)
			or Color3.fromRGB(60, 64, 80)
		if UI.dot then
			UI.dot.BackgroundColor3 = state.running and C_GREEN or C_DIM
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

local function refreshAll()
	for _, item in ipairs(DATA) do
		if UI.rows[item.en] then
			UI.rows[item.en].refresh()
		end
	end
end

local function setFoot(text, color)
	if UI.foot then
		UI.foot.Text = text
		UI.foot.TextColor3 = color or C_DIM
	end
end

--==================== 主循环 ====================
function loopBody()
	while state.running do
		local ok, c = pcall(scanCounts)
		if ok then
			state.counts = c
			pcall(refreshAll)
		end

		local did = false
		for _, item in ipairs(DATA) do
			if state.running and state.selected[item.en] then
				local n = state.counts[item.en] or 0
				if n > NEED then
					fire(item.en)
					did = true
					task.wait(CONFIG.GAP)
					local c2 = scanCounts()
					state.counts = c2
					pcall(refreshAll)
					print(("[进化] %s  %d -> %d"):format(item.cn, n,
						c2[item.en] or 0))
					setFoot(("进化 %s %d→%d · 已发 %d"):format(item.cn,
						n, c2[item.en] or 0, state.sent), C_GREEN)
				end
			end
		end

		if not did then
			local ready = 0
			for _, item in ipairs(DATA) do
				if state.selected[item.en]
					and (state.counts[item.en] or 0) > NEED then
					ready = ready + 1
				end
			end
			setFoot(("等材料中 需>%d · 可进化 %d 项 · 已发 %d"):format(
				NEED, ready, state.sent), C_DIM)
			task.wait(CONFIG.SCAN_EVERY)
		end
	end
end

--==================== 接口 ====================
local api = {}

function api:Stop()
	state.running = false
	if state.loop then pcall(task.cancel, state.loop) end
	if UI.dot then UI.dot.BackgroundColor3 = C_DIM end
	print("[进化] 已停止，共发 " .. state.sent .. " 次")
end

function api:Start()
	if state.running then return end
	state.running = true
	state.loop = task.spawn(loopBody)
	if UI.dot then UI.dot.BackgroundColor3 = C_GREEN end
end

function api:Scale(v)
	v = tonumber(v)
	if not v or not UI.frame then return end
	local s = Instance.new("UIScale")
	s.Scale = math.clamp(v, 0.5, 2)
	s.Parent = UI.frame
end

function api:Scan()
	local c = scanCounts()
	state.counts = c
	refreshAll()
	return c
end

_G.Evo = api

--==================== 启动 ====================
buildUI()
state.counts = scanCounts()
refreshAll()

-- 界面自动刷新一次数量，不自动开跑
task.spawn(function()
	while true do
		task.wait(CONFIG.SCAN_EVERY)
		if not state.running then
			local ok, c = pcall(scanCounts)
			if ok then
				state.counts = c
				pcall(refreshAll)
			end
		end
	end
end)

print("[进化] 面板已加载 · 门槛 > " .. NEED)
