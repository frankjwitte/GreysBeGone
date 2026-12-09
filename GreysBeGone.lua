-- GreysBeGone.lua – vendor janitor with /gbg toggle, status + stats

local addonName, ns = ...

-- =====================
-- SavedVariables & Defaults
-- =====================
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

-- =====================
-- Repair
-- =====================
-- Set when a repair failed for lack of gold: retried on PLAYER_MONEY while the vendor is open,
-- because the gold from the greys just sold may still be on its way.
local waitingForMoney = false

local function stopWaitingForMoney()
    waitingForMoney = false
    frame:UnregisterEvent("PLAYER_MONEY")
end

-- Returns false only when a repair is needed but there is not enough gold.
local function tryRepair()
    local cost, canRepair = GetRepairAllCost()
    if not canRepair or not cost or cost <= 0 then
        return true
    end
    if GetMoney() < cost then
        return false
    end

    RepairAllItems()
    addStat("repaired", cost)
    PrintOK("Repaired items for " .. coin(cost))
    return true
end

local function repairItemsIfEnabled()
    if not merchantOpen or not GreysBeGoneDB or not GreysBeGoneDB.autoRepair then
        return
    end
    if not CanMerchantRepair() or tryRepair() then
        return
    end

    waitingForMoney = true
    frame:RegisterEvent("PLAYER_MONEY")
    C_Timer.After(1, function()
        if waitingForMoney and merchantOpen then
            local cost = GetRepairAllCost()
            PrintErr("Not enough money to repair (" .. coin(cost) .. "). Will repair once you have it while this vendor is open.")
        end
    end)
end

-- =====================
-- Selling
-- =====================
-- Retail 12.x removed the global GetItemInfo; Classic clients may lack C_Item.GetItemInfo.
local GetItemInfoCompat = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-- Selling a whole bag of greys in one go can make the server drop some of the sales,
-- so greys are sold in small batches and only counted once they have left the bags.
local SELL_BATCH    = 10   -- items per batch
local SELL_INTERVAL = 0.2  -- seconds between batches and between checks
local VERIFY_TRIES  = 10   -- checks to wait for the server to confirm the last sales

local selling = false

local function sellPrice(itemID)
    return (select(11, GetItemInfoCompat(itemID)))
end

local function findGreys()
    local queue = {}
    for bag = 0, NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            -- Poor / grey quality is 0. Container info is available instantly, no item cache needed.
            if info and info.itemID and info.quality == 0 and not info.hasNoValue and not info.isLocked then
                queue[#queue + 1] = { bag = bag, slot = slot, itemID = info.itemID, count = info.stackCount or 1 }
                -- The sell price needs the item cache; ask for it now so it is there when counting.
                if not sellPrice(info.itemID) and C_Item and C_Item.RequestLoadItemDataByID then
                    C_Item.RequestLoadItemDataByID(info.itemID)
                end
            end
        end
    end
    return queue
end

-- "sold" once the item has left its slot, "pending" while the server has not answered yet.
local function slotState(e)
    local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
    if not info or info.itemID ~= e.itemID then
        return "sold"
    end
    return info.isLocked and "pending" or "kept"
end

local function finishSelling(queue, onDone)
    local tries = 0

    local function check()
        local gold, items, unsold, pending = 0, 0, 0, false
        for _, e in ipairs(queue) do
            if e.attempted then
                local state = slotState(e)
                if state == "sold" then
                    items = items + e.count
                    gold = gold + (sellPrice(e.itemID) or 0) * e.count
                elseif state == "pending" then
                    pending = true
                    unsold = unsold + e.count
                else
                    unsold = unsold + e.count
                end
            end
        end

        if pending and tries < VERIFY_TRIES then
            tries = tries + 1
            C_Timer.After(SELL_INTERVAL, check)
            return
        end

        selling = false
        addStat("sold", gold)
        addStat("items", items)

        if items > 0 then
            local what = items == 1 and "1 grey" or (items .. " greys")
            if gold > 0 then
                PrintOK("Sold " .. what .. " for " .. coin(gold))
            else
                PrintOK("Sold " .. what .. ".")
            end
        end
        if unsold > 0 then
            PrintWarn(unsold .. " grey(s) could not be sold. /gbg sell tries again.")
        end

        onDone()
    end

    check()
end

-- Sells all greys, then calls onDone. Returns false (and does nothing) if a sale is already running.
local function sellGreys(onDone)
    onDone = onDone or function() end
    if selling then
        return false
    end

    local queue = findGreys()
    if #queue == 0 then
        if GreysBeGoneDB and GreysBeGoneDB.verboseNoGreys then
            PrintWarn("No greys to sell.")
        end
        onDone()
        return true
    end

    selling = true
    local nextIndex = 1

    local function sellBatch()
        -- Closing the vendor stops the sale; what was sold so far is still counted.
        if not merchantOpen then
            finishSelling(queue, onDone)
            return
        end

        local last = math.min(nextIndex + SELL_BATCH - 1, #queue)
        for i = nextIndex, last do
            local e = queue[i]
            -- Skip the slot if the bags were rearranged since the scan.
            local info = C_Container.GetContainerItemInfo(e.bag, e.slot)
            if info and info.itemID == e.itemID and not info.isLocked then
                e.count = info.stackCount or e.count
                e.attempted = true
                C_Container.UseContainerItem(e.bag, e.slot)
            end
        end
        nextIndex = last + 1

        if nextIndex <= #queue then
            C_Timer.After(SELL_INTERVAL, sellBatch)
        else
            C_Timer.After(SELL_INTERVAL, function() finishSelling(queue, onDone) end)
        end
    end

    sellBatch()
    return true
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
        -- Sell first, so the gold from the greys can pay for the repair.
        if not sellGreys(repairItemsIfEnabled) then
            repairItemsIfEnabled()
        end
        return
    end

    if event == "PLAYER_MONEY" then
        if waitingForMoney and merchantOpen and tryRepair() then
            stopWaitingForMoney()
        end
        return
    end

    if event == "MERCHANT_CLOSED" then
        merchantOpen = false
        stopWaitingForMoney()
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

        if not sellGreys() then
            PrintWarn("Already selling.")
        end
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

        PrintOK("Status - Auto-repair: " .. ar .. " | No-grey message: " .. ng)
        return
    end

    PrintWarn("Commands: /gbg status, /gbg toggle, /gbg chatty, /gbg sell, /gbg stats, /gbg stats reset, /gbg minimap")
end
