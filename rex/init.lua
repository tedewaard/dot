-- Rex config: tmux/herdr-style prefix bindings.
-- Linked to ~/.config/rex/init.lua by install.sh.
-- Apply changes: prefix shift+r, or `rex config reload`. Check: `rex config check`.
-- The default Cmd shortcuts (Cmd+T, Cmd+D, ...) still work alongside these.
-- Shortcuts changed in the app UI override this file.

local PREFIX = "ctrl+a"

local function prefix(key, action, args)
  rex.bind(PREFIX .. ">" .. key, action, args)
end

-- Press the prefix twice to send a real Ctrl+A (start of line in the shell).
prefix("ctrl+a", "pane.send_key", { key = "ctrl+a" })

-- Last tab (tmux last-window). The server (Rex 1.0+) keeps a focus history,
-- and focus_history.reverse steps back through it. Called fresh each time, it
-- toggles between the current tab and the last other tab in this session.
rex.action{
  name = "last_tab",
  title = "Last Tab",
  category = "Tab",
  keywords = "previous recent toggle alternate last-window",
  run = function(ctx)
    local view = rex.session.view{ session_id = ctx.session_id }
    local r = rex.call("focus_history.reverse", {
      session_id = ctx.session_id,
      not_window_id = view and view.active_window_id,
    })
    -- The server moved focus; the app only shows it when told to.
    if r and r.reversed then
      rex.client.queue("session.select", { session_id = r.session_id, window_id = r.window_id })
    end
  end,
}

-- Last pane in this tab (tmux last-pane). Rex 1.0 dropped
-- pane.focus_recent.in_tab, so this uses the focus history too.
rex.action{
  name = "last_pane",
  title = "Last Pane",
  category = "Pane",
  run = function(ctx)
    local view = rex.session.view{ session_id = ctx.session_id }
    if not (view and view.active_window_id) then return end
    rex.call("focus_history.reverse", {
      session_id = ctx.session_id,
      window_id = view.active_window_id,
    })
  end,
}

-- Go to tab N of this session. Picks from this session's own tab list
-- (client.tab.goto can count the wrong session's tabs right after a session
-- switch). rex.client.queue hands the switch back to the app that pressed
-- the key, so it needs no Remote Control.
rex.action{
  name = "goto_tab",
  title = "Go to Tab (This Session)",
  category = "Tab",
  args = { index = "integer" },
  run = function(ctx, args)
    local view = rex.session.view{ session_id = ctx.session_id }
    local w = view and (view.windows or {})[args.index]
    if w then
      rex.client.queue("session.select", { session_id = ctx.session_id, window_id = w.window_id })
    end
  end,
}

-- Tabs (tmux windows / herdr tabs)
prefix("c", "client.tab.new")
prefix("n", "client.tab.next")
prefix("p", "client.tab.previous")
for i = 1, 9 do
  prefix(tostring(i), "goto_tab", { index = i })
end
prefix("a", "last_tab") -- press again to return
prefix("shift+x", "client.tab.close")
prefix("shift+t", "client.tab.rename") -- herdr
prefix(",", "client.tab.rename")       -- tmux

-- Splits
prefix("v", "pane.split", { direction = "right" })       -- herdr: side by side
prefix("-", "pane.split", { direction = "down" })        -- herdr: stacked
prefix("shift+5", "pane.split", { direction = "right" }) -- tmux %
prefix("shift+'", "pane.split", { direction = "down" })  -- tmux "

-- Panes
for key, dir in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  prefix(key, "pane.focus", { direction = dir })
end
prefix("tab", "pane.focus_next")
prefix("shift+tab", "pane.focus_previous")
prefix(";", "last_pane") -- last pane (tmux last-pane)
prefix("x", "pane.close")
prefix("z", "pane.zoom")
prefix("[", "pane.copy_mode.enter")   -- tmux copy mode

-- Resize mode (herdr prefix+r): h/j/k/l resize, shift for bigger steps,
-- = balances splits, Enter or Escape leaves.
rex.mode("resize", { exclusive = true })
prefix("r", "client.mode.enter", { name = "resize" })
for key, dir in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.bind("resize/" .. key, "pane.resize", { direction = dir, amount = 2 })
  rex.bind("resize/shift+" .. key, "pane.resize", { direction = dir, amount = 10 })
end
rex.bind("resize/=", "pane.balance")
rex.bind("resize/enter", "client.mode.exit")

-- Sessions (herdr workspaces)
prefix("w", "session.switch")
prefix("s", "session.switch") -- tmux choose-session
prefix("shift+w", "session.new")

-- App
prefix("b", "client.sidebar.toggle")
prefix("shift+r", "client.config.reload")
prefix("shift+/", "client.palette.toggle") -- prefix ? : list every action and its keys
