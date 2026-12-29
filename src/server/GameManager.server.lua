-- Wheelie World - GameManager (server)
-- Original arcade bike game: ride, hold wheelies, launch ramps, land backflips, score stunts.
-- Setup: paste this file into a Script inside ServerScriptService in Roblox Studio.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

-- Handling tunables (studs, radians, seconds)
local MAX_SPEED = 42
local REVERSE_SPEED = 12
local ACCEL = 30
local BRAKE_DECEL = 50
local AIR_ACCEL = 6
local TURN_RATE = 2.1
local BALANCE_ANGLE = 0.6 -- ~34 deg: past this, gravity pulls the bike over backward
local CRASH_ANGLE = 1.3 -- ~75 deg: loop out
local LIFT_ACCEL = 2.6
local FALL_ACCEL = 1.9
local AIR_FLIP_ACCEL = 3.2
local WHEEL_RADIUS = 0.5
local RESPAWN_DELAY = 2

local BIKE_COLORS = {
	Color3.fromRGB(220, 60, 60),
	Color3.fromRGB(60, 130, 230),
	Color3.fromRGB(240, 200, 60),
	Color3.fromRGB(90, 200, 120),
	Color3.fromRGB(170, 90, 220),
}

-- Remotes (created by the server; the client script waits for them)
local folder = ReplicatedStorage:FindFirstChild("BikeGame") or Instance.new("Folder")
folder.Name = "BikeGame"
folder.Parent = ReplicatedStorage

local function makeRemote(name)
	local remote = folder:FindFirstChild(name) or Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = folder
	return remote
end

local inputRemote = makeRemote("Input") -- client -> server
local stateRemote = makeRemote("State") -- server -> client (score/speed HUD)
local trickRemote = makeRemote("Trick") -- server -> client (stunt popups)
local spawnedRemote = makeRemote("Spawned") -- server -> client (new bike Part)
local despawnedRemote = makeRemote("Despawned") -- server -> client

-- Map

local function anchoredBox(name, size, position, rotation, material, color)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Anchored = true
	part.Material = material
	part.Color = color
	part.CFrame = CFrame.new(position) * (rotation or CFrame.new())
	part.Parent = Workspace
	return part
end

local spawnPoints = {
	Vector3.new(0, 2, 10),
	Vector3.new(40, 2, 40),
	Vector3.new(-60, 2, 20),
	Vector3.new(20, 2, -80),
	Vector3.new(-30, 2, -60),
}

local function buildMap()
	anchoredBox("Ground", Vector3.new(800, 20, 800), Vector3.new(0, -10, 0), nil, Enum.Material.Asphalt, Color3.fromRGB(70, 70, 75))

	local wallMaterial, wallColor = Enum.Material.Concrete, Color3.fromRGB(120, 120, 120)
	anchoredBox("WallN", Vector3.new(800, 20, 4), Vector3.new(0, 10, -398), nil, wallMaterial, wallColor)
	anchoredBox("WallS", Vector3.new(800, 20, 4), Vector3.new(0, 10, 398), nil, wallMaterial, wallColor)
	anchoredBox("WallE", Vector3.new(4, 20, 800), Vector3.new(398, 10, 0), nil, wallMaterial, wallColor)
	anchoredBox("WallW", Vector3.new(4, 20, 800), Vector3.new(-398, 10, 0), nil, wallMaterial, wallColor)

	-- Ramps: the box is tilted so the far (-Z) end rises; yaw aims the ramp.
	local ramps = {
		{ Vector3.new(0, 0, -30), 0, 16, 0.32 },
		{ Vector3.new(45, 0, 20), math.pi / 2, 20, 0.38 },
		{ Vector3.new(-50, 0, -10), -math.pi / 2, 14, 0.28 },
		{ Vector3.new(10, 0, 60), math.pi, 24, 0.42 },
	}
	for i, ramp in ipairs(ramps) do
		local position, yaw, length, angle = ramp[1], ramp[2], ramp[3], ramp[4]
		local centerY = (length / 2) * math.sin(angle) - 0.4
		local rotation = CFrame.Angles(0, yaw, 0) * CFrame.Angles(angle, 0, 0)
		anchoredBox("Ramp" .. i, Vector3.new(10, 1, length), position + Vector3.new(0, centerY, 0), rotation, Enum.Material.Wood, Color3.fromRGB(150, 110, 70))
	end

	-- Cone ring obstacle course
	for i = 1, 12 do
		local angle = i * (math.pi * 2 / 12)
		local cone = anchoredBox("Cone" .. i, Vector3.new(1.6, 2.4, 1.6), Vector3.new(math.cos(angle) * 90, 1.2, math.sin(angle) * 90), nil, Enum.Material.Plastic, Color3.fromRGB(230, 120, 40))
		cone.Shape = Enum.PartType.Cylinder
	end
end

buildMap()

-- Bikes

local bikes = {}
local WHEEL_AXIS = CFrame.Angles(0, 0, math.pi / 2) -- cylinder axis -> wheel axle

local function createBike(player)
	local root = Instance.new("Part")
	root.Name = "BikeRoot"
	root.Size = Vector3.new(1.6, 1.2, 3.6)
	root.Transparency = 1
	root.CanCollide = true
	root.CanQuery = false
	root.CanTouch = false
	root.TopSurface = Enum.SurfaceType.Smooth
	root.BottomSurface = Enum.SurfaceType.Smooth
	root.CustomPhysicalProperties = PhysicalProperties.new(1, 0.2, 0)

	local color = BIKE_COLORS[(player.UserId % #BIKE_COLORS) + 1]
	local visuals = {}

	local function visual(name, size, offset, material, partColor, shape)
		local part = Instance.new("Part")
		part.Name = name
		part.Size = size
		part.Shape = shape or Enum.PartType.Block
		part.Material = material
		part.Color = partColor or color
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = Workspace
		local entry = { part = part, offset = offset, wheel = false }
		visuals[#visuals + 1] = entry
		return entry
	end

	local metal, rubber, dark = Enum.Material.Metal, Enum.Material.Rubber, Color3.fromRGB(25, 25, 25)
	visual("Frame", Vector3.new(0.5, 0.5, 2.2), Vector3.new(0, 0.35, 0.1), metal, Color3.fromRGB(60, 60, 65))
	visual("Tank", Vector3.new(0.7, 0.5, 0.9), Vector3.new(0, 0.65, -0.35), Enum.Material.Plastic)
	visual("Seat", Vector3.new(0.6, 0.25, 0.8), Vector3.new(0, 0.85, 0.65), Enum.Material.Plastic, dark)
	visual("Handlebar", Vector3.new(1.5, 0.12, 0.12), Vector3.new(0, 1, -1.15), metal, Color3.fromRGB(200, 200, 200))
	visual("Fork", Vector3.new(0.12, 0.9, 0.12), Vector3.new(0, 0.45, -1.25), metal, Color3.fromRGB(200, 200, 200))
	visual("RearWheel", Vector3.new(1, 0.4, 1), Vector3.new(0, -0.1, 1.15), rubber, dark, Enum.PartType.Cylinder).wheel = true
	visual("FrontWheel", Vector3.new(1, 0.4, 1), Vector3.new(0, -0.1, -1.25), rubber, dark, Enum.PartType.Cylinder).wheel = true

	local b = {
		player = player,
		root = root,
		visuals = visuals,
		yaw = 0,
		pitch = 0,
		pitchVel = 0,
		roll = 0,
		spin = 0,
		speed = 0,
		grounded = false,
		airTime = 0,
		airPitchStart = 0,
		flipAwarded = false,
		wheelieTime = 0,
		score = 0,
		crashed = false,
		input = { throttle = 0, steer = 0, wheelie = false, brake = false },
	}

	local spawn = spawnPoints[math.random(#spawnPoints)]
	root.CFrame = CFrame.new(spawn) * CFrame.Angles(0, b.yaw, 0)
	root.Parent = Workspace
	spawnedRemote:FireClient(player, root)
	return b
end

local function destroyBike(b)
	if b.root.Parent then
		b.root:Destroy()
	end
	for _, v in ipairs(b.visuals) do
		if v.part.Parent then
			v.part:Destroy()
		end
	end
end

local function award(b, label, points)
	b.score = b.score + points
	trickRemote:FireClient(b.player, { label = label, points = points })
end

local function crash(b, reason)
	if b.crashed then
		return
	end
	b.crashed = true
	trickRemote:FireClient(b.player, { label = reason .. " - wrecked!", points = 0 })
	despawnedRemote:FireClient(b.player)
	destroyBike(b)
	local player = b.player
	task.delay(RESPAWN_DELAY, function()
		if player.Parent and bikes[player] == b then
			bikes[player] = createBike(player)
		end
	end)
end

-- Physics

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.IgnoreWater = true

local function stepBike(b, dt)
	local root = b.root
	local input = b.input
	local forward = CFrame.Angles(0, b.yaw, 0).LookVector
	local av = root.AssemblyLinearVelocity
	local speed = av.X * forward.X + av.Z * forward.Z

	-- Throttle / brake
	if input.brake then
		speed = speed - math.sign(speed) * math.min(math.abs(speed), BRAKE_DECEL * dt)
	else
		local target = input.throttle * (input.throttle >= 0 and MAX_SPEED or REVERSE_SPEED)
		local diff = target - speed
		local rate = (diff < 0 and BRAKE_DECEL or (b.grounded and ACCEL or AIR_ACCEL)) * dt
		speed = speed + math.clamp(diff, -rate, rate)
	end
	b.speed = speed

	-- Steering (less authority in the air, inverted in reverse)
	local speedFactor = math.clamp(math.abs(speed) / 12, 0, 1)
	local direction = speed < -0.5 and -1 or 1
	local authority = b.grounded and 1 or 0.35
	b.yaw = b.yaw - input.steer * TURN_RATE * speedFactor * direction * authority * dt

	-- Ground check
	rayParams.FilterDescendantsInstances = { root }
	local hit = Workspace:Raycast(root.Position + Vector3.new(0, 0.2, 0), Vector3.new(0, -1.4, 0), rayParams)
	local wasGrounded = b.grounded
	b.grounded = hit ~= nil and av.Y <= 4

	-- Pitch: wheelie lift, balance point, air backflips
	if b.grounded then
		if input.wheelie and math.abs(speed) > 5 and b.pitch <= BALANCE_ANGLE then
			b.pitchVel = b.pitchVel + LIFT_ACCEL * dt
		elseif b.pitch > BALANCE_ANGLE and b.pitchVel > 0 then
			b.pitchVel = b.pitchVel + FALL_ACCEL * dt
		else
			b.pitchVel = b.pitchVel + (-b.pitch * 4 - b.pitchVel * 2) * dt
		end
		b.pitchVel = b.pitchVel * math.max(0, 1 - 1.5 * dt)
	else
		if wasGrounded then
			b.airTime = 0
			b.airPitchStart = b.pitch
			b.flipAwarded = false
		end
		b.airTime = b.airTime + dt
		if input.wheelie then
			b.pitchVel = b.pitchVel + AIR_FLIP_ACCEL * dt
		end
		if not b.flipAwarded and b.pitch - b.airPitchStart >= math.pi * 2 - 0.2 then
			b.flipAwarded = true
			award(b, "Backflip!", 500)
		end
	end
	b.pitch = b.pitch + b.pitchVel * dt

	-- Landing: must be near level (or a full rotation) or you wreck
	if b.grounded and not wasGrounded then
		local wrapped = (b.pitch + math.pi) % (math.pi * 2) - math.pi
		if math.abs(wrapped) > 0.5 then
			crash(b, "Bad landing!")
			return
		end
		b.pitch = wrapped
		b.pitchVel = 0
		if b.airTime > 0.6 then
			award(b, string.format("Big air %.1fs", b.airTime), math.floor(b.airTime * 100))
		end
		b.airTime = 0
	end

	-- Wheelie scoring: hold the balance zone to build a combo
	if b.grounded and b.pitch > 0.15 and b.pitch <= BALANCE_ANGLE and math.abs(speed) > 8 then
		b.wheelieTime = b.wheelieTime + dt
		b.score = b.score + 15 * dt
	elseif b.wheelieTime > 0 then
		if b.wheelieTime > 0.5 then
			award(b, string.format("Wheelie %.1fs", b.wheelieTime), math.floor(b.wheelieTime * 100))
		end
		b.wheelieTime = 0
	end

	if b.pitch > CRASH_ANGLE or b.pitch < -0.9 then
		crash(b, "Looped out!")
		return
	end

	-- Lean into turns (visual)
	local targetRoll = -input.steer * 0.3 * speedFactor
	b.roll = b.roll + (targetRoll - b.roll) * math.min(1, 5 * dt)

	-- Apply movement; vertical velocity stays physical so ramps launch you
	local yVel = av.Y
	if b.grounded and yVel < 0 then
		yVel = 0
	end
	root.AssemblyAngularVelocity = Vector3.new(0, 0, 0)
	root.CFrame = CFrame.new(root.Position) * (CFrame.Angles(0, b.yaw, 0) * CFrame.Angles(b.pitch, 0, 0) * CFrame.Angles(0, 0, b.roll))
	root.AssemblyLinearVelocity = forward * speed + Vector3.new(0, yVel, 0)
end

local function updateVisuals(b, dt)
	b.spin = b.spin - b.speed * dt / WHEEL_RADIUS
	local rootCF = b.root.CFrame
	for _, v in ipairs(b.visuals) do
		local cf = rootCF * CFrame.new(v.offset)
		if v.wheel then
			cf = cf * CFrame.Angles(b.spin, 0, 0) * WHEEL_AXIS
		end
		v.part.CFrame = cf
	end
end

local function sendStates()
	for player, b in pairs(bikes) do
		if not b.crashed then
			stateRemote:FireClient(player, {
				Score = math.floor(b.score),
				Speed = math.floor(math.abs(b.speed) * 2.2),
			})
		end
	end
end

-- Events

inputRemote.OnServerEvent:Connect(function(player, data)
	local b = bikes[player]
	if not b or type(data) ~= "table" then
		return
	end
	if data.hello then
		-- Client just connected: re-send the current bike so the camera attaches
		if not b.crashed and b.root.Parent then
			spawnedRemote:FireClient(player, b.root)
		end
		return
	end
	if b.crashed then
		return
	end
	if data.respawn then
		crash(b, "Respawned")
		return
	end
	b.input.throttle = math.clamp(tonumber(data.throttle) or 0, -1, 1)
	b.input.steer = math.clamp(tonumber(data.steer) or 0, -1, 1)
	b.input.wheelie = data.wheelie == true
	b.input.brake = data.brake == true
end)

Players.PlayerAdded:Connect(function(player)
	bikes[player] = createBike(player)
	player.CharacterAdded:Connect(function(character)
		task.wait(1)
		if character.Parent then
			character.Parent = nil
		end
	end)
	if player.Character then
		player.Character.Parent = nil
	end
end)

Players.PlayerRemoving:Connect(function(player)
	local b = bikes[player]
	if b then
		b.crashed = true
		destroyBike(b)
		bikes[player] = nil
	end
end)

local stateTimer = 0
RunService.Stepped:Connect(function(_, dt)
	for _, b in pairs(bikes) do
		if not b.crashed and b.root.Parent then
			stepBike(b, dt)
			if not b.crashed then
				updateVisuals(b, dt)
			end
		end
	end
	stateTimer = stateTimer + dt
	if stateTimer >= 0.1 then
		stateTimer = 0
		sendStates()
	end
end)
