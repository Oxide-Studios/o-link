local RESOURCE = 'oxide-vehicles'

if GetResourceState(RESOURCE) == 'missing' then return end
if not olink._guardImpl('VehicleKey', RESOURCE, false) then return end

local function isStarted()
    return GetResourceState(RESOURCE) == 'started'
end

olink._register('vehiclekey', {
    ---@return string
    GetResourceName = function() return RESOURCE end,

    ---@param vehicle number Entity handle
    ---@param plate string|nil
    Give = function(vehicle, plate)
        if not vehicle or not DoesEntityExist(vehicle) then return end
        if not isStarted() then return end
        plate = plate or GetVehicleNumberPlateText(vehicle)
        -- The plate goes over the wire, not onto the bag: statebag strict mode
        -- rejects a client writing a replicated bag on an entity it does not
        -- own, and oxide:plate is server-authoritative by convention.
        local model = GetDisplayNameFromVehicleModel(GetEntityModel(vehicle))
        local netId = NetworkGetNetworkIdFromEntity(vehicle)
        TriggerServerEvent('oxide:vehicles:bridgeGiveKeys', netId, plate, model)
    end,

    ---@param vehicle number Entity handle
    ---@param plate string|nil
    Remove = function(vehicle, plate)
        if not isStarted() then return end
        -- Removal is plate-based; the entity is only needed as a plate fallback,
        -- and may already be deleted (e.g. server despawned it first).
        if not plate or plate == '' then
            if not vehicle or not DoesEntityExist(vehicle) then return end
            plate = GetVehicleNumberPlateText(vehicle)
        end
        if not plate or plate == '' then return end
        TriggerServerEvent('oxide:vehicles:bridgeRemoveKeys', plate)
    end,

    -- oxide-vehicles holds a car's engine off until its engine key, so the game's own switch is undone
    -- the next frame. Its export starts the engine only for a player with the key or a hotwire.
    ---@param vehicle number Entity handle
    ---@param on boolean
    ---@return boolean set false when oxide-vehicles refused the start
    SetEngineOn = function(vehicle, on)
        if not vehicle or vehicle == 0 or not DoesEntityExist(vehicle) then return false end
        if not isStarted() then
            SetVehicleEngineOn(vehicle, on == true, false, true)
            return true
        end
        local ok, set = pcall(function() return exports[RESOURCE]:SetEngineOn(vehicle, on == true) end)
        return ok and set == true
    end,
}, RESOURCE)
