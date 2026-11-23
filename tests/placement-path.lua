-- The Path builder and Polygon in hand mode (modules/placement/path.lua). Path: LMB adds a point,
-- ENTER finishes (with at least `min`), BACKSPACE takes the last point back and cancels with none,
-- `max` refuses more. Polygon with keys = 'editor': corners added on the nearest edge, an aimed
-- corner picked up and put down (pinned when picked up through something), BACKSPACE puts a carried
-- corner back, takes the last change back and cancels with nothing left, DELETE removes the aimed
-- corner, PgUp and PgDn the height (ALT finer, and the fine key offered with no corner carried),
-- ENTER saves 3 corners or more as { shape, minZ, maxZ }, and an existing area loads.
dofile('tests/placement-world.lua')
W.load()

local LMB, ENTER, BACK, DELETE, PGUP, PGDN, ALT, F = 24, 201, 194, 178, 10, 11, 19, 23
local FLOOR_N = vector3(0.0, 0.0, 1.0)
local Path, Polygon = olink.placement.Path, olink.placement.Polygon

local function at(x, y, z) W.aim = { coords = vector3(x, y, z), normal = FLOOR_N } end

local function offered(state, action)
    local n = 0
    for _, k in ipairs(state.keys or {}) do if k.action == action then n = n + 1 end end
    return n
end

---------------------------------------------------------------------------------------------------
-- Path
---------------------------------------------------------------------------------------------------

at(0.0, 0.0, 1.0)
local done = W.start(function() return Path({ keys = 'editor', hints = false, min = 2, max = 3, loop = true,
    existing = { { x = 9.0, y = 9.0, z = 1.0 }, { x = 9.0, y = 12.0, z = 1.0 } } }) end)
W.settle()
local state = W.lastState()
assert(state.builder == 'path' and state.phase == 'points' and state.count == 0 and state.min == 2, 'Path asks for points')
local keys = W.keysOf(state)
assert(keys.add and keys.add.keys == 'LMB' and keys.finish and keys.finish.keys == 'ENTER' and keys.back, 'Path keys')
assert(keys.pin and keys.nudge and keys.raise and offered(state, 'fine') == 1, 'points can be fine-tuned; the fine key offered once')
local drewExisting = false
for _, l in ipairs(W.lines) do if l.a.x == 9.0 and l.b.y == 12.0 then drewExisting = true end end
assert(drewExisting, 'the points it was given are drawn')
W.press(LMB)
W.frame()
local sounds = W.sounds
W.press(ENTER)
W.frame()
assert(not done() and W.sounds == sounds + 1, 'ENTER with fewer than min points is refused')
at(2.0, 0.0, 1.0)
W.frame()
W.press(LMB)
W.frame()
at(2.0, 2.0, 1.0)
W.frame()
W.press(LMB)
W.frame()
assert(W.lastState().count == 3 and W.lastState().full == true, 'three points: full')
at(5.0, 5.0, 1.0)
W.frame()
W.press(LMB)
W.frame()
assert(W.lastState().count == 3, 'max refuses a fourth')
W.press(BACK)
W.frame()
assert(W.lastState().count == 2, 'BACKSPACE takes the last point back')
W.press(ENTER)
W.frame()
local ok, res = done()
assert(ok and #res == 2 and res[1].x == 0.0 and res[2].x == 2.0 and res[2].z == 1.0, 'ENTER answers the points in order')

done = W.start(function() return Path({ keys = 'editor', hints = false }) end)
W.settle()
W.press(LMB)
W.frame()
W.press(BACK)
W.frame()
assert(not done() and W.lastState().count == 0, 'BACKSPACE with one point takes it back')
W.press(BACK)
W.frame()
ok, res = done()
assert(ok and res == nil, 'BACKSPACE with none cancels')

-- A point placed raised with PgUp; the next starts unraised and follows again.
at(0.0, 0.0, 1.0)
done = W.start(function() return Path({ keys = 'editor', hints = false, min = 1 }) end)
W.settle()
W.press(PGUP)
W.frame()
W.press(LMB)
W.frame()
W.press(F)
W.frame()
assert(W.lastState().pinned == true, 'F pins the next point')
W.press(ENTER)
W.frame()
ok, res = done()
assert(ok and #res == 1 and W.near(res[1].z, 1.05), 'the point went down where PgUp raised it')

---------------------------------------------------------------------------------------------------
-- Polygon in hand mode
---------------------------------------------------------------------------------------------------

-- EdgeFor: a new corner goes on the edge nearest to it.
local square = { vector3(0, 0, 0), vector3(4, 0, 0), vector3(4, 4, 0), vector3(0, 4, 0) }
assert(PlacementPath.EdgeFor(square, vector3(2, -1, 0)) == 1, 'below the first edge: after corner 1')
assert(PlacementPath.EdgeFor(square, vector3(5, 2, 0)) == 2, 'right of the second edge: after corner 2')
assert(PlacementPath.EdgeFor(square, vector3(-1, 2, 0)) == 4, 'left of the closing edge: after the last corner')
assert(PlacementPath.EdgeFor({ vector3(0, 0, 0) }, vector3(1, 1, 0)) == 1, 'one corner: after it')
assert(PlacementPath.EdgeFor({ vector3(0, 0, 0), vector3(4, 0, 0) }, vector3(4, 4, 0)) == 2, 'two corners: the third goes last, in click order')

-- The gameplay camera looks along +y from (0, -10, 1.5): a corner at x = 0, z = 1.5 is aimed at.
W.gameplay.coords, W.gameplay.rot = vector3(0.0, -10.0, 1.5), vector3(0.0, 0.0, 0.0)
at(-3.0, -3.0, 0.0)
done = W.start(function() return Polygon({ keys = 'editor', hints = false }) end)
W.settle()
state = W.lastState()
assert(state.builder == 'polygon' and state.phase == 'corners' and state.count == 0 and state.height == 6.0, 'a new area: no corners, 6 m high')
keys = W.keysOf(state)
assert(keys.add and keys.height and keys.finish and keys.back and not keys.remove and not keys.pin, 'corner keys')
assert(not keys.nudge and not keys.raise and keys.fine and keys.fine.keys == 'ALT' and keys.fine.more == true and offered(state, 'fine') == 1,
    'with no corner carried the fine key is offered once, folded, because it makes the height step smaller; no nudge or raise')
W.press(LMB)
W.frame()
at(3.0, -3.0, 0.0)
W.frame()
W.press(LMB)
W.frame()
local sounds2 = W.sounds
W.press(ENTER)
W.frame()
assert(not done() and W.sounds == sounds2 + 1, 'ENTER with two corners is refused')
at(3.0, 3.0, 0.0)
W.frame()
W.press(LMB)
W.frame()
at(-3.0, 3.0, 0.0)
W.frame()
W.press(LMB)
W.frame()
assert(W.lastState().count == 4, 'four corners')
-- A corner added on the nearest edge (between corners 1 and 2), not at the end.
at(0.0, -4.0, 0.0)
W.frame()
W.press(LMB)
W.frame()
W.press(PGDN)
W.frame()
W.hold[ALT] = true
W.press(PGDN)
W.frame()
W.hold[ALT] = nil
assert(W.near(W.lastState().height, 5.7), 'PgDn 25 cm, ALT 5 cm')
W.press(ENTER)
W.frame()
ok, res = done()
assert(ok and #res.shape == 5, 'ENTER saves the corners')
assert(res.shape[2].x == 0.0 and res.shape[2].y == -4.0 and res.shape[3].x == 3.0, 'the new corner went between corners 1 and 2')
assert(W.near(res.minZ, -2.85) and W.near(res.maxZ, 2.85), 'the height is centred on the corners\' average height')

-- An existing area: points without z take the middle of minZ and maxZ, the height comes along.
local existing = { points = { { x = 0.0, y = 0.0 }, { x = 4.0, y = 0.0 }, { x = 4.0, y = 4.0 }, { x = 0.0, y = 4.0 } }, minZ = 1.0, maxZ = 4.0 }
at(10.0, 10.0, 0.0)
done = W.start(function() return Polygon({ keys = 'editor', hints = false, existing = existing }) end)
W.settle()
assert(W.lastState().count == 4 and W.lastState().height == 3.0, 'the area loads with its height')
W.press(ENTER)
W.frame()
ok, res = done()
assert(ok and res.shape[1].z == 2.5 and res.minZ == 1.0 and res.maxZ == 4.0, 'saved unchanged it answers what it was given')

-- Picking a corner up, putting it down, putting it back, DELETE, and BACKSPACE taking changes back.
local aimedArea = { shape = { { x = 0.0, y = 0.0, z = 1.5 }, { x = 4.0, y = 0.0, z = 1.5 }, { x = 4.0, y = 4.0, z = 1.5 }, { x = -4.0, y = 4.0, z = 1.5 } }, minZ = 0.0, maxZ = 3.0 }
at(0.0, 0.5, 1.5)
done = W.start(function() return Polygon({ keys = 'editor', hints = false, existing = aimedArea }) end)
W.settle()
state = W.lastState()
assert(state.aimed == 1 and W.keysOf(state).remove, 'the corner straight ahead is aimed; DELETE is offered')
W.press(LMB)
W.frame()
state = W.lastState()
assert(state.carrying == true and state.phase == 'corner' and W.keysOf(state).pin, 'LMB picks it up; it can be fine-tuned')
assert(W.keysOf(state).nudge and W.keysOf(state).raise and offered(state, 'fine') == 1, 'carried: pin, nudge, raise and the fine key once')
at(1.0, 1.0, 1.5)
W.frame()
W.press(LMB)
W.frame()
assert(not W.lastState().carrying, 'LMB puts it down')
-- Picked up again through something more than a metre away: it stays pinned where it is.
W.gameplay.coords = vector3(1.0, -10.0, 1.5)
at(1.0, 20.0, 1.5)
W.frame()
assert(W.lastState().aimed == 1, 'the moved corner is aimed')
W.press(LMB)
W.frame()
assert(W.lastState().pinned == true and W.lastState().at.y == 1.0, 'picked up through something far, it stays pinned')
W.press(BACK)
W.frame()
assert(not W.lastState().carrying, 'BACKSPACE puts the carried corner back')
W.press(DELETE)
W.frame()
assert(W.lastState().count == 3, 'DELETE removes the aimed corner')
W.press(PGUP)
W.frame()
assert(W.lastState().height == 3.25, 'PgUp raises the height')
W.press(BACK)
W.frame()
assert(W.lastState().height == 3.0, 'BACKSPACE takes the height back')
W.press(BACK)
W.frame()
assert(W.lastState().count == 4, 'and the removed corner')
W.press(BACK)
W.frame()
W.press(ENTER)
W.frame()
ok, res = done()
assert(ok and res.shape[1].x == 0.0 and res.shape[1].y == 0.0, 'and the move: the area is as it came')

done = W.start(function() return Polygon({ keys = 'editor', hints = false }) end)
W.settle()
W.press(BACK)
W.frame()
ok, res = done()
assert(ok and res == nil, 'BACKSPACE with nothing to take back cancels')

-- `max` refuses more corners.
local sounds = W.sounds
done = W.start(function() return Polygon({ keys = 'editor', hints = false, max = 3 }) end)
W.settle()
for i, p in ipairs({ { 0.0, 0.0 }, { 10.0, 0.0 }, { 10.0, 10.0 }, { 0.0, 10.0 } }) do
    at(p[1], p[2], 1.0)
    W.frame()
    W.press(LMB)
    W.frame()
end
assert(W.lastState().count == 3 and W.sounds > sounds, 'the fourth corner is refused with max = 3')
W.press(ENTER)
W.frame()
ok, res = done()
assert(ok and #res.shape == 3, 'three corners answered')

W.rawprint('Placement Path and Polygon passed: points, min, max, take back, cancel, raise, pin; corners on the nearest edge, pick up, pinned pick-up, put back, delete, height, undo, existing area.')
