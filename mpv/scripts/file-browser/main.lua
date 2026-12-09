--[[
    mpv-file-browser

    This script allows users to browse and open files and folders entirely from within mpv.
    The script uses nothing outside the mpv API, so should work identically on all platforms.
    The browser can move up and down directories, start playing files and folders, or add them to the queue.

    For full documentation see: https://github.com/CogentRedTester/mpv-file-browser
]]--

local mp = require 'mp'

local modules

-- The browser is user-triggered. Keep the main chunk small and load modules,
-- addons, observers and script messages only when one of its entry points runs.
local function initialize()
    if modules then return modules end

    local o = require 'modules.options'

    package.path = mp.command_native({"expand-path", o.module_directory})..
                   "/?.lua;"..package.path

    local addons = require 'modules.addons'
    local keybinds = require 'modules.keybinds'
    local setup = require 'modules.setup'
    local controls = require 'modules.controls'
    local observers = require 'modules.observers'
    local script_messages = require 'modules.script-messages'

    local input_loaded, input = pcall(require, "mp.input")
    local user_input_loaded, user_input = pcall(require, "user-input-module")

    -- root and addon setup
    setup.root()
    addons.load_internal_addons()
    if o.addons then addons.load_external_addons() end
    addons.setup_addons()

    -- these need to be below the addon setup in case parsers add custom entries
    setup.extensions_list()
    setup.substitutions()
    keybinds.setup_keybinds()

    -- property observers
    mp.observe_property('path', 'string', observers.current_directory)
    if o.align_x == 'auto' then
        mp.observe_property('osd-align-x', 'string', observers.osd_align)
    end
    if o.align_y == 'auto' then
        mp.observe_property('osd-align-y', 'string', observers.osd_align)
    end

    -- Seed the current file before the first open; the observer is asynchronous.
    observers.current_directory('path', mp.get_property('path'))

    modules = {
        controls = controls,
        script_messages = script_messages,
        input_loaded = input_loaded,
        input = input,
        user_input_loaded = user_input_loaded,
        user_input = user_input,
    }
    return modules
end

local function toggle()
    initialize().controls.toggle()
end

local function open()
    initialize().controls.open()
end

local function browse_directory_input()
    local m = initialize()
    if m.input_loaded then
        m.input.get({
            prompt = "open directory:",
            id = "file-browser/browse-directory",
            submit = function(text)
                m.controls.browse_directory(text)
                m.input.terminate()
            end
        })
    elseif m.user_input_loaded then
        m.user_input.get_user_input(m.controls.browse_directory,
                                    {request_text = "open directory:"})
    end
end

local function script_message(name)
    return function(...)
        return initialize().script_messages[name](...)
    end
end

local function browse_directory(...)
    return initialize().controls.browse_directory(...)
end

-- Script messages remain registered at startup so existing callers keep working.
mp.register_script_message('=>', script_message('chain'))
mp.register_script_message('delay-command', script_message('delay_command'))
mp.register_script_message('conditional-command', script_message('conditional_command'))
mp.register_script_message('evaluate-expressions',
                           script_message('evaluate_expressions'))
mp.register_script_message('run-statement', script_message('run_statement'))
mp.register_script_message('get-directory-contents',
                           script_message('get_directory_contents'))
mp.register_script_message('browse-directory', browse_directory)

-- Key names and script bindings are unchanged for input.conf compatibility.
mp.add_key_binding('MENU', 'browse-files', toggle)
mp.add_key_binding('Ctrl+o', 'open-browser', open)
mp.add_key_binding("Alt+o", "browse-directory/get-user-input",
                   browse_directory_input)
