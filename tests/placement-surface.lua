-- The pure math of modules/placement/surface.lua: which surface a normal is, rotation order 2 and
-- its inverse, quaternions, mounting a wall prop and a camera on a wall, a floor and a ceiling (a
-- dome too), panning about the plate, what turning does where, and how far a prop stands off a wall.
dofile('modules/placement/surface.lua')
local S = PlacementSurface

local function near(a, b, eps) return math.abs(a - b) <= (eps or 1e-4) end
local function wrap(a) return (a + 180.0) % 360.0 - 180.0 end

-- Kind: above 0.7 a floor, below -0.7 a ceiling, else a wall.
assert(S.Kind({ x = 0, y = 0, z = 1 }) == 'floor' and S.Kind({ x = 0, y = 0, z = 0.71 }) == 'floor', 'up is a floor')
assert(S.Kind({ x = 0, y = 0, z = 0.7 }) == 'wall' and S.Kind({ x = 1, y = 0, z = 0 }) == 'wall', 'level and 0.7 are walls')
assert(S.Kind({ x = 0, y = 0, z = -0.71 }) == 'ceiling' and S.Kind({ x = 0, y = 0, z = -0.7 }) == 'wall', 'down is a ceiling')
assert(S.Kind(nil) == 'wall' and S.Kind({ 0, 0, 1 }) == 'floor', 'no normal reads as a wall; arrays work too')

-- Matrix and Euler are each other's inverse (pitch inside +-90).
local rng = 12345
local function rand(lo, hi)
    rng = (rng * 1103515245 + 12345) % 2147483648
    return lo + (hi - lo) * rng / 2147483648
end
for _ = 1, 200 do
    local rx, ry, rz = rand(-85, 85), rand(-179, 179), rand(0, 359.9)
    local x, y, z = S.Euler(S.Matrix(rx, ry, rz))
    assert(near(x, rx, 1e-6) and near(wrap(y - ry), 0, 1e-6) and near(wrap(z - rz), 0, 1e-6), 'Euler undoes Matrix')
end
-- Matrix is a proper rotation: heading 90 turns +y (forward) to -x, as SetEntityHeading does.
local fwd = S.Apply(S.Matrix(0, 0, 90), { 0, 1, 0 })
assert(near(fwd[1], -1) and near(fwd[2], 0), 'heading 90 faces -x')

-- Quat: a rotation's quaternion turns vectors exactly as its matrix does.
local function quatRotate(q, v)
    local tx = 2.0 * (q[2] * v[3] - q[3] * v[2])
    local ty = 2.0 * (q[3] * v[1] - q[1] * v[3])
    local tz = 2.0 * (q[1] * v[2] - q[2] * v[1])
    return { v[1] + q[4] * tx + (q[2] * tz - q[3] * ty), v[2] + q[4] * ty + (q[3] * tx - q[1] * tz), v[3] + q[4] * tz + (q[1] * ty - q[2] * tx) }
end
for _ = 1, 200 do
    local m = S.Matrix(rand(-89, 89), rand(-180, 180), rand(0, 360))
    local q = S.Quat(m)
    assert(near(q[1] ^ 2 + q[2] ^ 2 + q[3] ^ 2 + q[4] ^ 2, 1.0, 1e-9), 'a unit quaternion')
    for _, v in ipairs({ { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 }, { 0.3, -0.5, 0.8 } }) do
        local a, b = S.Apply(m, v), quatRotate(q, v)
        assert(near(a[1], b[1], 1e-9) and near(a[2], b[2], 1e-9) and near(a[3], b[3], 1e-9), 'Quat matches Matrix')
    end
end
-- Each branch of the conversion: identity, and turns of 180 about x, y and z.
for _, m in ipairs({ S.Matrix(0, 0, 0), S.Matrix(0, 0, 180), S.Matrix(0, 180, 0), { 1, 0, 0, 0, -1, 0, 0, 0, -1 } }) do
    local q = S.Quat(m)
    local a = quatRotate(q, { 0.2, 0.7, -0.4 })
    local b = S.Apply(m, { 0.2, 0.7, -0.4 })
    assert(near(a[1], b[1], 1e-9) and near(a[2], b[2], 1e-9) and near(a[3], b[3], 1e-9), 'Quat handles half turns')
end

-- Entry: vectors as { x, y, z } or arrays; back and front made unit; no back, no entry.
local e = S.Entry({ back = { x = 0, y = 2, z = 0 }, plate = { 0.1, 0.2, 0.3 }, front = { 0, -3, 0 }, dome = true })
assert(near(e.back[2], 1) and near(e.front[2], -1) and e.plate[3] == 0.3 and e.dome == true, 'Entry normalises')
assert(S.Entry({ plate = { 0, 0, 0 } }) == nil and S.Entry({ back = { 0, 0, 0 } }) == nil and S.Entry(nil) == nil, 'no back, no entry')
assert(S.Entry({ back = { 0, 1, 0 } }).plate[1] == 0.0 and S.Entry({ back = { 0, 1, 0 } }).front == nil, 'plate defaults to the origin, front to none')

-- A wall prop (its back +y, plate on that side) hung on a wall facing +x: back into the wall, upright,
-- the plate on the hit.
local board = S.Entry({ back = { 0, 1, 0 }, plate = { 0.02, 0.05, 0.01 } })
local hit = { x = 10.0, y = 5.0, z = 2.0 }
for _, n in ipairs({ { x = 1, y = 0, z = 0 }, { x = 0, y = -1, z = 0 }, { x = 0.6, y = 0.8, z = 0 }, { x = 0.7, y = 0, z = 0.5 } }) do
    local at = S.Mount(board, hit, n, 0.0, 0.0)
    local m = S.Matrix(at.rx, at.ry, at.rz)
    local back = S.Apply(m, board.back)
    local len = math.sqrt(n.x ^ 2 + n.y ^ 2 + n.z ^ 2)
    assert(near(back[1], -n.x / len, 1e-3) and near(back[2], -n.y / len, 1e-3) and near(back[3], -n.z / len, 1e-3), 'its back is into the wall')
    local plate = S.Apply(m, board.plate)
    assert(near(at.x + plate[1], hit.x, 2e-3) and near(at.y + plate[2], hit.y, 2e-3) and near(at.z + plate[3], hit.z, 2e-3), 'its plate is on the hit')
    if n.z == 0 then
        assert(near(S.Apply(m, { 0, 0, 1 })[3], 1.0, 1e-3), 'it hangs upright on a vertical wall')
    end
end
assert(S.Turns(board, 'wall') == nil and S.Turns(board, 'floor') == 'heading' and S.Turns(board, 'ceiling') == 'heading', 'a wall prop does not turn on a wall')

-- A camera made for ceilings (back +z, lens forward and down).
local cam = S.Entry({ back = { 0, 0, 1 }, plate = { 0, 0, 0.022 }, front = { 0, -0.966, -0.259 } })
assert(S.Turns(cam, 'wall') == 'pan', 'a camera on a wall pans')
local function frontHeading(at, entry)
    local f = S.Apply(S.Matrix(at.rx, at.ry, at.rz), entry.front)
    return math.deg(math.atan(-f[1], f[2])) % 360.0, f
end
-- On a ceiling its front looks along the heading, its plate on the ceiling.
for _, h in ipairs({ 0, 45, 90, 200, 359 }) do
    local at = S.Mount(cam, { x = 0, y = 0, z = 5 }, { x = 0, y = 0, z = -1 }, h, 0.0)
    local heading = frontHeading(at, cam)
    assert(near(wrap(heading - h), 0, 0.01), 'on a ceiling the lens looks along the heading')
    local m = S.Matrix(at.rx, at.ry, at.rz)
    local back = S.Apply(m, cam.back)
    assert(near(back[3], 1, 1e-3), 'its back is into the ceiling')
    assert(near(at.z + S.Apply(m, cam.plate)[3], 5, 1e-3), 'its plate is on the ceiling')
end
-- On a floor too, upside down from the ceiling.
local floorAt = S.Mount(cam, { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 1 }, 120, 0.0)
assert(near(wrap(frontHeading(floorAt, cam) - 120), 0, 0.01), 'on a floor the lens looks along the heading')
assert(near(S.Apply(S.Matrix(floorAt.rx, floorAt.ry, floorAt.rz), cam.back)[3], -1, 1e-3), 'its back is into the floor')
-- On a wall: back into the wall, lens down the wall; the heading does not matter; pan turns it about
-- the vertical through the plate.
local wall = { x = 0, y = -1, z = 0 }
local straight = S.Mount(cam, hit, wall, 0.0, 0.0)
local other = S.Mount(cam, hit, wall, 123.0, 0.0)
assert(near(straight.rx, other.rx) and near(straight.ry, other.ry) and near(straight.rz, other.rz), 'on a wall the heading is not read')
local _, lens = frontHeading(straight, cam)
assert(lens[3] < 0 and lens[2] < 0, 'the lens looks out of the wall (along its normal) and down')
local panned = S.Mount(cam, hit, wall, 0.0, 30.0)
local mp = S.Matrix(panned.rx, panned.ry, panned.rz)
local platePanned = S.Apply(mp, cam.plate)
assert(near(panned.x + platePanned[1], hit.x, 2e-3) and near(panned.y + platePanned[2], hit.y, 2e-3), 'a pan keeps the plate on the hit')
assert(near(wrap(frontHeading(panned, cam) - frontHeading(straight, cam)), 30, 0.05), 'pan turns the lens 30 degrees')
-- An entry with no front hangs with its -y down when its back is vertical.
local plain = S.Entry({ back = { 0, 0, 1 }, plate = { 0, 0, 0 } })
local hung = S.Mount(plain, hit, wall, 0.0, 0.0)
assert(S.Apply(S.Matrix(hung.rx, hung.ry, hung.rz), { 0, -1, 0 })[3] < -0.99, 'with no front, -y hangs down the wall')

-- A dome: its front faces the surface it is mounted on, so it looks away from it instead.
local dome = S.Entry({ back = { 0, 0, -1 }, plate = { 0, 0.012, 0 }, front = { 0, 0, -1 }, dome = true })
local onCeiling = S.Mount(dome, { x = 0, y = 0, z = 4 }, { x = 0, y = 0, z = -1 }, 60, 0.0)
local plainDome = S.Entry({ back = { 0, 0, -1 }, plate = { 0, 0.012, 0 }, front = { 0, 0, -1 } })
local noDome = S.Mount(plainDome, { x = 0, y = 0, z = 4 }, { x = 0, y = 0, z = -1 }, 60, 0.0)
local mdome = S.Matrix(onCeiling.rx, onCeiling.ry, onCeiling.rz)
assert(near(S.Apply(mdome, dome.back)[3], 1, 1e-3), 'a dome mounts with its back into the ceiling')
-- Without the dome flag a front straight along the back has no level heading, so -y sets it.
assert(near(wrap(frontHeading(noDome, { front = { 0, -1, 0 } }) - 60), 0, 0.01), 'without a dome, -y takes the heading')
assert(near(wrap(frontHeading(onCeiling, { front = { 0, -1, 0 } }) - 60), 0, 0.01), 'a dome looking into its own mount turns by its -y')
-- A dome on a pole over the ground (back down, front down): it looks away from the ground, so the
-- level heading again comes from -y, never from a lens pointing into the floor.
local pole = S.Mount(dome, { x = 0, y = 0, z = 0 }, { x = 0, y = 0, z = 1 }, 300, 0.0)
assert(near(wrap(frontHeading(pole, { front = { 0, -1, 0 } }) - 300), 0, 0.01), 'a dome on the ground turns by its -y')

-- Rounding as stored: 4 decimals for position, 3 for angles, rz in [0, 360).
local at = S.Mount(board, { x = 1.234567, y = 2.345678, z = 3.456789 }, { x = 1, y = 0, z = 0 }, 0, 0)
assert(at.x == tonumber(('%.4f'):format(at.x)) and at.rz >= 0 and at.rz < 360, 'positions to 4 decimals, rz wrapped')

-- Standoff: how far an origin must stand off a wall facing (nx, ny) for its bounds to stay out.
local bounds = { min = { -0.4, -0.3, -0.6 }, max = { 0.4, 0.3, 0.6 } }
assert(near(S.Standoff(bounds, { rx = 0, ry = 0, rz = 0 }, 1, 0), 0.4), 'facing +x it stands off by its half width')
assert(near(S.Standoff(bounds, { rx = 0, ry = 0, rz = 90 }, 1, 0), 0.3), 'turned 90 it stands off by its half depth')
assert(near(S.Standoff(bounds, { rx = 0, ry = 0, rz = 0 }, 0, 2), 0.3), 'the wall normal is made unit')
assert(near(S.Standoff(bounds, { rx = 0, ry = 0, rz = 45 }, 1, 0), (0.4 + 0.3) * math.sqrt(0.5)), 'turned 45 its corner sets it')
assert(S.Standoff({ min = { 0.1, 0.1, 0 }, max = { 0.5, 0.5, 1 } }, { rx = 0, ry = 0, rz = 0 }, 1, 0) == 0.0, 'never less than 0')
assert(S.Standoff(nil, { rx = 0, ry = 0, rz = 0 }, 1, 0) == 0.0 and S.Standoff(bounds, { rx = 0, ry = 0, rz = 0 }, 0, 0) == 0.0, 'no bounds or no wall: 0')

print('Placement surface math passed: kinds, order 2 rotations, quaternions, wall, floor, ceiling and dome mounts, pan, turning, standoff.')
