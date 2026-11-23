-- Key layouts for the placement builders' hand mode (hand.lua, line.lua, path.lua): the one table
-- each layout's keys are read from, and the hint card, the `olink:client:placement:state` event and
-- `olink.placement.Keys(layout)` are built from. A key the card shows is a key the builder reads.
--
-- Layouts:
--   default  o-link's usual words for builders that run in hand mode without `keys`: LMB places,
--            ENTER finishes, BACKSPACE takes the last one back, RMB and ESC cancel, the scroll wheel
--            turns, SHIFT gives fine steps (ALT while the free camera flies: SHIFT flies it up)
--   editor   free-camera editors: LMB or ENTER places, BACKSPACE (or ESC) backs out, Q, E and the
--            scroll wheel turn, ALT gives fine steps. Never 1 to 5, TAB, Z or T, which inventories,
--            radial menus and chat take
--
-- An entry: { action, keys (what the card shows), controls, plus?, minus?, dirs?, more? }. `more`
-- entries fold behind H on the card. Held keys repeat after 350 ms, then every 60 ms.

if not PlacementCore then return end

PlacementKeys = {}

local K = PlacementKeys

local REPEAT_DELAY, REPEAT_EVERY = 350, 60

local NUDGE_DIRS = { forward = { 172 }, back = { 173 }, left = { 174 }, right = { 175 } }

local LAYOUTS = {
    default = {
        { action = 'confirm', keys = 'LMB', controls = { 24 } },
        { action = 'add', keys = 'LMB', controls = { 24 } },
        { action = 'finish', keys = 'ENTER', controls = { 201 } },
        { action = 'back', keys = 'BACKSPACE', controls = { 194 } },
        { action = 'cancel', keys = 'RMB / ESC', controls = { 25, 200 } },
        { action = 'turn', keys = 'Scroll', plus = { 241 }, minus = { 242 } },
        { action = 'swap', keys = 'C', controls = { 26 } },
        { action = 'remove', keys = 'DELETE', controls = { 178 } },
        { action = 'gap', keys = 'PgUp / PgDn', plus = { 10 }, minus = { 11 } },
        { action = 'height', keys = 'PgUp / PgDn', plus = { 10 }, minus = { 11 } },
        { action = 'pin', keys = 'F', controls = { 23 }, more = true },
        { action = 'nudge', keys = '↑↓←→', dirs = NUDGE_DIRS, more = true },
        { action = 'raise', keys = 'PgUp / PgDn', plus = { 10 }, minus = { 11 }, more = true },
        { action = 'fine', keys = 'SHIFT', controls = { 21 }, more = true },
        { action = 'fly', keys = 'Mouse, WASD', more = true },
        { action = 'more', keys = 'H', controls = { 74 } },
    },
    editor = {
        { action = 'confirm', keys = 'LMB, ENTER', controls = { 24, 201 } },
        { action = 'add', keys = 'LMB', controls = { 24 } },
        { action = 'finish', keys = 'ENTER', controls = { 201 } },
        { action = 'back', keys = 'BACKSPACE', controls = { 194, 200 } },
        { action = 'turn', keys = 'Q, E, scroll', plus = { 44, 241 }, minus = { 38, 242 } },
        { action = 'swap', keys = 'C', controls = { 26 } },
        { action = 'remove', keys = 'DELETE', controls = { 178 } },
        { action = 'gap', keys = 'PgUp, PgDn', plus = { 10 }, minus = { 11 } },
        { action = 'height', keys = 'PgUp, PgDn', plus = { 10 }, minus = { 11 } },
        { action = 'fly', keys = 'Mouse, WASD', more = true },
        { action = 'pin', keys = 'F', controls = { 23 }, more = true },
        { action = 'nudge', keys = 'Arrows', dirs = NUDGE_DIRS, more = true },
        { action = 'raise', keys = 'PgUp, PgDn', plus = { 10 }, minus = { 11 }, more = true },
        { action = 'fine', keys = 'ALT', controls = { 19 }, more = true },
        { action = 'more', keys = 'H', controls = { 74 } },
    },
}

-- Entries that stand in for a layout's own while the free camera flies, wherever an entry is read.
-- SHIFT flies the camera up (freecam.lua), so the default layout's fine key is ALT then.
local FLYING = {
    default = {
        fine = { action = 'fine', keys = 'ALT', controls = { 19 }, more = true },
    },
}

local byAction = {}
for name, layout in pairs(LAYOUTS) do
    byAction[name] = {}
    for _, e in ipairs(layout) do byAction[name][e.action] = e end
end

local function flying()
    return PlacementFreecam ~= nil and PlacementFreecam.IsActive() == true
end

-- The entry as it is read now.
local function current(layout, e)
    local swap = FLYING[layout] and FLYING[layout][e.action]
    if swap and flying() then return swap end
    return e
end

---The layout a builder's options name: `editor`, else `default`.
function K.Name(o)
    return type(o) == 'table' and LAYOUTS[o.keys] and o.keys or 'default'
end

function K.Entry(layout, action)
    local e = byAction[layout] and byAction[layout][action]
    return e and current(layout, e) or nil
end

local function controlsOf(e)
    local out = {}
    for _, list in ipairs({ e.controls or {}, e.plus or {}, e.minus or {} }) do
        for _, c in ipairs(list) do out[#out + 1] = c end
    end
    for _, list in pairs(e.dirs or {}) do
        for _, c in ipairs(list) do out[#out + 1] = c end
    end
    return out
end

---Every game control a layout reads, so a builder without the free camera can disable them.
function K.Controls(layout)
    local out, seen = {}, {}
    for _, e in ipairs(LAYOUTS[layout] or {}) do
        for _, c in ipairs(controlsOf(current(layout, e))) do
            if not seen[c] then
                seen[c] = true
                out[#out + 1] = c
            end
        end
    end
    return out
end

function K.Disable(layout)
    for _, c in ipairs(K.Controls(layout)) do DisableControlAction(0, c, true) end
end

-- Repeats: [control] = the time it next repeats while held.
local held = {}

local function pressed(c)
    return IsDisabledControlJustPressed(0, c) or IsControlJustPressed(0, c)
end

local function down(c)
    return IsDisabledControlPressed(0, c) or IsControlPressed(0, c)
end

local function repeating(c, now)
    if pressed(c) then
        held[c] = now + REPEAT_DELAY
        return true
    end
    if held[c] and down(c) then
        if now >= held[c] then
            held[c] = now + REPEAT_EVERY
            return true
        end
    else
        held[c] = nil
    end
    return false
end

function K.Reset()
    held = {}
end

---The action's key went down this frame.
function K.Pressed(layout, action)
    local e = K.Entry(layout, action)
    if not e then return false end
    for _, c in ipairs(e.controls or {}) do
        if pressed(c) then return true end
    end
    return false
end

---The action's key is held (fine).
function K.Held(layout, action)
    local e = K.Entry(layout, action)
    if not e then return false end
    for _, c in ipairs(e.controls or {}) do
        if down(c) then return true end
    end
    return false
end

---+1, -1 or 0 for a two-way action (turn, gap, height, raise), repeating while held.
function K.Step(layout, action, now)
    local e = K.Entry(layout, action)
    if not e then return 0 end
    local out = 0
    for _, c in ipairs(e.plus or {}) do
        if repeating(c, now) then out = out + 1 end
    end
    for _, c in ipairs(e.minus or {}) do
        if repeating(c, now) then out = out - 1 end
    end
    return out
end

---The nudge direction pressed this frame (repeating): 'forward', 'back', 'left', 'right' or nil.
function K.Nudge(layout, now)
    local e = K.Entry(layout, 'nudge')
    if not e then return nil end
    for _, dir in ipairs({ 'forward', 'back', 'left', 'right' }) do
        for _, c in ipairs(e.dirs[dir]) do
            if repeating(c, now) then return dir end
        end
    end
    return nil
end

---The keys a builder offers right now, as plain data: `actions` is a list of { action, label }.
---Unknown actions are left out, so a builder can only offer keys its layout has.
function K.Offer(layout, actions)
    local out = {}
    for _, a in ipairs(actions) do
        local e = K.Entry(layout, a.action)
        if e then
            out[#out + 1] = { action = e.action, keys = e.keys, label = a.label, more = e.more == true or nil }
        end
    end
    return out
end

---A layout's whole table as plain data (olink.placement.Keys).
function K.Table(layout)
    if not LAYOUTS[layout] then return nil end
    local out = {}
    for _, own in ipairs(LAYOUTS[layout]) do
        local e = current(layout, own)
        out[#out + 1] = { action = e.action, keys = e.keys, controls = controlsOf(e), more = e.more == true or nil }
    end
    return out
end

---Hint-card lines for o-link's own card: the main keys two to a line, then H with the folded keys
---under it when `more` is shown.
function K.Lines(offered, more)
    local main, folded = {}, {}
    for _, k in ipairs(offered) do
        if k.action ~= 'more' then
            local tone = (k.action == 'confirm' or k.action == 'add' or k.action == 'finish') and 'green'
                or ((k.action == 'back' or k.action == 'cancel') and 'neutral' or 'pink')
            local seg = { key = k.keys, desc = k.label, tone = tone }
            if k.more then folded[#folded + 1] = seg else main[#main + 1] = seg end
        end
    end
    local lines = {}
    local function pairsOf(list)
        for i = 1, #list, 2 do lines[#lines + 1] = { list[i], list[i + 1] } end
    end
    pairsOf(main)
    if #folded > 0 then
        if more then pairsOf(folded) end
        local h
        for _, k in ipairs(offered) do
            if k.action == 'more' then h = k end
        end
        if h then lines[#lines + 1] = { { key = h.keys, desc = h.label, tone = 'neutral' } } end
    end
    return lines
end

-- The state event for callers that draw their own card (`hints = false`): sent when it changes.
local lastSent = nil

local function encode(v)
    local t = type(v)
    if t ~= 'table' then return tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, k in ipairs(keys) do parts[#parts + 1] = tostring(k) .. '=' .. encode(v[k]) end
    return '{' .. table.concat(parts, ',') .. '}'
end

K.Sig = encode

function K.Notify(payload)
    payload.active = true
    local sig = encode(payload)
    if sig == lastSent then return false end
    lastSent = sig
    TriggerEvent('olink:client:placement:state', payload)
    return true
end

function K.End(session)
    lastSent = nil
    TriggerEvent('olink:client:placement:state', { active = false, session = session })
end

olink._register('placement', {
    Keys = function(layout) return K.Table(LAYOUTS[layout] and layout or 'default') end,
}, 'placement')
