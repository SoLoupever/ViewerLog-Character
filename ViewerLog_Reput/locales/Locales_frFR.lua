local addonName, ns = ...

ns.locales = {}

-- FRANÇAIS (frFR)
ns.locales["frFR"] = {
    BEST_CHAR = "Plus avancé :",
    CHAR      = "%s (%s)",
}

ns.L = _G.ViewerLogAPI.NewTranslator("VLREP", ns.locales)
