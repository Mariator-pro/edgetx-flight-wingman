-- =====================================================================
-- intro.lua  --  Start animation of the Wingman widget: the quad mascot.
-- =====================================================================
-- SD card path: /WIDGETS/WINGMAN/intro.lua
-- Loaded once by main.lua after power-on and dropped when it is over. The quad
-- drops in asleep, gets its battery, starts its motors one by one, takes off and
-- lands in its place on the wait page.
-- Returns function(K), K the helpers of main.lua (K.mascot: mascot.lua), and from it
-- { draw }: draw(ctx, mx, my, k, t, T): mx, my, k the mascot's place on the wait page,
-- t getTime(), T seconds since the start (0..4).
-- =====================================================================

-- Moments in seconds.
local DROP, GROUND    = 0.5, 0.78    -- the quad falls in and touches down
local PACK, CLICK     = 1.08, 1.32   -- the battery falls and clicks in
local AWAKE, SMILE    = 1.4, 1.95
local BLINK, BLINK_TO = 1.88, 1.95
local TWITCH          = 1.62         -- first motor, the others 0.1 s apart
local SPIN, DISCS     = 2, 2.25      -- motors run up, props shown as discs
local LIFT            = 2.5
local SETTLE, SETTLED = 3.45, 3.95   -- the flight turns into the wait page's rocking

local floor, max, min, sin, cos, exp = math.floor, math.max, math.min, math.sin, math.cos, math.exp

local function share(T, a, b) return max(0, min(1, (T - a) / (b - a))) end
local function smooth(p) return p * p * (3 - 2 * p) end
local function mix(a, b, p) return a + (b - a) * p end

-- Smooth curve through { time, value } points, never beyond a point's value.
local function track(pts)
  local n, slope, m = #pts, {}, {}
  for i = 1, n - 1 do slope[i] = (pts[i + 1][2] - pts[i][2]) / (pts[i + 1][1] - pts[i][1]) end
  for i = 1, n do
    local a, b = slope[i - 1], slope[i]
    m[i] = a and b and a * b > 0 and 2 * a * b / (a + b) or 0
  end
  return function(T)
    if T <= pts[1][1] then return pts[1][2] end
    if T >= pts[n][1] then return pts[n][2] end
    local i = 1
    while T > pts[i + 1][1] do i = i + 1 end
    local h = pts[i + 1][1] - pts[i][1]
    local p = (T - pts[i][1]) / h
    local q = p * p
    local r = q * p
    return (2 * r - 3 * q + 1) * pts[i][2] + (r - 2 * q + p) * h * m[i]
           + (3 * q - 2 * r) * pts[i + 1][2] + (r - q) * h * m[i + 1]
  end
end

-- Take-off to landing. way: share of the way from the ground to the wait page's
-- place; dx, dy: beside that way, in px of an 800 x 480 screen.
local WAY  = track({ { 2.88, 0 }, { 3.24, 1 } })
local DX   = track({ { 2.5, 0 }, { 2.88, 100 }, { 3.24, -50 }, { 3.55, 4 }, { 3.75, 0 } })
local DY   = track({ { 2.5, 0 }, { 2.88, -102 }, { 3.24, 23 }, { 3.55, -12 }, { 3.75, 0 } })
local SIZE = track({ { 2.5, 0 }, { 3.5, 1 } })
local LEAN = track({ { 2.45, 0 }, { 2.64, 12 }, { 2.86, 6 }, { 3.05, -20 }, { 3.3, -4 }, { 3.48, 9 }, { 3.75, 0 } })
local EYE_U = track({ { 2.55, 0 }, { 2.7, 3 }, { 3, -3 }, { 3.4, 0 } })
local EYE_V = track({ { 1.4, 74 }, { 1.7, 78 }, { 2.5, 76 } })

local START_K  = 2.75   -- px per design unit on the ground, 800 x 480
local GROUND_Y = 356
local BODY_V, FEET_V, PIVOT_V = 78, 102, 100   -- the quad's middle, feet and rocking point (design units)

-- Squash after an impact at time at, dying away.
local function bounce(T, at, depth)
  local e = T - at
  return e < 0 and 0 or depth * exp(-e * 11) * cos(e * 26)
end

local DISC = {}   -- unit circle, u and v in turn
for i = 1, 14 do
  local a = 2 * math.pi * i / 14
  DISC[2 * i - 1], DISC[2 * i] = cos(a), sin(a)
end
local RAYS = {}   -- strokes around the battery when it clicks in
for i, deg in ipairs({ -160, -140, -120, -60, -40, -20 }) do RAYS[i] = { cos(math.rad(deg)), sin(math.rad(deg)) } end

return function(K)
  local thickLine, drawQuad, fan = K.thickLine, K.mascot.quad, K.mascot.fan
  local RAY_COL, SHADOW = K.mascot.BATT, lcd.RGB(10, 11, 10)
  local pose, turn, shadow = {}, {}, {}

  local function draw(ctx, mx, my, k, t, T)
    if T < DROP then return end
    local z = ctx.zone
    local s = min(z.w / 800, z.h / 480)
    local groundX, groundY = z.w / 2, GROUND_Y / 480 * z.h
    local k0 = START_K * s
    local restY = groundY - (FEET_V - BODY_V) * k0
    local homeX, homeY = mx + 75 * k, my + BODY_V * k

    -- The quad's middle at time T.
    local function place(T)
      local p = WAY(T)
      return mix(groundX, homeX, p) + DX(T) * s, mix(restY, homeY, p) + DY(T) * s
    end
    local x, y = place(T)
    local size = mix(k0, k, SIZE(T))
    local height   -- 0 on the ground, 1 out of the shadow's reach
    if T < GROUND then
      local p = share(T, DROP, GROUND)
      y = mix(-190 * s, restY, p * p)
      height = 1 - p * p
    else
      height = share(T, LIFT, 2.85)
    end
    if T > 2.05 and T < LIFT then x = x + sin(T * 150) * 2 * s * share(T, 2.05, 2.4) end   -- shakes while running up

    if height < 0.95 then
      local r = (1 - height) * 190 * s
      for i = 1, #DISC, 2 do shadow[i], shadow[i + 1] = DISC[i] * r, DISC[i + 1] * r * 0.085 end
      local col = K.COLORS.transparent and K.COLORS.track or SHADOW
      fan(groundX, groundY + 4 * s, 1, 0, 0, 0, shadow, col)
    end

    if T >= CLICK and T < CLICK + 0.24 then
      local e = share(T, CLICK, CLICK + 0.24)
      local r0 = (95 + 75 * smooth(e)) * s
      local r1 = r0 + 42 * (1 - e) * s
      local cy = restY - 36 * k0
      for i = 1, #RAYS do
        local c, sn = RAYS[i][1], RAYS[i][2]
        local x0, y0 = floor(groundX + 1.15 * c * r0), floor(cy + sn * r0)
        local x1, y1 = floor(groundX + 1.15 * c * r1), floor(cy + sn * r1)
        thickLine(x0, y0, x1, y1, RAY_COL)
        thickLine(x0, y0 + 1, x1, y1 + 1, RAY_COL)
      end
    end

    if T > LIFT + 0.05 and T < SETTLED then   -- strokes behind the quad while it is fast
      local bx, by = place(T - 0.03)
      local vx, vy = x - bx, y - by
      local v = math.sqrt(vx * vx + vy * vy)
      local fast = min(1, (v / (0.03 * s) - 500) / 900)
      if fast > 0 then
        vx, vy = vx / v, vy / v
        for i = -1, 1 do
          local d, back = (27 * i - 7) * size, (i == 0 and 84 or 70) * size
          local len = (30 + 26 * fast) * size
          local ax, ay = x - vx * back - vy * d, y - vy * back + vx * d
          thickLine(floor(ax), floor(ay), floor(ax - vx * len), floor(ay - vy * len), K.COLORS.disc)
        end
      end
    end

    local sy = 1 - bounce(T, GROUND, 0.12) - bounce(T, CLICK, 0.13) - 0.1 * sin(math.pi * share(T, 2.3, 2.52))
    local run = max(0, T - SPIN)
    local spin = run < 0.5 and 900 * run * run or 225 + 900 * (run - 0.5)
    for i = 1, 4 do
      local at = TWITCH + (i - 1) * 0.1
      turn[i] = 45 * smooth(share(T, at, at + 0.07)) + spin
    end
    local awake = T >= AWAKE
    local settle = smooth(share(T, SETTLE, SETTLED))
    local deg = LEAN(T)
    pose.deg, pose.settle, pose.turn = deg, settle, turn
    pose.sy = (sy < 0.99 or sy > 1.01) and sy or nil
    pose.still = T < DISCS
    pose.noBatt = T < PACK
    local fall = share(T, PACK, CLICK)
    pose.lift = T < CLICK and 150 * (1 - fall * fall) or 0
    pose.flash = T >= CLICK and T < CLICK + 0.4 and exp((CLICK - T) * 9) or nil
    pose.dim, pose.quiet = T < 1.5, T < 1.6   -- antenna tip without pulse, no signal arcs yet
    pose.closed = not awake or (T >= BLINK and T < BLINK_TO)
    pose.wide = awake and 1 + 0.22 * exp((AWAKE - T) * 7) or 1
    pose.eyeU, pose.eyeV = EYE_U(T), EYE_V(T)
    pose.smile = T > SMILE and T < 3.75

    -- From the quad's middle to its corner on the wait page (it turns about its foot).
    local a = math.rad(deg)
    local arm = (PIVOT_V - BODY_V) * size
    local qx = x - 75 * size - arm * sin(a)
    local qy = y - PIVOT_V * size + arm * cos(a)
    drawQuad(mix(qx, mx, settle), mix(qy, my, settle), mix(size, k, settle), t, nil, nil, pose)
  end

  return { draw = draw }
end
