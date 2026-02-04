local addonName = "GraphicsGenie"
local frame = CreateFrame("Frame", "GraphicsGenieMain", UIParent)
frame.name = "GraphicsGenie"

-------------------------------------------------------------------------------
-- 1. DATABASE & DEFAULTS
-------------------------------------------------------------------------------
GraphicsGenieDB = GraphicsGenieDB or {}
DynamicLOD_DB = DynamicLOD_DB or {}

local zones = {
    "Stormwind City", "Ironforge", "Darnassus", "Exodar", "Orgrimmar", "Thunder Bluff", "Undercity", "Silvermoon City", "Shattrath City", "Dalaran",
    "Azuremyst Isle", "Dun Morogh", "Durotar", "Elwynn Forest", "Eversong Woods", "Mulgore", "Teldrassil", "Tirisfal Glades",
    "The Barrens", "Bloodmyst Isle", "Darkshore", "Ghostlands", "Loch Modan", "Silverpine Forest", "Westfall", "Redridge Mountains", "Stonetalon Mountains",
    "Ashenvale", "Duskwood", "Hillsbrad Foothills", "Wetlands", "Thousand Needles", "Alterac Mountains", "Arathi Highlands", "Desolace", "Stranglethorn Vale", 
    "Badlands", "Dustwallow Marsh", "Swamp of Sorrows", "Feralas", "The Hinterlands", "Tanaris", "Searing Gorge", "Azshara", "Blasted Lands", "Un'Goro Crater", 
    "Felwood", "Burning Steppes", "Western Plaguelands", "Eastern Plaguelands", "Winterspring", "Silithus",
    "Hellfire Peninsula", "Zangarmarsh", "Terokkar Forest", "Nagrand", "Blade's Edge Mountains", "Netherstorm", "Shadowmoon Valley", "Isle of Quel'Danas"
}

local function SetDefaults()
    local gDefaults = {
        streamingSizeMB = 4096, gxTextureCacheSize = 1024, worldPreloadNonCritical = 1, 
        asyncObjectLoadingPostProcess = 0, terrainMipLevel0 = 0, doodadLodDist = 1000,
        G_PreloadWorldObjects = 1, MaxObservedLOD = 3,
        renderScale = 1, ffxAntiAliasingMode = 2, MSAO = 8, graphicsTextureFiltering = 6,
        msaaAlphaTest = 1, alphaCutoff = 0.25, mipBias = -1,
        ResampleAlwaysSharpen = 1, ResampleSharpness = 0.2,
        farclip = 13000, terrainLodDist = 5000, groundEffectDist = 1200, groundEffectDensity = 512,
        lodObjectFadeScale = 1000, lodObjectMinSize = 0, lodObjectCullSize = true, lodObjectCullDist = true,
        wmoDoodadDist = 5000, farlayer = 1, weatherDensity = 3,
        shadowMode = 3, shadowSoft = 1, shadowTextureSize = 2048, shadowDist = 13000, shadowRTSize = 2048,
        shadowSlopeBias = 0.1, shadowBias = 0.01, shadowCascades = 4, sunshafts = 2, SSAO = 4,
        waterDetail = 3, reflectionMode = 3, rippleDetail = 3,
        cameraDistanceMaxZoomFactor = 2.6, violenceLevel = 5, rawMouseEnable = true, rawMouseAccelerationDisabled = true, autoSpeedEnabled = true,
        verboseEnabled = false
    }
    for k, v in pairs(gDefaults) do if GraphicsGenieDB[k] == nil then GraphicsGenieDB[k] = v end end

    if not DynamicLOD_DB.lodNightStart then
        local dDefaults = {
            enabled = true,
            lodNightStart = {h=0,m=0}, lodNightEnd = {h=5,m=0}, lodDayStart = {h=10,m=0}, lodDayEnd = {h=16,m=0},
            lodTransAMStart = {h=6,m=0}, lodTransAMEnd = {h=9,m=59}, lodTransPMStart = {h=17,m=0}, lodTransPMEnd = {h=21,m=59},
            bloomDayStart = {h=10,m=0}, bloomDayEnd = {h=16,m=0}, bloomNightStart = {h=22,m=0}, bloomNightEnd = {h=4,m=0},
            overrides = {}
        }
        for k, v in pairs(dDefaults) do DynamicLOD_DB[k] = v end
        for _, z in ipairs(zones) do DynamicLOD_DB.overrides[z] = {lod=0, bloom=0} end
    end
end

-------------------------------------------------------------------------------
-- 2. ENGINE APPLICATION
-------------------------------------------------------------------------------
local function ApplyCVar(key, value)
    if value == nil then return end
    if key == "rawMouseAccelerationDisabled" then
        C_CVar.SetCVar("rawMouseAccelerationEnable", value == true and "0" or "1")
    elseif key == "lodObjectCullDist" then
        C_CVar.SetCVar("lodObjectCullDist", value and "200" or "0")
    elseif key == "lodObjectCullSize" then
        C_CVar.SetCVar("lodObjectCullSize", value and "20" or "0")
    elseif not key:find("lod") and not key:find("bloom") and not key:find("Enabled") and not key:find("verbose") then
        C_CVar.SetCVar(key, tostring(type(value) == "boolean" and (value and 1 or 0) or value))
    end
end

local function UpdateEnvironment()
    if not DynamicLOD_DB or not DynamicLOD_DB.enabled then return end
    local h, m = GetGameTime()
    local now, zone = (h * 60) + m, GetRealZoneText()
    local db, ov = DynamicLOD_DB, DynamicLOD_DB.overrides[zone] or {lod=0, bloom=0}

    local targetLOD = 2
    local function IsInWindow(cur, sObj, eObj)
        local s, e = (sObj.h*60)+sObj.m, (eObj.h*60)+eObj.m
        if s <= e then return cur >= s and cur < e else return cur >= s or cur < e end
    end

    if ov.lod > 0 then targetLOD = (ov.lod == 1 and 0 or ov.lod - 1)
    else
        if IsInWindow(now, db.lodNightStart, db.lodNightEnd) then targetLOD = 3
        elseif IsInWindow(now, db.lodDayStart, db.lodDayEnd) then targetLOD = 1
        elseif IsInWindow(now, db.lodTransAMStart, db.lodTransAMEnd) or IsInWindow(now, db.lodTransPMStart, db.lodTransPMEnd) then targetLOD = 2 end
    end

    local glow = 0
    if ov.bloom > 0 then glow = (ov.bloom == 1 and 1 or 0)
    else if IsInWindow(now, db.bloomDayStart, db.bloomDayEnd) or IsInWindow(now, db.bloomNightStart, db.bloomNightEnd) then glow = 1 end end

    local changed = false
    if tonumber(C_CVar.GetCVar("SkyCloudLOD")) ~= targetLOD then C_CVar.SetCVar("SkyCloudLOD", tostring(targetLOD)); changed = true end
    if tonumber(C_CVar.GetCVar("ffxGlow")) ~= glow then C_CVar.SetCVar("ffxGlow", tostring(glow)); changed = true end

    if changed and GraphicsGenieDB.verboseEnabled then
        print("|cff00ff00[GraphicsGenie]|r Update: "..zone.." | SkyLOD: "..targetLOD.." | Bloom: "..(glow == 1 and "ON" or "OFF"))
    end
end

-------------------------------------------------------------------------------
-- 3. UI CONSTRUCTION
-------------------------------------------------------------------------------
local function AddManualTooltip(f, title, body)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title, 1, 0.82, 0); GameTooltip:AddLine(body, 1, 1, 1, true); GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function BuildUI()
    local Scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    Scroll:SetPoint("TOPLEFT", 10, -10); Scroll:SetPoint("BOTTOMRIGHT", -30, 40)
    local Content = CreateFrame("Frame", nil, Scroll)
    Content:SetSize(580, 5000); Scroll:SetScrollChild(Content)

    local Sections = {}
    local function RefreshLayout()
        local y = -10
        for _, sec in ipairs(Sections) do
            sec.Header:SetPoint("TOPLEFT", Content, "TOPLEFT", 10, y); y = y - 30
            if sec.IsExpanded then
                sec.Body:Show(); sec.Header.Text:SetText("|cff00ff00[-] |r" .. sec.Title)
                sec.Body:SetPoint("TOPLEFT", sec.Header, "BOTTOMLEFT", 0, 0); y = y - sec.Height
            else sec.Body:Hide(); sec.Header.Text:SetText("|cffffd100[+] |r" .. sec.Title) end
            y = y - 10
        end
    end

    local function CreateSection(title, height)
        local sec = { Title = title, Height = height, IsExpanded = false }
        local h = CreateFrame("Button", nil, Content); h:SetSize(550, 25)
        h.Text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); h.Text:SetPoint("LEFT", 5, 0)
        h:SetScript("OnClick", function() sec.IsExpanded = not sec.IsExpanded; RefreshLayout() end)
        local b = CreateFrame("Frame", nil, Content); b:SetSize(550, height)
        sec.Header, sec.Body = h, b; table.insert(Sections, sec)
        return b
    end

    local function AddSlider(p, lbl, minV, maxV, step, dbK, isDec, x, y, title, body)
        local s = CreateFrame("Slider", "GG_S_"..dbK, p, "OptionsSliderTemplate")
        s:SetPoint("TOPLEFT", x, y); s:SetMinMaxValues(minV, maxV); s:SetValueStep(step); s:SetObeyStepOnDrag(true); s:SetWidth(160)
        s.Text = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); s.Text:SetPoint("BOTTOM", s, "TOP", 0, 2)
        local function Upd(v)
            v = math.max(minV, math.min(maxV, v)); GraphicsGenieDB[dbK] = v; s:SetValue(v)
            s.Text:SetText(lbl..": "..(isDec and string.format("%.3f", v) or math.floor(v))); ApplyCVar(dbK, v)
        end
        s:SetScript("OnValueChanged", function(_, v) Upd(v) end)
        s:EnableMouseWheel(true); s:SetScript("OnMouseWheel", function(_, d) Upd(GraphicsGenieDB[dbK] + (d * (IsShiftKeyDown() and (isDec and 0.005 or 1) or step))) end)
        Upd(GraphicsGenieDB[dbK]); AddManualTooltip(s, title, body)
    end

    local function AddCB(p, lbl, dbK, x, y, title, body)
        local cb = CreateFrame("CheckButton", "GG_CB_"..dbK, p, "ChatConfigCheckButtonTemplate")
        cb:SetPoint("TOPLEFT", x, y); _G[cb:GetName().."Text"]:SetText(lbl)
        cb:SetChecked(GraphicsGenieDB[dbK]); cb:SetScript("OnClick", function(self) GraphicsGenieDB[dbK] = self:GetChecked(); ApplyCVar(dbK, GraphicsGenieDB[dbK]) end)
        AddManualTooltip(cb, title, body)
    end

    -- 1. Asset Streaming
    local strm = CreateSection("1. Asset Streaming & Cache", 260)
    AddSlider(strm, "Stream Cache (MB)", 512, 32768, 512, "streamingSizeMB", false, 20, -30, "RAM Cache", "Memory for texture pre-loading.")
    AddSlider(strm, "VRAM Buffer (MB)", 128, 8192, 128, "gxTextureCacheSize", false, 200, -30, "VRAM Buffer", "Video memory for texture swaps.")
    AddSlider(strm, "Max Asset LOD", 0, 3, 1, "MaxObservedLOD", false, 380, -30, "Asset Quality", "Forces highest detail assets.")
    AddCB(strm, "Sync Loading", "asyncObjectLoadingPostProcess", 20, -85, "Sync Load", "Best for fast drives.")
    AddCB(strm, "Full Pre-Cache", "G_PreloadWorldObjects", 200, -85, "Pre-Cache", "Cache all objects.")
    AddCB(strm, "Aggressive Preload", "worldPreloadNonCritical", 380, -85, "Preload", "Load before screen ends.")
    AddSlider(strm, "Doodad LOD Dist", 100, 2000, 50, "doodadLodDist", false, 20, -155, "Doodad Dist", "Object distance.")

    -- 2. Fidelity
    local fid = CreateSection("2. Fidelity & Anti-Shimmer", 240)
    AddSlider(fid, "Render Scale", 0.5, 4.0, 0.05, "renderScale", true, 20, -30, "Scale", "Resolution scale.")
    AddSlider(fid, "AA Mode", 0, 3, 1, "ffxAntiAliasingMode", false, 200, -30, "AA Mode", "Anti-Aliasing.")
    AddSlider(fid, "Multi-Sampling", 1, 8, 1, "MSAO", false, 380, -30, "MSAO", "Multi-sample count.")
    AddSlider(fid, "CAS Sharpness", 0, 1, 0.05, "ResampleSharpness", true, 20, -100, "Sharpness", "CAS sharpening.")
    AddSlider(fid, "Texture Sharp", -1.5, 1.5, 0.1, "mipBias", true, 200, -100, "Mip Bias", "Distant sharpness.")
    AddSlider(fid, "Texture Filter", 0, 6, 1, "graphicsTextureFiltering", false, 380, -100, "Filtering", "Anisotropic.")
    AddCB(fid, "Alpha Smoothing", "msaaAlphaTest", 20, -165, "Alpha Test", "Smooth foliage.")
    AddCB(fid, "Always Sharpen", "ResampleAlwaysSharpen", 200, -165, "Force CAS", "Keep active.")

    -- 3. City Fidelity
    local city = CreateSection("3. City Fidelity & Pop-in", 210)
    AddCB(city, "Enable Object Cull (Dist)", "lodObjectCullDist", 20, -30, "Cull Dist", "Toggle small object culling.")
    AddCB(city, "Enable Object Cull (Size)", "lodObjectCullSize", 200, -30, "Cull Size", "Toggle object size culling.")
    AddSlider(city, "Object Fade", 100, 2000, 100, "lodObjectFadeScale", false, 20, -100, "Fade Scale", "Fade logic.")
    AddSlider(city, "WMO Load Dist", 500, 10000, 500, "wmoDoodadDist", false, 200, -100, "WMO Dist", "Building interior.")

    -- 4. Shadows
    local sh = CreateSection("4. Shadows & Transitions", 310)
    AddSlider(sh, "Shadow Quality", 0, 3, 1, "shadowMode", false, 20, -30, "Shadows", "Shadow level.")
    AddSlider(sh, "Shadow Distance", 100, 25000, 500, "shadowDist", false, 200, -30, "Shadow Dist", "Draw distance.")
    AddSlider(sh, "Shadow Cascades", 1, 4, 1, "shadowCascades", false, 380, -30, "Cascades", "Shadow partitions.")
    AddSlider(sh, "Shadow Res", 512, 4096, 512, "shadowTextureSize", false, 20, -100, "Texture Res", "Map resolution.")
    AddSlider(sh, "Shadow Map Size", 512, 4096, 512, "shadowRTSize", false, 200, -100, "RT Size", "Buffer size.")
    AddSlider(sh, "Slope Bias", 0, 1, 0.01, "shadowSlopeBias", true, 380, -100, "Slope Bias", "Offset on slopes.")
    AddSlider(sh, "Shadow Bias", 0, 1, 0.001, "shadowBias", true, 20, -170, "Bias", "Projection offset.")
    AddSlider(sh, "Sunshafts", 0, 2, 1, "sunshafts", false, 200, -170, "Sunshafts", "Sun beams.")
    AddSlider(sh, "SSAO", 0, 4, 1, "SSAO", false, 380, -170, "SSAO", "Occlusion.")
    AddCB(sh, "Soft Shadows", "shadowSoft", 20, -235, "Soft Shadows", "Smooth edges.")

    -- 5. Environment
    local env = CreateSection("5. World & Environment", 240)
    AddSlider(env, "View Distance", 1000, 25000, 500, "farclip", false, 20, -30, "Farclip", "Terrain visibility.")
    AddSlider(env, "Terrain Detail", 100, 10000, 50, "terrainLodDist", false, 200, -30, "Terrain LOD", "Complexity distance.")
    AddSlider(env, "Grass Dist", 100, 3000, 50, "groundEffectDist", false, 380, -30, "Grass Dist", "Foliage visibility.")
    AddSlider(env, "Grass Density", 10, 1024, 10, "groundEffectDensity", false, 20, -100, "Grass Density", "Foliage amount.")
    AddSlider(env, "Weather Density", 0, 3, 1, "weatherDensity", false, 200, -100, "Weather", "Particle density.")
    AddCB(env, "Far Layer", "farlayer", 20, -165, "Far Layer", "Environment layers.")

    -- 6. Water
    local wat = CreateSection("6. Water Detail", 120)
    AddSlider(wat, "Water Quality", 0, 3, 1, "waterDetail", false, 20, -30, "Water", "Water physics.")
    AddSlider(wat, "Reflections", 0, 3, 1, "reflectionMode", false, 200, -30, "Reflections", "Surface reflections.")
    AddSlider(wat, "Ripple Detail", 0, 3, 1, "rippleDetail", false, 380, -30, "Ripples", "Wave complexity.")

    -- 7. Dynamic Schedule
    local lod = CreateSection("7. Dynamic Sky & Bloom", 2050)
    local ly = -10
    local sets = {
        {"Night Sky (LOD 3)", "lodNightStart", "lodNightEnd", "Complex Night Sky"},
        {"Day Sky (LOD 1)", "lodDayStart", "lodDayEnd", "Standard Day Sky"},
        {"AM Transition (LOD 2)", "lodTransAMStart", "lodTransAMEnd", "Sunrise Window"},
        {"PM Transition (LOD 2)", "lodTransPMStart", "lodTransPMEnd", "Sunset Window"},
        {"Night Bloom", "bloomNightStart", "bloomNightEnd", "Moon Glow"},
        {"Day Bloom", "bloomDayStart", "bloomDayEnd", "Sun Glow"}
    }
    ly = ly - 20
    for _, s in ipairs(sets) do
        local h = lod:CreateFontString(nil, "OVERLAY", "GameFontNormal"); h:SetPoint("TOPLEFT", 20, ly); h:SetText(s[1])
        local function AddTP(p, dbK, x, y, tip)
            local b = CreateFrame("Button", nil, p, "BackdropTemplate"); b:SetSize(100, 20); b:SetPoint("TOPLEFT", x, y)
            b:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1}); b:SetBackdropColor(0,0,0,0.8)
            b.bt = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"); b.bt:SetPoint("CENTER")
            local function R() local d=DynamicLOD_DB[dbK] b.bt:SetText(string.format("%d:%02d %s", (d.h==0 and 12 or (d.h>12 and d.h-12 or d.h)), d.m, (d.h>=12 and "PM" or "AM"))) end
            b:SetScript("OnMouseWheel", function(_, d) local tO=DynamicLOD_DB[dbK] if IsShiftKeyDown() then tO.h=(tO.h+d)%24 else tO.m=(tO.m+d)%60 end R(); UpdateEnvironment() end)
            b:EnableMouseWheel(true); R(); AddManualTooltip(b, tip, "Scroll: Mins | Shift: Hours")
        end
        AddTP(lod, s[2], 20, ly-15, s[4]); AddTP(lod, s[3], 140, ly-15, s[4]); ly = ly - 65
    end
    ly = ly - 40
    for _, z in ipairs(zones) do
        local r = CreateFrame("Frame", nil, lod); r:SetSize(520, 22); r:SetPoint("TOPLEFT", 10, ly)
        local l = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); l:SetPoint("LEFT", 15, 0); l:SetText(z)
        local bB = CreateFrame("Button", nil, r, "BackdropTemplate"); bB:SetSize(60, 16); bB:SetPoint("RIGHT", 0, 0); bB:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1})
        bB.t = bB:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); bB.t:SetPoint("CENTER")
        local function RB() local s=DynamicLOD_DB.overrides[z].bloom bB.t:SetText(s==0 and "AUTO" or (s==1 and "ON" or "OFF")) bB:SetBackdropColor(s==0 and 0.1 or (s==1 and 0.2 or 0.4), s==1 and 0.4 or 0.2, 0.1, 0.8) end
        bB:SetScript("OnClick", function() DynamicLOD_DB.overrides[z].bloom=(DynamicLOD_DB.overrides[z].bloom+1)%3; RB(); UpdateEnvironment() end)
        local lB = CreateFrame("Button", nil, r, "BackdropTemplate"); lB:SetSize(75, 16); lB:SetPoint("RIGHT", -70, 0); lB:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1})
        lB.t = lB:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); lB.t:SetPoint("CENTER")
        local function RL() local s=DynamicLOD_DB.overrides[z].lod lB.t:SetText(({"AUTO","OFF","LOD 1","LOD 2","LOD 3"})[s+1]) lB:SetBackdropColor(0.1, 0.2, s==0 and 0.1 or (s==4 and 0.4 or 0.3), 0.8) end
        lB:SetScript("OnClick", function() DynamicLOD_DB.overrides[z].lod=(DynamicLOD_DB.overrides[z].lod+1)%5; RL(); UpdateEnvironment() end)
        RB(); RL(); ly = ly - 22
    end

    -- 8. Utility
    local util = CreateSection("8. Utility & Input", 180)
    AddSlider(util, "Blood Level", 0, 5, 1, "violenceLevel", false, 20, -30, "Violence", "Blood effects.")
    AddSlider(util, "Max Zoom", 1, 3.9, 0.1, "cameraDistanceMaxZoomFactor", true, 200, -30, "Zoom", "Max zoom distance.")
    AddCB(util, "Auto-Speed Gear", "autoSpeedEnabled", 20, -85, "Auto-Speed", "Gear swapping.")
    AddCB(util, "Raw Mouse Input", "rawMouseEnable", 200, -85, "Input", "Direct polling.")
    AddCB(util, "Disable Mouse Acceleration", "rawMouseAccelerationDisabled", 380, -85, "Mouse Accel", "1:1 precision.")

    -- 9. Extras
    local extras = CreateSection("9. Extras", 100)
    AddCB(extras, "Verbose Mode", "verboseEnabled", 20, -30, "Verbose", "Prints dynamic setting changes to the chat frame.")

    RefreshLayout()
end

-------------------------------------------------------------------------------
-- 4. BOOT
-------------------------------------------------------------------------------
frame:RegisterEvent("ADDON_LOADED"); frame:RegisterEvent("PLAYER_LOGIN"); frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then SetDefaults()
    elseif event == "PLAYER_LOGIN" then UpdateEnvironment(); BuildUI(); local cat = Settings.RegisterCanvasLayoutCategory(frame, frame.name); Settings.RegisterAddOnCategory(cat)
    elseif event == "ZONE_CHANGED_NEW_AREA" then UpdateEnvironment() end
end)
C_Timer.NewTicker(1, UpdateEnvironment)
SLASH_GRAPHICSGENIE1 = "/gg"; SlashCmdList["GRAPHICSGENIE"] = function() Settings.OpenToCategory(frame.name) end