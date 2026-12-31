local addonName, ns = ...

-- Init CharState : événements du jeu → scanners d'état du personnage.
-- Frame propre ; partage uniquement _G.ViewerLogAPI avec le noyau.

local frame = CreateFrame("Frame", "ViewerLog_CharState_EventFrame")

frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_ALIVE")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:RegisterEvent("PLAYER_LEAVING_WORLD")
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
frame:RegisterEvent("UPDATE_EXHAUSTION")
frame:RegisterEvent("PLAYER_UPDATE_RESTING")
frame:RegisterEvent("PLAYER_XP_UPDATE")
frame:RegisterEvent("TIME_PLAYED_MSG")

-- ── Debounce ScanCharacterMeta ────────────────────────────────────
-- Les events XP/repos arrivent en rafale : un seul appel 0.5s après le dernier.
local _metaTimer = nil
local function ScheduleMetaScan()
    if _metaTimer then _metaTimer:Cancel() end
    _metaTimer = C_Timer.NewTimer(0.5, function()
        _metaTimer = nil
        ns.ScanCharacterMeta()
    end)
end

-- ── Temps joué ────────────────────────────────────────────────────
-- La réponse à RequestTimePlayed() n'arrive jamais pendant une déconnexion :
-- on le demande une fois au login, puis on ajoute la durée écoulée.
local _playedBase, _playedAt
local _mutedChats

local function RestoreChats()
    if not _mutedChats then return end
    for _, chat in ipairs(_mutedChats) do chat:RegisterEvent("TIME_PLAYED_MSG") end
    _mutedChats = nil
end

-- Demande sans afficher le message dans le chat.
local function RequestTimePlayedSilently()
    _mutedChats = {}
    for i = 1, (Constants.ChatFrameConstants and Constants.ChatFrameConstants.MaxChatWindows or 10) do
        local chat = _G["ChatFrame" .. i]
        if chat and chat:IsEventRegistered("TIME_PLAYED_MSG") then
            chat:UnregisterEvent("TIME_PLAYED_MSG")
            _mutedChats[#_mutedChats + 1] = chat
        end
    end
    RequestTimePlayed()
    C_Timer.After(10, RestoreChats) -- secours si aucune réponse
end

local function SaveTimePlayed()
    if not _playedBase then return end
    local charData = ns.GetCurrentCharData()
    if charData then
        charData.timePlayed = math.floor(_playedBase + (GetTime() - _playedAt))
    end
end

frame:SetScript("OnEvent", function(self, event, ...)

    if event == "PLAYER_LOGIN" then
        C_Timer.After(5, RequestTimePlayedSilently)

    elseif event == "PLAYER_ENTERING_WORLD" then
        C_Timer.After(3, ns.ScanEquipment)
        C_Timer.After(8, ns.ScanCharacterMeta)

    -- Après résurrection.
    elseif event == "PLAYER_ALIVE"
        or event == "PLAYER_EQUIPMENT_CHANGED" then
        ns.ScanEquipment()

    elseif event == "PLAYER_LOGOUT"
        or event == "PLAYER_LEAVING_WORLD" then
        ns.ScanCharacterMeta()
        SaveTimePlayed()

    elseif event == "UPDATE_EXHAUSTION"
        or event == "PLAYER_UPDATE_RESTING"
        or event == "PLAYER_XP_UPDATE" then
        ScheduleMetaScan()

    elseif event == "TIME_PLAYED_MSG" then
        local totalTime = ...
        if totalTime then
            _playedBase, _playedAt = totalTime, GetTime()
            SaveTimePlayed()
        end
        -- Différé : les fenêtres de chat ne doivent pas recevoir cet événement-ci.
        C_Timer.After(0, RestoreChats)
    end
end)

-- ── Exposition sur l'API partagée ───────────────────────────────
-- Consommée par AltViewerLog (XP reposé).
ns.vl.GetEstimatedRestedPct = ns.GetEstimatedRestedPct
