-- Isolated tests for the server vehicles garage functions (CanTakeOutOfGarage, TakeOutOfGarage,
-- ReturnToGarage, GetResourceName) on the stubs and on each adapter: success, another owner's
-- vehicle, a vehicle that is not garaged, a second take-out of the same plate, a garage script
-- that is not started, and ReturnToGarage only from out. Also ESX GetByOwner's model and state.
-- The adapters run against a small in-memory stand-in for oxmysql that understands the shapes of
-- query they send (conjunctions of `col = ?` / `col = <number>`).
-- Run from [oxide]: bash oxide-phone/tests/lua.sh o-link tests/vehicles-garage.lua
local rawprint = print
local output, states, events = {}, {}, {}

Config = { Debug = false, Overrides = {} }
IsDuplicityVersion = function() return true end
GetResourceState = function(name) return states[name] or 'missing' end
GetGameTimer = function() return 0 end
GetPlayers = function() return {} end
RegisterNetEvent = function() end
AddEventHandler = function() end
TriggerEvent = function(name, ...) events[#events + 1] = { name = name, args = { ... } } end
joaat = function(s) return #tostring(s) end
print = function(...) output[#output + 1] = table.concat({ ... }, ' ') end

-- JSON stand-in: a stored JSON string is a key into this table.
local JSON = {}
local function J(value)
    local key = 'json#' .. tostring(#JSON + 1)
    JSON[#JSON + 1] = value
    JSON[key] = value
    return key
end
json = {
    decode = function(s)
        local v = JSON[s]
        if v == nil then error('bad json') end
        return v
    end,
    encode = function() return '{}' end,
}

-- Export proxy: a lookup of a missing export raises the way FiveM's does.
local EXPORTS = {}
exports = setmetatable({}, {
    __index = function(_, resource)
        return setmetatable({}, {
            __index = function(_, name)
                local fn = EXPORTS[resource] and EXPORTS[resource][name]
                if not fn then error(('No such export %s in resource %s'):format(name, resource)) end
                return function(_, ...) return fn(...) end
            end,
        })
    end,
    __call = function() end,
})

-- oxmysql stand-in ---------------------------------------------------------------------------
local db = { tables = {}, columns = {}, tinyint1 = {}, updates = {} }

local function trim(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end

local function same(a, b)
    if a == b then return true end
    local na, nb = tonumber(a), tonumber(b)
    return na ~= nil and na == nb
end

local function literal(rhs)
    if rhs == 'NULL' then return nil end
    local n = tonumber(rhs)
    if n then return n end
    local s = rhs:match("^'(.*)'$")
    assert(s, 'unsupported value: ' .. rhs)
    return s
end

local function parseWhere(clause, params, pi)
    local conds = {}
    for part in (trim(clause) .. ' AND '):gmatch('(.-)%s+AND%s+') do
        local col, rhs = part:match('^%s*([%w_]+)%s*=%s*(.-)%s*$')
        assert(col, 'unsupported WHERE part: ' .. part)
        local value
        if rhs == '?' then value = params[pi]; pi = pi + 1 else value = literal(rhs) end
        conds[#conds + 1] = { col = col, value = value }
    end
    return conds, pi
end

local function matches(row, conds)
    for _, c in ipairs(conds) do
        if not same(row[c.col], c.value) then return false end
    end
    return true
end

local function columnCount(params)
    local cols = db.columns[params[1]]
    return cols and cols[params[2]] and 1 or 0
end

local function update(query, params)
    query = trim(query:gsub('%s+', ' '))
    local tbl, sets, where = query:match('^UPDATE ([%w_]+) SET (.-) WHERE (.+)$')
    assert(tbl, 'unsupported UPDATE: ' .. query)
    local assigns, pi = {}, 1
    for part in (sets .. ','):gmatch('(.-),') do
        local col, rhs = part:match('^%s*([%w_]+)%s*=%s*(.-)%s*$')
        assert(col, 'unsupported SET part: ' .. part)
        if rhs == '?' then assigns[#assigns + 1] = { col = col, value = params[pi] }; pi = pi + 1
        else assigns[#assigns + 1] = { col = col, value = literal(rhs) } end
    end
    local conds = parseWhere(where, params, pi)
    db.updates[#db.updates + 1] = { table = tbl, query = query, conds = conds }
    local affected = 0
    for _, row in ipairs(db.tables[tbl] or {}) do
        if matches(row, conds) then
            for _, a in ipairs(assigns) do row[a.col] = a.value end
            affected = affected + 1
        end
    end
    return affected
end

-- Rows as { values, order } so scalar reads the first selected column.
local function select(query, params)
    query = trim(query:gsub('%s+', ' '))
    if query:find('INFORMATION_SCHEMA', 1, true) then
        return { { values = { count = columnCount(params) }, order = { 'count' } } }
    end
    query = query:gsub(' LIMIT %d+$', ''):gsub(' ORDER BY .+$', '')
    local cols, tbl, where = query:match('^SELECT (.-) FROM ([%w_]+) WHERE (.+)$')
    assert(cols, 'unsupported SELECT: ' .. query)
    local conds = parseWhere(where, params, 1)
    local out = {}
    for _, row in ipairs(db.tables[tbl] or {}) do
        if matches(row, conds) then
            local values, order = {}, {}
            if cols == '*' then
                for k, v in pairs(row) do values[k] = v end
                order[1] = 'id'
            else
                for part in (cols .. ','):gmatch('(.-),') do
                    part = trim(part)
                    local expr, alias = part:match('^(.-) AS ([%w_]+)$')
                    expr, alias = expr or part, alias or part
                    local plus = expr:match('^%(([%w_]+) %+ 0%)$')
                    local value
                    if plus then
                        value = tonumber(row[plus])
                    else
                        value = row[expr]
                        -- oxmysql reads a TINYINT(1) column as a boolean (2 reads false).
                        if db.tinyint1[tbl .. '.' .. expr] and value ~= nil then value = tostring(value) == '1' end
                    end
                    values[alias] = value
                    order[#order + 1] = alias
                end
            end
            out[#out + 1] = { values = values, order = order }
        end
    end
    return out
end

MySQL = {
    update = { await = update },
    query = { await = function(q, p)
        local out = {}
        for i, r in ipairs(select(q, p)) do out[i] = r.values end
        return out
    end },
    single = { await = function(q, p)
        local r = select(q, p)[1]
        return r and r.values or nil
    end },
    scalar = { await = function(q, p)
        local r = select(q, p)[1]
        return r and r.values[r.order[1]] or nil
    end },
}

local function rowOf(tbl, plate, ownerCol, owner)
    for _, row in ipairs(db.tables[tbl]) do
        if row.plate == plate and (not ownerCol or row[ownerCol] == owner) then return row end
    end
end

local function lastUpdate()
    return db.updates[#db.updates]
end

local function Load(scenario, files)
    states, events, output = scenario or {}, {}, {}
    dofile('core/shared.lua')
    dofile('core/defaults_server.lua')
    for _, file in ipairs(files or {}) do dofile(file) end
    dofile('modules/vehicles/server.lua')
end

local checks = 0
local function check(value, message)
    assert(value, message)
    checks = checks + 1
end

-- Stubs only: no provider.
Load()
check(olink.vehicles.GetResourceName() == 'none', 'stub GetResourceName')
check(olink.vehicles.CanTakeOutOfGarage() == false, 'stub CanTakeOutOfGarage')
local v, why = olink.vehicles.TakeOutOfGarage('A', 'PLATE1')
check(v == false and why == 'unsupported', 'stub TakeOutOfGarage')
check(olink.vehicles.ReturnToGarage('PLATE1') == false, 'stub ReturnToGarage')

-- Qbox / QBCore share player_vehicles ---------------------------------------------------------
local function playerVehicles(extra)
    db.columns.player_vehicles = { mods = true, depotprice = true, garage = true, fuel = true, engine = true, body = true }
    db.tables.player_vehicles = {
        { id = 1, citizenid = 'CID1', plate = 'GARAGED1', vehicle = 'sultan', mods = J({ plate = 'GARAGED1', color1 = 4 }), state = 1, fuel = 72, engine = 950.5, body = 900.0 },
        { id = 2, citizenid = 'CID1', plate = 'OUT1', vehicle = 'blista', mods = J({}), state = 0, fuel = 50, engine = 1000.0, body = 1000.0 },
        { id = 3, citizenid = 'CID1', plate = 'POUND1', vehicle = 'adder', mods = J({}), state = 2, fuel = 10, engine = 1000.0, body = 1000.0 },
        { id = 4, citizenid = 'CID2', plate = 'OTHER1', vehicle = 'zentorno', mods = J({}), state = 1, fuel = 80, engine = 1000.0, body = 1000.0 },
        { id = 5, citizenid = 'CID1', plate = 'BADJSON', vehicle = 'panto', mods = 'not json', state = 1 },
    }
    for _, row in ipairs(extra or {}) do db.tables.player_vehicles[#db.tables.player_vehicles + 1] = row end
end

local function sharedCases(label, garage, scenario, file)
    playerVehicles()
    Load(scenario, { file })
    local veh = olink.vehicles

    check(veh.CanTakeOutOfGarage() == true, label .. ': garage script started')

    local taken, reason = veh.TakeOutOfGarage('CID1', '  GARAGED1 ')
    check(type(taken) == 'table' and reason == nil, label .. ': success')
    check(taken.plate == 'GARAGED1' and taken.model == 'sultan', label .. ': plate and model')
    check(type(taken.props) == 'table' and taken.props.color1 == 4, label .. ': props decoded')
    check(taken.fuel == 72 and taken.engine == 950.5 and taken.body == 900.0, label .. ': fuel, engine, body')
    check(rowOf('player_vehicles', 'GARAGED1').state == 0, label .. ': now out')
    local u = lastUpdate()
    local guarded = { citizenid = false, state = false }
    for _, c in ipairs(u.conds) do
        if c.col == 'citizenid' and c.value == 'CID1' then guarded.citizenid = true end
        if c.col == 'state' and c.value == 1 then guarded.state = true end
    end
    check(guarded.citizenid and guarded.state, label .. ': one UPDATE guarded by owner and garaged: ' .. u.query)

    local again, againWhy = veh.TakeOutOfGarage('CID1', 'GARAGED1')
    check(again == false and againWhy == 'not_garaged', label .. ': a second take-out of the plate is refused')

    local other, otherWhy = veh.TakeOutOfGarage('CID1', 'OTHER1')
    check(other == false and otherWhy == 'not_owner', label .. ': another owner\'s vehicle')
    check(rowOf('player_vehicles', 'OTHER1').state == 1, label .. ': and it stays garaged')

    local out, outWhy = veh.TakeOutOfGarage('CID1', 'OUT1')
    check(out == false and outWhy == 'not_garaged', label .. ': an out vehicle is not garaged')
    local pound, poundWhy = veh.TakeOutOfGarage('CID1', 'POUND1')
    check(pound == false and poundWhy == 'not_garaged', label .. ': an impounded vehicle is not garaged')
    check(rowOf('player_vehicles', 'POUND1').state == 2, label .. ': and stays impounded')

    local missing, missingWhy = veh.TakeOutOfGarage('CID1', 'NOPE')
    check(missing == false and missingWhy == 'not_found', label .. ': unknown plate')
    local empty, emptyWhy = veh.TakeOutOfGarage(nil, 'GARAGED1')
    check(empty == false and emptyWhy == 'not_found', label .. ': no owner')

    local bad = veh.TakeOutOfGarage('CID1', 'BADJSON')
    check(type(bad) == 'table' and type(bad.props) == 'table' and next(bad.props) == nil, label .. ': unreadable props become an empty table')
    check(bad.fuel == nil and bad.engine == nil and bad.body == nil, label .. ': missing columns are nil')

    check(veh.ReturnToGarage('GARAGED1') == true, label .. ': ReturnToGarage from out')
    check(rowOf('player_vehicles', 'GARAGED1').state == 1, label .. ': garaged again')
    check(veh.ReturnToGarage('GARAGED1') == false, label .. ': ReturnToGarage refuses a garaged vehicle')
    check(veh.ReturnToGarage('POUND1') == false and rowOf('player_vehicles', 'POUND1').state == 2, label .. ': and an impounded one')
    check(veh.ReturnToGarage('') == false and veh.ReturnToGarage(nil) == false, label .. ': and no plate')

    -- The garage script is not started: no take-out.
    local stopped = {}
    for k, s in pairs(scenario) do stopped[k] = s end
    stopped[garage] = 'stopped'
    playerVehicles()
    Load(stopped, { file })
    check(olink.vehicles.CanTakeOutOfGarage() == false, label .. ': garage script stopped')
    local none, noneWhy = olink.vehicles.TakeOutOfGarage('CID1', 'GARAGED1')
    check(none == false and noneWhy == 'unsupported', label .. ': unsupported')
    check(rowOf('player_vehicles', 'GARAGED1').state == 1, label .. ': and nothing changes')
end

-- Qbox
sharedCases('qbx', 'qbx_garages', { qbx_core = 'started', qbx_garages = 'started' }, 'modules/vehicles/qbx_vehicles/server.lua')
playerVehicles()
Load({ qbx_core = 'started', qbx_garages = 'started' }, { 'modules/vehicles/qbx_vehicles/server.lua' })
check(olink.vehicles.GetResourceName() == 'qbx_vehicles', 'qbx GetResourceName')
olink.vehicles.TakeOutOfGarage('CID1', 'GARAGED1')
check(events[#events] and events[#events].name == 'qbx_vehicles:server:vehicleSaved' and events[#events].args[1] == 1, 'qbx tells qbx_vehicles listeners')

-- QBCore
sharedCases('qb', 'qb-garages', { ['qb-core'] = 'started', ['qb-garages'] = 'started' }, 'modules/vehicles/qb-garages/server.lua')
-- A plate on two rows (plates are not unique here): the owner's garaged row is the one taken.
playerVehicles({
    { id = 6, citizenid = 'CID3', plate = 'TWIN1', vehicle = 'faggio', mods = J({}), state = 1 },
    { id = 7, citizenid = 'CID1', plate = 'TWIN1', vehicle = 'futo', mods = J({}), state = 1 },
})
Load({ ['qb-core'] = 'started', ['qb-garages'] = 'started' }, { 'modules/vehicles/qb-garages/server.lua' })
check(olink.vehicles.GetResourceName() == 'qb-garages', 'qb GetResourceName')
local twin = olink.vehicles.TakeOutOfGarage('CID1', 'TWIN1')
check(type(twin) == 'table' and twin.model == 'futo', 'qb takes the owner\'s row of a shared plate')
check(rowOf('player_vehicles', 'TWIN1', 'citizenid', 'CID3').state == 1, 'qb leaves the other owner\'s row alone')
local idGuard = false
for _, c in ipairs(lastUpdate().conds) do if c.col == 'id' and c.value == 7 then idGuard = true end end
check(idGuard, 'qb updates by the row id: ' .. lastUpdate().query)
local twinAgain, twinWhy = olink.vehicles.TakeOutOfGarage('CID1', 'TWIN1')
check(twinAgain == false and twinWhy == 'not_garaged', 'qb a second take-out of the shared plate is refused')
local twinOther, twinOtherWhy = olink.vehicles.TakeOutOfGarage('CID9', 'TWIN1')
check(twinOther == false and twinOtherWhy == 'not_owner', 'qb a shared plate nobody of that owner holds')
-- The other owner's row with that plate is out too: the return puts back only the row taken out.
rowOf('player_vehicles', 'TWIN1', 'citizenid', 'CID3').state = 0
check(olink.vehicles.ReturnToGarage('TWIN1') == true, 'qb ReturnToGarage of a shared plate')
check(rowOf('player_vehicles', 'TWIN1', 'citizenid', 'CID1').state == 1, 'qb the row taken out is back')
check(rowOf('player_vehicles', 'TWIN1', 'citizenid', 'CID3').state == 0, 'qb the other owner\'s out row is left alone')
check(olink.vehicles.ReturnToGarage('TWIN1') == false, 'qb a second return of a shared plate does nothing')
check(rowOf('player_vehicles', 'TWIN1', 'citizenid', 'CID3').state == 0, 'qb and the other owner\'s row stays out')
-- A take-out o-link does not remember (it restarted since): a plate on one row goes back, a shared one does not.
Load({ ['qb-core'] = 'started', ['qb-garages'] = 'started' }, { 'modules/vehicles/qb-garages/server.lua' })
check(olink.vehicles.ReturnToGarage('TWIN1') == false, 'qb an unremembered shared plate is left out')
playerVehicles({ { id = 8, citizenid = 'CID1', plate = 'SOLO1', vehicle = 'futo', mods = J({}), state = 0 } })
Load({ ['qb-core'] = 'started', ['qb-garages'] = 'started' }, { 'modules/vehicles/qb-garages/server.lua' })
check(olink.vehicles.ReturnToGarage('SOLO1') == true and rowOf('player_vehicles', 'SOLO1').state == 1, 'qb an unremembered plate on one row goes back')

-- ESX: owned_vehicles, model and props in the `vehicle` JSON, `stored` a TINYINT(1) ----------
local function ownedVehicles(withState)
    db.columns.owned_vehicles = { vehicle = true, stored = true, parking = true, pound = true, type = true, state = withState or nil }
    db.tinyint1['owned_vehicles.stored'] = true
    db.tables.owned_vehicles = {
        { owner = 'char1:abc', plate = 'ESX 001', vehicle = J({ model = -1622444098, plate = 'ESX 001', color1 = 7 }), type = 'car', stored = 1, parking = 'SanAndreasAvenue', state = withState and 1 or nil },
        { owner = 'char1:abc', plate = 'ESX 002', vehicle = J({ model = 1234, plate = 'ESX 002' }), type = 'car', stored = 0, state = withState and 0 or nil },
        { owner = 'char1:abc', plate = 'ESX 003', vehicle = J({ model = 5678, plate = 'ESX 003' }), type = 'boat', stored = 2, pound = 'LosSantos', state = withState and 2 or nil },
        { owner = 'char2:def', plate = 'ESX 004', vehicle = J({ model = 999, plate = 'ESX 004' }), type = 'car', stored = 1, state = withState and 1 or nil },
    }
end

local ESX_FILE = 'modules/vehicles/esx_vehicleshop/server.lua'
local ESX_ON = { es_extended = 'started', esx_garage = 'started' }

ownedVehicles()
Load(ESX_ON, { ESX_FILE })
local veh = olink.vehicles
check(veh.GetResourceName() == 'esx_vehicleshop', 'esx GetResourceName')
check(veh.CanTakeOutOfGarage() == true, 'esx: esx_garage started')

local list = veh.GetByOwner('char1:abc')
local byPlate = {}
for _, r in ipairs(list) do byPlate[r.plate] = r end
check(#list == 3, 'esx GetByOwner lists the owner\'s vehicles')
check(byPlate['ESX 001'].model == nil and byPlate['ESX 002'].model == nil, 'esx GetByOwner leaves model nil, as before 1.15.0')
check(byPlate['ESX 001'].modelHash == -1622444098 and byPlate['ESX 002'].modelHash == 1234, 'esx GetByOwner reads modelHash from the vehicle JSON')
check(math.type(byPlate['ESX 003'].modelHash) == 'integer', 'esx modelHash is an integer')
check(byPlate['ESX 001'].state == 1 and byPlate['ESX 002'].state == 0 and byPlate['ESX 003'].state == 2, 'esx GetByOwner state is a number, impounded stays 2')
check(byPlate['ESX 003'].type == 'boat', 'esx GetByOwner type')

local taken, reason = veh.TakeOutOfGarage('char1:abc', 'ESX 001')
check(type(taken) == 'table' and reason == nil, 'esx success')
check(taken.plate == 'ESX 001' and taken.model == -1622444098 and taken.props.color1 == 7, 'esx plate, model and props')
check(taken.fuel == nil and taken.engine == nil and taken.body == nil, 'esx has no fuel, engine or body')
local row1 = rowOf('owned_vehicles', 'ESX 001')
check(row1.stored == 0 and row1.parking == 'SanAndreasAvenue', 'esx now out, its garage kept')
local u = lastUpdate()
local guarded = { owner = false, stored = false }
for _, c in ipairs(u.conds) do
    if c.col == 'owner' and c.value == 'char1:abc' then guarded.owner = true end
    if c.col == 'stored' and c.value == 1 then guarded.stored = true end
end
check(guarded.owner and guarded.stored, 'esx one UPDATE guarded by owner and garaged: ' .. u.query)

local again, againWhy = veh.TakeOutOfGarage('char1:abc', 'ESX 001')
check(again == false and againWhy == 'not_garaged', 'esx a second take-out is refused')
local other, otherWhy = veh.TakeOutOfGarage('char1:abc', 'ESX 004')
check(other == false and otherWhy == 'not_owner' and rowOf('owned_vehicles', 'ESX 004').stored == 1, 'esx another owner\'s vehicle')
local out, outWhy = veh.TakeOutOfGarage('char1:abc', 'ESX 002')
check(out == false and outWhy == 'not_garaged', 'esx an out vehicle')
local pound, poundWhy = veh.TakeOutOfGarage('char1:abc', 'ESX 003')
check(pound == false and poundWhy == 'not_garaged' and rowOf('owned_vehicles', 'ESX 003').stored == 2, 'esx an impounded vehicle')
local missing, missingWhy = veh.TakeOutOfGarage('char1:abc', 'NOPE')
check(missing == false and missingWhy == 'not_found', 'esx unknown plate')

check(veh.ReturnToGarage('ESX 001') == true and rowOf('owned_vehicles', 'ESX 001').stored == 1, 'esx ReturnToGarage from out')
check(veh.ReturnToGarage('ESX 001') == false, 'esx ReturnToGarage refuses a garaged vehicle')
check(veh.ReturnToGarage('ESX 003') == false and rowOf('owned_vehicles', 'ESX 003').stored == 2, 'esx and an impounded one')

-- An install with its own `state` column: the same column GetVehicleState reads, `stored` kept in step.
ownedVehicles(true)
Load(ESX_ON, { ESX_FILE })
local withState = olink.vehicles.TakeOutOfGarage('char1:abc', 'ESX 001')
row1 = rowOf('owned_vehicles', 'ESX 001')
check(type(withState) == 'table' and row1.state == 0 and row1.stored == 0, 'esx with a state column: both out')
check(olink.vehicles.ReturnToGarage('ESX 001') == true and row1.state == 1 and row1.stored == 1, 'esx with a state column: both back')

ownedVehicles()
Load({ es_extended = 'started', esx_garage = 'stopped' }, { ESX_FILE })
check(olink.vehicles.CanTakeOutOfGarage() == false, 'esx: esx_garage not started')
local none, noneWhy = olink.vehicles.TakeOutOfGarage('char1:abc', 'ESX 001')
check(none == false and noneWhy == 'unsupported' and rowOf('owned_vehicles', 'ESX 001').stored == 1, 'esx unsupported, nothing changes')

-- oxide-vehicles: the adapter calls the resource's own exports ---------------------------------
local OX_FILE = 'modules/vehicles/oxide-vehicles/server.lua'
local garage = {}
local function oxideVehicles()
    db.tables.characters = { { char_id = 11, state_id = 'AB1234', deleted_at = nil } }
    garage = {
        OX1 = { plate = 'OX1', char_id = 11, model = 'sultan', props = J({ color1 = 3 }), fuel = 64.5, engine_health = 880.0, body_health = 910.0, state = 1 },
        OX2 = { plate = 'OX2', char_id = 11, model = 'blista', props = nil, fuel = 100.0, engine_health = 1000.0, body_health = 1000.0, state = 0 },
        OX3 = { plate = 'OX3', char_id = 12, model = 'adder', state = 1 },
    }
    EXPORTS['oxide-vehicles'] = {
        TakeOutOfGarage = function(charId, plate)
            local row = garage[plate]
            if not row or row.char_id ~= charId or row.state ~= 1 then return nil end
            row.state = 0
            return row
        end,
        ReturnToGarage = function(plate)
            local row = garage[plate]
            if not row or row.state ~= 0 then return false end
            row.state = 1
            return true
        end,
        GetVehicleOwner = function(plate) return garage[plate] and garage[plate].char_id or nil end,
        RegisterVehicle = function(charId, model, plate, props, vehicleType)
            garage[plate] = { plate = plate, char_id = charId, model = model, props = props, vehicle_type = vehicleType, state = 1 }
            return 99
        end,
    }
end

-- The state_id resolves through `characters` like GetByOwner does.
local rawSingle = MySQL.scalar.await
MySQL.scalar.await = function(q, p)
    if q:find('FROM characters', 1, true) then
        for _, c in ipairs(db.tables.characters) do if c.state_id == p[1] then return c.char_id end end
        return nil
    end
    return rawSingle(q, p)
end

oxideVehicles()
Load({ ['oxide-vehicles'] = 'started' }, { OX_FILE })
veh = olink.vehicles
check(veh.GetResourceName() == 'oxide-vehicles', 'oxide GetResourceName')
check(veh.CanTakeOutOfGarage() == true, 'oxide: started')
taken, reason = veh.TakeOutOfGarage('AB1234', 'OX1')
check(type(taken) == 'table' and reason == nil, 'oxide success through the state id')
check(taken.model == 'sultan' and taken.props.color1 == 3 and taken.fuel == 64.5 and taken.engine == 880.0 and taken.body == 910.0, 'oxide fields mapped')
check(garage.OX1.state == 0, 'oxide now out')
again, againWhy = veh.TakeOutOfGarage('AB1234', 'OX1')
check(again == false and againWhy == 'not_garaged', 'oxide a second take-out is refused')
other, otherWhy = veh.TakeOutOfGarage('AB1234', 'OX3')
check(other == false and otherWhy == 'not_owner' and garage.OX3.state == 1, 'oxide another owner\'s vehicle')
out, outWhy = veh.TakeOutOfGarage(11, 'OX2')
check(out == false and outWhy == 'not_garaged', 'oxide an out vehicle (numeric id)')
missing, missingWhy = veh.TakeOutOfGarage('AB1234', 'NOPE')
check(missing == false and missingWhy == 'not_found', 'oxide unknown plate')
check(veh.ReturnToGarage('OX1') == true and garage.OX1.state == 1, 'oxide ReturnToGarage from out')
check(veh.ReturnToGarage('OX1') == false, 'oxide ReturnToGarage refuses a garaged vehicle')
check(veh.RegisterVehicle('AB1234', 'sultan', 'OX9', { color1 = 2 }, 'car') == true, 'oxide RegisterVehicle through the state id')
check(garage.OX9.char_id == 11 and type(garage.OX9.props) == 'string', 'oxide RegisterVehicle stores table props as JSON text')
check(garage.OX9.state == 0, 'oxide RegisterVehicle leaves the new car out, as the caller spawns it')
check(veh.RegisterVehicle(11, 'blista', 'OX8', nil, 'car') == true and garage.OX8.props == nil, 'oxide RegisterVehicle without props')
-- Callers pass a FiveM vehicle type (a dealership's 'automobile'); oxide-vehicles files garage types,
-- and its four-letter column cut 'automobile' to 'auto', which no garage would park.
local typed = {
    { 'automobile', 'car' }, { 'bike', 'car' }, { 'quadbike', 'car' }, { 'amphibious_automobile', 'car' },
    { 'boat', 'sea' }, { 'submarine', 'sea' }, { 'heli', 'air' }, { 'plane', 'air' }, { 'blimp', 'air' },
    { 'trailer', 'rig' }, { 'train', 'rig' }, { 'AUTOMOBILE', 'car' },
    { 'car', 'car' }, { 'sea', 'sea' }, { 'air', 'air' }, { 'rig', 'rig' }, { nil, 'car' }, { 'hovercraft', 'car' },
}
for i, case in ipairs(typed) do
    local plate = 'OXT' .. i
    check(veh.RegisterVehicle(11, 'sheava', plate, nil, case[1]) == true and garage[plate].vehicle_type == case[2],
        ('oxide RegisterVehicle files %s as %s'):format(tostring(case[1]), case[2]))
end

-- Installed but stopped, or an older oxide-vehicles without the exports.
Load({ ['oxide-vehicles'] = 'stopped' }, { OX_FILE })
check(olink.vehicles.CanTakeOutOfGarage() == false, 'oxide stopped')
none, noneWhy = olink.vehicles.TakeOutOfGarage('AB1234', 'OX1')
check(none == false and noneWhy == 'unsupported' and garage.OX1.state == 1, 'oxide stopped: unsupported')
EXPORTS['oxide-vehicles'] = { GetVehicleOwner = EXPORTS['oxide-vehicles'].GetVehicleOwner }
Load({ ['oxide-vehicles'] = 'started' }, { OX_FILE })
none, noneWhy = olink.vehicles.TakeOutOfGarage('AB1234', 'OX1')
check(none == false and noneWhy == 'unsupported', 'oxide without the export: unsupported')
check(olink.vehicles.ReturnToGarage('OX1') == false, 'oxide without the export: no return')

print = rawprint
print(('vehicles-garage: %d checks passed (stubs, Qbox, QBCore, ESX, oxide-vehicles)'):format(checks))
