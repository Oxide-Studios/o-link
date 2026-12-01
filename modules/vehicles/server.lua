-- Framework-agnostic vehicle ownership helpers.

olink._register('vehicles', {
    ---Check whether the player's current character owns the vehicle with the given plate.
    ---@param src number
    ---@param plate string
    ---@return boolean
    IsOwnedBy = function(src, plate)
        if type(plate) ~= 'string' then return false end
        plate = plate:match('^%s*(.-)%s*$')
        if plate == '' then return false end
        if not olink.vehicles or not olink.vehicles.GetByPlate then return false end
        if not olink.character or not olink.character.GetIdentifier then return false end

        local vehicle = olink.vehicles.GetByPlate(plate)
        if not vehicle or vehicle.charId == nil then return false end

        local charId = olink.character.GetIdentifier(src)
        if not charId then return false end

        -- Every adapter returns the owner as text: the citizenid, the ESX identifier or the Oxide state id.
        return tostring(vehicle.charId) == tostring(charId)
    end,

    ---Convenience wrapper: list plates owned by the given player.
    ---@param src number
    ---@return string[]
    GetOwnedPlates = function(src)
        if not olink.vehicles or not olink.vehicles.GetByOwner then return {} end
        if not olink.character or not olink.character.GetIdentifier then return {} end

        local charId = olink.character.GetIdentifier(src)
        if not charId then return {} end

        local vehicles = olink.vehicles.GetByOwner(charId) or {}
        local plates = {}
        for _, v in ipairs(vehicles) do
            if v.plate then plates[#plates + 1] = v.plate end
        end
        return plates
    end,
})

-- Vehicle flags: what other resources know about a plate or a car that no vehicles provider records,
-- such as a stolen plate or a scratched VIN. A resource registers one flag source; a police
-- resource asks every source at search time. Sources are kept by the resource that registered them
-- and dropped when it stops, so a restart registers again.

local FLAG_LIMIT = 10
local SEVERITIES = { info = true, warning = true, danger = true }
local CHECKS = { search = true, plate = true, vin = true }
local flagSources = {}   -- [resource] = function or function reference
local flagOrder = {}     -- resource names, in the order they registered

local function callable(fn)
    local kind = type(fn)
    return kind == 'function' or (kind == 'table' and getmetatable(fn) ~= nil)
end

local function text(value, max)
    if type(value) ~= 'string' then return nil end
    value = value:gsub('[%c]', ' '):match('^%s*(.-)%s*$')
    if value == '' then return nil end
    return value:sub(1, max)
end

local function normalizePlate(plate)
    if type(plate) ~= 'string' then return nil end
    plate = plate:match('^%s*(.-)%s*$'):upper()
    if plate == '' or #plate > 16 then return nil end
    return plate
end

local function dropFlagSource(resource)
    if not flagSources[resource] then return false end
    flagSources[resource] = nil
    for i = #flagOrder, 1, -1 do
        if flagOrder[i] == resource then table.remove(flagOrder, i) end
    end
    return true
end

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then dropFlagSource(resource) end
end)

olink._register('vehicles', {
    ---Registers (or replaces) the calling resource's flag source: `fn(plate, ctx)` returns a list of
    ---`{ type, label, severity?, plate? }`. It is called synchronously, so it must answer from memory.
    ---@param fn function
    ---@return boolean
    RegisterFlagSource = function(fn)
        if not callable(fn) then return false end
        local resource = GetInvokingResource() or GetCurrentResourceName()
        if not flagSources[resource] then flagOrder[#flagOrder + 1] = resource end
        flagSources[resource] = fn
        return true
    end,

    ---Drops the calling resource's flag source.
    ---@return boolean
    UnregisterFlagSource = function()
        return dropFlagSource(GetInvokingResource() or GetCurrentResourceName())
    end,

    ---Every registered source's flags for a plate, in registration order. `ctx.check` is 'search'
    ---(a records search), 'plate' or 'vin' (an officer at the car, with `ctx.netId`). A VIN check asks
    ---with an empty plate when the car shows none: the VIN is read off the car itself.
    ---@param plate string
    ---@param ctx table|nil { check?, netId?, src? }
    ---@return table[] { type, label, severity, plate?, source }
    GetFlags = function(plate, ctx)
        ctx = type(ctx) == 'table' and ctx or {}
        local check, netId = CHECKS[ctx.check] and ctx.check or 'search', tonumber(ctx.netId)
        local raw = plate
        plate = normalizePlate(raw)
        if not plate then
            if check ~= 'vin' or not netId or (type(raw) == 'string' and raw:find('%S')) then return {} end
            plate = ''
        end
        local out = {}
        for _, resource in ipairs(flagOrder) do
            local fn = flagSources[resource]
            local view = { check = check, netId = netId, src = tonumber(ctx.src) }
            local ok, list = pcall(fn, plate, view)
            if not ok then
                if Config.Debug then print(('[o-link] vehicle flag source %s failed: %s'):format(resource, tostring(list))) end
            elseif type(list) == 'table' then
                local taken = 0
                for _, flag in ipairs(list) do
                    if taken >= FLAG_LIMIT then break end
                    local kind, label = type(flag) == 'table' and text(flag.type, 32), type(flag) == 'table' and text(flag.label, 160)
                    if kind and label then
                        taken = taken + 1
                        out[#out + 1] = {
                            type = kind,
                            label = label,
                            severity = SEVERITIES[flag.severity] and flag.severity or 'warning',
                            plate = normalizePlate(flag.plate),
                            source = resource,
                        }
                    end
                end
            end
        end
        return out
    end,
})
