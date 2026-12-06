-- Server framework IsAdmin non-admin dev test mode in o-link/modules/framework/server.lua.
-- Run from [oxide]: bash oxide-phone/tests/lua.sh o-link tests/dev_non_admin.lua

local failures, checks = 0, 0
local function check(name, ok)
    checks = checks + 1
    if not ok then
        failures = failures + 1
        print('FAIL ' .. name)
    end
end

local convar = 'false'
local playerBags = {}
local baseCalls = 0
local adminSet = { [1] = true, [2] = false }

Config = { Debug = false, Overrides = {} }
IsDuplicityVersion = function() return true end
GetConvar = function(name, fallback)
    if name == 'oxide_dev' then return convar end
    return fallback
end
GetResourceState = function() return 'missing' end
exports = setmetatable({}, { __call = function() end })

-- FiveM exposes Player as a callable table whose .state holds state bag values.
Player = setmetatable({}, {
    __call = function(_, src)
        return { state = playerBags[src] or {} }
    end,
})

dofile('core/shared.lua')
dofile('core/defaults_server.lua')

olink._register('framework', {
    GetName = function() return 'test-fw' end,
    IsAdmin = function(src)
        baseCalls = baseCalls + 1
        return adminSet[tonumber(src)] == true
    end,
}, 'test-fw')

dofile('modules/framework/server.lua')

-- 1. oxide_dev == false: state bag set true must NOT affect IsAdmin
convar = 'false'
playerBags[1] = { oxide_dev_non_admin = true }
check('oxide_dev false keeps admin true even with state bag set', olink.framework.IsAdmin(1) == true)
check('oxide_dev false keeps non-admin false', olink.framework.IsAdmin(2) == false)

-- 2. oxide_dev == true + state bag true: returns false
convar = 'true'
playerBags[1] = { oxide_dev_non_admin = true }
local callsBefore = baseCalls
check('oxide_dev true + state bag true returns false for admin', olink.framework.IsAdmin(1) == false)
check('oxide_dev true + state bag true also handles string source id', olink.framework.IsAdmin('1') == false)
check('oxide_dev true + state bag true short-circuits before adapter IsAdmin', baseCalls == callsBefore)

-- 3. oxide_dev == true + state bag false or nil: delegates to original adapter
playerBags[1] = { oxide_dev_non_admin = false }
check('oxide_dev true + state bag false keeps admin true', olink.framework.IsAdmin(1) == true)

playerBags[1] = {}
check('oxide_dev true + state bag nil keeps admin true', olink.framework.IsAdmin(1) == true)

playerBags[2] = {}
check('oxide_dev true + state bag nil keeps non-admin false', olink.framework.IsAdmin(2) == false)

-- 4. Non-player sources (0, nil) delegate directly to adapter
check('src 0 delegates to adapter even with oxide_dev true', olink.framework.IsAdmin(0) == false)
check('src nil delegates to adapter even with oxide_dev true', olink.framework.IsAdmin(nil) == false)

-- 5. Double-load guard does not double wrap IsAdmin
local wrappedFn = olink.framework.IsAdmin
olink._frameworkHelpersLoaded = nil
dofile('modules/framework/server.lua')
check('reloading framework/server.lua does not double-wrap IsAdmin', olink.framework.IsAdmin == wrappedFn)

print(('%d checks, %d failed'):format(checks, failures))
if failures > 0 then error(('%d dev_non_admin checks failed'):format(failures)) end
