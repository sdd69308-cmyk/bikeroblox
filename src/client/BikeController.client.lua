-- Wheelie World - BikeController (client)
-- Setup: paste this file into a LocalScript inside StarterPlayer > StarterPlayerScripts.
-- Sends input to the server, follows the bike with the camera, draws the HUD.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local folder = ReplicatedStorage:WaitForChild("BikeGame", 30)
if not folder then
	warn("BikeGame folder not found - is the GameManager server script running?")
	return
end
local inputRemote = folder:WaitForChild("Input")
local stateRemote = folder:WaitForChild("State")
local trickRemote = folder:WaitForChild("Trick")
local spawnedRemote = folder:WaitForChild("Spawned")
local despawnedRemote = folder:WaitForChild("Despawned")

-- HUD

local gui = Instance.new("ScreenGui")
gui.Name = "BikeHUD"
gui.Parent = player:WaitForChild("PlayerGui")

local function makeLabel(name, position, size, textSize, xAlign)
	local label = Instance.new("TextLabel")
	label.Name = name
	label.Position = position
	label.Size = size
	label.BackgroundTransparency = 1
	label.TextStrokeTransparency = 0
	label.TextSize = textSize
	label.Font = Enum.Font.GothamBold
	label.TextXAlignment = xAlign or Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Top
	label.Text = ""
	label.Parent = gui
	return label
end

local helpLabel = makeLabel("Help", UDim2.new(0, 12, 0, 12), UDim2.new(0, 460, 0, 60), 16)
helpLabel.Text = "W/S throttle & brake/reverse - A/D steer - Space wheelie (hold in air to backflip) - Shift brake - R respawn"
helpLabel.TextWrapped = true

local scoreLabel = makeLabel("Score", UDim2.new(1, -230, 0, 12), UDim2.new(0, 220, 0, 30), 24, Enum.TextXAlignment.Right)
scoreLabel.Text = "Score: 0"

local speedLabel = makeLabel("Speed", UDim2.new(0, 12, 1, -44), UDim2.new(0, 200, 0, 30), 24)
speedLabel.Text = "0 mph"

local trickLabel = makeLabel("Trick", UDim2.new(0.5, -250, 0.3, 0), UDim2.new(0, 500, 0, 50), 34, Enum.TextXAlignment.Center)
trickLabel.TextTransparency = 1

stateRemote.OnClientEvent:Connect(function(state)
	scoreLabel.Text = "Score: " .. tostring(state.Score or 0)
	speedLabel.Text = tostring(state.Speed or 0) .. " mph"
end)

trickRemote.OnClientEvent:Connect(function(data)
	local points = data.points or 0
	trickLabel.Text = data.label .. (points > 0 and ("  +" .. points) or "")
	trickLabel.TextTransparency = 0
	task.spawn(function()
		task.wait(1.5)
		TweenService:Create(trickLabel, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
	end)
end)

-- Camera

spawnedRemote.OnClientEvent:Connect(function(root)
	local camera = Workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Follow
	camera.CameraSubject = root
	camera.FieldOfView = 80
end)

despawnedRemote.OnClientEvent:Connect(function()
	local camera = Workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Custom
	camera.CameraSubject = nil
end)

-- Input (sent to the server only when it changes)

local held = {}
local lastSent = ""

UserInputService.InputBegan:Connect(function(inputObject, processed)
	if processed then
		return
	end
	held[inputObject.KeyCode] = true
	if inputObject.KeyCode == Enum.KeyCode.R then
		inputRemote:FireServer({ respawn = true })
	end
end)

UserInputService.InputEnded:Connect(function(inputObject)
	held[inputObject.KeyCode] = false
end)

RunService.RenderStepped:Connect(function()
	local forward = (held[Enum.KeyCode.W] or held[Enum.KeyCode.Up]) and 1 or 0
	local back = (held[Enum.KeyCode.S] or held[Enum.KeyCode.Down]) and 1 or 0
	local left = (held[Enum.KeyCode.A] or held[Enum.KeyCode.Left]) and 1 or 0
	local right = (held[Enum.KeyCode.D] or held[Enum.KeyCode.Right]) and 1 or 0

	local data = {
		throttle = forward - back,
		steer = right - left,
		wheelie = held[Enum.KeyCode.Space] == true,
		brake = (held[Enum.KeyCode.LeftShift] or held[Enum.KeyCode.RightShift]) == true,
	}

	local encoded = table.concat({ tostring(data.throttle), tostring(data.steer), tostring(data.wheelie), tostring(data.brake) }, "|")
	if encoded ~= lastSent then
		lastSent = encoded
		inputRemote:FireServer(data)
	end
end)

-- Ask the server to re-send the current bike (covers late client startup)
inputRemote:FireServer({ hello = true })
