

local MS = MS
local V, M = MS.V, MS.M
local abs, max, min = math.abs, math.max, math.min
local clock = MS.clock

MS.ASSET_ROOT = "data/mod_assets"
local ROOT = MS.ASSET_ROOT

local function openRoot(path, mode)
	local ok, f = pcall(io.open, path, mode, true)
	if (ok and type(f) == "userdata") then return f end
	return nil
end

function MS.fileExists(path)
	local f = openRoot(path, "rb")
	if (f) then f:close() return true end
	return false
end

function MS.readBytes(path)
	local f = openRoot(path, "rb")
	if (not f) then return nil end
	local ok, data = pcall(f.read, f, "*a")
	f:close()
	if (ok and type(data) == "string") then return data end
	return nil
end

function MS.writeBytes(path, data)
	local f = openRoot(path, "wb")
	if (not f) then return false end
	local ok = pcall(f.write, f, data)
	f:close()
	return ok == true
end

local function splitPath(s)
	local out = {}
	for part in tostring(s or ""):gsub("\\", "/"):gmatch("[^/]+") do table.insert(out, part) end
	return out
end

local function baseName(path) return (tostring(path):gsub("\\", "/"):match("([^/]*)$")) end
local function dirName(path) return (tostring(path):gsub("\\", "/"):match("^(.*)/[^/]*$")) or "" end

function MS.cleanModelName(s)
	s = tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("\\", "/")
	s = s:gsub("^[Dd]ata/[Mm]od_assets/", ""):gsub("^[Mm]od_assets/", ""):gsub("^/+", "")
	s = s:gsub("%.[Oo][Bb][Jj]$", ""):gsub("//+", "/")
	return s
end

function MS.modBaseSegs(fullName)
	local depth = tonumber(MS.settings.modelDepth) or 2
	if (fullName and fullName ~= "") then
		local segs = splitPath((tostring(fullName):gsub("%.[Tt][Bb][Mm]$", "")))
		if (#segs > 0) then return segs end
	end
	local name = MS.safeName(MS.saveName or "Untitled")
	if (depth >= 2) then return { "modmaker", name } end
	return { name }
end

function MS.resolveModelName(rel, baseSegs)
	local stack = {}
	for _, s in ipairs(baseSegs or {}) do table.insert(stack, s) end
	for _, part in ipairs(splitPath(rel)) do
		if (part == "..") then
			if (#stack == 0) then return nil, "goes above data/mod_assets" end
			table.remove(stack)
		elseif (part ~= ".") then
			table.insert(stack, part)
		end
	end
	if (#stack == 0) then return nil, "empty" end
	return table.concat(stack, "/")
end

function MS.relativeModelName(canon, baseSegs)
	if (not canon or canon == "") then return "" end
	local segs = splitPath(canon)
	for _, s in ipairs(segs) do

		if (s == ".." or s == ".") then return canon end
	end
	local c = 0
	baseSegs = baseSegs or {}
	while (c < #baseSegs and c < #segs - 1 and segs[c + 1] == baseSegs[c + 1]) do c = c + 1 end
	local out = {}
	for _ = 1, #baseSegs - c do table.insert(out, "..") end
	for i = c + 1, #segs do table.insert(out, segs[i]) end
	return table.concat(out, "/")
end

function MS.modelNameProblem(name)
	if (not name or name == "") then return "no model chosen" end
	if (name:find("\\", 1, true)) then return "uses backslashes (use /)" end
	if (name:find("^%a:") or name:find("^/")) then return "is an absolute path (must be inside data/mod_assets)" end
	if (name:find("%.%.")) then return "climbs out of data/mod_assets (..)" end
	if (name:lower():find("%.obj$")) then return "ends in .obj (the game adds it)" end
	if (name:find("^%s") or name:find("%s$")) then return "has spaces at the start or end" end
	if (name:find("[<>:\"|?*]")) then return "has characters Windows file names can't use" end
	return nil
end

local function listObjFiles()
	local out, seen, visited = {}, 0, {}
	local function walk(dir, rel, depth)
		if (depth > 6 or seen > 3000 or visited[dir]) then return end
		visited[dir] = true
		local ok, files = pcall(get_files, dir, "")
		local subs = {}
		if (ok and type(files) == "table") then
			for _, v in pairs(files) do
				if (type(v) == "string" and v ~= "." and v ~= "..") then
					seen = seen + 1
					if (v:lower():match("%.obj$")) then
						table.insert(out, rel .. v:sub(1, -5))
					elseif (not v:match("%.%w+$")) then

						subs[v] = true
					end
				end
			end
		end

		if (get_folders) then
			local okf, folders = pcall(get_folders, dir)
			if (okf and type(folders) == "table") then
				for _, v in pairs(folders) do
					if (type(v) == "string" and v ~= "." and v ~= "..") then subs[v] = true end
				end
			end
		end
		for v in pairs(subs) do walk(dir .. "/" .. v, rel .. v .. "/", depth + 1) end
	end
	walk(ROOT, "", 0)
	table.sort(out, function(a, b) return a:lower() < b:lower() end)
	return out
end

MS.objCache = MS.objCache or {}

local function texturesFromMtl(mtlText)
	local list = {}
	if (not mtlText) then return list end
	for line in mtlText:gmatch("[^\r\n]+") do
		local key, rest = line:match("^%s*(%S+)%s+(.-)%s*$")
		if (key and rest and (key:lower():find("^map_") or key == "bump" or key == "decal" or key == "disp")) then

			local file = rest:match("(%S+)$")
			if (file) then table.insert(list, (file:gsub("\\", "/"))) end
		end
	end
	return list
end

function MS.objInfo(name, force)
	local c = MS.objCache[name]
	if (c and not force and clock() - c.t < 15) then return c end
	local info = { name = name, path = ROOT .. "/" .. name .. ".obj", t = clock(), files = {}, absent = {}, textures = {} }
	MS.objCache[name] = info
	local data = MS.readBytes(info.path)
	if (not data) then
		info.missing = true
		table.insert(info.absent, info.path)
		return info
	end
	info.size = #data
	local lo, hi, n, uv = { 1e30, 1e30, 1e30 }, { -1e30, -1e30, -1e30 }, 0, 0
	for line in data:gmatch("[^\r\n]+") do
		local c1 = line:sub(1, 1)
		if (c1 == "v") then
			local tag, a, b, cc = line:match("^(v)%s+(%S+)%s+(%S+)%s+(%S+)")
			if (tag) then
				a, b, cc = tonumber(a), tonumber(b), tonumber(cc)
				if (a and b and cc) then
					n = n + 1
					if (a < lo[1]) then lo[1] = a end
					if (a > hi[1]) then hi[1] = a end
					if (b < lo[2]) then lo[2] = b end
					if (b > hi[2]) then hi[2] = b end
					if (cc < lo[3]) then lo[3] = cc end
					if (cc > hi[3]) then hi[3] = cc end
				end
			elseif (line:sub(1, 3) == "vt ") then
				uv = uv + 1
			end
		elseif (not info.mtl and line:sub(1, 7) == "mtllib ") then
			info.mtl = (line:sub(8):gsub("^%s+", ""):gsub("%s+$", ""):gsub("\\", "/"):gsub("^%./", ""))
		end
	end
	info.verts, info.hasUV = n, uv > 0
	if (n > 0) then
		info.min, info.max = lo, hi
		info.center = { (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2, (lo[3] + hi[3]) / 2 }
		info.ext = { hi[1] - lo[1], hi[2] - lo[2], hi[3] - lo[3] }
	end

	local dir = dirName(name)
	local prefix = ROOT .. "/" .. (dir ~= "" and (dir .. "/") or "")
	table.insert(info.files, info.path)

	local refs = {}
	if (info.mtl) then
		local mtlPath = prefix .. info.mtl
		local mtlText = MS.readBytes(mtlPath)
		if (mtlText) then
			table.insert(info.files, mtlPath)
			info.mtlFound = true
			for _, t in ipairs(texturesFromMtl(mtlText)) do table.insert(refs, t) end
		else
			info.mtlMissing = true
		end
	end
	local seenTex = {}
	for _, t in ipairs(refs) do
		local p = prefix .. t:gsub("^%./", "")
		if (not seenTex[p]) then
			seenTex[p] = true
			if (MS.fileExists(p)) then
				table.insert(info.files, p)
				table.insert(info.textures, p)
			else
				table.insert(info.absent, p)
				info.textureMissing = true
			end
		end
	end
	local stem = baseName(name)
	for _, ext in ipairs({ ".tga", ".png" }) do
		local p = prefix .. stem .. ext
		if (not seenTex[p] and MS.fileExists(p)) then
			seenTex[p] = true
			table.insert(info.files, p)
			table.insert(info.textures, p)
		end
	end
	info.hasTexture = #info.textures > 0
	return info
end

function MS.objModel(idx)
	local m = MS.meta[idx]
	if (not m) then return false, "" end
	return m.useModel == true, m.modelName or ""
end

local function touch()
	MS.changed = true
	MS.changedSinceAutosave = true

end

function MS.setObjModels(list, use, name)
	for _, idx in ipairs(list) do
		if (MS.objs[idx]) then
			MS.meta[idx] = MS.meta[idx] or {}
			local m = MS.meta[idx]
			if (use ~= nil) then m.useModel = use and true or nil end
			if (name ~= nil) then
				name = MS.cleanModelName(name)
				m.modelName = name ~= "" and name or nil
			end
			if (m.useModel == nil and m.modelName == nil) then m.useModel, m.modelName = nil, nil end
		end
	end
	touch()
end

function MS.modelUsers()
	local users, order = {}, {}
	for _, idx in ipairs(MS.sortedKeys(MS.meta)) do
		local m = MS.meta[idx]
		if (m and m.useModel and MS.objs[idx]) then
			local name = m.modelName or ""
			if (not users[name]) then users[name] = {}; table.insert(order, name) end
			table.insert(users[name], idx)
		end
	end
	table.sort(order, function(a, b) return a:lower() < b:lower() end)
	return users, order
end

MS.modelSlots = MS.modelSlots or {}
local MAX_PREVIEW_MODELS = 16

local function uiCache()
	_G.UIElement3DModelCache = _G.UIElement3DModelCache or {}
	_G.UIElement3DModelIndex = _G.UIElement3DModelIndex or 0
	return _G.UIElement3DModelCache
end

function MS.modelDiag(name, why)
	MS.modelDiagDone = MS.modelDiagDone or {}
	if (MS.modelDiagDone[name]) then return end
	MS.modelDiagDone[name] = true
	echo("Mod Studio: can't preview model '" .. tostring(name) .. "': " .. tostring(why))
end

function MS.modelSlot(name)
	local rec = MS.modelSlots[name]
	if (rec) then
		if (rec.slot) then return rec.slot end
		if (clock() - rec.failed < 4) then return nil end
	end
	if (not load_obj or MS.modelProblem) then return nil end
	local loaded = 0
	for _, r in pairs(MS.modelSlots) do if (r.slot) then loaded = loaded + 1 end end
	if (loaded >= MAX_PREVIEW_MODELS) then
		if (not MS.modelCapWarned) then
			MS.modelCapWarned = true
			MS.toast("Preview shows up to " .. MAX_PREVIEW_MODELS .. " different models at once")
		end
		return nil
	end
	local file = ROOT .. "/" .. name
	local problem = MS.modelNameProblem(name)
	if (problem or not MS.fileExists(file .. ".obj")) then
		MS.modelSlots[name] = { failed = clock() }
		MS.modelDiag(name, problem or ("missing file " .. file .. ".obj"))
		return nil
	end
	local cache = uiCache()
	local slot
	for i = 0, 127 do
		local e = cache[i]
		if (e and e.name == file) then
			e.count = (e.count or 0) + 1
			MS.modelSlots[name] = { slot = i, file = file }
			return i
		elseif (not e and not slot) then
			slot = i
		end
	end
	if (not slot) then
		MS.modelSlots[name] = { failed = clock() }
		MS.modelDiag(name, "no free model slot")
		return nil
	end
	local ok, res = pcall(load_obj, slot, file, 1)
	if (not ok or not res) then
		MS.modelSlots[name] = { failed = clock() }
		MS.modelDiag(name, "load_obj failed for " .. file .. " (" .. tostring(ok and res or res) .. ")")
		return nil
	end
	cache[slot] = { name = file, count = 1 }
	_G.UIElement3DModelIndex = max(_G.UIElement3DModelIndex or 0, slot)
	MS.modelSlots[name] = { slot = slot, file = file }
	return slot
end

function MS.unloadModels(name)
	local cache = uiCache()
	for n, rec in pairs(MS.modelSlots) do
		if (not name or n == name) then
			if (rec.slot) then
				local e = cache[rec.slot]
				if (e) then
					e.count = (e.count or 1) - 1
					if (e.count <= 0) then
						pcall(unload_obj, rec.slot)
						cache[rec.slot] = nil
					end
				else
					pcall(unload_obj, rec.slot)
				end
			end
			MS.modelSlots[n] = nil
		end
	end
	MS.objCache = {}
end

local function rotTB(R)
	local t = { r0 = R[1][1], r1 = R[1][2], r2 = R[1][3], r3 = 0, r4 = R[2][1], r5 = R[2][2], r6 = R[2][3], r7 = 0,
		r8 = R[3][1], r9 = R[3][2], r10 = R[3][3], r11 = 0, r12 = 0, r13 = 0, r14 = 0, r15 = 1 }
	for n = 0, 15 do t[n + 1] = t["r" .. n] end
	return t
end

function MS.modelScale(idx)
	local o = MS.objs[idx]
	local x, y, z = o.dims_x, o.dims_y, o.dims_z
	if (o.type == 0) then y, z = x, x
	elseif (o.type == 2) then z = z or y end
	local k = MS.sizeK()
	return { (x or 1) * k, (y or x or 1) * k, (z or x or 1) * k }
end

local function testPosNear(i, o)
	local ok, x, y, z = pcall(get_obj_pos, i)
	return ok and type(x) == "number" and abs(x - (o.pos_x or 0)) < 0.1 and abs(y - (o.pos_y or 0)) < 0.1 and abs(z - (o.pos_z or 0)) < 0.1
end

local function testSidesNear(i, o)
	local ok, a, b, c = pcall(get_obj_sides, i)
	if (not ok or type(a) ~= "number") then return true end
	local function near(x, y) return abs(x - y) < 0.02 * max(1, abs(y)) end
	if (o.type == 0) then return near(a, o.dims_x or 0.5) end
	if (o.type == 2) then return near(a, o.dims_x or 0.3) and near(b or 0, o.dims_y or 1) end
	return near(a, o.dims_x or 1) and near(b or 0, o.dims_y or 1) and near(c or 0, o.dims_z or 1)
end

local function buildTestMap(T)
	local okl, list = pcall(MS.activeObjIndices)
	if (not okl or type(list) ~= "table") then list = {} end
	local order = {}
	for k, idx in ipairs(list) do order[idx] = k - 1 end
	local claimed = {}
	for _, w in pairs(T.map) do claimed[w] = true end
	for idx, m in pairs(MS.meta) do
		local o = MS.objs[idx]
		if (m.useModel and m.modelName and m.modelName ~= "" and o and T.map[idx] == nil) then
			local function fits(i) return not claimed[i] and testPosNear(i, o) and testSidesNear(i, o) end
			local w = order[idx]
			if (w == nil or not fits(w)) then
				w = nil
				for i = 0, #list + 8 do
					if (fits(i)) then w = i break end
				end
			end
			if (w ~= nil) then
				T.map[idx] = w
				claimed[w] = true
			end
		end
	end
end

function MS.drawModels(live)
	if (not MS.settings.modelPreview or not draw_obj_m) then

		if (not live and MS.modelBoxHidden and next(MS.modelBoxHidden)) then
			local old = MS.modelBoxHidden
			MS.modelBoxHidden = {}
			for idx in pairs(old) do if (MS.syncHidden) then MS.syncHidden(idx) end end
			MS.needRefresh = true
		end
		return
	end
	local T
	if (live) then
		T = MS.testModels
		if (not T) then
			T = { frames = 0, map = {}, hidden = {} }
			MS.testModels = T
		end
		if (T.frames < 6) then
			T.frames = T.frames + 1
			pcall(buildTestMap, T)
		end
	else
		MS.testModels = nil
	end
	local want
	if (not live) then
		MS.modelBoxHidden = MS.modelBoxHidden or {}
		want = {}
	end
	for idx, m in pairs(MS.meta) do
		if (m.useModel and m.modelName and m.modelName ~= "") then
			local o = MS.objs[idx]
			if (o and o.visible ~= false) then
				local slot = MS.modelSlot(m.modelName)
				if (slot) then

					if (want and not MS.modelProblem) then want[idx] = true end
					local s = MS.modelScale(idx)
					local x, y, z, R = o.pos_x or 0, o.pos_y or 0, o.pos_z or 0, nil
					if (T and T.map[idx] ~= nil) then
						local w = T.map[idx]
						local okp, px, py, pz = pcall(get_obj_pos, w)
						if (okp and type(px) == "number") then
							x, y, z = px, py, pz
							R = MS.readEngineRot and MS.readEngineRot(w) or nil
						end

						if (not T.hidden[idx]) then
							T.hidden[idx] = true
							pcall(set_obj_color, w, o.color_r or 1, o.color_g or 1, o.color_b or 1, 0)
						end
					end
					R = R or MS.objRot(idx)

					set_color(o.color_r or 1, o.color_g or 1, o.color_b or 1, o.color_a or 1)
					local ok = pcall(draw_obj_m, slot, x, y, z, s[1], s[2], s[3], rotTB(R))
					if (not ok) then
						MS.modelProblem = true
						MS.toast("Model preview isn't supported by this game version")
					end
				end
			end
		end
	end
	if (want) then
		local changed = {}
		for idx in pairs(want) do
			if (not MS.modelBoxHidden[idx]) then MS.modelBoxHidden[idx] = true; changed[#changed + 1] = idx end
		end
		for idx in pairs(MS.modelBoxHidden) do
			if (not want[idx]) then MS.modelBoxHidden[idx] = nil; changed[#changed + 1] = idx end
		end
		if (#changed > 0 and MS.syncHidden) then
			for _, idx in ipairs(changed) do MS.syncHidden(idx) end
			MS.needRefresh = true
		end
	end
end

function MS.modelWorldBox(idx)
	local m = MS.meta[idx]
	if (not m or not m.modelName) then return nil, "Pick a model first" end
	local info = MS.objInfo(m.modelName)
	if (info.missing) then return nil, "The model file isn't there: " .. info.path end
	if (not info.ext) then return nil, "No vertices found in the model" end
	local s = MS.modelScale(idx)
	local R = MS.objRot(idx)
	local local_c = { info.center[1] * s[1], info.center[2] * s[2], info.center[3] * s[3] }
	local c = V.add(MS.objPos(idx), M.apply(R, local_c))
	return { center = c, ext = { info.ext[1] * s[1], info.ext[2] * s[2], info.ext[3] * s[3] }, R = R, info = info, scale = s }
end

function MS.setModelScale(list, k)
	MS.pushUndo("Model scale", "model:scale")
	local n = 0
	for _, idx in ipairs(list) do
		local m = MS.meta[idx]
		local o = MS.objs[idx]
		if (m and m.useModel and m.modelName and o and o.type == 1) then
			local info = MS.objInfo(m.modelName)
			local before = info.center and MS.modelWorldBox(idx)
			MS.objSet(idx, "dims_x", k)
			MS.objSet(idx, "dims_y", k)
			MS.objSet(idx, "dims_z", k)
			if (before) then
				local after = MS.modelWorldBox(idx)
				if (after) then MS.setObjPos(idx, V.add(MS.objPos(idx), V.sub(before.center, after.center))) end
			end
			n = n + 1
		end
	end

	for _, idx in ipairs(list) do
		if (n > 0 and MS.modelHitbox(idx)) then MS.modelRefitHitbox(idx) end
	end
	return n
end

function MS.modelIsUnit(idx)
	local m = MS.meta[idx]
	local info = m and m.modelName and MS.objInfo(m.modelName)
	if (not info or not info.ext) then return false end
	return abs(info.ext[1] - 1) < 0.15 and abs(info.ext[2] - 1) < 0.15 and abs(info.ext[3] - 1) < 0.15
end

function MS.modelHitbox(idx)
	for j, mj in pairs(MS.meta) do
		if (mj.hitboxFor == idx and MS.objs[j]) then return j end
	end
	return nil
end

local function hitboxFields(idx, box)
	local e = box.ext
	local rx, ry, rz = M.toEuler(box.R)
	return {
		pos_x = box.center[1], pos_y = box.center[2], pos_z = box.center[3],
		rot_x = rx, rot_y = ry, rot_z = rz,
		dims_x = max(0.01, e[1]), dims_y = max(0.01, e[2]), dims_z = max(0.01, e[3])
	}
end

function MS.modelRefitHitbox(idx)
	local h = MS.modelHitbox(idx)
	local box = MS.modelWorldBox(idx)
	if (not h or not box) then return end
	for f, v in pairs(hitboxFields(idx, box)) do MS.objSet(h, f, v) end
end

function MS.modelRemoveHitbox(idx)
	local h = MS.modelHitbox(idx)
	if (not h) then return false end
	if (MS.hierBeforeDelete) then
		local key = MS.nodeKey(h)
		if (key) then pcall(MS.hierBeforeDelete, { [key] = true }) end
	end
	MS.deleteObjRaw(h)
	if (MS.hierFix) then MS.hierFix() end
	return true
end

function MS.modelAddHitbox(idx, quiet)
	local box, why = MS.modelWorldBox(idx)
	if (not box) then if (not quiet) then MS.toast(why) end return nil end
	local e, o = box.ext, MS.objs[idx]
	if (MS.modelHitbox(idx)) then
		MS.withUndo("Refit hitbox", function() MS.modelRefitHitbox(idx) end)
		if (not quiet) then MS.toast("The hitbox was refitted to the model") end
		return MS.modelHitbox(idx)
	end
	if (MS.modelIsUnit(idx)) then
		if (not quiet) then MS.toast("This model is about 1 unit big, so the object's own box already fits it - just set the object's size") end
		return nil
	end
	local newIdx
	MS.withUndo("Fit hitbox to model", function()
		local f = hitboxFields(idx, box)
		f.type = 1
		f.static, f.visible, f.color_r, f.color_g, f.color_b, f.color_a = o.static, false, 0.2, 0.8, 1, 0.3
		f.friction, f.bounce, f.hardness, f.mass = o.friction, o.bounce, o.hardness, o.mass or 1
		newIdx = MS.createObj(f, { name = MS.objName(idx) .. " hitbox", hitboxFor = idx })
		if (newIdx) then
			local pk, ck = MS.nodeKey(idx), MS.nodeKey(newIdx)
			if (pk and ck and MS.setParent) then MS.setParent({ ck }, pk) end
		end
	end)
	if (newIdx and not quiet) then
		MS.selSet(newIdx)
		MS.toast("Added an invisible hitbox " .. MS.fmt(e[1]) .. " x " .. MS.fmt(e[2]) .. " x " .. MS.fmt(e[3]) .. " around the model (child of the object)")
	end
	return newIdx
end

function MS.addModelToScene(name)
	name = MS.cleanModelName(name)
	local bad = MS.modelNameProblem(name)
	if (bad) then MS.toast("Can't use \"" .. name .. "\": it " .. bad) return nil end
	local info = MS.objInfo(name, true)
	if (info.missing) then MS.toast("That model file is gone: " .. info.path) return nil end
	local short = baseName(name)
	local newIdx
	MS.withUndo("Add " .. short, function()
		local p = MS.spawnPoint()

		local z = info.min and -info.min[3] or 0.5
		newIdx = MS.createObj({
			type = 1, pos_x = p[1], pos_y = p[2], pos_z = z, dims_x = 1, dims_y = 1, dims_z = 1,
			static = true, color_r = 1, color_g = 1, color_b = 1, color_a = 1, mass = 1
		}, { name = short, useModel = true, modelName = name })
		if (newIdx) then MS.modelAddHitbox(newIdx, true) end
	end)
	if (not newIdx) then return nil end
	MS.selSet(newIdx)
	MS.toast("Added " .. short)
	return newIdx
end

function MS.useModelOn(list, name)
	name = MS.cleanModelName(name)
	if (#list == 0) then MS.toast("Select an object first") return false end
	MS.withUndo("Change model", function()
		MS.setObjModels(list, true, name)
		for _, idx in ipairs(list) do
			if (MS.modelHitbox(idx)) then MS.modelRefitHitbox(idx) end
		end
	end)
	MS.toast("Now using " .. baseName(name))
	return true
end

function MS.removeModelFrom(list)
	if (#list == 0) then return end
	MS.withUndo("Remove model", function()
		for _, idx in ipairs(list) do MS.modelRemoveHitbox(idx) end
		MS.setObjModels(list, false, "")
	end)
	MS.toast("Model removed")
end

MS.lib = MS.lib or { entries = {}, byName = {}, t = -100, rev = 0 }
local LIB_PARSES_PER_POLL = 3

local function fileSize(path)
	local f = openRoot(path, "rb")
	if (not f) then return nil end
	local ok, n = pcall(f.seek, f, "end")
	f:close()
	return ok and tonumber(n) or nil
end

local function textureNow(name)
	local dir = dirName(name)
	local prefix = ROOT .. "/" .. (dir ~= "" and (dir .. "/") or "")
	local stem = baseName(name)
	return MS.fileExists(prefix .. stem .. ".tga") or MS.fileExists(prefix .. stem .. ".png")
end

function MS.libPoll(force)
	local L = MS.lib
	local now = clock()
	if (not force and now - L.t < 2) then return false end
	L.t = now
	local names = listObjFiles()
	local changed = false
	local parsed = 0
	local entries, byName = {}, {}
	for _, n in ipairs(names) do
		local size = fileSize(ROOT .. "/" .. n .. ".obj")
		local e = L.byName[n]
		local reparse = false
		if (not e or e.size ~= size or e.pending) then
			reparse = true
		elseif (e.info and e.info.hasUV and not e.info.hasTexture and textureNow(n)) then
			reparse = true
		end
		if (reparse) then
			if (parsed < LIB_PARSES_PER_POLL) then
				parsed = parsed + 1
				if (e and e.info and e.size ~= size) then

					pcall(MS.unloadModels, n)
				end
				local info = MS.objInfo(n, true)
				e = { name = n, size = size, info = info, folder = dirName(n), base = baseName(n) }
				MS.assetCache = nil
			elseif (not e) then
				e = { name = n, size = size, pending = true, folder = dirName(n), base = baseName(n) }
			end
			changed = true
		end
		entries[#entries + 1] = e
		byName[n] = e
	end
	if (not changed and #entries ~= #L.entries) then changed = true end
	L.entries, L.byName = entries, byName
	if (changed) then
		L.rev = L.rev + 1
	end
	return changed
end

function MS.libInfoLine(e)
	local info = e.info
	if (not info) then return "reading..." end
	local parts = {}
	if (info.ext) then
		table.insert(parts, MS.fmt(info.ext[1]) .. " x " .. MS.fmt(info.ext[2]) .. " x " .. MS.fmt(info.ext[3]))
	else
		table.insert(parts, "no shape found")
	end
	if (info.textureMissing) then table.insert(parts, "texture MISSING")
	elseif (info.hasTexture) then table.insert(parts, "texture ok")
	elseif (info.hasUV) then table.insert(parts, "no texture (" .. e.base .. ".tga)")
	else table.insert(parts, "no texture needed") end
	return table.concat(parts, "  |  ")
end

local function splitLines(text)
	local lines, pos = {}, 1
	local n = #text
	while (pos <= n) do
		local e = text:find("\n", pos, true)
		if (not e) then
			table.insert(lines, text:sub(pos))
			break
		end
		table.insert(lines, text:sub(pos, e - 1))
		pos = e + 1
	end
	return lines, text:sub(-1) == "\n"
end

local function tbmPath(written)
	written = tostring(written or ""):gsub("\\", "/")
	if (not written:lower():find("%.tbm$")) then written = written .. ".tbm" end
	return "data/mod/" .. written
end
MS.tbmPath = tbmPath

function MS.normExport(written)
	local w = tostring(written or ""):gsub("\\", "/"):gsub("%.[Tt][Bb][Mm]$", "")
	if (not MS.fileExists("data/mod/" .. w .. ".tbm") and MS.fileExists("data/mod/modmaker/" .. w .. ".tbm")) then
		w = "modmaker/" .. w
	end
	return w
end

function MS.writeModelLines(written)
	local want = {}
	local total = 0
	for idx, m in pairs(MS.meta) do
		if (m.useModel and m.modelName and m.modelName ~= "" and MS.objs[idx]) then
			want[idx] = m
			total = total + 1
		end
	end
	if (total == 0) then return 0 end
	written = MS.normExport(written)
	local path = tbmPath(written)
	local text = MS.readBytes(path)
	if (not text) then return 0, "couldn't read " .. path end
	local eol = text:find("\r\n", 1, true) and "\r\n" or "\n"
	local lines, endsNl = splitLines(text)
	local base = MS.modBaseSegs(written)
	local out, cur, patched = {}, nil, 0
	local function closeBlock()
		if (cur) then
			table.insert(out, "   use_model 1")
			table.insert(out, "   model_name " .. MS.relativeModelName(cur.modelName, base))
			patched = patched + 1
			cur = nil
		end
	end
	for _, raw in ipairs(lines) do
		local line = raw:gsub("\r$", "")
		local n = line:match("^env_obj%s+(%d+)%s*$")
		if (n or line:match("^%S")) then
			closeBlock()
			if (n) then cur = want[tonumber(n)] end
			table.insert(out, line)
		elseif (cur and (line:match("^%s+use_model%s") or line:match("^%s+model_name%s"))) then

		else
			table.insert(out, line)
		end
	end
	closeBlock()
	local joined = table.concat(out, eol) .. (endsNl and eol or "")
	if (not MS.writeBytes(path, joined)) then return 0, "couldn't write " .. path end
	if (patched < total) then
		return patched, (total - patched) .. " model object(s) weren't found in the exported file"
	end
	return patched
end

function MS.readModelLines(name)
	local text = MS.readBytes(tbmPath(name))
	if (not text) then return 0 end
	local base = MS.modBaseSegs(name)
	local blocks, cur = {}, nil
	for raw in text:gmatch("[^\n]+") do
		local line = raw:gsub("\r$", "")
		local n = line:match("^env_obj%s+(%d+)%s*$")
		if (n) then
			cur = { num = tonumber(n) }
			table.insert(blocks, cur)
		elseif (line:match("^%S")) then
			cur = nil
		elseif (cur) then
			local u = line:match("^%s+use_model%s+(%-?%d+)")
			if (u) then cur.use = tonumber(u) == 1 end
			local mn = line:match("^%s+model_name%s+(.-)%s*$")
			if (mn) then cur.name = mn end
		end
	end
	local indices = MS.sortedKeys(MS.objs)
	local byOrder = #indices == #blocks
	local found = 0
	for i, b in ipairs(blocks) do
		local idx = byOrder and indices[i] or (MS.objs[b.num] and b.num or nil)
		if (idx and b.use and b.name and not b.name:match("^env_obj%d*$")) then
			local canon = MS.resolveModelName(b.name, base) or b.name
			MS.meta[idx] = MS.meta[idx] or {}
			MS.meta[idx].useModel = true
			MS.meta[idx].modelName = canon
			found = found + 1
		end
	end
	return found
end

-- Lines that start a new section of a .tbm (and so end the gamerule section).
-- Rule lines can be indented or not: about a tenth of installed mods write
-- "engagedistance 180" flush left under "gamerule".
local TBM_SECTIONS = { body = true, joint = true, env_obj = true, env_obj_joint = true, player = true,
	gamerule = true, version = true, world_shader = true }

-- Short rule names some older mods use. Only ones whose meaning is certain;
-- anything else the game doesn't know is skipped.
MS.RULE_ALIASES = { ed = "engagedistance", eh = "engageheight", mf = "matchframes", tf = "turnframes",
	ds = "dojosize" }

function MS.readTbmRules(name)
	local text = MS.readBytes(tbmPath(name))
	if (not text) then return nil end
	local rules, order, inRules = {}, {}, false
	for raw in text:gmatch("[^\n]+") do
		local line = raw:gsub("\r$", "")
		-- Some mods indent everything, section lines included.
		local word = line:match("^%s*(%S+)")
		if (word == "gamerule") then
			inRules = true
		elseif (word and (TBM_SECTIONS[word] or word:sub(1, 1) == "#")) then
			if (word:sub(1, 1) ~= "#") then inRules = false end
		elseif (inRules) then
			local k, v = line:match("^%s*(%S+)%s+(.-)%s*$")
			if (not k) then k, v = line:match("^%s*(%S+)%s*$"), "" end
			if (k and k:sub(1, 1) ~= "#" and k ~= "mod") then
				k = k:lower()
				if (rules[k] == nil) then table.insert(order, k) end
				rules[k] = v
			end
		end
	end
	return rules, order
end

-- The rule name the game knows for a .tbm key, or nil if it knows neither the
-- key nor a certain alias of it (stray lines such as use_model, typos).
local function gameRuleName(k)
	local function known(n)
		local ok, v = pcall(get_gamerule, n)
		return ok and v ~= nil
	end
	if (known(k)) then return k end
	local a = MS.RULE_ALIASES[k]
	if (a and known(a)) then return a end
	return nil
end

-- Applies a .tbm's gamerule section. Returns how many rules changed and the
-- keys that were skipped because the game doesn't know them.
function MS.applyTbmRules(name)
	local rules, order = MS.readTbmRules(name)
	if (not rules) then return 0, {} end
	local n, skipped = 0, {}
	for _, k in ipairs(order) do
		local v = rules[k]
		local rn = gameRuleName(k)
		if (not rn) then
			table.insert(skipped, k)
		elseif (tostring(MS.getRule(rn)) ~= v) then
			MS.setRule(rn, v)
			n = n + 1
		end
	end
	if (#skipped > 0) then
		echo("Mod Studio: skipped unknown rule" .. (#skipped == 1 and "" or "s") .. " in " .. tostring(name) .. ": " .. table.concat(skipped, ", "))
	end
	return n, skipped
end

MS.assetCache = MS.assetCache or nil

function MS.assetReport(force)
	local users, order = MS.modelUsers()
	local key = {}
	for _, n in ipairs(order) do table.insert(key, n .. "#" .. #users[n]) end
	key = table.concat(key, "|") .. "|" .. (MS.settings.modelDepth or 2)
	local c = MS.assetCache
	if (c and not force and c.key == key and clock() - c.t < 6) then return c end
	local rep = { key = key, t = clock(), order = order, users = users, infos = {}, issues = {}, files = {}, missing = {} }
	local seenFile = {}
	local function add(sev, text, objs) table.insert(rep.issues, { severity = sev, text = text, objs = objs or {} }) end
	for _, name in ipairs(order) do
		local objs = users[name]
		if (name == "") then
			add("warn", "with \"Use a 3D model\" on but no model chosen (the game would look for a file called env_obj)", objs)
		else
			local bad = MS.modelNameProblem(name)
			if (bad) then
				add("warn", "with a model path that " .. bad .. ": \"" .. name .. "\"", objs)
			else
				local info = MS.objInfo(name, force)
				rep.infos[name] = info
				if (info.missing) then
					add("warn", "with a 3D model that isn't in data/mod_assets: " .. name .. ".obj. Players need that file too", objs)
					table.insert(rep.missing, info.path)
				else
					for _, f in ipairs(info.files) do
						if (not seenFile[f]) then seenFile[f] = true; table.insert(rep.files, f) end
					end
					if (info.textureMissing) then
						add("warn", "with model \"" .. name .. "\" whose .mtl names a texture that's missing: " .. (info.absent[1] or "?"), objs)
						for _, p in ipairs(info.absent) do table.insert(rep.missing, p) end
					elseif (info.hasUV and not info.hasTexture) then
						add("warn", "with model \"" .. name .. "\" which has no texture next to it (expected " .. name .. ".tga) - it will look plain", objs)
						table.insert(rep.missing, ROOT .. "/" .. name .. ".tga")
					end
					if (not info.ext) then
						add("warn", "with model \"" .. name .. "\" which has no vertices - nothing will be drawn", objs)
					end
				end
			end
		end
	end
	if (#order > 0) then
		local names = {}
		for _, n in ipairs(order) do if (n ~= "") then table.insert(names, n) end end
		if (#names > 0) then
			add("info", #names .. " 3D model" .. (#names == 1 and "" or "s") .. " used (" .. #rep.files .. " asset file" .. (#rep.files == 1 and "" or "s") .. "): " .. table.concat(names, ", ") ..
				". Players must have them in data/mod_assets/ - see the Assets section", {})
		end
	end
	MS.assetCache = rep
	return rep
end

function MS.assetIssues(force)
	local ok, rep = pcall(MS.assetReport, force)
	if (ok and rep) then return rep.issues end
	return {}
end

local NOTE_A = "This mod needs these assets: "
local NOTE_B = "Download the mod's 3D assets"

local function stripNote(msg)
	local a = msg:find(NOTE_A, 1, true)
	local b = msg:find(NOTE_B, 1, true)
	local cut = a and b and min(a, b) or a or b
	if (cut) then msg = msg:sub(1, cut - 1):gsub("%s+$", "") end
	return msg
end

function MS.appendAssetNote(kind)
	local rep = MS.assetReport(true)
	if (#rep.order == 0) then MS.toast("No 3D models in use - nothing to mention") return false end
	local okm, msg = pcall(get_mod_message)
	msg = stripNote(okm and msg or "")
	local names = {}
	for _, n in ipairs(rep.order) do if (n ~= "") then table.insert(names, n) end end
	local note
	if (kind == "download") then
		note = NOTE_B .. " and put them in Toribash/data/mod_assets"
	else
		local shown = {}
		for i = 1, min(#names, 4) do table.insert(shown, names[i]) end
		note = NOTE_A .. table.concat(shown, ", ") .. (#names > 4 and (" +" .. (#names - 4) .. " more") or "") .. " (in data/mod_assets)"
	end
	pcall(set_mod_message, (msg ~= "" and (msg .. " ") or "") .. note)
	MS.changed = true
	MS.toast("Added an asset note to the welcome message")
	return true
end

function MS.removeAssetNote()
	local okm, msg = pcall(get_mod_message)
	if (not okm or not msg) then return end
	pcall(set_mod_message, stripNote(msg))
	MS.markDirty()
	MS.toast("Removed the asset note from the welcome message")
end

function MS.writeManifest(written)
	local rep = MS.assetReport(true)
	if (#rep.order == 0) then return nil, "no models" end
	local w = MS.normExport(written)
	local base = MS.modBaseSegs(w)
	local path = "data/mod/" .. w .. "_assets.txt"
	local out = {
		"Mod Studio asset list for " .. w .. ".tbm",
		"",
		"Put these files in Toribash/data/mod_assets/ (keep the folders). Paths below are relative to that folder.",
		""
	}
	for _, f in ipairs(rep.files) do table.insert(out, (f:gsub("^" .. ROOT:gsub("%p", "%%%0") .. "/", ""))) end
	if (#rep.missing > 0) then
		table.insert(out, "")
		table.insert(out, "NOT FOUND on the machine that exported this mod (add them before sharing):")
		for _, f in ipairs(rep.missing) do table.insert(out, (f:gsub("^" .. ROOT:gsub("%p", "%%%0") .. "/", ""))) end
	end
	table.insert(out, "")
	table.insert(out, "Model paths as written in the .tbm (relative to data/mod_assets/" .. table.concat(base, "/") .. "/):")
	for _, name in ipairs(rep.order) do
		table.insert(out, "  " .. MS.relativeModelName(name, base) .. "   (" .. #rep.users[name] .. " object" .. (#rep.users[name] == 1 and "" or "s") .. ")")
	end
	table.insert(out, "")
	if (not MS.writeBytes(path, table.concat(out, "\r\n"))) then return nil, "couldn't write " .. path end
	return path
end

-- ---------------------------------------------------------------------------
-- Object flags. The game's scripts can only set "static" (flag 8); every other
-- bit of an env_obj's "flag" line is invisible to scripts, so Mod Studio keeps
-- the extra bits itself (meta.flags, or tri.flags for a triangle) and writes
-- them into the exported .tbm. Names from the game's own World Builder script:
-- 6 = Instagib, 16 = No grab. Bits 1, 32 and 64 appear in some mods but their
-- meaning isn't known. These don't take effect in Test mode, only in exports.
-- ---------------------------------------------------------------------------
MS.STATIC_FLAG = 8
MS.OBJ_FLAGS = {
	{ bits = 6, title = "Instagib", tip = "Touching it wrecks a fighter (the sword-tip flag). Exported mods only, not Test" },
	{ bits = 16, title = "No grab", tip = "Fighters can't grab it. Exported mods only, not Test" }
}

local function hasBits(n, bits)
	for _, b in ipairs({ 1, 2, 4, 8, 16, 32, 64, 128 }) do
		if (bits % (b * 2) >= b and n % (b * 2) < b) then return false end
	end
	return true
end
MS.hasFlagBits = hasBits

local function withBits(n, bits, on)
	local out = 0
	for _, b in ipairs({ 1, 2, 4, 8, 16, 32, 64, 128 }) do
		local inN, inBits = n % (b * 2) >= b, bits % (b * 2) >= b
		local keep = inN
		if (inBits) then keep = on end
		if (keep) then out = out + b end
	end
	return out
end

-- The extra (non-static) flag bits Mod Studio holds for an object.
function MS.objFlags(idx)
	local m = MS.meta[idx]
	if (not m) then return 0 end
	local t = m.tri and MS.tris[m.tri]
	if (t) then return t.flags or 0 end
	return m.flags or 0
end

function MS.setObjFlags(idx, n)
	n = withBits(math.max(0, math.floor(tonumber(n) or 0)), MS.STATIC_FLAG, false)
	MS.meta[idx] = MS.meta[idx] or {}
	local m = MS.meta[idx]
	local t = m.tri and MS.tris[m.tri]
	if (t) then t.flags = n ~= 0 and n or nil else m.flags = n ~= 0 and n or nil end
	MS.changed = true
	MS.changedSinceAutosave = true
end

function MS.setObjFlagBits(idx, bits, on)
	MS.setObjFlags(idx, withBits(MS.objFlags(idx), bits, on))
end

-- Rewrites each env_obj's "flag" line in an exported .tbm to add the extra bits.
function MS.writeFlagLines(written)
	local want, total = {}, 0
	for idx in pairs(MS.objs) do
		local f = MS.objFlags(idx)
		if (f ~= 0) then want[idx] = f; total = total + 1 end
	end
	if (total == 0) then return 0 end
	written = MS.normExport(written)
	local path = tbmPath(written)
	local text = MS.readBytes(path)
	if (not text) then return 0, "couldn't read " .. path end
	local eol = text:find("\r\n", 1, true) and "\r\n" or "\n"
	local lines, endsNl = splitLines(text)
	local out, cur, wrote, patched = {}, nil, false, 0
	local function closeBlock()
		if (cur and not wrote) then
			table.insert(out, "   flag " .. cur)
			patched = patched + 1
		end
		cur, wrote = nil, false
	end
	for _, raw in ipairs(lines) do
		local line = raw:gsub("\r$", "")
		local n = line:match("^env_obj%s+(%d+)%s*$")
		if (n or line:match("^%S")) then
			closeBlock()
			if (n) then cur = want[tonumber(n)] end
			table.insert(out, line)
		elseif (cur and line:match("^%s+flag%s+%-?%d+")) then
			local old = tonumber(line:match("^%s+flag%s+(%-?%d+)")) or 0
			local static = hasBits(old, MS.STATIC_FLAG) and MS.STATIC_FLAG or 0
			table.insert(out, (line:match("^(%s+)")) .. "flag " .. (withBits(cur, MS.STATIC_FLAG, false) + static))
			wrote = true
			patched = patched + 1
		else
			table.insert(out, line)
		end
	end
	closeBlock()
	local joined = table.concat(out, eol) .. (endsNl and eol or "")
	if (not MS.writeBytes(path, joined)) then return 0, "couldn't write " .. path end
	if (patched < total) then
		return patched, (total - patched) .. " flagged object(s) weren't found in the exported file"
	end
	return patched
end

-- After importing a .tbm: keep each object's extra flag bits so they survive
-- the next export (the game's import drops them).
function MS.readFlagLines(name)
	local text = MS.readBytes(tbmPath(name))
	if (not text) then return 0 end
	local blocks, cur = {}, nil
	for raw in text:gmatch("[^\n]+") do
		local line = raw:gsub("\r$", "")
		local n = line:match("^env_obj%s+(%d+)%s*$")
		if (n) then
			cur = { num = tonumber(n), flag = 0 }
			table.insert(blocks, cur)
		elseif (line:match("^%S")) then
			cur = nil
		elseif (cur) then
			local f = line:match("^%s+flag%s+(%-?%d+)")
			if (f) then cur.flag = tonumber(f) or 0 end
		end
	end
	local indices = MS.sortedKeys(MS.objs)
	local byOrder = #indices == #blocks
	local found = 0
	for i, b in ipairs(blocks) do
		local idx = byOrder and indices[i] or (MS.objs[b.num] and b.num or nil)
		local extra = withBits(math.max(0, b.flag), MS.STATIC_FLAG, false)
		if (idx and extra ~= 0) then
			MS.setObjFlags(idx, extra)
			found = found + 1
		end
	end
	return found
end

function MS.afterExport(written)
	local parts = {}
	local okf, nf, errf = pcall(MS.writeFlagLines, written)
	if (not okf) then errf, nf = nf, 0 end
	if (nf and nf > 0) then
		table.insert(parts, nf .. " object flag" .. (nf == 1 and "" or "s") .. " written")
	end
	if (errf) then
		table.insert(parts, "flags: " .. tostring(errf))
		echo("Mod Studio: " .. tostring(errf))
	end
	local ok, patched, err = pcall(MS.writeModelLines, written)
	if (not ok) then
		err, patched = patched, 0
	end
	if (patched and patched > 0) then
		table.insert(parts, patched .. " model" .. (patched == 1 and "" or "s") .. " written")
	end
	if (err) then
		table.insert(parts, "model lines: " .. tostring(err))
		echo("Mod Studio: " .. tostring(err))
	end
	local okm, mp = pcall(MS.writeManifest, written)
	if (okm and mp) then
		table.insert(parts, "asset list saved")
	end
	return table.concat(parts, ", ")
end

function MS.makeAssetPack(folder)
	local rep = MS.assetReport(true)
	local log = {}
	local function say(s) table.insert(log, s) end
	if (#rep.order == 0) then say("No 3D models in use.") return log end
	folder = MS.safeName(folder or MS.saveName or "Untitled")
	local destDir = ROOT .. "/" .. folder
	local copied, skipped, failed = 0, 0, 0
	local moved = {}
	local abort = false
	for _, name in ipairs(rep.order) do
		local info = rep.infos[name]
		if (info and not info.missing and name ~= "" and not abort) then
			local ok = true
			local newName = folder .. "/" .. baseName(name)
			if (dirName(name) == folder) then
				say(name .. ": already in " .. folder .. "/")
				ok = false
			end
			if (ok) then
				local convert = true
				for _, src in ipairs(info.files) do
					local dst = destDir .. "/" .. baseName(src)
					local data = MS.readBytes(src)
					if (not data) then
						failed = failed + 1
						convert = false
						say("Couldn't read " .. src)
					else
						local existing = MS.readBytes(dst)
						if (existing) then
							skipped = skipped + 1
							if (existing ~= data) then
								convert = false
								say("Skipped " .. baseName(src) .. ": a different file with that name is already in " .. folder .. "/ (not overwritten)")
							else
								say("Skipped " .. baseName(src) .. ": already there")
							end
						elseif (MS.writeBytes(dst, data)) then
							copied = copied + 1
						else
							failed = failed + 1
							convert = false
							say("Couldn't write " .. dst .. " - create the folder data/mod_assets/" .. folder .. " first (Lua can't make folders), then try again")
							abort = true
							break
						end
					end
				end
				if (convert) then moved[name] = newName end
			end
		end
	end
	if (next(moved)) then
		MS.withUndo("Make asset pack", function()
			for old, new in pairs(moved) do
				MS.setObjModels(rep.users[old], nil, new)
			end
		end)
		for old, new in pairs(moved) do say("Now using " .. new .. " (was " .. old .. ")") end
	end
	MS.unloadModels()
	MS.assetCache = nil
	MS.lastPackMoved = MS.count(moved)
	table.insert(log, 1, copied .. " file" .. (copied == 1 and "" or "s") .. " copied, " .. skipped .. " skipped (already exist), " .. failed .. " failed")
	return log
end

function MS.canBinaryCopy()
	if (is_mobile) then
		local ok, m = pcall(is_mobile)
		if (ok and m) then return false end
	end
	return io ~= nil and io.open ~= nil
end

function MS.openAssetsFolder()
	if (open_file_location) then
		if (pcall(open_file_location, ROOT)) then return true end
	end
	MS.toast("Open the folder Toribash/data/mod_assets yourself")
	return false
end
