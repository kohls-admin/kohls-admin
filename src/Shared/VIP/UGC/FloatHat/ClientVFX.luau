--!strict
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = script.Parent.Parent.Parent.Parent
local UtilFolder = Shared:WaitForChild("Util")
local Color = require(UtilFolder:WaitForChild("Color"))

local Common = require(script.Parent.Parent:WaitForChild("Common"))
local Themes = require(script.Parent:WaitForChild("Themes"))

type AnimationStyle = Themes.AnimationStyle
type ThemeKey = Themes.ThemeKey
type ThemeProfile = Themes.ThemeProfile

local THEME_PROFILES = Themes.THEME_PROFILES
local hclToRGB = Color.hclToRGB

local LOD_LIGHT_FADE_START = 55
local LOD_LIGHT_FADE_END = 75
local LOD_EFFECT_CULL_DIST = 125
local LOD_LIGHT_FADE_START_SQ = LOD_LIGHT_FADE_START * LOD_LIGHT_FADE_START
local LOD_LIGHT_FADE_END_SQ = LOD_LIGHT_FADE_END * LOD_LIGHT_FADE_END
local LOD_EFFECT_CULL_DIST_SQ = LOD_EFFECT_CULL_DIST * LOD_EFFECT_CULL_DIST
local LOD_LIGHT_FADE_SPAN = LOD_LIGHT_FADE_END - LOD_LIGHT_FADE_START
local VFX_UPDATE_INTERVAL = 0.05 -- 20 Hz VFX shimmer while mesh motion stays 60+ Hz
local TAU = math.pi * 2

type BeamEntry = {
	beam: Beam,
	baseW0: number,
	baseW1: number,
	baseCurve0: number,
	baseCurve1: number,
	baseBright: number,
	phase: number,
	isFracture: boolean?,
}

type VeilTopEntry = {
	att: Attachment,
	basePos: Vector3,
}

type EffectRig = {
	handle: BasePart,
	style: AnimationStyle,
	theme: ThemeKey,
	profile: ThemeProfile,
	beams: { BeamEntry },
	veilTops: { VeilTopEntry },
	emitter: ParticleEmitter?,
	baseRate: number,
	baseEmitterBright: number,
	light: PointLight?,
	baseLightBright: number,
	baseLightRange: number,
	instances: { Instance },
	enabled: boolean,
	culled: boolean,
	lastGlitchCycle: number,
	lastSynergyTier: number,
	lastLift: number,
	wasInGlitch: boolean,
}

type SynergyRig = {
	root: BasePart,
	theme: ThemeKey,
	profile: ThemeProfile,
	beams: { BeamEntry },
	instances: { Instance },
	enabled: boolean,
}

type Shown = {
	handle: BasePart?,
	joint: Instance?,
	jointIsWeld: boolean?,
	origin: CFrame?,
	fire: Fire?,
	style: AnimationStyle?,
	theme: ThemeKey?,
	float: boolean,
	spin: boolean,
	fireRainbow: boolean,
	rig: EffectRig?,
	orbitBonus: number,
	attrConn: RBXScriptConnection?,
}

type WearerState = {
	model: Model,
	root: BasePart?,
	moveAlpha: number,
	airAlpha: number,
	lightLod: number,
	culled: boolean,
	synergyCount: number,
	synergyTheme: ThemeKey?,
	frameId: number,
	attrConn: RBXScriptConnection?,
}

local ClientVFX = {}

function ClientVFX.start(tag: string)
	local shown: { [Accessory]: Shown } = {}
	local wearers: { [Model]: WearerState } = {}
	local synergyRigs: { [Model]: SynergyRig } = {}
	local heartbeatConn: RBXScriptConnection? = nil
	local lastFrameTime = time()
	local lastVfxTime = -1
	local vfxDirty = true
	local frameCounter = 0

	local function computeFxDisabled(): boolean
		return Common.isFxReduced(Players.LocalPlayer)
	end
	local fxDisabled = computeFxDisabled()

	local function makeColorSequence(profile: ThemeProfile): ColorSequence
		if profile.sheenColor then
			return ColorSequence.new({
				ColorSequenceKeypoint.new(0, profile.color),
				ColorSequenceKeypoint.new(0.4, profile.sheenColor),
				ColorSequenceKeypoint.new(0.62, profile.color),
				ColorSequenceKeypoint.new(1, profile.secondary),
			})
		end
		return ColorSequence.new({
			ColorSequenceKeypoint.new(0, profile.color),
			ColorSequenceKeypoint.new(0.55, profile.secondary),
			ColorSequenceKeypoint.new(1, profile.secondary),
		})
	end

	local function makeBeamTransparency(profile: ThemeProfile, peakAlpha: number): NumberSequence
		local peak = if profile.lightEmission <= 0.15 then math.clamp(peakAlpha * 0.62, 0.16, 0.48) else peakAlpha
		return NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.2, peak),
			NumberSequenceKeypoint.new(0.78, math.min(1, peak + 0.2)),
			NumberSequenceKeypoint.new(1, 1),
		})
	end

	-- Right-handed Attachment basis for FaceCamera = false Beams:
	-- local +X = curve tangent (CurveSize0/1), local +Y (SecondaryAxis) = ribbon width, local +Z = ribbon face normal (X x Y).
	local function beamAttachmentCFrame(pos: Vector3, tangent: Vector3, widthDir: Vector3): CFrame
		local xAxis = tangent.Unit
		local yAxis = widthDir.Unit
		local zAxis = xAxis:Cross(yAxis)
		if zAxis.Magnitude < 1e-4 then
			zAxis = Vector3.zAxis
		else
			zAxis = zAxis.Unit
		end
		yAxis = zAxis:Cross(xAxis).Unit
		return CFrame.fromMatrix(pos, xAxis, yAxis, zAxis)
	end

	local function makeAttachment(parent: BasePart, name: string, cf: CFrame, bucket: { Instance }): Attachment
		local att = Instance.new("Attachment")
		att.Name = name
		att.CFrame = cf
		att.Parent = parent
		table.insert(bucket, att)
		return att
	end

	local function makeBeam(
		parent: Instance,
		name: string,
		a0: Attachment,
		a1: Attachment,
		profile: ThemeProfile,
		w0: number,
		w1: number,
		curve0: number,
		curve1: number,
		peakAlpha: number,
		texSpeed: number,
		segments: number,
		faceCamera: boolean?
	): Beam
		local beam = Instance.new("Beam")
		beam.Name = name
		beam.Attachment0 = a0
		beam.Attachment1 = a1
		beam.Color = makeColorSequence(profile)
		beam.Transparency = makeBeamTransparency(profile, peakAlpha)
		beam.LightEmission = profile.lightEmission
		beam.LightInfluence = profile.lightInfluence
		beam.Brightness = profile.brightness
		beam.Width0 = w0 * profile.ribbonWidthMult
		beam.Width1 = w1 * profile.ribbonWidthMult
		beam.CurveSize0 = curve0
		beam.CurveSize1 = curve1
		beam.Segments = segments
		beam.FaceCamera = faceCamera == true
		beam.Texture = profile.beamTexture
		beam.TextureMode = Enum.TextureMode.Wrap
		beam.TextureLength = 2.4
		beam.TextureSpeed = texSpeed
		beam.Enabled = not fxDisabled
		beam.Parent = parent
		return beam
	end

	local function configureEmitter(handle: BasePart, style: AnimationStyle, profile: ThemeProfile): ParticleEmitter
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = "_KUGCVFXEmitter"
		emitter.Texture = profile.particleTexture
		emitter.Color = makeColorSequence(profile)
		emitter.LightEmission = profile.lightEmission
		emitter.LightInfluence = profile.lightInfluence
		emitter.Brightness = profile.brightness
		emitter.LockedToPart = false
		emitter.Enabled = not fxDisabled

		local behavior = profile.behavior
		if behavior == "ink" then
			emitter.Orientation = Enum.ParticleOrientation.FacingCamera
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.18, 0.22),
				NumberSequenceKeypoint.new(0.75, 0.45),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.15),
				NumberSequenceKeypoint.new(0.4, 0.72, 0.18),
				NumberSequenceKeypoint.new(1, 1.15),
			})
			emitter.Rotation = NumberRange.new(0, 360)
			emitter.RotSpeed = NumberRange.new(-45, 45)
			emitter.Drag = 2.4
			emitter.Acceleration = Vector3.new(0, 0.65, 0)
			emitter.Lifetime = NumberRange.new(0.95, 1.55)
			emitter.Speed = NumberRange.new(0.4, 1.15)
			emitter.Rate = if style == "mantle" then 4 elseif style == "sigil" then 6 else 7
			if style == "sigil" then
				emitter.Shape = Enum.ParticleEmitterShape.Disc
				emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
				emitter.EmissionDirection = Enum.NormalId.Top
				emitter.SpreadAngle = Vector2.new(20, 20)
			else
				emitter.Shape = Enum.ParticleEmitterShape.Box
				emitter.SpreadAngle = Vector2.new(180, 180)
			end
		elseif behavior == "void" then
			emitter.Orientation = Enum.ParticleOrientation.FacingCamera
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.18, 0.18),
				NumberSequenceKeypoint.new(0.78, 0.42),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1.05, 0.2),
				NumberSequenceKeypoint.new(0.6, 0.48),
				NumberSequenceKeypoint.new(1, 0.08),
			})
			emitter.Shape = Enum.ParticleEmitterShape.Sphere
			emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
			emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward
			emitter.Rotation = NumberRange.new(0, 360)
			emitter.RotSpeed = NumberRange.new(-125, 125)
			emitter.Speed = NumberRange.new(1.8, 3.1)
			emitter.Drag = 1.4
			emitter.Lifetime = NumberRange.new(0.7, 1.25)
			emitter.Rate = if style == "mantle" then 6 else 10
		elseif behavior == "rift" then
			emitter.Orientation = Enum.ParticleOrientation.VelocityParallel
			emitter.Squash = NumberSequence.new(-1.45)
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.08),
				NumberSequenceKeypoint.new(0.65, 0.28),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.2, 0.05),
				NumberSequenceKeypoint.new(0.45, 0.14),
				NumberSequenceKeypoint.new(1, 0),
			})
			emitter.Shape = Enum.ParticleEmitterShape.Sphere
			emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
			emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
			emitter.Speed = NumberRange.new(2.5, 5.0)
			emitter.Drag = 4.2
			emitter.Lifetime = NumberRange.new(0.32, 0.58)
			emitter.Rate = 8
		elseif behavior == "buoyant" then
			emitter.Orientation = Enum.ParticleOrientation.VelocityParallel
			emitter.Squash = NumberSequence.new(-0.9)
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.18, 0.12),
				NumberSequenceKeypoint.new(0.75, 0.4),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.06),
				NumberSequenceKeypoint.new(0.3, 0.16, 0.04),
				NumberSequenceKeypoint.new(1, 0),
			})
			emitter.EmissionDirection = Enum.NormalId.Top
			emitter.Speed = NumberRange.new(0.75, 1.8)
			emitter.Acceleration = Vector3.new(0, 2.2, 0)
			emitter.Drag = 1.4
			emitter.Lifetime = NumberRange.new(0.75, 1.35)
			if style == "sigil" then
				emitter.Shape = Enum.ParticleEmitterShape.Disc
				emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
				emitter.SpreadAngle = Vector2.new(18, 18)
				emitter.Rate = 7
			else
				emitter.Shape = Enum.ParticleEmitterShape.Box
				emitter.SpreadAngle = Vector2.new(45, 45)
				emitter.Rate = if style == "mantle" then 4 else 7
			end
		elseif behavior == "glint" then
			emitter.Orientation = Enum.ParticleOrientation.VelocityParallel
			emitter.Squash = NumberSequence.new(-1.45)
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.2, 0.1),
				NumberSequenceKeypoint.new(0.6, 0.45),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.04),
				NumberSequenceKeypoint.new(0.25, 0.13, 0.03),
				NumberSequenceKeypoint.new(1, 0),
			})
			emitter.Shape = if style == "sigil"
				then Enum.ParticleEmitterShape.Disc
				else Enum.ParticleEmitterShape.Sphere
			emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
			emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
			emitter.Speed = NumberRange.new(1.8, 3.4)
			emitter.Drag = 3.8
			emitter.Lifetime = NumberRange.new(0.28, 0.55)
			emitter.Rate = if style == "mantle" then 3 else 5
		else
			emitter.Orientation = Enum.ParticleOrientation.VelocityParallel
			emitter.Squash = NumberSequence.new(-1.15)
			emitter.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.2, 0.2),
				NumberSequenceKeypoint.new(0.75, 0.52),
				NumberSequenceKeypoint.new(1, 1),
			})
			emitter.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.05),
				NumberSequenceKeypoint.new(0.3, 0.18, 0.05),
				NumberSequenceKeypoint.new(1, 0),
			})
			if style == "sigil" then
				emitter.Shape = Enum.ParticleEmitterShape.Disc
				emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
				emitter.EmissionDirection = Enum.NormalId.Top
				emitter.Speed = NumberRange.new(1.4, 2.5)
				emitter.SpreadAngle = Vector2.new(16, 16)
				emitter.Acceleration = Vector3.new(0, 0.8, 0)
				emitter.Rate = 6
			else
				emitter.Shape = Enum.ParticleEmitterShape.Sphere
				emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
				emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
				emitter.Speed = NumberRange.new(1.1, 2.3)
				emitter.Drag = 2.2
				emitter.Rate = if style == "mantle" then 4 else 7
			end
			emitter.Lifetime = NumberRange.new(0.55, 1.05)
		end

		emitter.Parent = handle
		return emitter
	end

	local function buildEffectRig(accessory: Accessory, handle: BasePart, style: AnimationStyle): EffectRig
		local theme: ThemeKey = Themes.resolveTheme(accessory, style)
		local profile = THEME_PROFILES[theme] or THEME_PROFILES.chrome
		local instances: { Instance } = {}
		local beams: { BeamEntry } = {}
		local veilTops: { VeilTopEntry } = {}

		local folder = Instance.new("Folder")
		folder.Name = "_KUGCVFX"
		folder.Parent = handle
		table.insert(instances, folder)

		local size = handle.Size
		local light: PointLight? = nil
		local baseLightBright = 0
		local baseLightRange = 0
		if
			profile.lightRange > 0
			and profile.lightBrightness > 0
			and (style == "sigil" or style == "starburst" or style == "shattered")
		then
			local coreAtt = makeAttachment(handle, "_KVFXCore", CFrame.identity, instances)
			local pl = Instance.new("PointLight")
			pl.Name = "_KUGCLight"
			pl.Color = profile.lightColor
			pl.Range = profile.lightRange
			pl.Brightness = if style == "starburst" then profile.lightBrightness * 0.9 else profile.lightBrightness
			pl.Shadows = false
			pl.Enabled = not fxDisabled
			pl.Parent = coreAtt
			table.insert(instances, pl)
			light = pl
			baseLightBright = pl.Brightness
			baseLightRange = pl.Range
		end

		if style == "sigil" then
			local radius = math.clamp(math.max(size.X, size.Z) * 0.45, 1.4, 2.6)
			local veilHeight = 2.15
			for i = 0, 3 do
				local angle = i * (math.pi * 0.5)
				local ca, sa = math.cos(angle), math.sin(angle)
				local botPos = Vector3.new(ca * radius, 0.04, sa * radius)
				local topPos = Vector3.new(ca * (radius * 0.82), veilHeight, sa * (radius * 0.82))
				local rimTangent = Vector3.new(-sa, 0, ca)
				local a0 = makeAttachment(
					handle,
					`_KVFXVeil{i}Bot`,
					beamAttachmentCFrame(botPos, Vector3.yAxis, rimTangent),
					instances
				)
				local a1 = makeAttachment(
					handle,
					`_KVFXVeil{i}Top`,
					beamAttachmentCFrame(topPos, Vector3.yAxis, rimTangent),
					instances
				)
				table.insert(veilTops, { att = a1, basePos = topPos })
				local b = makeBeam(folder, `_KVFXVeil{i}`, a0, a1, profile, 0.24, 0.05, 0.42, -0.32, 0.48, 0.65, 5)
				table.insert(beams, {
					beam = b,
					baseW0 = b.Width0,
					baseW1 = b.Width1,
					baseCurve0 = 0.42,
					baseCurve1 = -0.32,
					baseBright = b.Brightness,
					phase = i * 1.1,
				})
			end
		elseif style == "mantle" then
			local halfX = math.clamp(size.X * 0.45, 2.0, 3.8)
			local mainAngle = math.rad(74)
			local mc, ms = math.cos(mainAngle), math.sin(mainAngle)
			local mainCurve = halfX * 1.36
			local leftArch = makeAttachment(
				handle,
				"_KVFXArchL",
				beamAttachmentCFrame(
					Vector3.new(-halfX * 0.94, 0.14, 0.04),
					Vector3.new(mc, ms, 0),
					Vector3.new(-ms, mc, 0)
				),
				instances
			)
			local rightArch = makeAttachment(
				handle,
				"_KVFXArchR",
				beamAttachmentCFrame(
					Vector3.new(halfX * 0.94, 0.14, 0.04),
					Vector3.new(mc, -ms, 0),
					Vector3.new(ms, mc, 0)
				),
				instances
			)
			local arch = makeBeam(
				folder,
				"_KVFXShoulderArch",
				leftArch,
				rightArch,
				profile,
				0.2,
				0.2,
				mainCurve,
				mainCurve,
				0.34,
				0.45,
				18,
				true
			)
			table.insert(beams, {
				beam = arch,
				baseW0 = arch.Width0,
				baseW1 = arch.Width1,
				baseCurve0 = mainCurve,
				baseCurve1 = mainCurve,
				baseBright = arch.Brightness,
				phase = 0,
			})
		elseif style == "starburst" then
			local rayLen = math.clamp(math.max(size.X, size.Y) * 0.48, 2.8, 4.8)
			for i = 0, 5 do
				local angle = i * (math.pi / 3) + math.pi / 6
				local ca, sa = math.cos(angle), math.sin(angle)
				local tangent = Vector3.new(ca, sa, 0)
				local widthDir = Vector3.new(-sa, ca, 0)
				local a0 = makeAttachment(
					handle,
					`_KVFXRay{i}In`,
					beamAttachmentCFrame(Vector3.new(ca * 0.65, sa * 0.65, 0.65), tangent, widthDir),
					instances
				)
				local a1 = makeAttachment(
					handle,
					`_KVFXRay{i}Out`,
					beamAttachmentCFrame(Vector3.new(ca * rayLen, sa * rayLen, 0.65), tangent, widthDir),
					instances
				)
				local b = makeBeam(folder, `_KVFXRay{i}`, a0, a1, profile, 0.34, 0.02, 0, 0, 0.48, 0.45, 4)
				table.insert(beams, {
					beam = b,
					baseW0 = b.Width0,
					baseW1 = b.Width1,
					baseCurve0 = 0,
					baseCurve1 = 0,
					baseBright = b.Brightness,
					phase = i * 0.85,
				})
			end
		elseif style == "shattered" then
			local rx = math.clamp(size.X * 0.44, 1.4, 2.2)
			local ry = math.clamp(size.Y * 0.3, 1.3, 2.4)
			local rz = math.clamp(size.Z * 0.44, 0.9, 1.6)
			local arcPairs: { { Vector3 } } = {
				{ Vector3.new(-rx, ry * 0.85, rz * 0.5), Vector3.new(rx, -ry * 0.55, -rz * 0.6) },
				{ Vector3.new(rx * 0.9, ry * 0.5, -rz * 0.7), Vector3.new(-rx * 0.85, -ry * 0.8, rz * 0.65) },
				{ Vector3.new(0, ry, rz * 0.8), Vector3.new(0, -ry * 0.9, -rz * 0.8) },
			}
			for i, pair in arcPairs do
				local p0: Vector3 = pair[1]
				local p1: Vector3 = pair[2]
				local chord: Vector3 = (p1 - p0).Unit
				local n0 = Vector3.new(p0.X, 0, p0.Z)
				if n0.Magnitude < 0.01 then
					n0 = Vector3.zAxis
				end
				local w0 = chord:Cross(n0)
				if w0.Magnitude < 0.01 then
					w0 = Vector3.xAxis
				else
					w0 = w0.Unit
				end
				local n1 = Vector3.new(p1.X, 0, p1.Z)
				if n1.Magnitude < 0.01 then
					n1 = Vector3.zAxis
				end
				local w1 = chord:Cross(n1)
				if w1.Magnitude < 0.01 then
					w1 = w0
				else
					w1 = w1.Unit
					if w1:Dot(w0) < 0 then
						w1 = -w1
					end
				end
				local a0 = makeAttachment(handle, `_KVFXArc{i}A`, beamAttachmentCFrame(p0, chord, w0), instances)
				local a1 = makeAttachment(handle, `_KVFXArc{i}B`, beamAttachmentCFrame(p1, chord, w1), instances)
				local c0 = if i % 2 == 0 then 0.85 else -0.85
				local c1 = -c0
				local b = makeBeam(folder, `_KVFXFractureArc{i}`, a0, a1, profile, 0.2, 0.1, c0, c1, 0.18, 1.4, 6)
				table.insert(beams, {
					beam = b,
					baseW0 = b.Width0,
					baseW1 = b.Width1,
					baseCurve0 = c0,
					baseCurve1 = c1,
					baseBright = b.Brightness,
					phase = i * 1.7,
					isFracture = true,
				})
			end
		end

		local emitter = configureEmitter(handle, style, profile)
		table.insert(instances, emitter)

		local rig: EffectRig = {
			handle = handle,
			style = style,
			theme = theme,
			profile = profile,
			beams = beams,
			veilTops = veilTops,
			emitter = emitter,
			baseRate = emitter.Rate,
			baseEmitterBright = emitter.Brightness,
			light = light,
			baseLightBright = baseLightBright,
			baseLightRange = baseLightRange,
			instances = instances,
			enabled = not fxDisabled,
			culled = false,
			lastGlitchCycle = -1,
			lastSynergyTier = -1,
			lastLift = 0,
			wasInGlitch = false,
		}
		return rig
	end

	local function setRigEnabled(rig: EffectRig, enabled: boolean)
		if rig.enabled == enabled then
			return
		end
		rig.enabled = enabled
		for _, b in rig.beams do
			b.beam.Enabled = enabled
		end
		if rig.emitter then
			rig.emitter.Enabled = enabled
		end
		if rig.light then
			rig.light.Enabled = enabled
		end
	end

	local function destroyRig(rig: EffectRig?)
		if not rig then
			return
		end
		for _, inst in rig.instances do
			if inst.Parent then
				inst:Destroy()
			end
		end
		table.clear(rig.instances)
	end

	local function destroySynergyRig(character: Model)
		local sRig = synergyRigs[character]
		if not sRig then
			return
		end
		for _, inst in sRig.instances do
			if inst.Parent then
				inst:Destroy()
			end
		end
		table.clear(sRig.instances)
		synergyRigs[character] = nil
	end

	local function ensureSynergyRig(character: Model, root: BasePart, theme: ThemeKey): SynergyRig
		local existing = synergyRigs[character]
		if existing and existing.root == root and existing.theme == theme then
			return existing
		end
		destroySynergyRig(character)

		local profile = THEME_PROFILES[theme] or THEME_PROFILES.chrome
		local instances: { Instance } = {}
		local beams: { BeamEntry } = {}

		local folder = Instance.new("Folder")
		folder.Name = "_KSetSynergyRig"
		folder.Parent = root
		table.insert(instances, folder)

		for sideIdx, sign in { -1, 1 } do
			local widthDir = Vector3.new(sign * 0.35, 0, 1).Unit
			local a0 = makeAttachment(
				root,
				`_KSynBot{sideIdx}`,
				beamAttachmentCFrame(Vector3.new(sign * 1.65, -2.5, 0.18), Vector3.yAxis, widthDir),
				instances
			)
			local a1 = makeAttachment(
				root,
				`_KSynTop{sideIdx}`,
				beamAttachmentCFrame(Vector3.new(sign * 1.45, 2.4, -0.25), Vector3.yAxis, widthDir),
				instances
			)
			local c0 = sign * 0.9
			local c1 = -sign * 0.8
			local b = makeBeam(folder, `_KSynRibbon{sideIdx}`, a0, a1, profile, 0.22, 0.06, c0, c1, 0.44, 0.85, 8)
			table.insert(beams, {
				beam = b,
				baseW0 = b.Width0,
				baseW1 = b.Width1,
				baseCurve0 = c0,
				baseCurve1 = c1,
				baseBright = b.Brightness,
				phase = sideIdx * math.pi,
			})
		end

		local created: SynergyRig = {
			root = root,
			theme = theme,
			profile = profile,
			beams = beams,
			instances = instances,
			enabled = not fxDisabled,
		}
		synergyRigs[character] = created
		return created
	end

	local function refreshAccessoryCache(accessory: Accessory, state: Shown)
		local rawStyle = accessory:GetAttribute("_KAnimatedStyle")
		local style: AnimationStyle? = if rawStyle == "starburst"
				or rawStyle == "shattered"
				or rawStyle == "mantle"
				or rawStyle == "sigil"
			then rawStyle :: AnimationStyle
			else nil
		state.style = style
		state.theme = if style then Themes.resolveTheme(accessory, style) else nil
		state.float = accessory:GetAttribute("_KFloat") == true
		state.spin = accessory:GetAttribute("_KSpin") == true
		state.fireRainbow = accessory:GetAttribute("_KFireRainbow") == true
		vfxDirty = true
	end

	local function readWearerSynergy(wearer: WearerState)
		local model = wearer.model
		local rawCount = model:GetAttribute("_KSetSynergyCount")
		wearer.synergyCount = if type(rawCount) == "number" then rawCount else 0
		local rawTheme = model:GetAttribute("_KSetSynergy")
		wearer.synergyTheme = if type(rawTheme) == "string" and THEME_PROFILES[rawTheme]
			then rawTheme :: ThemeKey
			else nil
		vfxDirty = true
	end

	local function cleanupWearer(model: Model)
		local wearer = wearers[model]
		if wearer then
			if wearer.attrConn then
				wearer.attrConn:Disconnect()
				wearer.attrConn = nil
			end
			wearers[model] = nil
		end
		destroySynergyRig(model)
	end

	local function getWearer(model: Model, camX: number?, camY: number?, camZ: number?): WearerState
		local wearer = wearers[model]
		if not wearer then
			local created: WearerState = {
				model = model,
				root = nil,
				moveAlpha = 0,
				airAlpha = 0,
				lightLod = 1,
				culled = false,
				synergyCount = 0,
				synergyTheme = nil,
				frameId = -1,
				attrConn = nil,
			}
			readWearerSynergy(created)
			created.attrConn = model.AttributeChanged:Connect(function(attrName)
				if attrName == "_KSetSynergyCount" or attrName == "_KSetSynergy" then
					readWearerSynergy(created)
				end
			end)
			wearers[model] = created
			wearer = created
		end

		if wearer.frameId == frameCounter then
			return wearer
		end
		wearer.frameId = frameCounter

		local root = wearer.root
		if not root or root.Parent ~= model then
			local rootInst = model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart
			root = if rootInst and rootInst:IsA("BasePart") then rootInst else nil
			wearer.root = root
		end

		if root then
			local vel = root.AssemblyLinearVelocity
			local vx, vy, vz = vel.X, vel.Y, vel.Z
			local horizSq = vx * vx + vz * vz
			wearer.moveAlpha = if horizSq > 4 then math.clamp((math.sqrt(horizSq) - 2) / 18, 0, 1) else 0
			local absY = if vy < 0 then -vy else vy
			wearer.airAlpha = if absY > 6 then math.clamp((absY - 6) / 24, 0, 1) else 0

			if camX and camY and camZ then
				local pos = root.Position
				local dx, dy, dz = pos.X - camX, pos.Y - camY, pos.Z - camZ
				local distSq = dx * dx + dy * dy + dz * dz
				if distSq > LOD_EFFECT_CULL_DIST_SQ then
					wearer.culled = true
					wearer.lightLod = 0
				elseif distSq <= LOD_LIGHT_FADE_START_SQ then
					wearer.culled = false
					wearer.lightLod = 1
				elseif distSq >= LOD_LIGHT_FADE_END_SQ then
					wearer.culled = false
					wearer.lightLod = 0
				else
					wearer.culled = false
					wearer.lightLod =
						math.clamp(1 - (math.sqrt(distSq) - LOD_LIGHT_FADE_START) / LOD_LIGHT_FADE_SPAN, 0, 1)
				end
			else
				wearer.culled = false
				wearer.lightLod = 1
			end
		else
			wearer.moveAlpha = 0
			wearer.airAlpha = 0
			wearer.culled = false
			wearer.lightLod = 1
		end

		return wearer
	end

	local ensureHeartbeat: () -> ()

	local function stopHeartbeat()
		if heartbeatConn then
			heartbeatConn:Disconnect()
			heartbeatConn = nil
		end
	end

	local function cleanupAllWearers()
		local models = {}
		for model in wearers do
			table.insert(models, model)
		end
		for _, model in models do
			cleanupWearer(model)
		end
		for character in synergyRigs do
			destroySynergyRig(character)
		end
	end

	local function stopHeartbeatIfEmpty()
		if next(shown) == nil then
			cleanupAllWearers()
		end
		if heartbeatConn and (fxDisabled or next(shown) == nil) then
			stopHeartbeat()
		end
	end

	local function syncNoFxState()
		local nextDisabled = computeFxDisabled()
		if nextDisabled == fxDisabled then
			return
		end
		fxDisabled = nextDisabled
		if fxDisabled then
			stopHeartbeat()
			for _, state in shown do
				Common.restoreAccessoryJoint(state)
				if state.rig then
					setRigEnabled(state.rig, false)
				end
			end
			cleanupAllWearers()
		else
			vfxDirty = true
			lastVfxTime = -1
			for _, state in shown do
				if state.rig and not state.rig.culled then
					setRigEnabled(state.rig, true)
				end
			end
			ensureHeartbeat()
		end
	end

	GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(syncNoFxState)
	if Players.LocalPlayer then
		Players.LocalPlayer:GetAttributeChangedSignal("_KA_NoFX"):Connect(syncNoFxState)
		Players.LocalPlayer:GetAttributeChangedSignal("KAH_NoFx"):Connect(syncNoFxState)
	end

	ensureHeartbeat = function()
		if heartbeatConn or fxDisabled or next(shown) == nil then
			return
		end
		lastFrameTime = time()
		heartbeatConn = RunService.Heartbeat:Connect(function()
			if fxDisabled or next(shown) == nil then
				stopHeartbeat()
				return
			end

			frameCounter += 1
			local t = time()
			local dt = math.clamp(t - lastFrameTime, 0, 0.1)
			lastFrameTime = t

			local runVfx = vfxDirty or (t - lastVfxTime) >= VFX_UPDATE_INTERVAL
			if runVfx then
				lastVfxTime = t
				vfxDirty = false
			end

			local camera = workspace.CurrentCamera
			local camX: number?, camY: number?, camZ: number? = nil, nil, nil
			if camera then
				local camPos = camera.CFrame.Position
				camX, camY, camZ = camPos.X, camPos.Y, camPos.Z
			end

			local tpi = t % TAU
			local floatOffset = CFrame.new(0, math.sin(tpi) / 8, 0)
			local spinOffset = CFrame.Angles(0, tpi, 0)
			local bothOffset = floatOffset * spinOffset

			local synergyPulse = CFrame.new(0, math.sin(t * 1.55) * 0.08, 0)
			local floatSynOffset = floatOffset * synergyPulse
			local bothSynOffset = bothOffset * synergyPulse

			local starburstBase = CFrame.new(
				0,
				math.sin(t * 1.45) * 0.28 + math.sin(t * 2.9 + 0.6) * 0.06,
				math.sin(t * 1.15) * 0.16
			) * CFrame.Angles(math.sin(t * 0.9) * 0.045, 0, math.sin(t * 0.72) * 0.11)
			local starburstSynOffset = starburstBase * synergyPulse

			local glitchCycle = math.floor(t / 2.8)
			local glitchPhase = t % 2.8
			local inGlitch = glitchPhase < 0.16
			local glitchAmp = if inGlitch then math.sin(glitchPhase * 42) else 0
			local shatteredBaseY = math.sin(t * 1.6) * 0.26
			local shatteredBaseYaw = (t * 0.55) % TAU + glitchAmp * 0.07
			local shatteredPitch = math.sin(t * 1.25) * 0.08
			local shatteredRoll = math.cos(t * 0.95) * 0.08
			local shatteredBase = CFrame.new(glitchAmp * 0.08, shatteredBaseY, glitchAmp * 0.06)
				* CFrame.Angles(shatteredPitch, shatteredBaseYaw, shatteredRoll)
			local shatteredSynBase = shatteredBase * synergyPulse

			local mantleOffset = CFrame.new(0, math.sin(t * 1.55) * 0.22, 0)
				* CFrame.Angles(math.cos(t * 1.1) * 0.05, 0, math.sin(t * 0.85) * 0.075)
			local mantleSynOffset = mantleOffset * synergyPulse

			local sigilOffset = CFrame.new(0, math.sin(t * 1.8) * 0.06, 0) * CFrame.Angles(0, (t * 0.85) % TAU, 0)
			local sigilSynOffset = sigilOffset * synergyPulse

			local rainbowFireColor: Color3? = nil
			local prismSeq: ColorSequence? = nil
			local prismLightColor: Color3? = nil
			local function getPrismColors(): (ColorSequence, Color3)
				if not prismSeq or not prismLightColor then
					local h = (t / 7.5) % 1
					local c0 = hclToRGB(Vector3.new(h, 0.62, 0.98))
					local c1 = hclToRGB(Vector3.new((h + 0.16) % 1, 0.62, 0.98))
					local c2 = hclToRGB(Vector3.new((h + 0.34) % 1, 0.62, 0.98))
					prismSeq = ColorSequence.new({
						ColorSequenceKeypoint.new(0, c0),
						ColorSequenceKeypoint.new(0.5, c1),
						ColorSequenceKeypoint.new(1, c2),
					})
					prismLightColor = c0
				end
				return prismSeq :: ColorSequence, prismLightColor :: Color3
			end

			for accessory, state in shown do
				local parent = accessory.Parent
				if not parent then
					if state.attrConn then
						state.attrConn:Disconnect()
						state.attrConn = nil
					end
					destroyRig(state.rig)
					state.rig = nil
					shown[accessory] = nil
					continue
				end

				local cachedHandle = state.handle
				local handle: BasePart
				if cachedHandle and cachedHandle.Parent == accessory then
					handle = cachedHandle
				else
					local found = accessory:FindFirstChild("Handle")
					if not (found and found:IsA("BasePart")) then
						state.handle = nil
						continue
					end
					handle = found
					state.handle = found
				end

				local wearer: WearerState? = if parent:IsA("Model")
					then getWearer(parent :: Model, camX, camY, camZ)
					else nil
				local moveAlpha = if wearer then wearer.moveAlpha else 0
				local airAlpha = if wearer then wearer.airAlpha else 0
				local synergyCount = if wearer then wearer.synergyCount else 0
				local hasSynergy = synergyCount >= 2
				local culled = if wearer then wearer.culled else false

				local style = state.style

				-- 1. 60+ Hz mesh motion (skipped cleanly beyond LOD cull distance)
				if not culled then
					if style == "starburst" then
						if moveAlpha > 0.01 then
							local offset = (if hasSynergy then starburstSynOffset else starburstBase)
								* CFrame.Angles(moveAlpha * 0.14, 0, 0)
							Common.placeAccessory(state, handle, offset)
						else
							Common.placeAccessory(
								state,
								handle,
								if hasSynergy then starburstSynOffset else starburstBase
							)
						end
					elseif style == "shattered" then
						if airAlpha > 0.05 then
							state.orbitBonus = (state.orbitBonus + dt * airAlpha * 1.6) % TAU
						end
						if state.orbitBonus == 0 then
							Common.placeAccessory(state, handle, if hasSynergy then shatteredSynBase else shatteredBase)
						else
							local yaw = (shatteredBaseYaw + state.orbitBonus) % TAU
							local offset = CFrame.new(glitchAmp * 0.08, shatteredBaseY, glitchAmp * 0.06)
								* CFrame.Angles(shatteredPitch, yaw, shatteredRoll)
							Common.placeAccessory(state, handle, if hasSynergy then offset * synergyPulse else offset)
						end
					elseif style == "mantle" then
						Common.placeAccessory(state, handle, if hasSynergy then mantleSynOffset else mantleOffset)
					elseif style == "sigil" then
						if airAlpha > 0.05 then
							Common.placeAccessory(
								state,
								handle,
								(if hasSynergy then sigilSynOffset else sigilOffset) * CFrame.new(0, airAlpha * 0.12, 0)
							)
						else
							Common.placeAccessory(state, handle, if hasSynergy then sigilSynOffset else sigilOffset)
						end
					else
						if state.float and state.spin then
							Common.placeAccessory(state, handle, if hasSynergy then bothSynOffset else bothOffset)
						elseif state.float then
							Common.placeAccessory(state, handle, if hasSynergy then floatSynOffset else floatOffset)
						elseif state.spin then
							Common.placeAccessory(state, handle, spinOffset)
						end
					end
				end

				-- 2. Star Fire rainbow animation (20 Hz, cached Fire reference)
				if runVfx and state.fireRainbow and not culled then
					local fire = state.fire
					if not fire or fire.Parent ~= handle then
						local foundFire = handle:FindFirstChild("_KStarFire") or handle:FindFirstChildOfClass("Fire")
						fire = if foundFire and foundFire:IsA("Fire") then foundFire else nil
						state.fire = fire
					end
					if fire then
						if not rainbowFireColor then
							rainbowFireColor = hclToRGB(Vector3.new((t / 10) % 1, 0.4, 1))
						end
						fire.Color = Color3.new(0, 0, 0)
						fire.SecondaryColor = rainbowFireColor :: Color3
					end
				end

				-- 3. Bespoke client-side VFX rig (20 Hz modulation + instant glitch/LOD transitions)
				local activeStyle: AnimationStyle? = state.style
				if activeStyle ~= nil then
					local wantedTheme = state.theme or Themes.resolveTheme(accessory, activeStyle)
					local rig = state.rig
					if not rig or rig.handle ~= handle or rig.style ~= activeStyle or rig.theme ~= wantedTheme then
						destroyRig(rig)
						rig = buildEffectRig(accessory, handle, activeStyle)
						state.rig = rig
					end
					if rig then
						local glitchTransition = style == "shattered" and (inGlitch ~= rig.wasInGlitch)
						if culled then
							if not rig.culled then
								rig.culled = true
								setRigEnabled(rig, false)
							end
						elseif runVfx or rig.culled or glitchTransition then
							if rig.culled then
								rig.culled = false
								setRigEnabled(rig, true)
							end
							rig.wasInGlitch = inGlitch

							local synTier = if synergyCount >= 4 then 2 elseif hasSynergy then 1 else 0
							local synMult = if synTier == 2 then 1.32 elseif synTier == 1 then 1.18 else 1
							local slotPhase = if style == "sigil" then 0 elseif style == "mantle" then 1.1 else 1.8
							local wave = if hasSynergy then (0.94 + 0.14 * math.sin(t * 2.4 - slotPhase)) else 1
							local lightLod = if wearer then wearer.lightLod else 1

							if rig.profile.rainbow then
								local seq, lightCol = getPrismColors()
								for _, b in rig.beams do
									b.beam.Color = seq
								end
								if rig.emitter then
									rig.emitter.Color = seq
								end
								if rig.light then
									rig.light.Color = lightCol
								end
							end

							for _, b in rig.beams do
								if b.isFracture then
									if inGlitch then
										local snap = 1 + math.abs(glitchAmp) * 0.9
										b.beam.Width0 = b.baseW0 * synMult * 1.65
										b.beam.Width1 = b.baseW1 * synMult * 1.65
										b.beam.CurveSize0 = b.baseCurve0 * snap
										b.beam.CurveSize1 = b.baseCurve1 * snap
										b.beam.Brightness = b.baseBright * synMult * 2.1
									else
										local sway = 0.85 + 0.25 * math.sin(t * 2.1 + b.phase)
										b.beam.Width0 = b.baseW0 * synMult
										b.beam.Width1 = b.baseW1 * synMult
										b.beam.CurveSize0 = b.baseCurve0 * sway
										b.beam.CurveSize1 = b.baseCurve1 * sway
										b.beam.Brightness = b.baseBright * synMult * wave
									end
								else
									local breath = 0.88 + 0.16 * math.sin(t * 1.8 + b.phase)
									local boost = synMult * wave * (1 + moveAlpha * 0.22 + airAlpha * 0.18)
									b.beam.Width0 = b.baseW0 * breath * synMult
									b.beam.Width1 = b.baseW1 * breath * synMult
									b.beam.Brightness = b.baseBright * boost
								end
							end

							if #rig.veilTops > 0 then
								local lift = airAlpha * 0.75 + (if hasSynergy then 0.2 else 0)
								if math.abs(lift - rig.lastLift) > 0.015 then
									rig.lastLift = lift
									local liftVec = Vector3.new(0, lift, 0)
									for _, top in rig.veilTops do
										top.att.Position = top.basePos + liftVec
									end
								end
							end

							local synChanged = rig.lastSynergyTier ~= synTier
							if synChanged then
								rig.lastSynergyTier = synTier
								if rig.emitter then
									rig.emitter.Rate = rig.baseRate
										* (if synTier == 2 then 1.35 elseif synTier == 1 then 1.18 else 1)
								end
								if rig.light then
									rig.light.Range = rig.baseLightRange * (if synTier > 0 then 1.1 else 1)
								end
							end

							if rig.emitter then
								rig.emitter.Brightness = rig.baseEmitterBright * synMult * wave
								if style == "shattered" and inGlitch and rig.lastGlitchCycle ~= glitchCycle then
									rig.lastGlitchCycle = glitchCycle
									pcall(rig.emitter.Emit, rig.emitter, 4)
								end
							end

							if rig.light then
								local glitchLight = if style == "shattered" and inGlitch then 1.45 else 1
								local targetBright = rig.baseLightBright * synMult * wave * glitchLight * lightLod
								local shouldEnable = targetBright > 0.02
								if rig.light.Enabled ~= shouldEnable then
									rig.light.Enabled = shouldEnable
								end
								if shouldEnable then
									rig.light.Brightness = targetBright
								end
							end
						end
					end
				end
			end

			if runVfx then
				local synPulse = 0.85 + 0.25 * math.sin(t * 2.2)
				for model, wearer in wearers do
					if wearer.frameId ~= frameCounter or not model.Parent then
						cleanupWearer(model)
						continue
					end
					if not wearer.culled and wearer.synergyCount >= 4 and wearer.synergyTheme and wearer.root then
						local sRig = ensureSynergyRig(model, wearer.root, wearer.synergyTheme)
						local sprintBoost = 1 + wearer.moveAlpha * 0.28
						if sRig.profile.rainbow then
							local seq = getPrismColors()
							for _, b in sRig.beams do
								b.beam.Color = seq
							end
						end
						for _, b in sRig.beams do
							if not b.beam.Enabled then
								b.beam.Enabled = true
							end
							b.beam.Width0 = b.baseW0 * synPulse * sprintBoost
							b.beam.Width1 = b.baseW1 * synPulse * sprintBoost
							b.beam.CurveSize0 = b.baseCurve0 * (0.8 + 0.35 * math.sin(t * 1.7 + b.phase))
							b.beam.CurveSize1 = b.baseCurve1 * (0.8 + 0.35 * math.cos(t * 1.7 + b.phase))
							b.beam.Brightness = b.baseBright * (0.95 + 0.2 * synPulse) * sprintBoost
						end
					elseif synergyRigs[model] then
						destroySynergyRig(model)
					end
				end
			end

			stopHeartbeatIfEmpty()
		end)
	end

	local function untrack(obj: Instance)
		local state = shown[obj :: Accessory]
		if state then
			local parentModel = obj:FindFirstAncestorOfClass("Model")
			if state.attrConn then
				state.attrConn:Disconnect()
				state.attrConn = nil
			end
			Common.restoreAccessoryJoint(state)
			destroyRig(state.rig)
			state.rig = nil
			shown[obj :: Accessory] = nil
			if parentModel and wearers[parentModel] then
				local stillWorn = false
				for acc in shown do
					if acc.Parent == parentModel then
						stillWorn = true
						break
					end
				end
				if not stillWorn then
					cleanupWearer(parentModel)
				end
			end
			vfxDirty = true
			stopHeartbeatIfEmpty()
		end
	end

	local function track(obj: Instance)
		if obj:IsA("Accessory") and not shown[obj] then
			local state: Shown = {
				handle = nil,
				joint = nil,
				jointIsWeld = false,
				origin = nil,
				fire = nil,
				style = nil,
				theme = nil,
				float = false,
				spin = false,
				fireRainbow = false,
				rig = nil,
				orbitBonus = 0,
				attrConn = nil,
			}
			refreshAccessoryCache(obj, state)
			state.attrConn = obj.AttributeChanged:Connect(function()
				refreshAccessoryCache(obj, state)
			end)
			shown[obj] = state
			local handle = obj:FindFirstChild("Handle")
			if handle and handle:IsA("BasePart") then
				state.handle = handle
				if state.style then
					state.rig = buildEffectRig(obj, handle, state.style)
				end
			end
			ensureHeartbeat()
		end
	end

	CollectionService:GetInstanceAddedSignal(tag):Connect(track)
	CollectionService:GetInstanceRemovedSignal(tag):Connect(untrack)
	for _, obj in CollectionService:GetTagged(tag) do
		track(obj)
	end
end

return ClientVFX
