-- Rex configuration, migrated from tmux, Herdr, Ghostty and iTerm2.

-- tmux (~/.tmux.conf), prefix ctrl+b
rex.bind("ctrl+b>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+b>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+b>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+b>l", "pane.focus", { direction = "right" })
-- Programs that use ctrl+b themselves receive it after ctrl+b>ctrl+b.
rex.bind("ctrl+b>ctrl+b", "pane.send_key", { key = "ctrl+b" })

-- Ghostty (~/.config/ghostty/config:29): text "\n" is one key, ctrl+j.
rex.bind("shift+enter", "pane.send_key", { key = "ctrl+j" })

-- iTerm2 global key map
rex.bind("shift+cmd+left", "client.tab.move", { direction = "backward" })
rex.bind("shift+cmd+right", "client.tab.move", { direction = "forward" })
rex.bind("ctrl+c", "pane.send_key", { key = "ctrl+c" })
rex.bind("ctrl+d", "pane.send_key", { key = "ctrl+d" })

-- iTerm2 profile key map (the Default, tmux and Browser profiles are identical).
-- In iTerm2 a profile mapping overrides a global mapping on the same key.
rex.bind("cmd+left", "pane.send_key", { key = "ctrl+a" })
rex.bind("cmd+right", "pane.send_key", { key = "ctrl+e" })
rex.bind("cmd+backspace", "pane.send_key", { key = "ctrl+u" })
rex.bind("delete", "pane.send_key", { key = "ctrl+d" })
