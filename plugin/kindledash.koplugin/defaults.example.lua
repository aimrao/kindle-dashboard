-- Personal defaults. Copy to defaults.lua (git-ignored) and edit; scripts/deploy.sh copies it to the Kindle.
-- Used only until you change these settings on the Kindle (Dashboard menu or the gear icon).
return {
    -- Weather location and the place whose sunrise defines the day's tithi.
    location = { name = "Bengaluru", lat = 12.97, lon = 77.59 },
    -- Up to 5 Yahoo Finance symbols. Currency pairs work too: "USDINR=X" (or type USD/INR in the app).
    symbols = { "IBM", "GTLB", "SNDK" },
    -- Sleep mode: "off" (always awake), "naps" (sleeps between clock updates; clock-only 11 PM–6 AM)
    -- or "deep" (like "naps", but sleeps right through 11 PM–6 AM with the clock stopped).
    sleep_mode = "off",
}
