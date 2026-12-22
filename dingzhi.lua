--[[ dingzhi.lua v37 · 泰坦塔防自动助手
     塔分类: 攻击 / 前期 / 后期 / 纯收入
     放置: 沿路径连续采样, 覆盖最优先
     升级: 收益对比, 优先纯收入塔
     录制: 多配置录制 + 回放 ]]

local RS = game:GetService("ReplicatedStorage")
local LP = game.Players.LocalPlayer

local CFG = {
    AutoPlace = false, AutoWave = false, AutoUpgrade = false, AutoTeleport = false,
    PlaceInterval = 2.5, Strategy = "自动",
    MaxPlace = 24, Log = true,
    CellSize = 4, LinkMax = 40, MinGap = 5,
    EarlyWaves = 3, YMul = 1.0, YOffset = 3,
    PathClear = 3, PathMax = 8, PathStep = 1,
    IncomeFar = 10, UpgradeGap = 0.4, IncomeValue = 0.5,
    ScriptURL = "",
}

local CFG_FILE = "dingzhi_cfg.json"
local function saveConfig()
    if type(writefile) ~= "function" then return false end
    local data = {}
    for k, v in pairs(CFG) do
        local t = type(v)
        if t == "boolean" or t == "number" or t == "string" then data[k] = v end
    end
    local ok, json = pcall(function()
        return game:GetService("HttpService"):JSONEncode(data)
    end)
    if not ok then return false end
    return (pcall(writefile, CFG_FILE, json))
end

local function loadConfig()
    if type(readfile) ~= "function" then return false end
    if type(isfile) == "function" then
        local ok, ex = pcall(isfile, CFG_FILE)
        if ok and not ex then return false end
    end
    local ok, raw = pcall(readfile, CFG_FILE)
    if not ok or type(raw) ~= "string" then return false end
    local ok2, data = pcall(function()
        return game:GetService("HttpService"):JSONDecode(raw)
    end)
    if not ok2 or type(data) ~= "table" then return false end
    for k, v in pairs(data) do
        if CFG[k] ~= nil and type(CFG[k]) == type(v) then CFG[k] = v end
    end
    return true
end
local CFG_RESTORED = loadConfig()

local STAT = { placed = 0, failed = 0, wave = 0, cash = 0, upgraded = 0 }
local running = true
local SCAN = { key = "", place = {}, roadside = {}, order = {}, obstacles = {}, banner = false }
local OFF_CACHE = {}

local function log(...) if CFG.Log then print("[塔防]", ...) end end
local function cash()
    local g = LP:FindFirstChild("GameCash")
    return g and g.Value or -1
end
local function balance(currency)
    local v = LP:FindFirstChild(currency or "GameCash")
    return v and v.Value or 0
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
-- 塔分析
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

local function towerIncome(name, d)
    local st = d and d.StartingStats
    if type(st) == "table" then
        local v = tonumber(st.Income) or tonumber(st.Money) or tonumber(st.Cash)
        if v and v > 0 then return v end
    end
    local si = tonumber(d and d.StatInsert)
    if si and si > 0 then return si end
    return 0
end

local function calcDps(st)
    if type(st) ~= "table" then return 0 end
    local dmg = tonumber(st.Damage) or 0
    local spd = tonumber(st.Speed) or 0
    if spd > 0 then return dmg / spd end
    return dmg
end

local function upStats(u)
    if type(u) ~= "table" then return nil end
    return u.Stats or u.StartingStats or u.StatsData
end

local function towerMeta(name)
    local d = TD and TD[name]
    if not d or type(d.StartingStats) ~= "table" then return nil end
    local st = d.StartingStats
    local baseDps = calcDps(st)
    local range0 = tonumber(st.Range) or 15
    local income = isIncomeTower(name, d)

    local maxDps, maxRange = baseDps, range0
    local firstAttackLv = (baseDps > 0.1) and 1 or nil
    local maxLv = 0
    if type(d.UpgradeData) == "table" then
        for i = 1, 30 do
            local u = d.UpgradeData[i]
            if u == nil then break end
            maxLv = i
            local ust = upStats(u)
            if ust then
                local dps = calcDps(ust)
                local rng = tonumber(ust.Range)
                if dps > 0.1 and not firstAttackLv then firstAttackLv = i + 1 end
                if dps > maxDps then maxDps = dps end
                if rng and rng > maxRange then maxRange = rng end
            end
        end
    end

    local kind
    if income and baseDps > 0.1 then kind = "hybrid"
    elseif not income and baseDps > 0.1 then kind = "attack"
    elseif income and firstAttackLv and firstAttackLv > 1 then kind = "late"
    elseif income then kind = "income"
    else kind = "attack" end

    return {
        name = name, cost = tonumber(d.Cost) or 0,
        dps = baseDps, maxDps = maxDps,
        range = (range0 > 1) and range0 or 15,
        maxRange = maxRange,
        maxp = tonumber(d.MaxPlacements) or 99,
        income = income, kind = kind,
        attackLv = firstAttackLv, maxLv = maxLv,
        incomePerWave = towerIncome(name, d),
    }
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

-- 高度 = 游戏 GetUnitY: HRP/2 + RightLeg + YIncrease, 再乘 Scale
local function towerOffset(name)
    if OFF_CACHE[name] then return OFF_CACHE[name] end
    local d = TD and TD[name]
    local scale = (d and tonumber(d.Scale)) or 1

    local function calc(t)
        local root = t:FindFirstChild("HumanoidRootPart")
        if not root then return nil end
        local y = root.Size.Y * 0.5
        local leg = t:FindFirstChild("Right Leg")
        if leg then
            y = y + leg.Size.Y
            local inc = leg:FindFirstChild("YIncrease")
            if inc then y = y + (tonumber(inc.Value) or 0) end
        end
        return y * scale
    end

    local mdls = RS:FindFirstChild("TowerMdls")
    local m = mdls and mdls:FindFirstChild(name)
    if m then
        local y = calc(m)
        if y and y > 0 then
            OFF_CACHE[name] = y * CFG.YMul
            return OFF_CACHE[name]
        end
    end

    local c = ctx()
    if c.towers then
        for _, t in ipairs(c.towers:GetChildren()) do
            local tn = t:FindFirstChild("TowerName")
            if tn and tn.Value == name then
                local y = calc(t)
                if y and y > 0 then
                    OFF_CACHE[name] = y * CFG.YMul
                    return OFF_CACHE[name]
                end
                break
            end
        end
    end

    OFF_CACHE[name] = CFG.YOffset
    return CFG.YOffset
end

---------------------------------------------------------------------------
-- 路径
---------------------------------------------------------------------------
local function collectPathPoints()
    local c = ctx()
    if not c.path then return {} end

    local startNode
    local sf = c.path:FindFirstChild("Start")
    if sf then
        for _, d in ipairs(sf:GetChildren()) do
            if d:IsA("BasePart") then startNode = d break end
        end
    end

    if startNode then
        local out, seen = {}, {}
        local node = startNode
        for _ = 1, 600 do
            if not node or seen[node] then break end
            seen[node] = true
            out[#out + 1] = { x = node.Position.X, y = node.Position.Y, z = node.Position.Z }
            local nextNode
            local pt = node:FindFirstChild("PathTo")
            if pt then
                for _, link in ipairs(pt:GetChildren()) do
                    if link:IsA("ObjectValue") and link.Value then
                        nextNode = link.Value
                        break
                    end
                end
            end
            node = nextNode
        end
        if #out >= 2 then return out end
    end

    local raw = {}
    for _, sub in ipairs({ "Start", "Nodes", "End" }) do
        local f = c.path:FindFirstChild(sub)
        if f then
            for _, d in ipairs(f:GetChildren()) do
                if d:IsA("BasePart") then
                    raw[#raw + 1] = { x = d.Position.X, y = d.Position.Y, z = d.Position.Z }
                end
            end
        end
    end
    if #raw == 0 then return {} end
    local used, order = {}, {}
    local cur = raw[1]
    for _ = 1, #raw do
        local bi, bd
        for i, p in ipairs(raw) do
            if not used[i] then
                local dx, dz = p.x - cur.x, p.z - cur.z
                local d = math.sqrt(dx*dx + dz*dz)
                if not bd or d < bd then bd, bi = d, i end
            end
        end
        if not bi then break end
        used[bi] = true
        order[#order + 1] = raw[bi]
        cur = raw[bi]
    end
    return order
end

local function densify(order, step)
    if #order < 2 then return order end
    local out = {}
    for i = 1, #order - 1 do
        local a, b = order[i], order[i + 1]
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

local function endPoint()
    local c = ctx()
    local f = c.path and c.path:FindFirstChild("End")
    if f then
        for _, d in ipairs(f:GetChildren()) do
            if d:IsA("BasePart") then
                return { x = d.Position.X, y = d.Position.Y, z = d.Position.Z }
            end
        end
    end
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

    local yTop, drop = mx.Y + 40, -(mx.Y - mn.Y) - 120

    local S = CFG.CellSize or 4
    local cells = {}
    for x = mn.X, mx.X, S do
        for z = mn.Z, mx.Z, S do
            local hit = workspace:Raycast(Vector3.new(x, yTop, z), Vector3.new(0, drop, 0), rp)
            if hit and hit.Normal.Y > 0.85 then
                cells[#cells + 1] = { x = hit.Position.X, y = hit.Position.Y, z = hit.Position.Z }
            end
        end
    end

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

    local roadside, seen = {}, {}
    for i = 2, #dense, 2 do
        local a, b = dense[i - 1], dense[i]
        local dx, dz = b.x - a.x, b.z - a.z
        local len = math.sqrt(dx*dx + dz*dz)
        if len > 0.3 then
            local nx, nz = -dz / len, dx / len
            for _, side in ipairs({ 1, -1 }) do
                local d = CFG.PathClear
                while d <= CFG.PathMax do
                    local px, pz = b.x + nx * d * side, b.z + nz * d * side
                    local k2 = string.format("%.0f_%.0f", px, pz)
                    if not seen[k2] then
                        seen[k2] = true
                        local hit = workspace:Raycast(Vector3.new(px, yTop, pz), Vector3.new(0, drop, 0), rp)
                        if hit and hit.Normal.Y > 0.85 then
                            roadside[#roadside + 1] = { x = hit.Position.X, y = hit.Position.Y, z = hit.Position.Z }
                        end
                    end
                    d = d + 0.5
                end
            end
        end
    end

    local obs = {}
    local debris = c.floor and c.floor.Parent and c.floor.Parent:FindFirstChild("PlaceDebris")
    if debris then
        for _, d in ipairs(debris:GetDescendants()) do
            if d:IsA("BasePart") and d.Name ~= "Ignore" then
                obs[#obs + 1] = {
                    x = d.Position.X, y = d.Position.Y, z = d.Position.Z,
                    r = math.max(d.Size.X, d.Size.Z) * 0.5,
                }
            end
        end
    end

    SCAN.key = key
    SCAN.place = fine
    SCAN.roadside = roadside
    SCAN.order = dense
    SCAN.obstacles = obs
    if not SCAN.banner then
        SCAN.banner = true
        log(string.format("地图: 网格 %d, 贴路 %d, 路径 %d, 障碍 %d", #fine, #roadside, #dense, #obs))
    end
end

---------------------------------------------------------------------------
-- 覆盖与选点
---------------------------------------------------------------------------
local function distToPath(x, z, order)
    local best
    for _, p in ipairs(order) do
        local dx, dz = x - p.x, z - p.z
        local d = dx*dx + dz*dz
        if not best or d < best then best = d end
    end
    return best and math.sqrt(best) or 1e9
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
    for _, o in ipairs(SCAN.obstacles) do
        local dx, dz = x - o.x, z - o.z
        local rr = o.r + 2
        if dx*dx + dz*dz < rr*rr then return true end
    end
    return false
end

local function bestSpot(info, order, mask, towers)
    if info.kind == "income" then
        local ep = endPoint() or order[#order]
        if not ep then return nil, 0, 0, "无终点" end
        local best, bestSc = nil, -1e9
        for _, cell in ipairs(SCAN.place) do
            if not tooClose(cell.x, cell.z, towers) then
                local dp = distToPath(cell.x, cell.z, order)
                if dp >= CFG.IncomeFar then
                    local dx, dz = cell.x - ep.x, cell.z - ep.z
                    local sc = -math.sqrt(dx*dx + dz*dz) + dp * 0.5
                    if sc > bestSc then best, bestSc = cell, sc end
                end
            end
        end
        if best then return best, 1, 1 end
        return nil, 0, 0, "终点侧无空位"
    end

    local firstUncov
    for i = 1, #order do
        if not mask[i] then firstUncov = i break end
    end
    if not firstUncov then return nil, 0, 0, "路径已全覆盖" end

    local fp = order[firstUncov]
    local r2 = info.range * info.range
    local pool = (#SCAN.roadside > 0) and SCAN.roadside or SCAN.place
    local best, bestGain, bestTotal = nil, -1, 0

    for _, cell in ipairs(pool) do
        local dfx, dfz = cell.x - fp.x, cell.z - fp.z
        if dfx*dfx + dfz*dfz <= r2 and not tooClose(cell.x, cell.z, towers) then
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
        for _, cell in ipairs(pool) do
            if not tooClose(cell.x, cell.z, towers) then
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
    if kind == "late" then return early and 0.8 or 2.0 end
    if kind == "income" then return early and 0.2 or 1.5 end
    return 0.1
end

local function scoreOf(info, gain)
    local base
    if info.kind == "income" then
        base = (info.incomePerWave * CFG.IncomeValue) / math.max(info.cost, 1)
    else
        base = (info.dps * gain) / math.max(info.cost, 1)
    end
    local s = CFG.Strategy
    if s == "最强" then return info.dps end
    if s == "最便宜" then return 1e6 - info.cost end
    if s == "收入优先" then return base * (info.income and 5 or 1) end
    if s == "只要输出" then return info.income and -1 or base end
    if s == "只要收入" then return (info.kind == "income") and base or -1 end
    return base * kindWeight(info.kind, STAT.wave)
end

local function placeOne(verbose, dry)
    scan(false)
    if #SCAN.order == 0 then return false, "无路径" end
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
                             or (info.kind == "late" and "[后期]")
                             or (info.kind == "income" and "[纯收入]")
                             or (info.kind == "attack" and "[攻击]") or "[?]"
                    print(string.format("[诊断] 槽%s %s%s $%d dps=%.1f 收入=%.1f 射程%.0f 覆盖%d 新增%d 分=%.3f",
                        sid, info.name, tag, info.cost, info.dps, info.incomePerWave,
                        info.range, total, gain, sc))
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
    if dry then return true, c.score, c end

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

---------------------------------------------------------------------------
-- 升级
---------------------------------------------------------------------------
local function pathValue(list)
    if type(list) ~= "table" then return 0, 0 end
    local inc, dps = 0, 0
    for i = 1, 30 do
        local u = list[i]
        if not u then break end
        local si = u.StatIncrease
        if type(si) == "table" then
            inc = inc + (tonumber(si.Income) or tonumber(si.Money) or 0)
            dps = dps + (tonumber(si.Damage) or 0)
            for _, pair in ipairs(si) do
                if type(pair) == "table" then
                    local k, v = pair[2], tonumber(pair[1]) or 0
                    if k == "Income" or k == "Money" then inc = inc + v end
                    if k == "Damage" then dps = dps + v end
                end
            end
        end
    end
    return inc, dps
end

local KIND_ORDER = { income = 1, hybrid = 2, attack = 3, late = 4 }

local function readStat(t, key)
    local st = t:FindFirstChild("TowerStats")
    local v = st and st:FindFirstChild(key)
    if v and v:IsA("ValueBase") then return tonumber(v.Value) or 0 end
    return 0
end

local function statInc(u, key)
    local inc = u and u.StatIncrease
    if type(inc) ~= "table" then return 0 end
    if inc[key] ~= nil then return tonumber(inc[key]) or 0 end
    for _, pair in ipairs(inc) do
        if type(pair) == "table" and pair[2] == key then
            return tonumber(pair[1]) or 0
        end
    end
    return 0
end

local function upgradeGain(item)
    local t = item.t
    local d = TD and TD[item.name]
    local lv = t:FindFirstChild("Upgrade")
    local slv = t:FindFirstChild("Sub_Upgrade")
    if not (d and lv) then return nil end

    local mainInc = pathValue(d.UpgradeData)
    local subInc = pathValue(d.SecondaryUpgradeData)
    local useSub = subInc > mainInc
    local curLv = useSub and (slv and slv.Value or 0) or lv.Value
    local list = useSub and d.SecondaryUpgradeData or d.UpgradeData
    local u = list and list[curLv]
    if not u then return nil end

    local cost = tonumber(u.Cost) or 0
    if cost <= 0 then return nil end
    local currency = u.Cost_Currency or "GameCash"

    local dmg = readStat(t, "Damage")
    local spd = readStat(t, "Speed")
    local dDmg = statInc(u, "Damage")
    local dSpd = statInc(u, "Speed")
    local dMoney = statInc(u, "Money") + statInc(u, "Income")

    local curDps = (spd > 0) and (dmg / spd) or dmg
    local nspd = spd + dSpd
    local ndmg = dmg + dDmg
    local newDps = (nspd > 0) and (ndmg / nspd) or ndmg
    local gainDps = newDps - curDps
    if gainDps < 0 then gainDps = 0 end

    local score = (gainDps + dMoney * CFG.IncomeValue) / cost
    score = score * kindWeight(item.kind, STAT.wave)

    return {
        item = item, cost = cost, currency = currency,
        gainDps = gainDps, gainMoney = dMoney,
        score = score, useSub = useSub, curLv = curLv,
    }
end

local function bestUpgrade()
    local c = ctx()
    if not c.towers then return nil end
    local best
    for _, t in ipairs(c.towers:GetChildren()) do
        local ow = t:FindFirstChild("Owner")
        local tn = t:FindFirstChild("TowerName")
        local rem = t:FindFirstChild("UpgradeRem")
        if ow and ow.Value == LP.Name and tn and rem then
            local meta = towerMeta(tn.Value)
            local item = {
                t = t, name = tn.Value, rem = rem,
                kind = (meta and meta.kind) or "attack",
            }
            local g = upgradeGain(item)
            if g and g.cost <= balance(g.currency)
               and (not best or g.score > best.score) then best = g end
        end
    end
    return best
end

local function doUpgrade(g)
    if not g or not g.item then return false end
    local ok = pcall(function()
        if g.useSub then g.item.rem:FireServer("Sub") else g.item.rem:FireServer() end
    end)
    if ok then STAT.upgraded = STAT.upgraded + 1 end
    task.wait(CFG.UpgradeGap)
    return ok
end

---------------------------------------------------------------------------
-- 录制 / 配置 / 回放
---------------------------------------------------------------------------
local REC_FILE = "dingzhi_record.json"
local REC = {
    active = false, spots = {}, configs = {},
    target = "配置1", mapKey = "", conn = nil, replaying = false,
}

local function mapKeyNow()
    local c = ctx()
    if not c.path then return "" end
    local n = 0
    for _, sub in ipairs({ "Start", "Nodes", "End" }) do
        local f = c.path:FindFirstChild(sub)
        if f then
            for _, d in ipairs(f:GetChildren()) do
                if d:IsA("BasePart") then n = n + 1 end
            end
        end
    end
    return tostring(n)
end

local function saveRecord()
    if type(writefile) ~= "function" then return false end
    local data = { configs = REC.configs, map = REC.mapKey }
    local ok, json = pcall(function()
        return game:GetService("HttpService"):JSONEncode(data)
    end)
    if not ok then return false end
    return (pcall(writefile, REC_FILE, json))
end

local function loadRecord()
    if type(readfile) ~= "function" then return false end
    local ok, raw = pcall(readfile, REC_FILE)
    if not ok or type(raw) ~= "string" then return false end
    local ok2, data = pcall(function()
        return game:GetService("HttpService"):JSONDecode(raw)
    end)
    if not ok2 or type(data) ~= "table" then return false end
    if type(data.configs) == "table" then REC.configs = data.configs end
    if type(data.spots) == "table" and #data.spots > 0 then
        REC.configs["配置1"] = { spots = data.spots, map = data.map or "" }
    end
    return true
end

loadRecord()

local function startRecord()
    local c = ctx()
    if not c.towers then return false, "场上没有塔容器" end
    if REC.active then return false, "已在录制中" end
    REC.spots = {}
    REC.mapKey = mapKeyNow()
    REC.active = true
    if REC.conn then pcall(function() REC.conn:Disconnect() end) end
    REC.conn = c.towers.ChildAdded:Connect(function(t)
        if not REC.active then return end
        task.spawn(function()
            task.wait(0.25)
            if not t or not t.Parent then return end
            local tn = t:FindFirstChild("TowerName")
            local hb = t:FindFirstChild("UnitHitbox")
            local ow = t:FindFirstChild("Owner")
            if tn and hb and ow and ow.Value == LP.Name then
                local pivot = t:GetPivot()
                local look = pivot.LookVector
                REC.spots[#REC.spots + 1] = {
                    x = pivot.Position.X, y = pivot.Position.Y, z = pivot.Position.Z,
                    name = tn.Value,
                    rot = math.deg(math.atan2(look.X, look.Z)),
                }
                log(string.format("录制 #%d %s (%.0f,%.0f,%.0f)",
                    #REC.spots, tn.Value, pivot.Position.X, pivot.Position.Y, pivot.Position.Z))
            end
        end)
    end)
    return true
end

local function stopRecord()
    REC.active = false
    if REC.conn then pcall(function() REC.conn:Disconnect() end); REC.conn = nil end
    if #REC.spots > 0 then
        REC.configs[REC.target] = { spots = REC.spots, map = REC.mapKey }
        saveRecord()
        log(string.format("录制完成 -> %s (%d 座)", REC.target, #REC.spots))
    end
    return true
end

local function findSlotByTower(towerName)
    for _, sid in ipairs(openSlots()) do
        local info = slotInfo(sid)
        if info and info.name == towerName then return sid end
    end
    return nil
end

local function startReplay(name)
    local cfg = REC.configs[name or REC.target]
    if not cfg or type(cfg.spots) ~= "table" or #cfg.spots == 0 then
        return false, "配置为空"
    end
    if REC.replaying then return false, "正在回放" end
    REC.replaying = true
    task.spawn(function()
        local i = 1
        while REC.replaying and i <= #cfg.spots do
            local sp = cfg.spots[i]
            local sid = findSlotByTower(sp.name)
            if not sid then
                log("跳过 #" .. i .. " " .. sp.name .. " (槽位没有)")
                i = i + 1
            else
                local info = slotInfo(sid)
                local cost = info and info.cost or 0
                local maxp = info and info.maxp or 99
                if placedCount(sp.name) >= maxp then
                    log("跳过 #" .. i .. " " .. sp.name .. " (已达上限)")
                    i = i + 1
                elseif cash() >= cost then
                    local sig = tostring(math.floor(LP.UserId * 142))
                    pcall(function()
                        RS.Remotes.PlaceTower:FireServer(
                            sid, Vector3.new(sp.x, sp.y, sp.z), sp.rot or 0, sig)
                    end)
                    task.wait(1.5)
                    i = i + 1
                else
                    task.wait(1.0)   -- 钱不够, 等
                end
            end
        end
        REC.replaying = false
        log("回放结束")
    end)
    return true
end

local function stopReplay()
    REC.replaying = false
end

local function deleteConfig(name)
    REC.configs[name or REC.target] = nil
    saveRecord()
end

local function configNames()
    local list = {}
    for k in pairs(REC.configs) do list[#list + 1] = k end
    table.sort(list)
    return list
end

---------------------------------------------------------------------------
-- 主循环
---------------------------------------------------------------------------
task.spawn(function()
    task.wait(2)
    local last = ""
    while running do
        STAT.cash = cash(); STAT.wave = wave()
        scan(false)
        if CFG.AutoPlace or CFG.AutoUpgrade then
            local pOk, pScore = placeOne(false, true)
            if not pOk or type(pScore) ~= "number" then pScore = -1 end
            local up = CFG.AutoUpgrade and bestUpgrade() or nil
            local upScore = up and up.score or -1

            if CFG.AutoUpgrade and up and upScore >= pScore then
                if doUpgrade(up) then
                    log(string.format("升级 %s(%s) %d->%d %s %d%s 分=%.3f",
                        up.item.name, up.item.kind, up.curLv, up.curLv + 1,
                        up.useSub and "副" or "主", up.cost, up.currency, upScore))
                end
            elseif CFG.AutoPlace and STAT.placed < CFG.MaxPlace and pOk then
                local ok, why = placeOne(false)
                if ok then log("成功 " .. why); last = ""
                elseif why ~= last then log("失败 " .. why); last = why end
            elseif CFG.AutoUpgrade and up then
                doUpgrade(up)
            end
        end
        if CFG.AutoWave then
            local ru = RS:FindFirstChild("Remotes")
            ru = ru and ru:FindFirstChild("ReadyUp")
            if ru then pcall(function() ru:FireServer() end) end
        end
        task.wait(CFG.PlaceInterval)
    end
end)

-- 自动传送
task.spawn(function()
    task.wait(3)
    local remotes = RS:FindFirstChild("Remotes")
    local endStats = remotes and remotes:FindFirstChild("EndStats")
    local rejoin = remotes and remotes:FindFirstChild("RejoinMatchEvent")
    if not (endStats and rejoin) then return end
    endStats.OnClientEvent:Connect(function()
        if not CFG.AutoTeleport then return end
        task.wait(6)
        pcall(function() rejoin:FireServer(true) end)
        log("结算完成, 自动传送")
    end)
end)

-- 传送重载登记
local function setupTeleportReload()
    local ok, q = pcall(function() return queue_on_teleport end)
    if not (ok and type(q) == "function") then
        log("queue_on_teleport 不可用, 传送后需手动重跑")
        return false
    end
    if CFG.ScriptURL ~= "" then
        local code = 'loadstring(game:HttpGet("' .. CFG.ScriptURL .. '"))()'
        if pcall(q, code) then log("已登记传送重载(URL)"); return true end
        return false
    end
    local ok2, src = pcall(function() return readfile("dingzhi.lua") end)
    if ok2 and type(src) == "string" and #src > 100 then
        if pcall(q, src) then log("已登记传送重载(本地)"); return true end
    end
    log("queue_on_teleport 可用, 但没有脚本来源")
    return false
end

task.spawn(function()
    task.wait(4)
    setupTeleportReload()
end)

---------------------------------------------------------------------------
-- WindUI
---------------------------------------------------------------------------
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
    Folder = "塔防", Size = UDim2.fromOffset(560, 480), Theme = "Dark",
})

local T1 = Window:Tab({ Title = "状态", Icon = "gauge" })
local S1 = T1:Section({ Title = "实时" })
local lbl
local okP, pObj = pcall(function() return S1:Paragraph({ Title = "数据", Desc = "..." }) end)
if okP then lbl = pObj end
task.spawn(function()
    while running do
        task.wait(1)
        local txt = string.format("金 %d | 波 %d | 放 %d | 升 %d | 录 %d | 格 %d/%d",
            STAT.cash, STAT.wave, STAT.placed, STAT.upgraded, #REC.spots,
            #SCAN.place, #SCAN.order)
        pcall(function()
            if lbl and lbl.SetDesc then lbl:SetDesc(txt)
            elseif lbl then lbl.Desc = txt end
        end)
    end
end)

local T2 = Window:Tab({ Title = "放塔", Icon = "castle" })
local S2 = T2:Section({ Title = "开关" })
S2:Toggle({
    Title = "自动放塔", Desc = "从出生点沿路铺开", Value = CFG.AutoPlace,
    Callback = function(v)
        CFG.AutoPlace = v
        saveConfig()
        log("自动放塔 " .. (v and "开" or "关"))
    end,
})
S2:Toggle({
    Title = "自动升级", Desc = "升级前比较放置收益", Value = CFG.AutoUpgrade,
    Callback = function(v)
        CFG.AutoUpgrade = v
        saveConfig()
        log("自动升级 " .. (v and "开" or "关"))
    end,
})
S2:Slider({ Title = "间隔(秒)", Value = { Min = 1, Max = 10, Default = 2.5 }, Step = 0.5,
    Callback = function(v) CFG.PlaceInterval = v; saveConfig() end })
S2:Slider({ Title = "最大数量", Value = { Min = 1, Max = 40, Default = 24 }, Step = 1,
    Callback = function(v) CFG.MaxPlace = v; saveConfig() end })
S2:Slider({ Title = "塔间距", Value = { Min = 2, Max = 15, Default = 5 }, Step = 1,
    Callback = function(v) CFG.MinGap = v; saveConfig() end })
S2:Slider({ Title = "前期波数", Value = { Min = 1, Max = 10, Default = 3 }, Step = 1,
    Callback = function(v) CFG.EarlyWaves = v; saveConfig() end })
S2:Slider({ Title = "离路禁放", Value = { Min = 1, Max = 12, Default = 3 }, Step = 1,
    Callback = function(v) CFG.PathClear = v; SCAN.key = ""; saveConfig() end })
S2:Slider({ Title = "贴路最远", Value = { Min = 4, Max = 20, Default = 8 }, Step = 1,
    Callback = function(v) CFG.PathMax = v; SCAN.key = ""; saveConfig() end })
S2:Slider({ Title = "收入塔退距", Value = { Min = 5, Max = 30, Default = 10 }, Step = 1,
    Callback = function(v) CFG.IncomeFar = v; saveConfig() end })
S2:Slider({ Title = "高度倍率", Value = { Min = 0.5, Max = 4, Default = 1 }, Step = 0.1,
    Callback = function(v) CFG.YMul = v; OFF_CACHE = {}; saveConfig() end })
S2:Slider({ Title = "升级间隔", Value = { Min = 0.1, Max = 2, Default = 0.4 }, Step = 0.1,
    Callback = function(v) CFG.UpgradeGap = v; saveConfig() end })
S2:Slider({ Title = "收入系数", Value = { Min = 0, Max = 2, Default = 0.5 }, Step = 0.1,
    Callback = function(v) CFG.IncomeValue = v; saveConfig() end })

local S3 = T2:Section({ Title = "策略" })
S3:Dropdown({
    Title = "选塔策略",
    Values = { "自动", "最强", "最便宜", "收入优先", "只要输出", "只要收入" },
    Value = CFG.Strategy,
    Callback = function(v) CFG.Strategy = v; saveConfig() end,
})
S3:Button({ Title = "重新扫描", Callback = function() SCAN.key = ""; scan(true) end })
S3:Button({ Title = "立即放一座", Callback = function()
    local ok2, why = placeOne(true)
    log((ok2 and "成功 " or "失败 ") .. why)
end })
S3:Button({ Title = "立即升级一次", Callback = function()
    local g = bestUpgrade()
    if g and doUpgrade(g) then log("升级 " .. g.item.name) end
end })
S3:Button({ Title = "诊断", Callback = function()
    scan(true)
    local towers = liveTowers()
    local mask = coveredMask(SCAN.order, towers)
    local cn = 0
    for i = 1, #SCAN.order do if mask[i] then cn = cn + 1 end end
    print(string.format("[诊断] 网格=%d 贴路=%d 路径=%d 已覆盖=%d 场上塔=%d 金币=%d",
        #SCAN.place, #SCAN.roadside, #SCAN.order, cn, #towers, cash()))
    for _, sid in ipairs(openSlots()) do
        local i, e = slotInfo(sid)
        if i then
            local cell, gain, total, why = bestSpot(i, SCAN.order, mask, towers)
            local tag = (i.kind == "hybrid" and "[前期]")
                     or (i.kind == "late" and "[后期]")
                     or (i.kind == "income" and "[纯收入]")
                     or (i.kind == "attack" and "[攻击]") or "[?]"
            print(string.format("  槽%s %s%s $%d 射程%.0f 高度%.1f %s",
                sid, i.name, tag, i.cost, i.range, towerOffset(i.name),
                cell and string.format("(%.0f,%.0f) 覆盖%d 新增%d", cell.x, cell.z, total, gain)
                     or tostring(why)))
        else
            print("  槽" .. sid .. " " .. tostring(e))
        end
    end
end })

local T3 = Window:Tab({ Title = "录制", Icon = "video" })
local S4 = T3:Section({ Title = "录制开关" })
S4:Toggle({
    Title = "录制放置",
    Desc = "只录制执行脚本的玩家放的塔",
    Value = false,
    Callback = function(v)
        if v then
            local ok, why = startRecord()
            if not ok then log("录制失败: " .. tostring(why)) end
        else
            stopRecord()
        end
    end,
})
S4:Dropdown({
    Title = "保存到配置",
    Values = { "配置1", "配置2", "配置3" },
    Value = REC.target,
    Callback = function(v) REC.target = v end,
})
S4:Button({ Title = "开始回放", Callback = function()
    local ok, why = startReplay(REC.target)
    log((ok and ("开始回放 " .. REC.target) or ("回放失败: " .. tostring(why))))
end })
S4:Button({ Title = "停止回放", Callback = function() stopReplay() end })
S4:Button({ Title = "删除当前配置", Callback = function()
    deleteConfig(REC.target)
    log("已删除 " .. REC.target)
end })

local T4 = Window:Tab({ Title = "对局", Icon = "swords" })
local S5 = T4:Section({ Title = "自动" })
S5:Toggle({ Title = "自动开波", Value = CFG.AutoWave,
    Callback = function(v) CFG.AutoWave = v; saveConfig() end })
S5:Toggle({
    Title = "自动传送", Desc = "结算后自动再来一局", Value = CFG.AutoTeleport,
    Callback = function(v) CFG.AutoTeleport = v; saveConfig() end,
})
S5:Button({ Title = "重置计数", Callback = function()
    STAT.placed, STAT.failed, STAT.upgraded = 0, 0, 0
end })

local T5 = Window:Tab({ Title = "设置", Icon = "settings" })
local S6 = T5:Section({ Title = "常规" })
S6:Toggle({ Title = "控制台日志", Value = true, Callback = function(v) CFG.Log = v end })
S6:Button({ Title = "停止脚本", Callback = function()
    running = false
    CFG.AutoPlace, CFG.AutoWave, CFG.AutoUpgrade = false, false, false
end })

pcall(function()
    WindUI:Notify({ Title = "塔防", Content = "加载完成", Duration = 4 })
end)
