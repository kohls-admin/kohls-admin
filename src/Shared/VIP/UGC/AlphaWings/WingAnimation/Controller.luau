--!strict
-- Procedural wing motion. No keyframes, animation assets, tweens, or changes to the scaled bind pose.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local GuiService = game:GetService("GuiService")

local function isFxReduced(): boolean
	if GuiService.ReducedMotionEnabled then
		return true
	end
	local localPlayer = Players.LocalPlayer
	return localPlayer ~= nil
		and (if localPlayer:GetAttribute("_KA_NoFX") or localPlayer:GetAttribute("KAH_NoFx") then true else false)
end

export type Mode = "auto" | "idle" | "flight"
export type Options = { mode: Mode?, seed: number? }

type Binding = {
	bone: Bone,
	side: number,
	weight: number,
	tipWeight: number,
	lag: number,
	flap: Vector3,
	sweep: Vector3,
	pitch: Vector3?,
	initial: CFrame,
}

local WingAnimation = {}
local owners: { [BasePart]: () -> () } = {}
local TAU = math.pi * 2
local IDENTITY = CFrame.identity
local STRETCH_RISE, STRETCH_HOLD, STRETCH_RELEASE = 1.2, 0.7, 2.8
local STRETCH_DURATION = STRETCH_RISE + STRETCH_HOLD + STRETCH_RELEASE
local TAKEOFF_RISE, TAKEOFF_HOLD, TAKEOFF_RELEASE = 0.24, 0.1, 0.5

local function smooth(value: number): number
	local t = math.clamp(value, 0, 1)
	return t * t * (3 - 2 * t)
end

local function numberAttribute(instance: Instance, name: string, default: number, low: number, high: number): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" and value == value then math.clamp(value, low, high) else default
end

local function axisAttribute(instance: Instance, name: string, default: Vector3): Vector3
	local value = instance:GetAttribute(name)
	return if typeof(value) == "Vector3"
			and value.Magnitude > 0
			and value.Magnitude < math.huge
		then value.Unit
		else default
end

local function humanoidOf(rig: Instance): Humanoid?
	local parent = rig.Parent
	while parent do
		local humanoid = parent:FindFirstChildOfClass("Humanoid")
		if humanoid then
			return humanoid
		end
		parent = parent.Parent
	end
	return nil
end

function WingAnimation.new(rig: BasePart, options: Options?)
	if owners[rig] then
		owners[rig]()
	end
	local mode: Mode = if options and options.mode then options.mode else "auto"
	local random = if options and options.seed then Random.new(options.seed) else Random.new()
	local idleAmplitude = numberAttribute(rig, "WingIdleAmplitude", 3, 0, 20)
	local restSweep = numberAttribute(rig, "WingRestSweep", -14, -45, 45)
	local restPitch = numberAttribute(rig, "WingRestPitch", -10, -45, 45)
	local flapAmplitude = numberAttribute(rig, "WingFlapAmplitude", 32, 0, 80)
	local flapFrequency = numberAttribute(rig, "WingFlapFrequency", 1.1, 0.1, 4)
	local sweepAmplitude = numberAttribute(rig, "WingSweepAmplitude", 34, 0, 70)
	local flightPitch = numberAttribute(rig, "WingFlightPitch", -62, -80, 80)
	local glideSweep = numberAttribute(rig, "WingGlideSweep", -26, -60, 20)
	local glidePitch = numberAttribute(rig, "WingGlidePitch", -68, -80, 80)
	local twitchAmplitude = numberAttribute(rig, "WingTwitchAmplitude", 3.5, 0, 25)
	local stretchAmplitude = numberAttribute(rig, "WingStretchAmplitude", 32, 0, 70)
	local jumpAmplitude = numberAttribute(rig, "WingJumpAmplitude", 32, 0, 70)
	local stretchInterval = numberAttribute(rig, "WingStretchInterval", 50, 5, 180)
	local twitchInterval = numberAttribute(rig, "WingTwitchInterval", 20, 1, 120)
	local flapAxis = axisAttribute(rig, "WingFlapAxis", Vector3.zAxis)
	local sweepAxis = axisAttribute(rig, "WingSweepAxis", Vector3.yAxis)
	local pitchAxis = axisAttribute(rig, "WingPitchAxis", Vector3.xAxis)
	local bindings: { Binding } = {}
	local tips: { [number]: boolean } = {}
	local dirty, destroyed = true, false
	local connections: { RBXScriptConnection } = {}
	local humanoid = humanoidOf(rig)
	local nextHumanoidCheck = 0
	local age, phase, flight, glide, rate = 0, random:NextNumber(0, TAU), 0, 0, flapFrequency
	local idlePhase = random:NextNumber(0, TAU)
	local wasFlying, groundedFor, takeoffAge = false, 1, math.huge
	local twitchStart, twitchSide = -10, 1
	local twitchTipOnly = false
	local nextTwitch = random:NextNumber(twitchInterval * 0.7, twitchInterval * 1.3)
	local stretchStart = -10
	local nextStretch = random:NextNumber(stretchInterval * 0.8, stretchInterval * 1.2)

	local function bind()
		local previous: { [Bone]: CFrame } = {}
		for _, binding in bindings do
			previous[binding.bone] = binding.initial
		end
		table.clear(bindings)
		table.clear(tips)
		local marked = false
		for _, child in rig:GetDescendants() do
			if child:IsA("Bone") and (child:GetAttribute("WingSide") == -1 or child:GetAttribute("WingSide") == 1) then
				marked = true
				break
			end
		end
		local function visit(parent: Instance, inheritedSide: number?, depth: number)
			for _, child in parent:GetChildren() do
				local side, nextDepth = inheritedSide, depth
				if child:IsA("Bone") then
					local explicit = child:GetAttribute("WingSide")
					if explicit == -1 or explicit == 1 then
						side, nextDepth = explicit :: number, 0
					elseif not side and not marked then
						local x = rig.CFrame:PointToObjectSpace(child.WorldPosition).X
						if math.abs(x) > 0.05 then
							side, nextDepth = math.sign(x), 0
						end
					end
					if side then
						-- Convert mesh-space axes to this bone's rest orientation, including rotated armatures.
						local function localAxis(axis: Vector3): Vector3
							return (child.WorldCFrame:VectorToObjectSpace(rig.CFrame:VectorToWorldSpace(axis)))
						end
						local strength = numberAttribute(child, "WingWeight", 1, 0, 3)
						local tip = child:GetAttribute("WingTip")
						local isTip = tip == true
							or (tip == nil and nextDepth > 0 and child:FindFirstChildWhichIsA("Bone", true) == nil)
						if isTip and strength > 0 then
							tips[side] = true
						end
						table.insert(bindings, {
							bone = child,
							side = side,
							weight = strength / (nextDepth + 1) ^ 1.5,
							tipWeight = if isTip then strength else 0,
							lag = numberAttribute(child, "WingLag", math.min(nextDepth * 0.35, 1.35), 0, math.pi),
							flap = axisAttribute(child, "WingFlapAxis", localAxis(flapAxis)),
							sweep = axisAttribute(child, "WingSweepAxis", localAxis(sweepAxis)),
							pitch = if nextDepth == 0
								then axisAttribute(child, "WingPitchAxis", localAxis(pitchAxis))
								else nil,
							initial = previous[child] or child.Transform,
						})
						nextDepth += 1
					end
				end
				visit(child, side, nextDepth)
			end
		end
		visit(rig, nil, 0)
		dirty = false
	end

	local function destroy()
		if destroyed then
			return
		end
		destroyed = true
		for _, connection in connections do
			connection:Disconnect()
		end
		for _, binding in bindings do
			if binding.bone.Parent then
				binding.bone.Transform = binding.initial
			end
		end
		table.clear(bindings)
		if owners[rig] == destroy then
			owners[rig] = nil
		end
	end
	owners[rig] = destroy

	local function twitch(side: number?, tipOnly: boolean?)
		if destroyed then
			return
		end
		twitchStart = age
		twitchTipOnly = if tipOnly == nil then random:NextNumber() < 0.6 else tipOnly
		twitchSide = if side then (if side < 0 then -1 else 1) else (if random:NextNumber() < 0.5 then -1 else 1)
		nextTwitch = age + random:NextNumber(twitchInterval * 0.7, twitchInterval * 1.3)
	end

	local function stretch()
		if destroyed or stretchAmplitude == 0 or age - stretchStart < STRETCH_DURATION + 0.2 then
			return
		end
		stretchStart = age
		nextStretch = age + random:NextNumber(stretchInterval * 0.8, stretchInterval * 1.2)
	end

	-- One frame, `dt` seconds on (a spec steps it with `_test.update`).
	local function update(dt: number)
		if destroyed then
			return
		elseif rig.Parent == nil then
			destroy()
			return
		end
		if dirty then
			bind()
		end
		if isFxReduced() then
			for _, binding in bindings do
				binding.bone.Transform = binding.initial
			end
			return
		end
		age += dt
		if mode == "auto" and (not humanoid or not humanoid.Parent) and age >= nextHumanoidCheck then
			humanoid = humanoidOf(rig)
			nextHumanoidCheck = age + 1
		end
		local flying, velocity = mode == "flight", 0
		if mode == "auto" and humanoid then
			local root = humanoid.RootPart
			local state = humanoid:GetState()
			flying = root ~= nil
				and not root.Anchored
				and humanoid.Health > 0
				and humanoid.FloorMaterial == Enum.Material.Air
				and state ~= Enum.HumanoidStateType.Swimming
				and state ~= Enum.HumanoidStateType.Climbing
				and state ~= Enum.HumanoidStateType.Seated
			velocity = if root then root.AssemblyLinearVelocity.Y else 0
		end
		-- Raise the wings before the first power stroke, rather than entering a random flap phase.
		if flying and not wasFlying and groundedFor >= 0.1 and (mode == "flight" or velocity > 0) then
			takeoffAge, phase = 0, 0
		else
			takeoffAge += dt
		end
		groundedFor = if flying then 0 else groundedFor + dt
		wasFlying = flying
		local preparation = if takeoffAge < TAKEOFF_RISE
			then smooth(takeoffAge / TAKEOFF_RISE)
			elseif takeoffAge < TAKEOFF_RISE + TAKEOFF_HOLD then 1
			else 1 - smooth((takeoffAge - TAKEOFF_RISE - TAKEOFF_HOLD) / TAKEOFF_RELEASE)
		local blend = 1 - math.exp(-5.5 * dt)
		flight += ((if flying then 1 else 0) - flight) * blend
		local targetGlide = if flying
				and mode == "auto"
				and velocity < -8
			then math.clamp((-velocity - 8) / 36, 0, 1)
			else 0
		glide += (targetGlide - glide) * (1 - math.exp(-4.5 * dt))
		local targetRate = flapFrequency * (1 + math.clamp(velocity / 100, -0.35, 0.8))
		rate += (targetRate - rate) * blend
		if takeoffAge >= TAKEOFF_RISE + TAKEOFF_HOLD then
			phase = (phase + dt * TAU * rate) % TAU
		end
		local flapping = flight * (1 - preparation)
		local activeFlap = flapping * (1 - glide * 0.65)
		if stretchAmplitude > 0 and not flying and flight < 0.02 and age >= nextStretch and age - twitchStart > 1 then
			stretch()
		end
		if age >= nextTwitch and age - stretchStart > STRETCH_DURATION + 0.2 then
			twitch()
		end
		local enter = math.clamp(age / 0.45, 0, 1)
		enter = enter * enter * (3 - 2 * enter)
		for _, binding in bindings do
			local side, lag = binding.side, binding.lag
			local breathing = math.sin(age * 1.55 + idlePhase - lag)
			local drift = math.sin(age * 0.68 + idlePhase + side * 0.45 - lag) * 0.4
			local tipBreath = math.sin(age * 2.3 + idlePhase - lag * 1.3) * 0.6 * binding.tipWeight
			-- A short power stroke goes forward/down; the longer recovery lifts smoothly above rest.
			local cycle = ((phase - lag) % TAU) / TAU
			local stroke = if cycle < 0.42
				then (1 - math.cos(math.pi * cycle / 0.42)) / 2
				else (1 + math.cos(math.pi * (cycle - 0.42) / 0.58)) / 2
			local wave = 0.38 - 1.38 * stroke
			local p = math.clamp((age - twitchStart - lag * 0.07) / 0.8, 0, 1)
			local flick = if side == twitchSide then math.sin(math.pi * p) ^ 2 * math.sin(TAU * p) else 0
			local stretchTime = age - stretchStart - lag * 0.12
			local extension = if stretchTime < STRETCH_RISE
				then smooth(stretchTime / STRETCH_RISE)
				elseif stretchTime < STRETCH_RISE + STRETCH_HOLD then 1
				else 1 - smooth((stretchTime - STRETCH_RISE - STRETCH_HOLD) / STRETCH_RELEASE)
			extension *= 1 - flight
			local angle = idleAmplitude * (breathing + drift) * (1 - flight * 0.8)
				+ tipBreath * (1 - flight * 0.5)
				+ flapAmplitude * wave * activeFlap
				+ 14 * glide * flapping
				+ jumpAmplitude * preparation
				+ stretchAmplitude * extension
			local sweep = restSweep * (1 - flapping)
				+ (sweepAmplitude * (stroke - 0.35) * (1 - glide * 0.65) + glideSweep * glide) * flapping
				+ drift * idleAmplitude * (1 - flight * 0.5)
				- 6 * (extension + preparation)
			local weight = math.rad(binding.weight * side)
			local twitchWeight = if twitchTipOnly and tips[twitchSide] then binding.tipWeight else binding.weight
			local twitchAngle = math.rad(twitchAmplitude * flick * twitchWeight * side * (1 - flight * 0.75))
			local pose = CFrame.fromAxisAngle(binding.flap, angle * weight + twitchAngle)
				* CFrame.fromAxisAngle(binding.sweep, sweep * weight)
			-- Pitch the feather fan gently back at rest and further back during flight and glide.
			if binding.pitch then
				local targetPitch = restPitch * (1 - flapping)
					+ (flightPitch * (1 - glide) + glidePitch * glide) * flapping
				pose *= CFrame.fromAxisAngle(binding.pitch, math.rad(targetPitch * binding.weight))
			end
			-- Own Transform after Animator runs; never animate CFrame (the scaled bind pose).
			binding.bone.Transform = binding.initial * IDENTITY:Lerp(pose, enter)
		end
	end
	local lastTime = os.clock()
	table.insert(
		connections,
		RunService.PreSimulation:Connect(function()
			local now = os.clock()
			update(math.min(now - lastTime, 0.1))
			lastTime = now
		end)
	)
	local function changed(child: Instance)
		if child:IsA("Bone") then
			dirty = true
		end
	end
	table.insert(connections, rig.DescendantAdded:Connect(changed))
	table.insert(
		connections,
		rig.DescendantRemoving:Connect(function(child)
			for _, binding in bindings do
				if binding.bone == child then
					binding.bone.Transform = binding.initial
					break
				end
			end
			changed(child)
		end)
	)
	table.insert(connections, rig.Destroying:Connect(destroy))

	return {
		setMode = function(value: Mode)
			mode = value
		end,
		twitch = twitch,
		stretch = stretch,
		Destroy = destroy,
		_test = { update = update },
	}
end

return WingAnimation
