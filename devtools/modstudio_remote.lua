-- Mod Studio remote control for testing without a keyboard: polls
-- data/script/modstudio/remote_cmd.txt and runs the named command when the
-- file changes; logs results and every Mod Studio error to remote_out.txt.
-- Start it from profile.tbs after modstudio.lua.

local OUT_PATH, CMD_PATH = "modstudio/remote_out.txt", "modstudio/remote_cmd.txt"
local function log(s)
	local f = io.open(OUT_PATH, "a")
	if (f) then f:write(s .. "\n"); f:close() end
end

local function readCmd()
	local f = io.open(CMD_PATH, "r")
	if (not f) then return nil end
	local s = f:read("*a")
	f:close()
	return s and s:gsub("%s+$", "") or nil
end

local FILLED = 0
local function UI_FILL(f)
	local limit = MS.settings.objLimit or 0
	if (limit <= 0) then return end
	while (MS.count(MS.objs) < math.floor(limit * f)) do
		MS.addPrimitive("box")
		FILLED = FILLED + 1
	end
end

local COMMANDS = {
	add_box = function() MS.addPrimitive("box") end,
	props_components = function()
		MS.settings.subTabs = MS.settings.subTabs or {}
		MS.settings.subTabs.objects = "components"
		MS.UI.selectTab("properties")
	end,
	props_physics = function()
		MS.settings.subTabs.objects = "physics"
		MS.UI.selectTab("properties")
	end,
	scene = function() MS.UI.selectTab("scene") end,
	bodies = function() MS.UI.selectTab("players") end,
	add_menu = function() MS.UI.openAddMenu(700, 420) end,
	file_menu = function() MS.UI.popupMenu(140, 40, MS.UI.menuItems("File")) end,
	value_menu = function()
		MS.UI.valueMenu({ label = "Mass", get = function() return 1 end, set = function() end, default = 1 })
	end,
	close_popup = function() MS.UI.closeDialog() end,
	overlay_off = function() MS.savedOverlay = MS.savedOverlay or MS.drawOverlay; MS.drawOverlay = function() end end,
	overlay_on = function() if (MS.savedOverlay) then MS.drawOverlay = MS.savedOverlay end end,
	undo = function() MS.undo() end,
	fill_60 = function() UI_FILL(0.6) end,
	fill_80 = function() UI_FILL(0.8) end,
	fill_97 = function() UI_FILL(0.97) end,
	unfill = function() for _ = 1, (FILLED or 0) do MS.undo() end FILLED = 0 end,
	lua = function()
		local f = io.open("modstudio/remote_lua.txt", "r")
		if (not f) then return end
		local code = f:read("*a")
		f:close()
		local chunk, err = loadstring(code)
		if (not chunk) then log("LUA " .. tostring(err)); return end
		log("LUA " .. tostring(chunk()))
	end,
	close_menu = function() if (TB_MENU_MAIN_ISOPEN == 1) then close_menu() end end
}

local last, frames, ready = readCmd(), 0, false
local origReport
pcall(remove_hooks, "msremote")
add_hook("draw2d", "msremote", function()
	frames = frames + 1
	if (not ready) then
		local ok, active = pcall(is_mod_maker_mode_active)
		if (ok and active and MS and MS.active and frames > 120) then
			ready = true
			if (TB_MENU_MAIN_ISOPEN == 1) then pcall(close_menu) end
			origReport = MS.reportError
			MS.reportError = function(err)
				log("ERROR " .. tostring(err))
				if (origReport) then origReport(err) end
			end
			log("ready")
		end
		return
	end
	if (frames % 30 ~= 0) then return end
	local cmd = readCmd()
	if (not cmd or cmd == last) then return end
	last = cmd
	local name = cmd:match("^(%S+)")
	local fn = COMMANDS[name]
	local step = name and name:match("^tour_(%d+)$")
	if (step) then
		fn = function()
			if (not MS.UI.tourState) then MS.UI.tourStart() end
			MS.UI.tourShow(tonumber(step))
		end
	end
	if (name == "tour_stop") then fn = function() MS.UI.tourStop() end end
	if (not fn) then log("unknown " .. tostring(name)); return end
	local ok, err = pcall(fn)
	log(name .. " " .. (ok and "ok" or ("ERROR " .. tostring(err))))
end)
