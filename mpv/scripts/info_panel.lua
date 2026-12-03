local assdraw = require "mp.assdraw"
local utils = require "mp.utils"

local overlay = mp.create_osd_overlay("ass-events")
overlay.z = 1200

local active = false
local refresh_timer
local esc_binding = "_info_panel_escape"

local function escape_ass(text)
    return mp.command_native({"escape-ass", tostring(text or "")})
end

local function format_time(seconds)
    seconds = tonumber(seconds)
    if not seconds or seconds <= 0 then return "—" end
    seconds = math.floor(seconds)
    local hours = math.floor(seconds / 3600)
    local minutes = math.floor((seconds % 3600) / 60)
    local secs = seconds % 60
    if hours > 0 then
        return string.format("%d:%02d:%02d", hours, minutes, secs)
    end
    return string.format("%02d:%02d", minutes, secs)
end

local function format_size(bytes)
    bytes = tonumber(bytes)
    if not bytes then return "—" end
    local units = {"B", "KiB", "MiB", "GiB", "TiB"}
    local index = 1
    while bytes >= 1024 and index < #units do
        bytes = bytes / 1024
        index = index + 1
    end
    return string.format(index == 1 and "%.0f %s" or "%.2f %s", bytes, units[index])
end

local function truncate_visual(text, max_width)
    local result = ""
    local width = 0
    for char in tostring(text):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        local char_width = utils.terminal_display_width(char)
        if width + char_width > max_width then return result .. "…" end
        result = result .. char
        width = width + char_width
    end
    return result
end

local function current_codec(track_type)
    return mp.get_property("current-tracks/" .. track_type .. "/codec") or "—"
end

local function format_track(track)
    local parts = {}
    if track.lang and track.lang ~= "" then parts[#parts + 1] = track.lang end
    if track.title and track.title ~= "" then
        parts[#parts + 1] = truncate_visual(track.title, 30)
    end
    if track.codec then parts[#parts + 1] = track.codec end
    if track.type == "audio" then
        local channels = track["audio-channels"] or track["demux-channel-count"]
        local samplerate = track["demux-samplerate"]
        if channels then parts[#parts + 1] = tostring(channels) .. "ch" end
        if samplerate then parts[#parts + 1] = tostring(math.floor(samplerate)) .. "Hz" end
    end
    return table.concat(parts, "  ")
end

local function track_list(track_type)
    local entries = {}
    for _, track in ipairs(mp.get_property_native("track-list", {})) do
        if track.type == track_type then
            local marker = track.selected and "● " or "○ "
            entries[#entries + 1] = marker .. "#" .. tostring(track.id or #entries + 1) ..
                                    " " .. format_track(track)
        end
    end
    if #entries == 0 then return "无" end
    return truncate_visual(table.concat(entries, "，"), 62)
end

local function get_info()
    local path = mp.get_property("path") or ""
    local title = mp.get_property("media-title") or mp.get_property("filename") or "—"
    local duration = mp.get_property_number("duration")
    local position = mp.get_property_number("time-pos")
    local percent = mp.get_property_number("percent-pos")
    local width = mp.get_property_number("width")
    local height = mp.get_property_number("height")
    local fps = mp.get_property_number("estimated-frame-rate") or
                mp.get_property_number("container-fps")
    local file_info = utils.file_info(path)
    local hwdec = mp.get_property("hwdec-current") or "no"
    if hwdec == "no" then
        hwdec = "软件解码"
        local requested = mp.get_property("hwdec")
        if requested and requested ~= "no" then
            hwdec = "软件解码（请求 " .. requested .. "）"
        end
    else
        local interop = mp.get_property("hwdec-interop")
        if interop and interop ~= "" then hwdec = hwdec .. " / " .. interop end
    end

    local progress = format_time(position) .. " / " .. format_time(duration)
    if percent then progress = progress .. string.format("  (%.1f%%)", percent) end

    local rows = {
        {"标题", truncate_visual(title, 54)},
        {"文件", truncate_visual(mp.get_property("filename") or "—", 54)},
        {"路径", truncate_visual(path, 58)},
        {"时长", format_time(duration)},
        {"进度", progress},
        {"画面", (width and height) and (width .. " × " .. height) or "—"},
        {"帧率", fps and string.format("%.3f fps", fps) or "—"},
        {"视频", current_codec("video")},
        {"硬解", width and hwdec or "—"},
        {"音轨", track_list("audio")},
        {"字幕", track_list("sub")},
    }
    rows[#rows + 1] = {"速度", string.format("%.2fx", mp.get_property_number("speed", 1))}
    rows[#rows + 1] = {"音量", string.format("%.0f%%%s", mp.get_property_number("volume", 100),
                                              mp.get_property_native("mute") and "  静音" or "")}
    rows[#rows + 1] = {"大小", format_size(file_info and file_info.size)}
    return rows
end

local function render()
    if not active then return end
    local real_w, real_h = mp.get_osd_size()
    if real_w == 0 or real_h == 0 then return end

    local h = 720
    local w = math.ceil(h * (real_w / real_h))
    local panel_width = math.min(900, w - 80)
    local padding = 24
    local rows = get_info()
    local available_height = h - 80 - padding * 2 - 50
    local row_height = math.max(24, math.min(32, math.floor(available_height / #rows)))
    local panel_height = math.min(h - 80, (padding * 2) + 50 + #rows * row_height)
    local panel_x = math.floor((w - panel_width) / 2)
    local panel_y = math.floor((h - panel_height) / 2)
    local label_width = 105
    local value_x = panel_x + padding + label_width
    local ass = assdraw.ass_new()

    ass:new_event()
    ass:an(7)
    ass:pos(panel_x + 8, panel_y + 10)
    ass:append("{\\rDefault\\an7\\1c&H000000&\\1a&H60&\\bord0\\blur8}")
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
    ass:append("{\\q2\\fnSource Han Sans CN\\fs28\\b1\\bord0\\1c&H2FBDFA&}媒体信息")

    for index, row in ipairs(rows) do
        local y = panel_y + padding + 50 + (index - 1) * row_height
        ass:new_event()
        ass:an(4)
        ass:pos(panel_x + padding, y + row_height / 2)
        ass:append("{\\q2\\fnSource Han Sans CN\\fs19\\b1\\bord0\\1c&H928374&}")
        ass:append(escape_ass(row[1]))

        ass:new_event()
        ass:an(4)
        ass:pos(value_x, y + row_height / 2)
        ass:append("{\\q2\\fnSource Han Sans CN\\fs20\\b0\\bord0\\1c&HB2DBEB&}")
        ass:append(escape_ass(row[2]))
    end

    overlay.data = ass.text
    overlay:update()
end

local function close()
    active = false
    refresh_timer:kill()
    mp.remove_key_binding(esc_binding)
    overlay.data = ""
    overlay:update()
end

local function open()
    if active then
        close()
        return
    end

    active = true
    mp.add_forced_key_binding("ESC", esc_binding, close)
    refresh_timer:resume()
    render()
end

refresh_timer = mp.add_periodic_timer(0.75, render)
refresh_timer:kill()
mp.add_key_binding(nil, "toggle", open)
