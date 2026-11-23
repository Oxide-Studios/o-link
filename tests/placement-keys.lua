-- The key layouts of modules/placement/keys.lua: the one table each layout's keys are read from and
-- the card, the state event and olink.placement.Keys are built from. Layout names, what a builder
-- may offer, the card folding behind H, presses, holds, the default layout's fine key (ALT while the
-- free camera flies), the 350/60 ms repeat, the nudge direction, the state event's de-duplication,
-- and the keys the editor layout must never read.
dofile('tests/placement-world.lua')
W.load()
local K = PlacementKeys

-- Name: 'editor' when asked for, anything else is the default layout.
assert(K.Name({ keys = 'editor' }) == 'editor' and K.Name({ keys = 'default' }) == 'default', 'named layouts')
assert(K.Name({}) == 'default' and K.Name({ keys = 'nope' }) == 'default' and K.Name(nil) == 'default', 'unknown is default')

-- The editor layout's keys, as the card shows them.
local function byAction(list)
    local out = {}
    for _, e in ipairs(list) do out[e.action] = e end
    return out
end
local editor = byAction(K.Table('editor'))
assert(editor.confirm.keys == 'LMB, ENTER' and editor.add.keys == 'LMB' and editor.finish.keys == 'ENTER', 'editor confirm, add, finish')
assert(editor.back.keys == 'BACKSPACE' and editor.turn.keys == 'Q, E, scroll' and editor.swap.keys == 'C', 'editor back, turn, swap')
assert(editor.pin.keys == 'F' and editor.nudge.keys == 'Arrows' and editor.fine.keys == 'ALT' and editor.more.keys == 'H', 'editor fine-tuning')
assert(editor.pin.more and editor.nudge.more and editor.raise.more and editor.fine.more and editor.fly.more, 'fine-tuning and flying fold')
assert(not editor.confirm.more and not editor.back.more and not editor.turn.more and not editor.gap.more, 'the main keys do not fold')
assert(editor.cancel == nil, 'the editor layout has no separate cancel: BACKSPACE backs out')
local function has(list, c)
    for _, v in ipairs(list) do if v == c then return true end end
    return false
end
assert(has(editor.back.controls, 194) and has(editor.back.controls, 200), 'BACKSPACE, and ESC as well, back out')
assert(has(editor.confirm.controls, 24) and has(editor.confirm.controls, 201), 'LMB and ENTER confirm')
local default = byAction(K.Table('default'))
assert(default.confirm.keys == 'LMB' and default.cancel.keys == 'RMB / ESC' and default.fine.keys == 'SHIFT', 'default layout keys')
assert(has(default.cancel.controls, 25) and has(default.cancel.controls, 200) and has(default.fine.controls, 21), 'default cancel and fine')
assert(K.Table('nope') == nil, 'no table for an unknown layout')

-- olink.placement.Keys answers the same plain data; an unknown layout answers the default.
local viaApi = olink.placement.Keys('editor')
assert(#viaApi == #K.Table('editor') and viaApi[1].action == 'confirm', 'Keys(editor) through the namespace')
assert(#olink.placement.Keys('nope') == #K.Table('default') and #olink.placement.Keys() == #K.Table('default'), 'Keys() is the default layout')
assert(olink.supports('placement.Keys') and olink.supports('placement.Line') and olink.supports('placement.Path')
    and olink.supports('placement.StartFreecam'), 'the new functions are announced through supports')

-- The editor layout never reads TAB, 1 to 5, Z or T: inventories, radial menus and chat take them.
local controls = K.Controls('editor')
for _, banned in ipairs({ 37, 157, 158, 160, 164, 165, 20, 245 }) do
    assert(not has(controls, banned), 'the editor layout never reads control ' .. banned)
end
K.Disable('editor')
for _, c in ipairs(controls) do assert(W.disabled[c], 'Disable turns off every control the layout reads') end

-- Offer: only actions the layout has, with its keys, the caller's labels and the fold flag.
local offered = K.Offer('editor', {
    { action = 'confirm', label = 'place' }, { action = 'warp', label = 'nope' }, { action = 'pin', label = 'pin here' },
    { action = 'cancel', label = 'cancel' }, { action = 'more', label = 'more keys' },
})
assert(#offered == 3 and offered[1].keys == 'LMB, ENTER' and offered[1].label == 'place' and not offered[1].more, 'confirm offered')
assert(offered[2].action == 'pin' and offered[2].more == true and offered[3].action == 'more', 'pin folds; unknown and cancel left out')

-- Lines: main keys two to a line; folded keys only with `more`; H last.
local lines = K.Lines(K.Offer('editor', {
    { action = 'confirm', label = 'place' }, { action = 'turn', label = 'turn' }, { action = 'back', label = 'cancel' },
    { action = 'pin', label = 'pin' }, { action = 'nudge', label = 'nudge' }, { action = 'more', label = 'more keys' },
}), false)
assert(#lines == 3 and #lines[1] == 2 and #lines[2] == 1 and lines[3][1].key == 'H', 'two main lines and H')
assert(lines[1][1].tone == 'green' and lines[1][2].tone == 'pink' and lines[2][1].tone == 'neutral', 'tones: confirm green, back neutral')
local open = K.Lines(K.Offer('editor', {
    { action = 'confirm', label = 'place' }, { action = 'pin', label = 'pin' }, { action = 'nudge', label = 'nudge' },
    { action = 'more', label = 'fewer keys' },
}), true)
assert(#open == 3 and open[2][1].key == 'F' and open[2][2].key == 'Arrows' and open[3][1].desc == 'fewer keys', 'H shows the folded keys')
local none = K.Lines(K.Offer('editor', { { action = 'confirm', label = 'place' }, { action = 'more', label = 'more' } }), false)
assert(#none == 1, 'no H line without folded keys')

-- Pressed and Held: any of the action's controls.
W.press(201)
assert(K.Pressed('editor', 'confirm') and not K.Pressed('editor', 'back') and not K.Pressed('editor', 'nope'), 'ENTER confirms')
W.pressed = {}
W.hold[19] = true
assert(K.Held('editor', 'fine') and not K.Held('default', 'fine'), 'ALT held is fine in the editor layout only')
W.hold[19] = nil

-- While the free camera flies, SHIFT flies it up, so the default layout's fine key is ALT: the key it
-- reads, the key the card offers, Keys('default') and the controls it disables all agree. Landed,
-- SHIFT again. The editor layout does not change.
assert(olink.placement.StartFreecam({ x = 0.0, y = 0.0, z = 10.0 }) == true, 'the free camera flies')
local flyingDefault = byAction(K.Table('default'))
assert(flyingDefault.fine.keys == 'ALT' and has(flyingDefault.fine.controls, 19) and not has(flyingDefault.fine.controls, 21)
    and flyingDefault.fine.more == true, 'flying, the default layout\'s fine key is ALT, still folded')
assert(byAction(olink.placement.Keys('default')).fine.keys == 'ALT', 'Keys(default) says ALT while it flies')
assert(K.Entry('default', 'fine').keys == 'ALT' and K.Offer('default', { { action = 'fine', label = 'fine' } })[1].keys == 'ALT',
    'the entry read and the key the card offers are ALT')
assert(has(K.Controls('default'), 19) and not has(K.Controls('default'), 21), 'the default layout reads ALT, not SHIFT')
assert(byAction(K.Table('editor')).fine.keys == 'ALT' and #K.Table('editor') == #olink.placement.Keys('editor'), 'the editor layout is unchanged')
W.hold[21] = true
assert(not K.Held('default', 'fine'), 'SHIFT is not the fine key while it flies')
W.hold[21] = nil
W.hold[19] = true
assert(K.Held('default', 'fine') and K.Held('editor', 'fine'), 'ALT is the fine key in both layouts while it flies')
W.hold[19] = nil
olink.placement.StopFreecam({ instant = true })
W.frame()
assert(byAction(K.Table('default')).fine.keys == 'SHIFT' and K.Entry('default', 'fine').keys == 'SHIFT', 'landed, the fine key is SHIFT again')
assert(has(K.Controls('default'), 21) and not has(K.Controls('default'), 19), 'and SHIFT is what the layout reads')
W.hold[21] = true
assert(K.Held('default', 'fine'), 'SHIFT held is fine again')
W.hold[21] = nil

-- Step: +1 for the plus keys, -1 for the minus keys, repeating 350 ms after the press, then every 60.
K.Reset()
local t = 5000
W.press(44)
assert(K.Step('editor', 'turn', t) == 1, 'Q turns +1')
W.pressed = {}
W.hold[44] = true
assert(K.Step('editor', 'turn', t + 100) == 0 and K.Step('editor', 'turn', t + 349) == 0, 'held, nothing until 350 ms')
assert(K.Step('editor', 'turn', t + 350) == 1, 'then it repeats')
assert(K.Step('editor', 'turn', t + 380) == 0 and K.Step('editor', 'turn', t + 410) == 1, 'every 60 ms after that')
W.hold[44] = nil
assert(K.Step('editor', 'turn', t + 500) == 0, 'let go, it stops')
W.press(38)
assert(K.Step('editor', 'turn', t + 600) == -1, 'E turns -1')
W.pressed = {}
W.press(242)
assert(K.Step('editor', 'turn', t + 700) == -1 and K.Step('default', 'turn', t + 700) == -1, 'scroll down turns -1 in both layouts')
W.pressed = {}
W.press(10)
assert(K.Step('editor', 'gap', t + 800) == 1 and K.Step('editor', 'nope', t + 800) == 0, 'PgUp steps the gap')
W.pressed = {}

-- Nudge: the direction of the arrow pressed, repeating while held.
W.press(174)
assert(K.Nudge('editor', t + 900) == 'left', 'LEFT nudges left')
W.pressed = {}
W.hold[172] = true
assert(K.Nudge('editor', t + 1000) == nil, 'a hold that was not pressed waits')
W.hold[172] = nil
W.press(172)
assert(K.Nudge('editor', t + 1100) == 'forward', 'UP nudges forward')
W.pressed = {}
assert(K.Nudge('editor', t + 1200) == nil, 'nothing pressed, no nudge')

-- Notify sends the state event only when it changed; End announces the end and forgets the last one.
W.events = {}
assert(K.Notify({ builder = 'object', phase = 'aim', keys = { { action = 'confirm' } } }) == true, 'the first state is sent')
assert(K.Notify({ builder = 'object', phase = 'aim', keys = { { action = 'confirm' } } }) == false, 'the same state is not sent again')
assert(K.Notify({ builder = 'object', phase = 'pinned', keys = { { action = 'confirm' } } }) == true, 'a change is sent')
assert(#W.events == 2 and W.events[1].name == 'olink:client:placement:state' and W.events[1].data.active == true, 'active states')
K.End()
assert(#W.events == 3 and W.events[3].data.active == false, 'End sends active = false')
assert(K.Notify({ builder = 'object', phase = 'pinned', keys = { { action = 'confirm' } } }) == true, 'after End the same state is sent again')
assert(K.Sig({ b = 1, a = { 2, 3 } }) == K.Sig({ a = { 2, 3 }, b = 1 }), 'the signature ignores key order')

W.rawprint('Placement keys passed: layouts, Keys(), supports, banned keys, offer, card lines, presses, fine key while flying, 350/60 ms repeat, nudge, state event.')
