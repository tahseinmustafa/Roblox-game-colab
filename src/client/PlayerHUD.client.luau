local Players = game:GetService("Players")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Keep the HUD when the player respawns.
local gui = Instance.new("ScreenGui")
gui.Name = "PlayerHUD"
gui.ResetOnSpawn = false
gui.Parent = playerGui

local button = Instance.new("TextButton")
button.Name = "CommandButton"
button.AnchorPoint = Vector2.new(0, 1)
button.Position = UDim2.new(0, 16, 1, -16)
button.Size = UDim2.fromOffset(150, 44)
button.BackgroundColor3 = Color3.fromRGB(48, 78, 62)
button.TextColor3 = Color3.fromRGB(255, 255, 255)
button.Font = Enum.Font.GothamBold
button.TextSize = 16
button.Text = "Command"
button.Parent = gui

local panel = Instance.new("Frame")
panel.Name = "CommandPanel"
panel.AnchorPoint = Vector2.new(0, 1)
panel.Position = UDim2.new(0, 16, 1, -68)
panel.Size = UDim2.fromOffset(230, 96)
panel.BackgroundColor3 = Color3.fromRGB(30, 38, 35)
panel.BorderSizePixel = 0
panel.Visible = false
panel.Parent = gui

-- Reuse this helper to add more lines to the panel.
local function addLabel(name, text, top)
    local label = Instance.new("TextLabel")
    label.Name = name
    label.Position = UDim2.fromOffset(12, top)
    label.Size = UDim2.new(1, -24, 0, 30)
    label.BackgroundTransparency = 1
    label.TextColor3 = Color3.fromRGB(240, 240, 230)
    label.Font = Enum.Font.Gotham
    label.TextSize = 16
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.Text = text
    label.Parent = panel
    return label
end

addLabel("PlayerName", player.DisplayName, 12)
local goldLabel = addLabel("GoldLabel", "Gold: —", 50)

-- Activated works for mouse clicks, touch, and gamepad.
button.Activated:Connect(function()
    panel.Visible = not panel.Visible
    button.Text = panel.Visible and "Close" or "Command"
end)

-- The menu works even if you haven't added the gold system yet.
local function watchGold(stat)
    if stat.Name == "Gold" and stat:IsA("IntValue") then
        goldLabel.Text = "Gold: " .. stat.Value
        stat.Changed:Connect(function(value)
            goldLabel.Text = "Gold: " .. value
        end)
    end
end

local stats = player:WaitForChild("leaderstats")
stats.ChildAdded:Connect(watchGold)

local gold = stats:FindFirstChild("Gold")
if gold then
    watchGold(gold)
end