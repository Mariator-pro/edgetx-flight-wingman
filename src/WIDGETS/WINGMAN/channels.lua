-- =====================================================================
-- channels.lua  --  Flight Wingman widget: the channel page.
-- =====================================================================
-- SD card path: /WIDGETS/WINGMAN/channels.lua
-- Loaded by the widget when the page opens and dropped when it closes. Draws with the
-- widget's helpers and constants passed in K; K.COLORS is set per frame.
--
-- Channel page: the channels with mixes as bars from the centre (-100 to
-- +100 %), number, name and value; two columns from five channels on, as many
-- rows as fit. Bottom right the gesture back. Parts: names and tracks, once; the
-- values with their bars; the centre lines on top.
-- =====================================================================
-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 Mariator-pro
-- =====================================================================

return function(K)
  local PIC, HDR_H, textW, fontH, dtext, drawTitle = K.PIC, K.HDR_H, K.textW, K.fontH, K.dtext, K.drawTitle
  local flightLayout, hintTop, drawStickHint = K.flightLayout, K.hintTop, K.drawStickHint
  local lcd = lcd   -- switched by follow while a part is kept
  local COLORS   -- theme colours of this frame

  local floor = math.floor
  -- The rows' places, kept on v.lay: { row, right edge, cy, bar's x, bar's width, x }.
  -- Any part may be the first to see a new view, so each one asks here.
  local function places(L, z, v)
    if v.lay and v.lay.L == L then return v.lay end
    local rows = v.rows
    if #rows == 0 then return {} end
    local x0, right = L.x(18), z.w - L.x(18)
    local top, bottom = L.y(50), hintTop(z) - L.s(12)
    local fh = fontH(SMLSIZE)
    local cols = #rows > 4 and 2 or 1
    local per = math.min(math.ceil(#rows / cols), math.max(1, floor((bottom - top) / (fh + L.s(4)))))
    local rh = math.min(L.s(44), floor((bottom - top) / per))
    local cgap = L.x(40)
    local cw = floor((right - x0 - (cols - 1) * cgap) / cols)
    local numW, nameW = textW("CH32", SMLSIZE), 0
    for _, r in ipairs(rows) do
      if r.name ~= "" then nameW = math.max(nameW, textW(r.name, SMLSIZE)) end
    end
    local valW, tg = textW("-150%", SMLSIZE), L.x(10)
    local lay = { barH = math.max(4, floor(rh * 0.35)), nx = numW + tg, L = L }
    for i = 1, math.min(#rows, cols * per) do
      local x, cy = x0 + floor((i - 1) / per) * (cw + cgap), top + ((i - 1) % per) * rh + floor(rh / 2)
      local bx = x + numW + tg + (nameW > 0 and nameW + tg or 0)
      lay[i] = { rows[i], x + cw, cy, bx, x + cw - valW - tg - bx, x }
    end
    v.lay = lay
    return lay
  end

  local PAGE = { groups = { { "names", "marks", still = true, key = function(_, v) return v end }, { "values" } }, make = {
    names = function(ctx, L, v)
      local z = ctx.zone
      drawTitle(L, L.x(18), "CHANNELS")
      if #v.rows == 0 then
        dtext(floor(z.w / 2), floor((L.y(50) + hintTop(z) - L.s(12)) / 2), "No channel has a mix", COLORS.muted, SMLSIZE + CENTER + VCENTER)
        return
      end
      local lay = places(L, z, v)
      for _, p in ipairs(lay) do
        local r, x, cy = p[1], p[6], p[3]
        dtext(x, cy, "CH" .. r.n, COLORS.muted, SMLSIZE + VCENTER)
        if r.name ~= "" then dtext(x + lay.nx, cy, r.name, COLORS.fg, SMLSIZE + VCENTER) end
        if p[5] >= 20 then lcd.drawFilledRectangle(p[4], cy - floor(lay.barH / 2), p[5], lay.barH, COLORS.track) end
      end
    end,
    values = function(ctx, L, v)
      local lay = places(L, ctx.zone, v)
      for _, p in ipairs(lay) do
        local cy, bwid = p[3], p[5]
        local pct = (p[1].v or 0) * 100 / 1024
        local a = floor(math.abs(pct) + 0.5)
        local val = (pct < 0 and a > 0 and "-" or "") .. a .. "%"
        dtext(p[2] - textW(val, SMLSIZE), cy, val, COLORS.fg, SMLSIZE + VCENTER)
        if bwid >= 20 then
          local mid = p[4] + floor(bwid / 2)
          local fw = floor(bwid / 2 * math.min(1, math.abs(pct) / 100) + 0.5)
          if fw > 0 then lcd.drawFilledRectangle(pct < 0 and mid - fw or mid, cy - floor(lay.barH / 2), fw, lay.barH, COLORS.accent) end
        end
      end
    end,
    marks = function(ctx, L, v)
      local lay = places(L, ctx.zone, v)
      for _, p in ipairs(lay) do
        if p[5] >= 20 then
          lcd.drawFilledRectangle(p[4] + floor(p[5] / 2), p[3] - floor(lay.barH / 2) - L.s(3), 1, lay.barH + 2 * L.s(3), COLORS.fg)
        end
      end
    end,
  } }

  local function draw(ctx)
    COLORS = K.COLORS
    local z, w = ctx.zone, ctx.w
    if z.h - HDR_H < 8 * fontH(SMLSIZE) then return end
    PIC.update(ctx, PAGE, flightLayout(z), w.ch, COLORS)
    PIC.show(ctx, "names")
    PIC.show(ctx, "values")
    PIC.show(ctx, "marks")
    drawStickHint(z, { left = "Exit", hold = w.waitHold, stick = w.stick, armed = w.closeArmed })
  end

  return { draw = draw, follow = function(t) lcd = t end }
end
