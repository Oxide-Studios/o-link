-- The qb-input adapter (modules/input/qb-input) turning ox-format dialogs into qb-input forms.
-- Stock qb-input shows a text or number field's `text` only as its placeholder, which a value
-- hides, and a select's `text` as its title. Every field must show its name, and the values
-- handed back to the caller must keep their ox indexes and types.
-- Run from the o-link folder: lua tests/input-qb.lua
local passed, failed = 0, 0
local function check(name, ok)
    if ok then passed = passed + 1 else failed = failed + 1; print('FAIL ' .. name) end
end

local impl
olink = {
    _guardImpl = function() return true end,
    _register = function(namespace, i) if namespace == 'input' then impl = i end end,
}

local function truthy(v) return v ~= nil and v ~= false and v ~= '' and v ~= 0 end

-- What stock qb-input's html/script.js collects for a form, keyed as its JSON object comes back:
-- inputs by `name`, checkboxes by each option's `value`. Rows of any other type collect nothing.
local function Collect(inputs, typed, ticked)
    local form = {}
    for _, item in ipairs(inputs) do
        local t = item.type
        if t == 'text' or t == 'password' or t == 'number' then
            form[tostring(item.name)] = truthy(item.default) and item.default or ''
        elseif t == 'color' then
            form[tostring(item.name)] = truthy(item.default) and item.default or '#ffffff'
        elseif t == 'radio' or t == 'select' then
            form[tostring(item.name)] = item.options[1].value
            for _, o in ipairs(item.options) do
                if item.default == o.value then form[tostring(item.name)] = o.value end
            end
        elseif t == 'checkbox' then
            for _, o in ipairs(item.options) do form[tostring(o.value)] = o.checked and 'true' or 'false' end
        end
    end
    for name, value in pairs(typed or {}) do form[tostring(name)] = value end
    for value, on in pairs(ticked or {}) do form[tostring(value)] = on and 'true' or 'false' end
    return form
end

local sent, typed, ticked
exports = {
    ['qb-input'] = {
        ShowInput = function(_, data)
            sent = data
            return Collect(data.inputs, typed, ticked)
        end,
    },
}

dofile('modules/input/qb-input/client.lua')
check('the adapter registers input', impl ~= nil and impl.GetResourceName() == 'qb-input')

local QB_TYPES = { text = true, password = true, number = true, radio = true, select = true, checkbox = true, color = true }

-- The row qb-input draws right above `name`'s input, when it is a plain label.
local function LabelAbove(name)
    for k, item in ipairs(sent.inputs) do
        if item.name == name and item.type ~= 'checkbox' then
            local above = sent.inputs[k - 1]
            if above and not QB_TYPES[above.type] and above.name == nil then return above.text end
            return nil
        end
    end
end

local function Row(name)
    for _, item in ipairs(sent.inputs) do
        if item.name == name then return item end
    end
end

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- oxide-police's Place Speed Camera dialog (client/modules/speedcams.lua).
local speedcam = {
    { type = 'select', label = 'Camera model', required = true, options = { { value = 'prop_cctv_pole_04', label = 'Pole' }, { value = 'prop_speedcam', label = 'Box' } } },
    { type = 'input', label = 'Label', required = true, placeholder = 'I-5 North Mile 40' },
    { type = 'number', label = 'Speed limit', required = true, min = 1, default = 30 },
    { type = 'number', label = 'Fine amount', required = true, min = 0, default = 250 },
    { type = 'number', label = 'Sensor count', required = true, min = 1, default = 2 },
    { type = 'number', label = 'Sensor radius (m)', required = true, min = 0.5, default = 3.0 },
    { type = 'checkbox', label = 'Scale fine by speed overage' },
    { type = 'checkbox', label = 'Show on map', checked = true },
    { type = 'checkbox', label = 'Screen flash on catch', checked = true },
    { type = 'checkbox', label = 'Camera light flash', checked = true },
}

typed, ticked = { [2] = 'Vinewood Northbound', [4] = '300' }, { [9] = false }
local out = impl.Open('Place Speed Camera', speedcam)

check('the select shows its title', Row(1).text == 'Camera model')
check('the text field has its label above it', LabelAbove(2) == 'Label')
check('the text field keeps its placeholder', Row(2).text == 'I-5 North Mile 40')
for i = 3, 6 do
    check(('prefilled number %d has its label above it'):format(i), LabelAbove(i) == speedcam[i].label)
end
for i = 7, 10 do
    local row = Row(i)
    check(('checkbox %d shows its name once'):format(i), row.text == '' and row.options[1].text == speedcam[i].label)
    check(('checkbox %d answers at its ox index'):format(i), row.options[1].value == i)
end

check('ten values come back', Count(out) == 10)
check('1 model', out[1] == 'prop_cctv_pole_04')
check('2 label as typed', out[2] == 'Vinewood Northbound')
check('3 untouched limit stays a number', out[3] == 30 and math.type(out[3]) == 'integer')
check('4 edited fine stays a string', out[4] == '300')
check('5 sensor count', out[5] == 2)
check('6 sensor radius passes through', out[6] == 3.0 and math.type(out[6]) == 'float')
check('7 unticked is false', out[7] == false)
check('8 ticked is true', out[8] == true)
check('9 unticked by the player is false', out[9] == false)
check('10 ticked is true', out[10] == true)

-- Its department picker: one select.
typed, ticked = nil, nil
out = impl.Open('Select Department', {
    { type = 'select', label = 'Department', required = true, options = { { value = '6', label = 'LSPD' }, { value = '7', label = 'BCSO' } } },
})
check('the department select shows its title', Row(1).text == 'Department' and #sent.inputs == 1)
check('the department comes back at 1', out[1] == '6' and Count(out) == 1)

-- A date field already draws its label through qb-input's fallback row, so it gets no second one.
typed = { [1] = 'false' }
out = impl.Open('Take Mugshot', {
    { type = 'input', label = 'Full name' },
    { type = 'date', label = 'Date of birth', returnString = true },
    { type = 'textarea', label = 'Description', default = 'Calm' },
})
check('the name field has its label above it', LabelAbove(1) == 'Full name')
check('the date row is drawn once', Row(2).text == 'Date of birth' and LabelAbove(2) == nil)
check('the textarea has its label above it', LabelAbove(3) == 'Description')
check('mugshot values keep their indexes', out[2] == nil and out[3] == 'Calm' and Count(out) == 2)
check('a text field holding false stays a string', out[1] == 'false')

-- A qb-format dialog goes to qb-input as given.
local qb = { inputs = { { text = 'Plate', name = 'plate', type = 'text' } } }
typed = { plate = 'ABC123' }
out = impl.Open('Lookup', qb, true)
check('qb-format inputs pass through untouched', sent.inputs == qb.inputs)
check('qb-format values come back by name', out.plate == 'ABC123')

print(('[input-qb] %d passed, %d failed'):format(passed, failed))
if failed > 0 then error('input-qb failed') end
