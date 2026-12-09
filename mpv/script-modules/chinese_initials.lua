local M = {}

local initials_map = nil
local token_cache = setmetatable({}, {__mode = "k"})

local function load_initials()
    if initials_map ~= nil then return initials_map end

    local path = mp.command_native({
        "expand-path",
        "~/.config/yazi/plugins/sjch.yazi/main.lua",
    })
    local ok, module = pcall(dofile, path)
    if ok and type(module) == "table" and type(module.data) == "table" then
        initials_map = module.data
    else
        initials_map = {}
    end
    return initials_map
end

local function utf8_chars(text)
    local chars = {}
    for char in tostring(text):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
        chars[#chars + 1] = char
    end
    return chars
end

local function ascii_query_chars(query)
    local chars = {}
    for _, char in ipairs(utf8_chars(query)) do
        if char:match("^[a-zA-Z0-9]$") then
            chars[#chars + 1] = char:lower()
        elseif char:match("^%s$") then
            -- Ignore spaces in pinyin-initial queries.
        else
            return nil
        end
    end
    return chars
end

local function build_tokens(text)
    local map = load_initials()
    local tokens = {}

    for _, char in ipairs(utf8_chars(text)) do
        local ascii = char:match("^[a-zA-Z0-9]$")
        if ascii then
            tokens[#tokens + 1] = {ascii:lower()}
        elseif map[char] then
            tokens[#tokens + 1] = map[char]
        end
    end

    return tokens
end

function M.matches(text, query)
    text = tostring(text or "")
    query = tostring(query or "")

    if query == "" then return true end
    if text:lower():find(query:lower(), 1, true) then return true end

    local query_chars = ascii_query_chars(query)
    if not query_chars or #query_chars == 0 then return false end

    local tokens = token_cache[text]
    if not tokens then
        tokens = build_tokens(text)
        token_cache[text] = tokens
    end

    for start = 1, #tokens - #query_chars + 1 do
        local matched = true
        for offset = 1, #query_chars do
            local alternatives = tokens[start + offset - 1]
            local query_char = query_chars[offset]
            local found = false
            for _, initial in ipairs(alternatives) do
                if initial == query_char then
                    found = true
                    break
                end
            end
            if not found then
                matched = false
                break
            end
        end
        if matched then return true end
    end

    return false
end

return M
