--[[
    This file is an internal file-browser addon.
    It should not be imported like a normal module.

    Allows searching the current directory.
]]--

local msg = require "mp.msg"
local mp = require "mp"
local fb = require "file-browser"
local g = require "modules.globals"
local playlist = require "modules.playlist"
local input_loaded, input = pcall(require, "mp.input")
local user_input_loaded, user_input = pcall(require, "user-input-module")

---@type ParserConfig
local find = {
    api_version = "1.3.0"
}

---@type thread|nil
local latest_coroutine = nil

---@type State
local global_fb_state = g.state
local search_bindings = {}
local matched_item_index = nil

local chinese_initials
local function get_chinese_initials()
    if chinese_initials then return chinese_initials end

    local initials_path = mp.command_native(
        {"expand-path", "~~/script-modules/chinese_initials.lua"})
    local initials_loaded, module = pcall(dofile, initials_path)
    if initials_loaded and type(module) == "table" and module.matches then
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

local function find_first()
    matched_item_index = nil
    mp.set_property_native("user-data/file_browser/find-match", 0)
    local query = global_fb_state.find_query or ""
    if query == "" then return end

    local initials = get_chinese_initials()
    local fallback_index = nil
    for index, item in ipairs(fb.get_list()) do
        local name = item.label or item.name
        if initials.matches(name, query) then
            local ext = fb.get_extension(item.name, "")
            if item.type == "dir" or
               (not g.sub_extensions[ext] and not g.audio_extensions[ext]) then
                matched_item_index = index
                mp.set_property_native("user-data/file_browser/find-match", index)
                fb.set_selected_index(index)
                return
            end
            fallback_index = fallback_index or index
        end
    end

    if fallback_index then
        matched_item_index = fallback_index
        mp.set_property_native("user-data/file_browser/find-match", fallback_index)
        fb.set_selected_index(fallback_index)
    end
end

local function remove_search_bindings()
    for _, name in ipairs(search_bindings) do
        mp.remove_key_binding(name)
    end
    search_bindings = {}
end

local function stop_search(redraw)
    global_fb_state.find_active = false
    global_fb_state.find_query = nil
    matched_item_index = nil
    mp.set_property_bool("user-data/file_browser/find-active", false)
    mp.set_property_native("user-data/file_browser/find-query", "")
    mp.set_property_native("user-data/file_browser/find-match", 0)
    remove_search_bindings()
    if redraw ~= false then fb.redraw() end
end

local function start_search()
    if global_fb_state.find_active then return end

    global_fb_state.find_active = true
    global_fb_state.find_query = ""
    mp.set_property_bool("user-data/file_browser/find-active", true)
    mp.set_property_native("user-data/file_browser/find-query", "")

    local text_name = "_file_browser_find_text"
    local backspace_name = "_file_browser_find_backspace"
    local escape_name = "_file_browser_find_escape"
    local enter_name = "_file_browser_find_enter"
    search_bindings = {text_name, backspace_name, escape_name, enter_name}

    mp.add_forced_key_binding("ANY_UNICODE", text_name, function(info)
        if info.event == "up" or info.event == "repeat" or not info.key_text then
            return
        end
        if info.key_text:byte(1) < 32 then return end
        global_fb_state.find_query = (global_fb_state.find_query or "") .. info.key_text
        mp.set_property_native("user-data/file_browser/find-query", global_fb_state.find_query)
        find_first()
        fb.redraw()
    end, {complex = true})

    mp.add_forced_key_binding("BS", backspace_name, function()
        local query = global_fb_state.find_query or ""
        global_fb_state.find_query = query:gsub(".[\128-\191]*$", "")
        mp.set_property_native("user-data/file_browser/find-query", global_fb_state.find_query)
        find_first()
        fb.redraw()
    end, {repeatable = true})

    mp.add_forced_key_binding("ESC", escape_name, stop_search)
    mp.add_forced_key_binding("ENTER", enter_name, function()
        if not matched_item_index then return end
        fb.set_selected_index(matched_item_index)
        stop_search(false)
        playlist.add_files("replace", false)
    end)
    fb.redraw()
end

mp.observe_property("user-data/file_browser/open", "bool", function(_, open)
    if open == false and global_fb_state.find_active then
        stop_search(false)
    end
end)

---@param name string
---@param query string
---@return boolean
local function compare(name, query)
    if name:find(query) then return true end
    if name:lower():find(query) then return true end
    if name:upper():find(query) then return true end

    return false
end

---@async
---@param key Keybind
---@param state State
---@param co thread
---@return boolean?
local function main(key, state, co)
    if not state.list then return false end

    ---@type string
    local text
    if key.name == "find/find" then text = "Find: enter search string"
    else text = "Find: enter advanced search string" end

    if input_loaded then
        input.get({
            prompt = text .. "\n>",
            id = "file-browser/find",
            submit = fb.coroutine.callback(),
        })
    elseif user_input_loaded then
        user_input.get_user_input( fb.coroutine.callback(), { text = text, id = "find", replace = true } )
    end

    local query, error = coroutine.yield()
    if input_loaded then input.terminate() end
    if not query then return msg.debug(error) end

    -- allow the directory to be changed before this point
    local list = fb.get_list()
    local parse_id = global_fb_state.co

    if key.name == "find/find" then
        query = fb.pattern_escape(query)
    end

    local results = {}

    for index, item in ipairs(list) do
        if compare(item.label or item.name, query) then
            table.insert(results, index)
        end
    end

    if (#results < 1) then
        msg.warn("No matching items for '"..query.."'")
        return
    end

    --keep cycling through the search results if any are found
    --putting this into a separate coroutine removes any passthrough ambiguity
    --the final return statement should return to `step_find` not any other function
    ---@async
    fb.coroutine.run(function()
        latest_coroutine = coroutine.running()
        ---@type number
        local rindex = 1
        while (true) do

            if rindex == 0 then rindex = #results
            elseif rindex == #results + 1 then rindex = 1 end

            fb.set_selected_index(results[rindex])
            local direction = coroutine.yield(true) --[[@as number]]
            rindex = rindex + direction

            if parse_id ~= global_fb_state.co then
                latest_coroutine = nil
                return
            end
        end
    end)
end

local function step_find(key)
    if not latest_coroutine then return false end
    ---@type number
    local direction = 0
    if key.name == "find/next" then direction = 1
    elseif key.name == "find/prev" then direction = -1 end
    return fb.coroutine.resume_err(latest_coroutine, direction)
end

find.keybinds = {
    {"i", "search", start_search, {}},
    {"I", "search_upper", start_search, {}},
    {"Ctrl+f", "find", start_search, {}},
    {"Ctrl+F", "find_advanced", start_search, {}},
    {"n", "next", step_find, {}},
    {"N", "prev", step_find, {}},
}

return find
