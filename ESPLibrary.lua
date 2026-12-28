-- ERLC ESP Library
-- Usage: local ESP = loadstring(game:HttpGet("https://raw.githubusercontent.com/Traxxy1/ESP-library/main/ESPLibrary.lua"))()

local function buildESP()
	local Drawing_new = Drawing.new
	local Fonts = Drawing.Fonts
	local Vector2_new = Vector2.new
	local Vector3_new = Vector3.new
	local Color3_new = Color3.new
	local Color3_fromRGB = Color3.fromRGB
	local math_floor = math.floor
	local math_huge = math.huge
	local math_sqrt = math.sqrt
	local os_clock = os.clock
	local table_insert = table.insert
	local table_clear = table.clear

	local ESP_Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local Teams = game:GetService("Teams")
	local ESP_LocalPlayer = ESP_Players.LocalPlayer

	local ESP = {
		Players = {},
		Instances = {},
		DrawingObjects = {},
		Connections = {},
		TeamTrackers = {},
		_global = {},

		Settings = {
			MasterToggle = false,
			playerBoxes = true,
			playerNameTags = true,
			playerHeadDots = false,
			playerDistances = true,
			playerTracers = false,
			instanceBoxes = true,
			instanceNameTags = true,
			instanceHeadDots = false,
			instanceDistances = true,
			instanceTracers = false,
			Thickness = 1.5,
			MaxDistance = 0,     -- studs; 0 = unlimited
			UpdateInterval = 0,  -- seconds between updates; 0 = every frame
		},
	}

	local camera = workspace.CurrentCamera
	ESP._global.cameraChanged = workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local current = workspace.CurrentCamera
		if current then camera = current end
	end)

	local function makeCharacterPersistent(character)
		if character and character.ModelStreamingMode ~= Enum.ModelStreamingMode.Persistent then
			character.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
		end
	end

	-- Drawing helpers ---------------------------------------------------------

	local function createDrawing(class, props)
		local object = Drawing_new(class)
		for prop, value in pairs(props) do
			object[prop] = value
		end
		return object
	end

	local function createBox(color)
		return createDrawing("Square", {
			Color = color,
			Thickness = ESP.Settings.Thickness,
			Filled = false,
			Visible = false,
		})
	end

	local function createNameTag(color)
		return createDrawing("Text", {
			Visible = false,
			Transparency = 1,
			Color = color,
			Size = 14,
			Font = Fonts.Plex,
			Center = true,
			Outline = true,
			OutlineColor = Color3_fromRGB(0, 0, 0),
		})
	end

	local function createDistance()
		return createDrawing("Text", {
			Visible = false,
			Transparency = 1,
			Color = Color3_new(1, 1, 1),
			Size = 14,
			Font = Fonts.Plex,
			Center = true,
			Outline = true,
			OutlineColor = Color3_fromRGB(0, 0, 0),
		})
	end

	local function createHeadDot(color)
		return createDrawing("Circle", {
			Visible = false,
			Transparency = 1,
			Color = color,
			NumSides = 32,
			Radius = 4,
			Thickness = 1,
		})
	end

	local function createTracer(color)
		return createDrawing("Line", {
			Visible = false,
			Transparency = 1,
			Color = color,
			Thickness = 1.5,
		})
	end

	local DRAWING_KEYS = { "Box", "NameTag", "Distance", "HeadDot", "Tracer" }

	local function createDrawings(boxColor, nameColor)
		return {
			Box = createBox(boxColor),
			NameTag = createNameTag(nameColor),
			Distance = createDistance(),
			HeadDot = createHeadDot(boxColor),
			Tracer = createTracer(boxColor),
			_vis = { Box = false, NameTag = false, Distance = false, HeadDot = false, Tracer = false },
			_dist = -1,
			_character = nil,
		}
	end

	-- Only write Visible when it actually changes (each write triggers a redraw).
	local function setVisible(d, key, state)
		if d._vis[key] ~= state then
			d._vis[key] = state
			d[key].Visible = state
		end
	end

	local function hideAll(d)
		setVisible(d, "Box", false)
		setVisible(d, "NameTag", false)
		setVisible(d, "Distance", false)
		setVisible(d, "HeadDot", false)
		setVisible(d, "Tracer", false)
	end

	local function cleanupDrawings(target)
		local d = ESP.DrawingObjects[target]
		if d then
			for i = 1, #DRAWING_KEYS do
				local obj = d[DRAWING_KEYS[i]]
				if obj then obj:Destroy() end
			end
			ESP.DrawingObjects[target] = nil
		end
	end

	local function cleanupConnections(target)
		local conns = ESP.Connections[target]
		if conns then
			if typeof(conns) == "table" then
				for _, conn in ipairs(conns) do
					conn:Disconnect()
				end
			else
				conns:Disconnect()
			end
			ESP.Connections[target] = nil
		end
	end

	-- Projects the 8 corners of an oriented box and returns its screen-space AABB.
	local function projectBox(cam, cf, size)
		local px, py, pz, r00, r01, r02, r10, r11, r12, r20, r21, r22 = cf:GetComponents()
		local hx, hy, hz = size.X * 0.5, size.Y * 0.5, size.Z * 0.5

		local minX, minY, maxX, maxY = math_huge, math_huge, -math_huge, -math_huge
		local any = false

		for sx = -1, 1, 2 do
			local ax = sx * hx
			for sy = -1, 1, 2 do
				local ay = sy * hy
				for sz = -1, 1, 2 do
					local az = sz * hz
					local wx = px + r00 * ax + r01 * ay + r02 * az
					local wy = py + r10 * ax + r11 * ay + r12 * az
					local wz = pz + r20 * ax + r21 * ay + r22 * az
					local sp, visible = cam:WorldToViewportPoint(Vector3_new(wx, wy, wz))
					if visible then
						any = true
						local x, y = sp.X, sp.Y
						if x < minX then minX = x end
						if x > maxX then maxX = x end
						if y < minY then minY = y end
						if y > maxY then maxY = y end
					end
				end
			end
		end

		if not any then return nil end
		return minX - 2, minY - 2, maxX + 2, maxY + 2
	end

	-- Per-entity update -------------------------------------------------------

	local function updatePlayer(player, d, cam, localPos, S)
		local character = player.Character

		-- Cache character references; only re-resolve when the character changes or
		-- the cached root is missing/destroyed.
		if d._character ~= character or (character and (not d._root or not d._root.Parent)) then
			d._character = character
			if character then
				d._humanoid = character:FindFirstChildOfClass("Humanoid")
				d._root = character:FindFirstChild("HumanoidRootPart")
				d._head = character:FindFirstChild("Head")
			else
				d._humanoid, d._root, d._head = nil, nil, nil
			end
		end

		local root, humanoid = d._root, d._humanoid
		if not root or not root.Parent or not humanoid or humanoid.Health <= 0 then
			hideAll(d)
			return
		end

		local rp = root.Position
		local dx, dy, dz = rp.X - localPos.X, rp.Y - localPos.Y, rp.Z - localPos.Z
		local distance = math_sqrt(dx * dx + dy * dy + dz * dz)
		if S.MaxDistance > 0 and distance > S.MaxDistance then
			hideAll(d)
			return
		end

		local cf, size = character:GetBoundingBox()
		local minX, minY, maxX, maxY = projectBox(cam, cf, size)
		if not minX then
			hideAll(d)
			return
		end

		local centerX = (minX + maxX) * 0.5

		d.Box.Position = Vector2_new(minX, minY)
		d.Box.Size = Vector2_new(maxX - minX, maxY - minY)
		setVisible(d, "Box", S.playerBoxes)

		d.NameTag.Position = Vector2_new(centerX, minY - 20)
		setVisible(d, "NameTag", S.playerNameTags)

		local dist = math_floor(distance)
		if dist ~= d._dist then
			d._dist = dist
			d.Distance.Text = "[" .. dist .. "m]"
		end
		d.Distance.Position = Vector2_new(centerX, maxY + 5)
		setVisible(d, "Distance", S.playerDistances)

		if S.playerTracers then
			local viewport = cam.ViewportSize
			d.Tracer.From = Vector2_new(viewport.X * 0.5, viewport.Y)
			d.Tracer.To = Vector2_new(centerX, minY)
			setVisible(d, "Tracer", true)
		else
			setVisible(d, "Tracer", false)
		end

		local head = d._head
		if head and head.Parent then
			local headScreen, headVisible = cam:WorldToViewportPoint(head.Position)
			if headVisible then
				d.HeadDot.Position = Vector2_new(headScreen.X, headScreen.Y)
				setVisible(d, "HeadDot", S.playerHeadDots)
			else
				setVisible(d, "HeadDot", false)
			end
		else
			setVisible(d, "HeadDot", false)
		end
	end

	local function updateInstance(part, d, cam, localPos, S)
		if not part.Parent then
			hideAll(d)
			return
		end

		local pp = part.Position
		local dx, dy, dz = pp.X - localPos.X, pp.Y - localPos.Y, pp.Z - localPos.Z
		local distance = math_sqrt(dx * dx + dy * dy + dz * dz)
		if S.MaxDistance > 0 and distance > S.MaxDistance then
			hideAll(d)
			return
		end

		local minX, minY, maxX, maxY = projectBox(cam, part.CFrame, part.Size)
		if not minX then
			hideAll(d)
			return
		end

		local centerX = (minX + maxX) * 0.5

		d.Box.Position = Vector2_new(minX, minY)
		d.Box.Size = Vector2_new(maxX - minX, maxY - minY)
		setVisible(d, "Box", S.instanceBoxes)

		d.NameTag.Position = Vector2_new(centerX, minY - 20)
		setVisible(d, "NameTag", S.instanceNameTags)

		local dist = math_floor(distance)
		if dist ~= d._dist then
			d._dist = dist
			d.Distance.Text = "[" .. dist .. "m]"
		end
		d.Distance.Position = Vector2_new(centerX, maxY + 5)
		setVisible(d, "Distance", S.instanceDistances)

		if S.instanceTracers then
			local viewport = cam.ViewportSize
			d.Tracer.From = Vector2_new(viewport.X * 0.5, viewport.Y)
			d.Tracer.To = Vector2_new(centerX, minY)
			setVisible(d, "Tracer", true)
		else
			setVisible(d, "Tracer", false)
		end

		local centerScreen, centerVisible = cam:WorldToViewportPoint(pp)
		if centerVisible then
			d.HeadDot.Position = Vector2_new(centerScreen.X, centerScreen.Y)
			setVisible(d, "HeadDot", S.instanceHeadDots)
		else
			setVisible(d, "HeadDot", false)
		end
	end

	-- Player management -------------------------------------------------------

	function ESP:AddPlayer(player, color)
		if not player or player == ESP_LocalPlayer then return end
		if self.Players[player] then return end

		color = color or Color3_new(1, 1, 1)

		local d = createDrawings(color, Color3_new(1, 1, 1))
		d.NameTag.Text = player.Name
		self.DrawingObjects[player] = d
		self.Players[player] = true

		local conns = self.Connections[player]
		if not conns then
			conns = {}
			self.Connections[player] = conns
		end

		table_insert(conns, player.AncestryChanged:Connect(function(_, parent)
			if not parent then
				self:RemovePlayer(player)
			end
		end))

		table_insert(conns, player.CharacterRemoving:Connect(function()
			local current = self.DrawingObjects[player]
			if current then hideAll(current) end
		end))
	end

	function ESP:RemovePlayer(player)
		if self.Players[player] then
			cleanupDrawings(player)
			cleanupConnections(player)
			self.Players[player] = nil
		end
	end

	function ESP:SetPlayerColor(player, color)
		local d = self.DrawingObjects[player]
		if not d then return end
		if d.Box.Color == color then return end
		d.Box.Color = color
		d.NameTag.Color = color
		d.HeadDot.Color = color
		d.Tracer.Color = color
	end

	-- Team tracking -----------------------------------------------------------

	function ESP:AddTeam(teamName, color, useTeamColor)
		if not teamName then return end
		if self.TeamTrackers[teamName] then return end -- already tracking

		local predicate
		local trackWanted = false

		if teamName == "Criminal" then
			color = color or Color3_new(1, 0, 0)
			trackWanted = true
			predicate = function(player)
				return player:FindFirstChild("Is_Wanted") ~= nil
			end
		elseif teamName == "Civilian" then
			trackWanted = true
			predicate = function(player)
				return player.Team ~= nil
					and player.Team.Name == "Civilian"
					and player:FindFirstChild("Is_Wanted") == nil
			end
		else
			local teamObject
			for _, t in ipairs(Teams:GetChildren()) do
				if t.Name == teamName then
					teamObject = t
					break
				end
			end
			if not teamObject then
				warn("[ESP] AddTeam failed: Team not found:", teamName)
				return
			end
			if useTeamColor then
				color = teamObject.TeamColor.Color
			end
			predicate = function(player)
				return player.Team == teamObject
			end
		end

		color = color or Color3_new(1, 1, 1)

		local tracker = {
			color = color,
			predicate = predicate,
			playerConns = {},
		}
		self.TeamTrackers[teamName] = tracker

		local function sync(player)
			if player == ESP_LocalPlayer then return end
			if predicate(player) then
				self:AddPlayer(player, color)
			elseif self.Players[player] then
				self:RemovePlayer(player)
			end
		end

		local function attach(player)
			if player == ESP_LocalPlayer or tracker.playerConns[player] then return end
			local conns = {}
			tracker.playerConns[player] = conns

			table_insert(conns, player:GetPropertyChangedSignal("Team"):Connect(function()
				sync(player)
				-- Team assignment can replicate a frame late; re-check once.
				task.delay(1, function()
					if tracker.playerConns[player] == conns then
						sync(player)
					end
				end)
			end))

			if trackWanted then
				table_insert(conns, player.ChildAdded:Connect(function(child)
					if child.Name == "Is_Wanted" then sync(player) end
				end))
				table_insert(conns, player.ChildRemoved:Connect(function(child)
					if child.Name == "Is_Wanted" then sync(player) end
				end))
			end

			sync(player)
		end

		for _, player in ipairs(ESP_Players:GetPlayers()) do
			attach(player)
		end

		tracker.playerAdded = ESP_Players.PlayerAdded:Connect(attach)
		tracker.playerRemoving = ESP_Players.PlayerRemoving:Connect(function(player)
			local conns = tracker.playerConns[player]
			if conns then
				tracker.playerConns[player] = nil
				for _, c in ipairs(conns) do
					c:Disconnect()
				end
			end
		end)
	end

	function ESP:RemoveTeam(teamName)
		local tracker = self.TeamTrackers[teamName]
		if not tracker then return end
		self.TeamTrackers[teamName] = nil

		if tracker.playerAdded then tracker.playerAdded:Disconnect() end
		if tracker.playerRemoving then tracker.playerRemoving:Disconnect() end

		for player, conns in pairs(tracker.playerConns) do
			for _, c in ipairs(conns) do
				c:Disconnect()
			end
			tracker.playerConns[player] = nil
			if tracker.predicate(player) and self.Players[player] then
				self:RemovePlayer(player)
			end
		end
	end

	-- Instance management -----------------------------------------------------

	function ESP:AddInstance(instance, color)
		if not instance or self.Instances[instance] then return end

		local target = instance
		if target:IsA("Model") then
			local primary = target.PrimaryPart
			if not primary then
				warn("[ESP] Skipped model because it has no PrimaryPart:", target:GetFullName())
				return
			end
			target = primary
		end

		if not target:IsA("BasePart") or self.Instances[target] then return end

		color = color or Color3_new(1, 1, 1)

		local d = createDrawings(color, color)
		d.NameTag.Text = target:GetAttribute("ESPDisplayName") or target.Name
		self.DrawingObjects[target] = d
		self.Instances[target] = true

		self.Connections[target] = target.Destroying:Connect(function()
			self:RemoveInstance(target)
		end)
	end

	function ESP:RemoveInstance(instance)
		if instance:IsA("Model") and instance.PrimaryPart then
			instance = instance.PrimaryPart
		end

		if self.Instances[instance] then
			cleanupDrawings(instance)
			cleanupConnections(instance)
			self.Instances[instance] = nil
		end
	end

	function ESP:AddObjectListener(path, childToListenFor, color)
		if not path or typeof(childToListenFor) ~= "string" then return end
		return path.ChildAdded:Connect(function(child)
			if child.Name ~= childToListenFor then return end
			if not (child:IsA("BasePart") or child:IsA("Model")) then return end
			self:AddInstance(child, color)
		end)
	end

	-- Clearing / teardown -----------------------------------------------------

	function ESP:ClearPlayers()
		for player in pairs(self.Players) do
			cleanupDrawings(player)
			cleanupConnections(player)
		end
		table_clear(self.Players)
	end

	function ESP:ClearInstances()
		for instance in pairs(self.Instances) do
			cleanupDrawings(instance)
			cleanupConnections(instance)
		end
		table_clear(self.Instances)
	end

	function ESP:Clear()
		self:ClearPlayers()
		self:ClearInstances()

		local names = {}
		for teamName in pairs(self.TeamTrackers) do
			table_insert(names, teamName)
		end
		for i = 1, #names do
			self:RemoveTeam(names[i])
		end
	end

	function ESP:Destroy()
		self:Clear()
		for _, conn in pairs(self._global) do
			if conn then conn:Disconnect() end
		end
		table_clear(self._global)
		self.Settings.MasterToggle = false
	end

	function ESP:SetThickness(thickness)
		self.Settings.Thickness = thickness
		for _, d in pairs(self.DrawingObjects) do
			d.Box.Thickness = thickness
			d.Tracer.Thickness = thickness
		end
	end

	-- Character streaming persistence for every player ------------------------

	local function handlePlayer(player)
		if player == ESP_LocalPlayer then return end
		if player.Character then makeCharacterPersistent(player.Character) end
		player.CharacterAdded:Connect(makeCharacterPersistent)
	end

	for _, player in ipairs(ESP_Players:GetPlayers()) do
		handlePlayer(player)
	end
	ESP._global.playerAdded = ESP_Players.PlayerAdded:Connect(handlePlayer)

	-- Auto-track every player so the ESP works as soon as it is enabled --------

	for _, player in ipairs(ESP_Players:GetPlayers()) do
		ESP:AddPlayer(player)
	end
	ESP._global.autoAdd = ESP_Players.PlayerAdded:Connect(function(player)
		ESP:AddPlayer(player)
	end)

	-- Render loop -------------------------------------------------------------

	local lastUpdate = 0
	local hidden = true

	local function hideEverything()
		for _, d in pairs(ESP.DrawingObjects) do
			hideAll(d)
		end
	end

	ESP._global.render = RunService.RenderStepped:Connect(function()
		local S = ESP.Settings

		if not S.MasterToggle then
			if not hidden then
				hideEverything()
				hidden = true
			end
			return
		end

		local interval = S.UpdateInterval
		if interval > 0 then
			local now = os_clock()
			if now - lastUpdate < interval then return end
			lastUpdate = now
		end

		local cam = camera
		local localCharacter = ESP_LocalPlayer.Character
		local localRoot = localCharacter and localCharacter:FindFirstChild("HumanoidRootPart")
		if not cam or not localRoot then
			if not hidden then
				hideEverything()
				hidden = true
			end
			return
		end

		hidden = false
		local localPos = localRoot.Position

		local anyPlayer = S.playerBoxes or S.playerNameTags or S.playerDistances or S.playerHeadDots or S.playerTracers
		for player in pairs(ESP.Players) do
			local d = ESP.DrawingObjects[player]
			if d then
				if anyPlayer then
					updatePlayer(player, d, cam, localPos, S)
				else
					hideAll(d)
				end
			end
		end

		local anyInstance = S.instanceBoxes or S.instanceNameTags or S.instanceDistances or S.instanceHeadDots or S.instanceTracers
		for part in pairs(ESP.Instances) do
			local d = ESP.DrawingObjects[part]
			if d then
				if anyInstance then
					updateInstance(part, d, cam, localPos, S)
				else
					hideAll(d)
				end
			end
		end
	end)

	return ESP
end

return buildESP()
