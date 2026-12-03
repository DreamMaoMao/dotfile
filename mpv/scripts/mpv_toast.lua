local assdraw = require "mp.assdraw"
local utils = require "mp.utils"

local overlay = mp.create_osd_overlay("ass-events")
overlay.z = 1300

local notifications = {}
local max_notifications = 4

local function escape_ass(text)
    return mp.command_native({"escape-ass", tostring(text or "")})
end

local function wrap_text(text, max_width)
    local lines = {}
    text = tostring(text or "")

    for paragraph in (text .. "\n"):gmatch("(.-)\n") do
        if paragraph == "" then
            lines[#lines + 1] = ""
        else
            local line = ""
            local width = 0

            for char in paragraph:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
                local char_width = utils.terminal_display_width(char)
                if width + char_width > max_width and line ~= "" then
                    lines[#lines + 1] = line
                    line = ""
                    width = 0
                end
                line = line .. char
                width = width + char_width
            end

            lines[#lines + 1] = line
        end
    end

    return lines
end

local function render()
    if #notifications == 0 then
        if overlay.data ~= "" then
            overlay.data = ""
            overlay:update()
        end
        return
    end

    local real_w, real_h = mp.get_osd_size()
    if real_w == 0 or real_h == 0 then
        return
    end

    local h = 720
    local w = math.ceil(h * (real_w / real_h))
    local panel_width = math.min(360, w - 40)
    local panel_x = w - panel_width - 20
    local panel_y = 14
    local padding_x = 14
    local padding_y = 8
    local line_height = 28
    local gap = 6
    local ass = assdraw.ass_new()

    for _, item in ipairs(notifications) do
        local panel_height = padding_y * 2 + line_height * (1 + #item.lines)
        if panel_y + panel_height > h - 20 then
            break
        end

        -- Floating shadow.
        ass:new_event()
        ass:an(7)
        ass:pos(panel_x + 6, panel_y + 8)
        ass:append("{\\rDefault\\an7\\1c&H000000&\\1a&H60&\\bord0\\blur7}")
        ass:draw_start()
        ass:round_rect_cw(0, 0, panel_width, panel_height, 8, 8)
        ass:draw_stop()

        -- Gruvbox Dark Hard background.
        ass:new_event()
        ass:an(7)
        ass:pos(panel_x, panel_y)
        ass:append("{\\rDefault\\an7\\1c&H21201D&\\1a&H08&\\bord1.2\\3c&H454950&\\blur0}")
        ass:draw_start()
        ass:round_rect_cw(0, 0, panel_width, panel_height, 8, 8)
        ass:draw_stop()

        -- Mako-like accent bar.
        ass:new_event()
        ass:an(7)
        ass:pos(panel_x, panel_y)
        ass:append("{\\rDefault\\an7\\1c&H9B86D3&\\a&H00&\\bord0}")
        ass:draw_start()
        ass:round_rect_cw(0, 0, 5, panel_height, 4, 4)
        ass:draw_stop()

        ass:new_event()
        ass:an(7)
        ass:pos(panel_x + padding_x, panel_y + padding_y)
        ass:append("{\\q2\\fnSource Han Sans CN\\fs26\\b1\\bord0}")
        ass:append(string.format("{\\clip(%f,%f,%f,%f)}",
            panel_x + padding_x, panel_y + padding_y,
            panel_x + panel_width - padding_x, panel_y + panel_height - padding_y))
        ass:append("{\\1c&H2FBDFA&}" .. escape_ass(item.title)
                   .. "{\\r\\fnSource Han Sans CN\\fs22\\b0\\1c&HB2DBEB&}")

        for _, line in ipairs(item.lines) do
            ass:append("\\N" .. escape_ass(line))
        end

        panel_y = panel_y + panel_height + gap
    end

    overlay.data = ass.text
    overlay:update()
end

local expiry_timer
expiry_timer = mp.add_periodic_timer(0.1, function()
    local now = mp.get_time()
    local changed = false

    for i = #notifications, 1, -1 do
        if notifications[i].expires_at <= now then
            table.remove(notifications, i)
            changed = true
        end
    end

    if changed then
        render()
        if #notifications == 0 then
            expiry_timer:kill()
        end
    end
end)
expiry_timer:kill()

local function notify(title, message, duration)
    if message == nil then
        message = title
        title = "提示"
    end

    if message == nil or tostring(message) == "" then
        return
    end

    notifications[#notifications + 1] = {
        title = tostring(title or "提示"),
        lines = wrap_text(message, 28),
        expires_at = mp.get_time() + (tonumber(duration) or 3.5),
    }

    while #notifications > max_notifications do
        table.remove(notifications, 1)
    end

    expiry_timer:resume()
    render()
end

mp.register_script_message("notify", function(title, message, duration)
    notify(title, message, duration)
end)
