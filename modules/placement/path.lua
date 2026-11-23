-- Path builder (olink.placement.Path) and Polygon in hand mode. Both run in hand mode (hand.lua):
-- the aimed point follows the free camera or the gameplay camera, and pin, nudge and raise
-- fine-tune it.
--
-- Path: click each point in order. Keys (editor layout): LMB adds a point, ENTER finishes,
-- BACKSPACE takes the last point back and cancels when none is left.
--   opts = { keys?, hints?, ray?, min = 2, max?, loop? (draw it closed), existing? = { points } (drawn
--   faint) }. Returns { { x, y, z }, ... } or nil.
--
-- Polygon with `keys = 'editor'` (or any hand option): the corners of an area. LMB on a corner picks
-- it up (pinned where it is when the aimed surface is more than 1 m from it) and LMB again puts it
-- down; LMB anywhere else adds a corner on the nearest edge; DELETE
-- removes the aimed corner; PgUp and PgDn change the height; ENTER saves (3 corners at least);
-- BACKSPACE takes the last change back, puts a picked-up corner back, and cancels when there is
-- nothing to take back. `existing` = { shape | points, minZ, maxZ } loads an area to edit; `max`
-- refuses more corners.
--   Returns { shape = { { x, y, z }, ... }, minZ, maxZ }: the height spans `maxZ - minZ`, centred
--   on the corners' average height, as the default Polygon builder answers.

if not PlacementHand then return end

PlacementPath = {}

local H = PlacementHand

local HEIGHT_DEFAULT, HEIGHT_MIN, HEIGHT_MAX = 6.0, 0.5, 50.0
local HEIGHT_STEP, HEIGHT_FINE = 0.25, 0.05
local CORNER_RADIUS = 0.35
local FOLLOW_NEAR = 1.0
local AIM_RANGE = 80.0

local function Core() return PlacementCore end
local function Keys() return PlacementKeys end

local function r4(v) return tonumber(('%.4f'):format(v)) + 0.0 end
local function plain(p) return { x = r4(p.x), y = r4(p.y), z = r4(p.z) } end

local function line(a, b, role, alpha)
    local r, g, b2 = Core().Color(role)
    DrawLine(a.x + 0.0, a.y + 0.0, a.z + 0.0, b.x + 0.0, b.y + 0.0, b.z + 0.0, r, g, b2, alpha)
end

local function dot(p, role, size, alpha)
    local r, g, b = Core().Color(role)
    DrawMarker(28, p.x + 0.0, p.y + 0.0, p.z + 0.0, 0, 0, 0, 0, 0, 0, size, size, size, r, g, b, alpha, false, false, 2, false, nil, nil, false)
end

local function points(list)
    local out = {}
    for _, p in ipairs(type(list) == 'table' and list or {}) do
        local v = H.Point(p)
        if v then out[#out + 1] = v end
    end
    return out
end

local function drawChain(list, role, alpha, closed)
    for i = 2, #list do line(list[i - 1], list[i], role, alpha) end
    if closed and #list > 2 then line(list[#list], list[1], role, alpha // 2) end
end

---------------------------------------------------------------------------------------------------
-- Path
---------------------------------------------------------------------------------------------------

function PlacementPath.Path(o)
    o = type(o) == 'table' and o or {}
    local p = Core().Begin()
    if not p then return nil end
    local hand = H.Hand('path', o)
    hand.brandSpec = { icon = 'pin', label = locale('placement.brand.path') }
    local min = math.max(1, math.floor(tonumber(o.min) or 2))
    local max = tonumber(o.max)
    local existing = points(o.existing)
    local placed = {}

    local function step(h, now)
        local L = h.layout
        if Keys().Pressed(L, 'more') then h.more = not h.more end
        if Keys().Pressed(L, 'cancel') then return Core().Resolve(nil) end
        if Keys().Pressed(L, 'back') then
            if #placed == 0 then return Core().Resolve(nil) end
            placed[#placed] = nil
            return
        end
        if Keys().Pressed(L, 'finish') then
            if #placed < min then return H.Refuse() end
            local out = {}
            for i, v in ipairs(placed) do out[i] = plain(v) end
            return Core().Resolve(out)
        end
        if Keys().Pressed(L, 'add') then
            if not h.pos or (max and #placed >= max) then return H.Refuse() end
            placed[#placed + 1] = vector3(h.pos.x, h.pos.y, h.pos.z)
            h.follow, h.raised = true, 0.0
            return
        end
        H.Fine(h, now)
    end

    local function paint(h)
        drawChain(existing, 'Marker', 110, o.loop == true)
        drawChain(placed, 'Marker', 230, o.loop == true)
        for i, v in ipairs(placed) do dot(v, 'Marker', i == 1 and 0.22 or 0.15, 230) end
        if h.pos then
            if #placed > 0 then line(placed[#placed], h.pos, 'Selected', 200) end
            H.DrawPoint(h.pos)
        end
    end

    local function tell(h)
        local label = H.Label
        local main = {
            { action = 'add', label = label('add_point') },
            { action = 'finish', label = label('finish') },
            { action = 'back', label = label(#placed > 0 and 'take_back_point' or 'cancel') },
        }
        if h.layout == 'default' then main[#main + 1] = { action = 'cancel', label = label('cancel') } end
        H.Announce(h, {
            builder = 'path', phase = 'points', keys = H.Offer(h, main, true), count = #placed, min = min,
            full = (max and #placed >= max) or nil,
        }, 'points')
    end

    H.Loop(hand, step, paint, tell)
    return Citizen.Await(p)
end

---------------------------------------------------------------------------------------------------
-- Polygon in hand mode
---------------------------------------------------------------------------------------------------

local function loadArea(existing)
    local out, height = {}, HEIGHT_DEFAULT
    if type(existing) ~= 'table' then return out, height end
    local minZ, maxZ = tonumber(existing.minZ), tonumber(existing.maxZ)
    local mid = (minZ and maxZ) and (minZ + maxZ) / 2.0 or nil
    if minZ and maxZ and maxZ - minZ >= HEIGHT_MIN then height = maxZ - minZ end
    for _, p in ipairs(type(existing.shape or existing.points) == 'table' and (existing.shape or existing.points) or {}) do
        local x, y = tonumber(p.x or p[1]), tonumber(p.y or p[2])
        local z = tonumber(p.z or p[3]) or mid
        if x and y and z then out[#out + 1] = vector3(x + 0.0, y + 0.0, z + 0.0) end
    end
    return out, height
end

-- The index after which a new corner at `p` goes: the edge nearest to it, or the end while there are
-- fewer than three corners, so the first three keep the order they were clicked in.
local function edgeFor(corners, p)
    local n = #corners
    if n < 3 then return n end
    local best, at = nil, n
    for i = 1, n do
        local a, b = corners[i], corners[i % n + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local len2 = dx * dx + dy * dy
        local t = len2 > 0 and math.max(0.0, math.min(1.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / len2)) or 0.0
        local ex, ey = a.x + dx * t - p.x, a.y + dy * t - p.y
        local d = ex * ex + ey * ey
        if not best or d < best then best, at = d, i end
    end
    return at
end

PlacementPath.EdgeFor = edgeFor

-- The corner nearest the middle of the screen, within a small angle of it.
local function aimedCorner(corners, skip)
    local from, fwd = H.Camera()
    local best, bestScore
    for i, c in ipairs(corners) do
        if i ~= skip then
            local to = c - from
            local dist = #to
            if dist > 0.05 and dist <= AIM_RANGE then
                local cos = (to.x * fwd.x + to.y * fwd.y + to.z * fwd.z) / dist
                local angle = math.deg(math.acos(math.max(-1.0, math.min(1.0, cos))))
                local limit = math.max(1.0, math.deg(math.atan(CORNER_RADIUS, dist)))
                if angle <= limit then
                    local score = angle / limit + dist / AIM_RANGE * 0.2
                    if not bestScore or score < bestScore then best, bestScore = i, score end
                end
            end
        end
    end
    return best
end

local function copy(list)
    local out = {}
    for i, v in ipairs(list) do out[i] = vector3(v.x, v.y, v.z) end
    return out
end

function PlacementPath.Polygon(o)
    o = type(o) == 'table' and o or {}
    local p = Core().Begin()
    if not p then return nil end
    local hand = H.Hand('polygon', o)
    hand.brandSpec = { icon = 'polygon', label = locale('placement.brand.polygon') }
    local corners, height = loadArea(o.existing)
    local max = tonumber(o.max)
    local history = {}
    local carried = nil      -- { index, was }

    local function remember()
        history[#history + 1] = { corners = copy(corners), height = height }
    end

    local function step(h, now)
        local L = h.layout
        local fine = Keys().Held(L, 'fine')
        if Keys().Pressed(L, 'more') then h.more = not h.more end
        if Keys().Pressed(L, 'cancel') then return Core().Resolve(nil) end
        h.aimed = not carried and aimedCorner(corners) or nil
        if Keys().Pressed(L, 'back') then
            if carried then
                corners[carried.index] = carried.was
                carried = nil
                table.remove(history)
                return
            end
            local last = table.remove(history)
            if not last then return Core().Resolve(nil) end
            corners, height = last.corners, last.height
            return
        end
        if Keys().Pressed(L, 'finish') then
            if carried or #corners < 3 then return H.Refuse() end
            local shape, sum = {}, 0.0
            for i, c in ipairs(corners) do
                shape[i] = plain(c)
                sum = sum + c.z
            end
            local avg = sum / #corners
            return Core().Resolve({
                shape = shape,
                minZ = tonumber(('%.2f'):format(avg - height / 2)) + 0.0,
                maxZ = tonumber(('%.2f'):format(avg + height / 2)) + 0.0,
            })
        end
        if Keys().Pressed(L, 'add') then
            if carried then
                if not h.pos then return H.Refuse() end
                corners[carried.index] = vector3(h.pos.x, h.pos.y, h.pos.z)
                carried = nil
                h.follow, h.raised = true, 0.0
                return
            end
            if h.aimed then
                remember()
                local corner = corners[h.aimed]
                carried = { index = h.aimed, was = corner }
                -- Aimed by angle, a corner can float in front of what the ray hits: it then stays
                -- pinned where it is until moved, instead of jumping onto that surface.
                h.follow = h.hit ~= nil and #(h.hit - corner) <= FOLLOW_NEAR
                h.raised = 0.0
                if not h.follow then h.pos = corner end
                return
            end
            if not h.pos or (max and #corners >= max) then return H.Refuse() end
            remember()
            table.insert(corners, edgeFor(corners, h.pos) + 1, vector3(h.pos.x, h.pos.y, h.pos.z))
            h.follow, h.raised = true, 0.0
            return
        end
        if h.aimed and Keys().Pressed(L, 'remove') then
            remember()
            table.remove(corners, h.aimed)
            return
        end
        local grow = Keys().Step(L, 'height', now)
        if grow ~= 0 and not carried then
            remember()
            height = math.max(HEIGHT_MIN, math.min(HEIGHT_MAX, height + grow * (fine and HEIGHT_FINE or HEIGHT_STEP)))
            return
        end
        if carried then H.Fine(h, now) end
        if carried and h.pos then corners[carried.index] = vector3(h.pos.x, h.pos.y, h.pos.z) end
    end

    local function paint(h)
        h.aimed = not carried and aimedCorner(corners) or nil
        local half = height / 2
        local n = #corners
        local sum = 0.0
        for _, c in ipairs(corners) do sum = sum + c.z end
        local avg = n > 0 and sum / n or 0.0
        for i, c in ipairs(corners) do
            local role = (carried and carried.index == i or h.aimed == i) and 'Selected' or 'Marker'
            dot(c, role, 0.18, 220)
            line(vector3(c.x, c.y, avg - half), vector3(c.x, c.y, avg + half), role, 200)
        end
        if n >= 2 then
            for i = 1, n do
                local a, b = corners[i], corners[i % n + 1]
                line(vector3(a.x, a.y, avg + half), vector3(b.x, b.y, avg + half), 'Marker', 200)
                line(vector3(a.x, a.y, avg - half), vector3(b.x, b.y, avg - half), 'Marker', 200)
            end
        end
        if n >= 3 then
            local r, g, b = Core().Color('Marker')
            for i = 2, n - 1 do
                local a, c1, c2 = corners[1], corners[i], corners[i + 1]
                DrawPoly(a.x, a.y, avg + half, c1.x, c1.y, avg + half, c2.x, c2.y, avg + half, r, g, b, 50)
                DrawPoly(c2.x, c2.y, avg + half, c1.x, c1.y, avg + half, a.x, a.y, avg + half, r, g, b, 50)
            end
        end
        if h.pos and not h.aimed then
            local r, g, b = Core().Color('Cursor')
            DrawMarker(28, h.pos.x, h.pos.y, h.pos.z, 0, 0, 0, 0, 0, 0, 0.1, 0.1, 0.1, r, g, b, 220, false, true, 2, false, nil, nil, false)
        end
    end

    local function tell(h)
        local label = H.Label
        local main = {}
        if carried then
            main[#main + 1] = { action = 'add', label = label('drop_corner') }
            main[#main + 1] = { action = 'back', label = label('put_back') }
        else
            main[#main + 1] = { action = 'add', label = label(h.aimed and 'pick_corner' or 'add_corner') }
            if h.aimed then main[#main + 1] = { action = 'remove', label = label('remove_corner') } end
            main[#main + 1] = { action = 'height', label = label('height', height) }
            main[#main + 1] = { action = 'finish', label = label('save') }
            main[#main + 1] = { action = 'back', label = label(#history > 0 and 'take_back' or 'cancel') }
        end
        if h.layout == 'default' then main[#main + 1] = { action = 'cancel', label = label('cancel') } end
        H.Announce(h, {
            builder = 'polygon', phase = carried and 'corner' or 'corners', keys = H.Offer(h, main, carried and true or 'step'),
            count = #corners, height = tonumber(('%.2f'):format(height)), aimed = h.aimed, carrying = carried ~= nil or nil,
        }, 'corners')
    end

    H.Loop(hand, step, paint, tell)
    return Citizen.Await(p)
end

olink._register('placement', { Path = PlacementPath.Path }, 'placement')
