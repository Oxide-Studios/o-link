-- olink.vehicles flag sources: RegisterFlagSource / UnregisterFlagSource / GetFlags, with no vehicles
-- provider loaded. Sources register per calling resource, answer in registration order, a failing
-- or malformed source is skipped, flags are trimmed and capped, and a stopped resource's source goes.
-- Run from the o-link folder: lua tests/vehicles-flags.lua
local rawprint = print
local passed, failed = 0, 0
local function check(name, ok)
    if ok then passed = passed + 1 else failed = failed + 1; rawprint('FAIL ' .. name) end
end

Config = { Debug = false, Overrides = {} }
IsDuplicityVersion = function() return true end
GetResourceState = function() return 'missing' end
GetCurrentResourceName = function() return 'o-link' end
local invoking = nil
GetInvokingResource = function() return invoking end
local handlers = {}
AddEventHandler = function(name, fn) handlers[name] = handlers[name] or {}; table.insert(handlers[name], fn) end
RegisterNetEvent = function() end
print = function() end
exports = setmetatable({}, { __call = function() end })

dofile('core/shared.lua')
dofile('core/defaults_server.lua')

check('the stub answers no flags before the generic module loads', #olink.vehicles.GetFlags('ABC123') == 0)

dofile('modules/vehicles/server.lua')
local vehicles = olink.vehicles

check('no source: no flags', #vehicles.GetFlags('ABC123') == 0)
check('a function is required', vehicles.RegisterFlagSource('nope') == false)

local seen = {}
invoking = 'oxide-boosting'
check('a resource registers a source', vehicles.RegisterFlagSource(function(plate, ctx)
    seen[#seen + 1] = { plate = plate, ctx = ctx }
    if plate == 'HOT123' then
        return {
            { type = 'plate_stolen', label = '  Plate reported stolen from a Sultan  ', severity = 'danger', plate = ' abc ' },
            { type = 'bad', label = '' },
            { label = 'no type' },
            'not a table',
            { type = 'vin_scratched', label = 'VIN scratched', severity = 'odd' },
        }
    end
    return {}
end) == true)

invoking = 'other-resource'
vehicles.RegisterFlagSource(function(plate)
    local out = {}
    for i = 1, 14 do out[i] = { type = 'note', label = 'note ' .. i, severity = 'info' } end
    return plate == 'HOT123' and out or {}
end)
invoking = 'broken-resource'
vehicles.RegisterFlagSource(function() error('database down') end)
invoking = 'police'

local flags = vehicles.GetFlags('  hot123 ', { check = 'vin', netId = '42', src = 7, extra = 'dropped' })
check('the plate is trimmed and upper case for every source', seen[#seen].plate == 'HOT123')
check('the context is passed through, cleaned', seen[#seen].ctx.check == 'vin' and seen[#seen].ctx.netId == 42
    and seen[#seen].ctx.src == 7 and seen[#seen].ctx.extra == nil)
check('flags come in registration order, the first source first', flags[1].source == 'oxide-boosting' and flags[1].type == 'plate_stolen')
check('a label is trimmed', flags[1].label == 'Plate reported stolen from a Sultan')
check('a related plate is normalised', flags[1].plate == 'ABC')
check('entries with no type or label are skipped', flags[2].type == 'vin_scratched')
check('an unknown severity reads as a warning', flags[2].severity == 'warning')
local notes = 0
for _, f in ipairs(flags) do if f.source == 'other-resource' then notes = notes + 1 end end
check('one source gives at most ten flags', notes == 10)
check('a failing source is skipped, the others still answer', #flags == 12)

check('an unknown check reads as a search', (function()
    vehicles.GetFlags('HOT123', { check = 'weird' })
    return seen[#seen].ctx.check == 'search'
end)())
check('an empty or overlong plate asks nobody', (function()
    local before = #seen
    vehicles.GetFlags('   ')
    vehicles.GetFlags(string.rep('A', 20))
    return #seen == before and #vehicles.GetFlags(nil) == 0
end)())
check('a VIN check on a car showing no plate asks with an empty plate', (function()
    local before = #seen
    vehicles.GetFlags('        ', { check = 'vin', netId = 77 })
    local last = seen[#seen]
    return #seen == before + 1 and last.plate == '' and last.ctx.netId == 77 and last.ctx.check == 'vin'
end)())
check('a VIN check at a car with a 17-character value answers no flags and asks nobody', (function()
    local before = #seen
    local flags = vehicles.GetFlags(string.rep('V', 17), { check = 'vin', netId = 77 })
    return #seen == before and type(flags) == 'table' and next(flags) == nil
end)())
check('a plate check at a car with a 17-character value answers no flags and asks nobody', (function()
    local before = #seen
    local flags = vehicles.GetFlags(string.rep('P', 17), { check = 'plate', netId = 77 })
    return #seen == before and type(flags) == 'table' and next(flags) == nil
end)())
check('a plate check or search with no plate, or a VIN check with no car, asks nobody', (function()
    local before = #seen
    vehicles.GetFlags('', { check = 'plate', netId = 77 })
    vehicles.GetFlags('', { check = 'search' })
    vehicles.GetFlags('', { check = 'vin' })
    return #seen == before
end)())

invoking = 'oxide-boosting'
vehicles.RegisterFlagSource(function() return { { type = 'replaced', label = 'replaced' } } end)
flags = vehicles.GetFlags('HOT123')
check('registering again replaces the source and keeps its place', flags[1].type == 'replaced')

for _, fn in ipairs(handlers.onResourceStop or {}) do fn('other-resource') end
flags = vehicles.GetFlags('HOT123')
check('a stopped resource\'s source is dropped', #flags == 1 and flags[1].source == 'oxide-boosting')
for _, fn in ipairs(handlers.onResourceStop or {}) do fn('o-link') end
check('o-link stopping itself keeps the sources', #vehicles.GetFlags('HOT123') == 1)

invoking = 'oxide-boosting'
check('a resource drops its own source', vehicles.UnregisterFlagSource() == true and vehicles.UnregisterFlagSource() == false)
check('and its flags go', #vehicles.GetFlags('HOT123') == 0)

rawprint(('vehicles flags: %d passed, %d failed'):format(passed, failed))
if failed > 0 then os.exit(1) end
