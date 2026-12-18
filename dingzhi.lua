--[[ dingzhi.lua · 泰坦塔防自动放塔 v15
     塔高度 = 地面 + 模型半高(符合游戏向下射线校验)
     三类塔: 前期塔(能打能刷钱) / 攻击塔 / 收入塔
     放置: 从出生点最近邻排序路径, 优先覆盖最早未覆盖点 ]]

local RS = game:GetService("ReplicatedStorage")
local LP = game.Players.LocalPlayer

local CFG = {
    AutoPlace = false, AutoWave = false,
    PlaceInterval = 2.5, Strategy = "自动",
    MaxPlace = 24, Log = true,
    CellSize = 4, LinkMax = 40, MinGap = 5,
    EarlyWaves = 3, YMul = 2.0, YOffset = 3,
    PathClear = 3,       -- 距路径多少格内禁止放塔(路面+缓冲)
    PathMax = 8,         -- 攻击塔离路径的最大格数
    PathStep = 1,        -- 路径加密步长
    IncomeFar = 10,      -- 收入塔至少离路径多远
}

local STAT = { placed = 0, failed = 0, wave = 0, cash = 0 }
local running = true
local SCAN = { key = "", place = {}, roadside = {}, order = {}, banner = false }
local OFF_CACHE = {}

local function log(...) if CFG.Log then print("[塔防]", ...) end end
local function cash()
    local g = LP:FindFirstChild("GameCash")
    return g and g.Value or -1
end
local function wave()
    local g = RS:FindFirstChild("Globals")
    local w = g and g:FindFirstChild("Wave")
    return w and w.Value or 0
end

local TD
pcall(function() TD = require(RS:WaitForChild("Modules"):WaitForChild("TowerData")) end)

local function ctx()
    local wa = workspace:FindFirstChild("GameAssets")
    return {
        floor  = wa and wa:FindFirstChild("GameMapFloor"),
        path   = wa and wa:FindFirstChild("GamePath"),
        towers = wa and wa:FindFirstChild("Towers"),
    }
end

local function hotbar()
    local pg = LP:FindFirstChild("PlayerGui")
    local hb = pg and pg.HUD and pg.HUD.Bottom and pg.HUD.Bottom.UnitHotbar
    return hb and hb:FindFirstChild("Towers")
end

---------------------------------------------------------------------------
-- 塔数据
---------------------------------------------------------------------------
local INCOME_NAMES = {
    ["Big Paycheck"] = true, ["Golden Palace"] = true,
    ["Black Market"] = true, ["Cash Crush"] = true, ["Golden Lens"] = true,
}

local function isIncomeTower(name, d)
    if INCOME_NAMES[name] then return true end
    local desc = d and d.Description
    if type(desc) == "function" then
        local ok, v = pcall(desc, nil, nil)
        desc = (ok and type(v) == "string") and v or nil
    end
    if type(desc) == "string" then
        local low = string.lower(desc)
        if low:find("cash per wave", 1, true) then return true end
        if low:find("generates", 1, true) and low:find("cash", 1, true) then return true end
        if low:find("black market deal", 1, true) then return true end
    end
    return false
end

local function towerMeta(name)
    local d = TD and TD[name]
    if not d or type(d.StartingStats) ~= "table" then return nil end
    local st = d.StartingStats
    local dmg = tonumber(st.Damage) or 0
    local spd = tonumber(st.Speed) or 0
    local rng = tonumber(st.Range) or 15
    local info = {
        name = name, cost = tonumber(d.Cost) or 0,
        dps = (spd > 0) and (dmg / spd) or dmg,
        range = (rng > 1) and rng or 15,
        maxp = tonumber(d.MaxPlacements) or 99,
        income = isIncomeTower(name, d) and true or false,
    }
    local hasDps = info.dps > 0.1
    if info.income and hasDps then info.kind = "hybrid"
    elseif info.income then info.kind = "income"
    elseif hasDps then info.kind = "attack"
    else info.kind = "other" end
    return info
end

local function towerByCost(cost)
    if not (cost and TD) then return nil end
    local best
    for name in pairs(TD) do
        local d = TD[name]
        if type(d) == "table" and type(d.StartingStats) == "table"
        and d.Cost_Currency == nil and tonumber(d.Cost) == cost then
            local m = towerMeta(name)
            if m and (not best or m.dps > best.dps) then best = m end
        end
    end
    return best
end

local function slotInfo(sid)
    local tf = hotbar()
    local s = tf and tf:FindFirstChild(tostring(sid))
    if not s then return nil, "无槽" end
    local cl = s:FindFirstChild("Cost")
    local cost
    if cl then
        local n = (cl.Text or ""):match("(%d+)")
        if n then cost = tonumber(n) end
    end
    if not cost then return nil, "空槽" end
    return towerByCost(cost)
end

local function openSlots()
    local tf = hotbar()
    if not tf then return {} end
    local out = {}
    for _, s in ipairs(tf:GetChildren()) do
        if s:IsA("ImageLabel") then
            local lock = s:FindFirstChild("Lock")
            local lvl = s:FindFirstChild("LevelReq")
            if not ((lock and lock.Visible) or (lvl and lvl.Visible)) then
                out[#out + 1] = s.Name
            end
        end
    end
    return out
end

local function placedCount(name)
    local c = ctx()
    if not c.towers then return 0 end
    local n = 0
    for _, t in ipairs(c.towers:GetChildren()) do
        local ow = t:FindFirstChild("Owner")
        local tn = t:FindFirstChild("TowerName")
        if ow and tn and ow.Value == LP.Name and tn.Value == name then n = n + 1 end
    end
    return n
end

local function liveTowers()
    local out = {}
    local c = ctx()
    if not c.towers then return out end
    for _, t in ipairs(c.towers:GetChildren()) do
        local tn = t:FindFirstChild("TowerName")
        local hb = t:FindFirstChild("UnitHitbox")
        if tn and hb then
            local m = towerMeta(tn.Value)
            out[#out + 1] = {
                x = hb.Position.X, y = hb.Position.Y, z = hb.Position.Z,
                range = m and m.range or 15,
            }
        end
    end
    return out
end

-- 塔中心离地高度 = 模型半高
local function towerOffset(name)
    if OFF_CACHE[name] then return OFF_CACHE[name] end
    local off

    local c = ctx()
    if c.towers then
        for _, t in ipairs(c.towers:GetChildren()) do
            local tn = t:FindFirstChild("TowerName")
            local hb = t:FindFirstChild("UnitHitbox")
            if tn and hb and tn.Value == name then
                local ok, cf, size = pcall(function()
                    local c, sz = t:GetBoundingBox()
                    return c, sz
                end)
                if ok and cf and size then
                    local bottom = cf.Position.Y - size.Y * 0.5
                    local piv = t:GetPivot().Position.Y
                    local d = piv - bottom
                    if d > 0 and d < 50 then off = d * CFG.YMul end
                end
            end
        end
    end

    if not off then
        local mdls = RS:FindFirstChild("TowerMdls")
        local m = mdls and mdls:FindFirstChild(name)
        if m then
            local ok, cf, size = pcall(function()
                local c, sz = m:GetBoundingBox()
                return c, sz
            end)
            if ok and cf and size then
                local bottom = cf.Position.Y - size.Y * 0.5
                local piv = m:GetPivot().Position.Y
                local d = piv - bottom
                if d > 0 and d < 50 then off = d * CFG.YMul end
            end
        end
    end

    if not off or off <= 0 then off = CFG.YOffset end
    OFF_CACHE[name] = off
    return off
end

---------------------------------------------------------------------------
-- 路径
---------------------------------------------------------------------------
local function collectPathPoints()
    local c = ctx()
    if not c.path then return {} end
    local raw, startPt = {}, nil
    for _, sub in ipairs({ "Start", "Nodes", "End" }) do
        local f = c.path:FindFirstChild(sub)
        if f then
            for _, d in ipairs(f:GetChildren()) do
                if d:IsA("BasePart") then
                    local p = { x = d.Position.X, y = d.Position.Y, z = d.Position.Z }
                    raw[#raw + 1] = p
                    if sub == "Start" and not startPt then startPt = p end
                end
            end
        end
    end
    if #raw == 0 then return {} end
    if not startPt then startPt = raw[1] end

    local used, order = {}, {}
    local cur = startPt
    for _ = 1, #raw do
        local bi, bd
        for i, p in ipairs(raw) do
            if not used[i] then
                local dx, dz = p.x - cur.x, p.z - cur.z
                local d = math.sqrt(dx*dx + dz*dz)
                if not bd or d < bd then bd, bi = d, i end
            end
        end
        if not bi or (bd and bd > CFG.LinkMax and #order > 0) then break end
        used[bi] = true
        order[#order + 1] = raw[bi]
        cur = raw[bi]
    end
    return order
end

-- 沿路径插值加密(每 step 格一个点)
local function densify(order, step)
    if #order < 2 then return order end
    local out = {}
    for i = 1, #order - 1 do
        local a, b = order[i], order[i+1]
        local dx, dz = b.x - a.x, b.z - a.z
        local d = math.sqrt(dx*dx + dz*dz)
        local n = math.max(1, math.floor(d / step))
        for k = 0, n - 1 do
            local t = k / n
            out[#out + 1] = { x = a.x + dx*t, y = a.y, z = a.z + dz*t }
        end
    end
    out[#out + 1] = order[#order]
    return out
end

local function floorBounds()
    local c = ctx()
    if not c.floor then return nil end
    local mn, mx
    for _, d in ipairs(c.floor:GetDescendants()) do
        if d:IsA("BasePart") then
            local p1, p2 = d.Position - d.Size * 0.5, d.Position + d.Size * 0.5
            if not mn then mn, mx = p1, p2
            else
                mn = Vector3.new(math.min(mn.X,p1.X), math.min(mn.Y,p1.Y), math.min(mn.Z,p1.Z))
                mx = Vector3.new(math.max(mx.X,p2.X), math.max(mx.Y,p2.Y), math.max(mx.Z,p2.Z))
            end
        end
    end
    return mn, mx
end

local function scan(force)
    local mn, mx = floorBounds()
    if not mn then return end
    local c = ctx()
    local key = string.format("%.0f_%.0f_%.0f", mx.X - mn.X, mx.Z - mn.Z, mn.Y)
    if not force and key == SCAN.key and #SCAN.place > 0 then return end

    local rp = RaycastParams.new()
    rp.FilterType = Enum.RaycastFilterType.Include
    rp.FilterDescendantsInstances = { c.floor }
    rp.RespectCanCollide = false
    rp.IgnoreWater = true

    local S = CFG.CellSize
    local yTop = mx.Y + 40
    local drop = -(mx.Y - mn.Y) - 120
    local cells = {}
    for x = mn.X, mx.X, S do
        for z = mn.Z, mx.Z, S do
            local hit = workspace:Raycast(Vector3.new(x, yTop, z), Vector3.new(0, drop, 0), rp)
            if hit and hit.Normal.Y > 0.85 then
                cells[#cells + 1] = { x = hit.Position.X, y = hit.Position.Y, z = hit.Position.Z }
            end
        end
    end
    -- 路径加密后排除路面
    local order = collectPathPoints()
    local dense = densify(order, CFG.PathStep)
    local fine = {}
    local clear2 = CFG.PathClear * CFG.PathClear
    for _, cell in ipairs(cells) do
        local ok = true
        for _, p in ipairs(dense) do
            local dx, dz = cell.x - p.x, cell.z - p.z
            if dx*dx + dz*dz < clear2 then ok = false break end
        end
        if ok then fine[#fine + 1] = cell end
    end

    -- 沿路径垂直连续采样(0.5 格精度), 得到贴路的真实可放点
    local roadside = {}
    local seenR = {}
    local tmp = RaycastParams.new()
    tmp.FilterType = Enum.RaycastFilterType.Include
    tmp.FilterDescendantsInstances = { c.floor }
    tmp.RespectCanCollide = false
    tmp.IgnoreWater = true

    for i = 2, #dense, 2 do
        local a, b = dense[i - 1], dense[i]
        local dx, dz = b.x - a.x, b.z - a.z
        local len = math.sqrt(dx*dx + dz*dz)
        if len > 0.3 then
            local nx, nz = -dz / len, dx / len
            for _, side in ipairs({ 1, -1 }) do
                local d = CFG.PathClear
                while d <= CFG.PathMax do
                    local px = b.x + nx * d * side
                    local pz = b.z + nz * d * side
                    local k2 = string.format("%.0f_%.0f", px, pz)
                    if not seenR[k2] then
                        seenR[k2] = true
                        local hit = workspace:Raycast(Vector3.new(px, mx.Y + 40, pz),
                                                      Vector3.new(0, -(mx.Y - mn.Y) - 120, 0), tmp)
                        if hit and hit.Normal.Y > 0.85 then
                            roadside[#roadside + 1] = { x = hit.Position.X, y = hit.Position.Y, z = hit.Position.Z }
                        end
                    end
                    d = d + 0.5
                end
            end
        end
    end

    SCAN.key = key
    SCAN.place = fine
    SCAN.roadside = roadside
    SCAN.order = dense
    if not SCAN.banner then
        SCAN.banner = true
        log(string.format("地图: 可放置 %d 格, 贴路候选 %d 点, 路径 %d 点", #fine, #roadside, #SCAN.order))
    end
end

-- 真正的终点: 直接读 GamePath.End
local function endPoint()
    local c = ctx()
    local f = c.path and c.path:FindFirstChild("End")
    if f then
        best = nil
        for _, d in ipairs(f:GetChildren()) do
            if d:IsA("BasePart") then
                return { x = d.Position.X, y = d.Position.Y, z = d.Position.Z }
            end
        end
    end
    return nil
end

local function coveredMask(order, towers)
    local mask = {}
    for _, t in ipairs(towers) do
        local r2 = t.range * t.range
        for i, p in ipairs(order) do
            local dx, dz = p.x - t.x, p.z - t.z
            if dx*dx + dz*dz <= r2 then mask[i] = true end
        end
    end
    return mask
end

local function tooClose(x, z, towers)
    local g2 = CFG.MinGap * CFG.MinGap
    for _, t in ipairs(towers) do
        local dx, dz = x - t.x, z - t.z
        if dx*dx + dz*dz < g2 then return true end
    end
    return false
end

-- 点到路径的最近距离
local function distToPath(x, z, order)
    local best
    for _, p in ipairs(order) do
        local dx, dz = x - p.x, z - p.z
        local d = dx*dx + dz*dz
        if not best or d < best then best = d end
    end
    return best and math.sqrt(best) or 1e9
end

local function bestSpot(info, order, mask, towers)
    -- 收入塔: 放到路径末段(靠近终点)且离路远的位置
    if info.kind == "income" then
        local endPt = endPoint() or order[#order]
        if not endPt then return nil, 0, 0, "无终点" end
        local best, bestScore = nil, -1e9
        for _, cell in ipairs(SCAN.place) do
            if not tooClose(cell.x, cell.z, towers) then
                local dp = distToPath(cell.x, cell.z, order)
                if dp >= CFG.IncomeFar then
                    local dx, dz = cell.x - endPt.x, cell.z - endPt.z
                    local dEnd = math.sqrt(dx*dx + dz*dz)
                    -- 越靠终点越好, 稍微加分给离路远的
                    local sc = -dEnd + dp * 0.5
                    if sc > bestScore then best, bestScore = cell, sc end
                end
            end
        end
        if best then return best, 1, 1 end
        return nil, 0, 0, "终点附近没有远离路径的空位"
    end

    local firstUncov
    for i = 1, #order do
        if not mask[i] then firstUncov = i break end
    end
    if not firstUncov then return nil, 0, 0, "路径已全覆盖" end

    local fp = order[firstUncov]
    local r2 = info.range * info.range
    local best, bestGain, bestTotal = nil, -1, 0

    -- 优先用沿路连续采样点
    local pool = (#SCAN.roadside > 0) and SCAN.roadside or SCAN.place
    for _, cell in ipairs(pool) do
        local dfx, dfz = cell.x - fp.x, cell.z - fp.z
        local dp = distToPath(cell.x, cell.z, order)
        if dfx*dfx + dfz*dfz <= r2 and dp <= CFG.PathMax
        and not tooClose(cell.x, cell.z, towers) then
            local g, t = 0, 0
            for i, p in ipairs(order) do
                local dx, dz = p.x - cell.x, p.z - cell.z
                if dx*dx + dz*dz <= r2 then
                    t = t + 1
                    if not mask[i] then g = g + 1 end
                end
            end
            if t > 0 and g > bestGain then best, bestGain, bestTotal = cell, g, t end
        end
    end

    if not best then
        for _, cell in ipairs(SCAN.place) do
            local dp2 = distToPath(cell.x, cell.z, order)
            if dp2 <= CFG.PathMax * 1.5 and not tooClose(cell.x, cell.z, towers) then
                local g, t = 0, 0
                for i, p in ipairs(order) do
                    local dx, dz = p.x - cell.x, p.z - cell.z
                    if dx*dx + dz*dz <= r2 then
                        t = t + 1
                        if not mask[i] then g = g + 1 end
                    end
                end
                if t > 0 and g > bestGain then best, bestGain, bestTotal = cell, g, t end
            end
        end
    end

    if not best or bestGain < 1 then return nil, 0, 0, "无可放位置" end
    return best, bestGain, bestTotal
end

local function faceDir(pos, order)
    local best, bd
    for _, p in ipairs(order) do
        local dx, dz = p.x - pos.X, p.z - pos.Z
        local d = dx*dx + dz*dz
        if not bd or d < bd then bd, best = d, p end
    end
    if not best then return 0 end
    return math.deg(math.atan2(-(best.x - pos.X), -(best.z - pos.Z)))
end

local function kindWeight(kind, w)
    local early = (w <= CFG.EarlyWaves)
    if kind == "hybrid" then return early and 3.0 or 1.0 end
    if kind == "attack" then return early and 1.0 or 1.2 end
    if kind == "income" then return early and 0.3 or 2.0 end
    return 0.1
end

local function scoreOf(info, gain)
    local base = (info.dps * gain) / math.max(info.cost, 1)
    local s = CFG.Strategy
    if s == "最强" then return info.dps end
    if s == "最便宜" then return -info.cost end
    if s == "收入优先" then return base * (info.income and 5 or 1) end
    if s == "只要输出" then return info.income and -1 or base end
    if s == "只要收入" then return info.income and base or -1 end
    return base * kindWeight(info.kind, STAT.wave)
end

local function placeOne(verbose)
    scan(false)
    if #SCAN.order == 0 then return false, "无路径点" end
    if #SCAN.place == 0 then return false, "无可用格" end
    local slots = openSlots()
    if #slots == 0 then return false, "无槽" end

    local gold = cash()
    local towers = liveTowers()
    local mask = coveredMask(SCAN.order, towers)
    local cands = {}

    for _, sid in ipairs(slots) do
        local info, err = slotInfo(sid)
        if not info then
            if verbose and err ~= "空槽" then print("[诊断] 槽" .. sid .. " " .. err) end
        elseif info.cost > gold then
            if verbose then
                print(string.format("[诊断] 槽%s %s 买不起 $%d>%d", sid, info.name, info.cost, gold))
            end
        elseif placedCount(info.name) >= info.maxp then
            if verbose then print(string.format("[诊断] 槽%s %s 已满", sid, info.name)) end
        else
            local cell, gain, total, why = bestSpot(info, SCAN.order, mask, towers)
            if cell then
                local sc = scoreOf(info, gain)
                cands[#cands + 1] = { sid = sid, info = info, cell = cell,
                                      gain = gain, total = total, score = sc }
                if verbose then
                    local tag = (info.kind == "hybrid" and "[前期]")
                             or (info.kind == "income" and "[收入]")
                             or (info.kind == "attack" and "[攻击]") or "[其他]"
                    print(string.format("[诊断] 槽%s %s%s $%d 射程%.0f 覆盖%d 新增%d 分=%.3f",
                        sid, info.name, tag, info.cost, info.range, total, gain, sc))
                end
            elseif verbose then
                print(string.format("[诊断] 槽%s %s %s", sid, info.name, tostring(why)))
            end
        end
    end

    if #cands == 0 then return false, "无候选" end
    table.sort(cands, function(a, b) return a.score > b.score end)
    local c = cands[1]
    if c.score < 0 then return false, "当前策略无合适塔" end

    local off = towerOffset(c.info.name)
    local pos = Vector3.new(c.cell.x, c.cell.y + off, c.cell.z)
    local rot = faceDir(pos, SCAN.order)
    local sig = tostring(math.floor(LP.UserId * 142))

    local before = cash()
    pcall(function()
        RS.Remotes.PlaceTower:FireServer(c.sid, pos, rot, sig)
    end)
    task.wait(1.6)
    local after = cash()

    if after < before then
        STAT.placed = STAT.placed + 1
        return true, string.format("%s $%d y=%.1f (%.0f,%.0f)",
            c.info.name, before - after, pos.Y, pos.X, pos.Z)
    end
    STAT.failed = STAT.failed + 1
    return false, "放置无响应"
end

task.spawn(function()
    task.wait(2)
    local lastMsg = ""
    while running do
        STAT.cash = cash(); STAT.wave = wave()
        scan(false)
        if CFG.AutoPlace and STAT.placed < CFG.MaxPlace then
            local ok, why = placeOne(false)
            if ok then log("成功 " .. why); lastMsg = ""
            elseif why ~= lastMsg then log("失败 " .. why); lastMsg = why end
        end
        if CFG.AutoWave then
            local ru = RS:FindFirstChild("Remotes")
            ru = ru and ru:FindFirstChild("ReadyUp")
            if ru then pcall(function() ru:FireServer() end) end
        end
        task.wait(CFG.PlaceInterval)
    end
end)

local okU, WindUI = pcall(function()
    return loadstring(game:HttpGet(
        "https://raw.githubusercontent.com/Footagesus/WindUI/main/dist/main.lua"))()
end)
if not okU or not WindUI then
    warn("[塔防] WindUI 加载失败, 自动开跑")
    CFG.AutoPlace = true
    return
end

local Window = WindUI:CreateWindow({
    Title = "塔防", Subtitle = "自动铺塔", Icon = "rbxassetid://10734898355",
    Folder = "塔防", Size = UDim2.fromOffset(560, 460), Theme = "Dark",
})

local T1 = Window:Tab({ Title = "状态", Icon = "gauge" })
local S1 = T1:Section({ Title = "实时" })
local lbl
local okP, pObj = pcall(function() return S1:Paragraph({ Title = "数据", Desc = "..." }) end)
if okP then lbl = pObj end
task.spawn(function()
    while running do
        task.wait(1)
        local txt = string.format("金 %d | 波 %d | 放 %d | 败 %d | 格 %d/%d",
            STAT.cash, STAT.wave, STAT.placed, STAT.failed, #SCAN.place, #SCAN.order)
        pcall(function()
            if lbl and lbl.SetDesc then lbl:SetDesc(txt)
            elseif lbl then lbl.Desc = txt end
        end)
    end
end)

local T2 = Window:Tab({ Title = "放塔", Icon = "castle" })
local S2 = T2:Section({ Title = "开关" })
S2:Toggle({
    Title = "自动放塔", Desc = "从出生点沿路铺开", Value = false,
    Callback = function(v)
        CFG.AutoPlace = v
        log("自动放塔 " .. (v and "开" or "关"))
        if v then task.spawn(function() placeOne(true) end) end
    end,
})
S2:Slider({ Title = "间隔(秒)", Value = { Min = 1, Max = 10, Default = 2.5 }, Step = 0.5,
    Callback = function(v) CFG.PlaceInterval = v end })
S2:Slider({ Title = "最大数量", Value = { Min = 1, Max = 40, Default = 24 }, Step = 1,
    Callback = function(v) CFG.MaxPlace = v end })
S2:Slider({ Title = "网格大小", Value = { Min = 2, Max = 8, Default = 4 }, Step = 1,
    Callback = function(v) CFG.CellSize = v; SCAN.key = "" end })
S2:Slider({ Title = "塔间距", Value = { Min = 2, Max = 15, Default = 5 }, Step = 1,
    Callback = function(v) CFG.MinGap = v end })
S2:Slider({ Title = "前期波数", Value = { Min = 1, Max = 10, Default = 3 }, Step = 1,
    Callback = function(v) CFG.EarlyWaves = v end })
S2:Slider({ Title = "高度倍率", Value = { Min = 0.5, Max = 4, Default = 2 }, Step = 0.1,
    Callback = function(v) CFG.YMul = v; OFF_CACHE = {} end })
S2:Slider({ Title = "兜底高度", Value = { Min = 0, Max = 15, Default = 2 }, Step = 0.5,
    Callback = function(v) CFG.YOffset = v; OFF_CACHE = {} end })
S2:Slider({ Title = "离路禁放", Value = { Min = 1, Max = 12, Default = 3 }, Step = 1,
    Callback = function(v) CFG.PathClear = v; SCAN.key = "" end })
S2:Slider({ Title = "贴路最远", Value = { Min = 4, Max = 20, Default = 8 }, Step = 1,
    Callback = function(v) CFG.PathMax = v end })
S2:Slider({ Title = "收入塔退距", Value = { Min = 5, Max = 30, Default = 10 }, Step = 1,
    Callback = function(v) CFG.IncomeFar = v end })

local S3 = T2:Section({ Title = "策略" })
S3:Dropdown({
    Title = "选塔策略",
    Desc = "自动 = 前期塔优先, 收入塔靠后",
    Values = { "自动", "性价比", "最强", "最便宜", "收入优先", "只要输出", "只要收入" },
    Value = "自动",
    Callback = function(v) CFG.Strategy = v end,
})
S3:Button({ Title = "重新扫描", Callback = function() SCAN.key = ""; scan(true) end })
S3:Button({ Title = "立即放一座", Callback = function()
    local ok2, why = placeOne(true)
    log((ok2 and "成功 " or "失败 ") .. why)
end })
S3:Button({ Title = "诊断", Callback = function()
    scan(true)
    local towers = liveTowers()
    local mask = coveredMask(SCAN.order, towers)
    local cn = 0
    for i = 1, #SCAN.order do if mask[i] then cn = cn + 1 end end
    print(string.format("[诊断] 可放置=%d 路径点=%d 已覆盖=%d 场上塔=%d 金币=%d",
        #SCAN.place, #SCAN.order, cn, #towers, cash()))
    if #SCAN.order > 1 then
        print(string.format("[诊断] 出生(%.0f,%.0f) -> 终点(%.0f,%.0f)",
            SCAN.order[1].x, SCAN.order[1].z,
            SCAN.order[#SCAN.order].x, SCAN.order[#SCAN.order].z))
    end
    for _, sid in ipairs(openSlots()) do
        local i, e = slotInfo(sid)
        if i then
            local cell, gain, total, why = bestSpot(i, SCAN.order, mask, towers)
            local tag = (i.kind == "hybrid" and "[前期]")
                     or (i.kind == "income" and "[收入]")
                     or (i.kind == "attack" and "[攻击]") or "[其他]"
            local extra = ""
            if i.kind == "income" then
                local ep = endPoint()
                if ep and cell then
                    extra = string.format(" 距终点%.0f", math.sqrt((cell.x-ep.x)^2 + (cell.z-ep.z)^2))
                end
            end
            print(string.format("  槽%s %s%s $%d 射程%.0f 高度%.1f %s%s",
                sid, i.name, tag, i.cost, i.range, towerOffset(i.name),
                cell and string.format("(%.0f,%.0f) 覆盖%d 新增%d", cell.x, cell.z, total, gain)
                     or tostring(why), extra))
        else
            print("  槽" .. sid .. " " .. tostring(e))
        end
    end
end })

local T3 = Window:Tab({ Title = "对局", Icon = "swords" })
local S4 = T3:Section({ Title = "自动" })
S4:Toggle({ Title = "自动开波", Value = false, Callback = function(v) CFG.AutoWave = v end })
S4:Button({ Title = "重置计数", Callback = function() STAT.placed, STAT.failed = 0, 0 end })

local T4 = Window:Tab({ Title = "设置", Icon = "settings" })
local S5 = T4:Section({ Title = "常规" })
S5:Toggle({ Title = "控制台日志", Value = true, Callback = function(v) CFG.Log = v end })
S5:Button({ Title = "停止脚本", Callback = function()
    running = false
    CFG.AutoPlace, CFG.AutoWave = false, false
end })

pcall(function()
    WindUI:Notify({ Title = "塔防", Content = "加载完成", Duration = 4 })
end)
