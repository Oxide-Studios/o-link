-- A free camera for in-world editors (olink.placement.StartFreecam). The mouse looks, W, A, S and D
-- fly along the view, SHIFT flies up and CTRL down, the scroll wheel sets the speed. The player's
-- ped travels under the camera so the world streams where it flies, frozen, without collision and
-- hidden on this screen only (SetLocalPlayerInvisibleLocally each frame, never the networked
-- SetEntityVisible). While any NUI page has focus the camera holds still, so a caller's own page can
-- take the mouse and give it back.
--
-- While the camera flies, every builder in hand mode (hand.lua, line.lua, path.lua) aims from it,
-- not from the gameplay camera, and a builder that turns what it holds takes the scroll wheel for
-- that (TakeScroll). The camera keeps flying through builders, so the admin flies while holding.
-- It lands when o-link or the resource that started it stops.
--
-- PlacementFreecam: Start(opts), Stop(opts), IsActive(), View(), Pose(), Put(pose), TakeScroll(on)

if not PlacementCore then return end

PlacementFreecam = {}

local F = PlacementFreecam

local SPEED, MIN_SPEED, MAX_SPEED, SPEED_STEP = 1.0, 0.1, 10.0, 0.5
local MOUSE_SENSITIVITY = 5.0

local active = false
local owner = nil          -- the resource that started it: its stop ends the flight
local cam = nil
local rotation = vector3(0.0, 0.0, 0.0)
local speed = SPEED
local scrollTaken = false
-- Where Put moved the camera: GetCamCoord answers the old place until the next frame.
local put = nil

local function fly(ped)
    local coords = put or GetCamCoord(cam)
    put = nil
    DisableAllControlActions(0)
    EnableControlAction(0, 1, true)   -- mouse x
    EnableControlAction(0, 2, true)   -- mouse y
    EnableControlAction(0, 245, true) -- chat
    if IsNuiFocused() then return end

    local mouseX = GetDisabledControlNormal(0, 1) * MOUSE_SENSITIVITY
    local mouseY = GetDisabledControlNormal(0, 2) * MOUSE_SENSITIVITY
    rotation = vector3(math.max(-89.0, math.min(89.0, rotation.x - mouseY)), 0.0, rotation.z - mouseX)
    SetCamRot(cam, rotation.x, rotation.y, rotation.z, 2)

    local radZ, radX = math.rad(rotation.z), math.rad(rotation.x)
    local cosZ, sinZ, cosX = math.cos(radZ), math.sin(radZ), math.cos(radX)
    local v = vector3(0.0, 0.0, 0.0)
    if IsDisabledControlPressed(0, 32) then v = v + vector3(-sinZ * cosX, cosZ * cosX, math.sin(radX)) end
    if IsDisabledControlPressed(0, 33) then v = v + vector3(sinZ * cosX, -cosZ * cosX, -math.sin(radX)) end
    if IsDisabledControlPressed(0, 34) then v = v + vector3(-cosZ, -sinZ, 0.0) end
    if IsDisabledControlPressed(0, 35) then v = v + vector3(cosZ, sinZ, 0.0) end
    if IsDisabledControlPressed(0, 21) then v = v + vector3(0.0, 0.0, 1.0) end
    if IsDisabledControlPressed(0, 36) then v = v + vector3(0.0, 0.0, -1.0) end

    if not scrollTaken then
        if IsDisabledControlPressed(0, 15) then
            speed = math.min(MAX_SPEED, speed + SPEED_STEP)
        elseif IsDisabledControlPressed(0, 14) then
            speed = math.max(MIN_SPEED, speed - SPEED_STEP)
        end
    end

    local n = coords + (v * speed * GetFrameTime() * 60.0)
    SetCamCoord(cam, n.x, n.y, n.z)
    SetEntityCoords(ped, n.x, n.y, n.z - 1.0, false, false, false, false)
end

---One frame of flying; the loop calls it, and tests call it directly.
function F.Frame()
    if not active then return end
    SetLocalPlayerInvisibleLocally(true)
    if cam then fly(PlayerPedId()) end
end

local function loop()
    while active do
        F.Frame()
        Wait(0)
    end
end

---Starts flying from `opts` { x, y, z, rx?, rz?, speed? }, or from the gameplay camera.
function F.Start(opts)
    if active then return false end
    opts = type(opts) == 'table' and opts or {}
    local ped = PlayerPedId()
    local from = GetGameplayCamCoord()
    local rot = GetGameplayCamRot(2)
    local x, y, z = tonumber(opts.x), tonumber(opts.y), tonumber(opts.z)
    if not (x and y and z) then x, y, z = from.x, from.y, from.z end
    FreezeEntityPosition(ped, true)
    SetEntityCollision(ped, false, false)
    SetEntityInvincible(ped, true)

    rotation = vector3((tonumber(opts.rx) or rot.x) + 0.0, 0.0, (tonumber(opts.rz) or rot.z) + 0.0)
    speed = math.max(MIN_SPEED, math.min(MAX_SPEED, tonumber(opts.speed) or SPEED))
    scrollTaken = false
    put = nil
    cam = CreateCam('DEFAULT_SCRIPTED_CAMERA', true)
    SetCamCoord(cam, x + 0.0, y + 0.0, z + 0.0)
    SetCamRot(cam, rotation.x, rotation.y, rotation.z, 2)
    SetCamActive(cam, true)
    RenderScriptCams(true, true, 500, true, true)
    SetEntityCoords(ped, x + 0.0, y + 0.0, z - 1.0, false, false, false, false)

    owner = GetInvokingResource()
    active = true
    CreateThread(loop)
    return true
end

---Where the camera is and how it is turned, as plain data: { x, y, z, rx, rz, speed }.
function F.Pose()
    if not cam then return nil end
    local c = put or GetCamCoord(cam)
    return { x = c.x + 0.0, y = c.y + 0.0, z = c.z + 0.0, rx = rotation.x + 0.0, rz = rotation.z + 0.0, speed = speed }
end

---Stops flying and answers the last pose. `holdFrozen` leaves the ped frozen for the caller to set
---down; `instant` cuts back to the gameplay camera without easing.
function F.Stop(opts)
    if not active then return nil end
    opts = type(opts) == 'table' and opts or {}
    local pose = F.Pose()
    active, scrollTaken, put, owner = false, false, nil, nil
    local ped = PlayerPedId()
    if not opts.holdFrozen then FreezeEntityPosition(ped, false) end
    SetEntityCollision(ped, true, true)
    SetEntityInvincible(ped, false)
    if cam then
        RenderScriptCams(false, not opts.instant, opts.instant and 0 or 500, true, true)
        DestroyCam(cam, true)
        cam = nil
    end
    return pose
end

function F.IsActive()
    return active
end

---The camera's position and rotation (pitch, 0, yaw), or nil while it is not flying.
function F.View()
    if not cam then return nil end
    return put or GetCamCoord(cam), rotation
end

---Puts the camera at `pose` { x, y, z, rx?, rz? }.
function F.Put(pose)
    if not cam or type(pose) ~= 'table' then return false end
    local x, y, z = tonumber(pose.x), tonumber(pose.y), tonumber(pose.z)
    if not (x and y and z) then return false end
    rotation = vector3((tonumber(pose.rx) or rotation.x) + 0.0, 0.0, (tonumber(pose.rz) or rotation.z) + 0.0)
    put = vector3(x + 0.0, y + 0.0, z + 0.0)
    SetCamCoord(cam, put.x, put.y, put.z)
    SetCamRot(cam, rotation.x, rotation.y, rotation.z, 2)
    SetEntityCoords(PlayerPedId(), put.x, put.y, put.z - 1.0, false, false, false, false)
    return true
end

---While taken, the scroll wheel no longer sets the speed (a builder turns what it holds with it).
function F.TakeScroll(taken)
    scrollTaken = taken == true
end

olink._register('placement', {
    StartFreecam = F.Start,
    StopFreecam = F.Stop,
    GetFreecam = F.Pose,
    SetFreecam = F.Put,
}, 'placement')

AddEventHandler('onResourceStop', function(resource)
    if active and (resource == GetCurrentResourceName() or resource == owner) then F.Stop({ instant = true }) end
end)
