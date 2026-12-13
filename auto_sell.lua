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
						if p.Name == name then
							local e = p:FindFirstChild("evolved")
							if not (e and e:IsA("BoolValue") and e.Value == true) then
								out[#out + 1] = p
							end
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

local function buildSellArgs(tpl, pet)
	local args = {}
	local origin = tpl.origin
	local opid = origin and origin:GetAttribute("ProfileId")
	local pid = pet:GetAttribute("ProfileId")
	for i, a in ipairs(tpl.args) do
		if typeof(a) == "Instance" then
			args[i] = pet
		elseif typeof(a) == "string" then
			if opid and pid and a == opid then
				args[i] = pid
			elseif origin and a == origin.Name then
				args[i] = pet.Name
			else
				args[i] = a
			end
		else
			args[i] = a
		end
	end
	return args
end

local function sellPet(pet)
	local tpl = state.tpl
	if not tpl then return false end
	local re = RS:FindFirstChild("rEvents")
	local r = tpl.remote
	if (not r or not r.Parent) and re and tpl.remoteName then
		r = re:FindFirstChild(tpl.remoteName)
	end
	if not r or not r.Parent then return false end
	local args
	if tpl.action then
		args = { tpl.action, pet }
	else
		args = buildSellArgs(tpl, pet)
	end
	local ok = pcall(function() r[tpl.method](r, unpack(args)) end)
	if ok then state.sold = state.sold + 1 end
	return ok
end

local KNOWN = { remote = "sellPetEvent", method = "FireServer", action = "sellPet" }

local function applyKnownPath()
	local re = RS:FindFirstChild("rEvents")
	local r = re and re:FindFirstChild(KNOWN.remote)
	if not r then return false end
	state.tpl = { remote = r, remoteName = KNOWN.remote, method = KNOWN.method, action = KNOWN.action }
	print("[出售] 已内置路径 " .. KNOWN.remote .. " : " .. KNOWN.method .. " (\"" .. KNOWN.action .. "\", 宠物)")
	return true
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
	local W = 384
	local ITEM_H = 46
	local visibleRows = math.min(#DATA, 8)
	local H = 40 + visibleRows * (ITEM_H + 3) + 58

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
	frame.Position = UDim2.new(0, 24, 0, 160)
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
	title.Text = "自动出售 · 只卖勾选的"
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
	ball.Text = "出售"
	ball.Font = Enum.Font.GothamBold
	ball.TextSize = 14
	ball.TextColor3 = C_TEXT
	ball.BackgroundColor3 = Color3.fromRGB(226, 120, 90)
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
			status.TextColor3 = n > 0 and C_YELLOW or C_DIM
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
	foot.Text = "就绪"
	foot.Parent = frame
	UI.foot = foot

	local toggleBtn = Instance.new("TextButton")
	toggleBtn.Text = state.enabled and "自动出售：开" or "自动出售：关"
	toggleBtn.Font = Enum.Font.GothamBold
	toggleBtn.TextSize = 13
	toggleBtn.TextColor3 = C_TEXT
	toggleBtn.BackgroundColor3 = state.enabled and Color3.fromRGB(48, 176, 110) or Color3.fromRGB(60, 64, 80)
	toggleBtn.BorderSizePixel = 0
	toggleBtn.Position = UDim2.new(0, 12, 1, -34)
	toggleBtn.Size = UDim2.new(1, -24, 0, 28)
	toggleBtn.Parent = frame
	corner(toggleBtn, 8)

	toggleBtn.MouseButton1Click:Connect(function()
		state.enabled = not state.enabled
		toggleBtn.Text = state.enabled and "自动出售：开" or "自动出售：关"
		toggleBtn.BackgroundColor3 = state.enabled and Color3.fromRGB(48, 176, 110)
			or Color3.fromRGB(60, 64, 80)
		if UI.dot then
			UI.dot.BackgroundColor3 = state.enabled and C_GREEN or C_DIM
		end
		setFoot(state.enabled and "自动出售已开（只卖勾选的）" or "自动出售已关",
			state.enabled and C_GREEN or C_DIM)
	end)

	close.MouseButton1Click:Connect(function()
		state.enabled = false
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

local function sellLoop()
	while true do
		task.wait(1.0)
		if state.enabled and state.tpl then
			for _, item in ipairs(DATA) do
				if state.selected[item.en] then
					local pets = collectPets(item.en)
					for i = 1, math.min(#pets, CONFIG.PER_ROUND) do
						if not state.enabled then break end
						sellPet(pets[i])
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
	if not state.tpl then print("[出售] 还没有录制模板") return end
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
local okKnown = applyKnownPath()
state.counts = scanCounts()
refreshAll()
if okKnown then
	setFoot("就绪 · sellPetEvent（默认关闭）", C_DIM)
else
	setFoot("未找到 sellPetEvent，出售不可用", C_YELLOW)
end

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
