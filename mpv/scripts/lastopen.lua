local utils = require 'mp.utils'
local lastopenFileName = "lastopen.json"

local function notify(title, message, duration)
    mp.commandv("script-message-to", "mpv_toast", "notify",
                title, message, tostring(duration or 3.5))
end

-- Check if the operating system is Windows
function isWindows()
  local windir = os.getenv("windir")
  return (windir~=nil)
end


-- Get the filepath of a file from the mpv config folder
local function getFilepath(filename)
  if isWindows() then
  	return os.getenv("APPDATA"):gsub("\\", "/") .. "/mpv/" .. filename
  else	
	return os.getenv("HOME") .. "/.config/mpv/" .. filename
  end
end


local options = {
    path = getFilepath(lastopenFileName)
}

-- Save a table as a JSON file file
-- Returns true if successful
function saveTable(t, path)
  local contents = utils.format_json(t)
  local file = io.open(path .. ".tmp", "wb")
  file:write(contents)
  io.close(file)
  os.remove(path)
  os.rename(path .. ".tmp", path)
  return true
end

function file_exists(path)
  local file = io.open(path, "r")  -- Try to open the file in read mode
  if file then
      file:close()  -- Close the file if it was successfully opened
      return true
  else
      return false
  end
end

local function save_data()
    local data = {
        path = mp.get_property('path'),
        time_pos = mp.get_property_number('time-pos')
    }
    saveTable(data, options.path)
end

function loadData(path)
  local contents = ""
  local myTable = {}
  local file = io.open( path, "r" )
  if file then
    local contents = file:read( "*a" )
    myTable = utils.parse_json(contents);
    io.close(file)
    return myTable
  end
  return nil
end

-- Parses a Windows path with backslashes to one with normal slashes
function parsePath(path)
  if type(path) == "string" then path, _ = path:gsub("\\", "/") end
  return path
end

local function load_data()
    local data = loadData(getFilepath(lastopenFileName))
    if data then
        if data.path and file_exists(data.path) then
          mp.commandv("loadfile", parsePath(data.path), "replace", -1)
          notify("上次播放", "正在打开\n" .. data.path)
        elseif not file_exists(data.path) then
            notify("上次播放", "文件不存在\n" .. data.path)
        else
            notify("上次播放", "无法解析 lastopen.json")
        end
    else
        notify("上次播放", "没有上次播放记录")
    end
end

local function dispatch()
    local idle = mp.get_property_native("idle-active")
    local path = mp.get_property("path")

    if idle or path == nil or path == "" then
        load_data()
    else
        mp.commandv("script-binding", "playlistmanager/playfile")
    end
end

mp.add_key_binding(nil, "dispatch", dispatch)
mp.register_event('start-file', save_data)

mp.register_script_message("lastopen", load_data)
