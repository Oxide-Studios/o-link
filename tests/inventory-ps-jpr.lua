-- How the ps-inventory and jpr-inventory adapters read a player's items.
-- The fake ps-inventory follows Project-Sloth/ps-inventory 1.1.0 (main branch):
--   * the server stores a player's items on qb-core (SetPlayerData('items', ...)), so the client
--     reads them from QBCore.Functions.GetPlayerData().items;
--   * items are keyed by slot, each row { name, amount, info, label, weight, slot }, and one item
--     can fill several slots (other quality, unique items, split stacks);
--   * the only client export is HasItem, which compares the amount with one slot at a time;
--   * server GetItemByName returns the first slot holding the item, GetItemsByName every slot,
--     and HasItem with an amount checks the first slot only.
-- jpr-inventory is paid and has no copy here, so its fake exports nothing.
-- Run from the [oxide] folder: bash oxide-phone/tests/lua.sh o-link tests/inventory-ps-jpr.lua
local passed, failed = 0, 0
local function check(name, ok)
    if ok then passed = passed + 1 else failed = failed + 1; print('FAIL ' .. name) end
end

local SHARED_ITEMS = {
    weed_baggy = { name = 'weed_baggy', label = 'Weed Baggy', weight = 100, description = 'A small bag', unique = false },
    water_bottle = { name = 'water_bottle', label = 'Water', weight = 500, description = 'Bottled water' },
}

local function newItems()
    return {
        [1] = { name = 'weed_baggy', amount = 3, info = { quality = 80 }, label = 'Weed Baggy', weight = 100, slot = 1 },
        [2] = { name = 'water_bottle', amount = 1, info = {}, label = 'Water', weight = 500, slot = 2 },
        [4] = { name = 'weed_baggy', amount = 2, info = { quality = 40 }, label = 'Weed Baggy', weight = 100, slot = 4 },
    }
end

local playerData, serverItems, calls, impl

local function callsTo(fn)
    local out = {}
    for _, c in ipairs(calls) do
        if c.fn == fn then out[#out + 1] = c end
    end
    return out
end

local function slotsOf(items, name)
    local slots = {}
    for slot, row in pairs(items or {}) do
        if row.name:lower() == name:lower() then slots[#slots + 1] = slot end
    end
    table.sort(slots)
    return slots
end

-- Fake ps-inventory ----------------------------------------------------------------------------------
local function psExports(side)
    local api = {}
    if side == 'client' then
        function api.HasItem(item, amount)
            for _, row in pairs(playerData.items or {}) do
                if row.name == item and (not amount or row.amount >= amount) then return true end
            end
            return false
        end
    else
        -- Both read Player.PlayerData without a nil check, so a source with no player raises.
        local function itemsOf(src)
            local items = serverItems[src]
            if not items then error("attempt to index a nil value (local 'Player')") end
            return items
        end
        function api.GetItemByName(src, item)
            local items = itemsOf(src)
            local slot = slotsOf(items, item)[1]
            return slot and items[slot] or nil
        end
        function api.GetItemsByName(src, item)
            local items, out = itemsOf(src), {}
            for _, slot in ipairs(slotsOf(items, item)) do out[#out + 1] = items[slot] end
            return out
        end
        function api.HasItem(src, item, amount)
            if not serverItems[src] then return false end
            local row = api.GetItemByName(src, item)
            return row ~= nil and (not amount or row.amount >= amount)
        end
    end
    return setmetatable({}, { __index = function(_, fn)
        local f = api[fn]
        if not f then error(('No such export %s in resource ps-inventory'):format(fn)) end
        return function(_, ...)
            calls[#calls + 1] = { fn = fn, args = table.pack(...) }
            return f(...)
        end
    end })
end

local function stubWorld(started, side)
    calls, impl = {}, nil
    GetResourceState = function(name) return started[name] and 'started' or 'missing' end
    LoadResourceFile = function() return nil end
    RegisterNetEvent = function() end
    TriggerEvent = function() end
    TriggerServerEvent = function() end
    TriggerClientEvent = function() end
    exports = setmetatable({}, { __index = function(_, name)
        if name == 'qb-core' then
            return { GetCoreObject = function()
                if not started['qb-core'] then error('No such export GetCoreObject in resource qb-core') end
                calls[#calls + 1] = { fn = 'GetCoreObject' }
                return {
                    Shared = { Items = SHARED_ITEMS },
                    Functions = {
                        GetPlayerData = function() return playerData end,
                        GetPlayer = function() end,
                    },
                }
            end }
        end
        if name == 'ps-inventory' then return psExports(side) end
        return setmetatable({}, { __index = function(_, fn)
            return function() error(('No such export %s in resource %s'):format(fn, name)) end
        end })
    end })
    olink = {
        _hasOverride = function() return false end,
        _guardImpl = function(_, _, resourceName) return started[resourceName] == true end,
        _stripExt = function(item) return (item:gsub('%.%w+$', '')) end,
        _register = function(namespace, def)
            if namespace == 'inventory' then impl = def end
        end,
        framework = { GetPlayerInventory = function() return {} end },
    }
end

local function load(adapter, side, started)
    stubWorld(started, side)
    dofile(('modules/inventory/%s/%s.lua'):format(adapter, side))
    return impl
end

local function rowsText(list)
    local sorted = {}
    for _, row in ipairs(list or {}) do sorted[#sorted + 1] = row end
    table.sort(sorted, function(a, b) return a.slot < b.slot end)
    local out = {}
    for _, row in ipairs(sorted) do out[#out + 1] = ('%s:%s@%s'):format(row.name, row.count, row.slot) end
    return table.concat(out, ',')
end

-- Client adapters -------------------------------------------------------------------------------------
local function clientChecks(adapter)
    local tag = adapter .. ' client:'
    playerData = { citizenid = 'ABC123', items = newItems() }
    local inv = load(adapter, 'client', { [adapter] = true, ['qb-core'] = true })
    check(tag .. ' registers', inv ~= nil)
    if not inv then return end

    local list = inv.GetPlayerInventory()
    check(tag .. ' GetPlayerInventory lists every slot', rowsText(list) == 'weed_baggy:3@1,water_bottle:1@2,weed_baggy:2@4')
    local first
    for _, row in ipairs(list) do
        if row.slot == 1 then first = row end
    end
    check(tag .. ' rows carry label, weight and metadata', first ~= nil and first.label == 'Weed Baggy'
        and first.weight == 100 and first.metadata.quality == 80)

    check(tag .. ' GetItemCount sums two slots', inv.GetItemCount('weed_baggy') == 5)
    check(tag .. ' GetItemCount of one slot', inv.GetItemCount('water_bottle') == 1)
    check(tag .. ' GetItemCount of a missing item', inv.GetItemCount('lockpick') == 0)

    check(tag .. ' HasItem counts across two slots', inv.HasItem('weed_baggy', 5) == true)
    check(tag .. ' HasItem above the total', inv.HasItem('weed_baggy', 6) == false)
    check(tag .. ' HasItem without a count', inv.HasItem('weed_baggy') == true)
    check(tag .. ' HasItem of a missing item', inv.HasItem('lockpick') == false)

    playerData = { citizenid = 'ABC123', items = { [4] = newItems()[4] } }
    check(tag .. ' reads the items at call time', inv.GetItemCount('weed_baggy') == 2 and inv.HasItem('weed_baggy', 3) == false)

    local info = inv.GetItemInfo('weed_baggy')
    check(tag .. ' GetItemInfo from QBCore shared items', info.name == 'weed_baggy' and info.label == 'Weed Baggy'
        and info.weight == 100 and info.description == 'A small bag')
    check(tag .. ' GetItemInfo of an unknown item', next(inv.GetItemInfo('lockpick')) == nil)
    local items = inv.Items()
    check(tag .. ' Items returns QBCore shared items', items.water_bottle ~= nil and items.water_bottle.label == 'Water')

    playerData = { citizenid = 'ABC123' }
    check(tag .. ' no items: GetPlayerInventory empty', next(inv.GetPlayerInventory()) == nil)
    check(tag .. ' no items: GetItemCount 0', inv.GetItemCount('weed_baggy') == 0)
    check(tag .. ' no items: HasItem false', inv.HasItem('weed_baggy') == false)

    playerData = { citizenid = 'ABC123', items = newItems() }
    local bare = load(adapter, 'client', { [adapter] = true })
    check(tag .. ' without qb-core: registers', bare ~= nil)
    if not bare then return end
    check(tag .. ' without qb-core: core never requested', #callsTo('GetCoreObject') == 0)
    check(tag .. ' without qb-core: GetPlayerInventory empty', next(bare.GetPlayerInventory()) == nil)
    check(tag .. ' without qb-core: GetItemCount 0', bare.GetItemCount('weed_baggy') == 0)
    check(tag .. ' without qb-core: HasItem false', bare.HasItem('weed_baggy') == false)
    check(tag .. ' without qb-core: GetItemInfo empty', next(bare.GetItemInfo('weed_baggy')) == nil)
    check(tag .. ' without qb-core: Items empty', next(bare.Items()) == nil)
end

clientChecks('ps-inventory')
clientChecks('jpr-inventory')

-- ps-inventory server -------------------------------------------------------------------------------
serverItems = { [1] = newItems() }
local server = load('ps-inventory', 'server', { ['ps-inventory'] = true, ['qb-core'] = true })
check('ps-inventory server: registers', server ~= nil)
if server then
    check('ps-inventory server: GetItemCount sums two slots', server.GetItemCount(1, 'weed_baggy') == 5)
    check('ps-inventory server: GetItemCount of one slot', server.GetItemCount(1, 'water_bottle') == 1)
    check('ps-inventory server: GetItemCount of a missing item', server.GetItemCount(1, 'lockpick') == 0)
    local byName = callsTo('GetItemsByName')
    check('ps-inventory server: reads every slot through GetItemsByName', #byName > 0
        and byName[1].args[1] == 1 and byName[1].args[2] == 'weed_baggy')

    check('ps-inventory server: HasItem counts across two slots', server.HasItem(1, 'weed_baggy', 4) == true)
    check('ps-inventory server: HasItem at the total', server.HasItem(1, 'weed_baggy', 5) == true)
    check('ps-inventory server: HasItem above the total', server.HasItem(1, 'weed_baggy', 6) == false)
    check('ps-inventory server: HasItem without a count', server.HasItem(1, 'water_bottle') == true)
    check('ps-inventory server: HasItem of a missing item', server.HasItem(1, 'lockpick') == false)

    local okHas, has = pcall(server.HasItem, 99, 'weed_baggy')
    check('ps-inventory server: HasItem false for a source with no player', okHas and has == false)
    local okCount, count = pcall(server.GetItemCount, 99, 'weed_baggy')
    check('ps-inventory server: GetItemCount 0 for a source with no player', okCount and count == 0)
end

print(('[inventory-ps-jpr] %d passed, %d failed'):format(passed, failed))
if failed > 0 then error(('%d checks failed'):format(failed)) end
