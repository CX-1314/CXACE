if _G.Sell then pcall(function() _G.Sell:Stop() end) end

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RS = game:GetService("ReplicatedStorage")
local LP = Players.LocalPlayer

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
	SCAN_EVERY = 1.0,
	GAP = 0.45,
	PER_ROUND = 3,
	WIDTH_PCT = 0.42,
	HEIGHT_PCT = 0.62,
}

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
	selected = {},
	counts = {},
	enabled = false,
	tpl = nil,
	hooked = false,
	sold = 0,
}

local UI = { rows = {} }

local function corner(o, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end

local function collectPets(name)
	local out = {}
	for _, key in ipairs({ "petsFolder", "powerUpsFolder" }) do
		local f = LP:FindFirstChild(key)
		if f then
			for _, q in ipairs(f:GetChildren()) do
				if q:IsA("Folder") then
					for _, p in ipairs(q:GetChildren()) do
						if string.lower(p.Name) == string.lower(name) then
							out[#out + 1] = p
						end
					end
				end
			end
		end
	end
	return out
end

local function scanCounts()
	local c = {}
	for _, item in ipairs(DATA) do
		local n = #collectPets(item.en)
		if n > 0 then c[item.en] = n end
	end
	return c
end

local PATHS = {
	pet = { remote = "sellPetEvent", action = "sellPet" },
	aura = { remote = "sellPowerUpEvent", action = "sellPowerUp" },
}

local function sellPet(pet, item)
	local path = (item and item.kind == "光环") and PATHS.aura or PATHS.pet
	local re = RS:FindFirstChild("rEvents")
	local r = re and re:FindFirstChild(path.remote)
	if not r then
		print("[出售] 找不到 " .. path.remote)
		return false
	end
	local ok = pcall(function() r:FireServer(path.action, pet) end)
	if ok then
		state.sold = state.sold + 1
		print(("[出售] %s -> %s:%s"):format(pet.Name, path.remote, path.action))
	end
	return ok
end

local function refreshAll()
	for _, item in ipairs(DATA) do
		local row = UI.rows[item.en]
		if row then row.refresh() end
	end
end

local function setFoot(text, color)
	if UI.foot then
		UI.foot.Text = text
		UI.foot.TextColor3 = color or C_DIM
	end
end

local function buildUI()
	local vs = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local W = math.clamp(math.floor(vs.X * CONFIG.WIDTH_PCT), 200, 360)
	local H = math.clamp(math.floor(vs.Y * CONFIG.HEIGHT_PCT), 260, 460)
	local rowH = math.clamp(math.floor(vs.Y * 0.046), 16, 26)
	local fs = math.clamp(rowH - 7, 9, 14)

	local sg = Instance.new("ScreenGui")
	sg.Name = "AutoSellUI"
	sg.ResetOnSpawn = false
	sg.IgnoreGuiInset = true
	pcall(function()
		sg.DisplayOrder = 999999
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
		print("[出售] 界面挂不上")
		return false
	end

	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(0, W, 0, H)
	frame.Position = UDim2.new(0.02, 0, 0.42, 0)
	frame.BackgroundColor3 = C_BG
	frame.BackgroundTransparency = 0.05
	frame.BorderSizePixel = 0
	frame.Active = true
	frame.Parent = sg
	corner(frame, 8)
	UI.frame = frame

	local barH = rowH + 6
	local bar = Instance.new("TextButton")
	bar.Size = UDim2.new(1, 0, 0, barH)
	bar.BackgroundTransparency = 1
	bar.Text = "  自动出售"
	bar.Font = Enum.Font.GothamBold
	bar.TextSize = fs + 1
	bar.TextColor3 = C_TEXT
	bar.TextXAlignment = Enum.TextXAlignment.Left
	bar.Parent = frame

	local dot = Instance.new("Frame")
	dot.Size = UDim2.new(0, 7, 0, 7)
	dot.Position = UDim2.new(1, -12, 0.5, -3)
	dot.BackgroundColor3 = C_DIM
	dot.BorderSizePixel = 0
	dot.Parent = bar
	corner(dot, 3)
	UI.dot = dot

	local toolY = barH + 2
	local toolH = rowH

	local tools = Instance.new("Frame")
	tools.Size = UDim2.new(1, -10, 0, toolH)
	tools.Position = UDim2.new(0, 5, 0, toolY)
	tools.BackgroundTransparency = 1
	tools.Parent = frame

	local function mk(text, x, w, color, par)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0, w, 1, 0)
		b.Position = UDim2.new(0, x, 0, 0)
		b.BackgroundColor3 = color or C_ROW
		b.BorderSizePixel = 0
		b.Font = Enum.Font.GothamMedium
		b.TextSize = fs - 1
		b.TextColor3 = C_TEXT
		b.Text = text
		b.Parent = par
		corner(b, 4)
		return b
	end

	local bw = math.max(34, math.floor(W * 0.3))
	local noneBtn = mk("清空", 0, bw, C_ROW, tools)
	local sellBtn = mk("出售:关", bw + 4, math.floor(W * 0.62), C_ROW, tools)

	local listY = toolY + toolH + 4
	local footH = rowH - 2
	local list = Instance.new("ScrollingFrame")
	list.Size = UDim2.new(1, -10, 1, -(listY + footH + 10))
	list.Position = UDim2.new(0, 5, 0, listY)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 2
	list.CanvasSize = UDim2.new(0, 0, 0, rowH * #DATA + 8)
	list.Parent = frame

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 2)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	local function makeRow(item, order)
		local row = Instance.new("TextButton")
		row.Size = UDim2.new(1, -4, 0, rowH)
		row.BackgroundColor3 = C_ROW
		row.BorderSizePixel = 0
		row.Text = ""
		row.AutoButtonColor = false
		row.LayoutOrder = order
		row.Parent = list
		corner(row, 4)

		local box = Instance.new("Frame")
		box.Size = UDim2.new(0, rowH - 8, 0, rowH - 8)
		box.Position = UDim2.new(0, 5, 0.5, -(rowH - 8) / 2)
		box.BackgroundColor3 = Color3.fromRGB(62, 63, 74)
		box.BorderSizePixel = 0
		box.Parent = row
		corner(box, 3)

		local tick = Instance.new("TextLabel")
		tick.Size = UDim2.new(1, 0, 1, 0)
		tick.BackgroundTransparency = 1
		tick.Font = Enum.Font.GothamBold
		tick.TextSize = fs - 2
		tick.TextColor3 = Color3.fromRGB(10, 30, 15)
		tick.Text = "✓"
		tick.Visible = false
		tick.Parent = box

		local label = Instance.new("TextLabel")
		label.Size = UDim2.new(1, -rowH - 34, 1, 0)
		label.Position = UDim2.new(0, rowH - 1, 0, 0)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamMedium
		label.TextSize = fs - 1
		label.TextColor3 = C_TEXT
		label.TextXAlignment = Enum.TextXAlignment.Left
		label.Text = item.cn .. " ·" .. item.kind
		label.Parent = row

		local status = Instance.new("TextLabel")
		status.Size = UDim2.new(0, 28, 1, 0)
		status.Position = UDim2.new(1, -30, 0, 0)
		status.BackgroundTransparency = 1
		status.Font = Enum.Font.Code
		status.TextSize = fs - 1
		status.TextColor3 = C_DIM
		status.TextXAlignment = Enum.TextXAlignment.Right
		status.Text = "0"
		status.Parent = row

		local function refresh()
			local on = state.selected[item.en] and true or false
			if on then
				box.BackgroundColor3 = C_GREEN
				tick.Visible = true
				label.TextColor3 = C_TEXT
				row.BackgroundColor3 = C_ROW_ON
			else
				box.BackgroundColor3 = Color3.fromRGB(62, 63, 74)
				tick.Visible = false
				label.TextColor3 = C_DIM
				row.BackgroundColor3 = C_ROW
			end
			local n = state.counts[item.en] or 0
			status.Text = tostring(n)
			status.TextColor3 = n > 0 and C_GREEN or C_DIM
		end

		row.MouseButton1Click:Connect(function()
			state.selected[item.en] = not state.selected[item.en]
			refresh()
		end)

		refresh()
		return { refresh = refresh }
	end

	for i, item in ipairs(DATA) do
		UI.rows[item.en] = makeRow(item, i)
	end

	local foot = Instance.new("TextLabel")
	foot.Size = UDim2.new(1, -10, 0, footH)
	foot.Position = UDim2.new(0, 5, 1, -footH - 4)
	foot.BackgroundTransparency = 1
	foot.Font = Enum.Font.Gotham
	foot.TextSize = fs - 2
	foot.TextColor3 = C_DIM
	foot.TextXAlignment = Enum.TextXAlignment.Left
	foot.Text = "关闭中"
	foot.Parent = frame
	UI.foot = foot

	noneBtn.MouseButton1Click:Connect(function()
		for _, item in ipairs(DATA) do
			state.selected[item.en] = false
			if UI.rows[item.en] then UI.rows[item.en].refresh() end
		end
	end)

	sellBtn.MouseButton1Click:Connect(function()
		state.enabled = not state.enabled
		sellBtn.Text = state.enabled and "出售:开" or "出售:关"
		sellBtn.BackgroundColor3 = state.enabled and C_ORANGE or C_ROW
		UI.dot.BackgroundColor3 = state.enabled and C_GREEN or C_DIM
		setFoot(state.enabled and "自动出售已开（只卖勾选的）" or "自动出售已关",
			state.enabled and C_GREEN or C_DIM)
	end)

	local collapsed = false
	local fullH = H
	local dragging, dragStart, startPos, moved = false, nil, nil, false
	bar.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			moved = false
			dragStart = i.Position
			startPos = frame.Position
		end
	end)
	bar.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	UIS.InputChanged:Connect(function(i)
		if dragging and (i.UserInputType == Enum.UserInputType.MouseMovement or i.UserInputType == Enum.UserInputType.Touch) then
			local d = i.Position - dragStart
			if math.abs(d.X) > 6 or math.abs(d.Y) > 6 then moved = true end
			if moved then
				frame.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + d.X, startPos.Y.Scale, startPos.Y.Offset + d.Y)
			end
		end
	end)

	bar.MouseButton1Click:Connect(function()
		if moved then
			moved = false
			return
		end
		collapsed = not collapsed
		frame.Size = UDim2.new(0, W, 0, collapsed and barH or fullH)
		list.Visible = not collapsed
		tools.Visible = not collapsed
		foot.Visible = not collapsed
	end)

	return true
end

local function sellLoop()
	while true do
		task.wait(1.0)
		if state.enabled then
			for _, item in ipairs(DATA) do
				if state.selected[item.en] then
					local pets = collectPets(item.en)
					for i = 1, math.min(#pets, CONFIG.PER_ROUND) do
						if not state.enabled then break end
						sellPet(pets[i], item)
						state.sold = state.sold
						setFoot("已卖 " .. state.sold .. " 只 · " .. item.cn, C_GREEN)
						task.wait(CONFIG.GAP)
					end
					if not state.enabled then break end
				end
			end
		end
	end
end

local api = {}

function api:Stop()
	state.enabled = false
	if UI.dot then UI.dot.BackgroundColor3 = C_DIM end
	print("[出售] 已停止，共卖 " .. state.sold .. " 只")
end

function api:Start()
	state.enabled = true
	if UI.dot then UI.dot.BackgroundColor3 = C_GREEN end
end

function api:Scale(v)
	v = tonumber(v)
	if not v or not UI.frame then return end
	local s = Instance.new("UIScale")
	s.Scale = math.clamp(v, 0.5, 2)
	s.Parent = UI.frame
end

_G.Sell = api

buildUI()
state.counts = scanCounts()
refreshAll()
setFoot("就绪 · 宠物/光环双通道（默认关闭）", C_DIM)

task.spawn(function()
	while true do
		task.wait(CONFIG.SCAN_EVERY)
		local ok, c = pcall(scanCounts)
		if ok then
			state.counts = c
			pcall(refreshAll)
		end
	end
end)

task.spawn(sellLoop)
print("[出售] 面板已加载（默认关闭）")
