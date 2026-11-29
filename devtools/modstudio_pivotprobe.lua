-- Mod Studio pivot probe: finds the point each body part turns around when its
-- rotation changes in the mod maker, and checks how moving a turned part maps
-- to the world. Run with Mod Studio open:  ls modstudio_pivotprobe.lua  (Console)
-- Results: data/script/modstudio/pivotprobe_out.txt

local OUT = io.open("modstudio/pivotprobe_out.txt", "w")
local function say(s)
	echo("^07Pivot probe: " .. s)
	if (OUT) then OUT:write(s .. "\n"); OUT:flush() end
end

local okA, active = pcall(is_mod_maker_mode_active)
if (not (okA and active)) then
	say("open Mod Studio (or the mod maker) first, then run this again.")
	if (OUT) then OUT:close() end
	return
end

local NB, NJ = 21, 20
local P = 0
local A = 0.5 -- radians

local function fmt(v)
	if (not v) then return "nil" end
	return string.format("%.3f,%.3f,%.3f", v[1], v[2], v[3])
end
local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function len(a) return math.sqrt(a[1] ^ 2 + a[2] ^ 2 + a[3] ^ 2) end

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

local function mget(p, b, f)
	local ok, v = pcall(get_mod_body, p, b, f)
	return ok and tonumber(v) or nil
end
local function mset(p, b, f, v) pcall(set_mod_body, p, b, f, v) end
local function jpos(p, j)
	local function g(f) local ok, v = pcall(get_mod_joint, p, j, f); return ok and tonumber(v) or nil end
	local x, y, z = g("pos_x"), g("pos_y"), g("pos_z")
	if (not x) then return nil end
	return { x, y, z }
end

local function mul(A1, B1)
	local r = { {}, {}, {} }
	for i = 1, 3 do for j = 1, 3 do r[i][j] = A1[i][1] * B1[1][j] + A1[i][2] * B1[2][j] + A1[i][3] * B1[3][j] end end
	return r
end
local function tr(M1) return { { M1[1][1], M1[2][1], M1[3][1] }, { M1[1][2], M1[2][2], M1[3][2] }, { M1[1][3], M1[2][3], M1[3][3] } } end
local function apply(M1, v) return { M1[1][1] * v[1] + M1[1][2] * v[2] + M1[1][3] * v[3], M1[2][1] * v[1] + M1[2][2] * v[2] + M1[2][3] * v[3], M1[3][1] * v[1] + M1[3][2] * v[2] + M1[3][3] * v[3] } end

-- Solves (sum Mi' Mi) v = sum Mi' di for v (3x3, Cramer's rule).
local function solve(rows, rhs)
	local N = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }
	local b = { 0, 0, 0 }
	for k, r in ipairs(rows) do
		for i = 1, 3 do
			for j = 1, 3 do N[i][j] = N[i][j] + r[i] * r[j] end
			b[i] = b[i] + r[i] * rhs[k]
		end
	end
	local function det(m) return m[1][1] * (m[2][2] * m[3][3] - m[2][3] * m[3][2]) - m[1][2] * (m[2][1] * m[3][3] - m[2][3] * m[3][1]) + m[1][3] * (m[2][1] * m[3][2] - m[2][2] * m[3][1]) end
	local d = det(N)
	if (math.abs(d) < 1e-9) then return nil end
	local out = {}
	for c = 1, 3 do
		local m = { { N[1][1], N[1][2], N[1][3] }, { N[2][1], N[2][2], N[2][3] }, { N[3][1], N[3][2], N[3][3] } }
		for i = 1, 3 do m[i][c] = b[i] end
		out[c] = det(m) / d
	end
	return out
end

-- Tests -------------------------------------------------------------------------
-- For each body: turn it around x, then y, then z (one at a time) and record
-- where its centre goes. Then, for a hand and a thigh, move an already-turned
-- part to see how the move shows up in the world.
local tests = {}
for b = 0, NB - 1 do
	for _, f in ipairs({ "rot_x", "rot_y", "rot_z" }) do
		table.insert(tests, { b = b, set = { [f] = A }, tag = "rot", f = f })
	end
end
for _, b in ipairs({ 11, 15 }) do
	table.insert(tests, { b = b, set = { rot_x = A }, tag = "turned" })
	table.insert(tests, { b = b, set = { rot_x = A }, add = { pos_y = 0.3 }, tag = "turnedmove" })
	table.insert(tests, { b = b, set = { rot_z = A }, tag = "turned" })
	table.insert(tests, { b = b, set = { rot_z = A }, add = { pos_x = 0.3 }, tag = "turnedmove" })
end

local results = {}
local lastTurned = {}

local function finishBody(b)
	local r = results[b]
	if (not r or not r.c) then return end
	local rows, rhs = {}, {}
	for _, m in ipairs(r.moves) do
		-- d = (D - I) v, with v = centre - pivot
		local DI = { { m.D[1][1] - 1, m.D[1][2], m.D[1][3] }, { m.D[2][1], m.D[2][2] - 1, m.D[2][3] }, { m.D[3][1], m.D[3][2], m.D[3][3] - 1 } }
		for i = 1, 3 do table.insert(rows, DI[i]); table.insert(rhs, m.d[i]) end
	end
	local v = solve(rows, rhs)
	if (not v) then say("body " .. b .. ": couldn't solve the pivot"); return end
	local pivotWorld = sub(r.c, v)
	-- Back to mod space: world - (world - mod) offset of this body at rest.
	local pivotMod = sub(pivotWorld, r.off)
	local best, bestJ = math.huge, nil
	for j = 0, NJ - 1 do
		local jp = jpos(P, j)
		if (jp) then
			local dd = len(sub(jp, pivotMod))
			if (dd < best) then best, bestJ = dd, j end
		end
	end
	local centreOnly = len(v) < 0.005
	say(string.format("body %d: pivot (mod) %s | nearest joint %s at %.3f%s", b, fmt(pivotMod),
		tostring(bestJ), best, centreOnly and " | turns around its own centre" or ""))
end

-- Runner --------------------------------------------------------------------------
local WAIT = 6
local step, phase, wait, saved, before = 1, "apply", 0, nil, nil

pcall(remove_hooks, "mspivotprobe")
say("running " .. #tests .. " tests on Tori (player 0)...")
add_hook("draw2d", "mspivotprobe", function()
	if (wait > 0) then wait = wait - 1; return end
	local t = tests[step]
	if (not t) then
		pcall(remove_hooks, "mspivotprobe")
		pcall(refresh_mod_maker_world)
		say("done - everything put back.")
		if (OUT) then OUT:close(); OUT = nil end
		return
	end
	if (phase == "apply") then
		before = world(P, t.b)
		saved = {}
		for f, v in pairs(t.set) do
			saved[f] = mget(P, t.b, f) or 0
			mset(P, t.b, f, v)
		end
		for f, d in pairs(t.add or {}) do
			saved[f] = mget(P, t.b, f) or 0
			mset(P, t.b, f, saved[f] + d)
		end
		pcall(refresh_mod_maker_world)
		phase, wait = "measure", WAIT
	elseif (phase == "measure") then
		local after = world(P, t.b)
		if (before and after) then
			if (t.tag == "rot") then
				results[t.b] = results[t.b] or { moves = {} }
				local r = results[t.b]
				r.c = before.pos
				r.off = sub(before.pos, { mget(P, t.b, "pos_x") or 0, mget(P, t.b, "pos_y") or 0, mget(P, t.b, "pos_z") or 0 })
				if (before.R and after.R) then
					table.insert(r.moves, { D = mul(after.R, tr(before.R)), d = sub(after.pos, before.pos) })
				end
			elseif (t.tag == "turned") then
				lastTurned[t.b] = after.pos
			elseif (t.tag == "turnedmove" and lastTurned[t.b]) then
				local k, d = next(t.add)
				local moved = sub(after.pos, lastTurned[t.b])
				local rotname = next(t.set)
				say(string.format("body %d turned %s %.1f rad, then %s +%.1f: centre moved %s", t.b, rotname, A, k, d, fmt(moved)))
			end
		end
		for f, v in pairs(saved) do mset(P, t.b, f, v) end
		pcall(refresh_mod_maker_world)
		local nextT = tests[step + 1]
		if (t.tag == "rot" and (not nextT or nextT.b ~= t.b or nextT.tag ~= "rot")) then finishBody(t.b) end
		phase, wait = "apply", WAIT
		step = step + 1
	end
end)
