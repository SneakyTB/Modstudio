-- Mod Studio share probe: does changing a body part or joint on one player also
-- change the other player? Run with Mod Studio open:  ls modstudio_shareprobe.lua
-- Results: data/script/modstudio/shareprobe_out.txt

local OUT = io.open("modstudio/shareprobe_out.txt", "w")
local function say(s)
	echo("^07Share probe: " .. s)
	if (OUT) then OUT:write(s .. "\n"); OUT:flush() end
end

local okA, active = pcall(is_mod_maker_mode_active)
if (not (okA and active)) then
	say("open Mod Studio (or the mod maker) first, then run this again.")
	if (OUT) then OUT:close() end
	return
end

local function fmt(v) return v and string.format("%.3f,%.3f,%.3f", v[1], v[2], v[3]) or "nil" end
local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function g(kind, p, i, f)
	local ok, v = pcall(kind == "body" and get_mod_body or get_mod_joint, p, i, f)
	return ok and tonumber(v) or nil
end
local function s(kind, p, i, f, v) pcall(kind == "body" and set_mod_body or set_mod_joint, p, i, f, v) end
local function modPos(kind, p, i) return { g(kind, p, i, "pos_x") or 0, g(kind, p, i, "pos_y") or 0, g(kind, p, i, "pos_z") or 0 } end
local function worldBody(p, b)
	local ok, info = pcall(get_body_info, p, b)
	if (not ok or type(info) ~= "table" or not info.pos) then return nil end
	return { info.pos.x, info.pos.y, info.pos.z }
end
local function worldJoint(p, j)
	local ok, v = pcall(get_joint_pos2, p, j)
	if (ok and type(v) == "table" and v.x) then return { v.x, v.y, v.z } end
	local ok2, x, y, z = pcall(get_joint_pos, p, j)
	if (ok2 and type(x) == "number") then return { x, y, z } end
	return nil
end

-- R Hand (body 11) and R Elbow (joint 6), on each player in turn.
local tests = {}
for p = 0, 1 do
	table.insert(tests, { kind = "body", p = p, i = 11, name = "R Hand" })
	table.insert(tests, { kind = "joint", p = p, i = 6, name = "R Elbow" })
end

local WAIT, D = 6, 0.3
local step, phase, wait, before, saved = 1, "apply", 0, nil, nil

local function state(t)
	local out = {}
	for p = 0, 1 do
		out[p] = { mod = modPos(t.kind, p, t.i), world = t.kind == "body" and worldBody(p, t.i) or worldJoint(p, t.i) }
	end
	return out
end

pcall(remove_hooks, "msshareprobe")
say("running " .. #tests .. " tests...")
add_hook("draw2d", "msshareprobe", function()
	if (wait > 0) then wait = wait - 1; return end
	local t = tests[step]
	if (not t) then
		pcall(remove_hooks, "msshareprobe")
		pcall(refresh_mod_maker_world)
		say("done - everything put back.")
		if (OUT) then OUT:close(); OUT = nil end
		return
	end
	if (phase == "apply") then
		before = state(t)
		saved = g(t.kind, t.p, t.i, "pos_z") or 0
		s(t.kind, t.p, t.i, "pos_z", saved + D)
		pcall(refresh_mod_maker_world)
		phase, wait = "measure", WAIT
	else
		local after = state(t)
		local other = 1 - t.p
		say(string.format("changed P%d %s pos_z +%.1f | P%d mod moved %s world moved %s | other P%d mod moved %s world moved %s",
			t.p, t.name, D, t.p, fmt(sub(after[t.p].mod, before[t.p].mod)),
			fmt(after[t.p].world and before[t.p].world and sub(after[t.p].world, before[t.p].world)),
			other, fmt(sub(after[other].mod, before[other].mod)),
			fmt(after[other].world and before[other].world and sub(after[other].world, before[other].world))))
		s(t.kind, t.p, t.i, "pos_z", saved)
		pcall(refresh_mod_maker_world)
		phase, wait = "apply", WAIT
		step = step + 1
	end
end)
