if not olink._guardImpl('Input', 'qb-input', 'qb-input') then return end

-- Type conversion helpers
local function QBTypeToOxType(_type)
    if _type == 'text' then return 'input'
    elseif _type == 'password' then return 'input'
    elseif _type == 'number' then return 'number'
    elseif _type == 'radio' then return 'checkbox'
    elseif _type == 'checkbox' then return 'checkbox'
    elseif _type == 'select' then return 'select'
    end
end

local function OxTypeToQBType(_type)
    if _type == 'input' then return 'text'
    elseif _type == 'number' then return 'number'
    elseif _type == 'checkbox' then return 'checkbox'
    elseif _type == 'select' then return 'select'
    elseif _type == 'multi-select' then return 'select'
    elseif _type == 'slider' then return 'number'
    elseif _type == 'color' then return 'text'
    elseif _type == 'date' then return 'date'
    elseif _type == 'date-range' then return 'date'
    elseif _type == 'time' then return 'time'
    elseif _type == 'textarea' then return 'text'
    end
end

-- qb-input shows a text or number field's `text` only as its placeholder, which a value hides,
-- so those fields get a label row above them. Label rows return nothing; `fields` counts only
-- inputs so checkbox values keep their indexes.
local function OxToQBInput(data)
    local returnData = {}
    local fields = 0
    for i, v in pairs(data) do
        local input = {
            text = v.label,
            name = i,
            type = OxTypeToQBType(v.type),
            isRequired = v.required,
            default = v.default or '',
        }
        if v.type == 'select' then
            input.options = {}
            for k, j in pairs(v.options) do
                table.insert(input.options, { value = j.value, text = j.label })
            end
        elseif v.type == 'checkbox' then
            input.text = ''
            input.options = {}
            if v.options then
                for k, j in pairs(v.options) do
                    table.insert(input.options, { value = fields + #input.options + 1, text = j.label, checked = j.checked })
                end
            else
                table.insert(input.options, { value = fields + 1, text = v.label, checked = v.checked })
            end
        elseif v.label and (input.type == 'text' or input.type == 'number') then
            table.insert(returnData, { type = 'label', text = v.label })
            input.text = v.placeholder or v.label
        end
        fields = fields + 1
        table.insert(returnData, input)
    end
    return returnData
end

olink._register('input', {
    ---@return string
    GetResourceName = function()
        return 'qb-input'
    end,

    ---@param title string
    ---@param data table
    ---@param isQBFormat boolean|nil
    ---@param submitText string|nil
    ---@return table|nil
    Open = function(title, data, isQBFormat, submitText)
        local input = data.inputs
        if not isQBFormat then
            input = OxToQBInput(data)
        end
        local returnData = exports['qb-input']:ShowInput({
            header = title,
            submitText = submitText or 'Submit',
            inputs = input,
        })
        if not returnData then return end
        if returnData[1] then return returnData end
        -- Convert to standard format (ox)
        local convertedData = {}
        if isQBFormat then
            for i, v in pairs(input) do
                for k, j in pairs(returnData) do
                    if k == v.name then
                        convertedData[v.name] = j
                    end
                end
            end
            return convertedData
        end
        -- qb-input posts each checkbox as the string 'true' or 'false', keyed by its option value.
        local checkboxes = {}
        for _, row in ipairs(input) do
            if row.type == 'checkbox' then
                for _, option in ipairs(row.options) do checkboxes[tostring(option.value)] = true end
            end
        end
        for i, v in pairs(returnData) do
            if checkboxes[tostring(i)] then
                v = tostring(v) == 'true'
            elseif tostring(v) == 'true' then
                v = true
            end
            local index = i and tonumber(i)
            if not index then
                table.insert(convertedData, v)
            else
                convertedData[index] = v
            end
        end
        return convertedData
    end,
})
