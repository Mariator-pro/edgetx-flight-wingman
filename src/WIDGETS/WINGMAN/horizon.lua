-- =====================================================================
-- horizon.lua  --  Flight Wingman widget: flight page for page style "Horizon".
-- =====================================================================
-- SD card path: /WIDGETS/WINGMAN/horizon.lua
-- Loaded by the widget only while this view is chosen. Draws with the
-- widget's helpers and constants passed in K; K.COLORS and K.U are set per
-- frame.
-- =====================================================================
-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 Mariator-pro
-- =====================================================================

return function(K)
  local compass, textW, fontH, dtext, btext, rtext = K.compass, K.textW, K.fontH, K.dtext, K.btext, K.rtext
  local fmt, fmtMah, fmtAmps, fmtTimer, distText = K.fmt, K.fmtMah, K.fmtAmps, K.fmtTimer, K.distText
  local fillRounded, fillTri, drawHeartbeat = K.fillRounded, K.fillTri, K.drawHeartbeat
  local WARN_COL, CRIT_COL, WARN_RGB, CRIT_RGB, STAGE_COL = K.WARN_COL, K.CRIT_COL, K.WARN_RGB, K.CRIT_RGB, K.STAGE_COL
  local HERO_Y, BASELINE, HEARTBEAT_R, BAR = K.HERO_Y, K.BASELINE, K.HEARTBEAT_R, K.BAR
  local levelCol, smallCol, reserveColor = K.levelCol, K.smallCol, K.reserveColor
  local drawTitle, packTitle, drawStage = K.drawTitle, K.packTitle, K.drawStage
  local modeParts, txLabel, satBarsW, drawSatBars = K.modeParts, K.txLabel, K.satBarsW, K.drawSatBars
  local PIC, lcd = K.PIC, lcd   -- lcd: switched by follow while a part is kept
  local COLORS, U   -- theme colours and units of this frame

  -- ---------------------------------------------------------------------------
  -- Horizon page (page style "Horizon"): status at the top, live values below.
  -- Top: battery and link with a vertical bar at the outer edge, big value,
  -- caption and side value inside; satellites in the middle. Below: the battery
  -- and link values in rows at the sides, in the middle a large horizon with the
  -- heading band at its top, speed and altitude tapes, roll and pitch at the aircraft
  -- symbol, home direction and distance at its bottom. Design y in the 418 px body.
  -- ---------------------------------------------------------------------------
  local HZ = {
    X0 = 212, X1 = 588,    -- middle: horizon
    TOP = 140, BOTTOM = 412,   -- horizon box
    BAND_H = 46,    -- heading band over the top of the horizon (no ladder numbers)
    BAND_BASE = 22, -- band letter baseline below the top; tape scales from just under it
    BAR_W = 28, BAR_TOP = 44, BAR_BOTTOM = 251,   -- vertical bars at the outer edges
    STAGE_Y = 135, SIDE_CAP_Y = 184, SIDE_Y = 212,   -- stage field top, timer / mode caption and value
    ROW0 = 281, ROW_H = 30,  -- value rows at the sides (baselines)
    SPAN = 100,     -- band: degrees either side of the nose
    HOLD = 10,      -- band: home behind changes edge only this far past 180 deg
    VS_TAU = 30,    -- vertical speed: smoothing time constant in 10 ms ticks (settled in about 1 s)
    PPD  = 3.5,     -- horizon: design px per degree of pitch
    TAPE_W = 52,    -- speed (left) and altitude (right) tape inside the horizon box
    TAPE_PPU = 4,   -- tape: design px per unit (km/h or mph, m or ft); ticks every 5, numbers every 10
    SKY = lcd.RGB(47, 110, 168), GROUND = lcd.RGB(122, 82, 48),
    PILL = lcd.RGB(18, 20, 18), PILL_OPACITY = 4,   -- dark backing for numbers on sky or ground
    WHITE = lcd.RGB(255, 255, 255), GREY = lcd.RGB(150, 150, 150),   -- text on the dark backings, any theme
    NAMES = { [0] = "N", [45] = "NE", [90] = "E", [135] = "SE", [180] = "S", [225] = "SW", [270] = "W", [315] = "NW" },
    LABEL_COL = { warn = WARN_COL, crit = CRIT_COL },
  }

  -- Sizes of the middle, worked out once per layout.
  local GEO
  local function geo(L)
    if GEO and GEO.L == L then return GEO end
    local s, f = L.s, L.f.cap
    local top = L.y(HZ.TOP)
    local base = top + s(HZ.BAND_BASE)
    local G = { L = L, s2 = s(2), s3 = s(3), s4 = s(4), s5 = s(5), s6 = s(6), s8 = s(8), s10 = s(10), s12 = s(12), s14 = s(14),
                s26 = s(26), capH = fontH(f), lblH = fontH(L.f.label), ppd = HZ.PPD * L.k, ppu = HZ.TAPE_PPU * L.k,
                bandTextY = base - math.floor(fontH(f) * BASELINE + 0.5), bandTickY = base - s(12),
                names = {}, tape = {}, ladder = {} }
    for k = 0, 14, 2 do
      local n = HZ.NAMES[k * 22.5]
      G.names[k] = { n, textW(n, f) / 2, math.floor(textW(n, f) / 2) }
    end
    for i, d in ipairs({ -20, -10, 10, 20 }) do
      local n, a = tostring(math.abs(d)), math.abs(d)
      G.ladder[i] = { d = d, hw = s(a == 10 and 14 or 24), text = n, w = textW(n, L.f.label),
                      half = math.floor(textW(n, L.f.label) / 2) }
      G.ladder[i].out = G.ladder[i].hw + s(10)
    end
    GEO = G
    return G
  end

  -- Heading band over x, y, w in white as the pitch ladder, without a line: letters
  -- every 45 deg and ticks between, moving with the course; in the middle the course
  -- in a box, the house at rel (held at the edge beyond SPAN). No course: nothing.
  function HZ.band(L, x, y, w, course, rel)
    if not course then return end
    local G = geo(L)
    local floor, set, text, rect = math.floor, lcd.setColor, lcd.drawText, lcd.drawFilledRectangle
    local mid, f = x + floor(w / 2), L.f.cap
    local ty, tickY, tickH, two = G.bandTextY, G.bandTickY, G.s10, G.s2
    local ppd, x2 = w / (2 * HZ.SPAN), x + w
    local ht = tostring(floor(course + 0.5) % 360)
    local hw = floor(textW(ht, f) / 2)
    local bw = hw + G.s6
    local clear, flags, names = bw + two, CUSTOM_COLOR + f, G.names
    set(CUSTOM_COLOR, HZ.WHITE)
    for k = math.ceil((course - HZ.SPAN) / 22.5), floor((course + HZ.SPAN) / 22.5) do
      local px = mid + floor((k * 22.5 - course) * ppd + 0.5)
      local n = names[k % 16]   -- letters on the even marks
      local half = n and n[2] or two / 2
      -- inside the band and clear of the course box
      if px - half >= x and px + half <= x2 and (px - mid >= clear + half or mid - px >= clear + half) then
        if n then text(px - n[3], ty, n[1], flags)
        else rect(px - 1, tickY, two, tickH, HZ.WHITE) end
      end
    end
    HZ.round(mid - bw, y + G.s3, 2 * bw, G.s26, G.s4, HZ.PILL)
    dtext(mid - hw, ty, ht, HZ.WHITE, f)
    local hx, hy, hs = HZ.housePos(L, x, y, w, course, rel)
    if hx then HZ.house(hx, hy, hs) end
  end

  -- Band house: roof tip x, y and half width, nil without course or home direction.
  function HZ.housePos(L, x, y, w, course, rel)
    if not (course and rel) then return nil end
    local hs = L.s(9)
    local hx = x + math.floor(w / 2) + math.floor(math.max(-HZ.SPAN, math.min(HZ.SPAN, rel)) * w / (2 * HZ.SPAN) + 0.5)
    return math.max(x + hs, math.min(x + w - hs, hx)), y + L.s(HZ.BAND_BASE + 6), hs
  end

  -- House (roof tip at x, y, roof half width s): the compass house in the warning yellow, door as the pill.
  function HZ.house(x, y, s)
    local r = s / 0.85
    compass.house(x, y + math.floor(r * 0.75), r, WARN_COL, HZ.PILL)
  end

  -- Shape of a rounded corner, worked out once per radius: columns of the same inset as one.
  local runs = {}   -- by radius: { first full column, { { column, width, inset } } }
  local function runsOf(r)
    local t, full = {}, r
    for i = r - 1, 0, -1 do
      local d = r - i - 0.5   -- distance at the column's middle: covers lcd.drawFilledCircle's edge pixels
      local inset = math.floor(r - math.sqrt(r * r - d * d))
      if inset == 0 and full == i + 1 then full = i
      elseif #t > 0 and t[#t][3] == inset then t[#t][1], t[#t][2] = i, t[#t][2] + 1
      else t[#t + 1] = { i, 1, inset } end
    end
    runs[r] = { full, t }
    return runs[r]
  end

  -- Rounded rectangle that may be translucent (op): no part is drawn twice, so the
  -- corners are not darker than the middle. Corners as the horizon box (radius r);
  -- side "left" or "right" rounds only that side.
  function HZ.round(x, y, w, h, r, col, op, side)
    local e = runs[r] or runsOf(r)
    local full, rect = e[1], lcd.drawFilledRectangle
    local fl, fr = (side ~= "right") and full or 0, (side ~= "left") and full or 0
    rect(x + fl, y, w - fl - fr, h, col, op)
    for _, c in ipairs(e[2]) do
      local i, cw, inset = c[1], c[2], c[3]
      if fl > 0 then rect(x + i, y + inset, cw, h - 2 * inset, col, op) end
      if fr > 0 then rect(x + w - i - cw, y + inset, cw, h - 2 * inset, col, op) end
    end
  end

  -- Text on a dark backing, centred on cx with its top at y; wide extra px left
  -- of the text (room for an icon), tail (optional) after it in tailCol. Returns
  -- the backing's left edge.
  function HZ.pill(L, cx, y, text, col, wide, tail, tailCol)
    local f, pad = L.f.cap, L.s(5)
    wide, tail = wide or 0, tail or ""
    local tw = textW(text, f) + textW(tail, f) + wide
    local x = cx - math.floor(tw / 2)
    HZ.round(x - pad, y, tw + 2 * pad, fontH(f), L.s(4), HZ.PILL, HZ.PILL_OPACITY)
    dtext(x + wide, y, text, col, f)
    if tail ~= "" then dtext(x + wide + textW(text, f), y, tail, tailCol or col, f) end
    return x
  end

  -- Horizon in the box x, y, w, h: sky, ground cut along the horizon (rolled by
  -- roll, moved down by pitch), pitch lines at 10 and 20 deg with their numbers, the
  -- fixed aircraft symbol, roll left of it and pitch below (the last values: how
  -- fresh depends on the telemetry ratio).
  function HZ.attitude(L, x, y, w, h, g, clear)
    local G, floor, line, rect, circ = geo(L), math.floor, lcd.drawLine, lcd.drawFilledRectangle, lcd.drawFilledCircle
    local cx, cy = x + floor(w / 2), y + floor(h / 2)
    local roll, pitch, rr = g.roll, g.pitch, G.s4   -- corner radius as the bars
    local a, ppd = math.rad(roll), G.ppd
    local dx, dy = math.cos(a), -math.sin(a)   -- along the horizon (right side up in a right bank)
    local nx, ny = -dy, dx                      -- towards the ground
    fillRounded(x, y, w, h, rr, HZ.SKY)
    -- Ground cut to the box with chamfered corners (within a px of the rounding), down to
    -- the last row and column (no sky line under it).
    local x2, y2 = x + w - 1, y + h - 1
    local P = G.poly
    if not P then
      P = { { x + rr, x2 - rr, x2, x2, x2 - rr, x + rr, x, x }, { y, y, y + rr, y2 - rr, y2, y2, y2 - rr, y + rr } }
      G.poly = P
      G.corners = { { x + rr, y + rr }, { x + w - rr - 1, y + rr }, { x + rr, y + h - rr - 1 }, { x + w - rr - 1, y + h - rr - 1 } }
    end
    local PX, PY = P[1], P[2]
    local hx, hy = cx + nx * pitch * ppd, cy + ny * pitch * ppd
    local tri = lcd.drawFilledTriangle or lcd.drawTriangle
    local n, fx, fy, lx, ly = 0, nil, nil, nil, nil   -- points so far, first and last one
    local cut, c1x, c1y, c2x, c2y = 0, nil, nil, nil, nil
    local function add(qx, qy)
      qx, qy = floor(qx + 0.5), floor(qy + 0.5)
      n = n + 1
      if n == 1 then fx, fy = qx, qy elseif n > 2 and tri then tri(fx, fy, lx, ly, qx, qy, HZ.GROUND) end
      lx, ly = qx, qy
    end
    local ax, ay = PX[1], PY[1]
    local da = (ax - hx) * nx + (ay - hy) * ny
    for i = 2, 9 do
      local bx, by = PX[i] or PX[1], PY[i] or PY[1]
      local db = (bx - hx) * nx + (by - hy) * ny
      if da >= 0 then add(ax, ay) end
      if (da >= 0) ~= (db >= 0) then
        local t = da / (da - db)
        local qx, qy = ax + (bx - ax) * t, ay + (by - ay) * t
        add(qx, qy)
        cut = cut + 1
        if cut == 1 then c1x, c1y = lx, ly else c2x, c2y = lx, ly end
      end
      ax, ay, da = bx, by, db
    end
    -- corners wholly on the ground side with the same circles as the sky's rounding, so
    -- no sky pixel stays between the chamfer and the arc
    for _, c in ipairs(G.corners) do
      if (c[1] - hx) * nx + (c[2] - hy) * ny >= rr then circ(c[1], c[2], rr, HZ.GROUND) end
    end
    if cut == 2 then   -- two px wide; the second px stays inside the box
      line(c1x, c1y, c2x, c2y, SOLID, HZ.WHITE)
      line(math.min(c1x + 1, x2), c1y, math.min(c2x + 1, x2), c2y, SOLID, HZ.WHITE)
    end
    -- roll left of the aircraft symbol, pitch below it; ladder numbers keep clear of
    -- both, of the band and status above clear and of the home line at the bottom
    local t, wing, gap = G.s3, L.s(34), G.s12
    local cf, ch, pad = L.f.cap, G.capH, G.s5
    local rt, pt = string.format("%d\194\176", floor(roll + 0.5)), string.format("%+d\194\176", floor(pitch + 0.5))
    local rw, pw = floor(textW(rt, cf) / 2), floor(textW(pt, cf) / 2) + pad
    local rcx, ry, py = cx - wing - G.s14 - rw, cy - floor(ch / 2), cy + G.s14
    rw = rw + pad
    local fh, lowest = G.lblH, y + h - ch - G.s10
    local lflags, xr, yb = CUSTOM_COLOR + L.f.label, x + w, y + h
    for _, m in ipairs(G.ladder) do
      local off = (pitch - m.d) * ppd
      local qx, qy, hw, out = cx + nx * off, cy + ny * off, m.hw, m.out
      local lx1, lx2, tx = floor(qx - dx * hw + 0.5), floor(qx + dx * hw + 0.5), floor(qx + dx * out + 0.5)
      if lx1 > x and lx2 > x and tx - G.s10 > x and lx1 < xr and lx2 < xr and tx + G.s10 < xr then
        local ly1, ly2, ty = floor(qy - dy * hw + 0.5), floor(qy + dy * hw + 0.5), floor(qy + dy * out + 0.5)
        if ly1 > y and ly2 > y and ty - fh > y and ly1 < yb and ly2 < yb and ty + fh < yb then
          line(lx1, ly1, lx2, ly2, SOLID, HZ.WHITE)
          local x0, y0 = tx - m.half, ty - floor(fh / 2)
          local x1, y1 = x0 + m.w, y0 + fh
          if y0 >= clear and y1 <= lowest
             and not (x0 < rcx + rw and x1 > rcx - rw and y0 < ry + ch and y1 > ry)
             and not (x0 < cx + pw and x1 > cx - pw and y0 < py + ch and y1 > py) then
            lcd.setColor(CUSTOM_COLOR, HZ.WHITE)
            lcd.drawText(x0, y0, m.text, lflags)
          end
        end
      end
    end
    rect(cx - wing, cy - 1, wing - gap, t, WARN_COL)
    rect(cx + gap, cy - 1, wing - gap, t, WARN_COL)
    rect(cx - gap - 1, cy - 1, t, G.s8, WARN_COL)
    rect(cx + gap - t + 1, cy - 1, t, G.s8, WARN_COL)
    circ(cx, cy, t, WARN_COL)
    HZ.pill(L, rcx, ry, rt, WARN_COL)
    HZ.pill(L, cx, py, pt, WARN_COL)
    return true
  end

  -- Tape over the box edge x, y, w, h (right: the altitude tape on the right edge), the
  -- name centred in the bottom row (as the home line), no unit: the scale between top0
  -- (under the band letters) and the name moves with v, marks under the band's house
  -- (hide = { x0, y0, x1, y1 }) and below px under the value box left out, ticks on the outer side and the numbers
  -- inside them, v in a box across the tape at the middle (in vcol, default white).
  -- lo: no scale below it (speed). No v: "--".
  function HZ.tape(L, x, y, w, h, v, right, name, lo, vcol, top0, hide, below)
    local G, floor, f = geo(L), math.floor, L.f.cap
    local fh, cy, ppu, rr = G.capH, y + floor(h / 2), G.ppu, G.s4
    local T = G.tape[name]
    if not T then
      T = { nx = x + floor((w - textW(name, f)) / 2), ny = y + h - fh - G.s8, nums = {} }
      T.bottom = T.ny - G.s2 - math.ceil(fh / 2)
      G.tape[name] = T
    end
    HZ.round(x, y, w, h, rr, HZ.PILL, HZ.PILL_OPACITY, right and "right" or "left")   -- outer corners as the box
    dtext(T.nx, T.ny, name, HZ.WHITE, f)
    if v then
      local half, two, rect, text, nums = floor(fh / 2), G.s2, lcd.drawFilledRectangle, lcd.drawText, T.nums
      -- k from the first mark inside top0..bottom, not only inside the box
      local top, bottom, flags = top0 + half, T.bottom, CUSTOM_COLOR + f
      local k0, k1 = math.ceil((v - (bottom - cy + 1) / ppu) / 5), floor((v + (cy - top + 1) / ppu) / 5)
      if lo and k0 * 5 < lo then k0 = math.ceil(lo / 5) end
      local hy0, hy1
      if hide and hide[1] < x + w and hide[3] > x then hy0, hy1 = hide[2] - fh / 2, hide[4] + fh / 2 end
      local over, under, xr = cy - fh, cy + fh + (below or 0), x + w
      lcd.setColor(CUSTOM_COLOR, HZ.GREY)
      for k = k0, k1 do
        local py = cy - floor((k * 5 - v) * ppu + 0.5)
        if py >= top and py <= bottom and (py < over or py > under) and not (hy0 and py > hy0 and py < hy1) then
          if k % 2 == 0 then
            local n = nums[k]
            if not n then
              if (T.count or 0) > 60 then nums, T.count = {}, 0; T.nums = nums end
              local t = tostring(k * 5)
              n = { t, right and xr - G.s8 - G.s3 - textW(t, f) or x + G.s8 + G.s3 }
              nums[k], T.count = n, (T.count or 0) + 1
            end
            rect(right and xr - G.s8 or x, py, G.s8, two, HZ.GREY)
            text(n[2], py - half, n[1], flags)
          else
            rect(right and xr - rr or x, py, rr, two, HZ.GREY)
          end
        end
      end
    end
    local bh = fh + G.s6
    HZ.round(x, cy - floor(bh / 2), w, bh, rr, HZ.PILL)
    local t = v and tostring(floor(v + 0.5)) or "--"
    dtext(x + floor((w - textW(t, f)) / 2), cy - floor(fh / 2), t, v and vcol or HZ.WHITE, f)
  end

  -- Vertical speed at the altitude tape x, y, w, h: a bar on its horizon side from the
  -- middle, up in white when climbing, down in yellow when sinking (full at 5 m/s or
  -- 15 ft/s), and the value in the sensor's unit under the altitude box.
  function HZ.vario(L, x, y, w, h, vs)
    local f, cy = L.f.cap, y + math.floor(h / 2)
    local fh, bw = fontH(f), L.s(5)
    local len = math.floor(math.min(U.vsFull, math.abs(vs)) / U.vsFull * (h / 2 - fh - L.s(14)) + 0.5)
    if len > 0 then
      lcd.drawFilledRectangle(x - bw, vs > 0 and cy - len or cy, bw, len, vs > 0 and HZ.WHITE or WARN_COL)
    end
    local t = (math.abs(vs) < 0.05) and "0.0" or string.format("%+.1f", vs)
    local ny = cy + math.floor(fh / 2) + L.s(6)
    HZ.round(x, ny, w, fh, L.s(4), HZ.PILL)
    dtext(x + math.floor((w - textW(t, f)) / 2), ny, t, HZ.WHITE, f)
  end

  -- Vertical bar from the bottom: track, then a fill of h px in col from the bottom.
  function HZ.vfill(x, bottom, w, h, r, col)
    if h <= 0 then return end
    if h >= 2 * r then fillRounded(x, bottom - h, w, h, r, col)
    else lcd.drawFilledRectangle(x + r, bottom - h, w - 2 * r, h, col) end
  end

  -- Big value with its unit and caption; right-aligned at x when right.
  function HZ.hero(L, x, right, num, unit, col, cap, keep)
    local hf, base = L.hero, L.y(HERO_Y)
    if num == "--" and not keep then col = COLORS.fg end
    local gap = L.s(6)
    local w = textW(num, hf) + gap + textW(unit, L.f.unit)
    local x0 = right and x - w or x
    btext(x0, base, num, col, hf, true)
    btext(x0 + textW(num, hf) + gap, base, unit, col, L.f.unit)
    if right then rtext(x, L.y(HERO_Y + 29), cap, COLORS.muted, L.f.cap)
    else btext(x, L.y(HERO_Y + 29), cap, COLORS.muted, L.f.cap) end
  end

  -- Caption over value (timer, mode) below the stage field; on small screens moved
  -- down so the caption clears the field.
  function HZ.side(L, x, right, cap, value, col)
    local put = right and rtext or btext
    local cy = math.max(L.y(HZ.SIDE_CAP_Y), L.y(HZ.STAGE_Y) + fontH(L.f.stage) + L.s(6)
                        + math.floor(fontH(L.f.label) * BASELINE + 0.5))
    put(x, cy, cap, COLORS.muted, L.f.label)
    put(x, cy + L.y(HZ.SIDE_Y) - L.y(HZ.SIDE_CAP_Y), value or "--", col or COLORS.fg, L.f.side)
  end

  -- Value rows: label left at x, value right-aligned at right. Shorter labels
  -- (row[5], row[6]) stand in when the long one does not fit; draw (optional)
  -- draws the value itself right-aligned: draw(L, right, baseline y, value).
  function HZ.rows(L, x, right, rows)
    for i, row in ipairs(rows) do
      local y = L.y(HZ.ROW0 + (i - 1) * HZ.ROW_H)
      local label, value = row[1], row[2]
      local vw = row[4] and row[4](L, nil, nil, value) or textW(value, L.f.value)
      for k = 5, 6 do
        if row[k] and x + textW(label, L.f.label) + L.s(8) + vw > right then label = row[k] end
      end
      btext(x, y, label, COLORS.muted, L.f.label)
      if row[4] then row[4](L, right, y, value) else rtext(right, y, value, row[3] or COLORS.fg, L.f.value) end
    end
  end

  -- RSSI of both antennas right-aligned at right, the inactive one grey; without
  -- right only the width.
  function HZ.rssi(L, right, y, l)
    local f = L.f.value
    local parts = l.rss2 and { { fmt("%d", l.rss1), 1 }, { " / ", sep = true }, { fmt("%d", l.rss2), 2 } } or { { fmt("%d", l.rssi) } }
    local w = 0
    for _, p in ipairs(parts) do w = w + textW(p[1], f) end
    if not right then return w end
    local x = right - w
    for _, p in ipairs(parts) do
      -- the separator in text colour as in drawRssi
      local col = p.sep and COLORS.fg or (p[2] and l.ant and l.ant ~= p[2]) and COLORS.muted or smallCol(l.rssiLevel)
      btext(x, y, p[1], col, f)
      x = x + textW(p[1], f)
    end
  end

  function HZ.battery(L, z, b, sideCap, sideValue, sideCol)
    local x, bw, r = L.x(18), L.s(HZ.BAR_W), L.s(6)
    local top, bottom = L.y(HZ.BAR_TOP), L.y(HZ.BAR_BOTTOM)
    local stage = b.level or 0
    local col = levelCol(stage)
    drawTitle(L, x, packTitle(L, L.x(HZ.X0) - x, b.name, b.nameShort))
    if not BAR.drawStyled(L, x, top, bw, bottom - top, true, 1, b.pct, 100, col, col,
                          { { b.warn, WARN_RGB }, { b.crit, CRIT_RGB } }) then
      fillRounded(x, top, bw, bottom - top, r, COLORS.track)
      HZ.vfill(x, bottom, bw, math.floor((bottom - top) * math.max(0, math.min(100, b.pct or 0)) / 100), r, col)
      for _, m in ipairs({ { b.warn, WARN_COL }, { b.crit, CRIT_COL } }) do
        lcd.drawFilledRectangle(x - L.s(4), bottom - math.floor((bottom - top) * m[1] / 100) - 1, bw + L.s(8), L.s(3), m[2])
      end
    end
    local tx = x + bw + L.s(14)
    HZ.hero(L, tx, false, fmt("%d", b.pct), "%", col, "REMAINING")
    if sideValue then HZ.side(L, tx, false, sideCap, sideValue, sideCol) end   -- none while Timer 1 is off
    if b.pct then drawStage(L, tx, false, stage, HZ.STAGE_Y) end
    local hot = smallCol(b.vLevel)
    HZ.rows(L, x, L.x(HZ.X0) - L.x(26), {
      { "PACK", fmt("%.1f V", b.volt), hot },
      { "PER CELL", fmt("%.2f V", b.cell), hot },
      { "LEFT", fmtMah(b.left), smallCol(b.level) },
      { "USED", fmtMah(b.used) },
      { "CURRENT", fmtAmps(b.amps) },
    })
  end

  -- Link: range bar on the right edge filling upwards (lightened end with dynamic
  -- power below the maximum), the stage as a field below the mode.
  function HZ.link(L, z, l)
    local right, bw, r = z.w - L.x(18), L.s(HZ.BAR_W), L.s(6)
    local x, top, bottom = right - bw, L.y(HZ.BAR_TOP), L.y(HZ.BAR_BOTTOM)
    local col = STAGE_COL[l.stage] or COLORS.ok
    -- heartbeat in the top right corner while packets arrive, the title right-aligned left of it
    local s, title = L.s(11), l.modLine or "--"
    local tx = right - 2 * HEARTBEAT_R - L.s(10) - textW(title, L.f.title) - s - L.s(8)
    drawTitle(L, tx, title)
    local unknown = l.sensLimit == 0
    local h = bottom - top
    local pct = unknown and 100 or math.max(0, math.min(100, l.range or 0))
    local solid = (l.reserve and not unknown) and math.max(0, pct - l.reserve) or pct
    if not BAR.drawStyled(L, x, top, bw, h, true, -1, pct, solid, col, reserveColor(l.stage),
                          { { not unknown and l.warn, WARN_RGB } }, true) then
      fillRounded(x, top, bw, h, r, COLORS.track)
      local fh, sh = math.floor(h * pct / 100), math.floor(h * solid / 100)
      if fh > sh then HZ.vfill(x, bottom, bw, fh, r, reserveColor(l.stage)) end
      HZ.vfill(x, bottom, bw, sh, r, col)
      if l.warn and not unknown then
        lcd.drawFilledRectangle(x - L.s(4), bottom - math.floor(h * l.warn / 100) - 1, bw + L.s(8), L.s(3), WARN_COL)
      end
    end
    local inner = x - L.s(14)
    local modeCap, modeVal = modeParts(l.mode)
    HZ.hero(L, inner, true, fmt("%d", l.range), "%", col, "RANGELIMIT", unknown)
    HZ.side(L, inner, true, modeCap, modeVal)
    drawStage(L, inner, true, l.stage, HZ.STAGE_Y)
    HZ.rows(L, L.x(HZ.X1) + L.x(26), right, {
      { "LQ", fmt("%d %%", l.lq), smallCol(l.lqStage) },
      { "RSSI dBm", l, nil, HZ.rssi, "RSSI" },
      { "RSNR", fmt("%d dB", l.rsnr) },
      { txLabel(l), fmt("%d mW", l.tpwr), nil, nil, l.pwrTag and ("TX PWR (" .. l.pwrTag .. ")") or "TX PWR",
        l.pwrTag and ("TX (" .. l.pwrTag .. ")") },   -- the tag stays, "PWR" goes when 1000 mW needs the room
    })
  end

  -- Satellites centred over the middle: number, caption and the bars (as on the
  -- compass page) as one group.
  function HZ.sats(L, g)
    local satCol = levelCol(g.satsLevel)
    local num, bw, bg = fmt("%d", g.sats), L.s(8), L.s(3)
    local gw = textW(num, L.hero) + L.s(14) + satBarsW(g, bw, bg)
    local x = L.x(400) - math.floor(gw / 2)
    drawTitle(L, x, "GPS")
    btext(x, L.y(HERO_Y), num, satCol, L.hero)
    btext(x, L.y(HERO_Y + 29), "SATS", COLORS.muted, L.f.cap)
    drawSatBars(L, x + textW(num, L.hero) + L.s(14), g, bw, bg, satCol)
  end

  -- Middle: horizon with tapes, the heading band over its full width at the top and at its bottom home
  -- direction with distance, or the GPS status without a home hint (before home, at
  -- home). FC alerts stay in the header's mode field.
  function HZ.middle(L, g, ctx)
    local x, w = L.x(HZ.X0), L.x(HZ.X1) - L.x(HZ.X0)
    local sm = ctx.smooth or {}
    ctx.smooth = sm
    local lb
    if compass then
      sm.course = compass.smooth(sm.course, g.course)
      sm.rel    = compass.smooth(sm.rel, g.rel)
      lb = select(2, compass.label({ gpsState = g.gpsState, noHome = g.noHome, atHome = g.atHome,
                                     courseValid = g.courseValid, estimated = g.estimated, rel = sm.rel,
                                     sector = g.sector, bearing = g.bearing },
                                   { ahead = g.ahead or 15, behind = g.behind or 165 }))
    end
    local top, h, tw = L.y(HZ.TOP), L.y(HZ.BOTTOM) - L.y(HZ.TOP), L.s(HZ.TAPE_W)
    local cx, fh = x + math.floor(w / 2), fontH(L.f.cap)
    local rel = lb and lb.cap and sm.rel or nil
    if rel then   -- home about behind: the house stays at its edge until home is clearly on the other side
      if sm.side and rel * sm.side < 0 and math.abs(rel) > 180 - HZ.HOLD then rel = sm.side * 180 end
      sm.side = (rel >= 0) and 1 or -1
    end
    -- vertical speed smoothed over time (the sensor steps and arrives irregularly)
    local now = getTime()
    sm.vs = g.vspd and (sm.vs and sm.vs + (g.vspd - sm.vs) * math.min(1, (now - sm.vsAt) / HZ.VS_TAU) or g.vspd)
    sm.vsAt = now
    -- horizon only with pitch and roll (the cores hold the last values, nil: no sensor)
    if g.roll and g.pitch then HZ.attitude(L, x, top, w, h, g, top + L.s(HZ.BAND_H) + L.s(4))
    else fillRounded(x, top, w, h, L.s(4), COLORS.track) end
    local hx, hy, hs = HZ.housePos(L, x, top, w, sm.course, rel)
    local hide = hx and { hx - hs - L.s(2), hy, hx + hs + L.s(2), hy + 2 * hs }
    local top0 = top + L.s(HZ.BAND_BASE + 4)
    HZ.tape(L, x, top, tw, h, g.gspd, false, "SPD", 0, nil, top0, hide)   -- tapes always, "--" without a value
    HZ.tape(L, x + w - tw, top, tw, h, g.alt, true, "ALT", nil, STAGE_COL[g.altLevel], top0, hide,
            sm.vs and fh + L.s(3))   -- red over Max altitude; room for the vertical speed
    if sm.vs then HZ.vario(L, x + w - tw, top, tw, h, sm.vs) end
    HZ.band(L, x, top, w, sm.course, rel)
    local py = top + h - fh - L.s(8)
    if lb and not lb.cap then
      local t = (textW(lb.text, L.f.cap) <= w - 2 * tw) and lb.text or lb.short
      HZ.pill(L, cx, py, t, HZ.LABEL_COL[lb.col] or (lb.col == "muted" and HZ.GREY) or HZ.WHITE)
      return
    end
    -- home: house, direction (with a heading) and distance
    local hs = math.floor(fh * 0.4)
    local text = lb and (lb.text .. "  ") or ""
    local dist = distText(g.dist)   -- km from 1000 m, mi from 5280 ft
    local px = HZ.pill(L, cx, py, text, HZ.WHITE, 2 * hs + L.s(8), dist, STAGE_COL[g.distLevel])   -- distance red over Max distance
    HZ.house(px + hs, py + math.floor((fh - 1.8 * hs) / 2), hs)
  end

  -- The parts that change only with the core's tick.
  HZ.parts = { groups = { { "batt", "sats" }, { "link" } }, make = {
    batt = function(ctx, L, v)
      local w, z = ctx.w, ctx.zone
      if (w.on or {}).lipo == false then return end
      if v.batt then
        if w.flightTime == "timeleft" then
          HZ.battery(L, z, v.batt, "TIME LEFT", v.batt.timeLeft)
        else
          HZ.battery(L, z, v.batt, "TIMER", w.timerS and fmtTimer(w.timerS), smallCol(w.timerLevel))
        end
      elseif v.noPack then
        local x = L.x(18)
        K.drawNoPack(L, x, L.x(HZ.X0) - L.x(26) - x)
      end
    end,
    sats = function(_, L, v) HZ.sats(L, v.gps) end,
    link = function(ctx, L, v)
      if v.link and (ctx.w.on or {}).link ~= false then HZ.link(L, ctx.zone, v.link) end
    end,
  } }

  function HZ.page(ctx, L, z, v)
    -- The widget draws its own page: without GPS, and while the pack selection
    -- is open (too narrow here, the compass page gives it the full column).
    if not v.gps or v.packSel then return false end
    COLORS, U = K.COLORS, K.U
    L.hero = L.f.hero   -- big values as on the compass page
    local w = ctx.w
    PIC.parts(ctx, HZ.parts, L, v, COLORS, BAR.style)
    ctx.marqueeRow = nil   -- next selection starts its marquee anew
    HZ.middle(L, v.gps, ctx)
    if v.link and (w.on or {}).link ~= false and w.linkUp then
      drawHeartbeat(ctx.zone.w - L.x(18) - HEARTBEAT_R, L.y(21) + math.floor(L.s(11) / 2))
    end
  end

  return { flight = HZ.page, follow = function(t) lcd = t end }
end
