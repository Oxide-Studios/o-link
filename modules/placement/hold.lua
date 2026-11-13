-- Coord, GhostPed, GhostVehicle and GhostObject in hand mode (hand.lua): the session, its promise
-- and its preview are client.lua's; this runs the frames. LMB (and ENTER in the editor layout) puts
-- it down, BACKSPACE cancels, Q, E and the scroll wheel turn it (the scroll wheel alone in the
-- default layout), C swaps an offered map object for a new prop.
--
-- Coord with `heading` (a number, or true to face the camera) can be turned and answers `w` too.
--
-- GhostObject in hand mode (olink docs/API.md has the full contract):
--   surfaces = { floor, wall, ceiling } each 'hit' (the origin on the aim, the default), 'stand'
--              (its base on the surface: the origin lifted by the model's lower bound), 'foot' (a
--              wall only: standing on the floor at the wall's foot, clear of it) or 'mount' (by
--              `mount`)
--   mount    = surface.lua's entry: back, plate, front?, dome?
--   rotation = { x, y } tilt and roll it keeps; the heading is what turns
--   adopt    = { models = { name, ... } } aimed at one of these map objects, the ghost hides, the
--              object is outlined and confirming answers its transform and `adopt = { model,
--              entity }`; C places a new prop there instead
--   marker   = true: with no model that loads, a marker is held instead (no bounds: nothing to lift
--              or stand off by), and the surfaces and mount still apply
-- It answers { x, y, z, w, rx, ry, rz, surface, normal, stood, adopt?, snap? }.

if not PlacementHand then return end

local H = PlacementHand

local TURN, TURN_FINE = 5.0, 1.0
local FOOT_GAP = 0.02
local FLOOR_REACH = 30.0

local SURFACE_RULES = { hit = true, stand = true, foot = true, mount = true }
local TURNING = { ped = true, vehicle = true, object = true }

local function Core() return PlacementCore end
local function Keys() return PlacementKeys end

local function r4(v) return tonumber(('%.4f'):format(v)) + 0.0 end
local function r3(v) return tonumber(('%.3f'):format(v)) + 0.0 end
local function r2(v) return tonumber(('%.2f'):format(v)) + 0.0 end

local refuse, color, label, hash32 = H.Refuse, H.Color, H.Label, H.Hash32

---------------------------------------------------------------------------------------------------
-- Models
---------------------------------------------------------------------------------------------------

local function boundsOf(hash)
    if not hash or hash == 0 then return nil end
    local lo, hi = GetModelDimensions(hash)
    if not (lo and hi) then return nil end
    local min, max = { lo.x, lo.y, lo.z }, { hi.x, hi.y, hi.z }
    for i = 1, 3 do
        if min[i] ~= min[i] or max[i] ~= max[i] or math.abs(min[i]) > 50.0 or math.abs(max[i]) > 50.0 then return nil end
    end
    if max[1] - min[1] < 1e-4 and max[2] - min[2] < 1e-4 and max[3] - min[3] < 1e-4 then return nil end
    return { min = min, max = max }
end

-- How far the origin sits above the bottom of the upright bounds; 0 when unknown.
local function liftOf(bounds)
    local z = bounds and bounds.min[3]
    if not z or math.abs(z) > 5.0 then return 0.0 end
    return -z
end

local function floorBelow(p)
    local probe = StartExpensiveSynchronousShapeTestLosProbe(p.x, p.y, p.z + 0.1, p.x, p.y, p.z - FLOOR_REACH, 1 + 16, 0, 7)
    local _, hit, coords, normal = GetShapeTestResult(probe)
    if not (hit == 1 or hit == true) or not coords then return nil end
    if normal and (tonumber(normal.z) or 0.0) < 0.7 then return nil end
    return coords.z
end

local function adoptNames(adopt)
    if type(adopt) ~= 'table' or type(adopt.models) ~= 'table' then return nil end
    local out = {}
    for _, name in ipairs(adopt.models) do
        if type(name) == 'string' and name ~= '' then out[hash32(joaat(name))] = name end
    end
    return next(out) and out or nil
end

---------------------------------------------------------------------------------------------------
-- Where the held thing is
---------------------------------------------------------------------------------------------------

-- An object aimed at `hit` on a surface facing `normal`, by the caller's surface rules.
local function fitObject(hand, hit, normal)
    local kind = normal and PlacementSurface.Kind(normal) or nil
    local rule = kind and hand.surfaces[kind] or 'hit'
    if not SURFACE_RULES[rule] or (rule == 'mount' and not hand.entry) or (rule == 'foot' and kind ~= 'wall') then rule = 'hit' end
    hand.surface, hand.normal, hand.stood, hand.mode = kind, normal, false, 'plain'
    if rule == 'mount' then
        hand.mode = 'mount'
        hand.pos = vector3(hit.x, hit.y, hit.z + hand.raised)
    elseif rule == 'stand' then
        hand.pos = vector3(hit.x, hit.y, hit.z + hand.lift + hand.raised)
        hand.stood = kind == 'floor'
    elseif rule == 'foot' then
        local nx, ny = normal.x, normal.y
        local len = math.sqrt(nx * nx + ny * ny)
        nx, ny = nx / len, ny / len
        local off = PlacementSurface.Standoff(hand.bounds, { rx = hand.rot.x, ry = hand.rot.y, rz = hand.heading }, nx, ny) + hand.footGap
        local x, y = hit.x + nx * off, hit.y + ny * off
        local floor = floorBelow(vector3(x, y, hit.z))
        if floor then
            hand.pos = vector3(x, y, floor + hand.lift + hand.raised)
            hand.stood = true
        else
            hand.pos = vector3(x, y, hit.z + hand.raised)
        end
    else
        hand.pos = vector3(hit.x, hit.y, hit.z + hand.zOffset + hand.raised)
    end
end

-- The object's transform where it is now.
local function transformOf(hand)
    local p = hand.pos
    if hand.mode == 'mount' then
        return PlacementSurface.Mount(hand.entry, p, hand.normal or { x = 0.0, y = 0.0, z = 1.0 }, hand.heading, hand.pan)
    end
    return { x = p.x, y = p.y, z = p.z, rx = hand.rot.x, ry = hand.rot.y, rz = hand.heading % 360.0 }
end

-- What turning does now: 'heading', 'pan' or nil.
local function turns(hand)
    if hand.kind == 'coord' then return hand.turnable and 'heading' or nil end
    if not TURNING[hand.kind] then return nil end
    if hand.kind ~= 'object' or hand.mode ~= 'mount' then return 'heading' end
    return PlacementSurface.Turns(hand.entry, hand.surface)
end

local function snapped(hand)
    if not hand.snaps or not hand.pos then return nil end
    local best, bestDist
    for _, s in ipairs(hand.snaps) do
        local d = #(vector3(s.x, s.y, s.z) - hand.pos)
        if d <= hand.snapRadius and (not bestDist or d < bestDist) then best, bestDist = s, d end
    end
    return best
end

local function valid(hand)
    if hand.target then return true end
    if not hand.pos then return false end
    if hand.kind ~= 'object' then return true end
    local snap = snapped(hand)
    if hand.snapOnly and not snap then return false end
    if hand.maxDistance then
        local at = snap and vector3(snap.x, snap.y, snap.z) or hand.pos
        if #(at - GetEntityCoords(PlayerPedId())) > hand.maxDistance then return false end
    end
    return true
end

local function result(hand)
    local p = hand.pos
    if hand.kind == 'coord' then
        local out = { x = r4(p.x), y = r4(p.y), z = r4(p.z) }
        if hand.turnable then out.w = r2(hand.heading % 360.0) end
        return out
    end
    if hand.kind ~= 'object' then
        local entity = Core().Entity()
        if Core().AnimMode() and entity and DoesEntityExist(entity) then
            local ec = GetEntityCoords(entity)
            return { x = r4(ec.x), y = r4(ec.y), z = r4(ec.z), w = r2(GetEntityHeading(entity)) }
        end
        return { x = r4(p.x), y = r4(p.y), z = r4(p.z), w = r2(hand.heading % 360.0) }
    end
    if hand.target then
        local c, r = GetEntityCoords(hand.target), GetEntityRotation(hand.target, 2)
        return {
            x = r4(c.x), y = r4(c.y), z = r4(c.z), rx = r3(r.x), ry = r3(r.y), rz = r3(r.z % 360.0), w = r2(r.z % 360.0),
            adopt = { model = hand.targetName, entity = hand.target },
        }
    end
    local snap = snapped(hand)
    if snap then
        return { x = snap.x, y = snap.y, z = snap.z, w = snap.w, rx = hand.rot.x, ry = hand.rot.y, rz = snap.w, snap = snap.id }
    end
    local at = transformOf(hand)
    local n = hand.normal
    return {
        x = r4(at.x), y = r4(at.y), z = r4(at.z), rx = r3(at.rx), ry = r3(at.ry), rz = r3(at.rz % 360.0), w = r2(at.rz % 360.0),
        surface = hand.surface, stood = hand.stood == true,
        normal = n and { x = r3(n.x), y = r3(n.y), z = r3(n.z) } or nil,
    }
end

---------------------------------------------------------------------------------------------------
-- Keys
---------------------------------------------------------------------------------------------------

-- The adopt target under the aim, outlined; the ghost hides while it is offered.
local function track(hand, entity)
    local target, name = nil, nil
    if hand.adopt and not hand.swapped and entity and entity ~= 0 and DoesEntityExist(entity) and GetEntityType(entity) == 3 then
        name = hand.adopt[hash32(GetEntityModel(entity))]
        target = name and entity or nil
    end
    if target ~= hand.target then
        if hand.target and DoesEntityExist(hand.target) then SetEntityDrawOutline(hand.target, false) end
        if target then
            SetEntityDrawOutline(target, true)
            SetEntityDrawOutlineShader(1)
        end
        hand.target = target
    end
    hand.targetName = target and name or nil
end

local function turn(hand, now, fine)
    local how = turns(hand)
    if not how then return end
    local t = Keys().Step(hand.layout, 'turn', now)
    if t == 0 then return end
    local delta = t * (fine and TURN_FINE or TURN)
    if how == 'pan' then
        hand.pan = ((hand.pan or 0.0) + delta + 180.0) % 360.0 - 180.0
    else
        hand.heading = (hand.heading + delta) % 360.0
    end
end

local function input(hand, now)
    local L = hand.layout
    if Keys().Pressed(L, 'more') then hand.more = not hand.more end
    if Keys().Pressed(L, 'back') or Keys().Pressed(L, 'cancel') then return Core().Resolve(nil) end
    if Keys().Pressed(L, 'confirm') then
        if not valid(hand) then return refuse() end
        return Core().Resolve(result(hand))
    end
    if hand.adopt and Keys().Pressed(L, 'swap') then
        hand.swapped = not hand.swapped
        track(hand, hand.hitEntity)
    end
    local fine = H.Fine(hand, now)
    turn(hand, now, fine)
end

---------------------------------------------------------------------------------------------------
-- Drawing and the card
---------------------------------------------------------------------------------------------------

local function drawObject(hand, ok)
    local at, snap = nil, nil
    if not hand.target then
        at, snap = transformOf(hand), snapped(hand)
        if snap then at = { x = snap.x, y = snap.y, z = snap.z, rx = hand.rot.x, ry = hand.rot.y, rz = snap.w } end
    end
    local r, g, b
    if hand.target then r, g, b = color('Marker') elseif ok then r, g, b = color('Valid') else r, g, b = color('Invalid') end
    SetEntityDrawOutlineColor(r, g, b, 255)
    local group = Core().Group()
    local m = at and PlacementSurface.Matrix(at.rx, at.ry, at.rz)
    local q = m and PlacementSurface.Quat(m)
    for _, part in ipairs(group) do
        if DoesEntityExist(part.entity) then
            SetEntityVisible(part.entity, at ~= nil, false)
            if at then
                local o = PlacementSurface.Apply(m, part.offset)
                SetEntityCoordsNoOffset(part.entity, at.x + o[1], at.y + o[2], at.z + o[3], false, false, false)
                if part.plain then
                    SetEntityRotation(part.entity, at.rx + 0.0, at.ry + 0.0, at.rz + 0.0, 2, false)
                else
                    local w = Core().QuatMul(q, part.quat)
                    SetEntityQuaternion(part.entity, w[1], w[2], w[3], w[4])
                end
            end
        end
    end
end

local function draw(hand, ok)
    local p = hand.pos
    if not p then return end
    if hand.kind == 'coord' then
        H.DrawPoint(p, hand.turnable and hand.heading or nil)
    elseif hand.kind == 'object' then
        drawObject(hand, ok)
        if #Core().Group() == 0 and not hand.target then
            local at = transformOf(hand)
            H.DrawPoint(vector3(at.x, at.y, at.z), at.rz)
        end
    else
        Core().PlacePreview(p, hand.zOffset, hand.heading)
        if hand.kind == 'ped' then
            local r, g, b = color('Marker')
            DrawMarker(1, p.x, p.y, p.z + 0.02, 0, 0, 0, 0, 0, 0, 0.9, 0.9, 0.08, r, g, b, 130, false, false, 2, false, nil, nil, false)
        end
    end
end

local function announce(hand, ok)
    local main = {}
    if hand.target then
        main[#main + 1] = { action = 'confirm', label = label('use_map') }
    else
        main[#main + 1] = { action = 'confirm', label = label('place') }
    end
    if turns(hand) and not hand.target then main[#main + 1] = { action = 'turn', label = label('turn') } end
    main[#main + 1] = { action = 'back', label = label('cancel') }
    if hand.layout == 'default' then main[#main + 1] = { action = 'cancel', label = label('cancel') } end
    if hand.adopt and (hand.target or hand.swapped) then
        main[#main + 1] = { action = 'swap', label = label(hand.swapped and 'map_again' or 'new_prop') }
    end
    local n = hand.normal
    H.Announce(hand, {
        builder = hand.kind, phase = 'aim', keys = H.Offer(hand, main, true), valid = ok == true,
        surface = hand.surface, turns = turns(hand) ~= nil and not hand.target,
        adopt = hand.target and { entity = hand.target, model = hand.targetName } or nil, swapped = hand.swapped == true or nil,
        normal = n and { x = r3(n.x), y = r3(n.y), z = r3(n.z) } or nil,
        heading = tonumber(('%.1f'):format(hand.heading % 360.0)) + 0.0,
        pan = (hand.mode == 'mount' and hand.surface == 'wall') and tonumber(('%.1f'):format(hand.pan or 0.0)) + 0.0 or nil,
    }, hand.follow and 'aim' or 'pinned')
end

---------------------------------------------------------------------------------------------------
-- The loop
---------------------------------------------------------------------------------------------------

---Hand mode for Coord, GhostPed, GhostVehicle and GhostObject: the session, its promise and its
---preview are client.lua's; this runs the frames.
function H.Run(kind, o)
    local hand = H.Hand(kind, o)
    if kind == 'object' then
        local group = Core().Group()
        local main = group[1]
        hand.bounds = main and boundsOf(GetEntityModel(main.entity)) or nil
        hand.lift = liftOf(hand.bounds)
        hand.surfaces = type(o.surfaces) == 'table' and o.surfaces or {}
        hand.entry = PlacementSurface.Entry(o.mount)
        local rot = type(o.rotation) == 'table' and o.rotation or {}
        hand.rot = { x = (tonumber(rot.x or rot[1]) or 0.0) + 0.0, y = (tonumber(rot.y or rot[2]) or 0.0) + 0.0 }
        hand.footGap = tonumber(o.footGap) or FOOT_GAP
        hand.adopt = adoptNames(o.adopt)
        hand.maxDistance = tonumber(o.maxDistance)
        hand.snaps = type(o.snaps) == 'table' and o.snaps or nil
        hand.snapOnly = hand.snaps ~= nil and o.snapOnly == true
        hand.snapRadius = tonumber(o.snapRadius) or 0.75
        for _, part in ipairs(group) do
            local q = part.quat
            part.plain = #(vector3(part.offset[1], part.offset[2], part.offset[3])) < 1e-6
                and math.abs(q[1]) < 1e-9 and math.abs(q[2]) < 1e-9 and math.abs(q[3]) < 1e-9
        end
        hand.fit = fitObject
        if hand.adopt then
            hand.track = track
            hand.cleanup = function(h)
                if h.target and DoesEntityExist(h.target) then SetEntityDrawOutline(h.target, false) end
            end
        end
    end
    hand.turns = turns
    local ok = false
    H.Loop(hand, function(h, now)
        ok = valid(h)
        input(h, now)
    end, function(h)
        ok = valid(h)
        draw(h, ok)
    end, function(h)
        announce(h, ok)
    end)
end
