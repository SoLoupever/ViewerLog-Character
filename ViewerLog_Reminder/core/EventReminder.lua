local addonName, ns = ...

-- Rappel d'événement du calendrier WoW. Chaque personnage, tant qu'il est
-- connecté, scanne les événements du jour où il est inscrit et les stocke
-- dans son propre charData (via ViewerLogAPI.GetCurrentCharData) — comme
-- Mail.lua le fait déjà pour le courrier. N'importe quel personnage peut
-- ensuite déclencher l'alerte pour n'importe quel autre (lecture croisée
-- via GetAllCharacters/GetCharacterByKey), d'où l'intérêt de préciser le
-- nom du perso concerné dans le message.
--
-- Isolé : frame et timer propres à ce fichier, aucun appel vers
-- MailReminder.lua ni vers le cœur autrement que via ViewerLogAPI.

local SETTING_KEY   = "disableEventReminder"
local LEAD_MINUTES  = 30   -- délai d'alerte avant le début de l'événement
local LEAD_SECONDS  = LEAD_MINUTES * 60
local SCAN_INTERVAL = 30   -- secondes entre deux passages (scan + vérif)
local SCAN_DAYS     = 7    -- jours scannés (aujourd'hui inclus)
local OPEN_INTERVAL = 900  -- secondes entre deux demandes de données au serveur

local _alerted = {}   -- [charKey..":"..eventID..":"..heure] = true (remis à zéro à chaque session)
local _calendarReady = false -- true après la première réponse du calendrier

-- Statuts considérés comme "inscrit" (cf. Enum.CalendarStatus). Available/
-- Tentative/Standby/Invited ne sont pas des confirmations fermes → ignorés.
local REGISTERED_STATUS = {
    [Enum.CalendarStatus.Confirmed] = true,
    [Enum.CalendarStatus.Signedup]  = true,
}

-- CalendarTime → epoch (arithmétique seulement : les heures du calendrier
-- sont celles du royaume, pas du PC, cf. ScanEvents).
local function CalendarTimeToEpoch(t)
    return time({ year = t.year, month = t.month, day = t.monthDay, hour = t.hour, min = t.minute, sec = 0 })
end

-- Certains champs de C_Calendar.GetDayEvent() peuvent être des "secret
-- value" (protection Blizzard). Une secret value ne doit jamais servir de
-- clé de table (`t[secretValue]` plante : "cannot be indexed with secret
-- keys"), ni être comparée/sauvegardée — même principe que le fix
-- targetInfo.lua sur GetNpcName(). On ignore l'événement plutôt que de
-- risquer un crash ou une fuite en SavedVariables.
local function IsEventUsable(ev)
    return not issecretvalue(ev.inviteStatus)
        and not issecretvalue(ev.eventID)
        and not issecretvalue(ev.title)
        and not issecrettable(ev.startTime)
end

-- Scanne les événements des prochains jours pour le perso courant. Réécriture
-- complète de charData.reminderEvents à chaque passage (pas de résidu si un
-- événement est retiré/désinscrit du calendrier).
local function ScanEvents()
    local api = _G.ViewerLogAPI
    local charData = api and api.GetCurrentCharData and api.GetCurrentCharData()
    if not charData then return end

    local now   = C_DateAndTime.GetCurrentCalendarTime()
    -- Les décalages de mois sont relatifs au mois AFFICHÉ dans le calendrier,
    -- pas forcément au mois courant.
    local shown = C_Calendar.GetMonthInfo(0)
    if not now or not shown then return end

    -- startsAt = heure PC + (début - maintenant) mesuré à l'heure du royaume.
    local nowPC    = time()
    local nowRealm = CalendarTimeToEpoch(now)
    local noon     = time({ year = now.year, month = now.month, day = now.monthDay, hour = 12 })

    local events, seen = {}, {}
    for offsetDay = 0, SCAN_DAYS - 1 do
        local d = date("*t", noon + offsetDay * 86400)
        local monthOffset = (d.year - shown.year) * 12 + (d.month - shown.month)
        local numEvents = C_Calendar.GetNumDayEvents(monthOffset, d.day) or 0

        for i = 1, numEvents do
            local ev = C_Calendar.GetDayEvent(monthOffset, d.day, i)
            if ev and IsEventUsable(ev) and REGISTERED_STATUS[ev.inviteStatus] then
                local startsAt = nowPC + (CalendarTimeToEpoch(ev.startTime) - nowRealm)
                startsAt = math.floor((startsAt + 30) / 60) * 60
                -- Un événement sur plusieurs jours apparaît chaque jour.
                local uid = tostring(ev.eventID) .. ":" .. CalendarTimeToEpoch(ev.startTime)
                if not seen[uid] then
                    seen[uid] = true
                    events[#events + 1] = {
                        id       = ev.eventID,
                        title    = ev.title,
                        startsAt = startsAt,
                    }
                end
            end
        end
    end

    -- Calendrier pas encore reçu : un résultat vide n'efface rien.
    if #events == 0 and not _calendarReady then return end
    charData.reminderEvents = (#events > 0) and events or nil
end

-- Vérifie TOUS les personnages connus (pas seulement celui en jeu) : un
-- événement scanné hier soir sur un autre perso doit pouvoir alerter
-- aujourd'hui, même si on joue un alt différent.
local function CheckReminders()
    local api = _G.ViewerLogAPI
    if not api or not api.IsReady or not api.IsReady() then return end
    if not ns.IsFeatureEnabled(SETTING_KEY) then return end

    local now = time()
    for _, key in ipairs(api.GetAllCharacters()) do
        local charData = api.GetCharacterByKey(key)
        local events = charData and charData.reminderEvents
        local charName, realmName = key:match("^(.+)@(.+)$")
        if events and charName then
            for _, ev in ipairs(events) do
                local remaining = ev.startsAt - now
                -- Heure incluse : une occurrence différente du même id réalerte.
                local alertKey = key .. ":" .. tostring(ev.id) .. ":" .. math.floor((ev.startsAt + 1800) / 3600)
                if remaining > 0 and remaining <= LEAD_SECONDS and not _alerted[alertKey] then
                    _alerted[alertKey] = true
                    ns.Print(ns.L("REMINDER_EVENT_PREFIX"), string.format(
                        ns.L("REMINDER_EVENT_MSG"), charName, realmName, ev.title, ns.FormatDuration(remaining)))
                end
            end
        end
    end
end

local frame = CreateFrame("Frame", "ViewerLog_Reminder_EventFrame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("CALENDAR_UPDATE_EVENT_LIST")
frame:SetScript("OnEvent", function(self, event)
    if event == "PLAYER_LOGIN" then
        C_Timer.After(5, function()
            if ns.IsFeatureEnabled(SETTING_KEY) then
                C_Calendar.OpenCalendar()
            end
        end)
        C_Timer.NewTicker(OPEN_INTERVAL, function()
            if ns.IsFeatureEnabled(SETTING_KEY) then
                C_Calendar.OpenCalendar()
            end
        end)
        C_Timer.NewTicker(SCAN_INTERVAL, function()
            if ns.IsFeatureEnabled(SETTING_KEY) then
                ScanEvents()
            end
            CheckReminders()
        end)

    elseif event == "CALENDAR_UPDATE_EVENT_LIST" then
        _calendarReady = true
        if ns.IsFeatureEnabled(SETTING_KEY) then
            ScanEvents()
        end
    end
end)
