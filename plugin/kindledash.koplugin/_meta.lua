local _ = require("gettext")
return {
    fullname = _("Dashboard"),
    description = _([[A self-contained dashboard: clock, weather, tasks, calendar with Indian holidays and panchang, stocks, notes and a daily quote.]]),
    version = "1.1.1", -- bump for each release; the release workflow checks it matches the git tag
}
