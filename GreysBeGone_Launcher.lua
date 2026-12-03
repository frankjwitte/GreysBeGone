-- GreysBeGone_Launcher.lua – things to click: a LibDataBroker feed (Titan Panel, ElvUI,
-- ChocolateBar, Bazooka, ...) and a minimap button. Both open the stats window.

local _, ns = ...

local ICON = "Interface\\Icons\\INV_Misc_Coin_02"

-- =====================
-- Shared tooltip
-- =====================
local function fillTooltip(tooltip)
    tooltip:AddLine("Greys Be Gone")

    for _, row in ipairs(ns.statsRows()) do
        local label, b = row[1], row[2]
        tooltip:AddLine(" ")
        tooltip:AddDoubleLine(label, ns.netText(b), 1, 0.82, 0, 1, 1, 1)
        tooltip:AddDoubleLine("  Greys sold", tostring(b.items or 0), 0.7, 0.7, 0.7, 1, 1, 1)
        tooltip:AddDoubleLine("  Gold from greys", ns.coin(b.sold), 0.7, 0.7, 0.7, 1, 1, 1)
        tooltip:AddDoubleLine("  Repairs", ns.coin(b.repaired), 0.7, 0.7, 0.7, 1, 1, 1)
    end

    tooltip:AddLine(" ")
    tooltip:AddLine("Click: open/close the stats window", 0.5, 0.5, 0.5)
end

-- =====================
-- LibDataBroker feed
-- =====================
local LDB = LibStub and LibStub("LibDataBroker-1.1", true)
local broker

if LDB then
    broker = LDB:NewDataObject("GreysBeGone", {
        type = "data source",
        label = "Greys",
        text = "Greys Be Gone",
        icon = ICON,
        OnClick = function(_, button)
            if button == "LeftButton" then
                ns.ToggleStatsWindow()
            end
        end,
        OnTooltipShow = fillTooltip,
    })
end

local function updateBroker()
    if not broker then
        return
    end
    local session = ns.statsRows()[1]
    broker.text = session and ns.netText(session[2]) or "Greys Be Gone"
end

-- =====================
-- Minimap button
-- =====================
local minimapButton

local function positionMinimapButton()
    local angle = math.rad(GreysBeGoneDB.minimap.angle or 200)
    local radius = (Minimap:GetWidth() / 2) + 10
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function dragUpdate()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    GreysBeGoneDB.minimap.angle = math.deg(math.atan2(py / scale - my, px / scale - mx))
    positionMinimapButton()
end

local function createMinimapButton()
    local b = CreateFrame("Button", "GreysBeGoneMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(ICON)
    icon:SetSize(17, 17)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(_, button)
        if button == "LeftButton" then
            ns.ToggleStatsWindow()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", dragUpdate)
        GameTooltip:Hide()
    end)
    b:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        fillTooltip(GameTooltip)
        GameTooltip:AddLine("Drag: move around the minimap", 0.5, 0.5, 0.5)
        GameTooltip:AddLine("/gbg minimap: hide this button", 0.5, 0.5, 0.5)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    return b
end

function ns.UpdateMinimapButton()
    if GreysBeGoneDB.minimap.hide then
        if minimapButton then
            minimapButton:Hide()
        end
        return
    end
    minimapButton = minimapButton or createMinimapButton()
    positionMinimapButton()
    minimapButton:Show()
end

-- =====================
-- Hooks called from GreysBeGone.lua
-- =====================
function ns.InitLauncher()
    if type(GreysBeGoneDB.minimap) ~= "table" then
        GreysBeGoneDB.minimap = { hide = false, angle = 200 }
    end
    ns.UpdateMinimapButton()
    -- The Broker text is filled on PLAYER_ENTERING_WORLD, once the character name is known.
end

function ns.OnStatsChanged()
    updateBroker()
end
