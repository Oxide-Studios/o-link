-- Default mdt fallback: no police records resource is installed. Every call reports that nothing
-- was written, so callers carry on without evidence or cases.

if not olink._guardImpl('Mdt', '_default', false) then return end
if not olink._hasOverride('Mdt') and GetResourceState('oxide-police') ~= 'missing' then return end

olink._registerDefault('mdt', olink._buildStub('mdt', {
    'AddFingerprint', 'CreateCase', 'AddCaseEntry', 'AddCaseEvidence',
}, {
    AddFingerprint = false,
    CreateCase = false,
    AddCaseEntry = false,
    AddCaseEvidence = false,
}))

olink._registerDefault('mdt', {
    GetResourceName = function() return '_default' end,
})
