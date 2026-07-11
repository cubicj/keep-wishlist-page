local MOD_NAME = "Keep Wishlist Page"
local CONFIG_PATH = "KeepWishlistPage/config.json"

local config = { enabled = true }

local function load_config()
    local ok, data = pcall(json.load_file, CONFIG_PATH)
    if ok and data and type(data.enabled) == "boolean" then
        config.enabled = data.enabled
    end
end

local function save_config()
    pcall(json.dump_file, CONFIG_PATH, config)
end

local function find_method(type_name, method_name)
    local td = sdk.find_type_definition(type_name)
    if not td then error("Type not found: " .. type_name) end
    local m = td:get_method(method_name)
    if not m then error("Method not found: " .. type_name .. "::" .. method_name) end
    return m
end

local function safe_hook(method, pre, post)
    local wrapped_pre = pre and function(args)
        local ok, result = pcall(pre, args)
        if not ok then
            log.error("[" .. MOD_NAME .. "] Pre-hook error: " .. tostring(result))
            return sdk.PreHookResult.CALL_ORIGINAL
        end
        return result
    end

    local wrapped_post = post and function(retval)
        local ok, result = pcall(post, retval)
        if not ok then
            log.error("[" .. MOD_NAME .. "] Post-hook error: " .. tostring(result))
            return retval
        end
        return result
    end

    sdk.hook(method, wrapped_pre, wrapped_post)
end

load_config()

local ok, err = pcall(function()
    local removeEntry = find_method("app.GUI080104Wishlist", "removeEntry")
    local updateWindow = find_method("app.GUI080104Wishlist", "updateWindow")

    local savedIndex = -1
    local savedFrame = -1
    local frameCount = 0
    local savedWishlistAddr = 0

    safe_hook(removeEntry, function(args)
        if not config.enabled then return end
        local rawIndex = sdk.to_int64(args[3])
        local maskedIndex = rawIndex & 0xFFFFFFFF
        if maskedIndex >= 0x80000000 then
            return
        end
        savedIndex = maskedIndex
        savedFrame = frameCount
        local wishlist = sdk.to_managed_object(args[2])
        savedWishlistAddr = wishlist and wishlist:get_address() or 0
    end)

    safe_hook(updateWindow, function(args)
        if not config.enabled or savedIndex < 0 then return end
        thread.get_hook_storage().this = sdk.to_managed_object(args[2])
    end, function(retval)
        if not config.enabled or savedIndex < 0 then return retval end
        local this = thread.get_hook_storage().this
        if not this then return retval end
        local thisAddr = this:get_address()
        if thisAddr ~= savedWishlistAddr then
            local equipPC = this:get_field("_EquipPageControl")
            if equipPC then
                local maxElements = equipPC:call("get__MaxElementNum")
                if maxElements and maxElements > 0 then
                    local index = savedIndex
                    if index >= maxElements then
                        index = math.max(0, maxElements - 1)
                    end
                    equipPC:call("setCursorFromIndexInAll", index)
                end
            end
        end
        return retval
    end)

    re.on_frame(function()
        frameCount = frameCount + 1
        if savedIndex >= 0 and (frameCount - savedFrame) > 180 then
            savedIndex = -1
        end
    end)
end)

if not ok then
    log.error("[" .. MOD_NAME .. "] Init failed: " .. tostring(err))
    re.on_draw_ui(function()
        if imgui.tree_node(MOD_NAME) then
            imgui.text_colored("Init failed: " .. tostring(err), 0xFF4040FF)
            imgui.tree_pop()
        end
    end)
    return
end

re.on_draw_ui(function()
    if imgui.tree_node(MOD_NAME) then
        local changed, val = imgui.checkbox("Enabled", config.enabled)
        if changed then
            config.enabled = val
            save_config()
        end
        imgui.tree_pop()
    end
end)

re.on_config_save(save_config)

log.info("[" .. MOD_NAME .. "] Loaded")
