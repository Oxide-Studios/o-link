-- The Line builder (modules/placement/line.lua): the start, then the end; BACKSPACE on the end goes
-- back to the start, on the start cancels; without `stack` one line; with `stack` the next line waits
-- a gap above the last (LMB adds it, PgUp and PgDn change the gap, ALT finer, clamped, BACKSPACE
-- takes the last back and with none left the first is placed again, ENTER answers them all); a fixed
-- `from`; `max`; the lines it was given drawn; and the state event it sends.
dofile('tests/placement-world.lua')
W.load()

local LMB, ENTER, BACK, PGUP, PGDN, ALT, RMB = 24, 201, 194, 10, 11, 19, 25
local FLOOR_N = vector3(0.0, 0.0, 1.0)
local Line = olink.placement.Line
assert(PlacementLine.Line == Line, 'Line is registered on the namespace')

local function at(x, y, z) W.aim = { coords = vector3(x, y, z), normal = FLOOR_N } end

-- No stack: the start, then the end, answers one line.
at(1.0, 2.0, 3.0)
local done = W.start(function() return Line({ keys = 'editor', hints = false }) end)
W.settle()
local state = W.lastState()
assert(state.builder == 'line' and state.phase == 'start' and state.count == 0 and state.at.x == 1.0, 'it starts by asking for the start')
local keys = W.keysOf(state)
assert(keys.confirm and keys.back and keys.pin and keys.nudge and keys.raise and keys.fine and keys.more and not keys.add, 'start keys')
W.press(ENTER)
W.frame()
state = W.lastState()
assert(state.phase == 'end' and state.from.x == 1.0 and state.from.z == 3.0, 'ENTER sets the start')
at(4.0, 2.0, 3.0)
W.press(BACK)
W.frame()
assert(W.lastState().phase == 'start' and W.lastState().from == nil, 'BACKSPACE on the end goes back to the start')
at(1.0, 2.0, 3.0)
W.press(LMB)
W.frame()
at(4.0, 2.0, 3.0)
W.frame()
W.press(LMB)
W.frame()
local ok, res = done()
assert(ok and #res == 1 and res[1].from.x == 1.0 and res[1].to.x == 4.0 and res[1].to.z == 3.0, 'without a stack one line is answered')
assert(W.lastState().active == false, 'the end is announced')

-- BACKSPACE on the start cancels.
done = W.start(function() return Line({ keys = 'editor', hints = false }) end)
W.settle()
W.press(BACK)
W.frame()
ok, res = done()
assert(ok and res == nil, 'BACKSPACE on the start cancels')

-- The start and end follow the hand: PgUp raises the held point, F pins it.
at(0.0, 0.0, 1.0)
done = W.start(function() return Line({ keys = 'editor', hints = false }) end)
W.settle()
W.press(PGUP)
W.frame()
W.press(LMB)
W.frame()
assert(W.near(W.lastState().from.z, 1.05), 'PgUp raised the start 5 cm')
at(2.0, 0.0, 1.0)
W.frame()
W.press(LMB)
W.frame()
ok, res = done()
assert(W.near(res[1].to.z, 1.0), 'a new point starts unraised')

-- A stack: the next line waits a gap above the last.
local existing = { { from = { x = 9.0, y = 9.0, z = 1.0 }, to = { x = 9.0, y = 10.0, z = 1.0 } } }
at(0.0, 0.0, 1.0)
done = W.start(function() return Line({ keys = 'editor', hints = false, stack = {}, max = 4, existing = existing }) end)
W.settle()
local drewExisting = false
for _, l in ipairs(W.lines) do if l.a.x == 9.0 and l.b.y == 10.0 then drewExisting = true end end
assert(drewExisting, 'the lines it was given are drawn')
W.press(LMB)
W.frame()
at(3.0, 0.0, 1.0)
W.frame()
W.press(LMB)
W.frame()
state = W.lastState()
assert(state.phase == 'stack' and state.count == 1 and state.gap == 0.25 and state.at == nil, 'the stack waits, gap 0.25 m; no held point')
keys = W.keysOf(state)
assert(keys.add and keys.add.keys == 'LMB' and keys.finish and keys.finish.keys == 'ENTER' and keys.back and keys.gap, 'stack keys')
assert(not keys.pin and not keys.nudge and not keys.raise and not keys.confirm, 'no fine-tuning keys in the stack')
W.press(LMB)
W.frame()
assert(W.lastState().count == 2, 'LMB adds the next line')
W.press(PGUP)
W.frame()
assert(W.lastState().gap == 0.3, 'PgUp makes the gap 5 cm bigger')
W.hold[ALT] = true
W.press(PGDN)
W.frame()
W.hold[ALT] = nil
assert(W.lastState().gap == 0.29, 'ALT makes it 1 cm')
W.press(LMB)
W.frame()
W.press(LMB)
W.frame()
assert(W.lastState().count == 4 and W.lastState().full == true, 'four lines: full')
local sounds = W.sounds
W.press(LMB)
W.frame()
assert(W.lastState().count == 4 and W.sounds == sounds + 1, 'max refuses a fifth')
W.press(BACK)
W.frame()
assert(W.lastState().count == 3 and W.lastState().phase == 'stack', 'BACKSPACE takes the last one back')
W.press(ENTER)
W.frame()
ok, res = done()
assert(ok and #res == 3, 'ENTER answers them all')
assert(W.near(res[2].from.z, 1.25) and W.near(res[2].to.z, 1.25) and W.near(res[3].from.z, 1.54), 'each copy is the last raised by the gap')
assert(res[3].from.x == 0.0 and res[3].to.x == 3.0, 'copies keep the first line\'s ends')

-- The gap stays between its bounds; taking every line back places the first again.
at(0.0, 0.0, 1.0)
done = W.start(function() return Line({ keys = 'editor', hints = false, stack = { gap = 0.1, min = 0.05, max = 0.15 } }) end)
W.settle()
W.press(LMB)
W.frame()
W.press(LMB)
W.frame()
for _ = 1, 3 do
    W.press(PGUP)
    W.frame()
end
assert(W.lastState().gap == 0.15, 'the gap stops at its max')
for _ = 1, 4 do
    W.press(PGDN)
    W.frame()
end
assert(W.lastState().gap == 0.05, 'and at its min')
W.press(BACK)
W.frame()
assert(W.lastState().phase == 'start' and W.lastState().count == 0, 'with none left the first is placed again')
W.press(BACK)
W.frame()
ok, res = done()
assert(ok and res == nil, 'then BACKSPACE cancels')

-- A fixed start: only the end is placed, and BACKSPACE on it cancels.
at(5.0, 5.0, 1.0)
done = W.start(function() return Line({ keys = 'editor', hints = false, from = { x = 1.0, y = 1.0, z = 1.0 } }) end)
W.settle()
assert(W.lastState().phase == 'end' and W.lastState().from.x == 1.0 and W.lastState().fixed == true, 'with `from` it asks for the end, and says the start is fixed')
W.press(LMB)
W.frame()
ok, res = done()
assert(ok and res[1].from.x == 1.0 and res[1].to.x == 5.0, 'from the fixed start to the aim')
done = W.start(function() return Line({ keys = 'editor', hints = false, from = { x = 1.0, y = 1.0, z = 1.0 } }) end)
W.settle()
W.press(BACK)
W.frame()
ok, res = done()
assert(ok and res == nil, 'BACKSPACE on a fixed start\'s end cancels')

-- The default layout: LMB places, RMB cancels; it draws o-link's card.
W.hints = {}
done = W.start(function() return Line() end)
W.settle()
assert(W.hints[#W.hints] and W.hints[#W.hints].visible, 'without hints = false it shows the card')
W.press(RMB)
W.frame()
ok, res = done()
assert(ok and res == nil, 'RMB cancels in the default layout')

W.rawprint('Placement Line passed: start, end, back, cancel, stack with gap, ALT, bounds, max, take back, fixed start, existing, state event, default layout.')
