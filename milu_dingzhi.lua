local TITLE = "迷路"

local WINDUI_URL = "https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"
local DIAG_FILE = "icediag.txt"
local EAT_AT = 0.85
local DRINK_AT = 0.70

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local lp = Players.LocalPlayer
local Remotes = RS:WaitForChild("Remotes")

local WindUI = loadstring(game:HttpGet(WINDUI_URL))()

local lines = {}
local function log(s)
    lines[#lines + 1] = os.date("%H:%M:%S") .. " " .. tostring(s)
    while #lines > 300 do table.remove(lines, 1) end
    pcall(writefile, DIAG_FILE, table.concat(lines, "\n"))
    print("[冰定制] " .. tostring(s))
end

local S = {
    afk = false, tp = false, shroom = false, token = false,
    killRangeOn = false, killSel = false,
    killRange = 100, targets = {},
    esp = false, evolve = false, elderIndex = 1,
}

local Sonar = require(RS:WaitForChild("Sonar"))
local PlayerWrapper = Sonar("PlayerWrapper")

local function getChar()
    local ok, w = pcall(function() return PlayerWrapper:GetClient() end)
    if not ok or not w then return end
    local ch = w:GetCurrentCharacter()
    if not ch then return end
    return ch, ch.Root, ch.Model
end

local function vital(ch)
    local cd = ch.CharacterData
    local hmax = cd and cd:GetWithModifiers("Appetite") or 0
    local tmax = cd and cd:GetWithModifiers("ThirstAppetite") or 0
    local h = ch.Slot and ch.Slot.Food and ch.Slot.Food.Value or 0
    local t = ch.Slot and ch.Slot.Water and ch.Slot.Water.Value or 0
    return (hmax > 0 and h / hmax or 0), (tmax > 0 and t / tmax or 0)
end

local function flatDir(from, to)
    local d = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
    if d.Magnitude < 0.1 then return nil end
    return d.Unit
end

local function rotateY(v, ang)
    local c, s = math.cos(ang), math.sin(ang)
    return Vector3.new(v.X * c - v.Z * s, 0, v.X * s + v.Z * c)
end

local function stopWalk(ch)
    if ch then ch.AutoMoveDirection = nil end
end

local SATIATED = {
    HarvestFeast = true, ["Shadow Grass"] = true,
    ["Herbivore Carcass"] = true, ["Geovore Carcass"] = true,
    ["Nectarvore Carcass"] = true, ["Carnivore Carcass"] = true,
    ["Omnivore Carcass"] = true, ["Plant Carcass"] = true,
    Berries = true, ["Seaweed Pods"] = true, ["Scrambled Egg"] = true,
}

local FoodData
do
    local ok = pcall(function() FoodData = Sonar("Constants").FoodData end)
    if not (ok and type(FoodData) == "table") then
        for _, d in ipairs(RS:GetDescendants()) do
            if d:IsA("ModuleScript") and d.Name == "FoodData" then
                local ok2, v = pcall(require, d)
                if ok2 and type(v) == "table" then FoodData = v; break end
            end
        end
    end
end

local DrinkableWater
do
    local ok, m = pcall(function() return Sonar("DrinkableWater") end)
    if ok and type(m) == "table" then DrinkableWater = m end
end

local LakeWater
do
    local ok, m = pcall(function() return Sonar("LakeWater") end)
    if ok and type(m) == "table" then LakeWater = m end
end

local CharacterData
do
    local ok, m = pcall(function() return Sonar("CharacterData") end)
    if ok and type(m) == "table" then CharacterData = m end
end

local function posOf(inst)
    if inst:IsA("Model") then
        local ok, cf = pcall(function() return inst:GetPivot() end)
        if ok then return cf.Position end
    elseif inst:IsA("BasePart") then
        return inst.Position
    end
end

local function isInWater(pos)
    if not LakeWater or not pos then return false end
    local ok, r = pcall(function() return LakeWater.getSwimStateAt(pos) end)
    return ok and r == true
end

local function onGround(m)
    local p = posOf(m)
    if not p then return false end
    return not isInWater(p)
end

local function isSatiated(m)
    local nm = m:GetAttribute("FoodDataName") or m.Name
    local fd = FoodData and FoodData[nm]
    if fd and fd.Ailment == "Satiated" then return true end
    return SATIATED[nm] == true
end

local function nearestTagged(tag, root, filter)
    local best, bestPos, bestD
    for _, m in ipairs(CS:GetTagged(tag)) do
        if m:IsDescendantOf(workspace) and (not filter or filter(m)) then
            local p = posOf(m)
            if p then
                local d = (p - root.Position).Magnitude
                if not bestD or d < bestD then best, bestPos, bestD = m, p, d end
            end
        end
    end
    return best, bestPos, bestD
end

local function findWater(root)
    if DrinkableWater and DrinkableWater.getWaterNearby then
        local ok, list = pcall(function() return DrinkableWater.getWaterNearby(root.Position, 400) end)
        if ok and type(list) == "table" then
            local best, bestD, bestPos
            for _, w in ipairs(list) do
                local p = w.WaterPosition
                if not p and w.Model then
                    local ok2, cf = pcall(function() return w.Model:GetPivot() end)
                    p = ok2 and cf.Position or nil
                end
                if p then
                    local d = (p - root.Position).Magnitude
                    if not bestD or d < bestD then best, bestD, bestPos = w, d, p end
                end
            end
            if best then return best.Model, bestPos, bestD end
        end
    end
    local bestM, bestMP, bestMD
    for _, m in ipairs(CS:GetTagged("DrinkableWater")) do
        if m:IsDescendantOf(workspace) then
            local p = m:GetAttribute("V3")
            if typeof(p) ~= "Vector3" then p = posOf(m) end
            if typeof(p) == "Vector3" then
                local d = (p - root.Position).Magnitude
                if not bestMD or d < bestMD then bestM, bestMD, bestMP = m, d, p end
            end
        end
    end
    return bestM, bestMP, bestMD
end

task.spawn(function()
    local nextAct, lastVital = 0, 0
    local lastDist, lastProgress = nil, os.clock()
    local detourUntil, detourSign = 0, 1
    local lastFood, lastH, eatFails = nil, nil, 0
    local blacklist = {}
    local drinking = false

    while true do
        task.wait(0.25)
        if S.afk then
            local ok, err = pcall(function()
                local ch, root = getChar()
                if not (ch and root) then
                    if os.clock() - lastVital > 3 then
                        lastVital = os.clock(); log("AFK: 没有角色")
                    end
                    return
                end
                local h, t = vital(ch)
                if os.clock() - lastVital > 3 then
                    lastVital = os.clock()
                    log(("VITAL hunger=%.0f%% thirst=%.0f%%"):format(h * 100, t * 100))
                end

                local now = os.clock()
                if drinking and t >= 0.995 then drinking = false end
                local want
                if drinking then
                    want = "drink"
                elseif (not ch.HasNoThirst) and t < DRINK_AT then
                    drinking = true
                    want = "drink"
                elseif (not ch.HasNoHunger) and h < EAT_AT then
                    want = "eat"
                end
                if not want then stopWalk(ch); lastDist = nil; return end

                local target, pos, d
                if want == "drink" then
                    target, pos, d = findWater(root)
                else
                    target, pos, d = nearestTagged("Food", root, function(m)
                        return isSatiated(m) and not m:GetAttribute("Rotten")
                            and not m:GetAttribute("Held")
                            and not (blacklist[m] and blacklist[m] > now)
                            and (m:GetAttribute("Value") == nil or (m:GetAttribute("Value") or 0) > 0)
                            and onGround(m)
                    end)
                    if not target then
                        target, pos, d = nearestTagged("Food", root, function(m)
                            return not m:GetAttribute("Rotten") and not m:GetAttribute("Held")
                                and not (blacklist[m] and blacklist[m] > now)
                                and (m:GetAttribute("Value") == nil or (m:GetAttribute("Value") or 0) > 0)
                                and onGround(m)
                        end)
                    end
                end

                if not target or not pos then
                    stopWalk(ch); lastDist = nil
                    if os.clock() - lastVital > 3 then
                        lastVital = os.clock()
                        log(want == "drink" and "AFK: 没有水源" or "AFK: 没有食物")
                    end
                    return
                end

                if d > 8 then
                    if lastDist and math.abs(d - lastDist) < 1 then
                        if now - lastProgress > 2.5 then
                            detourSign = -detourSign
                            detourUntil = now + 2
                            lastProgress = now
                            log(("STUCK %s dist=%.0f 绕路 %d"):format(target.Name, d, detourSign))
                        end
                    else
                        lastProgress = now
                    end
                    lastDist = d

                    ch.AutoMoveDirection = nil
                    ch.Root.CFrame = CFrame.new(pos + Vector3.new(0, 5, 0))
                else
                    lastDist = nil
                    stopWalk(ch)
                    if now >= nextAct then
                        nextAct = now + 1.5
                        if want == "drink" then
                            local ev = Remotes:FindFirstChild("DrinkRemote")
                            if ev then
                                local ok2 = pcall(function() ev:FireServer(target) end)
                                log(("DRINK %s dist=%.0f ok=%s"):format(target.Name, d, tostring(ok2)))
                            end
                        else
                            if lastFood == target and lastH and h <= lastH + 0.02 then
                                eatFails = eatFails + 1
                                if eatFails >= 3 then
                                    blacklist[target] = now + 30
                                    eatFails = 0
                                    log("EAT 吃不动: " .. target.Name .. " 拉黑30秒")
                                end
                            else
                                eatFails = 0
                            end
                            lastFood, lastH = target, h
                            local ev = Remotes:FindFirstChild("Food")
                            if ev then
                                local ok2 = pcall(function() ev:FireServer(target) end)
                                log(("EAT %s dist=%.0f ok=%s"):format(target.Name, d, tostring(ok2)))
                            end
                        end
                    end
                end
            end)
            if not ok and os.clock() - lastVital > 1 then
                lastVital = os.clock(); log("AFK ERR: " .. tostring(err))
            end
        end
    end
end)

task.spawn(function()
    local lastFire = {}
    while true do
        task.wait(0.3)
        if S.shroom then
            local ch, root = getChar()
            if ch and root then
                local now = os.clock()
                local rf = Remotes:FindFirstChild("ShoomPileCollected")
                if rf then
                    for _, pile in ipairs(CS:GetTagged("ShoomPile")) do
                        if pile:IsDescendantOf(workspace)
                            and not (lastFire[pile] and now - lastFire[pile] < 2) then
                            local p = posOf(pile)
                            if p and (p - root.Position).Magnitude <= 35 then
                                lastFire[pile] = now
                                local region, id = pile:GetAttribute("Region"), pile:GetAttribute("Id")
                                if region and id ~= nil then
                                    pcall(function()
                                        rf:InvokeServer(region, id, pile:GetAttribute("IsEvent"))
                                    end)
                                end
                            end
                        end
                    end
                end
                local ev = Remotes:FindFirstChild("PickupResource")
                if ev then
                    for _, res in ipairs(CS:GetTagged("Resource")) do
                        if res:IsDescendantOf(workspace) and not res:GetAttribute("Held")
                            and string.find(string.lower(res.Name), "mushroom", 1, true)
                            and not (lastFire[res] and now - lastFire[res] < 2) then
                            local p = posOf(res)
                            if p and (p - root.Position).Magnitude <= 30 then
                                lastFire[res] = now
                                pcall(function() ev:FireServer(res) end)
                            end
                        end
                    end
                end
            end
        end
    end
end)

task.spawn(function()
    while true do
        task.wait(0.5)
        if S.token then
            if #CS:GetTagged("Token") > 0 then
                local get = Remotes:FindFirstChild("GetSpawnedTokenRemote")
                if get then pcall(function() get:InvokeServer() end) end
            end
            local collect = Remotes:FindFirstChild("CollectCurrencySpawn")
            for _, f in ipairs(CS:GetTagged("CurrencySpawn")) do
                if f:IsDescendantOf(workspace) then
                    if collect then pcall(function() collect:FireServer(f.Name) end) end
                end
            end
        end
    end
end)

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
            local chars, nearD = 0, nil
            if root then
                for _, p in ipairs(Players:GetPlayers()) do
                    if p ~= lp and p.Character then
                        local model = p.Character
                        chars = chars + 1
                        local part = model:FindFirstChild("HumanoidRootPart")
                            or model.PrimaryPart
                            or model:FindFirstChildWhichIsA("BasePart")
                        if part then
                            local d = (part.Position - root.Position).Magnitude
                            if not nearD or d < nearD then nearD = d end
                            if S.killRangeOn and d <= (S.killRange or 100) then add(model) end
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
                log(("KILL rangeOn=%s range=%s sel=%s selN=%d found=%d missing=%d chars=%d near=%s fire=%d"):format(
                    tostring(S.killRangeOn), tostring(S.killRange), tostring(S.killSel),
                    selN, selFound, selMissing, chars,
                    nearD and string.format("%.0f", nearD) or "nil", #list))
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

task.spawn(function()
    local lastNote = 0
    while true do
        task.wait(2)
        if S.evolve then
            local ok, err = pcall(function()
                local ch = getChar()
                if not ch or not ch.Slot then return end
                local slot = ch.Slot
                local ageV = slot:FindFirstChild("Age")
                local age = ageV and ageV.Value or 0
                local elderV = slot:FindFirstChild("Elder")
                local isElder = elderV and elderV.Value or false
                local ven = slot:FindFirstChild("Veneration")
                local elderType = ven and ven:FindFirstChild("ElderType")
                local elderTypeVal = elderType and elderType.Value or ""
                local venerableV = ven and ven:FindFirstChild("Venerable")
                local isVenerated = venerableV and venerableV.Value or false

                if age >= 200 and isElder and not isVenerated then
                    local rf = Remotes:FindFirstChild("BecomeVeneratedRemote")
                    if rf then
                        local ok2 = pcall(function() rf:FireServer(slot.Name) end)
                        if os.clock() - lastNote > 2 then
                            lastNote = os.clock()
                            log(("EVOLVE Venerated fire ok=%s age=%s"):format(tostring(ok2), tostring(age)))
                        end
                    end
                elseif age >= 100 and not isElder and elderTypeVal == "" then
                    local canGrow = true
                    pcall(function() canGrow = not ch.CharacterData:AilmentCheck("NoGrowing") end)
                    if canGrow then
                        local rf = Remotes:FindFirstChild("SetElderAgeRemote")
                        if rf then
                            local ok2, ret = pcall(function()
                                return rf:InvokeServer(slot.Name, S.elderIndex or 1)
                            end)
                            if os.clock() - lastNote > 2 then
                                lastNote = os.clock()
                                log(("EVOLVE Elder ok=%s ret=%s age=%s idx=%s"):format(
                                    tostring(ok2), tostring(ret), tostring(age), tostring(S.elderIndex or 1)))
                            end
                        end
                    end
                elseif os.clock() - lastNote > 10 then
                    lastNote = os.clock()
                    log(("EVOLVE wait age=%s elder=%s venerated=%s"):format(
                        tostring(age), tostring(isElder), tostring(isVenerated)))
                end
            end)
            if not ok then log("EVOLVE ERR: " .. tostring(err)) end
        end
    end
end)

local Window = WindUI:CreateWindow({
    Title = TITLE, Icon = "snowflake", Author = "冰", Folder = TITLE,
    Size = UDim2.fromOffset(540, 460), Transparent = true, Theme = "Dark",
    SideBarWidth = 180, HasOutline = false,
})

local TabSurvive = Window:Tab({ Title = "生存", Icon = "droplet" })
TabSurvive:Section({ Title = "自动吃喝（挂机）" })
TabSurvive:Toggle({
    Title = "自动吃喝（挂机）",
    Desc = "口渴<70% 先喝水；饱食<85% 吃东西；自动走近，卡住会绕路",
    Default = false, Callback = function(v) S.afk = v end,
})
TabSurvive:Section({ Title = "自动进化" })
TabSurvive:Toggle({
    Title = "自动进化",
    Desc = "年龄满 100 点 Elder，满 200 点 Venerated",
    Default = false, Callback = function(v) S.evolve = v end,
})
TabSurvive:Dropdown({
    Title = "Elder 类型",
    Desc = "Powerful / Gentle / Devious",
    Values = { "Powerful", "Gentle", "Devious" },
    Value = "Powerful",
    Callback = function(v)
        S.elderIndex = table.find({ "Powerful", "Gentle", "Devious" }, v) or 1
    end,
})
TabSurvive:Button({ Title = "诊断", Callback = function()
    local ch, root, model = getChar()
    log(("DIAG char=%s root=%s model=%s"):format(tostring(ch ~= nil), tostring(root ~= nil),
        model and model.Name or "nil"))
    if ch then
        local h, t = vital(ch)
        log(("VITAL hunger=%.0f%% thirst=%.0f%%"):format(h * 100, t * 100))
    end
end })

local TabPick = Window:Tab({ Title = "拾取", Icon = "package" })
TabPick:Toggle({ Title = "自动拾取蘑菇", Default = false, Callback = function(v) S.shroom = v end })
TabPick:Toggle({ Title = "自动拾取代币", Default = false, Callback = function(v) S.token = v end })

local function currentPlayerNames()
    local names = {}
    for _, p in ipairs(Players:GetPlayers()) do
        if p ~= lp then names[#names + 1] = p.Name end
    end
    return names
end

local TabKill = Window:Tab({ Title = "战斗", Icon = "skull" })
TabKill:Section({ Title = "玩家透视" })
TabKill:Toggle({
    Title = "玩家透视",
    Desc = "其他玩家红色高亮（穿墙可见）+ 血量显示",
    Default = false, Callback = function(v) S.esp = v end,
})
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

log("LOADED " .. TITLE)
WindUI:Notify({ Title = TITLE, Content = "加载完成", Duration = 3 })
