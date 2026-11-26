local RESOURCE = 'oxide-vehicles'

if GetResourceState(RESOURCE) == 'missing' then return end
if not olink._guardImpl('Vehicles', RESOURCE, false) then return end

local res = exports[RESOURCE]

local function isStarted()
    return GetResourceState(RESOURCE) == 'started'
end

---Resolve a stateId to numeric char_id for DB queries
---@param identifier string stateId or char_id
---@return number|nil
local function ResolveCharId(identifier)
    local num = tonumber(identifier)
    if num then return num end
    local row = MySQL.scalar.await('SELECT char_id FROM characters WHERE state_id = ? AND deleted_at IS NULL', { identifier })
    return tonumber(row)
end

local function NormalizePlate(plate)
    return plate and tostring(plate):match('^%s*(.-)%s*$') or nil
end

-- oxide-vehicles files each vehicle under the garage type that may park it. Callers pass a FiveM
-- vehicle type, which its VARCHAR(4) column would cut short ('automobile' to 'auto').
local GARAGE_TYPES = { car = 'car', sea = 'sea', air = 'air', rig = 'rig' }
local FIVEM_TYPES = {
    automobile = 'car', bike = 'car', quadbike = 'car', amphibious_automobile = 'car', amphibious_quadbike = 'car',
    boat = 'sea', submarine = 'sea',
    heli = 'air', plane = 'air', blimp = 'air',
    trailer = 'rig', train = 'rig',
}

---@param vehicleType string|nil
---@return string
local function GarageType(vehicleType)
    local key = type(vehicleType) == 'string' and vehicleType:lower() or nil
    return key and (GARAGE_TYPES[key] or FIVEM_TYPES[key]) or 'car'
end

olink._register('vehicles', {
    ---@return string
    GetResourceName = function() return RESOURCE end,

    ---@param plate string
    ---@param limit number|nil
    ---@return table[]
    SearchByPlate = function(plate, limit)
        limit = limit or 20
        if not plate or #plate < 2 then return {} end

        local rows = MySQL.query.await([[
            SELECT ov.plate, ov.model, ov.vehicle_type, ov.state, ov.created_at,
                   c.char_id, c.first_name, c.last_name, c.state_id
            FROM owned_vehicles ov
            LEFT JOIN characters c ON ov.char_id = c.char_id
            WHERE ov.plate LIKE ?
            ORDER BY ov.plate ASC
            LIMIT ?
        ]], { '%' .. plate .. '%', limit })

        if not rows then return {} end

        for i, row in ipairs(rows) do
            rows[i] = {
                plate        = row.plate,
                model        = row.model,
                type         = row.vehicle_type,
                state        = row.state,
                createdAt    = row.created_at,
                charId       = row.state_id or tostring(row.char_id),
                ownerFirst   = row.first_name,
                ownerLast    = row.last_name,
                ownerStateId = row.state_id,
            }
        end

        return rows
    end,

    ---@param identifier string stateId or char_id
    ---@return table[]
    GetByOwner = function(identifier)
        if not identifier then return {} end
        local charId = ResolveCharId(identifier)
        if not charId then return {} end
        local rows = MySQL.query.await([[
            SELECT plate, model, vehicle_type, state, created_at
            FROM owned_vehicles WHERE char_id = ? ORDER BY created_at DESC
        ]], { charId })
        if not rows then return {} end
        for i, row in ipairs(rows) do
            rows[i] = { plate = row.plate, model = row.model, type = row.vehicle_type, state = row.state, createdAt = row.created_at }
        end
        return rows
    end,

    ---@param plate string
    ---@return table|nil
    GetByPlate = function(plate)
        if not plate then return nil end

        local row = MySQL.single.await([[
            SELECT ov.*, c.char_id, c.first_name, c.last_name, c.state_id, c.date_of_birth
            FROM owned_vehicles ov
            LEFT JOIN characters c ON ov.char_id = c.char_id
            WHERE ov.plate = ?
        ]], { plate })

        if not row then return nil end

        return {
            plate        = row.plate,
            model        = row.model,
            type         = row.vehicle_type,
            state        = row.state,
            createdAt    = row.created_at,
            charId       = row.state_id or tostring(row.char_id),
            ownerFirst   = row.first_name,
            ownerLast    = row.last_name,
            ownerStateId = row.state_id,
            ownerDob     = row.date_of_birth,
        }
    end,

    ---@return string
    GeneratePlate = function()
        if not isStarted() then return '' end
        local ok, result = pcall(function() return res:GeneratePlate() end)
        return ok and result or ''
    end,

    ---@param charId string|number stateId or numeric char_id
    ---@param model string
    ---@param plate string
    ---@param props table|nil
    ---@param vehicleType string|nil a FiveM vehicle type ('automobile', 'bike', 'boat', 'heli', ...)
    ---@return boolean
    RegisterVehicle = function(charId, model, plate, props, vehicleType)
        if not isStarted() then return false end
        local cid = ResolveCharId(charId)
        if not cid then return false end
        -- owned_vehicles.props is JSON text; oxmysql would spread a table into columns.
        if type(props) == 'table' then props = json.encode(props) end
        local garageType = GarageType(vehicleType)
        local ok, result = pcall(function() return res:RegisterVehicle(cid, model, plate, props, garageType) end)
        if not ok or result == nil or result == false then return false end
        -- oxide-vehicles files a new row as garaged, but the caller spawns the car: it is out, as on every
        -- other provider. A garaged row could be taken out a second time, and the car could not be parked.
        pcall(function() return res:TakeOutOfGarage(cid, plate) end)
        return true
    end,

    ---@param plate string
    ---@return boolean
    UnregisterVehicle = function(plate)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return false end
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:UnregisterVehicle(plate) end)
        return ok and result == true
    end,

    ---@param plate string
    ---@return number|nil
    GetVehicleOwner = function(plate)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return nil end
        if not isStarted() then return nil end
        local ok, result = pcall(function() return res:GetVehicleOwner(plate) end)
        return ok and result or nil
    end,

    ---@param charId number
    ---@return table[]
    GetOwnedVehicles = function(charId)
        if not isStarted() then return {} end
        local ok, result = pcall(function() return res:GetOwnedVehicles(charId) end)
        return ok and result or {}
    end,

    ---@param plate string
    ---@return table|nil
    GetVehicleByPlate = function(plate)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return nil end
        if not isStarted() then return nil end
        local ok, result = pcall(function() return res:GetVehicleByPlate(plate) end)
        return ok and result or nil
    end,

    ---@param plate string
    ---@param newCharId string|number stateId or char_id
    ---@return boolean
    TransferOwnership = function(plate, newCharId)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return false end
        if not isStarted() then return false end
        local cid = ResolveCharId(newCharId)
        if not cid then return false end
        local ok, result = pcall(function() return res:TransferOwnership(plate, cid) end)
        return ok and result == true
    end,

    ---@param charId number
    ---@param plate string
    ---@param model string|nil
    ---@return boolean
    GiveKey = function(charId, plate, model)
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:GiveKey(charId, plate, model) end)
        return ok and result == true
    end,

    ---@param charId number
    ---@param plate string
    ---@return boolean
    RemoveKey = function(charId, plate)
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:RemoveKey(charId, plate) end)
        return ok and result == true
    end,

    ---@param charId number
    ---@param plate string
    ---@return boolean
    HasKey = function(charId, plate)
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:HasKey(charId, plate) end)
        return ok and result == true
    end,

    ---@param charId number
    ---@return table[]
    GetKeysForPlayer = function(charId)
        if not isStarted() then return {} end
        local ok, result = pcall(function() return res:GetKeysForPlayer(charId) end)
        return ok and result or {}
    end,

    ---@param plate string
    ---@param fee number|nil
    ---@param lot string|nil
    ---@return boolean
    ImpoundVehicle = function(plate, fee, lot)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return false end
        if not isStarted() then return false end
        local ok, result = pcall(function()
            return res:ImpoundVehicle(plate, tonumber(fee) or 0, lot or 'main')
        end)
        return ok == true and result == true
    end,

    ---@param plate string
    ---@return boolean
    ReleaseImpound = function(plate)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return false end
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:ReleaseImpound(plate) end)
        return ok == true and result == true
    end,

    ---@param charId string|number stateId or numeric char_id
    ---@param lot string|nil
    ---@return table[]
    GetImpoundedVehicles = function(charId, lot)
        if not isStarted() then return {} end
        local cid = ResolveCharId(charId)
        if not cid then return {} end
        local ok, rows = pcall(function() return res:GetImpoundedVehicles(cid, lot) end)
        if not ok or type(rows) ~= 'table' then return {} end
        local out = {}
        for i, row in ipairs(rows) do
            local props
            if row.props and row.props ~= '' then
                local okp, decoded = pcall(json.decode, row.props)
                if okp then props = decoded end
            end
            out[i] = {
                id          = row.id,
                plate       = row.plate,
                model       = row.model,
                vehicleType = row.vehicle_type,
                fee         = row.impound_fee,
                props       = props,
                lot         = row.garage,
            }
        end
        return out
    end,

    ---@param src number
    ---@param vehicleId number
    ---@param lot string|nil
    ---@return boolean, string|nil
    RetrieveImpounded = function(src, vehicleId, lot)
        if not isStarted() then return false, 'not_started' end
        if not src or not vehicleId then return false, 'bad_args' end
        local charId = ResolveCharId(olink.character.GetIdentifier(src))
        if not charId then return false, 'no_char' end
        local ok, success, reason = pcall(function() return res:RetrieveImpounded(src, charId, tonumber(vehicleId), lot or 'main') end)
        if not ok then return false, 'pcall_failed' end
        return success == true, reason
    end,

    ---@param plate string
    ---@return boolean
    IsVehicleLocked = function(plate)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return false end
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:IsVehicleLocked(plate) end)
        return ok and result == true
    end,

    ---@param plate string
    ---@param locked boolean
    ---@return boolean
    SetVehicleLocked = function(plate, locked)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return false end
        if not isStarted() then return false end
        local ok = pcall(function() res:SetVehicleLocked(plate, locked) end)
        return ok == true
    end,

    ---@param plate string
    ---@return any
    GetVehicleState = function(plate)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return nil end
        if not isStarted() then return nil end
        local ok, result = pcall(function() return res:GetVehicleState(plate) end)
        return ok and result or nil
    end,

    ---@param plate string
    ---@param propsJson string
    ---@return boolean
    SaveVehicleProps = function(plate, propsJson)
        plate = NormalizePlate(plate)
        if not plate or plate == '' or not propsJson then return false end
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:SaveVehicleProps(plate, propsJson) end)
        return ok == true and result == true
    end,

    ---Whether TakeOutOfGarage can be used: oxide-vehicles is its own garage.
    ---@return boolean
    CanTakeOutOfGarage = function()
        return isStarted()
    end,

    ---Move one garaged vehicle of this owner to out, atomically in oxide-vehicles.
    ---@param identifier string stateId or char_id
    ---@param plate string
    ---@return table|false vehicle { plate, model, props, fuel, engine, body }
    ---@return string|nil reason 'unsupported'|'not_found'|'not_owner'|'not_garaged'
    TakeOutOfGarage = function(identifier, plate)
        if not isStarted() then return false, 'unsupported' end
        plate = NormalizePlate(plate)
        if not identifier or not plate or plate == '' then return false, 'not_found' end
        local charId = ResolveCharId(identifier)
        if not charId then return false, 'not_owner' end

        local ok, row = pcall(function() return res:TakeOutOfGarage(charId, plate) end)
        if not ok then return false, 'unsupported' end
        if type(row) ~= 'table' then
            local okOwner, owner = pcall(function() return res:GetVehicleOwner(plate) end)
            if not okOwner or owner == nil then return false, 'not_found' end
            if tonumber(owner) ~= charId then return false, 'not_owner' end
            return false, 'not_garaged'
        end

        local props = {}
        if type(row.props) == 'string' and row.props ~= '' then
            local okp, decoded = pcall(json.decode, row.props)
            if okp and type(decoded) == 'table' then props = decoded end
        elseif type(row.props) == 'table' then
            props = row.props
        end
        return {
            plate  = row.plate,
            model  = row.model,
            props  = props,
            fuel   = tonumber(row.fuel),
            engine = tonumber(row.engine_health),
            body   = tonumber(row.body_health),
        }
    end,

    ---Put an out vehicle back in its garage, only while it is out.
    ---@param plate string
    ---@return boolean
    ReturnToGarage = function(plate)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return false end
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:ReturnToGarage(plate) end)
        return (ok and result) and true or false
    end,

    ---@param plate string
    ---@return boolean
    RepairVehicle = function(plate)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return false end
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:RepairVehicle(plate) end)
        return ok and result == true
    end,

    ---@param groupType string
    ---@param groupName string
    ---@param model string
    ---@param plate string
    ---@param vehicleType string|nil
    ---@param garageName string|nil
    ---@return boolean
    AddSharedVehicle = function(groupType, groupName, model, plate, vehicleType, garageName)
        if not isStarted() then return false end
        local ok, result = pcall(function()
            return res:AddSharedVehicle(groupType, groupName, model, plate, vehicleType, garageName)
        end)
        return ok and result == true
    end,

    ---@param plate string
    ---@return boolean
    RemoveSharedVehicle = function(plate)
        plate = NormalizePlate(plate)
        if not plate or plate == '' then return false end
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:RemoveSharedVehicle(plate) end)
        return ok and result == true
    end,

    ---@param groupType string
    ---@param groupName string
    ---@return table[]
    GetSharedVehicles = function(groupType, groupName)
        if not isStarted() then return {} end
        local ok, result = pcall(function() return res:GetSharedVehicles(groupType, groupName) end)
        return ok and result or {}
    end,
}, RESOURCE)
