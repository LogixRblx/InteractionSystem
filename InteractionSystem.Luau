-- InteractionService
-- Central service that manages player interactions such as doors and windows

local InteractionService = {}
InteractionService.__index = InteractionService

-- Creates a new instance and caches required Roblox services
function InteractionService.new()
	local self = setmetatable({}, InteractionService)

	self.CollectionService = game:GetService("CollectionService")
	self.TweenService = game:GetService("TweenService")
	self.Debris = game:GetService("Debris")

	self.SoundService = require(
		game.ServerScriptService.Services.SoundService.SoundService
	)

	self.DoorTag = "DoorPrompt"
	self.WindowTag = "WindowPrompt"

	return self
end

-- Normalizes a rotation angle to the range -180° to 180°
-- Used to ensure doors rotate using the shortest path
function InteractionService:Normalize(angle: number): number
	angle = angle % 360
	if angle > 180 then
		angle -= 360
	end
	return angle
end

-- Calculates the nearest target angle relative to the current rotation
-- Prevents doors from spinning the long way around
function InteractionService:GetNearestAngle(current: number, target: number): number
	current = self:Normalize(current)
	target = self:Normalize(target)

	local diff = target - current

	if diff > 180 then
		diff -= 360
	elseif diff < -180 then
		diff += 360
	end

	return current + diff
end

-- Enables or disables collision for a single BasePart
function InteractionService:SetCollision(part: BasePart, state: boolean)
	part.CanCollide = state
end

-- Enables or disables collision for all door-related parts
function InteractionService:DoorCollision(door: Part, state: boolean)
	for _, child in door.Parent:GetDescendants() do
		if (child:IsA("Part") or child:IsA("UnionOperation"))
			and child.Name ~= "Frame" then
			self:SetCollision(child, state)
		end
	end
end

-- Determines which side of the door the player is on
-- Used to decide door opening direction
function InteractionService:GetPlayerSide(door: Part, player: Player): number
	local character = player.Character
	if not character then
		return 1
	end

	local root = character:FindFirstChild("HumanoidRootPart")
	if not root then
		return 1
	end

	local doorRight = door.CFrame.RightVector
	local toPlayer = (root.Position - door.Position).Unit
	local dot = doorRight:Dot(toPlayer)

	return dot > 0 and 1 or -1
end

-- Initializes all doors using ProximityPrompts and TweenService
function InteractionService:InitDoors()
	for _, prompt in self.CollectionService:GetTagged(self.DoorTag) do
		if not prompt:IsA("ProximityPrompt") then
			continue
		end

		local door: Part = prompt.Parent

		door:SetAttribute("Open", false)
		door:SetAttribute("IsAnimating", false)
		door:SetAttribute("InitialY", self:Normalize(door.Orientation.Y))

		prompt.Triggered:Connect(function(player)
			if door:GetAttribute("IsAnimating") or door:GetAttribute("Broken") then
				return
			end

			local character = player.Character or player.CharacterAdded:Wait()
			local root = character:FindFirstChild("HumanoidRootPart")

			local velocity = root and root.AssemblyLinearVelocity.Magnitude or 0
			local tweenTime = velocity >= 16 and 0.15 or 0.45

			door:SetAttribute("IsAnimating", true)
			self:DoorCollision(door, false)

			local currentY = self:Normalize(door.Orientation.Y)
			local goalY

			if door:GetAttribute("Open") then
				goalY = self:GetNearestAngle(currentY, door:GetAttribute("InitialY"))
				door:SetAttribute("Open", false)

				self.SoundService.PlaySound(
					door,
					"rbxassetid://97815052298600",
					0.45,
					25,
					10
				)
			else
				local side = self:GetPlayerSide(door, player)
				goalY = self:GetNearestAngle(currentY, currentY + (90 * side))
				door:SetAttribute("Open", true)

				self.SoundService.PlaySound(
					door,
					"rbxassetid://133418299262270",
					0.45,
					25,
					10
				)

				if tweenTime == 0.15 then
					self.SoundService.PlaySound(
						door,
						"rbxassetid://101918377855172",
						0.5,
						25,
						10
					)
				end
			end

			local tween = self.TweenService:Create(
				door,
				TweenInfo.new(
					tweenTime,
					Enum.EasingStyle.Quad,
					Enum.EasingDirection.Out
				),
				{
					Orientation = Vector3.new(
						door.Orientation.X,
						goalY,
						door.Orientation.Z
					)
				}
			)

			prompt.Enabled = false
			tween:Play()

			tween.Completed:Connect(function()
				prompt.Enabled = true
				door:SetAttribute("IsAnimating", false)
				self:DoorCollision(door, true)
			end)
		end)
	end
end

-- Enables or disables collision for all parts in a model
function InteractionService:Collision(model: Model, state: boolean)
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") or part:IsA("MeshPart") then
			part.CanCollide = state
		end
	end
end

-- Returns a random object from a folder
-- Used for spawning glass shards
function InteractionService:GetRandomObj(folder: Folder)
	local children = folder:GetChildren()
	return children[math.random(1, #children)]
end

-- Spawns and launches physical glass shards using physics
function InteractionService:GlassShards(pivot: BasePart, amount: number)
	for _ = 1, amount do
		local shard = self:GetRandomObj(script.Parent.Storage)
		if not shard then
			continue
		end

		local clone = shard:Clone()
		clone.Parent = workspace
		clone.Anchored = false
		clone.CanCollide = true
		clone.CollisionGroup = "NoPlayerCollide"

		clone.Size *= Vector3.new(
			math.random(25, 150) / 100,
			math.random(25, 150) / 100,
			math.random(25, 150) / 100
		)

		clone.CFrame =
			pivot.CFrame
			* CFrame.new(math.random(), math.random(), math.random())
			* CFrame.Angles(
				math.rad(math.random(0, 360)),
				math.rad(math.random(0, 360)),
				math.rad(math.random(0, 360))
			)

		local bv = Instance.new("BodyVelocity")
		bv.MaxForce = Vector3.new(1, 1, 1) * math.huge
		bv.Velocity = pivot.CFrame.LookVector * math.random(40, 70)
		bv.Parent = clone

		self.Debris:AddItem(bv, math.random(0.15, 0.35))
		self.Debris:AddItem(clone, 6)
	end
end

-- Initializes vaultable windows with animations and physics
function InteractionService:InitWindows()
	for _, prompt in self.CollectionService:GetTagged(self.WindowTag) do
		if not prompt:IsA("ProximityPrompt") then
			continue
		end

		prompt:SetAttribute("Broken", false)
		local model = prompt.Parent.Parent.Parent

		prompt.Triggered:Connect(function(player)
			prompt.Enabled = false

			local character = player.Character or player.CharacterAdded:Wait()
			local humanoid = character:FindFirstChildOfClass("Humanoid")

			if not humanoid or humanoid.FloorMaterial == Enum.Material.Air then
				prompt.Enabled = true
				return
			end

			humanoid:UnequipTools()
			character:SetAttribute("Mobility", false)
			humanoid.AutoRotate = false

			local anim = humanoid.Animator:LoadAnimation(
				game.ReplicatedStorage.Services.Shared.WindowService.VaultAnim
			)
			anim:Play()

			local root = character.PrimaryPart
			local velocity = root and root.AssemblyLinearVelocity.Magnitude or 0

			if not prompt:GetAttribute("Broken") then
				prompt:SetAttribute("Broken", true)

				if humanoid.Health > 15 then
					humanoid.Health -= 5
				end

				model.BrokenGlass.Transparency = 0.65
				prompt.Parent.Parent.Transparency = 1

				self:GlassShards(model.PivotPart, math.random(25, 40))
			else
				self:GlassShards(model.PivotPart, math.random(8, 18))
			end

			character:PivotTo(model.PivotPart.CFrame)
			self:Collision(model, false)

			local bv = Instance.new("BodyVelocity")
			bv.MaxForce = Vector3.new(1, 0.25, 1) * math.huge
			bv.Velocity = root.CFrame.LookVector * (velocity >= 16 and 18 or 9.5)
			bv.Parent = root

			self.Debris:AddItem(bv, velocity >= 16 and 0.38 or 0.55)
			anim:AdjustSpeed(velocity >= 16 and 2 or 1)

			self.SoundService.PlaySound(
				prompt.Parent.Parent,
				"rbxassetid://6737582037",
				0.5,
				30,
				10
			)

			task.wait(velocity >= 16 and 0.38 or 0.9)

			character:SetAttribute("Mobility", true)
			self:Collision(model, true)
			humanoid.AutoRotate = true

			task.wait(0.5)
			prompt.Enabled = true
		end)
	end
end

-- Public initialization entry point
function InteractionService:Init()
	self:InitDoors()
	self:InitWindows()
end

return InteractionService
