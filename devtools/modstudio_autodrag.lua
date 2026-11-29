-- Mod Studio auto drag test: drives Mod Studio's own gizmo drag code (the same
-- functions a mouse drag uses) on body parts, so the drag log
-- (data/script/modstudio/draglog.txt) shows what each drag does in game.
-- Every test is undone afterwards. Runs once Mod Studio is open.

local V, M = nil, nil
local tests = {
	{ label = "Tori R Hand move X +0.3", drags = { { p = 0, b = 11, op = "move", k = 1, d = 0.3 } } },
	{ label = "Tori R Hand move Z +0.3", drags = { { p = 0, b = 11, op = "move", k = 3, d = 0.3 } } },
	{ label = "Tori R Hand rotate Z 30", drags = { { p = 0, b = 11, op = "rot", k = 3, deg = 30 } } },
	{ label = "Tori R Hand rotate Z 30 then move X +0.3", drags = {
		{ p = 0, b = 11, op = "rot", k = 3, deg = 30 }, { p = 0, b = 11, op = "move", k = 1, d = 0.3 } } },
	{ label = "Tori R Thigh rotate X 30", drags = { { p = 0, b = 15, op = "rot", k = 1, deg = 30 } } },
	{ label = "Tori Chest move Y +0.3", drags = { { p = 0, b = 2, op = "move", k = 2, d = 0.3 } } },
	{ label = "Uke R Hand move X +0.3", drags = { { p = 1, b = 11, op = "move", k = 1, d = 0.3 } } },
	{ label = "Uke R Foot move Z +0.3", drags = { { p = 1, b = 19, op = "move", k = 3, d = 0.3 } } },
	{ label = "Uke L Hand rotate Z 30", drags = { { p = 1, b = 12, op = "rot", k = 3, deg = 30 } } },
	{ label = "Uke Head move X (should be refused)", drags = { { p = 1, b = 0, op = "move", k = 1, d = 0.3 } } }
}

local function log(s) if (MS and MS.dlog) then MS.dlog(s) end end

local function screen(v)
	local x, y = get_screen_pos(v[1], v[2], v[3])
	return x, y
end

-- Runs one drag through Mod Studio's gizmo code. Returns true if it started.
local function selectFor(dr)
	MS.UI.selectTab("players")
	MS.UI.selectBody(dr.p, dr.b)
end

local function doDrag(dr)
	local ctx = MS.gizmoContext()
	if (not ctx or ctx.kind ~= "body") then
		log("  (test) no body gizmo for P" .. dr.p .. " body " .. dr.b .. " - got " .. tostring(ctx and ctx.kind))
		return false
	end
	local c = ctx.pivot
	local axis = M.col(ctx.A, dr.k)
	local handle, pts = nil, {}
	if (dr.op == "move") then
		handle = { type = "axis", k = dr.k }
		for i = 0, 4 do pts[#pts + 1] = V.add(c, V.mul(axis, dr.d * i / 4)) end
	else
		handle = { type = "ring", k = dr.k }
		local u = math.abs(axis[3]) < 0.9 and V.norm(V.cross(axis, { 0, 0, 1 })) or V.norm(V.cross(axis, { 1, 0, 0 }))
		local w = V.cross(axis, u)
		for i = 0, 6 do
			local a = math.rad(dr.deg * i / 6)
			pts[#pts + 1] = V.add(c, V.add(V.mul(u, 0.4 * math.cos(a)), V.mul(w, 0.4 * math.sin(a))))
		end
	end
	local x0, y0 = screen(pts[1])
	if (not MS.beginDrag(handle, x0, y0, ctx)) then return false end
	for i = 2, #pts do
		local x, y = screen(pts[i])
		MS.updateDrag(x, y)
	end
	MS.endDrag()
	return true
end

local step, dragI, wait, started, undoCount, selected, ptStep = 1, 1, 30, false, 0, false, 0
pcall(remove_hooks, "msautodrag")
add_hook("draw3d", "msautodrag", function()
	if (wait > 0) then wait = wait - 1; return end
	if (not started) then
		local ok, active = pcall(is_mod_maker_mode_active)
		if (not (ok and active and MS and MS.active and MS.dlog and MS.beginDrag)) then wait = 10; return end
		if (TB_MENU_MAIN_ISOPEN == 1) then
			-- The main menu covers the 3D view; close it so screen points are real.
			pcall(close_menu)
			wait = 30
			return
		end
		V, M = MS.V, MS.M
		MS.settings.dragLog = true -- the results go to the drag log
		started = true
		log("===== auto drag test start =====")
		wait = 20
		return
	end
	local t = tests[step]
	if (not t) then
		-- Whole-player tests: move / turn, then measure heads, centres, facing.
		ptStep = ptStep + 1
		local function heads()
			local out = {}
			for p = 0, 1 do
				local w = MS.bodyWorld(p, 0)
				local r, l = MS.bodyWorld(p, 5), MS.bodyWorld(p, 8)
				local c = MS.playerWorldCenter(p)
				local yaw = (r and l) and math.deg(math.atan2(l.pos[2] - r.pos[2], l.pos[1] - r.pos[1])) or 0
				out[#out + 1] = string.format("P%d head (%.3f,%.3f,%.3f) centre (%.3f,%.3f,%.3f) yaw %.1f", p,
					w.pos[1], w.pos[2], w.pos[3], c[1], c[2], c[3], yaw)
			end
			return table.concat(out, " | ")
		end
		if (ptStep == 1) then
			MS.setRule("engageplayerpos", "0")
			MS.setRule("engageplayerrot", "0,0,0,0,0,0")
			MS.needRefresh = true
			MS.flush(true)
			wait = 20
		elseif (ptStep == 2) then
			log("=== player test start: " .. heads())
			log("=== test: move Tori x +0.5")
			MS.movePlayerBy(0, { 0.5, 0, 0 }, { label = "Move player" })
			wait = 30
		elseif (ptStep == 3) then
			log("  after: " .. heads())
			log("=== test: move Uke y +0.5")
			MS.movePlayerBy(1, { 0, 0.5, 0 }, { label = "Move player" })
			wait = 30
		elseif (ptStep == 4) then
			log("  after: " .. heads())
			log("=== test: Uke face the other way")
			MS.faceToggle(1)
			wait = 40
		elseif (ptStep == 5) then
			log("  after: " .. heads())
			for _ = 1, 3 do pcall(MS.undo) end
			wait = 40
		elseif (ptStep == 6) then
			log("  after undo x3: " .. heads())
			MS.setRule("engageplayerpos", "0")
			MS.setRule("engageplayerrot", "0,0,0,0,0,0")
			MS.needRefresh = true
			MS.flush(true)
			log("===== auto drag test done =====")
			pcall(remove_hooks, "msautodrag")
		end
		return
	end
	if (dragI == 1 and not selected) then log("=== test: " .. t.label) end
	local dr = t.drags[dragI]
	if (dr and not selected) then
		pcall(selectFor, dr)
		selected = true
		wait = 8
		return
	end
	if (dr) then
		selected = false
		local ok, res = pcall(doDrag, dr)
		if (not ok) then log("  (test) error: " .. tostring(res)) elseif (res) then undoCount = undoCount + 1 end
		dragI = dragI + 1
		wait = 16 -- the log measures the result 8 frames after release
		return
	end
	for _ = 1, undoCount do pcall(MS.undo) end
	undoCount, dragI = 0, 1
	step = step + 1
	wait = 16
end)
