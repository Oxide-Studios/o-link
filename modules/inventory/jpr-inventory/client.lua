if not olink._guardImpl('Inventory', 'jpr-inventory', 'jpr-inventory') then return end
if not olink._hasOverride('Inventory') and GetResourceState('oxide-inventory') == 'started' then return end

-- Server relays stash open via this event
RegisterNetEvent('o-link:inventory:jpr:openStash', function(id, data)
    if source ~= 65535 then return end
    TriggerEvent('inventory:client:SetCurrentStash', id)
    TriggerServerEvent('inventory:server:OpenInventory', 'stash', id, { maxweight = data.weight, slots = data.slots })
end)

local QBCore = GetResourceState('qb-core') == 'started' and exports['qb-core']:GetCoreObject() or nil

-- No jpr-inventory client export is used: the player's items are read from the qb-core
-- PlayerData, keyed by slot.
local function getItems()
    if not QBCore then return nil end
    local data = QBCore.Functions.GetPlayerData()
    return data and data.items
end

local function countItem(item)
    local items = getItems()
    if not items then return 0 end
    local total = 0
    for _, slot in pairs(items) do
        if slot and slot.name == item then
            total = total + (slot.amount or 1)
        end
    end
    return total
end

olink._register('inventory', {
    ---@return table[] SlotData[]
    GetPlayerInventory = function()
        local items = getItems()
        if not items then return {} end
        local result = {}
        for _, item in pairs(items) do
            if item and item.name then
                result[#result + 1] = {
                    name     = item.name,
                    label    = item.label or item.name,
                    count    = item.amount,
                    slot     = item.slot,
                    weight   = item.weight,
                    metadata = item.info or {},
                }
            end
        end
        return result
    end,

    ---@param item string
    ---@return number
    GetItemCount = function(item)
        return countItem(item)
    end,

    ---@param item string
    ---@param count number|nil
    ---@return boolean
    HasItem = function(item, count)
        return countItem(item) >= (count or 1)
    end,

    ---@param item string
    ---@return table {name, label, weight, description}
    GetItemInfo = function(item)
        local data = QBCore and QBCore.Shared and QBCore.Shared.Items and QBCore.Shared.Items[item]
        if not data then return {} end
        return { name = data.name, label = data.label, weight = data.weight, description = data.description }
    end,

    ---@param item string
    ---@return string
    GetImagePath = function(item)
        item = olink._stripExt(item)
        local file = LoadResourceFile('jpr-inventory', ('html/images/%s.png'):format(item))
        if file then return ('nui://jpr-inventory/html/images/%s.png'):format(item) end
        return ''
    end,

    ---@return table All item definitions
    Items = function()
        local core = QBCore and QBCore.Shared and QBCore.Shared.Items
        return core or {}
    end,
})
