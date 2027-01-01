-- =====================================================================
-- packs.lua  --  Flight Wingman widget: the pack page.
-- =====================================================================
-- SD card path: /WIDGETS/WINGMAN/packs.lua
-- Loaded by the widget when the page opens and dropped when it closes. Draws with the
-- widget's helpers and constants passed in K; K.COLORS is set per frame.
--
-- Pack page: the model's packs longest rested first, the suggested on an accent
-- band; per row number, name, cycles, day of the last flight and a bar of the
-- rest (full for the longest). The elevator scrolls (triangles while there is
-- more), aileron held left goes back. ctx.w.pkPer tells the core the rows shown.
-- The list is a part, worked out again when it scrolls or the packs change.
-- =====================================================================
-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 Mariator-pro
-- =====================================================================

return function(K)
  local PIC, HDR_H, MONTHS, textW, fontH, dtext = K.PIC, K.HDR_H, K.MONTHS, K.textW, K.fontH, K.dtext
  local cutText, drawTitle, flightLayout, hintTop = K.cutText, K.drawTitle, K.flightLayout, K.hintTop
  local scrollArrow, drawStickHint = K.scrollArrow, K.drawStickHint
  local lcd = lcd   -- switched by follow while a part is kept
  local COLORS   -- theme colours of this frame

  local function places(L, z)   -- header's y, first row's y, row height, rows that fit
    local nf, lf = L.f.value, L.f.label
    local hy = L.y(48)
    local top = hy + fontH(lf) + L.s(8)
    local rh = math.max(fontH(nf) + L.s(6), L.s(44))
    return hy, top, rh, math.max(1, math.floor((hintTop(z) - L.s(20) - top) / rh))
  end

  local PAGE = { groups = { { "list", still = true, key = function(ctx, v) return PIC.mark(ctx, "packs", v, ctx.w.pkTop) end } }, make = {
    list = function(ctx, L, v)
      local z = ctx.zone
      local hy, top, rh, per = places(L, z)
      local x0, right = L.x(18), z.w - L.x(18)
      drawTitle(L, x0, "PACKS")
      local nf, lf = L.f.value, L.f.label
      local n = #v.rows
      local first = math.max(1, math.min(ctx.w.pkTop or 1, n - per + 1))
      local numW, maxDays = 0, 1
      for _, r in ipairs(v.rows) do
        numW = math.max(numW, textW("#" .. r.pos, nf))
        maxDays = math.max(maxDays, r.days or 0)
      end
      local valW = textW("99 d", nf)
      local more = math.max(0, textW(maxDays .. " d", nf) - valW)   -- 100 days and more: only the bar gives way
      local dateW = math.max(textW("LAST FLOWN", lf), textW("30 Nov", nf), textW("never", nf))
      local barR = right - valW - L.s(10)
      local barL = barR - L.x(150)
      barR = barR - more
      local dateR = barL - L.s(16)
      local cycR = dateR - dateW - L.s(24)
      local nameX = x0 + numW + L.s(14)
      local nameW = cycR - textW("999", nf) - L.s(16) - nameX
      dtext(x0, hy, "PACK", COLORS.muted, lf)
      dtext(cycR - textW("CYCLES", lf), hy, "CYCLES", COLORS.muted, lf)
      dtext(dateR - textW("LAST FLOWN", lf), hy, "LAST FLOWN", COLORS.muted, lf)
      dtext(barL, hy, "RESTED", COLORS.muted, lf)
      local barH = math.max(4, L.s(9))
      for i = first, math.min(n, first + per - 1) do
        local r = v.rows[i]
        local y = top + (i - first) * rh
        local cy = y + math.floor(rh / 2)
        if r.pick then lcd.drawFilledRectangle(x0 - L.s(8), y + 1, right - x0 + L.s(16), rh - 2, COLORS.trail) end
        local col, sub = r.pick and COLORS.accent or COLORS.fg, r.pick and COLORS.fg or COLORS.muted
        dtext(x0, cy, "#" .. r.pos, col, nf + VCENTER)
        dtext(nameX, cy, cutText(r.name or "--", "", nameW, nf), col, nf + VCENTER)
        local cyc = tostring(r.cycles)
        dtext(cycR - textW(cyc, nf), cy, cyc, sub, nf + VCENTER)
        local y4, m2, d2 = string.match(r.last or "", "^(%d+)-(%d+)-(%d+)$")
        local date = not r.days and "never" or r.days == 0 and "today" or (y4 and tonumber(d2) .. " " .. (MONTHS[tonumber(m2)] or "")) or "--"
        dtext(dateR - textW(date, nf), cy, date, sub, nf + VCENTER)
        local by = cy - math.floor(barH / 2)
        lcd.drawFilledRectangle(barL, by, barR - barL, barH, COLORS.track)
        local fw = math.floor((barR - barL) * (r.days and r.days / maxDays or 1) + 0.5)
        if fw > 0 then lcd.drawFilledRectangle(barL, by, fw, barH, r.pick and COLORS.accent or COLORS.muted) end
        local rest = r.days and (r.days .. " d") or "--"
        dtext(right - textW(rest, nf), cy, rest, col, nf + VCENTER)
      end
      local tw, th, cx = L.s(12), L.s(7), math.floor(z.w / 2)
      if first > 1 then scrollArrow(cx, hy, tw, th, -1, COLORS.muted) end
      if first + per - 1 < n then scrollArrow(cx, top + per * rh + L.s(4), tw, th, 1, COLORS.muted) end
    end,
  } }

  local function draw(ctx)
    COLORS = K.COLORS
    local z, w = ctx.zone, ctx.w
    if z.h - HDR_H < 8 * fontH(SMLSIZE) then return end
    local L = flightLayout(z)
    local _, _, _, per = places(L, z)
    w.pkPer = per
    PIC.parts(ctx, PAGE, L, w.pk, COLORS)
    drawStickHint(z, { left = "Exit", hold = w.waitHold, stick = w.stick, ele = w.stickEle, armed = w.closeArmed })   -- the elevator scrolls here
  end

  return { draw = draw, follow = function(t) lcd = t end }
end
