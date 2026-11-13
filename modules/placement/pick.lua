-- Entity in hand mode (olink.placement.Entity with `keys = 'editor'` or any hand option): aims from
-- the free camera while it flies, takes only the entity types `types` names ('object', 'ped',
-- 'vehicle'), outlines what it aims at (a ped gets a ring on the ground instead: an outline on a ped
-- crashes the game client) and answers its rotation and model too:
-- { x, y, z, w, rx, ry, rz, model }. Keys (editor layout): LMB or ENTER selects, BACKSPACE cancels.

if not PlacementHand then return end

local H = PlacementHand

local function Core() return PlacementCore end
local function Keys() return PlacementKeys end

local function r4(v) return tonumber(('%.4f'):format(v)) + 0.0 end
local function r3(v) return tonumber(('%.3f'):format(v)) + 0.0 end
local function r2(v) return tonumber(('%.2f'):format(v)) + 0.0 end

local TYPES = { ped = 1, vehicle = 2, object = 3 }

---Entity with `keys = 'editor'` (or any hand option): aims from the free camera, takes only the
---entity types `types` names, and answers its rotation and model too:
---{ x, y, z, w, rx, ry, rz, model }.
function H.Entity(o)
    local p = Core().Begin()
    if not p then return nil end
    local hand = H.Hand('entity', o)
    hand.brand, hand.points = 'object', false
    hand.cleanup = function(h)
        if h.outlined and DoesEntityExist(h.outlined) then SetEntityDrawOutline(h.outlined, false) end
    end
    local allowed = nil
    if type(o.types) == 'table' then
        allowed = {}
        for _, t in ipairs(o.types) do if TYPES[t] then allowed[TYPES[t]] = true end end
    end
    local function pick(entity)
        if not entity or entity == 0 or entity == PlayerPedId() or not DoesEntityExist(entity) then return nil end
        local t = GetEntityType(entity)
        if allowed and not allowed[t] then return nil end
        return entity
    end
    H.Loop(hand, function(h, now)
        local L = h.layout
        if Keys().Pressed(L, 'more') then h.more = not h.more end
        if Keys().Pressed(L, 'back') or Keys().Pressed(L, 'cancel') then return Core().Resolve(nil) end
        if Keys().Pressed(L, 'confirm') then
            local e = h.picked
            if not e then return H.Refuse() end
            local c, r = GetEntityCoords(e), GetEntityRotation(e, 2)
            return Core().Resolve({
                x = r4(c.x), y = r4(c.y), z = r4(c.z), w = r2(GetEntityHeading(e)),
                rx = r3(r.x), ry = r3(r.y), rz = r3(r.z % 360.0), model = H.Hash32(GetEntityModel(e)),
            })
        end
    end, function(h)
        local e = pick(h.hitEntity)
        h.picked = e
        local isPed = e and GetEntityType(e) == 1
        local outline = (e and not isPed) and e or nil
        if outline ~= h.outlined then
            if h.outlined and DoesEntityExist(h.outlined) then SetEntityDrawOutline(h.outlined, false) end
            if outline then
                local r, g, b = H.Color('Marker')
                SetEntityDrawOutline(outline, true)
                SetEntityDrawOutlineColor(r, g, b, 255)
                SetEntityDrawOutlineShader(1)
            end
            h.outlined = outline
        end
        local r, g, b = H.Color('Marker')
        if e then
            local c = GetEntityCoords(e)
            if isPed then
                DrawMarker(25, c.x, c.y, c.z - GetEntityHeightAboveGround(e) + 0.03, 0, 0, 0, 0, 0, 0, 1.2, 1.2, 1.0, r, g, b, 200, false, false, 2, false, nil, nil, false)
            end
            DrawMarker(28, c.x, c.y, c.z, 0, 0, 0, 0, 0, 0, 0.15, 0.15, 0.15, r, g, b, 200, false, false, 2, false, nil, nil, false)
        elseif h.hit then
            DrawMarker(28, h.hit.x, h.hit.y, h.hit.z, 0, 0, 0, 0, 0, 0, 0.1, 0.1, 0.1, r, g, b, 120, false, false, 2, false, nil, nil, false)
        end
    end, function(h)
        local main = {
            { action = 'confirm', label = H.Label('select') },
            { action = 'back', label = H.Label('cancel') },
        }
        if h.layout == 'default' then main[#main + 1] = { action = 'cancel', label = H.Label('cancel') } end
        H.Announce(h, {
            builder = 'entity', phase = 'aim', keys = H.Offer(h, main, false), valid = h.picked ~= nil,
            entity = h.picked, model = h.picked and H.Hash32(GetEntityModel(h.picked)) or nil,
        }, 'aim')
    end)
    return Citizen.Await(p)
end
