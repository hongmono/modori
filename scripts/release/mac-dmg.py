"""dmgbuild settings for the Mac disk image: the app on the left, Applications on the right.

usage: dmgbuild -s scripts/release/mac-dmg.py -D app=PATH/Modori.app Modori OUTPUT.dmg
"""
import os.path

app = defines["app"]  # noqa: F821 (dmgbuild passes defines)
name = os.path.basename(app)
files = [app]
symlinks = {"Applications": "/Applications"}
format = "UDZO"
filesystem = "HFS+"
icon_size = 128
text_size = 14
background = "builtin-arrow"
window_rect = ((200, 120), (600, 380))
show_status_bar = show_tab_view = show_toolbar = show_pathbar = show_sidebar = False
default_view = "icon-view"
icon_locations = {name: (150, 170), "Applications": (450, 170)}
hide_extensions = [name]
