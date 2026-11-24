-- olink.vehicles.IsOwnedBy on all four vehicle adapters, each run with its own character adapter:
-- qb-garages on qb-core, qbx_vehicles on qbx_core, esx_vehicleshop on es_extended and
-- oxide-vehicles on oxide-core. The fake MySQL compares like the server does: plates and ids
-- case-insensitively and trailing spaces ignored, so only a leading space misses a row.
-- Run from the o-link folder: lua tests/vehicles-server.lua
local rawprint = print
local passed, failed = 0, 0
local function check(name, ok)
    if ok then passed = passed + 1 else failed = failed + 1; rawprint('FAIL ' .. name) end
end

Config = { Debug = false, Overrides = {} }
IsDuplicityVersion = function() return true end
local states, exportsByResource = {}, {}
GetResourceState = function(name) return states[name] or 'missing' end
GetCurrentResourceName = function() return 'o-link' end
AddEventHandler = function() end
print = function() end

exports = setmetatable({}, {
    __call = function() end,
    __index = function(_, resource)
        return setmetatable({}, {
            __index = function(_, fn)
                return function(_, ...)
                    local res = exportsByResource[resource]
                    if not res or not res[fn] then error(('No such export %s in resource %s'):format(fn, resource)) end
                    return res[fn](...)
                end
            end,
        })
    end,
})

local function sqlEquals(a, b)
    if a == nil or b == nil then return false end
    return tostring(a):gsub('%s+$', ''):lower() == tostring(b):gsub('%s+$', ''):lower()
end

local tables = {}

local function findRow(rows, column, value)
    for _, row in ipairs(rows or {}) do
        if sqlEquals(row[column], value) then return row end
    end
end

-- Only the GetByPlate queries are answered; any other query fails the test.
MySQL = {
    single = {
        await = function(query, params)
            local plate = params[1]
            if query:find('FROM player_vehicles pv', 1, true) then
                local pv = findRow(tables.player_vehicles, 'plate', plate)
                if not pv then return nil end
                local player = findRow(tables.players, 'citizenid', pv.citizenid) or {}
                return { plate = pv.plate, vehicle = pv.vehicle, state = pv.state, citizenid = pv.citizenid, charinfo = player.charinfo }
            elseif query:find('LEFT JOIN users u', 1, true) then
                local ov = findRow(tables.owned_vehicles, 'plate', plate)
                if not ov then return nil end
                local user = findRow(tables.users, 'identifier', ov.owner) or {}
                return { plate = ov.plate, vehicle = ov.vehicle, type = ov.type, stored = ov.stored, identifier = user.identifier }
            elseif query:find('LEFT JOIN characters c', 1, true) then
                local ov = findRow(tables.owned_vehicles, 'plate', plate)
                if not ov then return nil end
                local c = findRow(tables.characters, 'char_id', ov.char_id) or {}
                return { plate = ov.plate, model = ov.model, vehicle_type = ov.vehicle_type, state = ov.state, char_id = c.char_id, state_id = c.state_id }
            end
            error('unexpected query: ' .. query)
        end,
    },
}
setmetatable(MySQL, { __index = function(_, kind) error('unexpected MySQL.' .. kind) end })

---@param scenario table resource states, character adapter, vehicle adapter
local function Load(scenario)
    states = scenario.states
    dofile('core/shared.lua')
    dofile('core/defaults_server.lua')
    dofile(('modules/character/%s/server.lua'):format(scenario.character))
    dofile(('modules/vehicles/%s/server.lua'):format(scenario.vehicles))
    dofile('modules/vehicles/server.lua')
end

---The same ownership checks on every framework: player 1 owns PLATE, player 2 owns OTHER, player 3
---has no character loaded.
local function CheckOwnership(label, plate, other)
    local IsOwnedBy = olink.vehicles.IsOwnedBy
    check(label .. ': the owner owns their vehicle', IsOwnedBy(1, plate) == true)
    check(label .. ': a plate padded the way the game pads it', IsOwnedBy(1, ' ' .. plate .. '  ') == true)
    check(label .. ': a lowercase plate, as the database compares it', IsOwnedBy(1, plate:lower()) == true)
    check(label .. ': another player does not own it', IsOwnedBy(2, plate) == false)
    check(label .. ': the owner does not own another player\'s vehicle', IsOwnedBy(1, other) == false)
    check(label .. ': the other player owns theirs', IsOwnedBy(2, other) == true)
    check(label .. ': a plate nobody owns', IsOwnedBy(1, 'NOPE0000') == false)
    check(label .. ': a player with no character loaded', IsOwnedBy(3, plate) == false)
    check(label .. ': an empty plate', IsOwnedBy(1, '   ') == false)
    check(label .. ': a plate that is not a string', IsOwnedBy(1, nil) == false and IsOwnedBy(1, 12345678) == false)
end

-- QBCore: player_vehicles.citizenid against PlayerData.citizenid -------------------------------
tables = {
    player_vehicles = {
        { plate = 'QB12AB34', vehicle = 'sultan', state = 1, citizenid = 'QBC10001' },
        { plate = 'QB56CD78', vehicle = 'futo', state = 0, citizenid = 'QBC10002' },
    },
    players = {
        { citizenid = 'QBC10001', charinfo = { firstname = 'Ann', lastname = 'Lee' } },
        { citizenid = 'QBC10002', charinfo = { firstname = 'Bob', lastname = 'Ray' } },
    },
}
local qbPlayers = {
    [1] = { PlayerData = { citizenid = 'QBC10001' } },
    [2] = { PlayerData = { citizenid = 'QBC10002' } },
}
exportsByResource['qb-core'] = {
    GetCoreObject = function() return { Functions = { GetPlayer = function(src) return qbPlayers[src] end } } end,
}
Load({ states = { ['qb-core'] = 'started' }, character = 'qb-core', vehicles = 'qb-garages' })
CheckOwnership('qb-garages', 'QB12AB34', 'QB56CD78')

-- Qbox: the same table, read through qbx_core --------------------------------------------------
exportsByResource['qbx_core'] = { GetPlayer = function(src) return qbPlayers[src] end }
Load({ states = { ['qbx_core'] = 'started' }, character = 'qbx_core', vehicles = 'qbx_vehicles' })
CheckOwnership('qbx_vehicles', 'QB12AB34', 'QB56CD78')

-- ESX: owned_vehicles.owner against xPlayer.getIdentifier() ------------------------------------
tables = {
    owned_vehicles = {
        { plate = 'ESX 1234', vehicle = { model = 1 }, type = 'car', stored = 1, owner = 'char1:aa11bb22' },
        { plate = 'ESX 5678', vehicle = { model = 2 }, type = 'car', stored = 1, owner = 'char2:aa11bb22' },
    },
    users = {
        { identifier = 'char1:aa11bb22' },
        { identifier = 'char2:aa11bb22' },
    },
}
local esxIdentifiers = { [1] = 'char1:aa11bb22', [2] = 'char2:aa11bb22' }
exportsByResource['es_extended'] = {
    getSharedObject = function()
        return {
            GetPlayerFromId = function(src)
                local identifier = esxIdentifiers[src]
                return identifier and { getIdentifier = function() return identifier end } or nil
            end,
        }
    end,
}
Load({ states = { ['es_extended'] = 'started' }, character = 'es_extended', vehicles = 'esx_vehicleshop' })
CheckOwnership('esx_vehicleshop', 'ESX 1234', 'ESX 5678')

-- Oxide Core: owned_vehicles.char_id is the numeric character id, the player has a state id -----
-- Player 2's state id reads like player 1's char_id, which must not count as owning char 7's car.
tables = {
    owned_vehicles = {
        { plate = 'OXD12345', model = 'sultan', vehicle_type = 'car', state = 'garaged', char_id = 7 },
        { plate = 'OXD67890', model = 'futo', vehicle_type = 'car', state = 'garaged', char_id = 9 },
    },
    characters = {
        { char_id = 7, state_id = 'AB12CD' },
        { char_id = 9, state_id = '000007' },
    },
}
local oxideStateIds = { [1] = 'AB12CD', [2] = '000007' }
exportsByResource['oxide-core'] = {
    Core = function()
        return {
            Functions = {
                GetPlayer = function(src)
                    local stateId = oxideStateIds[src]
                    if not stateId then return nil end
                    return { GetCharacter = function() return { stateId = stateId } end }
                end,
            },
        }
    end,
}
Load({ states = { ['oxide-core'] = 'started', ['oxide-vehicles'] = 'started' }, character = 'oxide-core', vehicles = 'oxide-vehicles' })
CheckOwnership('oxide-vehicles', 'OXD12345', 'OXD67890')

-- No vehicles provider: the GetByPlate stub finds nothing, so nobody owns anything -------------
states = { ['qb-core'] = 'started' }
dofile('core/shared.lua')
dofile('core/defaults_server.lua')
dofile('modules/character/qb-core/server.lua')
dofile('modules/vehicles/server.lua')
check('no vehicles provider: not owned', olink.vehicles.IsOwnedBy(1, 'QB12AB34') == false)

print = rawprint
print(('[vehicles-server] %d passed, %d failed'):format(passed, failed))
if failed > 0 then error(('%d checks failed'):format(failed)) end
