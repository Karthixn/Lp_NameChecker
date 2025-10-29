local function logToWebhook(isAccepted, playerSrc, fivemName, discordDisplay, discordId, reason)
    if not Config.WebhookUrl or Config.WebhookUrl == "" then return end

    local status = isAccepted and "ACCEPTED" or "REJECTED"
    local color = isAccepted and 3066993 or 15158332

    local content = string.format(
        "[%s] %s (ID: %s) | FiveM: %s | Discord: %s%s",
        status,
        tostring(GetPlayerName(playerSrc) or "unknown"),
        tostring(playerSrc),
        tostring(fivemName or "unknown"),
        tostring(discordDisplay or "unknown"),
        reason and (" | Reason: " .. reason) or ""
    )

    local payload
    if Config.Webhook.UseEmbeds then
        payload = {
            username = Config.Webhook.Username,
            avatar_url = Config.Webhook.AvatarUrl,
            embeds = {{
                title = status .. " - Name Check",
                color = color,
                fields = {
                    { name = "Player ID", value = tostring(playerSrc), inline = true },
                    { name = "FiveM Name", value = tostring(fivemName or "unknown"), inline = true },
                    { name = "Discord Display", value = tostring(discordDisplay or "unknown"), inline = true },
                    { name = "Discord ID", value = tostring(discordId or "unknown"), inline = true },
                    { name = "Reason", value = tostring(reason or (isAccepted and "Names match" or "Names mismatch")), inline = false }
                },
                timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ")
            }}
        }
    else
        payload = {
            username = Config.Webhook.Username,
            avatar_url = Config.Webhook.AvatarUrl,
            content = content
        }
    end

    PerformHttpRequest(
        Config.WebhookUrl,
        function() end,
        "POST",
        json.encode(payload),
        { ["Content-Type"] = "application/json" }
    )
end

local function findDiscordIdentifier(src)
    for _, identifier in ipairs(GetPlayerIdentifiers(src)) do
        if identifier:sub(1, 8) == "discord:" then
            return identifier:sub(9)
        end
    end
    return nil
end

local function trimAndCollapseSpaces(str)
    if not str then return str end
    str = str:gsub("^%s*(.-)%s*$", "%1")
    str = str:gsub("%s+", " ")
    return str
end

local function normalizeForCompare(str)
    if not str then return str end
    if Config.TrimAndCollapseSpaces then
        str = trimAndCollapseSpaces(str)
    end
    if not Config.CaseSensitive then
        str = string.lower(str)
    end
    return str
end

local function compareNames(fivemName, discordDisplay)
    local a = normalizeForCompare(fivemName or "")
    local b = normalizeForCompare(discordDisplay or "")
    return a == b
end

local function fetchDiscordDisplayName(discordId, cb)
    if not Config.BotToken or Config.BotToken == "" then
        cb(false, nil, "missing_bot_token")
        return
    end

    local url = ("https://discord.com/api/v10/users/%s"):format(discordId)
    local headers = {
        ["Authorization"] = "Bot " .. Config.BotToken,
        ["Content-Type"] = "application/json",
        ["User-Agent"] = "FiveM-NameChecker (1.0.0)"
    }

    local attempts = 0
    local timedOut = false
    local finished = false

    local function doRequest()
        attempts = attempts + 1
        PerformHttpRequest(url, function(statusCode, body, responseHeaders)
            if finished then return end

            if statusCode == 0 then
                if attempts <= Config.Http.MaxRetries then
                    doRequest()
                else
                    finished = true
                    cb(false, nil, "network_error")
                end
                return
            end

            if statusCode == 429 and Config.Http.RetryOn429 and attempts <= Config.Http.MaxRetries + 1 then
                local retryAfter = 1000
                if responseHeaders then
                    local ra = responseHeaders["retry-after"] or responseHeaders["Retry-After"]
                    if ra then
                        local parsed = tonumber(ra)
                        if parsed then retryAfter = math.floor(parsed * 1000) end
                    end
                end
                Citizen.SetTimeout(retryAfter, function()
                    if not finished then doRequest() end
                end)
                return
            end

            if statusCode >= 200 and statusCode < 300 then
                local ok, data = pcall(json.decode, body or "")
                if not ok or not data then
                    finished = true
                    cb(false, nil, "bad_json")
                    return
                end

                local display = data.global_name or data.display_name or data.username
                if display and display ~= "" then
                    finished = true
                    cb(true, display, nil)
                else
                    finished = true
                    cb(false, nil, "no_display_name")
                end
            else
                finished = true
                cb(false, nil, "http_" .. tostring(statusCode))
            end
        end, "GET", "", headers)
    end

    doRequest()

    Citizen.SetTimeout(Config.Http.GlobalTimeoutMs, function()
        if not finished then
            timedOut = true
            finished = true
            cb(false, nil, "timeout")
        end
    end)
end

AddEventHandler("playerConnecting", function(playerName, setKickReason, deferrals)
    local src = source
    deferrals.defer()

    Citizen.Wait(0)
    deferrals.update(Config.Messages.StartingCheck)

    if not Config.BotToken or Config.BotToken == "" then
        deferrals.done(Config.Messages.ServerMisconfigured)
        return
    end

    deferrals.update(Config.Messages.FetchingDiscord)

    local discordId = findDiscordIdentifier(src)
    if not discordId then
        if Config.RejectIfNoDiscord then
            local msg = Config.Messages.NoDiscordId
            deferrals.done(msg)
            logToWebhook(false, src, playerName, nil, nil, "no_discord_identifier")
            return
        else
            deferrals.update("No Discord detected; allowing connection per server settings.")
            deferrals.done()
            logToWebhook(true, src, playerName, nil, nil, "no_discord_identifier_allowed")
            return
        end
    end

    fetchDiscordDisplayName(discordId, function(success, discordDisplay, err)
        if not success then
            deferrals.done(Config.Messages.DiscordError)
            logToWebhook(false, src, playerName, nil, discordId, "discord_fetch_failed: " .. tostring(err))
            return
        end

        deferrals.update(Config.Messages.ComparingNames)

        local match = compareNames(playerName or "", discordDisplay or "")
        if not match then
            local instructions = ("Your FiveM name must match your Discord display name.\n\n" ..
                "FiveM name: %s\nDiscord name: %s\n\n" ..
                "Please update your FiveM name to match your Discord display name and try again.")
                :format(tostring(playerName or "unknown"), tostring(discordDisplay or "unknown"))

            deferrals.done(instructions)
            logToWebhook(false, src, playerName, discordDisplay, discordId, "names_mismatch")
            return
        end

        deferrals.done()
        logToWebhook(true, src, playerName, discordDisplay, discordId, "names_match")
    end)
end)
