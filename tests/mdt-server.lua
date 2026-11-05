-- Isolated tests for the server mdt namespace and dispatch.UpdateAlert: the stubs and the `_default`
-- fallback with no police resource, the oxide-police adapter before and after it starts (reasons
-- passed through, an older oxide-police without the exports, a raising export), the override,
-- and the oxide-dispatch UpdateAlert wrapper next to the dispatch `_default`.
-- Run from [oxide]: bash oxide-phone/tests/lua.sh o-link tests/mdt-server.lua
local rawprint = print
local output, states, handlers, events = {}, {}, {}, {}

Config = { Debug = false, Overrides = {} }
IsDuplicityVersion = function() return true end
GetResourceState = function(name) return states[name] or 'missing' end
GetGameTimer = function() return 0 end
GetPlayers = function() return {} end
RegisterNetEvent = function(name, fn) handlers[name] = fn end
AddEventHandler = function(name, fn) events[name] = fn end
print = function(...) output[#output + 1] = table.concat({ ... }, ' ') end

-- A resource's export proxy: method calls (`res:Fn(...)`), and a lookup of a missing export raises
-- the way FiveM's does, before any pcall around the call itself could see it.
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

local function Load(scenario, files)
    states, handlers, events, output = scenario or {}, {}, {}, {}
    dofile('core/shared.lua')
    dofile('core/defaults_server.lua')
    for _, file in ipairs(files or {}) do dofile(file) end
end

local MDT_FILES = { 'modules/mdt/_default/server.lua', 'modules/mdt/oxide-police/server.lua' }

local function Warned(fn)
    for _, line in ipairs(output) do
        if line:find('olink.mdt.' .. fn .. '()', 1, true) then return true end
    end
    return false
end

-- Wiring: the manifest loads the folder and the diag tags oxide-police as the mdt provider.
local handle = assert(io.open('fxmanifest.lua', 'r'))
local manifest = handle:read('a')
handle:close()
assert(manifest:find("'modules/mdt/**/server.lua'", 1, true), 'fxmanifest loads modules/mdt')
dofile('core/known_providers.lua')
assert(OxideKnownProviders['oxide-police'] == 'mdt', 'known_providers tags oxide-police')

-- Stubs only (an o-link without the mdt folder loaded): callable, falsy, warn once.
Load()
assert(olink.mdt.GetResourceName() == 'none', 'stub name')
assert(olink.mdt.AddFingerprint(1, { x = 0, y = 0, z = 0 }) == false, 'stub AddFingerprint')
assert(olink.mdt.CreateCase({ title = 'T', narrative = 'N' }) == false, 'stub CreateCase')
assert(olink.mdt.AddCaseEntry('LSPD-2026-0001', 'x') == false, 'stub AddCaseEntry')
assert(olink.mdt.AddCaseEvidence('LSPD-2026-0001', { kind = 'note', label = 'x' }) == false, 'stub AddCaseEvidence')
assert(Warned('CreateCase'), 'a stub call warns')
assert(olink.dispatch.UpdateAlert(1, { coords = { x = 1, y = 2, z = 3 } }) == false, 'dispatch UpdateAlert stub')

-- No police resource installed: `_default` owns the namespace and answers false.
Load({}, MDT_FILES)
assert(olink.mdt.GetResourceName() == '_default', '_default owns mdt with no police')
assert(olink.mdt.CreateCase({ title = 'T', narrative = 'N' }) == false, '_default CreateCase')
assert(olink.mdt.AddCaseEntry('X', 'x') == false and olink.mdt.AddCaseEvidence('X', {}) == false, '_default writes')
assert(olink.mdt.AddFingerprint(1) == false, '_default AddFingerprint')

-- oxide-police installed, still starting at o-link load (it depends on o-link).
EXPORTS['oxide-police'] = {}
Load({ ['oxide-police'] = 'starting' }, MDT_FILES)
assert(olink.mdt.GetResourceName() == 'oxide-police', 'installed oxide-police owns mdt, not _default')
local number, reason = olink.mdt.CreateCase({ title = 'T', narrative = 'N' })
assert(number == false and reason == 'unavailable', 'not started yet: unavailable')
assert(olink.mdt.AddFingerprint(1) == false, 'not started: no print')

-- Started, but an older oxide-police without the system case exports.
states['oxide-police'] = 'started'
number, reason = olink.mdt.CreateCase({ title = 'T', narrative = 'N' })
assert(number == false and reason == 'unavailable', 'missing export: unavailable, nothing raised')
local ok
ok, reason = olink.mdt.AddCaseEntry('LSPD-2026-0001', 'x')
assert(ok == false and reason == 'unavailable', 'missing entry export')
local id
id, reason = olink.mdt.AddCaseEvidence('LSPD-2026-0001', { kind = 'note', label = 'x' })
assert(id == false and reason == 'unavailable', 'missing evidence export')

-- A current oxide-police.
local calls = {}
EXPORTS['oxide-police'] = {
    CreateFingerprintDrop = function(src, coords, metadata)
        calls.print = { src = src, coords = coords, metadata = metadata }
        if src == 99 then return nil end
        return '48213377'
    end,
    CreateSystemCase = function(data)
        calls.case = data
        if data.department == 'sast' then return false, 'unknown_department' end
        return 'LSPD-2026-0007'
    end,
    AddSystemCaseEntry = function(caseNumber, content, author)
        calls.entry = { caseNumber = caseNumber, content = content, author = author }
        if caseNumber == 'NOPE' then return false, 'case_not_found' end
        return true
    end,
    AddSystemCaseEvidence = function(caseNumber, evidence)
        calls.evidence = { caseNumber = caseNumber, evidence = evidence }
        if evidence.kind == 'blood' then return false, 'invalid_kind' end
        if evidence.kind == 'boom' then error('database gone') end
        return 12
    end,
}

local evidenceId = olink.mdt.AddFingerprint(4, { x = 1, y = 2, z = 3 }, { case = 'LSPD-2026-0007', scene = 'Fleeca' })
assert(evidenceId == '48213377', 'fingerprint id passed through')
assert(calls.print.src == 4 and calls.print.coords.x == 1 and calls.print.metadata.scene == 'Fleeca', 'arguments reach police')
assert(olink.mdt.AddFingerprint(99) == false, 'a refused print is false, never nil')

number, reason = olink.mdt.CreateCase({ title = 'Fleeca robbery', narrative = 'Alarm', author = 'Fleeca Security' })
assert(number == 'LSPD-2026-0007' and reason == nil, 'case number passed through')
assert(calls.case.title == 'Fleeca robbery' and calls.case.author == 'Fleeca Security', 'case data reaches police')
number, reason = olink.mdt.CreateCase({ title = 'T', narrative = 'N', department = 'sast' })
assert(number == false and reason == 'unknown_department', 'refusal reason passed through')

ok, reason = olink.mdt.AddCaseEntry('LSPD-2026-0007', 'Gunfire', 'Fleeca Security')
assert(ok == true and reason == nil, 'entry')
assert(calls.entry.author == 'Fleeca Security' and calls.entry.content == 'Gunfire', 'entry arguments')
ok, reason = olink.mdt.AddCaseEntry('NOPE', 'x')
assert(ok == false and reason == 'case_not_found', 'entry refusal')

id, reason = olink.mdt.AddCaseEvidence('LSPD-2026-0007', { kind = 'cctv', label = 'Lobby', data = { masked = true } })
assert(id == 12 and reason == nil, 'evidence id')
assert(calls.evidence.evidence.data.masked == true, 'evidence data reaches police')
id, reason = olink.mdt.AddCaseEvidence('LSPD-2026-0007', { kind = 'blood', label = 'x' })
assert(id == false and reason == 'invalid_kind', 'evidence refusal')
id, reason = olink.mdt.AddCaseEvidence('LSPD-2026-0007', { kind = 'boom', label = 'x' })
assert(id == false and reason == 'unavailable', 'an error inside police stays inside the pcall')

-- Police stopped at runtime.
states['oxide-police'] = 'stopped'
assert(olink.mdt.CreateCase({ title = 'T', narrative = 'N' }) == false, 'stopped police: no case')

-- Overrides.
Config.Overrides = { Mdt = '_default' }
Load({ ['oxide-police'] = 'started' }, MDT_FILES)
assert(olink.mdt.GetResourceName() == '_default', 'the override forces _default over oxide-police')
assert(olink.mdt.CreateCase({ title = 'T', narrative = 'N' }) == false, 'forced _default answers false')
Config.Overrides = {}

-- dispatch.UpdateAlert through oxide-dispatch, with the dispatch `_default` loaded first.
local DISPATCH_FILES = { 'modules/dispatch/_default/server.lua', 'modules/dispatch/oxide-dispatch/server.lua' }
EXPORTS['oxide-dispatch'] = {}
Load({ ['oxide-dispatch'] = 'starting' }, DISPATCH_FILES)
assert(olink.dispatch.GetResourceName() == 'oxide-dispatch', 'oxide-dispatch owns dispatch')
ok, reason = olink.dispatch.UpdateAlert(5, { coords = { x = 1, y = 2, z = 3 } })
assert(ok == false and reason == 'unavailable', 'not started: unavailable')
states['oxide-dispatch'] = 'started'
ok, reason = olink.dispatch.UpdateAlert(5, { coords = { x = 1, y = 2, z = 3 } })
assert(ok == false and reason == 'unavailable', 'an older oxide-dispatch without UpdateAlert: unavailable')

local moved
EXPORTS['oxide-dispatch'].UpdateAlert = function(alertId, fields)
    if alertId ~= 5 then return false, 'not_found' end
    moved = fields.coords
    return true, { 'coords' }
end
local applied
ok, applied = olink.dispatch.UpdateAlert(5, { coords = { x = 7, y = 8, z = 9 } })
assert(ok == true and applied[1] == 'coords' and moved.x == 7, 'UpdateAlert passes through')
ok, reason = olink.dispatch.UpdateAlert(6, { coords = { x = 7, y = 8, z = 9 } })
assert(ok == false and reason == 'not_found', 'UpdateAlert refusal passes through')

-- No dedicated dispatch: `_default` alerts but cannot move an alert.
Load({}, DISPATCH_FILES)
assert(olink.dispatch.GetResourceName() ~= 'oxide-dispatch', 'no oxide-dispatch')
assert(olink.dispatch.UpdateAlert(1, { coords = { x = 1, y = 2, z = 3 } }) == false, '_default dispatch has no UpdateAlert')

print = rawprint
print('mdt server passed: stubs, _default, oxide-police adapter states and reasons, override, dispatch UpdateAlert.')
