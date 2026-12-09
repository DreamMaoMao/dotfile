-- 记录启动时由 mpv.conf / 命令行决定的属性值。
-- 未显式配置的属性，其启动值本身就是 mpv 默认值。
local properties = {
    "video-zoom",
    "video-scale-x",
    "video-scale-y",
    "video-pan-x",
    "video-pan-y",
    "video-align-x",
    "video-align-y",
    "panscan",
    "video-unscaled",
    "keepaspect",
    "video-rotate",
    "video-aspect-override",
    "video-crop",
    "audio-delay",
    "sub-delay",
    "secondary-sub-delay",
    "sub-speed",
    "sub-pos",
    "sub-scale",
    "secondary-sub-pos",
    "secondary-sub-scale",
    "speed",
    "brightness",
    "contrast",
    "saturation",
    "gamma",
    "hue",
}

local initial = {}
local initialized = false

local function snapshot_initial_values()
    for _, name in ipairs(properties) do
        initial[name] = mp.get_property_native(name)
    end
    initialized = true
end

local function reset_all()
    -- 正常情况下列表已在启动后异步准备好；极早按键时再做一次。
    if not initialized then
        snapshot_initial_values()
    end

    for _, name in ipairs(properties) do
        if initial[name] ~= nil then
            mp.set_property_native(name, initial[name])
        end
    end

    mp.osd_message("设置重置", 1.5)
end

mp.add_key_binding(nil, "reset", reset_all)

-- 放到事件循环中执行，不阻塞窗口和视频初始化。
mp.add_timeout(0, snapshot_initial_values)
