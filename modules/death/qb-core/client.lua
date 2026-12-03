if not olink._guardImpl('Death', 'qb-core', 'qb-core') then return end
if not olink._hasOverride('Death') and GetResourceState('qbx_core') == 'started' then return end
if not olink._hasOverride('Death') and GetResourceState('oxide-death') == 'started' then return end

local QBCore = exports['qb-core']:GetCoreObject()

olink._register('death', {
    ---@return boolean
    IsPlayerDowned = function()
        local data = QBCore.Functions.GetPlayerData()
        if not data or not data.metadata then return false end
        return data.metadata.inlaststand == true
    end,

    ---@return boolean
    IsPlayerDead = function()
        local data = QBCore.Functions.GetPlayerData()
        if not data or not data.metadata then return false end
        return data.metadata.isdead == true
    end,

    ---@return table|nil
    GetDeathState = function()
        local data = QBCore.Functions.GetPlayerData()
        if not data or not data.metadata then return nil end
        local state = 'alive'
        if data.metadata.isdead then state = 'dead'
        elseif data.metadata.inlaststand then state = 'downed' end
        return { state = state }
    end,
})

local function deriveState(meta)
    if not meta then return 'alive' end
    if meta.isdead then return 'dead' end
    if meta.inlaststand then return 'downed' end
    return 'alive'
end

local lastState = deriveState((QBCore.Functions.GetPlayerData() or {}).metadata)

local function transitionTo(newState)
    if newState == lastState then return end
    local oldState = lastState
    lastState = newState

    if newState == 'dead' then
        TriggerEvent('olink:client:playerDied', {})
    elseif newState == 'downed' then
        TriggerEvent('olink:client:playerDowned', {})
    elseif newState == 'alive' then
        TriggerEvent('olink:client:playerRevived', {})
    end
    TriggerEvent('olink:client:playerDeathStateChanged', newState, oldState, {})
end

-- When a downed player bleeds out, qb-ambulancejob clears last stand and then sets isdead in two
-- separate pushes, so the 'alive' between them is not real. An 'alive' straight after 'downed'
-- waits briefly, and any push that arrives meanwhile replaces it.
local SETTLE_MS = 500
local pushes = 0

local function onMetadata(meta)
    pushes = pushes + 1
    local newState = deriveState(meta)
    if newState == 'alive' and lastState == 'downed' then
        local push = pushes
        SetTimeout(SETTLE_MS, function()
            if push == pushes then transitionTo('alive') end
        end)
        return
    end
    transitionTo(newState)
end

-- Current qb-core sends every push as `QBCore:Client:OnPlayerUpdated`, and relays a full ('all')
-- push locally as SetPlayerData too; transitionTo skips an unchanged state, so that fires once.
-- Older builds send `UpdatePlayerDataField`, or the whole PlayerData through SetPlayerData.
RegisterNetEvent('QBCore:Client:OnPlayerUpdated', function(key, value)
    if key == 'metadata' then
        onMetadata(value)
    elseif key == 'all' then
        onMetadata(type(value) == 'table' and value.metadata or nil)
    end
end)

RegisterNetEvent('QBCore:Player:UpdatePlayerDataField', function(key, value)
    if key == 'metadata' then onMetadata(value) end
end)

RegisterNetEvent('QBCore:Player:SetPlayerData', function(playerData)
    onMetadata(playerData and playerData.metadata)
end)
