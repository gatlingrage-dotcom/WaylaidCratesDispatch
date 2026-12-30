local _, ns = ...

local ROW_HEIGHT = 24

local view -- the tab's widgets: { panel, tabs, content, status, empty, rows }

local function Money(copper)
    return GetMoneyString(math.floor(copper + 0.5), true)
end

local function Label(parent, x, width, justify)
    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    label:SetPoint("LEFT", x, 0)
    label:SetWidth(width)
    label:SetJustifyH(justify or "LEFT")
    label:SetWordWrap(false)
    return label
end

local function GetRow(view, index)
    local rows, content = view.rows, view.content
    local row = rows[index]
    if row then return row end

    row = CreateFrame("Frame", nil, content)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT")

    row.background = row:CreateTexture(nil, "BACKGROUND")
    row.background:SetAllPoints()

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(20, 20)

    row.title = Label(row, 30, 340)
    row.title:SetFontObject("GameFontNormal")
    row.name = Label(row, 46, 190)
    row.have = Label(row, 240, 150)
    row.each = Label(row, 392, 90, "RIGHT")
    row.total = Label(row, 488, 120, "RIGHT")

    row.button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.button:SetSize(115, 22)
    row.button:SetPoint("LEFT", 615, 0)

    -- Pack quantity, on the Cheapest tab's header rows only.
    local function Step(x, text, delta)
        local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        button:SetSize(22, 22)
        button:SetPoint("LEFT", x, 0)
        button:SetText(text)
        button:SetScript("OnClick", function()
            ns.SetQuantity(row.pack, row.pack.want + delta)
        end)
        return button
    end
    row.minus = Step(374, "-", -1)
    row.quantity = Label(row, 398, 26, "CENTER")
    row.plus = Step(426, "+", 1)

    row:EnableMouse(true)
    row:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)

    rows[index] = row
    return row
end

local function ShowHeader(row, itemID, title)
    row.itemID = itemID
    row.background:SetColorTexture(1, 0.82, 0, 0.12)
    row.icon:SetPoint("LEFT", 4, 0)
    row.icon:SetTexture(C_Item.GetItemIconByID(itemID))
    row.title:SetText(title)
    row.name:SetText("")
    row.have:SetText("")
    row.each:SetText("")
    row.total:SetText("")
    row.button:Hide()
end

local function ShowItem(row, itemID, highlight, name, have)
    row.itemID = itemID
    row.background:SetColorTexture(0.1, 0.8, 0.1, highlight and 0.15 or 0)
    row.icon:SetPoint("LEFT", 22, 0)
    row.icon:SetTexture(C_Item.GetItemIconByID(itemID))
    row.title:SetText("")
    row.name:SetText(name)
    row.have:SetText(have)
end

-- The price columns and the Buy / Confirm button. onBuy is nil when the row
-- has nothing to buy.
local function ShowPrice(row, itemID, each, total, onBuy)
    local purchase = ns.purchase
    local mine = onBuy and purchase and purchase.itemID == itemID
    local button = row.button
    button:SetShown(onBuy ~= nil)
    button:SetScript("OnClick", nil)
    if mine and purchase.phase == "quoted" then
        each = "|cffffd100Pay|r"
        total = "|cffffd100" .. Money(purchase.total) .. "|r"
        button:SetText("Confirm")
        button:Enable()
        button:SetScript("OnClick", ns.Confirm)
    elseif mine then
        button:SetText(purchase.phase == "buying" and "Buying..." or "Pricing...")
        button:Disable()
    elseif onBuy then
        button:SetText("Buy")
        button:SetEnabled(not (purchase and purchase.phase == "buying"))
        button:SetScript("OnClick", onBuy)
    end
    row.each:SetText(each)
    row.total:SetText(total)
end

local function ShowOption(row, option)
    local have = "have " .. option.bags
    if option.mail > 0 then have = have .. ", mail " .. option.mail end
    if option.missing > 0 then have = have .. ", buy " .. option.missing end
    ShowItem(row, option.itemID, option.cheapest,
        ("%d x %s"):format(option.need, ns.ItemName(option.itemID)), have)

    local each, total, onBuy = "", "", nil
    if option.state == "priced" then
        each = Money(option.cost / option.missing) .. " ea"
        total = Money(option.cost)
        if option.cheapest then total = "|cff40ff40" .. total .. "|r" end
        local itemID, quantity = option.itemID, option.missing
        onBuy = function() ns.Buy(itemID, quantity) end
    elseif option.state == "owned" then
        total = option.bags >= option.need and "|cff40ff40Ready|r" or "|cffffd100In mail|r"
    elseif option.state == "short" then
        total = ("|cffff6060only %d listed|r"):format(option.available)
    elseif option.state == "single" then
        total = "use Buy tab"
    elseif option.state == "failed" then
        total = "|cffff6060no answer|r"
    else
        total = "|cff808080checking...|r"
    end
    ShowPrice(row, option.itemID, each, total, onBuy)
end

local function ShowCrate(row, pack)
    local have = "have " .. pack.bags
    if pack.mail > 0 then have = have .. ", mail " .. pack.mail end
    if pack.toBuy > 0 then have = have .. ", buy " .. pack.toBuy end
    ShowItem(row, pack.itemID, false, ("%d x %s"):format(pack.want, ns.ItemName(pack.itemID)), have)

    local each, total, onBuy = "", "", nil
    if pack.toBuy == 0 then
        total = pack.bags >= pack.want and "|cff40ff40Ready|r" or "|cffffd100In mail|r"
    elseif not pack.listed then
        total = "|cff808080checking...|r"
    elseif not pack.crateCost then
        total = ("|cffff6060only %d listed|r"):format(pack.listed)
    else
        local itemID, listing, commodity, toBuy = pack.itemID, pack.listing, pack.commodity, pack.toBuy
        each = Money(listing.price) .. " ea"
        total = Money(pack.crateCost)
        onBuy = function()
            if commodity then
                ns.Buy(itemID, toBuy)
            else
                ns.BuyItem(itemID, listing.auctionID, listing.price)
            end
        end
    end
    ShowPrice(row, pack.itemID, each, total, onBuy)
end

-- The header's quantity controls and its one button, which does the next
-- purchase toward the whole pack.
local function ShowPack(row, pack, rank)
    local name = ns.ItemName(pack.itemID):gsub("^Waylaid Crate:%s*", "")
    ShowHeader(row, pack.itemID, ("#%d  %s  -  %s per coin (%d)"):format(
        rank, name, Money(pack.rank), pack.crate.favor))
    row.pack = pack
    row.quantity:SetText(pack.want)
    row.quantity:Show()
    row.minus:Show()
    row.plus:Show()
    row.minus:SetEnabled(pack.want > 1)
    row.plus:SetEnabled(pack.want < ns.MaxPacks(pack))

    local state, purchase = pack.state, ns.purchase
    local stepItem = state == "mats" and pack.option.itemID or pack.itemID
    local mine = purchase and purchase.itemID == stepItem and (state == "mats" or state == "crate")
    local text, total, onClick = "Buy pack", "", nil
    if pack.total then total = "total " .. Money(pack.total) end

    if mine and purchase.phase == "quoted" then
        total = "|cffffd100Pay " .. Money(purchase.total) .. "|r"
        text, onClick = state == "mats" and "Pay mats" or "Pay crates", ns.Confirm
    elseif mine then
        text = purchase.phase == "buying" and "Buying..." or "Pricing..."
    elseif state == "mats" or state == "crate" then
        onClick = function() ns.BuyPack(pack) end
        if state == "crate" and pack.commodity then
            text = "Buy crates"
        elseif state == "crate" then
            text = ("Buy crate %d/%d"):format(pack.owned + 1, pack.want)
            total = "crate " .. Money(pack.listing.price)
        end
    elseif state == "ready" then
        local inBags = pack.bags >= pack.want and pack.option.bags >= pack.option.need
        text = inBags and "Ready" or "In mail"
    elseif state == "checking" then
        text = "Checking..."
    else
        text = "Can't fill"
        total = state == "crates" and "|cffff6060too few crates|r" or "|cffff6060too few mats|r"
    end

    row.total:SetText(total)
    row.button:Show()
    row.button:SetText(text)
    row.button:SetEnabled(onClick ~= nil and not (purchase and purchase.phase == "buying"))
    row.button:SetScript("OnClick", onClick)
end

local function DrawCrates(view, nextRow)
    local crates = ns.FindCrates()
    for _, entry in ipairs(crates) do
        ShowHeader(nextRow(), entry.itemID, ("%s  x%d"):format(ns.ItemName(entry.itemID), entry.count))
        for _, option in ipairs(ns.Options(entry)) do
            ShowOption(nextRow(), option)
        end
    end
    view.empty:SetText("No Waylaid Crates in your bags.")
    view.empty:SetShown(#crates == 0)
    return "Any one row fills the crate. Cheapest is green."
end

local function DrawFinder(view, nextRow)
    local entries, skipped = ns.Finder()
    for rank, entry in ipairs(entries) do
        ShowPack(nextRow(), entry, rank)
        ShowCrate(nextRow(), entry)
        entry.option.cheapest = rank == 1
        ShowOption(nextRow(), entry.option)
    end
    view.empty:SetText(skipped.checking > 0 and "Checking the auction house..."
        or "No crate can be bought and filled right now.")
    view.empty:SetShown(#entries == 0)
    return ("Cheapest per coin first. %d not listed, %d short of materials.")
        :format(skipped.unlisted, skipped.materials)
end

local function ShowWrit(row, writ)
    local have = "have " .. writ.bags
    if writ.mail > 0 then have = have .. ", mail " .. writ.mail end
    if writ.missing > 0 and not writ.done then have = have .. ", buy " .. writ.missing end
    ShowItem(row, writ.itemID, false, ("%d x %s"):format(writ.count, ns.ItemName(writ.itemID)), have)

    local each, total, onBuy = "", "", nil
    if writ.state == "priced" then
        local itemID, listing, missing = writ.itemID, writ.listing, writ.missing
        each = Money(writ.commodity and writ.cost / missing or listing.price) .. " ea"
        total = Money(writ.cost)
        onBuy = function()
            -- Gear and the like sells one auction at a time.
            if writ.commodity then
                ns.Buy(itemID, missing)
            else
                ns.BuyItem(itemID, listing.auctionID, listing.price)
            end
        end
    elseif writ.state == "owned" then
        total = writ.bags >= writ.count and "|cff40ff40Ready|r" or "|cffffd100In mail|r"
    elseif writ.state == "short" then
        total = writ.available == 0 and "|cffff6060none listed|r"
            or ("|cffff6060only %d listed|r"):format(writ.available)
    elseif writ.state == "failed" then
        total = "|cffff6060no answer|r"
    elseif writ.state == "unknown" then
        total = "|cff808080checking...|r"
    end
    ShowPrice(row, writ.itemID, each, total, onBuy)
end

local function DrawWrits(view, nextRow)
    local writs = ns.Writs()
    local total = 0
    for _, writ in ipairs(writs) do
        local row = nextRow()
        ShowHeader(row, writ.writID, ns.ItemName(writ.writID))
        row.total:SetText(writ.accepted and "in quest log" or writ.done and "already done" or "in bags")
        ShowWrit(nextRow(), writ)
        total = total + (writ.cost or 0)
    end
    view.empty:SetText("No Craftsman's Writs in your bags or quest log.")
    view.empty:SetShown(#writs == 0)
    return "To buy everything listed: " .. Money(total)
end

local DRAW = { crates = DrawCrates, finder = DrawFinder, writs = DrawWrits }
local SUBTABS = { { "crates", "Crates" }, { "finder", "Cheapest" }, { "writs", "Writs" } }

local function Draw()
    if not (view and view.panel:IsVisible()) then return end

    local index = 0
    local function nextRow()
        index = index + 1
        local row = GetRow(view, index)
        row.minus:Hide()
        row.plus:Hide()
        row.quantity:Hide()
        row:Show()
        return row
    end

    local summary = DRAW[ns.view](view, nextRow)
    for i = index + 1, #view.rows do
        view.rows[i]:Hide()
    end
    view.content:SetHeight(math.max(1, index * ROW_HEIGHT))

    local remaining = ns.Remaining()
    view.status:SetText(remaining > 0 and ("Checking prices, %d left..."):format(remaining) or summary)
end

-- Coalesces bursts of events into one redraw on the next frame.
local drawQueued = false
function ns.Refresh()
    if drawQueued then return end
    drawQueued = true
    C_Timer.After(0, function()
        drawQueued = false
        Draw()
    end)
end

local function SelectSubTab(name)
    for key, button in pairs(view.tabs) do
        if key == name then button:LockHighlight() else button:UnlockHighlight() end
    end
    view.allCopies:SetShown(name == "crates")
    ns.Show(name)
end

local function BuildPanel()
    view = { rows = {}, tabs = {} }

    local panel = CreateFrame("Frame", nil, AuctionHouseFrame)
    view.panel = panel
    panel:SetPoint("TOPLEFT", 8, -28)
    panel:SetPoint("BOTTOMRIGHT", -8, 30)
    panel:Hide()

    local inset = CreateFrame("Frame", nil, panel, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", 0, -50)
    inset:SetPoint("BOTTOMRIGHT")

    for i, subtab in ipairs(SUBTABS) do
        local name = subtab[1]
        local button = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        button:SetSize(100, 22)
        button:SetPoint("TOPLEFT", 64 + (i - 1) * 104, -3)
        button:SetText(subtab[2])
        button:SetScript("OnClick", function()
            if ns.view == name then return end
            ns.CancelPurchase()
            view.scroll:SetVerticalScroll(0)
            SelectSubTab(name)
        end)
        view.tabs[name] = button
    end

    view.status = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    view.status:SetPoint("TOPLEFT", 64, -32)

    local refresh = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    refresh:SetSize(120, 22)
    refresh:SetPoint("TOPRIGHT", -4, -3)
    refresh:SetText("Refresh prices")
    refresh:SetScript("OnClick", function()
        ns.CancelPurchase()
        ns.frozen = false
        ns.Scan(true)
        ns.Refresh()
    end)

    local all = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    view.allCopies = all
    all:SetSize(24, 24)
    all:SetPoint("RIGHT", refresh, "LEFT", -130, 0)
    local allLabel = all:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    allLabel:SetPoint("LEFT", all, "RIGHT", 2, 0)
    allLabel:SetText("Buy for all copies")
    all:SetScript("OnClick", function(self)
        ns.CancelPurchase()
        ns.allCopies = self:GetChecked() and true or false
        ns.Refresh()
    end)

    local scroll = CreateFrame("ScrollFrame", nil, inset, "UIPanelScrollFrameTemplate")
    view.scroll = scroll
    scroll:SetPoint("TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", -28, 6)
    view.content = CreateFrame("Frame", nil, scroll)
    view.content:SetSize(740, 1)
    scroll:SetScrollChild(view.content)

    view.empty = inset:CreateFontString(nil, "ARTWORK", "GameFontDisableLarge")
    view.empty:SetPoint("CENTER")

    panel:SetScript("OnShow", function() SelectSubTab(ns.view) end)
    panel:SetScript("OnHide", function()
        ns.scanning = false
        ns.CancelPurchase()
    end)
    return panel
end

function ns.CreateTabs()
    if view or not AuctionHouseFrame then return end
    local tabs = LibStub("LibAHTab-1-0")
    tabs:CreateTab("WaylaidCratesDispatch", BuildPanel(), "Dispatch", "Waylaid Crates Dispatch")
end
