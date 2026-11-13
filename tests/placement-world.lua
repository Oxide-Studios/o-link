-- A small game world for the placement tests: vectors, a coroutine scheduler, an aim ray the test
-- points where it likes, keys it presses, entities it can read back, and every native the placement
-- files touch. Loaded by the placement-*.lua tests with dofile; it runs no checks of its own.
--
-- W.aim = { coords, normal, entity } or nil (the ray finds nothing); W.floor = z under a wall foot.
-- W.press(control, ...) presses for one frame; W.hold[control] = true holds; W.frame(n) runs frames;
-- W.events / W.hints record what the builders sent; W.ents[e] holds each entity's state.

W = {}

local rawprint = print
W.rawprint = rawprint
print = function() end

local vec = {}
vec.__index = vec
vec.__add = function(a, b) return vector3(a.x + b.x, a.y + b.y, a.z + b.z) end
vec.__sub = function(a, b) return vector3(a.x - b.x, a.y - b.y, a.z - b.z) end
vec.__mul = function(a, s)
    if type(a) == 'number' then a, s = s, a end
    return vector3(a.x * s, a.y * s, a.z * s)
end
vec.__div = function(a, s) return vector3(a.x / s, a.y / s, a.z / s) end
vec.__unm = function(a) return vector3(-a.x, -a.y, -a.z) end
vec.__len = function(a) return math.sqrt(a.x * a.x + a.y * a.y + a.z * a.z) end
vec.__eq = function(a, b) return a.x == b.x and a.y == b.y and a.z == b.z end
function vector3(x, y, z) return setmetatable({ x = x + 0.0, y = y + 0.0, z = z + 0.0 }, vec) end

Config = { Debug = false, Overrides = {} }
IsDuplicityVersion = function() return false end
GetResourceState = function() return 'missing' end
GetCurrentResourceName = function() return 'o-link' end
GetInvokingResource = function() return W.invoker end
exports = setmetatable({}, { __call = function() end })
W.invoker = 'oxide-heists'

W.threads = {}
promise = { new = function() return { resolve = function(self, value) self.done, self.value = true, value end } end }
Citizen = { Await = function(p) while not p.done do coroutine.yield() end return p.value end }
CreateThread = function(fn) W.threads[#W.threads + 1] = coroutine.create(fn) end
Wait = function() coroutine.yield() end

W.now = 1000
GetGameTimer = function() return W.now end
GetFrameTime = function() return 1.0 / 60.0 end

W.locale = {}
locale = function(key, ...)
    local fmt = W.locale[key] or key
    if select('#', ...) > 0 then return fmt .. '|' .. table.concat({ ... }, ',') end
    return fmt
end
GetResourceKvpString = function() return nil end
RegisterCommand = function() end
RegisterNUICallback = function() end
W.handlers = {}
AddEventHandler = function(name, fn) W.handlers[name] = W.handlers[name] or {}; table.insert(W.handlers[name], fn) end
W.events = {}
TriggerEvent = function(name, data)
    W.events[#W.events + 1] = { name = name, data = data }
end
W.hints = {}
SendNUIMessage = function(msg) if msg.action == 'olink:placement:hints' then W.hints[#W.hints + 1] = msg.data end end
SetNuiFocus = function() end
W.nui = false
IsNuiFocused = function() return W.nui end
W.sounds = 0
PlaySoundFrontend = function() W.sounds = W.sounds + 1 end

-- Controls ----------------------------------------------------------------------------------------
W.pressed, W.hold, W.disabled = {}, {}, {}
function W.press(...) for _, c in ipairs({ ... }) do W.pressed[c] = true end end
IsDisabledControlJustPressed = function(_, c) return W.pressed[c] == true end
IsControlJustPressed = function() return false end
IsDisabledControlPressed = function(_, c) return W.pressed[c] == true or W.hold[c] == true end
IsControlPressed = function() return false end
DisableControlAction = function(_, c) W.disabled[c] = true end
DisableAllControlActions = function() W.allDisabled = true end
EnableControlAction = function() end
GetDisabledControlNormal = function(_, c) return (W.mouse and W.mouse[c]) or 0.0 end
DisablePlayerFiring = function() end
PlayerId = function() return 0 end

-- Entities ----------------------------------------------------------------------------------------
W.PLAYER = 1
W.ents = { [W.PLAYER] = { type = 1, coords = vector3(0.0, 0.0, 0.0), heading = 0.0, model = 99 } }
W.nextEntity = 100
W.models = {}   -- [hash] = { min = vector3, max = vector3 }
local function spawn(kind, hash, x, y, z)
    W.nextEntity = W.nextEntity + 1
    W.ents[W.nextEntity] = { type = kind, model = hash, coords = vector3(x, y, z), rot = vector3(0.0, 0.0, 0.0), heading = 0.0, visible = true, alpha = 255 }
    return W.nextEntity
end
W.spawn = spawn
PlayerPedId = function() return W.PLAYER end
joaat = function(s)
    local h = 0
    for i = 1, #s do h = (h * 31 + s:byte(i)) % 4294967296 end
    return h
end
IsModelInCdimage = function() return true end
IsModelValid = function() return true end
RequestModel = function() end
HasModelLoaded = function() return true end
SetModelAsNoLongerNeeded = function() end
CreateObjectNoOffset = function(hash, x, y, z) return spawn(3, hash, x, y, z) end
CreatePed = function(_, hash, x, y, z) return spawn(1, hash, x, y, z) end
CreateVehicle = function(hash, x, y, z) return spawn(2, hash, x, y, z) end
DoesEntityExist = function(e) return W.ents[e] ~= nil end
DeleteEntity = function(e) W.ents[e] = nil end
DeletePed = function(e) W.ents[e] = nil end
GetEntityType = function(e) return W.ents[e] and W.ents[e].type or 0 end
GetEntityModel = function(e) return W.ents[e] and W.ents[e].model or 0 end
IsEntityAPed = function(e) return GetEntityType(e) == 1 end
IsEntityAVehicle = function(e) return GetEntityType(e) == 2 end
GetEntityCoords = function(e) return W.ents[e] and W.ents[e].coords or vector3(0.0, 0.0, 0.0) end
GetEntityRotation = function(e) return W.ents[e] and W.ents[e].rot or vector3(0.0, 0.0, 0.0) end
GetEntityHeading = function(e) return W.ents[e] and W.ents[e].heading or 0.0 end
GetEntityHeightAboveGround = function() return 1.0 end
SetEntityCoords = function(e, x, y, z) if W.ents[e] then W.ents[e].coords = vector3(x, y, z); W.ents[e].setBy = 'coords' end end
SetEntityCoordsNoOffset = function(e, x, y, z) if W.ents[e] then W.ents[e].coords = vector3(x, y, z); W.ents[e].setBy = 'noOffset' end end
SetEntityRotation = function(e, x, y, z) if W.ents[e] then W.ents[e].rot = vector3(x, y, z) end end
SetEntityQuaternion = function(e, x, y, z, w) if W.ents[e] then W.ents[e].quat = { x, y, z, w } end end
SetEntityHeading = function(e, h) if W.ents[e] then W.ents[e].heading = h end end
SetEntityVisible = function(e, v) if W.ents[e] then W.ents[e].visible = v end end
SetEntityAlpha = function(e, a) if W.ents[e] then W.ents[e].alpha = a end end
W.outlines = {}
SetEntityDrawOutline = function(e, on)
    if on and GetEntityType(e) == 1 then error('SetEntityDrawOutline reached a ped') end
    W.outlines[e] = on or nil
end
SetEntityDrawOutlineColor = function(r, g, b, a) W.outlineColor = { r, g, b, a } end
SetEntityDrawOutlineShader = function() end
FreezeEntityPosition = function(e, on) if W.ents[e] then W.ents[e].frozen = on end end
SetEntityCollision = function(e, on) if W.ents[e] then W.ents[e].collision = on end end
SetEntityInvincible = function() end
SetBlockingOfNonTemporaryEvents = function() end
TaskStandStill = function() end
SetVehicleEngineOn = function() end
SetVehicleDoorsLocked = function() end
SetVehicleNumberPlateText = function() end
TaskPlayAnim = function() end
SetLocalPlayerInvisibleLocally = function() W.hiddenLocally = true end
GetModelDimensions = function(hash)
    local m = W.models[hash]
    if not m then return vector3(0.0, 0.0, 0.0), vector3(0.0, 0.0, 0.0) end
    return m.min, m.max
end

-- Camera and rays ---------------------------------------------------------------------------------
W.gameplay = { coords = vector3(0.0, -10.0, 1.5), rot = vector3(0.0, 0.0, 0.0) }
GetGameplayCamCoord = function() return W.gameplay.coords end
GetGameplayCamRot = function() return W.gameplay.rot end
GetFinalRenderedCamCoord = function() return W.gameplay.coords end
W.cams = {}
CreateCam = function() W.cams[#W.cams + 1] = { coords = vector3(0.0, 0.0, 0.0) }; return #W.cams end
SetCamCoord = function(c, x, y, z) W.cams[c].coords = vector3(x, y, z) end
GetCamCoord = function(c) return W.cams[c].coords end
SetCamRot = function(c, x, y, z) W.cams[c].rot = vector3(x, y, z) end
GetCamRot = function(c) return W.cams[c].rot end
SetCamActive = function() end
RenderScriptCams = function(on) W.rendering = on end
DestroyCam = function(c) W.cams[c].destroyed = true end

W.rays = {}
W.aim = nil
StartShapeTestRay = function(x1, y1, z1, x2, y2, z2, flags, ignore)
    W.rays[#W.rays + 1] = { from = vector3(x1, y1, z1), to = vector3(x2, y2, z2), flags = flags, ignore = ignore }
    return 1
end
StartExpensiveSynchronousShapeTestLosProbe = function(x, y, z1, _, _, z2)
    W.probe = { x = x, y = y, z1 = z1, z2 = z2 }
    return 2
end
GetShapeTestResult = function(handle)
    if handle == 2 then
        if not W.floor then return 2, 0, vector3(0.0, 0.0, 0.0), vector3(0.0, 0.0, 1.0), 0 end
        return 2, 1, vector3(W.probe.x, W.probe.y, W.floor), vector3(0.0, 0.0, 1.0), 0
    end
    local a = W.aim
    if not a then return 2, 0, vector3(0.0, 0.0, 0.0), vector3(0.0, 0.0, 0.0), 0 end
    return 2, 1, a.coords, a.normal or vector3(0.0, 0.0, 1.0), a.entity or 0
end

-- Drawing -----------------------------------------------------------------------------------------
W.markers, W.lines = {}, {}
DrawMarker = function(kind, x, y, z, _, _, _, _, _, _, sx) W.markers[#W.markers + 1] = { kind = kind, x = x, y = y, z = z, size = sx } end
DrawLine = function(x1, y1, z1, x2, y2, z2) W.lines[#W.lines + 1] = { a = vector3(x1, y1, z1), b = vector3(x2, y2, z2) } end
DrawPoly = function() end

-- Loading -----------------------------------------------------------------------------------------
function W.load()
    dofile('core/shared.lua')
    dofile('core/defaults_client.lua')
    dofile('modules/placement/client.lua')
    dofile('modules/placement/gizmo/client.lua')
    for _, f in ipairs({ 'keys', 'surface', 'freecam', 'hand', 'hold', 'pick', 'line', 'path' }) do
        dofile('modules/placement/' .. f .. '.lua')
    end
end

---Runs `n` frames (default 1): every thread once, then the keys pressed this frame are let go.
function W.frame(n)
    for _ = 1, n or 1 do
        W.markers, W.lines = {}, {}
        for i = #W.threads, 1, -1 do
            local co = W.threads[i]
            local ok, err = coroutine.resume(co)
            if not ok then error(err, 0) end
            if coroutine.status(co) == 'dead' then table.remove(W.threads, i) end
        end
        W.pressed = {}
        W.now = W.now + 16
    end
end

---Starts `fn` (a builder call) on its own coroutine; W.result() answers once it returned.
function W.start(fn)
    local box = {}
    local co = coroutine.create(function() box.value = fn(); box.done = true end)
    W.threads[#W.threads + 1] = co
    W.frame()
    return function() return box.done == true, box.value end
end

---Waits out the 200 ms a hand-mode builder ignores keys for after it starts.
function W.settle()
    W.frame(14)
end

function W.lastState()
    for i = #W.events, 1, -1 do
        if W.events[i].name == 'olink:client:placement:state' then return W.events[i].data end
    end
end

function W.near(a, b, eps)
    return math.abs(a - b) <= (eps or 1e-3)
end

function W.keysOf(state)
    local out = {}
    for _, k in ipairs(state and state.keys or {}) do out[k.action] = k end
    return out
end
