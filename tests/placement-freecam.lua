-- The free camera (modules/placement/freecam.lua) through olink.placement: Start, a second Start
-- refused, flying along the view with W, A, S, D, SHIFT and CTRL at its speed, holding still while a
-- NUI page has the mouse, the scroll wheel's speed unless a builder took it, the ped frozen, without
-- collision and hidden on this screen only, SetFreecam read back in the same frame, Stop's pose and
-- the ped let go (or held with holdFrozen), and the starting resource's stop landing it.
dofile('tests/placement-world.lua')
W.load()
local P = olink.placement

local function near(a, b) return math.abs(a - b) < 1e-6 end

assert(P.GetFreecam() == nil, 'no pose before it flies')
assert(P.StartFreecam({ x = 10.0, y = 20.0, z = 30.0, rx = 0.0, rz = 0.0, speed = 2.0 }) == true, 'it starts')
assert(P.StartFreecam({ x = 0.0, y = 0.0, z = 0.0 }) == false, 'a second start is refused')
local ped = W.ents[W.PLAYER]
assert(ped.frozen == true and ped.collision == false, 'the ped is frozen, without collision')
assert(near(ped.coords.z, 29.0), 'the ped waits a metre under the camera')
assert(W.rendering == true, 'the scripted camera renders')

-- Flying: W along the view at its speed (frame time 1/60 is one step of `speed` metres).
W.hold[32] = true
W.frame()
W.hold[32] = nil
local pose = P.GetFreecam()
assert(near(pose.x, 10.0) and near(pose.y, 22.0) and near(pose.z, 30.0), 'W flies forward 2 m at speed 2')
assert(W.hiddenLocally and W.allDisabled, 'hidden on this screen, controls disabled')
assert(near(ped.coords.y, 22.0), 'the ped travels under it')
W.hold[35] = true
W.hold[21] = true
W.frame()
W.hold[35], W.hold[21] = nil, nil
pose = P.GetFreecam()
assert(near(pose.x, 12.0) and near(pose.z, 32.0), 'D flies right, SHIFT up')
W.hold[34], W.hold[36], W.hold[33] = true, true, true
W.frame()
W.hold[34], W.hold[36], W.hold[33] = nil, nil, nil
pose = P.GetFreecam()
assert(near(pose.x, 10.0) and near(pose.y, 20.0) and near(pose.z, 30.0), 'A, CTRL and S fly back')

-- Turned to heading 90 and looking 30 degrees down, W flies along that view.
P.SetFreecam({ x = 0.0, y = 0.0, z = 10.0, rx = -30.0, rz = 90.0 })
pose = P.GetFreecam()
assert(near(pose.x, 0.0) and near(pose.z, 10.0) and pose.rz == 90.0 and pose.rx == -30.0, 'SetFreecam reads back in the same frame')
W.hold[32] = true
W.frame()
W.hold[32] = nil
pose = P.GetFreecam()
assert(near(pose.x, -2.0 * math.cos(math.rad(30))) and near(pose.y, 0.0) and near(pose.z, 10.0 - 2.0 * math.sin(math.rad(30))), 'W follows the view')

-- The mouse turns it; a NUI page holding the mouse holds it still.
W.mouse = { [1] = 1.0, [2] = 0.0 }
W.frame()
assert(near(P.GetFreecam().rz, 85.0), 'the mouse turns it')
W.nui = true
local before = P.GetFreecam()
W.hold[32] = true
W.frame()
W.hold[32] = nil
W.nui = false
W.mouse = nil
local after = P.GetFreecam()
assert(near(before.x, after.x) and near(before.y, after.y) and near(before.rz, after.rz), 'a NUI page with the mouse holds it still')

-- The scroll wheel sets the speed, unless a builder took it.
W.hold[15] = true
W.frame()
W.hold[15] = nil
assert(near(P.GetFreecam().speed, 2.5), 'scroll up is faster')
PlacementFreecam.TakeScroll(true)
W.hold[14] = true
W.frame()
W.hold[14] = nil
assert(near(P.GetFreecam().speed, 2.5), 'taken, the wheel does not change it')
PlacementFreecam.TakeScroll(false)
W.hold[14] = true
for _ = 1, 40 do W.frame() end
W.hold[14] = nil
assert(near(P.GetFreecam().speed, 0.1), 'it never goes below 0.1')

-- Stop answers the last pose, lets the ped go and stops rendering.
local last = P.GetFreecam()
local stopped = P.StopFreecam()
assert(stopped and near(stopped.x, last.x) and near(stopped.rz, last.rz), 'Stop answers the last pose')
assert(ped.frozen == false and ped.collision == true and W.rendering == false and P.GetFreecam() == nil, 'the ped is let go')
assert(P.StopFreecam() == nil, 'a second stop does nothing')
W.frame()

-- holdFrozen keeps the ped frozen for the caller to set down.
P.StartFreecam({ x = 1.0, y = 1.0, z = 1.0 })
P.StopFreecam({ holdFrozen = true, instant = true })
assert(ped.frozen == true and ped.collision == true, 'holdFrozen keeps it frozen')
FreezeEntityPosition(W.PLAYER, false)

-- With no place given it starts where the gameplay camera is.
W.gameplay.coords, W.gameplay.rot = vector3(5.0, 6.0, 7.0), vector3(-10.0, 0.0, 45.0)
P.StartFreecam()
pose = P.GetFreecam()
assert(near(pose.x, 5.0) and near(pose.z, 7.0) and pose.rz == 45.0 and pose.rx == -10.0, 'it starts from the gameplay camera')

-- The resource that started it stopping lands it; another resource stopping does not.
for _, fn in ipairs(W.handlers.onResourceStop or {}) do fn('oxide-weather') end
assert(P.GetFreecam() ~= nil, 'another resource stopping leaves it flying')
for _, fn in ipairs(W.handlers.onResourceStop or {}) do fn(W.invoker) end
assert(P.GetFreecam() == nil and ped.frozen == false, 'its owner stopping lands it')

-- A builder in the default layout while it flies: SHIFT flies up and is not the fine key, ALT is, in
-- what the builder reads and in its state event. Landed mid-session, SHIFT is the fine key again.
local PGUP, SHIFT, ALT, RMB, H = 10, 21, 19, 25, 74
W.aim = { coords = vector3(3.0, 3.0, 0.0), normal = vector3(0.0, 0.0, 1.0) }
P.StartFreecam({ x = 0.0, y = 0.0, z = 10.0, rx = -45.0, rz = 0.0, speed = 1.0 })
local done = W.start(function() return P.Line({ hints = false }) end)
W.settle()
local fine = W.keysOf(W.lastState()).fine
assert(fine and fine.keys == 'ALT' and W.keysOf(W.lastState()).fly, 'flying, the state event offers ALT for fine steps')
local z0 = P.GetFreecam().z
W.hold[SHIFT] = true
W.press(PGUP)
W.frame()
W.hold[SHIFT] = nil
assert(P.GetFreecam().z > z0, 'SHIFT flies up')
assert(W.near(W.lastState().raised, 0.05), 'and PgUp raises a whole step: SHIFT is not the fine key')
W.hold[ALT] = true
W.press(PGUP)
W.frame()
W.hold[ALT] = nil
assert(W.near(W.lastState().raised, 0.06), 'ALT makes it 1 cm')
P.StopFreecam({ instant = true })
W.frame()
fine = W.keysOf(W.lastState()).fine
assert(fine and fine.keys == 'SHIFT' and not W.keysOf(W.lastState()).fly, 'landed, the state event offers SHIFT again')
W.hold[SHIFT] = true
W.press(PGUP)
W.frame()
W.hold[SHIFT] = nil
assert(W.near(W.lastState().raised, 0.07), 'and SHIFT makes it 1 cm')
W.press(RMB)
W.frame()
local ok, res = done()
assert(ok and res == nil, 'RMB cancels')

-- o-link's own card says the same: ALT behind H while it flies, never SHIFT.
local function cardKeys()
    local out = {}
    for _, line in ipairs(W.hints[#W.hints].lines) do
        for _, seg in ipairs(line) do out[#out + 1] = seg end
    end
    return out
end
P.StartFreecam({ x = 0.0, y = 0.0, z = 10.0 })
done = W.start(function() return P.Line() end)
W.settle()
W.press(H)
W.frame()
local fines, shift = 0, false
for _, seg in ipairs(cardKeys()) do
    if seg.desc == 'placement.key.fine' then
        fines = fines + 1
        assert(seg.key == 'ALT', 'the card\'s fine key is ALT while it flies')
    end
    if seg.key == 'SHIFT' then shift = true end
end
assert(fines == 1 and not shift, 'the card lists the fine key once and SHIFT nowhere')
W.press(RMB)
W.frame()
ok, res = done()
assert(ok and res == nil, 'RMB cancels')
P.StopFreecam({ instant = true })

W.rawprint('Placement free camera passed: start, refused restart, flying along the view, NUI hold, scroll speed, taken wheel, ped carried and let go, holdFrozen, owner stop, the default fine key while flying.')
