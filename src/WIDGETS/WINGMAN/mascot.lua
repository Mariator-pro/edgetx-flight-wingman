-- =====================================================================
-- mascot.lua  --  Flight Wingman widget: the mascots Quad and Scout.
-- =====================================================================
-- SD card path: /WIDGETS/WINGMAN/mascot.lua
-- Loaded once by the widget and kept. Draws with the widget's helpers and constants passed
-- in K; K.COLORS is set per frame. Never part of a kept picture: they move in every call.
--
-- Drawn in a 150 x 122 design box, scaled with the page: quad(mx, my, k, t, sad, calc, o)
-- and scout(mx, my, k, t, sad, calc), mx, my the box's corner, k px per design unit, t
-- getTime(), sad for an error, calc the battery check's share of its run (0..1) or nil.
-- Animation from getTime() (rocks on its foot, props spin, arcs pulse outwards, red tip
-- pulses like the heartbeat, eyes blink and now and then look ahead). The API cannot
-- rotate shapes, so the rocking figure is built from triangles and circles at rotated
-- points.
-- =====================================================================
-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 Mariator-pro
-- =====================================================================

return function(K)
  local mixRGB, fillTri, thickLine, drawHeartbeat = K.mixRGB, K.fillTri, K.thickLine, K.drawHeartbeat
  local WHITE, DARK_TEXT = K.WHITE, K.DARK_TEXT
  local COLORS   -- theme colours of this frame

  local ROCK_T, ARC_T, BLINK_T = 500, 180, 500   -- periods in getTime ticks
  local ROCK_DEG = 6                             -- rocking amplitude
  local LOOK_T, LOOK_FROM, LOOK_TO, LOOK_EASE = 800, 450, 650, 20   -- looks ahead 2 s every 8 s
  local PIVOT_U, PIVOT_V = 75, 100               -- rocking point (design units)
  local ARC_R = { 12, 20, 28 }
  local ANT_DEG = -20    -- antenna leans left, arcs follow it
  local TIP_DIM = 0.35   -- antenna tip at its dimmest: 35 % red
  local PROP_DEG = 3     -- prop turn per getTime tick
  -- Battery check as shares of its run: four steps up to CALC_FULL (each grows
  -- within CALC_GROW), flash until CALC_FULL + 0.1, one wink at the end (from
  -- CALC_FULL + 0.1 to + 0.25).
  local CALC_FULL, CALC_GROW = 0.7, 0.05
  local BATT_EMPTY = lcd.RGB( 74,  67,  48)
  local BATT_FLASH = lcd.RGB(255, 244, 176)

  -- Quad parts, same in Dark and Light.
  local CARBON    = lcd.RGB( 38,  38,  38)
  local PLATE     = lcd.RGB( 42,  42,  42)
  local BATT      = lcd.RGB(240, 192,  32)
  local BATT_TOP  = lcd.RGB(246, 216,  96)
  local LENS      = lcd.RGB( 28,  47,  69)

  -- Props: centre, radii, blade angle, turning direction (diagonal pairs alike).
  local REAR_PROPS  = { { 38, 66, 20, 5.5, 60, 1 }, { 112, 66, 20, 5.5, 0, -1 } }
  local FRONT_PROPS = { { 22, 86, 25, 7, 20, -1 }, { 128, 86, 25, 7, 80, 1 } }

  local ELLIPSE_STEPS = 10   -- corners of a prop disc
  local CORNER_STEPS = 5     -- segments per rounded corner of Scout's head

  -- Convex polygon as a fan from its centre (cu, cv): no seams. rim: its corners,
  -- u and v in turn. ax to sk turn design points into pixels, as P in the mascots,
  -- written out here: a call per point costs twice the instructions. dk: ck for v
  -- when the figure is squashed.
  local function fan(ax, ay, ck, sk, cu, cv, rim, col, dk)
    dk = dk or ck
    local tri = lcd.drawFilledTriangle or lcd.drawTriangle
    local n = #rim
    local cx, cy = (ax + cu * ck - cv * sk) // 1, (ay + cu * sk + cv * dk) // 1
    local u, v = rim[n - 1], rim[n]
    local px, py = (ax + u * ck - v * sk) // 1, (ay + u * sk + v * dk) // 1
    for i = 1, n, 2 do
      u, v = rim[i], rim[i + 1]
      local x, y = (ax + u * ck - v * sk) // 1, (ay + u * sk + v * dk) // 1
      tri(cx, cy, px, py, x, y, col)
      px, py = x, y
    end
  end

  -- Battery check at share p (0..1) of its run: fill level 0..1, flash, wink.
  local function calcState(p, t)
    local level, step = 1, CALC_FULL / 4
    if p < CALC_FULL then
      local e = math.min(1, (p % step) / CALC_GROW)
      level = math.min(1, math.floor(p / step) / 4 + 0.25 * (0.5 - 0.5 * math.cos(math.pi * e)))
    end
    return level, p >= CALC_FULL and p < CALC_FULL + 0.1 and math.floor(t / 6) % 2 == 0,
           p >= CALC_FULL + 0.1 and p < CALC_FULL + 0.25
  end

  -- Curve of a mouth or a winking eye (^) from u1, v1 over du, bent by dv in the middle,
  -- through the mascot's point mapping P.
  local function drawCurve(P, u1, v1, du, dv, col)
    local px, py
    for i = 0, 4 do
      local s = i / 4   -- quadratic curve: dv is the bend at the middle
      local x, y = P(u1 + du * s, v1 + 4 * dv * s * (1 - s))
      if px then thickLine(px, py, x, y, col); thickLine(px, py + 1, x, y + 1, col) end
      px, py = x, y
    end
  end

  -- Scout's head: accent rim around the body colour, ears on both sides. Rounded
  -- rectangles, worked out once: centre, corners (for fan), colour name.
  local S_HEAD = {}
  for i, b in ipairs({ { 34, 64, 6, 18, 2, "muted" }, { 110, 64, 6, 18, 2, "muted" },
                       { 40, 46, 70, 56, 16, "accent" }, { 43, 49, 64, 50, 13, "head" } }) do
    local u, v, w, h, r = b[1], b[2], b[3], b[4], b[5]
    local rim = {}
    for q, c in ipairs({ { u + w - r, v + r }, { u + w - r, v + h - r }, { u + r, v + h - r }, { u + r, v + r } }) do
      for j = 0, CORNER_STEPS do
        local a = math.rad(-90 + (q - 1) * 90 + j * 90 / CORNER_STEPS)
        rim[#rim + 1] = c[1] + r * math.cos(a)
        rim[#rim + 1] = c[2] + r * math.sin(a)
      end
    end
    S_HEAD[i] = { u + w / 2, v + h / 2, rim, b[6] }
  end

  local function drawScout(mx, my, k, t, sad, calc)
    COLORS = K.COLORS
    local deg = calc and 0 or ROCK_DEG * math.sin(2 * math.pi * (t % ROCK_T) / ROCK_T)
    local c, sn = math.cos(math.rad(deg)), math.sin(math.rad(deg))
    -- Design point rotated about the pivot (positive = clockwise), in pixels;
    -- the constant part worked out once per frame.
    local ck, sk = c * k, sn * k
    local ax = mx + (PIVOT_U - PIVOT_U * c + PIVOT_V * sn) * k + 0.5
    local ay = my + (PIVOT_V - PIVOT_U * sn - PIVOT_V * c) * k + 0.5
    local function P(u, v)
      return (ax + u * ck - v * sk) // 1, (ay + u * sk + v * ck) // 1
    end
    local function S(n) return math.max(1, math.floor(n * k + 0.5)) end
    local function rect(u, v, w, h, col)
      local x1, y1 = P(u, v)
      local x2, y2 = P(u + w, v)
      local x3, y3 = P(u + w, v + h)
      local x4, y4 = P(u, v + h)
      fillTri(x1, y1, x2, y2, x3, y3, col)
      fillTri(x1, y1, x3, y3, x4, y4, col)
    end
    local function circle(u, v, r, col)
      local x, y = P(u, v)
      lcd.drawFilledCircle(x, y, S(r), col)
    end

    -- Antenna on top of the head, arcs around its tip.
    local bx, by = P(75, 46)
    local ex, ey = P(75, 28)
    local tx, ty = P(75, 23)
    thickLine(bx, by, ex, ey, COLORS.muted)
    local level, flash, wink
    if calc then
      -- Battery floating right of the antenna: outline, nub, fill.
      level, flash, wink = calcState(calc, t)
      local ix, iy = P(92, 14 + 1.5 * math.sin(2 * math.pi * (t % 120) / 120))
      local iw, ih, lw = S(26), S(13), S(2)
      lcd.drawRectangle(ix, iy, iw, ih, COLORS.muted, lw)
      lcd.drawFilledRectangle(ix + iw, iy + S(3.5), S(3), S(6), COLORS.muted)
      local fw = math.floor((iw - 2 * lw - 2) * level + 0.5)
      if fw > 0 then lcd.drawFilledRectangle(ix + lw + 1, iy + lw + 1, fw, ih - 2 * lw - 2, flash and BATT_FLASH or BATT) end
    end
    if sad then
      drawHeartbeat(tx, ty, S(5), nil, TIP_DIM)   -- tip stays dim, no arcs
    elseif lcd.drawAnnulus then
      local w = math.max(2, math.floor(3 * k + 0.5))
      for i, r in ipairs(ARC_R) do
        local ph = ((t - (i - 1) * 30) % ARC_T) / ARC_T
        if ph > 0.1 and ph < 0.65 then
          local ro = math.floor(r * k + 0.5)
          lcd.drawAnnulus(tx, ty, ro - w, ro, (deg - 45) % 360, (deg + 45) % 360, COLORS.accent)
        end
      end
    end
    if not sad then drawHeartbeat(tx, ty, S(5), TIP_DIM) end   -- tip pulses like the heartbeat, dimmed only

    for _, b in ipairs(S_HEAD) do fan(ax, ay, ck, sk, b[1], b[2], b[3], COLORS[b[4]]) end

    -- Eyes looking up at the antenna, now and then straight ahead (pupils glide
    -- down and back); a short blink once per rock.
    local lt = t % LOOK_T
    local ahead = math.max(0, math.min(1, (lt - LOOK_FROM) / LOOK_EASE, (LOOK_TO - lt) / LOOK_EASE))
    local pupilV = sad and 73 or (67 + 3 * ahead)   -- sad: looks down
    local pupilU = 0
    local blink = (t % BLINK_T) >= 290 and (t % BLINK_T) < 305
    if calc then pupilV, pupilU, blink = 66.2, 2.5, false end   -- up at the battery
    for i, eu in ipairs({ 62, 88 }) do
      if calc and wink and i == 2 then
        drawCurve(P, eu - 7, 71, 14, -3, COLORS.eyeRing or WHITE)
      elseif blink then
        rect(eu - 8, 69, 16, 3, COLORS.eyeRing or WHITE)
      else
        if COLORS.eyeRing then circle(eu, 70, 9.5, COLORS.eyeRing) end
        circle(eu, 70, 8, WHITE)
        circle(eu + pupilU, pupilV, 4, DARK_TEXT)
      end
    end
    if sad then
      drawCurve(P, 68, 93, 14, -3.5, COLORS.accent)   -- mouth as a downward arc
      return
    end
    if calc then return drawCurve(P, 70, 88, 10, 2.5, COLORS.accent) end   -- smiles all through the check
    local mx2, my2 = P(75, 89)
    lcd.drawCircle(mx2, my2, S(4), COLORS.accent)
    lcd.drawCircle(mx2, my2, S(3), COLORS.accent)
  end

  -- The quad's fixed shapes in drawing order, corners worked out once; every frame
  -- only turns and draws them. Four corners and colour, or a circle: u, v, radius,
  -- false, colour. Colours are names in COLORS (they change with the theme) or fixed.
  local Q_BACK, Q_PLATE, Q_BATT, Q_STRAP, Q_BODY = {}, {}, {}, {}, {}
  do
    local list
    local function quad(...) list[#list + 1] = { ... } end
    local function rect(u, v, w, h, col) quad(u, v, u + w, v, u + w, v + h, u, v + h, col) end
    -- Straight bar of width w (design units) from one point to another.
    local function bar(u1, v1, u2, v2, w, col)
      local du, dv = u2 - u1, v2 - v1
      local f = w / 2 / math.sqrt(du * du + dv * dv)
      local nu, nv = -dv * f, du * f
      quad(u1 + nu, v1 + nv, u2 + nu, v2 + nv, u2 - nu, v2 - nv, u1 - nu, v1 - nv, col)
    end
    -- Larger circles also get their outline (u and v in turn), for a squashed quad.
    local function circle(u, v, r, col)
      local rim = r > 5 and {} or nil
      for i = 1, rim and 8 or 0 do
        local a = math.pi * i / 4
        rim[2 * i - 1], rim[2 * i] = u + r * math.cos(a), v + r * math.sin(a)
      end
      list[#list + 1] = { u, v, r, false, col, rim }
    end
    -- Rounded rectangle: two crossed rectangles and a circle per corner.
    local function rounded(u, v, w, h, r, col)
      rect(u + r, v, w - 2 * r, h, col)
      rect(u, v + r, w, h - 2 * r, col)
      circle(u + r, v + r, r, col)
      circle(u + w - r, v + r, r, col)
      circle(u + r, v + h - r, r, col)
      circle(u + w - r, v + h - r, r, col)
    end

    list = Q_BACK   -- rear arms and motors behind the body
    bar(75, 80, 38, 74, 4, CARBON)
    bar(75, 80, 112, 74, 4, CARBON)
    rect(33, 68, 10, 8, "muted")
    rect(107, 68, 10, 8, "muted")

    list = Q_PLATE
    quad(52, 52, 98, 52, 100, 58, 50, 58, PLATE)

    list = Q_BATT   -- top face lighter
    quad(58, 30, 92, 30, 95, 38, 55, 38, BATT_TOP)
    rect(55, 38, 40, 15, BATT)

    list = Q_STRAP   -- and the antenna from the battery
    rect(55, 38, 40, 4, PLATE)
    quad(72, 30, 78, 30, 79, 38, 71, 38, "strapTop")
    rect(71, 38, 8, 15, "accent")
    bar(64, 34, 58, 18, 2.5, "muted")

    list = Q_BODY   -- front arms, bottom plate, front motors with accent caps
    bar(75, 96, 22, 100, 6, CARBON)
    bar(75, 96, 128, 100, 6, CARBON)
    quad(50, 96, 100, 96, 104, 102, 46, 102, PLATE)
    rect(15, 90, 14, 12, "muted")
    rect(121, 90, 14, 12, "muted")
    rect(15, 88, 14, 4, "accent")
    rect(121, 88, 14, 4, "accent")
    -- Camera as the face: TPU mount, accent rim, the real lens small on the forehead.
    rect(47, 64, 5, 32, "tpu")
    rect(98, 64, 5, 32, "tpu")
    rounded(51, 60, 48, 40, 9, "accent")
    rounded(54, 63, 42, 34, 7, "head")
    circle(75, 67, 1.5, LENS)

    -- Outline of each prop disc, u and v in turn.
    for _, props in ipairs({ REAR_PROPS, FRONT_PROPS }) do
      for _, p in ipairs(props) do
        p.rim = {}
        for i = 1, ELLIPSE_STEPS do
          local a = 2 * math.pi * i / ELLIPSE_STEPS
          p.rim[2 * i - 1], p.rim[2 * i] = p[1] + p[3] * math.cos(a), p[2] + p[4] * math.sin(a)
        end
      end
    end
  end

  -- o: pose from the start animation (intro.lua): deg (lean, turning into the rocking
  -- with settle 0..1), sy (squashed on its feet), turn (angle per prop), still (no
  -- discs), noBatt, lift (battery above its place, design units), flash (0..1), dim (tip
  -- without pulse), quiet (no arcs), closed, wide, eyeU, eyeV (eyes), smile.
  local function drawQuad(mx, my, k, t, sad, calc, o)
    COLORS = K.COLORS
    local deg = calc and 0 or ROCK_DEG * math.sin(2 * math.pi * (t % ROCK_T) / ROCK_T)
    if o then deg = o.deg + (deg - o.deg) * o.settle end
    local c, sn = math.cos(math.rad(deg)), math.sin(math.rad(deg))
    -- Design point rotated about the pivot (positive = clockwise), in pixels. The
    -- loops below write P out instead of calling it: half the instructions.
    local ck, sk = c * k, sn * k
    local dk, sy = ck, o and o.sy   -- dk: ck for v
    if sy then ck, dk = ck / math.sqrt(sy), ck * sy end
    local ax = mx + PIVOT_U * k - PIVOT_U * ck + PIVOT_V * sk + 0.5
    local ay = my + PIVOT_V * k - PIVOT_U * sk - PIVOT_V * dk + 0.5
    local colors, max = COLORS, math.max
    local tri, disc, line = lcd.drawFilledTriangle or lcd.drawTriangle, lcd.drawFilledCircle, lcd.drawLine
    local function P(u, v)
      return (ax + u * ck - v * sk) // 1, (ay + u * sk + v * dk) // 1
    end
    local function S(n) return max(1, (n * k + 0.5) // 1) end
    local function circle(u, v, r, col)
      local x, y = P(u, v)
      disc(x, y, S(r), col)
    end
    local function quad(u1, v1, u2, v2, u3, v3, u4, v4, col)
      local x1, y1 = P(u1, v1)
      local x2, y2 = P(u2, v2)
      local x3, y3 = P(u3, v3)
      local x4, y4 = P(u4, v4)
      tri(x1, y1, x2, y2, x3, y3, col)
      tri(x1, y1, x3, y3, x4, y4, col)
    end
    local function rect(u, v, w, h, col) quad(u, v, u + w, v, u + w, v + h, u, v + h, col) end
    local function shapes(list, up)   -- up: design units above their place
      local ax, ay, ck, sk, dk, tri, colors = ax, ay - (up or 0) * dk, ck, sk, dk, tri, colors
      for i = 1, #list do
        local s = list[i]
        local u, v, u2, v2 = s[1], s[2], s[3], s[4]
        local x1, y1 = (ax + u * ck - v * sk) // 1, (ay + u * sk + v * dk) // 1
        if v2 then
          local col = s[9]
          col = colors[col] or col
          u, v = s[5], s[6]
          local x3, y3 = (ax + u * ck - v * sk) // 1, (ay + u * sk + v * dk) // 1
          u, v = s[7], s[8]
          tri(x1, y1, (ax + u2 * ck - v2 * sk) // 1, (ay + u2 * sk + v2 * dk) // 1, x3, y3, col)
          tri(x1, y1, x3, y3, (ax + u * ck - v * sk) // 1, (ay + u * sk + v * dk) // 1, col)
        elseif sy and s[6] then
          fan(ax, ay, ck, sk, u, v, s[6], colors[s[5]] or s[5], dk)
        else
          disc(x1, y1, max(1, (u2 * k + 0.5) // 1), colors[s[5]] or s[5])
        end
      end
    end
    -- Props: disc and three blades (2 px lines) while spinning, only the blades
    -- when stopped.
    local spin = sad and 0 or t * PROP_DEG
    local still, turn = sad or (o and o.still), o and o.turn
    local function props(list)
      local ax, ay, ck, sk, dk, line, solid = ax, ay, ck, sk, dk, line, SOLID
      local discCol, accent = colors.disc, colors.accent
      for n = 1, #list do
        local p = list[n]
        local u, v = p[1], p[2]
        local cx, cy = (ax + u * ck - v * sk) // 1, (ay + u * sk + v * dk) // 1
        if not still then fan(ax, ay, ck, sk, u, v, p.rim, discCol, dk) end
        local angle = p[5] + p[6] * (turn and turn[(list == FRONT_PROPS and 2 or 0) + n] or spin)
        for i = 0, 2 do
          local a = math.rad(angle + i * 120)
          local bu, bv = u + p[3] * math.cos(a), v + p[4] * math.sin(a)
          local x, y = (ax + bu * ck - bv * sk) // 1, (ay + bu * sk + bv * dk) // 1
          line(cx, cy, x, y, solid, accent)
          line(cx + 1, cy, x + 1, y, solid, accent)
          line(cx, cy + 1, x, y + 1, solid, accent)
          line(cx + 1, cy + 1, x + 1, y + 1, solid, accent)
        end
        if list == FRONT_PROPS then disc(cx, cy, S(2.5), colors.tpu) end   -- hub on top
      end
    end

    shapes(Q_BACK)
    props(REAR_PROPS)
    shapes(Q_PLATE)
    local noBatt, lift = o and o.noBatt, o and o.lift or 0
    local level, flash, wink
    if calc then
      -- Battery check: the front empty, filling in four cells; flashes when full.
      level, flash, wink = calcState(calc, t)
      quad(58, 30, 92, 30, 95, 38, 55, 38, flash and BATT_FLASH or BATT_TOP)
      rect(55, 38, 40, 15, BATT_EMPTY)
      if level > 0 then rect(55, 42, 40 * level, 11, flash and BATT_FLASH or BATT) end
      for i = 1, 3 do rect(54.5 + 10 * i, 42, 1, 11, PLATE) end
    elseif not noBatt then
      shapes(Q_BATT, lift)
      if o and o.flash then
        quad(58, 30, 92, 30, 95, 38, 55, 38, mixRGB({ 246, 216, 96 }, { 255, 244, 176 }, o.flash))
        rect(55, 38, 40, 15, mixRGB({ 240, 192, 32 }, { 255, 244, 176 }, o.flash))
      end
    end
    if not noBatt then shapes(Q_STRAP, lift) end

    -- Arcs around the antenna's tip.
    local tx, ty = P(57, 14 - lift)
    if sad then
      drawHeartbeat(tx, ty, S(5), nil, TIP_DIM)   -- tip stays dim, no arcs
    elseif lcd.drawAnnulus and not (o and o.quiet) then
      local w = math.max(2, math.floor(3 * k + 0.5))
      local dir = deg + ANT_DEG
      for i, r in ipairs(ARC_R) do
        local ph = ((t - (i - 1) * 30) % ARC_T) / ARC_T
        if ph > 0.1 and ph < 0.65 then
          local ro = math.floor(r * k + 0.5)
          lcd.drawAnnulus(tx, ty, ro - w, ro, (dir - 45) % 360, (dir + 45) % 360, COLORS.accent)
        end
      end
    end
    if not sad and not noBatt then drawHeartbeat(tx, ty, S(5), TIP_DIM, o and o.dim and TIP_DIM or nil) end   -- tip pulses like the heartbeat, dimmed only

    shapes(Q_BODY)

    -- Eyes looking up at the antenna, now and then straight ahead (pupils glide
    -- down and back); a short blink once per rock.
    local lt = t % LOOK_T
    local ahead = math.max(0, math.min(1, (lt - LOOK_FROM) / LOOK_EASE, (LOOK_TO - lt) / LOOK_EASE))
    local pupilV = sad and 81 or (75 + 3 * ahead)   -- sad: looks down
    local blink = (t % BLINK_T) >= 290 and (t % BLINK_T) < 305
    if calc then pupilV, blink = 74.2, false end   -- up at the battery
    local pupilU, wide = 0, 1
    if o then
      pupilU, pupilV = o.eyeU, o.eyeV + (pupilV - o.eyeV) * o.settle
      wide, blink = o.wide, o.closed or (blink and o.settle > 0)
    end
    for i, eu in ipairs({ 66, 84 }) do
      if calc and wink and i == 2 then
        drawCurve(P, eu - 6, 79, 12, -3, COLORS.eyeRing or WHITE)
      elseif blink then
        rect(eu - 7, 77, 14, 3, COLORS.eyeRing or WHITE)
      else
        if COLORS.eyeRing then circle(eu, 78, 8.5 * wide, COLORS.eyeRing) end
        circle(eu, 78, 7 * wide, WHITE)
        circle(eu + pupilU, pupilV, 3.5, DARK_TEXT)
      end
    end
    if sad then
      drawCurve(P, 70, 95, 10, -3, COLORS.accent)   -- mouth as a downward arc
    elseif calc or (o and o.smile) then
      drawCurve(P, 71, 90, 8, 2, COLORS.accent)   -- smiles all through the check
    else
      local mx2, my2 = P(75, 91)
      lcd.drawCircle(mx2, my2, S(3), COLORS.accent)
      lcd.drawCircle(mx2, my2, S(2), COLORS.accent)
    end

    -- Front props over the arms and the sides of the face.
    props(FRONT_PROPS)
  end

  return { quad = drawQuad, scout = drawScout, fan = fan, BATT = BATT }
end
