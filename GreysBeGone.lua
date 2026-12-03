-- GreysBeGone.lua – vendor janitor with /gbg toggle, status + stats

local addonName, ns = ...

-- =====================
-- SavedVariables & Defaults
-- =====================
GreysBeGoneDB = GreysBeGoneDB or nil

local DEFAULTS = {
    autoRepair = true,      -- toggle with /gbg toggle
    verboseNoGreys = true, -- toggle with /gbg chatty
    minimap = { hide = false, angle = 200 }, -- toggle with /gbg minimap
}

local function deepcopy(tbl)
    local t = {}
    for k, v in pairs(tbl) do
        t[k] = (type(v) == "table") and deepcopy(v) or v
    end
    return t
end

local function ensureDefaults()
    if not GreysBeGoneDB then
        GreysBeGoneDB = deepcopy(DEFAULTS)
        return
    end

    for k, v in pairs(DEFAULTS) do
        if GreysBeGoneDB[k] == nil then
            GreysBeGoneDB[k] = (type(v) == "table") and deepcopy(v) or v
        end
    end
end

-- =====================
-- Stats (per character, stored in the account-wide DB)
-- =====================
local function newBucket()
    return { sold = 0, items = 0, repaired = 0 }
end

local charKey
local refreshStatsWindow, toggleStatsWindow -- defined with the stats window below

local function getCharKey()
    if not charKey then
        local name = UnitName("player")
        local realm = GetRealmName()
        if not name or not realm then
            return nil
        end
        charKey = name .. "-" .. realm
    end
    return charKey
end

local function charStats()
    local key = getCharKey()
    if not key or not GreysBeGoneDB then
        return nil
    end

    GreysBeGoneDB.stats = GreysBeGoneDB.stats or {}
    local s = GreysBeGoneDB.stats[key]
    if not s then
        s = { total = newBucket(), session = newBucket(), since = time() }
        GreysBeGoneDB.stats[key] = s
    end
    s.total = s.total or newBucket()
    s.session = s.session or newBucket()
    s.since = s.since or time()
    return s
end

local function addStat(field, amount)
    local s = charStats()
    if not s or not amount or amount <= 0 then
        return
    end
    s.total[field] = (s.total[field] or 0) + amount
    s.session[field] = (s.session[field] or 0) + amount
    refreshStatsWindow()
    if ns.OnStatsChanged then
        ns.OnStatsChanged()
    end
end

-- =====================
-- Utilities
-- =====================
local PREFIX_OK   = "|cff00ff00GreysBeGone|r: "
local PREFIX_WARN = "|cffffff00GreysBeGone|r: "
local PREFIX_ERR  = "|cffff0000GreysBeGone|r: "

local function PrintOK(msg)    print(PREFIX_OK .. msg)    end
local function PrintWarn(msg)  print(PREFIX_WARN .. msg)  end
local function PrintErr(msg)   print(PREFIX_ERR .. msg)   end

-- Retail 12.x moved GetCoinTextureString into C_CurrencyInfo; Classic still has the global.
local GetCoinTextureStringCompat = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString

local function coin(amount)
    amount = amount or 0

    if GetCoinTextureStringCompat then
        return GetCoinTextureStringCompat(amount)
    end

    local gold = math.floor(amount / 10000)
    local silver = math.floor(amount / 100) % 100
    local copper = amount % 100
    return string.format("%dg %ds %dc", gold, silver, copper)
end

-- =====================
-- Core
-- =====================
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("MERCHANT_SHOW")
frame:RegisterEvent("MERCHANT_CLOSED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")

-- UseContainerItem only sells while a vendor is open; elsewhere it would equip/use the item.
local merchantOpen = false

local function repairItemsIfEnabled()
    if not GreysBeGoneDB or not GreysBeGoneDB.autoRepair then
        return
    end

    if not CanMerchantRepair() then
        return
    end

    local cost, canRepair = GetRepairAllCost()
    if not canRepair or not cost or cost <= 0 then
        return
    end

    if GetMoney() >= cost then
        RepairAllItems()
        addStat("repaired", cost)
        PrintOK("Repaired items for " .. coin(cost))
    else
        PrintErr("Not enough money to repair.")
    end
end

-- Retail 12.x removed the global GetItemInfo; Classic clients may lack C_Item.GetItemInfo.
local GetItemInfoCompat = (C_Item and C_Item.GetItemInfo) or GetItemInfo

local function sellGreys()
    local totalSell = 0
    local soldAny = false
    local itemsSold = 0

    for bag = 0, NUM_BAG_SLOTS do
        local numSlots = C_Container.GetContainerNumSlots(bag)

        for slot = 1, numSlots do
            local info = C_Container.GetContainerItemInfo(bag, slot)

            -- Poor / grey quality is 0. Container info is available instantly, no item cache needed.
            if info and info.quality == 0 and not info.hasNoValue and not info.isLocked then
                local count = info.stackCount or 1
                local sellPrice = select(11, GetItemInfoCompat(info.itemID or info.hyperlink))

                C_Container.UseContainerItem(bag, slot)
                soldAny = true
                itemsSold = itemsSold + count
                totalSell = totalSell + ((sellPrice or 0) * count)
            end
        end
    end

    addStat("sold", totalSell)
    addStat("items", itemsSold)

    if totalSell > 0 then
        PrintOK("Sold greys for " .. coin(totalSell))
    elseif soldAny then
        PrintOK("Sold greys.")
    elseif GreysBeGoneDB and GreysBeGoneDB.verboseNoGreys then
        PrintWarn("No greys to sell.")
    end
end

frame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == addonName then
        ensureDefaults()
        if ns.InitLauncher then
            ns.InitLauncher()
        end
        return
    end

    -- A new session starts on login; /reload and zoning keep the current one.
    if event == "PLAYER_ENTERING_WORLD" then
        if arg1 then
            ensureDefaults()
            local s = charStats()
            if s then
                s.session = newBucket()
            end
        end
        if ns.OnStatsChanged then
            ns.OnStatsChanged()
        end
        return
    end

    if event == "MERCHANT_SHOW" then
        merchantOpen = true
        ensureDefaults()
        repairItemsIfEnabled()
        sellGreys()
        return
    end

    if event == "MERCHANT_CLOSED" then
        merchantOpen = false
    end
end)

-- =====================
-- Stats window
-- =====================
-- Chat uses a proportional font, so the stats get a small window with real columns.
local COLUMNS = {
    { title = "",                width = 220, justify = "LEFT"  },
    { title = "Greys",           width = 60,  justify = "RIGHT" },
    { title = "Gold from greys", width = 120, justify = "RIGHT" },
    { title = "Repairs",         width = 120, justify = "RIGHT" },
    { title = "Net",             width = 120, justify = "RIGHT" },
}
local COL_GAP   = 12
local ROW_H     = 20
local PAD       = 16
local MAX_ROWS  = 3

local statsFrame

local function netText(b)
    local net = (b.sold or 0) - (b.repaired or 0)
    if net > 0 then
        return "|cff00ff00+|r" .. coin(net)
    elseif net < 0 then
        return "|cffff4040-|r" .. coin(-net)
    end
    return coin(0)
end

local function statsRows()
    local s = charStats()
    if not s then
        return {}
    end

    local all = newBucket()
    local chars = 0
    for _, cs in pairs(GreysBeGoneDB.stats or {}) do
        if type(cs) == "table" and cs.total then
            chars = chars + 1
            all.sold = all.sold + (cs.total.sold or 0)
            all.items = all.items + (cs.total.items or 0)
            all.repaired = all.repaired + (cs.total.repaired or 0)
        end
    end

    local rows = {
        { "This session", s.session },
        { "This character (since " .. date("%Y-%m-%d", s.since) .. ")", s.total },
    }
    if chars > 1 then
        rows[#rows + 1] = { string.format("All %d characters", chars), all }
    end
    return rows
end

function refreshStatsWindow()
    if not statsFrame or not statsFrame:IsShown() then
        return
    end

    local rows = statsRows()
    for r = 1, MAX_ROWS do
        local cells = statsFrame.cells[r]
        local row = rows[r]
        for c = 1, #COLUMNS do
            if row then
                local b = row[2]
                local text
                if c == 1 then text = "|cffffd100" .. row[1] .. "|r"
                elseif c == 2 then text = tostring(b.items or 0)
                elseif c == 3 then text = coin(b.sold)
                elseif c == 4 then text = coin(b.repaired)
                else text = netText(b) end
                cells[c]:SetText(text)
                cells[c]:Show()
            else
                cells[c]:Hide()
            end
        end
    end

    local shown = math.max(#rows, 1)
    statsFrame:SetHeight(PAD + 24 + ROW_H * (shown + 1) + PAD)
end

local function createStatsWindow()
    local width = PAD * 2 + COL_GAP * (#COLUMNS - 1)
    for _, col in ipairs(COLUMNS) do
        width = width + col.width
    end

    local f = CreateFrame("Frame", "GreysBeGoneStatsFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(width, 140)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScript("OnShow", refreshStatsWindow)
    tinsert(UISpecialFrames, f:GetName()) -- Escape closes it

    local title = f.TitleText
    if not title then
        title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        title:SetPoint("TOP", 0, -5)
    end
    title:SetText("Greys Be Gone - Stats")

    local function cell(row, c, font)
        local fs = f:CreateFontString(nil, "OVERLAY", font)
        local x = PAD
        for i = 1, c - 1 do
            x = x + COLUMNS[i].width + COL_GAP
        end
        fs:SetPoint("TOPLEFT", f, "TOPLEFT", x, -(PAD + 24 + ROW_H * row))
        fs:SetWidth(COLUMNS[c].width)
        fs:SetJustifyH(COLUMNS[c].justify)
        fs:SetWordWrap(false)
        return fs
    end

    for c, col in ipairs(COLUMNS) do
        cell(0, c, "GameFontNormalSmall"):SetText(col.title)
    end

    f.cells = {}
    for r = 1, MAX_ROWS do
        f.cells[r] = {}
        for c = 1, #COLUMNS do
            f.cells[r][c] = cell(r, c, "GameFontHighlight")
        end
    end

    f:Hide()
    return f
end

function toggleStatsWindow()
    statsFrame = statsFrame or createStatsWindow()
    if statsFrame:IsShown() then
        statsFrame:Hide()
    else
        statsFrame:Show()
    end
end

-- Shared with GreysBeGone_Launcher.lua (Broker feed + minimap button).
ns.coin = coin
ns.netText = netText
ns.statsRows = statsRows
ns.ToggleStatsWindow = toggleStatsWindow

-- =====================
-- Slash Commands
-- =====================
SLASH_GREYSBEGONE1 = "/gbg"

SlashCmdList["GREYSBEGONE"] = function(msg)
    ensureDefaults()

    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")

    if msg == "toggle" then
        GreysBeGoneDB.autoRepair = not GreysBeGoneDB.autoRepair

        if GreysBeGoneDB.autoRepair then
            PrintOK("Auto-repair is |cff00ff00ENABLED|r.")
        else
            PrintWarn("Auto-repair is |cffff0000DISABLED|r.")
        end

        return
    end

    if msg == "chatty" then
        GreysBeGoneDB.verboseNoGreys = not GreysBeGoneDB.verboseNoGreys

        if GreysBeGoneDB.verboseNoGreys then
            PrintOK("No-grey message is |cff00ff00ENABLED|r.")
        else
            PrintWarn("No-grey message is |cffff0000DISABLED|r.")
        end

        return
    end

    if msg == "sell" then
        if not merchantOpen then
            PrintWarn("Open a vendor first.")
            return
        end

        sellGreys()
        return
    end

    if msg == "stats" then
        if not charStats() then
            PrintWarn("Stats are not available yet.")
            return
        end
        toggleStatsWindow()
        return
    end

    if msg == "stats reset" then
        local s = charStats()
        if s then
            s.total = newBucket()
            s.session = newBucket()
            s.since = time()
        end
        refreshStatsWindow()
        if ns.OnStatsChanged then
            ns.OnStatsChanged()
        end
        PrintOK("Stats reset for this character.")
        return
    end

    if msg == "minimap" then
        GreysBeGoneDB.minimap.hide = not GreysBeGoneDB.minimap.hide
        if ns.UpdateMinimapButton then
            ns.UpdateMinimapButton()
        end
        if GreysBeGoneDB.minimap.hide then
            PrintWarn("Minimap button hidden. /gbg minimap brings it back.")
        else
            PrintOK("Minimap button shown.")
        end
        return
    end

    if msg == "status" or msg == "" then
        local ar = GreysBeGoneDB.autoRepair and "|cff00ff00ENABLED|r" or "|cffff0000DISABLED|r"
        local ng = GreysBeGoneDB.verboseNoGreys and "|cff00ff00ENABLED|r" or "|cffff0000DISABLED|r"

        PrintOK("Status → Auto-repair: " .. ar .. " | No-grey message: " .. ng)
        return
    end

    PrintWarn("Commands: /gbg status, /gbg toggle, /gbg chatty, /gbg sell, /gbg stats, /gbg stats reset, /gbg minimap")
end
