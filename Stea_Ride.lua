local Players = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")
local HttpService = game:GetService("HttpService")

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- ==========================================
-- CẤU HÌNH PATH36, PATH37 & HOP NHANH
-- ==========================================
local PATH_36_NAME = "Path36"
local CAGE_36_NAME = "PrimordialCage"

local PATH_37_NAME = "Path37"
local CAGE_37_NAME = "TranscendentCage"

local SCAN_WAIT_SECONDS = 1.5
local HOP_RETRY_DELAY = 0.5

local RAW_SCRIPT_URL = "https://raw.githubusercontent.com/sthfun369/Steal-And-Ride/refs/heads/main/Stea_Ride.lua"
local AUTO_START_HOP_ON_TELEPORT = true

local TP_LOCATIONS = {
	{ name = "Back", pos = Vector3.new(11989, 4, -495), color = Color3.fromRGB(120, 145, 215) },
	{ name = "NewZone", pos = Vector3.new(11945, 4, -11458), color = Color3.fromRGB(70, 165, 195) },
	{ name = "Path37", pos = Vector3.new(11987, 9, -13353), color = Color3.fromRGB(165, 105, 215) },
}

local MODES = { "OR_36_37", "AND_36_37", "ONLY_36", "ONLY_37" }
local MODE_LABELS = {
	OR_36_37 = "ĐK: P36 hoặc P37",
	AND_36_37 = "ĐK: Cả P36 & P37",
	ONLY_36 = "ĐK: Chỉ P36",
	ONLY_37 = "ĐK: Chỉ P37",
}

local savedMode = (getgenv and getgenv().PATH_HOP_MODE) or nil
local shouldAutoStart = (getgenv and getgenv().AUTO_HOP_BOOT == true) and true or false
if getgenv then
	getgenv().AUTO_HOP_BOOT = nil
end

local currentMode = MODE_LABELS[savedMode] and savedMode or "OR_36_37"

local function saveModeToEnv()
	if getgenv then
		getgenv().PATH_HOP_MODE = currentMode
	end
end
saveModeToEnv()

local HopState = {
	Enabled = shouldAutoStart,
	Status = shouldAutoStart and ("Chờ " .. SCAN_WAIT_SECONDS .. "s quét...") or "Sẵn sàng",
}

local visitedServers = {
	[game.JobId] = true,
}

local function cleanStr(str)
	return string.lower(tostring(str or "")):gsub("%s+", "")
end

local function teleportTo(targetPos)
	local char = LocalPlayer.Character
	if not char then return end

	local root = char:FindFirstChild("HumanoidRootPart")
	local safePos = targetPos + Vector3.new(0, 3, 0)

	if root then
		root.AssemblyLinearVelocity = Vector3.zero
		root.AssemblyAngularVelocity = Vector3.zero
		root.CFrame = CFrame.new(safePos)
	elseif char.PrimaryPart then
		char:PivotTo(CFrame.new(safePos))
	end
end

local function scanPathCages(pathName)
	local countsByType = {}
	local totalInRegion = 0

	local pathsFolder = Workspace:FindFirstChild("Paths")
	if not pathsFolder then
		return false, 0, countsByType, "Thiếu Paths"
	end

	local pathObj = pathsFolder:FindFirstChild(pathName)
	if not pathObj then
		return false, 0, countsByType, "Thiếu " .. pathName
	end

	local cagesFolder = pathObj:FindFirstChild("Cages")
	local scanRoot = cagesFolder or pathObj
	local counted = {}

	for _, obj in ipairs(scanRoot:GetDescendants()) do
		if not counted[obj] and (obj:IsA("Model") or obj:IsA("Folder")) then
			if string.find(cleanStr(obj.Name), "cage", 1, true) then
				counted[obj] = true
				totalInRegion += 1
				countsByType[obj.Name] = (countsByType[obj.Name] or 0) + 1
			end
		end
	end

	return true, totalInRegion, countsByType, nil
end

local function hasCageInPath(pathName, targetCageName)
	local foundPath, _, countsByType = scanPathCages(pathName)
	if not foundPath then
		return false, 0
	end

	for cageName, count in pairs(countsByType) do
		if count > 0 and cleanStr(cageName) == cleanStr(targetCageName) then
			return true, count
		end
	end

	return false, 0
end

local function checkHopConditionMet()
	local ok36, c36 = hasCageInPath(PATH_36_NAME, CAGE_36_NAME)
	local ok37, c37 = hasCageInPath(PATH_37_NAME, CAGE_37_NAME)

	if currentMode == "OR_36_37" then
		local hits = {}
		if ok36 then table.insert(hits, string.format("P36:%s(%d)", CAGE_36_NAME, c36)) end
		if ok37 then table.insert(hits, string.format("P37:%s(%d)", CAGE_37_NAME, c37)) end
		return #hits > 0, table.concat(hits, " + ")
	elseif currentMode == "AND_36_37" then
		if ok36 and ok37 then
			return true, string.format("P36(%d) & P37(%d)", c36, c37)
		end
		return false, ""
	elseif currentMode == "ONLY_36" then
		return ok36, ok36 and string.format("P36:%s(%d)", CAGE_36_NAME, c36) or ""
	elseif currentMode == "ONLY_37" then
		return ok37, ok37 and string.format("P37:%s(%d)", CAGE_37_NAME, c37) or ""
	end

	return false, ""
end

local function formatPathSummary(pathName, targetCage)
	local foundPath, totalInRegion, countsByType, errMsg = scanPathCages(pathName)
	if not foundPath then
		return string.format("%s: %s", pathName, errMsg or "Không có")
	end
	local targetCount = 0
	for cageName, count in pairs(countsByType) do
		if cleanStr(cageName) == cleanStr(targetCage) then
			targetCount += count
		end
	end
	return string.format("%s: %s=%d (Tổng %d)", pathName, targetCage, targetCount, totalInRegion)
end

local function queueSelfOnTeleport()
	if RAW_SCRIPT_URL == "" then
		return
	end
	local queueFn = (syn and syn.queue_on_teleport) or queue_on_teleport or (fluxus and fluxus.queue_on_teleport)
	if not queueFn then
		return
	end

	saveModeToEnv()

	local payload = string.format([[
		task.wait(0.8)
		if getgenv then
			getgenv().AUTO_HOP_BOOT = %s
			getgenv().PATH_HOP_MODE = %q
		end
		loadstring(game:HttpGet(%q))()
	]], tostring(AUTO_START_HOP_ON_TELEPORT), currentMode, RAW_SCRIPT_URL)

	pcall(function()
		queueFn(payload)
	end)
end

local function hopToOtherServer()
	HopState.Status = "Hop nhanh..."
	local cursor = ""
	local servers = {}

	for _ = 1, 2 do
		local url = string.format(
			"https://games.roblox.com/v1/games/%d/servers/Public?sortOrder=Asc&limit=100%s",
			game.PlaceId,
			cursor ~= "" and ("&cursor=" .. HttpService:UrlEncode(cursor)) or ""
		)

		local ok, raw = pcall(function()
			return game:HttpGet(url)
		end)
		if not ok or not raw then
			break
		end

		local decodedOk, body = pcall(function()
			return HttpService:JSONDecode(raw)
		end)
		if not decodedOk or type(body) ~= "table" or type(body.data) ~= "table" then
			break
		end

		for _, srv in ipairs(body.data) do
			local jobId = tostring(srv.id or "")
			local playing = tonumber(srv.playing) or 0
			local maxPlayers = tonumber(srv.maxPlayers) or 0
			if jobId ~= "" and not visitedServers[jobId] and maxPlayers > 0 and playing < maxPlayers then
				table.insert(servers, jobId)
			end
		end

		if #servers >= 25 then
			break
		end

		if body.nextPageCursor and tostring(body.nextPageCursor) ~= "" then
			cursor = tostring(body.nextPageCursor)
		else
			break
		end
	end

	if #servers == 0 then
		HopState.Status = "Hết server mới, thử lại..."
		return
	end

	local nextJobId = servers[math.random(1, #servers)]
	visitedServers[nextJobId] = true
	HopState.Status = "Đang hop..."
	queueSelfOnTeleport()

	pcall(function()
		TeleportService:TeleportToPlaceInstance(game.PlaceId, nextJobId, LocalPlayer)
	end)
end

-- ==========================================
-- GIAO DIỆN GỌN: 1 NÚT HOP + 1 NÚT ĐIỀU KIỆN
-- ==========================================
if PlayerGui:FindFirstChild("Path36_37HopGui") then
	PlayerGui.Path36_37HopGui:Destroy()
end

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "Path36_37HopGui"
ScreenGui.ResetOnSpawn = false
ScreenGui.Parent = PlayerGui

local FULL_WIDTH = 315
local FULL_HEIGHT = 258
local HEADER_HEIGHT = 32

local MainFrame = Instance.new("Frame")
MainFrame.Size = UDim2.new(0, FULL_WIDTH, 0, FULL_HEIGHT)
MainFrame.Position = UDim2.new(0.04, 0, 0.18, 0)
MainFrame.BackgroundColor3 = Color3.fromRGB(20, 22, 28)
MainFrame.BorderSizePixel = 0
MainFrame.Active = true
MainFrame.Draggable = true
MainFrame.Parent = ScreenGui
Instance.new("UICorner", MainFrame).CornerRadius = UDim.new(0, 10)

local Header = Instance.new("Frame")
Header.Size = UDim2.new(1, 0, 0, HEADER_HEIGHT)
Header.BackgroundColor3 = Color3.fromRGB(30, 33, 42)
Header.BorderSizePixel = 0
Header.Parent = MainFrame
Instance.new("UICorner", Header).CornerRadius = UDim.new(0, 10)

local TitleLabel = Instance.new("TextLabel")
TitleLabel.Size = UDim2.new(1, -64, 1, 0)
TitleLabel.Position = UDim2.new(0, 10, 0, 0)
TitleLabel.BackgroundTransparency = 1
TitleLabel.Text = "PATH36 & PATH37 • HOP"
TitleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
TitleLabel.Font = Enum.Font.GothamBold
TitleLabel.TextSize = 11
TitleLabel.TextXAlignment = Enum.TextXAlignment.Left
TitleLabel.Parent = Header

local isMinimized = false
local MinBtn = Instance.new("TextButton")
MinBtn.Size = UDim2.new(0, 22, 0, 22)
MinBtn.Position = UDim2.new(1, -52, 0.5, -11)
MinBtn.BackgroundColor3 = Color3.fromRGB(50, 55, 70)
MinBtn.Text = "-"
MinBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
MinBtn.Font = Enum.Font.GothamBold
MinBtn.TextSize = 14
MinBtn.Parent = Header
Instance.new("UICorner", MinBtn).CornerRadius = UDim.new(0, 6)

local CloseBtn = Instance.new("TextButton")
CloseBtn.Size = UDim2.new(0, 22, 0, 22)
CloseBtn.Position = UDim2.new(1, -26, 0.5, -11)
CloseBtn.BackgroundColor3 = Color3.fromRGB(190, 55, 55)
CloseBtn.Text = "X"
CloseBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
CloseBtn.Font = Enum.Font.GothamBold
CloseBtn.TextSize = 11
CloseBtn.Parent = Header
Instance.new("UICorner", CloseBtn).CornerRadius = UDim.new(0, 6)

local BodyFrame = Instance.new("Frame")
BodyFrame.Size = UDim2.new(1, -16, 1, -40)
BodyFrame.Position = UDim2.new(0, 8, 0, 36)
BodyFrame.BackgroundTransparency = 1
BodyFrame.Parent = MainFrame

local TpGrid = Instance.new("Frame")
TpGrid.Size = UDim2.new(1, 0, 0, 56)
TpGrid.BackgroundTransparency = 1
TpGrid.Parent = BodyFrame

local GridLayout = Instance.new("UIGridLayout")
GridLayout.CellSize = UDim2.new(0.485, 0, 0, 26)
GridLayout.CellPadding = UDim2.new(0.03, 0, 0, 4)
GridLayout.SortOrder = Enum.SortOrder.LayoutOrder
GridLayout.Parent = TpGrid

for i, loc in ipairs(TP_LOCATIONS) do
	local tpBtn = Instance.new("TextButton")
	tpBtn.Size = UDim2.new(0.485, 0, 0, 26)
	tpBtn.BackgroundColor3 = loc.color
	tpBtn.Text = "TP: " .. loc.name
	tpBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	tpBtn.Font = Enum.Font.GothamBold
	tpBtn.TextSize = 10
	tpBtn.LayoutOrder = i
	tpBtn.Parent = TpGrid
	Instance.new("UICorner", tpBtn).CornerRadius = UDim.new(0, 6)

	tpBtn.MouseButton1Click:Connect(function()
		teleportTo(loc.pos)
	end)
end

-- 1 nút Auto Hop + 1 nút chọn điều kiện (P36 hoặc P37 / Cả 2 / Chỉ 36 / Chỉ 37)
local HopBtn = Instance.new("TextButton")
HopBtn.Size = UDim2.new(0.56, 0, 0, 30)
HopBtn.Position = UDim2.new(0, 0, 0, 62)
HopBtn.BackgroundColor3 = HopState.Enabled and Color3.fromRGB(38, 155, 105) or Color3.fromRGB(55, 65, 85)
HopBtn.Text = HopState.Enabled and "Auto Hop: BẬT" or "Auto Hop: TẮT"
HopBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
HopBtn.Font = Enum.Font.GothamBold
HopBtn.TextSize = 10
HopBtn.Parent = BodyFrame
Instance.new("UICorner", HopBtn).CornerRadius = UDim.new(0, 6)

local ModeBtn = Instance.new("TextButton")
ModeBtn.Size = UDim2.new(0.42, 0, 0, 30)
ModeBtn.Position = UDim2.new(0.58, 0, 0, 62)
ModeBtn.BackgroundColor3 = Color3.fromRGB(85, 65, 145)
ModeBtn.Text = MODE_LABELS[currentMode]
ModeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
ModeBtn.Font = Enum.Font.GothamBold
ModeBtn.TextSize = 9
ModeBtn.Parent = BodyFrame
Instance.new("UICorner", ModeBtn).CornerRadius = UDim.new(0, 6)

local StatusLabel = Instance.new("TextLabel")
StatusLabel.Size = UDim2.new(1, 0, 0, 18)
StatusLabel.Position = UDim2.new(0, 2, 0, 96)
StatusLabel.BackgroundTransparency = 1
StatusLabel.Text = "Trạng thái: " .. HopState.Status
StatusLabel.TextColor3 = Color3.fromRGB(130, 215, 255)
StatusLabel.Font = Enum.Font.GothamBold
StatusLabel.TextSize = 10
StatusLabel.TextTruncate = Enum.TextTruncate.AtEnd
StatusLabel.TextXAlignment = Enum.TextXAlignment.Left
StatusLabel.Parent = BodyFrame

local ScanCard = Instance.new("Frame")
ScanCard.Size = UDim2.new(1, 0, 0, 96)
ScanCard.Position = UDim2.new(0, 0, 0, 118)
ScanCard.BackgroundColor3 = Color3.fromRGB(28, 31, 40)
ScanCard.BorderSizePixel = 0
ScanCard.Parent = BodyFrame
Instance.new("UICorner", ScanCard).CornerRadius = UDim.new(0, 8)

local ScanDetail = Instance.new("TextLabel")
ScanDetail.Size = UDim2.new(1, -16, 1, -12)
ScanDetail.Position = UDim2.new(0, 8, 0, 6)
ScanDetail.BackgroundTransparency = 1
ScanDetail.Text = "Đang quét Path36 & Path37..."
ScanDetail.TextColor3 = Color3.fromRGB(215, 222, 235)
ScanDetail.Font = Enum.Font.GothamSemibold
ScanDetail.TextSize = 11
ScanDetail.TextWrapped = true
ScanDetail.TextXAlignment = Enum.TextXAlignment.Left
ScanDetail.TextYAlignment = Enum.TextYAlignment.Top
ScanDetail.Parent = ScanCard

-- ==========================================
-- SỰ KIỆN NÚT & VÒNG LẶP QUÉT / HOP NHANH
-- ==========================================
local function refreshUI()
	local line36 = formatPathSummary(PATH_36_NAME, CAGE_36_NAME)
	local line37 = formatPathSummary(PATH_37_NAME, CAGE_37_NAME)
	ScanDetail.Text = "• " .. line36 .. "\n• " .. line37
	StatusLabel.Text = "Trạng thái: " .. HopState.Status
end

ModeBtn.MouseButton1Click:Connect(function()
	local idx = table.find(MODES, currentMode) or 1
	currentMode = MODES[(idx % #MODES) + 1]
	ModeBtn.Text = MODE_LABELS[currentMode]
	saveModeToEnv()
	refreshUI()
end)

HopBtn.MouseButton1Click:Connect(function()
	HopState.Enabled = not HopState.Enabled
	HopBtn.Text = HopState.Enabled and "Auto Hop: BẬT" or "Auto Hop: TẮT"
	HopBtn.BackgroundColor3 = HopState.Enabled and Color3.fromRGB(38, 155, 105) or Color3.fromRGB(55, 65, 85)
	HopState.Status = HopState.Enabled and ("Chờ " .. SCAN_WAIT_SECONDS .. "s quét...") or "Đã tắt"
	refreshUI()
end)

MinBtn.MouseButton1Click:Connect(function()
	isMinimized = not isMinimized
	BodyFrame.Visible = not isMinimized
	MinBtn.Text = isMinimized and "+" or "-"
	MainFrame.Size = isMinimized and UDim2.new(0, FULL_WIDTH, 0, HEADER_HEIGHT) or UDim2.new(0, FULL_WIDTH, 0, FULL_HEIGHT)
end)

CloseBtn.MouseButton1Click:Connect(function()
	HopState.Enabled = false
	ScreenGui:Destroy()
end)

refreshUI()

task.spawn(function()
	while ScreenGui.Parent do
		task.wait(0.5)
		refreshUI()
	end
end)

task.spawn(function()
	local enterTime = os.clock()
	while ScreenGui.Parent do
		task.wait(0.4)
		if HopState.Enabled then
			local elapsed = os.clock() - enterTime
			if elapsed < SCAN_WAIT_SECONDS then
				HopState.Status = string.format("Chờ load: %.1fs", SCAN_WAIT_SECONDS - elapsed)
			else
				local met, summary = checkHopConditionMet()
				if met then
					HopState.Enabled = false
					HopBtn.Text = "Auto Hop: TẮT"
					HopBtn.BackgroundColor3 = Color3.fromRGB(55, 65, 85)
					HopState.Status = "Đã dừng! Có: " .. summary
					refreshUI()
				else
					HopState.Status = "Chưa đạt ĐK, đang hop..."
					refreshUI()
					task.wait(HOP_RETRY_DELAY)
					if HopState.Enabled and ScreenGui.Parent then
						hopToOtherServer()
						enterTime = os.clock()
					end
				end
			end
		end
	end
end)
