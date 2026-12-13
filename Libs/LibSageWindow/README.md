# LibSageWindow

The window Pa_nts' trackers share, to put inside any addon. It uses the game's own frame, is see-through until you point at it, and can be moved and resized. One file, no dependencies. When several addons include it, the newest copy is used.

```lua
local window = LibSageWindow:Create("MyAddonWindow", {
  title = "My Addon",
  width = 260, height = 340,
  minWidth = 220, minHeight = 171, maxWidth = 500, maxHeight = 800,
  place = MyAddonDB.place,        -- a saved table: keeps the size and position
  settings = MyAddonDB.settings,  -- { opacity = 75, hoverSolid = true, fadeDelay = 3, locked = false }
  onLayout = function(window) end,  -- its size changed
  onClose = function(window) end,   -- the close button was clicked
  onSettings = function() end,      -- puts a gear next to the close button
})
```

Create it at `PLAYER_LOGIN` or later, and put your own things on `window.content`.

| Method | What it does |
|---|---|
| `SetTitle(text)` | Changes the title |
| `SetButtons(list)` | Buttons along the bottom: `{ { text =, tip =, onClick = }, ... }`. Returns them |
| `DragFrom(child)` | Lets the window be dragged by something on it that takes the mouse |
| `ApplySettings()` | Call it after changing the settings |
| `ResetPlace()` | Back to the first size and position |

When you change the library, raise `VERSION` at the top.
