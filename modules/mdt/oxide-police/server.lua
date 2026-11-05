local RESOURCE = 'oxide-police'

if GetResourceState(RESOURCE) == 'missing' then return end
if not olink._guardImpl('Mdt', RESOURCE, false) then return end

local res = exports[RESOURCE]

local function isStarted()
    return GetResourceState(RESOURCE) == 'started'
end

olink._register('mdt', {
    ---@return string
    GetResourceName = function() return RESOURCE end,

    ---A fingerprint world drop of src's own character, collected by officers with their usual tools.
    ---@param src number
    ---@param coords vector3|table within 10 m of src's ped; nil drops it at the ped
    ---@param metadata table|nil only fills keys the print does not set
    ---@return string|false evidenceId
    AddFingerprint = function(src, coords, metadata)
        if not isStarted() then return false end
        local ok, result = pcall(function() return res:CreateFingerprintDrop(src, coords, metadata) end)
        return ok and result or false
    end,

    ---@param data { title: string, narrative: string, department?: string|number, author?: string }
    ---@return string|false caseNumber, string|nil reason
    CreateCase = function(data)
        if not isStarted() then return false, 'unavailable' end
        local ok, caseNumber, reason = pcall(function() return res:CreateSystemCase(data) end)
        if not ok then return false, 'unavailable' end
        if not caseNumber then return false, reason or 'rejected' end
        return caseNumber
    end,

    ---@param caseNumber string
    ---@param content string
    ---@param author string|nil
    ---@return boolean ok, string|nil reason
    AddCaseEntry = function(caseNumber, content, author)
        if not isStarted() then return false, 'unavailable' end
        local ok, success, reason = pcall(function() return res:AddSystemCaseEntry(caseNumber, content, author) end)
        if not ok then return false, 'unavailable' end
        if not success then return false, reason or 'rejected' end
        return true
    end,

    ---@param caseNumber string
    ---@param evidence { kind: 'cctv'|'serial'|'note', label: string, data?: table, author?: string }
    ---@return number|false registryId, string|nil reason
    AddCaseEvidence = function(caseNumber, evidence)
        if not isStarted() then return false, 'unavailable' end
        local ok, id, reason = pcall(function() return res:AddSystemCaseEvidence(caseNumber, evidence) end)
        if not ok then return false, 'unavailable' end
        if not id then return false, reason or 'rejected' end
        return id
    end,
}, RESOURCE)
