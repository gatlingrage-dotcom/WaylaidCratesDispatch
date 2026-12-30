local _, ns = ...

local SEARCH_TIMEOUT = 6
local QUOTE_TIMEOUT = 10
local BUY_TIMEOUT = 15
local QUOTE_HOLD = 30
local PRICE_MAX_AGE = 300

ns.prices = {}       -- itemID -> { listings = { { price, quantity, auctionID } }, full, time, notCommodity, failed }
ns.queue = {}
ns.current = nil     -- search awaiting an answer: { itemID }
ns.purchase = nil    -- { itemID, quantity, phase = "asking" | "quoted" | "buying", total, auctionID }
ns.scanning = false  -- true while one of our tabs is showing
ns.view = "crates"   -- which tab: "crates" (held), "finder" (cheapest to fill) or "writs"
ns.allCopies = false
ns.quantity = {}     -- crate -> packs wanted on the Cheapest tab
ns.frozen = false    -- true once buying starts, so rows stop moving

local MAX_PACKS = 20
local order = {}     -- crate -> position last shown on the Cheapest tab
local queued = {}

function ns.Refresh() end

function ns.Print(text)
    print("|cff33ff99Waylaid Crates:|r " .. text)
end

function ns.ItemName(itemID)
    local name = C_Item.GetItemNameByID(itemID)
    if name then return name end
    C_Item.RequestLoadItemDataByID(itemID)
    return "item:" .. itemID
end

---------------------------------------------------------------------------
-- Bags
---------------------------------------------------------------------------

local function CrateFor(itemID)
    for _, crate in ipairs(ns.CRATES) do
        if crate.id == itemID then return crate end
    end
    local name = C_Item.GetItemNameByID(itemID)
    name = name and name:lower()
    if not (name and name:find("^waylaid crate")) then return nil end
    for _, crate in ipairs(ns.CRATES) do
        if name:find(crate.words[1], 1, true) and name:find(crate.words[2], 1, true) then
            return crate
        end
    end
end

-- Returns { { crate, itemID, count } } for the crates in the bags, in data order.
function ns.FindCrates()
    local found = {}
    for bag = 0, 5 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local crate = info and CrateFor(info.itemID)
            if crate then
                found[crate] = found[crate] or { crate = crate, itemID = info.itemID, count = 0 }
                found[crate].count = found[crate].count + (info.stackCount or 1)
            end
        end
    end
    local list = {}
    for _, crate in ipairs(ns.CRATES) do
        if found[crate] then list[#list + 1] = found[crate] end
    end
    return list
end

-- The writs in the bags or the quest log: { { writID, itemID, count,
-- accepted, done } }.
function ns.HeldWrits()
    local inBags = {}
    for bag = 0, 5 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and ns.WRITS[info.itemID] then inBags[info.itemID] = true end
        end
    end
    local list = {}
    for writID, itemID in pairs(ns.WRITS) do
        local quest = ns.WritQuest(writID)
        local accepted = C_QuestLog.IsOnQuest(quest)
        if accepted or inBags[writID] then
            list[#list + 1] = { writID = writID, itemID = itemID, count = ns.WRIT_COUNTS[writID] or 1,
                accepted = accepted, done = not accepted and C_QuestLog.IsQuestFlaggedCompleted(quest) }
        end
    end
    return list
end

---------------------------------------------------------------------------
-- Bought, still in the mail
---------------------------------------------------------------------------

local function Pending()
    WaylaidCratesDispatchDB = WaylaidCratesDispatchDB or {}
    WaylaidCratesDispatchDB.pending = WaylaidCratesDispatchDB.pending or {}
    return WaylaidCratesDispatchDB.pending
end

function ns.InMail(itemID)
    local entry = Pending()[itemID]
    return entry and entry.count or 0
end

local function AddToMail(itemID, quantity)
    local entry = Pending()[itemID] or { count = 0, owned = C_Item.GetItemCount(itemID) }
    entry.count = entry.count + quantity
    Pending()[itemID] = entry
end

-- Anything that shows up in the bags is assumed to be what was in the mail.
function ns.Reconcile()
    for itemID, entry in pairs(Pending()) do
        local owned = C_Item.GetItemCount(itemID)
        if owned > entry.owned then
            entry.count = entry.count - (owned - entry.owned)
        end
        entry.owned = owned
        if entry.count <= 0 then Pending()[itemID] = nil end
    end
end

function ns.ResetMail()
    WaylaidCratesDispatchDB = WaylaidCratesDispatchDB or {}
    WaylaidCratesDispatchDB.pending = {}
    ns.Refresh()
end

---------------------------------------------------------------------------
-- Costing
---------------------------------------------------------------------------

-- Cost of the cheapest `quantity` units, and how many of them are listed.
function ns.Cost(listings, quantity)
    local total, got = 0, 0
    for _, listing in ipairs(listings) do
        if got >= quantity then break end
        local take = math.min(listing.quantity, quantity - got)
        total = total + take * listing.price
        got = got + take
    end
    return total, got
end

-- The options that fill one crate type, cheapest first.
function ns.Options(entry, copies)
    copies = copies or (ns.allCopies and entry.count or 1)
    local options = {}
    for _, bundle in ipairs(entry.crate.bundles) do
        local itemID, per = bundle[1], bundle[2]
        local need = per * copies
        local bags, mail = C_Item.GetItemCount(itemID), ns.InMail(itemID)
        local missing = math.max(0, need - bags - mail)
        local option = { itemID = itemID, need = need, bags = bags, mail = mail, missing = missing }
        local data = ns.prices[itemID]
        if missing == 0 then
            option.state, option.cost = "owned", 0
        elseif not data then
            option.state = "unknown"
        elseif data.failed then
            option.state = "failed"
        elseif data.notCommodity then
            option.state = "single"
        else
            local cost, got = ns.Cost(data.listings, missing)
            option.available = got
            if got < missing then
                option.state = "short"
            else
                option.state, option.cost = "priced", cost
            end
        end
        options[#options + 1] = option
    end

    local rank = { owned = 1, priced = 2, unknown = 3, short = 4, single = 5, failed = 6 }
    table.sort(options, function(a, b)
        if rank[a.state] ~= rank[b.state] then return rank[a.state] < rank[b.state] end
        if a.state == "priced" and a.cost ~= b.cost then return a.cost < b.cost end
        return a.itemID < b.itemID
    end)

    local settled = true
    for _, option in ipairs(options) do
        if option.state == "unknown" then settled = false end
    end
    if settled and options[1].state == "priced" then options[1].cheapest = true end
    return options
end

---------------------------------------------------------------------------
-- Craftsman's Writs
---------------------------------------------------------------------------

-- Each held writ with what it still needs, cheapest to complete first.
function ns.Writs()
    local writs = ns.HeldWrits()
    for _, writ in ipairs(writs) do
        writ.bags, writ.mail = C_Item.GetItemCount(writ.itemID), ns.InMail(writ.itemID)
        writ.missing = math.max(0, writ.count - writ.bags - writ.mail)
        local data = ns.prices[writ.itemID]
        if writ.done then
            writ.state = "done"
        elseif writ.missing == 0 then
            writ.state = "owned"
        elseif not data then
            writ.state = "unknown"
        elseif data.failed then
            writ.state = "failed"
        else
            local cost, got = ns.Cost(data.listings, writ.missing)
            writ.available = got
            if got < writ.missing then
                writ.state = "short"
            else
                writ.state, writ.cost = "priced", cost
                writ.listing, writ.commodity = data.listings[1], not data.notCommodity
            end
        end
    end
    table.sort(writs, function(a, b)
        if (a.done or false) ~= (b.done or false) then return not a.done end
        local x, y = a.cost or math.huge, b.cost or math.huge
        if x ~= y then return x < y end
        return a.writID < b.writID
    end)
    return writs
end

---------------------------------------------------------------------------
-- Cheapest crate to fill
---------------------------------------------------------------------------

local function HeldByCrate()
    local held = {}
    for _, entry in ipairs(ns.FindCrates()) do
        held[entry.crate] = entry
    end
    return held
end

-- What `want` packs of one crate type take: the crates still to buy and the
-- cheapest materials for them. state is the next step ("mats", "crate",
-- "ready") or why it can't be bought ("checking", "crates", "materials").
local function Pack(crate, entry, want)
    local itemID = entry and entry.itemID or crate.id
    local pack = { crate = crate, itemID = itemID, want = want,
        bags = entry and entry.count or 0, mail = ns.InMail(itemID) }
    pack.owned = pack.bags + pack.mail
    pack.toBuy = math.max(0, want - pack.owned)
    if pack.toBuy == 0 then pack.crateCost = 0 end

    local data = ns.prices[itemID]
    if data then
        pack.listed = 0
        for _, listing in ipairs(data.listings) do
            pack.listed = pack.listed + listing.quantity
        end
        if pack.toBuy > 0 then
            pack.listing, pack.commodity = data.listings[1], not data.notCommodity
            local cost, got = ns.Cost(data.listings, pack.toBuy)
            if got >= pack.toBuy then pack.crateCost = cost end
        end
    end

    local options = ns.Options({ crate = crate, count = want }, want)
    local checking = pack.toBuy > 0 and not data
    for _, option in ipairs(options) do
        if option.state == "unknown" then checking = true end
    end
    pack.option = options[1]

    -- Missing crates come first: their materials are never searched.
    if data and not pack.crateCost then
        pack.state = "crates"
    elseif checking then
        pack.state = "checking"
    elseif pack.option.state ~= "owned" and pack.option.state ~= "priced" then
        pack.state = "materials"
    else
        pack.total = pack.crateCost + pack.option.cost
        pack.state = pack.option.state == "priced" and "mats" or pack.toBuy > 0 and "crate" or "ready"
    end
    return pack
end

-- Every crate type where one pack can be completed now, cheapest per coin
-- first, and
-- counts of the types left out. A crate already owned costs nothing. Once
-- buying starts (ns.frozen) rows keep their places.
function ns.Finder()
    local held = HeldByCrate()
    local rows, skipped = {}, { unlisted = 0, materials = 0, checking = 0 }
    for _, crate in ipairs(ns.CRATES) do
        local one = Pack(crate, held[crate], 1)
        if one.state == "checking" then
            skipped.checking = skipped.checking + 1
        elseif one.state == "crates" then
            skipped.unlisted = skipped.unlisted + 1
        elseif one.state == "materials" then
            skipped.materials = skipped.materials + 1
        else
            local want = ns.quantity[crate] or 1
            local pack = want == 1 and one or Pack(crate, held[crate], want)
            pack.rank = one.total / crate.favor -- cost per coin
            rows[#rows + 1] = pack
        end
    end

    if not ns.frozen then order = {} end
    table.sort(rows, function(a, b)
        local x, y = order[a.crate] or math.huge, order[b.crate] or math.huge
        if x ~= y then return x < y end
        if a.rank ~= b.rank then return a.rank < b.rank end
        return a.itemID < b.itemID
    end)
    local last = 0
    for _, position in pairs(order) do
        last = math.max(last, position)
    end
    for _, row in ipairs(rows) do
        if not order[row.crate] then
            last = last + 1
            order[row.crate] = last
        end
    end
    return rows, skipped
end

---------------------------------------------------------------------------
-- Searching
---------------------------------------------------------------------------

local function Enqueue(itemID, force, first)
    local data = ns.prices[itemID]
    local stale = force or not data or data.failed or GetTime() - data.time > PRICE_MAX_AGE
    if stale and not queued[itemID] and not (ns.current and ns.current.itemID == itemID) then
        queued[itemID] = true
        table.insert(ns.queue, first and 1 or #ns.queue + 1, itemID)
    end
end

local function EnqueueMaterials(crate, force)
    for _, bundle in ipairs(crate.bundles) do
        Enqueue(bundle[1], force)
    end
end

local function Finish(itemID)
    if ns.current and ns.current.itemID == itemID then ns.current = nil end
    -- A crate that turns out to be for sale needs its materials priced too.
    local data = ns.prices[itemID]
    if ns.view == "finder" and data and data.listings[1] then
        for _, crate in ipairs(ns.CRATES) do
            if crate.id == itemID then EnqueueMaterials(crate) end
        end
    end
    ns.Refresh()
    ns.Pump()
end

function ns.Pump()
    if not ns.scanning or ns.current or ns.purchase or #ns.queue == 0 then return end
    -- AUCTION_HOUSE_THROTTLED_SYSTEM_READY calls back in when this is false.
    if not C_AuctionHouse.IsThrottledMessageSystemReady() then return end

    local itemID = table.remove(ns.queue, 1)
    queued[itemID] = nil
    local current = { itemID = itemID }
    ns.current = current
    C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(itemID),
        { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }, true)

    C_Timer.After(SEARCH_TIMEOUT, function()
        if ns.current ~= current then return end
        ns.prices[itemID] = ns.prices[itemID] or { listings = {}, failed = true, time = GetTime() }
        Finish(itemID)
    end)
end

-- Queue whatever the open tab shows that has no recent price.
function ns.Scan(force)
    if ns.view == "finder" then
        local held = HeldByCrate()
        for _, crate in ipairs(ns.CRATES) do
            local entry = held[crate]
            local itemID = entry and entry.itemID or crate.id
            Enqueue(itemID, force)
            local data = ns.prices[itemID]
            if entry or ns.InMail(itemID) > 0 or (data and data.listings[1]) then
                EnqueueMaterials(crate, force)
            end
        end
    elseif ns.view == "writs" then
        for _, writ in ipairs(ns.Writs()) do
            if not writ.done and writ.missing > 0 then Enqueue(writ.itemID, force) end
        end
    else
        for _, entry in ipairs(ns.FindCrates()) do
            EnqueueMaterials(entry.crate, force)
        end
    end
    ns.Pump()
end

-- Switching tabs drops what was queued for the other one.
function ns.Show(view)
    ns.view, ns.scanning, ns.frozen = view, true, false
    ns.queue, queued = {}, {}
    ns.Reconcile()
    ns.Scan()
    ns.Refresh()
end

function ns.Remaining()
    return #ns.queue + (ns.current and 1 or 0)
end

-- How many packs of a crate type can be asked for.
function ns.MaxPacks(pack)
    if not pack.listed then return MAX_PACKS end
    return math.max(1, math.min(MAX_PACKS, pack.owned + pack.listed))
end

function ns.SetQuantity(pack, quantity)
    ns.CancelPurchase()
    ns.quantity[pack.crate] = math.max(1, math.min(ns.MaxPacks(pack), quantity))
    ns.frozen = true
    -- A partial listing may not reach far enough for the new amount.
    for _, bundle in ipairs(pack.crate.bundles) do
        local data = ns.prices[bundle[1]]
        if data and data.full == false then
            data.time = -PRICE_MAX_AGE
            Enqueue(bundle[1], false, true)
        end
    end
    ns.Pump()
    ns.Refresh()
end

local function MostWanted(itemID)
    for writID, asked in pairs(ns.WRITS) do
        if asked == itemID and ns.view == "writs" then return ns.WRIT_COUNTS[writID] or 1 end
    end
    local held = HeldByCrate()
    for _, crate in ipairs(ns.CRATES) do
        for _, bundle in ipairs(crate.bundles) do
            if bundle[1] == itemID then
                return bundle[2] * math.max(held[crate] and held[crate].count or 1, ns.quantity[crate] or 1)
            end
        end
    end
    return 0
end

local function CommodityResults(itemID)
    if not (ns.current and ns.current.itemID == itemID) then return end
    local listings, listed = {}, 0
    for i = 1, C_AuctionHouse.GetNumCommoditySearchResults(itemID) do
        local result = C_AuctionHouse.GetCommoditySearchResultInfo(itemID, i)
        local quantity = result.quantity - (result.numOwnerItems or 0)
        if quantity > 0 then
            listings[#listings + 1] = { price = result.unitPrice, quantity = quantity }
            listed = listed + quantity
        end
    end
    local full = C_AuctionHouse.HasFullCommoditySearchResults(itemID)
    ns.prices[itemID] = { listings = listings, full = full, time = GetTime() }
    if not full and listed < MostWanted(itemID) then
        C_AuctionHouse.RequestMoreCommoditySearchResults(itemID)
        return
    end
    Finish(itemID)
end

---------------------------------------------------------------------------
-- Buying
---------------------------------------------------------------------------

local function EndPurchase(cancel)
    local purchase = ns.purchase
    if not purchase then return end
    ns.purchase = nil
    if cancel and purchase.phase ~= "buying" and not purchase.auctionID then
        C_AuctionHouse.CancelCommoditiesPurchase()
    end
    ns.Refresh()
    ns.Pump()
end

local function Expire(purchase, phase, seconds, message)
    C_Timer.After(seconds, function()
        if ns.purchase == purchase and purchase.phase == phase then
            EndPurchase(true)
            ns.Print(message)
        end
    end)
end

-- Step one: ask the server for the real total. Nothing is spent yet.
function ns.Buy(itemID, quantity)
    if ns.purchase then
        if ns.purchase.phase == "buying" then return end
        EndPurchase(true)
    end
    local purchase = { itemID = itemID, quantity = quantity, phase = "asking" }
    ns.purchase, ns.frozen = purchase, true
    C_AuctionHouse.StartCommoditiesPurchase(itemID, quantity)
    Expire(purchase, "asking", QUOTE_TIMEOUT, "No price came back, try again.")
    ns.Refresh()
end

-- Step one for an item sold singly (a crate): its buyout is already known.
function ns.BuyItem(itemID, auctionID, price)
    if ns.purchase then
        if ns.purchase.phase == "buying" then return end
        EndPurchase(true)
    end
    local purchase = { itemID = itemID, quantity = 1, auctionID = auctionID, total = price, phase = "quoted" }
    ns.purchase, ns.frozen = purchase, true
    Expire(purchase, "quoted", QUOTE_HOLD, "The price offer expired.")
    ns.Refresh()
end

-- The next purchase toward a pack. Must run from a click: materials are
-- quoted first (all packs at once), then crates are bought one per click.
function ns.BuyPack(pack)
    if pack.state == "mats" then
        if GetMoney() < pack.total then
            ns.Print("You need " .. GetMoneyString(pack.total, true) .. " for all of it.")
            return
        end
        ns.Buy(pack.option.itemID, pack.option.missing)
    elseif pack.state == "crate" then
        if pack.commodity then
            ns.Buy(pack.itemID, pack.toBuy)
        else
            ns.BuyItem(pack.itemID, pack.listing.auctionID, pack.listing.price)
            ns.Confirm()
        end
    end
end

-- Step two: must run from a click.
function ns.Confirm()
    local purchase = ns.purchase
    if not (purchase and purchase.phase == "quoted") then return end
    if GetMoney() < purchase.total then
        ns.Print("Not enough money.")
        return
    end
    purchase.phase = "buying"
    if purchase.auctionID then
        C_AuctionHouse.PlaceBid(purchase.auctionID, purchase.total)
    else
        C_AuctionHouse.ConfirmCommoditiesPurchase(purchase.itemID, purchase.quantity)
    end
    Expire(purchase, "buying", BUY_TIMEOUT, "The purchase did not answer. Check your mail before buying again.")
    ns.Refresh()
end

-- A confirmed purchase is left alone so its success is still recorded.
function ns.CancelPurchase()
    if ns.purchase and ns.purchase.phase ~= "buying" then
        EndPurchase(true)
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local handlers = {}

handlers.COMMODITY_SEARCH_RESULTS_UPDATED = CommodityResults
handlers.COMMODITY_SEARCH_RESULTS_ADDED = CommodityResults

handlers.ITEM_SEARCH_RESULTS_UPDATED = function(itemKey)
    local itemID = itemKey and itemKey.itemID
    if not (ns.current and ns.current.itemID == itemID) then return end
    local listings = {}
    for i = 1, C_AuctionHouse.GetNumItemSearchResults(itemKey) do
        local result = C_AuctionHouse.GetItemSearchResultInfo(itemKey, i)
        if result.buyoutAmount and not result.containsOwnerItem and not result.containsAccountItem then
            listings[#listings + 1] = { price = result.buyoutAmount, quantity = result.quantity or 1,
                auctionID = result.auctionID }
        end
    end
    table.sort(listings, function(a, b) return a.price < b.price end)
    ns.prices[itemID] = { listings = listings, notCommodity = true, time = GetTime() }
    Finish(itemID)
end

handlers.AUCTION_HOUSE_THROTTLED_SYSTEM_READY = function()
    ns.Pump()
end

-- The purchase under way, when it is a stack of materials.
local function CommodityPurchase()
    return ns.purchase and not ns.purchase.auctionID and ns.purchase
end

-- Marks a price as due for another look, keeping it on screen meanwhile.
local function Outdate(itemID)
    if ns.prices[itemID] then ns.prices[itemID].time = -PRICE_MAX_AGE end
end

local function Succeeded(purchase)
    AddToMail(purchase.itemID, purchase.quantity)
    ns.Print(("Bought %d x %s. Collect it from your mail."):format(purchase.quantity, ns.ItemName(purchase.itemID)))
    if purchase.auctionID then
        ns.prices[purchase.itemID] = nil
    else
        Outdate(purchase.itemID)
    end
    Enqueue(purchase.itemID, true, true)
    EndPurchase(false)
    ns.Scan()
end

local function Failed()
    local itemID = ns.purchase.itemID
    ns.Print("Purchase failed.")
    ns.purchase = nil
    Outdate(itemID)
    Enqueue(itemID, false, true)
    ns.Refresh()
    ns.Scan()
end

handlers.COMMODITY_PRICE_UPDATED = function(_, total)
    local purchase = CommodityPurchase()
    if not purchase or purchase.phase == "buying" then return end
    purchase.phase, purchase.total = "quoted", total
    Expire(purchase, "quoted", QUOTE_HOLD, "The price offer expired.")
    ns.Refresh()
end

handlers.COMMODITY_PRICE_UNAVAILABLE = function()
    if not CommodityPurchase() then return end
    ns.Print("That quantity is no longer available.")
    EndPurchase(true)
end

handlers.COMMODITY_PURCHASE_SUCCEEDED = function()
    local purchase = CommodityPurchase()
    if purchase and purchase.phase == "buying" then Succeeded(purchase) end
end

handlers.COMMODITY_PURCHASE_FAILED = function()
    local purchase = CommodityPurchase()
    if purchase and purchase.phase == "buying" then Failed() end
end

handlers.AUCTION_HOUSE_PURCHASE_COMPLETED = function(auctionID)
    local purchase = ns.purchase
    if purchase and purchase.phase == "buying" and purchase.auctionID == auctionID then
        Succeeded(purchase)
    end
end

handlers.AUCTION_HOUSE_SHOW_ERROR = function()
    local purchase = ns.purchase
    if purchase and purchase.auctionID and purchase.phase == "buying" then Failed() end
end

handlers.BAG_UPDATE_DELAYED = function()
    ns.Reconcile()
    if ns.scanning then ns.Scan() end
    ns.Refresh()
end

local function QuestChanged()
    if ns.scanning then ns.Scan() end
    ns.Refresh()
end

handlers.QUEST_ACCEPTED = QuestChanged
handlers.QUEST_REMOVED = QuestChanged
handlers.QUEST_TURNED_IN = QuestChanged

handlers.ITEM_DATA_LOAD_RESULT = function()
    ns.Refresh()
end

handlers.AUCTION_HOUSE_SHOW = function()
    -- Deferred so Blizzard's auction house UI is loaded first.
    C_Timer.After(0, function() ns.CreateTabs() end)
end

handlers.AUCTION_HOUSE_CLOSED = function()
    ns.scanning = false
    ns.CancelPurchase()
    ns.current = nil
    ns.prices = {}
    ns.queue = {}
    queued = {}
end

local events = CreateFrame("Frame")
for event in pairs(handlers) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, ...)
    handlers[event](...)
end)

SLASH_WAYLAIDCRATES1 = "/wcd"
SlashCmdList.WAYLAIDCRATES = function(message)
    if message and message:lower():match("^%s*reset") then
        ns.ResetMail()
        ns.Print("Forgot everything recorded as waiting in the mail.")
    else
        ns.Print("Open the auction house and click the Dispatch tab. /wcd reset clears the 'in mail' counts.")
    end
end
