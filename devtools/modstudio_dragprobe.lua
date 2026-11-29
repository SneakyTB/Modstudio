-- Mod Studio drag probe: nudges body parts in the mod maker by known amounts
-- and records where the game actually puts them, so dragging can match it.
-- Run with Mod Studio open:  ls modstudio_dragprobe.lua  (Console tab)
-- Results: data/script/modstudio/dragprobe_out.txt

local OUT = io.open("modstudio/dragprobe_out.txt", "w")
local function say(s)
	echo("^07Drag probe: " .. s)
	if (OUT) then OUT:write(s .. "\n"); OUT:flush() end
end

local okA, active = pcall(is_mod_maker_mode_active)
if (not (okA and active)) then
	say("open Mod Studio (or the mod maker) first, then run this again.")
	if (OUT) then OUT:close() end
	return
end

local NB, NJ = 21, 20
local NAMES = { [0] = "Head", [2] = "Chest", [11] = "R Hand", [19] = "R Foot" }
local D = 0.3

local function fmt(v)
	if (not v) then return "nil" end
	return string.format("%.3f,%.3f,%.3f", v[1], v[2], v[3])
end

local function world(p, b)
	local ok, i = pcall(get_body_info, p, b)
	if (not ok or type(i) ~= "table" or not i.pos) then return nil end
	local R
	local r = i.rot
	if (type(r) == "table") then
		local function g(n) return r["r" .. n] or r[n + 1] end
		if (type(g(0)) == "number") then
			R = { { g(0), g(1), g(2) }, { g(4), g(5), g(6) }, { g(8), g(9), g(10) } }
		end
	end
	return { pos = { i.pos.x, i.pos.y, i.pos.z }, R = R }
end

local function snapshot(p)
	local t = {}
	for b = 0, NB - 1 do t[b] = world(p, b) end
	return t
end

local function mget(kind, p, i, f)
	local ok, v = pcall(kind == "body" and get_mod_body or get_mod_joint, p, i, f)
	return ok and tonumber(v) or nil
end
local function mset(kind, p, i, f, v)
	pcall(kind == "body" and set_mod_body or set_mod_joint, p, i, f, v)
end

local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end

local function mul(A, B)
	local r = { {}, {}, {} }
	for i = 1, 3 do for j = 1, 3 do r[i][j] = A[i][1] * B[1][j] + A[i][2] * B[2][j] + A[i][3] * B[3][j] end end
	return r
end
local function tr(A) return { { A[1][1], A[2][1], A[3][1] }, { A[1][2], A[2][2], A[3][2] }, { A[1][3], A[2][3], A[3][3] } } end
local function axisAngle(Dm)
	local c = math.max(-1, math.min(1, (Dm[1][1] + Dm[2][2] + Dm[3][3] - 1) / 2))
	local a = math.acos(c)
	if (a < 1e-4) then return "none" end
	local s = 2 * math.sin(a)
	if (math.abs(s) < 1e-6) then return string.format("%.1fdeg (half turn)", math.deg(a)) end
	return string.format("%.1fdeg about %s", math.deg(a), fmt({ (Dm[3][2] - Dm[2][3]) / s, (Dm[1][3] - Dm[3][1]) / s, (Dm[2][1] - Dm[1][2]) / s }))
end

-- Compares two snapshots: how the target moved, and how everything else moved.
local function report(label, before, after, target)
	local tpos = (target and before[target] and after[target]) and sub(after[target].pos, before[target].pos) or nil
	local sum, n = { 0, 0, 0 }, 0
	local diffs = {}
	for b = 0, NB - 1 do
		if (b ~= target and before[b] and after[b]) then
			local d = sub(after[b].pos, before[b].pos)
			diffs[b] = d
			sum = { sum[1] + d[1], sum[2] + d[2], sum[3] + d[3] }
			n = n + 1
		end
	end
	local mean = n > 0 and { sum[1] / n, sum[2] / n, sum[3] / n } or { 0, 0, 0 }
	local spread, worst = 0, nil
	for b, d in pairs(diffs) do
		local e = sub(d, mean)
		local l = math.sqrt(e[1] ^ 2 + e[2] ^ 2 + e[3] ^ 2)
		if (l > spread) then spread, worst = l, b end
	end
	local line = label .. " | target moved " .. fmt(tpos) .. " | others moved avg " .. fmt(mean) ..
		string.format(" spread %.3f", spread) .. (worst and (" (most: body " .. worst .. ")") or "")
	if (target and before[target] and after[target] and before[target].R and after[target].R) then
		line = line .. " | rot A*B' " .. axisAngle(mul(after[target].R, tr(before[target].R))) ..
			" | rot A'*B " .. axisAngle(mul(tr(after[target].R), before[target].R))
	end
	say(line)
end

-- Tests -----------------------------------------------------------------------
local tests = {}
for p = 0, 1 do
	for _, b in ipairs({ 11, 19, 0, 2 }) do
		for _, f in ipairs({ "pos_x", "pos_y", "pos_z" }) do
			table.insert(tests, { kind = "body", p = p, b = b, fields = { [f] = D }, label = "P" .. p .. " " .. NAMES[b] .. " " .. f .. " +" .. D })
		end
	end
	for _, f in ipairs({ "rot_x", "rot_y", "rot_z" }) do
		table.insert(tests, { kind = "body", p = p, b = 11, fields = { [f] = 20 }, label = "P" .. p .. " R Hand " .. f .. " +20" })
	end
	for _, f in ipairs({ "pos_x", "pos_y", "pos_z" }) do
		table.insert(tests, { kind = "player", p = p, field = f, label = "P" .. p .. " whole player " .. f .. " +" .. D })
	end
end

-- Baseline ----------------------------------------------------------------------
local function rule(n)
	local ok, v = pcall(get_gamerule, n)
	return ok and tostring(v) or "?"
end
say("rules: engagedistance " .. rule("engagedistance") .. ", engageheight " .. rule("engageheight") ..
	", engagerotation " .. rule("engagerotation") .. ", engageplayerpos '" .. rule("engageplayerpos") ..
	"', engageplayerrot '" .. rule("engageplayerrot") .. "'")
for p = 0, 1 do
	for _, b in ipairs({ 0, 2, 11, 19 }) do
		local w = world(p, b)
		say(string.format("P%d %s: mod pos %s rot %s | world pos %s", p, NAMES[b],
			fmt({ mget("body", p, b, "pos_x") or 0, mget("body", p, b, "pos_y") or 0, mget("body", p, b, "pos_z") or 0 }),
			fmt({ mget("body", p, b, "rot_x") or 0, mget("body", p, b, "rot_y") or 0, mget("body", p, b, "rot_z") or 0 }),
			fmt(w and w.pos)))
	end
end

-- Runner (waits a few frames after each change so the world can rebuild) ------
local WAIT = 6
local step, phase, wait, before, saved = 1, "apply", 0, nil, nil

local function apply(t)
	saved = {}
	if (t.kind == "body") then
		for f, d in pairs(t.fields) do
			local v = mget("body", t.p, t.b, f) or 0
			saved[#saved + 1] = { "body", t.b, f, v }
			mset("body", t.p, t.b, f, v + d)
		end
	else
		for b = 0, NB - 1 do
			local v = mget("body", t.p, b, t.field)
			if (v) then saved[#saved + 1] = { "body", b, t.field, v }; mset("body", t.p, b, t.field, v + D) end
		end
		for j = 0, NJ - 1 do
			local v = mget("joint", t.p, j, t.field)
			if (v) then saved[#saved + 1] = { "joint", j, t.field, v }; mset("joint", t.p, j, t.field, v + D) end
		end
	end
	pcall(refresh_mod_maker_world)
end

local function restore(t)
	for _, s in ipairs(saved or {}) do mset(s[1], t.p, s[2], s[3], s[4]) end
	pcall(refresh_mod_maker_world)
end

pcall(remove_hooks, "msdragprobe")
say("running " .. #tests .. " tests...")
add_hook("draw2d", "msdragprobe", function()
	if (wait > 0) then wait = wait - 1; return end
	local t = tests[step]
	if (not t) then
		pcall(remove_hooks, "msdragprobe")
		pcall(refresh_mod_maker_world)
		say("done - everything put back.")
		if (OUT) then OUT:close(); OUT = nil end
		return
	end
	if (phase == "apply") then
		before = snapshot(t.p)
		apply(t)
		phase, wait = "measure", WAIT
	elseif (phase == "measure") then
		report(t.label, before, snapshot(t.p), t.kind == "body" and t.b or nil)
		restore(t)
		phase, wait = "apply", WAIT
		step = step + 1
	end
end)
