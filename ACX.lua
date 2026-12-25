-- 冰 · 分卷解密加载器（同线路成对拉取 + 校验 + 多镜像回退）
local players = game:GetService("Players")
local lp = players.LocalPlayer
local pg = lp and lp:WaitForChild("PlayerGui")
local diag = Instance.new("ScreenGui")
diag.Name = "CX_LoadDiag"
diag.ResetOnSpawn = false
diag.DisplayOrder = 2147483000
if pg then diag.Parent = pg else diag.Parent = game:GetService("CoreGui") end
local lbl = Instance.new("TextLabel")
lbl.Size = UDim2.new(1, -20, 0, 60)
lbl.Position = UDim2.fromOffset(10, 10)
lbl.BackgroundColor3 = Color3.fromRGB(0, 0, 0)
lbl.BackgroundTransparency = 0.25
lbl.TextColor3 = Color3.fromRGB(255, 255, 255)
lbl.TextSize = 12
lbl.Font = Enum.Font.Code
lbl.TextXAlignment = Enum.TextXAlignment.Left
lbl.TextWrapped = true
lbl.Text = "[CX] 加载中..."
lbl.Parent = diag
local function show(t)
    lbl.Text = tostring(t)
    pcall(function() print("[CX] " .. tostring(t)) end)
end

local KEY = "bing-cx-2025"
local B = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local M = {}
for i = 1, #B do M[B:sub(i, i)] = i - 1 end
local function b64d(s)
    local o, acc, bits = {}, 0, 0
    for i = 1, #s do
        local v = M[s:sub(i, i)]
        if v then
            acc = acc * 64 + v
            bits = bits + 6
            while bits >= 8 do
                bits = bits - 8
                o[#o + 1] = string.char(math.floor(acc / (2 ^ bits)) % 256)
            end
            acc = acc % (2 ^ bits)
        end
    end
    return table.concat(o)
end
local function dec(s)
    local o = {}
    for i = 1, #s do
        o[i] = string.char((s:byte(i) - KEY:byte((i - 1) % #KEY + 1)) % 256)
    end
    return table.concat(o)
end

local bases = {
    "https://ghproxy.net/https://raw.githubusercontent.com/CX-1314/CXACE/main/",
    "https://gh-proxy.com/https://raw.githubusercontent.com/CX-1314/CXACE/main/",
    "https://raw.githubusercontent.com/CX-1314/CXACE/refs/heads/main/",
    "https://raw.githubusercontent.com/CX-1314/CXACE/main/",
    "https://cdn.jsdelivr.net/gh/CX-1314/CXACE@main/",
    "https://testingcf.jsdelivr.net/gh/CX-1314/CXACE@main/",
}

local finalFn, lastErr = nil, nil
for bi, base in ipairs(bases) do
    show("[CX] 尝试线路 " .. tostring(bi) .. "/" .. tostring(#bases) .. ": " .. base)
    local ok1, a = pcall(function() return game:HttpGet(base .. "ACX1.lua") end)
    local ok2, b = pcall(function() return game:HttpGet(base .. "ACX2.lua") end)
    if ok1 and ok2 and type(a) == "string" and type(b) == "string" and #a > 5000 and #b > 5000 then
        local okDec, code = pcall(function() return dec(b64d(a .. b)) end)
        if okDec and type(code) == "string" and #code > 1000 then
            local fn, err = loadstring(code)
            if fn then
                finalFn = fn
                lastErr = nil
                show("[CX] 线路 " .. tostring(bi) .. " 加载成功，执行中...")
                break
            else
                lastErr = "[CX] 编译失败(线路" .. tostring(bi) .. "): " .. tostring(err)
            end
        else
            lastErr = "[CX] 解密失败(线路" .. tostring(bi) .. ")"
        end
    else
        lastErr = "[CX] 下载失败(线路" .. tostring(bi) .. ")"
    end
    task.wait(0.2)
end

if not finalFn then
    show(lastErr or "[CX] 加载失败：所有线路均失败")
    return
end

local okRun, errRun = pcall(finalFn)
if not okRun then
    show("[CX] 运行出错: " .. tostring(errRun))
else
    diag:Destroy()
end
