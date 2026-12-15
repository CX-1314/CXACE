local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local DATA = {
	{ cn = "黑曜石引体向上皮肤", en = "ObsidianPullUp" },
	{ cn = "玩具士兵跑步机皮肤", en = "ToySoldierTreadmill" },
	{ cn = "永冻杠铃皮肤",       en = "PermafrostBarbell" },
	{ cn = "曲奇碎哑铃皮肤",     en = "CookieCrunchDumbbell" },
	{ cn = "天界卧推皮肤",       en = "CelestialBenchPress" },
}

local C_BG     = Color3.fromRGB(16, 17, 22)
local C_ROW    = Color3.fromRGB(32, 33, 42)
local C_ROW_ON = Color3.fromRGB(40, 44, 54)
local C_TEXT   = Color3.fromRGB(232, 233, 240)
local C_DIM    = Color3.fromRGB(130, 132, 145)
local C_GREEN  = Color3.fromRGB(88, 205, 120)
local C_YELLOW = Color3.fromRGB(225, 195, 120)

local state = { counts = {}, selected = {}, enabled = false, sold = 0, dragging = false }
local UI = { rows = {} }

local function corner(o, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end

local function norm(s)
	return string.lower(s):gsub("[%s%-_]", "")
end

local function getRemote()
	local re = RS:FindFirstChild("rEvents")
	if not re then return nil end
	return re:FindFirstChild("machineSkinRemote")
end

local LOOKUP = {}
for _, item in ipairs(DATA) do
	LOOKUP[norm(item.en)] = item.en
	LOOKUP[norm(item.cn)] = item.en
end

local function scanCounts()
	local counts = {}
	for _, item in ipairs(DATA) do counts[item.en] = 0 end
	for _, d in ipairs(LP:GetDescendants()) do
		local key = LOOKUP[norm(d.Name)]
		if key then
			if d:IsA("IntValue") or d:IsA("NumberValue") then
				counts[key] = counts[key] + (tonumber(d.Value) or 0)
			else
				counts[key] = counts[key] + 1
			end
		end
	end
	return counts
end

local function sellGear(name)
	local r = getRemote()
	if not r then
		print("[器材出售] 找不到 machineSkinRemote")
		return false
	end
	local ok, res
	if r:IsA("RemoteFunction") then
		ok, res = pcall(function() return r:InvokeServer("sell", name) end)
	else
		ok = pcall(function() r:FireServer("sell", name) end)
	end
	if ok then
		state.sold = state.sold + 1
		print("[器材出售] sell " .. name .. " -> " .. tostring(res))
	end
	return ok
end

local function setFoot(text, color)
	if UI.foot then
		UI.foot.Text = text
		UI.foot.TextColor3 = color or C_DIM
	end
end

local function refreshAll()
	for _, item in ipairs(DATA) do
		local row = UI.rows[item.en]
		if row then row.refresh() end
	end
end

local function buildUI()
	local vs = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	local W = math.clamp(math.floor(vs.X * 0.42), 210, 360)
	local H = math.clamp(math.floor(vs.Y * 0.42), 200, 340)
	local rowH = math.clamp(math.floor(vs.Y * 0.046), 18, 26)
	local fs = math.clamp(rowH - 7, 9, 14)

	local sg = Instance.new("ScreenGui")
	sg.Name = "GearSellUI"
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
	if sg.Parent == nil then sg.Parent = LP:WaitForChild("PlayerGui") end
	if not sg.Parent then return false end

	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(0, W, 0, H)
	frame.Position = UDim2.new(0.02, 0, 0.76, 0)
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
	bar.Text = "  器材出售"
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

	local toolsY = barH + 2
	local toolH = rowH
	local tools = Instance.new("Frame")
	tools.Size = UDim2.new(1, -10, 0, toolH)
	tools.Position = UDim2.new(0, 5, 0, toolsY)
	tools.BackgroundTransparency = 1
	tools.Parent = frame

	local function mk(text, x, w, color)
		local b = Instance.new("TextButton")
		b.Size = UDim2.new(0, w, 1, 0)
		b.Position = UDim2.new(0, x, 0, 0)
		b.BackgroundColor3 = color or C_ROW
		b.BorderSizePixel = 0
		b.Font = Enum.Font.GothamMedium
		b.TextSize = fs - 1
		b.TextColor3 = C_TEXT
		b.Text = text
		b.Parent = tools
		corner(b, 4)
		return b
	end

	local bw = math.max(34, math.floor(W * 0.22))
	local allBtn = mk("全选", 0, bw)
	local noneBtn = mk("清空", bw + 4, bw)
	local sellBtn = mk("出售:关", (bw + 4) * 2, math.floor(W * 0.36), C_ROW)

	local listY = toolsY + toolH + 4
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

	for i, item in ipairs(DATA) do
		local row = Instance.new("TextButton")
		row.Size = UDim2.new(1, -4, 0, rowH)
		row.BackgroundColor3 = C_ROW
		row.BorderSizePixel = 0
		row.Text = ""
		row.AutoButtonColor = false
		row.LayoutOrder = i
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
		label.Text = item.cn
		label.Parent = row

		local num = Instance.new("TextLabel")
		num.Size = UDim2.new(0, 28, 1, 0)
		num.Position = UDim2.new(1, -30, 0, 0)
		num.BackgroundTransparency = 1
		num.Font = Enum.Font.Code
		num.TextSize = fs - 1
		num.TextColor3 = C_DIM
		num.TextXAlignment = Enum.TextXAlignment.Right
		num.Text = "0"
		num.Parent = row

		local function refresh()
			local on = state.selected[item.en] and true or false
			box.BackgroundColor3 = on and C_GREEN or Color3.fromRGB(62, 63, 74)
			tick.Visible = on
			row.BackgroundColor3 = on and C_ROW_ON or C_ROW
			label.TextColor3 = on and C_TEXT or C_DIM
			local n = state.counts[item.en] or 0
			num.Text = tostring(n)
			num.TextColor3 = n > 0 and C_GREEN or C_DIM
		end

		row.MouseButton1Click:Connect(function()
			state.selected[item.en] = not state.selected[item.en]
			refresh()
		end)

		refresh()
		UI.rows[item.en] = { refresh = refresh }
	end

	local foot = Instance.new("TextLabel")
	foot.Size = UDim2.new(1, -10, 0, footH)
	foot.Position = UDim2.new(0, 5, 1, -footH - 4)
	foot.BackgroundTransparency = 1
	foot.Font = Enum.Font.Gotham
	foot.TextSize = fs - 2
	foot.TextColor3 = C_DIM
	foot.TextXAlignment = Enum.TextXAlignment.Left
	foot.Text = "勾选要卖的，未勾选不动"
	foot.Parent = frame
	UI.foot = foot

	allBtn.MouseButton1Click:Connect(function()
		for _, item in ipairs(DATA) do state.selected[item.en] = true end
		refreshAll()
	end)
	noneBtn.MouseButton1Click:Connect(function()
		for _, item in ipairs(DATA) do state.selected[item.en] = false end
		refreshAll()
	end)

	sellBtn.MouseButton1Click:Connect(function()
		state.enabled = not state.enabled
		sellBtn.Text = state.enabled and "出售:开" or "出售:关"
		sellBtn.BackgroundColor3 = state.enabled and Color3.fromRGB(255, 176, 80) or C_ROW
		UI.dot.BackgroundColor3 = state.enabled and C_GREEN or C_DIM
		setFoot(state.enabled and "自动出售已开（只卖勾选的）" or "自动出售已关",
			state.enabled and C_GREEN or C_DIM)
	end)

	local dragging, dragStart, startPos, moved = false, nil, nil, false
	bar.InputBegan:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			state.dragging = true
			moved = false
			dragStart = i.Position
			startPos = frame.Position
		end
	end)
	bar.InputEnded:Connect(function(i)
		if i.UserInputType == Enum.UserInputType.MouseButton1 or i.UserInputType == Enum.UserInputType.Touch then
			dragging = false
			state.dragging = false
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

	local collapsed = false
	local fullH = H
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
		if state.enabled then
			for _, item in ipairs(DATA) do
				if state.enabled and state.selected[item.en] then
					local t0 = os.clock()
					sellGear(item.en)
					local dt = os.clock() - t0
					local wait = 0.5 - dt
					if wait > 0 then task.wait(wait) end
				end
			end
			task.wait(0.05)
		else
			task.wait(0.3)
		end
	end
end

local function scanLoop()
	while true do
		task.wait(5)
		if not state.dragging then
			local ok, c = pcall(scanCounts)
			if ok then
				state.counts = c
				pcall(refreshAll)
			end
		end
	end
end

buildUI()
state.counts = scanCounts()
refreshAll()
task.spawn(sellLoop)
task.spawn(scanLoop)
print("[器材出售] 面板已加载 · 5 种器材 · 中文显示")
