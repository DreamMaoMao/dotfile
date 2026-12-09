local assdraw = require "mp.assdraw"
local utils = require "mp.utils"

local overlay = mp.create_osd_overlay("ass-events")
overlay.z = 1200

local items = {}
local filtered = {}
local selected = 1
local active = false
local search = ""
local search_mode = false
local geometry = {}
local bindings = {}

local function escape_ass(text)
    return mp.command_native({"escape-ass", tostring(text or "")})
end

local function truncate_visual(text, max_width)
    local result = ""
    local width = 0
    for char in tostring(text):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local char_width = utils.terminal_display_width(char)
        if width + char_width > max_width then
            return result .. "…"
        end
        result = result .. char
        width = width + char_width
    end
    return result
end

local function load_bindings()
    items = {}
    local seen = {}
    local blocked_sections = {
        discnav = true,
        encode = true,
        ["window-controls"] = true,
    }

    for _, binding in ipairs(mp.get_property_native("input-bindings", {})) do
        local key = binding.key or ""
        local cmd = binding.cmd or ""
        local section = binding.section or ""
        local is_mouse = key:find("^MBTN") or key:find("^WHEEL") or
                         key:find("^AXIS") or key:find("^MOUSE")

        if key ~= "" and cmd ~= "ignore" and not is_mouse and
           not blocked_sections[section] and
           not section:find("^input_shortcut_panel") and
           not (section == "default" and (binding.priority or 0) < 0) then
            local id = key .. "\0" .. cmd .. "\0" .. section
            if not seen[id] then
                seen[id] = true
                items[#items + 1] = {
                    key = key,
                    cmd = cmd,
                    section = section,
                    comment = binding.comment or "",
                }
            end
        end
    end

    table.sort(items, function(a, b)
        if a.key == b.key then return a.cmd < b.cmd end
        return a.key < b.key
    end)
    update_filter()
end

function update_filter()
    filtered = {}
    local needle = search:lower()

    for _, item in ipairs(items) do
        local haystack = (item.key .. " " .. item.cmd .. " " ..
                          item.section .. " " .. item.comment):lower()
        if needle == "" or haystack:find(needle, 1, true) then
            filtered[#filtered + 1] = item
        end
    end

    selected = math.max(1, math.min(selected, #filtered))
end

local function render()
    if not active then return end

    local real_w, real_h = mp.get_osd_size()
    if real_w == 0 or real_h == 0 then return end

    local h = 720
    local w = math.ceil(h * (real_w / real_h))
    local panel_width = math.min(920, w - 80)
    local panel_height = math.min(650, h - 80)
    local panel_x = math.floor((w - panel_width) / 2)
    local panel_y = math.floor((h - panel_height) / 2)
    local padding = 22
    local row_height = 36
    local list_top = panel_y + padding + 78
    local list_bottom = panel_y + panel_height - padding - 34
    local max_rows = math.max(1, math.floor((list_bottom - list_top) / row_height))
    local first = math.max(1, selected - math.floor(max_rows / 2))
    first = math.min(first, math.max(1, #filtered - max_rows + 1))
    local last = math.min(#filtered, first + max_rows - 1)
    local ass = assdraw.ass_new()

    ass:new_event()
    ass:an(7)
    ass:pos(panel_x + 8, panel_y + 10)
    ass:append("{\\rDefault\\an7\\1c&H000000&\\1a&H58&\\bord0\\blur9}")
    ass:draw_start()
    ass:round_rect_cw(0, 0, panel_width, panel_height, 10, 10)
    ass:draw_stop()

    ass:new_event()
    ass:an(7)
    ass:pos(panel_x, panel_y)
    ass:append("{\\rDefault\\an7\\1c&H21201D&\\1a&H08&\\bord1.4\\3c&H454950&\\blur0}")
    ass:draw_start()
    ass:round_rect_cw(0, 0, panel_width, panel_height, 10, 10)
    ass:draw_stop()

    ass:new_event()
    ass:an(7)
    ass:pos(panel_x + padding, panel_y + padding)
    ass:append("{\\q2\\fnSource Han Sans CN\\fs28\\b1\\bord0\\1c&H2FBDFA&}")
    ass:append("快捷键查询")
    ass:append("{\\fs20\\b0\\1c&HB2DBEB&}  " .. #filtered .. " 项")

    ass:new_event()
    ass:an(6)
    ass:pos(panel_x + panel_width - padding, panel_y + padding + 14)
    ass:append("{\\q2\\fnSource Han Sans CN\\fs24\\b0\\bord0\\1c&H2FACAA&}")
    ass:append(search_mode and "(Esc退出搜索)" or "(i进入搜索)")

    ass:new_event()
    ass:an(7)
    ass:pos(panel_x + padding, panel_y + padding + 42)
    ass:append("{\\q2\\fnSource Han Sans CN\\fs30\\b0}")
    if search_mode then
        ass:append("{\\1c&H8EB8D1&}搜索：" .. escape_ass(search) .. "_")
    elseif search ~= "" then
        ass:append("{\\1c&H8EB8D1&}搜索：" .. escape_ass(search))
    end

    if #filtered == 0 then
        ass:new_event()
        ass:an(5)
        ass:pos(panel_x + panel_width / 2, (list_top + list_bottom) / 2)
        ass:append("{\\q2\\fnSource Han Sans CN\\fs24\\b0\\1c&H928374&}没有匹配的快捷键")
    end

    for index = first, last do
        local item = filtered[index]
        local row_y = list_top + (index - first) * row_height
        local is_selected = index == selected

        ass:new_event()
        ass:an(7)
        ass:pos(panel_x + padding - 6, row_y)
        ass:append(is_selected
            and "{\\rDefault\\an7\\1c&H9B86D3&\\1a&H00&\\bord0}"
            or "{\\rDefault\\an7\\1c&H282828&\\1a&HFF&\\bord0}")
        ass:draw_start()
        ass:rect_cw(0, 0, panel_width - padding * 2 + 12, row_height - 4)
        ass:draw_stop()

        ass:new_event()
        ass:an(4)
        ass:pos(panel_x + padding, row_y + (row_height - 4) / 2)
        if is_selected then
            ass:append("{\\q2\\fnSource Han Sans CN\\fs21\\b1\\bord0\\1c&H21201D&}")
        else
            ass:append("{\\q2\\fnSource Han Sans CN\\fs21\\b0\\bord0\\1c&H2FBDFA&}")
        end
        ass:append(escape_ass(item.key))
        if is_selected then
            ass:append("{\\fs22\\1c&H21201D&}  ")
        else
            ass:append("{\\r\\q2\\fnSource Han Sans CN\\fs22\\b0\\bord0\\1c&HB2DBEB&}  ")
        end
        ass:append(escape_ass(truncate_visual(item.cmd, 66)))
    end

    ass:new_event()
    ass:an(4)
    ass:pos(panel_x + padding, panel_y + panel_height - padding - 12)
    ass:append("{\\q2\\fnSource Han Sans CN\\fs18\\b0\\bord0\\1c&H928374&}")
    ass:append(search_mode
        and "方向键滚动   Esc 退出搜索"
        or "↑↓/jk 滚动   i 搜索   Esc 关闭")

    geometry = {
        list_top = list_top,
        list_bottom = list_bottom,
        row_height = row_height,
        first = first,
        last = last,
    }

    overlay.data = ass.text
    overlay:update()
end

local function remove_bindings()
    for _, name in ipairs(bindings) do
        mp.remove_key_binding(name)
    end
    bindings = {}
end

local function close_menu()
    active = false
    search_mode = false
    remove_bindings()
    overlay.data = ""
    overlay:update()
end

local function move_selection(delta)
    if #filtered == 0 then return end
    selected = math.max(1, math.min(#filtered, selected + delta))
    render()
end

local function bind(key, name, fn, opts)
    local full_name = "_shortcut_panel_" .. name
    bindings[#bindings + 1] = full_name
    mp.add_forced_key_binding(key, full_name, fn, opts)
end

local function mouse_click()
    local pos = mp.get_property_native("mouse-pos")
    if not pos or not pos.hover then return end
    local scale = math.max(1, mp.get_property_number("osd-height", 720) / 720)
    local y = pos.y / scale

    if y >= geometry.list_top and y <= geometry.list_bottom then
        local row = math.floor((y - geometry.list_top) / geometry.row_height)
        local index = geometry.first + row
        if filtered[index] then
            selected = index
            render()
        end
    end
end

local function open_menu(start_search)
    if active then
        close_menu()
        return
    end

    search = ""
    search_mode = start_search == true
    selected = 1
    load_bindings()
    active = true

    bind("ANY_UNICODE", "text", function(info)
        if info.event == "up" or info.event == "repeat" or not info.key_text then
            return
        end
        if info.key_text:byte(1) < 32 then return end
        local text = info.key_text
        if not search_mode then
            local lower = text:lower()
            if lower == "i" then
                search_mode = true
                render()
            elseif lower == "j" then
                move_selection(1)
            elseif lower == "k" then
                move_selection(-1)
            end
            return
        end
        search = search .. text
        update_filter()
        render()
    end, {complex = true})

    bind("UP", "up", function() move_selection(-1) end, {repeatable = true})
    bind("DOWN", "down", function() move_selection(1) end, {repeatable = true})
    bind("PGUP", "page_up", function() move_selection(-10) end, {repeatable = true})
    bind("PGDWN", "page_down", function() move_selection(10) end, {repeatable = true})
    bind("WHEEL_UP", "wheel_up", function() move_selection(-3) end, {repeatable = true})
    bind("WHEEL_DOWN", "wheel_down", function() move_selection(3) end, {repeatable = true})
    bind("LEFT", "left", function() end)
    bind("RIGHT", "right", function() end)
    bind("SHIFT+UP", "shift_up", function() move_selection(-1) end, {repeatable = true})
    bind("SHIFT+DOWN", "shift_down", function() move_selection(1) end, {repeatable = true})
    bind("SHIFT+LEFT", "shift_left", function() end)
    bind("SHIFT+RIGHT", "shift_right", function() end)
    bind("HOME", "home", function() selected = 1; render() end)
    bind("END", "end", function() selected = #filtered; render() end)
    bind("ESC", "close", function()
        if search_mode then
            search_mode = false
            render()
        else
            close_menu()
        end
    end)
    bind("BS", "backspace", function()
        if search_mode then
            search = search:gsub(".[\128-\191]*$", "")
            update_filter()
            render()
        end
    end, {repeatable = true})
    bind("MBTN_LEFT", "click", mouse_click)
    render()
end

mp.add_key_binding(nil, "open", function() open_menu(false) end)
mp.add_key_binding(nil, "search", function() open_menu(true) end)
