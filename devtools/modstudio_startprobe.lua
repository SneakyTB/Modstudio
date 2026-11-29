-- Mod Studio start-position probe: how engageplayerpos / engageplayerrot move
-- the fighters in the mod maker. Results: data/script/modstudio/startprobe_out.txt

local OUT = io.open("modstudio/startprobe_out.txt", "w")
local function say(s)
	echo("^07Start probe: " .. s)
	if (OUT) then OUT:write(s .. "\n"); OUT:flush() end
end

local function rule(n) local ok, v = pcall(get_gamerule, n); return ok and tostring(v) or "" end
local function setRule(n, v) pcall(set_gamerule, n, v) end

local function bodyPos(p, b)
	local ok, i = pcall(get_body_info, p, b)
	if (not ok or type(i) ~= "table" or not i.pos) then return nil end
	return { i.pos.x, i.pos.y, i.pos.z }
end
local function centre(p)
	local s, n = { 0, 0, 0 }, 0
	for b = 0, 20 do
		local q = bodyPos(p, b)
		if (q) then s = { s[1] + q[1], s[2] + q[2], s[3] + q[3] }; n = n + 1 end
	end
	if (n == 0) then return nil end
	return { s[1] / n, s[2] / n, s[3] / n }
end
local function yaw(p)
	local r, l = bodyPos(p, 5), bodyPos(p, 8)
	if (not r or not l) then return nil end
	return math.deg(math.atan2(l[2] - r[2], l[1] - r[1]))
end
local function fmt(v) return v and string.format("(%.3f,%.3f,%.3f)", v[1], v[2], v[3]) or "nil" end

local origPos, origRot = rule("engageplayerpos"), rule("engageplayerrot")
say("original: engageplayerpos '" .. origPos .. "' engageplayerrot '" .. origRot .. "' engagedistance " .. rule("engagedistance"))

local Z6 = "0,0,0,0,0,0"
local tests = {
	{ "pos off", "0", Z6 },
	{ "pos all zero", Z6, Z6 },
	{ "P0 x +0.5", "0.5,0,0,0,0,0", Z6 },
	{ "P0 y +0.5", "0,0.5,0,0,0,0", Z6 },
	{ "P0 z +0.5", "0,0,0.5,0,0,0", Z6 },
	{ "P1 x +0.5", "0,0,0,0.5,0,0", Z6 },
	{ "P1 y +0.5", "0,0,0,0,0.5,0", Z6 },
	{ "P1 z +0.5", "0,0,0,0,0,0.5", Z6 },
	{ "P0 rot z 30", Z6, "0,0,30,0,0,0" },
	{ "P1 rot z 30", Z6, "0,0,0,0,0,30" },
	{ "P1 rot z 180", Z6, "0,0,0,0,0,180" },
	{ "P1 rot z 180 and x +0.5", "0,0,0,0.5,0,0", "0,0,0,0,0,180" },
	{ "original", origPos, origRot }
}

local step, wait = 1, 0
local phase = "apply"
pcall(remove_hooks, "msstartprobe")
add_hook("draw2d", "msstartprobe", function()
	if (wait > 0) then wait = wait - 1; return end
	local t = tests[step]
	if (not t) then
		setRule("engageplayerpos", origPos)
		setRule("engageplayerrot", origRot)
		pcall(refresh_mod_maker_world)
		pcall(remove_hooks, "msstartprobe")
		say("done - original rules put back.")
		if (OUT) then OUT:close(); OUT = nil end
		return
	end
	if (phase == "apply") then
		setRule("engageplayerpos", t[2])
		setRule("engageplayerrot", t[3])
		pcall(refresh_mod_maker_world)
		phase, wait = "measure", 12
	else
		local line = t[1] .. " | pos '" .. t[2] .. "' rot '" .. t[3] .. "'"
		for p = 0, 1 do
			local y = yaw(p)
			line = line .. string.format(" | P%d centre %s head %s yaw %s", p, fmt(centre(p)), fmt(bodyPos(p, 0)), y and string.format("%.1f", y) or "nil")
		end
		say(line)
		phase = "apply"
		step = step + 1
	end
end)
