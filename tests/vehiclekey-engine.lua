-- vehiclekey.SetEngineOn (core/defaults_client.lua, modules/vehiclekey/oxide-vehicles/client.lua): a
-- resource with its own hotwire starts the car's engine through the key resource. Key resources that
-- keep no engine state (qbx_vehiclekeys and the rest, or none) get the game's own switch;
-- oxide-vehicles holds the engine off every frame, so its adapter asks its SetEngineOn export, which
-- refuses a player without the key. With oxide-vehicles stopped, the game's switch again.
-- Run from the o-link folder: lua tests/vehiclekey-engine.lua
local realPrint = print
local passed, failed = 0, 0
local function check(name, ok)
    if ok then passed = passed + 1 else failed = failed + 1; realPrint('FAIL ' .. name) end
end

local CAR = 20
local started = {}
local switched = {}   -- every SetVehicleEngineOn call: { vehicle, on }
local exportCalls = {}
local exportAnswer = false

Config = { Debug = false, Overrides = {} }
IsDuplicityVersion = function() return false end
GetResourceState = function(name) return started[name] or 'missing' end
DoesEntityExist = function(vehicle) return vehicle == CAR end
SetVehicleEngineOn = function(vehicle, on) switched[#switched + 1] = { vehicle = vehicle, on = on } end
-- o-link's startup and missing-function warnings.
print = function() end

local oxideVehicles = {}
function oxideVehicles:SetEngineOn(vehicle, on)
    exportCalls[#exportCalls + 1] = { vehicle = vehicle, on = on }
    return exportAnswer
end
exports = setmetatable({ ['oxide-vehicles'] = oxideVehicles }, { __call = function() end })

-- A fresh o-link with the given resources started, loading the vehiclekey files in glob order.
local function boot(resources, adapters)
    started = resources
    switched, exportCalls = {}, {}
    dofile('core/shared.lua')
    dofile('core/defaults_client.lua')
    for _, path in ipairs(adapters) do dofile(path) end
    dofile('modules/vehiclekey/client.lua')
    return olink.vehiclekey
end

local function setEngine(keys, vehicle, on)
    if type(keys.SetEngineOn) ~= 'function' then return nil end
    return keys.SetEngineOn(vehicle, on)
end

-- qbx_vehiclekeys: no engine state of its own, the game's switch.
local keys = boot({ qbx_vehiclekeys = 'started' }, {
    'modules/vehiclekey/_default/client.lua',
    'modules/vehiclekey/qbx_vehiclekeys/client.lua',
})
check('qbx_vehiclekeys is the provider', keys.GetResourceName() == 'qbx_vehiclekeys')
check('SetEngineOn is supported on qbx_vehiclekeys', olink.supports('vehiclekey.SetEngineOn'))
check('a start is set', setEngine(keys, CAR, true) == true)
check('through the game\'s own switch', #switched == 1 and switched[1].vehicle == CAR and switched[1].on == true)
check('a stop too', setEngine(keys, CAR, false) == true and #switched == 2 and switched[2].on == false)
check('a car that does not exist is refused', setEngine(keys, 99, true) == false and #switched == 2)

-- No key resource at all: the same switch.
keys = boot({}, { 'modules/vehiclekey/_default/client.lua' })
check('with no key resource SetEngineOn is supported', olink.supports('vehiclekey.SetEngineOn'))
check('and starts the engine with the game\'s switch', setEngine(keys, CAR, true) == true and #switched == 1 and switched[1].on == true)

-- oxide-vehicles: its export decides, the game's switch is never touched from here.
keys = boot({ ['oxide-vehicles'] = 'started' }, {
    'modules/vehiclekey/_default/client.lua',
    'modules/vehiclekey/oxide-vehicles/client.lua',
    'modules/vehiclekey/qbx_vehiclekeys/client.lua',
})
check('oxide-vehicles is the provider', keys.GetResourceName() == 'oxide-vehicles')
exportAnswer = false
check('a refused start (no key yet) says false', setEngine(keys, CAR, true) == false)
check('the start went to the oxide-vehicles export', #exportCalls == 1 and exportCalls[1].vehicle == CAR and exportCalls[1].on == true)
exportAnswer = true
check('an accepted start says true', setEngine(keys, CAR, true) == true and #exportCalls == 2)
check('a stop goes to the export as false', setEngine(keys, CAR, false) == true and exportCalls[3].on == false)
check('the game\'s switch was never used', #switched == 0)

-- oxide-vehicles installed but stopped: nothing holds the engine, the game's switch.
started['oxide-vehicles'] = 'stopped'
check('with oxide-vehicles stopped the start is set', setEngine(keys, CAR, true) == true)
check('through the game\'s switch, not the export', #switched == 1 and switched[1].on == true and #exportCalls == 3)

print = realPrint
print(('vehiclekey-engine: %d passed, %d failed'):format(passed, failed))
if failed > 0 then os.exit(1) end
