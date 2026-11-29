

local MS = MS
local V, M = MS.V, MS.M
local clock = MS.clock
local abs, sqrt, floor, atan2 = math.abs, math.sqrt, math.floor, math.atan2

MS.G = MS.G or {}
local G = MS.G

local AXIS_COLORS = {
	{ 0.95, 0.27, 0.27 },
	{ 0.40, 0.85, 0.30 },
	{ 0.30, 0.55, 1.00 }
}
local HOVER_COLOR = { 1, 0.85, 0.2 }
local SELECT_COLOR = { 0.35, 0.9, 1 }
local PRIMARY_COLOR = { 1, 0.85, 0.3 }
local HOVER_OUTLINE = { 1, 1, 1 }

MS.VIEW_COLORS = {
	{ "cyan", "Cyan", { 0.35, 0.9, 1 } },
	{ "yellow", "Yellow", { 1, 0.85, 0.2 } },
	{ "white", "White", { 1, 1, 1 } },
	{ "pink", "Pink", { 1, 0.5, 0.8 } },
	{ "green", "Green", { 0.45, 1, 0.45 } },
	{ "orange", "Orange", { 1, 0.55, 0.15 } },
	{ "purple", "Purple", { 0.75, 0.55, 1 } }
}

local function viewColor(name, fallback)
	for _, c in ipairs(MS.VIEW_COLORS) do
		if (c[1] == name) then return c[3] end
	end
	return fallback
end

function MS.applyViewColors()
	local st = MS.settings or {}
	for _, pair in ipairs({
		{ SELECT_COLOR, viewColor(st.selColor, { 0.35, 0.9, 1 }) },
		{ PRIMARY_COLOR, viewColor(st.primaryColor, { 1, 0.85, 0.3 }) },
		{ HOVER_COLOR, viewColor(st.hoverColor, { 1, 0.85, 0.2 }) },
		{ HOVER_OUTLINE, viewColor(st.hoverOutline, { 1, 1, 1 }) }
	}) do
		pair[1][1], pair[1][2], pair[1][3] = pair[2][1], pair[2][2], pair[2][3]
	end
end

local function outlineW() return MS.clamp(tonumber(MS.settings.outlineWidth) or 1.5, 0.5, 5) end
local function gizmoW() return MS.clamp(tonumber(MS.settings.gizmoWidth) or 1, 0.5, 3) end
local HIER_COLOR = { 0.80, 0.55, 1 }
local AXIS_NAMES = { "X", "Y", "Z" }

local function modDown(f)
	local ok, v = pcall(f)
	if (not ok) then return false end
	if (type(v) == "number") then return v > 0 end
	return v == true
end
local function ctrlDown() return modDown(get_keyboard_ctrl) end
local function shiftDown() return modDown(get_keyboard_shift) end
local function altDown() return modDown(get_keyboard_alt) end
MS.ctrlDown, MS.shiftDown, MS.altDown = ctrlDown, shiftDown, altDown

function MS.snapActive()
	local s = MS.settings.snap
	if (ctrlDown()) then s = not s end
	return s
end

function MS.mouseRay(x, y)
	local ok1, ax, ay, az = pcall(ray_world_point, x, y, 1)
	local ok2, bx, by, bz = pcall(ray_world_point, x, y, 6)
	if (not ok1 or not ok2 or ax == nil or bx == nil) then
		return nil
	end
	local a, b = { ax, ay, az }, { bx, by, bz }
	local d = V.norm(V.sub(b, a))
	if (V.len(d) < 0.5) then return nil end
	return V.sub(a, d), d
end

local function rayPlane(ro, rd, p, n)
	local denom = V.dot(n, rd)
	if (abs(denom) < 1e-5) then return nil end
	local t = V.dot(n, V.sub(p, ro)) / denom
	if (t < 0) then return nil end
	return V.add(ro, V.mul(rd, t))
end

local function lineRayParam(p0, u, ro, rd)
	local w0 = V.sub(p0, ro)
	local b = V.dot(u, rd)
	local d = V.dot(u, w0)
	local e = V.dot(rd, w0)
	local denom = 1 - b * b
	if (denom < 1e-4) then return nil end
	return (b * e - d) / denom
end

local function camVectors()
	local ok, cam = pcall(get_camera_info)
	if (not ok or not cam or not cam.pos) then
		return { 0, -5, 2 }, { 0, 0, 1 }, { 0, 1, 0 }, { 1, 0, 0 }, { 0, 0, 1 }
	end
	local pos = { cam.pos.x, cam.pos.y, cam.pos.z }
	local look = { cam.lookat.x, cam.lookat.y, cam.lookat.z }
	local fwd = V.norm(V.sub(look, pos))
	local right = V.cross(fwd, { 0, 0, 1 })
	if (V.len(right) < 1e-3) then right = { 1, 0, 0 } end
	right = V.norm(right)
	local up = V.norm(V.cross(right, fwd))
	return pos, look, fwd, right, up
end
MS.camVectors = camVectors

local function shapeMatrix(o)
	return M.fromEuler(o.rot_x, o.rot_y, o.rot_z)
end

local function tabOpen(id)
	return MS.UI and MS.UI.isTabOpen and MS.UI.isTabOpen(id)
end
MS.tabOpen = tabOpen

local function placingPlayers()
	return tabOpen("players") and MS.UI.sub ~= nil and MS.UI.sub.players == "place"
end

local function rotFromTB(r)
	if (type(r) ~= "table") then return nil end
	local function g(n) return r["r" .. n] or r[n + 1] end
	if (type(g(0)) ~= "number") then return nil end
	return { { g(0), g(1), g(2) }, { g(4), g(5), g(6) }, { g(8), g(9), g(10) } }
end

function MS.bodyWorld(p, b)
	local ok, info = pcall(get_body_info, p, b)
	if (not ok or type(info) ~= "table" or not info.pos or not info.sides) then return nil end
	return {
		pos = { info.pos.x, info.pos.y, info.pos.z },
		R = rotFromTB(info.rot) or M.identity(),
		sides = { info.sides.x or 0, info.sides.y or 0, info.sides.z or 0 },
		shape = info.shape or 1
	}
end

function MS.jointWorld(p, j)
	local pos
	local ok, v = pcall(get_joint_pos2, p, j)
	if (ok and type(v) == "table" and v.x) then
		pos = { v.x, v.y, v.z }
	else
		local ok2, x, y, z = pcall(get_joint_pos, p, j)
		if (ok2 and type(x) == "number") then pos = { x, y, z } end
	end
	if (not pos) then return nil end
	local okr, r = pcall(get_joint_radius, p, j)
	local cached = MS.joints[p] and MS.joints[p][j]
	return { pos = pos, radius = (okr and type(r) == "number") and r or (cached and cached.radius) or 0.1 }
end

function MS.playerFrame(p)
	local bm = MS.bodies[p]
	local wr, wl = MS.bodyWorld(p, 5), MS.bodyWorld(p, 8)
	if (not bm or not bm[5] or not bm[8] or not wr or not wl) then return M.identity() end
	local vm = { bm[8].pos_x - bm[5].pos_x, bm[8].pos_y - bm[5].pos_y }
	local vw = { wl.pos[1] - wr.pos[1], wl.pos[2] - wr.pos[2] }
	if (vm[1] * vm[1] + vm[2] * vm[2] < 1e-6 or vw[1] * vw[1] + vw[2] * vw[2] < 1e-6) then return M.identity() end
	local yaw = math.deg(atan2(vw[2], vw[1]) - atan2(vm[2], vm[1]))
	yaw = MS.round(yaw, 0.01)
	if (abs(yaw) < 0.05) then return M.identity() end
	return M.axisAngle({ 0, 0, 1 }, yaw)
end

local function rayOBB(ro, rd, pos, R, half)
	local Rt = M.transpose(R)
	local o = M.apply(Rt, V.sub(ro, pos))
	local d = M.apply(Rt, rd)
	local tmin, tmax = -math.huge, math.huge
	for k = 1, 3 do
		if (abs(d[k]) < 1e-9) then
			if (abs(o[k]) > half[k]) then return nil end
		else
			local t1, t2 = (-half[k] - o[k]) / d[k], (half[k] - o[k]) / d[k]
			if (t1 > t2) then t1, t2 = t2, t1 end
			if (t1 > tmin) then tmin = t1 end
			if (t2 < tmax) then tmax = t2 end
			if (tmin > tmax) then return nil end
		end
	end
	if (tmax < 0) then return nil end
	return tmin >= 0 and tmin or 0
end

local function raySphere(ro, rd, c, r)
	local oc = V.sub(ro, c)
	local b = V.dot(oc, rd)
	local cc = V.dot(oc, oc) - r * r
	local disc = b * b - cc
	if (disc < 0) then return nil end
	local s = math.sqrt(disc)
	local t = -b - s
	if (t < 0) then t = -b + s end
	if (t < 0) then return nil end
	return t
end

local function rayCapsule(ro, rd, pos, R, r, len)
	local a = M.col(R, 3)
	local p0 = V.sub(pos, V.mul(a, len / 2))

	local w0 = V.sub(ro, p0)
	local b = V.dot(rd, a)
	local d, e = V.dot(rd, w0), V.dot(a, w0)
	local denom = 1 - b * b
	local s, t
	if (denom < 1e-6) then
		s, t = 0, e
	else
		s = (b * e - d) / denom
		t = (e - b * d) / denom
	end
	t = MS.clamp(t, 0, len)
	s = math.max(0, V.dot(rd, V.sub(V.add(p0, V.mul(a, t)), ro)))
	local q = V.add(p0, V.mul(a, t))
	local hit = raySphere(ro, rd, q, r)
	if (hit) then return hit end
	local dist = V.dist(V.add(ro, V.mul(rd, s)), q)
	if (dist <= r) then return s end
	return nil
end

local function rayBody(ro, rd, w)
	local s = w.sides
	if (w.shape == 0) then
		return raySphere(ro, rd, w.pos, math.max(0.01, s[1]))
	elseif (w.shape == 2) then
		return rayCapsule(ro, rd, w.pos, w.R, math.max(0.01, s[1]), math.max(0, s[2]))
	end
	return rayOBB(ro, rd, w.pos, w.R, { s[1] / 2, s[2] / 2, s[3] / 2 })
end

function MS.pickBody(x, y)
	local ro, rd = MS.mouseRay(x, y)
	if (not ro) then return nil end
	local best, bp, bb = math.huge, nil, nil
	for p = 0, math.max(1, MS.numPlayers) - 1 do
		for b = 0, MS.numBodies(p) - 1 do
			local w = MS.bodyWorld(p, b)
			local t = w and rayBody(ro, rd, w)
			if (t and t < best) then best, bp, bb = t, p, b end
		end
	end
	if (bp == nil) then return nil end
	return bp, bb, best
end

function MS.pickJoint(x, y)
	local ro, rd = MS.mouseRay(x, y)
	if (not ro) then return nil end
	local best, bp, bj = math.huge, nil, nil
	for p = 0, math.max(1, MS.numPlayers) - 1 do
		for j = 0, MS.numJoints(p) - 1 do
			local w = MS.jointWorld(p, j)
			local t = w and raySphere(ro, rd, w.pos, math.max(0.08, w.radius * 1.4))
			if (t and t < best) then best, bp, bj = t, p, j end
		end
	end
	if (bp == nil) then return nil end
	return bp, bj, best
end

function MS.gizmoContext()
	local localSpace = MS.settings.space == "local"
	if (placingPlayers() and MS.bodySel and MS.bodies[MS.bodySel.p]) then

		local p = MS.bodySel.p
		local c = MS.playerWorldCenter(p)
		if (c) then
			return { kind = "player", p = p, pivot = c, A = M.identity(), W = MS.playerFrame(p), rot = false, scale = false }
		end
	end
	if (tabOpen("players") and MS.settings.bodyGizmo and MS.bodySel) then
		local o = MS.bodies[MS.bodySel.p] and MS.bodies[MS.bodySel.p][MS.bodySel.b]
		if (o) then
			local w = MS.bodyWorld(MS.bodySel.p, MS.bodySel.b)
			local W = MS.playerFrame(MS.bodySel.p)
			local pv = G.drag and G.drag.preview
			if (pv and pv.kind == "body" and pv.p == MS.bodySel.p and pv.b == MS.bodySel.b) then
				w = { pos = pv.pos, R = pv.R }
			end
			return { kind = "body", p = MS.bodySel.p, b = MS.bodySel.b,
				pivot = w and w.pos or { o.pos_x, o.pos_y, o.pos_z },
				A = localSpace and (w and w.R or shapeMatrix(o)) or M.identity(), W = W, rot = true, scale = true }
		end
	elseif (tabOpen("joints") and MS.settings.bodyGizmo and MS.jointSel) then
		local o = MS.joints[MS.jointSel.p] and MS.joints[MS.jointSel.p][MS.jointSel.j]
		if (o) then
			local w = MS.jointWorld(MS.jointSel.p, MS.jointSel.j)
			local pv = G.drag and G.drag.preview
			if (w and pv and pv.kind == "joint" and pv.p == MS.jointSel.p and pv.j == MS.jointSel.j) then
				w = { pos = pv.pos, radius = w.radius }
			end
			return { kind = "joint", p = MS.jointSel.p, j = MS.jointSel.j,
				pivot = w and w.pos or { o.pos_x, o.pos_y, o.pos_z },
				A = M.identity(), W = MS.playerFrame(MS.jointSel.p), rot = false, scale = false }
		end
	end
	if (MS.vertexSel and MS.tris[MS.vertexSel.tri]) then
		local t = MS.tris[MS.vertexSel.tri]
		return { kind = "vertex", tri = MS.vertexSel.tri, key = MS.vertexSel.key, pivot = V.copy(t[MS.vertexSel.key]),
			A = M.identity(), rot = false, scale = false }
	end
	local center = MS.selCenter()
	if (not center) then return nil end
	local A = M.identity()
	if (localSpace) then
		local triId = MS.selSingleTri()
		if (triId) then
			local s = MS.triSlices(MS.tris[triId])[1]
			if (s) then A = s.R end
		elseif (MS.primary and MS.objs[MS.primary]) then
			A = MS.objRot(MS.primary)
		end
	end
	return { kind = "env", pivot = center, A = A, rot = true, scale = true }
end

local function captureItems(ctx)
	local items = {}
	if (ctx.kind == "player") then
		local p = ctx.p
		local it = { p = p, bodies = {}, joints = {}, center = MS.playerModCenter(p) or { 0, 0, 0 } }
		for b = 0, MS.numBodies(p) - 1 do
			local o = MS.bodies[p][b]
			if (o) then it.bodies[b] = { pos = { o.pos_x, o.pos_y, o.pos_z }, R = shapeMatrix(o) } end
		end
		for j = 0, MS.numJoints(p) - 1 do
			local o = MS.joints[p] and MS.joints[p][j]
			if (o) then it.joints[j] = { pos = { o.pos_x, o.pos_y, o.pos_z }, axis = { o.axis_x or 0, o.axis_y or 0, o.axis_z or 0 } } end
		end

		it.world, it.jworld = {}, {}
		for b = 0, MS.numBodies(p) - 1 do
			local w = MS.bodyWorld(p, b)
			if (w) then it.world[b] = w.pos end
		end
		for j = 0, MS.numJoints(p) - 1 do
			local w = MS.jointWorld(p, j)
			if (w) then it.jworld[j] = w.pos end
		end
		items.player = it
	elseif (ctx.kind == "body") then
		local o = MS.bodies[ctx.p][ctx.b]
		local w = MS.bodyWorld(ctx.p, ctx.b)
		items.body = { p = ctx.p, b = ctx.b, pos = { o.pos_x, o.pos_y, o.pos_z }, R = shapeMatrix(o),
			pivot = MS.bodyPivot(ctx.p, ctx.b),
			type = o.type, dims = { o.sides_x or 0, o.sides_y or 0, o.sides_z or 0 },
			world = w and w.pos, worldR = w and w.R, worldSides = w and w.sides, shape = w and w.shape }
	elseif (ctx.kind == "joint") then
		local o = MS.joints[ctx.p][ctx.j]
		local w = MS.jointWorld(ctx.p, ctx.j)
		items.joint = { p = ctx.p, j = ctx.j, pos = { o.pos_x, o.pos_y, o.pos_z }, world = w and w.pos }
	elseif (ctx.kind == "vertex") then
		items.vertex = { tri = ctx.tri, key = ctx.key, pos = V.copy(MS.tris[ctx.tri][ctx.key]) }
	else

		local tris, plain = MS.selSplitFamily()
		items.objs = {}
		for _, idx in ipairs(plain) do
			local o = MS.objs[idx]
			table.insert(items.objs, { idx = idx, pos = MS.objPos(idx), R = MS.objRot(idx), type = o.type,
				dims = { o.dims_x or 0, o.dims_y or 0, o.dims_z or 0 } })
		end
		items.tris = {}
		for id in pairs(tris) do
			local t = MS.tris[id]
			table.insert(items.tris, { id = id, a = V.copy(t.a), b = V.copy(t.b), c = V.copy(t.c), thick = t.thick })
		end
	end
	return items
end

local function scaleDims(shape, dims, fl, snap)
	local d
	if (shape == 0) then
		local f = math.max(fl[1], fl[2], fl[3])
		if (f == 1) then f = math.min(fl[1], fl[2], fl[3]) end
		d = { dims[1] * f, dims[2] * f, dims[3] * f }
	elseif (shape == 2) then
		local fr = fl[1] ~= 1 and fl[1] or fl[2]
		d = { dims[1] * fr, dims[2] * fl[3], dims[3] * fr }
	else
		d = { dims[1] * fl[1], dims[2] * fl[2], dims[3] * fl[3] }
	end
	for k = 1, 3 do
		if (snap and MS.settings.scaleStep > 0) then
			d[k] = math.max(MS.settings.scaleStep, MS.round(d[k], MS.settings.scaleStep))
		end
		d[k] = math.max(0.01, d[k])
	end
	return d
end

local function localFactors(R, axisWorld, f)
	if (not axisWorld) then return { f, f, f } end
	local best, bestDot = 1, -1
	for j = 1, 3 do
		local dd = abs(V.dot(M.col(R, j), axisWorld))
		if (dd > bestDot) then best, bestDot = j, dd end
	end
	local fl = { 1, 1, 1 }
	fl[best] = f
	return fl
end

local function applyOp(drag, op)
	local items, pivot = drag.items, drag.pivot0
	local snap = drag.snap
	local function tpos(p)
		if (op.move) then return V.add(p, op.move) end
		if (op.rot) then return V.add(pivot, M.apply(op.rot, V.sub(p, pivot))) end
		local d = V.sub(p, pivot)
		if (op.scaleAxis) then
			d = V.add(d, V.mul(op.scaleAxis, V.dot(d, op.scaleAxis) * (op.scale - 1)))
		else
			d = V.mul(d, op.scale)
		end
		return V.add(pivot, d)
	end

	local W = drag.ctx and drag.ctx.W
	local worldMove, worldRot = op.move, op.rot
	drag.lastOp = op
	if ((items.body or items.joint) and W) then
		local Wt = M.transpose(W)
		local o2 = {}
		for k, v in pairs(op) do o2[k] = v end
		if (op.move) then o2.move = M.apply(Wt, op.move) end
		if (op.rot) then o2.rot = M.mul(M.mul(Wt, op.rot), W) end
		if (op.scaleAxis) then o2.scaleAxis = M.apply(Wt, op.scaleAxis) end
		op = o2
	end

	if (items.player) then

		local it = items.player
		local p = it.p
		if (not worldMove) then return end
		drag.pTotal = V.add(drag.pBase or { 0, 0, 0 }, worldMove)
		for b, wp in pairs(it.world or {}) do
			local np = V.add(wp, worldMove)
			pcall(set_body_pos, p, b, np[1], np[2], np[3])
		end
		for j, wp in pairs(it.jworld or {}) do
			local np = V.add(wp, worldMove)
			pcall(set_joint_pos, p, j, np[1], np[2], np[3])
		end
		return
	end

	drag.livePreview = ((items.body and items.body.world) or (items.joint and items.joint.world)) and true or false
	if (items.body and items.body.world) then
		local it = items.body
		drag.preview = { kind = "body", p = it.p, b = it.b, shape = it.shape,
			pos = worldMove and V.add(it.world, worldMove) or it.world,
			R = worldRot and M.mul(worldRot, it.worldR) or it.worldR, sides = it.worldSides }
	elseif (items.joint and items.joint.world) then
		drag.preview = { kind = "joint", p = items.joint.p, j = items.joint.j,
			pos = worldMove and V.add(items.joint.world, worldMove) or items.joint.world }
	end

	if (items.body) then
		local it = items.body
		local R = it.R
		if (op.rot) then R = M.mul(op.rot, it.R) end
		local np = op.move and V.add(it.pos, op.move) or it.pos

		local comp
		if (it.pivot) then
			local q = it.pivot
			local centre = V.add(q, M.apply(it.R, V.sub(it.pos, q)))
			local want = op.move and V.add(centre, op.move) or centre
			np = V.add(q, M.apply(M.transpose(R), V.sub(want, q)))
		end
		local x, y, z = M.toEuler(R)
		local d = it.dims
		if (op.scale) then d = scaleDims(it.type, it.dims, localFactors(it.R, op.scaleAxis, op.scale), snap) end
		if (drag.preview and drag.preview.kind == "body" and op.scale) then drag.preview.sides = d end
		local fields = { pos_x = np[1], pos_y = np[2], pos_z = np[3], sides_x = d[1], sides_y = d[2], sides_z = d[3] }

		if (op.rot) then fields.rot_x, fields.rot_y, fields.rot_z = x, y, z end
		drag.pending = { kind = "body", p = it.p, i = it.b, fields = fields, comp = comp }
		return
	end
	if (items.joint) then
		local it = items.joint
		local np = op.move and V.add(it.pos, op.move) or it.pos
		local keep = {}
		for b, o in pairs(MS.bodies[it.p] or {}) do
			if (MS.BODY_PIVOT[b] == it.j and o.pos_x) then
				local R = shapeMatrix(o)
				if (not (abs(R[1][1] - 1) < 1e-6 and abs(R[2][2] - 1) < 1e-6 and abs(R[3][3] - 1) < 1e-6)) then
					local c0 = { o.pos_x, o.pos_y, o.pos_z }
					local centre = V.add(it.pos, M.apply(R, V.sub(c0, it.pos)))
					local nc0 = V.add(np, M.apply(M.transpose(R), V.sub(centre, np)))
					keep[b] = { pos_x = nc0[1], pos_y = nc0[2], pos_z = nc0[3] }
				end
			end
		end
		drag.pending = { kind = "joint", p = it.p, i = it.j, fields = { pos_x = np[1], pos_y = np[2], pos_z = np[3] }, keep = keep }
		return
	end
	if (items.vertex) then
		local it = items.vertex
		local t = MS.tris[it.tri]
		if (t) then
			t[it.key] = op.move and V.add(it.pos, op.move) or V.copy(it.pos)
			MS.triBuild(it.tri)
		end
		return
	end
	for _, it in ipairs(items.objs or {}) do
		if (MS.objs[it.idx]) then
			MS.setObjPos(it.idx, tpos(it.pos))
			if (op.rot) then
				MS.setObjRot(it.idx, M.mul(op.rot, it.R))
			elseif (op.move) then

			else
				MS.setObjRot(it.idx, it.R)
				local d = it.dims
				if (op.scale) then d = scaleDims(it.type, it.dims, localFactors(it.R, op.scaleAxis, op.scale), snap) end
				MS.objSet(it.idx, "dims_x", d[1])
				MS.objSet(it.idx, "dims_y", d[2])
				MS.objSet(it.idx, "dims_z", d[3])
			end
		end
	end
	for _, it in ipairs(items.tris or {}) do
		local t = MS.tris[it.id]
		if (t) then
			t.a, t.b, t.c = tpos(it.a), tpos(it.b), tpos(it.c)
			if (op.scale and not op.scaleAxis) then
				t.thick = math.max(0.01, it.thick * op.scale)
			end
			MS.triBuild(it.id)
		end
	end
end

local function snapMoveDelta(drag, d, axes)
	if (not drag.snap or MS.settings.gridStep <= 0) then return d end
	local step = MS.settings.gridStep
	local worldFrame = drag.worldFrame
	local kind = drag.ctx and drag.ctx.kind
	if (kind == "body" or kind == "joint" or kind == "player") then
		local out = V.copy(d)
		for k = 1, 3 do
			if (axes[k]) then out[k] = MS.round(out[k], step) end
		end
		return out
	end
	if (worldFrame) then

		local target = V.add(drag.pivot0, d)
		for k = 1, 3 do
			if (axes[k]) then target[k] = MS.round(target[k], step) end
		end
		return V.sub(target, drag.pivot0)
	end
	local A = drag.A
	local comps = M.apply(M.transpose(A), d)
	for k = 1, 3 do
		if (axes[k]) then comps[k] = MS.round(comps[k], step) end
	end
	return M.apply(A, comps)
end

local function isIdentity(A)
	return abs(A[1][1] - 1) < 1e-6 and abs(A[2][2] - 1) < 1e-6 and abs(A[3][3] - 1) < 1e-6
end

local function freshProj()
	local pr = MS.proj
	if (pr and MS.clock() - pr.t < 0.5) then return pr end
	return nil
end

local function analyticLocalRay(x, y)
	local pr = freshProj()
	if (not pr or not x or not y) then return nil end
	local dx, dy = x - pr.cx, y - pr.cy
	local a = (dx * pr.uy - dy * pr.ux) / pr.det
	local b = (pr.rx * dy - pr.ry * dx) / pr.det
	local n = sqrt(a * a + b * b + pr.depth * pr.depth)
	return { a / n, b / n, pr.depth / n }
end

local function legacyLocalRay(x, y)
	local ro, rd = MS.mouseRay(x, y)
	if (not ro) then return nil end
	local f, r, u
	local okW, w, h = pcall(get_window_size)
	if (okW and w and h and w > 0 and h > 0) then
		local cro, cd = MS.mouseRay(w / 2, h / 2)
		if (cro) then
			f = cd
			r = V.cross(f, { 0, 0, 1 })
			r = V.len(r) < 1e-3 and { 1, 0, 0 } or V.norm(r)
			u = V.norm(V.cross(r, f))
		end
	end
	if (not f) then
		local _, _, cf, cr, cu = camVectors()
		f, r, u = cf, cr, cu
	end
	return { V.dot(rd, r), V.dot(rd, u), V.dot(rd, f) }
end

local function heldLocalRay(x, y)
	return analyticLocalRay(x, y) or legacyLocalRay(x, y)
end

local function heldWorldRay(lr)
	local pr = freshProj()
	local pos, f, r, u
	if (pr) then
		pos, f, r, u = pr.pos, pr.fwd, pr.right, pr.up
	else
		local _
		pos, _, f, r, u = camVectors()
	end
	local rd = V.norm(V.add(V.mul(r, lr[1]), V.add(V.mul(u, lr[2]), V.mul(f, lr[3]))))
	return pos, rd, f, r, u
end

local function initHeld(drag, x, y)
	local lr = heldLocalRay(x, y)
	if (not lr) then
		drag.held = nil
		return
	end
	local pos, rd, f, r, u = heldWorldRay(lr)
	local t = math.max(0.6, V.dot(V.sub(drag.pivot0, pos), rd))
	local off = V.sub(drag.pivot0, V.add(pos, V.mul(rd, t)))
	drag.held = { lray = lr, t = t, off = { V.dot(off, r), V.dot(off, u), V.dot(off, f) }, msg = "Holding" }
	drag.heldD = nil
end

function MS.tickHeld(drag, mx, my)
	local hd = drag and drag.held
	if (not hd or not drag.started) then return end
	local lr = analyticLocalRay(mx or G.mouseX, my or G.mouseY)
	if (lr) then hd.lray = lr end
	local pos, rd, f, r, u = heldWorldRay(hd.lray)
	local o = hd.off
	local target = V.add(V.add(pos, V.mul(rd, hd.t)), V.add(V.mul(r, o[1]), V.add(V.mul(u, o[2]), V.mul(f, o[3]))))
	drag.snap = MS.snapActive()
	local d = snapMoveDelta(drag, V.sub(target, drag.pivot0), { true, true, true })
	drag.readout = hd.msg .. ": " .. MS.fmt(V.dist(pos, V.add(drag.pivot0, d))) .. " from camera"
	if (drag.heldD and V.dist(d, drag.heldD) < 1e-5) then return end
	drag.heldD = d
	applyOp(drag, { move = d })
end

MS.DRAG_LOG = "modstudio/draglog.txt"
local function dlog(s)
	if (not MS.settings.dragLog) then return end
	local f = io.open(MS.DRAG_LOG, "a")
	local okT, t = pcall(function() return os.date("%H:%M:%S") end)
	if (f) then f:write((okT and t or "") .. " " .. s .. "\n"); f:close() end
end
MS.dlog = dlog
local function dv(v) return v and string.format("(%.3f,%.3f,%.3f)", v[1], v[2], v[3]) or "nil" end
local function dctx(ctx)
	if (not ctx) then return "none" end
	if (ctx.kind == "body") then return "body P" .. ctx.p .. " " .. tostring(MS.BODY_NAMES[ctx.b] or ctx.b) .. "(" .. ctx.b .. ")" end
	if (ctx.kind == "joint") then return "joint P" .. ctx.p .. " " .. tostring(MS.JOINT_NAMES[ctx.j] or ctx.j) .. "(" .. ctx.j .. ")" end
	if (ctx.kind == "player") then return "whole player P" .. ctx.p end
	return ctx.kind
end
local function allBodies()
	local t = {}
	for p = 0, (MS.numPlayers or 2) - 1 do
		t[p] = {}
		for b = 0, MS.numBodies(p) - 1 do
			local w = MS.bodyWorld(p, b)
			if (w) then t[p][b] = w.pos end
		end
	end
	return t
end

function MS.beginDrag(handle, x, y, ctx)
	ctx = ctx or MS.gizmoContext()
	if (not ctx) then dlog("drag refused: no gizmo target (nothing selected for the open tab)"); return false end
	if (ctx.kind == "body" and ctx.b == 0 and ctx.W and not isIdentity(ctx.W)
		and (handle.type == "axis" or handle.type == "plane" or handle.type == "free" or handle.type == "direct")) then
		MS.toast("Uke turns around his head, so move the head on Tori - both fighters share one body")
		dlog("drag refused: Uke head move (" .. handle.type .. ")")
		return false
	end

	local dup = false
	if (ctx.kind == "env" and handle.type ~= "direct" and altDown() and MS.settings.altDuplicate ~= false) then
		local clip = MS.copySelection()
		if (clip) then
			MS.pushUndo("Duplicate drag")
			local list = MS.pasteClip(clip, { 0, 0, 0 })
			if (#list > 0) then
				dup = true
				ctx = MS.gizmoContext() or ctx
				MS.toast("Dragging a copy of " .. #list .. " object" .. (#list == 1 and "" or "s") .. " (Esc / right-click cancels)")
			else
				table.remove(MS.undoStack)
			end
		end
	end
	local ro, rd = MS.mouseRay(x, y)
	local drag = {
		handle = handle, ctx = ctx, x0 = x, y0 = y,
		pivot0 = V.copy(ctx.pivot), A = ctx.A, worldFrame = isIdentity(ctx.A),
		items = captureItems(ctx), started = handle.type ~= "direct", angle = 0
	}

	drag.origItems, drag.origPivot = drag.items, drag.pivot0
	if (ctx.kind == "body" or ctx.kind == "joint" or ctx.kind == "player") then
		drag.logSnap = allBodies()
		dlog("drag start: " .. dctx(ctx) .. " handle " .. handle.type .. (handle.k and (" axis " .. handle.k) or "") ..
			" pivot " .. dv(ctx.pivot) .. (ctx.W and (" playerYaw " .. string.format("%.1f", math.deg(atan2(ctx.W[2][1], ctx.W[1][1])))) or ""))
	end
	local A = ctx.A
	local _, _, fwd = camVectors()
	if (handle.type == "axis" or handle.type == "saxis") then
		drag.axis = M.col(A, handle.k)
		drag.t0 = ro and lineRayParam(drag.pivot0, drag.axis, ro, rd)
		local okA, ax0, ay0 = pcall(get_screen_pos, drag.pivot0[1], drag.pivot0[2], drag.pivot0[3])
		local tip = V.add(drag.pivot0, drag.axis)
		local okB, ax1, ay1 = pcall(get_screen_pos, tip[1], tip[2], tip[3])
		if (okA and okB and ax0 and ax1) then drag.sAxis = { ax1 - ax0, ay1 - ay0 } end
		if (handle.type == "axis" and handle.fake) then

			local g = MS.frame and MS.frame.giz
			drag.fake = handle.fake
			drag.ppu = (g and g.L and g.L > 0) and (MS.settings.gizmoSize / g.L) or 100
		end
	elseif (handle.type == "plane") then
		drag.normal = M.col(A, handle.k)
	elseif (handle.type == "free") then
		drag.normal = V.mul(fwd, -1)
	elseif (handle.type == "direct") then
		if (handle.vertical) then
			local h = { fwd[1], fwd[2], 0 }
			drag.normal = V.len(h) > 1e-3 and V.norm(h) or { 0, 1, 0 }
		elseif (handle.cameraPlane) then
			drag.normal = V.mul(fwd, -1)
		else
			drag.normal = { 0, 0, 1 }
		end
	elseif (handle.type == "ring") then
		drag.normal = M.col(A, handle.k)
	end
	if (drag.normal and ro) then
		drag.hit0 = rayPlane(ro, rd, drag.pivot0, drag.normal)
		if (drag.hit0) then drag.lastVec = V.sub(drag.hit0, drag.pivot0) end
	end
	if (handle.type == "suni") then
		local c = MS.frame and MS.frame.giz and MS.frame.giz.center
		drag.screenPivot = c
	end
	G.drag = drag
	G.mouseX, G.mouseY = x, y
	local camPos, look = camVectors()
	G.dragCam = { V.copy(camPos), V.copy(look) }
	pcall(disable_mouse_camera_movement)
	drag.dup = dup
	if (handle.type == "direct" and (ctx.kind == "env" or ctx.kind == "player")) then
		initHeld(drag, x, y)
	end
	if (drag.started and not dup and ctx.kind ~= "player") then
		drag.undoPushed = true
		MS.pushUndo(({ axis = "Move", plane = "Move", free = "Move", ring = "Rotate", saxis = "Scale", suni = "Scale" })[handle.type] or "Edit")
	end
	return true
end

function MS.updateDrag(x, y)
	local drag = G.drag
	if (not drag) then return end
	if (not drag.started) then
		if (abs(x - drag.x0) + abs(y - drag.y0) < 5) then return end
		drag.started = true
		if (drag.ctx.kind ~= "player") then drag.undoPushed = true; MS.pushUndo("Move") end

		if (drag.held) then initHeld(drag, x, y) end
	end
	if (drag.held) then

		if (not freshProj()) then
			local lr = legacyLocalRay(x, y)
			if (lr) then drag.held.lray = lr end
		end
		MS.tickHeld(drag, x, y)
		drag.mx, drag.my = x, y
		return
	end
	if (drag.needRebase) then

		MS.rebaseAt(drag, G.prevMouseX or x, G.prevMouseY or y)
	end
	drag.snap = MS.snapActive()
	local ro, rd = MS.mouseRay(x, y)
	if (not ro) then return end
	local h = drag.handle
	local op, readout

	if (h.type == "axis") then
		local t = lineRayParam(drag.pivot0, drag.axis, ro, rd)
		if (drag.fake) then
			t, drag.t0 = ((x - drag.x0) * drag.fake[1] + (y - drag.y0) * drag.fake[2]) / drag.ppu, 0
		elseif (not drag.t0 or drag.screenAxis) then
			local sa = drag.sAxis
			local l2 = sa and (sa[1] * sa[1] + sa[2] * sa[2]) or 0
			if (l2 > 4) then
				if (not drag.screenAxis) then
					drag.screenAxis = true
					MS.dlog("  axis drag: 3D ray missed at start, measuring on screen instead")
				end
				t, drag.t0 = ((x - drag.x0) * sa[1] + (y - drag.y0) * sa[2]) / l2, 0
			end
		end
		if (not t and not drag.loggedRayLoss) then
			drag.loggedRayLoss = true
			MS.dlog("  axis drag: 3D ray lost at " .. x .. "," .. y .. (drag.t0 and "" or " (no start point either)"))
		end
		if (t and drag.t0) then
			local axes = { false, false, false }
			axes[h.k] = true
			local d = snapMoveDelta(drag, V.mul(drag.axis, t - drag.t0), axes)
			op = { move = d }
			readout = AXIS_NAMES[h.k] .. " " .. (V.dot(d, drag.axis) >= 0 and "+" or "") .. MS.fmt(V.dot(d, drag.axis))
		end
	elseif (h.type == "plane" or h.type == "free" or h.type == "direct") then

		local grazing = abs(V.dot(rd, drag.normal)) < 0.06
		local hit = (not grazing) and drag.hit0 and rayPlane(ro, rd, drag.pivot0, drag.normal)
		if (hit and V.dist(hit, ro) > 250) then hit = nil end
		if (hit) then
			local d = V.sub(hit, drag.hit0)
			local axes = { true, true, true }
			if (h.type == "plane") then
				axes[h.k] = false
				d = V.sub(d, V.mul(drag.normal, V.dot(d, drag.normal)))
			elseif (h.type == "direct" and not h.vertical and not h.cameraPlane and not drag.pushed) then
				axes[3] = false
				d[3] = 0
			end
			d = snapMoveDelta(drag, d, axes)
			op = { move = d }
			readout = "Move " .. MS.fmt(d[1]) .. ", " .. MS.fmt(d[2]) .. ", " .. MS.fmt(d[3])
		end
	elseif (h.type == "ring") then
		local hit = rayPlane(ro, rd, drag.pivot0, drag.normal)
		local useScreen = abs(V.dot(rd, drag.normal)) < 0.12 or not hit or not drag.lastVec
		if (useScreen) then
			drag.angle = ((x - drag.x0) - (y - drag.y0)) * 0.6
		else
			local v1 = V.sub(hit, drag.pivot0)
			local a = drag.lastVec
			local s = V.dot(V.cross(a, v1), drag.normal)
			local c = V.dot(a, v1)
			drag.angle = drag.angle + math.deg(atan2(s, c))
			drag.lastVec = v1
		end
		local ang = drag.angle
		if (drag.snap and MS.settings.rotStep > 0) then
			ang = MS.round(ang, MS.settings.rotStep)
		end
		op = { rot = M.axisAngle(drag.normal, ang) }
		readout = AXIS_NAMES[h.k] .. " " .. MS.fmt(ang) .. " deg"
	elseif (h.type == "saxis") then
		local t = lineRayParam(drag.pivot0, drag.axis, ro, rd)
		if (t and drag.t0 and abs(drag.t0) > 1e-3) then
			local f = math.max(0.02, t / drag.t0)
			op = { scaleAxis = drag.axis, scale = f }
			readout = AXIS_NAMES[h.k] .. " x" .. string.format("%.2f", f)
		end
	elseif (h.type == "suni") then
		local f
		local sp = drag.screenPivot
		local d0 = sp and sqrt((drag.x0 - sp[1]) ^ 2 + (drag.y0 - sp[2]) ^ 2) or 0
		if (sp and d0 > 25) then
			f = sqrt((x - sp[1]) ^ 2 + (y - sp[2]) ^ 2) / d0
		else
			f = math.exp(((x - drag.x0) - (y - drag.y0)) / 140)
		end
		f = math.max(0.02, f)
		op = { scale = f }
		readout = "Scale x" .. string.format("%.2f", f)
	end

	if (op) then
		applyOp(drag, op)
		drag.readout = readout
		drag.mx, drag.my = x, y
	end
end

function MS.endDrag()
	local drag = G.drag
	if (not drag) then return end
	G.drag = nil
	pcall(enable_mouse_camera_movement)
	if (drag.started) then
		local pd = drag.pending
		if (pd and drag.logSnap) then
			local it = drag.items.body or drag.items.joint
			local lo = drag.lastOp or {}
			local expect = drag.preview and drag.preview.pos
			local fieldsTxt = {}
			for f, v in pairs(pd.fields) do table.insert(fieldsTxt, f .. "=" .. string.format("%.3f", v)) end
			table.sort(fieldsTxt)
			dlog("  release: op " .. (lo.move and ("move " .. dv(lo.move)) or lo.rot and "rotate" or lo.scale and ("scale " .. string.format("%.2f", lo.scale)) or "none") ..
				" | old stored pos " .. dv(it and it.pos) .. " pivot " .. dv(it and it.pivot) ..
				" | writing " .. table.concat(fieldsTxt, " ") .. " | expect centre " .. dv(expect))
			local snap, ctx = drag.logSnap, drag.ctx
			MS.afterFrames(8, function()
				local after = allBodies()
				local got
				if (ctx.kind == "body") then
					local w = MS.bodyWorld(ctx.p, ctx.b); got = w and w.pos
				else
					local w = MS.jointWorld(ctx.p, ctx.j); got = w and w.pos
				end
				local miss = (got and expect) and V.len(V.sub(got, expect)) or nil
				local moved = {}
				for p, list in pairs(after) do
					for b, pos in pairs(list) do
						local old = snap[p] and snap[p][b]
						if (old and V.len(V.sub(pos, old)) > 0.01 and not (ctx.kind == "body" and b == ctx.b)) then
							table.insert(moved, "P" .. p .. " " .. tostring(MS.BODY_NAMES[b] or b) .. " " .. dv(V.sub(pos, old)))
						end
					end
				end
				local readback = {}
				if (ctx.kind == "body") then
					for _, f in ipairs({ "pos_x", "pos_y", "pos_z", "rot_x", "rot_y", "rot_z" }) do
						local ok, v = pcall(get_mod_body, ctx.p, ctx.b, f)
						table.insert(readback, f .. "=" .. ((ok and type(v) == "number") and string.format("%.3f", v) or tostring(v)))
					end
				end
				dlog("  result: centre now " .. dv(got) .. (miss and string.format(" (%.3f from expected)", miss) or "") ..
					" | game has " .. table.concat(readback, " ") ..
					" | other parts that moved: " .. (#moved > 0 and table.concat(moved, "; ", 1, math.min(#moved, 8)) .. (#moved > 8 and (" +" .. (#moved - 8) .. " more") or "") or "none"))
			end)
		end
		if (pd) then

			local set = pd.kind == "body" and MS.bodySet or MS.jointSet
			for f, v in pairs(pd.fields) do set(pd.p, pd.i, f, v) end
			for b, fields in pairs(pd.keep or {}) do
				for f, v in pairs(fields) do MS.bodySet(pd.p, b, f, v) end
			end
			if (pd.comp) then

				local c = pd.comp
				for b, o in pairs(MS.bodies[pd.p] or {}) do
					if (b ~= 0 and o.pos_x) then
						MS.bodySet(pd.p, b, "pos_x", o.pos_x + c[1])
						MS.bodySet(pd.p, b, "pos_y", o.pos_y + c[2])
						MS.bodySet(pd.p, b, "pos_z", o.pos_z + c[3])
					end
				end
				for j, o in pairs(MS.joints[pd.p] or {}) do
					if (o.pos_x) then
						MS.jointSet(pd.p, j, "pos_x", o.pos_x + c[1])
						MS.jointSet(pd.p, j, "pos_y", o.pos_y + c[2])
						MS.jointSet(pd.p, j, "pos_z", o.pos_z + c[3])
					end
				end
			end
			if (MS.settings.symmetry) then
				if (pd.kind == "body") then MS.mirrorBody(pd.p, pd.i, true) else MS.mirrorJoint(pd.p, pd.i, true) end
				local other = pd.kind == "body" and MS.BODY_MIRROR[pd.i] or (pd.kind == "joint" and MS.JOINT_MIRROR[pd.i])
				if (other) then
					local names = pd.kind == "body" and MS.BODY_NAMES or MS.JOINT_NAMES
					MS.toast("Live symmetry also changed " .. tostring(names[other] or other) .. " (turn it off on the Tools tab)")
				end
			end
			MS.flush(true)
		end
		if (drag.ctx and drag.ctx.kind == "player") then
			dlog("  release whole player P" .. drag.ctx.p .. ": moved " .. dv(drag.pTotal) .. " (applied through the custom start pos rule)")
		end
		if (drag.ctx and drag.ctx.kind == "player" and drag.pTotal and V.len(drag.pTotal) > 1e-4) then

			MS.movePlayerBy(drag.ctx.p, drag.pTotal, { label = "Move player", previewed = true })
		end
		MS.UI.requestRefresh()
	end
end

function MS.endDragSilently()
	if (G.drag) then
		G.drag = nil
		pcall(enable_mouse_camera_movement)
	end
	G.marquee = nil
end

function MS.cancelDrag()
	local drag = G.drag
	if (not drag) then return end
	if (drag.dup) then

		MS.endDragSilently()
		local e = table.remove(MS.undoStack)
		if (e) then MS.restore(e.snap) end
		MS.toast("Cancelled - copy removed")
		MS.UI.requestRefresh()
		return
	end
	if (drag.started) then
		drag.items, drag.pivot0 = drag.origItems, drag.origPivot
		applyOp(drag, { move = { 0, 0, 0 } })
		if (drag.handle.type ~= "axis" and drag.handle.type ~= "plane" and drag.handle.type ~= "free" and drag.handle.type ~= "direct") then
			applyOp(drag, { scale = 1 })
		end

		if (drag.undoPushed) then table.remove(MS.undoStack) end
	end
	MS.endDragSilently()
	MS.toast("Cancelled")
	MS.UI.requestRefresh()
end

local function P(v)
	local x, y, z = get_screen_pos(v[1], v[2], v[3])
	return { x, y, ok = (z == 0) }
end

local PROJ_DEPTH, PROJ_SPAN = 10, 4
function MS.updateProj()
	local pos, _, fwd, right, up = camVectors()
	local C = V.add(pos, V.mul(fwd, PROJ_DEPTH))
	local pc = P(C)
	local pr = P(V.add(C, V.mul(right, PROJ_SPAN)))
	local pu = P(V.add(C, V.mul(up, PROJ_SPAN)))
	if (not (pc.ok and pr.ok and pu.ok)) then return end

	local rx, ry = (pr[1] - pc[1]) / PROJ_SPAN, (pr[2] - pc[2]) / PROJ_SPAN
	local ux, uy = (pu[1] - pc[1]) / PROJ_SPAN, (pu[2] - pc[2]) / PROJ_SPAN
	local det = rx * uy - ry * ux
	if (abs(det) < 1e-3) then return end
	MS.proj = { pos = pos, fwd = fwd, right = right, up = up, cx = pc[1], cy = pc[2],
		rx = rx, ry = ry, ux = ux, uy = uy, det = det, depth = PROJ_DEPTH, t = MS.clock() }
end

local function boxCorners(pos, R, e)
	local out = {}
	for _, sx in ipairs({ -1, 1 }) do
		for _, sy in ipairs({ -1, 1 }) do
			for _, sz in ipairs({ -1, 1 }) do
				table.insert(out, V.add(pos, M.apply(R, { sx * e[1] / 2, sy * e[2] / 2, sz * e[3] / 2 })))
			end
		end
	end
	return out
end
local BOX_EDGES = { { 1, 2 }, { 3, 4 }, { 5, 6 }, { 7, 8 }, { 1, 3 }, { 2, 4 }, { 5, 7 }, { 6, 8 }, { 1, 5 }, { 2, 6 }, { 3, 7 }, { 4, 8 } }

local function outline(shape, pos, R, dims, right)
	if (shape == 0) then
		local c = P(pos)
		local e = P(V.add(pos, V.mul(right, dims[1])))
		if (c.ok and e.ok) then
			return { circle = { c[1], c[2], sqrt((e[1] - c[1]) ^ 2 + (e[2] - c[2]) ^ 2) } }
		end
		return nil
	end
	local ext = MS.shapeExtents(shape, dims[1], dims[2], dims[3])
	local corners = boxCorners(pos, R, ext)
	local pc = {}
	for i, c in ipairs(corners) do pc[i] = P(c) end
	local segs = {}
	for _, e in ipairs(BOX_EDGES) do
		local a, b = pc[e[1]], pc[e[2]]
		if (a.ok and b.ok) then table.insert(segs, { a[1], a[2], b[1], b[2] }) end
	end
	return { segs = segs }
end

local function objOutline(idx, right)
	local o = MS.objs[idx]
	return outline(o.type, MS.objPos(idx), MS.objRot(idx), { o.dims_x or 0, o.dims_y or 0, o.dims_z or 0 }, right)
end

function MS.buildFrame()
	local F = { centers = {}, outlines = {}, labels = {}, links = {}, verts = {}, triEdges = {}, hier = {} }
	local _, _, fwd, right = camVectors()
	F.right, F.fwd = right, fwd

	for idx in pairs(MS.objs) do
		local c = P(MS.objPos(idx))
		if (c.ok) then F.centers[idx] = c end
	end

	local tris, plain = MS.selSplit()
	local count = 0
	for _, idx in ipairs(plain) do
		count = count + 1
		if (count > 300) then break end
		local ol = objOutline(idx, right)
		if (ol) then
			ol.color = idx == MS.primary and PRIMARY_COLOR or SELECT_COLOR
			table.insert(F.outlines, ol)
		end
	end
	for id in pairs(tris) do
		local t = MS.tris[id]
		local pa, pb, pc = P(t.a), P(t.b), P(t.c)
		F.triEdges[id] = { pa, pb, pc }
		F.verts[id] = { a = pa, b = pb, c = pc }
	end
	if (G.hoverObj and MS.objs[G.hoverObj] and not MS.sel[G.hoverObj]) then
		local m = MS.meta[G.hoverObj]
		if (m and m.tri and MS.tris[m.tri]) then
			local t = MS.tris[m.tri]
			F.hoverTri = { P(t.a), P(t.b), P(t.c) }
		else
			local ol = objOutline(G.hoverObj, right)
			if (ol) then
				ol.color = HOVER_OUTLINE
				ol.alpha = 0.45
				table.insert(F.outlines, ol)
			end
		end
	end

	local function bodyOutline(p, b, color, alpha)
		local w = MS.bodyWorld(p, b)
		local pv = G.drag and G.drag.preview
		if (pv and pv.kind == "body" and pv.p == p and pv.b == b and pv.pos) then
			w = { pos = pv.pos, R = pv.R or (w and w.R), sides = pv.sides or (w and w.sides), shape = pv.shape or (w and w.shape) }
		end
		if (not w or not w.R or not w.sides) then return end
		local ol = outline(w.shape, w.pos, w.R, w.sides, right)
		if (ol) then
			ol.color, ol.alpha = color, alpha
			table.insert(F.outlines, ol)
		end
	end
	if (tabOpen("players")) then
		if (MS.bodySel) then bodyOutline(MS.bodySel.p, MS.bodySel.b, PRIMARY_COLOR) end
		if (G.hoverBody and not (MS.bodySel and MS.bodySel.p == G.hoverBody.p and MS.bodySel.b == G.hoverBody.b)) then
			bodyOutline(G.hoverBody.p, G.hoverBody.b, HOVER_OUTLINE, 0.5)
		end
	end
	if (tabOpen("joints") and MS.jointSel) then
		local o = MS.joints[MS.jointSel.p] and MS.joints[MS.jointSel.p][MS.jointSel.j]
		local w = MS.jointWorld(MS.jointSel.p, MS.jointSel.j)
		local pv = G.drag and G.drag.preview
		if (w and pv and pv.kind == "joint" and pv.p == MS.jointSel.p and pv.j == MS.jointSel.j) then w = { pos = pv.pos, radius = w.radius } end
		if (o and w) then
			local W = MS.playerFrame(MS.jointSel.p)
			local pos = w.pos
			local axis = V.norm(M.apply(W, { o.axis_x or 0, o.axis_y or 0, o.axis_z or 0 }))
			local c = P(pos)
			local e = P(V.add(pos, V.mul(right, math.max(0.05, w.radius))))
			local a1 = P(V.add(pos, V.mul(axis, 0.4)))
			local a2 = P(V.sub(pos, V.mul(axis, 0.4)))
			if (c.ok and e.ok) then
				local ol = { circle = { c[1], c[2], sqrt((e[1] - c[1]) ^ 2 + (e[2] - c[2]) ^ 2) }, color = PRIMARY_COLOR, segs = {} }
				if (a1.ok and a2.ok) then table.insert(ol.segs, { a1[1], a1[2], a2[1], a2[2] }) end
				table.insert(F.outlines, ol)
			end
		end
	end

	if (MS.settings.showLinks or tabOpen("links")) then
		for j, ej in pairs(MS.ejs) do
			local o1, o2 = MS.objs[ej.obj1], MS.objs[ej.obj2]
			if (o1 and o2) then
				local a, b = P(MS.objPos(ej.obj1)), P(MS.objPos(ej.obj2))
				local jp = P({ ej.pos_x or 0, ej.pos_y or 0, ej.pos_z or 0 })
				table.insert(F.links, { a = a, b = b, j = jp, selected = MS.ejSel == j })
			end
		end
	end

	if (MS.settings.showHierarchy ~= false or (MS.UI and MS.UI.parentPick)) then
		local set = MS.selKeys()
		local H = (next(set) ~= nil or MS.settings.showAllHierarchy) and MS.hier() or nil
		if (H) then
			local done, n = {}, 0
			local function addLine(child, parent, strong)
				local id = child .. ">" .. parent
				if (done[id] or n > 400) then return end
				done[id] = true
				n = n + 1
				table.insert(F.hier, { a = P(MS.nodePos(child)), b = P(MS.nodePos(parent)), strong = strong })
			end
			for key in pairs(set) do
				if (H.parent[key]) then addLine(key, H.parent[key], true) end
				for _, d in ipairs(MS.descendants(key, H)) do addLine(d, H.parent[d], true) end
			end
			if (MS.settings.showAllHierarchy) then
				for child, parent in pairs(H.parent) do addLine(child, parent, false) end
			end
			if (MS.childrenFollow() and next(set) ~= nil) then
				local m = 0
				for key in pairs(MS.withDescendants(set, H)) do
					if (not set[key]) then
						m = m + 1
						if (m > 150) then break end
						local kind, id = MS.parseNodeKey(key)
						local ol
						if (kind == "t") then
							local t = MS.tris[id]
							local pa, pb, pc = P(t.a), P(t.b), P(t.c)
							ol = { segs = {} }
							for _, e in ipairs({ { pa, pb }, { pb, pc }, { pc, pa } }) do
								if (e[1].ok and e[2].ok) then table.insert(ol.segs, { e[1][1], e[1][2], e[2][1], e[2][2] }) end
							end
						else
							ol = objOutline(id, right)
						end
						if (ol) then
							ol.color, ol.alpha = HIER_COLOR, 0.55
							table.insert(F.outlines, ol)
						end
					end
				end
			end
		end
	end

	local m = MS.measure
	if (m and m.a) then
		F.measure = { a = P(m.a), b = m.b and P(m.b) or nil, pa = m.a, pb = m.b }
	end

	if (placingPlayers()) then
		local r = MS.dojoShape()
		if (r) then
			local c = MS.dojoCenter()
			F.dojoHandle = P({ c[1] + r, c[2], 0.02 })
		end
	end

	if (MS.settings.showLabels) then
		local n = 0
		for idx, c in pairs(F.centers) do
			local m = MS.meta[idx]
			if ((not (m and m.tri) or MS.tris[m.tri].objs[1] == idx) and not (MS.isHidden and MS.isHidden(idx))) then
				n = n + 1
				if (n > 200) then break end
				table.insert(F.labels, { c[1], c[2], MS.objName(idx) })
			end
		end
	end

	local ctx = (MS.settings.tool ~= "select") and MS.gizmoContext() or nil
	if (G.drag and G.drag.started) then ctx = MS.gizmoContext() end
	if (ctx and (MS.settings.tool == "move" or (MS.settings.tool == "rotate" and ctx.rot) or (MS.settings.tool == "scale" and ctx.scale) or ctx.kind == "vertex" or ctx.kind == "joint")) then
		local tool = MS.settings.tool
		if (ctx.kind == "vertex" or ctx.kind == "joint") then tool = "move" end
		local pivot = ctx.pivot
		local c = P(pivot)
		local r = P(V.add(pivot, right))
		if (c.ok and r.ok) then
			local ppu = sqrt((r[1] - c[1]) ^ 2 + (r[2] - c[2]) ^ 2)
			if (ppu > 0.01) then
				local L = MS.settings.gizmoSize / ppu

				local noCenter = not MS.settings.gizmoCenter
				local g = { tool = tool, center = c, L = L, axes = {}, planes = {}, rings = {}, noCenter = noCenter }
				for k = 1, 3 do
					local dir = M.col(ctx.A, k)
					local tip = P(V.add(pivot, V.mul(dir, L)))
					local base = P(V.add(pivot, V.mul(dir, L * 0.18)))
					g.axes[k] = { tip = tip, base = base, ok = tip.ok and base.ok and ((tip[1] - c[1]) ^ 2 + (tip[2] - c[2]) ^ 2) > 196 }
					if (tool == "move" and not g.axes[k].ok) then

						local away = V.dot(dir, fwd) > 0
						local fd = away and { 0.7071, -0.7071 } or { -0.7071, 0.7071 }
						g.axes[k] = { tip = { c[1] + fd[1] * 52, c[2] + fd[2] * 52, ok = true },
							base = { c[1] + fd[1] * 12, c[2] + fd[2] * 12, ok = true }, ok = true, fake = fd }
					end
				end
				if (tool == "move" and MS.settings.gizmoPlanes) then
					for k = 1, 3 do
						local i, j = k % 3 + 1, (k + 1) % 3 + 1
						local di, dj = M.col(ctx.A, i), M.col(ctx.A, j)
						local q = {}
						for n, uv in ipairs({ { 0.22, 0.22 }, { 0.42, 0.22 }, { 0.42, 0.42 }, { 0.22, 0.42 } }) do
							q[n] = P(V.add(pivot, V.add(V.mul(di, uv[1] * L), V.mul(dj, uv[2] * L))))
						end
						g.planes[k] = { q = q, ok = q[1].ok and q[2].ok and q[3].ok and q[4].ok }
					end
				elseif (tool == "rotate") then
					for k = 1, 3 do
						local a1, a2 = M.col(ctx.A, k % 3 + 1), M.col(ctx.A, (k + 1) % 3 + 1)
						local pts, ok = {}, true
						for n = 0, 48 do
							local t = n / 48 * math.pi * 2
							local p = P(V.add(pivot, V.add(V.mul(a1, math.cos(t) * L * 0.85), V.mul(a2, math.sin(t) * L * 0.85))))
							if (not p.ok) then ok = false end
							pts[n + 1] = p
						end
						g.rings[k] = { pts = pts, ok = ok }
					end
				end
				F.giz = g
			end
		end
	end
	MS.frame = F
end

local function distSeg(px, py, ax, ay, bx, by)
	local dx, dy = bx - ax, by - ay
	local l2 = dx * dx + dy * dy
	local t = 0
	if (l2 > 0) then t = MS.clamp(((px - ax) * dx + (py - ay) * dy) / l2, 0, 1) end
	local cx, cy = ax + t * dx, ay + t * dy
	return sqrt((px - cx) ^ 2 + (py - cy) ^ 2)
end

local function inQuad(px, py, q)
	local sign = 0
	for i = 1, 4 do
		local a, b = q[i], q[i % 4 + 1]
		local cr = (b[1] - a[1]) * (py - a[2]) - (b[2] - a[2]) * (px - a[1])
		if (cr ~= 0) then
			local s = cr > 0 and 1 or -1
			if (sign == 0) then sign = s elseif (s ~= sign) then return false end
		end
	end
	return true
end

function MS.gizmoHit(x, y)
	local g = MS.frame and MS.frame.giz
	if (not g) then return nil end
	local c = g.center
	local dc = sqrt((x - c[1]) ^ 2 + (y - c[2]) ^ 2)
	if (g.tool == "move") then
		if (dc < 11 and not g.noCenter) then return { type = "free" } end
		for k = 1, 3 do
			local pl = g.planes[k]
			if (pl and pl.ok and inQuad(x, y, pl.q)) then return { type = "plane", k = k } end
		end
	elseif (g.tool == "scale") then
		if (dc < 12 and not g.noCenter) then return { type = "suni" } end
	end
	local best, bestD = nil, 9
	if (g.tool == "move" or g.tool == "scale") then
		for k = 1, 3 do
			local a = g.axes[k]
			if (a.ok) then
				local d = distSeg(x, y, a.base[1], a.base[2], a.tip[1], a.tip[2])
				local dt = sqrt((x - a.tip[1]) ^ 2 + (y - a.tip[2]) ^ 2) - 4
				d = math.min(d, dt)
				if (d < bestD) then best, bestD = { type = g.tool == "move" and "axis" or "saxis", k = k, fake = a.fake }, d end
			end
		end
	elseif (g.tool == "rotate") then
		for k = 1, 3 do
			local ring = g.rings[k]
			if (ring) then
				for n = 1, #ring.pts - 1 do
					local a, b = ring.pts[n], ring.pts[n + 1]
					if (a.ok and b.ok) then
						local d = distSeg(x, y, a[1], a[2], b[1], b[2])
						if (d < bestD) then best, bestD = { type = "ring", k = k }, d end
					end
				end
			end
		end
	end
	return best
end

local function vertexHit(x, y)
	local F = MS.frame
	if (not F) then return nil end
	for id, vs in pairs(F.verts) do
		for _, key in ipairs({ "a", "b", "c" }) do
			local p = vs[key]
			if (p and p.ok and (x - p[1]) ^ 2 + (y - p[2]) ^ 2 < 110) then
				return id, key
			end
		end
	end
	return nil
end

local function pickObj(x, y)
	MS.flush()
	local ok, idx, dist = pcall(pick_mod_envobj, x, y)
	if (ok and idx ~= nil and MS.objs[idx]) then
		local m = MS.meta[idx]
		if (m and m.locked) then return nil end
		if (MS.isHidden and MS.isHidden(idx)) then return nil end
		return idx, dist
	end
	return nil
end

function MS.pickAt(x, y)
	local idx, objDist = pickObj(x, y)
	objDist = objDist or math.huge
	local bp, bb, bt = MS.pickBody(x, y)
	local jp, jj, jt = MS.pickJoint(x, y)
	bt = (bp ~= nil and bt) or math.huge
	jt = (jp ~= nil and jt) or math.huge
	if (bt < objDist and bt <= jt) then return { kind = "body", p = bp, b = bb } end
	if (jt < objDist) then return { kind = "joint", p = jp, j = jj } end
	if (idx) then return { kind = "obj", idx = idx } end
	return nil
end

function MS.drawFloor3d()
	if (not draw_line_3d) then return end
	local camPos = camVectors()
	local function lift(base, x, y)
		local dx, dy, dz = x - camPos[1], y - camPos[2], base - camPos[3]
		return base + 0.002 * sqrt(dx * dx + dy * dy + dz * dz)
	end

	if (MS.settings.showGrid) then
		local step = tonumber(MS.settings.gridStep) or 0.25
		if (step <= 0.001) then step = 0.25 end
		local ext = math.max(1, tonumber(MS.settings.gridExtent) or 50)

		if (2 * ext / step > 400) then step = 1 end
		while (2 * ext / step > 400) do step = step * 2 end
		local n = floor(ext / step)
		local reach = n * step

		local segLen = 5
		local nLines = 2 * (2 * n + 1)
		while (nLines * math.ceil(2 * reach / segLen) > 3000) do segLen = segLen * 1.5 end
		local pieces = math.max(1, math.ceil(2 * reach / segLen))
		local function line(x1, y1, x2, y2, w)
			for k = 0, pieces - 1 do
				local ax, ay = x1 + (x2 - x1) * (k / pieces), y1 + (y2 - y1) * (k / pieces)
				local bx, by = x1 + (x2 - x1) * ((k + 1) / pieces), y1 + (y2 - y1) * ((k + 1) / pieces)
				local z = 0.02 + math.max(lift(0, ax, ay), lift(0, bx, by))
				pcall(draw_line_3d, ax, ay, z, bx, by, z, w)
			end
		end
		for i = -n, n do
			local v = i * step
			if (i == 0) then
				set_color(1, 0.35, 0.3, 0.8)
				line(-reach, 0, reach, 0, 2.5)
				set_color(0.4, 0.9, 0.35, 0.8)
				line(0, -reach, 0, reach, 2.5)
			else
				local major = abs(v - MS.round(v, 1)) < 1e-6
				if (major) then set_color(1, 1, 1, 0.4) else set_color(1, 1, 1, 0.18) end
				line(v, -reach, v, reach, major and 1.5 or 1)
				line(-reach, v, reach, v, major and 1.5 or 1)
			end
		end
	end

	local placing = placingPlayers()
	if (MS.settings.showDojo or placing) then
		local r, kind = MS.dojoShape()
		if (r) then
			local c = MS.dojoCenter()
			local z = lift(0.03, c[1], c[2])
			local w = placing and 4 or 3

			for pass = 1, 2 do
				if (pass == 1) then set_color(0, 0, 0, 0.5) else set_color(1, 0.85, 0.2, placing and 1 or 0.9) end
				local zz = pass == 1 and z - 0.006 or z
				local function sg(x1, y1, x2, y2)
					pcall(draw_line_3d, x1, y1, zz, x2, y2, zz, pass == 1 and w + 2 or w)
				end
				if (kind == 0) then
					local x1, x2, y1, y2 = c[1] - r, c[1] + r, c[2] - r, c[2] + r
					sg(x1, y1, x2, y1); sg(x2, y1, x2, y2); sg(x2, y2, x1, y2); sg(x1, y2, x1, y1)
				else
					local n = 96
					for i = 0, n - 1 do
						local a1, a2 = i / n * math.pi * 2, (i + 1) / n * math.pi * 2
						sg(c[1] + math.cos(a1) * r, c[2] + math.sin(a1) * r, c[1] + math.cos(a2) * r, c[2] + math.sin(a2) * r)
					end
				end
			end

			set_color(1, 0.85, 0.2, 0.8)
			local posts = {}
			if (kind == 0) then
				posts = { { c[1] - r, c[2] - r }, { c[1] + r, c[2] - r }, { c[1] + r, c[2] + r }, { c[1] - r, c[2] + r } }
			else
				for i = 0, 3 do posts[#posts + 1] = { c[1] + math.cos(i * math.pi / 2) * r, c[2] + math.sin(i * math.pi / 2) * r } end
			end
			for _, q in ipairs(posts) do pcall(draw_line_3d, q[1], q[2], 0.02, q[1], q[2], 0.35, w) end
		end
	end

	if (MS.settings.showCenter ~= false and MS.dojoCenter) then
		local okC, c = pcall(MS.dojoCenter)
		if (okC and c) then
			local z = lift(0.035, c[1], c[2])
			local L, rr = 0.35, 0.12
			for pass = 1, 2 do
				if (pass == 1) then set_color(0, 0, 0, 0.55) else set_color(1, 0.55, 0.15, 0.95) end
				local w = pass == 1 and 4.5 or 2.5
				local zz = pass == 1 and z - 0.004 or z
				pcall(draw_line_3d, c[1] - L, c[2], zz, c[1] + L, c[2], zz, w)
				pcall(draw_line_3d, c[1], c[2] - L, zz, c[1], c[2] + L, zz, w)
				local n = 24
				for i = 0, n - 1 do
					local a1, a2 = i / n * math.pi * 2, (i + 1) / n * math.pi * 2
					pcall(draw_line_3d, c[1] + math.cos(a1) * rr, c[2] + math.sin(a1) * rr, zz,
						c[1] + math.cos(a2) * rr, c[2] + math.sin(a2) * rr, zz, w)
				end
			end
			pcall(draw_line_3d, c[1], c[2], z, c[1], c[2], z + 0.25, 2.5)
		end
	end

	local m = MS.measure
	if (m and m.a and m.b) then
		set_color(0.35, 0.9, 1, 0.9)
		pcall(draw_line_3d, m.a[1], m.a[2], m.a[3] + 0.01, m.b[1], m.b[2], m.b[3] + 0.01, 3)
	end
end

function MS.draw3d()
	pcall(MS.updateProj)

	if (MS.drawModels) then pcall(MS.drawModels) end

	local tris = MS.selSplit()
	local function fill(t, a)
		set_color(SELECT_COLOR[1], SELECT_COLOR[2], SELECT_COLOR[3], a)
		pcall(draw_triangle, t.a[1], t.a[2], t.a[3], t.b[1], t.b[2], t.b[3], t.c[1], t.c[2], t.c[3])
		pcall(draw_triangle, t.a[1], t.a[2], t.a[3], t.c[1], t.c[2], t.c[3], t.b[1], t.b[2], t.b[3])
	end
	for id in pairs(tris) do fill(MS.tris[id], 0.22) end
end

local CLIP

function MS.viewportRect()
	local UI = MS.UI
	local W, H = WIN_W or 0, WIN_H or 0
	local x0, y0, x1, y1 = 0, 0, W, H
	if (not UI or not UI.roots or W <= 0 or H <= 0) then return x0, y0, x1, y1 end
	local skip = { [UI.dialog or false] = true, [UI.help or false] = true, [UI.tour or false] = true }
	for _, el in ipairs(UI.roots()) do
		if (el and not skip[el] and not el.destroyed and el.displayed ~= false and el.pos and el.size) then
			local x, y, w, h = el.pos.x, el.pos.y, el.size.w, el.size.h
			local tol = 3
			if (w > 0 and h > 0 and not (w >= W - tol and h >= H - tol)) then

				local best, depth
				local function try(edge, d)
					if (not depth or d < depth) then best, depth = edge, d end
				end
				if (x <= tol) then try("l", w) end
				if (x + w >= W - tol) then try("r", w) end
				if (y <= tol) then try("t", h) end
				if (y + h >= H - tol) then try("b", h) end
				if (not best) then

					if (w >= h) then best = (y + h / 2 < H / 2) and "t" or "b"
					else best = (x + w / 2 < W / 2) and "l" or "r" end
				end
				if (best == "l") then x0 = math.max(x0, x + w)
				elseif (best == "r") then x1 = math.min(x1, x)
				elseif (best == "t") then y0 = math.max(y0, y + h)
				else y1 = math.min(y1, y) end
			end
		end
	end
	return x0, y0, math.max(x0, x1), math.max(y0, y1)
end

local function inClip(x, y, m)
	if (not CLIP) then return true end
	m = m or 0
	return x >= CLIP[1] + m and x <= CLIP[3] - m and y >= CLIP[2] + m and y <= CLIP[4] - m
end

local function clipSeg(x1, y1, x2, y2, pad)
	if (not CLIP) then return x1, y1, x2, y2 end
	pad = pad or 0
	local xmin, ymin, xmax, ymax = CLIP[1] + pad, CLIP[2] + pad, CLIP[3] - pad, CLIP[4] - pad
	if (xmin >= xmax or ymin >= ymax) then return nil end
	local dx, dy = x2 - x1, y2 - y1
	local t0, t1 = 0, 1
	local p = { -dx, dx, -dy, dy }
	local q = { x1 - xmin, xmax - x1, y1 - ymin, ymax - y1 }
	for i = 1, 4 do
		if (p[i] == 0) then
			if (q[i] < 0) then return nil end
		else
			local r = q[i] / p[i]
			if (p[i] < 0) then
				if (r > t1) then return nil end
				if (r > t0) then t0 = r end
			else
				if (r < t0) then return nil end
				if (r < t1) then t1 = r end
			end
		end
	end
	return x1 + t0 * dx, y1 + t0 * dy, x1 + t1 * dx, y1 + t1 * dy
end

local function cline(x1, y1, x2, y2, w)
	local a, b, c, d = clipSeg(x1, y1, x2, y2, (w or 1) / 2)
	if (a) then pcall(draw_line, a, b, c, d, w) end
end

local function cquad(x, y, w, h)
	if (CLIP) then
		local ax, ay = math.max(x, CLIP[1]), math.max(y, CLIP[2])
		local bx, by = math.min(x + w, CLIP[3]), math.min(y + h, CLIP[4])
		if (bx <= ax or by <= ay) then return end
		x, y, w, h = ax, ay, bx - ax, by - ay
	end
	pcall(draw_quad, x, y, w, h)
end

local function line2d(a, b, w)
	cline(a[1], a[2], b[1], b[2], w)
end

local function disk(x, y, r)
	if (not inClip(x, y, r)) then return end
	pcall(draw_disk, x, y, 0, r, 20, 1, 0, 360, 0)
end

local function ring2d(x, y, r, w)
	local n = 48
	for i = 0, n - 1 do
		local a1, a2 = i / n * math.pi * 2, (i + 1) / n * math.pi * 2
		cline(x + math.cos(a1) * r, y + math.sin(a1) * r, x + math.cos(a2) * r, y + math.sin(a2) * r, w)
	end
end

local function text(str, x, y, r, g, b, a)
	if (CLIP) then
		local ok, w = pcall(get_string_length, str, 1)
		w = (ok and type(w) == "number") and w or 40
		if (not (inClip(x, y) and inClip(x + w, y + 16))) then return end
	end
	set_color(0, 0, 0, 0.6 * (a or 1))
	pcall(draw_text, str, x + 1, y + 1, 1)
	set_color(r or 1, g or 1, b or 1, a or 1)
	pcall(draw_text, str, x, y, 1)
end
MS.text2d = text

local function axisColor(k, hovered)
	if (hovered) then return HOVER_COLOR end
	return AXIS_COLORS[k]
end

local function sameHandle(h, t, k)
	return h and h.type == t and (k == nil or h.k == k)
end

local OVERLAY = { hits = {} }

local function overlayButton(x, y, w, h, label, on)
	if (on) then set_color(0.86, 0.88, 0.91, 0.95) else set_color(0.1, 0.11, 0.14, 0.82) end
	pcall(draw_quad, x, y, w, h)
	if (on) then set_color(0.08, 0.09, 0.11, 1) else set_color(0.93, 0.94, 0.96, 1) end
	pcall(draw_text, label, x + 8, y + math.floor((h - 16) / 2), 1)
end

function MS.drawOverlay()
	OVERLAY.hits = {}
	if (MS.testMode) then return end
	local x0, y0, x1, y1 = MS.viewportRect()
	if (x1 - x0 < 280 or y1 - y0 < 180) then return end
	local UIm = MS.UI
	local k = (UIm and UIm.k) or 1
	local st = MS.settings
	local h = math.floor(22 * k)
	local items = {
		{ st.space == "world" and "World" or "Local", UIm.toggleSpace, false },
		{ "Snap", UIm.toggleSnap, st.snap },
		{ "Grid", UIm.toggleGrid, st.showGrid },
		{ "Look", function()
			st.subTabs = st.subTabs or {}
			st.subTabs.settings = "look"
			UIm.selectTab("settings")
		end, false }
	}
	local x, y = x1 - 8, y0 + 8
	for i = #items, 1, -1 do
		local it = items[i]
		local ok, tw = pcall(get_string_length, it[1], 1)
		tw = (ok and type(tw) == "number") and tw or 36
		local w = tw + 16
		x = x - w
		overlayButton(x, y, w, h, it[1], it[3])
		table.insert(OVERLAY.hits, { x = x, y = y, w = w, h = h, fn = it[2] })
		x = x - 4
	end
	local r = math.floor(34 * k)
	local cx, cy = x1 - 8 - r, y + h + 10 + r
	MS.overlayBox = { x + 4, y, x1 - 8 - (x + 4), h + 10 + r * 2 }
	set_color(0.1, 0.11, 0.14, 0.5)
	pcall(draw_disk, cx, cy, 0, r, 32, 1, 0, 360, 0)
	local _, _, _, right, up = camVectors()
	local views = { "side", "front", "top" }
	local names = { "X", "Y", "Z" }
	local ends = {}
	for i = 1, 3 do
		local d = { i == 1 and 1 or 0, i == 2 and 1 or 0, i == 3 and 1 or 0 }
		local sx, sy = V.dot(d, right), -V.dot(d, up)
		ends[i] = { cx + sx * r * 0.7, cy + sy * r * 0.7, cx - sx * r * 0.7, cy - sy * r * 0.7 }
	end
	for i = 1, 3 do
		local c, e = AXIS_COLORS[i], ends[i]
		set_color(c[1], c[2], c[3], 0.45)
		pcall(draw_disk, e[3], e[4], 0, math.max(3, 4 * k), 12, 1, 0, 360, 0)
	end
	for i = 1, 3 do
		local c, e = AXIS_COLORS[i], ends[i]
		set_color(c[1], c[2], c[3], 1)
		pcall(draw_line, cx, cy, e[1], e[2], math.max(1.5, 2 * k))
		pcall(draw_disk, e[1], e[2], 0, 8 * k, 16, 1, 0, 360, 0)
		set_color(1, 1, 1, 1)
		pcall(draw_text, names[i], e[1] - 4, e[2] - 8, 1)
		local view = views[i]
		table.insert(OVERLAY.hits, { cx = e[1], cy = e[2], r = 10 * k, fn = function() MS.viewFrom(view) end })
	end
end

function MS.overlayClick(x, y)
	for _, hit in ipairs(OVERLAY.hits) do
		local inside
		if (hit.r) then
			inside = (x - hit.cx) ^ 2 + (y - hit.cy) ^ 2 <= hit.r ^ 2
		else
			inside = x >= hit.x and x <= hit.x + hit.w and y >= hit.y and y <= hit.y + hit.h
		end
		if (inside) then
			hit.fn()
			if (MS.UI and MS.UI.requestRefresh) then MS.UI.requestRefresh() end
			return true
		end
	end
	return false
end

function MS.draw2d()
	local F = MS.frame
	if (not F) then return end
	MS.applyViewColors()

	local UIm = MS.UI
	if (UIm and (UIm.modalOpen or (UIm.help and not UIm.help.destroyed) or (UIm.dialog and not UIm.dialog.destroyed))) then
		if (UIm.tourState and not (UIm.dialog and not UIm.dialog.destroyed)) then MS.drawOverlay() end
		return
	end
	local ow, gw = outlineW(), gizmoW()
	local cx0, cy0, cx1, cy1 = MS.viewportRect()
	CLIP = { cx0, cy0, cx1, cy1 }

	for _, ol in ipairs(F.outlines) do
		local c = ol.color
		set_color(c[1], c[2], c[3], ol.alpha or 0.95)
		for _, s in ipairs(ol.segs or {}) do cline(s[1], s[2], s[3], s[4], ow) end
		if (ol.circle) then ring2d(ol.circle[1], ol.circle[2], ol.circle[3], ow) end
	end
	if (F.hoverTri) then
		set_color(HOVER_OUTLINE[1], HOVER_OUTLINE[2], HOVER_OUTLINE[3], 0.5)
		local e = F.hoverTri
		for i = 1, 3 do
			local a, b = e[i], e[i % 3 + 1]
			if (a.ok and b.ok) then line2d(a, b, ow) end
		end
	end
	for _, e in pairs(F.triEdges) do
		set_color(SELECT_COLOR[1], SELECT_COLOR[2], SELECT_COLOR[3], 1)
		for i = 1, 3 do
			local a, b = e[i], e[i % 3 + 1]
			if (a.ok and b.ok) then line2d(a, b, ow + 0.5) end
		end
	end

	for id, vs in pairs(F.verts) do
		for _, key in ipairs({ "a", "b", "c" }) do
			local p = vs[key]
			if (p and p.ok) then
				local active = MS.vertexSel and MS.vertexSel.tri == id and MS.vertexSel.key == key
				local hov = G.hoverVertex and G.hoverVertex.tri == id and G.hoverVertex.key == key
				set_color(0, 0, 0, 0.7)
				disk(p[1], p[2], 8)
				if (active) then set_color(PRIMARY_COLOR[1], PRIMARY_COLOR[2], PRIMARY_COLOR[3], 1)
				elseif (hov) then set_color(HOVER_COLOR[1], HOVER_COLOR[2], HOVER_COLOR[3], 1)
				else set_color(1, 1, 1, 1) end
				disk(p[1], p[2], 6)
				text(string.upper(key), p[1] + 9, p[2] - 18)
			end
		end
	end

	for _, l in ipairs(F.hier or {}) do
		if (l.a.ok and l.b.ok) then
			set_color(HIER_COLOR[1], HIER_COLOR[2], HIER_COLOR[3], l.strong and 0.9 or 0.4)
			line2d(l.a, l.b, l.strong and 1.5 or 1)
			set_color(0, 0, 0, 0.6)
			disk(l.b[1], l.b[2], 5)
			set_color(HIER_COLOR[1], HIER_COLOR[2], HIER_COLOR[3], 1)
			disk(l.b[1], l.b[2], 3.5)
			disk(l.a[1], l.a[2], 2)
		end
	end

	for _, l in ipairs(F.links) do
		if (l.a.ok and l.b.ok) then
			if (l.selected) then set_color(1, 0.85, 0.2, 0.95) else set_color(1, 0.6, 0.2, 0.6) end
			line2d(l.a, l.b, l.selected and 2.5 or 1.5)
		end
		if (l.j.ok) then
			set_color(0, 0, 0, 0.7)
			disk(l.j[1], l.j[2], 6)
			if (l.selected) then set_color(1, 0.85, 0.2, 1) else set_color(1, 0.6, 0.2, 1) end
			disk(l.j[1], l.j[2], 4)
		end
	end

	for _, lb in ipairs(F.labels) do
		local ok, w = pcall(get_string_length, lb[3], 1)
		w = ok and w or 40
		text(lb[3], lb[1] - w / 2, lb[2] - 20, 1, 1, 1, 0.85)
	end

	local g = F.giz
	if (g) then
		local hov = G.drag and G.drag.handle or G.hover
		local c = g.center
		if (g.tool == "move" or g.tool == "scale") then
			for k = 1, 3 do
				local a = g.axes[k]
				if (a.ok) then
					local hovered = sameHandle(hov, g.tool == "move" and "axis" or "saxis", k)
					local col = axisColor(k, hovered)
					set_color(0, 0, 0, 0.45)
					cline(c[1], c[2], a.tip[1], a.tip[2], (hovered and 6 or 5) * gw)
					set_color(col[1], col[2], col[3], 1)
					cline(c[1], c[2], a.tip[1], a.tip[2], (hovered and 4 or 3) * gw)
					if (g.tool == "move") then
						set_color(0, 0, 0, 0.5)
						disk(a.tip[1], a.tip[2], 8)
						set_color(col[1], col[2], col[3], 1)
						disk(a.tip[1], a.tip[2], 6.5)
					else
						set_color(0, 0, 0, 0.5)
						cquad(a.tip[1] - 7, a.tip[2] - 7, 14, 14)
						set_color(col[1], col[2], col[3], 1)
						cquad(a.tip[1] - 5.5, a.tip[2] - 5.5, 11, 11)
					end
					text(AXIS_NAMES[k], a.tip[1] + 9, a.tip[2] - 9, col[1], col[2], col[3], 1)
				end
			end
			if (g.tool == "move") then
				for k = 1, 3 do
					local pl = g.planes[k]
					if (pl and pl.ok) then
						local hovered = sameHandle(hov, "plane", k)
						local col = axisColor(k, hovered)
						set_color(col[1], col[2], col[3], hovered and 1 or 0.75)
						for n = 1, 4 do line2d(pl.q[n], pl.q[n % 4 + 1], (hovered and 3 or 2) * gw) end
						local cx = (pl.q[1][1] + pl.q[3][1]) / 2
						local cy = (pl.q[1][2] + pl.q[3][2]) / 2
						set_color(col[1], col[2], col[3], hovered and 0.7 or 0.35)
						disk(cx, cy, 4)
					end
				end
			end
			if (g.noCenter) then

				set_color(1, 1, 1, 0.9)
				disk(c[1], c[2], 3)
			else
				local centerHover = sameHandle(hov, g.tool == "move" and "free" or "suni")
				set_color(0, 0, 0, 0.55)
				disk(c[1], c[2], 9)
				if (centerHover) then set_color(HOVER_COLOR[1], HOVER_COLOR[2], HOVER_COLOR[3], 1) else set_color(1, 1, 1, 1) end
				disk(c[1], c[2], 7)
			end
		elseif (g.tool == "rotate") then
			for k = 1, 3 do
				local ring = g.rings[k]
				if (ring) then
					local hovered = sameHandle(hov, "ring", k)
					local col = axisColor(k, hovered)
					set_color(col[1], col[2], col[3], hovered and 1 or 0.85)
					for n = 1, #ring.pts - 1 do
						local a, b = ring.pts[n], ring.pts[n + 1]
						if (a.ok and b.ok) then line2d(a, b, (hovered and 4 or 2.5) * gw) end
					end
				end
			end
			set_color(1, 1, 1, 0.9)
			disk(c[1], c[2], 4)
		end
	end

	local ms = F.measure
	if (ms) then
		for _, p in ipairs({ ms.a, ms.b }) do
			if (p and p.ok) then
				set_color(0, 0, 0, 0.7)
				disk(p[1], p[2], 7)
				set_color(0.35, 0.9, 1, 1)
				disk(p[1], p[2], 5)
			end
		end
		if (ms.b and ms.a.ok and ms.b.ok and ms.pb) then
			local d = V.sub(ms.pb, ms.pa)
			local s = MS.fmt(V.len(d)) .. "   (" .. MS.fmt(d[1]) .. ", " .. MS.fmt(d[2]) .. ", " .. MS.fmt(d[3]) .. ")"
			local mx, my = (ms.a[1] + ms.b[1]) / 2, (ms.a[2] + ms.b[2]) / 2
			local ok, w = pcall(get_string_length, s, 1)
			w = ok and w or 120
			set_color(0, 0, 0, 0.7)
			cquad(mx - w / 2 - 6, my - 26, w + 12, 22)
			text(s, mx - w / 2, my - 24, 0.6, 0.95, 1)
		end
	end

	local dh = F.dojoHandle
	if (dh and dh.ok) then
		set_color(0, 0, 0, 0.7)
		disk(dh[1], dh[2], 9)
		set_color(1, 0.85, 0.3, 1)
		disk(dh[1], dh[2], 7)
		text(G.dojoReadout or "Drag to resize the dojo", dh[1] + 12, dh[2] - 9, 1, 0.9, 0.5)
	end

	local mq = G.marquee
	if (mq and mq.active) then
		local x1, y1 = math.min(mq.x0, mq.x1), math.min(mq.y0, mq.y1)
		local w, h = abs(mq.x1 - mq.x0), abs(mq.y1 - mq.y0)
		set_color(0.35, 0.9, 1, 0.12)
		cquad(x1, y1, w, h)
		set_color(0.35, 0.9, 1, 0.9)
		cline(x1, y1, x1 + w, y1, 1)
		cline(x1, y1 + h, x1 + w, y1 + h, 1)
		cline(x1, y1, x1, y1 + h, 1)
		cline(x1 + w, y1, x1 + w, y1 + h, 1)
	end

	local drag = G.drag
	if (drag and drag.started and drag.readout and drag.mx) then
		local s = drag.readout .. (drag.snap and "  [snap]" or "")
		local ok, w = pcall(get_string_length, s, 1)
		w = ok and w or 100
		set_color(0, 0, 0, 0.65)
		cquad(drag.mx + 16, drag.my + 14, w + 12, 22)
		text(s, drag.mx + 22, drag.my + 16)
	end
	MS.drawOverlay()
end

function MS.cameraTo(target, dir, dist, dur, stay)
	local camPos, look = camVectors()
	if (not dir) then
		dir = V.norm(V.sub(camPos, look))
		if (V.len(dir) < 0.5) then dir = V.norm({ 0.6, -1, 0.6 }) end
	end
	MS.camAnim = {
		fromPos = camPos, fromLook = look,
		toPos = V.add(target, V.mul(dir, dist)), toLook = V.copy(target),
		t0 = clock(), dur = dur or 0.35, stay = stay
	}
	if (stay and not G.drag) then

		pcall(disable_mouse_camera_movement)
		MS.camAnim.reenable = true
	end
end

function MS.zoomCamera(factor)
	local camPos, look = camVectors()
	local a = MS.camAnim
	local fromPos, target = camPos, look
	if (a) then

		fromPos, target = a.toPos, a.toLook
	end
	local off = V.sub(fromPos, target)
	local d = MS.clamp(V.len(off) * factor, 0.6, 80)
	MS.cameraTo(target, V.norm(off), d, 0.15)
end

function MS.tickCamera()
	local a = MS.camAnim
	if (not a) then return end
	local t = MS.clamp((clock() - a.t0) / a.dur, 0, 1)
	local e = t * t * (3 - 2 * t)
	MS.camRequest = { pos = V.lerp(a.fromPos, a.toPos, e), look = V.lerp(a.fromLook, a.toLook, e), stay = a.stay }
	if (t >= 1) then
		MS.camAnim = nil
		if (a.reenable) then

			MS.camReenableAfter = 2
		end
	end
end

MS.camStats = MS.camStats or { hookCalls = 0 }

local function placeCamera(pos, look, stay)
	local okm, mode = pcall(get_camera_mode)
	mode = (okm and type(mode) == "number") and mode or 0
	if (stay and mode ~= 3 and MS.prevCamMode == nil) then

		MS.prevCamMode = mode
	end
	pcall(set_camera_mode, 3)
	pcall(set_camera_lookat, look[1], look[2], look[3])
	pcall(set_camera_pos, pos[1], pos[2], pos[3])
	if (not stay) then
		pcall(set_camera_mode, mode)
	end
end

function MS.onCamera()
	MS.camStats.hookCalls = MS.camStats.hookCalls + 1
	if (MS.camReenableAfter) then
		MS.camReenableAfter = MS.camReenableAfter - 1
		if (MS.camReenableAfter <= 0) then
			MS.camReenableAfter = nil
			if (not G.drag) then pcall(enable_mouse_camera_movement) end
		end
	end
	local r = MS.camRequest
	if (not r) then return end
	MS.camRequest = nil
	placeCamera(r.pos, r.look, r.stay)
	return 1
end

function MS.restoreCameraMode()
	if (MS.prevCamMode ~= nil) then
		pcall(set_camera_mode, MS.prevCamMode)
		MS.prevCamMode = nil
	end
end

MS.CAM_METHODS = { "hook", "native", "hold" }
local METHOD_NAMES = { hook = "camera hook", native = "game's own zoom", hold = "held distance" }

local function camDist()
	local camPos, look = camVectors()
	return V.dist(camPos, look), camPos, look
end

function MS.dragPush(btn)
	local drag = G.drag
	local ctx = MS.gizmoContext()
	if (not drag or not ctx or (ctx.kind ~= "env" and ctx.kind ~= "player")) then return 1 end

	if (ctx.kind == "player" and not drag.held) then return 1 end
	if (not drag.started) then
		drag.started = true
		if (drag.ctx.kind ~= "player") then drag.undoPushed = true; MS.pushUndo("Move") end

		if (drag.held) then initHeld(drag, G.mouseX or drag.x0, G.mouseY or drag.y0) end
	end
	if (drag.held) then

		local hd = drag.held
		local step = math.max(0.1, hd.t * 0.1)
		if (MS.snapActive() and MS.settings.gridStep > 0) then
			step = math.max(MS.settings.gridStep, MS.round(step, MS.settings.gridStep))
		end
		local sign = (btn == 4) and 1 or -1
		if (sign < 0) then step = math.min(step, math.max(0, hd.t - 0.6)) end
		if (step <= 0) then
			MS.toast("Can't pull it any closer")
			return 1
		end
		hd.t = hd.t + sign * step
		hd.msg = sign > 0 and "Pushed away" or "Pulled closer"
		MS.tickHeld(drag)
		if (not MS.pushHintShown) then
			MS.pushHintShown = true
			MS.toast("Scroll pushes the object away / pulls it closer. Shift+scroll zooms the camera instead")
		end
		return 1
	end
	local camPos = camVectors()
	local dir = V.sub(ctx.pivot, camPos)
	local dist = V.len(dir)
	if (dist < 1e-3) then return 1 end
	dir = V.mul(dir, 1 / dist)
	local step = math.max(0.1, dist * 0.1)
	if (MS.snapActive() and MS.settings.gridStep > 0) then
		step = math.max(MS.settings.gridStep, MS.round(step, MS.settings.gridStep))
	end
	local sign = (btn == 4) and 1 or -1
	if (sign < 0) then step = math.min(step, math.max(0, dist - 0.6)) end
	if (step <= 0) then
		MS.toast("Can't pull it any closer")
		return 1
	end
	MS.translateSelection(V.mul(dir, sign * step))

	drag.pushed = true
	if (drag.handle.type == "direct" or drag.handle.type == "free") then
		local _, look = camVectors()
		drag.normal = V.norm(V.sub(camPos, look))
	end
	MS.rebaseAt(drag, G.mouseX or drag.x0, G.mouseY or drag.y0)
	drag.readout = (sign > 0 and "Pushed away: " or "Pulled closer: ") .. MS.fmt(dist + sign * step) .. " from camera"
	drag.mx, drag.my = G.mouseX or drag.mx, G.mouseY or drag.my
	if (not MS.pushHintShown) then
		MS.pushHintShown = true
		MS.toast("Scroll pushes the object away / pulls it closer. Shift+scroll zooms the camera instead")
	end
	return 1
end

function MS.dragZoom(btn)
	local f = btn == 4 and 0.82 or (1 / 0.82)
	local method = MS.settings.camMethod or "hook"
	local d, camPos, look = camDist()
	if (not G.zoomProbe) then
		G.zoomProbe = { method = method, dist0 = d, t0 = clock(), zoomIn = btn == 4 }
	end
	if (method == "native") then

		pcall(enable_mouse_camera_movement)
		G.reDisableCam = true
		return nil
	elseif (method == "hold") then
		local base = G.camHold and G.camHold.dist or d
		G.camHold = { dist = MS.clamp(base * f, 0.6, 80), dir = V.norm(V.sub(camPos, look)) }
		return 1
	end
	MS.zoomCamera(f)
	return 1
end

local function nextMethod(cur, tried)
	for _, m in ipairs(MS.CAM_METHODS) do
		if (not tried[m] and m ~= cur) then return m end
	end
	return nil
end

local function judgeZoomProbe()
	local p = G.zoomProbe
	if (not p or clock() - p.t0 < 0.4) then return end
	G.zoomProbe = nil
	if (not G.drag) then return end
	local d = camDist()
	G.zoomTried = G.zoomTried or {}
	if (MS.settings.camMethodOk and MS.settings.camMethod == p.method) then

		if (math.abs(d - p.dist0) <= 0.01) then
			MS.toast(p.zoomIn and "Can't zoom in any closer" or "Can't zoom out any further")
		end
		return
	end
	if (math.abs(d - p.dist0) > 0.01) then
		if (MS.settings.camMethod ~= p.method or not MS.settings.camMethodOk) then
			MS.settings.camMethod = p.method
			MS.settings.camMethodOk = true
			MS.saveSettings()
			echo("Mod Studio: zoom while dragging works (using " .. METHOD_NAMES[p.method] .. ")")
		end
		return
	end
	G.zoomTried[p.method] = true
	local nm = nextMethod(p.method, G.zoomTried)
	local info = "camera hook ran " .. MS.camStats.hookCalls .. " times, camera mode " .. tostring(select(2, pcall(get_camera_mode)))
	if (nm) then
		MS.settings.camMethod = nm
		MS.settings.camMethodOk = false
		MS.saveSettings()
		echo("Mod Studio: zoom via " .. METHOD_NAMES[p.method] .. " did nothing (" .. info .. "). Trying " .. METHOD_NAMES[nm] .. " - scroll again")
		G.camHold = nil
	else
		echo("Mod Studio: couldn't zoom while dragging with any method (" .. info .. "). Please send this line to the developer.")
	end
end

function MS.tickZoom()
	if (G.reDisableCam) then
		G.reDisableCam = nil
		if (G.drag) then pcall(disable_mouse_camera_movement) end
	end
	if (G.camHold) then
		if (G.drag) then
			local _, _, look = camDist()
			local pos = V.add(look, V.mul(G.camHold.dir, G.camHold.dist))
			MS.camRequest = { pos = pos, look = look }
			pcall(set_camera_pos, pos[1], pos[2], pos[3])
		else
			G.camHold = nil
		end
	end
	judgeZoomProbe()
	local drag = G.drag
	if (drag and drag.held) then

		MS.tickHeld(drag)
	elseif (drag and G.dragCam and G.mouseX) then
		local camPos, look = camVectors()
		if (V.dist(camPos, G.dragCam[1]) > 1e-4 or V.dist(look, G.dragCam[2]) > 1e-4) then
			MS.carryWithCamera(drag, G.dragCam, { camPos, look })
			G.dragCam = { V.copy(camPos), V.copy(look) }
			MS.rebaseDrag()
		end
	end
end

local function camFrame(pos, look)
	local fwd = V.norm(V.sub(look, pos))
	local right = V.cross(fwd, { 0, 0, 1 })
	right = V.len(right) < 1e-3 and { 1, 0, 0 } or V.norm(right)
	return fwd, right, V.norm(V.cross(right, fwd))
end

function MS.carryWithCamera(drag, old, new)
	if (drag.held) then return end
	if (MS.camAnim or MS.camRequest or G.camHold or G.zoomProbe) then return end
	local ctx = MS.gizmoContext()
	if (not ctx or ctx.kind ~= "env") then return end
	local f0, r0, u0 = camFrame(old[1], old[2])
	local f1, r1, u1 = camFrame(new[1], new[2])
	local rel = V.sub(ctx.pivot, old[1])
	local lx, ly, lz = V.dot(rel, r0), V.dot(rel, u0), V.dot(rel, f0)
	local p1 = V.add(new[1], V.add(V.mul(r1, lx), V.add(V.mul(u1, ly), V.mul(f1, lz))))
	local h = drag.handle
	local d = V.sub(p1, ctx.pivot)
	if (h.type == "axis" and drag.axis) then
		d = V.mul(drag.axis, V.dot(d, drag.axis))
	elseif (h.type == "plane" or (h.type == "direct" and h.vertical)) then
		d = V.sub(d, V.mul(drag.normal, V.dot(d, drag.normal)))
	elseif (h.type == "direct" and not h.cameraPlane and not drag.pushed) then
		d[3] = 0
	elseif (h.type ~= "direct" and h.type ~= "free") then
		return
	end
	if (V.len(d) < 1e-6) then return end
	if (not drag.started) then
		drag.started = true
		drag.undoPushed = true
		MS.pushUndo("Move")
	end
	MS.translateSelection(d)
end

function MS.rebaseDrag()
	if (G.drag and not G.drag.held) then G.drag.needRebase = true end
end

local function rebaseAt(drag, x, y)
	drag.needRebase = nil
	local ctx = MS.gizmoContext()
	if (not ctx) then return end

	if (drag.pTotal) then drag.pBase = drag.pTotal end
	drag.items = captureItems(ctx)
	drag.pivot0 = V.copy(ctx.pivot)
	drag.x0, drag.y0 = x, y
	drag.angle = 0
	drag.screenPivot = MS.frame and MS.frame.giz and MS.frame.giz.center or drag.screenPivot
	local ro, rd = MS.mouseRay(x, y)
	if (not ro) then return end
	if (drag.axis) then
		drag.t0 = lineRayParam(drag.pivot0, drag.axis, ro, rd)
	end
	if (drag.normal) then
		drag.hit0 = rayPlane(ro, rd, drag.pivot0, drag.normal)
		drag.lastVec = drag.hit0 and V.sub(drag.hit0, drag.pivot0) or nil
	end
end
MS.rebaseAt = rebaseAt

local function targetSize()
	local list = MS.selList()
	local size = 1
	for _, idx in ipairs(list) do
		local e = MS.objExtents(idx)
		size = math.max(size, e[1], e[2], e[3])
	end
	if (#list > 1) then
		local c = MS.selCenter()
		for _, idx in ipairs(list) do
			size = math.max(size, V.dist(c, MS.objPos(idx)) * 2)
		end
	end
	return size
end

function MS.focusSelection()
	local ctx = MS.gizmoContext()
	if (not ctx) then
		MS.cameraTo({ 0, 0, 1 }, nil, 6, nil, true)
		MS.toast("Nothing selected - centered on the players")
		return
	end
	local size = (ctx.kind == "env") and targetSize() or 1
	MS.cameraTo(ctx.pivot, nil, math.max(3, size * 1.8 + 1.5), nil, true)
end

function MS.toriAxes()
	local r, l = MS.bodyWorld(0, 5), MS.bodyWorld(0, 8)
	if (r and l) then
		local right = { r.pos[1] - l.pos[1], r.pos[2] - l.pos[2], 0 }
		if (V.len(right) > 1e-3) then
			right = V.norm(right)

			local fwd = V.norm(V.cross({ 0, 0, 1 }, right))
			return fwd, right
		end
	end
	return { 0, 1, 0 }, { 1, 0, 0 }
end

function MS.viewFrom(which)
	local ctx = MS.gizmoContext()
	local target = ctx and ctx.pivot
	if (not target) then
		local c = MS.playerWorldCenter and MS.playerWorldCenter(0)
		target = c or { 0, 0, 1 }
	end
	local fwd, right = MS.toriAxes()
	local up = { 0, 0, 1 }
	local dirs = {

		top = V.norm(V.add(up, V.mul(fwd, -0.02))),
		front = V.norm(V.add(fwd, V.mul(up, 0.15))),
		side = V.norm(V.add(right, V.mul(up, 0.15))),
		iso = V.norm(V.add(V.add(fwd, right), V.mul(up, 0.8)))
	}
	MS.cameraTo(target, dirs[which] or dirs.iso, math.max(6, ((ctx and ctx.kind == "env") and targetSize() or 1) * 2 + 3), nil, true)
end

local function interactive()
	return MS.active and not MS.testMode and not (MS.UI and MS.UI.modalOpen) and TB_MENU_MAIN_ISOPEN ~= 1
end

function MS.onMouseDown(btn, x, y)
	if (not interactive()) then return end
	local wheel = btn == 4 or btn == 5
	if (wheel) then

		x, y = MOUSE_X or G.mouseX or x, MOUSE_Y or G.mouseY or y
	end

	if (not (wheel and G.drag) and MS.UI.isOverUI(x, y)) then

		if ((btn == 4 or btn == 5) and MS.UI.handleWheel and MS.UI.handleWheel(x, y, btn)) then return 1 end
		return
	end

	MS.UI.blurFields()
	if (btn == 3) then
		if (G.drag) then
			MS.cancelDrag()
			return 1
		end
		G.rclick = { x = x, y = y }
		return
	end
	if (btn == 4 or btn == 5) then
		if (G.drag) then
			local moving = ({ direct = true, free = true, plane = true, axis = true })[G.drag.handle.type]
			if (moving and not shiftDown() and MS.settings.scrollPush ~= false) then
				return MS.dragPush(btn)
			end
			return MS.dragZoom(btn)
		end
		return
	end
	if (btn ~= 1) then return end

	if (MS.overlayClick(x, y)) then return 1 end

	if (MS.settings.tool == "measure") then
		MS.measureClick(x, y)
		return 1
	end

	local dh = MS.frame and MS.frame.dojoHandle
	if (dh and dh.ok and (x - dh[1]) ^ 2 + (y - dh[2]) ^ 2 < 140) then
		MS.pushUndo("Dojo size")
		G.dojoDrag = true
		pcall(disable_mouse_camera_movement)
		return 1
	end

	local h = MS.gizmoHit(x, y)
	local gctx = MS.gizmoContext()
	if (gctx and gctx.kind ~= "env") or tabOpen("players") or tabOpen("joints") then
		dlog("click: gizmo target " .. dctx(gctx) .. " | handle hit " .. (h and (h.type .. (h.k and (" " .. h.k) or "")) or "none") ..
			" | tab " .. (tabOpen("players") and "Bodies" or tabOpen("joints") and "Joints" or "other") ..
			" | body gizmo setting " .. tostring(MS.settings.bodyGizmo))
	end
	if (h) then
		if (not MS.beginDrag(h, x, y)) then dlog("  drag did not start") end
		return 1
	end

	local tri, key = vertexHit(x, y)
	if (tri) then
		MS.vertexSel = { tri = tri, key = key }
		MS.UI.requestRefresh()
		local ctx = MS.gizmoContext()
		MS.beginDrag({ type = "direct", cameraPlane = true }, x, y, ctx)
		return 1
	end

	local idx, objDist = pickObj(x, y)
	objDist = objDist or math.huge
	local picking = MS.UI.parentPick or (tabOpen("links") and MS.UI.linkPick)
	if (not picking) then
		local bp, bb, bt = MS.pickBody(x, y)
		local jp, jj, jt = MS.pickJoint(x, y)
		bt = (bp ~= nil and bt) or math.huge
		jt = (jp ~= nil and jt) or math.huge

		if (tabOpen("players")) then jt = jt + 0.05 elseif (tabOpen("joints")) then bt = bt + 0.05 end
		if (bt < objDist and bt <= jt) then
			if (not tabOpen("players")) then MS.UI.selectTab("players") end
			dlog("  clicked body P" .. bp .. " " .. tostring(MS.BODY_NAMES[bb] or bb) .. ": selected it (clicking only selects; drag the gizmo to move)")

			MS.UI.selectBody(bp, bb)
			return 1
		elseif (jt < objDist) then
			if (not tabOpen("joints")) then MS.UI.selectTab("joints") end
			MS.UI.selectJoint(jp, jj)
			return 1
		end
	end

	if (MS.UI.parentPick) then
		if (idx) then
			MS.UI.finishParentPick(idx)
		else
			MS.UI.parentPick = nil
			MS.toast("Parent pick cancelled")
		end
		return 1
	end
	if (tabOpen("links") and MS.UI.linkPick and idx) then
		MS.UI.finishLinkPick(idx)
		return 1
	end
	if (idx) then
		MS.vertexSel = nil
		if (shiftDown()) then
			MS.selToggle(idx)
			return 1
		end
		if (not MS.sel[idx]) then
			MS.selSet(idx)
		else
			MS.primary = idx
			MS.UI.requestRefresh()
		end

		return 1
	end

	if (shiftDown()) then
		G.marquee = { x0 = x, y0 = y, x1 = x, y1 = y, active = false }
		pcall(disable_mouse_camera_movement)
		return 1
	end
	if (MS.selCount() > 0 or MS.vertexSel) then
		MS.selClear()
	end
end

function MS.onMouseMove(x, y)
	G.prevMouseX, G.prevMouseY = G.mouseX or x, G.mouseY or y
	G.mouseX, G.mouseY = x, y
	if (not interactive()) then return end
	if (G.dojoDrag) then
		local ro, rd = MS.mouseRay(x, y)
		local hit = ro and rayPlane(ro, rd, { 0, 0, 0 }, { 0, 0, 1 })
		if (hit) then
			local c = MS.dojoCenter()
			local _, kind = MS.dojoShape()
			local r
			if (kind == 0) then

				r = math.max(abs(hit[1] - c[1]), abs(hit[2] - c[2]))
			else
				r = V.dist({ hit[1], hit[2], 0 }, c)
			end
			MS.setDojoFromRadius(math.max(0.25, r))
			local _, _, size = MS.dojoShape()
			G.dojoReadout = "Dojo size " .. tostring(size or 0)
		end
		return
	end
	if (G.drag) then
		MS.updateDrag(x, y)
		return
	end
	local mq = G.marquee
	if (mq) then
		mq.x1, mq.y1 = x, y
		if (abs(x - mq.x0) + abs(y - mq.y0) > 6) then mq.active = true end
		return
	end
	if (MS.UI.isOverUI(x, y)) then
		G.hover, G.hoverObj, G.hoverVertex, G.hoverBody = nil, nil, nil, nil
		return
	end
	G.hover = MS.gizmoHit(x, y)
	local tri, key = vertexHit(x, y)
	G.hoverVertex = tri and { tri = tri, key = key } or nil
	local now = clock()
	if (not G.hover and not tri and now - (G.lastPick or 0) > 0.04) then
		G.lastPick = now
		local idx, dist = pickObj(x, y)
		G.hoverObj = idx
		G.hoverBody = nil
		if (tabOpen("players")) then
			local p, b, t = MS.pickBody(x, y)
			if (p ~= nil and t < (dist or math.huge)) then
				G.hoverBody = { p = p, b = b }
				G.hoverObj = nil
			end
		end
	elseif (G.hover or tri) then
		G.hoverObj, G.hoverBody = nil, nil
	end
end

function MS.onMouseUp(btn, x, y)
	if (not MS.active) then return end
	if (btn == 1) then MS.UI.scrubbing = nil end
	if (btn == 1 and MS.UI.endPointerDrag and MS.UI.endPointerDrag()) then return end
	if (btn == 3 and G.rclick) then
		local rc = G.rclick
		G.rclick = nil
		if (abs(x - rc.x) + abs(y - rc.y) < 6 and not MS.UI.isOverUI(x, y) and interactive()) then
			MS.UI.openContextMenu(x, y)
			return 1
		end
	end
	if (btn ~= 1) then return end
	if (G.dojoDrag) then
		G.dojoDrag, G.dojoReadout = nil, nil
		pcall(enable_mouse_camera_movement)
		MS.toast("Dojo resized - press Restart match on the Rules tab to see the game's own dojo update")
		MS.UI.requestRefresh()
		return
	end
	if (G.drag) then
		MS.endDrag()
		return
	end
	local mq = G.marquee
	if (mq) then
		G.marquee = nil
		pcall(enable_mouse_camera_movement)
		if (mq.active and MS.frame) then
			local x1, x2 = math.min(mq.x0, mq.x1), math.max(mq.x0, mq.x1)
			local y1, y2 = math.min(mq.y0, mq.y1), math.max(mq.y0, mq.y1)
			local n = 0
			for idx, c in pairs(MS.frame.centers) do
				local m = MS.meta[idx]
				if (c[1] >= x1 and c[1] <= x2 and c[2] >= y1 and c[2] <= y2 and not (m and m.locked) and not (MS.isHidden and MS.isHidden(idx))) then
					MS.selAdd(idx)
					n = n + 1
				end
			end
			MS.toast(n > 0 and ("Box-selected " .. n .. " object" .. (n == 1 and "" or "s")) or "Nothing inside the box")
		end
	end
end

local KEYS = {
	up = { [1073741906] = true, [273] = true },
	down = { [1073741905] = true, [274] = true },
	right = { [1073741903] = true, [275] = true },
	left = { [1073741904] = true, [276] = true },
	pgup = { [1073741899] = true, [280] = true },
	pgdn = { [1073741902] = true, [281] = true },
	del = { [127] = true, [1073741900] = true },
	f1 = { [1073741882] = true, [282] = true },
	f2 = { [1073741883] = true, [283] = true },
	f3 = { [1073741884] = true, [284] = true },
	f4 = { [1073741885] = true, [285] = true },
	f9 = { [1073741890] = true, [290] = true },

	kpdot = { [1073741923] = true, [266] = true }
}

local consumed = {}

local function nudge(d)
	local ctx = MS.gizmoContext()
	if (not ctx) then return false end
	local step = MS.settings.gridStep > 0 and MS.settings.gridStep or 0.1
	if (shiftDown()) then step = step / 5 end
	if (ctx.kind == "player") then
		if (MS.faceFix) then return true end
		MS.movePlayerBy(ctx.p, V.mul(d, step), { label = "Move player" })
		return true
	end
	MS.pushUndo("Nudge", "nudge")
	local drag = { ctx = ctx, items = captureItems(ctx), pivot0 = V.copy(ctx.pivot), A = M.identity(), worldFrame = true }
	applyOp(drag, { move = V.mul(d, step) })
	return true
end

function MS.onKeyDown(key)
	if (not interactive()) then return end
	if (MS.UI.fieldFocused()) then

		if (TB_MENU_INPUT_ISACTIVE ~= true) then return 1 end
		return
	end
	local okc, chat = pcall(chat_input_is_active)
	if (okc and chat) then return end

	local ctrl, shift = ctrlDown(), shiftDown()
	local handled = true
	local ch = (key >= 32 and key < 127) and string.char(key):lower() or nil

	if (not ch and ctrl and key >= 1 and key <= 26 and key ~= 8 and key ~= 9 and key ~= 13) then
		ch = string.char(96 + key)
	end

	if (shift and not ctrl and ch == "a" and not G.drag) then
		MS.UI.openAddMenu(G.mouseX or 0, G.mouseY or 0)
	elseif (ctrl and ch == "z") then
		if (shift) then MS.redo() else MS.undo() end
	elseif (ctrl and ch == "y") then
		MS.redo()
	elseif (ctrl and ch == "d") then
		MS.duplicateSelected()
	elseif (ctrl and shift and ch == "c") then
		MS.copyProps("all")
	elseif (ctrl and shift and ch == "v") then
		MS.pasteProps()
	elseif (ctrl and shift and ch == "h") then
		MS.showAll()
	elseif (ctrl and ch == "h") then
		MS.hideSelected()
	elseif (ctrl and ch == "i") then
		MS.isolateSelected()
	elseif (ctrl and ch == "c") then
		local clip = MS.copySelection()
		if (clip) then
			MS.clipboard = clip
			MS.toast("Copied " .. (#clip.objs + #clip.tris) .. " item(s) - Ctrl+V to paste")
		end
	elseif (ctrl and ch == "v") then
		if (MS.clipboard) then
			MS.pushUndo("Paste")
			local step = MS.settings.gridStep > 0 and MS.settings.gridStep or 0.25
			MS.pasteClip(MS.clipboard, { step * 2, step * 2, 0 })
			MS.toast("Pasted")
		else
			MS.toast("Clipboard is empty - copy something with Ctrl+C first")
		end
	elseif (ctrl and ch == "a") then
		MS.selAll()
		MS.toast("Selected all " .. MS.selCount() .. " objects")
	elseif (ctrl and ch == "s") then
		MS.saveProject(MS.saveName or "Untitled")
	elseif (ctrl and ch == "e") then
		MS.exportChecked(MS.saveName or "Untitled")
	elseif (ctrl and ch == "r") then
		MS.UI.renameNodes()
	elseif (ctrl) then
		handled = false
	elseif (KEYS.f1[key]) then
		MS.UI.setTool("select")
	elseif (KEYS.f2[key]) then
		MS.UI.setTool("move")
	elseif (KEYS.f3[key]) then
		MS.UI.setTool("rotate")
	elseif (KEYS.f4[key]) then
		MS.UI.setTool("scale")
	elseif (KEYS.f9[key]) then
		MS.UI.setTool("measure")
	elseif (ch == "l") then
		MS.UI.toggleSpace()
	elseif (ch == "g") then
		MS.UI.toggleSnap()
	elseif (ch == "." or KEYS.kpdot[key]) then

		MS.focusSelection()
	elseif (ch == "h") then
		MS.UI.toggleHelp()
	elseif (KEYS.del[key] or key == 8) then
		MS.deleteSelected()
	elseif (ch == "p") then
		if (shift) then MS.unparentSelection() else MS.parentSelection() end
	elseif (ch == "[") then
		MS.selectParent()
	elseif (ch == "]") then
		MS.selectChildren(shift)
	elseif (key == 27) then
		if (MS.UI.parentPick) then
			MS.UI.parentPick = nil
			MS.toast("Parent pick cancelled")
		elseif (G.drag) then
			MS.cancelDrag()
		elseif (MS.vertexSel) then
			MS.vertexSel = nil
			MS.UI.requestRefresh()
		elseif (MS.selCount() > 0) then
			MS.selClear()
		else
			handled = false
		end
	elseif (KEYS.left[key]) then
		handled = nudge({ -1, 0, 0 })
	elseif (KEYS.right[key]) then
		handled = nudge({ 1, 0, 0 })
	elseif (KEYS.up[key]) then
		handled = nudge({ 0, 1, 0 })
	elseif (KEYS.down[key]) then
		handled = nudge({ 0, -1, 0 })
	elseif (KEYS.pgup[key]) then
		handled = nudge({ 0, 0, 1 })
	elseif (KEYS.pgdn[key]) then
		handled = nudge({ 0, 0, -1 })
	else
		handled = false
	end
	if (handled) then
		consumed[key] = true
		return 1
	end
end

function MS.onKeyUp(key)
	if (consumed[key]) then
		consumed[key] = nil
		return 1
	end
end
