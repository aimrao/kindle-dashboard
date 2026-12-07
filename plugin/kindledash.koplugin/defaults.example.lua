-- Personal defaults. Copy to defaults.lua (git-ignored) and edit; scripts/deploy.sh copies it to the Kindle.
-- Used only until you change these settings on the Kindle (Dashboard menu or the gear icon).
return {
    -- Weather location and the place whose sunrise defines the day's tithi.
    location = { name = "Bengaluru", lat = 12.97, lon = 77.59 },
    -- Up to 5 Yahoo Finance symbols.
    symbols = { "IBM", "GTLB", "SNDK" },
}
