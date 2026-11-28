-- Hyprland config for the live installer session: just the installer, full screen.

hl.monitor({ output = "", mode = "preferred", position = "auto", scale = 1 })

hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("QT_QUICK_CONTROLS_STYLE", "Basic")
hl.env("XCURSOR_SIZE", "24")

hl.config({
    general = { gaps_in = 0, gaps_out = 0, border_size = 0 },
    decoration = { rounding = 0 },
    input = { kb_layout = "us", numlock_by_default = true },
    -- No wallpaper: the warm white behind the Ulmaria flower logo.
    misc = { disable_hyprland_logo = true, disable_splash_rendering = true, background_color = "#f7f3ee" },
    -- Draw the pointer in software: with hardware cursors, older graphics chips (and the
    -- software-rendering fallback) hide the pointer until the mouse moves.
    cursor = { no_hardware_cursors = 1 },
})

hl.on("hyprland.start", function ()
    hl.exec_cmd("ulmaria-installer")
end)

-- A terminal for troubleshooting, and a way to reopen the installer if it is closed.
hl.bind("SUPER + Return", hl.dsp.exec_cmd("kitty"), { description = "Terminal" })
hl.bind("SUPER + I", hl.dsp.exec_cmd("ulmaria-installer"), { description = "Open the installer" })
