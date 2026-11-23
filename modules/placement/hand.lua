-- Hand mode: what every builder that holds a point shares (hold.lua's Coord, GhostPed, GhostVehicle
-- and GhostObject, pick.lua's Entity, line.lua, path.lua). The held thing follows the aim while the
-- camera stays free, and fine-tuning happens in place instead of in the gizmo: F pins it where it
-- is, the arrows nudge it along the camera's view, PgUp and PgDn raise and lower it, and a fine key
-- makes every step smaller. Keys come from one layout (keys.lua).
--
-- A builder runs in hand mode only when its options ask for it (Wants): `keys = 'editor'`,
-- `hints = false`, `pinned = true`, Coord's `heading`, or one of GhostObject's `surfaces`, `mount`,
-- `rotation` or `adopt`. Without them, every existing builder runs exactly as before. GhostScreen
-- always runs as before.
--
-- Options every hand-mode builder takes:
--   keys     'editor' (keys.lua) or the default layout
--   hints    false: no hint card; the builder sends `olink:client:placement:state` instead
--   ray      { flags = -1, range = 200 } what the aim ray hits, and how far
--   start    { x, y, z } where it starts; with `pinned = true` it stays there until moved
-- The aim comes from the free camera while it flies (freecam.lua), else the gameplay camera.
--
-- PlacementHand: Wants(o, kind), Camera(), Aim(o), Point(v), Refuse(), Hash32(v), Color(role),
-- Label(key, ...), Hand(kind, o), Follow(hand, hit, normal), Fine(hand, now), Offer(hand, main, fine),
-- Announce(hand, payload, phase), DrawPoint(p, heading?), Loop(hand, step, paint, tell)
-- A hand may carry hooks the loop calls: fit(hand, hit, normal) places it on the aim, turns(hand)
-- answers what turning does ('heading', 'pan' or nil), track(hand, entity) and cleanup(hand).

if not PlacementCore then return end

PlacementHand = {}

local H = PlacementHand

local NUDGE, NUDGE_FINE = 0.10, 0.01
local RAISE, RAISE_FINE = 0.05, 0.01
local RAY_FLAGS, RAY_RANGE = -1, 200.0
local AHEAD = 6.0
local GRACE_MS = 200

local sessions = 0

local function Core() return PlacementCore end
local function Keys() return PlacementKeys end

local function r2(v) return tonumber(('%.2f'):format(v)) + 0.0 end

function H.Wants(o, kind)
    if type(o) ~= 'table' or kind == 'screen' then return false end
    return o.keys == 'editor' or o.hints == false or o.surfaces ~= nil or o.mount ~= nil
        or o.rotation ~= nil or o.adopt ~= nil or o.pinned == true or (kind == 'coord' and o.heading ~= nil)
end

---The camera the builders aim from: the free camera while it flies, else the gameplay camera.
---@return vector3 position, vector3 forward, number yaw
function H.Camera()
    local from, rot
    if PlacementFreecam.IsActive() then from, rot = PlacementFreecam.View() end
    if not from then from, rot = GetGameplayCamCoord(), GetGameplayCamRot(2) end
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local fwd = vector3(-math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx))
    return from, fwd, rot.z
end

---The aim: hit point, surface normal and entity, or nil when the ray finds nothing.
function H.Aim(o)
    local from, fwd = H.Camera()
    local ray = type(o.ray) == 'table' and o.ray or {}
    local to = from + fwd * (tonumber(ray.range) or RAY_RANGE)
    local flags = math.floor(tonumber(ray.flags) or RAY_FLAGS)
    local handle = StartShapeTestRay(from.x, from.y, from.z, to.x, to.y, to.z, flags, PlayerPedId(), 0)
    local _, hit, coords, normal, entity = GetShapeTestResult(handle)
    if hit == 1 or hit == true then
        return vector3(coords.x, coords.y, coords.z), normal and vector3(normal.x, normal.y, normal.z) or nil, entity
    end
    return nil
end

local function ahead()
    local from, fwd = H.Camera()
    return from + fwd * AHEAD
end

local function point(v)
    if type(v) ~= 'table' and type(v) ~= 'vector3' and type(v) ~= 'vector4' then return nil end
    local x, y, z = tonumber(v.x), tonumber(v.y), tonumber(v.z)
    if not (x and y and z) then return nil end
    return vector3(x + 0.0, y + 0.0, z + 0.0)
end

H.Point = point

local function refuse()
    PlaySoundFrontend(-1, 'ERROR', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
end

H.Refuse = refuse

local function hash32(v) return (tonumber(v) or 0) & 0xFFFFFFFF end

H.Hash32 = hash32

local function color(role) return Core().Color(role) end

H.Color = color

local function label(key, ...) return locale('placement.key.' .. key, ...) end

H.Label = label

local function nudge(hand, dir, fine)
    local _, _, yaw = H.Camera()
    local h = math.rad(yaw or 0.0)
    local fwd, right = vector3(-math.sin(h), math.cos(h), 0.0), vector3(math.cos(h), math.sin(h), 0.0)
    local size = fine and NUDGE_FINE or NUDGE
    local v = ({ forward = fwd * size, back = fwd * -size, right = right * size, left = right * -size })[dir]
    -- Mounted on a wall it slides along the wall, never into it.
    local n = hand.mode == 'mount' and hand.surface == 'wall' and hand.normal or nil
    if n then v = v - n * (v.x * n.x + v.y * n.y + v.z * n.z) end
    hand.follow = false
    hand.pos = hand.pos + v
end

---Pin, nudge and raise for any held point; returns true when the frame's input was used.
function H.Fine(hand, now)
    local L = hand.layout
    if Keys().Pressed(L, 'pin') then hand.follow = not hand.follow end
    local fine = Keys().Held(L, 'fine')
    local dir = Keys().Nudge(L, now)
    if dir and hand.pos then nudge(hand, dir, fine) end
    local rise = Keys().Step(L, 'raise', now)
    if rise ~= 0 and hand.pos then
        local dz = rise * (fine and RAISE_FINE or RAISE)
        hand.raised = hand.raised + dz
        hand.pos = vector3(hand.pos.x, hand.pos.y, hand.pos.z + dz)
    end
    return fine
end

---A marker for a held point and, with a heading, the way it faces.
function H.DrawPoint(p, heading, alpha)
    local r, g, b = color('Marker')
    DrawMarker(28, p.x, p.y, p.z, 0, 0, 0, 0, 0, 0, 0.5, 0.5, 0.5, r, g, b, alpha or 90, false, false, 2, false, nil, nil, false)
    DrawMarker(28, p.x, p.y, p.z, 0, 0, 0, 0, 0, 0, 0.1, 0.1, 0.1, r, g, b, 200, false, false, 2, false, nil, nil, false)
    if heading then
        local h = math.rad(heading)
        local tip = vector3(p.x - math.sin(h) * 0.8, p.y + math.cos(h) * 0.8, p.z)
        DrawLine(p.x, p.y, p.z, tip.x, tip.y, tip.z, r, g, b, 230)
        DrawMarker(28, tip.x, tip.y, tip.z, 0, 0, 0, 0, 0, 0, 0.08, 0.08, 0.08, r, g, b, 230, false, false, 2, false, nil, nil, false)
    end
end

---The keys a hand-mode builder offers, in its layout: `main` first, then flying, then the keys that
---fine-tune (`fine` = true: pin, nudge, raise and the fine key, for a held point; 'step': the fine key
---alone, for a builder that reads it only to make a step smaller), then H for the folded ones.
function H.Offer(hand, main, fine)
    local list = {}
    for _, a in ipairs(main) do list[#list + 1] = a end
    if PlacementFreecam.IsActive() then list[#list + 1] = { action = 'fly', label = label('fly') } end
    if fine == true then
        list[#list + 1] = { action = 'pin', label = label(hand.follow and 'pin' or 'follow') }
        list[#list + 1] = { action = 'nudge', label = label('nudge') }
        list[#list + 1] = { action = 'raise', label = label('raise') }
    end
    if fine then list[#list + 1] = { action = 'fine', label = label('fine') } end
    local offered = Keys().Offer(hand.layout, list)
    for _, k in ipairs(offered) do
        if k.more then
            offered[#offered + 1] = Keys().Offer(hand.layout, { { action = 'more', label = label(hand.more and 'fewer' or 'more') } })[1]
            break
        end
    end
    return offered
end

---Shows the hint card or sends the state event, each only when it changed. The event carries the
---held point as `at`, to the centimetre, so a caller can draw around it and one send happens per
---centimetre of movement at most.
function H.Announce(hand, payload, phase)
    payload.keys = payload.keys or {}
    payload.session = hand.session
    payload.more = hand.more
    payload.pinned = not hand.follow
    payload.raised = r2(hand.raised or 0.0)
    local p = hand.pos
    if payload.at == nil and p and hand.points ~= false and not hand.noAt then
        payload.at = { x = r2(p.x), y = r2(p.y), z = r2(p.z) }
    end
    if hand.hints then
        local brand = hand.brandSpec or Core().Brand(hand.brand or hand.kind)
        local spec = { icon = brand.icon, label = hand.title or brand.label, phase = locale('placement.phase.' .. phase), phaseHot = not hand.follow, lines = Keys().Lines(payload.keys, hand.more) }
        local sig = Keys().Sig(spec)
        if sig ~= hand.cardSig then
            hand.cardSig = sig
            Core().PushHints(spec)
        end
        return
    end
    Keys().Notify(payload)
end

---Starts a hand: { kind, o, layout, follow, pos, raised, heading, ... }.
function H.Hand(kind, o)
    local _, _, yaw = H.Camera()
    local hand = {
        kind = kind, o = o, layout = PlacementKeys.Name(o), hints = o.hints ~= false,
        follow = o.pinned ~= true, pos = H.Point(o.start), raised = 0.0, more = false, pan = 0.0,
        heading = tonumber(o.initialHeading) or ((yaw + 180.0) % 360.0),
        zOffset = (kind == 'ped' or kind == 'object') and (tonumber(o.zOffset) or 0.0) or 0.0,
    }
    if kind == 'coord' then
        hand.turnable = o.heading ~= nil and o.heading ~= false
        if tonumber(o.heading) then hand.heading = tonumber(o.heading) + 0.0 end
    end
    return hand
end

---Follows the aim unless pinned: by the hand's `fit`, else the hit raised by PgUp and PgDn.
function H.Follow(hand, hit, normal)
    if hand.follow and hit then
        if hand.fit then
            hand.fit(hand, hit, normal)
        else
            hand.pos = vector3(hit.x, hit.y, hit.z + hand.raised)
            hand.normal = normal
        end
    end
    if not hand.pos then hand.pos = hit or ahead() end
end

---Runs every frame until its own session ends: aim, keys (`step(hand, now)`), draw (`paint(hand)`),
---card or state event (`tell(hand)`). Keys wait 200 ms after the session starts and after any NUI
---page lets go of the mouse, so the key that started it is not read twice. Each session gets a
---number (`hand.session`, in every state event): a caller that starts the next builder as soon as
---one answers can tell the previous session's late end event from the new one's.
function H.Loop(hand, step, paint, tell)
    local mine = Core().Promise()
    sessions = sessions + 1
    hand.session = sessions
    local function running() return mine ~= nil and Core().Promise() == mine end
    CreateThread(function()
        local graceUntil = GetGameTimer() + GRACE_MS
        while running() do
            local now = GetGameTimer()
            if not PlacementFreecam.IsActive() then
                Keys().Disable(hand.layout)
                DisablePlayerFiring(PlayerId(), true)
            end
            PlacementFreecam.TakeScroll((hand.turns and hand.turns(hand) ~= nil) or hand.wheel == true)
            local hit, normal, entity = H.Aim(hand.o)
            hand.hit, hand.hitNormal, hand.hitEntity = hit, normal, entity
            if hand.points ~= false then H.Follow(hand, hit, normal) end
            if hand.track then hand.track(hand, entity) end
            if IsNuiFocused() then graceUntil = now + GRACE_MS end
            if now >= graceUntil then step(hand, now) end
            if not running() then break end
            paint(hand)
            tell(hand)
            Wait(0)
        end
        if hand.cleanup then hand.cleanup(hand) end
        PlacementFreecam.TakeScroll(false)
        Keys().Reset()
        if not hand.hints then Keys().End(hand.session) end
    end)
end
