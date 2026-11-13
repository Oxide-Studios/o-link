-- Hand mode for the single builders (modules/placement/hold.lua, pick.lua): GhostObject's surfaces, mount,
-- rotation and adopt, the editor key layout (LMB or ENTER places, BACKSPACE cancels, Q, E and the
-- scroll wheel turn, F pins, arrows nudge, PgUp and PgDn raise, ALT fine), the state event that
-- replaces the hint card, Coord's heading, GhostPed, and aiming from the free camera.
dofile('tests/placement-world.lua')
W.load()

local LMB, ENTER, BACK, ESC, Q, E, F, H, C = 24, 201, 194, 200, 44, 38, 23, 74, 26
local UP, RIGHT, PGUP, ALT = 172, 175, 10, 19

local BOARD = joaat('board')
W.models[BOARD] = { min = vector3(-1.0, -0.05, -0.5), max = vector3(1.0, 0.05, 0.5) }
local SAFE = joaat('safe')
W.models[SAFE] = { min = vector3(-0.4, -0.3, -0.6), max = vector3(0.4, 0.3, 0.6) }
local CAM = joaat('cam')
W.models[CAM] = { min = vector3(-0.1, -0.3, -0.4), max = vector3(0.1, 0.1, 0.05) }

local placement = olink.placement
local FLOOR_N, WALL_N, CEILING_N = vector3(0.0, 0.0, 1.0), vector3(1.0, 0.0, 0.0), vector3(0.0, 0.0, -1.0)

local function ghostOf(hash)
    for e, s in pairs(W.ents) do
        if s.model == hash and s.type == 3 and s.alpha == 150 then return e, s end
    end
end

-- A floor prop on a floor: its base on the floor, tilt and roll kept, the heading turned with Q.
W.aim = { coords = vector3(2.0, 3.0, 10.0), normal = FLOOR_N }
local done = W.start(function()
    return placement.GhostObject({ model = 'safe', keys = 'editor', hints = false, initialHeading = 90.0,
        surfaces = { floor = 'stand', wall = 'foot', ceiling = 'hit' }, rotation = { x = 0.0, y = 2.0 } })
end)
local ghost, g = ghostOf(SAFE)
assert(ghost, 'the safe ghost exists')
W.frame()
assert(W.near(g.coords.z, 10.6) and W.near(g.rot.y, 2.0) and W.near(g.rot.z, 90.0), 'the safe stands on the floor, tilted as given')
local state = W.lastState()
assert(state and state.builder == 'object' and state.surface == 'floor' and state.turns == true, 'the state event says floor and turning')
local keys = W.keysOf(state)
assert(keys.confirm and keys.confirm.keys == 'LMB, ENTER' and keys.back and keys.back.keys == 'BACKSPACE', 'the editor layout keys are offered')
assert(keys.turn and keys.pin and keys.pin.more and keys.nudge and keys.nudge.more and keys.more, 'turn shows, fine-tuning folds behind H')
W.press(Q)
W.frame()
assert(not W.near(g.rot.z, 95.0), 'keys wait out the first 200 ms')
W.settle()
W.press(Q)
W.frame()
assert(W.near(g.rot.z, 95.0), 'Q turns the safe by 5 degrees')
W.hold[ALT] = true
W.press(242)
W.frame()
W.hold[ALT] = nil
assert(W.near(g.rot.z, 94.0), 'scroll down with ALT turns it back by 1 degree')
W.press(ENTER)
W.frame()
local ok, res = done()
assert(ok and res, 'ENTER places it')
assert(W.near(res.x, 2.0) and W.near(res.z, 10.6) and W.near(res.rz, 94.0) and W.near(res.w, 94.0) and W.near(res.ry, 2.0), 'the answer is the transform shown')
assert(res.surface == 'floor' and res.stood == true and res.normal.z == 1.0, 'the answer says it stands on a floor')
assert(W.lastState().active == false, 'the session end is announced')
assert(not W.ents[ghost], 'the ghost is gone')

-- A floor prop aimed at a wall stands at its foot, clear of the wall, on the floor below.
W.aim = { coords = vector3(5.0, 0.0, 11.5), normal = WALL_N }
W.floor = 10.0
done = W.start(function()
    return placement.GhostObject({ model = 'safe', keys = 'editor', hints = false, initialHeading = 0.0,
        surfaces = { floor = 'stand', wall = 'foot' } })
end)
W.settle()
W.press(LMB)
W.frame()
ok, res = done()
assert(ok and W.near(res.x, 5.0 + 0.4 + 0.02) and W.near(res.z, 10.6) and res.stood == true and res.surface == 'wall', 'it stands at the wall foot, clear by its bounds and 2 cm')

-- A wall prop hangs flat on a wall and does not turn there; F pins it, arrows slide it along the wall.
W.aim = { coords = vector3(5.0, 1.0, 12.0), normal = WALL_N }
done = W.start(function()
    return placement.GhostObject({ model = 'board', keys = 'editor', hints = false,
        surfaces = { floor = 'stand', wall = 'mount', ceiling = 'hit' }, mount = { back = { 0.0, 1.0, 0.0 }, plate = { 0.0, 0.05, 0.0 } } })
end)
W.settle()
state = W.lastState()
assert(state.surface == 'wall' and state.turns == false and not W.keysOf(state).turn, 'a wall prop on a wall offers no turning')
W.press(Q)
W.frame()
W.press(F)
W.frame()
assert(W.lastState().pinned == true, 'F pins it')
W.aim = { coords = vector3(5.0, 4.0, 12.0), normal = WALL_N }
W.gameplay.rot = vector3(0.0, 0.0, 90.0)
W.press(UP)
W.frame()
W.press(PGUP)
W.frame()
W.press(LMB)
W.frame()
ok, res = done()
-- Facing +x the plate (0, 0.05, 0) in model space sits on the hit, the back (+y) points into the wall.
local m = PlacementSurface.Matrix(res.rx, res.ry, res.rz)
local back = PlacementSurface.Apply(m, { 0.0, 1.0, 0.0 })
assert(W.near(back[1], -1.0) and W.near(back[3], 0.0), 'its back is in the wall')
local up = PlacementSurface.Apply(m, { 0.0, 0.0, 1.0 })
assert(W.near(up[3], 1.0), 'it hangs upright')
local plate = PlacementSurface.Apply(m, { 0.0, 0.05, 0.0 })
assert(W.near(res.x + plate[1], 5.0) and W.near(res.y + plate[2], 1.0, 1e-3) and W.near(res.z + plate[3], 12.05),
    'pinned, the nudge forward (into the wall) slid along it and PgUp raised it 5 cm')

-- A camera mounted on a wall pans with Q; on a ceiling Q turns its front's heading.
W.gameplay.rot = vector3(0.0, 0.0, 0.0)
local camMount = { back = { 0.0, 0.0, 1.0 }, plate = { 0.0, 0.0, 0.022 }, front = { 0.0, -0.966, -0.259 } }
W.aim = { coords = vector3(5.0, 0.0, 12.0), normal = WALL_N }
done = W.start(function()
    return placement.GhostObject({ model = 'cam', keys = 'editor', hints = false, surfaces = { wall = 'mount', ceiling = 'mount', floor = 'mount' }, mount = camMount })
end)
W.settle()
assert(W.lastState().turns == true, 'a camera on a wall turns (pans)')
W.press(LMB)
W.frame()
local _, straight = done()
done = W.start(function()
    return placement.GhostObject({ model = 'cam', keys = 'editor', hints = false, surfaces = { wall = 'mount' }, mount = camMount })
end)
W.settle()
W.press(Q)
W.frame()
W.press(LMB)
W.frame()
local _, panned = done()
assert(W.near((panned.rz - straight.rz) % 360.0, 5.0, 0.01), 'Q pans the camera 5 degrees about the vertical')
W.aim = { coords = vector3(0.0, 0.0, 14.0), normal = CEILING_N }
done = W.start(function()
    return placement.GhostObject({ model = 'cam', keys = 'editor', hints = false, initialHeading = 90.0, surfaces = { ceiling = 'mount' }, mount = camMount })
end)
W.settle()
W.press(LMB)
W.frame()
ok, res = done()
m = PlacementSurface.Matrix(res.rx, res.ry, res.rz)
local front = PlacementSurface.Apply(m, camMount.front)
assert(W.near(math.deg(math.atan(-front[1], front[2])) % 360.0, 90.0, 0.05), 'on a ceiling its front looks along the heading')
assert(W.near(res.z + PlacementSurface.Apply(m, camMount.plate)[3], 14.0), 'its plate is on the ceiling')

-- The map's own object: outlined and offered; LMB takes it, C places a new prop instead.
local MAPDOOR = joaat('v_ilev_gb_vauldr')
local door = W.spawn(3, MAPDOOR, 7.0, 2.0, 10.0)
W.ents[door].rot = vector3(0.0, 0.0, 250.0)
W.aim = { coords = vector3(7.0, 1.5, 10.5), normal = WALL_N, entity = door }
done = W.start(function()
    return placement.GhostObject({ model = 'safe', keys = 'editor', hints = false, adopt = { models = { 'v_ilev_gb_vauldr' } }, surfaces = { wall = 'foot' } })
end)
W.settle()
state = W.lastState()
assert(state.adopt and state.adopt.model == 'v_ilev_gb_vauldr' and state.adopt.entity == door, 'the map object is offered by name')
assert(W.outlines[door], 'the map object is outlined')
ghost, g = ghostOf(SAFE)
assert(g.visible == false, 'the ghost hides while the map object is offered')
assert(W.keysOf(state).swap and W.keysOf(state).confirm, 'C is offered')
W.press(C)
W.frame()
assert(not W.outlines[door] and g.visible == true and W.lastState().adopt == nil, 'C puts a new prop there instead')
W.press(C)
W.frame()
assert(W.outlines[door], 'C again offers the map object again')
W.press(LMB)
W.frame()
ok, res = done()
assert(ok and res.adopt and res.adopt.model == 'v_ilev_gb_vauldr' and W.near(res.x, 7.0) and W.near(res.rz, 250.0), 'LMB takes the map object')
assert(not W.outlines[door], 'its outline goes with the session')

-- BACKSPACE and ESC cancel; Cancel() from outside does too, and the end is announced.
W.aim = { coords = vector3(0.0, 0.0, 10.0), normal = FLOOR_N }
for _, key in ipairs({ BACK, ESC }) do
    done = W.start(function() return placement.GhostObject({ model = 'safe', keys = 'editor', hints = false }) end)
    W.settle()
    W.press(key)
    W.frame()
    ok, res = done()
    assert(ok and res == nil, 'BACKSPACE and ESC cancel')
end
done = W.start(function() return placement.GhostObject({ model = 'safe', keys = 'editor', hints = false }) end)
W.frame()
placement.Cancel()
W.frame(2)
ok, res = done()
assert(ok and res == nil and W.lastState().active == false and not placement.IsActive(), 'Cancel ends it and the end is announced')

-- While a NUI page has the mouse, keys wait, and again for 200 ms after it lets go.
done = W.start(function() return placement.GhostObject({ model = 'safe', keys = 'editor', hints = false }) end)
W.settle()
W.nui = true
W.press(LMB)
W.frame()
W.nui = false
W.press(LMB)
W.frame()
assert(not done(), 'no key is read while a page has the mouse or right after')
W.settle()
W.press(LMB)
W.frame()
assert(done(), 'then LMB places')

-- Coord with a heading answers it; GhostPed stands its feet on the aim.
W.aim = { coords = vector3(1.0, 1.0, 10.0), normal = FLOOR_N }
done = W.start(function() return placement.Coord({ keys = 'editor', hints = false, heading = 180.0 }) end)
W.settle()
assert(W.lastState().turns == true, 'Coord with a heading turns')
W.press(E)
W.frame()
W.press(LMB)
W.frame()
ok, res = done()
assert(ok and W.near(res.w, 175.0) and res.x == 1.0, 'E turns a Coord heading the other way; LMB answers it')
done = W.start(function() return placement.Coord({ keys = 'editor', hints = false }) end)
W.settle()
assert(W.lastState().turns == false and not W.keysOf(W.lastState()).turn, 'a plain Coord does not turn')
W.press(LMB)
W.frame()
ok, res = done()
assert(ok and res.w == nil, 'a plain Coord answers no heading')

done = W.start(function() return placement.GhostPed({ model = 'a_m_y_business_03', keys = 'editor', hints = false, initialHeading = 10.0 }) end)
W.settle()
local pedEntity
for e, s in pairs(W.ents) do if s.type == 1 and e ~= W.PLAYER then pedEntity = e end end
assert(W.ents[pedEntity].setBy == 'coords' and W.near(W.ents[pedEntity].coords.z, 10.0), 'the ghost ped stands on the aim by its feet')
W.press(ENTER)
W.frame()
ok, res = done()
assert(ok and W.near(res.z, 10.0) and W.near(res.w, 10.0), 'GhostPed answers the feet and heading')

-- With the hint card (no hints = false) the card shows the layout's keys, H folds the rest.
W.hints = {}
done = W.start(function() return placement.GhostObject({ model = 'safe', keys = 'editor' }) end)
W.settle()
local card = W.hints[#W.hints]
assert(card and card.visible and #card.lines >= 2, 'o-link shows its card')
local flat = {}
for _, line in ipairs(card.lines) do for _, seg in ipairs(line) do flat[seg.key] = seg.desc end end
assert(flat['LMB, ENTER'] and flat['H'] and not flat['F'], 'fine-tuning keys fold behind H')
W.press(H)
W.frame()
card = W.hints[#W.hints]
flat = {}
for _, line in ipairs(card.lines) do for _, seg in ipairs(line) do flat[seg.key] = seg.desc end end
assert(flat['F'] and flat['Arrows'] and flat['ALT'], 'H shows them')
W.press(BACK)
W.frame()

-- The state event carries the held point to the centimetre, the heading to a tenth of a degree, and
-- a camera on a wall its pan; moving less than a centimetre sends nothing new.
W.aim = { coords = vector3(5.0, 0.0, 12.0), normal = WALL_N }
done = W.start(function()
    return placement.GhostObject({ model = 'cam', keys = 'editor', hints = false, initialHeading = 33.33, surfaces = { wall = 'mount', floor = 'stand' }, mount = camMount })
end)
W.settle()
state = W.lastState()
assert(state.at and state.at.x == 5.0 and state.at.z == 12.0 and state.heading == 33.3 and state.pan == 0.0, 'at, heading and pan on a wall')
W.press(Q)
W.frame()
assert(W.lastState().pan == 5.0, 'the pan follows Q')
local sent = #W.events
W.aim = { coords = vector3(5.0, 0.004, 12.0), normal = WALL_N }
W.frame()
assert(#W.events == sent, 'under a centimetre of movement sends nothing')
W.aim = { coords = vector3(5.0, 0.02, 12.0), normal = WALL_N }
W.frame()
assert(#W.events == sent + 1 and W.lastState().at.y == 0.02, 'a centimetre sends the new point')
W.aim = { coords = vector3(5.0, 0.0, 10.0), normal = FLOOR_N }
W.frame()
assert(W.lastState().pan == nil and W.lastState().at.z == 10.4, 'off the wall there is no pan; standing, at is the lifted origin')
W.press(BACK)
W.frame()

-- Entity in hand mode: only the types asked for, outlined (never a ped), answering rotation and model.
local box = W.spawn(3, joaat('prop_box'), 3.0, 3.0, 3.0)
W.ents[box].rot, W.ents[box].heading = vector3(10.0, 0.0, 200.0), 200.0
local walker = W.spawn(1, joaat('a_m_y_business_03'), 4.0, 4.0, 4.0)
W.aim = { coords = vector3(4.0, 4.0, 4.5), normal = WALL_N, entity = walker }
done = W.start(function() return placement.Entity({ keys = 'editor', hints = false, types = { 'object' } }) end)
W.settle()
assert(W.lastState().builder == 'entity' and W.lastState().valid == false and W.lastState().at == nil, 'a ped is not an object: nothing to pick')
local before = W.sounds
W.press(LMB)
W.frame()
assert(not done() and W.sounds == before + 1, 'LMB on nothing it takes is refused')
W.aim = { coords = vector3(3.0, 3.0, 3.2), normal = WALL_N, entity = box }
W.frame()
assert(W.outlines[box] and W.lastState().entity == box and W.lastState().model == joaat('prop_box'), 'the object is outlined and named by model')
W.press(ENTER)
W.frame()
ok, res = done()
assert(ok and res.x == 3.0 and res.rx == 10.0 and res.rz == 200.0 and res.w == 200.0 and res.model == joaat('prop_box'), 'ENTER answers its transform and model')
assert(not W.outlines[box], 'the outline goes with the session')
W.aim = { coords = vector3(4.0, 4.0, 4.5), normal = WALL_N, entity = walker }
done = W.start(function() return placement.Entity({ keys = 'editor', hints = false }) end)
W.settle()
assert(W.lastState().entity == walker and not W.outlines[walker], 'any type without `types`; a ped is never outlined')
W.press(BACK)
W.frame()
ok, res = done()
assert(ok and res == nil, 'BACKSPACE cancels Entity')

-- Builders chained on one thread (the next starts as soon as one answers): only the running session's
-- loop draws and reads keys, and every state event and end event names its session.
W.aim = { coords = vector3(1.0, 1.0, 10.0), normal = FLOOR_N }
W.events = {}
local first
done = W.start(function()
    first = placement.Coord({ keys = 'editor', hints = false })
    return placement.Coord({ keys = 'editor', hints = false })
end)
W.settle()
local sessionA = W.lastState().session
assert(type(sessionA) == 'number', 'the state event names its session')
W.press(LMB)
W.frame()
assert(first and first.x == 1.0, 'the first Coord answered')
W.frame()
local sessionB = W.lastState() and W.lastState().session
local endA
for _, e in ipairs(W.events) do
    if e.name == 'olink:client:placement:state' and e.data.active == false then endA = e.data end
end
assert(endA and endA.session == sessionA, 'the first session ends with its own number')
W.frame()
local live
for i = #W.events, 1, -1 do
    local d = W.events[i].data
    if d.active then live = d break end
end
assert(live.session == sessionA + 1, 'the second session has the next number')
local spheres = 0
for _, mk in ipairs(W.markers) do if mk.kind == 28 then spheres = spheres + 1 end end
assert(spheres == 2, 'only one loop draws: one point marker')
W.settle()
W.aim = { coords = vector3(2.0, 2.0, 10.0), normal = FLOOR_N }
W.frame()
W.press(LMB)
W.frame()
ok, res = done()
assert(ok and res.x == 2.0, 'the second Coord answers its own LMB')
assert(W.lastState().active == false and W.lastState().session == sessionA + 1, 'its end names it too')

-- With the free camera flying, the aim leaves from it, not from the gameplay camera.
placement.StartFreecam({ x = 50.0, y = 50.0, z = 20.0, rx = -10.0, rz = 0.0 })
W.rays = {}
done = W.start(function() return placement.Coord({ keys = 'editor', hints = false }) end)
W.frame()
local ray = W.rays[#W.rays]
assert(ray and W.near(ray.from.x, 50.0) and W.near(ray.from.z, 20.0), 'the aim leaves from the free camera')
W.press(BACK)
W.settle()
W.press(BACK)
W.frame()
placement.StopFreecam()

-- `marker`: with no model to load, a marker is held and the mount still applies.
W.aim = { coords = vector3(5.0, 2.0, 12.0), normal = WALL_N }
W.markers = {}
done = W.start(function()
    return placement.GhostObject({ keys = 'editor', hints = false, marker = true, surfaces = { wall = 'mount' },
        mount = { back = { 0.0, 1.0, 0.0 }, plate = { 0.0, 0.0, 0.0 } } })
end)
W.settle()
local drawn = false
for _, mk in ipairs(W.markers) do if mk.kind == 28 and W.near(mk.x, 5.0) then drawn = true end end
assert(drawn and placement.IsActive(), 'with no model, a marker is held on the aim')
W.press(LMB)
W.frame()
ok, res = done()
m = PlacementSurface.Matrix(res.rx, res.ry, res.rz)
back = PlacementSurface.Apply(m, { 0.0, 1.0, 0.0 })
assert(ok and W.near(res.x, 5.0) and W.near(back[1], -1.0), 'and it is mounted square to the wall')
assert(placement.GhostObject({ keys = 'editor', hints = false }) == nil, 'without `marker` no model still answers nil at once')

W.rawprint('Placement hand mode passed: surfaces, mount, adopt, editor keys, state event with at, heading, pan and session, Coord heading, GhostPed, Entity, chained sessions, free camera aim.')
