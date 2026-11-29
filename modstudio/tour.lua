local MS = MS
local UI = MS.UI
local floor = math.floor

UI.tourState = nil

local function rectOf(el)
	if (el and not el.destroyed and el.pos and el.size and el.size.w > 0) then
		return { el.pos.x, el.pos.y, el.size.w, el.size.h }
	end
	return nil
end

local function sideOf(id)
	for _, d in ipairs(UI.DOCKS or {}) do
		for _, t in ipairs(d.tabs) do
			if (t[1] == id) then return d.side end
		end
	end
	return nil
end

local function openTab(id, sub)
	if (sub) then
		MS.settings.subTabs = MS.settings.subTabs or {}
		MS.settings.subTabs[sub[1]] = sub[2]
	end
	if (not (UI.isTabOpen and UI.isTabOpen(id))) then UI.selectTab(id) end
	UI.requestRefresh()
end

local function panelRect(id)
	local side = sideOf(id)
	return rectOf(side and UI.dockEls and UI.dockEls[side])
end

local function panel(id, subKey, subVal)
	return function()
		openTab(id, subKey and { subKey, subVal } or nil)
		return panelRect(id)
	end
end

local function toolbar(key)
	return function() return rectOf(UI.toolbarBtns and UI.toolbarBtns[key]) end
end

local function toolbarSpan(a, b)
	return function()
		local ra, rb = rectOf(UI.toolbarBtns and UI.toolbarBtns[a]), rectOf(UI.toolbarBtns and UI.toolbarBtns[b])
		if (not ra or not rb) then return ra or rb end
		local x0, y0 = math.min(ra[1], rb[1]), math.min(ra[2], rb[2])
		local x1, y1 = math.max(ra[1] + ra[3], rb[1] + rb[3]), math.max(ra[2] + ra[4], rb[2] + rb[4])
		return { x0, y0, x1 - x0, y1 - y0 }
	end
end

local function element(name)
	return function() return rectOf(UI[name]) end
end

local function viewport()
	local x0, x1, y0, y1 = 0, WIN_W, 0, WIN_H
	local tb = UI.toolbar
	if (tb and not tb.destroyed and tb.pos.y < WIN_H / 2) then y0 = tb.pos.y + tb.size.h end
	local d = UI.dockEls or {}
	if (d.left and not d.left.destroyed and d.left.pos.x < WIN_W / 2) then x0 = d.left.pos.x + d.left.size.w end
	if (d.right and not d.right.destroyed and d.right.pos.x > WIN_W / 2) then x1 = d.right.pos.x end
	if (d.bottom and not d.bottom.destroyed and d.bottom.pos.y > WIN_H / 2) then y1 = d.bottom.pos.y end
	if (x1 - x0 < 100 or y1 - y0 < 100) then return nil end
	return { x0 + 8, y0 + 8, x1 - x0 - 16, y1 - y0 - 16 }
end

local function overlay()
	local b = MS.overlayBox
	if (b and b[3] > 0) then return { b[1] - 4, b[2] - 4, b[3] + 8, b[4] + 8 } end
	return nil
end

local function ensureObject()
	if (MS.selCount() > 0) then return end
	for idx in pairs(MS.objs) do
		MS.selSet(idx)
		UI.requestRefresh()
		return
	end
	local st = UI.tourState
	MS.undoSuppress = true
	local ok, idx = pcall(MS.addPrimitive, "box")
	MS.undoSuppress = false
	if (ok and idx and st) then st.demo = idx end
	UI.requestRefresh()
end

local function withObject(id, subKey, subVal)
	return function()
		ensureObject()
		return panel(id, subKey, subVal)()
	end
end

UI.TOUR_CHAPTERS = {
	"Getting around",
	"Building a scene",
	"Editing objects",
	"Fighters",
	"Links and welds",
	"Rules and world",
	"Saving and sharing"
}

UI.TOUR = {
	{ ch = 1, title = "Welcome to Mod Studio!", chapters = true,
		text = "This tour walks through every part of Mod Studio. Press Next to go in order, or pick a chapter below to jump straight to it. Skip ends the tour any time, and you can replay it from the Help menu." },
	{ ch = 1, title = "The 3D view", target = viewport,
		text = "Your mod lives here. Click an object, body part or joint to select it. Right-drag turns the camera like in normal Toribash, and the . key points the camera at whatever is selected." },
	{ ch = 1, title = "Menus", target = toolbarSpan("File", "Help"),
		text = "File saves, exports and opens projects. Edit has undo, copy, paste, duplicate, rename and hide. View has camera angles and every panel. Add makes new shapes. Help opens the shortcut list and this tour." },
	{ ch = 1, title = "Tools", target = toolbarSpan("Select", "Measure"),
		text = "Select (F1), Move (F2), Rotate (F3), Scale (F4) and Measure (F9). With an object selected, drag the gizmo's arrows, rings or handles. Hold Alt while dragging to pull out a copy instead." },
	{ ch = 1, title = "Undo, redo and Test", target = toolbar("Test"),
		text = "Every change can be undone with Ctrl+Z and redone with Ctrl+Y. Test plays your mod straight away so you can see how it fights, then brings you back to editing where you left off." },
	{ ch = 1, title = "View overlay", target = overlay,
		text = "World/Local switches the gizmo between world axes and the object's own axes (L). Snap turns grid snapping on or off (G). Grid shows the floor grid. Look opens the colour and display settings." },
	{ ch = 1, title = "Axis ball", target = overlay,
		text = "The ball under those buttons shows which way the camera faces. Click X, Y or Z to jump to the side, front or top view." },
	{ ch = 1, title = "Status bar", target = element("status"),
		text = "The left side shows a tip for whatever you're hovering, or what just happened. The right side shows how many things are selected." },
	{ ch = 1, title = "Object limit", target = element("statusMeter"),
		text = "Toribash only allows so many objects in a mod. This bar fills up as you build: green is fine, orange is getting full and red means you're about to hit the limit. Click it to measure the limit again." },
	{ ch = 1, title = "Autosave", target = toolbar("Auto"),
		text = "Backs your work up to the _autosave project every few minutes. Click to turn it on or off. File > Recover autosave brings it back if something goes wrong." },
	{ ch = 1, title = "Panels", target = viewport,
		text = "The left, right and bottom panels hold every tab. Click an open tab to tuck its panel away and give the 3D view more room. Drag :: to move a panel and the corner to resize it." },
	{ ch = 1, title = "Right-click and Shift+A", target = viewport,
		text = "Right-click an object, body part or joint for a menu of things you can do with it. Right-click empty space, or press Shift+A, to add a new shape right under the mouse." },

	{ ch = 2, title = "Scene list", target = panel("scene"),
		text = "Every object in your mod. Click to select, Shift+click to add more, double-click or Ctrl+R to rename. The eye hides an object in the editor and the lock stops it being clicked by accident." },
	{ ch = 2, title = "Search, Add and Parent", target = panel("scene"),
		text = "Type in the red box to find objects by name. Add opens the shape menu. Parent hangs the selection from another object, and Fold all collapses every branch." },
	{ ch = 2, title = "Drag to parent", target = panel("scene"),
		text = "Drag a row onto another row to make it a child. Children follow their parent when it's moved, turned, resized, copied or mirrored. Indented rows are children of the row above." },
	{ ch = 2, title = "Create: Shapes", target = panel("create", "create", "shapes"),
		text = "Boxes, spheres, cylinders, triangles, ramps, floors, walls and pillars. New pieces appear where the camera is looking." },
	{ ch = 2, title = "Create: Build", target = panel("create", "create", "build"),
		text = "Generators for bigger pieces: stairs, an arena of walls around the players, a checkerboard floor, a block pyramid and curves like arches, curved ramps and tunnels." },
	{ ch = 2, title = "Create: Gadgets", target = panel("create", "create", "gadgets"),
		text = "Moving obstacles, touch triggers and surface presets for the selection. Some of these are experimental, so test them before you share your mod." },
	{ ch = 2, title = "Create: Selection", target = panel("create", "create", "select"),
		text = "Tools for many objects at once: align and spread along an axis, mirror copies, flip in place, and make arrays or rings from the selection." },
	{ ch = 2, title = "Library", target = panel("library"),
		text = "Ready-made pieces to drop in. Select some objects and save them as your own prefab to place again in any project." },
	{ ch = 2, title = "Models", target = panel("models"),
		text = "Click a 3D model to add it. Drop .obj files into data/mod_assets to bring in your own." },

	{ ch = 3, title = "Properties: Shape", target = withObject("properties", "objects", "shape"),
		text = "Exact position, rotation and size for the selected object, plus its shape. Drop to floor, Snap to grid and Reset rotation tidy it up fast." },
	{ ch = 3, title = "Changing values", target = withObject("properties", "objects", "shape"),
		text = "Type a number, use - and +, or drag a label left or right (Shift for fine control). Right-click any value to reset it, copy it, paste it or type an exact number." },
	{ ch = 3, title = "Properties: Look", target = withObject("properties", "objects", "look"),
		text = "Colour and transparency. Ctrl+Shift+C and Ctrl+Shift+V copy and paste every property between objects." },
	{ ch = 3, title = "Properties: Physics", target = withObject("properties", "objects", "physics"),
		text = "Static fixes an object in place. Instagib kills a player who touches it, and No grab stops players grabbing it. Material presets set mass, friction and bounce in one click." },
	{ ch = 3, title = "Properties: Components", target = withObject("properties", "objects", "components"),
		text = "Add extras only when you need them: a 3D model, thrust that keeps pushing the object, or a trigger that does something when it's touched. Each one has a Remove button." },
	{ ch = 3, title = "Properties: Info", target = withObject("properties", "objects", "info"),
		text = "The object's name, number and parent. Use [ and ] to jump to its parent or children." },
	{ ch = 3, title = "Moving things", target = viewport,
		text = "Arrow keys nudge the selection one grid step, PgUp and PgDn move it up and down. While dragging, WASD moves the camera along with it, the mouse wheel pushes it away or pulls it closer, and Ctrl flips snapping." },
	{ ch = 3, title = "Duplicate, hide and isolate", target = viewport,
		text = "Ctrl+D duplicates, Delete removes. Ctrl+H hides the selection in the editor and Ctrl+Shift+H shows everything again. Ctrl+I isolates the selection so nothing else gets in the way." },

	{ ch = 4, title = "Bodies: Shape", target = panel("players", "players", "shape"),
		text = "Click a body part in the 3D view, then change its shape, size and position. Tori and Uke share one body, so a change shows on both fighters." },
	{ ch = 4, title = "Bodies: Physics", target = panel("players", "players", "physics"),
		text = "Mass, friction and bounce for the selected body part, plus thrust to keep pushing it in a direction." },
	{ ch = 4, title = "Bodies: Trigger", target = panel("players", "players", "trigger"),
		text = "Make a body part do something when it touches another object or player." },
	{ ch = 4, title = "Bodies: Tools", target = panel("players", "players", "tools"),
		text = "Live symmetry copies edits from a left part to the right one. Mirror, copy to the other player, scale the whole player or reset it. Add / remove limbs gives the fighter extra parts." },
	{ ch = 4, title = "Bodies: Place", target = panel("players", "players", "place"),
		text = "Turn on Gizmo moves the whole player to drag or turn a fighter in the 3D view. Start spacing sets engage distance, height and rotation, and Dojo sets its shape and size." },
	{ ch = 4, title = "Joints", target = panel("joints", "joints", "main"),
		text = "Strength, speed and angle limits for every joint. Spins 360 lets a joint keep turning, like the 360 chest mods." },
	{ ch = 4, title = "Joints: Physics and Trigger", target = panel("joints", "joints", "physics"),
		text = "The joint's own ball: radius, density, hardness, friction and bounce. The Trigger sub-tab works like the one for body parts." },
	{ ch = 4, title = "Joints: Tools", target = panel("joints", "joints", "tools"),
		text = "Live symmetry and mirroring for joints, 360 presets, Change every joint at once for strength and speed, and Add / connect joints to build new ones." },

	{ ch = 5, title = "Links", target = panel("links"),
		text = "Links join two objects. Select exactly 2 objects and press Join to make a hinge, or use Pick in 3D and click two objects in the world." },
	{ ch = 5, title = "Welds", target = panel("links"),
		text = "Weld selection holds pieces together so they move as one without being static. Weld to children does a parent and everything hanging from it in one go. Unweld puts them back." },
	{ ch = 5, title = "Weld tips", target = panel("links"),
		text = "Welded pieces are made very light so the weld holds, and overlapping pieces are trimmed so they don't push apart. Test welded builds before sharing them." },

	{ ch = 6, title = "Rules", target = panel("rules"),
		text = "Match length, turn frames, gravity, dismemberment, game flags and every other match rule." },
	{ ch = 6, title = "World", target = panel("world"),
		text = "The mod's name and welcome message, a custom world model, and camera shortcuts for top, front and side views." },
	{ ch = 6, title = "Stats", target = panel("stats"),
		text = "How many objects and links you've used, a breakdown by type, the Object saver to cut the count down, and a mod check that also runs when you export." },
	{ ch = 6, title = "Console", target = panel("console"),
		text = "Run any game command without the /. Commands you've run show up below. Click one to use it again." },
	{ ch = 6, title = "TBM", target = panel("tbm"),
		text = "The exported .tbm file as text. Open a mod file, change it by hand, then save it or save and load it straight away." },

	{ ch = 7, title = "File", target = panel("file"),
		text = "Save projects (Ctrl+S) to keep names, groups, parents and triangles. Export a playable .tbm (Ctrl+E) to share. Start from a template, list the 3D models your mod uses, or reset everything. File > Import a mod opens any .tbm for editing." },
	{ ch = 7, title = "History", target = panel("history"),
		text = "Every change you've made. Click a step to jump straight to it, and greyed steps can be redone." },
	{ ch = 7, title = "Settings", target = panel("settings", "settings", "editing"),
		text = "Editing has snapping, gizmo and drag options. Look has panel and 3D view colours. Saving has autosave and engine units." },
	{ ch = 7, title = "You're ready!", target = toolbar("Help"),
		text = "Press H any time for every shortcut. Replay this tour from the Help menu, or pick one chapter to brush up on. Have fun building!" },
}

local function killEls()
	for _, k in ipairs({ "tour", "tourFrame" }) do
		if (UI[k] and not UI[k].destroyed) then UI[k]:kill() end
		UI[k] = nil
	end
end

function UI.tourStop(silent)
	local st = UI.tourState
	killEls()
	if (not st) then return end
	UI.tourState = nil
	UI.modalOpen = false
	if (st.demo and MS.objs[st.demo]) then
		pcall(MS.deleteObjRaw, st.demo)
		pcall(MS.selClear)
		UI.requestRefresh()
	end
	if (st.subTabs) then MS.settings.subTabs = st.subTabs end
	if (silent) then return end
	if (MS.settings.firstRun) then
		MS.settings.firstRun = false
	end
	MS.saveSettings()

	if (st.docks and UI.dockState) then
		for side, d in pairs(st.docks) do UI.dockState[side] = d end
		if (UI.saveDockState) then UI.saveDockState() end
		if (UI.buildDocks) then UI.buildDocks() end
	end
end

local function place(r, W, H)
	local margin, gap = 8, 16
	local function clampX(x) return math.max(margin, math.min(WIN_W - W - margin, x)) end
	local function clampY(y) return math.max(margin, math.min(WIN_H - H - margin, y)) end
	if (not r) then return floor((WIN_W - W) / 2), floor((WIN_H - H) / 2) end
	local cx = r[1] + r[3] / 2

	if (r[2] + r[4] + gap + H <= WIN_H - margin) then return clampX(cx - W / 2), r[2] + r[4] + gap end
	if (r[2] - gap - H >= margin) then return clampX(cx - W / 2), r[2] - gap - H end
	local cy = r[2] + r[4] / 2
	if (r[1] + r[3] + gap + W <= WIN_W - margin) then return r[1] + r[3] + gap, clampY(cy - H / 2) end
	if (r[1] - gap - W >= margin) then return r[1] - gap - W, clampY(cy - H / 2) end
	return clampX(cx - W / 2), clampY(cy - H / 2)
end

local function chapterStart(c)
	for i, s in ipairs(UI.TOUR) do
		if (s.ch == c) then return i end
	end
	return 1
end

local function chapterPos(i)
	local c = UI.TOUR[i].ch
	local n, at = 0, 0
	for j, s in ipairs(UI.TOUR) do
		if (s.ch == c) then
			n = n + 1
			if (j == i) then at = n end
		end
	end
	return at, n
end

function UI.tourShow(i)
	local st = UI.tourState
	if (not st) then return end
	st.i = math.max(1, math.min(#UI.TOUR, i))
	killEls()
	local step = UI.TOUR[st.i]
	local ok, r = true, nil
	if (step.target) then ok, r = pcall(step.target) end
	if (not ok) then r = nil end

	local ROW, GAP = UI.sizes()
	local W = math.min(400, WIN_W - 40)
	local sc = UI.textSize("body") * UI.textK
	local msgH = 40
	local probe = UIElement:new({ globalid = TB_MENU_HUB_GLOBALID, pos = { 0, 0 }, size = { W - 28, msgH } })
	while (msgH < 260) do
		local okf, fits = pcall(probe.uiText, probe, step.text, nil, nil, 4, nil, sc, nil, nil, nil, nil, nil, true)
		if (not okf or fits) then break end
		msgH = msgH + 8
		probe.size.h = msgH
	end
	probe:kill()

	local okw, tw = pcall(get_string_length, step.text, 4)
	if (okw and type(tw) == "number") then
		local lines = math.ceil(tw * sc * 1.12 / (W - 28))
		msgH = math.max(msgH, lines * floor(34 * sc + 2) + 6)
	end
	local chapRows = step.chapters and math.ceil(#UI.TOUR_CHAPTERS / 2) or 0
	local chapH = chapRows > 0 and (chapRows * (ROW + GAP) + GAP) or 0
	local H = 22 + 30 + msgH + 8 + chapH + ROW + 14

	local bx, by
	if (r and r[3] * r[4] > WIN_W * WIN_H * 0.3) then
		bx = floor(math.max(8, math.min(WIN_W - W - 8, r[1] + (r[3] - W) / 2)))
		by = floor(math.max(8, math.min(WIN_H - H - 8, r[2] + math.min(r[4] * 0.35, r[4] - H - 12))))
	else
		bx, by = place(r, W, H)
		bx, by = floor(bx), floor(by)
	end

	if (r) then
		local fx, fy, fw, fh = r[1] - 3, r[2] - 3, r[3] + 6, r[4] + 6
		local frame = UIElement:new({ globalid = TB_MENU_HUB_GLOBALID, pos = { 0, 0 }, size = { WIN_W, WIN_H } })
		frame:addCustomDisplay(true, function()
			local c = UI.C.lightest
			set_color(c[1], c[2], c[3], 0.95)
			local t = 3
			draw_quad(fx, fy, fw, t)
			draw_quad(fx, fy + fh - t, fw, t)
			draw_quad(fx, fy, t, fh)
			draw_quad(fx + fw - t, fy, t, fh)

			local tx = math.max(fx, math.min(fx + fw, bx + W / 2))
			local ty = math.max(fy, math.min(fy + fh, by + H / 2))
			if (by >= fy + fh) then
				draw_quad(math.max(bx + 12, math.min(bx + W - 14, tx)) - 1, fy + fh, 3, by - (fy + fh))
			elseif (by + H <= fy) then
				draw_quad(math.max(bx + 12, math.min(bx + W - 14, tx)) - 1, by + H, 3, fy - (by + H))
			elseif (bx >= fx + fw) then
				draw_quad(fx + fw, math.max(by + 12, math.min(by + H - 14, ty)) - 1, bx - (fx + fw), 3)
			elseif (bx + W <= fx) then
				draw_quad(bx + W, math.max(by + 12, math.min(by + H - 14, ty)) - 1, fx - (bx + W), 3)
			end
		end)
		UI.tourFrame = frame
	end

	local box = UIElement:new({ globalid = TB_MENU_HUB_GLOBALID, pos = { bx, by }, size = { W, H },
		bgColor = UI.C.lightest, shapeType = ROUNDED, rounded = UI.r(6), interactive = true })
	UI.tour = box
	local inner = box:addChild({ shift = { 2, 2 }, bgColor = UI.C.darkest }, true)
	local at, n = chapterPos(st.i)
	UI.label(inner, 12, 4, W - 90, 18, "Chapter " .. step.ch .. " of " .. #UI.TOUR_CHAPTERS .. ": " .. UI.TOUR_CHAPTERS[step.ch], LEFTMID, "small")
	UI.label(inner, W - 82, 4, 66, 18, at .. " / " .. n, RIGHTMID or LEFTMID, "small")
	local trackW = W - 28
	local track = inner:addChild({ pos = { 12, 22 }, size = { trackW, 3 }, bgColor = { 1, 1, 1, 0.12 } })
	track:addChild({ pos = { 0, 0 }, size = { math.max(3, floor(trackW * st.i / #UI.TOUR)), 3 }, bgColor = UI.C.lightest })
	UI.label(inner, 12, 26, W - 28, 26, step.title, LEFTMID, "heading", UI.TITLE_FONT)
	UI.hint(inner, 12, 52, W - 28, msgH, step.text, "body")

	if (step.chapters) then
		local cw = (W - 28 - GAP) / 2
		local cy = 52 + msgH + 8
		for ci, name in ipairs(UI.TOUR_CHAPTERS) do
			local col = (ci - 1) % 2
			local row = floor((ci - 1) / 2)
			UI.button(inner, 12 + col * (cw + GAP), cy + row * (ROW + GAP), cw, ROW, ci .. ". " .. name, function()
				UI.tourShow(ci == 1 and 2 or chapterStart(ci))
			end, { scale = "small", noAutoIcon = true })
		end
	end

	local bw = (W - 28 - GAP * 3) / 4
	local yb = H - ROW - 12
	local last = st.i == #UI.TOUR
	UI.button(inner, 12, yb, bw, ROW, "Skip", function() UI.tourStop() end,
		{ tip = "End the tour (replay it from the Help menu)" })
	UI.button(inner, 12 + bw + GAP, yb, bw, ROW, "Chapters", function() UI.tourShow(1) end,
		{ disabled = st.i == 1, tip = "Pick a chapter to jump to" })
	UI.button(inner, 12 + (bw + GAP) * 2, yb, bw, ROW, "Back", function() UI.tourShow(st.i - 1) end, { disabled = st.i == 1 })
	UI.button(inner, 12 + (bw + GAP) * 3, yb, bw, ROW, last and "Finish" or "Next", function()
		if (last) then UI.tourStop() else UI.tourShow(st.i + 1) end
	end, { active = true })
	UI.modalOpen = true
	UI.raiseOverlays()
end

function UI.tourStart(chapter)
	if (UI.help and UI.toggleHelp) then
		UI.help:kill()
		UI.help = nil
	end
	local docks = {}
	for side, d in pairs(UI.dockState or {}) do docks[side] = { active = d.active, open = d.open } end
	local subs = {}
	for k, v in pairs(MS.settings.subTabs or {}) do subs[k] = v end
	UI.tourState = { i = 1, docks = docks, subTabs = subs }
	UI.tourShow(chapter and chapterStart(chapter) or 1)
end
