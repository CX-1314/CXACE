local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local UIS = game:GetService("UserInputService")
local LP = Players.LocalPlayer

local NEED = 5

local DATA = {
	{ cn = "棉花糖鼠",   en = "Marshmallow Mouse",   kind = "宠物" },
	{ cn = "糖分狂欢",   en = "Sugar Rush",          kind = "光环", remote = "evolvePowerUpEvent", action = "evolvePowerUp", inst = true },
	{ cn = "糖霜饼干狐", en = "Frosted Cookie Fox",  kind = "宠物" },
	{ cn = "极地鸮",     en = "Polar Owl",           kind = "宠物" },
	{ cn = "冰封光环",   en = "Frozen Halo",         kind = "光环", remote = "evolvePowerUpEvent", action = "evolvePowerUp", inst = true },
	{ cn = "冰川翼龙",   en = "Glacier Wyrm",        kind = "宠物" },
	{ cn = "暗影公羊",   en = "Shadow Ram",          kind = "宠物" },
	{ cn = "诅咒锁链",   en = "Cursed Chains",       kind = "光环", remote = "evolvePowerUpEvent", action = "evolvePowerUp", inst = true },
	{ cn = "链牙飞龙",   en = "Chainfang Wyvern",    kind = "宠物" },
	{ cn = "星界星狮",   en = "Astral Starlion",     kind = "宠物" },
	{ cn = "天界升华",   en = "Celestial Ascension", kind = "光环", remote = "evolvePowerUpEvent", action = "evolvePowerUp", inst = true },
	{ cn = "凛冬炽天使", en = "Winter Seraph",       kind = "宠物" },
	{ cn = "发条雄鹿",   en = "Wind-Up Stag",        kind = "宠物" },
	{ cn = "薄荷巡游",   en = "Peppermint Parade",   kind = "光环", remote = "evolvePowerUpEvent", action = "evolvePowerUp", inst = true },
	{ cn = "薄荷狮鹫",   en = "Peppermint Griffin",  kind = "宠物" },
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

local state = { counts = {}, nameMap = {}, running = true, selected = {}, busy = false }
local UI = { rows = {} }

local function corner(o, r)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end

local function scanCounts()
	local c = {}
	local map = state.nameMap or {}
	for _, key in ipairs({ "petsFolder", "powerUpsFolder" }) do
		local f = LP:FindFirstChild(key)
		if f then
			for _, q in ipairs(f:GetChildren()) do
				if q:IsA("Folder") then
					for _, pet in ipairs(q:GetChildren()) do
						local e = pet:FindFirstChild("evolved")
						if not (e and e:IsA("BoolValue") and e.Value) then
							local n = pet.Name
							c[n] = (c[n] or 0) + 1
							map[string.lower(n)] = n
						end
					end
				end
			end
		end
	end
	state.nameMap = map
	return c
end

local function nm(s)
	local m = state.nameMap
	return (m and m[string.lower(s)]) or s
end

local function findInst(name)
	for _, key in ipairs({ "petsFolder", "powerUpsFolder" }) do
		local f = LP:FindFirstChild(key)
		if f then
			for _, q in ipairs(f:GetChildren()) do
				if q:IsA("Folder") then
					for _, p in ipairs(q:GetChildren()) do
						if string.lower(p.Name) == string.lower(name) then
							local e = p:FindFirstChild("evolved")
							if not (e and e:IsA("BoolValue") and e.Value) then
								return p
							end
						end
					end
				end
			end
		end
	end
	return nil
end

local function getRemote(name)
	local re = RS:FindFirstChild("rEvents")
	if not re then return nil end
	local ev = re:FindFirstChild(name)
	if ev then return ev end
	for _, o in ipairs(re:GetChildren()) do
		if o:IsA("RemoteEvent") and o.Name:lower():find("evolve") then return o end
	end
	return nil
end

local function fire(name, item)
	local remoteName = (item and item.remote) or "petEvolveEvent"
	local action = (item and item.action) or "evolvePet"
	local ev = getRemote(remoteName)
	if not ev then
		print("[进化] 找不到 " .. remoteName)
		return false
	end
	local arg = name
	if item and item.inst then
		local inst = findInst(name)
		if not inst then
			print("[进化] 找不到实例 " .. name)
			return false
		end
		arg = inst
	end
	local ok = pcall(function() ev:FireServer(action, arg) end)
	print(("[进化] %s -> %s:%s%s"):format(name, ev.Name, action,
		(item and item.inst) and "(实例)" or ""))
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
	local H = math.clamp(math.floor(vs.Y * 0.66), 280, 470)
	local rowH = math.clamp(math.floor(vs.Y * 0.046), 18, 26)
	local fs = math.clamp(rowH - 7, 9, 14)

	local sg = Instance.new("ScreenGui")
	sg.Name = "EvolveUI"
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
	if not sg.Parent then
		print("[进化] 界面挂不上")
		return false
	end

	local frame = Instance.new("Frame")
	frame.Size = UDim2.new(0, W, 0, H)
	frame.Position = UDim2.new(0.02, 0, 0.08, 0)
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
	bar.Text = "  进化"
	bar.Font = Enum.Font.GothamBold
	bar.TextSize = fs + 1
	bar.TextColor3 = C_TEXT
	bar.TextXAlignment = Enum.TextXAlignment.Left
	bar.Parent = frame

	local dot = Instance.new("Frame")
	dot.Size = UDim2.new(0, 7, 0, 7)
	dot.Position = UDim2.new(1, -12, 0.5, -3)
	dot.BackgroundColor3 = C_GREEN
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

	local bw = math.max(32, math.floor(W * 0.2))
	local allBtn = mk("全选", 0, bw)
	local noneBtn = mk("清空", bw + 4, bw)
	local runBtn = mk("进化:开", (bw + 4) * 2, math.floor(W * 0.36), C_ORANGE)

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
			local n = state.counts[nm(item.en)] or 0
			num.Text = tostring(n)
			if n >= NEED then
				num.TextColor3 = C_GREEN
			elseif n > 0 then
				num.TextColor3 = C_YELLOW
			else
				num.TextColor3 = C_DIM
			end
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
	foot.Text = "勾选要进化的，未勾选不动"
	foot.Parent = frame
	UI.foot = foot

	allBtn.MouseButton1Click:Connect(function()
		for _, item in ipairs(DATA) do
			state.selected[item.en] = true
			if UI.rows[item.en] then UI.rows[item.en].refresh() end
		end
	end)

	noneBtn.MouseButton1Click:Connect(function()
		for _, item in ipairs(DATA) do
			state.selected[item.en] = false
			if UI.rows[item.en] then UI.rows[item.en].refresh() end
		end
	end)

	runBtn.MouseButton1Click:Connect(function()
		state.running = not state.running
		runBtn.Text = state.running and "进化:开" or "进化:关"
		runBtn.BackgroundColor3 = state.running and C_ORANGE or C_ROW
		UI.dot.BackgroundColor3 = state.running and C_GREEN or C_DIM
		setFoot(state.running and "运行中（只进化勾选的）" or "已关闭", state.running and C_GREEN or C_DIM)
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

local function autoLoop()
	local fails = 0
	while true do
		local okScan, c = pcall(scanCounts)
		if okScan then
			state.counts = c
			pcall(refreshAll)
		end
		local did = false
		if state.running and not state.busy then
			for _, item in ipairs(DATA) do
				local key = nm(item.en)
				local n = state.counts[key] or 0
				if state.running and state.selected[item.en] and n >= NEED then
					state.busy = true
					fire(key, item)
					task.wait(1.5)
					local c2 = scanCounts()
					state.counts = c2
					pcall(refreshAll)
					local n2 = c2[key] or 0
					print(("[进化] %s  %d -> %d"):format(item.cn, n, n2))
					if n2 < n then
						fails = 0
						setFoot(("%s 成功 %d→%d"):format(item.cn, n, n2), C_GREEN)
					else
						fails = fails + 1
						local w = math.min(20, 3 * fails)
						print("[进化] " .. item.cn .. " 未生效，等 " .. w .. " 秒")
						setFoot(("冷却 %ds（%s %d）"):format(w, item.cn, n), C_YELLOW)
						task.wait(w)
					end
					state.busy = false
					did = true
					break
				end
			end
		end
		if not did then
			task.wait(1)
		end
	end
end

local api = {}
function api:Stop()
	state.running = false
end
function api:Start()
	state.running = true
end
function api:Scale(v)
	v = tonumber(v)
	if not v or not UI.frame then return end
	local s = Instance.new("UIScale")
	s.Scale = math.clamp(v, 0.5, 2)
	s.Parent = UI.frame
end
_G.Evo = api

buildUI()
for _, item in ipairs(DATA) do state.selected[item.en] = true end
state.counts = scanCounts()
refreshAll()
task.spawn(autoLoop)
print("[进化] 面板已加载 · 默认全选并运行")
