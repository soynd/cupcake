if game:GetService("RunService"):IsServer() then
    local Players = game:GetService("Players")
    local HttpService = game:GetService("HttpService")
    local ReplicatedStorage = game:GetService("ReplicatedStorage")
    local MAX_PAYLOAD = 45056
    local PRESENCE_TTL = 90 * 60

    local old = rawget(_G, "CupcakeBetaSync")
    if old then
        old.stopped = true
        for _, conn in ipairs(old.connections or {}) do
            pcall(function() conn:Disconnect() end)
        end
        if old.folder then
            pcall(function() old.folder:Destroy() end)
        end
    end

    local folder = ReplicatedStorage:FindFirstChild("CupcakeBetaSyncV1")
    if folder then
        pcall(function() folder:Destroy() end)
    end
    folder = Instance.new("Folder")
    folder.Name = "CupcakeBetaSyncV1"

    local publish = Instance.new("RemoteEvent")
    publish.Name = "Publish"
    publish.Parent = folder
    local receive = Instance.new("RemoteEvent")
    receive.Name = "Receive"
    receive.Parent = folder
    local hello = Instance.new("RemoteEvent")
    hello.Name = "Hello"
    hello.Parent = folder
    local presence = Instance.new("RemoteEvent")
    presence.Name = "Presence"
    presence.Parent = folder

    local fits = {}
    local versions = {}
    local present = {}
    local connections = {}

    local function push(plr, uid)
        local entry = fits[uid]
        if entry then
            receive:FireClient(plr, uid, entry.json, entry.version)
        else
            receive:FireClient(plr, uid, "", versions[uid] or 0)
        end
    end

    local function broadcast(uid)
        local entry = fits[uid]
        if entry then
            receive:FireAllClients(uid, entry.json, entry.version)
        else
            receive:FireAllClients(uid, "", versions[uid] or 0)
        end
    end

    table.insert(connections, publish.OnServerEvent:Connect(function(plr, kind, payload)
        if not plr or not plr.Parent then return end
        local uid = plr.UserId
        if kind == "fit" then
            if type(payload) ~= "string" or #payload == 0 or #payload > MAX_PAYLOAD then return end
            local ok, decoded = pcall(function() return HttpService:JSONDecode(payload) end)
            if not ok or type(decoded) ~= "table" then return end
            versions[uid] = (versions[uid] or 0) + 1
            fits[uid] = {json = payload, version = versions[uid]}
            broadcast(uid)
        elseif kind == "reset" then
            versions[uid] = (versions[uid] or 0) + 1
            fits[uid] = nil
            broadcast(uid)
        end
    end))

    table.insert(connections, hello.OnServerEvent:Connect(function(plr)
        if not plr or not plr.Parent then return end
        for uid in pairs(fits) do
            push(plr, uid)
        end
    end))

    table.insert(connections, presence.OnServerEvent:Connect(function(plr, state)
        if not plr or not plr.Parent then return end
        local uid = plr.UserId
        if state == "off" then
            if present[uid] then
                present[uid] = nil
                presence:FireAllClients(uid, "off")
            end
            return
        end
        if state ~= "on" then return end
        local first = present[uid] == nil
        present[uid] = os.time()
        if not first then return end
        for puid in pairs(present) do
            if puid ~= uid then
                presence:FireClient(plr, puid, "on")
            end
        end
        presence:FireAllClients(uid, "on")
    end))

    table.insert(connections, Players.PlayerRemoving:Connect(function(plr)
        local uid = plr.UserId
        if present[uid] then
            present[uid] = nil
            presence:FireAllClients(uid, "off")
        end
        if fits[uid] then
            fits[uid] = nil
            versions[uid] = (versions[uid] or 0) + 1
            broadcast(uid)
        end
    end))

    folder.Parent = ReplicatedStorage
    local state = {folder = folder, connections = connections, stopped = false}
    _G.CupcakeBetaSync = state
    task.spawn(function()
        while not state.stopped do
            task.wait(30)
            if state.stopped then break end
            local now = os.time()
            for uid, seen in pairs(present) do
                if now - seen > PRESENCE_TTL then
                    present[uid] = nil
                    presence:FireAllClients(uid, "off")
                end
            end
        end
    end)
    return
end

local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local StarterGui = game:GetService("StarterGui")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local InsertService = game:GetService("InsertService")
local ContentProvider = game:GetService("ContentProvider")
local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
do
    if not game:IsLoaded() then
        pcall(function() game.Loaded:Wait() end)
    end
    local deadline = os.clock() + 60
    while not Players.LocalPlayer and os.clock() < deadline do
        task.wait(0.1)
    end
end

local player = Players.LocalPlayer
if not player then return end

if string.lower(tostring(player.Name)) == "00sq0"
    or string.lower(tostring(player.DisplayName)) == "00sq0" then
    pcall(function() player:Kick("You are not allowed to use this script.") end)
    return
end

local PATHS = {
    folder = "Cupcake",
    saves = "Cupcake/saves.json",
    settings = "Cupcake/settings.json",
    coreui = "Cupcake/coreui.json",
    source = "Cupcake/source.luau",
    teleportState = "Cupcake/teleport_state.json",
    teleportPayload = "Cupcake/teleport_payload.txt",
    reloadUrl = "Cupcake/reload_url.txt",
    legacy = {
        saves = "cupcake_saves.json",
        settings = "cupcake_settings.json",
        coreui = "cupcake_coreui.json",
    },
}
-- Fallback source used to re-run Cupcake after a teleport when the executor
-- gives us no local file. Change this if you host your own copy.
local RELOAD_URL = "https://raw.githubusercontent.com/soynd/cupcake/main/cupcake.luau"
-- Bump this whenever the re-execution logic changes. It lets the queued
-- loader recognise the fixed cached copy and refuse half-written/stale files.
local CUPCAKE_BUILD = "cupcake-2026-12-07-delta"
local CATALOG_PLACE_ID = 7041939546

local settings = {
    reexecuteOnTeleport = true,
    toggleKey = "Zero",
    blur = true,
    tint = true,
    fovChange = true,
    hideUis = true,
    serverSync = true,
    autoloadR15 = "",
    autoloadR6 = "",
    uiScale = 1,
    snow = true,
    showHitbox = false,
    bgUrl = "",
    circleBtnPos = {X = 1, Y = 1, OffsetX = -54, OffsetY = -54},
    device = UserInputService.TouchEnabled and "Mobile" or "PC",
}

_G.CupcakeRunId = ((_G.CupcakeRunId or 0) + 1) % 1000000
_G.CupcakeUnloaded = false
local myRunId = _G.CupcakeRunId

-- Warm cream and rose palette picked to match the bunny / Crisp-Lits background.
local M3 = {
    Background       = Color3.fromRGB(255, 247, 240),
    Surface          = Color3.fromRGB(255, 250, 246),
    SurfaceHigh      = Color3.fromRGB(252, 235, 224),
    SurfaceHighest   = Color3.fromRGB(246, 216, 202),
    Primary          = Color3.fromRGB(190, 80, 104),
    OnPrimary        = Color3.fromRGB(255, 255, 255),
    PrimaryHover     = Color3.fromRGB(205, 96, 120),
    Accent           = Color3.fromRGB(168, 67, 90),
    OnSurface        = Color3.fromRGB(74, 55, 48),
    OnSurfaceVariant = Color3.fromRGB(126, 101, 90),
    OnSurfaceFaint   = Color3.fromRGB(160, 136, 125),
    GlassLine        = Color3.fromRGB(226, 198, 185),
    GlassTint        = Color3.fromRGB(255, 245, 238),
    GlassGradientTop = Color3.fromRGB(255, 255, 255),
    GlassGradientBot = Color3.fromRGB(250, 236, 227),
    OutlineVariant   = Color3.fromRGB(216, 188, 174),
    Backdrop         = Color3.fromRGB(58, 44, 40),
    Error            = Color3.fromRGB(214, 83, 79),
    ErrorContainer   = Color3.fromRGB(251, 224, 222),
    Success          = Color3.fromRGB(111, 191, 115),
    Petal            = Color3.fromRGB(247, 190, 205),
    PreviewShadow    = Color3.fromRGB(196, 160, 146),
    PreviewAmbient   = Color3.fromRGB(216, 200, 190),
    BackdropTop      = Color3.fromRGB(72, 55, 49),
    BackdropBot      = Color3.fromRGB(40, 30, 27),
}

local cupcakeDefaultTheme = table.clone(M3)

-- Background picture support. Roblox can't load a raw image URL directly, so
-- the picture is downloaded once into the executor folder and converted with
-- getcustomasset/getsynasset. Users can paste any direct image link in Settings,
-- or use an rbxassetid:// they uploaded themselves.
local CUPCAKE_BG_DEFAULT_URL = "https://raw.githubusercontent.com/soynd/cupcake/refs/heads/main/cute_upscayl_4x_upscayl-standard-4x.png"
-- Optional: if you upload the default picture to Roblox yourself, put its
-- rbxassetid:// here and it will be used when no custom link is set.
local CUPCAKE_BG_ASSET_ID = ""
local cupcakeBgAssetByUrl = {}

local function cupBackgroundTrim(text)
    if type(text) ~= "string" then return "" end
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function cupIsDirectAsset(url)
    return url:match("^rbxassetid://%d+") ~= nil or url:match("^rbxthumb://") ~= nil
end

local function cupNormalizeImageUrl(url)
    -- Turn normal GitHub file pages into their raw download URL automatically.
    local user, repo, branch, path = url:match("^https?://github%.com/([^/]+)/([^/]+)/blob/([^/]+)/(.+)$")
    if user then
        return "https://raw.githubusercontent.com/" .. user .. "/" .. repo .. "/" .. branch .. "/" .. path
    end
    local rUser, rRepo, rBranch, rPath = url:match("^https?://github%.com/([^/]+)/([^/]+)/raw/([^/]+)/(.+)$")
    if rUser then
        return "https://raw.githubusercontent.com/" .. rUser .. "/" .. rRepo .. "/" .. rBranch .. "/" .. rPath
    end
    return url
end

local function cupBackgroundUrl()
    local raw = cupBackgroundTrim(settings.bgUrl)
    if raw ~= "" then return raw end
    if type(CUPCAKE_BG_ASSET_ID) == "string" and CUPCAKE_BG_ASSET_ID ~= "" then
        return CUPCAKE_BG_ASSET_ID
    end
    return CUPCAKE_BG_DEFAULT_URL
end

local function cupBackgroundExtension(url)
    local path = url:match("^[^?]+") or url
    local base = path:match("[^/]+$") or ""
    local ext = (base:match("%.([%a%d]+)$") or ""):lower()
    if ext == "jpeg" then ext = "jpg" end
    if ext ~= "png" and ext ~= "jpg" and ext ~= "gif" and ext ~= "webp" and ext ~= "bmp" then
        ext = "png"
    end
    return ext
end

local function cupBackgroundHash(text)
    local hash = 5381
    for i = 1, #text do
        hash = (hash * 33 + text:byte(i)) % 4294967296
    end
    return string.format("%08x", math.floor(hash))
end

local function cupLooksLikeImage(data)
    if type(data) ~= "string" or #data < 12 then return false end
    if data:sub(1, 8) == "\137PNG\r\n\26\n" then return true end
    if data:sub(1, 3) == "\255\216\255" then return true end
    local head = data:sub(1, 6)
    if head == "GIF87a" or head == "GIF89a" then return true end
    if data:sub(1, 4) == "RIFF" and data:sub(9, 12) == "WEBP" then return true end
    if data:sub(1, 2) == "BM" then return true end
    return false
end

local function cupBackgroundAsset(urlOverride)
    local url = cupBackgroundTrim(urlOverride)
    if url == "" then url = cupBackgroundUrl() end
    if cupIsDirectAsset(url) then return url end
    url = cupNormalizeImageUrl(url)
    if url:match("^https?://") == nil then url = CUPCAKE_BG_DEFAULT_URL end

    local cached = cupcakeBgAssetByUrl[url]
    if cached then return cached end

    local getCustom = nil
    if type(getcustomasset) == "function" then
        getCustom = getcustomasset
    elseif type(getsynasset) == "function" then
        getCustom = getsynasset
    end
    if not getCustom then return nil end

    local file = "CupcakeAssets/bg_" .. cupBackgroundHash(url) .. "." .. cupBackgroundExtension(url)
    local asset = nil
    pcall(function()
        if type(makefolder) == "function" and type(isfolder) == "function" then
            if not isfolder("CupcakeAssets") then makefolder("CupcakeAssets") end
        end

        local canCheck = type(writefile) == "function" and type(isfile) == "function"
        local valid = not canCheck
        if canCheck then
            valid = false
            if isfile(file) then
                if type(readfile) == "function" then
                    local readOk, content = pcall(readfile, file)
                    valid = readOk and cupLooksLikeImage(content)
                else
                    valid = true
                end
            end
            if not valid then
                local body = game:HttpGet(url)
                if cupLooksLikeImage(body) then
                    writefile(file, body)
                    valid = true
                end
            end
        end

        if valid then
            local ok, value = pcall(getCustom, file)
            if ok and type(value) == "string" and value ~= "" then
                asset = value
            end
        end
    end)

    if asset then cupcakeBgAssetByUrl[url] = asset end
    return asset
end

-- Recolour the whole UI from the background picture. A small downscaled copy is
-- read through EditableImage, then we build a soft tinted palette that keeps the
-- cream-card look but borrows the picture's hue instead of always being rose.
local cupcakeThemeByAsset = {}

local function cupHsv(h, s, v)
    return Color3.fromHSV((h % 1 + 1) % 1, math.clamp(s, 0, 1), math.clamp(v, 0, 1))
end

local function cupPaletteFromColors(avg, accent, dark)
    if typeof(avg) ~= "Color3" then return nil end
    if typeof(accent) ~= "Color3" then accent = avg end
    local h, s, v = accent:ToHSV()
    local neutral = s < 0.05
    if neutral then s = 0 end

    if dark then
        local function tinted(sat, val)
            return cupHsv(h, math.min(s * sat, 0.40), val)
        end
        local primaryS = neutral and 0 or math.clamp(s, 0.46, 0.82)
        local primaryV = neutral and 0.90 or math.clamp(math.max(v, 0.5) + 0.20, 0.72, 0.90)

        return {
            Background       = tinted(0.18, 0.100),
            Surface          = tinted(0.15, 0.135),
            SurfaceHigh      = tinted(0.22, 0.180),
            SurfaceHighest   = tinted(0.28, 0.240),
            Primary          = cupHsv(h, primaryS, primaryV),
            PrimaryHover     = cupHsv(h, primaryS, math.min(primaryV + 0.06, 0.98)),
            Accent           = cupHsv(h, math.min(primaryS + 0.06, 0.92), math.min(primaryV + 0.04, 0.96)),
            OnPrimary        = tinted(0.20, 0.10),
            OnSurface        = tinted(0.10, 0.94),
            OnSurfaceVariant = tinted(0.16, 0.74),
            OnSurfaceFaint   = tinted(0.20, 0.56),
            GlassLine        = tinted(0.26, 0.32),
            GlassTint        = tinted(0.16, 0.12),
            GlassGradientTop = tinted(0.16, 0.20),
            GlassGradientBot = tinted(0.20, 0.10),
            OutlineVariant   = tinted(0.26, 0.32),
            Backdrop         = tinted(0.35, 0.04),
            BackdropTop      = tinted(0.30, 0.13),
            BackdropBot      = tinted(0.40, 0.03),
            Error            = Color3.fromRGB(255, 146, 136),
            ErrorContainer   = Color3.fromRGB(86, 34, 36),
            Success          = Color3.fromRGB(142, 220, 154),
            Petal            = neutral and cupHsv(h, 0, 0.34) or cupHsv(h, math.clamp(math.max(s, 0.20), 0, 0.46), 0.40),
            PreviewShadow    = tinted(0.25, 0.03),
            PreviewAmbient   = tinted(0.20, 0.62),
        }
    end

    local primaryS = neutral and 0 or math.clamp(s, 0.44, 0.78)
    local primaryV = math.clamp(v, 0.46, 0.62)
    local function tinted(sat, val)
        return cupHsv(h, math.min(s * sat, 0.42), val)
    end

    return {
        Background       = tinted(0.14, 0.988),
        Surface          = tinted(0.10, 1),
        SurfaceHigh      = tinted(0.30, 0.965),
        SurfaceHighest   = tinted(0.42, 0.91),
        Primary          = cupHsv(h, primaryS, primaryV),
        PrimaryHover     = cupHsv(h, primaryS, math.min(primaryV + 0.07, 0.72)),
        Accent           = cupHsv(h, math.min(primaryS + 0.06, 0.9), math.max(primaryV - 0.08, 0.3)),
        OnPrimary        = Color3.fromRGB(255, 255, 255),
        OnSurface        = tinted(0.50, 0.27),
        OnSurfaceVariant = tinted(0.40, 0.47),
        OnSurfaceFaint   = tinted(0.32, 0.62),
        GlassLine        = tinted(0.34, 0.86),
        GlassTint        = tinted(0.12, 1),
        GlassGradientTop = tinted(0.06, 1),
        GlassGradientBot = tinted(0.26, 0.97),
        OutlineVariant   = tinted(0.34, 0.80),
        Backdrop         = tinted(0.55, 0.22),
        BackdropTop      = tinted(0.48, 0.29),
        BackdropBot      = tinted(0.60, 0.15),
        Error            = Color3.fromRGB(214, 83, 79),
        ErrorContainer   = Color3.fromRGB(251, 224, 222),
        Success          = Color3.fromRGB(111, 191, 115),
        Petal            = neutral and cupHsv(h, 0, 0.93) or cupHsv(h, math.clamp(math.max(s, 0.22), 0, 0.55), 0.93),
        PreviewShadow    = tinted(0.34, 0.70),
        PreviewAmbient   = tinted(0.16, 0.92),
    }
end

local function cupPaletteFromAsset(asset)
    if type(asset) ~= "string" or asset == "" then return nil end
    local cached = cupcakeThemeByAsset[asset]
    if cached then return cached end

    local ok, palette = pcall(function()
        local AssetService = game:GetService("AssetService")
        if not AssetService then return nil end
        local src = nil
        local okUri, uriImage = pcall(function()
            return AssetService:CreateEditableImageAsync(Content.fromUri(asset))
        end)
        if okUri then src = uriImage end
        if not src then
            local id = asset:match("rbxassetid://(%d+)") or asset:match("^(%d+)$")
            if id then
                local okId, idImage = pcall(function()
                    return AssetService:CreateEditableImageAsync(Content.fromAssetId(tonumber(id)))
                end)
                if okId then src = idImage end
            end
        end
        if not src then return nil end
        local sw, sh = src.Size.X, src.Size.Y
        if sw < 1 or sh < 1 then
            src:Destroy()
            return nil
        end

        local side = 40
        local small = AssetService:CreateEditableImage({Size = Vector2.new(side, side)})
        small:DrawImageTransformed(Vector2.zero, Vector2.new(side / sw, side / sh), 0, src, {
            CombineType = Enum.ImageCombineType.Overwrite,
            PivotPoint = Vector2.zero,
        })
        src:Destroy()
        local pixels = small:ReadPixelsBuffer(Vector2.zero, small.Size)
        small:Destroy()

        local tr, tg, tb, tn = 0, 0, 0, 0
        local ar, ag, ab, aw = 0, 0, 0, 0
        for i = 0, side * side - 1 do
            local o = i * 4
            local r = buffer.readu8(pixels, o)
            local g = buffer.readu8(pixels, o + 1)
            local b = buffer.readu8(pixels, o + 2)
            local a = buffer.readu8(pixels, o + 3)
            if a >= 128 then
                tr, tg, tb, tn = tr + r, tg + g, tb + b, tn + 1
                local _, ps, pv = Color3.fromRGB(r, g, b):ToHSV()
                if ps >= 0.16 and pv >= 0.10 and pv <= 0.95 then
                    local w = ps * (1 - math.abs(pv - 0.55))
                    ar, ag, ab, aw = ar + r * w, ag + g * w, ab + b * w, aw + w
                end
            end
        end
        if tn == 0 then return nil end

        local avg = Color3.fromRGB(tr / tn, tg / tn, tb / tn)
        local accent = aw > 0 and Color3.fromRGB(ar / aw, ag / aw, ab / aw) or avg
        -- Pick a light or dark Material-style theme from the picture's overall
        -- brightness so a dark photo does not get a glaring white UI.
        local luma = 0.2126 * avg.R + 0.7152 * avg.G + 0.0722 * avg.B
        return cupPaletteFromColors(avg, accent, luma < 0.50)
    end)

    if ok and type(palette) == "table" then
        cupcakeThemeByAsset[asset] = palette
        return palette
    end
    return nil
end

local function cupApplyPalette(palette)
    if type(palette) ~= "table" then return false end
    -- Start from the default theme so a dark build cannot leave dark surfaces
    -- behind when switching back to a light background.
    for key, value in pairs(cupcakeDefaultTheme) do
        M3[key] = value
    end
    for key, value in pairs(palette) do
        if cupcakeDefaultTheme[key] ~= nil and typeof(value) == "Color3" then
            M3[key] = value
        end
    end
    return true
end

local function cupResetPalette()
    for key, value in pairs(cupcakeDefaultTheme) do
        M3[key] = value
    end
end

local function cupApplyTheme()
    -- The bundled bunny picture already has a hand-tuned rose theme. Only sample
    -- colours when the user picked their own picture, so the default UI keeps
    -- its cream/rose look and startup never waits on a big download.
    local raw = cupBackgroundTrim(settings.bgUrl)
    local hasOverride = type(CUPCAKE_BG_ASSET_ID) == "string" and CUPCAKE_BG_ASSET_ID ~= ""
    if raw == "" and not hasOverride then
        cupResetPalette()
        return false
    end

    local asset = cupBackgroundAsset()
    local palette = asset and cupPaletteFromAsset(asset) or nil
    if palette then
        cupApplyPalette(palette)
        return true
    end
    cupResetPalette()
    return false
end

-- Opening a normal link (GitHub, Discord, ...) through GuiService is rejected
-- by Roblox unless the domain is allowlisted. Executors usually expose their
-- own opener; if not, fall back to the Linking message bus.
local function cupUrlHost(url)
    local host = url:match("^%a+://([^/]+)") or ""
    return (host:gsub(":%d+$", ""):lower())
end

local function cupIsWhitelistedUrl(url)
    local host = cupUrlHost(url)
    if host == "roblox.com" or host:match("%.roblox%.com$") then return true end
    if host == "youtube.com" or host:match("%.youtube%.com$") then
        return url:match("youtube%.com/watch") ~= nil
    end
    if host == "stripe.com" or host:match("%.stripe%.com$") then return true end
    if host == "vnggames.com" or host:match("%.vnggames%.com$") then return true end
    return false
end

local function cupExecutorEnv()
    local env = _G
    if type(getgenv) == "function" then
        local ok, genv = pcall(getgenv)
        if ok and type(genv) == "table" then env = genv end
    end
    return env
end

local function cupGlobal(env, name)
    local value = rawget(env, name)
    if value == nil and env ~= _G then value = rawget(_G, name) end
    return value
end

local function cupCopyText(text)
    local directGetters = {
        function() return setclipboard end,
        function() return toclipboard end,
        function() return setrbxclipboard end,
        function() return SetClipboard end,
    }
    for _, get in ipairs(directGetters) do
        local got, fn = pcall(get)
        if got and type(fn) == "function" then
            local ok = pcall(fn, text)
            if ok then return true end
        end
    end
    local tableGetters = {
        function() return clipboard end,
        function() return Clipboard end,
        function() return syn end,
        function() return fluxus end,
        function() return solara end,
        function() return secure end,
        function() return cliptext end,
    }
    local methods = {"set", "settext", "setClipboard", "write", "setText"}
    for _, get in ipairs(tableGetters) do
        local got, t = pcall(get)
        if got and type(t) == "table" then
            for _, name in ipairs(methods) do
                local fn = t[name]
                if type(fn) == "function" then
                    local ok = pcall(fn, text)
                    if ok then return true end
                end
            end
        end
    end

    local env = cupExecutorEnv()
    local globals = {"setclipboard", "toclipboard", "setrbxclipboard", "SetClipboard"}
    for _, name in ipairs(globals) do
        local fn = cupGlobal(env, name)
        if type(fn) == "function" then
            local ok = pcall(fn, text)
            if ok then return true end
        end
    end
    local tables = {"clipboard", "Clipboard", "syn", "fluxus", "solara", "secure", "cliptext"}
    for _, tname in ipairs(tables) do
        local t = cupGlobal(env, tname)
        if type(t) == "table" then
            for _, name in ipairs(methods) do
                local fn = t[name]
                if type(fn) == "function" then
                    local ok = pcall(fn, text)
                    if ok then return true end
                end
            end
        end
    end
    return false
end

local function cupOpenBrowser(url)
    if type(url) ~= "string" or url == "" then return false end
    if not (url:match("^https?://") or cupIsDirectAsset(url)) then return false end

    local names = {
        "openurl", "OpenUrl", "openURL", "open_url", "OpenURL",
        "openbrowser", "OpenBrowser", "open_page", "OpenPage",
        "open_web", "OpenWebUrl", "open_link", "OpenLink",
        "openBrowser", "openWebPage", "browser", "OpenInBrowser",
        "open_browser", "OpenBrowserWindow", "openBrowserWindow",
        "openExternal", "open_external", "launchurl", "launch_url",
        "url_open", "open_url_in_browser", "openfile", "open_file",
    }
    local tried = {}
    local function try(fn)
        if tried[fn] then return false end
        tried[fn] = true
        local ok, res = pcall(fn, url)
        return ok and res ~= false
    end

    -- Direct references work even when the executor keeps its globals outside
    -- of _G (which rawget would miss). Getters keep nil entries from breaking
    -- the ipairs loop.
    local directGetters = {
        function() return openurl end,
        function() return OpenUrl end,
        function() return openURL end,
        function() return open_url end,
        function() return OpenURL end,
        function() return openbrowser end,
        function() return OpenBrowser end,
        function() return open_page end,
        function() return OpenPage end,
        function() return open_web end,
        function() return OpenWebUrl end,
        function() return open_link end,
        function() return OpenLink end,
        function() return openBrowser end,
        function() return openWebPage end,
        function() return browser end,
        function() return OpenInBrowser end,
        function() return open_browser end,
        function() return OpenBrowserWindow end,
        function() return openBrowserWindow end,
        function() return openExternal end,
        function() return open_external end,
        function() return launchurl end,
        function() return launch_url end,
        function() return url_open end,
        function() return open_url_in_browser end,
    }
    for _, get in ipairs(directGetters) do
        local got, fn = pcall(get)
        if got and type(fn) == "function" and try(fn) then return true end
    end
    local directTableGetters = {
        function() return syn end,
        function() return fluxus end,
        function() return delta end,
        function() return krnl end,
        function() return hydrogen end,
        function() return apollonium end,
        function() return secure end,
        function() return http end,
        function() return solara end,
        function() return apex end,
    }
    for _, get in ipairs(directTableGetters) do
        local got, t = pcall(get)
        if got and type(t) == "table" then
            for _, name in ipairs(names) do
                local fn = t[name]
                if type(fn) == "function" and try(fn) then return true end
            end
        end
    end

    local env = cupExecutorEnv()
    for _, name in ipairs(names) do
        local fn = cupGlobal(env, name)
        if type(fn) == "function" and try(fn) then return true end
    end
    for _, tname in ipairs({"syn", "fluxus", "delta", "krnl", "hydrogen", "apollonium", "secure", "http", "solara", "apex"}) do
        local t = cupGlobal(env, tname)
        if type(t) == "table" then
            for _, name in ipairs(names) do
                local fn = t[name]
                if type(fn) == "function" and try(fn) then return true end
            end
        end
    end

    if cupIsWhitelistedUrl(url) then
        local ok = pcall(function() GuiService:OpenBrowserWindow(url) end)
        if ok then return true end
    end

    -- LinkingService:OpenUrl is what Roblox's own links use. It is protected for
    -- normal scripts, but executors run with a high enough identity to call it.
    local called, opened = pcall(function()
        local linking = game:GetService("LinkingService")
        if linking and linking.OpenUrl then
            return linking:OpenUrl(url)
        end
        error("no LinkingService")
    end)
    if called and opened ~= false then return true, false end

    -- Desktop executors that expose os.execute can hand the URL to the OS.
    -- Apex on Linux has no documented opener, so this is the main chance there.
    local osLib = cupGlobal(env, "os")
    if type(osLib) ~= "table" then osLib = os end
    local getenv = type(osLib) == "table" and osLib.getenv
    local sys = type(getenv) == "function" and tostring(getenv("OS") or ""):lower() or ""
    local unixUrl = "'" .. url:gsub("'", "'\\''") .. "'"
    local command
    if sys:find("windows") then
        command = "cmd /c start \"\" \"" .. url:gsub('"', "%%22") .. "\""
    elseif sys:find("mac") or sys:find("darwin") then
        command = "open " .. unixUrl
    else
        command = "xdg-open " .. unixUrl
    end

    if type(osLib) == "table" and type(osLib.execute) == "function" then
        local ok = pcall(osLib.execute, command)
        if ok then return true, false end
    end
    -- Some Linux builds block os.execute but still expose io.popen.
    local ioLib = cupGlobal(env, "io")
    if type(ioLib) ~= "table" then ioLib = rawget(_G, "io") end
    if type(ioLib) == "table" and type(ioLib.popen) == "function" then
        local started, handle = pcall(ioLib.popen, command)
        if started then
            if handle and type(handle) == "userdata" then pcall(function() handle:close() end) end
            return true, false
        end
    end

    -- Universal fallback used by Roblox's own Linking core package. We cannot
    -- tell whether the browser actually opened, so report it as unreliable.
    local published = pcall(function()
        local bus = game:GetService("MessageBusService")
        bus:Publish(bus:GetMessageId("Linking", "openURLRequest"), {url = url})
    end)
    if published then return true, false end

    return false
end

local savedAvatars = {}
local currentGui = nil
local cupcakeActiveTab = "avatars"
local cupcakeSettingsScroll = 0

local function cupApplyBackground(imageLabel)
    if not imageLabel then
        local gui = currentGui
        local win = gui and gui:FindFirstChild("MainWindow")
        imageLabel = win and win:FindFirstChild("BackgroundPicture")
    end
    if not imageLabel then return end

    local token = (imageLabel:GetAttribute("CupcakeBgToken") or 0) + 1
    imageLabel:SetAttribute("CupcakeBgToken", token)
    task.spawn(function()
        local asset = cupBackgroundAsset()
        if imageLabel.Parent and imageLabel:GetAttribute("CupcakeBgToken") == token then
            imageLabel.Image = asset or ""
        end
    end)
end

local circleGuiRef = nil
local isGuiOpen = true
local startSnow, stopSnow = nil, nil
local showToastRef = nil
local lastAppliedAvatarData = nil
local originalAvatarData = nil
local scriptUnloaded = false
local toggleConn, guiCharacterConn, cameraViewportConn, cameraChangedConn

local hiddenPartOriginals = {}
local hiddenDecalOriginals = {}
local hiddenWrapOriginals = {}
local ORIG_PART_ATTR = "CupcakeOrigTransparency"
local ORIG_DECAL_ATTR = "CupcakeOrigDecalTransparency"
local ORIG_WRAP_ATTR = "CupcakeOrigWrapEnabled"
local HIDDEN_UI_ATTR = "CupcakeHiddenUi"

local function originalPartTransparency(part)
    local t = hiddenPartOriginals[part]
    if t ~= nil then return t end
    local a = part:GetAttribute(ORIG_PART_ATTR)
    if a ~= nil then return a end
    return part.Transparency
end

local function originalDecalTransparency(decal)
    local t = hiddenDecalOriginals[decal]
    if t ~= nil then return t end
    local a = decal:GetAttribute(ORIG_DECAL_ATTR)
    if a ~= nil then return a end
    return decal.Transparency
end

local function notify(title, text, dur, isError)
    local msg = tostring(title or "Cupcake")
    if text and text ~= "" then
        msg = msg .. ": " .. tostring(text)
    end
    if showToastRef then
        showToastRef(msg)
    end
end

local function hasFS()
    return type(writefile) == "function" and type(readfile) == "function" and type(isfile) == "function"
end

local CupStore = {}
do
    local function ensureFolder()
        if not hasFS() then return end
        if type(isfolder) == "function" and type(makefolder) == "function" then
            local exists = false
            pcall(function() exists = isfolder(PATHS.folder) end)
            if not exists then pcall(function() makefolder(PATHS.folder) end) end
        end
        for key, legacy in pairs(PATHS.legacy) do
            local dest = PATHS[key]
            if not isfile(dest) and isfile(legacy) then
                local ok, content = pcall(function() return readfile(legacy) end)
                if ok and type(content) == "string" then
                    pcall(function() writefile(dest, content) end)
                end
            end
        end
    end

    local function getFolder(parent, name)
        local folder = parent:FindFirstChild(name)
        if folder and folder:IsA("Folder") then return folder end
        if folder then return nil end
        folder = Instance.new("Folder")
        folder.Name = name
        folder.Parent = parent
        return folder
    end

    local function rootFolder()
        local root = workspace:FindFirstChild("Cupcake")
        if root and not root:IsA("Folder") then
            root = workspace:FindFirstChild("CupcakeClient")
        end
        if not root then
            root = Instance.new("Folder")
            root.Name = "Cupcake"
            root.Parent = workspace
        end
        root:SetAttribute("CupcakeOwned", true)
        return root
    end

    local function syncValue(parent, name, value)
        local obj = parent:FindFirstChild(name)
        local class = type(value) == "boolean" and "BoolValue"
            or type(value) == "number" and "NumberValue"
            or type(value) == "string" and "StringValue"
            or nil
        if not class then return end
        if not obj or obj.ClassName ~= class then
            if obj then obj:Destroy() end
            obj = Instance.new(class)
            obj.Name = name
            obj.Parent = parent
        end
        obj.Value = value
    end

    function CupStore.ensure()
        ensureFolder()
    end

    function CupStore.runtime()
        return getFolder(rootFolder(), "Runtime")
    end

    function CupStore.syncSettings()
        local root = rootFolder()
        local settingsFolder = getFolder(root, "Settings")
        local mirrored = {}
        for key, value in pairs(settings) do
            if type(value) == "boolean" or type(value) == "number" or type(value) == "string" then
                syncValue(settingsFolder, key, value)
                mirrored[key] = true
            end
        end
        local okSettings, settingsJson = pcall(function() return HttpService:JSONEncode(settings) end)
        if okSettings then syncValue(settingsFolder, "JSON", settingsJson) end
        mirrored.JSON = true
        for _, child in ipairs(settingsFolder:GetChildren()) do
            if not mirrored[child.Name] then child:Destroy() end
        end
    end

    function CupStore.syncSaves()
        local root = rootFolder()
        local fitsFolder = getFolder(root, "SavedFits")
        local okSaves, savesJson = pcall(function() return HttpService:JSONEncode(savedAvatars) end)
        if okSaves then syncValue(fitsFolder, "JSON", savesJson) end
        local seen = {}
        for name, data in pairs(savedAvatars) do
            local okFit, fitJson = pcall(function() return HttpService:JSONEncode(data) end)
            if okFit then
                local fit = fitsFolder:FindFirstChild(name)
                if not fit or not fit:IsA("StringValue") then
                    if fit then fit:Destroy() end
                    fit = Instance.new("StringValue")
                    fit.Name = name
                    fit.Parent = fitsFolder
                end
                fit.Value = fitJson
                fit:SetAttribute("SavedName", name)
                seen[name] = true
            end
        end
        for _, child in ipairs(fitsFolder:GetChildren()) do
            if child:IsA("StringValue") and not seen[child.Name] then child:Destroy() end
        end
    end

    function CupStore.sync()
        CupStore.syncSettings()
        CupStore.syncSaves()
    end
end

local function saveFile(name, data)
    if not hasFS() then return false end
    CupStore.ensure()
    local ok, json = pcall(function() return HttpService:JSONEncode(data) end)
    if ok then writefile(name, json); return true end
    return false
end

local function loadFile(name)
    if not hasFS() then return nil end
    CupStore.ensure()
    if not isfile(name) then return nil end
    local ok, data = pcall(function() return HttpService:JSONDecode(readfile(name)) end)
    if ok then return data end
    return nil
end

local function saveSettings()
    if hasFS() then saveFile(PATHS.settings, settings) end
    CupStore.syncSettings()
end

local function saveSaves()
    if hasFS() then saveFile(PATHS.saves, savedAvatars) end
    CupStore.syncSaves()
end

local function loadSettings()
    if not hasFS() then CupStore.syncSettings() return end
    local data = loadFile(PATHS.settings)
    if data then
        if type(data.reexecuteOnTeleport) == "boolean" then
            settings.reexecuteOnTeleport = data.reexecuteOnTeleport
        end
        if type(data.blur) == "boolean" then
            settings.blur = data.blur
        end
        if type(data.noTint) == "boolean" then
            settings.tint = not data.noTint
        end
        if type(data.tint) == "boolean" then
            settings.tint = data.tint
        end
        if type(data.noFov) == "boolean" then
            settings.fovChange = not data.noFov
        end
        if type(data.fovChange) == "boolean" then
            settings.fovChange = data.fovChange
        end
        if type(data.noHideUis) == "boolean" then
            settings.hideUis = not data.noHideUis
        end
        if type(data.hideUis) == "boolean" then
            settings.hideUis = data.hideUis
        end
        if type(data.serverSync) == "boolean" then
            settings.serverSync = data.serverSync
        end
        if type(data.autoloadR15) == "string" then
            settings.autoloadR15 = data.autoloadR15
        elseif type(data.autoloadName) == "string" then
            settings.autoloadR15 = data.autoloadName
        end
        if type(data.autoloadR6) == "string" then
            settings.autoloadR6 = data.autoloadR6
        end
        if type(data.toggleKey) == "string" then
            local okKey, kc = pcall(function() return Enum.KeyCode[data.toggleKey] end)
            if okKey and kc and kc ~= Enum.KeyCode.Unknown then
                settings.toggleKey = data.toggleKey
            end
        end
        if data.device == "Mobile" or data.device == "PC" then
            settings.device = data.device
        end
        if type(data.uiScale) == "number" then
            settings.uiScale = math.clamp(data.uiScale, 0.75, 1.25)
        end
        if type(data.snow) == "boolean" then
            settings.snow = data.snow
        end
        if type(data.showHitbox) == "boolean" then
            settings.showHitbox = data.showHitbox
        end
        if type(data.bgUrl) == "string" then
            settings.bgUrl = data.bgUrl
        end
        if data.circleBtnPos then
            settings.circleBtnPos = data.circleBtnPos
        end
    end
    CupStore.syncSettings()
end

local function vec3(arr)
    return Vector3.new(arr[1], arr[2], arr[3])
end

local function deserializeColor(arr)
    return Color3.new(arr[1], arr[2], arr[3])
end

local function cupEnum(enumTable, saved)
    if type(saved) ~= "string" then return nil end
    local name = saved:match("%.([^%.]+)$") or saved
    local ok, val = pcall(function() return enumTable[name] end)
    if ok then return val end
    return nil
end

local function tableCount(t)
    local c = 0
    for _ in pairs(t) do c = c + 1 end
    return c
end

local HUMANOID_SCALE_TO_DESC = {
    BodyTypeScale = "BodyTypeScale",
    BodyDepthScale = "DepthScale",
    BodyHeightScale = "HeightScale",
    BodyProportionScale = "ProportionScale",
    BodyWidthScale = "WidthScale",
    HeadScale = "HeadScale",
}

local function formatTime()
    local t = os.date("*t")
    return string.format("%02d:%02d", t.hour, t.min)
end

local function detectDevice()
    local vp = workspace.CurrentCamera.ViewportSize
    local isTouch = UserInputService.TouchEnabled
    return isTouch and (vp.X < 900 or vp.Y < 600)
end

local function getUiScale()
    local vp = workspace.CurrentCamera.ViewportSize
    local baseW, baseH = 520, 400
    local fit = math.min(vp.X / baseW, vp.Y / baseH) * 0.92
    local scale = math.clamp(fit, 0.5, 1.0)
    if detectDevice() then
        scale = math.min(scale, 0.78)
    end
    local userScale = tonumber(settings.uiScale) or 1

    return math.clamp(math.min(scale * userScale, fit), 0.4, 1.3)
end

local function serializePart(part)
    local d = {
        Name = part.Name,
        Size = {part.Size.X, part.Size.Y, part.Size.Z},
        Color = {part.Color.R, part.Color.G, part.Color.B},
        Material = tostring(part.Material),
        Transparency = originalPartTransparency(part),
        Reflectance = part.Reflectance,
        CastShadow = part.CastShadow,
        CanCollide = part.CanCollide,
        _class = part.ClassName,
    }
    if part:IsA("Part") and part.Shape then
        pcall(function() d.Shape = tostring(part.Shape) end)
    end
    if part:IsA("MeshPart") then
        pcall(function() d.MeshId = part.MeshId end)
        pcall(function() d.TextureID = part.TextureID end)
    end
    return d
end

local function serializeMesh(mesh)
    if mesh:IsA("SpecialMesh") then
        return {
            _class = "SpecialMesh",
            MeshType = tostring(mesh.MeshType),
            MeshId = mesh.MeshId,
            TextureId = mesh.TextureId,
            Scale = {mesh.Scale.X, mesh.Scale.Y, mesh.Scale.Z},
            Offset = {mesh.Offset.X, mesh.Offset.Y, mesh.Offset.Z},
            VertexColor = mesh.VertexColor and {mesh.VertexColor.X, mesh.VertexColor.Y, mesh.VertexColor.Z} or nil,
        }
    elseif mesh:IsA("BlockMesh") then
        return {
            _class = "BlockMesh",
            Scale = {mesh.Scale.X, mesh.Scale.Y, mesh.Scale.Z},
            Offset = {mesh.Offset.X, mesh.Offset.Y, mesh.Offset.Z},
            VertexColor = mesh.VertexColor and {mesh.VertexColor.X, mesh.VertexColor.Y, mesh.VertexColor.Z} or nil,
        }
    elseif mesh:IsA("CylinderMesh") then
        return {
            _class = "CylinderMesh",
            Scale = {mesh.Scale.X, mesh.Scale.Y, mesh.Scale.Z},
            Offset = {mesh.Offset.X, mesh.Offset.Y, mesh.Offset.Z},
        }
    end
    return nil
end

local function serializeDecal(decal)
    return {
        _class = decal.ClassName,
        Name = decal.Name,
        Texture = decal.Texture,
        Face = tostring(decal.Face),
        Transparency = originalDecalTransparency(decal),
        Color3 = {decal.Color3.R, decal.Color3.G, decal.Color3.B},
    }
end

local function serializeAttachment(att)
    return {
        _class = "Attachment",
        Name = att.Name,
        Position = {att.Position.X, att.Position.Y, att.Position.Z},
        Orientation = {att.Orientation.X, att.Orientation.Y, att.Orientation.Z},
        Axis = att.Axis and {att.Axis.X, att.Axis.Y, att.Axis.Z} or nil,
        SecondaryAxis = att.SecondaryAxis and {att.SecondaryAxis.X, att.SecondaryAxis.Y, att.SecondaryAxis.Z} or nil,
    }
end

local function serializeWeld(weld)
    local c0, c1 = weld.C0, weld.C1
    return {
        _class = weld.ClassName,
        Name = weld.Name,
        Part0Name = weld.Part0 and weld.Part0.Name or nil,
        Part1Name = weld.Part1 and weld.Part1.Name or nil,
        C0 = c0 and {c0:GetComponents()} or nil,
        C1 = c1 and {c1:GetComponents()} or nil,
    }
end

local function serializeWrapLayer(wl)
    return {_class = "WrapLayer", Name = wl.Name, Order = wl.Order, Puffiness = wl.Puffiness}
end

local function serializeWrapTarget(wt)
    local cage, import, cageId
    pcall(function() cage = wt.CageOrigin end)
    pcall(function() import = wt.ImportOrigin end)
    pcall(function() cageId = wt.CageMeshId end)
    return {
        _class = "WrapTarget",
        Name = wt.Name,
        Stiffness = wt.Stiffness,
        CageMeshId = cageId,
        CageOrigin = cage and {cage:GetComponents()} or nil,
        ImportOrigin = import and {import:GetComponents()} or nil,
    }
end

local function serializeSurfaceAppearance(sa)
    return {_class = "SurfaceAppearance", ColorMap = sa.ColorMap, MetalnessMap = sa.MetalnessMap, NormalMap = sa.NormalMap, RoughnessMap = sa.RoughnessMap}
end

local function buildMesh(parent, mdata)
    if not mdata then return nil end
    local mesh = nil
    if mdata._class == "SpecialMesh" then
        mesh = Instance.new("SpecialMesh")
        pcall(function() local t = cupEnum(Enum.MeshType, mdata.MeshType); if t then mesh.MeshType = t end end)
        if mdata.MeshId then mesh.MeshId = mdata.MeshId end
        if mdata.TextureId then mesh.TextureId = mdata.TextureId end
        if mdata.Scale then mesh.Scale = vec3(mdata.Scale) end
        if mdata.Offset then mesh.Offset = vec3(mdata.Offset) end
        if mdata.VertexColor then mesh.VertexColor = vec3(mdata.VertexColor) end
    elseif mdata._class == "BlockMesh" then
        mesh = Instance.new("BlockMesh")
        if mdata.Scale then mesh.Scale = vec3(mdata.Scale) end
        if mdata.Offset then mesh.Offset = vec3(mdata.Offset) end
        if mdata.VertexColor then mesh.VertexColor = vec3(mdata.VertexColor) end
    elseif mdata._class == "CylinderMesh" then
        mesh = Instance.new("CylinderMesh")
        if mdata.Scale then mesh.Scale = vec3(mdata.Scale) end
        if mdata.Offset then mesh.Offset = vec3(mdata.Offset) end
    end
    if mesh then mesh.Parent = parent end
    return mesh
end

local function buildDecal(parent, ddata)
    local decal = Instance.new(ddata._class == "Texture" and "Texture" or "Decal")
    decal.Name = ddata.Name or decal.Name
    decal.Texture = ddata.Texture
    if ddata.Face then pcall(function() local f = cupEnum(Enum.NormalId, ddata.Face); if f then decal.Face = f end end) end
    if ddata.Transparency ~= nil then decal.Transparency = ddata.Transparency end
    if ddata.Color3 then decal.Color3 = deserializeColor(ddata.Color3) end
    decal.Parent = parent
    return decal
end

local function cupFaceTextureValue(value)
    if type(value) == "string" and value ~= "" then return value end
    if type(value) == "number" and value > 0 then return "rbxassetid://" .. tostring(math.floor(value)) end
    return nil
end

local function cupFaceLikeName(name)
    local lower = string.lower(tostring(name or ""))
    if lower == "face" then return true end
    if lower:find("surface", 1, true) then return false end
    return lower:find("face", 1, true) ~= nil
end

local function cupIsFaceObject(obj)
    if not (obj:IsA("Decal") or obj:IsA("Texture")) then return false end
    if cupFaceLikeName(obj.Name) then return true end
    local ok, face = pcall(function() return obj.Face end)
    return ok and face == Enum.NormalId.Front
end

local function cupSavedFaceTexture(data)
    if type(data) ~= "table" then return nil end
    local direct = cupFaceTextureValue(data.face)
    if direct then return direct end
    local headData = data.parts and data.parts.Head
    local children = headData and headData.children
    if type(children) == "table" then
        for _, child in ipairs(children) do
            if (child._class == "Decal" or child._class == "Texture") and cupFaceLikeName(child.Name) then
                local texture = cupFaceTextureValue(child.Texture)
                if texture then return texture end
            end
        end
    end
    -- Some avatars (especially ones built from a HumanoidDescription) keep the
    -- face only in description.Face, not as a captured Head decal.
    if type(data.description) == "table" then
        local descFace = cupFaceTextureValue(data.description.Face)
        if descFace then return descFace end
    end
    return nil
end

local function cupCollectFaces(head)
    local faces = {}
    if not head then return faces end
    for _, child in ipairs(head:GetChildren()) do
        if cupIsFaceObject(child) then table.insert(faces, child) end
    end
    return faces
end

local R6Face = {}
do
    local function isFaceAccessory(obj)
        if not obj or not obj:IsA("Accessory") then return false end
        local ok, accessoryType = pcall(function() return obj.AccessoryType end)
        if ok and accessoryType == Enum.AccessoryType.Face then return true end
        local name = string.lower(tostring(obj.Name or ""))
        return name:find("face", 1, true) ~= nil and name:find("surface", 1, true) == nil
    end

    local function headOverlayName(name)
        local lower = string.lower(tostring(name or ""))
        return lower:find("qualityheadface", 1, true) ~= nil
            or lower:find("qualityheadskin", 1, true) ~= nil
    end

    local function overlayExpectations(data)
        local expected = {}
        if type(data) ~= "table" or type(data.parts) ~= "table" then return expected end
        for name, pdata in pairs(data.parts) do
            if headOverlayName(name) then expected[name] = pdata end
        end
        return expected
    end

    local function applyHeadOverlays(char, data)
        local expected = overlayExpectations(data)
        for _, child in ipairs(char:GetChildren()) do
            if child:IsA("BasePart") and headOverlayName(child.Name) then
                local pdata = expected[child.Name]
                if not pdata then
                    pcall(function() child:Destroy() end)
                else
                    if child:IsA("MeshPart") then
                        if pdata._class == "Part" then
                            pcall(function() child.MeshId = "" end)
                            pcall(function() child.TextureID = "" end)
                        else
                            if pdata.MeshId and pdata.MeshId ~= "" then pcall(function() child.MeshId = pdata.MeshId end) end
                            if pdata.TextureID ~= nil then pcall(function() child.TextureID = pdata.TextureID end) end
                        end
                    end
                    if pdata.Transparency ~= nil then pcall(function() child.Transparency = pdata.Transparency end) end
                    if pdata.Reflectance ~= nil then pcall(function() child.Reflectance = pdata.Reflectance end) end
                    if pdata.Color then pcall(function() child.Color = deserializeColor(pdata.Color) end) end
                    for _, faceChild in ipairs(child:GetChildren()) do
                        if faceChild:IsA("Decal") or faceChild:IsA("Texture") then
                            pcall(function() faceChild:Destroy() end)
                        end
                    end
                end
            end
        end
    end

    local function enforceFaceAccessories(char, allowed)
        if not char then return end
        for _, child in ipairs(char:GetChildren()) do
            if isFaceAccessory(child) and not allowed[child.Name] then
                pcall(function() child:Destroy() end)
            end
        end
    end

    function R6Face.isAccessory(obj)
        return isFaceAccessory(obj)
    end

    function R6Face.applyOverlays(char, data)
        applyHeadOverlays(char, data)
    end

    function R6Face.enforceAccessories(char, allowed)
        enforceFaceAccessories(char, allowed)
    end

    function R6Face.allowedAccessories(data)
        local allowed = {}
        if type(data) ~= "table" then return allowed end
        for _, adata in ipairs(data.accessoriesManual or {}) do
            local name = tostring(adata.Name or "")
            local accessoryType = tostring(adata.accessoryType or "")
            if name ~= "" and (accessoryType:find("Face", 1, true) or string.lower(name):find("face", 1, true)) then
                allowed[name] = true
            end
        end
        return allowed
    end
end

local function cupApplyFace(head, data, clearWhenMissing)
    if not head then return nil end
    local texture = cupSavedFaceTexture(data)
    local faces = cupCollectFaces(head)
    if texture then
        local primary = faces[1]
        if primary then
            pcall(function()
                primary.Name = "face"
                primary.Texture = texture
                primary.Face = Enum.NormalId.Front
                primary.Transparency = 0
            end)
        else
            primary = Instance.new("Decal")
            primary.Name = "face"
            primary.Texture = texture
            primary.Face = Enum.NormalId.Front
            primary.Parent = head
        end
        for index = 2, #faces do
            pcall(function() faces[index]:Destroy() end)
        end
        return texture
    end
    if clearWhenMissing then
        for _, face in ipairs(faces) do
            pcall(function() face:Destroy() end)
        end
    end
    return nil
end

local sizeHoldEpoch = 0
local r6FaceGuard = nil

local function cupBumpSizeEpoch()
    sizeHoldEpoch = sizeHoldEpoch + 1
end

local function cupHoldSize(part, size, duration)
    if not part or not size then return end
    local epoch = sizeHoldEpoch
    pcall(function() part.Size = size end)
    task.spawn(function()
        local deadline = os.clock() + (duration or 1)
        while epoch == sizeHoldEpoch and os.clock() < deadline do
            task.wait(0.1)
            if part.Parent then
                pcall(function()
                    if part.Size ~= size then part.Size = size end
                end)
            end
        end
    end)
end

local function stopR6FaceGuard()
    local guard = r6FaceGuard
    r6FaceGuard = nil
    if not guard then return end
    if guard.conn then pcall(function() guard.conn:Disconnect() end) end
    if guard.headConn then pcall(function() guard.headConn:Disconnect() end) end
end

local function enforceR6FaceGuard()
    local guard = r6FaceGuard
    if not guard then return end
    if myRunId ~= _G.CupcakeRunId or not guard.char or guard.char ~= player.Character or not guard.char.Parent then
        stopR6FaceGuard()
        return
    end
    if guard.data then
        R6Face.enforceAccessories(guard.char, guard.allowedFaces or {})
        R6Face.applyOverlays(guard.char, guard.data)
    end
    local head = guard.head
    if not head or not head.Parent then
        head = guard.char:FindFirstChild("Head")
        guard.head = head
    end
    if not head then return end
    local faces = cupCollectFaces(head)
    if guard.texture then
        local primary = faces[1]
        if not primary then
            primary = Instance.new("Decal")
            primary.Name = "face"
            primary.Texture = guard.texture
            primary.Face = Enum.NormalId.Front
            primary.Parent = head
        elseif primary.Texture ~= guard.texture or primary.Transparency > 0 then
            pcall(function()
                primary.Name = "face"
                primary.Texture = guard.texture
                primary.Face = Enum.NormalId.Front
                primary.Transparency = 0
            end)
        end
        for index = 2, #faces do
            pcall(function() faces[index]:Destroy() end)
        end
    else
        for _, face in ipairs(faces) do
            if face.Transparency < 1 then
                pcall(function() face.Transparency = 1 end)
            end
        end
    end
end

local function startR6FaceGuard(char, data, allowedFaces)
    stopR6FaceGuard()
    if scriptUnloaded or not char then return end
    local head = char:FindFirstChild("Head")
    if not head then return end
    local guard = {
        char = char,
        head = head,
        data = data,
        texture = cupSavedFaceTexture(data),
        allowedFaces = allowedFaces or R6Face.allowedAccessories(data),
    }
    r6FaceGuard = guard
    enforceR6FaceGuard()
    guard.conn = char.DescendantAdded:Connect(function(child)
        if child:IsA("Accessory") or child:IsA("BasePart")
            or child:IsA("Decal") or child:IsA("Texture") then
            task.defer(enforceR6FaceGuard)
        end
    end)
    guard.headConn = char.ChildAdded:Connect(function(child)
        if child.Name == "Head" then
            guard.head = child
            task.defer(enforceR6FaceGuard)
        end
    end)
    task.spawn(function()
        while r6FaceGuard == guard do
            task.wait(0.5)
            enforceR6FaceGuard()
        end
    end)
end

local function buildAttachment(parent, adata)
    local att = Instance.new("Attachment")
    att.Name = adata.Name
    if adata.Position then att.Position = vec3(adata.Position) end
    if adata.Orientation then att.Orientation = vec3(adata.Orientation) end
    if adata.Axis then att.Axis = vec3(adata.Axis) end
    if adata.SecondaryAxis then att.SecondaryAxis = vec3(adata.SecondaryAxis) end
    att.Parent = parent
    return att
end

local function buildWeld(parent, wdata, char)
    local weld = Instance.new(wdata._class == "Motor6D" and "Motor6D" or "Weld")
    weld.Name = wdata.Name or weld.Name
    if wdata.C0 then weld.C0 = CFrame.new(unpack(wdata.C0)) end
    if wdata.C1 then weld.C1 = CFrame.new(unpack(wdata.C1)) end
    if char and wdata.Part0Name and wdata.Part1Name then
        local p0 = char:FindFirstChild(wdata.Part0Name)
        local p1 = char:FindFirstChild(wdata.Part1Name)
        if p0 and p1 then
            weld.Part0 = p0
            weld.Part1 = p1
        end
    end
    weld.Parent = parent
    return weld
end

local function buildWrapLayer(parent, wdata)
    if not parent:IsA("MeshPart") then return nil end
    local wl = Instance.new("WrapLayer")
    wl.Name = wdata.Name or "WrapLayer"
    if wdata.Order ~= nil then wl.Order = wdata.Order end
    if wdata.Puffiness ~= nil then wl.Puffiness = wdata.Puffiness end
    local ok = pcall(function() wl.Parent = parent end)
    if not ok then wl:Destroy() return nil end
    return wl
end

local function buildWrapTarget(parent, wdata)
    if not parent:IsA("MeshPart") then return nil end

    local wt = nil
    if wdata.Name then
        local existing = parent:FindFirstChild(wdata.Name)
        if existing and existing:IsA("WrapTarget") then wt = existing end
    end
    if not wt then
        local existing = parent:FindFirstChildOfClass("WrapTarget")
        if existing then wt = existing end
    end
    if not wt then
        wt = Instance.new("WrapTarget")
        wt.Name = wdata.Name or "WrapTarget"
        local ok = pcall(function() wt.Parent = parent end)
        if not ok then wt:Destroy() return nil end
    end
    if wdata.Stiffness ~= nil then pcall(function() wt.Stiffness = wdata.Stiffness end) end
    if wdata.CageMeshId and wdata.CageMeshId ~= "" then
        pcall(function() wt.CageMeshId = wdata.CageMeshId end)
    end
    if wdata.CageOrigin then
        pcall(function() wt.CageOrigin = CFrame.new(unpack(wdata.CageOrigin)) end)
    end
    if wdata.ImportOrigin then
        pcall(function() wt.ImportOrigin = CFrame.new(unpack(wdata.ImportOrigin)) end)
    end
    return wt
end

local function buildSurfaceAppearance(parent, sdata)
    if not parent:IsA("MeshPart") then return nil end
    local sa = Instance.new("SurfaceAppearance")
    if sdata.ColorMap then sa.ColorMap = sdata.ColorMap end
    if sdata.MetalnessMap then sa.MetalnessMap = sdata.MetalnessMap end
    if sdata.NormalMap then sa.NormalMap = sdata.NormalMap end
    if sdata.RoughnessMap then sa.RoughnessMap = sdata.RoughnessMap end
    sa.Parent = parent
    return sa
end

local function sanitizeAccessoryPhysics(accessory)
    for _, part in pairs(accessory:GetDescendants()) do
        if part:IsA("BasePart") then
            part.CanCollide = false
            part.CanTouch = false
            part.CanQuery = false
            part.Massless = true
            part.Anchored = false
        end
    end
end

CupStore.teleport = (function()
    local TeleportService = game:GetService("TeleportService")
    local queued = false
    local queuedAt = 0
    local detectedLocalPath = nil
    local onTeleportConn = nil
    local teleportFailedConn = nil

    local function trim(s)
        if type(s) ~= "string" then return "" end
        return (s:gsub("^%s+", ""):gsub("%s+$", ""))
    end

    local function getQueueFn()
        local direct = {
            function() return queue_on_teleport end,
            function() return queueonteleport end,
            function() return queueteleport end,
            function() return queueTeleport end,
            function() return queue_teleport end,
            function() return queue_for_teleport end,
        }
        for _, getter in ipairs(direct) do
            local ok, fn = pcall(getter)
            if ok and type(fn) == "function" then return fn end
        end
        local tableGetters = {
            function() return syn end,
            function() return fluxus end,
            function() return delta end,
            function() return Delta end,
            function() return DeltaX end,
            function() return krnl end,
            function() return hydrogen end,
            function() return codex end,
            function() return solara end,
            function() return vegax end,
            function() return arceus end,
        }
        local methods = {"queue_on_teleport", "queueonteleport", "queueteleport", "queueTeleport", "queue_for_teleport"}
        for _, getter in ipairs(tableGetters) do
            local ok, tbl = pcall(getter)
            if ok and type(tbl) == "table" then
                for _, m in ipairs(methods) do
                    if type(tbl[m]) == "function" then return tbl[m] end
                end
            end
        end
        local env = cupExecutorEnv()
        for _, name in ipairs({"queue_on_teleport", "queueonteleport", "queueteleport", "queueTeleport", "queue_teleport", "queue_for_teleport"}) do
            local fn = cupGlobal(env, name)
            if type(fn) == "function" then return fn end
        end
        for _, tname in ipairs({"syn", "fluxus", "delta", "Delta", "DeltaX", "krnl", "hydrogen", "codex", "solara", "vegax", "arceus"}) do
            local tbl = cupGlobal(env, tname)
            if type(tbl) == "table" then
                for _, m in ipairs(methods) do
                    if type(tbl[m]) == "function" then return tbl[m] end
                end
            end
        end
        return nil
    end

    local detectedSourceUrl = nil
    local detectedSourceUrlChecked = false
    local detectedLocalExact = false

    local function looksLikeCupcakeSource(src)
        return type(src) == "string" and #src > 10000
            and src:find("CupcakePart2", 1, true) ~= nil
            and src:find("CupcakeRunId", 1, true) ~= nil
    end

    -- Cheap structural check. We deliberately do NOT compile the whole file
    -- here: Cupcake is ~450 KB, and compiling every candidate file on a phone
    -- froze the executor before the UI ever appeared. The queued loader still
    -- compiles once and reports any real syntax error on screen.
    local function sourceIsUsable(src)
        return looksLikeCupcakeSource(src)
    end

    local function isHttpUrl(value)
        local clean = trim(value)
        clean = clean:gsub("^[@=]", "")
        if clean:match("^https?://%S+$") then return clean end
        return nil
    end

    local function detectLoadedUrl()
        local env = cupExecutorEnv()
        local keys = {
            "CupcakeReloadUrl", "CUPCAKE_RELOAD_URL",
            "CupcakeSourceUrl", "CUPCAKE_SOURCE_URL",
            "CupcakeUrl", "CUPCAKE_URL",
            "CupcakeSource", "CUPCAKE_SOURCE",
            "ScriptUrl", "ScriptURL", "SCRIPT_URL",
        }
        for _, key in ipairs(keys) do
            local url = isHttpUrl(cupGlobal(env, key))
            if url then return url end
        end

        if type(debug) == "table" and type(debug.info) == "function" then
            for level = 1, 24 do
                local ok, source = pcall(debug.info, level, "s")
                if not ok then break end
                local url = isHttpUrl(source)
                if url then return url end
            end
        end
        return nil
    end

    local function detectSourceUrl()
        if detectedSourceUrlChecked then return detectedSourceUrl end
        detectedSourceUrlChecked = true
        detectedSourceUrl = detectLoadedUrl() or isHttpUrl(RELOAD_URL)
        return detectedSourceUrl
    end

    local function getReloadUrl()
        local candidates = {}
        local env = cupExecutorEnv()
        for _, key in ipairs({
            "CupcakeReloadUrl", "CUPCAKE_RELOAD_URL",
            "CupcakeSourceUrl", "CUPCAKE_SOURCE_URL",
            "CupcakeUrl", "CUPCAKE_URL",
            "CupcakeSource", "CUPCAKE_SOURCE",
        }) do
            table.insert(candidates, isHttpUrl(cupGlobal(env, key)))
        end
        table.insert(candidates, detectSourceUrl())
        table.insert(candidates, isHttpUrl(RELOAD_URL))
        -- Do NOT read Cupcake/reload_url.txt any more. It was written by the
        -- old "Teleport reload URL" setting, so it can point at an ancient
        -- broken copy and keep re-running that after every teleport.
        for _, url in ipairs(candidates) do
            if url then return url end
        end
        return ""
    end

    local function cacheLocalSource()
        if not hasFS() then return nil, false end
        CupStore.ensure()

        if detectedLocalPath and isfile(detectedLocalPath) then
            return detectedLocalPath, detectedLocalExact
        end

        -- Only a file the script was actually loaded from counts as exact.
        -- Other cupcake*.lua files lying around the workspace may be old
        -- versions, and loading one of those after a teleport is what caused
        -- the weird parse/`Visible` errors on mobile executors.
        local function cacheExact(content)
            if not sourceIsUsable(content) then return nil end
            local existing = isfile(PATHS.source) and select(2, pcall(readfile, PATHS.source)) or nil
            if existing ~= content then
                local wrote = pcall(writefile, PATHS.source, content)
                if not wrote or not isfile(PATHS.source) then return nil end
            end
            if not isfile(PATHS.source) then return nil end
            detectedLocalPath = PATHS.source
            detectedLocalExact = true
            return PATHS.source
        end

        local env = cupExecutorEnv()
        local envSrc = cupGlobal(env, "CupcakeSource") or cupGlobal(env, "CUPCAKE_SOURCE")
        if type(envSrc) == "string" then
            local cached = cacheExact(envSrc)
            if cached then return cached, true end
        end

        -- Some mobile executors publish the running script's path through a
        -- global instead of debug.info. Only accept it if the file really is
        -- Cupcake, so an unrelated script can't win.
        for _, key in ipairs({"__FILE__", "SCRIPT_PATH", "ScriptPath", "scriptPath", "CupcakePath", "CupcakeFile", "CUPCAKE_FILE"}) do
            local filePath = cupGlobal(env, key)
            if type(filePath) == "string" then
                local clean = filePath:gsub("^@", "")
                if clean ~= "" and not clean:match("^%[") and not clean:match("^https?://") and isfile(clean) then
                    local readOk, content = pcall(readfile, clean)
                    if readOk then
                        local cached = cacheExact(content)
                        if cached then return cached, true end
                    end
                end
            end
        end

        if type(debug) == "table" and type(debug.info) == "function" then
            for level = 1, 24 do
                local ok, srcName = pcall(debug.info, level, "s")
                if not ok then break end
                if type(srcName) == "string" and srcName ~= "" then
                    local clean = srcName:gsub("^@", "")
                    if not clean:match("^%[") and not clean:match("^https?://") and isfile(clean) then
                        local readOk, content = pcall(readfile, clean)
                        if readOk then
                            local cached = cacheExact(content)
                            if cached then return cached, true end
                        end
                    end
                end
            end
        end

        -- Mobile executors often run a script straight from the paste editor,
        -- so there is no file path and no URL. If the clipboard still holds
        -- this exact build, cache that. The build marker makes a false match
        -- essentially impossible. Only do this when the feature is enabled.
        if settings.reexecuteOnTeleport then
            for _, name in ipairs({
                "getclipboard", "getclipboardtext", "getClipboard", "getClipboardText",
                "readclipboard", "readClipboard", "get_clipboard", "getClipboardContents",
            }) do
                local fn = cupGlobal(env, name)
                if type(fn) == "function" then
                    local okClip, text = pcall(fn)
                    if okClip and type(text) == "string"
                        and text:find(CUPCAKE_BUILD, 1, true)
                        and looksLikeCupcakeSource(text) then
                        local cached = cacheExact(text)
                        if cached then return cached, true end
                    end
                end
            end
        end

        -- A previous cache or a nearby file. Flagged as not exact so a
        -- detected source URL still wins over it.
        for _, path in ipairs({PATHS.source, "Cupcake/cupcake.luau", "cupcake.luau", "cupcake.lua"}) do
            if isfile(path) then
                local readOk, content = pcall(readfile, path)
                if readOk and sourceIsUsable(content) then
                    detectedLocalPath = path
                    detectedLocalExact = false
                    return path, false
                end
            end
        end

        if type(listfiles) == "function" then
            for _, dir in ipairs({"", "scripts", "Scripts", "autoexec", "Cupcake"}) do
                local okList, entries = pcall(listfiles, dir)
                if okList and type(entries) == "table" then
                    for _, entry in ipairs(entries) do
                        local low = tostring(entry):lower()
                        if low:find("cupcake", 1, true) and (low:sub(-5) == ".luau" or low:sub(-4) == ".lua" or low:sub(-4) == ".txt") then
                            if isfile(entry) then
                                local readOk, content = pcall(readfile, entry)
                                if readOk and sourceIsUsable(content) then
                                    detectedLocalPath = entry
                                    detectedLocalExact = false
                                    return entry, false
                                end
                            end
                        end
                    end
                end
            end
        end

        return nil, false
    end

    -- Payload queued for the next place. Executors run this before the place
    -- has finished loading, and we cannot see their console on mobile, so it
    -- is deliberately self-contained: wait for the player, try the local copy
    -- first, fall back to the URL, validate the bytes, and draw any failure on
    -- screen instead of dying silently.
    local QUEUE_LOADER = [==[local function __cupErr(msg)
    pcall(function()
        local P = game:GetService("Players")
        local lp = P.LocalPlayer
        local t0 = os.clock()
        while not lp and os.clock() - t0 < 20 do task.wait(0.1); lp = P.LocalPlayer end
        if not lp then return end
        local pg = lp:FindFirstChild("PlayerGui")
        if not pg then pg = lp:WaitForChild("PlayerGui", 10) end
        if not pg then return end
        local old = pg:FindFirstChild("CupcakeLoadError")
        if old then old:Destroy() end
        local g = Instance.new("ScreenGui")
        g.Name = "CupcakeLoadError"
        g.ResetOnSpawn = false
        g.DisplayOrder = 2147483647
        g.IgnoreGuiInset = true
        local f = Instance.new("Frame")
        f.Size = UDim2.new(0.94, 0, 0.42, 0)
        f.Position = UDim2.new(0.03, 0, 0.29, 0)
        f.BackgroundColor3 = Color3.fromRGB(46, 14, 14)
        f.BackgroundTransparency = 0.05
        f.BorderSizePixel = 0
        f.Parent = g
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(0, 10)
        c.Parent = f
        local t = Instance.new("TextLabel")
        t.Size = UDim2.new(1, -20, 1, -20)
        t.Position = UDim2.new(0, 10, 0, 10)
        t.BackgroundTransparency = 1
        t.TextWrapped = true
        t.TextXAlignment = Enum.TextXAlignment.Left
        t.TextYAlignment = Enum.TextYAlignment.Top
        t.TextColor3 = Color3.fromRGB(255, 224, 224)
        t.TextSize = 13
        t.Font = Enum.Font.Code
        t.Text = "Cupcake re-run failed after teleport:\n\n" .. tostring(msg)
        t.Parent = f
        local b = Instance.new("TextButton")
        b.Size = UDim2.new(0, 70, 0, 26)
        b.Position = UDim2.new(1, -78, 0, 8)
        b.BackgroundColor3 = Color3.fromRGB(96, 34, 34)
        b.BorderSizePixel = 0
        b.Text = "Close"
        b.TextColor3 = Color3.fromRGB(255, 236, 236)
        b.TextSize = 12
        b.Font = Enum.Font.GothamBold
        b.Parent = f
        b.MouseButton1Click:Connect(function() g:Destroy() end)
        g.Parent = pg
    end)
end

local __ok, __err = xpcall(function()
    local P = game:GetService("Players")
    local t0 = os.clock()
    while not P.LocalPlayer and os.clock() - t0 < 20 do task.wait(0.1) end
    if not game:IsLoaded() then pcall(function() game.Loaded:Wait() end) end

    local __path = %q
    local __url = %q
    local __build = %q
    local __src
    local __why = ""

    local function __readFile(p, needBuild)
        if p == "" or type(isfile) ~= "function" or type(readfile) ~= "function" then return nil end
        if not isfile(p) then return nil end
        local ok, body = pcall(readfile, p)
        if not ok or type(body) ~= "string" or #body < 10000 or not body:find("CupcakePart2", 1, true) then return nil end
        if needBuild and not body:find(__build, 1, true) then return nil end
        return body
    end

    -- A copy written by the fixed version is the safest source: stable path,
    -- and the build marker proves it isn't a half-written leftover.
    __src = __readFile("Cupcake/source.luau", true)
    if not __src then __src = __readFile(__path, false) end
    if not __src and __path ~= "" then __why = __why .. "local file unusable; " end

    if not __src and __url ~= "" then
        if type(game.HttpGet) ~= "function" then
            __why = __why .. "executor has no game:HttpGet; "
        else
            local ok, body = pcall(function() return game:HttpGet(__url) end)
            if ok and type(body) == "string" and #body > 10000 and body:find("CupcakePart2", 1, true) then
                __src = body
            else
                __why = __why .. "HTTP fetch failed; "
            end
        end
    elseif not __src then
        __why = __why .. "no URL configured; "
    end

    if not __src then error(__why .. "no usable Cupcake source") end
    if type(loadstring) ~= "function" then error("executor has no loadstring") end
    local __fn, __ce = loadstring(__src)
    if type(__fn) ~= "function" then error("compile error: " .. tostring(__ce)) end
    return __fn()
end, function(e)
    local tb = ""
    pcall(function() tb = debug.traceback("", 2) end)
    return tostring(e) .. "\n" .. tb
end)

if not __ok then __cupErr(__err) end]==]

    local function buildQueuePayload(localPath, url)
        return string.format(QUEUE_LOADER, localPath or "", url or "", CUPCAKE_BUILD)
    end

    -- The copy we wrote from an exact source. Requiring the build marker means
    -- a stale file from an older/broken version is never chosen over the URL.
    local function readStableSource()
        if not hasFS() or not isfile(PATHS.source) then return nil end
        local ok, body = pcall(readfile, PATHS.source)
        if ok and type(body) == "string" and looksLikeCupcakeSource(body)
            and body:find(CUPCAKE_BUILD, 1, true) then
            return PATHS.source
        end
        return nil
    end

    local function buildLoaderPayload()
        local localPath, exact = cacheLocalSource()

        -- Prefer the exact script we are currently running. If we were loaded
        -- from a URL instead, use that URL - never an old cupcake file that
        -- happens to be sitting in the executor workspace.
        if exact and localPath then
            return buildQueuePayload(localPath, detectLoadedUrl())
        end
        local stable = readStableSource()
        if stable then
            return buildQueuePayload(stable, detectLoadedUrl())
        end
        local url = detectLoadedUrl()
        if url then
            return buildQueuePayload(nil, url)
        end
        return nil
    end

    local cachedPayload = nil

    local function loadPersistedPayload()
        if not hasFS() or not isfile(PATHS.teleportPayload) then return nil end
        local ok, body = pcall(readfile, PATHS.teleportPayload)
        if ok and type(body) == "string" then
            body = trim(body)
            if #body > 100 and body:find("CupcakePart2", 1, true)
                and body:find("__cupErr", 1, true)
                and body:find(CUPCAKE_BUILD, 1, true) then
                return body
            end
        end
        return nil
    end

    local function refreshPayload()
        cachedPayload = buildLoaderPayload()

        -- A re-executed instance cannot see the original URL or file name in
        -- debug.info, so inherit the payload the previous instance saved.
        if not cachedPayload then
            cachedPayload = loadPersistedPayload()
        end

        if not cachedPayload then
            local url = isHttpUrl(RELOAD_URL)
            if url then
                cachedPayload = buildQueuePayload(nil, url)
            end
        end

        if not cachedPayload then
            local localPath = cacheLocalSource()
            if localPath then
                cachedPayload = buildQueuePayload(localPath, nil)
            end
        end

        if cachedPayload and hasFS() then
            pcall(writefile, PATHS.teleportPayload, cachedPayload)
        end
        return cachedPayload
    end

    local function saveState()
        if not hasFS() then return end
        local avatar = nil
        if lastAppliedAvatarData and lastAppliedAvatarData ~= originalAvatarData then
            avatar = lastAppliedAvatarData
        end
        saveFile(PATHS.teleportState, {
            time = os.time(),
            guiOpen = isGuiOpen == true,
            avatar = avatar,
        })
    end

    local function consumeState()
        if not hasFS() or not isfile(PATHS.teleportState) then return nil end
        local state = loadFile(PATHS.teleportState)
        if type(delfile) == "function" then
            pcall(delfile, PATHS.teleportState)
        else
            pcall(writefile, PATHS.teleportState, "{}")
        end
        if type(state) == "table" and type(state.time) == "number" and (os.time() - state.time) <= 180 then
            return state
        end
        return nil
    end

    local function queue(force)
        if scriptUnloaded or myRunId ~= _G.CupcakeRunId then return false, "unloaded" end
        if not force and not settings.reexecuteOnTeleport then return false, "disabled" end
        local q = getQueueFn()
        if type(q) ~= "function" then
            return false, "unsupported"
        end
        local payload = cachedPayload or refreshPayload()
        if not payload then
            return false, "no_source"
        end
        local ok, result = pcall(q, payload)
        if ok and result ~= false then
            queued = true
            queuedAt = os.clock()
            return true, nil
        end
        return false, "failed"
    end

    local function onTeleport(teleportState)
        if scriptUnloaded or myRunId ~= _G.CupcakeRunId then return end
        if teleportState == Enum.TeleportState.Failed then
            queued = false
            return
        end
        -- Queue first, before any file writes. Infinite Yield only calls
        -- queue_on_teleport inside this event, and doing file I/O first can
        -- let fast teleports (Catalog Avatar) leave before the queue lands.
        if settings.reexecuteOnTeleport then
            if not queued or (os.clock() - queuedAt) > 10 then
                queue(false)
            end
        end
        saveState()
    end

    local function start()
        cacheLocalSource()

        -- Remove artefacts from the removed "Teleport reload URL" setting.
        -- Leaving reload_url.txt behind made every teleport re-run whatever
        -- old URL the user had typed there, which is how a stale script kept
        -- crashing with unrelated `Visible` errors.
        if hasFS() then
            if type(delfile) == "function" then
                if isfile(PATHS.reloadUrl) then pcall(delfile, PATHS.reloadUrl) end
            end
            if isfile(PATHS.teleportPayload) then
                local ok, body = pcall(readfile, PATHS.teleportPayload)
                if ok and type(body) == "string" and body:find("__cupErr", 1, true) == nil then
                    pcall(writefile, PATHS.teleportPayload, "")
                end
            end
        end

        refreshPayload()
        if onTeleportConn then pcall(function() onTeleportConn:Disconnect() end) end
        if teleportFailedConn then pcall(function() teleportFailedConn:Disconnect() end) end
        onTeleportConn = player.OnTeleport:Connect(onTeleport)
        teleportFailedConn = TeleportService.TeleportInitFailed:Connect(function(plr)
            if plr == player then
                queued = false
            end
        end)
    end

    local function shutdown()
        queued = false
        if onTeleportConn then
            pcall(function() onTeleportConn:Disconnect() end)
            onTeleportConn = nil
        end
        if teleportFailedConn then
            pcall(function() teleportFailedConn:Disconnect() end)
            teleportFailedConn = nil
        end
    end

    local function hasSource()
        if cachedPayload and cachedPayload ~= "" then return true end
        return refreshPayload() ~= nil
    end

    return {
        start = start,
        shutdown = shutdown,
        queue = queue,
        saveState = saveState,
        consumeState = consumeState,
        getReloadUrl = getReloadUrl,
        hasSource = hasSource,
        hasQueueFn = function() return type(getQueueFn()) == "function" end,
        cacheLocalSource = cacheLocalSource,
    }
end)()

local function teleportToCatalog()
    local teleportService = game:GetService("TeleportService")
    CupStore.teleport.saveState()

    -- Match Infinite Yield: let player.OnTeleport queue the script at the
    -- moment the teleport actually starts. Queueing before Teleport() looks
    -- safer but some executors (Delta included) only keep a payload queued
    -- from inside the event.
    local note = ""
    if settings.reexecuteOnTeleport then
        if not CupStore.teleport.hasQueueFn() then
            note = " (executor can't auto re-run)"
        elseif not CupStore.teleport.hasSource() then
            note = " (source not found)"
        end
    end

    if showToastRef then
        showToastRef("Teleporting to Catalog Avatar..." .. note)
    end
    task.wait(0.2)
    pcall(function()
        teleportService:Teleport(CATALOG_PLACE_ID, player)
    end)
end

local function isLayeredClothing(accessory)
    local handle = accessory:FindFirstChild("Handle")
    if handle and handle:FindFirstChildOfClass("WrapLayer") then return true end
    local ok, at = pcall(function() return accessory.AccessoryType end)
    if ok and at then
        local layeredTypes = {
            [Enum.AccessoryType.Shirt] = true,
            [Enum.AccessoryType.Pants] = true,
            [Enum.AccessoryType.Jacket] = true,
            [Enum.AccessoryType.Sweater] = true,
            [Enum.AccessoryType.Shorts] = true,
            [Enum.AccessoryType.LeftShoe] = true,
            [Enum.AccessoryType.RightShoe] = true,
            [Enum.AccessoryType.DressSkirt] = true,
        }
        if layeredTypes[at] then return true end
    end
    return false
end

local previewCache = {}

local function buildDescriptionInstance(descData, scales)
    local desc = Instance.new("HumanoidDescription")
    if not descData then
    else
        for prop, val in pairs(descData) do
            if prop ~= "accessories" and val ~= nil then
                pcall(function() desc[prop] = val end)
            end
        end
    end

    if scales then
        for humanoidName, descProp in pairs(HUMANOID_SCALE_TO_DESC) do
            local value = scales[humanoidName]
            if type(value) == "number" then
                pcall(function() desc[descProp] = value end)
            end
        end
    end
    if not descData then return desc end
    if descData.accessories then
        local list = {}
        for _, a in ipairs(descData.accessories) do
            if a.AssetId and a.AssetId ~= 0 then
                table.insert(list, {
                    AssetId = a.AssetId,
                    AccessoryType = cupEnum(Enum.AccessoryType, a.AccessoryType) or Enum.AccessoryType.Hat,
                    IsLayered = a.IsLayered,
                    Order = a.Order,
                    Puffiness = a.Puffiness,
                })
            end
        end
        pcall(function() desc:SetAccessories(list, true) end)
    end
    return desc
end

local function freezeModelForViewport(model)
    for _, part in pairs(model:GetDescendants()) do
        if part:IsA("BasePart") then
            part.Anchored = true
            part.CanCollide = false
            part.CanTouch = false
        end
    end
end

local function weldAccessory(character, accessory)
    local handle = accessory:FindFirstChild("Handle")
    if not handle then return end

    local existingWeld = nil
    for _, child in pairs(handle:GetChildren()) do
        if child:IsA("Weld") and child.Name == "AccessoryWeld" and child.Part0 and child.Part1 then
            existingWeld = child
            break
        end
    end

    if existingWeld then
        handle.CanCollide = false
        handle.CanTouch = false
        handle.CanQuery = false
        handle.Massless = true
        handle.Anchored = false
        return
    end

    for _, child in pairs(handle:GetChildren()) do
        if child:IsA("Weld") or child:IsA("WeldConstraint")
           or child:IsA("Motor6D") or child:IsA("ManualWeld") then
            child:Destroy()
        end
    end

    handle.CanCollide = false
    handle.CanTouch = false
    handle.CanQuery = false
    handle.Massless = true
    handle.Anchored = false

    local handleAtt = handle:FindFirstChildOfClass("Attachment")
    if handleAtt then
        local charAtt = nil
        for _, part in pairs(character:GetDescendants()) do
            if part:IsA("Attachment") and part.Name == handleAtt.Name
                and not part:FindFirstAncestorOfClass("Accessory") then
                charAtt = part
                break
            end
        end
        if charAtt and charAtt.Parent and charAtt.Parent:IsA("BasePart") then
            local charPart = charAtt.Parent
            local weld = Instance.new("Weld")
            weld.Name = "AccessoryWeld"
            weld.Part0 = charPart
            weld.Part1 = handle
            weld.C0 = charAtt.CFrame
            weld.C1 = handleAtt.CFrame
            weld.Parent = handle
            handle.CFrame = charPart.CFrame * charAtt.CFrame * handleAtt.CFrame:Inverse()
            return
        end
    end

    local head = character:FindFirstChild("Head")
    if head then
        local weld = Instance.new("Weld")
        weld.Name = "AccessoryWeld"
        weld.Part0 = head
        weld.Part1 = handle
        weld.C0 = CFrame.new(0, 0.5, 0)
        weld.Parent = handle
        handle.CFrame = head.CFrame * CFrame.new(0, 0.5, 0)
    end
end

local R6_BODY_PARTS = {"Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg"}

local BODY_COLOR_GROUPS = {
    HeadColor = {"Head"},
    TorsoColor = {"Torso", "UpperTorso", "LowerTorso"},
    LeftArmColor = {"Left Arm", "LeftUpperArm", "LeftLowerArm", "LeftHand"},
    RightArmColor = {"Right Arm", "RightUpperArm", "RightLowerArm", "RightHand"},
    LeftLegColor = {"Left Leg", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot"},
    RightLegColor = {"Right Leg", "RightUpperLeg", "RightLowerLeg", "RightFoot"},
}

local function cupFitRigIsR6(fitData)
    if type(fitData) ~= "table" then return false end
    return tostring(fitData.rigType or ""):find("R6") ~= nil
end

local function resolveBodyColor(avatarData, colorKey)
    if type(avatarData) ~= "table" then return nil end
    if type(avatarData.meshColors) == "table" then
        local meshColor = avatarData.meshColors[colorKey]
        if type(meshColor) == "table" and meshColor[1] and meshColor[2] and meshColor[3] then
            return Color3.new(meshColor[1], meshColor[2], meshColor[3])
        end
    end
    if type(avatarData.parts) == "table" then
        for _, partName in ipairs(BODY_COLOR_GROUPS[colorKey]) do
            local pdata = avatarData.parts[partName]
            if type(pdata) == "table" and pdata.Color then
                local ok, color = pcall(deserializeColor, pdata.Color)
                if ok and color then return color end
            end
        end
    end
    local colorName = type(avatarData.bodyColors) == "table" and avatarData.bodyColors[colorKey] or nil
    if colorName then
        local ok, brick = pcall(BrickColor.new, colorName)
        if ok and brick then return brick.Color end
    end
    return nil
end

local function applyBodyColors(character, avatarData)
    if not character then return end
    for colorKey, partNames in pairs(BODY_COLOR_GROUPS) do
        local color = resolveBodyColor(avatarData, colorKey)
        if color then
            for _, partName in ipairs(partNames) do
                local part = character:FindFirstChild(partName)
                if part and part:IsA("BasePart") then
                    pcall(function() part.Color = color end)
                end
            end
        end
    end
end

local R6_ATTACH_TO_PART = {
    HatAttachment = "Head",
    HairAttachment = "Head",
    FaceFrontAttachment = "Head",
    FaceBackAttachment = "Head",
    FaceCenterAttachment = "Head",
    NeckAttachment = "Torso",
    BodyFrontAttachment = "Torso",
    BodyBackAttachment = "Torso",
    BodyLeftAttachment = "Torso",
    BodyRightAttachment = "Torso",
    WaistFrontAttachment = "Torso",
    WaistBackAttachment = "Torso",
    WaistCenterAttachment = "Torso",
    WaistLeftAttachment = "Torso",
    WaistRightAttachment = "Torso",
    RightShoulderAttachment = "Torso",
    LeftShoulderAttachment = "Torso",
    RightGripAttachment = "Right Arm",
    LeftGripAttachment = "Left Arm",
    RightHandAttachment = "Right Arm",
    LeftHandAttachment = "Left Arm",
    RightHandGripAttachment = "Right Arm",
    LeftHandGripAttachment = "Left Arm",
    RightFootAttachment = "Right Leg",
    LeftFootAttachment = "Left Leg",
    RightKneeAttachment = "Right Leg",
    LeftKneeAttachment = "Left Leg",
}

local R6_TYPE_ATTACH_PRIORITY = {
    [Enum.AccessoryType.Hat] = {"HatAttachment", "HairAttachment"},
    [Enum.AccessoryType.Hair] = {"HairAttachment", "HatAttachment"},
    [Enum.AccessoryType.Face] = {"FaceFrontAttachment", "FaceCenterAttachment", "FaceBackAttachment"},
    [Enum.AccessoryType.Neck] = {"NeckAttachment"},
    [Enum.AccessoryType.Front] = {"BodyFrontAttachment"},
    [Enum.AccessoryType.Back] = {"BodyBackAttachment"},
    [Enum.AccessoryType.Waist] = {"WaistCenterAttachment", "WaistBackAttachment", "WaistFrontAttachment", "WaistLeftAttachment", "WaistRightAttachment"},
    [Enum.AccessoryType.Shoulder] = {"LeftShoulderAttachment", "RightShoulderAttachment"},
    [Enum.AccessoryType.LeftShoe] = {"LeftFootAttachment"},
    [Enum.AccessoryType.RightShoe] = {"RightFootAttachment"},
}

local R6_TYPE_PART = {
    [Enum.AccessoryType.Hat] = "Head",
    [Enum.AccessoryType.Hair] = "Head",
    [Enum.AccessoryType.Face] = "Head",
    [Enum.AccessoryType.Neck] = "Torso",
    [Enum.AccessoryType.Shoulder] = "Torso",
    [Enum.AccessoryType.Front] = "Torso",
    [Enum.AccessoryType.Back] = "Torso",
    [Enum.AccessoryType.Waist] = "Torso",
    [Enum.AccessoryType.LeftShoe] = "Left Leg",
    [Enum.AccessoryType.RightShoe] = "Right Leg",
}

local function cupR6DefaultAttachmentCFrame(part, name)
    local size = part.Size
    local hx, hy, hz = size.X * 0.5, size.Y * 0.5, size.Z * 0.5
    if name == "HatAttachment" or name == "HairAttachment" then
        return CFrame.new(0, hy + 0.1, 0)
    elseif name == "FaceFrontAttachment" then
        return CFrame.new(0, 0, -(hz + 0.1))
    elseif name == "FaceBackAttachment" then
        return CFrame.new(0, 0, hz + 0.1)
    elseif name == "FaceCenterAttachment" then
        return CFrame.new(0, 0, 0)
    elseif name == "NeckAttachment" then
        return CFrame.new(0, hy, 0)
    elseif name == "BodyFrontAttachment" then
        return CFrame.new(0, 0, -hz)
    elseif name == "BodyBackAttachment" then
        return CFrame.new(0, 0, hz)
    elseif name == "BodyLeftAttachment" then
        return CFrame.new(-hx, 0, 0)
    elseif name == "BodyRightAttachment" then
        return CFrame.new(hx, 0, 0)
    elseif name == "WaistFrontAttachment" then
        return CFrame.new(0, -hy, -hz)
    elseif name == "WaistBackAttachment" then
        return CFrame.new(0, -hy, hz)
    elseif name == "WaistCenterAttachment" then
        return CFrame.new(0, -hy, 0)
    elseif name == "WaistLeftAttachment" then
        return CFrame.new(-hx, -hy, 0)
    elseif name == "WaistRightAttachment" then
        return CFrame.new(hx, -hy, 0)
    elseif name == "LeftShoulderAttachment" then
        return CFrame.new(-hx, hy * 0.5, 0)
    elseif name == "RightShoulderAttachment" then
        return CFrame.new(hx, hy * 0.5, 0)
    elseif name == "RightGripAttachment" or name == "RightHandAttachment" or name == "RightHandGripAttachment" then
        return CFrame.new(0, -hy, 0)
    elseif name == "LeftGripAttachment" or name == "LeftHandAttachment" or name == "LeftHandGripAttachment" then
        return CFrame.new(0, -hy, 0)
    elseif name == "RightFootAttachment" or name == "LeftFootAttachment" then
        return CFrame.new(0, -hy, 0)
    elseif name == "RightKneeAttachment" or name == "LeftKneeAttachment" then
        return CFrame.new(0, 0, -hz)
    end
    if part.Name == "Head" then
        return CFrame.new(0, hy + 0.1, 0)
    end
    return CFrame.new()
end

local R6_ATTACH_PRIORITY = {
    "HairAttachment", "HatAttachment",
    "FaceFrontAttachment", "FaceBackAttachment", "FaceCenterAttachment",
    "NeckAttachment",
    "BodyFrontAttachment", "BodyBackAttachment",
    "WaistCenterAttachment", "WaistFrontAttachment", "WaistBackAttachment",
    "WaistLeftAttachment", "WaistRightAttachment",
    "BodyLeftAttachment", "BodyRightAttachment",
    "RightGripAttachment", "LeftGripAttachment",
    "RightHandAttachment", "LeftHandAttachment",
    "RightHandGripAttachment", "LeftHandGripAttachment",
    "RightFootAttachment", "LeftFootAttachment",
    "RightKneeAttachment", "LeftKneeAttachment",
}

local function cupR6FindNamedAttachment(part, name)
    if not part or not name then return nil end
    local found = part:FindFirstChild(name)
    if found and found:IsA("Attachment") then return found end
    return nil
end

local function cupR6NameSuggestsLeft(name)
    local lower = string.lower(tostring(name or ""))
    return lower:find("left", 1, true) ~= nil
        or lower:find(" l", 1, true) ~= nil
        or lower:sub(1, 1) == "l"
end

local function cupR6NameSuggestsRight(name)
    local lower = string.lower(tostring(name or ""))
    return lower:find("right", 1, true) ~= nil
        or lower:find(" r", 1, true) ~= nil
        or lower:sub(1, 1) == "r"
end

local function cupR6GetAccessoryType(accessory)
    local ok, at = pcall(function() return accessory.AccessoryType end)
    if ok and at then return at end
    return nil
end

local function cupR6EnsureAttachmentOnPart(part, name)
    if not part or not name then return nil end
    local att = cupR6FindNamedAttachment(part, name)
    if att then return att end
    local created = Instance.new("Attachment")
    created.Name = name
    created.CFrame = cupR6DefaultAttachmentCFrame(part, name)
    created.Parent = part
    return created
end

local function cupR6RemoveWelds(handle)
    if not handle then return end
    for _, child in pairs(handle:GetChildren()) do
        if child:IsA("Weld") or child:IsA("WeldConstraint")
            or child:IsA("Motor6D") or child:IsA("AccessoryWeld") then
            pcall(function() child:Destroy() end)
        end
    end
end

local function cupR6PreferredAttachmentName(accessory)
    local at = cupR6GetAccessoryType(accessory)
    local list = at and R6_TYPE_ATTACH_PRIORITY[at] or nil
    return list and list[1] or "HatAttachment"
end

local function cupR6ChooseAttachment(accessory)
    local handle = accessory and accessory:FindFirstChild("Handle")
    if not handle then return nil end
    local sources = {}
    for _, child in pairs(handle:GetChildren()) do
        if child:IsA("Attachment") then
            sources[child.Name] = child
        end
    end

    local at = cupR6GetAccessoryType(accessory)
    if at == Enum.AccessoryType.Shoulder then
        local right = sources.RightShoulderAttachment
        local left = sources.LeftShoulderAttachment
        if right and (cupR6NameSuggestsRight(accessory.Name) or not left) then return right end
        if left then return left end
    end

    local preferred = at and R6_TYPE_ATTACH_PRIORITY[at] or nil
    if preferred then
        for _, name in ipairs(preferred) do
            if sources[name] then return sources[name] end
        end
    end

    for _, name in ipairs(R6_ATTACH_PRIORITY) do
        if sources[name] then return sources[name] end
    end

    local _, first = next(sources)
    return first
end

local function cupR6TargetForAttachment(accessory, sourceName)
    local partName = R6_ATTACH_TO_PART[sourceName]
    if partName then return sourceName, partName end
    local at = cupR6GetAccessoryType(accessory)
    local targetName = cupR6PreferredAttachmentName(accessory)
    local targetPart = at and R6_TYPE_PART[at] or "Head"
    return targetName, targetPart
end

local function cupR6WeldAccessory(character, accessory)
    local handle = accessory and accessory:FindFirstChild("Handle")
    if not handle or not handle:IsA("BasePart") then
        return false
    end

    local source = cupR6ChooseAttachment(accessory)
    if not source then
        source = Instance.new("Attachment")
        source.Name = cupR6PreferredAttachmentName(accessory)
        source.CFrame = CFrame.new()
        source.Parent = handle
    end

    local targetName, partName = cupR6TargetForAttachment(accessory, source.Name)
    local part = character:FindFirstChild(partName)
    if not part or not part:IsA("BasePart") then return false end
    local target = cupR6EnsureAttachmentOnPart(part, targetName)

    accessory.Parent = character
    handle.Anchored = false
    handle.CanCollide = false
    handle.CanTouch = false
    handle.CanQuery = false
    handle.Massless = true
    cupR6RemoveWelds(handle)

    pcall(function()
        handle.CFrame = part.CFrame * target.CFrame * source.CFrame:Inverse()
    end)
    local weld = Instance.new("Weld")
    weld.Name = "AccessoryWeld"
    weld.Part0 = part
    weld.Part1 = handle
    weld.C0 = target.CFrame
    weld.C1 = source.CFrame
    weld.Parent = handle
    return true
end

local function cupR6ApplyCharacterMeshes(character, meshList)
    if not character then return end
    if type(meshList) ~= "table" or next(meshList) == nil then return end
    for _, obj in pairs(character:GetChildren()) do
        if obj:IsA("CharacterMesh") then
            pcall(function() obj:Destroy() end)
        end
    end
    for _, m in pairs(meshList) do
        local ok, cm = pcall(function() return Instance.new("CharacterMesh") end)
        if ok and cm then
            pcall(function()
                local bp = cupEnum(Enum.BodyPart, m.BodyPart)
                if bp then cm.BodyPart = bp end
                if m.MeshId then cm.MeshId = m.MeshId end
                if m.OverlayTextureId then cm.OverlayTextureId = m.OverlayTextureId end
                if m.BaseTextureId then cm.BaseTextureId = m.BaseTextureId end
            end)
            cm.Parent = character
        end
    end
end

local function cupCreateModelFromDescription(desc, timeout, rigType)
    local model = nil
    local done = false
    task.spawn(function()
        local ok, m = pcall(function()
            return Players:CreateHumanoidModelFromDescriptionAsync(desc, rigType or Enum.HumanoidRigType.R6)
        end)
        if not ok or not m then
            ok, m = pcall(function()
                return Players:CreateHumanoidModelFromDescription(desc, rigType or Enum.HumanoidRigType.R6)
            end)
        end
        if ok and m then
            model = m
        end
        done = true
    end)
    local deadline = os.clock() + (timeout or 12)
    while not done and os.clock() < deadline do
        task.wait()
    end
    if not done then
        task.spawn(function()
            while not done do task.wait(0.25) end
            if model then pcall(function() model:Destroy() end) end
        end)
        return nil
    end
    return model
end

local function cupR6ApplyBodyFromDescription(character, humanoid, data)
    if not character or not humanoid then return false, nil end
    if not data or type(data.description) ~= "table" then return false, nil end
    local desc = buildDescriptionInstance(data.description)
    local model = cupCreateModelFromDescription(desc)
    if not model then
        pcall(function() desc:SetAccessories({}, true) end)
        model = cupCreateModelFromDescription(desc)
    end
    pcall(function() desc:Destroy() end)
    if not model then return false, nil end
    local convertedAccessories = {}
    for _, obj in pairs(model:GetChildren()) do
        if obj:IsA("Accessory") then
            local clone = nil
            pcall(function() clone = obj:Clone() end)
            if clone then
                local info = {accessory = clone, partName = nil, c0 = nil, c1 = nil, reversed = false}
                local handle = obj:FindFirstChild("Handle")
                if handle then
                    for _, child in pairs(handle:GetChildren()) do
                        if (child:IsA("Weld") or child:IsA("Motor6D"))
                            and child.Part0 and child.Part1 then
                            info.c0 = child.C0
                            info.c1 = child.C1
                            if child.Part1 == handle then
                                info.partName = child.Part0.Name
                            elseif child.Part0 == handle then
                                info.partName = child.Part1.Name
                                info.reversed = true
                            end
                            if info.partName then break end
                        end
                    end
                end
                table.insert(convertedAccessories, info)
            end
        end
    end
    applyBodyColors(model, data)
    local applied = false
    pcall(function()
        for _, obj in pairs(character:GetChildren()) do
            if obj:IsA("CharacterMesh") then
                pcall(function() obj:Destroy() end)
            end
        end
        for _, obj in pairs(model:GetChildren()) do
            if obj:IsA("CharacterMesh") then
                pcall(function()
                    obj:Clone().Parent = character
                end)
            end
        end
        for _, partName in ipairs(R6_BODY_PARTS) do
            local live = character:FindFirstChild(partName)
            local src = model:FindFirstChild(partName)
            if live and src and live:IsA("BasePart") and src:IsA("BasePart") then
                for _, child in pairs(live:GetChildren()) do
                    if child:IsA("SpecialMesh") or child:IsA("Decal") or child:IsA("Texture") then
                        if not (partName == "Head" and cupIsFaceObject(child)) then
                            pcall(function() child:Destroy() end)
                        end
                    end
                end
                for _, child in pairs(src:GetChildren()) do
                    if child:IsA("SpecialMesh") or child:IsA("Decal") or child:IsA("Texture") then
                        if not (partName == "Head" and cupIsFaceObject(child)) then
                            pcall(function()
                                child:Clone().Parent = live
                            end)
                        end
                    end
                end
                pcall(function() live.BrickColor = src.BrickColor end)
                pcall(function() live.Material = src.Material end)
                pcall(function() live.Color = src.Color end)
                applied = true
            end
        end
        local srcHum = model:FindFirstChildOfClass("Humanoid")
        if srcHum then
            for _, name in ipairs({"BodyTypeScale", "BodyHeightScale", "BodyWidthScale", "BodyDepthScale", "BodyProportionScale", "HeadScale"}) do
                local s = srcHum:FindFirstChild(name)
                local d = humanoid:FindFirstChild(name)
                if s and d then
                    pcall(function() d.Value = s.Value end)
                end
            end
        end
    end)
    pcall(function() model:Destroy() end)
    return applied, convertedAccessories
end

local cupR6MeshBodyColors = (function()
    local cache = {}
    local keys = {
        Head = "HeadColor",
        Torso = "TorsoColor",
        LeftArm = "LeftArmColor",
        RightArm = "RightArmColor",
        LeftLeg = "LeftLegColor",
        RightLeg = "RightLegColor",
    }

    local function averageTextureColor(texture)
        if type(texture) ~= "string" or texture == "" then return nil end
        local cached = cache[texture]
        if cached ~= nil then return cached or nil end

        local ok, color = pcall(function()
            local AssetService = game:GetService("AssetService")
            if not AssetService then return nil end
            local asset = texture
            if asset:match("^%d+$") then asset = "rbxassetid://" .. asset end
            local src = nil
            local okUri, uriImage = pcall(function()
                return AssetService:CreateEditableImageAsync(Content.fromUri(asset))
            end)
            if okUri then src = uriImage end
            if not src then
                local id = asset:match("rbxassetid://(%d+)") or asset:match("^(%d+)$")
                if id then
                    local okId, idImage = pcall(function()
                        return AssetService:CreateEditableImageAsync(Content.fromAssetId(tonumber(id)))
                    end)
                    if okId then src = idImage end
                end
            end
            if not src then return nil end
            local sw, sh = src.Size.X, src.Size.Y
            if sw < 1 or sh < 1 then
                src:Destroy()
                return nil
            end
            local side = 16
            local small = AssetService:CreateEditableImage({Size = Vector2.new(side, side)})
            small:DrawImageTransformed(Vector2.zero, Vector2.new(side / sw, side / sh), 0, src, {
                CombineType = Enum.ImageCombineType.Overwrite,
                PivotPoint = Vector2.zero,
            })
            src:Destroy()
            local pixels = small:ReadPixelsBuffer(Vector2.zero, small.Size)
            small:Destroy()
            local tr, tg, tb, tn = 0, 0, 0, 0
            for i = 0, side * side - 1 do
                local o = i * 4
                local r = buffer.readu8(pixels, o)
                local g = buffer.readu8(pixels, o + 1)
                local b = buffer.readu8(pixels, o + 2)
                local a = buffer.readu8(pixels, o + 3)
                if a >= 128 then
                    tr, tg, tb, tn = tr + r, tg + g, tb + b, tn + 1
                end
            end
            if tn == 0 then return nil end
            return Color3.fromRGB(tr / tn, tg / tn, tb / tn)
        end)

        if ok and typeof(color) == "Color3" then
            cache[texture] = color
            return color
        end
        cache[texture] = false
        return nil
    end

    local function textureColor(mesh)
        local best, bestScore = nil, -1
        for _, texture in ipairs({mesh.BaseTextureId, mesh.OverlayTextureId}) do
            local color = averageTextureColor(texture)
            if color then
                local _, saturation, value = color:ToHSV()
                local score = saturation * value
                if score > bestScore then
                    best, bestScore = color, score
                end
            end
        end
        return best
    end

    return function(data)
        if type(data) ~= "table" or type(data.characterMeshes) ~= "table" then return nil end
        local colors = {}
        for _, mesh in ipairs(data.characterMeshes) do
            local bodyPart = tostring(mesh.BodyPart or ""):match("([%w]+)$")
            local key = bodyPart and keys[bodyPart]
            if key then
                -- Only fill parts whose saved body colour is basically white.
                -- That avoids overriding colours that were already captured right.
                local current = resolveBodyColor(data, key)
                local needsColor = true
                if current then
                    local luma = 0.2126 * current.R + 0.7152 * current.G + 0.0722 * current.B
                    needsColor = luma >= 0.90
                end
                if needsColor then
                    local color = textureColor(mesh)
                    if color then colors[key] = {color.R, color.G, color.B} end
                end
            end
        end
        if next(colors) == nil then return nil end
        return colors
    end
end)()

local function buildPreviewRig(data, forceR15, deferFreeze, forceR6)
    local sourceIsR6 = cupFitRigIsR6(data)
    if sourceIsR6 and data.description then
        data.description.accessories = {}
    end
    local wantsR6 = forceR6 or ((not forceR15) and sourceIsR6)
    local desc = buildDescriptionInstance(data.description, (not wantsR6) and data.scales or nil)
    local rigType = wantsR6 and Enum.HumanoidRigType.R6 or Enum.HumanoidRigType.R15
    local ok, model = pcall(function()
        return Players:CreateHumanoidModelFromDescription(desc, rigType)
    end)
    pcall(function() desc:Destroy() end)
    if not ok or not model then return nil end

    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if not humanoid then model:Destroy() return nil end
    local isR6 = (humanoid.RigType == Enum.HumanoidRigType.R6)
    local colorData = data
    local sampledMeshColors = false
    if isR6 then
        -- R6 skins are usually CharacterMesh textures (Patrick, packages...).
        -- Without these the preview renders the default white blocky body.
        pcall(cupR6ApplyCharacterMeshes, model, data.characterMeshes)
        if type(data.meshColors) ~= "table" and type(data.characterMeshes) == "table" then
            -- Some older saved fits only kept white part colours. Sample the
            -- package texture so the body tint matches the in-game skin.
            local sampled = cupR6MeshBodyColors(data)
            if sampled then
                colorData = {}
                for key, value in pairs(data) do colorData[key] = value end
                colorData.meshColors = sampled
                sampledMeshColors = true
            end
        end
    end
    applyBodyColors(model, colorData)

    if not isR6 and type(data.scales) == "table" then
        for scaleName, value in pairs(data.scales) do
            local scaleObj = humanoid:FindFirstChild(scaleName)
            if scaleObj and scaleObj:IsA("NumberValue") then
                pcall(function() scaleObj.Value = value end)
            end
        end
    end
    if not isR6 then
        pcall(function() humanoid.AutomaticScalingEnabled = false end)
    end

    if data.parts and ((not isR6 and not sourceIsR6) or (isR6 and sourceIsR6)) then
        for partName, pdata in pairs(data.parts) do
            local existing = model:FindFirstChild(partName)
            if existing and existing:IsA("BasePart") then
                if existing:IsA("MeshPart") then
                    if pdata._class == "Part" then
                        pcall(function() existing.MeshId = "" end)
                        pcall(function() existing.TextureID = "" end)
                    else
                        if pdata.MeshId and pdata.MeshId ~= "" then pcall(function() existing.MeshId = pdata.MeshId end) end
                        if pdata.TextureID and pdata.TextureID ~= "" then pcall(function() existing.TextureID = pdata.TextureID end) end
                    end
                end

                if pdata.Size then
                    cupHoldSize(existing, vec3(pdata.Size), 1)
                end
                if pdata.Color and not (isR6 and sampledMeshColors) then
                    pcall(function() existing.Color = deserializeColor(pdata.Color) end)
                end
                if pdata.Material then pcall(function() local m = cupEnum(Enum.Material, pdata.Material); if m then existing.Material = m end end) end
                if pdata.Transparency ~= nil then existing.Transparency = pdata.Transparency end
                if pdata.Reflectance ~= nil then existing.Reflectance = pdata.Reflectance end
                if pdata.CastShadow ~= nil then existing.CastShadow = pdata.CastShadow end

                if pdata.children then
                    if partName == "Head" then
                        for _, child in pairs(existing:GetChildren()) do
                            if child:IsA("Decal") or child:IsA("Texture") then
                                if not cupIsFaceObject(child) then child:Destroy() end
                            elseif child:IsA("DataModelMesh") then child:Destroy()
                            elseif child:IsA("SurfaceAppearance") then child:Destroy() end
                        end
                    else
                        for _, child in pairs(existing:GetChildren()) do
                            if child:IsA("Decal") or child:IsA("Texture") or child:IsA("DataModelMesh") or child:IsA("SurfaceAppearance") then
                                child:Destroy()
                            end
                        end
                    end
                    for _, cdata in pairs(pdata.children) do
                        if cdata._class == "SpecialMesh" or cdata._class == "BlockMesh" or cdata._class == "CylinderMesh" then buildMesh(existing, cdata)
                        elseif cdata._class == "Decal" or cdata._class == "Texture" then
                            if not (partName == "Head" and cupFaceLikeName(cdata.Name)) then buildDecal(existing, cdata) end
                        elseif cdata._class == "Attachment" then
                            local att = existing:FindFirstChild(cdata.Name)
                            if att and att:IsA("Attachment") then
                                if cdata.Position then att.Position = vec3(cdata.Position) end
                                if cdata.Orientation then att.Orientation = vec3(cdata.Orientation) end
                            else buildAttachment(existing, cdata) end
                        elseif (cdata._class == "Motor6D" or cdata._class == "Weld") and cdata.C0 and cdata.C1 then
                            local joint = existing:FindFirstChild(cdata.Name)
                            if joint and (joint:IsA("Motor6D") or joint:IsA("Weld")) then
                                pcall(function()
                                    joint.C0 = CFrame.new(unpack(cdata.C0))
                                    joint.C1 = CFrame.new(unpack(cdata.C1))
                                end)
                            end
                        elseif cdata._class == "SurfaceAppearance" then buildSurfaceAppearance(existing, cdata)
                        elseif cdata._class == "WrapTarget" then buildWrapTarget(existing, cdata) end
                    end
                end
            end
        end
    end

    local previewHead = model:FindFirstChild("Head")
    if previewHead then
        cupApplyFace(previewHead, data, true)
    end

    if data.clothing then
        if data.clothing.shirt and data.clothing.shirt ~= "" then
            local s = model:FindFirstChildOfClass("Shirt")
            if not s then
                s = Instance.new("Shirt")
                s.Parent = model
            end
            s.ShirtTemplate = data.clothing.shirt
        end
        if data.clothing.pants and data.clothing.pants ~= "" then
            local p = model:FindFirstChildOfClass("Pants")
            if not p then
                p = Instance.new("Pants")
                p.Parent = model
            end
            p.PantsTemplate = data.clothing.pants
        end
        if data.clothing.tshirt and data.clothing.tshirt ~= "" then
            local t = model:FindFirstChildOfClass("ShirtGraphic")
            if not t then
                t = Instance.new("ShirtGraphic")
                t.Parent = model
            end
            t.Graphic = data.clothing.tshirt
        end
    end

    local liveAccessoryCount = 0
    local liveAccessoryNames = {}
    for _, obj in pairs(model:GetDescendants()) do
        if obj:IsA("Accessory") then
            liveAccessoryCount = liveAccessoryCount + 1
            liveAccessoryNames[obj.Name] = true
        end
    end
    local savedAccessoryCount = data.accessoriesManual and #data.accessoriesManual or 0

    if liveAccessoryCount < savedAccessoryCount and data.accessoriesManual then
        for _, adata in pairs(data.accessoriesManual) do
            local isLayered = false
            for _, cdata in pairs(adata.children or {}) do
                if cdata._class == "WrapLayer" then
                    isLayered = true
                    break
                end
            end
            if isLayered then continue end
            if liveAccessoryNames[adata.Name] then continue end

            local acc = Instance.new("Accessory")
            acc.Name = adata.Name or "Accessory"
            if adata.accessoryType then pcall(function() local t = cupEnum(Enum.AccessoryType, adata.accessoryType); if t then acc.AccessoryType = t end end) end
            if adata.handle then
                local handle
                if adata.handle.MeshId and adata.handle.MeshId ~= "" then
                    handle = Instance.new("MeshPart")
                    pcall(function() handle.MeshId = adata.handle.MeshId end)
                    if adata.handle.TextureID then pcall(function() handle.TextureID = adata.handle.TextureID end) end
                else
                    handle = Instance.new("Part")
                    if adata.handle.Shape then pcall(function() local s = cupEnum(Enum.PartType, adata.handle.Shape); if s then handle.Shape = s end end) end
                end
                handle.Name = "Handle"
                local savedHandleSize = adata.handle.Size and vec3(adata.handle.Size) or Vector3.new(1,1,1)
                cupHoldSize(handle, savedHandleSize, 1)
                handle.CanCollide = false
                handle.CanTouch = false
                handle.Massless = true
                handle.Parent = acc
                if adata.handle.Color then pcall(function() handle.Color = deserializeColor(adata.handle.Color) end) end
                if adata.handle.Transparency ~= nil then handle.Transparency = adata.handle.Transparency end
                for _, cdata in pairs(adata.children or {}) do
                    if cdata._class == "SpecialMesh" or cdata._class == "BlockMesh" or cdata._class == "CylinderMesh" then buildMesh(handle, cdata)
                    elseif cdata._class == "Decal" or cdata._class == "Texture" then buildDecal(handle, cdata)
                    elseif cdata._class == "Attachment" then buildAttachment(handle, cdata)
                    elseif cdata._class == "WrapLayer" then buildWrapLayer(handle, cdata)
                    elseif cdata._class == "Weld" or cdata._class == "Motor6D" then buildWeld(handle, cdata)
                    elseif cdata._class == "SurfaceAppearance" then buildSurfaceAppearance(handle, cdata) end
                end
            end
            acc.Parent = model
            if isR6 then
                if not cupR6WeldAccessory(model, acc) then
                    weldAccessory(model, acc)
                end
            else
                weldAccessory(model, acc)
            end
        end
    end

    if not deferFreeze then
        freezeModelForViewport(model)
    end
    return model
end

local function quantizeColor(c)
    return Color3.new(
        math.floor(c.R * 20 + 0.5) / 20,
        math.floor(c.G * 20 + 0.5) / 20,
        math.floor(c.B * 20 + 0.5) / 20
    )
end

local function extractAvatarColors(data)
    local seen = {}
    local colors = {}

    local function add(c)
        if not c then return end
        local q = quantizeColor(c)
        local key = math.floor(q.R * 255) .. "," .. math.floor(q.G * 255) .. "," .. math.floor(q.B * 255)
        if not seen[key] then
            seen[key] = true
            table.insert(colors, q)
        end
    end

    if data.parts then
        for _, pdata in pairs(data.parts) do
            if pdata.Color then
                add(deserializeColor(pdata.Color))
            end
        end
    end

    if data.accessoriesManual then
        for _, adata in pairs(data.accessoriesManual) do
            if adata.handle and adata.handle.Color then
                add(deserializeColor(adata.handle.Color))
            end
        end
    end

    if #colors > 8 then
        local trimmed = {}
        for i = 1, 8 do trimmed[i] = colors[i] end
        colors = trimmed
    end

    return colors
end

local previewColorCache = setmetatable({}, {__mode = "k"})

local function getPreviewColors(data)
    local cached = previewColorCache[data]
    if cached then return cached end
    local colors
    if data.previewColors and #data.previewColors > 0 then
        colors = {}
        for _, c in ipairs(data.previewColors) do
            table.insert(colors, Color3.new(c[1], c[2], c[3]))
        end
    else
        colors = extractAvatarColors(data)
    end
    previewColorCache[data] = colors
    return colors
end

local FIT_PREVIEW_BODY_PARTS = {
    Head = true,
    Torso = true,
    ["Left Arm"] = true,
    ["Right Arm"] = true,
    ["Left Leg"] = true,
    ["Right Leg"] = true,
    UpperTorso = true,
    LowerTorso = true,
    LeftUpperArm = true,
    LeftLowerArm = true,
    LeftHand = true,
    RightUpperArm = true,
    RightLowerArm = true,
    RightHand = true,
    LeftUpperLeg = true,
    LeftLowerLeg = true,
    LeftFoot = true,
    RightUpperLeg = true,
    RightLowerLeg = true,
    RightFoot = true,
}

local fitPreviewTemplates = setmetatable({}, {__mode = "k"})
local fitViewportData = setmetatable({}, {__mode = "k"})
local fitPreviewQueue = {}
local fitPreviewWorker = nil

local function buildFitPreviewTemplate(data)
    local cached = fitPreviewTemplates[data]
    if cached ~= nil then
        return cached or nil
    end

    local previewData = data
    if type(data.description) == "table" then
        previewData = {}
        for key, value in pairs(data) do previewData[key] = value end
        local desc = {}
        for key, value in pairs(data.description) do desc[key] = value end
        previewData.description = desc
    end

    -- Older R6 fits only stored white part colours; the actual skin tone lives
    -- in the CharacterMesh texture. Sample it once so both the preview rig and
    -- the BodyColors pass below use the same tint.
    if type(previewData.meshColors) ~= "table"
        and type(previewData.characterMeshes) == "table"
        and cupFitRigIsR6(previewData) then
        local sampled = cupR6MeshBodyColors(previewData)
        if sampled and previewData ~= data then
            previewData.meshColors = sampled
        end
    end

    -- Render the rig the fit will actually use. R6 skins rely on their
    -- CharacterMesh/package textures, which an R15 preview cannot display.
    local ok, model = pcall(buildPreviewRig, previewData, false, true)
    if (not ok or not model) and type(previewData.description) == "table"
        and type(previewData.description.accessories) == "table" then

        local retryData = {}
        for key, value in pairs(previewData) do retryData[key] = value end
        local retryDesc = {}
        for key, value in pairs(previewData.description) do retryDesc[key] = value end
        retryDesc.accessories = {}
        retryData.description = retryDesc
        ok, model = pcall(buildPreviewRig, retryData, false, true)
    end
    if not ok or not model then
        return nil
    end
    model.Archivable = true
    local humanoid = model:FindFirstChildOfClass("Humanoid")
    if humanoid then
        pcall(function() humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end)
        pcall(function() humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff end)
        pcall(function() humanoid.EvaluateStateMachine = false end)
        pcall(function() humanoid.AutoRotate = false end)
    end
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("Animator") or d:IsA("BaseScript") then
            pcall(function() d:Destroy() end)
        else
            pcall(function() d.Archivable = true end)
            if d:IsA("BasePart") and FIT_PREVIEW_BODY_PARTS[d.Name] then
                local inAccessory = d:FindFirstAncestorOfClass("Accessory")
                if not inAccessory then
                    pcall(function()
                        d.Material = Enum.Material.SmoothPlastic
                        d.Transparency = 0
                        d.LocalTransparencyModifier = 0
                        local pdata = type(data.parts) == "table" and data.parts[d.Name] or nil
                        if d:IsA("MeshPart") then
                            local keepTexture = type(pdata) == "table"
                                and pdata._class == "MeshPart"
                                and type(pdata.TextureID) == "string"
                                and pdata.TextureID ~= ""
                            if not keepTexture then d.TextureID = "" end
                        end
                        local keepSurface = false
                        if type(pdata) == "table" and type(pdata.children) == "table" then
                            for _, cdata in ipairs(pdata.children) do
                                if cdata._class == "SurfaceAppearance" then
                                    keepSurface = true
                                    break
                                end
                            end
                        end
                        if not keepSurface then
                            for _, child in ipairs(d:GetChildren()) do
                                if child:IsA("SurfaceAppearance") then child:Destroy() end
                            end
                        end
                    end)
                end
            end
        end
    end

    local bodyColors = model:FindFirstChildOfClass("BodyColors")
    if bodyColors then
        for colorKey in pairs(BODY_COLOR_GROUPS) do
            local color = resolveBodyColor(previewData, colorKey)
            if color then
                pcall(function() bodyColors[colorKey .. "3"] = color end)
            end
        end
    end

    local previewHead = model:FindFirstChild("Head")
    if previewHead then
        local hasFace = false
        for _, child in ipairs(previewHead:GetChildren()) do
            if (child:IsA("Decal") or child:IsA("Texture")) and child.Transparency < 1 then
                hasFace = true
                break
            end
        end
        if not hasFace then
            local face = Instance.new("Decal")
            face.Name = "face"
            face.Texture = "rbxasset://textures/face.png"
            face.Face = Enum.NormalId.Front
            face.Parent = previewHead
        end
    end

    model.Name = "CupcakeFitPreview"

    task.spawn(function()
        pcall(function() ContentProvider:PreloadAsync({model}) end)
    end)

    fitPreviewTemplates[data] = model
    return model
end

local function getPreviewModelBounds(model)
    local min = Vector3.new(math.huge, math.huge, math.huge)
    local max = Vector3.new(-math.huge, -math.huge, -math.huge)
    local foundBody = false

    local function includePart(part)
        local cf = part.CFrame
        local size = part.Size
        local hx, hy, hz = size.X * 0.5, size.Y * 0.5, size.Z * 0.5
        for i = 1, 8 do
            local corner = Vector3.new(
                (i % 2 == 1) and -hx or hx,
                (math.floor(i / 2) % 2 == 1) and -hy or hy,
                (i > 4) and -hz or hz
            )
            local point = cf:PointToWorldSpace(corner)
            min = Vector3.new(math.min(min.X, point.X), math.min(min.Y, point.Y), math.min(min.Z, point.Z))
            max = Vector3.new(math.max(max.X, point.X), math.max(max.Y, point.Y), math.max(max.Z, point.Z))
        end
    end

    local accessoryParts = {}
    local otherParts = {}
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") and d.Transparency < 1 then
            if d:FindFirstAncestorOfClass("Accessory") then
                table.insert(accessoryParts, d)
            elseif FIT_PREVIEW_BODY_PARTS[d.Name] then
                includePart(d)
                foundBody = true
            else
                table.insert(otherParts, d)
            end
        end
    end

    if not foundBody then
        for _, d in ipairs(otherParts) do
            includePart(d)
            foundBody = true
        end
        for _, d in ipairs(accessoryParts) do
            includePart(d)
            foundBody = true
        end
        if not foundBody then return nil end
        return min, max
    end

    local bodySize = max - min
    local limitMin = min - bodySize * 0.4
    local limitMax = max + bodySize * 0.4
    for _, d in ipairs(accessoryParts) do
        local pos = d.Position
        if pos.X >= limitMin.X and pos.X <= limitMax.X
            and pos.Y >= limitMin.Y and pos.Y <= limitMax.Y
            and pos.Z >= limitMin.Z and pos.Z <= limitMax.Z then
            includePart(d)
        end
    end

    local pad = (max - min) * 0.06
    return min - pad, max + pad
end

local function refreshFitViewport(viewport)
    if not viewport or not viewport.Parent then return end
    viewport.ImageTransparency = 0.02
    task.spawn(function()
        task.wait()
        if viewport.Parent then viewport.ImageTransparency = 0 end
    end)
end

local function assemblePreviewRig(model)
    local root = model:FindFirstChild("HumanoidRootPart")
    if not root or not root:IsA("BasePart") then return end

    local byPart0, byPart1 = {}, {}
    for _, d in ipairs(model:GetDescendants()) do
        if (d:IsA("Motor6D") or d:IsA("AnimationConstraint")) and d.Part0 and d.Part1 then
            byPart0[d.Part0] = byPart0[d.Part0] or {}
            table.insert(byPart0[d.Part0], d)
            byPart1[d.Part1] = byPart1[d.Part1] or {}
            table.insert(byPart1[d.Part1], d)
        end
    end

    local seen = {[root] = true}
    local queue = {root}
    local index = 1
    while index <= #queue do
        local part = queue[index]
        index = index + 1
        for _, joint in ipairs(byPart0[part] or {}) do
            local child = joint.Part1
            if child and not seen[child] then
                seen[child] = true
                pcall(function()
                    child.CFrame = part.CFrame * joint.C0 * joint.C1:Inverse()
                end)
                table.insert(queue, child)
            end
        end
        for _, joint in ipairs(byPart1[part] or {}) do
            local child = joint.Part0
            if child and not seen[child] then
                seen[child] = true
                pcall(function()
                    child.CFrame = part.CFrame * joint.C1 * joint.C0:Inverse()
                end)
                table.insert(queue, child)
            end
        end
    end
end

local function snapPreviewAccessories(model)
    for _, acc in ipairs(model:GetDescendants()) do
        if acc:IsA("Accessory") then
            local handle = acc:FindFirstChild("Handle")
            if handle and handle:IsA("BasePart") then
                local joint = handle:FindFirstChildWhichIsA("Weld")
                    or handle:FindFirstChildWhichIsA("Motor6D")
                if joint and joint.Part0 and joint.Part1 then
                    pcall(function()
                        if joint.Part1 == handle then
                            handle.CFrame = joint.Part0.CFrame * joint.C0 * joint.C1:Inverse()
                        else
                            handle.CFrame = joint.Part1.CFrame * joint.C1 * joint.C0:Inverse()
                        end
                    end)
                end
            end
        end
    end
end

local function renderFitPreview(viewport, data)
    if not viewport or not viewport.Parent then return end
    viewport:SetAttribute("CupcakePreviewPending", false)

    local template = buildFitPreviewTemplate(data)
    if not template or not viewport.Parent then
        return
    end

    for _, child in ipairs(viewport:GetChildren()) do
        if child:IsA("WorldModel") or child:IsA("Camera") or child:IsA("Model") then
            pcall(function() child:Destroy() end)
        end
    end

    local model = template:Clone()
    if not model then
        return
    end

    local camera = Instance.new("Camera")
    camera.Name = "PreviewCamera"
    camera.CameraType = Enum.CameraType.Scriptable
    camera.FieldOfView = 30
    camera.CFrame = CFrame.lookAt(Vector3.new(0, 0, -12), Vector3.new(0, 0, 0))
    camera.Parent = viewport

    local world = Instance.new("WorldModel")
    world.Name = "PreviewWorld"
    world.Parent = viewport
    viewport.CurrentCamera = camera
    model.Parent = world

    task.wait()
    if not viewport.Parent or model.Parent ~= world then
        pcall(function() model:Destroy() end)
        return
    end

    for _, acc in ipairs(model:GetDescendants()) do
        if acc:IsA("Accessory") and not isLayeredClothing(acc) then
            local handle = acc:FindFirstChild("Handle")
            local joint = handle and (handle:FindFirstChildWhichIsA("Weld") or handle:FindFirstChildWhichIsA("Motor6D"))
            if handle and (not joint or not joint.Part0 or not joint.Part1) then
                pcall(weldAccessory, model, acc)
            end
        end
    end

    assemblePreviewRig(model)
    snapPreviewAccessories(model)

    local min, max = getPreviewModelBounds(model)
    if not min then
        pcall(function() model:Destroy() end)
        return
    end

    local center = (min + max) * 0.5
    local size = max - min
    local radius = math.max(size.X, size.Y, size.Z) * 0.5
    if radius <= 0 then radius = 1 end

    local offset = CFrame.Angles(0, math.rad(-45), 0) * CFrame.new(-center)
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then
            pcall(function()
                d.Anchored = true
                d.CanCollide = false
                d.CanTouch = false
                d.CFrame = offset * d.CFrame
            end)
        end
    end

    local distance = (radius / math.tan(math.rad(camera.FieldOfView) * 0.5)) * 1.08
    camera.CFrame = CFrame.lookAt(
        Vector3.new(0, size.Y * 0.06, -distance),
        Vector3.new(0, size.Y * 0.02, 0)
    )

    refreshFitViewport(viewport)
end

local function queueFitPreview(viewport, data)
    if not viewport or not data then return end
    fitViewportData[viewport] = data
    if viewport:GetAttribute("CupcakePreviewPending") then return end
    viewport:SetAttribute("CupcakePreviewPending", true)
    table.insert(fitPreviewQueue, {viewport = viewport, data = data})
    if fitPreviewWorker then return end

    fitPreviewWorker = task.spawn(function()
        while #fitPreviewQueue > 0 do
            local job = table.remove(fitPreviewQueue, 1)
            if job and job.viewport and job.viewport.Parent then
                local ok = pcall(renderFitPreview, job.viewport, job.data)
                if not ok then
                    job.viewport:SetAttribute("CupcakePreviewPending", false)
                end
            end
            task.wait()
        end
        fitPreviewWorker = nil
    end)
end

local function pokeFitPreviews(container)
    if not container then return end
    for _, obj in ipairs(container:GetDescendants()) do
        if obj:IsA("ViewportFrame") then
            local data = fitViewportData[obj]
            if data then
                queueFitPreview(obj, data)
            else
                refreshFitViewport(obj)
            end
        end
    end
end

local loadAccessoryById = (function()
    local templateCache = {}
    local cacheOrder = {}
    local MAX_CACHED = 100

    local function cloneCached(tpl)
        local ok, cloned = pcall(function() return tpl:Clone() end)
        if ok and cloned then
            sanitizeAccessoryPhysics(cloned)
            return cloned
        end
        return nil
    end

    local function storeTemplate(assetId, acc)
        if not acc or templateCache[assetId] ~= nil then return end
        local ok, tpl = pcall(function() return acc:Clone() end)
        if ok and tpl then
            sanitizeAccessoryPhysics(tpl)
            templateCache[assetId] = tpl
            table.insert(cacheOrder, assetId)
            if #cacheOrder > MAX_CACHED then
                local oldestId = table.remove(cacheOrder, 1)
                local oldTpl = oldestId and templateCache[oldestId]
                templateCache[oldestId] = nil
                if oldTpl and type(oldTpl) == "userdata" then
                    pcall(function() oldTpl:Destroy() end)
                end
            end
        end
    end

    return function(assetId)
        if not assetId or assetId == 0 then return nil end
        local cached = templateCache[assetId]
        if cached == false then return nil end
        if cached then
            local c = cloneCached(cached)
            if c then return c end
            templateCache[assetId] = nil
        end

        local ok, result = pcall(function() return InsertService:LoadAsset(assetId) end)
        if ok and result then
            local acc = result:FindFirstChildOfClass("Accessory")
            if not acc then
                for _, child in pairs(result:GetChildren()) do
                    if child:IsA("Accessory") then
                        acc = child
                        break
                    end
                end
            end
            if acc then
                if isLayeredClothing(acc) then
                    templateCache[assetId] = false
                    pcall(function() result:Destroy() end)
                    return nil
                end
                local clone = acc:Clone()
                sanitizeAccessoryPhysics(clone)
                storeTemplate(assetId, clone)
                pcall(function() result:Destroy() end)
                return clone
            end
            pcall(function() result:Destroy() end)
        end

        local objsOk, objs = pcall(function()
            return game:GetObjects("rbxassetid://" .. tostring(assetId))
        end)
        if objsOk and type(objs) == "table" and objs[1] then
            local first = objs[1]
            local acc = nil
            if first:IsA("Accessory") then
                acc = first
            elseif first:IsA("Model") then
                acc = first:FindFirstChildOfClass("Accessory")
            end
            local out = nil
            if acc and not isLayeredClothing(acc) then
                out = acc:Clone()
                sanitizeAccessoryPhysics(out)
                storeTemplate(assetId, out)
            elseif acc then
                templateCache[assetId] = false
            end
            for _, obj in ipairs(objs) do
                pcall(function() obj:Destroy() end)
            end
            if out then return out end
        end
        return nil
    end
end)()

-- HumanoidDescriptions store the equipped animation pack. Models made from a
-- description do not always expose those ids in their Animate script, so fill
-- any missing standard paths from the description itself.
local cupMergeDescriptionAnimations
do
    local DESC_ANIMATION_PATHS = {
        {prop = "IdleAnimation", paths = {"idle/Animation1"}},
        {prop = "WalkAnimation", paths = {"walk/WalkAnim"}},
        {prop = "RunAnimation", paths = {"run/RunAnim"}},
        {prop = "JumpAnimation", paths = {"jump/JumpAnim"}},
        {prop = "FallAnimation", paths = {"fall/FallAnim"}},
        {prop = "ClimbAnimation", paths = {"climb/ClimbAnim"}},
        {prop = "SwimAnimation", paths = {"swim/Swim"}},
    }

    local function animationIdValue(value)
        if type(value) == "string" and value ~= "" then return value end
        if type(value) == "number" and value > 0 then return "rbxassetid://" .. tostring(math.floor(value)) end
        return nil
    end

    cupMergeDescriptionAnimations = function(data)
        if type(data) ~= "table" then return data end
        local desc = type(data.description) == "table" and data.description or nil
        if not desc then return data end
        local derived = {}
        for _, entry in ipairs(DESC_ANIMATION_PATHS) do
            local id = animationIdValue(desc[entry.prop])
            if id then
                for _, path in ipairs(entry.paths) do
                    derived[path] = id
                end
            end
        end
        if next(derived) == nil then return data end
        if type(data.animations) ~= "table" then data.animations = {} end
        for path, id in pairs(derived) do
            local current = data.animations[path]
            if type(current) ~= "string" or current == "" then
                data.animations[path] = id
            end
        end
        return data
    end
end

local function CaptureAvatarData(targetChar)
    local char = targetChar or player.Character
    if not char then return nil end
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if not humanoid then return nil end
    local descOk, desc = pcall(function() return humanoid:GetAppliedDescription() end)
    if not descOk then desc = nil end

    local data = {version = 3, timestamp = os.time(), rigType = tostring(humanoid.RigType)}

    if desc then
        data.description = {}
        local props = {"Head", "LeftArm", "LeftLeg", "RightArm", "RightLeg", "Torso", "Face", "Shirt", "Pants", "GraphicTShirt", "BodyTypeScale", "DepthScale", "HeightScale", "ProportionScale", "WidthScale", "HeadScale", "IdleAnimation", "WalkAnimation", "RunAnimation", "JumpAnimation", "FallAnimation", "ClimbAnimation", "SwimAnimation"}
        for _, prop in ipairs(props) do
            pcall(function() data.description[prop] = desc[prop] end)
        end

        for humanoidName, descProp in pairs(HUMANOID_SCALE_TO_DESC) do
            local scaleObj = humanoid:FindFirstChild(humanoidName)
            if scaleObj and scaleObj:IsA("NumberValue") then
                data.description[descProp] = scaleObj.Value
            end
        end
        pcall(function()
            local accs = desc:GetAccessories(true)
            data.description.accessories = {}
            local seenAssetIds = {}
            for _, acc in ipairs(accs) do
                if not (acc.AssetId and acc.AssetId ~= 0 and seenAssetIds[acc.AssetId]) then
                    if acc.AssetId and acc.AssetId ~= 0 then seenAssetIds[acc.AssetId] = true end
                    local s = {AssetId = acc.AssetId, AccessoryType = acc.AccessoryType and tostring(acc.AccessoryType) or nil, IsLayered = acc.IsLayered, Order = acc.Order, Puffiness = acc.Puffiness, AttachmentPoint = acc.AttachmentPoint}
                    if typeof(acc.Position) == "Vector3" then s.Position = {acc.Position.X, acc.Position.Y, acc.Position.Z} end
                    if typeof(acc.Rotation) == "Vector3" then s.Rotation = {acc.Rotation.X, acc.Rotation.Y, acc.Rotation.Z} end
                    if typeof(acc.Scale) == "Vector3" then s.Scale = {acc.Scale.X, acc.Scale.Y, acc.Scale.Z} end
                    table.insert(data.description.accessories, s)
                end
            end
        end)
    end

    if humanoid.RigType == Enum.HumanoidRigType.R6 and data.description then
        data.description.accessories = {}
    end

    data.parts = {}
    for _, part in pairs(char:GetDescendants()) do
        if part:IsA("BasePart") then
            local isInAccessory = false
            local parent = part.Parent
            while parent do
                if parent:IsA("Accessory") then isInAccessory = true; break end
                parent = parent.Parent
            end
            if isInAccessory then continue end
            local pdata = serializePart(part)
            pdata.children = {}
            for _, child in pairs(part:GetChildren()) do
                if child:IsA("DataModelMesh") then table.insert(pdata.children, serializeMesh(child))
                elseif child:IsA("Decal") or child:IsA("Texture") then
                    if not (part.Name == "Head" and cupIsFaceObject(child)) then
                        table.insert(pdata.children, serializeDecal(child))
                    end
                elseif child:IsA("Attachment") then table.insert(pdata.children, serializeAttachment(child))
                elseif child:IsA("SurfaceAppearance") then table.insert(pdata.children, serializeSurfaceAppearance(child))
                elseif child:IsA("WrapTarget") then table.insert(pdata.children, serializeWrapTarget(child))
                elseif child:IsA("Weld") or child:IsA("Motor6D") then
                    if child.Part0 and child.Part0.Parent == char and child.Part1 and child.Part1.Parent == char then
                        table.insert(pdata.children, serializeWeld(child))
                    end
                end
            end
            data.parts[part.Name] = pdata
        end
    end

    data.accessoriesManual = {}
    local seenAccessoryNames = {}
    for _, acc in pairs(char:GetDescendants()) do
        if acc:IsA("Accessory") then
            if seenAccessoryNames[acc.Name] then continue end
            seenAccessoryNames[acc.Name] = true
            local adata = {Name = acc.Name, accessoryType = nil, handle = nil, children = {}}
            pcall(function() adata.accessoryType = tostring(acc.AccessoryType) end)
            local handle = acc:FindFirstChild("Handle")
            if handle then
                adata.handle = serializePart(handle)
                for _, child in pairs(handle:GetChildren()) do
                    if child:IsA("DataModelMesh") then table.insert(adata.children, serializeMesh(child))
                    elseif child:IsA("Decal") or child:IsA("Texture") then table.insert(adata.children, serializeDecal(child))
                    elseif child:IsA("Attachment") then table.insert(adata.children, serializeAttachment(child))
                    elseif child:IsA("WrapLayer") then table.insert(adata.children, serializeWrapLayer(child))
                    elseif child:IsA("Weld") or child:IsA("Motor6D") then table.insert(adata.children, serializeWeld(child))
                    elseif child:IsA("SurfaceAppearance") then table.insert(adata.children, serializeSurfaceAppearance(child))
                    end
                end
            end
            table.insert(data.accessoriesManual, adata)
        end
    end

    data.clothing = {}
    for _, obj in pairs(char:GetChildren()) do
        if obj:IsA("Shirt") then data.clothing.shirt = obj.ShirtTemplate
        elseif obj:IsA("Pants") then data.clothing.pants = obj.PantsTemplate
        elseif obj:IsA("ShirtGraphic") then data.clothing.tshirt = obj.Graphic end
    end

    local head = char:FindFirstChild("Head")
    if head then
        local face = nil
        local named = head:FindFirstChild("face")
        if named and named:IsA("Decal") and named.Transparency < 1 then
            face = named
        else
            for _, child in ipairs(head:GetChildren()) do
                if cupIsFaceObject(child) and child.Transparency < 1 then
                    face = child
                    break
                end
            end
        end
        if face then data.face = face.Texture end
    end

    data.animations = {}
    local animate = char:FindFirstChild("Animate")
    if animate then
        local function getAnimPath(animObj)
            local pathParts = {}
            local current = animObj
            while current and current ~= animate do
                table.insert(pathParts, 1, current.Name)
                current = current.Parent
            end
            return table.concat(pathParts, "/")
        end
        for _, obj in pairs(animate:GetDescendants()) do
            if obj:IsA("Animation") then
                local path = getAnimPath(obj)
                data.animations[path] = obj.AnimationId
            end
        end
    end

    local bc = char:FindFirstChild("Body Colors")
    if bc then
        data.bodyColors = {}
        local function gc(prop)
            local ok, val = pcall(function() return bc[prop] end)
            return ok and val and val.Name or nil
        end
        data.bodyColors.HeadColor = gc("HeadColor")
        data.bodyColors.TorsoColor = gc("TorsoColor")
        data.bodyColors.LeftArmColor = gc("LeftArmColor")
        data.bodyColors.LeftLegColor = gc("LeftLegColor")
        data.bodyColors.RightArmColor = gc("RightArmColor")
        data.bodyColors.RightLegColor = gc("RightLegColor")
    end

    data.characterMeshes = {}
    for _, obj in pairs(char:GetChildren()) do
        if obj:IsA("CharacterMesh") then
            local m = {}
            pcall(function() m.BodyPart = tostring(obj.BodyPart) end)
            pcall(function() m.MeshId = obj.MeshId end)
            pcall(function() m.OverlayTextureId = obj.OverlayTextureId end)
            pcall(function() m.BaseTextureId = obj.BaseTextureId end)
            table.insert(data.characterMeshes, m)
        end
    end

    data.scales = {}
    for _, name in ipairs({"BodyDepthScale","BodyHeightScale","BodyWidthScale","BodyTypeScale","BodyProportionScale","HeadScale"}) do
        local obj = humanoid:FindFirstChild(name)
        if obj then data.scales[name] = obj.Value end
    end

    data.walkSpeed = humanoid.WalkSpeed
    data.jumpPower = humanoid.JumpPower

    cupMergeDescriptionAnimations(data)

    return data
end

local function cupCaptureAvatarForUserId(userId, timeout)
    local id = tonumber(userId)
    if not id or id <= 0 then return nil end

    local data, model, desc
    local done = false
    task.spawn(function()
        local ok, fetched = pcall(function()
            return Players:GetHumanoidDescriptionFromUserIdAsync(id)
        end)
        if not ok or not fetched then
            ok, fetched = pcall(function()
                return Players:GetHumanoidDescriptionFromUserId(id)
            end)
        end
        if ok and fetched then
            desc = fetched
            local rigType = Enum.HumanoidRigType.R15
            pcall(function()
                local info = Players:GetCharacterAppearanceInfoAsync(id)
                if info and tostring(info.playerAvatarType) == "R6" then
                    rigType = Enum.HumanoidRigType.R6
                end
            end)
            model = cupCreateModelFromDescription(desc, timeout, rigType)
            if model then
                task.wait()
                task.wait()
                local captureOk, captured = pcall(CaptureAvatarData, model)
                if captureOk then data = captured end
            end
        end
        if not data then
            if model then pcall(function() model:Destroy() end); model = nil end
            local modelOk, directModel = pcall(function()
                return Players:CreateHumanoidModelFromUserIdAsync(id)
            end)
            if not modelOk or not directModel then
                modelOk, directModel = pcall(function()
                    return Players:CreateHumanoidModelFromUserId(id)
                end)
            end
            if modelOk and directModel then
                model = directModel
                task.wait()
                task.wait()
                local captureOk, captured = pcall(CaptureAvatarData, model)
                if captureOk then data = captured end
            end
        end
        done = true
    end)

    local deadline = os.clock() + (timeout or 12)
    while not done and os.clock() < deadline do
        task.wait()
    end
    if not done then
        task.spawn(function()
            while not done do task.wait(0.25) end
            if model then pcall(function() model:Destroy() end) end
            if desc then pcall(function() desc:Destroy() end) end
        end)
        return nil
    end
    if model then pcall(function() model:Destroy() end) end
    if desc then pcall(function() desc:Destroy() end) end
    return data
end

-- Executor-friendly HTTP used for the public avatar web API. The script is
-- normally loaded through game:HttpGet, so that path is tried first.
-- Everything lives inside one table so the main chunk stays under Delta's
-- 200-register limit.
local cupHttp = (function()
local cupResolvedUserIds = {}
local cupOutfitCache = {}

local function cupJsonDecode(body)
    if type(body) ~= "string" or body == "" then return nil end
    local ok, decoded = pcall(function() return HttpService:JSONDecode(body) end)
    if ok then return decoded end
    return nil
end

local function cupUrlEncode(value)
    return tostring(value):gsub("([^%w%-%._~])", function(char)
        return string.format("%%%02X", string.byte(char))
    end)
end

local function cupHttpRequest(method, url, body, contentType)
    if type(url) ~= "string" or url == "" then return nil end
    method = tostring(method or "GET"):upper()

    if method == "GET" then
        local ok, response = pcall(function() return game:HttpGet(url) end)
        if ok and type(response) == "string" and response ~= "" then return response end
    else
        local post = nil
        pcall(function() post = game.HttpPost end)
        if type(post) == "function" then
            local ok, response = pcall(post, url, body or "", contentType or "application/json")
            if ok and type(response) == "string" and response ~= "" then return response end
        end
    end

    local genv = (getgenv and getgenv()) or _G or {}
    local candidates = {}
    local function addCandidate(fn)
        if type(fn) == "function" then table.insert(candidates, fn) end
    end
    addCandidate(rawget(genv, "request"))
    addCandidate(rawget(genv, "http_request"))
    addCandidate(type(syn) == "table" and syn.request or nil)
    addCandidate(type(http) == "table" and http.request or nil)
    addCandidate(type(http) == "function" and http or nil)
    for _, fn in ipairs(candidates) do
        local options = {Url = url, Method = method}
        if body ~= nil then options.Body = body end
        if contentType then options.Headers = {["Content-Type"] = contentType} end
        local sent, response = pcall(fn, options)
        if sent then
            if type(response) == "string" and response ~= "" then
                return response
            elseif type(response) == "table" then
                local out = response.Body or response.body or response.response
                if type(out) == "string" and out ~= "" then return out end
            end
        end
    end

    local hs = game:GetService("HttpService")
    if method == "GET" then
        local fallbackOk, fallbackBody = pcall(function() return hs:GetAsync(url) end)
        if fallbackOk and type(fallbackBody) == "string" and fallbackBody ~= "" then
            return fallbackBody
        end
    else
        local fallbackOk, fallbackBody = pcall(function()
            return hs:PostAsync(url, body or "", Enum.HttpContentType.ApplicationJson)
        end)
        if fallbackOk and type(fallbackBody) == "string" and fallbackBody ~= "" then
            return fallbackBody
        end
    end
    return nil
end

local function cupHttpGet(url)
    return cupHttpRequest("GET", url)
end

local function cupResolveUserId(input)
    local text = tostring(input or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^@", "")
    if text == "" then return nil end

    local fromUrl = text:match("users/(%d+)")
    local asId = tonumber(fromUrl or text)
    if asId and asId > 0 and asId <= 1e15 then return asId end

    -- Tolerate IDs copied with thousands separators/spaces.
    if text:match("^[%d,%s]+$") then
        local cleaned = tonumber(text:gsub("[^%d]", ""))
        if cleaned and cleaned > 0 and cleaned <= 1e15 then return cleaned end
    end

    local cacheKey = text:lower()
    if cupResolvedUserIds[cacheKey] then return cupResolvedUserIds[cacheKey] end

    local safe = text:gsub("[^%w_]", "")

    local function tryEngine()
        local ok, resolved = pcall(function()
            return Players:GetUserIdFromNameAsync(text)
        end)
        local id = ok and tonumber(resolved) or nil
        if id and id > 0 then return id end
        return nil
    end

    local function tryOldApi()
        if safe == "" then return nil end
        local decoded = cupJsonDecode(
            cupHttpGet("https://api.roblox.com/users/get-by-username?username=" .. safe))
        if type(decoded) == "table" then
            local id = tonumber(decoded.Id or decoded.id or decoded.UserId)
            if id and id > 0 then return id end
        end
        return nil
    end

    local function tryUsersApi(host)
        if safe == "" then return nil end
        local payload = nil
        pcall(function()
            payload = HttpService:JSONEncode({usernames = {text}, excludeBannedUsers = false})
        end)
        if not payload then return nil end
        local body = cupHttpRequest("POST", "https://" .. (host or "users.roblox.com") .. "/v1/usernames/users",
            payload, "application/json")
        local decoded = cupJsonDecode(body)
        if type(decoded) == "table" and type(decoded.data) == "table"
            and type(decoded.data[1]) == "table" then
            local id = tonumber(decoded.data[1].id)
            if id and id > 0 then return id end
        end
        return nil
    end

    local function tryProfileHtml()
        if safe == "" then return nil end
        local html = cupHttpGet("https://www.roblox.com/users/profile?username=" .. cupUrlEncode(text))
        if type(html) == "string" then
            local id = tonumber(html:match("users/(%d+)/profile"))
            if not id then id = tonumber(html:match('"userId":(%d+)')) end
            if id and id > 0 then return id end
        end
        return nil
    end

    local function trySearchApi(host)
        if safe == "" then return nil end
        local decoded = cupJsonDecode(
            cupHttpGet("https://" .. (host or "users.roblox.com") .. "/v1/users/search?keyword=" .. cupUrlEncode(text) .. "&limit=10"))
        if type(decoded) == "table" and type(decoded.data) == "table" then
            local wanted = text:lower()
            local displayId, displayCount = nil, 0
            for _, item in ipairs(decoded.data) do
                if type(item) == "table" then
                    if tostring(item.name or ""):lower() == wanted then
                        local id = tonumber(item.id)
                        if id and id > 0 then return id end
                    end
                    if tostring(item.displayName or ""):lower() == wanted then
                        local id = tonumber(item.id)
                        if id and id > 0 then
                            displayId = id
                            displayCount = displayCount + 1
                        end
                    end
                end
            end
            -- Only trust a display-name match when it is unambiguous.
            if displayId and displayCount == 1 then return displayId end
        end
        return nil
    end

    local id = tryEngine()
    if id then
        cupResolvedUserIds[cacheKey] = id
        return id
    end

    -- Username lookups are rate-limited now and then; try a few different
    -- routes with a short backoff instead of failing on the first 429.
    for attempt = 1, 5 do
        if attempt == 1 then
            id = tryOldApi() or tryUsersApi()
        elseif attempt == 2 then
            id = tryUsersApi() or tryUsersApi("users.roproxy.com") or trySearchApi()
        elseif attempt == 3 then
            id = tryEngine() or trySearchApi() or trySearchApi("users.roproxy.com")
        elseif attempt == 4 then
            id = tryProfileHtml() or tryUsersApi("users.roproxy.com")
        else
            id = trySearchApi("users.roproxy.com") or tryProfileHtml() or tryUsersApi()
        end
        if id then
            cupResolvedUserIds[cacheKey] = id
            return id
        end
        task.wait(0.35 * attempt)
    end
    return nil
end

local function cupParseOutfits(decoded)
    if type(decoded) ~= "table" then return nil end
    local list = decoded.data or decoded.outfits
    if type(list) ~= "table" then return nil end
    local outfits = {}
    for _, item in ipairs(list) do
        if type(item) == "table" then
            local outfitId = tonumber(item.id or item.outfitId)
            -- Ignore non-avatar outfit types (dynamic heads, shoes, etc.)
            -- when the API labels them; missing type means a normal outfit.
            local outfitType = item.outfitType
            local isAvatarOutfit = type(outfitType) ~= "string" or outfitType:lower() == "avatar"
            if outfitId and outfitId > 0 and isAvatarOutfit then
                table.insert(outfits, {
                    id = outfitId,
                    name = tostring(item.name or ("Outfit " .. outfitId)),
                })
            end
        end
    end
    return outfits
end

local function cupFetchUserOutfits(userId)
    local id = tonumber(userId)
    if not id or id <= 0 then return nil end

    local cached = cupOutfitCache[id]
    if cached and (os.time() - cached.time) < 15 then
        return cached.outfits
    end

    local urls = {
        "https://avatar.roblox.com/v1/users/" .. tostring(id) .. "/outfits?itemsPerPage=50&page=1",
        "https://avatar.roblox.com/v2/avatar/users/" .. tostring(id) .. "/outfits?itemsPerPage=50&page=1",
        "https://avatar.roproxy.com/v1/users/" .. tostring(id) .. "/outfits?itemsPerPage=50&page=1",
        "https://avatar.roproxy.com/v2/avatar/users/" .. tostring(id) .. "/outfits?itemsPerPage=50&page=1",
    }
    for attempt = 1, #urls do
        local outfits = cupParseOutfits(cupJsonDecode(cupHttpGet(urls[attempt])))
        if outfits then
            if #outfits > 0 then
                cupOutfitCache[id] = {outfits = outfits, time = os.time()}
            end
            return outfits
        end
        task.wait(0.3 * attempt)
    end

    -- One slower retry for transient 429s.
    task.wait(0.8)
    for _, url in ipairs({urls[1], urls[3]}) do
        local outfits = cupParseOutfits(cupJsonDecode(cupHttpGet(url)))
        if outfits then
            if #outfits > 0 then
                cupOutfitCache[id] = {outfits = outfits, time = os.time()}
            end
            return outfits
        end
    end
    return nil
end

local function cupCaptureAvatarFromOutfitId(outfitId, timeout)
    local id = tonumber(outfitId)
    if not id or id <= 0 then return nil end

    local fetched
    local ok, desc = pcall(function()
        return Players:GetHumanoidDescriptionFromOutfitIdAsync(id)
    end)
    if ok and desc then
        fetched = desc
    else
        ok, desc = pcall(function()
            return Players:GetHumanoidDescriptionFromOutfitId(id)
        end)
        if ok and desc then fetched = desc end
    end
    if not fetched then return nil end

    local data = nil
    for _, rigType in ipairs({Enum.HumanoidRigType.R15, Enum.HumanoidRigType.R6}) do
        local model = cupCreateModelFromDescription(fetched, timeout or 12, rigType)
        if model then
            task.wait()
            task.wait()
            local captureOk, captured = pcall(CaptureAvatarData, model)
            pcall(function() model:Destroy() end)
            if captureOk and type(captured) == "table" then
                data = captured
                break
            end
        end
        if scriptUnloaded then break end
    end
    pcall(function() fetched:Destroy() end)
    return data
end

return {
    ResolveUserId = cupResolveUserId,
    FetchUserOutfits = cupFetchUserOutfits,
    CaptureOutfit = cupCaptureAvatarFromOutfitId,
}
end)()

local follower = nil
local applyingFollower = false
local r15UsingFollower = false

function CupStore.applyHitboxGhost()
    local f = follower
    local ghost = f ~= nil and settings.showHitbox
    local shown = ghost and not f.firstPersonHidden
    if not ghost and f and f.highlight then
        pcall(function() f.highlight:Destroy() end)
        f.highlight = nil
    end
    for part in pairs(hiddenPartOriginals) do
        if part.Parent then
            local t = shown and math.max(hiddenPartOriginals[part] or 0, 0.82) or 1
            local m = shown and 0 or 1
            pcall(function()
                part.Transparency = t
                part.LocalTransparencyModifier = m
            end)
        else
            hiddenPartOriginals[part] = nil
        end
    end
    for decal in pairs(hiddenDecalOriginals) do
        if decal.Parent then
            pcall(function() decal.Transparency = 1 end)
        else
            hiddenDecalOriginals[decal] = nil
        end
    end
    if shown then
        if not (f.highlight and f.highlight.Parent) then
            if f.highlight then pcall(function() f.highlight:Destroy() end) end
            f.highlight = nil
            if f.char and f.char.Parent then
                local h = Instance.new("Highlight")
                h.Name = "CupcakeHitboxGhost"
                pcall(function()
                    h.FillColor = Color3.fromRGB(154, 225, 255)
                    h.FillTransparency = 0.62
                    h.OutlineColor = Color3.fromRGB(214, 246, 255)
                    h.OutlineTransparency = 0.18
                    h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                end)
                h.Parent = f.char
                f.highlight = h
            end
        end
        if f.highlight then pcall(function() f.highlight.Enabled = true end) end
    elseif f and f.highlight then
        pcall(function() f.highlight.Enabled = false end)
    end
end

local R15_BODY_PARTS = {
    Head = true, UpperTorso = true, LowerTorso = true,
    LeftUpperArm = true, LeftLowerArm = true, LeftHand = true,
    RightUpperArm = true, RightLowerArm = true, RightHand = true,
    LeftUpperLeg = true, LeftLowerLeg = true, LeftFoot = true,
    RightUpperLeg = true, RightLowerLeg = true, RightFoot = true,
}

local function stashTransparency(d, map, attr)
    local t = map[d]
    if t ~= nil then return t end
    t = d:GetAttribute(attr)
    if t == nil then
        t = d.Transparency
        pcall(function() d:SetAttribute(attr, t) end)
    end
    map[d] = t
    return t
end

local function stashWrapEnabled(d)
    local v = hiddenWrapOriginals[d]
    if v ~= nil then return v end
    v = d:GetAttribute(ORIG_WRAP_ATTR)
    if v == nil then
        v = d.Enabled
        pcall(function() d:SetAttribute(ORIG_WRAP_ATTR, v) end)
    end
    hiddenWrapOriginals[d] = v
    return v
end

local function hideInstance(d)
    if d:FindFirstAncestorOfClass("Tool") then return end
    if d:IsA("BasePart") then
        stashTransparency(d, hiddenPartOriginals, ORIG_PART_ATTR)
        local ghost = settings.showHitbox and follower ~= nil and not follower.firstPersonHidden
        pcall(function()
            d.Transparency = ghost and math.max(originalPartTransparency(d), 0.82) or 1
            d.LocalTransparencyModifier = ghost and 0 or 1
        end)
    elseif d:IsA("Decal") or d:IsA("Texture") then
        stashTransparency(d, hiddenDecalOriginals, ORIG_DECAL_ATTR)
        pcall(function() d.Transparency = 1 end)
    elseif d:IsA("WrapLayer") then
        stashWrapEnabled(d)
        pcall(function() d.Enabled = false end)
    end
end

local function unhideInstance(d)
    local isPart = d:IsA("BasePart")
    local map = isPart and hiddenPartOriginals or hiddenDecalOriginals
    local attr = isPart and ORIG_PART_ATTR or ORIG_DECAL_ATTR
    local t = map[d]
    if t == nil then t = d:GetAttribute(attr) end
    if t ~= nil then
        pcall(function() d.Transparency = t end)
        pcall(function() d:SetAttribute(attr, nil) end)
    end
    map[d] = nil
    if isPart then
        pcall(function() d.LocalTransparencyModifier = 0 end)
    end
end

local function unhideWrapLayer(d)
    local v = hiddenWrapOriginals[d]
    if v == nil then v = d:GetAttribute(ORIG_WRAP_ATTR) end
    if v ~= nil then
        pcall(function() d.Enabled = v end)
        pcall(function() d:SetAttribute(ORIG_WRAP_ATTR, nil) end)
    end
    hiddenWrapOriginals[d] = nil
end

local function recoverHiddenAvatar(char)
    if not char then return end
    for _, child in ipairs(char:GetChildren()) do
        if child:IsA("Highlight") and child.Name == "CupcakeHitboxGhost" then
            pcall(function() child:Destroy() end)
        end
    end
    for _, d in ipairs(char:GetDescendants()) do
        local isPart = d:IsA("BasePart")
        local isDecal = d:IsA("Decal") or d:IsA("Texture")
        local isWrap = d:IsA("WrapLayer")
        if isPart or isDecal then
            local attr = isPart and ORIG_PART_ATTR or ORIG_DECAL_ATTR
            local orig = d:GetAttribute(attr)
            if orig ~= nil then
                pcall(function() d.Transparency = orig end)
                pcall(function() d:SetAttribute(attr, nil) end)
            end
            if isPart then
                pcall(function() d.LocalTransparencyModifier = 0 end)
            end
        elseif isWrap then
            local orig = d:GetAttribute(ORIG_WRAP_ATTR)
            if orig ~= nil then
                pcall(function() d.Enabled = orig end)
                pcall(function() d:SetAttribute(ORIG_WRAP_ATTR, nil) end)
            end
        end
    end
end

local function clearFollower()
    local f = follower
    follower = nil
    r15UsingFollower = false
    if f and f.highlight then
        pcall(function() f.highlight:Destroy() end)
        f.highlight = nil
    end
    if f and f.conn then pcall(function() f.conn:Disconnect() end) end
    if f and f.descConn then pcall(function() f.descConn:Disconnect() end) end
    for d in pairs(hiddenPartOriginals) do unhideInstance(d) end
    for d in pairs(hiddenDecalOriginals) do unhideInstance(d) end
    for d in pairs(hiddenWrapOriginals) do unhideWrapLayer(d) end
    if f then pcall(function() f.model:Destroy() end) end
end

local function isAnimatedJoint(obj)
    return obj:IsA("Motor6D") or obj:IsA("AnimationConstraint")
end

local function animationPath(animate, animObj)
    if not animate or not animObj then return nil end
    local pathParts = {}
    local current = animObj
    while current and current ~= animate do
        table.insert(pathParts, 1, current.Name)
        current = current.Parent
    end
    if current ~= animate then return nil end
    return table.concat(pathParts, "/")
end

local FOOT_NAMES = {"LeftFoot", "RightFoot", "Left Leg", "Right Leg"}

local function collectFeet(character)
    local feet = {}
    if not character then return feet end
    for _, footName in ipairs(FOOT_NAMES) do
        local foot = character:FindFirstChild(footName)
        if foot and foot:IsA("BasePart") then
            table.insert(feet, foot)
        end
    end
    return feet
end

local function footBottomYFromParts(feet)
    local lowest = math.huge
    for _, foot in ipairs(feet) do
        if foot.Parent then
            local cf = foot.CFrame
            local size = foot.Size
            local _, y, _, _, _, _, r10, r11, r12 = cf:GetComponents()
            local bottom = y - (math.abs(r10) * size.X + math.abs(r11) * size.Y + math.abs(r12) * size.Z) * 0.5
            if bottom < lowest then lowest = bottom end
        end
    end
    return lowest
end

local function applyFollower(char, humanoid, data)
    if applyingFollower then return false end
    applyingFollower = true
    clearFollower()

    for _, obj in ipairs(workspace:GetChildren()) do
        if obj.Name == "CupcakeFollower" then
            pcall(function() obj:Destroy() end)
        end
    end
    local runtime = CupStore.runtime()
    local oldFollower = runtime:FindFirstChild("CupcakeFollower")
    if oldFollower then pcall(function() oldFollower:Destroy() end) end

    local followerData = data
    if cupFitRigIsR6(data) then
        local meshColors = cupR6MeshBodyColors(data)
        if meshColors then
            followerData = {}
            for key, value in pairs(data) do followerData[key] = value end
            followerData.meshColors = meshColors
        end
    end
    local built, model = pcall(buildPreviewRig, followerData, true)
    if not built or not model then
        applyingFollower = false
        return false
    end
    if player.Character ~= char or not char.Parent then
        pcall(function() model:Destroy() end)
        applyingFollower = false
        return false
    end

    local cloneHum = model:FindFirstChildOfClass("Humanoid")
    local cloneRoot = model:FindFirstChild("HumanoidRootPart")
    local realRoot = char:FindFirstChild("HumanoidRootPart")
    if not cloneRoot or not realRoot then
        model:Destroy()
        applyingFollower = false
        return false
    end

    model.Name = "CupcakeFollower"

    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("Accessory") then
            pcall(function() weldAccessory(model, d) end)
        elseif d:IsA("WrapLayer") then
            pcall(function() d.Enabled = true end)
        end
    end

    if cloneHum then
        pcall(function() cloneHum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None end)
        pcall(function() cloneHum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff end)
        pcall(function() cloneHum.NameDisplayDistance = 0 end)
        pcall(function() cloneHum.HealthDisplayDistance = 0 end)
        pcall(function() cloneHum.EvaluateStateMachine = false end)
        pcall(function() cloneHum.AutoRotate = false end)
        pcall(function() cloneHum.BreakJointsOnDeath = false end)
        pcall(function() cloneHum.RequiresNeck = false end)
        pcall(function() cloneHum.MaxHealth = 1e9 end)
        pcall(function() cloneHum.Health = 1e9 end)
        local decoyAnimate = model:FindFirstChild("Animate")
        if decoyAnimate then pcall(function() decoyAnimate:Destroy() end) end
        local animator = cloneHum:FindFirstChildOfClass("Animator")
        if not animator and type(data.animations) == "table" and next(data.animations) ~= nil then
            animator = Instance.new("Animator")
            animator.Parent = cloneHum
        end
        if animator then
            for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
                pcall(function() track:Stop(0) end)
            end
        end
    end

    local visibleCore = 0
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") and R15_BODY_PARTS[d.Name] and d.Transparency < 1 then
            visibleCore = visibleCore + 1
        end
    end
    if visibleCore == 0 then
        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("BasePart") and R15_BODY_PARTS[d.Name] then
                d.Transparency = 0
            end
        end
    end

    model.PrimaryPart = cloneRoot
    local pivotDelta = realRoot.CFrame * cloneRoot.CFrame:Inverse()
    local decoyParts = {}
    local allParts = {}
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then
            table.insert(allParts, d)
            d.Anchored = true
        end
    end
    for _, d in ipairs(allParts) do
        pcall(function() d.CFrame = pivotDelta * d.CFrame end)
    end
    for _, d in ipairs(allParts) do
        table.insert(decoyParts, d)
        d.Anchored = not d:FindFirstAncestorOfClass("Accessory")
        d.CanCollide = false
        d.CanTouch = false
        d.CanQuery = false
        d.Massless = true
        pcall(function() d.LocalTransparencyModifier = 0 end)
    end

    pcall(function()
        local physics = game:GetService("PhysicsService")
        pcall(function() physics:RegisterCollisionGroup("CupcakeDecoy") end)
        local groups = {Default = true}
        for _, d in ipairs(char:GetDescendants()) do
            if d:IsA("BasePart") then groups[d.CollisionGroup] = true end
        end
        for g in pairs(groups) do
            pcall(function() physics:CollisionGroupSetCollidable("CupcakeDecoy", g, false) end)
        end
        for _, p in ipairs(decoyParts) do
            pcall(function() p.CollisionGroup = "CupcakeDecoy" end)
        end
    end)

    local cloneDrop
    local decoyFeet = collectFeet(model)
    local realFeet = collectFeet(char)
    local decoyFootBottom = footBottomYFromParts(decoyFeet)
    if decoyFootBottom < math.huge then
        cloneDrop = cloneRoot.Position.Y - decoyFootBottom
    elseif cloneHum then
        cloneDrop = cloneHum.HipHeight + cloneRoot.Size.Y / 2
    else
        cloneDrop = realRoot.Size.Y / 2
    end
    local realDrop
    local realFootBottom = footBottomYFromParts(realFeet)
    if realFootBottom < math.huge then
        realDrop = realRoot.Position.Y - realFootBottom
    else
        realDrop = humanoid.HipHeight + realRoot.Size.Y / 2
    end
    local dropOffset = cloneDrop - realDrop

    local realJoints = {}
    for _, d in ipairs(char:GetDescendants()) do
        if isAnimatedJoint(d) and d.Part1 and not d:FindFirstAncestorOfClass("Accessory") then
            local existing = realJoints[d.Part1.Name]

            if not existing or d:IsA("AnimationConstraint") then
                realJoints[d.Part1.Name] = d
            end
        end
    end

    local decoyJoints = {}
    for _, d in ipairs(model:GetDescendants()) do
        if isAnimatedJoint(d) and d.Part0 and d.Part1
            and d.Part0:IsDescendantOf(model) and d.Part1:IsDescendantOf(model)
            and not d:FindFirstAncestorOfClass("Accessory") then
            table.insert(decoyJoints, d)
        end
    end

    local byPart0, byPart1 = {}, {}
    for _, j in ipairs(decoyJoints) do
        byPart0[j.Part0] = byPart0[j.Part0] or {}
        table.insert(byPart0[j.Part0], j)
        byPart1[j.Part1] = byPart1[j.Part1] or {}
        table.insert(byPart1[j.Part1], j)
    end
    local links = {}
    local placed = {[cloneRoot] = true}
    local queue = {cloneRoot}
    local qi = 1
    while qi <= #queue do
        local parent = queue[qi]
        qi = qi + 1
        local candidates = {}
        for _, j in ipairs(byPart0[parent] or {}) do
            table.insert(candidates, {joint = j, child = j.Part1, reversed = false})
        end
        for _, j in ipairs(byPart1[parent] or {}) do
            table.insert(candidates, {joint = j, child = j.Part0, reversed = true})
        end
        for _, c in ipairs(candidates) do
            local child = c.child
            if child and not placed[child] then
                placed[child] = true
                table.insert(queue, child)
                local real = realJoints[child.Name]
                if real then
                    local pre, post
                    if c.reversed then
                        pre = c.joint.C1
                        post = c.joint.C0:Inverse()
                    else
                        pre = c.joint.C0
                        post = c.joint.C1:Inverse()
                    end
                    table.insert(links, {
                        parent = parent,
                        child = child,
                        pre = pre,
                        post = post,
                        real = real,
                        reversed = c.reversed,
                        jointClass = c.joint.ClassName,
                    })
                end
            end
        end
    end
    if #links == 0 then
        pcall(function() model:Destroy() end)
        applyingFollower = false
        return false
    end

    local head = model:FindFirstChild("Head")
    local visibleParts = {}
    local visibleDecals = {}
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("BasePart") then
            visibleParts[d] = d.Transparency
        elseif d:IsA("Decal") or d:IsA("Texture") then
            visibleDecals[d] = d.Transparency
        end
    end

    cupMergeDescriptionAnimations(data)

    local state = {
        char = char, model = model, root = cloneRoot, realRoot = realRoot,
        dropOffset = dropOffset, links = links, humanoid = cloneHum,
        parts = decoyParts, decoyFeet = decoyFeet, realFeet = realFeet,
        head = head, visibleParts = visibleParts, visibleDecals = visibleDecals,
        realHumanoid = humanoid, animate = char:FindFirstChild("Animate"),
        savedAnims = ((not cupFitRigIsR6(data)) and type(data.animations) == "table" and next(data.animations) ~= nil)
            and data.animations or nil,
        decoyAnimator = cloneHum and cloneHum:FindFirstChildOfClass("Animator") or nil,
        animTracks = {}, animActive = false, animPaths = setmetatable({}, {__mode = "k"}),
        animPlaying = {},
        conn = nil, descConn = nil, dropReady = false, stillSince = nil, spawnedAt = os.clock(), settleAt = nil, settleDone = false,
        firstPersonHidden = false, hideAt = 0, maintAt = 0, eyeAt = 0, heightAt = 0,
    }
    follower = state

    cloneRoot.CFrame = realRoot.CFrame + Vector3.new(0, dropOffset, 0)
    for _, l in ipairs(links) do
        local real = l.real
        if real and real.Parent then
            local t = real.Transform
            if l.reversed then t = t:Inverse() end
            l.child.CFrame = l.parent.CFrame * l.pre * t * l.post
        else
            l.child.CFrame = l.parent.CFrame * l.pre * l.post
        end
    end
    model.Parent = CupStore.runtime()

    if cloneHum then
        pcall(function() cloneHum:SetStateEnabled(Enum.HumanoidStateType.Physics, true) end)
        pcall(function() cloneHum:ChangeState(Enum.HumanoidStateType.Physics) end)
    end

    if state.savedAnims and state.decoyAnimator then
        for _, p in ipairs(state.parts) do
            if p ~= cloneRoot and not p:FindFirstAncestorOfClass("Accessory") then
                pcall(function() p.Anchored = false end)
            end
        end
    end

    if state.savedAnims then
        task.spawn(function()
            local assets = {}
            for _, id in pairs(state.savedAnims) do
                if type(id) == "string" and id ~= "" then
                    local a = Instance.new("Animation")
                    a.AnimationId = id
                    table.insert(assets, a)
                end
            end
            if #assets > 0 then
                pcall(function() game:GetService("ContentProvider"):PreloadAsync(assets) end)
            end
            for _, a in ipairs(assets) do
                pcall(function() a:Destroy() end)
            end
        end)
    end

    for _, d in ipairs(char:GetDescendants()) do hideInstance(d) end
    state.descConn = char.DescendantAdded:Connect(function(d)
        if follower ~= state then return end
        hideInstance(d)
        if d:IsA("Model") or d:IsA("Accessory") then
            for _, c in ipairs(d:GetDescendants()) do hideInstance(c) end
        end
    end)
    CupStore.applyHitboxGhost()

    local function stopAnimEntry(entry)
        if not entry then return end
        pcall(function() entry.track:Stop(0.1) end)
        local anim = entry.anim
        task.delay(0.12, function()
            if anim then pcall(function() anim:Destroy() end) end
        end)
    end

    local function syncDecoyAnimations(f, now)
        if not f.savedAnims or not f.decoyAnimator then return false end
        local realAnimator = f.realHumanoid and f.realHumanoid:FindFirstChildOfClass("Animator")
        if not realAnimator then return false end

        local realTracks = realAnimator:GetPlayingAnimationTracks()
        local playing = f.animPlaying
        table.clear(playing)
        local active = 0

        for _, realTrack in ipairs(realTracks) do
            local source = realTrack.Animation
            if source then
                playing[realTrack] = true
                local path = f.animPaths[source]
                if path == nil then
                    path = animationPath(f.animate, source) or false
                    f.animPaths[source] = path
                end
                if path == false then path = nil end
                local id = path and f.savedAnims[path] or nil
                if type(id) ~= "string" or id == "" then id = source.AnimationId end

                local entry = f.animTracks[realTrack]
                if entry and entry.id ~= id then
                    stopAnimEntry(entry)
                    f.animTracks[realTrack] = nil
                    entry = nil
                end

                if not entry then
                    local sourceAnim = Instance.new("Animation")
                    sourceAnim.Name = "CupcakeAnim"
                    sourceAnim.AnimationId = id
                    sourceAnim.Parent = f.model

                    local decoyTrack
                    local loaded = pcall(function()
                        decoyTrack = f.decoyAnimator:LoadAnimation(sourceAnim)
                    end)
                    if loaded and decoyTrack then
                        entry = {track = decoyTrack, anim = sourceAnim, id = id, speed = realTrack.Speed, weight = realTrack.WeightCurrent, syncUntil = now + 1.5}
                        f.animTracks[realTrack] = entry
                        pcall(function() decoyTrack.Looped = true end)
                        pcall(function() decoyTrack.Priority = realTrack.Priority end)
                        pcall(function() decoyTrack:Play(0, 1, realTrack.Speed) end)
                        pcall(function() decoyTrack.TimePosition = realTrack.TimePosition end)
                        pcall(function() decoyTrack:AdjustWeight(realTrack.WeightCurrent, 0) end)
                    else
                        pcall(function() sourceAnim:Destroy() end)
                    end
                end

                if entry then
                    active = active + 1
                    local weight = realTrack.WeightCurrent
                    pcall(function()
                        if not entry.track.IsPlaying then
                            entry.track:Play(0, 1, realTrack.Speed)
                            entry.weight = nil
                            entry.track.TimePosition = realTrack.TimePosition
                            entry.syncUntil = now + 0.5
                        end
                        if math.abs(entry.speed - realTrack.Speed) > 0.01 then
                            entry.speed = realTrack.Speed
                            entry.track:AdjustSpeed(realTrack.Speed)
                        end
                        if entry.syncUntil then
                            if now < entry.syncUntil then
                                local decoyPos, decoyLen = entry.track.TimePosition, entry.track.Length
                                if decoyLen > 0 then
                                    local delta = math.abs(decoyPos - realTrack.TimePosition)
                                    delta = math.min(delta, math.abs(decoyLen - delta))
                                    if delta > 0.05 then
                                        entry.track.TimePosition = realTrack.TimePosition
                                    else
                                        entry.syncUntil = nil
                                    end
                                end
                            else
                                entry.syncUntil = nil
                            end
                        end
                        if entry.weight == nil or math.abs(entry.weight - weight) > 0.01 then
                            entry.weight = weight
                            entry.track:AdjustWeight(weight, 0.06)
                        end
                    end)
                end
            end
        end

        for realTrack, entry in pairs(f.animTracks) do
            if not playing[realTrack] then
                stopAnimEntry(entry)
                f.animTracks[realTrack] = nil
            end
        end

        return active > 0
    end

    local function step()
        local f = follower
        if not f then return end
        if myRunId ~= _G.CupcakeRunId
            or player.Character ~= f.char
            or not f.char.Parent
            or not f.model
            or not f.model.Parent
            or not f.model:IsDescendantOf(workspace)
            or not f.root
            or not f.root.Parent then
            clearFollower()
            return
        end

        local now = os.clock()

        if now - f.hideAt > 0.25 then
            f.hideAt = now
            CupStore.applyHitboxGhost()
        end

        if now - f.maintAt > 0.5 then
            f.maintAt = now
            if f.humanoid and f.humanoid.Parent then
                if f.humanoid:GetState() ~= Enum.HumanoidStateType.Physics then
                    pcall(function() f.humanoid:ChangeState(Enum.HumanoidStateType.Physics) end)
                end
            end
            for _, p in ipairs(f.parts) do
                if p.Parent then
                    if p:FindFirstAncestorOfClass("Accessory") then
                        if p.Anchored then p.Anchored = false end
                    elseif p == f.root then
                        if not p.Anchored then p.Anchored = true end
                    elseif f.savedAnims and f.decoyAnimator then
                        if p.Anchored then p.Anchored = false end
                    elseif not p.Anchored then
                        p.Anchored = true
                    end
                    if p.CanCollide then p.CanCollide = false end
                    if p.CanTouch then p.CanTouch = false end
                    if p.CanQuery then p.CanQuery = false end
                end
            end
        end

        if not (f.realRoot and f.realRoot.Parent) then
            clearFollower()
            return
        end

        f.animActive = syncDecoyAnimations(f, now)
        local animDriving = f.animActive

        if f.dropReady then
            local grounded = false
            local moving = true
            if f.realHumanoid and f.realHumanoid.Parent then
                grounded = f.realHumanoid.FloorMaterial ~= Enum.Material.Air
                moving = f.realHumanoid.MoveDirection.Magnitude >= 0.05
            end
            local still = grounded and not moving
            local loadCheck = false
            if not f.settleDone and (now - f.spawnedAt) >= 1 then
                if grounded then
                    f.settleAt = f.settleAt or now
                    if now - f.settleAt <= 1.5 then
                        loadCheck = true
                    else
                        f.settleDone = true
                    end
                else
                    f.settleAt = nil
                end
            end
            if still then
                f.stillSince = f.stillSince or now
            else
                f.stillSince = nil
            end
            if (loadCheck or (still and now - f.stillSince >= 1)) and now - f.heightAt >= 0.25 then
                f.heightAt = now
                local decoyFoot = footBottomYFromParts(f.decoyFeet)
                local realFoot = footBottomYFromParts(f.realFeet)
                if decoyFoot < math.huge and realFoot < math.huge then
                    local target = (f.root.Position.Y - decoyFoot) - (f.realRoot.Position.Y - realFoot)
                    local delta = target - f.dropOffset
                    if math.abs(delta) > 0.01 then
                        f.dropOffset = f.dropOffset + delta * 0.5
                    end
                end
            end
        end
        f.dropReady = true

        f.root.CFrame = f.realRoot.CFrame + Vector3.new(0, f.dropOffset, 0)
        if not animDriving then
            for _, l in ipairs(f.links) do
                local real = l.real
                if real and real.Parent then
                    local t = real.Transform
                    if l.reversed then t = t:Inverse() end
                    l.child.CFrame = l.parent.CFrame * l.pre * t * l.post
                else
                    l.child.CFrame = l.parent.CFrame * l.pre * l.post
                end
            end
        end

        local cam = workspace.CurrentCamera
        local h = f.head
        if cam and now - f.eyeAt >= 0.1 then
            f.eyeAt = now
            local close = false
            if h and h.Parent then
                close = (cam.CFrame.Position - h.Position).Magnitude < 2
            end
            local realHead = f.char and f.char:FindFirstChild("Head")
            if not close and realHead and realHead:IsA("BasePart") then
                close = (cam.CFrame.Position - realHead.Position).Magnitude < 2
            end
            if close ~= f.firstPersonHidden then
                f.firstPersonHidden = close
                for p, t in pairs(f.visibleParts) do
                    if p.Parent then
                        pcall(function()
                            p.Transparency = close and 1 or t
                            p.LocalTransparencyModifier = close and 1 or 0
                        end)
                    end
                end
                for d, t in pairs(f.visibleDecals) do
                    if d.Parent then
                        pcall(function() d.Transparency = close and 1 or t end)
                    end
                end
                CupStore.applyHitboxGhost()
            end
        end
    end

    local signal = RunService.PreRender or RunService.RenderStepped or RunService.Heartbeat
    state.conn = signal:Connect(step)
    task.spawn(function()
        while follower == state do
            task.wait(0.5)
            if follower ~= state then break end
            if myRunId ~= _G.CupcakeRunId
                or player.Character ~= state.char
                or not state.char.Parent
                or not state.model
                or not state.model.Parent
                or not state.model:IsDescendantOf(workspace)
                or not state.root
                or not state.root.Parent then
                if follower == state then clearFollower() end
                break
            end
        end
    end)
    r15UsingFollower = true
    applyingFollower = false

    return true
end

local ORIG_ANIM_ATTR = "CupcakeOrigAnimationId"

local function restartAnimate(char, animate)
    local wasDisabled = false
    pcall(function() wasDisabled = animate.Disabled end)
    if wasDisabled then return false end
    pcall(function() animate.Disabled = true end)
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
    if animator then
        for _, track in ipairs(animator:GetPlayingAnimationTracks()) do
            local anim = track.Animation
            if anim and anim:IsDescendantOf(animate) then
                pcall(function() track:Stop(0) end)
            end
        end
    end
    task.wait()
    pcall(function() animate.Disabled = false end)
    return true
end

local function restoreOriginalAnimations(char)
    if not char then return end
    local animate = char:FindFirstChild("Animate")
    if not animate then return end
    local restored = 0
    for _, obj in pairs(animate:GetDescendants()) do
        if obj:IsA("Animation") then
            local orig = obj:GetAttribute(ORIG_ANIM_ATTR)
            if orig ~= nil then
                if obj.AnimationId ~= orig then
                    pcall(function() obj.AnimationId = orig end)
                end
                pcall(function() obj:SetAttribute(ORIG_ANIM_ATTR, nil) end)
                restored = restored + 1
            end
        end
    end
    if restored > 0 then
        restartAnimate(char, animate)
    end
end

local function cupAccessoryHasWeld(accessory)
    local handle = accessory and accessory:FindFirstChild("Handle")
    if not handle then return false end
    for _, child in pairs(handle:GetChildren()) do
        if (child:IsA("Weld") or child:IsA("WeldConstraint") or child:IsA("Motor6D"))
            and child.Part0 and child.Part1 then
            return true
        end
    end
    return false
end

local function LoadAvatarFromData(data, targetChar, remote)
    if not data then return end
    if not remote then
        stopR6FaceGuard()
        cupBumpSizeEpoch()
    end

    local sourceIsR6 = cupFitRigIsR6(data)
    if sourceIsR6 and data.description then
        data.description.accessories = {}
    elseif data.description and data.description.accessories then
        local seenAssetIds = {}
        local deduped = {}
        for _, accInfo in ipairs(data.description.accessories) do
            if not (accInfo.AssetId and accInfo.AssetId ~= 0 and seenAssetIds[accInfo.AssetId]) then
                if accInfo.AssetId and accInfo.AssetId ~= 0 then seenAssetIds[accInfo.AssetId] = true end
                table.insert(deduped, accInfo)
            end
        end
        data.description.accessories = deduped
    end
    if data.accessoriesManual then
        local seenNames = {}
        local deduped = {}
        for _, adata in pairs(data.accessoriesManual) do
            if not seenNames[adata.Name] then
                seenNames[adata.Name] = true
                table.insert(deduped, adata)
            end
        end
        data.accessoriesManual = deduped
    end

    local char = targetChar or player.Character
    if not char then return end
    local humanoid = char:FindFirstChildOfClass("Humanoid")
    if not humanoid then return end

    local isR6 = (humanoid.RigType == Enum.HumanoidRigType.R6)
    local sameRig = sourceIsR6 == isR6

    if not remote then
        if follower then clearFollower() end
        recoverHiddenAvatar(char)
    end

    if not isR6 and not remote then
        local called, result = pcall(applyFollower, char, humanoid, data)
        if called and result then
            return
        end

        if called and result == false and applyingFollower then return end

        if follower then pcall(clearFollower) end
        applyingFollower = false
        r15UsingFollower = false
        notify("Cupcake", "Could not build the R15 decoy - fit was not applied.", 5, true)
        return
    end

    if data.bodyColors then
        local bc = char:FindFirstChild("Body Colors") or Instance.new("BodyColors")
        bc.Name = "Body Colors"
        for prop, colorName in pairs(data.bodyColors) do
            if colorName then
                pcall(function() bc[prop] = BrickColor.new(colorName) end)
            end
        end
        bc.Parent = char
    end

    if data.scales then
        for scaleName, value in pairs(data.scales) do
            local scaleObj = humanoid:FindFirstChild(scaleName)
            if scaleObj and scaleObj:IsA("NumberValue") then
                scaleObj.Value = value
            end
        end
    end

    local layeredNames = {
        Shirt = true, Pants = true, Jacket = true, Sweater = true,
        Shorts = true, LeftShoe = true, RightShoe = true, DressSkirt = true
    }
    local descAppliedAssets = {}
    local descLayeredAccs = {}

    if not isR6 and data.description then
        pcall(function()
            local desc = humanoid:FindFirstChildOfClass("HumanoidDescription")
            if not desc then
                desc = Instance.new("HumanoidDescription")
                desc.Parent = humanoid
            end
            for _, prop in ipairs({"BodyTypeScale","BodyDepthScale","BodyHeightScale","BodyProportionScale","BodyWidthScale","HeadScale"}) do
                if data.description[prop] ~= nil then
                    pcall(function() desc[prop] = data.description[prop] end)
                end
            end
            if remote then
                for _, prop in ipairs({"Head","Torso","LeftArm","LeftLeg","RightArm","RightLeg","Face","Shirt","Pants","GraphicTShirt"}) do
                    local value = data.description[prop]
                    if type(value) == "number" then
                        pcall(function() desc[prop] = value end)
                    end
                end
                pcall(function()
                    local currentDesc = humanoid:GetAppliedDescription()
                    if currentDesc then
                        for _, prop in ipairs({"IdleAnimation","WalkAnimation","RunAnimation","JumpAnimation","FallAnimation","ClimbAnimation","SwimAnimation"}) do
                            local value = currentDesc[prop]
                            if value ~= nil then desc[prop] = value end
                        end
                    end
                end)
            end
            if data.bodyColors then
                pcall(function()
                    if data.bodyColors.HeadColor then desc.HeadColor = BrickColor.new(data.bodyColors.HeadColor).Number end
                    if data.bodyColors.TorsoColor then desc.TorsoColor = BrickColor.new(data.bodyColors.TorsoColor).Number end
                    if data.bodyColors.LeftArmColor then desc.LeftArmColor = BrickColor.new(data.bodyColors.LeftArmColor).Number end
                    if data.bodyColors.LeftLegColor then desc.LeftLegColor = BrickColor.new(data.bodyColors.LeftLegColor).Number end
                    if data.bodyColors.RightArmColor then desc.RightArmColor = BrickColor.new(data.bodyColors.RightArmColor).Number end
                    if data.bodyColors.RightLegColor then desc.RightLegColor = BrickColor.new(data.bodyColors.RightLegColor).Number end
                end)
            end

            local root = char:FindFirstChild("HumanoidRootPart")
            local oldHipHeight = humanoid.HipHeight
            local oldCFrame = root and root.CFrame
            local beforeAppliedAccs = {}

            local ok = pcall(function() humanoid:ApplyDescriptionSync(desc) end)
            if not ok then
                pcall(function() humanoid:ApplyDescription(desc) end)
            end

            task.wait()

            if not remote and root and oldCFrame then
                local heightDiff = humanoid.HipHeight - oldHipHeight
                if math.abs(heightDiff) > 0.01 then
                    root.CFrame = oldCFrame + Vector3.new(0, heightDiff, 0)
                end
            end
            if not remote then
                pcall(function()
                    if humanoid:GetState() == Enum.HumanoidStateType.Freefall then
                        humanoid:ChangeState(Enum.HumanoidStateType.Landed)
                    end
                end)
            end
        end)
    end

    local convertedR6Accessories = nil
    local convertedR6Slots = {}
    if isR6 and data.description then
        pcall(function()
            local _, accs = cupR6ApplyBodyFromDescription(char, humanoid, data)
            if not sourceIsR6 and accs then
                convertedR6Accessories = accs
            end
        end)
    end

    if isR6 then
        applyBodyColors(char, data)
    end

    if data.parts and sameRig then
        for partName, pdata in pairs(data.parts) do
            local existing = char:FindFirstChild(partName)
            if existing and existing:IsA("BasePart") then
                if pdata.Size and partName ~= "HumanoidRootPart" then
                    if remote then
                        pcall(function() existing.Size = vec3(pdata.Size) end)
                    else
                        cupHoldSize(existing, vec3(pdata.Size), 1)
                    end
                end
                if existing:IsA("MeshPart") then
                    if pdata._class == "Part" then
                        pcall(function() existing.MeshId = "" end)
                        pcall(function() existing.TextureID = "" end)
                    else
                        if pdata.MeshId and pdata.MeshId ~= "" then pcall(function() existing.MeshId = pdata.MeshId end) end
                        if pdata.TextureID and pdata.TextureID ~= "" then pcall(function() existing.TextureID = pdata.TextureID end) end
                    end
                end
                if pdata.Color then pcall(function() existing.Color = deserializeColor(pdata.Color) end) end
                if pdata.Material then pcall(function() local m = cupEnum(Enum.Material, pdata.Material); if m then existing.Material = m end end) end
                if pdata.Transparency ~= nil then existing.Transparency = pdata.Transparency end
                if pdata.Reflectance ~= nil then existing.Reflectance = pdata.Reflectance end
                if pdata.CastShadow ~= nil then existing.CastShadow = pdata.CastShadow end

                if pdata.children then
                    if partName == "Head" then
                        for _, child in pairs(existing:GetChildren()) do
                            if child:IsA("Decal") or child:IsA("Texture") then
                                if not cupIsFaceObject(child) then child:Destroy() end
                            elseif child:IsA("DataModelMesh") then child:Destroy()
                            elseif child:IsA("SurfaceAppearance") then child:Destroy() end
                        end
                    else
                        for _, child in pairs(existing:GetChildren()) do
                            if child:IsA("Decal") or child:IsA("Texture") or child:IsA("DataModelMesh") or child:IsA("SurfaceAppearance") then
                                child:Destroy()
                            end
                        end
                    end
                    for _, cdata in pairs(pdata.children) do
                        if cdata._class == "SpecialMesh" or cdata._class == "BlockMesh" or cdata._class == "CylinderMesh" then buildMesh(existing, cdata)
                        elseif cdata._class == "Decal" or cdata._class == "Texture" then
                            if not (partName == "Head" and cupFaceLikeName(cdata.Name)) then buildDecal(existing, cdata) end
                        elseif cdata._class == "Attachment" then
                            local att = existing:FindFirstChild(cdata.Name)
                            if att and att:IsA("Attachment") then
                                if cdata.Position then att.Position = vec3(cdata.Position) end
                                if cdata.Orientation then att.Orientation = vec3(cdata.Orientation) end
                            else buildAttachment(existing, cdata) end
                        elseif (cdata._class == "Motor6D" or cdata._class == "Weld") and cdata.C0 and cdata.C1 then
                            local joint = existing:FindFirstChild(cdata.Name)
                            if joint and (joint:IsA("Motor6D") or joint:IsA("Weld")) then
                                pcall(function()
                                    joint.C0 = CFrame.new(unpack(cdata.C0))
                                    joint.C1 = CFrame.new(unpack(cdata.C1))
                                end)
                            end
                        elseif cdata._class == "SurfaceAppearance" then buildSurfaceAppearance(existing, cdata)
                        elseif cdata._class == "WrapTarget" then buildWrapTarget(existing, cdata) end
                    end
                end
            end
        end
    end

    if isR6 and sameRig then
        cupR6ApplyCharacterMeshes(char, data.characterMeshes)
    end

    local appliedHead = char:FindFirstChild("Head")
    if appliedHead then
        cupApplyFace(appliedHead, data, true)
    end
    if isR6 then
        R6Face.applyOverlays(char, data)
    end

    for _, obj in pairs(char:GetDescendants()) do
        if obj:IsA("Accessory") then
            local preserve = false and descLayeredAccs[obj]
            if not preserve then obj:Destroy() end
        end
    end
    task.wait(0.1)

    local loadedCount = 0
    local failedCount = 0
    local blockedCount = 0
    local loadedMeshes = {}
    local loadedNames = {}

    if isR6 and convertedR6Accessories and #convertedR6Accessories > 0 then
        for _, info in ipairs(convertedR6Accessories) do
            local acc = info.accessory
            if acc and not acc.Parent and not isLayeredClothing(acc) then
                local slotKey = tostring(acc.AccessoryType)
                convertedR6Slots[slotKey] = (convertedR6Slots[slotKey] or 0) + 1
                local handle = acc:FindFirstChild("Handle")
                if handle then
                    if handle:IsA("MeshPart") and handle.MeshId ~= "" then
                        loadedMeshes[handle.MeshId] = true
                    end
                    for _, child in pairs(handle:GetChildren()) do
                        if child:IsA("SpecialMesh") and child.MeshId ~= "" then
                            loadedMeshes[child.MeshId] = true
                        end
                    end
                end
                loadedNames[acc.Name] = true
                local welded = false
                local target = info.partName and char:FindFirstChild(info.partName)
                if handle and target and target:IsA("BasePart") and info.c0 and info.c1 then
                    acc.Parent = char
                    handle.Anchored = false
                    handle.CanCollide = false
                    handle.CanTouch = false
                    handle.CanQuery = false
                    handle.Massless = true
                    cupR6RemoveWelds(handle)
                    local weld = Instance.new("Weld")
                    weld.Name = "AccessoryWeld"
                    if info.reversed then
                        weld.Part0 = handle
                        weld.Part1 = target
                    else
                        weld.Part0 = target
                        weld.Part1 = handle
                    end
                    weld.C0 = info.c0
                    weld.C1 = info.c1
                    weld.Parent = handle
                    welded = true
                end
                if not welded and cupR6WeldAccessory(char, acc) then welded = true end
                if not welded then
                    acc.Parent = char
                    weldAccessory(char, acc)
                end
                loadedCount = loadedCount + 1
                if loadedCount % 4 == 0 then task.wait() end
            end
        end
    end

    if not isR6 and data.description and data.description.accessories then
        local pending = {}
        for _, accInfo in ipairs(data.description.accessories) do
            local assetId = accInfo.AssetId
            if assetId and assetId ~= 0
                and not (descAppliedAssets and descAppliedAssets[assetId])
                and not (accInfo.IsLayered or (accInfo.AccessoryType and layeredNames[accInfo.AccessoryType])) then
                table.insert(pending, accInfo)
            end
        end
        local prefetched = {}
        if #pending > 0 then
            local remaining = #pending
            for idx, accInfo in ipairs(pending) do
                task.spawn(function()
                    prefetched[idx] = loadAccessoryById(accInfo.AssetId) or false
                    remaining = remaining - 1
                end)
            end
            local waitStart = os.clock()
            while remaining > 0 and (os.clock() - waitStart) < 12 do
                task.wait()
            end
        end
        for idx, accInfo in ipairs(pending) do
            local accessory = prefetched[idx]
            if accessory == nil then
                accessory = loadAccessoryById(accInfo.AssetId)
            elseif accessory == false then
                accessory = nil
            end
            if accessory then
                if accInfo.AccessoryType then
                    pcall(function() local t = cupEnum(Enum.AccessoryType, accInfo.AccessoryType); if t then accessory.AccessoryType = t end end)
                end
                local h = accessory:FindFirstChild("Handle")
                if h and h:IsA("MeshPart") then loadedMeshes[h.MeshId] = true end
                loadedNames[accessory.Name] = true
                if not (not isR6 and pcall(function() humanoid:AddAccessory(accessory) end)) then
                    accessory.Parent = char
                end
                local isAccLayered = isLayeredClothing(accessory)
                if not isAccLayered then
                    if isR6 then
                        if not cupR6WeldAccessory(char, accessory) then
                            weldAccessory(char, accessory)
                        end
                    else
                        weldAccessory(char, accessory)
                    end
                end
                loadedCount = loadedCount + 1
            else
                failedCount = failedCount + 1
            end
            if idx % 4 == 0 then task.wait() end
        end
    end

    if data.accessoriesManual and (remote or isR6 or loadedCount == 0 or failedCount > 0) then
        for _, adata in pairs(data.accessoriesManual) do
            local isLayered = false
            for _, cdata in pairs(adata.children or {}) do
                if cdata._class == "WrapLayer" then
                    isLayered = true
                    break
                end
            end
            if isLayered then
                continue
            end

            local slotKey = adata.accessoryType or "Enum.AccessoryType.Unknown"
            if convertedR6Slots[slotKey] and convertedR6Slots[slotKey] > 0 then
                convertedR6Slots[slotKey] = convertedR6Slots[slotKey] - 1
                continue
            end
            if loadedNames[adata.Name] then
                continue
            end
            if adata.handle and adata.handle.MeshId and adata.handle.MeshId ~= "" and loadedMeshes[adata.handle.MeshId] then
                continue
            end

            local acc = Instance.new("Accessory")
            acc.Name = adata.Name or "Accessory"
            if adata.accessoryType then pcall(function() local t = cupEnum(Enum.AccessoryType, adata.accessoryType); if t then acc.AccessoryType = t end end) end
            local engineScale = isR6 and not sourceIsR6
            if adata.handle then
                local handle
                if adata.handle.MeshId and adata.handle.MeshId ~= "" then
                    handle = Instance.new("MeshPart")
                    pcall(function() handle.MeshId = adata.handle.MeshId end)
                    if adata.handle.TextureID then pcall(function() handle.TextureID = adata.handle.TextureID end) end
                else
                    handle = Instance.new("Part")
                    if adata.handle.Shape then pcall(function() local s = cupEnum(Enum.PartType, adata.handle.Shape); if s then handle.Shape = s end end) end
                end
                handle.Name = "Handle"
                local savedHandleSize = adata.handle.Size and vec3(adata.handle.Size) or Vector3.new(1,1,1)
                if engineScale or remote then
                    pcall(function() handle.Size = savedHandleSize end)
                else
                    cupHoldSize(handle, savedHandleSize, 1)
                end
                handle.CanCollide = false
                handle.CanTouch = false
                handle.Massless = true
                handle.Parent = acc
                if adata.handle.Color then pcall(function() handle.Color = deserializeColor(adata.handle.Color) end) end
                if adata.handle.Transparency ~= nil then handle.Transparency = adata.handle.Transparency end
                for _, cdata in pairs(adata.children or {}) do
                    if cdata._class == "SpecialMesh" or cdata._class == "BlockMesh" or cdata._class == "CylinderMesh" then buildMesh(handle, cdata)
                    elseif cdata._class == "Decal" or cdata._class == "Texture" then buildDecal(handle, cdata)
                    elseif cdata._class == "Attachment" then buildAttachment(handle, cdata)
                    elseif cdata._class == "WrapLayer" then buildWrapLayer(handle, cdata)
                    elseif cdata._class == "Weld" or cdata._class == "Motor6D" then buildWeld(handle, cdata)
                    elseif cdata._class == "SurfaceAppearance" then buildSurfaceAppearance(handle, cdata) end
                end
            end
            local engineAdded = false
            if engineScale then
                local ok = pcall(function() humanoid:AddAccessory(acc) end)
                engineAdded = ok and acc.Parent == char and cupAccessoryHasWeld(acc)
            end
            if not engineAdded then
                if not (not isR6 and pcall(function() humanoid:AddAccessory(acc) end)) then
                    acc.Parent = char
                end
                if not isLayered then
                    if isR6 then
                        if not cupR6WeldAccessory(char, acc) then
                            weldAccessory(char, acc)
                        end
                    else
                        weldAccessory(char, acc)
                    end
                end
            end
            loadedCount = loadedCount + 1
            if loadedCount % 4 == 0 then task.wait() end
        end
    end

    for _, obj in pairs(char:GetChildren()) do
        if obj:IsA("Shirt") or obj:IsA("Pants") or obj:IsA("ShirtGraphic") then obj:Destroy() end
    end
    if data.clothing then
        if data.clothing.shirt then
            local s = Instance.new("Shirt")
            s.ShirtTemplate = data.clothing.shirt
            s.Parent = char
        end
        if data.clothing.pants then
            local p = Instance.new("Pants")
            p.PantsTemplate = data.clothing.pants
            p.Parent = char
        end
        if data.clothing.tshirt then
            local t = Instance.new("ShirtGraphic")
            t.Graphic = data.clothing.tshirt
            t.Parent = char
        end
    end

    local function startRemoteFaceGuard(char, data)
        if not char then return end
        local token = (char:GetAttribute("CupcakeRemoteFaceToken") or 0) + 1
        char:SetAttribute("CupcakeRemoteFaceToken", token)
        local texture = cupSavedFaceTexture(data)
        task.spawn(function()
            local deadline = os.clock() + 20
            while token == char:GetAttribute("CupcakeRemoteFaceToken") and char.Parent and os.clock() < deadline do
                local head = char:FindFirstChild("Head")
                if head then
                    if texture then
                        local faces = cupCollectFaces(head)
                        local primary = faces[1]
                        if primary then
                            if primary.Texture ~= texture or primary.Transparency > 0 then
                                pcall(function()
                                    primary.Name = "face"
                                    primary.Texture = texture
                                    primary.Face = Enum.NormalId.Front
                                    primary.Transparency = 0
                                end)
                            end
                        else
                            primary = Instance.new("Decal")
                            primary.Name = "face"
                            primary.Texture = texture
                            primary.Face = Enum.NormalId.Front
                            primary.Parent = head
                        end
                        for index = 2, #faces do
                            pcall(function() faces[index]:Destroy() end)
                        end
                    else
                        for _, face in ipairs(cupCollectFaces(head)) do
                            if face.Transparency < 1 then
                                pcall(function() face.Transparency = 1 end)
                            end
                        end
                    end
                end
                task.wait(0.2)
            end
            if token == char:GetAttribute("CupcakeRemoteFaceToken") then
                char:SetAttribute("CupcakeRemoteFaceToken", nil)
            end
        end)
    end

    if not remote then
        if data.walkSpeed then humanoid.WalkSpeed = data.walkSpeed end
        if data.jumpPower then humanoid.JumpPower = data.jumpPower end
        if isR6 then
            local allowedFaces = R6Face.allowedAccessories(data)
            for _, info in ipairs(convertedR6Accessories or {}) do
                local acc = info.accessory
                if acc and R6Face.isAccessory(acc) then allowedFaces[acc.Name] = true end
            end
            R6Face.enforceAccessories(char, allowedFaces)
            R6Face.applyOverlays(char, data)
            startR6FaceGuard(char, data, allowedFaces)
        end
    else
        startRemoteFaceGuard(char, data)
    end
end

local function makeRemoteCloneManager()
    local clones = {}

    local function destroyEntry(uid, state)
        if state.conn then
            pcall(function() state.conn:Disconnect() end)
            state.conn = nil
        end
        if state.descConn then
            pcall(function() state.descConn:Disconnect() end)
            state.descConn = nil
        end
        for part, transparency in pairs(state.hiddenParts) do
            if part.Parent then
                pcall(function()
                    part.Transparency = transparency
                    part.LocalTransparencyModifier = 0
                end)
            end
        end
        for decal, transparency in pairs(state.hiddenDecals) do
            if decal.Parent then
                pcall(function() decal.Transparency = transparency end)
            end
        end
        if state.realHumanoid and state.realHumanoid.Parent and state.realDisplay then
            pcall(function()
                state.realHumanoid.DisplayDistanceType = state.realDisplay.displayDistanceType
                state.realHumanoid.NameDisplayDistance = state.realDisplay.nameDisplayDistance
            end)
        end
        if state.model and state.model.Parent then
            pcall(function() state.model:Destroy() end)
        end
        if clones[uid] == state then clones[uid] = nil end
    end

    local function restore(uid)
        local state = clones[uid]
        if state then destroyEntry(uid, state) end
    end

    local function restoreAll()
        for uid in pairs(clones) do
            restore(uid)
        end
    end

    local function apply(plr, char, data)
        if not plr or not char or type(data) ~= "table" then return false end
        local uid = plr.UserId
        local humanoid = char:FindFirstChildOfClass("Humanoid")
        local realRoot = char:FindFirstChild("HumanoidRootPart")
        if not humanoid or not realRoot then return false end
        if humanoid.RigType ~= Enum.HumanoidRigType.R15 then return false end
        local previousState = clones[uid]
        local realDisplay
        if previousState and previousState.realDisplay then
            realDisplay = previousState.realDisplay
        else
            realDisplay = {
                displayDistanceType = humanoid.DisplayDistanceType,
                nameDisplayDistance = humanoid.NameDisplayDistance,
            }
        end

        cupMergeDescriptionAnimations(data)
        local savedAnims = nil
        if not cupFitRigIsR6(data)
            and type(data.animations) == "table" and next(data.animations) ~= nil then
            savedAnims = data.animations
        end
        local animMap = type(data.animationMap) == "table" and data.animationMap or nil
        local sourceAnimate = char:FindFirstChild("Animate")
        local animPathById = {}
        if sourceAnimate then
            for _, d in ipairs(sourceAnimate:GetDescendants()) do
                if d:IsA("Animation") and d.AnimationId ~= "" then
                    local path = animationPath(sourceAnimate, d)
                    if path and not animPathById[d.AnimationId] then
                        animPathById[d.AnimationId] = path
                    end
                end
            end
        end
        local cloneData = data
        if cupFitRigIsR6(data) then
            local meshColors = cupR6MeshBodyColors(data)
            if meshColors then
                cloneData = {}
                for key, value in pairs(data) do cloneData[key] = value end
                cloneData.meshColors = meshColors
            end
        end
        local built, model = pcall(buildPreviewRig, cloneData, true)
        if not built or not model then return false end
        local cloneHum = model:FindFirstChildOfClass("Humanoid")
        local cloneRoot = model:FindFirstChild("HumanoidRootPart")
        if not cloneHum or not cloneRoot then
            pcall(function() model:Destroy() end)
            return false
        end

        model.Name = "CupcakeRemote_" .. tostring(uid)
        model:SetAttribute("CupcakeRemoteOwner", uid)
        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("Accessory") then
                pcall(function() weldAccessory(model, d) end)
            elseif d:IsA("WrapLayer") then
                pcall(function() d.Enabled = true end)
            end
        end

        local displayName = plr.DisplayName
        if type(displayName) ~= "string" or displayName == "" then displayName = plr.Name end
        pcall(function()
            cloneHum.DisplayName = displayName
            cloneHum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
            cloneHum.NameDisplayDistance = 0
            cloneHum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
            cloneHum.HealthDisplayDistance = 0
        end)
        pcall(function() cloneHum.EvaluateStateMachine = false end)
        pcall(function() cloneHum.AutoRotate = false end)
        pcall(function() cloneHum.BreakJointsOnDeath = false end)
        pcall(function() cloneHum.RequiresNeck = false end)
        pcall(function() cloneHum.MaxHealth = 1e9 end)
        pcall(function() cloneHum.Health = 1e9 end)
        local decoyAnimate = model:FindFirstChild("Animate")
        if decoyAnimate then pcall(function() decoyAnimate:Destroy() end) end
        local decoyAnimator = cloneHum:FindFirstChildOfClass("Animator")
        if not decoyAnimator and savedAnims then
            decoyAnimator = Instance.new("Animator")
            decoyAnimator.Parent = cloneHum
        end
        if decoyAnimator then
            for _, track in ipairs(decoyAnimator:GetPlayingAnimationTracks()) do
                pcall(function() track:Stop(0) end)
            end
        end

        local visibleCore = 0
        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("BasePart") and R15_BODY_PARTS[d.Name] and d.Transparency < 1 then
                visibleCore = visibleCore + 1
            end
        end
        if visibleCore == 0 then
            for _, d in ipairs(model:GetDescendants()) do
                if d:IsA("BasePart") and R15_BODY_PARTS[d.Name] then
                    d.Transparency = 0
                end
            end
        end

        model.PrimaryPart = cloneRoot
        local pivotDelta = realRoot.CFrame * cloneRoot.CFrame:Inverse()
        local parts = {}
        for _, d in ipairs(model:GetDescendants()) do
            if d:IsA("BasePart") then
                d.Anchored = true
                pcall(function() d.CFrame = pivotDelta * d.CFrame end)
                table.insert(parts, d)
            end
        end
        for _, d in ipairs(parts) do
            d.Anchored = not d:FindFirstAncestorOfClass("Accessory")
            d.CanCollide = false
            d.CanTouch = false
            d.CanQuery = false
            d.Massless = true
            pcall(function() d.LocalTransparencyModifier = 0 end)
        end

        local realJoints = {}
        for _, d in ipairs(char:GetDescendants()) do
            if isAnimatedJoint(d) and d.Part1 and not d:FindFirstAncestorOfClass("Accessory") then
                local existing = realJoints[d.Part1.Name]
                if not existing or d:IsA("AnimationConstraint") then
                    realJoints[d.Part1.Name] = d
                end
            end
        end

        local decoyJoints = {}
        for _, d in ipairs(model:GetDescendants()) do
            if isAnimatedJoint(d) and d.Part0 and d.Part1
                and d.Part0:IsDescendantOf(model) and d.Part1:IsDescendantOf(model)
                and not d:FindFirstAncestorOfClass("Accessory") then
                table.insert(decoyJoints, d)
            end
        end

        local byPart0, byPart1 = {}, {}
        for _, j in ipairs(decoyJoints) do
            byPart0[j.Part0] = byPart0[j.Part0] or {}
            table.insert(byPart0[j.Part0], j)
            byPart1[j.Part1] = byPart1[j.Part1] or {}
            table.insert(byPart1[j.Part1], j)
        end
        local links = {}
        local placed = {[cloneRoot] = true}
        local queue = {cloneRoot}
        local qi = 1
        while qi <= #queue do
            local parent = queue[qi]
            qi = qi + 1
            local candidates = {}
            for _, j in ipairs(byPart0[parent] or {}) do
                table.insert(candidates, {joint = j, child = j.Part1, reversed = false})
            end
            for _, j in ipairs(byPart1[parent] or {}) do
                table.insert(candidates, {joint = j, child = j.Part0, reversed = true})
            end
            for _, c in ipairs(candidates) do
                local child = c.child
                if child and not placed[child] then
                    placed[child] = true
                    table.insert(queue, child)
                    local real = realJoints[child.Name]
                    if real then
                        local pre, post
                        if c.reversed then
                            pre = c.joint.C1
                            post = c.joint.C0:Inverse()
                        else
                            pre = c.joint.C0
                            post = c.joint.C1:Inverse()
                        end
                        table.insert(links, {
                            parent = parent,
                            child = child,
                            pre = pre,
                            post = post,
                            real = real,
                            reversed = c.reversed,
                        })
                    end
                end
            end
        end
        if #links == 0 then
            pcall(function() model:Destroy() end)
            return false
        end

        local decoyFeet = collectFeet(model)
        local realFeet = collectFeet(char)
        local decoyFootBottom = footBottomYFromParts(decoyFeet)
        local cloneDrop
        if decoyFootBottom < math.huge then
            cloneDrop = cloneRoot.Position.Y - decoyFootBottom
        else
            cloneDrop = cloneHum.HipHeight + cloneRoot.Size.Y / 2
        end
        local realFootBottom = footBottomYFromParts(realFeet)
        local realDrop
        if realFootBottom < math.huge then
            realDrop = realRoot.Position.Y - realFootBottom
        else
            realDrop = humanoid.HipHeight + realRoot.Size.Y / 2
        end
        local dropOffset = cloneDrop - realDrop

        cloneRoot.CFrame = realRoot.CFrame + Vector3.new(0, dropOffset, 0)
        for _, l in ipairs(links) do
            local real = l.real
            if real and real.Parent then
                local t = real.Transform
                if l.reversed then t = t:Inverse() end
                l.child.CFrame = l.parent.CFrame * l.pre * t * l.post
            else
                l.child.CFrame = l.parent.CFrame * l.pre * l.post
            end
        end
        model.Parent = CupStore.runtime()
        local cloneHead = model:FindFirstChild("Head")
        if cloneHead then
            local tagOffset = cloneHead.Size.Y * 0.5 + 0.6
            for _, d in ipairs(model:GetDescendants()) do
                if d:IsA("BasePart") and d.Transparency < 1 then
                    local top = d.Position.Y + d.Size.Y * 0.5 - cloneHead.Position.Y + 0.6
                    if top > tagOffset then tagOffset = top end
                end
            end
            local nameTag = Instance.new("BillboardGui")
            nameTag.Name = "CupcakeNameTag"
            nameTag.Adornee = cloneHead
            nameTag.Size = UDim2.fromOffset(220, 48)
            nameTag.StudsOffsetWorldSpace = Vector3.new(0, tagOffset, 0)
            nameTag.AlwaysOnTop = true
            nameTag.LightInfluence = 0
            nameTag.MaxDistance = 100
            local nameLabel = Instance.new("TextLabel")
            nameLabel.BackgroundTransparency = 1
            nameLabel.Size = UDim2.fromScale(1, 1)
            nameLabel.Font = Enum.Font.GothamBold
            nameLabel.Text = displayName
            nameLabel.TextColor3 = Color3.new(1, 1, 1)
            nameLabel.TextStrokeColor3 = Color3.new(0, 0, 0)
            nameLabel.TextStrokeTransparency = 0.35
            nameLabel.TextSize = 18
            nameLabel.TextWrapped = false
            nameLabel.Parent = nameTag
            nameTag.Parent = cloneHead
        end

        pcall(function() cloneHum:SetStateEnabled(Enum.HumanoidStateType.Physics, true) end)
        pcall(function() cloneHum:ChangeState(Enum.HumanoidStateType.Physics) end)

        if savedAnims and decoyAnimator then
            for _, d in ipairs(parts) do
                if d ~= cloneRoot and not d:FindFirstAncestorOfClass("Accessory") then
                    pcall(function() d.Anchored = false end)
                end
            end
        end

        restore(uid)

        pcall(function()
            humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
            humanoid.NameDisplayDistance = 0
        end)

        local hiddenParts = {}
        local hiddenDecals = {}
        local function hide(d)
            if d:IsA("BasePart") then
                if hiddenParts[d] == nil then hiddenParts[d] = d.Transparency end
                pcall(function()
                    d.Transparency = 1
                    d.LocalTransparencyModifier = 1
                end)
            elseif d:IsA("Decal") or d:IsA("Texture") then
                if hiddenDecals[d] == nil then hiddenDecals[d] = d.Transparency end
                pcall(function() d.Transparency = 1 end)
            end
        end
        for _, d in ipairs(char:GetDescendants()) do hide(d) end

        local groundParams = RaycastParams.new()
        groundParams.FilterDescendantsInstances = {char, model}
        groundParams.RespectCanCollide = true
        local filterOk = pcall(function() groundParams.FilterType = Enum.RaycastFilterType.Exclude end)
        if not filterOk then
            pcall(function() groundParams.FilterType = Enum.RaycastFilterType.Blacklist end)
        end

        local state = {
            char = char,
            model = model,
            root = cloneRoot,
            realRoot = realRoot,
            links = links,
            parts = parts,
            decoyFeet = decoyFeet,
            realFeet = realFeet,
            dropOffset = dropOffset,
            humanoid = cloneHum,
            realHumanoid = humanoid,
            realDisplay = realDisplay,
            sourceAnimate = sourceAnimate,
            savedAnims = savedAnims,
            animMap = animMap,
            animPathById = animPathById,
            decoyAnimator = decoyAnimator,
            animTracks = {},
            animActive = false,
            animPaths = setmetatable({}, {__mode = "k"}),
            animPlaying = {},
            animSyncAt = 0,
            groundParams = groundParams,
            dropReady = false,
            spawnedAt = os.clock(),
            settleAt = nil,
            settleDone = false,
            stillSince = nil,
            maintAt = 0,
            hiddenParts = hiddenParts,
            hiddenDecals = hiddenDecals,
            conn = nil,
            descConn = nil,
            hideAt = 0,
            heightAt = 0,
        }
        clones[uid] = state
        state.descConn = char.DescendantAdded:Connect(function(d)
            if clones[uid] ~= state then return end
            hide(d)
            if d:IsA("Model") or d:IsA("Accessory") then
                for _, c in ipairs(d:GetDescendants()) do hide(c) end
            end
        end)

        local function stopAnimEntry(entry)
            if not entry then return end
            pcall(function() entry.track:Stop(0.1) end)
            local anim = entry.anim
            task.delay(0.12, function()
                if anim then pcall(function() anim:Destroy() end) end
            end)
        end

        local function syncAnimations(now)
            if not state.savedAnims or not state.decoyAnimator then return false end
            local realAnimator = state.realHumanoid and state.realHumanoid:FindFirstChildOfClass("Animator")
            if not realAnimator then return false end
            local realTracks = realAnimator:GetPlayingAnimationTracks()
            local playing = state.animPlaying
            table.clear(playing)
            local active = 0
            for _, realTrack in ipairs(realTracks) do
                local source = realTrack.Animation
                if source then
                    playing[realTrack] = true
                    local path = state.animPaths[source]
                    if path == nil then
                        path = animationPath(state.sourceAnimate, source)
                        if not path then path = state.animPathById[source.AnimationId] end
                        path = path or false
                        state.animPaths[source] = path
                    end
                    if path == false then path = nil end
                    local id = state.animMap and state.animMap[source.AnimationId] or nil
                    if type(id) ~= "string" or id == "" then
                        id = path and state.savedAnims[path] or nil
                    end
                    if type(id) ~= "string" or id == "" then id = source.AnimationId end
                    local entry = state.animTracks[realTrack]
                    if entry and entry.id ~= id then
                        stopAnimEntry(entry)
                        state.animTracks[realTrack] = nil
                        entry = nil
                    end
                    if not entry then
                        local sourceAnim = Instance.new("Animation")
                        sourceAnim.Name = "CupcakeAnim"
                        sourceAnim.AnimationId = id
                        sourceAnim.Parent = state.model
                        local decoyTrack
                        local loaded = pcall(function()
                            decoyTrack = state.decoyAnimator:LoadAnimation(sourceAnim)
                        end)
                        if loaded and decoyTrack then
                            entry = {track = decoyTrack, anim = sourceAnim, id = id, speed = realTrack.Speed, weight = realTrack.WeightCurrent, syncUntil = now + 1.5}
                            state.animTracks[realTrack] = entry
                            pcall(function() decoyTrack.Looped = true end)
                            pcall(function() decoyTrack.Priority = realTrack.Priority end)
                            pcall(function() decoyTrack:Play(0, 1, realTrack.Speed) end)
                            pcall(function() decoyTrack.TimePosition = realTrack.TimePosition end)
                            pcall(function() decoyTrack:AdjustWeight(realTrack.WeightCurrent, 0) end)
                        else
                            pcall(function() sourceAnim:Destroy() end)
                        end
                    end
                    if entry then
                        local valid = false
                        pcall(function()
                            valid = entry.track.IsPlaying
                                and entry.track.Length > 0
                                and entry.track.WeightCurrent > 0.001
                        end)
                        if valid then
                            active = active + 1
                        end
                        local weight = realTrack.WeightCurrent
                        pcall(function()
                            if not entry.track.IsPlaying then
                                entry.track:Play(0, 1, realTrack.Speed)
                                entry.weight = nil
                                entry.track.TimePosition = realTrack.TimePosition
                                entry.syncUntil = now + 0.5
                            end
                            if math.abs(entry.speed - realTrack.Speed) > 0.01 then
                                entry.speed = realTrack.Speed
                                entry.track:AdjustSpeed(realTrack.Speed)
                            end
                            if entry.syncUntil then
                                if now < entry.syncUntil then
                                    local decoyPos, decoyLen = entry.track.TimePosition, entry.track.Length
                                    if decoyLen > 0 then
                                        local delta = math.abs(decoyPos - realTrack.TimePosition)
                                        delta = math.min(delta, math.abs(decoyLen - delta))
                                        if delta > 0.05 then
                                            entry.track.TimePosition = realTrack.TimePosition
                                        else
                                            entry.syncUntil = nil
                                        end
                                    end
                                else
                                    entry.syncUntil = nil
                                end
                            end
                            if entry.weight == nil or math.abs(entry.weight - weight) > 0.01 then
                                entry.weight = weight
                                entry.track:AdjustWeight(weight, 0.06)
                            end
                        end)
                    end
                end
            end
            for realTrack, entry in pairs(state.animTracks) do
                if not playing[realTrack] then
                    stopAnimEntry(entry)
                    state.animTracks[realTrack] = nil
                end
            end
            return active > 0
        end

        local function isGrounded()
            if state.realHumanoid and state.realHumanoid.Parent then
                if state.realHumanoid.FloorMaterial ~= Enum.Material.Air then return true end
                local st = state.realHumanoid:GetState()
                if st == Enum.HumanoidStateType.Freefall or st == Enum.HumanoidStateType.Jumping then return false end
            end
            if not state.groundParams or not state.realRoot.Parent then return false end
            local hit = workspace:Raycast(state.realRoot.Position, Vector3.new(0, -8, 0), state.groundParams)
            return hit ~= nil
        end

        local signal = RunService.PreRender or RunService.RenderStepped or RunService.Heartbeat
        state.conn = signal:Connect(function()
            if clones[uid] ~= state then return end
            if myRunId ~= _G.CupcakeRunId or clones[uid] ~= state then
                restore(uid)
                return
            end
            if not state.model.Parent or not state.char.Parent or plr.Character ~= state.char or not state.realRoot.Parent then
                restore(uid)
                return
            end

            local now = os.clock()
            if now - state.hideAt > 0.25 then
                state.hideAt = now
                for part in pairs(state.hiddenParts) do
                    if part.Parent then
                        if part.Transparency ~= 1 then part.Transparency = 1 end
                        if part.LocalTransparencyModifier ~= 1 then part.LocalTransparencyModifier = 1 end
                    else
                        state.hiddenParts[part] = nil
                    end
                end
                for decal in pairs(state.hiddenDecals) do
                    if decal.Parent then
                        if decal.Transparency ~= 1 then decal.Transparency = 1 end
                    else
                        state.hiddenDecals[decal] = nil
                    end
                end
            end

            if now - state.maintAt > 0.5 then
                state.maintAt = now
                if state.realHumanoid and state.realHumanoid.Parent then
                    if state.humanoid and state.humanoid.Parent and state.humanoid:GetState() ~= Enum.HumanoidStateType.Physics then
                        pcall(function() state.humanoid:ChangeState(Enum.HumanoidStateType.Physics) end)
                    end
                end
                for _, p in ipairs(state.parts) do
                    if p.Parent then
                        if p:FindFirstAncestorOfClass("Accessory") then
                            if p.Anchored then p.Anchored = false end
                        elseif p == state.root then
                            if not p.Anchored then p.Anchored = true end
                        elseif state.animActive and state.decoyAnimator then
                            if p.Anchored then p.Anchored = false end
                        elseif not p.Anchored then
                            p.Anchored = true
                        end
                        if p.CanCollide then p.CanCollide = false end
                        if p.CanTouch then p.CanTouch = false end
                        if p.CanQuery then p.CanQuery = false end
                    end
                end
            end

            if now - state.animSyncAt >= 0.033 then
                state.animSyncAt = now
                state.animActive = syncAnimations(now)
            end
            local animDriving = state.animActive

            if state.dropReady then
                local grounded = isGrounded()
                local moving = true
                if state.realHumanoid and state.realHumanoid.Parent then
                    moving = state.realHumanoid.MoveDirection.Magnitude >= 0.05
                    if not moving and state.realRoot.AssemblyLinearVelocity.Magnitude >= 1.5 then
                        moving = true
                    end
                end
                local still = grounded and not moving
                local loadCheck = false
                if not state.settleDone and (now - state.spawnedAt) >= 1 then
                    if grounded then
                        state.settleAt = state.settleAt or now
                        if now - state.settleAt <= 1.5 then
                            loadCheck = true
                        else
                            state.settleDone = true
                        end
                    else
                        state.settleAt = nil
                    end
                end
                if still then
                    state.stillSince = state.stillSince or now
                else
                    state.stillSince = nil
                end
                if (loadCheck or (still and now - state.stillSince >= 1)) and now - state.heightAt >= 0.25 then
                    state.heightAt = now
                    local decoyFoot = footBottomYFromParts(state.decoyFeet)
                    local realFoot = footBottomYFromParts(state.realFeet)
                    if decoyFoot < math.huge and realFoot < math.huge then
                        local target = (state.root.Position.Y - decoyFoot) - (state.realRoot.Position.Y - realFoot)
                        local delta = target - state.dropOffset
                        if math.abs(delta) > 0.01 then
                            state.dropOffset = state.dropOffset + delta * 0.5
                        end
                    end
                end
            end
            state.dropReady = true

            state.root.CFrame = state.realRoot.CFrame + Vector3.new(0, state.dropOffset, 0)
            if not animDriving then
                for _, l in ipairs(state.links) do
                    local real = l.real
                    if real and real.Parent then
                        local t = real.Transform
                        if l.reversed then t = t:Inverse() end
                        l.child.CFrame = l.parent.CFrame * l.pre * t * l.post
                    else
                        l.child.CFrame = l.parent.CFrame * l.pre * l.post
                    end
                end
            end
        end)

        return true
    end

    return {
        apply = apply,
        restore = restore,
        restoreAll = restoreAll,
    }
end

local remoteClone = makeRemoteCloneManager()

local cupStore = (function()
local function SaveAvatarDataWithName(name, data)
    if not data then return false end
    data.savedName = name
    data.savedTime = formatTime()
    savedAvatars[name] = data
    saveSaves()
    return true
end

local function SaveAvatarWithName(name, targetChar, quiet)
    local data = CaptureAvatarData(targetChar)
    if not data then return false end
    return SaveAvatarDataWithName(name, data)
end

local function DeleteAvatar(name)
    savedAvatars[name] = nil
    saveSaves()
end

local function cupShowFollowerForCapture(f)
    if not f or not f.firstPersonHidden then return false end
    f.firstPersonHidden = false
    for p, t in pairs(f.visibleParts) do
        if p.Parent then
            pcall(function()
                p.Transparency = t
                p.LocalTransparencyModifier = 0
            end)
        end
    end
    for d, t in pairs(f.visibleDecals) do
        if d.Parent then
            pcall(function() d.Transparency = t end)
        end
    end
    return true
end

local function cupRestoreFollowerAfterCapture(f, hidden)
    if not hidden or not f then return end
    f.firstPersonHidden = true
    for p in pairs(f.visibleParts) do
        if p.Parent then
            pcall(function()
                p.Transparency = 1
                p.LocalTransparencyModifier = 1
            end)
        end
    end
    for d in pairs(f.visibleDecals) do
        if d.Parent then
            pcall(function() d.Transparency = 1 end)
        end
    end
end

local function CaptureLoadedAvatarData()
    local f = follower
    if r15UsingFollower and f and f.model and f.model.Parent then
        local hidden = cupShowFollowerForCapture(f)
        local data = CaptureAvatarData(f.model)
        cupRestoreFollowerAfterCapture(f, hidden)
        return data
    end
    return CaptureAvatarData(player.Character)
end

local function UpdateAvatar(name)
    local existing = savedAvatars[name]
    if not existing then return false end
    local data = CaptureLoadedAvatarData()
    if not data then return false end
    if (not data.animations or next(data.animations) == nil) and existing.animations then
        data.animations = existing.animations
    end
    if data.previewColors == nil and existing.previewColors ~= nil then
        data.previewColors = existing.previewColors
    end
    -- Updating means "replace this fit with what I am wearing now".
    data.savedName = name
    data.savedTime = formatTime()
    savedAvatars[name] = data
    if lastAppliedAvatarData == existing then
        lastAppliedAvatarData = data
    end
    saveSaves()
    return true
end

local function LoadAvatarByName(name)
    local data = savedAvatars[name]
    if not data and hasFS() then
        savedAvatars = loadFile(PATHS.saves) or {}
        data = savedAvatars[name]
    end
    if data then
        lastAppliedAvatarData = data
        LoadAvatarFromData(data)
    end
end

return {
    SaveData = SaveAvatarDataWithName,
    Save = SaveAvatarWithName,
    Delete = DeleteAvatar,
    Update = UpdateAvatar,
    Load = LoadAvatarByName,
}
end)()

local function cupSetupSync()
    local SYNC_FOLDER_NAME = "CupcakeBetaSyncV1"
    local SYNC_MAX_BYTES = 45056
    local ReplicatedStorage = game:GetService("ReplicatedStorage")

    local syncState = {
        ready = false,
        connecting = false,
        transport = nil,
        folder = nil,
        publish = nil,
        receive = nil,
        hello = nil,
        connections = {},
        persistentConnections = {},
        lastData = nil,
        publishedJson = nil,
        missingSince = nil,
        missingNotified = false,
        ntfyLastTime = nil,
        ntfySeen = {},
        ntfyBusy = false,
        ntfyBackoff = nil,
        ntfyWarned = false,
    }

    local remoteFits = {}
    local remoteVersions = {}
    local remotePlayers = {}
    local remoteOriginals = {}
    local remoteWanted = {}
    local remoteRunning = {}

    local presence = {}
    local presenceMode = nil
    local presenceRemote = nil
    local presenceConn = nil
    local presenceOn = false
    local presencePing = false
    local presenceLastPublish = 0
    local presenceNextAttempt = 0
    local presenceRespond = false

    local function cupSyncDetach()
        for _, conn in ipairs(syncState.connections) do
            pcall(function() conn:Disconnect() end)
        end
        syncState.connections = {}
        syncState.ready = false
        syncState.transport = nil
        syncState.folder = nil
        syncState.publish = nil
        syncState.receive = nil
        syncState.hello = nil
        syncState.ntfyLastTime = nil
        syncState.ntfySeen = {}
        syncState.ntfyBusy = false
        syncState.ntfyBackoff = nil
    end

    local function cupSyncPump(plr)
        if not plr then return end
        local uid = plr.UserId
        if remoteRunning[uid] then return end
        remoteRunning[uid] = true
        task.spawn(function()
            while not scriptUnloaded and myRunId == _G.CupcakeRunId do
                local wanted = remoteWanted[uid]
                if wanted == nil then break end
                if not settings.serverSync and wanted ~= false then break end
                local char = plr.Character
                if not char or not char:FindFirstChildOfClass("Humanoid") or not char:FindFirstChild("HumanoidRootPart") then
                    if not plr.Parent then break end
                    task.wait(0.1)
                    continue
                end
                remoteWanted[uid] = nil
                if wanted == false then
                    remoteClone.restore(uid)
                    local original = remoteOriginals[uid]
                    if original and original.char == char and original.data then
                        pcall(LoadAvatarFromData, original.data, char, true)
                    end
                    remoteOriginals[uid] = nil
                    remotePlayers[uid] = nil
                else
                    local original = remoteOriginals[uid]
                    if original and original.char == char and original.data then
                        remoteClone.restore(uid)
                        pcall(LoadAvatarFromData, original.data, char, true)
                        remoteOriginals[uid] = nil
                    end
                    local applyOk, cloned = pcall(remoteClone.apply, plr, char, wanted)
                    if not applyOk then
                        cloned = nil
                    end
                    if not cloned then
                        remoteClone.restore(uid)
                        local directOriginal = remoteOriginals[uid]
                        if not directOriginal or directOriginal.char ~= char then
                            local okCapture, captured = pcall(CaptureAvatarData, char)
                            remoteOriginals[uid] = {char = char, data = okCapture and captured or nil}
                        end

                        local targetHum = char:FindFirstChildOfClass("Humanoid")
                        if targetHum and targetHum.RigType == Enum.HumanoidRigType.R6
                            and type(wanted) == "table" and wanted.rigType then
                            pcall(LoadAvatarFromData, wanted, char, true)
                        end
                    end
                end
                task.wait(0.05)
            end
            remoteRunning[uid] = nil
            if remoteWanted[uid] ~= nil and not scriptUnloaded then
                cupSyncPump(plr)
            end
        end)
    end

    local function cupSyncQueue(plr, data)
        if not plr or plr == player then return end
        local uid = plr.UserId
        remotePlayers[uid] = plr
        remoteWanted[uid] = data
        cupSyncPump(plr)
    end

    local function cupSyncRestoreAll()
        remoteClone.restoreAll()
        for uid, plr in pairs(remotePlayers) do
            remoteWanted[uid] = false
            cupSyncPump(plr)
        end
    end

    local function cupSyncOnReceive(uid, json, version)
        if scriptUnloaded or myRunId ~= _G.CupcakeRunId or not settings.serverSync then return end
        uid = math.floor(tonumber(uid) or 0)
        if uid <= 0 or uid == player.UserId then return end
        version = math.floor(tonumber(version) or 0)
        local lastVersion = remoteVersions[uid]
        if lastVersion and (version < lastVersion or (version == lastVersion and remoteFits[uid] ~= nil)) then return end
        remoteVersions[uid] = version
        if type(json) ~= "string" or json == "" then
            remoteFits[uid] = nil
            local plr = remotePlayers[uid] or Players:GetPlayerByUserId(uid)
            if plr then
                cupSyncQueue(plr, false)
            end
            return
        end
        if #json > SYNC_MAX_BYTES then return end
        local ok, data = pcall(function() return HttpService:JSONDecode(json) end)
        if not ok or type(data) ~= "table" or data.rigType == nil then return end
        remoteFits[uid] = data
        local plr = Players:GetPlayerByUserId(uid)
        if plr then
            cupSyncQueue(plr, data)
        end
    end

    local NTFY_URL = "https://ntfy.sh"
    local NTFY_TAG = "cupcakebeta"
    local NTFY_POLL_SECONDS = 10
    local NTFY_FALLBACK_SECONDS = 6
    local NTFY_BACKFILL = "2h"
    local PRESENCE_TTL = 90 * 60
    local PRESENCE_FRESH = 5 * 60
    local PRESENCE_HEARTBEAT = 30 * 60
    local PRESENCE_RESPOND_GAP = 10

    local function cupSyncPick(...)
        for index = 1, select("#", ...) do
            local candidate = select(index, ...)
            if type(candidate) == "function" then return candidate end
        end
        return nil
    end

    local genv = (getgenv and getgenv()) or _G or {}
    local envHttp = rawget(genv, "http")
    local envHttpRequest = type(envHttp) == "table" and envHttp.request or nil
    if type(envHttp) == "function" then envHttpRequest = envHttp end
    local synRequest = type(syn) == "table" and syn.request or nil
    local fluxusRequest = type(fluxus) == "table" and fluxus.request or nil
    local krnlRequest = type(krnl) == "table" and krnl.request or nil
    local syncRequestFn = cupSyncPick(
        rawget(genv, "request"),
        rawget(genv, "http_request"),
        envHttpRequest,
        synRequest,
        fluxusRequest,
        krnlRequest
    )

    local function cupSyncNtfyTopic()
        local place = tostring(game.PlaceId or 0):gsub("[^%w]", "")
        local job = tostring(game.JobId or ""):gsub("[^%w_-]", "")
        if job == "" then job = "local" end
        local prefix = "cupcakebeta_"
        local room = 64 - #prefix - #place - 1
        if room < 1 then
            place = place:sub(1, 8)
            room = 64 - #prefix - #place - 1
        end
        if #job > room then job = job:sub(1, room) end
        return prefix .. place .. "_" .. job
    end

    local function cupSyncHttp(method, url, body, headers)
        if not syncRequestFn then return false, nil, 0, {} end
        local options = {Url = url, Method = method, Headers = headers or {}}
        if body ~= nil then options.Body = body end
        local ok, response = pcall(syncRequestFn, options)
        if not ok or type(response) ~= "table" then return false, nil, 0, {} end
        local status = tonumber(response.StatusCode or response.status or response.Status or response.statusCode) or 0
        local out = response.Body or response.body or response.response or ""
        if type(out) ~= "string" then out = tostring(out) end
        local hs = response.Headers or response.headers or {}
        if type(hs) ~= "table" then hs = {} end
        return status >= 200 and status < 300, out, status, hs
    end

    local ntfySeq = 0
    local function cupSyncNtfyVersion()
        ntfySeq += 1
        local ms = 0
        local ok, value = pcall(function() return DateTime.now().UnixTimestampMillis end)
        if ok and type(value) == "number" then ms = value end
        if ms == 0 then ms = os.time() * 1000 end
        return math.floor(ms) * 1000 + (ntfySeq % 1000)
    end

    local function cupSyncNtfyPublish(kind, payload)
        local presenceEvent = kind == "presence"
        if not presenceEvent and syncState.transport ~= "ntfy" then
            return false
        end
        if not settings.serverSync and not (presenceEvent and payload == "off") then
            return false
        end
        if syncState.ntfyBackoff and os.clock() < syncState.ntfyBackoff then
            return false
        end
        local version = cupSyncNtfyVersion()
        local title = tostring(player.UserId) .. ":" .. tostring(version)
        local body = "reset"
        local headers = {["Title"] = title, ["Tags"] = NTFY_TAG, ["Content-Type"] = "text/plain"}
        if presenceEvent then
            title = "p:" .. tostring(player.UserId) .. ":" .. tostring(version)
            headers["Title"] = title
            if payload == "off" then
                body = "off"
            elseif payload == "ping" then
                body = "ping"
            else
                body = "on"
            end
        elseif kind == "fit" and type(payload) == "string" and #payload > 0 then
            body = payload
            headers["Filename"] = "fit.json"
            headers["Content-Type"] = "application/json"
        end
        local ok, responseBody, status = cupSyncHttp("PUT", NTFY_URL .. "/" .. cupSyncNtfyTopic(), body, headers)
        if not ok and status == 429 then
            syncState.ntfyBackoff = os.clock() + 30
            if not syncState.ntfyWarned then
                syncState.ntfyWarned = true
                notify("Cupcake", "Sync is rate limited; it will retry.", 4, true)
            end
        end
        return ok
    end

    local function cupSyncNtfySendPresence(state)
        return cupSyncNtfyPublish("presence", state)
    end

    local function cupPresenceClear()
        presence = {}
        presenceOn = false
        presencePing = false
        presenceRespond = false
    end

    local function cupPresenceStop(sendOff)
        local mode = presenceMode
        local remote = presenceRemote
        local conn = presenceConn
        presenceMode = nil
        presenceRemote = nil
        presenceConn = nil
        if conn then pcall(function() conn:Disconnect() end) end
        if sendOff and mode == "ntfy" and presenceOn then
            cupSyncNtfySendPresence("off")
        elseif sendOff and mode == "server" and remote then
            pcall(function() remote:FireServer("off") end)
        end
        cupPresenceClear()
    end

    local function cupPresenceStartNtfy()
        if not syncRequestFn then return end
        if presenceMode == "ntfy" then return end
        cupPresenceStop(true)
        presenceMode = "ntfy"
        presenceLastPublish = 0
        presenceNextAttempt = 0
        presencePing = true
        syncState.ntfyLastTime = nil
        syncState.ntfySeen = {}
        syncState.ntfyBusy = false
    end

    local function cupPresenceStartServer(remote)
        if not remote or not remote:IsA("RemoteEvent") then return end
        if presenceMode == "server" and presenceRemote == remote then return end
        cupPresenceStop(true)
        presenceMode = "server"
        presenceRemote = remote
        presence = {}
        presenceConn = remote.OnClientEvent:Connect(function(uid, state)
            if myRunId ~= _G.CupcakeRunId or not settings.serverSync then return end
            uid = math.floor(tonumber(uid) or 0)
            if uid <= 0 or uid == player.UserId then return end
            if state == "off" then
                presence[uid] = nil
            elseif state == "on" then
                presence[uid] = math.huge
            end
        end)
        presenceNextAttempt = 0
        if pcall(function() remote:FireServer("on") end) then
            presenceLastPublish = os.clock()
        end
    end

    local function cupPresenceIsPresent(uid)
        uid = math.floor(tonumber(uid) or 0)
        if uid <= 0 then return false end
        if uid == player.UserId then return true end
        local expires = presence[uid]
        if not expires then return false end
        if expires <= os.time() then
            presence[uid] = nil
            return false
        end
        return true
    end

    local function cupPresenceHasPeer()
        local now = os.time()
        for _, expires in pairs(presence) do
            if expires > now then return true end
        end
        return false
    end

    local function cupSyncNtfyApply(uid, version, json)
        if not uid or not version or uid == player.UserId then return end
        if not Players:GetPlayerByUserId(uid) then return end
        cupSyncOnReceive(uid, json, version)
    end

    local function cupSyncNtfyPoll(presenceOnly)
        if presenceOnly then
            if presenceMode ~= "ntfy" or not settings.serverSync then return end
        elseif syncState.transport ~= "ntfy" or not settings.serverSync then
            return
        end
        if syncState.ntfyBusy then return end
        if syncState.ntfyBackoff and os.clock() < syncState.ntfyBackoff then return end
        syncState.ntfyBusy = true
        local initialPresencePoll = syncState.ntfyLastTime == nil
        local since = NTFY_BACKFILL
        if syncState.ntfyLastTime then
            since = tostring(math.max(0, syncState.ntfyLastTime - 15))
        end
        local url = NTFY_URL .. "/" .. cupSyncNtfyTopic() .. "/json?poll=1&since=" .. since .. "&tags=" .. NTFY_TAG
        local ok, body, status = cupSyncHttp("GET", url, nil, {["Accept"] = "application/json", ["Accept-Encoding"] = "identity"})
        if not ok then
            if status == 429 then
                syncState.ntfyBackoff = os.clock() + 30
                if not syncState.ntfyWarned then
                    syncState.ntfyWarned = true
                    notify("Cupcake", "Sync is rate limited; it will retry.", 4, true)
                end
            end
            syncState.ntfyBusy = false
            return
        end
        local newest = syncState.ntfyLastTime
        local events = {}
        for line in tostring(body or ""):gmatch("[^\r\n]+") do
            local decodedOk, event = pcall(function() return HttpService:JSONDecode(line) end)
            if decodedOk and type(event) == "table" and event.event == "message" then
                table.insert(events, event)
            end
        end
        table.sort(events, function(a, b) return (tonumber(a.time) or 0) < (tonumber(b.time) or 0) end)
        local latest = {}
        for _, event in ipairs(events) do
            local eventTime = tonumber(event.time) or 0
            if eventTime > 0 and (not newest or eventTime > newest) then newest = eventTime end
            local eventId = event.id
            local firstSeen = type(eventId) ~= "string" or not syncState.ntfySeen[eventId]
            if type(eventId) == "string" then syncState.ntfySeen[eventId] = true end
            if firstSeen then
                local title = tostring(event.title or "")
                local presenceUid = title:match("^p:(%d+):(%d+)$")
                if presenceUid then
                    presenceUid = tonumber(presenceUid)
                    if presenceMode == "ntfy" and presenceUid and presenceUid ~= player.UserId then
                        if event.message == "off" then
                            presence[presenceUid] = nil
                        elseif event.message == "ping" then
                            local fresh = not initialPresencePoll or eventTime <= 0 or os.time() - eventTime <= PRESENCE_FRESH
                            if fresh and presenceOn and Players:GetPlayerByUserId(presenceUid) then
                                presenceRespond = true
                            end
                        elseif Players:GetPlayerByUserId(presenceUid) then
                            local fresh = not initialPresencePoll or eventTime <= 0 or os.time() - eventTime <= PRESENCE_FRESH
                            if fresh then
                                local wasPresent = cupPresenceIsPresent(presenceUid)
                                presence[presenceUid] = (eventTime > 0 and eventTime or os.time()) + PRESENCE_TTL
                                if not wasPresent then presenceRespond = true end
                            end
                        end
                    end
                else
                    local uid, version = title:match("^(%d+):(%d+)$")
                    uid = tonumber(uid)
                    version = tonumber(version)
                    if uid and version then
                        local current = latest[uid]
                        if not current or version > current.version then
                            latest[uid] = {version = version, event = event}
                        end
                    end
                end
            end
        end
        if not presenceOnly then
            local order = {}
            for uid in pairs(latest) do table.insert(order, uid) end
            table.sort(order, function(a, b) return latest[a].version < latest[b].version end)
            for _, uid in ipairs(order) do
                local picked = latest[uid]
                local version = picked.version
                local event = picked.event
                local attachment = event.attachment
                if type(attachment) == "table" and type(attachment.url) == "string" then
                    local gotAttachment, fitBody = cupSyncHttp("GET", attachment.url, nil, {["Accept"] = "application/json"})
                    if gotAttachment and type(fitBody) == "string" and #fitBody > 0 then
                        cupSyncNtfyApply(uid, version, fitBody)
                    end
                elseif event.message == "reset" then
                    cupSyncNtfyApply(uid, version, "")
                elseif type(event.message) == "string" and event.message:sub(1, 1) == "{" then
                    cupSyncNtfyApply(uid, version, event.message)
                end
            end
        end
        if newest then syncState.ntfyLastTime = newest end
        local seenCount = 0
        for _ in pairs(syncState.ntfySeen) do seenCount += 1 end
        if seenCount > 500 then syncState.ntfySeen = {} end
        syncState.ntfyBusy = false
    end

    local function cupSyncUseNtfy()
        if not syncRequestFn then return false end
        syncState.transport = "ntfy"
        syncState.ready = true
        syncState.publish = {FireServer = function(_, kind, payload) return cupSyncNtfyPublish(kind, payload) end}
        syncState.receive = nil
        syncState.hello = {FireServer = function() task.spawn(cupSyncNtfyPoll) end}
        syncState.folder = nil
        syncState.missingSince = nil
        syncState.missingNotified = false
        syncState.ntfyLastTime = nil
        syncState.ntfySeen = {}
        syncState.ntfyBusy = false
        syncState.ntfyBackoff = nil
        syncState.ntfyWarned = false
        cupPresenceStartNtfy()
        cupSyncRestoreAll()
        remoteFits = {}
        remoteVersions = {}
        syncState.publishedJson = nil
        syncState.lastData = false
        task.spawn(function()
            cupSyncNtfyPoll()
            while not scriptUnloaded and myRunId == _G.CupcakeRunId and settings.serverSync and syncState.transport == "ntfy" do
                task.wait(NTFY_POLL_SECONDS)
                if syncState.transport == "ntfy" then cupSyncNtfyPoll() end
            end
        end)
        return true
    end

    local function cupSyncConnect()
        if syncState.connecting then return end
        syncState.connecting = true
        task.spawn(function()
            while not scriptUnloaded do
                local folder = ReplicatedStorage:FindFirstChild(SYNC_FOLDER_NAME)
                local pub = folder and folder:FindFirstChild("Publish")
                local rec = folder and folder:FindFirstChild("Receive")
                local hel = folder and folder:FindFirstChild("Hello")
                local pres = folder and folder:FindFirstChild("Presence")
                local serverReady = pub and rec and hel and folder.Parent

                if not settings.serverSync then
                    if presenceMode then cupPresenceStop(true) end
                    task.wait(2)
                    continue
                end

                if syncState.ready then
                    if syncState.transport == "server" and serverReady then
                        if pres and pres:IsA("RemoteEvent") then
                            if presenceMode ~= "server" or presenceRemote ~= pres then
                                cupPresenceStartServer(pres)
                            end
                        elseif syncRequestFn then
                            if presenceMode ~= "ntfy" then cupPresenceStartNtfy() end
                        elseif presenceMode then
                            cupPresenceStop(false)
                        end
                        task.wait(2)
                        continue
                    end
                    if syncState.transport == "ntfy" and not serverReady then
                        if presenceMode ~= "ntfy" then cupPresenceStartNtfy() end
                        task.wait(2)
                        continue
                    end
                    cupPresenceStop(true)
                    cupSyncRestoreAll()
                    remoteFits = {}
                    remoteVersions = {}
                    cupSyncDetach()
                end

                if serverReady then
                    syncState.transport = "server"
                    syncState.folder = folder
                    syncState.publish = pub
                    syncState.receive = rec
                    syncState.hello = hel
                    syncState.ready = true
                    syncState.missingSince = nil
                    syncState.missingNotified = false
                    cupSyncRestoreAll()
                    remoteFits = {}
                    remoteVersions = {}
                    table.insert(syncState.connections, rec.OnClientEvent:Connect(cupSyncOnReceive))
                    if pres and pres:IsA("RemoteEvent") then
                        cupPresenceStartServer(pres)
                    elseif syncRequestFn then
                        cupPresenceStartNtfy()
                    else
                        cupPresenceStop(false)
                    end
                    pcall(function() hel:FireServer() end)
                    syncState.publishedJson = nil
                    syncState.lastData = false
                else
                    if not syncState.missingSince then
                        syncState.missingSince = os.clock()
                    end
                    if syncRequestFn and os.clock() - syncState.missingSince >= NTFY_FALLBACK_SECONDS then
                        cupSyncUseNtfy()
                    elseif not syncRequestFn and not syncState.missingNotified and os.clock() - syncState.missingSince > 8 then
                        syncState.missingNotified = true
                        notify("Cupcake", "Server sync needs the server relay or an HTTP request function.", 5, true)
                    end
                end
                task.wait(2)
            end
            syncState.connecting = false
        end)
    end

    local function cupSyncEnable()
        syncState.lastData = false
        syncState.publishedJson = nil
        syncState.missingSince = nil
        syncState.missingNotified = false
        remoteFits = {}
        remoteVersions = {}
        if syncState.ready and syncState.hello then
            pcall(function() syncState.hello:FireServer() end)
        end
        cupSyncConnect()
    end

    local function cupSyncSendReset()
        if syncState.ready and syncState.publish then
            pcall(function() syncState.publish:FireServer("reset") end)
        end
        syncState.publishedJson = nil
        syncState.lastData = nil
    end

    local function cupSyncDisable()
        cupPresenceStop(true)
        cupSyncSendReset()
        remoteFits = {}
        remoteVersions = {}
        cupSyncRestoreAll()
        syncState.missingSince = nil
        syncState.missingNotified = false
        cupSyncDetach()
    end

    local function cupSyncShutdown()
        cupPresenceStop(true)
        cupSyncSendReset()
        cupSyncRestoreAll()
        cupSyncDetach()
        for _, conn in ipairs(syncState.persistentConnections) do
            pcall(function() conn:Disconnect() end)
        end
        syncState.persistentConnections = {}
        remoteFits = {}
    end

    local function cupSyncCopyPart(pdata)
        if type(pdata) ~= "table" then return nil end
        local out = {_class = pdata._class}
        for _, key in ipairs({"Size", "Shape", "MeshId", "TextureID", "Color", "Material", "Transparency", "Reflectance", "CastShadow"}) do
            if pdata[key] ~= nil then out[key] = pdata[key] end
        end
        if type(pdata.children) == "table" then
            local kids = {}
            for _, cdata in ipairs(pdata.children) do
                local cls = cdata._class
                if cls == "SpecialMesh" or cls == "BlockMesh" or cls == "CylinderMesh" or cls == "Decal" or cls == "Texture" or cls == "Attachment" or cls == "SurfaceAppearance" or cls == "WrapTarget" then
                    table.insert(kids, cdata)
                end
            end
            if #kids > 0 then out.children = kids end
        end
        return out
    end

    local function cupSyncCopyAccessory(adata)
        if type(adata) ~= "table" then return nil end
        local out = {Name = adata.Name, accessoryType = adata.accessoryType}
        if type(adata.handle) == "table" then out.handle = adata.handle end
        if type(adata.children) == "table" then
            local kids = {}
            for _, cdata in ipairs(adata.children) do
                local cls = cdata._class
                if cls == "SpecialMesh" or cls == "BlockMesh" or cls == "CylinderMesh" or cls == "Decal" or cls == "Texture" or cls == "Attachment" or cls == "WrapLayer" or cls == "SurfaceAppearance" then
                    table.insert(kids, cdata)
                end
            end
            if #kids > 0 then out.children = kids end
        end
        return out
    end

    local function cupSyncBuildAnimationMap(data)
        local out = {}
        local anims = type(data) == "table" and data.animations or nil
        if type(anims) ~= "table" then return out end
        local char = player.Character
        local animate = char and char:FindFirstChild("Animate")
        if not animate then return out end
        for _, obj in ipairs(animate:GetDescendants()) do
            if obj:IsA("Animation") then
                local path = animationPath(animate, obj)
                local id = path and anims[path] or nil
                if type(id) == "string" and id ~= "" and obj.AnimationId ~= "" then
                    out[obj.AnimationId] = id
                end
            end
        end
        return out
    end

    local function cupSyncBuildPayload(data)
        if type(data) ~= "table" then return nil end
        cupMergeDescriptionAnimations(data)
        local out = {
            version = 5,
            rigType = data.rigType,
            description = data.description,
            scales = data.scales,
            bodyColors = data.bodyColors,
            clothing = data.clothing,
            face = data.face,
            characterMeshes = data.characterMeshes,
        }
        if type(data.animations) == "table" then
            local anims = {}
            for path, id in pairs(data.animations) do
                if type(path) == "string" and path ~= "" and type(id) == "string" and id ~= "" then
                    anims[path] = id
                end
            end
            if next(anims) then out.animations = anims end
        end
        local animationMap = cupSyncBuildAnimationMap(data)
        if next(animationMap) then out.animationMap = animationMap end
        if type(data.parts) == "table" then
            local parts = {}
            for name, pdata in pairs(data.parts) do
                if name ~= "HumanoidRootPart" then
                    local part = cupSyncCopyPart(pdata)
                    if part then parts[name] = part end
                end
            end
            if next(parts) then out.parts = parts end
        end
        if type(data.accessoriesManual) == "table" then
            local accs = {}
            for _, adata in ipairs(data.accessoriesManual) do
                local acc = cupSyncCopyAccessory(adata)
                if acc then table.insert(accs, acc) end
            end
            if #accs > 0 then out.accessoriesManual = accs end
        end
        if tostring(out.rigType or ""):find("R6") and type(out.description) == "table" then
            local desc = {}
            for key, value in pairs(out.description) do
                desc[key] = value
            end
            desc.accessories = nil
            out.description = desc
        end
        return out
    end

    local function cupSyncEncode(payload)
        local ok, encoded = pcall(function() return HttpService:JSONEncode(payload) end)
        if ok and type(encoded) == "string" and #encoded <= SYNC_MAX_BYTES then
            return encoded
        end
        local lean = {
            version = 5,
            rigType = payload.rigType,
            description = payload.description,
            scales = payload.scales,
            bodyColors = payload.bodyColors,
            clothing = payload.clothing,
            face = payload.face,
            characterMeshes = payload.characterMeshes,
            animations = payload.animations,
            animationMap = payload.animationMap,
        }
        if type(payload.parts) == "table" then
            local parts = {}
            for name, pdata in pairs(payload.parts) do
                local part = {
                    _class = pdata._class,
                    Size = pdata.Size,
                    Shape = pdata.Shape,
                    MeshId = pdata.MeshId,
                    TextureID = pdata.TextureID,
                    Color = pdata.Color,
                    Material = pdata.Material,
                    Transparency = pdata.Transparency,
                }
                -- Keep the Head decals/meshes: the fitted face lives there and
                -- dropping it makes remote viewers show the default smile.
                if name == "Head" and type(pdata.children) == "table" then
                    local kids = {}
                    for _, cdata in ipairs(pdata.children) do
                        local cls = cdata._class
                        if cls == "SpecialMesh" or cls == "BlockMesh" or cls == "CylinderMesh"
                            or cls == "Decal" or cls == "Texture" or cls == "Attachment" then
                            table.insert(kids, cdata)
                        end
                    end
                    if #kids > 0 then part.children = kids end
                end
                parts[name] = part
            end
            lean.parts = parts
        end
        if type(payload.accessoriesManual) == "table" then
            local accs = {}
            for _, adata in ipairs(payload.accessoriesManual) do
                table.insert(accs, {Name = adata.Name, accessoryType = adata.accessoryType, handle = adata.handle})
            end
            lean.accessoriesManual = accs
        end
        if type(lean.description) == "table" and type(lean.description.accessories) == "table" then
            local desc = {}
            for key, value in pairs(lean.description) do
                desc[key] = value
            end
            local accs = {}
            for index = 1, math.min(#desc.accessories, 6) do
                accs[index] = desc.accessories[index]
            end
            desc.accessories = #accs > 0 and accs or nil
            lean.description = desc
        end
        ok, encoded = pcall(function() return HttpService:JSONEncode(lean) end)
        if ok and type(encoded) == "string" and #encoded <= SYNC_MAX_BYTES then
            return encoded
        end
        return nil
    end

    local function cupSyncPublish(data)
        if myRunId ~= _G.CupcakeRunId or not settings.serverSync or not syncState.ready or not syncState.publish then return false end
        if data == nil or data == originalAvatarData then
            if syncState.publishedJson ~= "" then
                local fired, sent = pcall(function() return syncState.publish:FireServer("reset") end)
                if not fired or sent == false then return false end
                syncState.publishedJson = ""
            end
            return true
        end
        local payload = cupSyncBuildPayload(data)
        if not payload then return true end
        local encoded = cupSyncEncode(payload)
        if not encoded then
            notify("Cupcake", "This fit is too large to share with sync.", 5, true)
            return true
        end
        if encoded == syncState.publishedJson then return true end
        local fired, sent = pcall(function() return syncState.publish:FireServer("fit", encoded) end)
        if not fired or sent == false then return false end
        syncState.publishedJson = encoded
        return true
    end

    local function cupSyncHookPlayer(plr)
        if not plr or plr == player then return end
        table.insert(syncState.persistentConnections, plr.CharacterAdded:Connect(function(char)
            if myRunId ~= _G.CupcakeRunId then return end
            local uid = plr.UserId
            remoteOriginals[uid] = nil
            remoteClone.restore(uid)
            if not settings.serverSync then return end
            local data = remoteFits[uid]
            if data then
                cupSyncQueue(plr, data)
            end
        end))
    end

    for _, plr in ipairs(Players:GetPlayers()) do
        cupSyncHookPlayer(plr)
    end
    table.insert(syncState.persistentConnections, Players.PlayerAdded:Connect(function(plr)
        if myRunId ~= _G.CupcakeRunId then return end
        cupSyncHookPlayer(plr)
    end))
    table.insert(syncState.persistentConnections, Players.PlayerRemoving:Connect(function(plr)
        if myRunId ~= _G.CupcakeRunId then return end
        local uid = plr.UserId
        remoteClone.restore(uid)
        remoteFits[uid] = nil
        remoteVersions[uid] = nil
        remoteWanted[uid] = nil
        remoteOriginals[uid] = nil
        remotePlayers[uid] = nil
        presence[uid] = nil
    end))

    table.insert(syncState.persistentConnections, player.CharacterAdded:Connect(function()
        if myRunId ~= _G.CupcakeRunId then return end
        lastAppliedAvatarData = nil
    end))

    task.spawn(function()
        while not scriptUnloaded and myRunId == _G.CupcakeRunId do
            if settings.serverSync and syncState.ready then
                local data = lastAppliedAvatarData
                if data ~= syncState.lastData then
                    if cupSyncPublish(data) then
                        syncState.lastData = data
                    end
                end
            end
            task.wait(0.4)
        end
    end)

    task.spawn(function()
        while not scriptUnloaded and myRunId == _G.CupcakeRunId do
            if presenceMode == "ntfy" and settings.serverSync then
                local now = os.clock()
                local want = not presenceOn
                if not want and now - presenceLastPublish >= PRESENCE_HEARTBEAT and cupPresenceHasPeer() then
                    want = true
                end
                if not want and presenceRespond and now - presenceLastPublish >= PRESENCE_RESPOND_GAP then
                    want = true
                end
                if want and now >= presenceNextAttempt then
                    if cupSyncNtfySendPresence("on") then
                        presenceOn = true
                        presenceLastPublish = os.clock()
                        presenceRespond = false
                    else
                        presenceNextAttempt = now + 15
                    end
                end
                if not want and presencePing and presenceOn and now >= presenceNextAttempt then
                    if cupSyncNtfySendPresence("ping") then
                        presencePing = false
                        presenceLastPublish = os.clock()
                    else
                        presenceNextAttempt = now + 15
                    end
                end
            elseif presenceMode == "server" and presenceRemote and settings.serverSync then
                local now = os.clock()
                if now >= presenceNextAttempt and now - presenceLastPublish >= PRESENCE_HEARTBEAT then
                    if pcall(function() presenceRemote:FireServer("on") end) then
                        presenceLastPublish = os.clock()
                    else
                        presenceNextAttempt = now + 15
                    end
                end
            end
            task.wait(2)
        end
    end)

    task.spawn(function()
        while not scriptUnloaded and myRunId == _G.CupcakeRunId do
            if presenceMode == "ntfy" and syncState.transport == "server" and syncState.ready and settings.serverSync then
                cupSyncNtfyPoll(true)
            end
            task.wait(NTFY_POLL_SECONDS)
        end
    end)

    return {
        enable = cupSyncEnable,
        disable = cupSyncDisable,
        shutdown = cupSyncShutdown,
        isPresent = cupPresenceIsPresent,
    }
end

local cupSync = cupSetupSync()

local function CupcakePart2()
local function corner(radius, parent)
    local c = Instance.new("UICorner")
    c.CornerRadius = UDim.new(0, radius)
    c.Parent = parent
    return c
end

local function stroke(color, thickness, parent, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness or 1
    s.Transparency = transparency or 0
    s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    s.Parent = parent
    return s
end

local function tween(obj, props, time, style, dir)
    local tw = TweenService:Create(obj, TweenInfo.new(time or 0.15, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
    tw:Play()
    return tw
end

local function frost(parent, radius)
    corner(radius or 16, parent)

    local grad = Instance.new("UIGradient")
    grad.Name = "GlassGrad"
    grad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, M3.GlassGradientTop),
        ColorSequenceKeypoint.new(0.5, M3.SurfaceHigh),
        ColorSequenceKeypoint.new(1, M3.GlassGradientBot),
    })
    grad.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.65),
        NumberSequenceKeypoint.new(0.4, 0.75),
        NumberSequenceKeypoint.new(1, 0.85),
    })
    grad.Rotation = 15
    grad.Parent = parent

    return nil
end

local animatedGradients = {}

local function animateGradient(parent, colors, transparency, speed, phase)
    local grad = Instance.new("UIGradient")
    grad.Color = ColorSequence.new(colors)
    if transparency then
        grad.Transparency = NumberSequence.new(transparency)
    end
    grad.Parent = parent
    table.insert(animatedGradients, {
        grad = grad,
        speed = speed or 1.2,
        phase = phase or 0,
    })
    return grad
end

local function gradientLine(parent, size, position, zIndex, speed, phase)
    local line = Instance.new("Frame")
    line.Name = "GradientLine"
    line.Size = size
    line.Position = position
    line.BackgroundColor3 = M3.Accent
    line.BackgroundTransparency = 0
    line.BorderSizePixel = 0
    line.ZIndex = zIndex or 4
    line.Parent = parent
    corner(1, line)
    animateGradient(
        line,
        {
            ColorSequenceKeypoint.new(0, M3.Petal),
            ColorSequenceKeypoint.new(0.45, M3.Primary),
            ColorSequenceKeypoint.new(0.55, M3.Primary),
            ColorSequenceKeypoint.new(1, M3.Petal),
        },
        {
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.45, 0.05),
            NumberSequenceKeypoint.new(0.55, 0.05),
            NumberSequenceKeypoint.new(1, 1),
        },
        speed or 1.4,
        phase or 0
    )
    return line
end

local function setWorldBlur(enabled)
    if settings.blur == false then enabled = false end
    _G.CupcakeBlurToken = (_G.CupcakeBlurToken or 0) + 1
    local token = _G.CupcakeBlurToken
    local blur = Lighting:FindFirstChild("CupcakeBlur")
    if enabled then
        if not blur then
            blur = Instance.new("BlurEffect")
            blur.Name = "CupcakeBlur"
            blur.Size = 0
            blur.Parent = Lighting
        end
        tween(blur, {Size = 24}, 0.35)
    else
        if blur then
            tween(blur, {Size = 0}, 0.25)
            task.delay(0.3, function()
                if token == _G.CupcakeBlurToken then
                    pcall(function() blur:Destroy() end)
                end
            end)
        end
    end
end

local FOV = {
    default = 70,
    menu = 55,
    original = 70,
}

local function setFov(target)
    if not settings.fovChange then return end
    local cam = workspace.CurrentCamera
    if not cam then return end
    FOV.original = cam.FieldOfView
    tween(cam, {FieldOfView = target}, 0.35, Enum.EasingStyle.Quart)
end

local function restoreFov()
    local cam = workspace.CurrentCamera
    if not cam then return end
    tween(cam, {FieldOfView = FOV.original}, 0.35, Enum.EasingStyle.Quart)
end

local function menuTintTransparency()
    return settings.tint and 0.45 or 1
end

local function makeToggleSwitch(parent, initialValue, onChanged)
    local track = Instance.new("Frame")
    track.Name = "ToggleTrack"
    track.Size = UDim2.new(0, 42, 0, 24)
    track.BackgroundColor3 = initialValue and M3.Primary or M3.SurfaceHighest
    track.BorderSizePixel = 0
    track.ZIndex = 103
    track.Parent = parent
    corner(12, track)
    stroke(M3.GlassLine, 1, track, 0.85)

    local knob = Instance.new("Frame")
    knob.Name = "Knob"
    knob.Size = UDim2.new(0, 18, 0, 18)
    knob.Position = initialValue and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9)
    knob.BackgroundColor3 = initialValue and M3.OnPrimary or M3.OnSurfaceVariant
    knob.BorderSizePixel = 0
    knob.ZIndex = 104
    knob.Parent = track
    corner(9, knob)

    local btn = Instance.new("TextButton")
    btn.Name = "ToggleBtn"
    btn.Size = UDim2.new(1, 0, 1, 0)
    btn.BackgroundTransparency = 1
    btn.Text = ""
    btn.AutoButtonColor = false
    btn.Font = Enum.Font.Gotham
    btn.TextSize = 12
    btn.ZIndex = 105
    btn.Parent = track

    local value = initialValue
    btn.MouseButton1Click:Connect(function()
        value = not value
        tween(track, {BackgroundColor3 = value and M3.Primary or M3.SurfaceHighest}, 0.18)
        tween(knob, {
            Position = value and UDim2.new(1, -21, 0.5, -9) or UDim2.new(0, 3, 0.5, -9),
            BackgroundColor3 = value and M3.OnPrimary or M3.OnSurfaceVariant,
        }, 0.18, Enum.EasingStyle.Quart)
        if onChanged then onChanged(value) end
    end)

    return track
end

local function clampCirclePosition()
    local btn = circleGuiRef and circleGuiRef:FindFirstChild("CircleToggleBtn")
    if not btn then return end
    local cam = workspace.CurrentCamera
    local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
    local pos = btn.Position
    local absX = pos.X.Scale * vp.X + pos.X.Offset
    local absY = pos.Y.Scale * vp.Y + pos.Y.Offset
    local maxX = math.max(vp.X - 46, 4)
    local maxY = math.max(vp.Y - 46, 4)
    local newX = math.clamp(absX, 4, maxX)
    local newY = math.clamp(absY, 4, maxY)
    if math.abs(newX - absX) > 0.5 or math.abs(newY - absY) > 0.5 then
        btn.Position = UDim2.new(0, newX, 0, newY)
        settings.circleBtnPos = {X = 0, Y = 0, OffsetX = newX, OffsetY = newY}
        saveSettings()
    end
end

local function updateCircle()
    if not circleGuiRef then return end
    -- Touch devices always get the floating open button, even if the saved
    -- device preference says PC (common when settings came from another device).
    local touch = UserInputService.TouchEnabled
    circleGuiRef.Enabled = (not isGuiOpen) and (settings.device == "Mobile" or touch)
    if circleGuiRef.Enabled then
        clampCirclePosition()
    end
end

local mouseUnlockBound = false
local function enforceMouseUnlock()
    if mouseUnlockBound then return end
    mouseUnlockBound = true
    pcall(function()
        RunService:BindToRenderStep("CupcakeMouseUnlock", Enum.RenderPriority.Last.Value, function()
            if isGuiOpen then
                UserInputService.MouseBehavior = Enum.MouseBehavior.Default
            end
        end)
    end)
end
local function releaseMouseUnlock()
    if not mouseUnlockBound then return end
    mouseUnlockBound = false
    pcall(function() RunService:UnbindFromRenderStep("CupcakeMouseUnlock") end)
end
local function unlockMouse()
    UserInputService.MouseBehavior = Enum.MouseBehavior.Default
    enforceMouseUnlock()
end
local function lockMouseBack()
    releaseMouseUnlock()
    UserInputService.MouseBehavior = Enum.MouseBehavior.Default
end

local hiddenUis = {}
local coreGuiOriginals = nil

local function coreGuiTypes()
    local cached = _G.CupcakeCoreTypes
    if cached then return cached end
    local types = {}
    for _, t in ipairs(Enum.CoreGuiType:GetEnumItems()) do
        if t ~= Enum.CoreGuiType.All then
            table.insert(types, t)
        end
    end
    _G.CupcakeCoreTypes = types
    return types
end

local function applyCoreGuiStates(states)
    if type(states) ~= "table" or not next(states) then return end
    for _, t in ipairs(coreGuiTypes()) do
        local v = states[t.Name]
        if type(v) == "boolean" then
            pcall(function() StarterGui:SetCoreGuiEnabled(t, v) end)
        end
    end
    pcall(function()
        local tcs = game:GetService("TextChatService")
        if tcs.ChatWindowConfiguration and type(states.ChatWindow) == "boolean" then
            tcs.ChatWindowConfiguration.Enabled = states.ChatWindow
        end
        if tcs.ChatInputBarConfiguration and type(states.ChatInputBar) == "boolean" then
            tcs.ChatInputBarConfiguration.Enabled = states.ChatInputBar
        end
    end)
end

local function hideCoreGuis(targetHidden, immediate)
    if targetHidden == nil then targetHidden = true end
    local states = coreGuiOriginals
    if targetHidden then
        if type(states) ~= "table" then
            states = {}
            for _, t in ipairs(coreGuiTypes()) do
                local ok, enabled = pcall(function() return StarterGui:GetCoreGuiEnabled(t) end)
                if ok and type(enabled) == "boolean" then
                    states[t.Name] = enabled
                end
            end
            pcall(function()
                local tcs = game:GetService("TextChatService")
                if tcs.ChatWindowConfiguration then
                    states.ChatWindow = tcs.ChatWindowConfiguration.Enabled
                end
                if tcs.ChatInputBarConfiguration then
                    states.ChatInputBar = tcs.ChatInputBarConfiguration.Enabled
                end
            end)
            coreGuiOriginals = states
        end
    else
        if type(states) ~= "table" then
            local saved = loadFile(PATHS.coreui)
            if type(saved) == "table" and next(saved) then
                states = saved
            end
        end
        if type(states) ~= "table" then return end
    end

    _G.CupcakeCoreToken = (_G.CupcakeCoreToken or 0) + 1
    local token = _G.CupcakeCoreToken
    local types = coreGuiTypes()
    local function applyTarget()
        if token ~= _G.CupcakeCoreToken then return end
        if targetHidden then
            pcall(function()
                local tcs = game:GetService("TextChatService")
                if tcs.ChatWindowConfiguration then
                    tcs.ChatWindowConfiguration.Enabled = false
                end
                if tcs.ChatInputBarConfiguration then
                    tcs.ChatInputBarConfiguration.Enabled = false
                end
            end)
            pcall(function() StarterGui:SetCore("TopbarEnabled", false) end)
        end
        for _, t in ipairs(types) do
            if token ~= _G.CupcakeCoreToken then return end
            local goal
            if targetHidden then
                goal = false
            else
                local originals = coreGuiOriginals or states
                goal = type(originals) == "table" and originals[t.Name] or nil
            end
            if type(goal) == "boolean" then
                local ok, current = pcall(function() return StarterGui:GetCoreGuiEnabled(t) end)
                if ok and current ~= goal then
                    pcall(function() StarterGui:SetCoreGuiEnabled(t, goal) end)
                end
            end
            if not immediate then
                RunService.Heartbeat:Wait()
            end
        end
        if token ~= _G.CupcakeCoreToken then return end
        if targetHidden then
            if immediate then
                if type(coreGuiOriginals) == "table" then
                    saveFile(PATHS.coreui, coreGuiOriginals)
                end
            else
                task.delay(2, function()
                    if token == _G.CupcakeCoreToken and type(coreGuiOriginals) == "table" then
                        saveFile(PATHS.coreui, coreGuiOriginals)
                    end
                end)
            end
        else
            pcall(function()
                local tcs = game:GetService("TextChatService")
                local originals = states
                if type(originals) == "table" and type(originals.ChatWindow) == "boolean" and tcs.ChatWindowConfiguration then
                    tcs.ChatWindowConfiguration.Enabled = originals.ChatWindow
                end
                if type(originals) == "table" and type(originals.ChatInputBar) == "boolean" and tcs.ChatInputBarConfiguration then
                    tcs.ChatInputBarConfiguration.Enabled = originals.ChatInputBar
                end
            end)
            pcall(function() StarterGui:SetCore("TopbarEnabled", true) end)
            coreGuiOriginals = nil
            if immediate then
                if hasFS() then saveFile(PATHS.coreui, {}) end
            else
                task.delay(2, function()
                    if token ~= _G.CupcakeCoreToken then return end
                    if hasFS() then saveFile(PATHS.coreui, {}) end
                end)
            end
        end
    end
    if immediate then
        applyTarget()
    else
        task.spawn(function()
            RunService.Heartbeat:Wait()
            applyTarget()
        end)
    end
end

local function restoreCoreGuis(immediate)
    hideCoreGuis(false, immediate)
end

local function hideOtherUis()
    if not settings.hideUis then return end
    local pg = player:FindFirstChild("PlayerGui")
    if pg then
        for _, gui in pairs(pg:GetChildren()) do
            if gui:IsA("ScreenGui") and gui.Enabled and not gui:GetAttribute("CupcakeOwned") then
                hiddenUis[gui] = true
            end
        end
    end
    _G.CupcakeUiToken = (_G.CupcakeUiToken or 0) + 1
    local token = _G.CupcakeUiToken
    task.spawn(function()
        RunService.Heartbeat:Wait()
        local batch = 0
        for gui in pairs(hiddenUis) do
            if token ~= _G.CupcakeUiToken then return end
            if not gui.Parent then
                hiddenUis[gui] = nil
            elseif gui.Enabled then
                pcall(function() gui:SetAttribute(HIDDEN_UI_ATTR, true) end)
                pcall(function() gui.Enabled = false end)
                batch = batch + 1
                if batch >= 4 then
                    batch = 0
                    RunService.Heartbeat:Wait()
                end
            elseif not gui:GetAttribute(HIDDEN_UI_ATTR) then
                hiddenUis[gui] = nil
            end
        end
    end)
    hideCoreGuis(true)
end

local function restoreHiddenUis(immediate)
    if immediate == nil then immediate = true end
    _G.CupcakeUiToken = (_G.CupcakeUiToken or 0) + 1
    local token = _G.CupcakeUiToken
    local guis = {}
    for gui in pairs(hiddenUis) do
        guis[gui] = true
    end
    local function showGui(gui)
        if gui.Parent then
            pcall(function() gui.Enabled = true end)
            pcall(function() gui:SetAttribute(HIDDEN_UI_ATTR, nil) end)
        end
        hiddenUis[gui] = nil
    end
    if immediate then
        for gui in pairs(guis) do
            showGui(gui)
        end
    else
        task.spawn(function()
            RunService.Heartbeat:Wait()
            local batch = 0
            for gui in pairs(guis) do
                if token ~= _G.CupcakeUiToken then return end
                showGui(gui)
                batch = batch + 1
                if batch >= 4 then
                    batch = 0
                    RunService.Heartbeat:Wait()
                end
            end
        end)
    end
    if coreGuiOriginals ~= nil then
        restoreCoreGuis(immediate)
    end
end
local function recoverHiddenUis()
    local pg = player:FindFirstChild("PlayerGui")
    if pg then
        for _, gui in pairs(pg:GetChildren()) do
            if gui:IsA("ScreenGui") and gui:GetAttribute(HIDDEN_UI_ATTR) and not gui:GetAttribute("CupcakeOwned") then
                pcall(function() gui.Enabled = true end)
                pcall(function() gui:SetAttribute(HIDDEN_UI_ATTR, nil) end)
            end
        end
    end
    local saved = loadFile(PATHS.coreui)
    if saved and next(saved) then
        applyCoreGuiStates(saved)
        pcall(function() StarterGui:SetCore("TopbarEnabled", true) end)
        if hasFS() then saveFile(PATHS.coreui, {}) end
    end
end

local supersededConn
supersededConn = RunService.Heartbeat:Connect(function()
    if myRunId == _G.CupcakeRunId then return end
    if supersededConn then supersededConn:Disconnect() end
    pcall(function() remoteClone.restoreAll() end)

    local pg = player:FindFirstChild("PlayerGui")
    local activeGui = pg and pg:FindFirstChild("CupcakeGui")
    if activeGui and activeGui ~= currentGui then
        if currentGui then
            pcall(function() currentGui:Destroy() end)
            currentGui = nil
        end
        return
    end

    pcall(restoreHiddenUis)
    pcall(releaseMouseUnlock)
    if stopSnow then pcall(stopSnow) end
    if _G.CupcakeUiAnimConnection then
        pcall(function() _G.CupcakeUiAnimConnection:Disconnect() end)
        _G.CupcakeUiAnimConnection = nil
    end
    pcall(function() setWorldBlur(false) end)
    pcall(function() setFov(FOV.default) end)
    if currentGui then
        pcall(function() currentGui:Destroy() end)
        currentGui = nil
    end
end)

local function toggleGui()
    if myRunId ~= _G.CupcakeRunId then return end
    if not currentGui then return end
    local mf = currentGui:FindFirstChild("MainWindow")
    if not mf then return end
    local fade = mf:IsA("CanvasGroup") and mf or nil
    if isGuiOpen then
        isGuiOpen = false
        lockMouseBack()
        if stopSnow then stopSnow() end
        restoreHiddenUis(false)
        local apClose = mf:FindFirstChild("AutoloadPopup")
        if apClose then apClose.Visible = false end
        local apBgClose = mf:FindFirstChild("AutoloadBg")
        if apBgClose then apBgClose.Visible = false end
        local bdClose = currentGui:FindFirstChild("Backdrop")
        if bdClose then
            tween(bdClose, {BackgroundTransparency = 1}, 0.15)
            task.delay(0.16, function()
                if not isGuiOpen then bdClose.Visible = false end
            end)
        end
        setWorldBlur(false)
        setFov(FOV.default)
        if fade then
            local tw = tween(fade, {GroupTransparency = 1}, 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
            if tw then
                tw.Completed:Connect(function(state)
                    if state == Enum.PlaybackState.Completed and not isGuiOpen then
                        mf.Visible = false
                    end
                end)
            end
        else
            mf.Visible = false
        end
        updateCircle()
    else
        isGuiOpen = true
        mf.Visible = true
        task.delay(0.05, function()
            if isGuiOpen then pokeFitPreviews(currentGui) end
        end)
        if fade then
            tween(fade, {GroupTransparency = 0}, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        end
        unlockMouse()
        if startSnow and settings.snow then startSnow() end
        hideOtherUis()
        local bdOpen = currentGui:FindFirstChild("Backdrop")
        if bdOpen then
            bdOpen.Visible = true
            tween(bdOpen, {BackgroundTransparency = menuTintTransparency()}, 0.2)
        end
        setWorldBlur(true)
        setFov(FOV.menu)
        updateCircle()
    end
end

local function paintChip(chip, colors)
    for _, child in pairs(chip:GetChildren()) do
        if child.Name == "Fill" then child:Destroy() end
    end
    local fill = Instance.new("Frame")
    fill.Name = "Fill"
    fill.Size = UDim2.new(1, 0, 1, 0)
    fill.BorderSizePixel = 0
    fill.ZIndex = 4
    fill.ClipsDescendants = true
    corner(8, fill)
    fill.Parent = chip
    if #colors == 0 then
        fill.BackgroundColor3 = M3.SurfaceHighest
    elseif #colors == 1 then
        fill.BackgroundColor3 = colors[1]
    else
        fill.BackgroundColor3 = colors[1]
        local n = #colors
        local kps = {}
        for i, c in ipairs(colors) do
            table.insert(kps, ColorSequenceKeypoint.new((i - 1) / (n - 1), c))
        end
        local g = Instance.new("UIGradient")
        g.Color = ColorSequence.new(kps)
        g.Rotation = 45
        g.Parent = fill
    end
end

local resettingAvatar = false

local rebindCallback = nil
local KEY_DISPLAY = {
    Zero = "0", One = "1", Two = "2", Three = "3", Four = "4",
    Five = "5", Six = "6", Seven = "7", Eight = "8", Nine = "9",
    KeypadZero = "Num 0", KeypadOne = "Num 1", KeypadTwo = "Num 2", KeypadThree = "Num 3",
    KeypadFour = "Num 4", KeypadFive = "Num 5", KeypadSix = "Num 6", KeypadSeven = "Num 7",
    KeypadEight = "Num 8", KeypadNine = "Num 9",
    LeftBracket = "[", RightBracket = "]", BackSlash = "\\", Semicolon = ";",
    Quote = "'", Comma = ",", Period = ".", Slash = "/", Minus = "-", Equals = "=",
    Backquote = "`", Return = "Enter",
}
local function keyDisplayName(name)
    return KEY_DISPLAY[name] or tostring(name)
end

local function resetToOriginal()
    if resettingAvatar or not originalAvatarData then return end
    resettingAvatar = true
    local char = player.Character
    local hum = char and char:FindFirstChildOfClass("Humanoid")
    if hum and hum.RigType == Enum.HumanoidRigType.R15 and r15UsingFollower then
        lastAppliedAvatarData = nil
        clearFollower()
        pcall(restoreOriginalAnimations, char)
    else
        lastAppliedAvatarData = originalAvatarData
        pcall(LoadAvatarFromData, originalAvatarData)
    end
    resettingAvatar = false
end

do
    local guiConns = {}
    function CupStore.trackGuiConn(conn)
        if conn then table.insert(guiConns, conn) end
        return conn
    end
    function CupStore.clearGuiConns()
        for _, conn in ipairs(guiConns) do
            pcall(function() conn:Disconnect() end)
        end
        table.clear(guiConns)
    end
end

local function unloadScript()
    if scriptUnloaded then return end
    pcall(CupStore.teleport.shutdown)
    pcall(cupSync.shutdown)
    scriptUnloaded = true
    myRunId = nil
    isGuiOpen = false
    pcall(stopR6FaceGuard)
    pcall(CupStore.clearGuiConns)

    if supersededConn then
        pcall(function() supersededConn:Disconnect() end)
        supersededConn = nil
    end
    if toggleConn then
        pcall(function() toggleConn:Disconnect() end)
        toggleConn = nil
    end
    if guiCharacterConn then
        pcall(function() guiCharacterConn:Disconnect() end)
        guiCharacterConn = nil
    end
    if cameraViewportConn then
        pcall(function() cameraViewportConn:Disconnect() end)
        cameraViewportConn = nil
    end
    if cameraChangedConn then
        pcall(function() cameraChangedConn:Disconnect() end)
        cameraChangedConn = nil
    end
    if _G.CupcakeUiAnimConnection then
        pcall(function() _G.CupcakeUiAnimConnection:Disconnect() end)
        _G.CupcakeUiAnimConnection = nil
    end
    if _G.CupcakeCircleViewportConn then
        pcall(function() _G.CupcakeCircleViewportConn:Disconnect() end)
        _G.CupcakeCircleViewportConn = nil
    end
    if stopSnow then pcall(stopSnow) end
    if _G.CupcakeSnowConnection then
        pcall(function() _G.CupcakeSnowConnection:Disconnect() end)
        _G.CupcakeSnowConnection = nil
    end

    local char = player.Character
    if char then
        local humanoid = char:FindFirstChildOfClass("Humanoid")
        if follower then pcall(clearFollower) end
        pcall(recoverHiddenAvatar, char)
        if humanoid and humanoid.RigType == Enum.HumanoidRigType.R6 and lastAppliedAvatarData and originalAvatarData then
            pcall(LoadAvatarFromData, originalAvatarData)
        end
        pcall(restoreOriginalAnimations, char)
    end

    pcall(releaseMouseUnlock)
    pcall(function() UserInputService.MouseBehavior = Enum.MouseBehavior.Default end)
    pcall(restoreHiddenUis)
    pcall(function() setWorldBlur(false) end)
    pcall(function() setFov(FOV.default) end)

    if currentGui then
        pcall(function() currentGui:Destroy() end)
        currentGui = nil
    end
    if circleGuiRef then
        pcall(function() circleGuiRef:Destroy() end)
        circleGuiRef = nil
    end

    local pg = player:FindFirstChild("PlayerGui")
    if pg then
        for _, gui in ipairs(pg:GetChildren()) do
            if gui.Name == "CupcakeGui" or gui.Name == "CupcakeCircleGui" then
                pcall(function() gui:Destroy() end)
            end
        end
    end
    for _, obj in ipairs(workspace:GetChildren()) do
        if obj.Name == "CupcakeFollower" then
            pcall(function() obj:Destroy() end)
        end
    end
    local cupRoot = workspace:FindFirstChild("Cupcake")
    local cupRuntime = cupRoot and cupRoot:FindFirstChild("Runtime")
    local cupFollower = cupRuntime and cupRuntime:FindFirstChild("CupcakeFollower")
    if cupFollower then pcall(function() cupFollower:Destroy() end) end
    _G.CupcakeUnloaded = true
end

local function makeGui()
    local pg = player:FindFirstChild("PlayerGui")
    if not pg then
        pcall(function() pg = player:WaitForChild("PlayerGui", 15) end)
    end
    if not pg then return nil end

    if _G.CupcakeUiAnimConnection then
        pcall(function() _G.CupcakeUiAnimConnection:Disconnect() end)
        _G.CupcakeUiAnimConnection = nil
    end
    table.clear(animatedGradients)

    if _G.CupcakeSnowConnection then
        pcall(function() _G.CupcakeSnowConnection:Disconnect() end)
        _G.CupcakeSnowConnection = nil
    end

    CupStore.clearGuiConns()
    if cameraViewportConn then
        pcall(function() cameraViewportConn:Disconnect() end)
        cameraViewportConn = nil
    end
    if cameraChangedConn then
        pcall(function() cameraChangedConn:Disconnect() end)
        cameraChangedConn = nil
    end
    if guiCharacterConn then
        pcall(function() guiCharacterConn:Disconnect() end)
        guiCharacterConn = nil
    end

    local oldGui = pg:FindFirstChild("CupcakeGui")

    local refreshGrid, showToast, openModal, closeModal, openOptionsMenu
    local resetDeleteConfirm
    local setModalTab, copyPlayerAvatar, populatePlayerList
    local selectTab

    local sg = Instance.new("ScreenGui")
    sg.Name = "CupcakeGui"
    sg.ResetOnSpawn = false
    sg.IgnoreGuiInset = true
    sg.DisplayOrder = 2147483647
    sg.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    sg:SetAttribute("CupcakeOwned", true)

    local backdrop = Instance.new("Frame")
    backdrop.Name = "Backdrop"
    backdrop.Size = UDim2.new(1, 0, 1, 0)
    backdrop.BackgroundColor3 = M3.Backdrop
    backdrop.BackgroundTransparency = 1
    backdrop.BorderSizePixel = 0
    backdrop.ZIndex = 0
    backdrop.Visible = false
    backdrop.Parent = sg
    local backdropGrad = Instance.new("UIGradient")
    backdropGrad.Rotation = 90
    backdropGrad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, M3.BackdropTop),
        ColorSequenceKeypoint.new(1, M3.BackdropBot),
    })
    backdropGrad.Parent = backdrop

    local mf = Instance.new("Frame")
    mf.Name = "MainWindow"
    mf.AnchorPoint = Vector2.new(0.5, 0.5)
    mf.Size = UDim2.new(0, 520, 0, 400)
    mf.Position = UDim2.new(0.5, 0, 0.5, 0)
    mf.BackgroundColor3 = M3.Surface
    mf.BackgroundTransparency = 0.03
    mf.BorderSizePixel = 0
    mf.Visible = isGuiOpen
    mf.ZIndex = 2
    mf.Parent = sg
    corner(16, mf)
    stroke(M3.GlassLine, 1, mf, 0.72)

    -- Picture background. It sits under the cream wash so the bunny stays soft
    -- enough that labels and cards keep their contrast.
    local bgImage = Instance.new("ImageLabel")
    bgImage.Name = "BackgroundPicture"
    bgImage.Size = UDim2.new(1, 0, 1, 0)
    bgImage.BackgroundTransparency = 1
    bgImage.BorderSizePixel = 0
    bgImage.ScaleType = Enum.ScaleType.Crop
    bgImage.ImageTransparency = 0.15
    bgImage.ZIndex = 0
    bgImage.Parent = mf
    corner(16, bgImage)
    cupApplyBackground(bgImage)

    local panelBg = Instance.new("Frame")
    panelBg.Name = "PanelBackground"
    panelBg.Size = UDim2.new(1, 0, 1, 0)
    panelBg.BackgroundColor3 = M3.Background
    panelBg.BackgroundTransparency = 0.35
    panelBg.BorderSizePixel = 0
    panelBg.ZIndex = 1
    panelBg.Parent = mf
    corner(16, panelBg)
    local panelBgGrad = Instance.new("UIGradient")
    panelBgGrad.Rotation = 135
    panelBgGrad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, M3.GlassGradientTop),
        ColorSequenceKeypoint.new(0.55, M3.GlassTint),
        ColorSequenceKeypoint.new(1, M3.GlassGradientBot),
    })
    panelBgGrad.Parent = panelBg

    -- Soft pink petals scattered behind the cards for extra cuteness.
    for _, petal in ipairs({
        {0.08, 0.12, 74, 0.86}, {0.88, 0.22, 46, 0.9}, {0.16, 0.82, 58, 0.88},
        {0.72, 0.74, 90, 0.9}, {0.45, 0.06, 34, 0.92}, {0.94, 0.58, 30, 0.9},
    }) do
        local dot = Instance.new("Frame")
        dot.Name = "Petal"
        dot.AnchorPoint = Vector2.new(0.5, 0.5)
        dot.Size = UDim2.new(0, petal[3], 0, petal[3] * 0.62)
        dot.Position = UDim2.new(petal[1], 0, petal[2], 0)
        dot.Rotation = petal[1] * 90
        dot.BackgroundColor3 = M3.Petal
        dot.BackgroundTransparency = petal[4]
        dot.BorderSizePixel = 0
        dot.ZIndex = 1
        dot.Parent = mf
        corner(math.ceil(petal[3] * 0.5), dot)
    end

    local clickSound = Instance.new("Sound")
    clickSound.SoundId = "rbxassetid://178104975"
    clickSound.Volume = 0.6
    clickSound.Parent = sg

    local function playClick()
        pcall(function()
            clickSound.PlaybackSpeed = 0.9 + math.random() * 0.25
            clickSound:Play()
        end)
    end

    local function hookClicks(g)
        for _, obj in pairs(g:GetDescendants()) do
            if obj:IsA("GuiButton") and obj.Name ~= "Blocker" then
                obj.MouseButton1Click:Connect(function()
                    playClick()
                end)
            end
        end
    end

    local uiScale = Instance.new("UIScale")
    uiScale.Name = "ResponsiveScale"
    uiScale.Scale = getUiScale()
    uiScale.Parent = mf

    local function refreshScale()
        if scriptUnloaded or not uiScale.Parent then return end
        uiScale.Scale = getUiScale()
        task.defer(function()
            if scriptUnloaded or not sg.Parent then return end
            local cam = workspace.CurrentCamera
            if not cam then return end
            local vp = cam.ViewportSize
            local size = mf.AbsoluteSize
            if size.X <= 0 or size.Y <= 0 then return end
            local pos = mf.AbsolutePosition
            local maxX = math.max(vp.X - size.X, 0)
            local maxY = math.max(vp.Y - size.Y, 0)
            local x = math.clamp(pos.X, 0, maxX)
            local y = math.clamp(pos.Y, 0, maxY)
            if x ~= pos.X or y ~= pos.Y then
                mf.Position = UDim2.fromOffset(x + size.X * 0.5, y + size.Y * 0.5)
            end
        end)
    end
    local function bindCamera()
        if scriptUnloaded then return end
        local cam = workspace.CurrentCamera
        if cameraViewportConn then
            pcall(function() cameraViewportConn:Disconnect() end)
            cameraViewportConn = nil
        end
        if cam then
            cameraViewportConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(refreshScale)
        end
        refreshScale()
    end
    bindCamera()
    cameraChangedConn = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)

    local circleGui

    do
    local oldCircleGui = pg:FindFirstChild("CupcakeCircleGui")
    if oldCircleGui then oldCircleGui:Destroy() end

    circleGui = Instance.new("ScreenGui")
    circleGui.Name = "CupcakeCircleGui"
    circleGui.ResetOnSpawn = false
    circleGui.IgnoreGuiInset = true
    circleGui.DisplayOrder = 2147483646
    circleGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    circleGui:SetAttribute("CupcakeOwned", true)
    circleGui.Enabled = false
    circleGui.Parent = pg
    circleGuiRef = circleGui

    local circleBtn = Instance.new("TextButton")
    circleBtn.Name = "CircleToggleBtn"
    circleBtn.Size = UDim2.new(0, 42, 0, 42)
    local savedPos = settings.circleBtnPos or {X = 1, Y = 1, OffsetX = -54, OffsetY = -54}
    local posXScale = tonumber(savedPos.X) or 1
    local posYScale = tonumber(savedPos.Y) or 1
    local posXOffset = tonumber(savedPos.OffsetX) or -54
    local posYOffset = tonumber(savedPos.OffsetY) or -54
    if UserInputService.TouchEnabled and posXScale == 1 and posYScale == 1 and posYOffset < -20 then
        -- The old bottom-right default sits under Roblox's mobile jump button,
        -- so the floating open button looked like it was missing.
        posYScale = 0.5
        posYOffset = -21
    end
    circleBtn.Position = UDim2.new(posXScale, posXOffset, posYScale, posYOffset)
    circleBtn.BackgroundColor3 = M3.SurfaceHigh
    circleBtn.BackgroundTransparency = 0
    circleBtn.BorderSizePixel = 0
    circleBtn.Text = "C"
    circleBtn.TextColor3 = M3.OnSurface
    circleBtn.TextSize = 17
    circleBtn.Font = Enum.Font.GothamBold
    circleBtn.AutoButtonColor = false
    circleBtn.ZIndex = 10
    circleBtn.Parent = circleGui
    local circleCorner = Instance.new("UICorner")
    circleCorner.CornerRadius = UDim.new(1, 0)
    circleCorner.Parent = circleBtn
    local circleStroke = stroke(M3.GlassLine, 1, circleBtn, 0.82)

    if _G.CupcakeCircleViewportConn then
        pcall(function() _G.CupcakeCircleViewportConn:Disconnect() end)
        _G.CupcakeCircleViewportConn = nil
    end
    local circleCam = workspace.CurrentCamera
    if circleCam then
        _G.CupcakeCircleViewportConn = circleCam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
            if not scriptUnloaded and circleGuiRef and circleGuiRef.Enabled then
                clampCirclePosition()
            end
        end)
    end

    local circleDragging = false
    local circleDragStart, circleBtnStartPos
    local circleDragDist = 0

    circleBtn.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            circleDragging = true
            circleDragDist = 0
            circleDragStart = input.Position
            circleBtnStartPos = circleBtn.Position
        end
    end)
    CupStore.trackGuiConn(UserInputService.InputChanged:Connect(function(input)
        if scriptUnloaded then return end
        if circleDragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - circleDragStart
            circleDragDist = math.abs(delta.X) + math.abs(delta.Y)
            local vp = workspace.CurrentCamera.ViewportSize
            local newX = math.clamp(circleBtnStartPos.X.Offset + delta.X, 4, vp.X - 46)
            local newY = math.clamp(circleBtnStartPos.Y.Offset + delta.Y, 4, vp.Y - 46)
            circleBtn.Position = UDim2.new(0, newX, 0, newY)
        end
    end))
    CupStore.trackGuiConn(UserInputService.InputEnded:Connect(function(input)
        if scriptUnloaded then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            if circleDragging then
                circleDragging = false
                settings.circleBtnPos = {
                    X = 0, Y = 0,
                    OffsetX = circleBtn.Position.X.Offset,
                    OffsetY = circleBtn.Position.Y.Offset,
                }
                saveSettings()
                if circleDragDist < 10 then
                    toggleGui()
                end
            end
        end
    end))

    circleBtn.MouseEnter:Connect(function()
        if not circleDragging then
            tween(circleBtn, {Size = UDim2.new(0, 46, 0, 46)}, 0.12)
            tween(circleStroke, {Transparency = 0.55}, 0.12)
        end
    end)
    circleBtn.MouseLeave:Connect(function()
        tween(circleBtn, {Size = UDim2.new(0, 42, 0, 42)}, 0.12)
        tween(circleStroke, {Transparency = 0.85}, 0.12)
    end)
    end

    do
    local oldSnow = pg:FindFirstChild("CupcakeSnowGui")
    if oldSnow then oldSnow:Destroy() end

    local snowLayer = Instance.new("Frame")
    snowLayer.Name = "SnowLayer"
    snowLayer.Size = UDim2.new(1, 0, 1, 0)
    snowLayer.BackgroundTransparency = 1
    snowLayer.BorderSizePixel = 0
    snowLayer.ZIndex = 1
    snowLayer.Visible = false
    snowLayer.Parent = sg

    local flakes = {}
    local snowConn = nil
    local snowAccum = 0

    for i = 1, 64 do
        local f = Instance.new("Frame")
        f.Name = "Snowflake"
        f.AnchorPoint = Vector2.new(0.5, 0.5)
        f.Size = UDim2.new(0, 3, 0, 3)
        f.BackgroundColor3 = M3.Petal
        f.BackgroundTransparency = 0.2
        f.BorderSizePixel = 0
        f.Active = false
        f.ZIndex = 1
        f.Parent = snowLayer
        local c = Instance.new("UICorner")
        c.CornerRadius = UDim.new(1, 0)
        c.Parent = f
        flakes[i] = {
            frame = f,
            x = 0, y = 0,
            vx = 0, vy = 0,
            size = 3,
            drift = 0,
            driftSpeed = 1,
        }
    end

    local function resetFlake(fl, vp, spread)
        fl.size = math.random(2, 5)
        fl.frame.Size = UDim2.new(0, fl.size, 0, fl.size)
        fl.frame.BackgroundTransparency = 0.15 + math.random() * 0.35
        fl.x = math.random() * vp.X
        if spread then
            fl.y = math.random() * vp.Y - vp.Y * 0.15
        else
            fl.y = -math.random() * vp.Y * 0.35
        end
        fl.vx = (math.random() - 0.5) * 18
        fl.vy = math.random(35, 85)
        fl.drift = math.random() * math.pi * 2
        fl.driftSpeed = math.random(50, 120) / 100
        fl.frame.Position = UDim2.new(0, fl.x, 0, fl.y)
    end

    local function resetSnow()
        local cam = workspace.CurrentCamera
        if not cam then return end
        local vp = cam.ViewportSize
        for _, fl in ipairs(flakes) do
            resetFlake(fl, vp, true)
        end
    end

    startSnow = function()
        if not settings.snow then return end
        snowLayer.Visible = true
        resetSnow()
        snowAccum = 0
        if snowConn then return end
        snowConn = RunService.RenderStepped:Connect(function(dt)
            if not isGuiOpen or not settings.snow then
                snowAccum = 0
                return
            end
            snowAccum = snowAccum + math.min(dt or 0, 0.1)
            if snowAccum < 0.033 then return end
            local step = snowAccum
            snowAccum = 0
            local cam = workspace.CurrentCamera
            if not cam then return end
            local vp = cam.ViewportSize
            for _, fl in ipairs(flakes) do
                fl.drift = fl.drift + fl.driftSpeed * step
                fl.x = fl.x + (fl.vx + math.sin(fl.drift) * 14) * step
                fl.y = fl.y + fl.vy * step
                if fl.x < -10 then
                    fl.x = vp.X + 10
                elseif fl.x > vp.X + 10 then
                    fl.x = -10
                end
                if fl.y > vp.Y + 20 then
                    resetFlake(fl, vp, false)
                end
                fl.frame.Position = UDim2.new(0, fl.x, 0, fl.y)
            end
        end)
        _G.CupcakeSnowConnection = snowConn
    end

    stopSnow = function()
        snowLayer.Visible = false
        snowAccum = 0
        if snowConn then
            snowConn:Disconnect()
            snowConn = nil
        end
        _G.CupcakeSnowConnection = nil
    end
    end

    local titleBar, segButtons, segIndicator

    do

    titleBar = Instance.new("Frame")
    titleBar.Name = "TitleBar"
    titleBar.Size = UDim2.new(1, 0, 0, 48)
    titleBar.BackgroundTransparency = 1
    titleBar.ZIndex = 3
    titleBar.Parent = mf

    gradientLine(titleBar, UDim2.new(1, -36, 0, 2), UDim2.new(0, 18, 0, 46), 4, 1.6, 0)

    local resetBtn = Instance.new("TextButton")
    resetBtn.Name = "ResetBtn"
    resetBtn.Size = UDim2.new(0, 28, 0, 28)
    resetBtn.Position = UDim2.new(0, 10, 0, 10)
    resetBtn.BackgroundColor3 = M3.SurfaceHighest
    resetBtn.BackgroundTransparency = 1
    resetBtn.BorderSizePixel = 0
    resetBtn.Text = ""
    resetBtn.AutoButtonColor = false
    resetBtn.ZIndex = 4
    resetBtn.Parent = titleBar
    corner(14, resetBtn)

    local resetIcon = Instance.new("Frame")
    resetIcon.Name = "ResetIcon"
    resetIcon.AnchorPoint = Vector2.new(0.5, 0.5)
    resetIcon.Size = UDim2.new(0, 20, 0, 20)
    resetIcon.Position = UDim2.new(0.5, 0, 0.5, 0)
    resetIcon.BackgroundTransparency = 1
    resetIcon.ZIndex = 5
    resetIcon.Parent = resetBtn

    local iconPieces = {}
    local function iconPiece(cx, cy, w, h, rot)
        local f = Instance.new("Frame")
        f.AnchorPoint = Vector2.new(0.5, 0.5)
        f.Size = UDim2.new(0, w, 0, h)
        f.Position = UDim2.new(0, cx, 0, cy)
        f.Rotation = rot or 0
        f.BackgroundColor3 = M3.Accent
        f.BorderSizePixel = 0
        f.ZIndex = 5
        f.Parent = resetIcon
        corner(math.ceil(math.min(w, h) / 2), f)
        table.insert(iconPieces, f)
        return f
    end

    do
        local cx, cy, radius = 10, 10, 7

        local phi = -10
        while phi <= 280 do
            local r = math.rad(phi)
            iconPiece(cx + radius * math.cos(r), cy + radius * math.sin(r), 2.6, 2.6)
            phi = phi + 10
        end

        local endAngle = math.rad(280)
        local tipX = cx + radius * math.cos(endAngle) + 2.5 * math.cos(endAngle + math.pi / 2)
        local tipY = cy + radius * math.sin(endAngle) + 2.5 * math.sin(endAngle + math.pi / 2)
        local tangent = 280 + 90
        local armLen = 5.5
        for _, off in ipairs({140, -140}) do
            local a = math.rad(tangent + off)
            local mx = tipX + math.cos(a) * armLen / 2
            local my = tipY + math.sin(a) * armLen / 2
            iconPiece(mx, my, armLen, 2.2, tangent + off)
        end
    end

    local function tintIcon(color, time)
        for _, f in ipairs(iconPieces) do
            tween(f, {BackgroundColor3 = color}, time or 0.12)
        end
    end

    local resetHover = false
    resetBtn.MouseEnter:Connect(function()
        tween(resetBtn, {BackgroundTransparency = 0.25}, 0.12)
        tintIcon(M3.OnSurface)
        if resetHover then return end
        resetHover = true
        task.spawn(function()
            while resetHover and resetIcon.Parent do
                local dt = task.wait()
                resetIcon.Rotation = (resetIcon.Rotation + dt * 360) % 360
            end
        end)
    end)
    resetBtn.MouseLeave:Connect(function()
        resetHover = false
        tween(resetBtn, {BackgroundTransparency = 1}, 0.15)
        tintIcon(M3.Accent, 0.15)
        local rot = resetIcon.Rotation
        if rot > 180 then rot = rot - 360 end
        resetIcon.Rotation = rot
        tween(resetIcon, {Rotation = 0}, 0.25)
    end)
    resetBtn.MouseButton1Click:Connect(function()
        if resettingAvatar then return end
        tintIcon(M3.Success, 0.1)
        task.spawn(function()
            resetToOriginal()
            task.wait(0.2)
            tintIcon(resetHover and M3.OnSurface or M3.Accent, 0.3)
        end)
    end)

    local titleLabel = Instance.new("TextLabel")
    titleLabel.Name = "TitleLabel"
    titleLabel.Size = UDim2.new(0, 140, 1, 0)
    titleLabel.Position = UDim2.new(0, 44, 0, 0)
    titleLabel.BackgroundTransparency = 1
    titleLabel.Text = "Cupcake"
    titleLabel.TextColor3 = M3.OnSurface
    titleLabel.TextSize = 16
    titleLabel.Font = Enum.Font.GothamBold
    titleLabel.TextXAlignment = Enum.TextXAlignment.Left
    titleLabel.ZIndex = 4
    titleLabel.Parent = titleBar

    local closeBtn = Instance.new("TextButton")
    closeBtn.Name = "CloseBtn"
    closeBtn.Size = UDim2.new(0, 28, 0, 28)
    closeBtn.Position = UDim2.new(1, -40, 0, 10)
    closeBtn.BackgroundColor3 = M3.SurfaceHighest
    closeBtn.BackgroundTransparency = 1
    closeBtn.BorderSizePixel = 0
    closeBtn.Text = "×"
    closeBtn.TextColor3 = M3.OnSurfaceVariant
    closeBtn.TextSize = 17
    closeBtn.Font = Enum.Font.GothamBold
    closeBtn.AutoButtonColor = false
    closeBtn.ZIndex = 4
    closeBtn.Parent = titleBar
    corner(14, closeBtn)
    closeBtn.MouseEnter:Connect(function()
        tween(closeBtn, {BackgroundTransparency = 0.25, TextColor3 = M3.OnSurface}, 0.12)
    end)
    closeBtn.MouseLeave:Connect(function()
        tween(closeBtn, {BackgroundTransparency = 1, TextColor3 = M3.OnSurfaceVariant}, 0.12)
    end)
    closeBtn.MouseButton1Click:Connect(function()
        toggleGui()
    end)

    local catalogBtn = Instance.new("TextButton")
    catalogBtn.Name = "CatalogBtn"
    catalogBtn.Size = UDim2.new(0, 28, 0, 28)
    catalogBtn.Position = UDim2.new(1, -76, 0, 10)
    catalogBtn.BackgroundColor3 = M3.SurfaceHighest
    catalogBtn.BackgroundTransparency = 1
    catalogBtn.BorderSizePixel = 0
    catalogBtn.Text = ""
    catalogBtn.AutoButtonColor = false
    catalogBtn.ZIndex = 4
    catalogBtn.Parent = titleBar
    corner(8, catalogBtn)

    local catalogIcon = Instance.new("ImageLabel")
    catalogIcon.Name = "CatalogIcon"
    catalogIcon.Size = UDim2.new(1, -6, 1, -6)
    catalogIcon.Position = UDim2.new(0, 3, 0, 3)
    catalogIcon.BackgroundTransparency = 1
    catalogIcon.Image = "rbxthumb://type=GameIcon&id=2711375305&w=150&h=150"
    catalogIcon.ZIndex = 5
    catalogIcon.Parent = catalogBtn
    corner(7, catalogIcon)

    local catalogSpinning = false
    catalogBtn.MouseEnter:Connect(function()
        tween(catalogBtn, {BackgroundTransparency = 0.25}, 0.12)
        if catalogSpinning then return end
        catalogSpinning = true
        task.spawn(function()
            while catalogSpinning and catalogIcon.Parent do
                catalogIcon.Rotation = (catalogIcon.Rotation + 6) % 360
                task.wait()
            end
        end)
    end)
    catalogBtn.MouseLeave:Connect(function()
        catalogSpinning = false
        tween(catalogBtn, {BackgroundTransparency = 1}, 0.15)
        tween(catalogIcon, {Rotation = 0}, 0.2)
    end)

    local joinBox = Instance.new("Frame")
    joinBox.Name = "JoinBox"
    joinBox.Size = UDim2.new(0, 280, 0, 176)
    joinBox.Position = UDim2.new(0.5, -140, 0.5, -88)
    joinBox.BackgroundColor3 = M3.Surface
    joinBox.BackgroundTransparency = 0.4
    joinBox.BorderSizePixel = 0
    joinBox.Visible = false
    joinBox.ZIndex = 300
    joinBox.Parent = mf
    corner(14, joinBox)
    stroke(M3.GlassLine, 1, joinBox, 0.86)
    frost(joinBox, 14)

    local joinIcon = Instance.new("ImageLabel")
    joinIcon.Name = "JoinIcon"
    joinIcon.Size = UDim2.new(0, 44, 0, 44)
    joinIcon.Position = UDim2.new(0, 16, 0, 14)
    joinIcon.BackgroundTransparency = 1
    joinIcon.Image = "rbxthumb://type=GameIcon&id=2711375305&w=150&h=150"
    joinIcon.ZIndex = 301
    joinIcon.Parent = joinBox
    corner(12, joinIcon)

    local joinTitle = Instance.new("TextLabel")
    joinTitle.Name = "JoinTitle"
    joinTitle.Size = UDim2.new(1, -88, 0, 24)
    joinTitle.Position = UDim2.new(0, 72, 0, 14)
    joinTitle.BackgroundTransparency = 1
    joinTitle.Text = "Visit Catalog Avatar?"
    joinTitle.TextColor3 = M3.OnSurface
    joinTitle.TextSize = 15
    joinTitle.Font = Enum.Font.GothamBold
    joinTitle.TextXAlignment = Enum.TextXAlignment.Center
    joinTitle.ZIndex = 301
    joinTitle.Parent = joinBox

    local joinSub = Instance.new("TextLabel")
    joinSub.Name = "JoinSub"
    joinSub.Size = UDim2.new(1, -88, 0, 34)
    joinSub.Position = UDim2.new(0, 72, 0, 40)
    joinSub.BackgroundTransparency = 1
    joinSub.Text = "We'll teleport you there. Your saves come with you."
    joinSub.TextWrapped = true
    joinSub.TextColor3 = M3.OnSurfaceVariant
    joinSub.TextSize = 12
    joinSub.Font = Enum.Font.Gotham
    joinSub.TextXAlignment = Enum.TextXAlignment.Center
    joinSub.ZIndex = 301
    joinSub.Parent = joinBox

    local joinYes = Instance.new("TextButton")
    joinYes.Name = "JoinYes"
    joinYes.Size = UDim2.new(0, 104, 0, 38)
    joinYes.Position = UDim2.new(0, 18, 1, -52)
    joinYes.BackgroundColor3 = M3.Primary
    joinYes.BorderSizePixel = 0
    joinYes.Text = "Let's go"
    joinYes.TextColor3 = M3.OnPrimary
    joinYes.TextSize = 13
    joinYes.Font = Enum.Font.GothamBold
    joinYes.AutoButtonColor = false
    joinYes.ZIndex = 301
    joinYes.Parent = joinBox
    corner(10, joinYes)
    stroke(M3.Primary, 1, joinYes, 0.6)

    local joinNo = Instance.new("TextButton")
    joinNo.Name = "JoinNo"
    joinNo.Size = UDim2.new(0, 104, 0, 38)
    joinNo.Position = UDim2.new(1, -122, 1, -52)
    joinNo.BackgroundColor3 = M3.SurfaceHigh
    joinNo.BorderSizePixel = 0
    joinNo.Text = "Stay"
    joinNo.TextColor3 = M3.OnSurface
    joinNo.TextSize = 13
    joinNo.Font = Enum.Font.GothamBold
    joinNo.AutoButtonColor = false
    joinNo.ZIndex = 301
    joinNo.Parent = joinBox
    corner(10, joinNo)
    stroke(M3.GlassLine, 1, joinNo, 0.9)

    joinYes.MouseEnter:Connect(function() tween(joinYes, {BackgroundColor3 = M3.PrimaryHover}, 0.1) end)
    joinYes.MouseLeave:Connect(function() tween(joinYes, {BackgroundColor3 = M3.Primary}, 0.15) end)
    joinNo.MouseEnter:Connect(function() tween(joinNo, {BackgroundColor3 = M3.SurfaceHighest}, 0.1) end)
    joinNo.MouseLeave:Connect(function() tween(joinNo, {BackgroundColor3 = M3.SurfaceHigh}, 0.15) end)
    joinYes.MouseButton1Click:Connect(function()
        joinBox.Visible = false
        teleportToCatalog()
    end)
    joinNo.MouseButton1Click:Connect(function()
        joinBox.Visible = false
    end)
    catalogBtn.MouseButton1Click:Connect(function()
        joinBox.Visible = true
    end)

    local segControl = Instance.new("Frame")
    segControl.Name = "SegmentedControl"
    segControl.Size = UDim2.new(0, 200, 0, 34)
    segControl.Position = UDim2.new(0, 150, 0, 7)
    segControl.BackgroundColor3 = M3.Background
    segControl.BackgroundTransparency = 0.55
    segControl.BorderSizePixel = 0
    segControl.ZIndex = 3
    segControl.Parent = titleBar
    corner(10, segControl)
    stroke(M3.GlassLine, 1, segControl, 0.9)
    frost(segControl, 10)

    segButtons = {}
    segIndicator = Instance.new("Frame")
    segIndicator.Name = "Indicator"
    segIndicator.Size = UDim2.new(0.5, -6, 1, -6)
    segIndicator.Position = UDim2.new(0, 3, 0, 3)
    segIndicator.BackgroundColor3 = M3.Primary
    segIndicator.BorderSizePixel = 0
    segIndicator.ZIndex = 4
    segIndicator.Parent = segControl
    corner(8, segIndicator)
    animateGradient(
        segIndicator,
        {
            ColorSequenceKeypoint.new(0, M3.PrimaryHover),
            ColorSequenceKeypoint.new(0.5, M3.Primary),
            ColorSequenceKeypoint.new(1, M3.PrimaryHover),
        },
        nil,
        1.1,
        1.7
    )

    local function makeSeg(label, index)
        local btn = Instance.new("TextButton")
        btn.Name = "Seg_" .. label
        btn.Size = UDim2.new(0.5, 0, 1, 0)
        btn.Position = UDim2.new(index / 2, 0, 0, 0)
        btn.BackgroundTransparency = 1
        btn.Text = label
        btn.TextColor3 = index == 0 and M3.OnPrimary or M3.OnSurfaceVariant
        btn.TextSize = 12
        btn.Font = Enum.Font.GothamBold
        btn.AutoButtonColor = false
        btn.ZIndex = 5
        btn.Parent = segControl

        btn.MouseButton1Click:Connect(function()
            selectTab(label:lower(), index)
        end)
        segButtons[index + 1] = btn
        return btn
    end

    makeSeg("Avatars", 0)
    makeSeg("Settings", 1)
    end

    local contentArea = Instance.new("Frame")
    contentArea.Name = "ContentArea"
    contentArea.Size = UDim2.new(1, -24, 1, -68)
    contentArea.Position = UDim2.new(0, 12, 0, 56)
    contentArea.BackgroundTransparency = 1
    contentArea.ClipsDescendants = true
    contentArea.ZIndex = 2
    contentArea.Parent = mf

    local avatarsPage = Instance.new("Frame")
    avatarsPage.Name = "AvatarsPage"
    avatarsPage.Size = UDim2.new(1, 0, 1, 0)
    avatarsPage.BackgroundTransparency = 1
    avatarsPage.ZIndex = 2
    avatarsPage.Parent = contentArea

    local settingsPage = Instance.new("ScrollingFrame")
    settingsPage.Name = "SettingsPage"
    settingsPage.Size = UDim2.new(1, 0, 1, 0)
    settingsPage.BackgroundTransparency = 1
    settingsPage.BorderSizePixel = 0
    settingsPage.ScrollBarThickness = 3
    settingsPage.ScrollBarImageColor3 = M3.Accent
    settingsPage.ScrollBarImageTransparency = 0.3
    settingsPage.CanvasSize = UDim2.new(0, 0, 0, 1032)
    settingsPage.ScrollingDirection = Enum.ScrollingDirection.Y
    settingsPage.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
    settingsPage.Visible = false
    settingsPage.ZIndex = 2
    settingsPage.Parent = contentArea
    settingsPage:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
        cupcakeSettingsScroll = settingsPage.CanvasPosition.Y
    end)

    local grid = Instance.new("ScrollingFrame")
    grid.Name = "Grid"
    grid.Size = UDim2.new(1, 0, 1, -40)
    grid.Position = UDim2.new(0, 0, 0, 40)
    grid.BackgroundTransparency = 1
    grid.BorderSizePixel = 0
    grid.ScrollBarThickness = 3
    grid.ScrollBarImageColor3 = M3.Accent
    grid.ScrollBarImageTransparency = 0.3
    grid.CanvasSize = UDim2.new(0, 0, 0, 0)
    grid.AutomaticCanvasSize = Enum.AutomaticSize.Y
    grid.ScrollingDirection = Enum.ScrollingDirection.Y
    grid.ElasticBehavior = Enum.ElasticBehavior.WhenScrollable
    grid.ZIndex = 2
    grid.Parent = avatarsPage

    local gridLayout = Instance.new("UIListLayout")
    gridLayout.Padding = UDim.new(0, 8)
    gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
    gridLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
    gridLayout.Parent = grid

    local gridPad = Instance.new("UIPadding")
    gridPad.PaddingTop = UDim.new(0, 4)
    gridPad.PaddingBottom = UDim.new(0, 4)
    gridPad.Parent = grid

    do
        local searchBar = Instance.new("Frame")
        searchBar.Name = "SearchBar"
        searchBar.Size = UDim2.new(1, -8, 0, 32)
        searchBar.Position = UDim2.new(0, 4, 0, 2)
        searchBar.BackgroundColor3 = M3.Surface
        searchBar.BackgroundTransparency = 0.55
        searchBar.BorderSizePixel = 0
        searchBar.ZIndex = 3
        searchBar.Parent = avatarsPage
        corner(10, searchBar)
        local searchStroke = stroke(M3.GlassLine, 1, searchBar, 0.85)
        frost(searchBar, 10)

        local searchInput = Instance.new("TextBox")
        searchInput.Name = "SearchInput"
        searchInput.Size = UDim2.new(1, -36, 1, 0)
        searchInput.Position = UDim2.new(0, 12, 0, 0)
        searchInput.BackgroundTransparency = 1
        searchInput.Text = _G.CupcakeSearchQuery or ""
        searchInput.PlaceholderText = "Search saved fits..."
        searchInput.PlaceholderColor3 = M3.OnSurfaceFaint
        searchInput.TextColor3 = M3.OnSurface
        searchInput.TextSize = 12
        searchInput.Font = Enum.Font.Gotham
        searchInput.TextXAlignment = Enum.TextXAlignment.Left
        searchInput.ClearTextOnFocus = false
        searchInput.ZIndex = 4
        searchInput.Parent = searchBar

        local clearBtn = Instance.new("TextButton")
        clearBtn.Name = "ClearSearch"
        clearBtn.Size = UDim2.new(0, 24, 0, 24)
        clearBtn.Position = UDim2.new(1, -28, 0.5, -12)
        clearBtn.BackgroundTransparency = 1
        clearBtn.Text = "×"
        clearBtn.TextColor3 = M3.OnSurfaceVariant
        clearBtn.TextSize = 15
        clearBtn.Font = Enum.Font.GothamBold
        clearBtn.AutoButtonColor = false
        clearBtn.Visible = searchInput.Text ~= ""
        clearBtn.ZIndex = 4
        clearBtn.Parent = searchBar

        local function filterCards()
            local q = (searchInput.Text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
            _G.CupcakeSearchQuery = searchInput.Text or ""
            clearBtn.Visible = q ~= ""
            for _, child in ipairs(grid:GetChildren()) do
                if child:IsA("Frame") and child.Name:sub(1, 11) == "AvatarCard_" then
                    local fitName = child.Name:sub(12):lower()
                    child.Visible = (q == "") or (fitName:find(q, 1, true) ~= nil)
                end
            end
        end
        CupStore._filterGrid = filterCards

        searchInput.Focused:Connect(function()
            tween(searchStroke, {Color = M3.Accent, Transparency = 0.2}, 0.1)
        end)
        searchInput.FocusLost:Connect(function()
            tween(searchStroke, {Color = M3.GlassLine, Transparency = 0.85}, 0.15)
        end)
        searchInput:GetPropertyChangedSignal("Text"):Connect(filterCards)
        clearBtn.MouseButton1Click:Connect(function()
            searchInput.Text = ""
            filterCards()
        end)
    end

    local closeAutoloadPopup = function() end

    selectTab = function(page, index, instant)
        closeAutoloadPopup()
        cupcakeActiveTab = page
        local showAvatars = page == "avatars"
        local incoming = showAvatars and avatarsPage or settingsPage
        avatarsPage.Visible = showAvatars
        settingsPage.Visible = not showAvatars
        if showAvatars then
            task.delay(0.03, function()
                if avatarsPage.Visible then pokeFitPreviews(avatarsPage) end
            end)
        else
            settingsPage.CanvasPosition = Vector2.new(0, cupcakeSettingsScroll)
        end
        incoming.Position = UDim2.new(0, 0, 0, 0)
        if not instant then
            incoming.Position = UDim2.new(0, showAvatars and -10 or 10, 0, 0)
            tween(incoming, {Position = UDim2.new(0, 0, 0, 0)}, 0.2, Enum.EasingStyle.Quart)
        end
        local pos = UDim2.new(index * 0.5, 3, 0, 3)
        if instant then
            segIndicator.Position = pos
        else
            tween(segIndicator, {Position = pos}, 0.22, Enum.EasingStyle.Quart)
        end
        for i, btn in pairs(segButtons) do
            local active = ((i == 1 and page == "avatars") or (i == 2 and page == "settings"))
            btn.TextColor3 = active and M3.OnPrimary or M3.OnSurfaceVariant
        end
    end

    local function makeAutoloadRow(rowName, title, hintText, y)
        local row = Instance.new("Frame")
        row.Name = rowName
        row.Size = UDim2.new(1, -8, 0, 48)
        row.Position = UDim2.new(0, 4, 0, y)
        row.BackgroundColor3 = M3.Surface
        row.BackgroundTransparency = 0.55
        row.BorderSizePixel = 0
        row.ZIndex = 2
        row.Parent = settingsPage
        corner(12, row)
        stroke(M3.GlassLine, 1, row, 0.9)
        frost(row, 12)

        local label = Instance.new("TextLabel")
        label.Name = "Label"
        label.Size = UDim2.new(1, -210, 0, 16)
        label.Position = UDim2.new(0, 14, 0, 7)
        label.BackgroundTransparency = 1
        label.Text = title
        label.TextColor3 = M3.OnSurface
        label.TextSize = 13
        label.Font = Enum.Font.GothamMedium
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.ZIndex = 3
        label.Parent = row

        local hint = Instance.new("TextLabel")
        hint.Name = "Hint"
        hint.Size = UDim2.new(1, -210, 0, 14)
        hint.Position = UDim2.new(0, 14, 0, 25)
        hint.BackgroundTransparency = 1
        hint.Text = hintText
        hint.TextColor3 = M3.OnSurfaceFaint
        hint.TextSize = 10
        hint.Font = Enum.Font.Gotham
        hint.TextXAlignment = Enum.TextXAlignment.Left
        hint.ZIndex = 3
        hint.Parent = row

        local btn = Instance.new("TextButton")
        btn.Name = "AutoloadBtn"
        btn.Size = UDim2.new(0, 160, 0, 28)
        btn.Position = UDim2.new(1, -174, 0.5, -14)
        btn.BackgroundColor3 = M3.Background
        btn.BackgroundTransparency = 0.3
        btn.BorderSizePixel = 0
        btn.Text = "None"
        btn.TextColor3 = M3.OnSurface
        btn.TextSize = 11
        btn.Font = Enum.Font.GothamBold
        btn.TextTruncate = Enum.TextTruncate.AtEnd
        btn.AutoButtonColor = false
        btn.ZIndex = 10
        btn.Parent = row
        corner(8, btn)
        local btnStroke = stroke(M3.GlassLine, 1, btn, 0.85)
        btn.MouseEnter:Connect(function() tween(btnStroke, {Transparency = 0.5}, 0.1) end)
        btn.MouseLeave:Connect(function() tween(btnStroke, {Transparency = 0.85}, 0.15) end)
        return btn, hint
    end

    local autoloadBtn, autoloadHint = makeAutoloadRow("Row_AutoloadR15", "R15 autoload", "Loads this fit on R15 characters", 6)
    local autoloadR6Btn, autoloadR6Hint = makeAutoloadRow("Row_AutoloadR6", "R6 autoload", "Uses the R15 fit by default", 60)

    local autoloadPopup = Instance.new("Frame")
    autoloadPopup.Name = "AutoloadPopup"
    autoloadPopup.Size = UDim2.new(0, 220, 0, 140)
    autoloadPopup.BackgroundColor3 = M3.Surface
    autoloadPopup.BackgroundTransparency = 0
    autoloadPopup.BorderSizePixel = 0
    autoloadPopup.Visible = false
    autoloadPopup.ZIndex = 250
    autoloadPopup.Parent = mf
    corner(12, autoloadPopup)
    stroke(M3.GlassLine, 1, autoloadPopup, 0.8)

    local autoloadBg = Instance.new("TextButton")
    autoloadBg.Name = "AutoloadBg"
    autoloadBg.Size = UDim2.new(1, 0, 1, 0)
    autoloadBg.BackgroundTransparency = 1
    autoloadBg.Text = ""
    autoloadBg.AutoButtonColor = false
    autoloadBg.Visible = false
    autoloadBg.ZIndex = 249
    autoloadBg.Parent = mf

    local autoloadScroll = Instance.new("ScrollingFrame")
    autoloadScroll.Name = "List"
    autoloadScroll.Size = UDim2.new(1, -8, 1, -8)
    autoloadScroll.Position = UDim2.new(0, 4, 0, 4)
    autoloadScroll.BackgroundTransparency = 1
    autoloadScroll.BorderSizePixel = 0
    autoloadScroll.ScrollBarThickness = 2
    autoloadScroll.ScrollBarImageColor3 = M3.Accent
    autoloadScroll.ScrollBarImageTransparency = 0.4
    autoloadScroll.CanvasSize = UDim2.new(0, 0, 0, 0)
    autoloadScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
    autoloadScroll.ScrollingDirection = Enum.ScrollingDirection.Y
    autoloadScroll.ZIndex = 251
    autoloadScroll.Parent = autoloadPopup

    local autoloadLayout = Instance.new("UIListLayout")
    autoloadLayout.Padding = UDim.new(0, 2)
    autoloadLayout.SortOrder = Enum.SortOrder.LayoutOrder
    autoloadLayout.Parent = autoloadScroll

    local autoloadSlot = "autoloadR15"

    local function refreshAutoloadLabel()
        local r15 = settings.autoloadR15
        if r15 == "" or not savedAvatars[r15] then r15 = "" end
        local r6 = settings.autoloadR6
        if r6 == "" or not savedAvatars[r6] then r6 = "" end
        if r15 ~= "" then
            autoloadBtn.Text = r15
            autoloadHint.Text = "Loads this fit on R15 characters"
        elseif r6 ~= "" then
            autoloadBtn.Text = "Same as R6"
            autoloadHint.Text = "Uses the R6 fit by default"
        else
            autoloadBtn.Text = "None"
            autoloadHint.Text = "No fit selected"
        end
        if r6 ~= "" then
            autoloadR6Btn.Text = r6
            autoloadR6Hint.Text = "Loads this fit on R6 characters"
        elseif r15 ~= "" then
            autoloadR6Btn.Text = "Same as R15"
            autoloadR6Hint.Text = "Uses the R15 fit by default"
        else
            autoloadR6Btn.Text = "None"
            autoloadR6Hint.Text = "No fit selected"
        end
    end
    refreshAutoloadLabel()

    closeAutoloadPopup = function()
        autoloadPopup.Visible = false
        autoloadBg.Visible = false
    end

    local function openAutoloadPopup()
        for _, child in pairs(autoloadScroll:GetChildren()) do
            if child:IsA("TextButton") then child:Destroy() end
        end

        local names = {}
        for name in pairs(savedAvatars) do
            table.insert(names, name)
        end
        table.sort(names, function(a, b) return a:lower() < b:lower() end)

        local function addOption(label, value, order)
            local btn = Instance.new("TextButton")
            btn.Name = "Autoload_" .. label
            btn.Size = UDim2.new(1, -4, 0, 28)
            btn.BackgroundColor3 = M3.SurfaceHighest
            btn.BackgroundTransparency = 1
            btn.Text = label
            btn.TextColor3 = settings[autoloadSlot] == value and M3.Accent or M3.OnSurface
            btn.TextSize = 11
            btn.Font = Enum.Font.GothamMedium
            btn.TextXAlignment = Enum.TextXAlignment.Left
            btn.TextTruncate = Enum.TextTruncate.AtEnd
            btn.AutoButtonColor = false
            btn.ZIndex = 252
            btn.LayoutOrder = order
            btn.Parent = autoloadScroll
            corner(7, btn)
            local pad = Instance.new("UIPadding")
            pad.PaddingLeft = UDim.new(0, 10)
            pad.PaddingRight = UDim.new(0, 10)
            pad.Parent = btn
            local btnStroke = stroke(M3.GlassLine, 1, btn, 1)
            btn.MouseEnter:Connect(function()
                tween(btn, {BackgroundTransparency = 0.72}, 0.1)
                tween(btnStroke, {Transparency = 0.9}, 0.1)
            end)
            btn.MouseLeave:Connect(function()
                tween(btn, {BackgroundTransparency = 1}, 0.15)
                tween(btnStroke, {Transparency = 1}, 0.15)
            end)
            btn.MouseButton1Click:Connect(function()
                settings[autoloadSlot] = value
                saveSettings()
                refreshAutoloadLabel()
                closeAutoloadPopup()
            end)
        end

        addOption(autoloadSlot == "autoloadR6" and "Same as R15" or "None", "", 1)
        for i, name in ipairs(names) do
            addOption(name, name, i + 1)
        end

        local optionCount = #names + 1
        local height = math.min(200, 8 + optionCount * 30)
        autoloadPopup.Size = UDim2.new(0, 220, 0, height)
        autoloadScroll.CanvasSize = UDim2.new(0, 0, 0, optionCount * 30 + 4)

        local anchorBtn = autoloadSlot == "autoloadR6" and autoloadR6Btn or autoloadBtn
        local absPos = anchorBtn.AbsolutePosition
        local mfPos = mf.AbsolutePosition
        local scale = math.max(uiScale.Scale, 0.01)
        local localW = mf.Size.X.Offset
        local localH = mf.Size.Y.Offset
        local btnW = anchorBtn.AbsoluteSize.X / scale
        local btnH = anchorBtn.AbsoluteSize.Y / scale
        local x = math.clamp((absPos.X - mfPos.X) / scale + btnW - 220, 8, localW - 228)
        local y = math.clamp((absPos.Y - mfPos.Y) / scale + btnH + 4, 8, localH - height - 8)
        autoloadPopup.Position = UDim2.new(0, x, 0, y)
        autoloadPopup.Visible = true
        autoloadBg.Visible = true
    end

    local function toggleAutoloadPopup(slot)
        if autoloadPopup.Visible and autoloadSlot == slot then
            closeAutoloadPopup()
            return
        end
        autoloadSlot = slot
        openAutoloadPopup()
    end
    autoloadBtn.MouseButton1Click:Connect(function() toggleAutoloadPopup("autoloadR15") end)
    autoloadR6Btn.MouseButton1Click:Connect(function() toggleAutoloadPopup("autoloadR6") end)
    autoloadBg.MouseButton1Click:Connect(closeAutoloadPopup)

    do
    do
        local hitboxRow = Instance.new("Frame")
        hitboxRow.Name = "Row_ShowHitbox"
        hitboxRow.Size = UDim2.new(1, -8, 0, 48)
        hitboxRow.Position = UDim2.new(0, 4, 0, 114)
        hitboxRow.BackgroundColor3 = M3.Surface
        hitboxRow.BackgroundTransparency = 0.55
        hitboxRow.BorderSizePixel = 0
        hitboxRow.ZIndex = 2
        hitboxRow.Parent = settingsPage
        corner(12, hitboxRow)
        stroke(M3.GlassLine, 1, hitboxRow, 0.9)
        frost(hitboxRow, 12)

        local hitboxRowLabel = Instance.new("TextLabel")
        hitboxRowLabel.Name = "Label"
        hitboxRowLabel.Size = UDim2.new(1, -80, 1, 0)
        hitboxRowLabel.Position = UDim2.new(0, 14, 0, 0)
        hitboxRowLabel.BackgroundTransparency = 1
        hitboxRowLabel.Text = "Show hitbox"
        hitboxRowLabel.TextColor3 = M3.OnSurface
        hitboxRowLabel.TextSize = 13
        hitboxRowLabel.Font = Enum.Font.GothamMedium
        hitboxRowLabel.TextXAlignment = Enum.TextXAlignment.Left
        hitboxRowLabel.TextYAlignment = Enum.TextYAlignment.Center
        hitboxRowLabel.ZIndex = 3
        hitboxRowLabel.Parent = hitboxRow

        local hitboxToggle = makeToggleSwitch(hitboxRow, settings.showHitbox, function(newValue)
            settings.showHitbox = newValue
            saveSettings()
            CupStore.applyHitboxGhost()
        end)
        hitboxToggle.Position = UDim2.new(1, -58, 0.5, -12)
    end

    local deviceRow = Instance.new("Frame")
    deviceRow.Name = "Row_Device"
    deviceRow.Size = UDim2.new(1, -8, 0, 48)
    deviceRow.Position = UDim2.new(0, 4, 0, 168)
    deviceRow.BackgroundColor3 = M3.Surface
    deviceRow.BackgroundTransparency = 0.55
    deviceRow.BorderSizePixel = 0
    deviceRow.ZIndex = 2
    deviceRow.Parent = settingsPage
    corner(12, deviceRow)
    stroke(M3.GlassLine, 1, deviceRow, 0.9)
    frost(deviceRow, 12)

    local deviceRowLabel = Instance.new("TextLabel")
    deviceRowLabel.Name = "Label"
    deviceRowLabel.Size = UDim2.new(1, -170, 1, 0)
    deviceRowLabel.Position = UDim2.new(0, 14, 0, 0)
    deviceRowLabel.BackgroundTransparency = 1
    deviceRowLabel.Text = "Device"
    deviceRowLabel.TextColor3 = M3.OnSurface
    deviceRowLabel.TextSize = 13
    deviceRowLabel.Font = Enum.Font.GothamMedium
    deviceRowLabel.TextXAlignment = Enum.TextXAlignment.Left
    deviceRowLabel.TextYAlignment = Enum.TextYAlignment.Center
    deviceRowLabel.ZIndex = 3
    deviceRowLabel.Parent = deviceRow

    local devSeg = Instance.new("Frame")
    devSeg.Name = "DevSeg"
    devSeg.Size = UDim2.new(0, 150, 0, 28)
    devSeg.Position = UDim2.new(1, -166, 0.5, -14)
    devSeg.BackgroundColor3 = M3.Background
    devSeg.BackgroundTransparency = 0.55
    devSeg.BorderSizePixel = 0
    devSeg.ZIndex = 10
    devSeg.Parent = deviceRow
    corner(8, devSeg)
    stroke(M3.GlassLine, 1, devSeg, 0.9)
    frost(devSeg, 8)

    local devInd = Instance.new("Frame")
    devInd.Name = "DevInd"
    devInd.Size = UDim2.new(0.5, -4, 1, -4)
    devInd.Position = settings.device == "Mobile" and UDim2.new(0, 2, 0, 2) or UDim2.new(0.5, 2, 0, 2)
    devInd.BackgroundColor3 = M3.Primary
    devInd.BorderSizePixel = 0
    devInd.ZIndex = 4
    devInd.Parent = devSeg
    corner(6, devInd)

    local devMobile = Instance.new("TextButton")
    devMobile.Name = "DevMobile"
    devMobile.Size = UDim2.new(0.5, 0, 1, 0)
    devMobile.BackgroundTransparency = 1
    devMobile.Text = "Mobile"
    devMobile.TextColor3 = settings.device == "Mobile" and M3.OnPrimary or M3.OnSurfaceVariant
    devMobile.TextSize = 11
    devMobile.Font = Enum.Font.GothamBold
    devMobile.AutoButtonColor = false
    devMobile.ZIndex = 5
    devMobile.Parent = devSeg

    local devPc = Instance.new("TextButton")
    devPc.Name = "DevPc"
    devPc.Size = UDim2.new(0.5, 0, 1, 0)
    devPc.Position = UDim2.new(0.5, 0, 0, 0)
    devPc.BackgroundTransparency = 1
    devPc.Text = "PC"
    devPc.TextColor3 = settings.device == "PC" and M3.OnPrimary or M3.OnSurfaceVariant
    devPc.TextSize = 11
    devPc.Font = Enum.Font.GothamBold
    devPc.AutoButtonColor = false
    devPc.ZIndex = 5
    devPc.Parent = devSeg

    local function refreshDevColors()
        devMobile.TextColor3 = settings.device == "Mobile" and M3.OnPrimary or M3.OnSurfaceVariant
        devPc.TextColor3 = settings.device == "PC" and M3.OnPrimary or M3.OnSurfaceVariant
    end
    local function setDevIndicator(isMobile)
        tween(devInd, {Position = isMobile and UDim2.new(0, 2, 0, 2) or UDim2.new(0.5, 2, 0, 2)}, 0.18, Enum.EasingStyle.Quart)
    end

    devMobile.MouseButton1Click:Connect(function()
        settings.device = "Mobile"
        saveSettings()
        setDevIndicator(true)
        refreshDevColors()
        updateCircle()
    end)
    devPc.MouseButton1Click:Connect(function()
        settings.device = "PC"
        saveSettings()
        setDevIndicator(false)
        refreshDevColors()
        updateCircle()
    end)

    local keyRow = Instance.new("Frame")
    keyRow.Name = "Row_ToggleKey"
    keyRow.Size = UDim2.new(1, -8, 0, 48)
    keyRow.Position = UDim2.new(0, 4, 0, 222)
    keyRow.BackgroundColor3 = M3.Surface
    keyRow.BackgroundTransparency = 0.55
    keyRow.BorderSizePixel = 0
    keyRow.ZIndex = 2
    keyRow.Parent = settingsPage
    corner(12, keyRow)
    stroke(M3.GlassLine, 1, keyRow, 0.9)
    frost(keyRow, 12)

    local keyRowLabel = Instance.new("TextLabel")
    keyRowLabel.Name = "Label"
    keyRowLabel.Size = UDim2.new(1, -150, 1, 0)
    keyRowLabel.Position = UDim2.new(0, 14, 0, 0)
    keyRowLabel.BackgroundTransparency = 1
    keyRowLabel.Text = "Open / close key"
    keyRowLabel.TextColor3 = M3.OnSurface
    keyRowLabel.TextSize = 13
    keyRowLabel.Font = Enum.Font.GothamMedium
    keyRowLabel.TextXAlignment = Enum.TextXAlignment.Left
    keyRowLabel.TextYAlignment = Enum.TextYAlignment.Center
    keyRowLabel.ZIndex = 3
    keyRowLabel.Parent = keyRow

    local keyBtn = Instance.new("TextButton")
    keyBtn.Name = "KeyBtn"
    keyBtn.Size = UDim2.new(0, 120, 0, 28)
    keyBtn.Position = UDim2.new(1, -136, 0.5, -14)
    keyBtn.BackgroundColor3 = M3.Background
    keyBtn.BackgroundTransparency = 0.3
    keyBtn.BorderSizePixel = 0
    keyBtn.Text = keyDisplayName(settings.toggleKey)
    keyBtn.TextColor3 = M3.OnSurface
    keyBtn.TextSize = 12
    keyBtn.Font = Enum.Font.GothamBold
    keyBtn.AutoButtonColor = false
    keyBtn.ZIndex = 10
    keyBtn.Parent = keyRow
    corner(8, keyBtn)
    local keyBtnStroke = stroke(M3.GlassLine, 1, keyBtn, 0.85)

    keyBtn.MouseEnter:Connect(function() tween(keyBtnStroke, {Transparency = 0.5}, 0.1) end)
    keyBtn.MouseLeave:Connect(function()
        if not rebindCallback then tween(keyBtnStroke, {Transparency = 0.85}, 0.15) end
    end)

    local function finishRebind()
        rebindCallback = nil
        keyBtn.Text = keyDisplayName(settings.toggleKey)
        keyBtn.TextColor3 = M3.OnSurface
        tween(keyBtnStroke, {Color = M3.GlassLine, Transparency = 0.85}, 0.15)
    end

    keyBtn.MouseButton1Click:Connect(function()
        if rebindCallback then
            finishRebind()
            return
        end
        keyBtn.Text = "Press a key..."
        keyBtn.TextColor3 = M3.Accent
        tween(keyBtnStroke, {Color = M3.Accent, Transparency = 0.2}, 0.1)
        rebindCallback = function(keyCode)
            if keyCode ~= Enum.KeyCode.Escape and keyCode ~= Enum.KeyCode.Unknown then
                settings.toggleKey = keyCode.Name
                saveSettings()
            end
            finishRebind()
        end
    end)

    local blurRow = Instance.new("Frame")
    blurRow.Name = "Row_Blur"
    blurRow.Size = UDim2.new(1, -8, 0, 48)
    blurRow.Position = UDim2.new(0, 4, 0, 276)
    blurRow.BackgroundColor3 = M3.Surface
    blurRow.BackgroundTransparency = 0.55
    blurRow.BorderSizePixel = 0
    blurRow.ZIndex = 2
    blurRow.Parent = settingsPage
    corner(12, blurRow)
    stroke(M3.GlassLine, 1, blurRow, 0.9)
    frost(blurRow, 12)

    local blurRowLabel = Instance.new("TextLabel")
    blurRowLabel.Name = "Label"
    blurRowLabel.Size = UDim2.new(1, -80, 1, 0)
    blurRowLabel.Position = UDim2.new(0, 14, 0, 0)
    blurRowLabel.BackgroundTransparency = 1
    blurRowLabel.Text = "Background blur"
    blurRowLabel.TextColor3 = M3.OnSurface
    blurRowLabel.TextSize = 13
    blurRowLabel.Font = Enum.Font.GothamMedium
    blurRowLabel.TextXAlignment = Enum.TextXAlignment.Left
    blurRowLabel.TextYAlignment = Enum.TextYAlignment.Center
    blurRowLabel.ZIndex = 3
    blurRowLabel.Parent = blurRow

    local blurToggle = makeToggleSwitch(blurRow, settings.blur ~= false, function(newValue)
        settings.blur = newValue
        saveSettings()
        setWorldBlur(isGuiOpen)
    end)
    blurToggle.Position = UDim2.new(1, -58, 0.5, -12)

    local function makeSettingToggleRow(rowName, labelText, y, initialValue, onChanged)
        local row = Instance.new("Frame")
        row.Name = rowName
        row.Size = UDim2.new(1, -8, 0, 48)
        row.Position = UDim2.new(0, 4, 0, y)
        row.BackgroundColor3 = M3.Surface
        row.BackgroundTransparency = 0.55
        row.BorderSizePixel = 0
        row.ZIndex = 2
        row.Parent = settingsPage
        corner(12, row)
        stroke(M3.GlassLine, 1, row, 0.9)
        frost(row, 12)

        local label = Instance.new("TextLabel")
        label.Name = "Label"
        label.Size = UDim2.new(1, -80, 1, 0)
        label.Position = UDim2.new(0, 14, 0, 0)
        label.BackgroundTransparency = 1
        label.Text = labelText
        label.TextColor3 = M3.OnSurface
        label.TextSize = 13
        label.Font = Enum.Font.GothamMedium
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextYAlignment = Enum.TextYAlignment.Center
        label.ZIndex = 3
        label.Parent = row

        local toggle = makeToggleSwitch(row, initialValue, onChanged)
        toggle.Position = UDim2.new(1, -58, 0.5, -12)
        return row, toggle
    end

    makeSettingToggleRow("Row_Tint", "Tint", 330, settings.tint, function(newValue)
        settings.tint = newValue
        saveSettings()
        local bd = currentGui and currentGui:FindFirstChild("Backdrop")
        if bd and isGuiOpen then
            tween(bd, {BackgroundTransparency = menuTintTransparency()}, 0.2)
        end
    end)

    makeSettingToggleRow("Row_FovChange", "FOV change", 384, settings.fovChange, function(newValue)
        settings.fovChange = newValue
        saveSettings()
        if isGuiOpen then
            if newValue then
                setFov(FOV.menu)
            else
                restoreFov()
            end
        end
    end)

    makeSettingToggleRow("Row_HideUis", "Hide other UIs", 438, settings.hideUis, function(newValue)
        settings.hideUis = newValue
        saveSettings()
        if isGuiOpen then
            if newValue then
                hideOtherUis()
            else
                restoreHiddenUis(false)
            end
        end
    end)

    makeSettingToggleRow("Row_ServerSync", "Server sync", 492, settings.serverSync, function(newValue)
        settings.serverSync = newValue
        saveSettings()
        if newValue then
            cupSync.enable()
        else
            cupSync.disable()
        end
    end)

    local SCALE_MIN, SCALE_MAX = 0.75, 1.25
    local scaleRow = Instance.new("Frame")
    scaleRow.Name = "Row_MenuSize"
    scaleRow.Size = UDim2.new(1, -8, 0, 48)
    scaleRow.Position = UDim2.new(0, 4, 0, 546)
    scaleRow.BackgroundColor3 = M3.Surface
    scaleRow.BackgroundTransparency = 0.55
    scaleRow.BorderSizePixel = 0
    scaleRow.ZIndex = 2
    scaleRow.Parent = settingsPage
    corner(12, scaleRow)
    stroke(M3.GlassLine, 1, scaleRow, 0.9)
    frost(scaleRow, 12)

    local scaleRowLabel = Instance.new("TextLabel")
    scaleRowLabel.Name = "Label"
    scaleRowLabel.Size = UDim2.new(1, -220, 1, 0)
    scaleRowLabel.Position = UDim2.new(0, 14, 0, 0)
    scaleRowLabel.BackgroundTransparency = 1
    scaleRowLabel.Text = "Menu size"
    scaleRowLabel.TextColor3 = M3.OnSurface
    scaleRowLabel.TextSize = 13
    scaleRowLabel.Font = Enum.Font.GothamMedium
    scaleRowLabel.TextXAlignment = Enum.TextXAlignment.Left
    scaleRowLabel.TextYAlignment = Enum.TextYAlignment.Center
    scaleRowLabel.ZIndex = 3
    scaleRowLabel.Parent = scaleRow

    local scalePct = Instance.new("TextLabel")
    scalePct.Name = "ScalePct"
    scalePct.Size = UDim2.new(0, 44, 0, 18)
    scalePct.Position = UDim2.new(1, -196, 0.5, -9)
    scalePct.BackgroundTransparency = 1
    scalePct.Text = "100%"
    scalePct.TextColor3 = M3.OnSurfaceVariant
    scalePct.TextSize = 11
    scalePct.Font = Enum.Font.Gotham
    scalePct.TextXAlignment = Enum.TextXAlignment.Right
    scalePct.TextYAlignment = Enum.TextYAlignment.Center
    scalePct.ZIndex = 3
    scalePct.Parent = scaleRow

    local scaleHit = Instance.new("TextButton")
    scaleHit.Name = "ScaleHit"
    scaleHit.Size = UDim2.new(0, 132, 0, 28)
    scaleHit.Position = UDim2.new(1, -146, 0.5, -14)
    scaleHit.BackgroundTransparency = 1
    scaleHit.Text = ""
    scaleHit.AutoButtonColor = false
    scaleHit.ZIndex = 10
    scaleHit.Parent = scaleRow

    local scaleTrack = Instance.new("Frame")
    scaleTrack.Name = "Track"
    scaleTrack.Size = UDim2.new(0, 120, 0, 6)
    scaleTrack.Position = UDim2.new(0, 6, 0.5, -3)
    scaleTrack.BackgroundColor3 = M3.Background
    scaleTrack.BackgroundTransparency = 0.2
    scaleTrack.BorderSizePixel = 0
    scaleTrack.ZIndex = 11
    scaleTrack.Parent = scaleHit
    corner(3, scaleTrack)

    local scaleFill = Instance.new("Frame")
    scaleFill.Name = "Fill"
    scaleFill.Size = UDim2.new(0, 0, 1, 0)
    scaleFill.BackgroundColor3 = M3.Accent
    scaleFill.BorderSizePixel = 0
    scaleFill.ZIndex = 12
    scaleFill.Parent = scaleTrack
    corner(3, scaleFill)

    local scaleKnob = Instance.new("Frame")
    scaleKnob.Name = "Knob"
    scaleKnob.AnchorPoint = Vector2.new(0.5, 0.5)
    scaleKnob.Size = UDim2.new(0, 16, 0, 16)
    scaleKnob.Position = UDim2.new(0, 8, 0.5, 0)
    scaleKnob.BackgroundColor3 = M3.OnSurface
    scaleKnob.BorderSizePixel = 0
    scaleKnob.ZIndex = 13
    scaleKnob.Parent = scaleTrack
    corner(8, scaleKnob)

    local function updateScaleUi()
        local t = (settings.uiScale - SCALE_MIN) / (SCALE_MAX - SCALE_MIN)
        local x = 8 + t * 104
        scaleFill.Size = UDim2.new(0, x, 1, 0)
        scaleKnob.Position = UDim2.new(0, x, 0.5, 0)
        scalePct.Text = tostring(math.floor(settings.uiScale * 100 + 0.5)) .. "%"
    end
    updateScaleUi()

    local scaleDragging = false
    local scaleDragTrackX, scaleDragTrackW = 0, 1
    local function applyScaleAt(absX, trackX, trackW)
        local rel = math.clamp((absX - trackX) / math.max(trackW, 1), 0, 1)
        settings.uiScale = SCALE_MIN + rel * (SCALE_MAX - SCALE_MIN)
        updateScaleUi()
        refreshScale()
    end
    scaleHit.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            scaleDragging = true
            scaleDragTrackX = scaleTrack.AbsolutePosition.X
            scaleDragTrackW = scaleTrack.AbsoluteSize.X
            applyScaleAt(input.Position.X, scaleDragTrackX, scaleDragTrackW)
        end
    end)
    CupStore.trackGuiConn(UserInputService.InputChanged:Connect(function(input)
        if scriptUnloaded then return end
        if scaleDragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            applyScaleAt(input.Position.X, scaleDragTrackX, scaleDragTrackW)
        end
    end))
    CupStore.trackGuiConn(UserInputService.InputEnded:Connect(function(input)
        if scriptUnloaded then return end
        if scaleDragging and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            scaleDragging = false
            saveSettings()
        end
    end))

    local snowRow = Instance.new("Frame")
    snowRow.Name = "Row_EnableSnow"
    snowRow.Size = UDim2.new(1, -8, 0, 48)
    snowRow.Position = UDim2.new(0, 4, 0, 600)
    snowRow.BackgroundColor3 = M3.Surface
    snowRow.BackgroundTransparency = 0.55
    snowRow.BorderSizePixel = 0
    snowRow.ZIndex = 2
    snowRow.Parent = settingsPage
    corner(12, snowRow)
    stroke(M3.GlassLine, 1, snowRow, 0.9)
    frost(snowRow, 12)

    local snowRowLabel = Instance.new("TextLabel")
    snowRowLabel.Name = "Label"
    snowRowLabel.Size = UDim2.new(1, -80, 1, 0)
    snowRowLabel.Position = UDim2.new(0, 14, 0, 0)
    snowRowLabel.BackgroundTransparency = 1
    snowRowLabel.Text = "Enable snow"
    snowRowLabel.TextColor3 = M3.OnSurface
    snowRowLabel.TextSize = 13
    snowRowLabel.Font = Enum.Font.GothamMedium
    snowRowLabel.TextXAlignment = Enum.TextXAlignment.Left
    snowRowLabel.TextYAlignment = Enum.TextYAlignment.Center
    snowRowLabel.ZIndex = 3
    snowRowLabel.Parent = snowRow

    local snowToggle = makeToggleSwitch(snowRow, settings.snow ~= false, function(newValue)
        settings.snow = newValue
        saveSettings()
        if isGuiOpen then
            if newValue then
                if startSnow then startSnow() end
            else
                if stopSnow then stopSnow() end
            end
        end
    end)
    snowToggle.Position = UDim2.new(1, -58, 0.5, -12)

    local bgRow = Instance.new("Frame")
    bgRow.Name = "Row_BackgroundImage"
    bgRow.Size = UDim2.new(1, -8, 0, 78)
    bgRow.Position = UDim2.new(0, 4, 0, 654)
    bgRow.BackgroundColor3 = M3.Surface
    bgRow.BackgroundTransparency = 0.55
    bgRow.BorderSizePixel = 0
    bgRow.ZIndex = 2
    bgRow.Parent = settingsPage
    corner(12, bgRow)
    stroke(M3.GlassLine, 1, bgRow, 0.9)
    frost(bgRow, 12)

    local bgLabel = Instance.new("TextLabel")
    bgLabel.Name = "Label"
    bgLabel.Size = UDim2.new(1, -28, 0, 16)
    bgLabel.Position = UDim2.new(0, 14, 0, 7)
    bgLabel.BackgroundTransparency = 1
    bgLabel.Text = "Background image"
    bgLabel.TextColor3 = M3.OnSurface
    bgLabel.TextSize = 13
    bgLabel.Font = Enum.Font.GothamMedium
    bgLabel.TextXAlignment = Enum.TextXAlignment.Left
    bgLabel.ZIndex = 3
    bgLabel.Parent = bgRow

    local bgHint = Instance.new("TextLabel")
    bgHint.Name = "Hint"
    bgHint.Size = UDim2.new(1, -28, 0, 14)
    bgHint.Position = UDim2.new(0, 14, 0, 24)
    bgHint.BackgroundTransparency = 1
    bgHint.Text = "Paste a direct image link (GitHub, Imgur...). Empty = default. Colours and dark/light follow it."
    bgHint.TextColor3 = M3.OnSurfaceFaint
    bgHint.TextSize = 10
    bgHint.Font = Enum.Font.Gotham
    bgHint.TextXAlignment = Enum.TextXAlignment.Left
    bgHint.ZIndex = 3
    bgHint.Parent = bgRow

    local bgInput = Instance.new("TextBox")
    bgInput.Name = "Input"
    bgInput.Size = UDim2.new(1, -92, 0, 26)
    bgInput.Position = UDim2.new(0, 14, 0, 44)
    bgInput.BackgroundColor3 = M3.Background
    bgInput.BackgroundTransparency = 0.45
    bgInput.BorderSizePixel = 0
    bgInput.Text = settings.bgUrl or ""
    bgInput.PlaceholderText = "https://example.com/picture.png"
    bgInput.PlaceholderColor3 = M3.OnSurfaceFaint
    bgInput.TextColor3 = M3.OnSurface
    bgInput.TextSize = 11
    bgInput.Font = Enum.Font.Gotham
    bgInput.TextXAlignment = Enum.TextXAlignment.Left
    bgInput.ClearTextOnFocus = false
    bgInput.ZIndex = 3
    bgInput.Parent = bgRow
    corner(8, bgInput)
    local bgInputPad = Instance.new("UIPadding")
    bgInputPad.PaddingLeft = UDim.new(0, 8)
    bgInputPad.PaddingRight = UDim.new(0, 8)
    bgInputPad.Parent = bgInput
    local bgInputStroke = stroke(M3.OutlineVariant, 1, bgInput, 0.5)

    local bgSet = Instance.new("TextButton")
    bgSet.Name = "Set"
    bgSet.Size = UDim2.new(0, 64, 0, 26)
    bgSet.Position = UDim2.new(1, -78, 0, 44)
    bgSet.BackgroundColor3 = M3.Primary
    bgSet.BorderSizePixel = 0
    bgSet.Text = "Apply"
    bgSet.TextColor3 = M3.OnPrimary
    bgSet.TextSize = 11
    bgSet.Font = Enum.Font.GothamBold
    bgSet.AutoButtonColor = false
    bgSet.ZIndex = 4
    bgSet.Parent = bgRow
    corner(8, bgSet)
    stroke(M3.Primary, 1, bgSet, 0.55)

    local function applyBackgroundLink()
        local raw = cupBackgroundTrim(bgInput.Text)
        if raw ~= "" and not (raw:match("^https?://") or cupIsDirectAsset(raw)) then
            showToast("Enter a valid image link")
            return
        end
        raw = cupNormalizeImageUrl(raw)
        if bgInput.Text ~= raw then bgInput.Text = raw end
        settings.bgUrl = raw
        saveSettings()

        -- Rebuild the window with colours sampled from the new picture. The
        -- rebuilt GUI keeps the Settings tab open and shows the toast.
        local custom = raw ~= "" or (type(CUPCAKE_BG_ASSET_ID) == "string" and CUPCAKE_BG_ASSET_ID ~= "")
        local asset = custom and cupBackgroundAsset() or true
        local themed = cupApplyTheme()
        makeGui()
        if showToastRef then
            if raw ~= "" and not asset then
                showToastRef("Couldn't load that image — using fallback colours")
            elseif raw == "" then
                showToastRef(themed and "Default background and colours restored" or "Using the default background")
            else
                showToastRef(themed and "Background and UI colours updated" or "Background updated")
            end
        end
    end

    bgInput.Focused:Connect(function()
        tween(bgInputStroke, {Color = M3.Accent, Transparency = 0}, 0.1)
    end)
    bgInput.FocusLost:Connect(function(enterPressed)
        tween(bgInputStroke, {Color = M3.OutlineVariant, Transparency = 0.5}, 0.15)
        if enterPressed then applyBackgroundLink() end
    end)
    bgSet.MouseButton1Click:Connect(applyBackgroundLink)
    bgSet.MouseEnter:Connect(function() tween(bgSet, {BackgroundColor3 = M3.PrimaryHover}, 0.1) end)
    bgSet.MouseLeave:Connect(function() tween(bgSet, {BackgroundColor3 = M3.Primary}, 0.15) end)

    do
        makeSettingToggleRow("Row_ReexecTeleport", "Re-execute on teleport", 738, settings.reexecuteOnTeleport ~= false, function(newValue)
            settings.reexecuteOnTeleport = newValue
            saveSettings()
            if newValue and not CupStore.teleport.hasQueueFn() then
                showToast("Your executor does not expose queue_on_teleport")
            elseif newValue and not CupStore.teleport.hasSource() then
                showToast("Couldn't find Cupcake's source to re-run after teleport")
            end
        end)
    end

    local deleteAllRow = Instance.new("Frame")
    deleteAllRow.Name = "Row_DeleteAll"
    deleteAllRow.Size = UDim2.new(1, -8, 0, 48)
    deleteAllRow.Position = UDim2.new(0, 4, 0, 900)
    deleteAllRow.BackgroundColor3 = M3.Surface
    deleteAllRow.BackgroundTransparency = 0.55
    deleteAllRow.BorderSizePixel = 0
    deleteAllRow.ZIndex = 2
    deleteAllRow.Parent = settingsPage
    corner(12, deleteAllRow)
    stroke(M3.GlassLine, 1, deleteAllRow, 0.9)
    frost(deleteAllRow, 12)

    local deleteAllLabel = Instance.new("TextLabel")
    deleteAllLabel.Name = "Label"
    deleteAllLabel.Size = UDim2.new(1, -130, 0, 16)
    deleteAllLabel.Position = UDim2.new(0, 14, 0, 7)
    deleteAllLabel.BackgroundTransparency = 1
    deleteAllLabel.Text = "Delete all fits"
    deleteAllLabel.TextColor3 = M3.OnSurface
    deleteAllLabel.TextSize = 13
    deleteAllLabel.Font = Enum.Font.GothamMedium
    deleteAllLabel.TextXAlignment = Enum.TextXAlignment.Left
    deleteAllLabel.ZIndex = 3
    deleteAllLabel.Parent = deleteAllRow

    local deleteAllHint = Instance.new("TextLabel")
    deleteAllHint.Name = "Hint"
    deleteAllHint.Size = UDim2.new(1, -130, 0, 14)
    deleteAllHint.Position = UDim2.new(0, 14, 0, 25)
    deleteAllHint.BackgroundTransparency = 1
    deleteAllHint.Text = "Remove every saved fit and autoload choice"
    deleteAllHint.TextColor3 = M3.OnSurfaceFaint
    deleteAllHint.TextSize = 10
    deleteAllHint.Font = Enum.Font.Gotham
    deleteAllHint.TextXAlignment = Enum.TextXAlignment.Left
    deleteAllHint.ZIndex = 3
    deleteAllHint.Parent = deleteAllRow

    local deleteAllBtn = Instance.new("TextButton")
    deleteAllBtn.Name = "DeleteAll"
    deleteAllBtn.Size = UDim2.new(0, 94, 0, 26)
    deleteAllBtn.Position = UDim2.new(1, -108, 0.5, -13)
    deleteAllBtn.BackgroundColor3 = M3.ErrorContainer
    deleteAllBtn.BackgroundTransparency = 1
    deleteAllBtn.BorderSizePixel = 0
    deleteAllBtn.Text = "Delete all"
    deleteAllBtn.TextColor3 = M3.Error
    deleteAllBtn.TextSize = 11
    deleteAllBtn.Font = Enum.Font.GothamBold
    deleteAllBtn.AutoButtonColor = false
    deleteAllBtn.ZIndex = 3
    deleteAllBtn.Parent = deleteAllRow
    corner(8, deleteAllBtn)
    local deleteAllStroke = stroke(M3.Error, 1, deleteAllBtn, 0.55)

    local deleteAllArmed = false
    local deleteAllTimer = nil
    local function resetDeleteAll()
        deleteAllArmed = false
        if deleteAllTimer then
            task.cancel(deleteAllTimer)
            deleteAllTimer = nil
        end
        deleteAllBtn.Text = "Delete all"
        deleteAllBtn.TextColor3 = M3.Error
    end

    deleteAllBtn.MouseEnter:Connect(function()
        tween(deleteAllBtn, {BackgroundTransparency = 0.75}, 0.12)
        tween(deleteAllStroke, {Transparency = 0.15}, 0.12)
    end)
    deleteAllBtn.MouseLeave:Connect(function()
        tween(deleteAllBtn, {BackgroundTransparency = 1}, 0.15)
        tween(deleteAllStroke, {Transparency = 0.55}, 0.15)
    end)
    deleteAllBtn.MouseButton1Click:Connect(function()
        if not deleteAllArmed then
            deleteAllArmed = true
            deleteAllBtn.Text = "Confirm?"
            if deleteAllTimer then task.cancel(deleteAllTimer) end
            deleteAllTimer = task.delay(3, resetDeleteAll)
            return
        end
        resetDeleteAll()
        table.clear(savedAvatars)
        settings.autoloadR15 = ""
        settings.autoloadR6 = ""
        lastAppliedAvatarData = nil
        saveSettings()
        saveSaves()
        refreshAutoloadLabel()
        refreshGrid()
        showToast("Deleted all saved fits")
    end)

    local unloadRow = Instance.new("Frame")
    unloadRow.Name = "Row_Unload"
    unloadRow.Size = UDim2.new(1, -8, 0, 48)
    unloadRow.Position = UDim2.new(0, 4, 0, 954)
    unloadRow.BackgroundColor3 = M3.Surface
    unloadRow.BackgroundTransparency = 0.55
    unloadRow.BorderSizePixel = 0
    unloadRow.ZIndex = 2
    unloadRow.Parent = settingsPage
    corner(12, unloadRow)
    stroke(M3.GlassLine, 1, unloadRow, 0.9)
    frost(unloadRow, 12)

    local unloadLabel = Instance.new("TextLabel")
    unloadLabel.Name = "Label"
    unloadLabel.Size = UDim2.new(1, -110, 0, 16)
    unloadLabel.Position = UDim2.new(0, 14, 0, 7)
    unloadLabel.BackgroundTransparency = 1
    unloadLabel.Text = "Unload script"
    unloadLabel.TextColor3 = M3.OnSurface
    unloadLabel.TextSize = 13
    unloadLabel.Font = Enum.Font.GothamMedium
    unloadLabel.TextXAlignment = Enum.TextXAlignment.Left
    unloadLabel.ZIndex = 3
    unloadLabel.Parent = unloadRow

    local unloadHint = Instance.new("TextLabel")
    unloadHint.Name = "Hint"
    unloadHint.Size = UDim2.new(1, -110, 0, 14)
    unloadHint.Position = UDim2.new(0, 14, 0, 25)
    unloadHint.BackgroundTransparency = 1
    unloadHint.Text = "Close Cupcake and restore your avatar"
    unloadHint.TextColor3 = M3.OnSurfaceFaint
    unloadHint.TextSize = 10
    unloadHint.Font = Enum.Font.Gotham
    unloadHint.TextXAlignment = Enum.TextXAlignment.Left
    unloadHint.ZIndex = 3
    unloadHint.Parent = unloadRow

    local unloadBtn = Instance.new("TextButton")
    unloadBtn.Name = "Unload"
    unloadBtn.Size = UDim2.new(0, 78, 0, 26)
    unloadBtn.Position = UDim2.new(1, -92, 0.5, -13)
    unloadBtn.BackgroundColor3 = M3.ErrorContainer
    unloadBtn.BackgroundTransparency = 1
    unloadBtn.BorderSizePixel = 0
    unloadBtn.Text = "Unload"
    unloadBtn.TextColor3 = M3.Error
    unloadBtn.TextSize = 11
    unloadBtn.Font = Enum.Font.GothamBold
    unloadBtn.AutoButtonColor = false
    unloadBtn.ZIndex = 3
    unloadBtn.Parent = unloadRow
    corner(8, unloadBtn)
    local unloadStroke = stroke(M3.Error, 1, unloadBtn, 0.55)

    unloadBtn.MouseEnter:Connect(function()
        tween(unloadBtn, {BackgroundTransparency = 0.75}, 0.12)
        tween(unloadBtn, {TextColor3 = M3.Accent}, 0.12)
        tween(unloadStroke, {Transparency = 0.15}, 0.12)
    end)
    unloadBtn.MouseLeave:Connect(function()
        tween(unloadBtn, {BackgroundTransparency = 1}, 0.15)
        tween(unloadBtn, {TextColor3 = M3.Error}, 0.15)
        tween(unloadStroke, {Transparency = 0.55}, 0.15)
    end)
    unloadBtn.MouseButton1Click:Connect(function()
        unloadScript()
    end)

    local function makeLinkIcon(parent, kind)
        local icon = Instance.new("Frame")
        icon.Name = "Icon"
        icon.AnchorPoint = Vector2.new(0, 0.5)
        icon.Size = UDim2.new(0, 22, 0, 22)
        icon.Position = UDim2.new(0, 14, 0.5, 0)
        icon.BackgroundTransparency = 1
        icon.ZIndex = 3
        icon.Parent = parent

        local function piece(cx, cy, w, h, rot, color, z)
            local f = Instance.new("Frame")
            f.AnchorPoint = Vector2.new(0.5, 0.5)
            f.Size = UDim2.new(0, w, 0, h)
            f.Position = UDim2.new(0, cx, 0, cy)
            f.Rotation = rot or 0
            f.BackgroundColor3 = color or M3.Accent
            f.BorderSizePixel = 0
            f.ZIndex = z or 4
            f.Parent = icon
            corner(math.ceil(math.min(w, h) / 2), f)
            return f
        end

        if kind == "github" then
            -- Octocat mark: round head with two cat ears.
            piece(11, 12, 19, 17)
            piece(5.5, 5, 6.5, 6.5, 45)
            piece(16.5, 5, 6.5, 6.5, 45)
        else
            -- Discord mark: wide rounded face with two eyes and side tips.
            local blurple = Color3.fromRGB(88, 101, 242)
            piece(11, 12, 20, 13, 0, blurple)
            piece(4.5, 6.5, 4.5, 4.5, 45, blurple)
            piece(17.5, 6.5, 4.5, 4.5, 45, blurple)
            piece(7.6, 11, 3.4, 4.6, -12, M3.Background, 5)
            piece(14.4, 11, 3.4, 4.6, 12, M3.Background, 5)
        end

        return icon
    end

    local function makeLinkRow(rowName, title, url, y, kind, openedText)
        local row = Instance.new("Frame")
        row.Name = rowName
        row.Size = UDim2.new(1, -8, 0, 48)
        row.Position = UDim2.new(0, 4, 0, y)
        row.BackgroundColor3 = M3.Surface
        row.BackgroundTransparency = 0.55
        row.BorderSizePixel = 0
        row.ZIndex = 2
        row.Parent = settingsPage
        corner(12, row)
        stroke(M3.GlassLine, 1, row, 0.9)
        frost(row, 12)

        makeLinkIcon(row, kind)

        local label = Instance.new("TextLabel")
        label.Name = "Label"
        label.Size = UDim2.new(1, -156, 0, 16)
        label.Position = UDim2.new(0, 46, 0, 7)
        label.BackgroundTransparency = 1
        label.Text = title
        label.TextColor3 = M3.OnSurface
        label.TextSize = 13
        label.Font = Enum.Font.GothamMedium
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.ZIndex = 3
        label.Parent = row

        local link = Instance.new("TextButton")
        link.Name = "Link"
        link.Size = UDim2.new(1, -156, 0, 14)
        link.Position = UDim2.new(0, 46, 0, 25)
        link.BackgroundTransparency = 1
        link.Text = url
        link.TextColor3 = M3.Accent
        link.TextSize = 10
        link.Font = Enum.Font.Gotham
        link.TextXAlignment = Enum.TextXAlignment.Left
        link.AutoButtonColor = false
        link.ZIndex = 3
        link.Parent = row

        local btn = Instance.new("TextButton")
        btn.Name = "OpenLink"
        btn.Size = UDim2.new(0, 86, 0, 26)
        btn.Position = UDim2.new(1, -100, 0.5, -13)
        btn.BackgroundColor3 = M3.SurfaceHigh
        btn.BackgroundTransparency = 1
        btn.BorderSizePixel = 0
        btn.Text = "Open link"
        btn.TextColor3 = M3.Accent
        btn.TextSize = 11
        btn.Font = Enum.Font.GothamBold
        btn.AutoButtonColor = false
        btn.ZIndex = 3
        btn.Parent = row
        corner(8, btn)
        local btnStroke = stroke(M3.GlassLine, 1, btn, 0.55)

        local function openLink()
            local opened, reliable = cupOpenBrowser(url)
            if opened and reliable ~= false then
                if showToast then showToast(openedText or "Opening in your browser") end
                return
            end
            -- Opening is best-effort and can fail silently in some executors.
            -- Always leave the link on the clipboard as the reliable fallback.
            local copied = cupCopyText(url)
            if showToast then
                showToast(copied and "Link copied — use it if the browser didn't open"
                    or "Could not open the link")
            end
        end

        btn.MouseEnter:Connect(function()
            tween(btn, {BackgroundTransparency = 0.75}, 0.12)
            tween(btnStroke, {Transparency = 0.15}, 0.12)
        end)
        btn.MouseLeave:Connect(function()
            tween(btn, {BackgroundTransparency = 1}, 0.15)
            tween(btnStroke, {Transparency = 0.55}, 0.15)
        end)
        btn.MouseButton1Click:Connect(openLink)
        link.MouseButton1Click:Connect(openLink)

        return row
    end

    makeLinkRow("Row_GitHub", "GitHub", "https://github.com/soynd/cupcake", 792, "github", "Opening GitHub in your browser")
    makeLinkRow("Row_Discord", "Discord", "https://discord.gg/PQtGHe9Gaw", 846, "discord", "Opening Discord in your browser")
    end

    local function createAvatarGridCard(name, data, order)
        local card = Instance.new("Frame")
        card.Name = "AvatarCard_" .. name
        card.Size = UDim2.new(1, -8, 0, 60)
        card.BackgroundColor3 = M3.Surface
        card.BackgroundTransparency = 0.6
        card.BorderSizePixel = 0
        card.LayoutOrder = order
        card.ZIndex = 2
        card.Parent = grid
        card.ClipsDescendants = true
        corner(12, card)
        local cardStroke = stroke(M3.GlassLine, 1, card, 0.9)
        frost(card, 12)

        local cardAccent = Instance.new("Frame")
        cardAccent.Name = "CardAccent"
        cardAccent.Size = UDim2.new(0, 3, 0, 30)
        cardAccent.Position = UDim2.new(0, 0, 0.5, -15)
        cardAccent.BackgroundColor3 = M3.Accent
        cardAccent.BackgroundTransparency = 0.5
        cardAccent.BorderSizePixel = 0
        cardAccent.ZIndex = 3
        cardAccent.Parent = card
        corner(2, cardAccent)

        card.MouseEnter:Connect(function()
            tween(card, {BackgroundColor3 = M3.SurfaceHigh, BackgroundTransparency = 0.45}, 0.12)
            tween(cardStroke, {Color = M3.Accent, Transparency = 0.55}, 0.12)
            tween(cardAccent, {BackgroundTransparency = 0.05}, 0.12)
        end)
        card.MouseLeave:Connect(function()
            tween(card, {BackgroundColor3 = M3.Surface, BackgroundTransparency = 0.6}, 0.15)
            tween(cardStroke, {Color = M3.GlassLine, Transparency = 0.9}, 0.15)
            tween(cardAccent, {BackgroundTransparency = 0.5}, 0.15)
        end)

        local chip = Instance.new("Frame")
        chip.Name = "Chip"
        chip.Size = UDim2.new(0, 44, 0, 44)
        chip.Position = UDim2.new(0, 12, 0.5, -22)
        chip.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
        chip.BackgroundTransparency = 0
        chip.BorderSizePixel = 0
        chip.ZIndex = 3
        chip.ClipsDescendants = true
        chip.Parent = card
        corner(10, chip)
        stroke(M3.GlassLine, 1, chip, 0.9)

        local previewShadow = Instance.new("Frame")
        previewShadow.Name = "PreviewShadow"
        previewShadow.AnchorPoint = Vector2.new(0.5, 0.5)
        previewShadow.Size = UDim2.new(0, 28, 0, 7)
        previewShadow.Position = UDim2.new(0.5, 0, 1, -6)
        previewShadow.BackgroundColor3 = M3.PreviewShadow
        previewShadow.BackgroundTransparency = 0.78
        previewShadow.BorderSizePixel = 0
        previewShadow.ZIndex = 4
        previewShadow.Parent = chip
        corner(4, previewShadow)

        local previewViewport = Instance.new("ViewportFrame")
        previewViewport.Name = "NpcPreview"
        previewViewport.Size = UDim2.new(1, 0, 1, 0)
        previewViewport.BackgroundTransparency = 1
        previewViewport.Ambient = M3.PreviewAmbient
        previewViewport.LightColor = Color3.fromRGB(255, 255, 255)
        previewViewport.LightDirection = Vector3.new(-0.4, -1, 0.6)
        previewViewport.ZIndex = 6
        previewViewport.Parent = chip
        queueFitPreview(previewViewport, data)

        local nameLabel = Instance.new("TextLabel")
        nameLabel.Name = "Name"
        nameLabel.Size = UDim2.new(1, -120, 0, 22)
        nameLabel.Position = UDim2.new(0, 64, 0, 7)
        nameLabel.BackgroundTransparency = 1
        nameLabel.Text = name
        nameLabel.TextColor3 = M3.OnSurface
        nameLabel.TextSize = 14
        nameLabel.Font = Enum.Font.GothamBold
        nameLabel.TextXAlignment = Enum.TextXAlignment.Left
        nameLabel.TextYAlignment = Enum.TextYAlignment.Center
        nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
        nameLabel.ZIndex = 3
        nameLabel.Parent = card

        local wearHint = Instance.new("TextLabel")
        wearHint.Name = "WearHint"
        wearHint.Size = UDim2.new(1, -120, 0, 16)
        wearHint.Position = UDim2.new(0, 64, 0, 29)
        wearHint.BackgroundTransparency = 1
        wearHint.Text = "Tap to wear | " .. (cupFitRigIsR6(data) and "R6" or "R15")
        wearHint.TextColor3 = M3.OnSurfaceFaint
        wearHint.TextSize = 11
        wearHint.Font = Enum.Font.Gotham
        wearHint.TextXAlignment = Enum.TextXAlignment.Left
        wearHint.TextYAlignment = Enum.TextYAlignment.Center
        wearHint.ZIndex = 3
        wearHint.Parent = card

        local moreBtn = Instance.new("TextButton")
        moreBtn.Name = "MoreBtn"
        moreBtn.Size = UDim2.new(0, 30, 0, 30)
        moreBtn.Position = UDim2.new(1, -42, 0.5, -15)
        moreBtn.BackgroundColor3 = M3.SurfaceHighest
        moreBtn.BackgroundTransparency = 1
        moreBtn.BorderSizePixel = 0
        moreBtn.Text = "···"
        moreBtn.TextColor3 = M3.OnSurfaceVariant
        moreBtn.TextSize = 14
        moreBtn.Font = Enum.Font.GothamBold
        moreBtn.AutoButtonColor = false
        moreBtn.ZIndex = 6
        moreBtn.Parent = card
        corner(10, moreBtn)
        moreBtn.MouseEnter:Connect(function()
            tween(moreBtn, {BackgroundTransparency = 0.15, TextColor3 = M3.OnSurface}, 0.1)
        end)
        moreBtn.MouseLeave:Connect(function()
            tween(moreBtn, {BackgroundTransparency = 1, TextColor3 = M3.OnSurfaceVariant}, 0.15)
        end)
        moreBtn.MouseButton1Click:Connect(function()
            openOptionsMenu(name, moreBtn)
        end)

        local cardButton = Instance.new("TextButton")
        cardButton.Name = "CardButton"
        cardButton.Size = UDim2.new(1, -52, 1, 0)
        cardButton.BackgroundTransparency = 1
        cardButton.Text = ""
        cardButton.AutoButtonColor = false
        cardButton.ZIndex = 2
        cardButton.Parent = card
        cardButton.MouseButton1Click:Connect(function()
            cupStore.Load(name)
        end)

        return card
    end

    local function createAddCard(order)
        local card = Instance.new("TextButton")
        card.Name = "AddCard"
        card.Size = UDim2.new(1, -8, 0, 48)
        card.BackgroundColor3 = M3.Surface
        card.BackgroundTransparency = 0.7
        card.BorderSizePixel = 0
        card.Text = ""
        card.AutoButtonColor = false
        card.LayoutOrder = order
        card.ZIndex = 2
        card.Parent = grid
        card.ClipsDescendants = true
        corner(12, card)
        local dashStroke = stroke(M3.GlassLine, 1, card, 0.9)
        frost(card, 12)

        local plus = Instance.new("TextLabel")
        plus.Size = UDim2.new(1, -16, 1, 0)
        plus.Position = UDim2.new(0, 16, 0, 0)
        plus.BackgroundTransparency = 1
        plus.Text = "+  Save current avatar"
        plus.TextColor3 = M3.OnSurfaceVariant
        plus.TextSize = 13
        plus.Font = Enum.Font.GothamBold
        plus.TextXAlignment = Enum.TextXAlignment.Left
        plus.TextYAlignment = Enum.TextYAlignment.Center
        plus.ZIndex = 3
        plus.Parent = card

        card.MouseEnter:Connect(function()
            tween(card, {BackgroundTransparency = 0.55}, 0.12)
            tween(dashStroke, {Color = M3.Accent, Transparency = 0.55}, 0.12)
            tween(plus, {TextColor3 = M3.OnSurface}, 0.12)
        end)
        card.MouseLeave:Connect(function()
            tween(card, {BackgroundTransparency = 0.7}, 0.15)
            tween(dashStroke, {Color = M3.GlassLine, Transparency = 0.9}, 0.15)
            tween(plus, {TextColor3 = M3.OnSurfaceVariant}, 0.15)
        end)
        card.MouseButton1Click:Connect(function() openModal("save") end)
        return card
    end

    refreshGrid = function()
        for _, child in pairs(grid:GetChildren()) do
            if child:IsA("Frame") or (child:IsA("TextButton") and child.Name == "AddCard") then child:Destroy() end
        end

        local names = {}
        for name in pairs(savedAvatars) do
            table.insert(names, name)
        end
        table.sort(names, function(a, b) return a:lower() < b:lower() end)
        for i, name in ipairs(names) do
            createAvatarGridCard(name, savedAvatars[name], i)
        end
        createAddCard(#names + 1)
        if CupStore._filterGrid then CupStore._filterGrid() end
    end

    guiCharacterConn = player.CharacterAdded:Connect(function()
        task.wait(1)
        if scriptUnloaded then return end
        if currentGui == sg then refreshGrid() end
    end)

    local dragging = false
    local dragStart, winStart
    local function beginDrag(input)
        dragging = true
        dragStart = input.Position
        winStart = mf.AbsolutePosition
    end
    titleBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            beginDrag(input)
        end
    end)
    CupStore.trackGuiConn(UserInputService.InputChanged:Connect(function(input)
        if scriptUnloaded then return end
        if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            local delta = input.Position - dragStart
            local cam = workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
            local size = mf.AbsoluteSize
            local x = math.clamp(winStart.X + delta.X, 0, math.max(vp.X - size.X, 0))
            local y = math.clamp(winStart.Y + delta.Y, 0, math.max(vp.Y - size.Y, 0))
            mf.Position = UDim2.fromOffset(x + size.X * 0.5, y + size.Y * 0.5)
        end
    end))
    CupStore.trackGuiConn(UserInputService.InputEnded:Connect(function(input)
        if scriptUnloaded then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            dragging = false
        end
    end))

    local function animateSheetOpen(overlay, box, extras)
        local finalTransparency = box.BackgroundTransparency
        overlay.BackgroundTransparency = 1
        box.BackgroundTransparency = 1
        local finalPos = box.Position
        box.Position = finalPos + UDim2.new(0, 0, 0, -14)
        for _, el in ipairs(extras or {}) do
            if el.Prop == "Stroke" then el.Obj.Transparency = 1
            elseif el.Prop == "Text" then el.Obj.TextTransparency = 1
            elseif el.Prop == "Bg" then el.Obj.BackgroundTransparency = 1 end
        end
        tween(overlay, {BackgroundTransparency = 0.45}, 0.16)
        tween(box, {BackgroundTransparency = finalTransparency, Position = finalPos}, 0.2, Enum.EasingStyle.Quart)
        task.delay(0.05, function()
            for _, el in ipairs(extras or {}) do
                if el.Prop == "Stroke" then tween(el.Obj, {Transparency = el.To}, 0.16)
                elseif el.Prop == "Text" then tween(el.Obj, {TextTransparency = el.To}, 0.16)
                elseif el.Prop == "Bg" then tween(el.Obj, {BackgroundTransparency = el.To}, 0.16) end
            end
        end)
    end

    local modal = Instance.new("Frame")
    modal.Name = "Modal"
    modal.Size = UDim2.new(1, 0, 1, 0)
    modal.BackgroundColor3 = M3.Backdrop
    modal.BackgroundTransparency = 0.45
    modal.BorderSizePixel = 0
    modal.ZIndex = 100
    modal.Visible = false
    modal.Parent = mf

    local modalBgBtn = Instance.new("TextButton")
    modalBgBtn.Name = "ModalBgBtn"
    modalBgBtn.Size = UDim2.new(1, 0, 1, 0)
    modalBgBtn.BackgroundTransparency = 1
    modalBgBtn.Text = ""
    modalBgBtn.ZIndex = 100
    modalBgBtn.Parent = modal

    local modalBox = Instance.new("Frame")
    modalBox.Name = "ModalBox"
    modalBox.Size = UDim2.new(0, 300, 0, 286)
    modalBox.Position = UDim2.new(0.5, -150, 0.5, -143)
    modalBox.BackgroundColor3 = M3.Surface
    modalBox.BackgroundTransparency = 0.06
    modalBox.BorderSizePixel = 0
    modalBox.ZIndex = 101
    modalBox.ClipsDescendants = true
    modalBox.Parent = modal
    corner(14, modalBox)
    local modalBoxStroke = stroke(M3.GlassLine, 1, modalBox, 0.74)

    local modalGrad = Instance.new("UIGradient")
    modalGrad.Name = "ModalGrad"
    modalGrad.Rotation = 90
    modalGrad.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, M3.GlassGradientTop),
        ColorSequenceKeypoint.new(0.5, M3.GlassTint),
        ColorSequenceKeypoint.new(1, M3.GlassGradientBot),
    })
    modalGrad.Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0.02),
        NumberSequenceKeypoint.new(1, 0.3),
    })
    modalGrad.Parent = modalBox

    local modalBoxBlocker = Instance.new("TextButton")
    modalBoxBlocker.Name = "Blocker"
    modalBoxBlocker.Size = UDim2.new(1, 0, 1, 0)
    modalBoxBlocker.BackgroundTransparency = 1
    modalBoxBlocker.Text = ""
    modalBoxBlocker.ZIndex = 101
    modalBoxBlocker.Parent = modalBox
    modalBoxBlocker.MouseButton1Click:Connect(function() end)
    local modalTitle = Instance.new("TextLabel")
    modalTitle.Name = "Title"
    modalTitle.Size = UDim2.new(1, -40, 0, 24)
    modalTitle.Position = UDim2.new(0, 20, 0, 16)
    modalTitle.BackgroundTransparency = 1
    modalTitle.Text = "New avatar"
    modalTitle.TextColor3 = M3.OnSurface
    modalTitle.TextSize = 15
    modalTitle.Font = Enum.Font.GothamBold
    modalTitle.TextXAlignment = Enum.TextXAlignment.Left
    modalTitle.ZIndex = 102
    modalTitle.Parent = modalBox

    local tabBar = Instance.new("Frame")
    tabBar.Name = "TabBar"
    tabBar.Size = UDim2.new(1, -40, 0, 32)
    tabBar.Position = UDim2.new(0, 20, 0, 48)
    tabBar.BackgroundColor3 = M3.Background
    tabBar.BackgroundTransparency = 0.55
    tabBar.BorderSizePixel = 0
    tabBar.ZIndex = 102
    tabBar.Parent = modalBox
    corner(9, tabBar)

    local tabIndicator = Instance.new("Frame")
    tabIndicator.Name = "Indicator"
    tabIndicator.Size = UDim2.new(1/3, -4, 1, -4)
    tabIndicator.Position = UDim2.new(0, 2, 0, 2)
    tabIndicator.BackgroundColor3 = M3.Primary
    tabIndicator.BorderSizePixel = 0
    tabIndicator.ZIndex = 102
    tabIndicator.Parent = tabBar
    corner(7, tabIndicator)
    animateGradient(
        tabIndicator,
        {
            ColorSequenceKeypoint.new(0, M3.PrimaryHover),
            ColorSequenceKeypoint.new(0.5, M3.Primary),
            ColorSequenceKeypoint.new(1, M3.PrimaryHover),
        },
        nil,
        1.1,
        0.4
    )
    local modalGradientLine = gradientLine(modalBox, UDim2.new(1, -40, 0, 1), UDim2.new(0, 20, 0, 82), 102, 1.5, 0.9)

    local btnTabSave = Instance.new("TextButton")
    btnTabSave.Name = "TabSave"
    btnTabSave.Size = UDim2.new(1/3, 0, 1, 0)
    btnTabSave.BackgroundTransparency = 1
    btnTabSave.Text = "Save"
    btnTabSave.TextColor3 = M3.OnPrimary
    btnTabSave.TextSize = 12
    btnTabSave.Font = Enum.Font.GothamBold
    btnTabSave.AutoButtonColor = false
    btnTabSave.ZIndex = 103
    btnTabSave.Parent = tabBar

    local btnTabCopy = Instance.new("TextButton")
    btnTabCopy.Name = "TabCopy"
    btnTabCopy.Size = UDim2.new(1/3, 0, 1, 0)
    btnTabCopy.Position = UDim2.new(1/3, 0, 0, 0)
    btnTabCopy.BackgroundTransparency = 1
    btnTabCopy.Text = "Copy"
    btnTabCopy.TextColor3 = M3.OnSurfaceVariant
    btnTabCopy.TextSize = 12
    btnTabCopy.Font = Enum.Font.GothamBold
    btnTabCopy.AutoButtonColor = false
    btnTabCopy.ZIndex = 103
    btnTabCopy.Parent = tabBar

    local btnTabId = Instance.new("TextButton")
    btnTabId.Name = "TabId"
    btnTabId.Size = UDim2.new(1/3, 0, 1, 0)
    btnTabId.Position = UDim2.new(2/3, 0, 0, 0)
    btnTabId.BackgroundTransparency = 1
    btnTabId.Text = "ID"
    btnTabId.TextColor3 = M3.OnSurfaceVariant
    btnTabId.TextSize = 12
    btnTabId.Font = Enum.Font.GothamBold
    btnTabId.AutoButtonColor = false
    btnTabId.ZIndex = 103
    btnTabId.Parent = tabBar

    local inputWrap = Instance.new("Frame")
    inputWrap.Name = "InputWrap"
    inputWrap.Size = UDim2.new(1, -40, 0, 38)
    inputWrap.Position = UDim2.new(0, 20, 0, 94)
    inputWrap.BackgroundColor3 = M3.Background
    inputWrap.BackgroundTransparency = 0.55
    inputWrap.BorderSizePixel = 0
    inputWrap.ZIndex = 102
    inputWrap.Parent = modalBox
    corner(9, inputWrap)
    local inputStroke = stroke(M3.OutlineVariant, 1, inputWrap, 0.5)

    local modalInput = Instance.new("TextBox")
    modalInput.Name = "Input"
    modalInput.Size = UDim2.new(1, -20, 1, 0)
    modalInput.Position = UDim2.new(0, 10, 0, 0)
    modalInput.BackgroundTransparency = 1
    modalInput.Text = ""
    modalInput.PlaceholderText = "Avatar name..."
    modalInput.TextColor3 = M3.OnSurface
    modalInput.PlaceholderColor3 = M3.OnSurfaceFaint
    modalInput.TextSize = 12
    modalInput.Font = Enum.Font.Gotham
    modalInput.TextXAlignment = Enum.TextXAlignment.Left
    modalInput.ClearTextOnFocus = false
    modalInput.ZIndex = 103
    modalInput.Parent = inputWrap

    modalInput.Focused:Connect(function() tween(inputStroke, {Color = M3.Accent, Transparency = 0}, 0.1) end)
    modalInput.FocusLost:Connect(function()
        tween(inputStroke, {Color = M3.OutlineVariant, Transparency = 0.5}, 0.15)
    end)

    local copyIdPfp = Instance.new("ImageLabel")
    copyIdPfp.Name = "CopyIdPfp"
    copyIdPfp.Size = UDim2.new(0, 28, 0, 28)
    copyIdPfp.Position = UDim2.new(0, 5, 0.5, -14)
    copyIdPfp.BackgroundColor3 = M3.SurfaceHighest
    copyIdPfp.BorderSizePixel = 0
    copyIdPfp.Image = ""
    copyIdPfp.Visible = false
    copyIdPfp.ZIndex = 103
    copyIdPfp.Parent = inputWrap
    corner(8, copyIdPfp)
    stroke(M3.GlassLine, 1, copyIdPfp, 0.8)

    local copyLoadBtn = Instance.new("TextButton")
    copyLoadBtn.Name = "CopyLoadBtn"
    copyLoadBtn.Size = UDim2.new(0, 54, 0, 28)
    copyLoadBtn.Position = UDim2.new(1, -60, 0.5, -14)
    copyLoadBtn.BackgroundColor3 = M3.Primary
    copyLoadBtn.BorderSizePixel = 0
    copyLoadBtn.Text = "Load"
    copyLoadBtn.TextColor3 = M3.OnPrimary
    copyLoadBtn.TextSize = 11
    copyLoadBtn.Font = Enum.Font.GothamBold
    copyLoadBtn.AutoButtonColor = false
    copyLoadBtn.Visible = false
    copyLoadBtn.ZIndex = 103
    copyLoadBtn.Parent = inputWrap
    corner(8, copyLoadBtn)
    stroke(M3.Primary, 1, copyLoadBtn, 0.5)

    copyLoadBtn.MouseEnter:Connect(function()
        tween(copyLoadBtn, {BackgroundColor3 = M3.PrimaryHover}, 0.1)
    end)
    copyLoadBtn.MouseLeave:Connect(function()
        tween(copyLoadBtn, {BackgroundColor3 = M3.Primary}, 0.15)
    end)

    local playerList = Instance.new("ScrollingFrame")
    playerList.Name = "PlayerList"
    playerList.Size = UDim2.new(1, -40, 0, 118)
    playerList.Position = UDim2.new(0, 20, 0, 94)
    playerList.BackgroundTransparency = 1
    playerList.BorderSizePixel = 0
    playerList.ScrollBarThickness = 3
    playerList.ScrollBarImageColor3 = M3.Accent
    playerList.ScrollBarImageTransparency = 0.3
    playerList.CanvasSize = UDim2.new(0, 0, 0, 0)
    playerList.AutomaticCanvasSize = Enum.AutomaticSize.Y
    playerList.Visible = false
    playerList.ZIndex = 102
    playerList.Parent = modalBox

    local playerListLayout = Instance.new("UIListLayout")
    playerListLayout.Padding = UDim.new(0, 6)
    playerListLayout.SortOrder = Enum.SortOrder.LayoutOrder
    playerListLayout.Parent = playerList

    local btnCancelModal = Instance.new("TextButton")
    btnCancelModal.Name = "BtnCancel"
    btnCancelModal.Size = UDim2.new(0, 120, 0, 40)
    btnCancelModal.Position = UDim2.new(0, 20, 1, -54)
    btnCancelModal.BackgroundColor3 = M3.SurfaceHigh
    btnCancelModal.BorderSizePixel = 0
    btnCancelModal.Text = "Cancel"
    btnCancelModal.TextColor3 = M3.OnSurface
    btnCancelModal.TextSize = 13
    btnCancelModal.Font = Enum.Font.GothamMedium
    btnCancelModal.AutoButtonColor = false
    btnCancelModal.ZIndex = 102
    btnCancelModal.Parent = modalBox
    corner(12, btnCancelModal)
    stroke(M3.GlassLine, 1, btnCancelModal, 0.9)

    local btnSaveModal = Instance.new("TextButton")
    btnSaveModal.Name = "BtnSave"
    btnSaveModal.Size = UDim2.new(0, 120, 0, 40)
    btnSaveModal.Position = UDim2.new(1, -140, 1, -54)
    btnSaveModal.BackgroundColor3 = M3.Primary
    btnSaveModal.BorderSizePixel = 0
    btnSaveModal.Text = "Save"
    btnSaveModal.TextColor3 = M3.OnPrimary
    btnSaveModal.TextSize = 13
    btnSaveModal.Font = Enum.Font.GothamBold
    btnSaveModal.AutoButtonColor = false
    btnSaveModal.ZIndex = 102
    btnSaveModal.Parent = modalBox
    corner(12, btnSaveModal)
    stroke(M3.Primary, 1, btnSaveModal, 0.6)

    btnCancelModal.MouseEnter:Connect(function() tween(btnCancelModal, {BackgroundColor3 = M3.SurfaceHighest}, 0.1) end)
    btnCancelModal.MouseLeave:Connect(function() tween(btnCancelModal, {BackgroundColor3 = M3.SurfaceHigh}, 0.15) end)
    btnSaveModal.MouseEnter:Connect(function() tween(btnSaveModal, {BackgroundColor3 = M3.PrimaryHover}, 0.1) end)
    btnSaveModal.MouseLeave:Connect(function() tween(btnSaveModal, {BackgroundColor3 = M3.Primary}, 0.15) end)
    local toast = Instance.new("Frame")
    toast.Name = "Toast"
    toast.Size = UDim2.new(0, 230, 0, 38)
    toast.Position = UDim2.new(0.5, -115, 1, -40)
    toast.BackgroundColor3 = M3.Surface
    toast.BackgroundTransparency = 0.72
    toast.BorderSizePixel = 0
    toast.ZIndex = 60
    toast.Active = false
    toast.Visible = false
    toast.Parent = mf
    corner(12, toast)
    stroke(M3.GlassLine, 1, toast, 0.88)
    frost(toast, 12)

    local toastLabel = Instance.new("TextLabel")
    toastLabel.Name = "Label"
    toastLabel.Size = UDim2.new(1, -20, 1, 0)
    toastLabel.Position = UDim2.new(0, 10, 0, 0)
    toastLabel.BackgroundTransparency = 1
    toastLabel.Text = ""
    toastLabel.TextColor3 = M3.OnSurface
    toastLabel.TextSize = 11
    toastLabel.Font = Enum.Font.GothamMedium
    toastLabel.TextWrapped = true
    toastLabel.Active = false
    toastLabel.ZIndex = 61
    toastLabel.Parent = toast

    local toastConn = nil
    local toastToken = 0
    showToast = function(msg)
        if scriptUnloaded then return end
        toastToken = toastToken + 1
        local token = toastToken
        if toastConn then
            pcall(function() toastConn:Cancel() end)
            toastConn = nil
        end
        toastLabel.Text = tostring(msg or "")
        local toastZ = modal.Visible and 300 or 60
        toast.ZIndex = toastZ
        toastLabel.ZIndex = toastZ + 1
        toast.Visible = true
        toast.Position = UDim2.new(0.5, -115, 1, -40)
        toast.BackgroundTransparency = 0.72
        tween(toast, {Position = UDim2.new(0.5, -115, 1, -56), BackgroundTransparency = 0.38}, 0.18)
        toastConn = task.delay(2.2, function()
            if token ~= toastToken or scriptUnloaded then return end
            tween(toast, {Position = UDim2.new(0.5, -115, 1, -40), BackgroundTransparency = 0.72}, 0.2)
            task.delay(0.22, function()
                if token == toastToken then toast.Visible = false end
            end)
        end)
    end
    showToastRef = showToast

    local modalMode = "save"
    local modalRenameTarget = nil
    local saveNameDraft = ""
    local copyIdDraft = ""
    local copyIdTarget = nil
    local copyIdUser = nil
    local copyIdOutfits = {}
    local copyIdOutfitsLoading = false
    local copyIdOutfitsError = false
    local copyIdToken = 0
    local copyIdLoading = false
    local idTabActive = false
    local activeTab = "save"

    local function animateModalOpen()
        animateSheetOpen(modal, modalBox, {{Obj = modalBoxStroke, Prop = "Stroke", To = 0.9}})
    end

    copyPlayerAvatar = function(plr)
        local baseName, name, n = plr.Name, plr.Name, 1
        while savedAvatars[name] do
            n = n + 1
            name = baseName .. " (" .. n .. ")"
        end
        local char = plr.Character
        local saved = false
        if char then
            saved = cupStore.Save(name, char)
        end
        if not saved and plr.UserId and plr.UserId > 0 then
            local data = cupCaptureAvatarForUserId(plr.UserId, 12)
            if data then
                saved = cupStore.SaveData(name, data)
            end
        end
        if saved then
            refreshGrid()
            closeModal()
        elseif showToast then
            showToast("Could not copy that fit")
        end
    end

    local selectedCopyPlayers = {}
    local function updateCopySaveBtn()
        local n = 0
        for _ in pairs(selectedCopyPlayers) do n = n + 1 end
        btnSaveModal.Text = n > 0 and ("Save (" .. n .. ")") or "Save"
    end
    local function saveSelectedPlayers()
        local total = 0
        for _ in pairs(selectedCopyPlayers) do total = total + 1 end
        if total == 0 then
            if showToast then showToast("Select a fit to save") end
            return
        end
        local done = 0
        for plr in pairs(selectedCopyPlayers) do
            local plrName = "Avatar"
            pcall(function() plrName = plr.Name end)
            local baseName, name, n = plrName, plrName, 1
            while savedAvatars[name] do
                n = n + 1
                name = baseName .. " (" .. n .. ")"
            end
            local plrData, char, userId, outfitId = nil, nil, nil, nil
            pcall(function() plrData = plr.data end)
            pcall(function() char = plr.Character end)
            pcall(function() userId = plr.UserId end)
            pcall(function() outfitId = plr.outfitId end)
            local saved = false
            if plrData then
                saved = cupStore.SaveData(name, plrData)
            elseif char then
                saved = cupStore.Save(name, char, true)
            end
            if not saved and outfitId then
                local data = cupHttp.CaptureOutfit(outfitId, 12)
                if data then
                    saved = cupStore.SaveData(name, data)
                end
            elseif not saved and userId and userId > 0 then
                local data = cupCaptureAvatarForUserId(userId, 12)
                if data then
                    saved = cupStore.SaveData(name, data)
                end
            end
            if saved then done = done + 1 end
            task.wait(0.1)
        end
        if done == 0 then
            if showToast then showToast("Could not copy that fit") end
            return
        end
        selectedCopyPlayers = {}
        copyIdTarget = nil
        copyIdUser = nil
        copyIdOutfits = {}
        copyIdOutfitsLoading = false
        copyIdOutfitsError = false
        copyIdDraft = ""
        refreshGrid()
        closeModal()
        if showToast then
            showToast(done == 1 and "Saved 1 fit" or ("Saved " .. done .. " fits"))
        end
    end

    local function makeCopyRow(displayName, username, userId, selected, onToggle, layoutOrder, rowKey, thumbImage)
        local row = Instance.new("TextButton")
        row.Name = "PlayerRow_" .. tostring(rowKey or userId)
        row.Size = UDim2.new(1, 0, 0, 44)
        row.BackgroundColor3 = M3.SurfaceHigh
        row.BackgroundTransparency = 0.4
        row.Text = ""
        row.AutoButtonColor = false
        row.LayoutOrder = layoutOrder or 0
        row.ZIndex = 103
        row.Parent = playerList
        corner(10, row)
        local rowStroke = stroke(M3.GlassLine, 1, row, 0.9)

        local thumb = Instance.new("ImageLabel")
        thumb.Name = "Headshot"
        thumb.Size = UDim2.new(0, 30, 0, 30)
        thumb.Position = UDim2.new(0, 7, 0.5, -15)
        thumb.BackgroundColor3 = M3.SurfaceHighest
        thumb.BorderSizePixel = 0
        thumb.ZIndex = 104
        thumb.Parent = row
        local headshot = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(userId) .. "&w=150&h=150"
        thumb.Image = thumbImage or headshot
        if thumbImage then
            -- rbxthumb Outfit images are engine-rendered. If a thumbnail
            -- genuinely fails, fall back to the user's headshot so the row is
            -- never blank. (The old fixed delay could replace a slow outfit
            -- image with the pfp before it finished loading.)
            task.spawn(function()
                local preloadOk = pcall(function()
                    ContentProvider:PreloadAsync({thumb}, function(_, status)
                        if not thumb.Parent then return end
                        if status == Enum.AssetFetchStatus.Success then
                            thumb.Image = thumbImage
                        else
                            thumb.Image = headshot
                        end
                    end)
                end)
                if not preloadOk and thumb.Parent then
                    task.wait(5)
                    if thumb.Parent then
                        local loaded = false
                        pcall(function() loaded = thumb.IsLoaded end)
                        if not loaded then thumb.Image = headshot end
                    end
                end
            end)
        end
        corner(15, thumb)
        stroke(M3.GlassLine, 1, thumb, 0.82)

        local nameLabel = Instance.new("TextLabel")
        nameLabel.Name = "Name"
        nameLabel.Size = UDim2.new(1, -92, 0, 18)
        nameLabel.Position = UDim2.new(0, 45, 0, 5)
        nameLabel.BackgroundTransparency = 1
        nameLabel.Text = displayName
        nameLabel.TextColor3 = M3.OnSurface
        nameLabel.TextSize = 12
        nameLabel.Font = Enum.Font.GothamMedium
        nameLabel.TextXAlignment = Enum.TextXAlignment.Left
        nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
        nameLabel.ZIndex = 104
        nameLabel.Parent = row

        local userLabel = Instance.new("TextLabel")
        userLabel.Name = "Username"
        userLabel.Size = UDim2.new(1, -92, 0, 14)
        userLabel.Position = UDim2.new(0, 45, 0, 23)
        userLabel.BackgroundTransparency = 1
        userLabel.Text = "@" .. username
        userLabel.TextColor3 = M3.OnSurfaceFaint
        userLabel.TextSize = 10
        userLabel.Font = Enum.Font.Gotham
        userLabel.TextXAlignment = Enum.TextXAlignment.Left
        userLabel.ZIndex = 104
        userLabel.Parent = row

        local check = Instance.new("TextLabel")
        check.Name = "Check"
        check.Size = UDim2.new(0, 20, 1, 0)
        check.Position = UDim2.new(1, -28, 0, 0)
        check.BackgroundTransparency = 1
        check.Text = "✓"
        check.TextColor3 = M3.OnPrimary
        check.TextSize = 14
        check.Font = Enum.Font.GothamBold
        check.Visible = false
        check.ZIndex = 104
        check.Parent = row

        local function applySelected(state)
            selected = state
            if state then
                tween(row, {BackgroundColor3 = M3.Accent, BackgroundTransparency = 0}, 0.12)
                tween(rowStroke, {Color = M3.Accent, Transparency = 0.3}, 0.12)
                tween(nameLabel, {TextColor3 = M3.OnPrimary}, 0.12)
                tween(userLabel, {TextColor3 = M3.OnSurfaceFaint}, 0.12)
                check.Visible = true
            else
                tween(row, {BackgroundColor3 = M3.SurfaceHigh, BackgroundTransparency = 0.4}, 0.15)
                tween(rowStroke, {Color = M3.GlassLine, Transparency = 0.9}, 0.15)
                tween(nameLabel, {TextColor3 = M3.OnSurface}, 0.15)
                tween(userLabel, {TextColor3 = M3.OnSurfaceFaint}, 0.15)
                check.Visible = false
            end
            if onToggle then onToggle(state) end
            updateCopySaveBtn()
        end

        row.MouseEnter:Connect(function()
            if selected then return end
            tween(row, {BackgroundTransparency = 0.22}, 0.1)
        end)
        row.MouseLeave:Connect(function()
            if selected then return end
            tween(row, {BackgroundTransparency = 0.4}, 0.15)
        end)
        row.MouseButton1Click:Connect(function()
            applySelected(not selected)
        end)
        if selected then applySelected(true) end
        return row
    end

    populatePlayerList = function()
        for _, c in pairs(playerList:GetChildren()) do
            if c:IsA("TextButton") or c:IsA("TextLabel") or c:IsA("Frame") then c:Destroy() end
        end
        local function addInfo(text)
            local empty = Instance.new("TextLabel")
            empty.Name = "EmptyLabel"
            empty.Size = UDim2.new(1, 0, 0, 34)
            empty.BackgroundTransparency = 1
            empty.Text = text
            empty.TextColor3 = M3.OnSurfaceFaint
            empty.TextSize = 11
            empty.Font = Enum.Font.Gotham
            empty.TextWrapped = true
            empty.ZIndex = 103
            empty.Parent = playerList
        end

        local others = 0
        if activeTab == "id" then
            local user = copyIdUser
            if user then
                local target = copyIdTarget
                if target then
                    others = others + 1
                    makeCopyRow(user.DisplayName or user.Name, user.Name .. " | current fit", user.UserId,
                        selectedCopyPlayers[target] == true, function(state)
                            selectedCopyPlayers[target] = state or nil
                        end, -1, "current")
                end
                for index, outfit in ipairs(copyIdOutfits) do
                    others = others + 1
                    local outfitTarget = outfit.target
                    makeCopyRow(outfit.name, user.Name .. " | saved outfit", user.UserId,
                        selectedCopyPlayers[outfitTarget] == true, function(state)
                            selectedCopyPlayers[outfitTarget] = state or nil
                        end, index, "outfit_" .. tostring(outfit.id),
                        "rbxthumb://type=Outfit&id=" .. tostring(outfit.id) .. "&w=150&h=150")
                end
                if copyIdOutfitsLoading then
                    addInfo("Loading saved outfits...")
                elseif copyIdOutfitsError then
                    addInfo("Could not load saved outfits - tap Load to retry")
                elseif not copyIdLoading and #copyIdOutfits == 0 and others > 0 then
                    addInfo("No saved outfits found for this user")
                elseif copyIdLoading and others == 0 then
                    addInfo("Loading avatar...")
                end
            else
                if copyIdLoading then
                    addInfo("Looking up user...")
                else
                    addInfo("Enter a username or Player ID above")
                end
            end
            return
        end
        for _, plr in pairs(Players:GetPlayers()) do
            if plr ~= player then
                others = others + 1
                makeCopyRow(plr.DisplayName, plr.Name, plr.UserId, selectedCopyPlayers[plr] == true, function(state)
                    selectedCopyPlayers[plr] = state or nil
                end, 0)
            end
        end
        if others == 0 then
            local empty = Instance.new("TextLabel")
            empty.Name = "EmptyLabel"
            empty.Size = UDim2.new(1, 0, 0, 60)
            empty.BackgroundTransparency = 1
            empty.Text = "No other players here"
            empty.TextColor3 = M3.OnSurfaceFaint
            empty.TextSize = 11
            empty.Font = Enum.Font.Gotham
            empty.ZIndex = 103
            empty.Parent = playerList
        end
    end

    local function loadCopyId()
        if copyIdLoading then return end
        local typed = modalInput.Text:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^@", "")
        if typed == "" then
            showToast("Enter a username or Player ID")
            modalInput:CaptureFocus()
            return
        end

        copyIdToken = copyIdToken + 1
        local token = copyIdToken
        copyIdLoading = true
        copyLoadBtn.Text = "..."

        local oldTarget = copyIdTarget
        if oldTarget then selectedCopyPlayers[oldTarget] = nil end
        copyIdTarget = nil
        copyIdUser = nil
        copyIdOutfits = {}
        copyIdOutfitsLoading = false
        copyIdOutfitsError = false
        copyIdPfp.Image = ""
        copyIdPfp.Visible = false
        populatePlayerList()
        updateCopySaveBtn()

        task.spawn(function()
            -- Accept a numeric ID, a profile URL, or a username.
            local userId = cupHttp.ResolveUserId(typed)
            if token ~= copyIdToken then return end
            if not userId then
                copyIdLoading = false
                copyLoadBtn.Text = "Load"
                populatePlayerList()
                local numeric = tonumber(typed:match("users/(%d+)") or typed)
                if numeric then
                    showToast("Could not load that Player ID - try again")
                else
                    -- Roblox rate-limits username lookups; a numeric ID
                    -- always goes straight through.
                    showToast("Username lookup failed - try again or use the Player ID")
                end
                return
            end

            copyIdPfp.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(userId) .. "&w=150&h=150"
            copyIdPfp.Visible = true

            local name = "Player " .. tostring(userId)
            pcall(function()
                local fetched = Players:GetNameFromUserIdAsync(userId)
                if fetched and fetched ~= "" then name = fetched end
            end)
            if token ~= copyIdToken then return end

            copyIdUser = {Name = name, DisplayName = name, UserId = userId}
            copyIdOutfitsLoading = true
            populatePlayerList()

            -- Load the worn fit and the saved outfit list at the same time so
            -- a slow/rate-limited avatar API does not hide the outfits.
            local currentData = nil
            local pending = 2
            local function finishOne()
                pending = pending - 1
                if pending > 0 or token ~= copyIdToken then return end
                populatePlayerList()
                updateCopySaveBtn()
                if currentData then
                    if copyIdOutfitsError then
                        showToast("Loaded " .. name .. " - saved outfits unavailable")
                    else
                        local extra = #copyIdOutfits > 0 and (" + " .. #copyIdOutfits .. " outfits") or ""
                        showToast("Loaded " .. name .. extra)
                    end
                elseif #copyIdOutfits > 0 then
                    showToast("Loaded " .. #copyIdOutfits .. " outfits for " .. name)
                else
                    showToast("Could not load that avatar - try again")
                end
            end

            task.spawn(function()
                local data = cupCaptureAvatarForUserId(userId, 10)
                if token ~= copyIdToken then return end
                if data then
                    currentData = data
                    local target = {Name = name, DisplayName = name, UserId = userId, data = data}
                    copyIdTarget = target
                    if activeTab == "id" then selectedCopyPlayers[target] = true end
                end
                -- Re-enable Load as soon as the avatar attempt is over; the
                -- outfit fetch has its own "Loading saved outfits..." row and
                -- must never lock the button.
                copyIdLoading = false
                copyLoadBtn.Text = "Load"
                populatePlayerList()
                updateCopySaveBtn()
                finishOne()
            end)

            task.spawn(function()
                -- Fails quietly if the executor cannot reach the avatar API.
                local outfits = cupHttp.FetchUserOutfits(userId)
                if token ~= copyIdToken then return end
                copyIdOutfits = {}
                copyIdOutfitsError = outfits == nil
                for _, outfit in ipairs(outfits or {}) do
                    table.insert(copyIdOutfits, {
                        id = outfit.id,
                        name = outfit.name,
                        target = {
                            Name = name .. " - " .. outfit.name,
                            DisplayName = outfit.name,
                            UserId = userId,
                            outfitId = outfit.id,
                        },
                    })
                end
                copyIdOutfitsLoading = false
                if activeTab == "id" then
                    populatePlayerList()
                    updateCopySaveBtn()
                end
                finishOne()
            end)
        end)
    end

    copyLoadBtn.MouseButton1Click:Connect(loadCopyId)

    local function updateCopyIdPreview()
        local typed = modalInput.Text:gsub("^%s+", ""):gsub("%s+$", "")
        local typedId = tonumber(typed:match("users/(%d+)") or typed)
        if typedId and typedId > 0 then
            copyIdPfp.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(typedId) .. "&w=150&h=150"
            copyIdPfp.Visible = true
        elseif copyIdUser then
            copyIdPfp.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(copyIdUser.UserId) .. "&w=150&h=150"
            copyIdPfp.Visible = true
        elseif copyIdTarget then
            copyIdPfp.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(copyIdTarget.UserId) .. "&w=150&h=150"
            copyIdPfp.Visible = true
        else
            copyIdPfp.Image = ""
            copyIdPfp.Visible = false
        end
    end

    modalInput:GetPropertyChangedSignal("Text"):Connect(function()
        if not idTabActive then return end
        if copyIdLoading or copyIdOutfitsLoading then
            copyIdToken = copyIdToken + 1
            copyIdLoading = false
            copyIdOutfitsLoading = false
            copyIdOutfitsError = false
            copyLoadBtn.Text = "Load"
            populatePlayerList()
        end
        updateCopyIdPreview()
    end)

    setModalTab = function(tab)
        if modal.Visible then
            if activeTab == "id" then
                copyIdDraft = modalInput.Text
            elseif activeTab == "save" then
                saveNameDraft = modalInput.Text
            end
        end
        activeTab = tab
        if tab == "save" then
            idTabActive = false
            tween(tabIndicator, {Position = UDim2.new(0, 2, 0, 2)}, 0.14)
            btnTabSave.TextColor3 = M3.OnPrimary
            btnTabCopy.TextColor3 = M3.OnSurfaceVariant
            btnTabId.TextColor3 = M3.OnSurfaceVariant
            inputWrap.Visible = true
            inputWrap.Position = UDim2.new(0, 20, 0, 94)
            copyIdPfp.Visible = false
            copyLoadBtn.Visible = false
            modalInput.Size = UDim2.new(1, -20, 1, 0)
            modalInput.Position = UDim2.new(0, 10, 0, 0)
            modalInput.PlaceholderText = "Avatar name..."
            modalInput.Text = saveNameDraft
            playerList.Visible = false
            playerList.Position = UDim2.new(0, 20, 0, 94)
            playerList.Size = UDim2.new(1, -40, 0, 118)
            modalBox.Size = UDim2.new(0, 300, 0, 286)
            modalBox.Position = UDim2.new(0.5, -150, 0.5, -143)
            btnSaveModal.Visible = true
            selectedCopyPlayers = {}
            updateCopySaveBtn()
        elseif tab == "copy" then
            idTabActive = false
            tween(tabIndicator, {Position = UDim2.new(1/3, 2, 0, 2)}, 0.14)
            btnTabCopy.TextColor3 = M3.OnPrimary
            btnTabSave.TextColor3 = M3.OnSurfaceVariant
            btnTabId.TextColor3 = M3.OnSurfaceVariant
            inputWrap.Visible = false
            copyIdPfp.Visible = false
            copyLoadBtn.Visible = false
            playerList.Visible = true
            playerList.Position = UDim2.new(0, 20, 0, 94)
            playerList.Size = UDim2.new(1, -40, 0, 118)
            modalBox.Size = UDim2.new(0, 300, 0, 286)
            modalBox.Position = UDim2.new(0.5, -150, 0.5, -143)
            btnSaveModal.Visible = true
            selectedCopyPlayers = {}
            populatePlayerList()
            updateCopySaveBtn()
        else
            tween(tabIndicator, {Position = UDim2.new(2/3, 2, 0, 2)}, 0.14)
            btnTabId.TextColor3 = M3.OnPrimary
            btnTabSave.TextColor3 = M3.OnSurfaceVariant
            btnTabCopy.TextColor3 = M3.OnSurfaceVariant
            inputWrap.Visible = true
            inputWrap.Position = UDim2.new(0, 20, 0, 94)
            copyLoadBtn.Visible = true
            local pfpUser = copyIdUser or copyIdTarget
            copyIdPfp.Visible = pfpUser ~= nil
            if pfpUser then
                copyIdPfp.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(pfpUser.UserId) .. "&w=150&h=150"
            end
            modalInput.Size = UDim2.new(1, -102, 1, 0)
            modalInput.Position = UDim2.new(0, 38, 0, 0)
            modalInput.PlaceholderText = "Username or Player ID..."
            modalInput.Text = copyIdDraft
            if copyIdDraft == "" then
                if copyIdUser then
                    modalInput.Text = copyIdUser.Name
                elseif copyIdTarget then
                    modalInput.Text = tostring(copyIdTarget.UserId)
                end
            end
            idTabActive = true
            updateCopyIdPreview()
            playerList.Visible = true
            playerList.Position = UDim2.new(0, 20, 0, 138)
            playerList.Size = UDim2.new(1, -40, 0, 150)
            modalBox.Size = UDim2.new(0, 300, 0, 344)
            modalBox.Position = UDim2.new(0.5, -150, 0.5, -172)
            btnSaveModal.Visible = true
            selectedCopyPlayers = {}
            if copyIdTarget then selectedCopyPlayers[copyIdTarget] = true end
            populatePlayerList()
            updateCopySaveBtn()
        end
    end

    btnTabSave.MouseButton1Click:Connect(function() setModalTab("save") end)
    btnTabCopy.MouseButton1Click:Connect(function() setModalTab("copy") end)
    btnTabId.MouseButton1Click:Connect(function() setModalTab("id") end)
    openModal = function(mode, prefillName)
        modalMode = mode or "save"
        modalRenameTarget = prefillName
        idTabActive = false
        copyIdLoading = false
        copyIdOutfitsLoading = false
        copyIdOutfitsError = false
        if modalMode == "rename" then
            modalTitle.Text = "Rename avatar"
            tabBar.Visible = false
            modalGradientLine.Visible = false
            copyIdPfp.Visible = false
            copyLoadBtn.Visible = false
            inputWrap.Position = UDim2.new(0, 20, 0, 52)
            inputWrap.Visible = true
            modalInput.Size = UDim2.new(1, -20, 1, 0)
            modalInput.Position = UDim2.new(0, 10, 0, 0)
            modalInput.PlaceholderText = "Avatar name..."
            playerList.Visible = false
            btnSaveModal.Visible = true
            btnSaveModal.Text = "Rename"
            modalBox.Size = UDim2.new(0, 300, 0, 156)
            modalBox.Position = UDim2.new(0.5, -150, 0.5, -78)
            modalInput.Text = prefillName or ""
        else
            modalTitle.Text = "New avatar"
            tabBar.Visible = true
            modalGradientLine.Visible = true
            inputWrap.Position = UDim2.new(0, 20, 0, 94)
            btnSaveModal.Text = "Save"
            modalBox.Size = UDim2.new(0, 300, 0, 286)
            modalBox.Position = UDim2.new(0.5, -150, 0.5, -143)
            copyIdToken = copyIdToken + 1
            copyIdLoading = false
            copyIdTarget = nil
            copyIdDraft = ""
            copyLoadBtn.Text = "Load"
            copyIdPfp.Image = ""
            copyIdPfp.Visible = false
            modalInput.Text = ""
            setModalTab("save")
        end
        modal.Visible = true
        animateModalOpen()
        if modalMode ~= "rename" then modalInput:CaptureFocus() end
    end

    closeModal = function()
        idTabActive = false
        copyIdToken = copyIdToken + 1
        copyIdLoading = false
        copyIdOutfitsLoading = false
        copyIdOutfitsError = false
        copyLoadBtn.Text = "Load"
        modal.Visible = false
    end

    btnCancelModal.MouseButton1Click:Connect(closeModal)
    modalBgBtn.MouseButton1Click:Connect(closeModal)

    local function attemptSave()
        if (activeTab == "copy" or activeTab == "id") and modalMode ~= "rename" then
            saveSelectedPlayers()
            return
        end
        local name = modalInput.Text:gsub("^%s+", ""):gsub("%s+$", "")
        if name == "" then
            modalInput:CaptureFocus()
            return
        end

        if modalMode == "rename" then
            local oldName = modalRenameTarget
            if name == oldName then
                closeModal()
                return
            end
            if savedAvatars[name] then
                modalInput:CaptureFocus()
                return
            end
            local data = savedAvatars[oldName]
            if not data then
                closeModal()
                return
            end
            savedAvatars[oldName] = nil
            data.savedName = name
            savedAvatars[name] = data
            if settings.autoloadR15 == oldName or settings.autoloadR6 == oldName then
                if settings.autoloadR15 == oldName then settings.autoloadR15 = name end
                if settings.autoloadR6 == oldName then settings.autoloadR6 = name end
                saveSettings()
            end
            saveSaves()
            refreshAutoloadLabel()
            refreshGrid()
            closeModal()
            return
        end

        if savedAvatars[name] then
            modalInput:CaptureFocus()
            return
        end
        if cupStore.Save(name) then
            refreshGrid()
            closeModal()
        end
    end

    btnSaveModal.MouseButton1Click:Connect(attemptSave)
    modalInput.FocusLost:Connect(function(enterPressed)
        if enterPressed then
            if idTabActive then
                loadCopyId()
            else
                attemptSave()
            end
        end
    end)

    -- Building this menu uses many locals; keeping it in its own function
    -- avoids the 200-register limit on older Luau builds (Delta/Android).
    local function buildOptionsMenu()
        local optionsMenu = Instance.new("Frame")
        optionsMenu.Name = "OptionsMenu"
        optionsMenu.Size = UDim2.new(0, 148, 0, 120)
        optionsMenu.BackgroundColor3 = M3.Surface
        optionsMenu.BackgroundTransparency = 0
        optionsMenu.BorderSizePixel = 0
        optionsMenu.Visible = false
        optionsMenu.ZIndex = 200
        optionsMenu.Parent = mf
        optionsMenu.ClipsDescendants = true
        corner(12, optionsMenu)
        stroke(M3.GlassLine, 1, optionsMenu, 0.8)

        local optionsGrad = Instance.new("UIGradient")
        optionsGrad.Name = "MenuGrad"
        optionsGrad.Rotation = 90
        optionsGrad.Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, M3.GlassGradientTop),
            ColorSequenceKeypoint.new(0.55, M3.GlassTint),
            ColorSequenceKeypoint.new(1, M3.GlassGradientBot),
        })
        optionsGrad.Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 0.02),
            NumberSequenceKeypoint.new(1, 0.18),
        })
        optionsGrad.Parent = optionsMenu

        local optionsScale = Instance.new("UIScale")
        optionsScale.Name = "AnimScale"
        optionsScale.Parent = optionsMenu

        local optionsMenuPad = Instance.new("UIPadding")
        optionsMenuPad.PaddingTop = UDim.new(0, 7)
        optionsMenuPad.PaddingBottom = UDim.new(0, 7)
        optionsMenuPad.PaddingLeft = UDim.new(0, 6)
        optionsMenuPad.PaddingRight = UDim.new(0, 6)
        optionsMenuPad.Parent = optionsMenu

        local optionsMenuBg = Instance.new("TextButton")
        optionsMenuBg.Name = "OptionsMenuBg"
        optionsMenuBg.Size = UDim2.new(1, 0, 1, 0)
        optionsMenuBg.BackgroundColor3 = M3.Backdrop
        optionsMenuBg.BackgroundTransparency = 0.82
        optionsMenuBg.Text = ""
        optionsMenuBg.AutoButtonColor = false
        optionsMenuBg.ZIndex = 150
        optionsMenuBg.Visible = false
        optionsMenuBg.Parent = mf

        local optionsMenuToken = 0
        local optionsScaleTween = nil
        local function animateOptionsScale(target, time)
            if optionsScaleTween then optionsScaleTween:Cancel() end
            optionsScaleTween = TweenService:Create(
                optionsScale,
                TweenInfo.new(time, Enum.EasingStyle.Quart, Enum.EasingDirection.Out),
                {Scale = target}
            )
            optionsScaleTween:Play()
        end

        local function closeOptionsMenu(instant)
            optionsMenuToken = optionsMenuToken + 1
            local token = optionsMenuToken
            optionsMenuBg.Visible = false
            if resetDeleteConfirm then resetDeleteConfirm() end
            if instant then
                if optionsScaleTween then optionsScaleTween:Cancel() end
                optionsMenu.Visible = false
                optionsMenu.BackgroundTransparency = 0
                optionsScale.Scale = 1
                return
            end
            animateOptionsScale(0.92, 0.12)
            tween(optionsMenu, {BackgroundTransparency = 0.3}, 0.12)
            task.delay(0.13, function()
                if token == optionsMenuToken then
                    optionsMenu.Visible = false
                    optionsMenu.BackgroundTransparency = 0
                    optionsScale.Scale = 1
                end
            end)
        end
        optionsMenuBg.MouseButton1Click:Connect(function()
            closeOptionsMenu()
        end)

        local optionsMenuLayout = Instance.new("UIListLayout")
        optionsMenuLayout.Padding = UDim.new(0, 2)
        optionsMenuLayout.SortOrder = Enum.SortOrder.LayoutOrder
        optionsMenuLayout.Parent = optionsMenu

        local optionsMenuTarget = nil

        local function makeMenuOption(text, color, order)
            local btn = Instance.new("TextButton")
            btn.Name = "Opt_" .. text
            btn.Size = UDim2.new(1, 0, 0, 34)
            btn.BackgroundColor3 = M3.SurfaceHighest
            btn.BackgroundTransparency = 1
            btn.Text = text
            btn.TextColor3 = color
            btn.TextSize = 12
            btn.Font = Enum.Font.GothamMedium
            btn.TextXAlignment = Enum.TextXAlignment.Left
            btn.AutoButtonColor = false
            btn.ZIndex = 201
            btn.LayoutOrder = order
            btn.Parent = optionsMenu
            corner(8, btn)
            local btnStroke = stroke(M3.GlassLine, 1, btn, 1)

            local btnPad = Instance.new("UIPadding")
            btnPad.PaddingLeft = UDim.new(0, 12)
            btnPad.Parent = btn

            btn.MouseEnter:Connect(function()
                tween(btn, {BackgroundTransparency = 0.72}, 0.1)
                tween(btnStroke, {Transparency = 0.88}, 0.1)
            end)
            btn.MouseLeave:Connect(function()
                tween(btn, {BackgroundTransparency = 1}, 0.15)
                tween(btnStroke, {Transparency = 1}, 0.15)
            end)
            return btn
        end

        local btnMenuUpdate = makeMenuOption("Update", M3.OnSurface, 1)
        local btnMenuRename = makeMenuOption("Rename", M3.OnSurface, 2)
        local btnMenuDelete = makeMenuOption("Delete", M3.Error, 3)

        btnMenuUpdate.MouseButton1Click:Connect(function()
            if not optionsMenuTarget then return end
            local target = optionsMenuTarget
            closeOptionsMenu(true)
            if cupStore.Update(target) then
                refreshGrid()
                showToast("Updated " .. target)
            else
                showToast("Could not update " .. target)
            end
        end)

        btnMenuRename.MouseButton1Click:Connect(function()
            closeOptionsMenu(true)
            if optionsMenuTarget then
                openModal("rename", optionsMenuTarget)
            end
        end)

        local deleteConfirmTarget = nil
        local deleteConfirmTimer = nil
        resetDeleteConfirm = function()
            deleteConfirmTarget = nil
            if deleteConfirmTimer then
                task.cancel(deleteConfirmTimer)
                deleteConfirmTimer = nil
            end
            btnMenuDelete.Text = "Delete"
            btnMenuDelete.TextColor3 = M3.Error
        end

        btnMenuDelete.MouseButton1Click:Connect(function()
            if not optionsMenuTarget then return end
            if deleteConfirmTarget ~= optionsMenuTarget then
                deleteConfirmTarget = optionsMenuTarget
                btnMenuDelete.Text = "Confirm?"
                btnMenuDelete.TextColor3 = M3.Error
                if deleteConfirmTimer then task.cancel(deleteConfirmTimer) end
                deleteConfirmTimer = task.delay(2.5, resetDeleteConfirm)
                return
            end
            resetDeleteConfirm()
            closeOptionsMenu(true)
            local deletedName = optionsMenuTarget
            cupStore.Delete(deletedName)
            if settings.autoloadR15 == deletedName or settings.autoloadR6 == deletedName then
                if settings.autoloadR15 == deletedName then settings.autoloadR15 = "" end
                if settings.autoloadR6 == deletedName then settings.autoloadR6 = "" end
                saveSettings()
            end
            refreshAutoloadLabel()
            refreshGrid()
        end)

        openOptionsMenu = function(name, anchorBtn)
            optionsMenuTarget = name
            local menuHeight = 120
            optionsMenu.Size = UDim2.new(0, 148, 0, menuHeight)

            local absPos = anchorBtn.AbsolutePosition
            local mfPos = mf.AbsolutePosition
            local scale = math.max(uiScale.Scale, 0.01)
            local localW = mf.Size.X.Offset
            local localH = mf.Size.Y.Offset
            local anchorX = (absPos.X - mfPos.X) / scale
            local anchorY = (absPos.Y - mfPos.Y) / scale
            local anchorH = anchorBtn.AbsoluteSize.Y / scale
            local x = math.clamp(anchorX, 8, localW - 156)
            local y = math.clamp(anchorY + anchorH + 4, 8, localH - menuHeight - 8)
            optionsMenu.Position = UDim2.new(0, x, 0, y)
            optionsMenuToken = optionsMenuToken + 1
            optionsMenu.Visible = true
            optionsMenu.BackgroundTransparency = 0.28
            tween(optionsMenu, {BackgroundTransparency = 0}, 0.16)
            optionsMenuBg.Visible = true
            optionsScale.Scale = 0.92
            animateOptionsScale(1, 0.18)
        end
    end
    buildOptionsMenu()

    pcall(function()
        selectTab(cupcakeActiveTab == "settings" and "settings" or "avatars",
            cupcakeActiveTab == "settings" and 1 or 0, true)
    end)
    sg.Parent = pg
    currentGui = sg
    if oldGui then oldGui:Destroy() end
    pcall(refreshGrid)
    hookClicks(sg)
    hookClicks(circleGui)

    local uiAnimAccum = 0
    local uiAnimConn = RunService.RenderStepped:Connect(function(dt)
        if not isGuiOpen then
            uiAnimAccum = 0
            return
        end
        uiAnimAccum = uiAnimAccum + math.min(dt or 0, 0.1)
        if uiAnimAccum < 0.033 then return end
        uiAnimAccum = 0
        if #animatedGradients == 0 then return end
        local t = os.clock()
        for _, item in ipairs(animatedGradients) do
            item.grad.Offset = Vector2.new(math.sin(t * item.speed + item.phase) * 0.55, 0)
        end
    end)
    _G.CupcakeUiAnimConnection = uiAnimConn

    return sg
end

local function isAnyTextBoxFocused()
    local ok, box = pcall(function()
        return UserInputService:GetFocusedTextBox()
    end)
    if ok then return box ~= nil end
    local pg = player:FindFirstChild("PlayerGui")
    if not pg then return false end
    for _, obj in pairs(pg:GetDescendants()) do
        if obj:IsA("TextBox") and obj:IsFocused() then return true end
    end
    return false
end

toggleConn = UserInputService.InputBegan:Connect(function(input, gp)
    if myRunId ~= _G.CupcakeRunId then return end

    if rebindCallback then
        if input.UserInputType == Enum.UserInputType.Keyboard then
            local cb = rebindCallback
            rebindCallback = nil
            cb(input.KeyCode)
        end
        return
    end
    if gp then return end
    if isAnyTextBoxFocused() then return end
    if input.UserInputType ~= Enum.UserInputType.Keyboard then return end
    local key = input.KeyCode
    local wanted = settings.toggleKey
    if key.Name == wanted
        or (wanted == "Zero" and key == Enum.KeyCode.KeypadZero) then
        toggleGui()
    end
end)

loadSettings()
pcall(CupStore.teleport.start)
local initialTeleportState = CupStore.teleport.consumeState()
local resumedAfterTeleport = initialTeleportState ~= nil
if initialTeleportState and type(initialTeleportState.guiOpen) == "boolean" then
    isGuiOpen = initialTeleportState.guiOpen
end

if hasFS() then
    savedAvatars = loadFile(PATHS.saves) or {}
end
CupStore.syncSaves()

recoverHiddenUis()
pcall(cupApplyTheme)
makeGui()

if resumedAfterTeleport and showToastRef then
    task.delay(0.8, function()
        if showToastRef then showToastRef("Cupcake re-ran after teleport") end
    end)
end

do
    local deadline = os.clock() + 8
    while not player.Character and os.clock() < deadline do
        task.wait(0.05)
    end
    local char = player.Character
    if char then
        pcall(function() char:WaitForChild("Humanoid", 10) end)
        pcall(function() recoverHiddenAvatar(char) end)
        pcall(function() restoreOriginalAnimations(char) end)
    end
    for _, obj in ipairs(workspace:GetChildren()) do
        if obj.Name == "CupcakeFollower" then
            pcall(function() obj:Destroy() end)
        end
    end
    local cupRoot = workspace:FindFirstChild("Cupcake")
    local cupRuntime = cupRoot and cupRoot:FindFirstChild("Runtime")
    local cupFollower = cupRuntime and cupRuntime:FindFirstChild("CupcakeFollower")
    if cupFollower then pcall(function() cupFollower:Destroy() end) end
    if char then
        originalAvatarData = CaptureAvatarData(char)
    end
end

do
    if initialTeleportState and type(initialTeleportState.avatar) == "table" then
        lastAppliedAvatarData = initialTeleportState.avatar
        pcall(LoadAvatarFromData, initialTeleportState.avatar)
    else
        local rig = Enum.HumanoidRigType.R15
        local char = player.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if hum then rig = hum.RigType end
        local primary = rig == Enum.HumanoidRigType.R6 and settings.autoloadR6 or settings.autoloadR15
        local fallback = rig == Enum.HumanoidRigType.R6 and settings.autoloadR15 or settings.autoloadR6
        local autoloadData = primary ~= "" and savedAvatars[primary] or nil
        if not autoloadData and fallback ~= "" then autoloadData = savedAvatars[fallback] end
        if autoloadData then
            lastAppliedAvatarData = autoloadData
            pcall(LoadAvatarFromData, autoloadData)
        end
    end
    initialTeleportState = nil
end

if settings.serverSync then
    cupSync.enable()
end

if isGuiOpen and currentGui then
    unlockMouse()
    hideOtherUis()
    local bdInit = currentGui:FindFirstChild("Backdrop")
    if bdInit then
        bdInit.Visible = true
        bdInit.BackgroundTransparency = menuTintTransparency()
    end
    setWorldBlur(true)
    setFov(FOV.menu)
    if startSnow and settings.snow then pcall(startSnow) end
    updateCircle()
elseif currentGui then
    updateCircle()
end

do
    local tabCupcakeAsset = "rbxassetid://11424083474"
    local tabOriginals = rawget(_G, "CupcakeTabOriginals")
    if type(tabOriginals) ~= "table" then
        tabOriginals = setmetatable({}, {__mode = "k"})
        _G.CupcakeTabOriginals = tabOriginals
    end

    local function saveTabOriginal(builtIn)
        local saved = tabOriginals[builtIn]
        if saved then return saved end
        saved = {visible = builtIn.Visible}
        if builtIn:IsA("TextLabel") then
            saved.textTransparency = builtIn.TextTransparency
            saved.backgroundTransparency = builtIn.BackgroundTransparency
        elseif builtIn:IsA("ImageLabel") then
            saved.imageTransparency = builtIn.ImageTransparency
            saved.backgroundTransparency = builtIn.BackgroundTransparency
        elseif builtIn:IsA("Frame") then
            saved.backgroundTransparency = builtIn.BackgroundTransparency
        end
        tabOriginals[builtIn] = saved
        return saved
    end

    local function hideTabBuiltIn(builtIn)
        saveTabOriginal(builtIn)
        builtIn.Visible = false
        if builtIn:IsA("TextLabel") then
            builtIn.BackgroundTransparency = 1
            builtIn.TextTransparency = 1
        elseif builtIn:IsA("ImageLabel") then
            builtIn.BackgroundTransparency = 1
            builtIn.ImageTransparency = 1
        elseif builtIn:IsA("Frame") then
            builtIn.BackgroundTransparency = 1
        end
    end

    local function restoreTabBuiltIn(builtIn)
        local saved = tabOriginals[builtIn]
        if not saved then return end
        builtIn.Visible = saved.visible
        if saved.backgroundTransparency ~= nil then builtIn.BackgroundTransparency = saved.backgroundTransparency end
        if saved.textTransparency ~= nil then builtIn.TextTransparency = saved.textTransparency end
        if saved.imageTransparency ~= nil then builtIn.ImageTransparency = saved.imageTransparency end
        tabOriginals[builtIn] = nil
    end

    local function updateTabCupcake(entry, active)
        if not entry or not entry:IsA("Frame") then return end
        local content = entry:FindFirstChild("PlayerEntryContentFrame")
        local overlay = content and content:FindFirstChild("OverlayFrame")
        local nameFrame = overlay and overlay:FindFirstChild("NameFrame")
        if not nameFrame then return end
        local builtIn = nameFrame:FindFirstChild("PlayerIcon")
        if builtIn and builtIn:IsA("GuiObject") then
            if active then
                hideTabBuiltIn(builtIn)
            else
                restoreTabBuiltIn(builtIn)
            end
        end
        local spacer = nameFrame:FindFirstChild("CupcakeTabSpacer")
        local icon = entry:FindFirstChild("CupcakeTabIcon")
        if active then
            if not spacer then
                spacer = Instance.new("Frame")
                spacer.Name = "CupcakeTabSpacer"
                spacer.Size = UDim2.fromOffset(16, 16)
                spacer.BackgroundTransparency = 1
                spacer.BorderSizePixel = 0
                spacer.LayoutOrder = -100
                spacer.Parent = nameFrame
            end
            if not icon then
                icon = Instance.new("ImageLabel")
                icon.Name = "CupcakeTabIcon"
                icon.Position = UDim2.fromOffset(12, 12)
                icon.Size = UDim2.fromOffset(16, 16)
                icon.BackgroundTransparency = 1
                icon.BorderSizePixel = 0
                icon.Image = tabCupcakeAsset
                icon.ImageColor3 = Color3.fromRGB(255, 255, 255)
                icon.ImageTransparency = 0
                icon.ScaleType = Enum.ScaleType.Fit
                icon.ZIndex = 50
                icon.Parent = entry
            end
        else
            if spacer then spacer:Destroy() end
            if icon then icon:Destroy() end
        end
    end

    local function findPlayerListContainer(list)
        local master = list:FindFirstChild("PlayerListMaster")
        local offset = master and master:FindFirstChild("OffsetFrame")
        local scrollList = offset and offset:FindFirstChild("PlayerScrollList")
        local sizeOffset = scrollList and scrollList:FindFirstChild("SizeOffsetFrame")
        local container = sizeOffset and sizeOffset:FindFirstChild("ScrollingFrameContainer")
        local scrolling = container and container:FindFirstChildWhichIsA("ScrollingFrame")
        return scrolling
    end

    local function cleanupTabIcons(list)
        if not list then return end
        for _, obj in ipairs(list:GetDescendants()) do
            if obj.Name == "CupcakeTabIcon" or obj.Name == "CupcakeTabSpacer" then
                obj:Destroy()
            elseif obj.Name == "PlayerIcon" and obj:IsA("GuiObject") then
                restoreTabBuiltIn(obj)
            end
        end
    end

    task.spawn(function()
        local cleanedForDisabled = false
        while myRunId == _G.CupcakeRunId and not _G.CupcakeUnloaded do
            local ok, coreGui = pcall(function()
                return game:GetService("CoreGui")
            end)
            if ok and coreGui then
                local list = coreGui:FindFirstChild("PlayerList")
                if list then
                    if settings.serverSync then
                        cleanedForDisabled = false
                        local container = findPlayerListContainer(list)
                        local nodes = container and container:GetChildren() or list:GetDescendants()
                        for _, obj in ipairs(nodes) do
                            if obj:IsA("Frame") then
                                local uid = tonumber(obj.Name:match("^PlayerEntry_(%d+)$"))
                                if uid then
                                    pcall(updateTabCupcake, obj, cupSync.isPresent(uid))
                                end
                            end
                        end
                    elseif not cleanedForDisabled then
                        cleanedForDisabled = true
                        pcall(cleanupTabIcons, list)
                    end
                end
            end
            task.wait(0.75)
        end
        if _G.CupcakeUnloaded or myRunId ~= _G.CupcakeRunId then
            pcall(function()
                local coreGui = game:GetService("CoreGui")
                cleanupTabIcons(coreGui and coreGui:FindFirstChild("PlayerList"))
            end)
            _G.CupcakeTabOriginals = nil
        end
    end)
end
end

-- Run the whole startup under xpcall. If anything throws on an executor we
-- can't see a console for (Delta on Android), draw the message on screen
-- instead of failing silently with no UI.
local ok, runErr = xpcall(CupcakePart2, function(e)
    local tb = ""
    pcall(function() tb = debug.traceback("", 2) end)
    return tostring(e) .. "\n" .. tb
end)

if not ok then
    pcall(function()
        local pg = player:FindFirstChild("PlayerGui") or player:WaitForChild("PlayerGui", 5)
        if not pg then return end
        local old = pg:FindFirstChild("CupcakeError")
        if old then old:Destroy() end

        local gui = Instance.new("ScreenGui")
        gui.Name = "CupcakeError"
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 2147483647

        local frame = Instance.new("Frame")
        frame.Size = UDim2.new(0.94, 0, 0.52, 0)
        frame.Position = UDim2.new(0.03, 0, 0.24, 0)
        frame.BackgroundColor3 = Color3.fromRGB(32, 22, 20)
        frame.BorderSizePixel = 0
        frame.Parent = gui

        local title = Instance.new("TextLabel")
        title.Size = UDim2.new(1, -88, 0, 24)
        title.Position = UDim2.new(0, 10, 0, 8)
        title.BackgroundTransparency = 1
        title.Text = "Cupcake failed to load"
        title.TextColor3 = Color3.fromRGB(255, 205, 200)
        title.TextSize = 15
        title.Font = Enum.Font.GothamBold
        title.TextXAlignment = Enum.TextXAlignment.Left
        title.Parent = frame

        local close = Instance.new("TextButton")
        close.Size = UDim2.new(0, 70, 0, 26)
        close.Position = UDim2.new(1, -78, 0, 8)
        close.BackgroundColor3 = Color3.fromRGB(96, 34, 34)
        close.BorderSizePixel = 0
        close.Text = "Close"
        close.TextColor3 = Color3.fromRGB(255, 236, 236)
        close.TextSize = 12
        close.Font = Enum.Font.GothamBold
        close.Parent = frame
        close.MouseButton1Click:Connect(function() gui:Destroy() end)

        local label = Instance.new("TextLabel")
        label.Size = UDim2.new(1, -20, 1, -48)
        label.Position = UDim2.new(0, 10, 0, 38)
        label.BackgroundTransparency = 1
        label.TextColor3 = Color3.fromRGB(255, 225, 220)
        label.TextSize = 11
        label.Font = Enum.Font.Code
        label.TextWrapped = true
        label.TextXAlignment = Enum.TextXAlignment.Left
        label.TextYAlignment = Enum.TextYAlignment.Top
        local text = tostring(runErr)
        if #text > 1400 then text = text:sub(1, 1400) .. "\n... (truncated)" end
        label.Text = "build " .. CUPCAKE_BUILD .. "\n\n" .. text
        label.Parent = frame

        gui.Parent = pg
    end)
end
