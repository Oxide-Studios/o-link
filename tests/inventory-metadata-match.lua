-- olink._metadataMatches and olink._slotByMetadata from core/shared.lua, and the metadata paths of
-- the codem-inventory and core_inventory server adapters that use them. Neither inventory has a copy
-- here: each fake exports only what those paths call, in the row shapes the adapters read.
-- Run from the [oxide] folder: bash oxide-phone/tests/lua.sh o-link tests/inventory-metadata-match.lua
local passed, failed = 0, 0
local function check(name, ok)
    if ok then passed = passed + 1 else failed = failed + 1; print('FAIL ' .. name) end
end

local started, calls, fakes = {}, {}, {}
local identifiers = { [1] = 'license:abc123' }

IsDuplicityVersion = function() return true end
GetResourceState = function(name) return started[name] and 'started' or 'missing' end
LoadResourceFile = function() return nil end
TriggerClientEvent = function() end
exports = setmetatable({}, {
    __call = function() end,
    __index = function(_, resource)
        return setmetatable({}, { __index = function(_, fn)
            local f = fakes[resource] and fakes[resource][fn]
            if not f then error(('No such export %s in resource %s'):format(fn, resource)) end
            return function(_, ...)
                calls[#calls + 1] = { resource = resource, fn = fn, args = table.pack(...) }
                return f(...)
            end
        end })
    end,
})

local function callsTo(fn)
    local out = {}
    for _, c in ipairs(calls) do
        if c.fn == fn then out[#out + 1] = c end
    end
    return out
end

-- A helper that is missing or raises counts as a failed check, not a crashed suite.
local BROKE = {}
local function try(fn, ...)
    if type(fn) ~= 'function' then return BROKE end
    local ok, result = pcall(fn, ...)
    if not ok then return BROKE end
    return result
end

dofile('core/shared.lua')
local matches, slotBy = olink._metadataMatches, olink._slotByMetadata

-- olink._metadataMatches ------------------------------------------------------------------------------
check('matches: no wanted metadata matches anything', try(matches, { quality = 100 }, nil) == true)
check('matches: empty wanted metadata matches a row without metadata', try(matches, nil, {}) == true)
check('matches: wanted metadata that is not a table matches anything', try(matches, nil, 'serial') == true)
check('matches: wanted keys never match a row without metadata', try(matches, nil, { batch = 7 }) == false)
check('matches: wanted keys never match metadata that is not a table', try(matches, 'x', { batch = 7 }) == false)
check('matches: equal tables that are not the same table', try(matches, { batch = 7 }, { batch = 7 }) == true)
check('matches: keys only in the row are ignored', try(matches, { batch = 7, quality = 100 }, { batch = 7 }) == true)
check('matches: a wanted key the row lacks', try(matches, { quality = 100 }, { batch = 7, quality = 100 }) == false)
check('matches: a different value', try(matches, { batch = 8 }, { batch = 7 }) == false)
check('matches: values compare without type conversion', try(matches, { serial = '123' }, { serial = 123 }) == false)
check('matches: an integer equals the same float', try(matches, { quality = 100.0 }, { quality = 100 }) == true)
check('matches: a wanted false must be in the row', try(matches, {}, { used = false }) == false)
check('matches: a wanted false the row holds', try(matches, { used = false }, { used = false }) == true)
check('matches: nested subset', try(matches, { strain = { name = 'og', grade = 'A', thc = 20 } },
    { strain = { grade = 'A' } }) == true)
check('matches: nested different value', try(matches, { strain = { name = 'og', grade = 'B' } },
    { strain = { grade = 'A' } }) == false)
check('matches: nested table against a plain value', try(matches, { strain = 'og' },
    { strain = { name = 'og' } }) == false)
check('matches: three levels deep', try(matches, { a = { b = { c = 1, d = 2 }, e = 3 } }, { a = { b = { c = 1 } } }) == true
    and try(matches, { a = { b = { c = 2 } } }, { a = { b = { c = 1 } } }) == false)

-- olink._slotByMetadata -------------------------------------------------------------------------------
local rows = {
    { name = 'lockpick', count = 5, slot = 1, metadata = { batch = 7, quality = 100 } },
    { name = 'weed_baggy', count = 1, slot = 2, metadata = { batch = 7, quality = 100 } },
    { name = 'weed_baggy', count = 4, slot = 3, metadata = { batch = 7, quality = 100 } },
    { name = 'weed_baggy', count = 2, slot = 5, metadata = { strain = { name = 'og', grade = 'A' } } },
    { name = 'weed_baggy', count = 2, slot = 6, metadata = { strain = { name = 'og', grade = 'B' } } },
    { name = 'weed_baggy', count = 3, slot = 8, metadata = {} },
}
check('slot: nil without metadata', try(slotBy, rows, 'weed_baggy', nil, 1) == nil)
check('slot: nil for metadata that is not a table', try(slotBy, rows, 'weed_baggy', 'serial', 1) == nil)
check('slot: nil for empty metadata', try(slotBy, rows, 'weed_baggy', {}, 1) == nil)
check('slot: skips another item with the same metadata', try(slotBy, rows, 'weed_baggy', { batch = 7 }, 1) == 2)
check('slot: finds that other item by its own name', try(slotBy, rows, 'lockpick', { batch = 7 }, 1) == 1)
check('slot: no count means one', try(slotBy, rows, 'weed_baggy', { batch = 7 }) == 2)
check('slot: skips a match holding too few', try(slotBy, rows, 'weed_baggy', { batch = 7 }, 3) == 3)
check('slot: the first match when none holds enough', try(slotBy, rows, 'weed_baggy', { batch = 7 }, 9) == 2)
check('slot: nested metadata', try(slotBy, rows, 'weed_baggy', { strain = { grade = 'B' } }, 1) == 6)
check('slot: nil when nothing matches', try(slotBy, rows, 'weed_baggy', { batch = 99 }, 1) == nil)
check('slot: nil for an item the rows lack', try(slotBy, rows, 'meth_bag', { batch = 7 }, 1) == nil)
check('slot: nil for no rows', try(slotBy, {}, 'weed_baggy', { batch = 7 }, 1) == nil)

-- Adapters --------------------------------------------------------------------------------------------
local function load(adapter)
    started, calls = { [adapter] = true }, {}
    dofile('core/shared.lua')
    olink.character = { GetIdentifier = function(src) return identifiers[src] end }
    dofile(('modules/inventory/%s/server.lua'):format(adapter))
    return rawget(olink, 'inventory')
end

-- codem-inventory: GetInventory rows are { name, label, amount, slot, info }.
local codemRows
fakes['codem-inventory'] = {
    GetInventory = function(identifier, src)
        if identifier ~= identifiers[src] then return {} end
        return codemRows
    end,
    RemoveItem = function() return true end,
}

local codem = load('codem-inventory')
check('codem-inventory: registers', codem ~= nil)
if codem then
    local function remove(count, metadata, slot)
        codemRows = {
            { name = 'lockpick', label = 'Lockpick', amount = 5, slot = 1, info = { batch = 7, quality = 100 } },
            { name = 'weed_baggy', label = 'Weed', amount = 1, slot = 2, info = { batch = 7, quality = 100 } },
            { name = 'weed_baggy', label = 'Weed', amount = 4, slot = 3, info = { batch = 7, quality = 100 } },
            { name = 'weed_baggy', label = 'Weed', amount = 2, slot = 6, info = { strain = { name = 'og', grade = 'B' } } },
        }
        calls = {}
        local ok, result = pcall(codem.RemoveItem, 1, 'weed_baggy', count, slot, metadata)
        local call = callsTo('RemoveItem')[1]
        return { ok = ok, result = result, called = call ~= nil, slot = call and call.args[4] }
    end

    local r = remove(1, { batch = 7 })
    check('codem-inventory RemoveItem: the matching slot of the right item', r.ok and r.slot == 2 and r.result == true)
    r = remove(3, { batch = 7 })
    check('codem-inventory RemoveItem: skips a matching slot holding too few', r.ok and r.slot == 3)
    r = remove(1, { strain = { grade = 'B' } })
    check('codem-inventory RemoveItem: nested metadata', r.ok and r.slot == 6)
    r = remove(1, { batch = 99 })
    check('codem-inventory RemoveItem: no match removes without a slot', r.ok and r.called and r.slot == nil)
    r = remove(1, {})
    check('codem-inventory RemoveItem: empty metadata removes without a slot', r.ok and r.called and r.slot == nil)
    r = remove(1, { batch = 7 }, 3)
    check('codem-inventory RemoveItem: a given slot is kept', r.ok and r.slot == 3)
end

-- core_inventory: getInventory stacks an item by name; getItems lists that item's slots by id.
local coreStacks = {
    { name = 'lockpick', label = 'Lockpick', count = 1, id = 1, metadata = { batch = 7, quality = 100 } },
    { name = 'weed_baggy', label = 'Weed', count = 9, metadata = { batch = 7 } },
}
local coreSlots = {
    weed_baggy = {
        { id = 2, count = 1, metadata = { batch = 7, quality = 100 } },
        { id = 3, count = 4, metadata = { batch = 7, quality = 100 } },
        { id = 5, count = 2, metadata = { strain = { name = 'og', grade = 'A' } } },
        { id = 6, count = 2, metadata = { strain = { name = 'og', grade = 'B' } } },
    },
}
fakes.core_inventory = {
    getInventory = function() return coreStacks end,
    getItems = function(_, name) return coreSlots[name] end,
    removeItemExact = function() return true end,
    removeItem = function() end,
}

local core = load('core_inventory')
check('core_inventory: registers', core ~= nil)
if core then
    local function count(item, metadata)
        local ok, result = pcall(core.GetItemCount, 1, item, metadata)
        return ok and result or BROKE
    end
    check('core_inventory GetItemCount: sums every matching slot', count('weed_baggy', { batch = 7 }) == 5)
    check('core_inventory GetItemCount: leaves out another item with the same metadata',
        count('lockpick', { batch = 7 }) == 1)
    check('core_inventory GetItemCount: nested metadata', count('weed_baggy', { strain = { grade = 'A' } }) == 2)
    check('core_inventory GetItemCount: 0 when nothing matches', count('weed_baggy', { batch = 99 }) == 0)

    local function remove(amount, metadata)
        calls = {}
        local ok, result = pcall(core.RemoveItem, 1, 'weed_baggy', amount, nil, metadata)
        return { ok = ok, result = result, exact = callsTo('removeItemExact')[1], plain = callsTo('removeItem')[1] }
    end

    local r = remove(1, { batch = 7 })
    check('core_inventory RemoveItem: the matching slot of the right item', r.ok and r.exact ~= nil
        and r.exact.args[1] == 'content-licenseabc123' and r.exact.args[2] == 2 and r.exact.args[3] == 1
        and r.plain == nil and r.result == true)
    r = remove(3, { batch = 7 })
    check('core_inventory RemoveItem: skips a matching slot holding too few', r.ok and r.exact ~= nil
        and r.exact.args[2] == 3)
    r = remove(1, { strain = { grade = 'B' } })
    check('core_inventory RemoveItem: nested metadata', r.ok and r.exact ~= nil and r.exact.args[2] == 6)
    r = remove(1, { batch = 99 })
    check('core_inventory RemoveItem: no match removes by name', r.ok and r.exact == nil and r.plain ~= nil
        and r.plain.args[1] == 1 and r.plain.args[2] == 'weed_baggy' and r.plain.args[3] == 1 and r.result == true)
    r = remove(1, {})
    check('core_inventory RemoveItem: empty metadata removes by name', r.ok and r.exact == nil and r.plain ~= nil)
end

print(('[inventory-metadata-match] %d passed, %d failed'):format(passed, failed))
if failed > 0 then error(('%d checks failed'):format(failed)) end
