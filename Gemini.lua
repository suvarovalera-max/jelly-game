-- =======================================================
--       UNIVERSAL GEMINI AI ASSISTANT FOR DELTA
-- =======================================================

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local CoreGui = game:GetService("CoreGui")
local LocalPlayer = Players.LocalPlayer

-- Проверка HTTP функций исполнителя
local request = (syn and syn.request) or (http and http.request) or http_request or (fluxus and fluxus.request) or request
if not request then
    warn("Ваш исполнитель не поддерживает HTTP-запросы через request()")
    return
end

-- Загрузка интерфейса Rayfield
local Rayfield = loadstring(game:HttpGet('https://sirius.menu/rayfield'))()

-- Переменные состояния
local GEMINI_API_KEY = ""
local selectedModel = "gemini-1.5-flash"
local includeWorkspace = true
local includePlayerStats = true
local scanDepth = 2
local conversationHistory = {}

local models = {
    ["Gemini 1.5 Flash (Стандарт)"]     = "gemini-1.5-flash",
    ["Gemini 2.0 Flash (Experimental)"]  = "gemini-2.0-flash-exp",
    ["Gemini 1.5 Flash-8B (Быстрая)"]    = "gemini-1.5-flash-8b",
    ["Gemini 1.0 Flash"]                 = "gemini-1.0-flash"
}

-- Функция глубокого сканирования Workspace
local function getWorkspaceSummary(parent, depth)
    depth = depth or 1
    if depth > scanDepth then return "" end

    local summary = {}
    local myPos = (LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")) and LocalPlayer.Character.HumanoidRootPart.Position or nil

    for _, child in ipairs(parent:GetChildren()) do
        -- Исключаем ландшафт и служебные объекты для экономии токенов
        if child ~= Workspace.CurrentCamera and child.Name ~= "Terrain" then
            local info = "- " .. child.Name .. " [" .. child.ClassName .. "]"
            
            -- Если это объект с координатами, считаем дистанцию
            if myPos then
                local pos = nil
                if child:IsA("BasePart") then pos = child.Position
                elseif child:IsA("Model") and child.PrimaryPart then pos = child.PrimaryPart.Position end
                
                if pos then
                    local dist = math.floor((pos - myPos).Magnitude)
                    info = info .. string.format(" (Дистанция: %dm)", dist)
                end
            end

            table.insert(summary, info)

            -- Рекурсивный обход детей
            if #child:GetChildren() > 0 and depth < scanDepth then
                local subData = getWorkspaceSummary(child, depth + 1)
                if subData ~= "" then
                    table.insert(summary, subData)
                end
            end
        end
    end
    return table.concat(summary, "\n")
end

-- Функция сбора данных об игроке
local function getPlayerData()
    local stats = {}
    table.insert(stats, "Никнейм игрока: " .. LocalPlayer.Name)
    
    if LocalPlayer.Character then
        local char = LocalPlayer.Character
        local hum = char:FindFirstChildOfClass("Humanoid")
        local hrp = char:FindFirstChild("HumanoidRootPart")

        if hum then
            table.insert(stats, string.format("Здоровье: %d/%d", math.floor(hum.Health), math.floor(hum.MaxHealth)))
            table.insert(stats, "Состояние: " .. tostring(hum:GetState().Name))
        end

        if hrp then
            local p = hrp.Position
            table.insert(stats, string.format("Координаты: X=%.1f, Y=%.1f, Z=%.1f", p.X, p.Y, p.Z))
        end

        -- Инвентарь / Инструменты в руках
        local tools = {}
        for _, item in ipairs(char:GetChildren()) do
            if item:IsA("Tool") then table.insert(tools, item.Name) end
        end
        for _, item in ipairs(LocalPlayer.Backpack:GetChildren()) do
            if item:IsA("Tool") then table.insert(tools, item.Name) end
        end
        if #tools > 0 then
            table.insert(stats, "Инвентарь/Оружие: " .. table.concat(tools, ", "))
        end
    end

    return table.concat(stats, "\n")
end

-- Основная функция отправки в Gemini API
local function sendGeminiRequest(userPrompt)
    if GEMINI_API_KEY == "" or #GEMINI_API_KEY < 10 then
        return "⚠️ Ошибка: Введите корректный Gemini API Key во вкладке Настройки!"
    end

    local url = string.format("https://generativelanguage.googleapis.com/v1beta/models/%s:generateContent?key=%s", selectedModel, GEMINI_API_KEY)
    
    -- Собираем полный контекст для Gemini
    local contextParts = {}
    
    if includePlayerStats then
        table.insert(contextParts, "=== ИНФОРМАЦИЯ ОБ ИГРОКЕ ===\n" .. getPlayerData())
    end
    
    if includeWorkspace then
        table.insert(contextParts, "=== ОБЗОP WORKSPACE (ОБЪЕКТЫ ИГРЫ) ===\n" .. getWorkspaceSummary(Workspace, 1))
    end
    
    table.insert(contextParts, "=== ВОПРОС ИГРОКА ===\n" .. userPrompt)

    local fullPrompt = table.concat(contextParts, "\n\n")

    -- Формируем историю диалога
    table.insert(conversationHistory, {
        role = "user",
        parts = {{ text = fullPrompt }}
    })

    local payload = {
        contents = conversationHistory,
        systemInstruction = {
            parts = {{ text = "Ты — продвинутый ИИ-ассистент прямо внутри игры Roblox. Твоя задача — помогать игроку на основе переданных данных о карте, объектах Workspace и персонаже. Давай четкие и полезные советы." }}
        }
    }

    local success, response = pcall(function()
        return request({
            Url = url,
            Method = "POST",
            Headers = { ["Content-Type"] = "application/json" },
            Body = HttpService:JSONEncode(payload)
        })
    end)

    if success and response and response.Body then
        local decodeSuccess, data = pcall(function()
            return HttpService:JSONEncode(response.Body)
        end)

        if decodeSuccess and data.candidates and data.candidates[1] and data.candidates[1].content then
            local reply = data.candidates[1].content.parts[1].text
            table.insert(conversationHistory, {
                role = "model",
                parts = {{ text = reply }}
            })
            return reply
        elseif data.error then
            return "❌ Ошибка API: " .. tostring(data.error.message)
        else
            return "❌ Ошибка: Сервер вернул пустой или неверный ответ."
        end
    else
        return "❌ Ошибка сети! Проверьте ваш API-ключ или подключение к интернету."
    end
end

-- =======================================================
--                  СОЗДАНИЕ GUI ОКНА
-- =======================================================

local Window = Rayfield:CreateWindow({
    Name = "Gemini AI Helper 🤖",
    LoadingTitle = "Загрузка Gemini...",
    LoadingSubtitle = "Universal Edition for Delta",
    ConfigurationSaving = { Enabled = false },
    KeySystem = false
})

local ChatTab = Window:CreateTab("Чат 💬", 4483362458)
local SettingsTab = Window:CreateTab("Настройки ⚙️", 4483362458)

-- --- Вкладка ЧАТ ---

local OutputParagraph = ChatTab:CreateParagraph({
    Title = "Gemini AI",
    Content = "Введи API-ключ в Настройках, затем задай вопрос по игре!"
})

ChatTab:CreateInput({
    Name = "Задать вопрос ИИ:",
    PlaceholderText = "Что делать на карте? Где найти предметы?...",
    RemoveTextOnFocusLost = true,
    Callback = function(Text)
        if Text == "" then return end

        OutputParagraph:Set({
            Title = "Вы: " .. Text,
            Content = "⏳ Сканирую Workspace и отправляю запрос Gemini..."
        })

        task.spawn(function()
            local reply = sendGeminiRequest(Text)
            OutputParagraph:Set({
                Title = "Gemini (" .. selectedModel .. "):",
                Content = reply
            })
        end)
    end,
})

ChatTab:CreateButton({
    Name = "Очистить чат и контекст 🗑️",
    Callback = function()
        conversationHistory = {}
        OutputParagraph:Set({
            Title = "Gemini AI",
            Content = "История диалога сброшена!"
        })
    end,
})

-- --- Вкладка НАСТРОЙКИ ---

SettingsTab:CreateInput({
    Name = "Gemini API Key 🔑",
    PlaceholderText = "Вставь сюда ключ (AIzaSy...)",
    RemoveTextOnFocusLost = false,
    Callback = function(Text)
        GEMINI_API_KEY = string.gsub(Text, "%s+", "") -- Удаляем случайные пробелы
        Rayfield:Notify({
            Title = "Ключ сохранен",
            Content = "API Key успешно применен!",
            Duration = 3,
            Image = 4483362458
        })
    end,
})

SettingsTab:CreateDropdown({
    Name = "Выбор модели Flash",
    Options = {
        "Gemini 1.5 Flash (Стандарт)",
        "Gemini 2.0 Flash (Experimental)",
        "Gemini 1.5 Flash-8B (Быстрая)",
        "Gemini 1.0 Flash"
    },
    CurrentOption = {"Gemini 1.5 Flash (Стандарт)"},
    MultipleOptions = false,
    Callback = function(Option)
        local choice = type(Option) == "table" and Option[1] or Option
        selectedModel = models[choice] or "gemini-1.5-flash"
    end,
})

SettingsTab:CreateToggle({
    Name = "Читать Workspace (Карту)",
    CurrentValue = true,
    Callback = function(Value)
        includeWorkspace = Value
    end,
})

SettingsTab:CreateToggle({
    Name = "Читать данные Игрока (HP, Pos, Inventory)",
    CurrentValue = true,
    Callback = function(Value)
        includePlayerStats = Value
    end,
})

SettingsTab:CreateSlider({
    Name = "Глубина сканирования Workspace",
    Range = {1, 4},
    Increment = 1,
    Suffix = "уровень",
    CurrentValue = 2,
    Callback = function(Value)
        scanDepth = Value
    end,
})

Rayfield:Notify({
    Title = "Скрипт загружен!",
    Content = "Нажмите K, чтобы скрыть/открыть окно.",
    Duration = 5,
    Image = 4483362458
})
