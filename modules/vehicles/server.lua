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
