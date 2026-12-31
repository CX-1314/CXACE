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
    print(tostring(s))
end

local S = { afk = false, shroom = false, token = false, evolve = false, elderIndex = 1 }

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

local function posOf(inst)
    if inst:IsA("Model") then
        local ok, cf = pcall(function() return inst:GetPivot() end)
        if ok then return cf.Position end
    elseif inst:IsA("BasePart") then
        return inst.Position
    end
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
                local want
                if (not ch.HasNoThirst) and t < DRINK_AT then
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
                    end)
                    if not target then
                        target, pos, d = nearestTagged("Food", root, function(m)
                            return not m:GetAttribute("Rotten") and not m:GetAttribute("Held")
                                and not (blacklist[m] and blacklist[m] > now)
                                and (m:GetAttribute("Value") == nil or (m:GetAttribute("Value") or 0) > 0)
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
    Title = "迷路", Icon = "snowflake", Author = "冰", Folder = "迷路",
    Size = UDim2.fromOffset(540, 460), Transparent = true, Theme = "Dark",
    SideBarWidth = 180, HasOutline = false,
})

local TabSurvive = Window:Tab({ Title = "生存", Icon = "droplet" })
TabSurvive:Toggle({
    Title = "自动吃喝（挂机）",
    Desc = "口渴<70% 先喝水；饱食<85% 吃东西；直接瞬移到目标旁",
    Default = false, Callback = function(v) S.afk = v end,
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

local TabEvolve = Window:Tab({ Title = "进化", Icon = "sprout" })
TabEvolve:Toggle({
    Title = "自动进化",
    Desc = "年龄满 100 点 Elder，满 200 点 Venerated",
    Default = false, Callback = function(v) S.evolve = v end,
})
TabEvolve:Dropdown({
    Title = "Elder 类型",
    Desc = "Powerful / Gentle / Devious",
    Values = { "Powerful", "Gentle", "Devious" },
    Value = "Powerful",
    Callback = function(v)
        S.elderIndex = table.find({ "Powerful", "Gentle", "Devious" }, v) or 1
    end,
})

log("LOADED 迷路")
WindUI:Notify({ Title = "迷路", Content = "加载完成", Duration = 3 })