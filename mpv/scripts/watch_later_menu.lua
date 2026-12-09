local assdraw = require "mp.assdraw"
local utils = require "mp.utils"
local msg = require "mp.msg"

local chinese_initials
local function get_chinese_initials()
    if chinese_initials then return chinese_initials end

    local initials_path = mp.command_native(
        {"expand-path", "~~/script-modules/chinese_initials.lua"})
    local ok, module = pcall(dofile, initials_path)
    if ok and type(module) == "table" and module.matches then
        chinese_initials = module
    else
        msg.warn("Could not load Chinese initials module: " .. tostring(module))
        chinese_initials = {
            matches = function(name, query)
                return name:lower():find(query:lower(), 1, true) ~= nil
            end,
        }
    end
    return chinese_initials
end

local overlay = mp.create_osd_overlay("ass-events")
overlay.z = 1200

local items = {}
local filtered = {}
local invalid_items = {}
local selected = 1
local active = false
local search = ""
local search_mode = false
local confirm_all = false
local geometry = {}
local bindings = {}
local recent_path = mp.command_native({"expand-path", "~~/watch_later_recent.json"})
local recent = {}
local recent_loaded = false

local function load_recent()
    if recent_loaded then return end
    recent_loaded = true

    local file = io.open(recent_path, "r")
    if not file then return end
    local parsed = utils.parse_json(file:read("*a"))
    file:close()
    if type(parsed) == "table" then recent = parsed end
end

local function save_recent()
    local file = io.open(recent_path .. ".tmp", "wb")
    if not file then return end
    file:write(utils.format_json(recent))
    file:close()
    os.remove(recent_path)
    os.rename(recent_path .. ".tmp", recent_path)
end

local function record_recent()
    local path = mp.get_property("path")
    if not path or path:find("://", 1, true) then return end

    load_recent()
    recent[path] = os.time()
    save_recent()
end

local function escape_ass(text)
    return mp.command_native({"escape-ass", tostring(text or "")})
end

local function notify(message)
    mp.commandv("script-message-to", "mpv_toast", "notify",
                "稍后观看", message, "3.5")
end

local function format_time(seconds)
    seconds = math.max(0, math.floor(tonumber(seconds) or 0))
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    local secs = seconds % 60
    if hours > 0 then
        return string.format("%d:%02d:%02d", hours, minutes, secs)
    end
    return string.format("%02d:%02d", minutes, secs)
end

local function display_name(path)
    return select(2, utils.split_path(path))
end

local function parse_watch_later(path)
    local file = io.open(path, "r")
    if not file then
        return nil
    end

    local first_line = file:read("*l")
    local start = 0
    local duration = nil

    if first_line then
        for line in file:lines() do
            local value = line:match("^start=(.+)$")
            if value then start = tonumber(value) or 0 end
            value = line:match("^duration=(.+)$")
            if value then duration = tonumber(value) end
        end
    end
    file:close()

    if not first_line or not first_line:match("^#%s+") or
       first_line == "# redirect entry" then
        return nil
    end

    local media_path = first_line:sub(3)
    local info = utils.file_info(media_path)
    local is_remote = media_path:find("://", 1, true) ~= nil
    local is_temporary = media_path:match("^/tmp/") or media_path:match("^/var/tmp/")

    return {
        config_path = path,
        path = media_path,
        name = display_name(media_path),
        start = start,
        duration = duration,
        mtime = utils.file_info(path) and utils.file_info(path).mtime or 0,
        valid = not is_remote and not is_temporary and
                info ~= nil and not info.is_dir and start > 0.5,
    }
end

local function load_items()
    items = {}
    invalid_items = {}
    load_recent()

    local dir = mp.get_property("current-watch-later-dir")
    if not dir then
        filtered = {}
        return
    end

    for _, filename in ipairs(utils.readdir(dir, "files") or {}) do
        local item = parse_watch_later(utils.join_path(dir, filename))
        if item then
            if item.valid then
                items[#items + 1] = item
            else
                invalid_items[#invalid_items + 1] = item
            end
        else
            invalid_items[#invalid_items + 1] = {
                config_path = utils.join_path(dir, filename),
                name = filename,
                valid = false,
            }
        end
    end

    for _, item in ipairs(items) do
        item.sort_time = math.max(item.mtime, tonumber(recent[item.path]) or 0)
    end
    table.sort(items, function(a, b)
        if a.sort_time == b.sort_time then
            return a.name < b.name
        end
        return a.sort_time > b.sort_time
    end)
    table.sort(invalid_items, function(a, b) return a.name < b.name end)
    update_filter()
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

function update_filter()
    filtered = {}
    local needle = search:lower()
    local initials = get_chinese_initials()

    for _, item in ipairs(items) do
        if needle == "" or
           initials.matches(item.name, needle) or
           initials.matches(item.path, needle) then
            filtered[#filtered + 1] = item
        end
    end

    selected = math.max(1, math.min(selected, #filtered))
end

local function render()
    if not active then return end

    local real_w, real_h = mp.get_osd_size()
    if real_w == 0 or real_h == 0 then
        return
    end

    local h = 720
    local w = math.ceil(h * (real_w / real_h))
    local panel_width = math.min(900, w - 80)
    local panel_height = math.min(650, h - 80)
    local panel_x = math.floor((w - panel_width) / 2)
    local panel_y = math.floor((h - panel_height) / 2)
    local padding = 22
    local row_height = 36
    local list_top = panel_y + padding + 78
    -- Keep the cleanup button above Tethys OSC's bottom control bar.
    local footer_y = panel_y + panel_height - padding - 76
    local list_bottom = footer_y - 18
    local max_rows = math.max(1, math.floor((list_bottom - list_top) / row_height))
    local first = math.max(1, selected - math.floor(max_rows / 2))
    first = math.min(first, math.max(1, #filtered - max_rows + 1))
    local last = math.min(#filtered, first + max_rows - 1)

    local button_width = 160
    local button_height = 36
    local button_x = panel_x + panel_width - padding - button_width
    local button_y = footer_y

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
    ass:append("稍后观看")
    ass:append("{\\fs20\\b0\\1c&HB2DBEB&}  " .. #filtered .. " 项")
    if #invalid_items > 0 then
        ass:append("{\\1c&HFB4934&}  " .. #invalid_items .. " 项无效")
    end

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
        ass:append("{\\q2\\fnSource Han Sans CN\\fs24\\b0\\1c&H928374&}")
        ass:append(search ~= "" and "没有匹配的有效记录" or "没有有效播放记录")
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
        ass:append(is_selected
            and "{\\q2\\fnSource Han Sans CN\\fs22\\b1\\bord0\\1c&H21201D&}"
            or "{\\q2\\fnSource Han Sans CN\\fs22\\b0\\bord0\\1c&HB2DBEB&}")
        ass:append(escape_ass(truncate_visual(item.name, 46)))

        ass:new_event()
        ass:an(6)
        ass:pos(panel_x + panel_width - padding, row_y + (row_height - 4) / 2)
        ass:append(is_selected
            and "{\\q2\\fnSource Han Sans CN\\fs18\\b1\\bord0\\1c&H21201D&}"
            or "{\\q2\\fnSource Han Sans CN\\fs18\\b0\\bord0\\1c&H928374&}")
        ass:append(escape_ass(format_time(item.start)))
    end

    ass:new_event()
    ass:an(4)
    ass:pos(panel_x + padding, footer_y + button_height / 2)
    ass:append("{\\q2\\fnSource Han Sans CN\\fs18\\b0\\bord0\\1c&H928374&}")
    ass:append(search_mode
        and "方向键选择   Enter 打开   Esc 退出搜索"
        or "↑↓/jk 选择   Enter 打开   i 搜索   Esc 关闭")

    -- Clear every watch-later entry.
    ass:new_event()
    ass:an(7)
    ass:pos(button_x, button_y)
    ass:append(confirm_all
        and "{\\rDefault\\an7\\1c&H1D24CC&\\1a&H00&\\bord1.2\\3c&HFB4934&\\blur0}"
        or "{\\rDefault\\an7\\1c&H3C3836&\\1a&H00&\\bord1.2\\3c&H665C54&\\blur0}")
    ass:draw_start()
    ass:round_rect_cw(0, 0, button_width, button_height, 6, 6)
    ass:draw_stop()

    ass:new_event()
    ass:an(5)
    ass:pos(button_x + button_width / 2, button_y + button_height / 2)
    ass:append("{\\q2\\fnSource Han Sans CN\\fs19\\b1\\bord0\\1c&HFBF1C7&}")
    ass:append(confirm_all and "确认清空全部" or "清空全部")

    geometry = {
        panel_x = panel_x,
        panel_y = panel_y,
        panel_width = panel_width,
        panel_height = panel_height,
        list_top = list_top,
        list_bottom = list_bottom,
        row_height = row_height,
        first = first,
        last = last,
        button_x = button_x,
        button_y = button_y,
        button_width = button_width,
        button_height = button_height,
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
    confirm_all = false
    remove_bindings()
    overlay.data = ""
    overlay:update()
end

local function clear_all()
    local dir = mp.get_property("current-watch-later-dir")
    if not dir then return end

    local deleted = 0
    for _, filename in ipairs(utils.readdir(dir, "files") or {}) do
        local result, error_message = os.remove(utils.join_path(dir, filename))
        if result then
            deleted = deleted + 1
        elseif error_message then
            msg.warn("Could not remove " .. filename .. ": " .. error_message)
        end
    end

    confirm_all = false
    selected = 1
    load_items()
    notify("已清空 " .. deleted .. " 项续播记录")
    render()
end

local function activate_selected()
    local item = filtered[selected]
    if not item then return end
    if not utils.file_info(item.path) then
        notify("文件不存在：\n" .. item.path)
        return
    end
    close_menu()
    mp.commandv("loadfile", item.path, "replace", -1)
end

local function move_selection(delta)
    if #filtered == 0 then return end
    confirm_all = false
    selected = math.max(1, math.min(#filtered, selected + delta))
    render()
end

local function add_search_text(text)
    confirm_all = false
    search = search .. text
    update_filter()
    render()
end

local function bind(key, name, fn, opts)
    local full_name = "_watch_later_" .. name
    bindings[#bindings + 1] = full_name
    mp.add_forced_key_binding(key, full_name, fn, opts)
end

local function mouse_click()
    local pos = mp.get_property_native("mouse-pos")
    if not pos or not pos.hover then return end

    local scale = math.max(1, (mp.get_property_number("osd-height", h or 720)) / 720)
    local x = pos.x / scale
    local y = pos.y / scale

    if x >= geometry.button_x and
       x <= geometry.button_x + geometry.button_width and
       y >= geometry.button_y and y <= geometry.button_y + geometry.button_height then
        if confirm_all then
            clear_all()
        elseif #items + #invalid_items > 0 then
            confirm_all = true
            render()
        end
        return
    end

    if y >= geometry.list_top and y <= geometry.list_bottom then
        local row = math.floor((y - geometry.list_top) / geometry.row_height)
        local index = geometry.first + row
        if filtered[index] then
            selected = index
            confirm_all = false
            render()
        end
    end
end

local function open_menu()
    if active then
        close_menu()
        return
    end

    search = ""
    search_mode = false
    confirm_all = false
    selected = 1
    load_items()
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
        add_search_text(text)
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
    bind("ENTER", "enter", function()
        activate_selected()
    end)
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
    bind("CTRL+SHIFT+DEL", "clear_all", function()
        if #items + #invalid_items == 0 then return end
        if confirm_all then
            clear_all()
        else
            confirm_all = true
            render()
        end
    end)
    bind("MBTN_LEFT", "click", mouse_click)
    render()
end

mp.add_key_binding(nil, "open", open_menu)
mp.register_event("file-loaded", record_recent)
