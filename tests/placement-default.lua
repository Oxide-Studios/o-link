-- Pins of what every existing placement builder does when a caller passes none of the new options
-- (the 36 callers across the resources pass none): same keys, same card, same answers, no hand mode
-- and no state event. Coord (LMB answers x, y, z; RMB, ESC and BACKSPACE cancel; ENTER opens the
-- gizmo), GhostObject (maxDistance refuses LMB, the anchor answer), GhostPed (feet on the hit through
-- SetEntityCoords, the raw hit answered), GhostVehicle, GhostScreen (default even with keys =
-- 'editor'), Entity() with no options, Polygon({}) (its own camera, 18 places, 22 saves).
dofile('tests/placement-world.lua')
W.load()

local P = olink.placement
local FLOOR_N = vector3(0.0, 0.0, 1.0)

-- Spies: hand mode and the new builders must never run for these calls.
-- (Guarded, so the same pins also run against the module as it was before hand mode existed.)
local handRuns = 0
if PlacementHand then
    local realRun, realEntity = PlacementHand.Run, PlacementHand.Entity
    PlacementHand.Run = function(...) handRuns = handRuns + 1 return realRun(...) end
    PlacementHand.Entity = function(...) handRuns = handRuns + 1 return realEntity(...) end
end
if PlacementPath then
    local realPolygon = PlacementPath.Polygon
    PlacementPath.Polygon = function(...) handRuns = handRuns + 1 return realPolygon(...) end
end
local gizmo = nil
PlacementGizmo.Begin = function(o) gizmo = o return true end

local function at(x, y, z, entity) W.aim = { coords = vector3(x, y, z), normal = FLOOR_N, entity = entity } end

local function lastCard() return W.hints[#W.hints] end

local function lines(card)
    local out = {}
    for _, line in ipairs(card.lines) do
        local parts = {}
        for _, seg in ipairs(line) do parts[#parts + 1] = seg.key .. '=' .. seg.desc .. '/' .. seg.tone end
        out[#out + 1] = table.concat(parts, ' ')
    end
    return table.concat(out, ' | ')
end

-- Coord: the old card, LMB answers x, y, z (no w), and the old cancel keys.
at(1.23456, 2.0, 3.0)
local done = W.start(function() return P.Coord() end)
local card = lastCard()
assert(card.icon == 'pin' and card.label == 'Position' and card.phase == 'Aim' and card.phaseHot == false, 'the Coord card head')
assert(lines(card) == 'Enter=fine-tune/green LMB=confirm/green | RMB / ESC / Bksp=cancel/neutral', 'the Coord card lines are as before')
W.frame()
W.press(24)
W.frame()
local ok, res = done()
assert(ok and res.x == 1.2346 and res.y == 2.0 and res.z == 3.0 and res.w == nil, 'LMB answers x, y, z to 4 decimals, no heading')
for _, key in ipairs({ 25, 200, 202 }) do
    done = W.start(function() return P.Coord() end)
    W.press(key)
    W.frame()
    ok, res = done()
    assert(ok and res == nil, 'RMB, ESC and BACKSPACE cancel Coord at once')
end

-- ENTER opens the gizmo (fine-tune), whose outcome ends the session.
done = W.start(function() return P.Coord() end)
W.frame()
W.press(201)
W.frame()
assert(gizmo and gizmo.rotate == false and gizmo.matrix.x == 1.23456, 'ENTER opens the gizmo on the aim, without rotation for Coord')
assert(lastCard().phase == 'Fine-tune', 'the card says fine-tune')
gizmo.onDone('cancel')
W.frame()
ok, res = done()
assert(ok and res == nil, 'the gizmo cancel ends it')
gizmo = nil

-- GhostObject: the old card, maxDistance refuses LMB far away, the anchor and heading answered.
local SAFE = joaat('prop_ld_int_safe_01')
at(50.0, 0.0, 0.0)
done = W.start(function() return P.GhostObject({ model = 'prop_ld_int_safe_01', maxDistance = 10.0, zOffset = 0.5 }) end)
card = lastCard()
assert(card.icon == 'cube' and card.label == 'Object', 'the GhostObject card head')
assert(lines(card) == 'Scroll=rotate/pink Shift+Scroll=rotate fine/pink | Enter=fine-tune/green LMB=confirm/green | RMB / ESC / Bksp=cancel/neutral',
    'the GhostObject card lines are as before')
W.frame()
assert(W.outlineColor[1] == 230 and W.outlineColor[2] == 70, 'out of reach the outline is the Invalid color')
W.press(24)
W.frame()
assert(not done(), 'LMB out of reach is ignored')
at(3.0, 0.0, 0.0)
W.frame()
W.press(15)
W.frame()
W.press(24)
W.frame()
ok, res = done()
assert(ok and res.x == 3.0 and res.z == 0.5 and res.w == 5.0 and res.rx == nil and res.surface == nil, 'the anchor (hit + zOffset) and heading, nothing new')

-- GhostPed: feet on the hit through SetEntityCoords, the raw hit answered, the player's heading first.
W.ents[W.PLAYER].heading = 40.0
at(4.0, 5.0, 6.0)
done = W.start(function() return P.GhostPed({ model = 'a_m_y_business_03', zOffset = 0.3 }) end)
W.frame()
local pedEntity
for e, s in pairs(W.ents) do if s.type == 1 and e ~= W.PLAYER then pedEntity = e end end
local ghost = W.ents[pedEntity]
assert(ghost.setBy == 'coords' and ghost.coords.z == 6.3 and ghost.heading == 40.0, 'the preview stands on the hit lifted by zOffset, facing like the player')
assert(lastCard().icon == 'user' and lastCard().label == 'Character', 'the GhostPed card head')
W.press(24)
W.frame()
ok, res = done()
assert(ok and res.z == 6.0 and res.w == 40.0 and not W.ents[pedEntity], 'the raw hit is answered and the ghost removed')
W.ents[W.PLAYER].heading = 0.0

-- GhostVehicle: on the hit, its heading answered.
at(7.0, 8.0, 9.0)
done = W.start(function() return P.GhostVehicle({ model = 'adder', initialHeading = 120.0 }) end)
W.frame()
local car
for e, s in pairs(W.ents) do if s.type == 2 then car = e end end
assert(W.ents[car].setBy == 'coords' and W.ents[car].coords.z == 9.0 and W.ents[car].heading == 120.0, 'the vehicle preview is on the hit')
W.press(24)
W.frame()
ok, res = done()
assert(ok and res.x == 7.0 and res.w == 120.0, 'GhostVehicle answers as before')
assert(P.GhostVehicle({}) == nil, 'GhostVehicle without a model answers nil')

-- GhostScreen ignores keys = 'editor': screens always run as before.
at(1.0, 1.0, 1.0)
done = W.start(function() return P.GhostScreen({ keys = 'editor', width = 2.0, height = 1.0, zOffset = 0.5 }) end)
assert(lastCard().icon == 'screen', 'the screen card')
W.frame()
W.press(24)
W.frame()
ok, res = done()
assert(ok and res.width == 2.0 and res.height == 1.0 and res.pitch == 0.0 and res.z == 0.5, 'GhostScreen answers size, tilt and the anchor below')

-- Entity() with no options: the old picker, the old answer.
local prop = W.spawn(3, joaat('prop_box'), 2.0, 2.0, 2.0)
W.ents[prop].heading = 15.0
at(2.0, 2.0, 2.0, prop)
done = W.start(function() return P.Entity() end)
W.frame()
assert(W.outlines[prop], 'the aimed object is outlined')
W.press(24)
W.frame()
ok, res = done()
assert(ok and res.x == 2.0 and res.w == 15.0 and res.rx == nil and res.model == nil, 'Entity answers origin and heading only')

-- Polygon({}): its own camera, the ped hidden as before, 18 places a point, 22 saves 3 or more.
W.ents[W.PLAYER].coords = vector3(0.0, 0.0, 0.0)
local camsBefore = #W.cams
done = W.start(function() return P.Polygon({}) end)
assert(#W.cams == camsBefore + 1 and W.rendering == true, 'Polygon makes its own camera')
assert(W.ents[W.PLAYER].visible == false and W.ents[W.PLAYER].frozen == true, 'it hides and freezes the ped as before')
for _, p in ipairs({ { 0.0, 0.0 }, { 4.0, 0.0 }, { 4.0, 4.0 } }) do
    at(p[1], p[2], 1.0)
    W.press(18)
    W.frame()
end
assert(lastCard().label == 'Zone Builder' and lastCard().phase == 'Place', 'the Polygon card as before')
W.press(22)
W.frame()
ok, res = done()
assert(ok and #res.shape == 3 and res.minZ == -2.0 and res.maxZ == 4.0, 'Space saves the shape, 6 m thick around the points')
assert(W.ents[W.PLAYER].visible == true and W.ents[W.PLAYER].frozen == false and W.rendering == false, 'the ped and camera come back')
done = W.start(function() return P.Polygon({ existing = { shape = { { x = 0, y = 0, z = 1 } }, minZ = 0, maxZ = 2 } }) end)
W.press(200)
W.frame()
ok, res = done()
assert(ok and res == nil, 'ESC cancels Polygon')

-- None of these ran hand mode or sent the state event.
assert(handRuns == 0, 'hand mode never ran')
for _, e in ipairs(W.events) do
    assert(e.name ~= 'olink:client:placement:state', 'no state event was sent')
end
assert(not P.IsActive(), 'nothing is left running')

W.rawprint('Placement default pins passed: Coord, the gizmo, GhostObject, GhostPed, GhostVehicle, GhostScreen, Entity and Polygon unchanged without the new options.')
