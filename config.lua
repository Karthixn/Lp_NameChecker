Config = {}
Config.BotToken = ""
Config.WebhookUrl = ""
Config.CaseSensitive = false
Config.TrimAndCollapseSpaces = true
Config.RejectIfNoDiscord = true
Config.Messages = {
    StartingCheck = "Checking your Discord display name...",
    FetchingDiscord = "Contacting Discord to verify your display name...",
    ComparingNames = "Comparing your FiveM name with your Discord display name...",
    NoDiscordId = "Discord not linked: Please ensure your Discord is open and linked to FiveM, then try again.",
    ServerMisconfigured = "Server configuration error: Discord Bot Token is missing. Please contact server admins.",
    DiscordError = "We could not fetch your Discord display name at this time. Please try again shortly."
}
Config.Http = {
    GlobalTimeoutMs = 10000,
    RetryOn429 = true,
    MaxRetries = 1
}
Config.Webhook = {
    Username = "lpnamechecker",
    AvatarUrl = "",
    UseEmbeds = true
}
