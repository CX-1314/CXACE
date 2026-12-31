local TITLE = "迷路"

local WINDUI_URL = "https://github.com/Footagesus/WindUI/releases/latest/download/main.lua"
local DIAG_FILE = "icediag.txt"
local EAT_AT = 0.85
local DRINK_AT = 0.85

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local CS = game:GetService("CollectionService")
local lp = Players.LocalPlayer
local Remotes = RS:WaitForChild("Remotes")

local lines = {}
local function log(s)
    lines[#lines + 1] = os.date("%H:%M:%S") .. " " .. tostring(s)
    while #lines > 300 do table.remove(lines, 1) end
    pcall(writefile, DIAG_FILE, table.concat(lines, "\n"))
    print("[冰定制] " .. tostring(s))
end

log("BOOT " .. TITLE)

local windOk, WindUI = pcall(function()
    return loadstring(game:HttpGet(WINDUI_URL))()
end)
if not windOk then
    log("WINDUI ERR " .. tostring(WindUI))
    local ok2, res2 = pcall(function()
        return loadstring(game:HttpGet(WINDUI_URL .. "?t=" .. tostring(os.time())))()
    end)
    if ok2 and res2 then
        WindUI = res2
        log("WINDUI OK2")
    else
        log("WINDUI ERR2 " .. tostring(res2))
        return
    end
else
    log("WINDUI OK")
end

local S = {
    afk = false, shroom = false, token = false,
    killRangeOn = false, killSel = false,
    killRange = 100, targets = {},
    esp = false, evolve = false, elderIndex = 1, busy = false,
}
local leaveAt = 0
local lastSafe = nil

local Sonar = require(RS:WaitForChild("Sonar"))
local PlayerWrapper = Sonar("PlayerWrapper")

local function safeModule(name)
    local ok, m = pcall(function() return Sonar(name) end)
    if ok and type(m) == "table" then return m end
    return nil
end

local FoodData
do
    local ok, consts = pcall(function() return Sonar("Constants") end)
    if ok and type(consts) == "table" then FoodData = consts.FoodData end
end
local CreatureInfoService = safeModule("CreatureInfoService")
local ShoomPilesService = safeModule("ShoomPilesService")
local DrinkableWater = safeModule("DrinkableWater")
local SwimmableWater = safeModule("SwimmableWater")
local CharacterData = safeModule("CharacterData")

local function getChar()
    local ok, w = pcall(function() return PlayerWrapper:GetClient() end)
    if not ok or not w then return nil end
    local ok2, ch = pcall(function() return w:GetCurrentCharacter() end)
    if not ok2 or not ch then return nil end
    return ch, ch.Root, ch.Model
end

local function vital(ch)
    local hmax, tmax = 100, 100
    if ch.CharacterData then
        local ok, v = pcall(function() return ch.CharacterData:GetWithModifiers("Appetite") end)
        if ok and type(v) == "number" and v > 0 then hmax = v end
        ok, v = pcall(function() return ch.CharacterData:GetWithModifiers("ThirstAppetite") end)
        if ok and type(v) == "number" and v > 0 then tmax = v end
    end
    local h = ch.Slot and ch.Slot.Food and ch.Slot.Food.Value or 0
    local t = ch.Slot and ch.Slot.Water and ch.Slot.Water.Value or 0
    return h / hmax, t / tmax
end

local function charInWater(ch)
    if not ch then return false end
    local ok, sw = pcall(function() return ch.Swimming end)
    return ok and sw == true
end

local function isInWater(pos)
    if not SwimmableWater or not pos then return false end
    local ok, inW = pcall(function() return SwimmableWater.getSwimStateAt(pos) end)
    return ok and inW == true
end

local function posOf(inst)
    if inst:IsA("Model") then
        local ok, cf = pcall(function() return inst:GetPivot() end)
        if ok then return cf.Position end
    elseif inst:IsA("BasePart") then
        return inst.Position
    end
end

local SATIATED = {
    HarvestFeast = true, ["Shadow Grass"] = true,
    ["Herbivore Carcass"] = true, ["Geovore Carcass"] = true,
    ["Nectarvore Carcass"] = true, ["Carnivore Carcass"] = true,
    ["Omnivore Carcass"] = true, ["Plant Carcass"] = true,
    Berries = true, ["Seaweed Pods"] = true, ["Scrambled Egg"] = true,
}

local function foodOf(m)
    local nm = m:GetAttribute("FoodDataName") or m.Name
    return FoodData and FoodData[nm], nm
end

local function isSatiated(m)
    local fd, nm = foodOf(m)
    if fd and fd.Ailment == "Satiated" then return true end
    return SATIATED[nm] == true
end

local function canEat(ch, m)
    if not CreatureInfoService then return true end
    local fd = foodOf(m)
    if not fd then return true end
    local ok, r = pcall(function()
        return CreatureInfoService.CanEatFoodDiet(ch.CharacterData.Species, fd.Diet, fd.ExtraDiets, ch.CharacterData.Morph)
    end)
    if not ok then return true end
    return r == true
end

local function pickFood(ch, root, now, blacklist, satOnly)
    local best, bestPos, bestD
    for _, m in ipairs(CS:GetTagged("Food")) do
        if m:IsDescendantOf(workspace)
            and not m:GetAttribute("Rotten")
            and not m:GetAttribute("Held")
            and not (blacklist[m] and blacklist[m] > now)
            and (m:GetAttribute("Value") == nil or (m:GetAttribute("Value") or 0) > 0)
            and (not satOnly or isSatiated(m))
            and canEat(ch, m) then
            local p = posOf(m)
            if p and not isInWater(p) then
                local d = (p - root.Position).Magnitude
                if not bestD or d < bestD then best, bestPos, bestD = m, p, d end
            end
        end
    end
    return best, bestPos, bestD
end

local function findWater(root)
    if not (DrinkableWater and DrinkableWater.getWaterNearby) then return nil end
    local ok, list = pcall(function() return DrinkableWater.getWaterNearby(root.Position, 400) end)
    if not ok or type(list) ~= "table" then return nil end
    local best, bestD, bestPos
    for _, w in ipairs(list) do
        local p = w.WaterPosition
        if not p and w.Model then
            local ok2, cf = pcall(function() return w.Model:GetPivot() end)
            if ok2 then p = cf.Position end
        end
        if p then
            local d = (p - root.Position).Magnitude
            if not bestD or d < bestD then best, bestD, bestPos = w, d, p end
        end
    end
    if not best then return nil end
    return best.Model, bestPos, bestD
end

local function waterTop(model)
    if not model then return nil end
    local wz = model:FindFirstChild("WaterZone")
    if wz and wz:IsA("BasePart") then
        return wz.Position.Y + wz.Size.Y * 0.5
    end
    if model:IsA("BasePart") then
        return model.Position.Y + model.Size.Y * 0.5
    end
    return nil
end

local function rayParams(ch)
    local p = RaycastParams.new()
    p.FilterType = Enum.RaycastFilterType.Exclude
    p.FilterDescendantsInstances = {ch.Model}
    p.IgnoreWater = true
    return p
end

local function clearAt(ch, at)
    local op = OverlapParams.new()
    op.FilterType = Enum.RaycastFilterType.Exclude
    op.FilterDescendantsInstances = {ch.Model}
    local ok, parts = pcall(function()
        return workspace:GetPartBoundsInBox(CFrame.new(at), Vector3.new(2, 4, 2), op)
    end)
    if not ok then return false end
    for _, part in ipairs(parts) do
        if part.CanCollide then return false end
    end
    return true
end

local function requestStream(pos)
    local ok = pcall(function()
        workspace:RequestStreamAroundAsync(pos, 3)
    end)
    return ok
end

local function teleportNear(ch, pos)
    requestStream(pos)
    local rp = rayParams(ch)
    for _, ox in ipairs({ 0, 4, -4, 8, -8, 12, -12 }) do
        for _, oz in ipairs({ 0, 4, -4, 8, -8, 12, -12 }) do
            local probe = pos + Vector3.new(ox, 0, oz)
            local hit = workspace:Raycast(Vector3.new(probe.X, pos.Y + 20, probe.Z),
                Vector3.new(0, -60, 0), rp)
            if hit and math.abs(hit.Position.Y - pos.Y) <= 14 then
                local cand = hit.Position + Vector3.new(0, 3, 0)
                if clearAt(ch, cand) then
                    ch.Root.CFrame = CFrame.new(cand)
                    return true
                end
            end
        end
    end
    ch.Root.CFrame = CFrame.new(pos + Vector3.new(0, 3, 0))
    return false
end

local function teleportWater(ch, model, pos)
    requestStream(pos)
    local top = waterTop(model)
    local cand = Vector3.new(pos.X, (top or pos.Y) + 2, pos.Z)
    if clearAt(ch, cand) then
        ch.Root.CFrame = CFrame.new(cand)
        return true
    end
    return false
end

local function leaveWater(ch)
    if not charInWater(ch) then return end
    local root = ch.Root
    local p0 = root.Position
    local rp = rayParams(ch)
    for _, r in ipairs({ 8, 16, 24, 36, 50, 70, 100, 140 }) do
        for a = 0, 330, 30 do
            local ang = math.rad(a)
            local probe = p0 + Vector3.new(math.cos(ang) * r, 0, math.sin(ang) * r)
            local hit = workspace:Raycast(Vector3.new(probe.X, p0.Y + 30, probe.Z),
                Vector3.new(0, -120, 0), rp)
            if hit and hit.Position.Y > p0.Y + 1 then
                local cand = hit.Position + Vector3.new(0, 3, 0)
                if clearAt(ch, cand) then
                    root.CFrame = CFrame.new(cand)
                    log("LEAVE water")
                    return
                end
            end
        end
    end
    root.CFrame = CFrame.new(p0 + Vector3.new(0, 8, 0))
    log("LEAVE surface")
end

local function keepSafe(ch, root)
    if root.Position.Y < -100 and lastSafe then
        root.CFrame = CFrame.new(lastSafe)
        log("VOID rescue")
    elseif root.Position.Y > -50 and not charInWater(ch) then
        lastSafe = root.Position
    end
end

task.spawn(function()
    local drinking, eating = false, false
    local lastVital, lastAct, lastLog = 0, 0, 0
    local blacklist = {}
    local lastFood, lastH, eatFails = nil, nil, 0

    while true do
        task.wait(0.25)
        if not S.afk then
            S.busy = false
            drinking, eating = false, false
        else
            local ok, err = pcall(function()
                local ch, root = getChar()
                if not ch or not root then
                    S.busy = false
                    return
                end
                local now = os.clock()
                keepSafe(ch, root)

                local h, t = vital(ch)
                if now - lastVital > 3 then
                    lastVital = now
                    log(("VITAL hunger=%.0f%% thirst=%.0f%% swim=%s"):format(
                        h * 100, t * 100, tostring(charInWater(ch))))
                end

                if drinking and t >= 0.995 then
                    drinking = false
                    if charInWater(ch) then leaveAt = now + 2 end
                end
                if eating and h >= 0.995 then
                    eating = false
                    if charInWater(ch) then leaveAt = now + 2 end
                end

                if not drinking and not eating then
                    if (not ch.HasNoThirst) and t < DRINK_AT then
                        drinking = true
                    elseif (not ch.HasNoHunger) and h < EAT_AT then
                        eating = true
                    end
                end

                if not drinking and not eating then
                    S.busy = false
                    if ch.AutoMoveDirection then ch.AutoMoveDirection = nil end
                    if charInWater(ch) then leaveWater(ch) end
                    return
                end

                S.busy = true
                local want = drinking and "drink" or "eat"
                local target, pos, d
                if want == "drink" then
                    target, pos, d = findWater(root)
                else
                    target, pos, d = pickFood(ch, root, now, blacklist, true)
                    if not target then
                        target, pos, d = pickFood(ch, root, now, blacklist, false)
                    end
                end

                if not target or not pos then
                    S.busy = false
                    if charInWater(ch) then leaveWater(ch) end
                    if now - lastLog > 3 then
                        lastLog = now
                        log(want == "drink" and "AFK: 没有水源" or "AFK: 没有食物")
                    end
                    return
                end

                if d > 12 then
                    if ch.AutoMoveDirection then ch.AutoMoveDirection = nil end
                    if want == "drink" then
                        teleportWater(ch, target, pos)
                    else
                        teleportNear(ch, pos)
                    end
                else
                    if ch.AutoMoveDirection then ch.AutoMoveDirection = nil end
                    if now - lastAct >= 1.5 then
                        lastAct = now
                        if want == "drink" then
                            local ev = Remotes:FindFirstChild("DrinkRemote")
                            if ev then pcall(function() ev:FireServer(target) end) end
                            log(("DRINK %s dist=%.0f"):format(target.Name, d))
                        else
                            if lastFood == target and lastH and h <= lastH + 0.02 then
                                eatFails = eatFails + 1
                                if eatFails >= 3 then
                                    blacklist[target] = now + 30
                                    eatFails = 0
                                    log("EAT 吃不动 " .. target.Name)
                                end
                            else
                                eatFails = 0
                            end
                            lastFood, lastH = target, h
                            local ev = Remotes:FindFirstChild("Food")
                            if ev then pcall(function() ev:FireServer(target) end) end
                            log(("EAT %s dist=%.0f"):format(target.Name, d))
                        end
                    end
                end
            end)
            if not ok then
                S.busy = false
                log("AFK ERR " .. tostring(err))
            end
        end
    end
end)

local function pileHidden(pile)
    for _, d in ipairs(pile:GetDescendants()) do
        if d:IsA("BasePart") and d.Transparency < 0.9 then
            return false
        end
    end
    return true
end

local function pileCollected(pile)
    if not (ShoomPilesService and ShoomPilesService.HasCollected) then return false end
    local region, id = pile:GetAttribute("Region"), pile:GetAttribute("Id")
    if region == nil or id == nil then return true end
    local ok, r = pcall(function()
        return ShoomPilesService.HasCollected(lp, region, id, pile:GetAttribute("IsEvent"))
    end)
    return ok and r == true
end

task.spawn(function()
    local bad = {}
    local holdUntil = 0
    local lastLog = 0
    local lastTpLog = 0
    while true do
        task.wait(0.3)
        if S.shroom and not S.busy and os.clock() >= holdUntil then
            local ok, err = pcall(function()
                local ch, root = getChar()
                if not ch or not root then return end
                local now = os.clock()
                keepSafe(ch, root)
                local rf = Remotes:FindFirstChild("ShoomPileCollected")
                if not rf then return end

                local best, bestPos, bestD
                local count, nearD = 0, nil
                for _, pile in ipairs(CS:GetTagged("ShoomPile")) do
                    if pile:IsDescendantOf(workspace) then
                        local p = posOf(pile)
                        if p and p.Y > -80 then
                            count = count + 1
                            local d = (p - root.Position).Magnitude
                            if not nearD or d < nearD then nearD = d end
                            local blocked = (bad[pile] and bad[pile] > now)
                                or pileCollected(pile) or pileHidden(pile)
                            if not blocked and (not bestD or d < bestD) then
                                best, bestPos, bestD = pile, p, d
                            end
                        end
                    end
                end

                if best and bestD then
                    if bestD <= 35 then
                        local region, id = best:GetAttribute("Region"), best:GetAttribute("Id")
                        local ok2, r1, r2 = pcall(function()
                            return rf:InvokeServer(region, id, best:GetAttribute("IsEvent"))
                        end)
                        log(("SHROOM pile %s ok=%s ret=%s reason=%s"):format(
                            best.Name, tostring(ok2), tostring(r1), tostring(r2)))
                        if ok2 and r1 == true then
                            bad[best] = now + 600
                            if charInWater(ch) then
                                leaveAt = now + 2
                                holdUntil = now + 2
                            end
                        else
                            bad[best] = now + 30
                        end
                    else
                        if ch.AutoMoveDirection then ch.AutoMoveDirection = nil end
                        local okTp = teleportNear(ch, bestPos)
                        if okTp or now - lastTpLog > 1 then
                            lastTpLog = now
                            log(("SHROOM tp ok=%s from=%.0f to=%.0f"):format(
                                tostring(okTp), bestD,
                                (ch.Root.Position - bestPos).Magnitude))
                        end
                    end
                end

                if now - lastLog > 3 then
                    lastLog = now
                    log(("SHROOM stat piles=%d near=%s best=%s"):format(
                        count,
                        nearD and string.format("%.0f", nearD) or "nil",
                        bestD and string.format("%.0f", bestD) or "nil"))
                end
            end)
            if not ok then log("SHROOM ERR " .. tostring(err)) end
        end
    end
end)

task.spawn(function()
    while true do
        task.wait(0.2)
        if leaveAt > 0 and os.clock() >= leaveAt then
            leaveAt = 0
            local ch = getChar()
            if ch and charInWater(ch) then
                leaveWater(ch)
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
                if f:IsDescendantOf(workspace) and collect then
                    pcall(function() collect:FireServer(f.Name) end)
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
                log(("KILL range=%s selN=%d found=%d miss=%d chars=%d near=%s fire=%d"):format(
                    tostring(S.killRange), selN, selFound, selMissing, chars,
                    nearD and string.format("%.0f", nearD) or "nil", #list))
            end

            if #list > 0 then
                local dmg = Remotes:FindFirstChild("CharactersDamageRemote")
                if dmg then pcall(function() dmg:FireServer(list, false) end) end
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
    local list = {}
    for m in pairs(espObjects) do list[#list + 1] = m end
    for _, m in ipairs(list) do clearESP(m) end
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
            if not ok then log("ESP ERR " .. tostring(err)) end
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
            if not ok then log("EVOLVE ERR " .. tostring(err)) end
        end
    end
end)

log("UI START")
local Window = WindUI:CreateWindow({
    Title = TITLE, Icon = "snowflake", Author = "冰", Folder = TITLE,
    Size = UDim2.fromOffset(540, 460), Transparent = true, Theme = "Dark",
    SideBarWidth = 180, HasOutline = false,
})

local TabSurvive = Window:Tab({ Title = "生存", Icon = "droplet" })
TabSurvive:Section({ Title = "自动吃喝（挂机）" })
TabSurvive:Toggle({
    Title = "自动吃喝（挂机）",
    Desc = "口渴<85% 先喝水；饱食<85% 吃东西；自动走近，卡住会绕路",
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
        log(("VITAL hunger=%.0f%% thirst=%.0f%% swim=%s"):format(h * 100, t * 100, tostring(charInWater(ch))))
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

log("LOADED " .. TITLE .. " tabs=3")
WindUI:Notify({ Title = TITLE, Content = "加载完成", Duration = 3 })
