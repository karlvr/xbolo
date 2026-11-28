# The XBolo disk image, for dmgbuild: the app and a link to Applications,
# over the background picture, with an arrow between them. Run dmgbuild from
# the repository root, because the background path is relative to it, and
# pass the app's path as the `app` define:
#   dmgbuild -s scripts/dmg/settings.py -D app=<path of XBolo.app> XBolo <dmg>
#
# The window's size and the icons' places must match
# scripts/dmg/make-background.swift, which draws the picture. dmgbuild joins
# background.png and background@2x.png into one picture for standard and
# Retina displays.
import os.path

application = defines["app"]
app_name = os.path.basename(application)

format = "UDZO"
filesystem = "HFS+"
files = [application]
symlinks = {"Applications": "/Applications"}
hide_extensions = [app_name]
icon = os.path.join(application, "Contents", "Resources", "XBolo.icns")

background = "scripts/dmg/background.png"
window_rect = ((200, 160), (660, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
show_icon_preview = False

arrange_by = None
icon_size = 128
text_size = 13
icon_locations = {
    app_name: (165, 190),
    "Applications": (495, 190),
}
