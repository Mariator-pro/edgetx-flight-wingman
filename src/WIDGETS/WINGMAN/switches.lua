-- =====================================================================
-- switches.lua  --  Flight Wingman widget: the switch and button page.
-- =====================================================================
-- SD card path: /WIDGETS/WINGMAN/switches.lua
-- Loaded by the widget when the page opens and dropped when it closes. Draws with the
-- widget's helpers and constants passed in K; K.COLORS is set per frame.
--
-- Switch page: title with the source of the modes, the switches as cards in
-- rows of four (two left, two right, as on the radio), each with its channel
-- and per position the FC's modes and the special functions, the current
-- position on a darker band; the stick hint with Exit and, with buttons, the
-- next page. The button page (view.page 2): the same cards in rows of three.
-- Each card is a part, worked out again when the core gives a new one; texts too
-- long for their line scroll, together a part of their own per step.
-- =====================================================================
-- SPDX-License-Identifier: GPL-2.0-only
-- Copyright (C) 2026 Mariator-pro
-- =====================================================================

return function(K)
  local PIC, HDR_H, SCROLL, textW, fontH, dtext = K.PIC, K.HDR_H, K.SCROLL, K.textW, K.fontH, K.dtext
  local rtext, cutText, fillRounded, drawTitle = K.rtext, K.cutText, K.fillRounded, K.drawTitle
  local drawSpeaker, flightLayout, drawStickHint = K.drawSpeaker, K.flightLayout, K.drawStickHint
  local lcd = lcd   -- switched by follow while a part is kept
  local COLORS   -- theme colours of this frame

  local SW_GAP = { card = 10, side = 22 }   -- design px between cards, between the two sides
  local CARDS = 20                          -- cards on a page at most
  local floor, max = math.floor, math.max

  -- Draws a card without its scrolling texts, returned as a list: { x, y, colour,
  -- font, SCROLL text }. pw: card width the padding follows (that of four per
  -- row, so both pages get the same tiles).
  local function drawSwitchCard(c, x, y, w, h, wide, pw)
    local pad = max(3, floor(8 * pw / 180 + 0.5))
    local fName, fRow, fSym = wide and BOLD or SMLSIZE, SMLSIZE, SMLSIZE
    local nh, lh = fontH(fName), fontH(fRow)
    local right, bottom = x + w - pad, y + h - floor(pad / 2)
    local moving = {}
    local function line(tx, ty, t, maxW, col)
      local m = SCROLL.new(t, maxW, fRow)
      if m then moving[#moving + 1] = { tx, ty, col, fRow, m } else dtext(tx, ty, t, col, fRow) end
    end
    fillRounded(x, y, w, h, max(2, floor(pad * 0.75)), COLORS.box)
    local nameW = textW(c.name, fName)
    local tag = c.tag
    if textW(tag, SMLSIZE) > w - 3 * pad - nameW then tag = c.tagShort or tag end
    tag = cutText(tag, "", max(0, w - 3 * pad - nameW), SMLSIZE)
    dtext(x + pad, y + pad, c.name, COLORS.fg, fName)
    dtext(right - textW(tag, SMLSIZE), y + pad + nh - fontH(SMLSIZE), tag, COLORS.muted, SMLSIZE)
    local rect = lcd.drawFilledRectangle
    local half = floor(pad / 2)
    local symW = textW("W", fRow) + pad
    local tileX, tileW, inset = x + pad, symW - half, max(1, floor(pad / 3))
    local bandR = max(2, half)
    local tx = x + pad + symW
    local tw = right - tx
    local gh = floor(lh * 0.6)
    local playX, ghMid = tx + gh + half, floor(lh / 2)
    local ty = y + pad + nh
    -- Modes and special functions on separate lines; when that does not fit,
    -- the functions beside modes only on the current position.
    local need = 0
    for _, p in ipairs(c.pos) do need = need + ((p.modes and p.sf) and 2 or 1) end
    local all = ty + need * lh <= bottom
    for _, p in ipairs(c.pos) do
      local sf = p.sf
      if p.modes and not (all or p.cur) then sf = nil end
      local lh2 = ((p.modes and sf) and 2 or 1) * lh
      if ty + lh2 > bottom then break end
      -- The symbol on a tile over all lines of its position, accent when current.
      if p.cur then fillRounded(x + half, ty, w - pad, lh2, bandR, COLORS.swCur) end
      local th = lh2 - 2 * inset
      local col = p.cur and COLORS.accent or COLORS.swTile   -- two rectangles: 1 px corners, no circles
      rect(tileX + 1, ty + inset, tileW - 2, th, col)
      rect(tileX, ty + inset + 1, tileW, th - 2, col)
      dtext(tileX + floor((tileW - textW(p.sym, fSym)) / 2), ty + inset + floor(th / 2),
            p.sym, p.cur and COLORS.swOnAccent or COLORS.fg, fSym + VCENTER)
      if p.modes then line(tx, ty, p.modes, tw, COLORS.fg) end
      if sf then
        local sy, sx = p.modes and ty + lh or ty, tx
        if p.play then
          drawSpeaker(sx, sy + ghMid, gh, false, false)
          sx = playX
        end
        line(sx, sy, sf, right - sx, COLORS.muted)
      end
      ty = ty + lh2
    end
    return moving
  end

  -- The cards of a view by their place on the page, once per view.
  local function cardsOf(v)
    local cards, cols = {}, v.cols or 4
    for n = 1, CARDS do
      local row = v.rows[floor((n - 1) / cols) + 1]
      cards[n] = row and row[(n - 1) % cols + 1] or false
    end
    return cards
  end
  -- Part of card n; its scrolling texts in ctx.swMoving[n].
  local function cardPart(n)
    return function(ctx, L, v)
      local moving = ctx.swMoving
      moving[n], ctx.swCards = nil, (ctx.swCards or 0) + 1
      local c = v.cards[n]
      if not c then return end
      local z = ctx.zone
      local x0, right = L.x(18), z.w - L.x(18)
      local top = L.y(46)
      local bottom = z.h - fontH(SMLSIZE) - L.s(26)
      local gap, side, rgap = L.x(SW_GAP.card), L.x(SW_GAP.side), L.s(SW_GAP.card)
      local cols = v.cols or 4
      -- Four per row: two left, two right with the wider gap between the sides.
      local split = cols == 4 and side - gap or 0
      local cw = floor((right - x0 - split - (cols - 1) * gap) / cols)
      local pw = floor((right - x0 - side - 2 * gap) / 4)
      local rows = max(1, #v.rows)
      local ch = floor((bottom - top - (rows - 1) * rgap) / rows)
      local r, i = floor((n - 1) / cols), (n - 1) % cols
      moving[n] = drawSwitchCard(c, x0 + i * (cw + gap) + ((i > 1) and split or 0), top + r * (ch + rgap),
                                 cw, ch, z.w >= 700, pw)
    end
  end

  local PAGE = { first = 2, groups = {
    { "head", still = true, key = function(_, v) return v.src or false end },
  }, make = {
    head = function(ctx, L, v)
      local x0, right = L.x(18), ctx.zone.w - L.x(18)
      local title = v.page == 2 and "BUTTONS" or "SWITCHES"
      drawTitle(L, x0, title)
      if v.src then
        local titleR = x0 + L.s(19) + textW(title, L.f.title) + L.x(16)
        rtext(right, L.y(31), cutText(v.src, "", right - titleR, SMLSIZE), COLORS.muted, SMLSIZE)
      end
    end,
  } }
  for n = 1, CARDS do
    PAGE.make[n] = cardPart(n)
    PAGE.groups[n + 1] = { n, still = true, key = function(_, v) return v.cards[n] end }
  end
  -- The scrolling texts at their present step; ctx.swLate: some are still to be
  -- measured. ctx.swTexts: all of them, for measureAhead.
  function PAGE.make.moving(ctx)
    local now, late, all = getTime(), false, {}
    SCROLL.left = 5
    for n = 1, CARDS do
      for _, m in ipairs(ctx.swMoving[n] or {}) do
        local text, behind = SCROLL.at(m[5], now)
        dtext(m[1], m[2], text, m[3], m[4])
        late = late or behind
        all[#all + 1] = m[5]
      end
    end
    if late then ctx.swLate = (ctx.swLate or 0) + 1 end
    ctx.swTexts, ctx.swNext, ctx.swFresh = all, 1, true
  end
  PAGE.groups[CARDS + 2] = { "moving", still = true, key = function(ctx)
    return PIC.mark(ctx, "moving", SCROLL.step(getTime()), ctx.swCards, ctx.swLate)
  end }
  -- Between two steps: the next one of a few texts per call, not beside the part itself.
  local function measureAhead(ctx)
    if ctx.swFresh then ctx.swFresh = nil; return end
    local all, now = ctx.swTexts or {}, getTime()
    SCROLL.left = 6
    while SCROLL.left > 0 and ctx.swNext <= #all do
      SCROLL.ahead(all[ctx.swNext], now)
      ctx.swNext = ctx.swNext + 1
    end
  end

  local function draw(ctx)
    COLORS = K.COLORS
    local z, w = ctx.zone, ctx.w
    local v = w.sw
    if z.h - HDR_H < 8 * fontH(SMLSIZE) then return end
    ctx.swMoving, v.cards = ctx.swMoving or {}, v.cards or cardsOf(v)
    local shown = ctx.pics and ctx.pics.full
    PIC.update(ctx, PAGE, flightLayout(z), v, COLORS, v.page or 0)
    PIC.show(ctx, "head")
    if shown and ctx.pics.full then   -- the cards all at once
      for n = 1, CARDS do PIC.show(ctx, n) end
      PIC.show(ctx, "moving")
      if not (ctx.ticked or ctx.busy) then measureAhead(ctx) end
    end
    drawStickHint(z, { left = "Exit", right = v.more and (v.page == 2 and "Switches" or "Buttons") or nil,
                       hold = w.waitHold, stick = w.stick, armed = w.closeArmed })
  end

  return { draw = draw, follow = function(t) lcd = t end }
end
