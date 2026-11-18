if not olink._guardImpl('Inventory', 'ps-inventory', 'ps-inventory') then return end
if not olink._hasOverride('Inventory') and GetResourceState('oxide-inventory') == 'started' then return end

-- Server relays stash open via this event
RegisterNetEvent('o-link:inventory:ps:openStash', function(id, data)
    if source ~= 65535 then return end
    TriggerEvent('ps-inventory:client:SetCurrentStash', id)
    TriggerServerEvent('ps-inventory:server:OpenInventory', 'stash', id, { maxweight = data.weight, slots = data.slots })
end)

local QBCore = GetResourceState('qb-core') == 'started' and exports['qb-core']:GetCoreObject() or nil

-- ps-inventory stores the player's items on the qb-core PlayerData, keyed by slot.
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
        local file = LoadResourceFile('ps-inventory', ('html/images/%s.png'):format(item))
        if file then return ('nui://ps-inventory/html/images/%s.png'):format(item) end
        return ''
    end,

    ---@return table All item definitions
    Items = function()
        local core = QBCore and QBCore.Shared and QBCore.Shared.Items
        return core or {}
    end,
})
