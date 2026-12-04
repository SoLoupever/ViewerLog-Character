local addonName, ns = ...

-- Localisation ViewerLog_Reminder. Table et ns.L propres à la dépendance
-- (même convention que ViewerLog_Guild / ViewerLog_Monnaie).

ns.locales = {}

ns.locales["frFR"] = {
    REMINDER_EVENT_PREFIX = "ViewerLog-Événement",
    REMINDER_EVENT_MSG    = "%s-%s est inscrit à « %s », qui commence dans %s !",

    REMINDER_MAIL_PREFIX  = "ViewerLog-Courrier",
    REMINDER_MAIL_MSG     = "%s-%s a du courrier qui expire dans %s !",

    DURATION_DAYS_HOURS   = "%dj %dh",
    DURATION_HOURS_MIN    = "%dh%02d",
    DURATION_MINUTES      = "%d min",
    DURATION_LESS_MIN     = "moins d'1 min",
}


ns.L = _G.ViewerLogAPI.NewTranslator("VLR", ns.locales)
