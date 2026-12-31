# big-picture: a machine on a TV, used from the couch with a controller. The session opens
# Steam's Big Picture, and Plex for TVs (plex-htpc) is there beside it: Super+P, or, to
# reach it with the controller, add it to Steam once (Big Picture > Library > Add a
# non-Steam game > Plex HTPC). Needs the hyprland and steam modules (the gamer profile).
{pkgs, ...}: {
  home.packages = [pkgs.plex-htpc];

  wayland.windowManager.hyprland.settings = {
    # Whatever the TV asks for, unscaled: both apps draw for the couch themselves.
    monitor = [", preferred, auto, 1"];
    exec-once = ["steam -bigpicture"];
    bind = ["$mod, P, exec, plex-htpc"];
    windowrule = [
      "match:title ^(Steam Big Picture Mode)$, fullscreen on"
      "match:class ^(tv.plex.Plex HTPC|Plex HTPC|plex-htpc)$, fullscreen on"
    ];
  };
}
