-- How a held prop sits on the surface it is aimed at (GhostObject's `surfaces` and `mount` options).
-- Pure math, no natives, so tests/placement-surface.lua checks it directly.
--
-- Rotations are GTA's rotation order 2 (SetEntityRotation(entity, rx, ry, rz, 2)), as 3 by 3
-- row-major matrices. Model axes: x right, y forward, z up.
--
-- A mount entry, in the model's own axes:
--   back    the direction from the model into the surface its back is made for (a wall prop's back,
--           a camera's mounting plate)
--   plate   the middle of that back face: the point that touches the surface
--   front   optional: the direction its useful side faces (a camera's lens). Default -y
--   dome    optional: the front sits inside a dome; when it faces the surface it is mounted on, it
--           looks away from it instead
--
-- PlacementSurface: Kind(normal), Matrix(rx, ry, rz), Euler(m), Mount(entry, hit, normal, heading,
-- pan), Turns(entry, kind), Standoff(bounds, rotation, nx, ny), Entry(raw)

PlacementSurface = {}

local S = PlacementSurface
local rad, deg = math.rad, math.deg
local sin, cos, asin, atan, sqrt, abs = math.sin, math.cos, math.asin, math.atan, math.sqrt, math.abs

local FRONT = { 0.0, -1.0, 0.0 }
local Z = { 0.0, 0.0, 1.0 }
local FLOOR = 0.7

local function num(v) return tonumber(v) or 0.0 end

local function unit(v)
    local l = sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
    if l < 1e-9 then return nil end
    return { v[1] / l, v[2] / l, v[3] / l }
end

local function vec(v)
    if type(v) ~= 'table' and type(v) ~= 'vector3' then return nil end
    local x, y, z = tonumber(v.x or v[1]), tonumber(v.y or v[2]), tonumber(v.z or v[3])
    if not (x and y and z) then return nil end
    return { x + 0.0, y + 0.0, z + 0.0 }
end

local function apply(m, v)
    return { m[1] * v[1] + m[2] * v[2] + m[3] * v[3], m[4] * v[1] + m[5] * v[2] + m[6] * v[3], m[7] * v[1] + m[8] * v[2] + m[9] * v[3] }
end

local function mul(a, b)
    local out = {}
    for r = 0, 2 do
        for c = 1, 3 do
            out[r * 3 + c] = a[r * 3 + 1] * b[c] + a[r * 3 + 2] * b[3 + c] + a[r * 3 + 3] * b[6 + c]
        end
    end
    return out
end

local function cross(a, b)
    return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] }
end

local function dot(a, b) return a[1] * b[1] + a[2] * b[2] + a[3] * b[3] end

-- Rotation by `angle` degrees about the unit `axis` (right hand).
local function axisAngle(axis, angle)
    local a = rad(angle)
    local c, s, t = cos(a), sin(a), 1.0 - cos(a)
    local x, y, z = axis[1], axis[2], axis[3]
    return {
        t * x * x + c, t * x * y - s * z, t * x * z + s * y,
        t * x * y + s * z, t * y * y + c, t * y * z - s * x,
        t * x * z - s * y, t * y * z + s * x, t * z * z + c,
    }
end

-- The shortest rotation taking unit `u` onto unit `v`.
local function between(u, v)
    local axis = cross(u, v)
    local s, c = sqrt(dot(axis, axis)), dot(u, v)
    if s < 1e-9 then
        if c > 0 then return { 1, 0, 0, 0, 1, 0, 0, 0, 1 } end
        local side = abs(u[3]) < 0.9 and cross(u, Z) or cross(u, { 1.0, 0.0, 0.0 })
        return axisAngle(unit(side), 180.0)
    end
    return axisAngle({ axis[1] / s, axis[2] / s, axis[3] / s }, deg(atan(s, c)))
end

local function wrapAngle(a)
    a = (a + 180.0) % 360.0 - 180.0
    if a == -180.0 then a = 180.0 end
    return a
end

local function headingOf(v)
    return deg(atan(-v[1], v[2])) % 360.0
end

---'floor', 'ceiling' or 'wall' for a surface facing `normal`.
function S.Kind(normal)
    local z = num(normal and (normal.z or normal[3]))
    if z > FLOOR then return 'floor' end
    if z < -FLOOR then return 'ceiling' end
    return 'wall'
end

---The rotation matrix of SetEntityRotation(rx, ry, rz, 2).
function S.Matrix(rx, ry, rz)
    local x, y, z = rad(num(rx)), rad(num(ry)), rad(num(rz))
    local sx, cx = sin(x), cos(x)
    local sy, cy = sin(y), cos(y)
    local sz, cz = sin(z), cos(z)
    return {
        cz * cy - sz * sx * sy, -sz * cx, cz * sy + sz * sx * cy,
        sz * cy + cz * sx * sy,  cz * cx, sz * sy - cz * sx * cy,
        -cx * sy,                sx,      cx * cy,
    }
end

---The order 2 angles (rx, ry, rz in degrees) of a rotation matrix, the inverse of Matrix. At
---rx = +-90 the matrix fixes only rz + ry, and ry is 0.
function S.Euler(m)
    local sx = math.max(-1.0, math.min(1.0, m[8]))
    local rx = asin(sx)
    local cx = cos(rx)
    local ry, rz
    if abs(cx) < 1e-6 then
        ry = 0.0
        rz = atan(m[4], m[1])
    else
        ry = atan(-m[7], m[9])
        rz = atan(-m[2], m[5])
    end
    return deg(rx), deg(ry), deg(rz) % 360.0
end

local function round(v, places)
    local m = 10 ^ places
    return math.floor(v * m + 0.5) / m
end

local function transform(pos, m)
    local rx, ry, rz = S.Euler(m)
    return { x = round(pos[1], 4), y = round(pos[2], 4), z = round(pos[3], 4), rx = round(rx, 3), ry = round(ry, 3), rz = round(rz, 3) % 360.0 }
end

---A mount entry from a caller's data (vectors as { x, y, z } or { 1, 2, 3 }), or nil.
function S.Entry(raw)
    if type(raw) ~= 'table' then return nil end
    local back, plate = vec(raw.back), vec(raw.plate) or { 0.0, 0.0, 0.0 }
    back = back and unit(back)
    if not back then return nil end
    local front = vec(raw.front)
    front = front and unit(front) or nil
    return { back = back, plate = plate, front = front, dome = raw.dome == true }
end

-- The level heading a model turned by `m` faces with its front (see the header for a dome).
local function lookHeading(m, e)
    local look = apply(m, e.front or FRONT)
    if e.dome then
        local back = apply(m, e.back)
        if dot(look, back) > 0.7 then look = { -back[1], -back[2], -back[3] } end
    end
    local flat = sqrt(look[1] * look[1] + look[2] * look[2])
    if flat > (e.dome and 0.3 or 1e-6) then return headingOf(look) end
    return headingOf(apply(m, FRONT))
end

-- The roll about `n` (degrees) that maximises a score of the form a cos + b sin + c.
local function bestRoll(score)
    local f0, f90, f180 = score(0.0), score(90.0), score(180.0)
    local c = (f0 + f180) / 2.0
    return deg(atan(f90 - c, f0 - c))
end

---The transform that mounts `entry` with its plate on the surface `hit` faces (`normal`, towards the
---aim), its back into the surface. On a floor or a ceiling its front's level heading is `heading`.
---On a wall an entry whose back lies level stays upright; one whose back is up or down hangs with its
---front down the wall (its -y down when the front points straight out). `pan` then turns it about
---the vertical through the plate.
function S.Mount(entry, hit, normal, heading, pan)
    local e = entry
    local n = unit({ num(normal and normal.x), num(normal and normal.y), num(normal and normal.z) }) or { 0.0, 0.0, 1.0 }
    local kind = S.Kind({ z = n[3] })
    local align = between(e.back, { -n[1], -n[2], -n[3] })
    local function rolled(phi) return mul(axisAngle(n, phi), align) end
    local m
    if kind == 'wall' then
        local upright = abs(e.back[3]) < 0.5
        local front = e.front or FRONT
        m = rolled(bestRoll(function(phi)
            local r = rolled(phi)
            if upright then return apply(r, Z)[3] end
            return -apply(r, front)[3] - 0.01 * apply(r, FRONT)[3]
        end))
        if pan and pan ~= 0 then m = mul(axisAngle(Z, pan), m) end
    else
        local base = rolled(0.0)
        local turn = wrapAngle(num(heading) - lookHeading(base, e))
        m = mul(axisAngle(Z, turn), base)
    end
    local plate = apply(m, e.plate)
    return transform({ num(hit.x) - plate[1], num(hit.y) - plate[2], num(hit.z) - plate[3] }, m)
end

---What turning does to a mounted entry on a surface of `kind`: 'heading' (floor, ceiling), 'pan'
---(a wall, when the entry has a front of its own) or nil (a wall prop on its wall does not turn).
function S.Turns(entry, kind)
    if kind ~= 'wall' then return 'heading' end
    if entry and entry.front then return 'pan' end
    return nil
end

---How far in front of a wall facing (nx, ny) a model's origin must stand so its bounds, turned by
---`rotation` { rx, ry, rz }, stay out of the wall: never less than 0. `bounds` is
---{ min = { x, y, z }, max = { x, y, z } }.
function S.Standoff(bounds, rotation, nx, ny)
    if not (bounds and bounds.min and bounds.max) then return 0.0 end
    local len = sqrt(nx * nx + ny * ny)
    if len < 1e-6 then return 0.0 end
    nx, ny = nx / len, ny / len
    local m = S.Matrix(rotation.rx, rotation.ry, rotation.rz)
    local deepest = 0.0
    for _, cx in ipairs({ bounds.min[1], bounds.max[1] }) do
        for _, cy in ipairs({ bounds.min[2], bounds.max[2] }) do
            for _, cz in ipairs({ bounds.min[3], bounds.max[3] }) do
                local p = apply(m, { cx, cy, cz })
                deepest = math.max(deepest, -(p[1] * nx + p[2] * ny))
            end
        end
    end
    return deepest
end

---The quaternion { x, y, z, w } of a rotation matrix (SetEntityQuaternion takes it).
function S.Quat(m)
    local tr = m[1] + m[5] + m[9]
    local x, y, z, w
    if tr > 0 then
        local s = sqrt(tr + 1.0) * 2.0
        w = 0.25 * s
        x = (m[8] - m[6]) / s
        y = (m[3] - m[7]) / s
        z = (m[4] - m[2]) / s
    elseif m[1] > m[5] and m[1] > m[9] then
        local s = sqrt(1.0 + m[1] - m[5] - m[9]) * 2.0
        w = (m[8] - m[6]) / s
        x = 0.25 * s
        y = (m[2] + m[4]) / s
        z = (m[3] + m[7]) / s
    elseif m[5] > m[9] then
        local s = sqrt(1.0 + m[5] - m[1] - m[9]) * 2.0
        w = (m[3] - m[7]) / s
        x = (m[2] + m[4]) / s
        y = 0.25 * s
        z = (m[6] + m[8]) / s
    else
        local s = sqrt(1.0 + m[9] - m[1] - m[5]) * 2.0
        w = (m[4] - m[2]) / s
        x = (m[3] + m[7]) / s
        y = (m[6] + m[8]) / s
        z = 0.25 * s
    end
    return { x, y, z, w }
end

S.Apply = apply
S.Mul = mul
