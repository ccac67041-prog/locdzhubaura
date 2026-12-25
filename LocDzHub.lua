--!strict
-- LOC DZ HUB | SUPER AURA
-- LocalScript: StarterPlayer > StarterPlayerScripts > LocDzHub
-- Dành cho Roblox Studio / experience bạn quản lý.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UIS = game:GetService("UserInputService")

local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")

--==================================================
-- SESSION / CLEANUP
--==================================================
local SESSION_ATTR = "LocDzHubSessionId"
local SessionId = tostring(os.clock()) .. "_" .. tostring(math.random(100000, 999999))
script:SetAttribute(SESSION_ATTR, SessionId)

local function isActive(): boolean
	return script:GetAttribute(SESSION_ATTR) == SessionId
end

local oldGui = PlayerGui:FindFirstChild("LocDzHubGui")
if oldGui then oldGui:Destroy() end

local Connections: {RBXScriptConnection} = {}

local function track(conn: RBXScriptConnection): RBXScriptConnection
	table.insert(Connections, conn)
	return conn
end

local function disconnectAll()
	for _, conn in ipairs(Connections) do
		if conn.Connected then conn:Disconnect() end
	end
	table.clear(Connections)
end

--==================================================
-- CONFIG / THEME
--==================================================
local Theme = {
	Background = Color3.fromRGB(18, 16, 32),
	Surface = Color3.fromRGB(28, 24, 50),
	Card = Color3.fromRGB(38, 33, 68),
	Purple = Color3.fromRGB(124, 77, 255),
	Blue = Color3.fromRGB(45, 156, 255),
	On = Color3.fromRGB(46, 204, 113),
	Off = Color3.fromRGB(72, 67, 108),
	Text = Color3.fromRGB(242, 244, 255),
	Muted = Color3.fromRGB(165, 168, 205),
	Stroke = Color3.fromRGB(92, 78, 168),
}

local FlyConfig = {
	Speed = 200,
	MinSpeed = 10,
	MaxSpeed = 500,
	AutoRestoreOnRespawn = true,
}

local MoveConfig = {
	RunSpeed = 16,
	JumpPower = 50,
}

--==================================================
-- CHARACTER / FLIGHT STATE
--==================================================
type SavedState = {
	PlatformStand: boolean,
	WalkSpeed: number,
	JumpPower: number,
}

local Character: Model? = nil
local Humanoid: Humanoid? = nil
local Root: BasePart? = nil

local DesiredFlying = false
local IsFlying = false
local FlyUp = false
local FlyDown = false

local PreviousState: SavedState? = nil
local FlyAttachment: Attachment? = nil
local FlyVelocity: LinearVelocity? = nil
local FlyOrientation: AlignOrientation? = nil
local FlyRenderConn: RBXScriptConnection? = nil
local DiedConn: RBXScriptConnection? = nil
local BindingCharacter = false

local syncFlyButtonUI: (() -> ())? = nil
local syncSpeedUI: ((number) -> ())? = nil

local function clearFlightObjects()
	if FlyRenderConn then
		FlyRenderConn:Disconnect()
		FlyRenderConn = nil
	end
	if FlyVelocity then
		FlyVelocity:Destroy()
		FlyVelocity = nil
	end
	if FlyOrientation then
		FlyOrientation:Destroy()
		FlyOrientation = nil
	end
	if FlyAttachment then
		FlyAttachment:Destroy()
		FlyAttachment = nil
	end
end

local function restoreCharacterState()
	local hum = Humanoid
	local saved = PreviousState
	if hum and hum.Parent and hum.Health > 0 and saved then
		hum.PlatformStand = saved.PlatformStand
		hum.WalkSpeed = saved.WalkSpeed
		if hum.UseJumpPower then
			hum.JumpPower = saved.JumpPower
		end
	end
	PreviousState = nil
end

local function StopFlight(keepDesired: boolean?)
	if not keepDesired then DesiredFlying = false end
	IsFlying = false
	FlyUp = false
	FlyDown = false

	clearFlightObjects()
	restoreCharacterState()

	if Root and Root.Parent then
		Root.AssemblyLinearVelocity = Vector3.zero
		Root.AssemblyAngularVelocity = Vector3.zero
	end

	if syncFlyButtonUI then syncFlyButtonUI() end
end

local function StartFlight()
	if not isActive() then return end
	DesiredFlying = true

	if IsFlying then return end

	local hum = Humanoid
	local root = Root
	if not hum or hum.Health <= 0 or not root or not root.Parent then
		if syncFlyButtonUI then syncFlyButtonUI() end
		return
	end

	clearFlightObjects()

	if not PreviousState then
		PreviousState = {
			PlatformStand = hum.PlatformStand,
			WalkSpeed = hum.WalkSpeed,
			JumpPower = hum.JumpPower,
		}
	end

	IsFlying = true

	local attachment = Instance.new("Attachment")
	attachment.Name = "LocDzFlyAttachment"
	attachment.Parent = root
	FlyAttachment = attachment

	local velocity = Instance.new("LinearVelocity")
	velocity.Name = "LocDzFlyVelocity"
	velocity.Attachment0 = attachment
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	velocity.MaxForce = math.huge
	velocity.VectorVelocity = Vector3.zero
	velocity.Parent = root
	FlyVelocity = velocity

	local orientation = Instance.new("AlignOrientation")
	orientation.Name = "LocDzFlyOrientation"
	orientation.Attachment0 = attachment
	orientation.Mode = Enum.OrientationAlignmentMode.OneAttachment
	orientation.MaxTorque = math.huge
	orientation.Responsiveness = 18
	orientation.Parent = root
	FlyOrientation = orientation

	FlyRenderConn = RunService.RenderStepped:Connect(function()
		if not isActive() or not IsFlying then
			StopFlight(false)
			return
		end

		local currentHum = Humanoid
		local currentRoot = Root
		if not currentHum or currentHum.Health <= 0 or not currentRoot or not currentRoot.Parent then
			StopFlight(true)
			return
		end

		local camera = workspace.CurrentCamera
		if not camera then return end

		local look = camera.CFrame.LookVector
		local right = camera.CFrame.RightVector

		local flatLook = Vector3.new(look.X, 0, look.Z)
		if flatLook.Magnitude > 0.001 then
			flatLook = flatLook.Unit
		else
			flatLook = Vector3.new(0, 0, -1)
		end

		local flatRight = Vector3.new(right.X, 0, right.Z)
		if flatRight.Magnitude > 0.001 then
			flatRight = flatRight.Unit
		else
			flatRight = Vector3.new(1, 0, 0)
		end

		local move = currentHum.MoveDirection
		local forwardAmount = move:Dot(flatLook)
		local sideAmount = move:Dot(flatRight)
		local verticalAmount = (if FlyUp then 1 else 0) - (if FlyDown then 1 else 0)

		local direction = (look * forwardAmount)
			+ (flatRight * sideAmount)
			+ Vector3.new(0, verticalAmount, 0)

		if direction.Magnitude > 1 then direction = direction.Unit end

		if FlyVelocity then
			FlyVelocity.VectorVelocity = direction * FlyConfig.Speed
		end
		if FlyOrientation then
			FlyOrientation.CFrame = CFrame.lookAt(Vector3.zero, flatLook)
		end
	end)

	if syncFlyButtonUI then syncFlyButtonUI() end
end

local function SetFlySpeed(value: any)
	local numberValue = tonumber(value)
	if not numberValue or numberValue ~= numberValue
		or numberValue == math.huge or numberValue == -math.huge then
		if syncSpeedUI then syncSpeedUI(FlyConfig.Speed) end
		return
	end

	FlyConfig.Speed = math.clamp(
		math.floor(numberValue + 0.5),
		FlyConfig.MinSpeed,
		FlyConfig.MaxSpeed
	)
	if syncSpeedUI then syncSpeedUI(FlyConfig.Speed) end
end

local function applyMoveStats()
	local hum = Humanoid
	if hum and hum.Parent and hum.Health > 0 then
		hum.WalkSpeed = MoveConfig.RunSpeed
		if hum.UseJumpPower then hum.JumpPower = MoveConfig.JumpPower end
	end
end

local function BindCharacter(character: Model)
	if BindingCharacter or not isActive() then return end
	BindingCharacter = true

	if DiedConn then
		DiedConn:Disconnect()
		DiedConn = nil
	end

	Character = character
	local hum = character:WaitForChild("Humanoid") :: Humanoid
	local root = character:WaitForChild("HumanoidRootPart") :: BasePart

	if not isActive() or Player.Character ~= character then
		BindingCharacter = false
		return
	end

	Humanoid = hum
	Root = root
	applyMoveStats()

	DiedConn = hum.Died:Connect(function()
		StopFlight(true)
	end)

	BindingCharacter = false

	if DesiredFlying and FlyConfig.AutoRestoreOnRespawn then
		task.defer(function()
			if isActive() and DesiredFlying and Player.Character == character then
				StartFlight()
			end
		end)
	end
end

if Player.Character then
	task.spawn(function()
		if Player.Character and isActive() then
			BindCharacter(Player.Character)
		end
	end)
end

track(Player.CharacterAdded:Connect(function(character)
	if not isActive() then return end
	StopFlight(true)
	BindCharacter(character)
end))

--==================================================
-- GUI ROOT / AURA AVATAR
--==================================================
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "LocDzHubGui"
ScreenGui.ResetOnSpawn = false
ScreenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
ScreenGui.Parent = PlayerGui

local AvatarBtn = Instance.new("TextButton")
AvatarBtn.Name = "LocDzHubAvatar"
AvatarBtn.Size = UDim2.fromOffset(54, 54)
AvatarBtn.Position = UDim2.fromOffset(18, 120)
AvatarBtn.BackgroundColor3 = Color3.fromRGB(12, 10, 25)
AvatarBtn.BorderSizePixel = 0
AvatarBtn.Text = "L"
AvatarBtn.TextColor3 = Color3.new(1, 1, 1)
AvatarBtn.Font = Enum.Font.GothamBlack
AvatarBtn.TextSize = 38
AvatarBtn.AutoButtonColor = false
AvatarBtn.Parent = ScreenGui
Instance.new("UICorner", AvatarBtn).CornerRadius = UDim.new(1, 0)

local avatarStroke = Instance.new("UIStroke")
avatarStroke.Color = Theme.Purple
avatarStroke.Thickness = 3
avatarStroke.Parent = AvatarBtn

local auraGradient = Instance.new("UIGradient")
auraGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(130, 60, 255)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(40, 170, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 60, 255)),
})
auraGradient.Parent = avatarStroke

local textGradient = Instance.new("UIGradient")
textGradient.Color = auraGradient.Color
textGradient.Parent = AvatarBtn

--==================================================
-- MAIN MENU
--==================================================
local MainFrame = Instance.new("Frame")
MainFrame.Name = "LocDzMainMenu"
MainFrame.Size = UDim2.fromOffset(310, 320)
MainFrame.Position = UDim2.fromOffset(84, 120)
MainFrame.BackgroundColor3 = Theme.Background
MainFrame.BorderSizePixel = 0
MainFrame.Visible = true
MainFrame.Parent = ScreenGui
Instance.new("UICorner", MainFrame).CornerRadius = UDim.new(0, 12)

local sizeConstraint = Instance.new("UISizeConstraint")
sizeConstraint.MinSize = Vector2.new(250, 220)
sizeConstraint.MaxSize = Vector2.new(360, 420)
sizeConstraint.Parent = MainFrame

local mainStroke = Instance.new("UIStroke")
mainStroke.Color = Theme.Stroke
mainStroke.Thickness = 1.5
mainStroke.Parent = MainFrame

local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, 38)
Header.BackgroundColor3 = Theme.Surface
Header.BorderSizePixel = 0
Header.Parent = MainFrame
Instance.new("UICorner", Header).CornerRadius = UDim.new(0, 12)

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -46, 1, 0)
Title.Position = UDim2.fromOffset(12, 0)
Title.BackgroundTransparency = 1
Title.Text = "LOC DZ HUB"
Title.TextColor3 = Theme.Text
Title.Font = Enum.Font.GothamBlack
Title.TextSize = 14
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.Parent = Header

local CloseBtn = Instance.new("TextButton")
CloseBtn.Size = UDim2.fromOffset(30, 26)
CloseBtn.Position = UDim2.new(1, -36, 0.5, -13)
CloseBtn.BackgroundColor3 = Theme.Card
CloseBtn.Text = "×"
CloseBtn.TextColor3 = Theme.Text
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.TextSize = 16
CloseBtn.Parent = Header
Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(0, 6)

local function clampGui(target: GuiObject)
	local camera = workspace.CurrentCamera
	if not camera then return end

	local viewport = camera.ViewportSize
	local size = target.AbsoluteSize
	local x = math.clamp(target.AbsolutePosition.X, 6, math.max(6, viewport.X - size.X - 6))
	local y = math.clamp(target.AbsolutePosition.Y, 6, math.max(6, viewport.Y - size.Y - 6))
	target.Position = UDim2.fromOffset(math.floor(x + 0.5), math.floor(y + 0.5))
end

local function isPointer(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.MouseButton1
		or input.UserInputType == Enum.UserInputType.Touch
end

local function makeDraggable(handle: GuiObject, target: GuiObject, onTap: (() -> ())?)
	local dragging = false
	local dragInput: InputObject? = nil
	local startPointer = Vector2.zero
	local startTarget = Vector2.zero
	local moved = false

	track(handle.InputBegan:Connect(function(input)
		if not isActive() or not isPointer(input) or dragInput then return end
		dragging = true
		dragInput = input
		startPointer = Vector2.new(input.Position.X, input.Position.Y)
		startTarget = target.AbsolutePosition
		moved = false
	end))

	track(UIS.InputChanged:Connect(function(input)
		if not dragging or not dragInput then return end

		local matching = (
			dragInput.UserInputType == Enum.UserInputType.MouseButton1
			and input.UserInputType == Enum.UserInputType.MouseMovement
		) or input == dragInput

		if not matching then return end

		local current = Vector2.new(input.Position.X, input.Position.Y)
		local delta = current - startPointer
		if delta.Magnitude > 10 then moved = true end

		target.Position = UDim2.fromOffset(startTarget.X + delta.X, startTarget.Y + delta.Y)
		clampGui(target)
	end))

	track(UIS.InputEnded:Connect(function(input)
		if input ~= dragInput then return end
		local wasMoved = moved
		dragging = false
		dragInput = nil
		clampGui(target)
		if not wasMoved and onTap then onTap() end
	end))
end

makeDraggable(AvatarBtn, AvatarBtn, function()
	MainFrame.Visible = not MainFrame.Visible
	if MainFrame.Visible then clampGui(MainFrame) end
end)
makeDraggable(Header, MainFrame)

local function syncViewport()
	local camera = workspace.CurrentCamera
	if not camera then return end
	local viewport = camera.ViewportSize
	local width = math.clamp(viewport.X - 96, 250, 340)
	local height = math.clamp(viewport.Y - 48, 220, 360)
	MainFrame.Size = UDim2.fromOffset(width, height)
	clampGui(AvatarBtn)
	clampGui(MainFrame)
end

local function bindCamera(camera: Camera)
	track(camera:GetPropertyChangedSignal("ViewportSize"):Connect(syncViewport))
	syncViewport()
end

if workspace.CurrentCamera then bindCamera(workspace.CurrentCamera) end
track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
	local camera = workspace.CurrentCamera
	if camera then bindCamera(camera) end
end))
task.defer(syncViewport)

--==================================================
-- SCROLL CONTENT
--==================================================
local Body = Instance.new("ScrollingFrame")
Body.Size = UDim2.new(1, -16, 1, -48)
Body.Position = UDim2.fromOffset(8, 44)
Body.BackgroundTransparency = 1
Body.BorderSizePixel = 0
Body.ScrollBarThickness = 4
Body.CanvasSize = UDim2.fromOffset(0, 0)
Body.Parent = MainFrame

local layout = Instance.new("UIListLayout")
layout.Padding = UDim.new(0, 8)
layout.Parent = Body

track(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
	Body.CanvasSize = UDim2.fromOffset(0, layout.AbsoluteContentSize.Y + 8)
end))

local function makeStatRow(labelText: string, defaultValue: number, callback: (number) -> ())
	local card = Instance.new("Frame")
	card.Size = UDim2.new(1, -6, 0, 44)
	card.BackgroundColor3 = Theme.Card
	card.BorderSizePixel = 0
	card.Parent = Body
	Instance.new("UICorner", card).CornerRadius = UDim.new(0, 8)

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(0.55, -8, 1, 0)
	label.Position = UDim2.fromOffset(8, 0)
	label.BackgroundTransparency = 1
	label.Text = labelText
	label.TextColor3 = Theme.Text
	label.Font = Enum.Font.GothamBold
	label.TextSize = 12
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Parent = card

	local box = Instance.new("TextBox")
	box.Size = UDim2.fromOffset(84, 28)
	box.Position = UDim2.new(1, -92, 0.5, -14)
	box.BackgroundColor3 = Theme.Surface
	box.Text = tostring(defaultValue)
	box.TextColor3 = Theme.Text
	box.Font = Enum.Font.GothamBold
	box.TextSize = 12
	box.ClearTextOnFocus = false
	box.Parent = card
	Instance.new("UICorner", box).CornerRadius = UDim.new(0, 6)

	track(box.FocusLost:Connect(function()
		local value = tonumber(box.Text)
		if value and value == value and value > 0 and value < 1000 then
			local rounded = math.floor(value + 0.5)
			callback(rounded)
			box.Text = tostring(rounded)
		else
			box.Text = tostring(defaultValue)
		end
	end))
end

makeStatRow("Run Speed", MoveConfig.RunSpeed, function(value)
	MoveConfig.RunSpeed = value
	applyMoveStats()
end)

makeStatRow("Jump Power", MoveConfig.JumpPower, function(value)
	MoveConfig.JumpPower = value
	applyMoveStats()
end)

--==================================================
-- FLIGHT CARD / TOGGLE
--==================================================
local FlyCard = Instance.new("Frame")
FlyCard.Size = UDim2.new(1, -6, 0, 156)
FlyCard.BackgroundColor3 = Theme.Card
FlyCard.BorderSizePixel = 0
FlyCard.Parent = Body
Instance.new("UICorner", FlyCard).CornerRadius = UDim.new(0, 8)

local flyStroke = Instance.new("UIStroke")
flyStroke.Color = Theme.Blue
flyStroke.Thickness = 1
flyStroke.Parent = FlyCard

local FlyToggle = Instance.new("TextButton")
FlyToggle.Size = UDim2.new(1, -16, 0, 34)
FlyToggle.Position = UDim2.fromOffset(8, 8)
FlyToggle.BackgroundColor3 = Theme.Off
FlyToggle.Text = "FLY: OFF"
FlyToggle.TextColor3 = Theme.Text
FlyToggle.Font = Enum.Font.GothamBold
FlyToggle.TextSize = 13
FlyToggle.Parent = FlyCard
Instance.new("UICorner", FlyToggle).CornerRadius = UDim.new(0, 7)

syncFlyButtonUI = function()
	if DesiredFlying or IsFlying then
		FlyToggle.BackgroundColor3 = Theme.On
		FlyToggle.Text = if IsFlying then "FLY: ON" else "FLY: ON (WAIT)"
	else
		FlyToggle.BackgroundColor3 = Theme.Off
		FlyToggle.Text = "FLY: OFF"
	end
end

track(FlyToggle.MouseButton1Click:Connect(function()
	if DesiredFlying or IsFlying then
		StopFlight(false)
	else
		StartFlight()
	end
end))

local SpeedLabel = Instance.new("TextLabel")
SpeedLabel.Size = UDim2.new(1, -108, 0, 20)
SpeedLabel.Position = UDim2.fromOffset(8, 48)
SpeedLabel.BackgroundTransparency = 1
SpeedLabel.Text = "Fly Speed (10-500)"
SpeedLabel.TextColor3 = Theme.Muted
SpeedLabel.Font = Enum.Font.GothamBold
SpeedLabel.TextSize = 11
SpeedLabel.TextXAlignment = Enum.TextXAlignment.Left
SpeedLabel.Parent = FlyCard

local SpeedBox = Instance.new("TextBox")
SpeedBox.Size = UDim2.fromOffset(84, 26)
SpeedBox.Position = UDim2.new(1, -92, 0, 45)
SpeedBox.BackgroundColor3 = Theme.Surface
SpeedBox.Text = tostring(FlyConfig.Speed)
SpeedBox.TextColor3 = Theme.Text
SpeedBox.Font = Enum.Font.GothamBold
SpeedBox.TextSize = 12
SpeedBox.ClearTextOnFocus = false
SpeedBox.Parent = FlyCard
Instance.new("UICorner", SpeedBox).CornerRadius = UDim.new(0, 6)

local SliderTrack = Instance.new("Frame")
SliderTrack.Size = UDim2.new(1, -16, 0, 12)
SliderTrack.Position = UDim2.fromOffset(8, 80)
SliderTrack.BackgroundColor3 = Theme.Surface
SliderTrack.Parent = FlyCard
Instance.new("UICorner", SliderTrack).CornerRadius = UDim.new(1, 0)

local SliderFill = Instance.new("Frame")
SliderFill.Size = UDim2.fromScale(
	(FlyConfig.Speed - FlyConfig.MinSpeed) / (FlyConfig.MaxSpeed - FlyConfig.MinSpeed),
	1
)
SliderFill.BackgroundColor3 = Theme.Purple
SliderFill.Parent = SliderTrack
Instance.new("UICorner", SliderFill).CornerRadius = UDim.new(1, 0)

syncSpeedUI = function(value: number)
	local ratio = math.clamp(
		(value - FlyConfig.MinSpeed) / (FlyConfig.MaxSpeed - FlyConfig.MinSpeed),
		0, 1
	)
	SliderFill.Size = UDim2.fromScale(ratio, 1)
	SpeedBox.Text = tostring(math.floor(value + 0.5))
end

track(SpeedBox.FocusLost:Connect(function()
	SetFlySpeed(SpeedBox.Text)
end))

local sliderInput: InputObject? = nil

local function updateSlider(x: number)
	local relative = math.clamp(
		(x - SliderTrack.AbsolutePosition.X) / math.max(1, SliderTrack.AbsoluteSize.X),
		0, 1
	)
	SetFlySpeed(FlyConfig.MinSpeed + relative * (FlyConfig.MaxSpeed - FlyConfig.MinSpeed))
end

track(SliderTrack.InputBegan:Connect(function(input)
	if sliderInput == nil and isPointer(input) then
		sliderInput = input
		updateSlider(input.Position.X)
	end
end))

track(UIS.InputChanged:Connect(function(input)
	if not sliderInput then return end
	local matching = (
		sliderInput.UserInputType == Enum.UserInputType.MouseButton1
		and input.UserInputType == Enum.UserInputType.MouseMovement
	) or input == sliderInput
	if matching then updateSlider(input.Position.X) end
end))

track(UIS.InputEnded:Connect(function(input)
	if input == sliderInput then sliderInput = nil end
end))

--==================================================
-- UP / DOWN HOLD BUTTONS
--==================================================
local UpBtn = Instance.new("TextButton")
UpBtn.Size = UDim2.new(0.5, -12, 0, 38)
UpBtn.Position = UDim2.fromOffset(8, 106)
UpBtn.BackgroundColor3 = Theme.Blue
UpBtn.Text = "▲"
UpBtn.TextColor3 = Theme.Text
UpBtn.Font = Enum.Font.GothamBold
UpBtn.TextSize = 16
UpBtn.Parent = FlyCard
Instance.new("UICorner", UpBtn).CornerRadius = UDim.new(0, 7)

local DownBtn = Instance.new("TextButton")
DownBtn.Size = UDim2.new(0.5, -12, 0, 38)
DownBtn.Position = UDim2.new(0.5, 4, 0, 106)
DownBtn.BackgroundColor3 = Theme.Purple
DownBtn.Text = "▼"
DownBtn.TextColor3 = Theme.Text
DownBtn.Font = Enum.Font.GothamBold
DownBtn.TextSize = 16
DownBtn.Parent = FlyCard
Instance.new("UICorner", DownBtn).CornerRadius = UDim.new(0, 7)

local function bindHoldButton(btn: TextButton, setter: (boolean) -> ())
	local activeInput: InputObject? = nil

	track(btn.InputBegan:Connect(function(input)
		if activeInput == nil and isPointer(input) then
			activeInput = input
			setter(true)
		end
	end))

	track(UIS.InputEnded:Connect(function(input)
		if input == activeInput then
			activeInput = nil
			setter(false)
		end
	end))

	-- InputCancelled không tồn tại; WindowFocusReleased dùng để nhả nút an toàn.
	track(UIS.WindowFocusReleased:Connect(function()
		activeInput = nil
		setter(false)
	end))
end

bindHoldButton(UpBtn, function(state) FlyUp = state end)
bindHoldButton(DownBtn, function(state) FlyDown = state end)

--==================================================
-- CLOSE / CLEANUP
--==================================================
local function cleanup()
	if not isActive() then return end
	script:SetAttribute(SESSION_ATTR, "DESTROYED")

	StopFlight(false)

	if DiedConn then
		DiedConn:Disconnect()
		DiedConn = nil
	end

	disconnectAll()
	ScreenGui:Destroy()
end

track(CloseBtn.MouseButton1Click:Connect(cleanup))
