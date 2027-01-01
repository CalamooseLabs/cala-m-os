# big-picture: a machine on a TV, used from the couch with a controller. The session opens
# Steam's Big Picture, full screen. Needs the hyprland and steam modules (the gamer profile).
{...}: {
  wayland.windowManager.hyprland.settings = {
    # Whatever the TV asks for, unscaled: Big Picture draws for the couch itself.
    monitor = [", preferred, auto, 1"];
    exec-once = ["steam -bigpicture"];
    windowrule = ["match:title ^(Steam Big Picture Mode)$, fullscreen on"];
  };
}
