-- ERLC ESP Library
-- Usage: local ESP = loadstring(game:HttpGet("https://raw.githubusercontent.com/Traxxy1/ESP-library/main/ESPLibrary.lua"))()
--
-- Features:
--   Players: boxes (+ optional fill), name tags, team names, skeletons (R6/R15),
--            health bars, health text, held tool, combat flag, head dots,
--            distances, tracers, Highlight chams, wall check, team check,
--            team colors, display names, hide selected teams/criminals.
--   Instances: boxes, name tags, head dots, distances, tracers.
--
-- Text: all tags are drawn with a built-in stroke font (Hershey Simplex) using
--   Drawing lines, so every executor shows the same glyphs instead of relying
--   on executor-specific Drawing.Text fonts.
--
-- Performance notes:
--   * Optional Drawing objects are created lazily, so disabled features allocate nothing.
--   * Visible flags, positions, sizes, text, and line endpoints are cached so unchanged
--     values never trigger a Drawing redraw.
--   * Character parts, rig bones, and team info are resolved once and cached per player.

-- Hershey Simplex stroke font (public domain), simplified so ESP text can be
-- drawn from Drawing lines instead of Drawing.Text. Drawing.Text fonts are
-- chosen by the executor (some, like Potassium, fall back to a blocky bitmap
-- font), while line segments look the same everywhere.
-- Each glyph: { leftBearing, rightBearing, x1, y1, x2, y2, ... } in font units.
-- Cap top is y = -12, baseline is y = 9, descenders reach y = 16.
local FONT_CAP_RATIO = 0.72   -- cap height in pixels per Size unit
local FONT_UNITS = 21         -- cap height in font units
local FONT_TOP = -12          -- y of the cap top in font units
local FONT_SCALE = FONT_CAP_RATIO / FONT_UNITS

local GLYPHS = {
		[32] = { -8, 8 }, -- space
		[33] = { -5, 5, 0, -12, 0, 2, 0.0, 7.5, 0.0, 8.5 }, -- !
		[34] = { -8, 8, -4, -12, -4, -5, 4, -12, 4, -5 }, -- "
		[35] = { -10, 11, 1, -16, -6, 16, 7, -16, 0, 16, -6, -3, 8, -3, -7, 3, 7, 3 }, -- #
		[36] = { -10, 10, -2, -16, -2, 13, 2, -16, 2, 13, 7, -9, -2, -12, -2, -12, -7, -7, -7, -7, -3, -3, -3, -3, 6, 1, 6, 1, 7, 6, 7, 6, -2, 9, -2, 9, -7, 6 }, -- $
		[37] = { -12, 12, 9, -12, -9, 9, -4, -12, -2, -8, -2, -8, -7, -5, -7, -5, -9, -9, -9, -9, -4, -12, -4, -12, 4, -10, 4, -10, 9, -12, 5, 2, 2, 7, 2, 7, 6, 9, 6, 9, 9, 4, 9, 4, 5, 2 }, -- %
		[38] = { -13, 13, 10, -3, 8, -5, 8, -5, 0, 8, 0, 8, -8, 8, -8, 8, -10, 3, -10, 3, 1, -7, 1, -7, -2, -12, -2, -12, -5, -7, -5, -7, 7, 9, 7, 9, 10, 7 }, -- &
		[39] = { -5, 5, 0, -10, -1, -6 }, -- '
		[40] = { -7, 7, 4, -16, -3, -2, -3, -2, 0, 11, 0, 11, 4, 16 }, -- (
		[41] = { -7, 7, -4, -16, 3, -2, 3, -2, 0, 11, 0, 11, -4, 16 }, -- )
		[42] = { -8, 8, 0, -6, 0, 6, -5, -3, 5, 3, 5, -3, -5, 3 }, -- *
		[43] = { -13, 13, 0, -9, 0, 9, -9, 0, 9, 0 }, -- +
		[44] = { -4, 4, 1, 5, -1, 9 }, -- ,
		[45] = { -13, 13, -9, 0, 9, 0 }, -- -
		[46] = { -4, 4, 0.0, 4.5, 0.0, 5.5 }, -- .
		[47] = { -11, 11, 9, -16, -9, 16 }, -- /
		[48] = { -10, 10, -1, -12, -6, -8, -6, -8, -6, 5, -6, 5, -1, 9, -1, 9, 4, 8, 4, 8, 7, -3, 7, -3, 4, -11, 4, -11, -1, -12 }, -- 0
		[49] = { -10, 10, -4, -8, 1, -12, 1, -12, 1, 9 }, -- 1
		[50] = { -10, 10, -6, -7, -2, -12, -2, -12, 5, -10, 5, -10, 5, -4, 5, -4, -7, 9, -7, 9, 7, 9 }, -- 2
		[51] = { -10, 10, -5, -12, 6, -12, 6, -12, 0, -4, 0, -4, 6, -2, 6, -2, 6, 6, 6, 6, -2, 9, -2, 9, -7, 5 }, -- 3
		[52] = { -10, 10, 3, -12, -7, 2, -7, 2, 8, 2, 3, -12, 3, 9 }, -- 4
		[53] = { -10, 10, 5, -12, -5, -12, -5, -12, -5, -4, -5, -4, 4, -4, 4, -4, 7, 3, 7, 3, 1, 9, 1, 9, -6, 7, -6, 7, -7, 5 }, -- 5
		[54] = { -10, 10, 6, -9, 0, -12, 0, -12, -5, -8, -5, -8, -5, 6, -5, 6, 1, 9, 1, 9, 7, 3, 7, 3, 4, -3, 4, -3, -3, -3, -3, -3, -6, 2 }, -- 6
		[55] = { -10, 10, 7, -12, -3, 9, -7, -12, 7, -12 }, -- 7
		[56] = { -10, 10, -2, -12, -6, -9, -6, -9, -3, -4, -3, -4, 6, 0, 6, 0, 6, 7, 6, 7, -2, 9, -2, 9, -7, 5, -7, 5, -4, -2, -4, -2, 6, -7, 6, -7, 5, -11, 5, -11, -2, -12 }, -- 8
		[57] = { -10, 10, 6, -5, 0, 1, 0, 1, -6, -2, -6, -2, -6, -9, -6, -9, 0, -12, 0, -12, 5, -9, 5, -9, 5, 5, 5, 5, 0, 9, 0, 9, -6, 6 }, -- 9
		[58] = { -4, 4, 0.0, -2.5, 0.0, -1.5, 0.0, 4.5, 0.0, 5.5 }, -- :
		[59] = { -4, 4, 0.0, -2.5, 0.0, -1.5, 1, 5, -1, 9 }, -- ;
		[60] = { -12, 12, 8, -9, -8, 0, -8, 0, 8, 9 }, -- <
		[61] = { -13, 13, -9, -3, 9, -3, -9, 3, 9, 3 }, -- =
		[62] = { -12, 12, -8, -9, 8, 0, 8, 0, -8, 9 }, -- >
		[63] = { -9, 9, -6, -7, -2, -12, -2, -12, 5, -10, 5, -10, 5, -4, 5, -4, 0, -1, 0, -1, 0, 2, 0.0, 7.5, 0.0, 8.5 }, -- ?
		[64] = { -13, 14, 5, -4, -1, -7, -1, -7, -5, -2, -5, -2, -2, 4, -2, 4, 4, 1, -1, -7, -4, 1, -4, 1, -2, 4, 5, -7, 4, 3, 4, 3, 8, 4, 8, 4, 11, -3, 11, -3, 5, -11, 5, -11, -4, -11, -4, -11, -10, -3, -10, -3, -6, 7, -6, 7, 2, 9, 2, 9, 8, 6, 6, -7, 6, 4 }, -- @
		[65] = { -9, 9, 0, -12, -8, 9, 0, -12, 8, 9, -5, 2, 5, 2 }, -- A
		[66] = { -11, 10, -7, -12, -7, 9, -7, -12, 6, -10, 6, -10, 6, -4, 6, -4, 2, -2, -7, -2, 6, 0, 6, 0, 6, 7, 6, 7, -7, 9 }, -- B
		[67] = { -10, 11, 8, -7, 3, -12, 3, -12, -5, -9, -5, -9, -7, 1, -7, 1, -1, 9, -1, 9, 7, 6, 7, 6, 8, 4 }, -- C
		[68] = { -11, 10, -7, -12, -7, 9, -7, -12, 3, -11, 3, -11, 7, -4, 7, -4, 5, 6, 5, 6, 0, 9, 0, 9, -7, 9 }, -- D
		[69] = { -10, 9, -6, -12, -6, 9, -6, -12, 7, -12, -6, -2, 2, -2, -6, 9, 7, 9 }, -- E
		[70] = { -10, 8, -6, -12, -6, 9, -6, -12, 7, -12, -6, -2, 2, -2 }, -- F
		[71] = { -10, 11, 8, -7, 3, -12, 3, -12, -5, -9, -5, -9, -7, 1, -7, 1, -1, 9, -1, 9, 7, 6, 7, 6, 8, 1, 3, 1, 8, 1 }, -- G
		[72] = { -11, 11, -7, -12, -7, 9, 7, -12, 7, 9, -7, -2, 7, -2 }, -- H
		[73] = { -4, 4, 0, -12, 0, 9 }, -- I
		[74] = { -8, 8, 4, -12, 3, 7, 3, 7, -2, 9, -2, 9, -6, 4, -6, 4, -6, 2 }, -- J
		[75] = { -11, 10, -7, -12, -7, 9, 7, -12, -7, 2, -2, -3, 7, 9 }, -- K
		[76] = { -10, 7, -6, -12, -6, 9, -6, 9, 6, 9 }, -- L
		[77] = { -12, 12, -8, -12, -8, 9, -8, -12, 0, 9, 8, -12, 0, 9, 8, -12, 8, 9 }, -- M
		[78] = { -11, 11, -7, -12, -7, 9, -7, -12, 7, 9, 7, -12, 7, 9 }, -- N
		[79] = { -11, 11, -2, -12, -8, -4, -8, -4, -6, 6, -6, 6, 2, 9, 2, 9, 8, 1, 8, 1, 6, -9, 6, -9, -2, -12 }, -- O
		[80] = { -11, 10, -7, -12, -7, 9, -7, -12, 6, -10, 6, -10, 6, -3, 6, -3, -7, -1 }, -- P
		[81] = { -11, 11, -2, -12, -8, -4, -8, -4, -6, 6, -6, 6, 2, 9, 2, 9, 8, 1, 8, 1, 6, -9, 6, -9, -2, -12, 1, 5, 7, 11 }, -- Q
		[82] = { -11, 10, -7, -12, -7, 9, -7, -12, 6, -10, 6, -10, 6, -4, 6, -4, -7, -2, 0, -2, 7, 9 }, -- R
		[83] = { -10, 10, 7, -9, -2, -12, -2, -12, -7, -7, -7, -7, -3, -3, -3, -3, 6, 1, 6, 1, 7, 6, 7, 6, -2, 9, -2, 9, -7, 6 }, -- S
		[84] = { -8, 8, 0, -12, 0, 9, -7, -12, 7, -12 }, -- T
		[85] = { -11, 11, -7, -12, -6, 6, -6, 6, 1, 9, 1, 9, 7, 3, 7, 3, 7, -12 }, -- U
		[86] = { -9, 9, -8, -12, 0, 9, 8, -12, 0, 9 }, -- V
		[87] = { -12, 12, -10, -12, -5, 9, 0, -12, -5, 9, 0, -12, 5, 9, 10, -12, 5, 9 }, -- W
		[88] = { -10, 10, -7, -12, 7, 9, 7, -12, -7, 9 }, -- X
		[89] = { -9, 9, -8, -12, 0, -2, 0, -2, 0, 9, 8, -12, 0, -2 }, -- Y
		[90] = { -10, 10, 7, -12, -7, 9, -7, -12, 7, -12, -7, 9, 7, 9 }, -- Z
		[91] = { -7, 7, -3, -16, -3, 16, -2, -16, -2, 16, -3, -16, 4, -16, -3, 16, 4, 16 }, -- [
		[92] = { -7, 7, -7, -12, 7, 12 }, -- \
		[93] = { -7, 7, 2, -16, 2, 16, 3, -16, 3, 16, -4, -16, 3, -16, -4, 16, 3, 16 }, -- ]
		[94] = { -8, 8, 0, -14, -8, 0, 0, -14, 8, 0 }, -- ^
		[95] = { -9, 9, -9, 16, 9, 16 }, -- _
		[96] = { -4, 4, 1, -7, -1, -3 }, -- `
		[97] = { -9, 10, 6, -5, 6, 9, 6, -2, -1, -5, -1, -5, -6, 1, -6, 1, -3, 8, -3, 8, 4, 8, 4, 8, 6, 6 }, -- a
		[98] = { -10, 9, -6, -12, -6, 9, -6, -2, 1, -5, 1, -5, 6, 1, 6, 1, 3, 8, 3, 8, -4, 8, -4, 8, -6, 6 }, -- b
		[99] = { -9, 9, 6, -2, -1, -5, -1, -5, -6, 1, -6, 1, -3, 8, -3, 8, 4, 8, 4, 8, 6, 6 }, -- c
		[100] = { -9, 10, 6, -12, 6, 9, 6, -2, -1, -5, -1, -5, -6, 1, -6, 1, -3, 8, -3, 8, 4, 8, 4, 8, 6, 6 }, -- d
		[101] = { -9, 9, -6, 1, 6, 1, 6, 1, 2, -5, 2, -5, -5, -2, -5, -2, -5, 6, -5, 6, 2, 9, 2, 9, 6, 6 }, -- e
		[102] = { -5, 7, 5, -12, 1, -11, 1, -11, 0, 9, -3, -5, 4, -5 }, -- f
		[103] = { -9, 10, 6, -5, 5, 14, 5, 14, -1, 16, -1, 16, -3, 15, 6, -2, -1, -5, -1, -5, -6, 1, -6, 1, -3, 8, -3, 8, 4, 8, 4, 8, 6, 6 }, -- g
		[104] = { -9, 10, -5, -12, -5, 9, -5, -1, 3, -5, 3, -5, 6, -1, 6, -1, 6, 9 }, -- h
		[105] = { -4, 4, 0.0, -12.5, 0.0, -11.5, 0, -5, 0, 9 }, -- i
		[106] = { -5, 5, 1.0, -12.5, 1.0, -11.5, 1, -5, 0, 15, 0, 15, -4, 16 }, -- j
		[107] = { -9, 8, -5, -12, -5, 9, 5, -5, -5, 5, -1, 1, 6, 9 }, -- k
		[108] = { -4, 4, 0, -12, 0, 9 }, -- l
		[109] = { -15, 15, -11, -5, -11, 9, -11, -1, -3, -5, -3, -5, 0, -1, 0, -1, 0, 9, 0, -1, 8, -5, 8, -5, 11, -1, 11, -1, 11, 9 }, -- m
		[110] = { -9, 10, -5, -5, -5, 9, -5, -1, 3, -5, 3, -5, 6, -1, 6, -1, 6, 9 }, -- n
		[111] = { -9, 10, -1, -5, -6, 1, -6, 1, -3, 8, -3, 8, 4, 8, 4, 8, 7, 1, 7, 1, 2, -5, 2, -5, -1, -5 }, -- o
		[112] = { -10, 9, -6, -5, -6, 16, -6, -2, 1, -5, 1, -5, 6, 1, 6, 1, 3, 8, 3, 8, -4, 8, -4, 8, -6, 6 }, -- p
		[113] = { -9, 10, 6, -5, 6, 16, 6, -2, -1, -5, -1, -5, -6, 1, -6, 1, -3, 8, -3, 8, 4, 8, 4, 8, 6, 6 }, -- q
		[114] = { -7, 6, -3, -5, -3, 9, -3, 1, 2, -5, 2, -5, 5, -5 }, -- r
		[115] = { -8, 9, 6, -2, -1, -5, -1, -5, -5, -2, -5, -2, 6, 5, 6, 5, 2, 9, 2, 9, -5, 6 }, -- s
		[116] = { -5, 7, 0, -12, 1, 8, 1, 8, 5, 9, -3, -5, 4, -5 }, -- t
		[117] = { -9, 10, -5, -5, -4, 8, -4, 8, 3, 8, 3, 8, 6, 5, 6, -5, 6, 9 }, -- u
		[118] = { -8, 8, -6, -5, 0, 9, 6, -5, 0, 9 }, -- v
		[119] = { -11, 11, -8, -5, -4, 9, 0, -5, -4, 9, 0, -5, 4, 9, 8, -5, 4, 9 }, -- w
		[120] = { -8, 9, -5, -5, 6, 9, 6, -5, -5, 9 }, -- x
		[121] = { -8, 8, -6, -5, 0, 9, 6, -5, -4, 15, -4, 15, -7, 16 }, -- y
		[122] = { -8, 9, 6, -5, -5, 9, -5, -5, 6, -5, -5, 9, 6, 9 }, -- z
		[123] = { -7, 7, 2, -16, -2, -10, -2, -10, 1, -3, 1, -3, -1, -1, 0, -15, 0, -9, 0, -9, 2, -4, 2, -4, -3, 0, -3, 0, 2, 4, 2, 4, -1, 13, -1, 13, 0, 15, -1, 1, 1, 5, 1, 5, -2, 12, -2, 12, 2, 16 }, -- {
		[124] = { -4, 4, 0, -16, 0, 16 }, -- |
		[125] = { -7, 7, -2, -16, 2, -10, 2, -10, -1, -3, -1, -3, 1, -1, 0, -15, 0, -9, 0, -9, -2, -4, -2, -4, 3, 0, 3, 0, -2, 4, -2, 4, 1, 13, 1, 13, 0, 15, 1, 1, -1, 5, -1, 5, 2, 12, 2, 12, -2, 16 }, -- }
		[126] = { -12, 12, -9, 3, -6, -3, -6, -3, 6, 2, 6, 2, 9, -1, -9, 1, -4, -2, -4, -2, 6, 3, 6, 3, 9, -3 }, -- ~
}
local FALLBACK_GLYPH = GLYPHS[63]

local function buildESP()
	local Drawing_new = Drawing.new
	local string_byte = string.byte
	local Vector2_new = Vector2.new
	local Vector3_new = Vector3.new
	local Color3_new = Color3.new
	local Color3_fromRGB = Color3.fromRGB
	local Instance_new = Instance.new
	local RaycastParams_new = RaycastParams.new
	local math_floor = math.floor
	local math_huge = math.huge
	local math_sqrt = math.sqrt
	local math_clamp = math.clamp
	local os_clock = os.clock
	local table_create = table.create
	local table_insert = table.insert
	local table_clear = table.clear

	local ESP_Players = game:GetService("Players")
	local RunService = game:GetService("RunService")
	local Teams = game:GetService("Teams")
	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local Workspace = workspace
	local ESP_LocalPlayer = ESP_Players.LocalPlayer

	local WHITE = Color3_new(1, 1, 1)
	local BLACK = Color3_new(0, 0, 0)
	local CRIMINAL_COLOR = Color3_new(1, 0, 0)
	local NO_TEAM_COLOR = Color3_fromRGB(160, 160, 160)
	local TOOL_COLOR = Color3_fromRGB(255, 220, 120)
	local COMBAT_COLOR = Color3_fromRGB(255, 140, 40)
	local HEALTH_GREEN = Color3_fromRGB(60, 220, 90)
	local HEALTH_YELLOW = Color3_fromRGB(255, 200, 60)
	local HEALTH_RED = Color3_fromRGB(240, 60, 60)

	-- R15 and R6 bone layouts (1-based indices into the part list).
	local R15_NAMES = {
		"Head", "UpperTorso", "LowerTorso",
		"LeftUpperArm", "LeftLowerArm", "LeftHand",
		"RightUpperArm", "RightLowerArm", "RightHand",
		"LeftUpperLeg", "LeftLowerLeg", "LeftFoot",
		"RightUpperLeg", "RightLowerLeg", "RightFoot",
	}
	local R15_PAIRS = {
		{ 1, 2 }, { 2, 3 },
		{ 2, 4 }, { 4, 5 }, { 5, 6 },
		{ 2, 7 }, { 7, 8 }, { 8, 9 },
		{ 3, 10 }, { 10, 11 }, { 11, 12 },
		{ 3, 13 }, { 13, 14 }, { 14, 15 },
	}

	local R6_NAMES = { "Head", "Torso", "Left Arm", "Right Arm", "Left Leg", "Right Leg" }
	local R6_PAIRS = { { 1, 2 }, { 2, 3 }, { 2, 4 }, { 2, 5 }, { 2, 6 } }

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
			playerBoxFill = false,          -- filled box behind the outline
			boxFillTransparency = 0.75,
			playerNameTags = true,
			playerDisplayNames = false,     -- use DisplayName instead of Name
			playerTeamNames = true,
			playerTeamColors = false,       -- auto-color non-custom players by TeamColor
			playerSkeletons = true,
			playerHealthBars = true,
			playerHealthText = false,
			playerTools = false,            -- show equipped Tool name
			playerCombatFlag = true,        -- show a COMBAT tag when holding or carrying a weapon
			playerHeadDots = false,
			playerDistances = true,
			playerTracers = false,
			playerHighlights = false,       -- Highlight chams
			highlightFillTransparency = 0.65,
			highlightOutlineTransparency = 0,
			teamCheck = false,              -- hide players on the local player's team
			hiddenTeams = {},               -- set of team names to hide, e.g. hiddenTeams.Police = true.
			                                -- Wanted players are classified as "Criminal"; unassigned as "No Team".
			wallCheck = false,              -- hide players without line of sight
			wallCheckInterval = 0.1,        -- seconds between raycasts per player
			healthBarWidth = 3,
			healthBarOffset = 6,
			instanceBoxes = true,
			instanceNameTags = true,
			instanceHeadDots = false,
			instanceDistances = true,
			instanceTracers = false,
			Thickness = 1.5,
			MaxDistance = 0,                -- studs; 0 = unlimited
			UpdateInterval = 0,             -- seconds between updates; 0 = every frame
		},
	}

	local camera = Workspace.CurrentCamera
	ESP._global.cameraChanged = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		local current = Workspace.CurrentCamera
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
			ZIndex = 2,
		})
	end

	-- Custom stroke text ------------------------------------------------------
	-- Text is drawn from line segments using the stroke font above, so every
	-- executor renders the same glyphs. Each segment has a dark outline line
	-- underneath and a colored fill line on top. Lines are pooled per text
	-- object and only repositioned when the text, size, or position changes.

	local textLayouts = {}

	local function getTextLayout(text)
		local layout = textLayouts[text]
		if layout then return layout end

		local segs = {}
		local n = 0
		local count = 0
		local pen = 0
		local len = #text
		local i = 1
		while i <= len do
			local b = string_byte(text, i)
			i = i + 1
			if b >= 128 then
				-- One '?' per UTF-8 character: skip its continuation bytes.
				while i <= len do
					local nextByte = string_byte(text, i)
					if nextByte < 128 or nextByte >= 192 then break end
					i = i + 1
				end
				b = 63
			end
			local glyph = GLYPHS[b] or FALLBACK_GLYPH
			local ox = pen - glyph[1]
			for k = 3, #glyph, 4 do
				segs[n + 1] = ox + glyph[k]
				segs[n + 2] = glyph[k + 1] - FONT_TOP
				segs[n + 3] = ox + glyph[k + 2]
				segs[n + 4] = glyph[k + 3] - FONT_TOP
				n = n + 4
				count = count + 1
			end
			pen = pen + (glyph[2] - glyph[1])
		end

		layout = { width = pen, segs = segs, count = count }
		textLayouts[text] = layout
		return layout
	end

	local TextMethods = {}

	local function textRender(self)
		local layout = self._layout
		if not layout then return end
		local segs = layout.segs
		local scale = self._size * FONT_SCALE
		local left = self._x - layout.width * scale * 0.5
		local top = self._y - self._size * FONT_CAP_RATIO * 0.5
		local fill = self._fill
		local outline = self._outline
		local k = 1
		for i = 1, layout.count do
			local from = Vector2_new(left + segs[k] * scale, top + segs[k + 1] * scale)
			local to = Vector2_new(left + segs[k + 2] * scale, top + segs[k + 3] * scale)
			local f = fill[i]
			f.From = from
			f.To = to
			local o = outline[i]
			o.From = from
			o.To = to
			k = k + 4
		end
	end

	local function textHide(self)
		local shown = self._shown
		if shown == 0 then return end
		self._shown = 0
		local fill = self._fill
		local outline = self._outline
		for i = 1, shown do
			fill[i].Visible = false
			outline[i].Visible = false
		end
	end

	local function textShow(self)
		local layout = self._layout
		if not layout then return end
		local count = layout.count
		local fill = self._fill
		local outline = self._outline
		textRender(self)
		for i = 1, count do
			outline[i].Visible = true
			fill[i].Visible = true
		end
		for i = count + 1, self._shown do
			outline[i].Visible = false
			fill[i].Visible = false
		end
		self._shown = count
	end

	local function textEnsurePool(self, count)
		local lineCount = self._lineCount
		if lineCount >= count then return end
		local fill = self._fill
		local outline = self._outline
		local color = self._color
		local transparency = self._transparency
		local fillThickness = self._fillThickness
		local outlineThickness = self._outlineThickness
		local zindex = self._zindex
		while lineCount < count do
			lineCount = lineCount + 1
			outline[lineCount] = createDrawing("Line", {
				Visible = false,
				Transparency = transparency,
				Color = BLACK,
				Thickness = outlineThickness,
				ZIndex = zindex - 1,
			})
			fill[lineCount] = createDrawing("Line", {
				Visible = false,
				Transparency = transparency,
				Color = color,
				Thickness = fillThickness,
				ZIndex = zindex,
			})
		end
		self._lineCount = lineCount
	end

	local function textUpdateThickness(self)
		local fillThickness = self._size * 0.1
		if fillThickness < 1.2 then fillThickness = 1.2 end
		local outlineThickness = fillThickness + 1.8
		if self._fillThickness ~= fillThickness then
			self._fillThickness = fillThickness
			local fill = self._fill
			for i = 1, self._lineCount do
				fill[i].Thickness = fillThickness
			end
		end
		if self._outlineThickness ~= outlineThickness then
			self._outlineThickness = outlineThickness
			local outline = self._outline
			for i = 1, self._lineCount do
				outline[i].Thickness = outlineThickness
			end
		end
	end

	local function textRebuild(self)
		local layout = getTextLayout(self._text)
		self._layout = layout
		textUpdateThickness(self)
		textEnsurePool(self, layout.count)
		if self._visible then
			textShow(self)
		end
	end

	function TextMethods:Destroy()
		local fill = self._fill
		local outline = self._outline
		for i = 1, self._lineCount do
			fill[i]:Destroy()
			outline[i]:Destroy()
		end
		self._fill = {}
		self._outline = {}
		self._lineCount = 0
		self._shown = 0
		self._layout = nil
	end

	function TextMethods:Remove()
		self:Destroy()
	end

	local TextMT = {}

	TextMT.__index = function(self, key)
		local method = TextMethods[key]
		if method then return method end
		if key == "Text" then return self._text
		elseif key == "Visible" then return self._visible
		elseif key == "Color" then return self._color
		elseif key == "Size" then return self._size
		elseif key == "Position" then return Vector2_new(self._x, self._y)
		elseif key == "Transparency" then return self._transparency
		elseif key == "ZIndex" then return self._zindex
		end
		return nil
	end

	TextMT.__newindex = function(self, key, value)
		if key == "Text" then
			if value == nil then value = "" end
			if type(value) ~= "string" then value = tostring(value) end
			if self._text ~= value then
				self._text = value
				textRebuild(self)
			end
		elseif key == "Visible" then
			value = value and true or false
			if self._visible ~= value then
				self._visible = value
				if value then textShow(self) else textHide(self) end
			end
		elseif key == "Position" then
			self._x = value.X
			self._y = value.Y
			if self._visible then textRender(self) end
		elseif key == "Color" then
			if self._color ~= value then
				self._color = value
				local fill = self._fill
				for i = 1, self._lineCount do
					fill[i].Color = value
				end
			end
		elseif key == "Size" then
			if self._size ~= value then
				self._size = value
				textRebuild(self)
			end
		elseif key == "ZIndex" then
			self._zindex = value
			local fill = self._fill
			local outline = self._outline
			for i = 1, self._lineCount do
				fill[i].ZIndex = value
				outline[i].ZIndex = value - 1
			end
		elseif key == "Transparency" then
			self._transparency = value
			local fill = self._fill
			local outline = self._outline
			for i = 1, self._lineCount do
				fill[i].Transparency = value
				outline[i].Transparency = value
			end
		end
		-- Other Text properties (Font, Center, Outline, OutlineColor) are ignored:
		-- the stroke font handles centering and outlining itself.
	end

	local function createText(color, size)
		return setmetatable({
			_text = "",
			_visible = false,
			_color = color,
			_size = size or 14,
			_transparency = 1,
			_zindex = 3,
			_x = 0,
			_y = 0,
			_layout = nil,
			_fill = {},
			_outline = {},
			_lineCount = 0,
			_shown = 0,
			_fillThickness = 0,
			_outlineThickness = 0,
		}, TextMT)
	end

	local function createHeadDot(color)
		return createDrawing("Circle", {
			Visible = false,
			Transparency = 1,
			Color = color,
			NumSides = 32,
			Radius = 4,
			Thickness = 1,
			ZIndex = 3,
		})
	end

	local function createTracer(color)
		return createDrawing("Line", {
			Visible = false,
			Transparency = 1,
			Color = color,
			Thickness = ESP.Settings.Thickness,
			ZIndex = 2,
		})
	end

	local DRAWING_KEYS = {
		"Box", "BoxFill", "NameTag", "TeamTag", "CombatTag", "Distance", "ToolTag", "HealthText",
		"HeadDot", "Tracer", "HealthBarBG", "HealthBarFill",
	}

	local function createDrawings(color)
		return {
			Box = createBox(color),
			NameTag = createText(color, 14),
			Distance = createText(WHITE, 14),
			HeadDot = createHeadDot(color),
			Tracer = createTracer(color),

			-- Visibility cache, keyed by drawing name.
			_vis = {
				Box = false,
				NameTag = false,
				Distance = false,
				HeadDot = false,
				Tracer = false,
			},
			-- Position / size caches, keyed by drawing name.
			_pos = {},
			_size = {},
			_tracerCache = {},
			_lineCache = {},

			-- Player state.
			_color = color,
			_customColor = nil,
			_trackerColor = nil,
			_baseColor = WHITE,
			_explicit = false,
			_auto = false,
			_trackers = {},
			_wanted = false,
			_hasTeam = false,
			_teamKey = "No Team",
			_teamText = nil,
			_teamColor = nil,
			_nameText = nil,
			_dist = -1,
			_character = nil,
			_humanoid = nil,
			_root = nil,
			_head = nil,
			_toolText = nil,
			_healthText = nil,
			_healthColorIndex = 0,
			_rigParts = nil,
			_rigPairs = nil,
			_rigPartCount = 0,
			_rigNext = 0,
			_skelSX = nil,
			_skelSY = nil,
			_skelSV = nil,
			_skelLines = {},
			_skelVis = {},
			_skelShown = false,
			_highlightOn = false,
			_hlFillTrans = nil,
			_hlOutlineTrans = nil,
			_wallNext = 0,
			_wallVisible = nil,
		}
	end

	local function ensureText(d, key, color, size)
		local obj = d[key]
		if not obj then
			obj = createText(color, size)
			d[key] = obj
			d._vis[key] = false
		end
		return obj
	end

	local function ensureBoxFill(d, transparency)
		local obj = d.BoxFill
		if not obj then
			obj = createDrawing("Square", {
				Color = d._color,
				Filled = true,
				-- Drawing's Transparency is opacity-like: 1 = fully visible.
				Transparency = 1 - transparency,
				Visible = false,
				ZIndex = 1,
			})
			d.BoxFill = obj
			d._vis.BoxFill = false
			d._boxFillTransparency = transparency
		end
		return obj
	end

	local function ensureHealthBars(d)
		if not d.HealthBarBG then
			d.HealthBarBG = createDrawing("Square", {
				Color = BLACK,
				Filled = true,
				-- Drawing's Transparency is opacity-like: 1 = fully visible.
				Transparency = 0.65,
				Visible = false,
				ZIndex = 2,
			})
			d.HealthBarFill = createDrawing("Square", {
				Color = HEALTH_GREEN,
				Filled = true,
				Transparency = 1,
				Visible = false,
				ZIndex = 3,
			})
			d._vis.HealthBarBG = false
			d._vis.HealthBarFill = false
		end
	end

	local function ensureHighlight(d, character)
		local hl = d.Highlight
		if hl and hl.Parent ~= character then
			hl:Destroy()
			hl = nil
			d.Highlight = nil
			d._highlightOn = false
		end
		if not hl then
			if d._highlightUnsupported then return nil end
			local ok, obj = pcall(Instance_new, "Highlight")
			if not ok or not obj then
				d._highlightUnsupported = true
				return nil
			end
			hl = obj
			hl.Name = "ESP_Highlight"
			hl.Adornee = character
			hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
			hl.FillColor = d._color
			hl.OutlineColor = d._color
			hl.FillTransparency = ESP.Settings.highlightFillTransparency
			hl.OutlineTransparency = ESP.Settings.highlightOutlineTransparency
			hl.Enabled = false
			hl.Parent = character
			d.Highlight = hl
			d._hlFillTrans = ESP.Settings.highlightFillTransparency
			d._hlOutlineTrans = ESP.Settings.highlightOutlineTransparency
		end
		return hl
	end

	-- Cached drawing writers --------------------------------------------------

	-- Only write Visible when it actually changes (each write triggers a redraw).
	local function setVisible(d, key, state)
		local obj = d[key]
		if not obj then return end
		if d._vis[key] ~= state then
			d._vis[key] = state
			obj.Visible = state
		end
	end

	local function setPos(d, key, obj, x, y)
		local c = d._pos[key]
		if c then
			if c[1] == x and c[2] == y then return end
			c[1] = x
			c[2] = y
		else
			d._pos[key] = { x, y }
		end
		obj.Position = Vector2_new(x, y)
	end

	local function setSize(d, key, obj, w, h)
		local c = d._size[key]
		if c then
			if c[1] == w and c[2] == h then return end
			c[1] = w
			c[2] = h
		else
			d._size[key] = { w, h }
		end
		obj.Size = Vector2_new(w, h)
	end

	local function setSegment(cache, index, line, fx, fy, tx, ty)
		local c = cache[index]
		if c then
			if c[1] ~= fx or c[2] ~= fy then
				c[1] = fx
				c[2] = fy
				line.From = Vector2_new(fx, fy)
			end
			if c[3] ~= tx or c[4] ~= ty then
				c[3] = tx
				c[4] = ty
				line.To = Vector2_new(tx, ty)
			end
		else
			cache[index] = { fx, fy, tx, ty }
			line.From = Vector2_new(fx, fy)
			line.To = Vector2_new(tx, ty)
		end
	end

	local function hideSkeleton(d)
		if not d._skelShown then return end
		d._skelShown = false
		local vis = d._skelVis
		local lines = d._skelLines
		for i = 1, #lines do
			if vis[i] then
				vis[i] = false
				lines[i].Visible = false
			end
		end
	end

	local function hideAll(d)
		local vis = d._vis
		for i = 1, #DRAWING_KEYS do
			local key = DRAWING_KEYS[i]
			if vis[key] then
				vis[key] = false
				local obj = d[key]
				if obj then obj.Visible = false end
			end
		end

		hideSkeleton(d)

		if d._highlightOn then
			d._highlightOn = false
			if d.Highlight then d.Highlight.Enabled = false end
		end
	end

	local function cleanupDrawings(target)
		local d = ESP.DrawingObjects[target]
		if d then
			for i = 1, #DRAWING_KEYS do
				local obj = d[DRAWING_KEYS[i]]
				if obj then obj:Destroy() end
			end
			local lines = d._skelLines
			if lines then
				for i = 1, #lines do
					lines[i]:Destroy()
				end
			end
			if d.Highlight then d.Highlight:Destroy() end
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

	-- Player colors and team info ---------------------------------------------

	-- ERLC has no Criminal team: a wanted player keeps their normal Team and
	-- gets an "Is_Wanted" child instance. Treat them as Criminal everywhere.
	local function isWanted(player)
		if player:FindFirstChild("Is_Wanted") then return true end
		local value = player:GetAttribute("Is_Wanted")
		return value ~= nil and value ~= false
	end

	-- Combat flag: a player is in combat while a weapon Tool is held in their
	-- Character or carried in their Backpack. Weapon names come from the game's
	-- ReplicatedStorage.Shared.WeaponStats modules plus melee gear; until that
	-- folder replicates, any Tool counts.
	local EXTRA_WEAPONS = { "Baseball Bat", "Hammer", "Knife", "Crowbar", "Taser" }
	local weaponNames = nil
	local weaponNamesNextCheck = 0

	local function getWeaponNames()
		if weaponNames then return weaponNames end
		local now = os_clock()
		if now < weaponNamesNextCheck then return nil end
		weaponNamesNextCheck = now + 1

		local shared = ReplicatedStorage:FindFirstChild("Shared")
		local stats = shared and shared:FindFirstChild("WeaponStats")
		if not stats then return nil end

		local names = {}
		local count = 0
		for _, child in ipairs(stats:GetChildren()) do
			if child:IsA("ModuleScript") then
				names[child.Name] = true
				count = count + 1
			end
		end
		if count == 0 then return nil end
		for i = 1, #EXTRA_WEAPONS do
			names[EXTRA_WEAPONS[i]] = true
		end
		weaponNames = names
		return names
	end

	local function containerHasWeapon(container, names)
		if not container then return false end
		for _, child in ipairs(container:GetChildren()) do
			if child:IsA("Tool") and (names == nil or names[child.Name]) then
				return true
			end
		end
		return false
	end

	local function isArmed(player, character)
		local names = getWeaponNames()
		if containerHasWeapon(character, names) then return true end
		return containerHasWeapon(player:FindFirstChildOfClass("Backpack"), names)
	end

	-- Combat flag: the game's CombatReady player attribute takes priority; if it
	-- is not set, fall back to the weapon (Tool) check above.
	local function isInCombat(player, character)
		if player:GetAttribute("CombatReady") == true then
			return true
		end
		return isArmed(player, character)
	end

	local function applyPlayerColor(d, color)
		if d._color == color then return end
		d._color = color

		d.Box.Color = color
		d.NameTag.Color = color
		d.HeadDot.Color = color
		d.Tracer.Color = color

		if d.BoxFill then d.BoxFill.Color = color end

		local lines = d._skelLines
		if lines then
			for i = 1, #lines do
				lines[i].Color = color
			end
		end

		if d.Highlight then
			d.Highlight.FillColor = color
			d.Highlight.OutlineColor = color
		end
	end

	local function applyEffectiveColor(d)
		local color = d._baseColor
		if d._customColor then
			color = d._customColor
		elseif d._trackerColor then
			color = d._trackerColor
		elseif ESP.Settings.playerTeamColors then
			if d._wanted then
				color = CRIMINAL_COLOR
			elseif d._hasTeam then
				color = d._teamColor
			end
		end
		applyPlayerColor(d, color)
	end

	local function refreshTrackerColor(player, d)
		local trackerColor = nil
		for trackerName in pairs(d._trackers) do
			local tracker = ESP.TeamTrackers[trackerName]
			if tracker then
				trackerColor = tracker.color
				break
			end
		end
		d._trackerColor = trackerColor
		applyEffectiveColor(d)
	end

	local function refreshTeamState(player, d)
		local team = player.Team
		local wanted = isWanted(player)

		d._wanted = wanted
		d._hasTeam = team ~= nil
		d._teamKey = wanted and "Criminal" or (team and team.Name or "No Team")

		local text, teamColor
		if wanted then
			text = "Criminal"
			teamColor = CRIMINAL_COLOR
		else
			text = team and team.Name or "No Team"
			teamColor = team and team.TeamColor.Color or NO_TEAM_COLOR
		end

		if d._teamText ~= text then
			d._teamText = text
			if d.TeamTag then d.TeamTag.Text = text end
		end

		if d._teamColor ~= teamColor then
			d._teamColor = teamColor
			if d.TeamTag then d.TeamTag.Color = teamColor end
		end

		applyEffectiveColor(d)
	end

	-- Geometry / visibility ---------------------------------------------------

	local function worldToViewportPoint(cam, point)
		return cam:WorldToViewportPoint(point)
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
					local sp, visible = worldToViewportPoint(cam, Vector3_new(wx, wy, wz))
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

	local raycastParams
	local function getRaycastParams()
		if not raycastParams then
			raycastParams = RaycastParams_new()
			raycastParams.FilterType = Enum.RaycastFilterType.Exclude
			raycastParams.IgnoreWater = true
		end
		return raycastParams
	end

	local losFilter = {}
	local function hasLineOfSight(cam, character, root, head, localCharacter)
		local params = getRaycastParams()
		losFilter[1] = localCharacter
		losFilter[2] = character
		params.FilterDescendantsInstances = losFilter

		local origin = cam.CFrame.Position
		local dir = root.Position - origin
		if not Workspace:Raycast(origin, dir, params) then
			return true
		end

		if head and head.Parent then
			dir = head.Position - origin
			if not Workspace:Raycast(origin, dir, params) then
				return true
			end
		end

		return false
	end

	-- Skeletons ---------------------------------------------------------------

	local function buildRig(character, names, pairsDef)
		local parts = table_create(#names)
		local count = 0

		for i = 1, #names do
			local part = character:FindFirstChild(names[i])
			if part and part:IsA("BasePart") then
				parts[i] = part
				count = count + 1
			else
				parts[i] = false
			end
		end

		if count < 2 then return nil end

		local validPairs = {}
		for i = 1, #pairsDef do
			local pair = pairsDef[i]
			if parts[pair[1]] and parts[pair[2]] then
				validPairs[#validPairs + 1] = pair
			end
		end

		if #validPairs == 0 then return nil end
		return parts, validPairs, #names
	end

	local function resolveRig(character)
		local parts, pairsList, count = buildRig(character, R15_NAMES, R15_PAIRS)
		if pairsList then
			return parts, pairsList, count
		end
		return buildRig(character, R6_NAMES, R6_PAIRS)
	end

	local function updateSkeleton(d, cam)
		local parts = d._rigParts
		if not parts then
			hideSkeleton(d)
			return
		end

		local sx, sy, sv = d._skelSX, d._skelSY, d._skelSV
		for i = 1, d._rigPartCount do
			local part = parts[i]
			if part and part.Parent then
				local sp, visible = worldToViewportPoint(cam, part.Position)
				if visible then
					sx[i] = sp.X
					sy[i] = sp.Y
					sv[i] = true
				else
					sv[i] = false
				end
			else
				sv[i] = false
			end
		end

		local pairsList = d._rigPairs
		local lines = d._skelLines
		local vis = d._skelVis
		local pairCount = #pairsList
		local any = false
		local thickness = ESP.Settings.Thickness

		for i = 1, pairCount do
			local pair = pairsList[i]
			local a, b = pair[1], pair[2]
			if sv[a] and sv[b] then
				local line = lines[i]
				if not line then
					line = createTracer(d._color)
					line.Thickness = thickness
					lines[i] = line
					vis[i] = false
				end
				setSegment(d._lineCache, i, line, sx[a], sy[a], sx[b], sy[b])
				if vis[i] ~= true then
					vis[i] = true
					line.Visible = true
				end
				any = true
			elseif vis[i] then
				vis[i] = false
				lines[i].Visible = false
			end
		end

		-- Hide leftovers when the new character uses a rig with fewer bones.
		for i = pairCount + 1, #lines do
			if vis[i] then
				vis[i] = false
				lines[i].Visible = false
			end
		end

		d._skelShown = any
	end

	-- Per-entity update -------------------------------------------------------

	local function updatePlayer(player, d, cam, localPos, S, localCharacter, localTeam, localWanted)
		local hiddenTeams = S.hiddenTeams
		if hiddenTeams and hiddenTeams[d._teamKey] then
			hideAll(d)
			return
		end

		local character = player.Character

		-- Cache character references; only re-resolve when the character changes or
		-- a cached part is missing/destroyed.
		if d._character ~= character then
			d._character = character
			d._rigParts, d._rigPairs, d._rigPartCount = nil, nil, 0
			d._rigNext = 0
			if d.Highlight then
				d.Highlight:Destroy()
				d.Highlight = nil
				d._highlightOn = false
			end
			if character then
				d._humanoid = character:FindFirstChildOfClass("Humanoid")
				d._root = character:FindFirstChild("HumanoidRootPart")
				d._head = character:FindFirstChild("Head")
			else
				d._humanoid, d._root, d._head = nil, nil, nil
			end
		elseif character and (not d._root or not d._root.Parent or not d._humanoid or not d._head or not d._head.Parent) then
			d._humanoid = character:FindFirstChildOfClass("Humanoid")
			d._root = character:FindFirstChild("HumanoidRootPart")
			d._head = character:FindFirstChild("Head")
		end

		local root, humanoid = d._root, d._humanoid
		if not root or not root.Parent or not humanoid or humanoid.Health <= 0 then
			hideAll(d)
			return
		end

		if S.teamCheck then
			local sameTeam = false
			if d._wanted == localWanted then
				if d._wanted then
					sameTeam = true
				elseif localTeam and player.Team == localTeam then
					sameTeam = true
				end
			end
			if sameTeam then
				hideAll(d)
				return
			end
		end

		local rp = root.Position
		local dx, dy, dz = rp.X - localPos.X, rp.Y - localPos.Y, rp.Z - localPos.Z
		local distance = math_sqrt(dx * dx + dy * dy + dz * dz)
		if S.MaxDistance > 0 and distance > S.MaxDistance then
			hideAll(d)
			return
		end

		if S.wallCheck then
			local now = os_clock()
			if now >= d._wallNext then
				d._wallNext = now + S.wallCheckInterval
				d._wallVisible = hasLineOfSight(cam, character, root, d._head, localCharacter)
			end
			if not d._wallVisible then
				hideAll(d)
				return
			end
		elseif d._wallVisible ~= nil then
			d._wallVisible = nil
			d._wallNext = 0
		end

		local cf, size = character:GetBoundingBox()
		local minX, minY, maxX, maxY = projectBox(cam, cf, size)
		if not minX then
			hideAll(d)
			return
		end

		local centerX = (minX + maxX) * 0.5
		local boxW, boxH = maxX - minX, maxY - minY

		if S.playerBoxes then
			setPos(d, "Box", d.Box, minX, minY)
			setSize(d, "Box", d.Box, boxW, boxH)
		end
		setVisible(d, "Box", S.playerBoxes)

		if S.playerBoxFill then
			local fill = ensureBoxFill(d, S.boxFillTransparency)
			if d._boxFillTransparency ~= S.boxFillTransparency then
				d._boxFillTransparency = S.boxFillTransparency
				fill.Transparency = 1 - S.boxFillTransparency
			end
			setPos(d, "BoxFill", fill, minX, minY)
			setSize(d, "BoxFill", fill, boxW, boxH)
			setVisible(d, "BoxFill", true)
		else
			setVisible(d, "BoxFill", false)
		end

		local nameY = minY - 20
		local teamY = nameY - 12 -- team tag sits just above the name tag, not a full line higher
		if S.playerNameTags then
			local name = S.playerDisplayNames and player.DisplayName or player.Name
			if d._nameText ~= name then
				d._nameText = name
				d.NameTag.Text = name
			end
			setPos(d, "NameTag", d.NameTag, centerX, nameY)
			setVisible(d, "NameTag", true)
		else
			setVisible(d, "NameTag", false)
		end

		if S.playerTeamNames then
			local tag = d.TeamTag
			if not tag then
				tag = ensureText(d, "TeamTag", d._teamColor or NO_TEAM_COLOR, 12)
				tag.Text = d._teamText or "No Team"
			end
			setPos(d, "TeamTag", tag, centerX, S.playerNameTags and teamY or nameY)
			setVisible(d, "TeamTag", true)
		else
			setVisible(d, "TeamTag", false)
		end

		if S.playerCombatFlag and isInCombat(player, character) then
			local tag = d.CombatTag
			if not tag then
				tag = ensureText(d, "CombatTag", COMBAT_COLOR, 12)
				tag.Text = "COMBAT"
			end
			local combatY = nameY
			if S.playerNameTags then combatY = combatY - 12 end
			if S.playerTeamNames then combatY = combatY - 12 end
			setPos(d, "CombatTag", tag, centerX, combatY)
			setVisible(d, "CombatTag", true)
		else
			setVisible(d, "CombatTag", false)
		end

		local belowY = maxY + 5
		if S.playerDistances then
			local dist = math_floor(distance)
			if dist ~= d._dist then
				d._dist = dist
				d.Distance.Text = "[" .. dist .. "m]"
			end
			setPos(d, "Distance", d.Distance, centerX, belowY)
			setVisible(d, "Distance", true)
			belowY = belowY + 16
		else
			setVisible(d, "Distance", false)
		end

		if S.playerTools then
			local tool = character:FindFirstChildOfClass("Tool")
			local toolName = tool and tool.Name
			if toolName then
				local tag = d.ToolTag
				if not tag then
					tag = ensureText(d, "ToolTag", TOOL_COLOR, 12)
					d.ToolTag = tag
				end
				if d._toolText ~= toolName then
					d._toolText = toolName
					tag.Text = toolName
				end
				setPos(d, "ToolTag", tag, centerX, belowY)
				setVisible(d, "ToolTag", true)
				-- Only reserve the row when a tool is actually shown, so an
				-- empty tool slot doesn't leave a gap above the health text.
				belowY = belowY + 16
			else
				setVisible(d, "ToolTag", false)
			end
		else
			setVisible(d, "ToolTag", false)
		end

		local health = humanoid.Health
		if S.playerHealthText then
			local hp = math_floor(health + 0.5)
			local tag = d.HealthText
			if not tag then
				tag = ensureText(d, "HealthText", WHITE, 12)
				d.HealthText = tag
			end
			if d._healthText ~= hp then
				d._healthText = hp
				tag.Text = hp .. " HP"
			end
			setPos(d, "HealthText", tag, centerX, belowY)
			setVisible(d, "HealthText", true)
		else
			setVisible(d, "HealthText", false)
		end

		if S.playerHealthBars then
			ensureHealthBars(d)
			local maxHealth = humanoid.MaxHealth
			local ratio = 0
			if maxHealth > 0 then
				ratio = math_clamp(health / maxHealth, 0, 1)
			end

			local barWidth = S.healthBarWidth
			local barX = minX - S.healthBarOffset - barWidth

			setPos(d, "HealthBarBG", d.HealthBarBG, barX, minY)
			setSize(d, "HealthBarBG", d.HealthBarBG, barWidth, boxH)
			setVisible(d, "HealthBarBG", true)

			local fillH = boxH * ratio
			if fillH > 0.5 then
				local fill = d.HealthBarFill
				setPos(d, "HealthBarFill", fill, barX, maxY - fillH)
				setSize(d, "HealthBarFill", fill, barWidth, fillH)
				setVisible(d, "HealthBarFill", true)

				local colorIndex = 1
				if ratio <= 0.25 then
					colorIndex = 3
				elseif ratio <= 0.5 then
					colorIndex = 2
				end
				if d._healthColorIndex ~= colorIndex then
					d._healthColorIndex = colorIndex
					if colorIndex == 1 then
						fill.Color = HEALTH_GREEN
					elseif colorIndex == 2 then
						fill.Color = HEALTH_YELLOW
					else
						fill.Color = HEALTH_RED
					end
				end
			else
				setVisible(d, "HealthBarFill", false)
			end
		else
			setVisible(d, "HealthBarBG", false)
			setVisible(d, "HealthBarFill", false)
		end

		if S.playerTracers then
			local viewport = cam.ViewportSize
			setSegment(d._tracerCache, 1, d.Tracer, viewport.X * 0.5, viewport.Y, centerX, minY)
			setVisible(d, "Tracer", true)
		else
			setVisible(d, "Tracer", false)
		end

		if S.playerHeadDots then
			local head = d._head
			if head and head.Parent then
				local headScreen, headVisible = worldToViewportPoint(cam, head.Position)
				if headVisible then
					setPos(d, "HeadDot", d.HeadDot, headScreen.X, headScreen.Y)
					setVisible(d, "HeadDot", true)
				else
					setVisible(d, "HeadDot", false)
				end
			else
				setVisible(d, "HeadDot", false)
			end
		else
			setVisible(d, "HeadDot", false)
		end

		if S.playerSkeletons then
			if not d._rigParts then
				local now = os_clock()
				if now >= d._rigNext then
					d._rigNext = now + 1
					local parts, pairsList, count = resolveRig(character)
					if parts then
						d._rigParts, d._rigPairs, d._rigPartCount = parts, pairsList, count
						d._skelSX, d._skelSY, d._skelSV = {}, {}, {}
					end
				end
			end
			if d._rigParts then
				updateSkeleton(d, cam)
			else
				hideSkeleton(d)
			end
		else
			hideSkeleton(d)
		end

		if S.playerHighlights then
			local hl = ensureHighlight(d, character)
			if hl then
				if d._hlFillTrans ~= S.highlightFillTransparency then
					d._hlFillTrans = S.highlightFillTransparency
					hl.FillTransparency = S.highlightFillTransparency
				end
				if d._hlOutlineTrans ~= S.highlightOutlineTransparency then
					d._hlOutlineTrans = S.highlightOutlineTransparency
					hl.OutlineTransparency = S.highlightOutlineTransparency
				end
				if not d._highlightOn then
					d._highlightOn = true
					hl.Enabled = true
				end
			end
		elseif d.Highlight then
			d.Highlight:Destroy()
			d.Highlight = nil
			d._highlightOn = false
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
		local boxW, boxH = maxX - minX, maxY - minY

		if S.instanceBoxes then
			setPos(d, "Box", d.Box, minX, minY)
			setSize(d, "Box", d.Box, boxW, boxH)
		end
		setVisible(d, "Box", S.instanceBoxes)

		if S.instanceNameTags then
			setPos(d, "NameTag", d.NameTag, centerX, minY - 20)
		end
		setVisible(d, "NameTag", S.instanceNameTags)

		if S.instanceDistances then
			local dist = math_floor(distance)
			if dist ~= d._dist then
				d._dist = dist
				d.Distance.Text = "[" .. dist .. "m]"
			end
			setPos(d, "Distance", d.Distance, centerX, maxY + 5)
		end
		setVisible(d, "Distance", S.instanceDistances)

		if S.instanceTracers then
			local viewport = cam.ViewportSize
			setSegment(d._tracerCache, 1, d.Tracer, viewport.X * 0.5, viewport.Y, centerX, minY)
			setVisible(d, "Tracer", true)
		else
			setVisible(d, "Tracer", false)
		end

		if S.instanceHeadDots then
			local centerScreen, centerVisible = worldToViewportPoint(cam, pp)
			if centerVisible then
				setPos(d, "HeadDot", d.HeadDot, centerScreen.X, centerScreen.Y)
				setVisible(d, "HeadDot", true)
			else
				setVisible(d, "HeadDot", false)
			end
		else
			setVisible(d, "HeadDot", false)
		end
	end

	-- Player management -------------------------------------------------------

	local function addPlayerInternal(self, player, color, explicit, auto)
		if not player or player == ESP_LocalPlayer then return nil end
		if self.Players[player] then return self.DrawingObjects[player] end

		local baseColor = color or WHITE
		local d = createDrawings(baseColor)
		d._baseColor = baseColor
		d._customColor = color or nil
		d._explicit = explicit == true
		d._auto = auto == true
		d._trackers = {}
		d.NameTag.Text = player.Name
		d._nameText = player.Name

		self.DrawingObjects[player] = d
		self.Players[player] = true

		-- Populate team/wanted info and effective color before the first frame.
		refreshTeamState(player, d)

		local conns = self.Connections[player]
		if not conns then
			conns = {}
			self.Connections[player] = conns
		end

		local function refreshCurrent()
			local current = self.DrawingObjects[player]
			if current then refreshTeamState(player, current) end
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

		table_insert(conns, player:GetPropertyChangedSignal("Team"):Connect(refreshCurrent))

		table_insert(conns, player.ChildAdded:Connect(function(child)
			if child.Name == "Is_Wanted" then refreshCurrent() end
		end))
		table_insert(conns, player.ChildRemoved:Connect(function(child)
			if child.Name == "Is_Wanted" then refreshCurrent() end
		end))
		if player.GetAttributeChangedSignal then
			table_insert(conns, player:GetAttributeChangedSignal("Is_Wanted"):Connect(refreshCurrent))
		end

		return d
	end

	function ESP:AddPlayer(player, color)
		if not player or player == ESP_LocalPlayer then return end
		local d = self.DrawingObjects[player]
		if d then
			d._explicit = true
			if color then self:SetPlayerColor(player, color) end
			return d
		end
		return addPlayerInternal(self, player, color, true, false)
	end

	function ESP:RemovePlayer(player)
		if self.Players[player] then
			cleanupDrawings(player)
			cleanupConnections(player)
			self.Players[player] = nil
		end
	end

	function ESP:SetPlayerColor(player, color)
		if not color then return end
		local d = self.DrawingObjects[player]
		if not d then return end
		d._customColor = color
		applyPlayerColor(d, color)
	end

	-- Hides or shows every player classified as teamName. Use "Criminal" for
	-- wanted players and "No Team" for unassigned players.
	function ESP:SetTeamHidden(teamName, hidden)
		if not teamName then return end
		if hidden then
			self.Settings.hiddenTeams[teamName] = true
		else
			self.Settings.hiddenTeams[teamName] = nil
		end
	end

	-- Re-applies automatic team colors to players that do not have a custom color.
	function ESP:RefreshTeamColors()
		for player in pairs(self.Players) do
			local d = self.DrawingObjects[player]
			if d and not d._customColor then
				refreshTeamState(player, d)
			end
		end
	end

	-- Team tracking -----------------------------------------------------------

	function ESP:AddTeam(teamName, color, useTeamColor)
		if not teamName then return end
		if self.TeamTrackers[teamName] then return end -- already tracking

		local predicate

		if teamName == "Criminal" then
			color = color or CRIMINAL_COLOR
			predicate = function(player)
				return isWanted(player)
			end
		elseif teamName == "Civilian" then
			predicate = function(player)
				return not isWanted(player)
					and player.Team ~= nil
					and player.Team.Name == "Civilian"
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
				return not isWanted(player) and player.Team == teamObject
			end
		end

		color = color or WHITE

		local tracker = {
			color = color,
			predicate = predicate,
			playerConns = {},
		}
		self.TeamTrackers[teamName] = tracker

		local function sync(player)
			if player == ESP_LocalPlayer then return end

			local d = self.DrawingObjects[player]
			if predicate(player) then
				if not d then
					d = addPlayerInternal(self, player, nil, false, false)
				end
				if d then
					d._trackers[teamName] = true
					refreshTrackerColor(player, d)
				end
			elseif d then
				d._trackers[teamName] = nil
				if not d._explicit and next(d._trackers) == nil then
					self:RemovePlayer(player)
				else
					refreshTrackerColor(player, d)
				end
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

			-- Every team classification can change when Is_Wanted is added/removed.
			table_insert(conns, player.ChildAdded:Connect(function(child)
				if child.Name == "Is_Wanted" then sync(player) end
			end))
			table_insert(conns, player.ChildRemoved:Connect(function(child)
				if child.Name == "Is_Wanted" then sync(player) end
			end))
			if player.GetAttributeChangedSignal then
				table_insert(conns, player:GetAttributeChangedSignal("Is_Wanted"):Connect(function()
					sync(player)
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

			local d = self.DrawingObjects[player]
			if d then
				d._trackers[teamName] = nil
				if not d._explicit and next(d._trackers) == nil then
					self:RemovePlayer(player)
				else
					refreshTrackerColor(player, d)
				end
			end
		end

		-- Once no team filters remain, restore the default auto-tracked state.
		if next(self.TeamTrackers) == nil then
			for _, player in ipairs(ESP_Players:GetPlayers()) do
				if player ~= ESP_LocalPlayer and not self.Players[player] then
					addPlayerInternal(self, player, nil, false, true)
				end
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

		color = color or WHITE

		local d = createDrawings(color)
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
			local lines = d._skelLines
			if lines then
				for i = 1, #lines do
					lines[i].Thickness = thickness
				end
			end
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
		addPlayerInternal(ESP, player, nil, false, true)
	end
	ESP._global.autoAdd = ESP_Players.PlayerAdded:Connect(function(player)
		if next(ESP.TeamTrackers) == nil then
			addPlayerInternal(ESP, player, nil, false, true)
		end
	end)

	-- Render loop -------------------------------------------------------------

	local lastUpdate = 0
	local hidden = true
	local lastTeamColors = ESP.Settings.playerTeamColors

	local function hideEverything()
		for _, d in pairs(ESP.DrawingObjects) do
			hideAll(d)
		end
	end

	local function renderESP()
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

		-- Re-read the camera every frame. ERLC's weapon controller edits
		-- workspace.CurrentCamera.CFrame directly (recoil spring and aim offset)
		-- from RenderStepped. PreRender fires after RenderStepped, so the camera
		-- read here is the final one used to render the frame.
		local cam = Workspace.CurrentCamera or camera
		if cam then camera = cam end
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

		if S.playerTeamColors ~= lastTeamColors then
			lastTeamColors = S.playerTeamColors
			ESP:RefreshTeamColors()
		end

		local localPos = localRoot.Position
		local localTeam = ESP_LocalPlayer.Team
		local localWanted = isWanted(ESP_LocalPlayer)

		local anyPlayer = S.playerBoxes or S.playerBoxFill or S.playerNameTags or S.playerTeamNames
			or S.playerCombatFlag or S.playerSkeletons or S.playerHealthBars or S.playerHealthText
			or S.playerTools or S.playerDistances or S.playerHeadDots or S.playerTracers
			or S.playerHighlights
		for player in pairs(ESP.Players) do
			local d = ESP.DrawingObjects[player]
			if d then
				if anyPlayer then
					updatePlayer(player, d, cam, localPos, S, localCharacter, localTeam, localWanted)
				else
					hideAll(d)
				end
			end
		end

		local anyInstance = S.instanceBoxes or S.instanceNameTags or S.instanceDistances
			or S.instanceHeadDots or S.instanceTracers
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
	end

	-- Frame order: BindToRenderStep callbacks -> RenderStepped -> PreRender.
	-- ERLC applies its aim/recoil camera changes in RenderStepped, so render on
	-- PreRender to project with the camera CFrame actually used for the frame.
	if RunService.PreRender then
		ESP._global.render = RunService.PreRender:Connect(renderESP)
	elseif RunService.RenderStepped then
		ESP._global.render = RunService.RenderStepped:Connect(renderESP)
	elseif RunService.BindToRenderStep and Enum.RenderPriority then
		local bindName = "ERLC_ESP_Render"
		RunService:BindToRenderStep(bindName, Enum.RenderPriority.Last.Value + 1, renderESP)
		ESP._global.render = {
			Disconnect = function()
				RunService:UnbindFromRenderStep(bindName)
			end,
		}
	end

	return ESP
end

return buildESP()
