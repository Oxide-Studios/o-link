-- olink.logger.SafeCall on every logger adapter and the fallback stubs, server and client. A function
-- passed through o-link's exports arrives as a callable table (a funcref) that errors when indexed;
-- SafeCall must run it, return its value, capture its error, and refuse a value it cannot call.
-- Such a function that fails reaches the handler as nil, so the captured message names the resource.
-- Run from the o-link folder: lua tests/logger-safecall.lua
local rawprint = print
local passed, failed = 0, 0
local function check(name, ok)
    if ok then passed = passed + 1 else failed = failed + 1; rawprint('FAIL ' .. name) end
end

local output = {}
local states = {}
local captured = {}

Config = { Debug = false, Overrides = {} }
GetResourceState = function(name) return states[name] or 'missing' end
GetCurrentResourceName = function() return 'o-link' end
local invoking = nil
GetInvokingResource = function() return invoking end
AddEventHandler = function() end
RegisterNetEvent = function() end
print = function(...) output[#output + 1] = table.concat({ ... }, ' ') end
json = {
    encode = function(value)
        if type(value) == 'table' and value.traceback then return 'traceback=' .. tostring(value.traceback) end
        return tostring(value)
    end,
}

local loggerExports = {
    CaptureError = function(_, resource, message, traceback, source)
        captured[#captured + 1] = { resource = resource, message = message, traceback = traceback, source = source }
    end,
}
exports = setmetatable({}, {
    __call = function() end,
    __index = function(_, resource)
        if resource == 'oxide-logger' then return loggerExports end
        error(('No such export resource %s'):format(resource))
    end,
})

local MARKER = 'SAFECALL_TEST_MARKER_7f3a'

local function fallback(resource)
    return ("A function passed to SafeCall from %s failed. Its error is in that resource's own console (F8 on the client)."):format(resource)
end

local function funcref(fn)
    return setmetatable({}, {
        __call = function(_, ...) return fn(...) end,
        __index = function() error('Cannot index a funcref', 2) end,
    })
end

local function load(side, files)
    IsDuplicityVersion = function() return side == 'server' end
    olink = nil
    dofile('core/shared.lua')
    for _, file in ipairs(files) do dofile(file) end
    output, captured = {}, {}
    return olink.logger
end

local function anyLine(lines, ...)
    local needles = { ... }
    for _, line in ipairs(lines) do
        local all = true
        for _, needle in ipairs(needles) do
            if not line:find(needle, 1, true) then all = false break end
        end
        if all then return true end
    end
    return false
end

local function refusesNonCallables(label, logger)
    local ran = false
    local plain = setmetatable({}, { __index = function() ran = true end })
    check(label .. ': a table without __call returns nil', logger.SafeCall(plain, 'test-res') == nil)
    check(label .. ': and nothing ran', ran == false)
    check(label .. ': nil returns nil', logger.SafeCall(nil, 'test-res') == nil)
    check(label .. ': a string returns nil', logger.SafeCall('print', 'test-res') == nil)
    check(label .. ': a number returns nil', logger.SafeCall(42, 'test-res') == nil)
    check(label .. ': an empty table returns nil', logger.SafeCall({}, 'test-res') == nil)
end

local function returnsValues(label, logger)
    check(label .. ': a callable table returns its value', logger.SafeCall(funcref(function() return 'from-other-resource' end), 'test-res') == 'from-other-resource')
    check(label .. ': a plain function still works', logger.SafeCall(function() return 7 end, 'test-res') == 7)
end

local function erroring()
    return funcref(function() error(MARKER .. ' boom') end)
end

-- A function from another resource that fails: FiveM raises error() with no value in the caller.
-- It also moves the invoking resource while it runs, so a name read inside the handler would be wrong.
local function failingWithoutMessage()
    return funcref(function()
        invoking = 'resource-inside-the-call'
        error()
    end)
end

local function hasLine(lines, wanted)
    for _, line in ipairs(lines) do
        if line == wanted then return true end
    end
    return false
end

-- Helper

load('server', {})
check('helper: a function is callable', olink._isCallable(function() end) == true)
check('helper: a funcref table is callable', olink._isCallable(funcref(function() end)) == true)
check('helper: a table without __call is not', olink._isCallable(setmetatable({}, {})) == false)
check('helper: nil, strings and numbers are not', not olink._isCallable(nil) and not olink._isCallable('x') and not olink._isCallable(1))
check('helper: a protected metatable is not read as callable', olink._isCallable(setmetatable({}, { __metatable = 'locked' })) == false)
check('helper: a string error is kept as it is', olink._safeCallMessage('boom', 'res') == 'boom')
check('helper: a non-string error is turned into text as before', olink._safeCallMessage(42, 'res') == '42')
check('helper: a nil error names the resource', olink._safeCallMessage(nil, 'res') == fallback('res'))
invoking = 'caller-res'
check('helper: a given resource wins over the caller', olink._safeCallResource('res') == 'res')
check('helper: no resource falls back to the caller', olink._safeCallResource(nil) == 'caller-res' and olink._safeCallResource('') == 'caller-res')
invoking = nil
check('helper: no resource and no caller is unknown', olink._safeCallResource(nil) == 'unknown')

-- ox_lib adapter

for _, side in ipairs({ 'server', 'client' }) do
    states = { ox_lib = 'started' }
    local label = 'ox_lib ' .. side
    local logger = load(side, { 'core/defaults_' .. side .. '.lua', 'modules/logger/ox_lib/' .. side .. '.lua' })
    check(label .. ': adapter registered', logger.GetResourceName() == 'ox_lib')
    returnsValues(label, logger)

    output = {}
    check(label .. ': an erroring callable returns nil', logger.SafeCall(erroring(), 'test-res', 'cat') == nil)
    check(label .. ': the error is printed with resource, category and message', anyLine(output, '[ERROR][test-res][cat]', MARKER))
    check(label .. ': the traceback is printed', anyLine(output, 'traceback=', MARKER, 'stack traceback'))

    output = {}
    logger.SafeCall(funcref(function() error(MARKER .. ' exact', 0) end), 'test-res', 'cat')
    check(label .. ': a string error message is unchanged', hasLine(output, '^1[ERROR][test-res][cat] ' .. MARKER .. ' exact^7'))

    output = {}
    invoking = 'caller-res'
    check(label .. ': nil error returns nil', logger.SafeCall(failingWithoutMessage(), 'test-res', 'cat') == nil)
    check(label .. ': nil error names the given resource', hasLine(output, '^1[ERROR][test-res][cat] ' .. fallback('test-res') .. '^7'))
    check(label .. ': nil error keeps the traceback as it was', anyLine(output, 'traceback=nil\nstack traceback'))

    output = {}
    invoking = 'caller-res'
    logger.SafeCall(failingWithoutMessage())
    check(label .. ': without a resource, nil error names the resource that called SafeCall', hasLine(output, '^1[ERROR][unknown][error] ' .. fallback('caller-res') .. '^7'))

    output = {}
    invoking = nil
    logger.SafeCall(failingWithoutMessage(), '')
    check(label .. ': with no resource and no caller, nil error names unknown', anyLine(output, fallback('unknown')))

    output = {}
    refusesNonCallables(label, logger)
    check(label .. ': nothing was logged for non-callables', #output == 0)
end

-- oxide-logger adapter, started and in its boot fallback

for _, side in ipairs({ 'server', 'client' }) do
    states = { ox_lib = 'started', ['oxide-logger'] = 'started' }
    local label = 'oxide-logger ' .. side
    local logger = load(side, {
        'core/defaults_' .. side .. '.lua',
        'modules/logger/ox_lib/' .. side .. '.lua',
        'modules/logger/oxide-logger/' .. side .. '.lua',
    })
    check(label .. ': adapter registered', logger.GetResourceName() == 'oxide-logger')
    returnsValues(label, logger)

    captured = {}
    check(label .. ': an erroring callable returns nil', logger.SafeCall(erroring(), 'test-res', 'cat') == nil)
    local entry = captured[1]
    check(label .. ': the error reaches CaptureError once', #captured == 1)
    check(label .. ': under the calling resource', entry and entry.resource == 'test-res')
    check(label .. ': with its message', entry and tostring(entry.message):find(MARKER, 1, true) ~= nil)
    check(label .. ': and a traceback', entry and tostring(entry.traceback):find('stack traceback', 1, true) ~= nil
        and tostring(entry.traceback):find(MARKER, 1, true) ~= nil)

    captured = {}
    logger.SafeCall(funcref(function() error(MARKER .. ' exact', 0) end), 'test-res')
    check(label .. ': a string error message is unchanged', captured[1] and captured[1].message == MARKER .. ' exact')

    captured = {}
    invoking = 'caller-res'
    check(label .. ': nil error returns nil', logger.SafeCall(failingWithoutMessage(), 'test-res', 'cat') == nil)
    entry = captured[1]
    check(label .. ': nil error names the given resource', entry and entry.resource == 'test-res' and entry.message == fallback('test-res'))
    check(label .. ': nil error keeps the traceback as it was', entry and tostring(entry.traceback):sub(1, 20) == 'nil\nstack traceback:')

    captured = {}
    invoking = 'caller-res'
    logger.SafeCall(failingWithoutMessage())
    entry = captured[1]
    check(label .. ': without a resource, nil error names the resource that called SafeCall', entry and entry.resource == 'unknown' and entry.message == fallback('caller-res'))

    captured = {}
    invoking = nil
    logger.SafeCall(failingWithoutMessage())
    check(label .. ': with no resource and no caller, nil error names unknown', captured[1] and captured[1].message == fallback('unknown'))

    captured = {}
    refusesNonCallables(label, logger)
    check(label .. ': nothing was captured for non-callables', #captured == 0)

    states['oxide-logger'] = 'stopped'
    label = label .. ' boot fallback'
    returnsValues(label, logger)
    captured = {}
    check(label .. ': an erroring callable returns nil', logger.SafeCall(erroring(), 'test-res') == nil)
    check(label .. ': and does not call the stopped logger', #captured == 0)
    invoking = 'caller-res'
    check(label .. ': nil error returns nil', logger.SafeCall(failingWithoutMessage(), 'test-res') == nil)
    check(label .. ': and stays silent', #captured == 0)
    refusesNonCallables(label, logger)
end

-- Fallback stubs, no logger adapter loaded

for _, side in ipairs({ 'server', 'client' }) do
    states = {}
    local label = 'stub ' .. side
    local logger = load(side, { 'core/defaults_' .. side .. '.lua' })
    returnsValues(label, logger)
    check(label .. ': an erroring callable returns nil', logger.SafeCall(erroring(), 'test-res') == nil)
    refusesNonCallables(label, logger)
end

rawprint(('logger SafeCall: %d passed, %d failed'):format(passed, failed))
if failed > 0 then os.exit(1) end
