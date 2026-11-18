-- How the ps-inventory and jpr-inventory adapters read a player's items, and how the ps-inventory
-- server adapter moves vehicle storage to a new plate, opens stashes and removes by metadata.
-- The fake ps-inventory follows Project-Sloth/ps-inventory 1.1.0 (main branch):
--   * the server stores a player's items on qb-core (SetPlayerData('items', ...)), so the client
--     reads them from QBCore.Functions.GetPlayerData().items;
--   * items are keyed by slot, each row { name, amount, info, label, weight, slot }, and one item
--     can fill several slots (other quality, unique items, split stacks);
--   * the only client export is HasItem, which compares the amount with one slot at a time;
--   * server GetItemByName returns the first slot holding the item, GetItemsByName every slot,
--     and HasItem with an amount checks the first slot only;
--   * AddItem writes info.quality into every row, so a stored row has more info keys than a caller passed;
--   * server RemoveItem with a slot takes from that slot whatever item is in it, and fails when the
--     slot holds less than the amount; without a slot it takes from the first slot of the item
--     holding the amount;
--   * OpenInventory('stash', id, other, src) reads other.maxweight and other.slots, and falls back
--     to 1000000 and 50 when other is nil;
--   * vehicle storage lives in the trunkitems and gloveboxitems tables, keyed by plate.
-- jpr-inventory is paid and has no copy here, so its fake exports nothing.
-- The real core/shared.lua is loaded, so the adapters run the shipped metadata helpers.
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

local playerData, serverItems, calls, impl, transactions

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
        function api.RemoveItem(src, item, amount, slot)
            local items = itemsOf(src)
            if not slot then
                for _, s in ipairs(slotsOf(items, item)) do
                    if items[s].amount >= amount then slot = s; break end
                end
            end
            local row = slot and items[slot]
            if not row or row.amount < amount then return false end
            row.amount = row.amount - amount
            if row.amount <= 0 then items[slot] = nil end
            return true
        end
        function api.OpenInventory() end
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

-- The qb-core framework adapter's GetPlayerInventory, which the ps-inventory server adapter returns:
-- one row per slot, info as metadata. Sorted by slot so "first" is the lowest slot.
local function frameworkRows(src)
    local items, rows = serverItems and serverItems[src], {}
    if not items then return rows end
    local slots = {}
    for slot in pairs(items) do slots[#slots + 1] = slot end
    table.sort(slots)
    for _, slot in ipairs(slots) do
        local v = items[slot]
        rows[#rows + 1] = { name = v.name, count = v.amount, metadata = v.info or {}, slot = v.slot }
    end
    return rows
end

local function stubWorld(started, side)
    calls, impl, transactions = {}, nil, {}
    IsDuplicityVersion = function() return side == 'server' end
    GetResourceState = function(name) return started[name] and 'started' or 'missing' end
    LoadResourceFile = function() return nil end
    RegisterNetEvent = function() end
    TriggerEvent = function() end
    TriggerServerEvent = function() end
    TriggerClientEvent = function() end
    MySQL = { transaction = { await = function(queries, params)
        transactions[#transactions + 1] = { queries = queries, params = params }
        return true
    end } }
    exports = setmetatable({}, { __call = function() end, __index = function(_, name)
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
    dofile('core/shared.lua')
    local register = olink._register
    olink._register = function(namespace, def, implName)
        if namespace == 'inventory' then impl = def end
        return register(namespace, def, implName)
    end
    olink.framework = { GetPlayerInventory = frameworkRows }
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

-- ps-inventory server: plate change, stash size, removal by metadata ---------------------------------
-- Rows as ps AddItem leaves them: info holds quality on top of what the caller passed.
local function metaItems()
    return {
        [1] = { name = 'lockpick', amount = 5, info = { batch = 7, quality = 100 }, slot = 1 },
        [2] = { name = 'weed_baggy', amount = 1, info = { batch = 7, quality = 100 }, slot = 2 },
        [3] = { name = 'weed_baggy', amount = 4, info = { batch = 7, quality = 100 }, slot = 3 },
        [5] = { name = 'weed_baggy', amount = 2, info = { strain = { name = 'og', grade = 'A' }, quality = 100 }, slot = 5 },
        [6] = { name = 'weed_baggy', amount = 2, info = { strain = { name = 'og', grade = 'B' }, quality = 100 }, slot = 6 },
    }
end

serverItems = { [1] = metaItems() }
local ps = load('ps-inventory', 'server', { ['ps-inventory'] = true, ['qb-core'] = true })
if ps then
    check('ps-inventory UpdatePlate: reports success', ps.UpdatePlate('OLD 123', 'NEW 456') == true)
    local tx = transactions[1]
    check('ps-inventory UpdatePlate: one transaction', #transactions == 1)
    check('ps-inventory UpdatePlate: moves trunkitems and gloveboxitems', tx ~= nil and #tx.queries == 2
        and tx.queries[1] == 'UPDATE trunkitems SET plate = @newplate WHERE plate = @oldplate'
        and tx.queries[2] == 'UPDATE gloveboxitems SET plate = @newplate WHERE plate = @oldplate')
    check('ps-inventory UpdatePlate: old and new plate', tx ~= nil
        and tx.params.oldplate == 'OLD 123' and tx.params.newplate == 'NEW 456')

    ps.RegisterStash('weed_dryer_1', 'Dryer', 12, 40000)
    ps.RegisterStash(42, 'Locker', 30, 100000)
    ps.OpenStash(3, 'weed_dryer_1')
    ps.OpenStash(3, 42)
    ps.OpenStash(3, 'never_registered')
    local opens = callsTo('OpenInventory')
    local function opened(i) return opens[i] and opens[i].args or {} end
    check('ps-inventory OpenStash: opens a stash for the player', #opens == 3
        and opened(1)[1] == 'stash' and opened(1)[2] == 'weed_dryer_1' and opened(1)[4] == 3)
    check('ps-inventory OpenStash: registered slots and weight', type(opened(1)[3]) == 'table'
        and opened(1)[3].slots == 12 and opened(1)[3].maxweight == 40000)
    check('ps-inventory OpenStash: a stash registered by a number id', opened(2)[2] == '42'
        and type(opened(2)[3]) == 'table' and opened(2)[3].slots == 30 and opened(2)[3].maxweight == 100000)
    check('ps-inventory OpenStash: nil for a stash never registered', opened(3)[2] == 'never_registered'
        and opened(3)[3] == nil and opened(3)[4] == 3)

    -- Removes weed_baggy from fresh rows and reports what ps was asked for.
    local function remove(count, metadata, slot)
        serverItems = { [1] = metaItems() }
        calls = {}
        local ok, result = pcall(ps.RemoveItem, 1, 'weed_baggy', count, slot, metadata)
        local call = callsTo('RemoveItem')[1]
        return { ok = ok, result = result, called = call ~= nil, slot = call and call.args[4], items = serverItems[1] }
    end

    local r = remove(1, { batch = 7, quality = 100 })
    check('ps-inventory RemoveItem: skips another item with the same metadata', r.ok and r.slot == 2)
    check('ps-inventory RemoveItem: the other item is untouched', r.result == true
        and r.items[1].amount == 5 and r.items[2] == nil)

    r = remove(1, { batch = 7 })
    check('ps-inventory RemoveItem: caller metadata without the quality ps added', r.ok and r.slot == 2)

    r = remove(1, { strain = { grade = 'B' } })
    check('ps-inventory RemoveItem: nested metadata', r.ok and r.slot == 6
        and r.items[6].amount == 1 and r.items[5].amount == 2)

    r = remove(3, { batch = 7 })
    check('ps-inventory RemoveItem: skips a matching slot holding too few', r.ok and r.slot == 3
        and r.result == true and r.items[3].amount == 1 and r.items[2].amount == 1)

    r = remove(9, { batch = 7 })
    check('ps-inventory RemoveItem: no match holds enough, asks for the first match and ps refuses',
        r.ok and r.slot == 2 and r.result == false and r.items[2].amount == 1 and r.items[3].amount == 4)

    r = remove(1, { batch = 99 })
    check('ps-inventory RemoveItem: no match removes without a slot', r.ok and r.called and r.slot == nil
        and r.result == true)

    r = remove(1, {})
    check('ps-inventory RemoveItem: empty metadata removes without a slot', r.ok and r.called and r.slot == nil)

    r = remove(1, { batch = 7 }, 3)
    check('ps-inventory RemoveItem: a given slot is kept', r.ok and r.slot == 3)
end

print(('[inventory-ps-jpr] %d passed, %d failed'):format(passed, failed))
if failed > 0 then error(('%d checks failed'):format(failed)) end
