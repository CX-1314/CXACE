-- 冰 · 分卷解密加载器（多线路 + 屏幕错误提示）
local players = game:GetService("Players")
local lp = players.LocalPlayer
local pg = lp and lp:WaitForChild("PlayerGui")
local diag = Instance.new("ScreenGui")
diag.Name = "CX_LoadDiag"
diag.ResetOnSpawn = false
diag.DisplayOrder = 2147483000
if pg then diag.Parent = pg else diag.Parent = game:GetService("CoreGui") end
local lbl = Instance.new("TextLabel")
lbl.Size = UDim2.new(1, -20, 0, 48)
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
    "https://raw.githubusercontent.com/CX-1314/CXACE/refs/heads/main/",
    "https://raw.githubusercontent.com/CX-1314/CXACE/main/",
    "https://cdn.jsdelivr.net/gh/CX-1314/CXACE@main/",
    "https://ghproxy.net/https://raw.githubusercontent.com/CX-1314/CXACE/main/",
}
local function fetch(name)
    for _, base in ipairs(bases) do
        local ok, res = pcall(function() return game:HttpGet(base .. name) end)
        if ok and type(res) == "string" and #res > 1000 then
            show("[CX] " .. name .. " 下载成功: " .. tostring(base))
            return res
        end
    end
    return nil
end

local a = fetch("ACX1.lua")
local b = a and fetch("ACX2.lua")
if not a or not b then
    show("[CX] 加载失败：ACX 分卷下载失败（网络/GitHub 无法访问）")
    return
end
local okDec, code = pcall(function() return dec(b64d(a .. b)) end)
if not okDec or type(code) ~= "string" or #code < 100 then
    show("[CX] 解密失败: " .. tostring(code))
    return
end
local fn, err = loadstring(code)
if not fn then
    show("[CX] 编译失败: " .. tostring(err))
    return
end
show("[CX] 已加载，执行中...")
local okRun, errRun = pcall(fn)
if not okRun then
    show("[CX] 运行出错: " .. tostring(errRun))
else
    diag:Destroy()
end
