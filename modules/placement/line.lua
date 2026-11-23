-- Line builder (olink.placement.Line): a straight line between two aimed points, and with `stack`
-- more lines of the same length stacked one above the other at a gap, for laser beams, rails, rows
-- of shelves. It runs in hand mode (hand.lua): the aimed point follows the free camera or the
-- gameplay camera, and pin, nudge and raise fine-tune it.
--
-- Keys (editor layout; the default layout is in keys.lua): aim and LMB or ENTER sets the start,
-- then the end. With `stack`, the next line then waits `gap` metres above the last: LMB adds it,
-- PgUp and PgDn change the gap, ENTER finishes and BACKSPACE takes the last line back (with none
-- left, the first is placed again). BACKSPACE on the end goes back to the start, and on the start
-- cancels.
--
-- opts = { keys?, hints?, ray?, from? (a fixed start: only the end is placed), max? (lines this
-- session may add), stack? = { gap = 0.25, min = 0.05, max = 2.0, step = 0.05, fine = 0.01 },
-- existing? = { { from, to }, ... } (drawn faint) }
-- Returns { { from = { x, y, z }, to = { x, y, z } }, ... } in the order placed, or nil.

if not PlacementHand then return end

PlacementLine = {}

local H = PlacementHand

local function Core() return PlacementCore end
local function Keys() return PlacementKeys end

local function r4(v) return tonumber(('%.4f'):format(v)) + 0.0 end

local function plain(p) return { x = r4(p.x), y = r4(p.y), z = r4(p.z) } end

local function stackOf(s)
    if type(s) ~= 'table' then return nil end
    local min, max = tonumber(s.min) or 0.05, tonumber(s.max) or 2.0
    return {
        gap = math.max(min, math.min(max, tonumber(s.gap) or 0.25)),
        min = min, max = max, step = tonumber(s.step) or 0.05, fine = tonumber(s.fine) or 0.01,
    }
end

local function raisedBy(seg, gap)
    return {
        from = { x = seg.from.x, y = seg.from.y, z = r4(seg.from.z + gap) },
        to = { x = seg.to.x, y = seg.to.y, z = r4(seg.to.z + gap) },
    }
end

PlacementLine.Next = raisedBy

local function line(a, b, role, alpha)
    local r, g, b2 = Core().Color(role)
    DrawLine(a.x + 0.0, a.y + 0.0, a.z + 0.0, b.x + 0.0, b.y + 0.0, b.z + 0.0, r, g, b2, alpha)
end

local function dot(p, role, size, alpha)
    local r, g, b = Core().Color(role)
    DrawMarker(28, p.x + 0.0, p.y + 0.0, p.z + 0.0, 0, 0, 0, 0, 0, 0, size, size, size, r, g, b, alpha, false, false, 2, false, nil, nil, false)
end

function PlacementLine.Line(o)
    o = type(o) == 'table' and o or {}
    local p = Core().Begin()
    if not p then return nil end
    local hand = H.Hand('line', o)
    hand.brandSpec = { icon = 'polygon', label = locale('placement.brand.line') }
    local fixed = H.Point(o.from)
    local stack = stackOf(o.stack)
    local max = tonumber(o.max)
    local existing = type(o.existing) == 'table' and o.existing or {}
    local segments = {}
    hand.phase = fixed and 'end' or 'start'
    hand.from = fixed

    local function fresh()
        hand.follow, hand.raised = true, 0.0
    end

    local function full()
        return max ~= nil and #segments >= max
    end

    local function add(seg)
        segments[#segments + 1] = seg
        if not stack then return Core().Resolve(segments) end
        hand.phase = 'stack'
    end

    local function step(h, now)
        local L = h.layout
        if Keys().Pressed(L, 'more') then h.more = not h.more end
        if Keys().Pressed(L, 'cancel') then return Core().Resolve(nil) end
        if h.phase == 'stack' then
            if Keys().Pressed(L, 'back') then
                segments[#segments] = nil
                if #segments == 0 then
                    h.phase = fixed and 'end' or 'start'
                    h.from = fixed
                    fresh()
                end
                return
            end
            if Keys().Pressed(L, 'finish') then return Core().Resolve(segments) end
            if Keys().Pressed(L, 'add') then
                if full() then return H.Refuse() end
                segments[#segments + 1] = raisedBy(segments[#segments], stack.gap)
                return
            end
            local g = Keys().Step(L, 'gap', now)
            if g ~= 0 then
                local size = Keys().Held(L, 'fine') and stack.fine or stack.step
                stack.gap = math.max(stack.min, math.min(stack.max, stack.gap + g * size))
            end
            return
        end
        if Keys().Pressed(L, 'back') then
            if h.phase == 'end' and not fixed then
                h.phase, h.from = 'start', nil
                return fresh()
            end
            return Core().Resolve(nil)
        end
        if Keys().Pressed(L, 'confirm') then
            if not h.pos then return H.Refuse() end
            if full() then return H.Refuse() end
            if h.phase == 'start' then
                h.from = plain(h.pos)
                h.phase = 'end'
                return fresh()
            end
            add({ from = plain(h.from), to = plain(h.pos) })
            return fresh()
        end
        H.Fine(h, now)
    end

    local function paint(h)
        for _, seg in ipairs(existing) do
            local a, b = H.Point(seg.from), H.Point(seg.to)
            if a and b then line(a, b, 'Marker', 110) end
        end
        for _, seg in ipairs(segments) do
            line(seg.from, seg.to, 'Marker', 230)
        end
        if h.phase == 'stack' then
            local nextSeg = raisedBy(segments[#segments], stack.gap)
            line(nextSeg.from, nextSeg.to, 'Selected', 255)
            dot(nextSeg.from, 'Selected', 0.12, 230)
            dot(nextSeg.to, 'Selected', 0.12, 230)
            return
        end
        if h.from then
            dot(h.from, 'Marker', 0.12, 230)
            if h.pos then line(h.from, h.pos, 'Selected', 255) end
        end
        if h.pos then H.DrawPoint(h.pos) end
    end

    local function tell(h)
        local label, main = H.Label, {}
        local fine = h.phase == 'stack' and 'step' or true
        if h.phase == 'stack' then
            main[#main + 1] = { action = 'add', label = label('add_next') }
            main[#main + 1] = { action = 'finish', label = label('done') }
            main[#main + 1] = { action = 'back', label = label('take_back') }
            main[#main + 1] = { action = 'gap', label = label('gap', stack.gap) }
        else
            main[#main + 1] = { action = 'confirm', label = label(h.phase == 'start' and 'start' or 'end') }
            main[#main + 1] = { action = 'back', label = label((h.phase == 'end' and not fixed) and 'back_start' or 'cancel') }
        end
        if h.layout == 'default' then main[#main + 1] = { action = 'cancel', label = label('cancel') } end
        h.noAt = h.phase == 'stack'
        H.Announce(h, {
            builder = 'line', phase = h.phase, keys = H.Offer(h, main, fine), count = #segments,
            gap = stack and tonumber(('%.2f'):format(stack.gap)) or nil, full = full() or nil,
            from = h.from and plain(h.from) or nil, fixed = fixed ~= nil or nil,
        }, h.phase)
    end

    H.Loop(hand, step, paint, tell)
    return Citizen.Await(p)
end

olink._register('placement', { Line = PlacementLine.Line }, 'placement')
