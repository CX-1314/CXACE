local WINDUI_URL = "https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"
local DIAG_FILE = "icediag.txt"

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local lp = Players.LocalPlayer
local Remotes = RS:WaitForChild("Remotes")

local WindUI = loadstring(game:HttpGet(WINDUI_URL))()

local lines = {}
local function log(s)
    lines[#lines + 1] = os.date("%H:%M:%S") .. " " .. tostring(s)
    while #lines > 300 do table.remove(lines, 1) end
    pcall(writefile, DIAG_FILE, table.concat(lines, "\n"))
    print(tostring(s))
end

local S = { esp = false, killRangeOn = false, killSel = false, killRange = 100, targets = {} }

local Sonar = require(RS:WaitForChild("Sonar"))
local PlayerWrapper = Sonar("PlayerWrapper")

local CharacterData
do
    local ok, m = pcall(function() return Sonar("CharacterData") end)
    if ok and type(m) == "table" then CharacterData = m end
end

local function getChar()
    local ok, w = pcall(function() return PlayerWrapper:GetClient() end)
    if not ok or not w then return end
    local ch = w:GetCurrentCharacter()
    if not ch then return end
    return ch, ch.Root, ch.Model
end

local function posOf(inst)
    if inst:IsA("Model") then
        local ok, cf = pcall(function() return inst:GetPivot() end)
        if ok then return cf.Position end
    elseif inst:IsA("BasePart") then
        return inst.Position
    end
end

task.spawn(function()
    local killLog = 0
    while true do
        task.wait(0.5)
        if S.killRangeOn or S.killSel then
            local list, seen = {}, {}
            local function add(model)
                if model and not seen[model] then
                    seen[model] = true
                    list[#list + 1] = model
                end
            end

            local ch, root = getChar()
            if S.killRangeOn and root then
                local range = S.killRange or 100
                for _, p in ipairs(Players:GetPlayers()) do
                    if p ~= lp and p.Character then
                        local model = p.Character
                        local part = model:FindFirstChild("HumanoidRootPart")
                            or model.PrimaryPart
                            or model:FindFirstChildWhichIsA("BasePart")
                        if part then
                            local d = (part.Position - root.Position).Magnitude
                            if d <= range then add(model) end
                        end
                    end
                end
            end

            local selN, selFound, selMissing = 0, 0, 0
            if S.killSel then
                for _, p in ipairs(Players:GetPlayers()) do
                    if p ~= lp and S.targets[p.Name] then
                        selN = selN + 1
                        if p.Character then
                            add(p.Character)
                            selFound = selFound + 1
                        else
                            selMissing = selMissing + 1
                        end
                    end
                end
            end

            local due = os.clock() - killLog > 1
            if due then
                killLog = os.clock()
                log(("KILL rangeOn=%s sel=%s selN=%d found=%d missing=%d fire=%d"):format(
                    tostring(S.killRangeOn), tostring(S.killSel), selN, selFound, selMissing, #list))
            end

            if #list > 0 then
                local dmg = Remotes:FindFirstChild("CharactersDamageRemote")
                if dmg then
                    local ok = pcall(function() dmg:FireServer(list, false) end)
                    if due then
                        log(("KILL fire n=%d ok=%s"):format(#list, tostring(ok)))
                    end
                end
            end
        end
    end
end)

local espObjects = {}

local function clearESP(model)
    local e = espObjects[model]
    if e then
        pcall(function() if e.hl then e.hl:Destroy() end end)
        pcall(function() if e.gui then e.gui:Destroy() end end)
        espObjects[model] = nil
    end
end

local function clearAllESP()
    local names = {}
    for m in pairs(espObjects) do names[#names + 1] = m end
    for _, m in ipairs(names) do clearESP(m) end
end

local function updateESP()
    local alive = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= lp and p.Character then
            local model = p.Character
            if model.Parent then
                alive[model] = true
                local e = espObjects[model]
                if not e then
                    local hl = Instance.new("Highlight")
                    hl.Name = "IceESP"
                    hl.Adornee = model
                    hl.FillColor = Color3.fromRGB(255, 0, 0)
                    hl.OutlineColor = Color3.fromRGB(255, 70, 70)
                    hl.FillTransparency = 0.45
                    hl.OutlineTransparency = 0
                    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    hl.Parent = model

                    local part = model.PrimaryPart
                        or model:FindFirstChild("HumanoidRootPart")
                        or model:FindFirstChildWhichIsA("BasePart")
                    local gui = Instance.new("BillboardGui")
                    gui.Name = "IceESPGui"
                    gui.Adornee = part
                    gui.AlwaysOnTop = true
                    gui.Size = UDim2.new(0, 150, 0, 34)
                    gui.StudsOffset = Vector3.new(0, 5, 0)
                    gui.MaxDistance = 100000
                    gui.Parent = part or model

                    local lbl = Instance.new("TextLabel")
                    lbl.Size = UDim2.new(1, 0, 1, 0)
                    lbl.BackgroundTransparency = 1
                    lbl.Font = Enum.Font.GothamBold
                    lbl.TextSize = 15
                    lbl.TextColor3 = Color3.fromRGB(255, 90, 90)
                    lbl.TextStrokeTransparency = 0
                    lbl.Text = p.Name
                    lbl.Parent = gui

                    e = { hl = hl, gui = gui, label = lbl }
                    espObjects[model] = e
                end

                local hp, maxhp = nil, nil
                pcall(function()
                    local cd = CharacterData and CharacterData:GetDataClassFromModel(model)
                    if cd then
                        hp = cd:GetWithModifiers("Health")
                        maxhp = cd:GetWithModifiers("MaxHealth")
                    end
                end)
                local e2 = espObjects[model]
                if e2 and e2.label and hp and maxhp and maxhp > 0 then
                    e2.label.Text = ("%s  %.0f/%.0f (%.0f%%)"):format(
                        p.Name, hp, maxhp, hp / maxhp * 100)
                end
            end
        end
    end
    local drop = {}
    for m in pairs(espObjects) do
        if not alive[m] then drop[#drop + 1] = m end
    end
    for _, m in ipairs(drop) do clearESP(m) end
end

task.spawn(function()
    while true do
        task.wait(0.25)
        if S.esp then
            local ok, err = pcall(updateESP)
            if not ok then log("ESP ERR: " .. tostring(err)) end
        elseif next(espObjects) then
            clearAllESP()
        end
    end
end)

local Window = WindUI:CreateWindow({
    Title = "冰美式", Icon = "snowflake", Author = "冰", Folder = "冰美式",
    Size = UDim2.fromOffset(540, 460), Transparent = true, Theme = "Dark",
    SideBarWidth = 180, HasOutline = false,
})

local TabESP = Window:Tab({ Title = "透视", Icon = "eye" })
TabESP:Toggle({
    Title = "玩家透视",
    Desc = "其他玩家红色高亮（穿墙可见）+ 血量显示",
    Default = false, Callback = function(v) S.esp = v end,
})

local function currentPlayerNames()
    local names = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= lp then names[#names + 1] = p.Name end
    end
    return names
end

local TabKill = Window:Tab({ Title = "战斗", Icon = "skull" })
TabKill:Section({ Title = "范围击杀" })
TabKill:Slider({
    Title = "击杀范围（格）",
    Desc = "2 - 300",
    Value = { Min = 2, Max = 300, Default = 100 },
    Step = 1,
    Callback = function(v) S.killRange = tonumber(v) or 100 end,
})
TabKill:Toggle({
    Title = "范围击杀",
    Desc = "击杀范围内所有玩家",
    Default = false,
    Callback = function(v) S.killRangeOn = v end,
})

TabKill:Section({ Title = "指定击杀（多选）" })
local targetDropdown
targetDropdown = TabKill:Dropdown({
    Title = "选择玩家",
    Desc = "可多选；选完打开下面的开关",
    Values = currentPlayerNames(),
    Multi = true,
    AllowNone = true,
    Callback = function(v)
        S.targets = {}
        if type(v) == "table" then
            for _, name in ipairs(v) do S.targets[tostring(name)] = true end
        end
        local names = {}
        for n in pairs(S.targets) do names[#names + 1] = n end
        log("TARGETS " .. table.concat(names, ","))
    end,
})
TabKill:Toggle({
    Title = "开始指定击杀",
    Default = false,
    Callback = function(v) S.killSel = v end,
})
TabKill:Button({
    Title = "刷新玩家列表",
    Callback = function()
        local names = currentPlayerNames()
        pcall(function() targetDropdown:Refresh(names) end)
        log("REFRESH " .. #names .. " players")
    end,
})

log("LOADED 冰美式")
WindUI:Notify({ Title = "冰美式", Content = "加载完成", Duration = 3 })