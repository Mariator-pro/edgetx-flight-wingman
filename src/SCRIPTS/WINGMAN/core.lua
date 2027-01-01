-- =====================================================================
-- core.lua  --  Logic core for Flight Wingman (no lcd.*).
-- =====================================================================
-- SD card path: /SCRIPTS/WINGMAN/core.lua
--
-- Loads the battery, link and GPS cores of the sibling projects, drives them
-- (one tick, one CRSF queue) and detects the flight phase.
-- =====================================================================

local M = {}
-- Single source of the version; the settings tool reads VERSION and API as
-- text from the head of this file (keep them near the top).
M.VERSION = "1.5.4"
M.API     = { 1, 3 }

-- Simulator test data for the flight, preflight or search page (/SCRIPTS/WINGMAN/demo.lua).
-- Must be false on the radio: it replaces link, mode and the page values.
M.DEMO = false

local TICK        = 10    -- getTime() units: 0.1 s
local MAX_POPS    = 20    -- CRSF frames drained per tick

-- Sibling cores and the interface version Wingman needs: same first number,
-- at least the second. Always the version of the cores shipped with Wingman.
M.CORES = {
  lipo = { path = "/SCRIPTS/LIPONY/core.lua",   api = { 1, 3 } },
  link = { path = "/SCRIPTS/SNTNL/core.lua",    api = { 1, 3 } },
  gps  = { path = "/SCRIPTS/GPSHOMER/core.lua", api = { 1, 3 } },
}

-- Phases (flightPhase): no telemetry / preflight / flight / after unplugging.
M.WAITING, M.PRE, M.FLIGHT, M.ENDED = "WAITING", "PRE", "FLIGHT", "ENDED"

-- Returns the module, or nil plus "missing" / "version" (too old) / "newer".
local function loadCore(c)
  local chunk = loadScript(c.path)
  if not chunk then return nil, "missing" end
  local ok, mod = pcall(chunk)
  if not ok or type(mod) ~= "table" then return nil, "missing" end
  local api = mod.API
  if type(api) == "table" and type(api[1]) == "number" and api[1] > c.api[1] then return nil, "newer" end
  if type(api) ~= "table" or api[1] ~= c.api[1] or (api[2] or -1) < c.api[2] then
    return nil, "version"
  end
  return mod
end

-- True while EdgeTX receives telemetry (any protocol).
local function linkUp()
  return getRSSI() ~= 0
end

-- Debounced loss: true once the link has been down for `grace` (same unit as `now`).
-- state.linkLostSince is nil while the link is up.
local function linkLost(state, up, now, grace)
  if up then
    state.linkLostSince = nil
    return false
  end
  state.linkLostSince = state.linkLostSince or now
  return now - state.linkLostSince >= grace
end

-- Disarmed marker in the FM text: Betaflight appends * ! ?, ArduPilot *,
-- INAV sends OK / WAIT / !ERR. "!FS!" (failsafe) is armed despite its "!".
local INAV_DISARMED = { OK = true, WAIT = true, ["!ERR"] = true }
local function fmDisarmed(fm)
  if fm == "!FS!" then return false end
  if INAV_DISARMED[fm] then return true end
  local last = string.sub(fm, -1)
  return last == "*" or last == "!" or last == "?"
end

-- armed, known. Known only once a disarmed marker was seen on this link
-- (state.disarmSeen): some setups never send one, and a text without a marker
-- alone proves nothing. Clear state.disarmSeen when the flight ends.
local function armedFromFM(state, fm)
  if type(fm) ~= "string" or fm == "" then return false, false end
  if fmDisarmed(fm) then
    state.disarmSeen = true
    return false, true
  end
  if not state.disarmSeen then return false, false end
  return true, true
end

-- Flight phases, word for word the same in every script. They pick the page:
-- WAITING (no link) -> PRE (link up) -> FLIGHT (armed, or the app's preflight
-- check met for PRE_HOLD_T without a break) -> ENDED (link lost LINK_LOSS_T)
-- -> WAITING after ENDED_HOLD_T. No way back from FLIGHT to PRE (a disarm keeps
-- FLIGHT). A loss in PRE goes straight to WAITING (no flight). A loss while
-- armed is a link failure: back within ENDED_HOLD_T, the same flight goes on.
-- Display only: logic that needs the real armed state reads armedFromFM.
-- Times in ms. Returns the phase and an event: "new" (a new flight starts in
-- PRE), "lost" (PRE -> WAITING), "end" (FLIGHT -> ENDED, s.linkFailure tells
-- why), "resume" (link back after a failure) or "over" (ENDED_HOLD_T without
-- link), else nil.
local LINK_LOSS_T, ENDED_HOLD_T, PRE_HOLD_T = 1500, 30000, 15000
local function flightPhase(s, up, armed, ready, now)
  local phase, event = s.phase or "WAITING", nil
  local lost = linkLost(s, up, now, LINK_LOSS_T)
  if up then s.armedBeforeLoss = armed == true end
  if phase == "WAITING" then
    if up then phase, event = "PRE", "new" end
  elseif phase == "ENDED" then
    if up and s.linkFailure then
      phase, event = "FLIGHT", "resume"
    elseif up then
      phase, event = "PRE", "new"
    elseif now - s.endedAt >= ENDED_HOLD_T then
      phase, event = "WAITING", "over"
    end
    if phase ~= "ENDED" then s.linkFailure = nil end
  elseif phase == "FLIGHT" then
    if lost then
      phase, event, s.endedAt, s.linkFailure = "ENDED", "end", now, s.armedBeforeLoss
    end
  elseif lost then
    phase, event = "WAITING", "lost"
  elseif up then
    if not ready then s.readySince = nil elseif not s.readySince then s.readySince = now end
    if armed or (s.readySince and now - s.readySince >= PRE_HOLD_T) then phase = "FLIGHT" end
  end
  if phase ~= "PRE" then s.readySince = nil end
  s.phase = phase
  return phase, event
end
M.flightPhase = flightPhase
M.LINK_LOSS_T, M.ENDED_HOLD_T, M.PRE_HOLD_T = LINK_LOSS_T, ENDED_HOLD_T, PRE_HOLD_T
-- New contexts of the cores and Wingman's own flight phase, as after power-on.
local function newStates(w)
  local m = w.mods
  w.phase, w.fs, w.fm = M.WAITING, {}, {}
  w.lipo, w.link, w.gps = nil, nil, nil
  if m.lipo then
    w.lipo = m.lipo.newContext()
    m.lipo.pollConfig(w.lipo)
  end
  if m.link then w.link = m.link.newState() end
  if m.gps then
    w.gps = m.gps.newState()
    w.gps.useMsp = true
  end
end

-- Fresh state: loads the cores once and creates their contexts. err[name] tells
-- why a core is not available ("missing" / "version" / "newer").
function M.new()
  local w = { mods = {}, err = {}, lastTick = 0 }
  for name, c in pairs(M.CORES) do
    w.mods[name], w.err[name] = loadCore(c)
  end
  newStates(w)
  local m = w.mods
  if m.gps then
    w.imperial = m.gps.PARAMS.UNITS == "imperial"   -- the radio's units, read by the GPS core
  end
  if M.DEMO then
    local chunk = loadScript("/SCRIPTS/WINGMAN/demo.lua")
    if chunk then w.demo = chunk() end
  end
  return w
end

local mspFrame   -- MSP reply handler, defined with the MSP functions below

-- One queue for all cores: each frame goes to every enabled core. While the
-- cores rest (search) the queue is emptied without handing anything on, so no
-- stale frame reaches them when the flight goes on.
local function pollFrames(w, on)
  if not crossfireTelemetryPop then return end
  for _ = 1, MAX_POPS do
    local cmd, data = crossfireTelemetryPop()
    if cmd == nil then break end
    if not w.paused then
      mspFrame(w, cmd, data)
      if on.link and w.link then w.mods.link.handleFrame(w.link, cmd, data) end
      if on.gps and w.gps then w.mods.gps.handleFrame(w.gps, cmd, data) end
    end
  end
  if w.paused then return end
  -- link core: module ping and the Max Power / Dynamic read after a new link
  if on.link and w.link then w.mods.link.pollModule(w.link) end
end

-- Flight mode text for display: without the disarm marker (Betaflight "*", "!",
-- "?"; ArduPilot " *") and trailing spaces. "!FS!" stays as it is.
function M.modeText(fm)
  if type(fm) ~= "string" or fm == "" then return nil end
  if fm ~= "!FS!" then fm = string.gsub(fm, "[%*!%?]$", "") end
  fm = string.gsub(fm, "%s+$", "")
  if fm == "" then return nil end
  return fm
end

-- Arming blocked: Betaflight appends "!", INAV sends "!ERR"; "!FS!" is failsafe.
function M.armBlockedFM(fm)
  if type(fm) ~= "string" or fm == "!FS!" then return false end
  return fm == "!ERR" or string.sub(fm, -1) == "!"
end

-- ---------------------------------------------------------------------------
-- MSP over CRSF: FC info once per link (firmware, version, board), the failsafe
-- settings once per link with the GPS module on and, while arming is blocked,
-- the reasons. One request at a time, never while the GPS core waits for its own
-- reply; only disarmed. Each request makes ELRS switch telemetry to 1:2 for a
-- few seconds.
-- ---------------------------------------------------------------------------
local MSP_REQ, MSP_RESP   = 0x7A, 0x7B
local ADDR_FC, ADDR_RADIO = 0xC8, 0xEA
M.MSP_FC_VARIANT, M.MSP_FC_VERSION, M.MSP_BOARD_INFO = 2, 3, 4
M.MSP_STATUS_EX, M.MSP2_INAV_STATUS = 150, 0x2000
M.MSP_MODE_RANGES, M.MSP_BOXNAMES, M.MSP_BOXIDS = 34, 116, 119   -- switch page
M.MSP_FAILSAFE_CONFIG, M.MSP_GPS_RESCUE = 75, 135   -- preflight: failsafe procedure, Rescue's minimum sats
local BOX_PAGE = 32   -- Betaflight sends names and ids in pages of 32 modes
local FLY_HOME = 2    -- failsafe procedure: Betaflight GPS Rescue, INAV RTH
local FS_NAMES = { BTFL = { [0] = "land", [1] = "drop" },
                   INAV = { [0] = "land", [1] = "drop", [3] = "none" } }
local MSP_TIMEOUT  = 100   -- getTime units: 1 s for a reply
local MSP_GIVE_UP_T = 1000 -- no reply at all 10 s after the FC's first FM text: give up (ArduPilot never answers)
local REASON_EVERY = 200   -- 2 s between arming status polls

-- Arming-disable flag names, Betaflight bit 0 upwards (as its OSD); the last
-- flag the FC reports is always ARM_SWITCH.
local BF_ARMING = { "NOGYRO", "FAILSAFE", "RXLOSS", "NOT_DISARMED", "BOXFAILSAFE", "RUNAWAY", "CRASH",
  "THROTTLE", "ANGLE", "BOOTGRACE", "NOPREARM", "LOAD", "CALIB", "CLI", "CMS", "BST", "MSP", "PARALYZE",
  "GPS", "RESCUE_SW", "DSHOT_TELEM", "REBOOT_REQD", "DSHOT_BBANG", "NO_ACC_CAL", "MOTOR_PROTO",
  "FLIP_SWITCH", "ALT_HOLD_SW", "POS_HOLD_SW", "AUTOPILOT_SW" }
-- INAV arming flags by bit (bits below 6 are state, not reasons).
local INAV_ARMING = { [6] = "GEOZONE", [7] = "FAILSAFE", [8] = "NOT_LEVEL", [9] = "CALIBRATING",
  [10] = "OVERLOAD", [11] = "NAV_UNSAFE", [12] = "COMPASS_CAL", [13] = "ACC_CAL", [14] = "ARM_SWITCH",
  [15] = "HW_FAILURE", [16] = "BOXFAILSAFE", [18] = "RC_LINK", [19] = "THROTTLE", [20] = "CLI",
  [21] = "CMS", [22] = "OSD", [23] = "ROLLPITCH", [24] = "SERVO_TRIM", [25] = "OOM", [26] = "SETTINGS",
  [27] = "PWM_OUTPUT", [28] = "NOPREARM", [29] = "DSHOT_BEEPER", [30] = "LANDED" }

-- CRSF payload of an MSP request: MSPv1, or MSPv2 for a command above 255 or
-- when v2 is set (status: version, start flag, sequence 0..15). data: optional
-- payload bytes (MSPv2 only). Long replies are asked as MSPv2: its 16-bit size
-- holds them (INAV cuts the MSPv1 size byte above 255).
function M.mspRequest(seq, cmd, v2, data)
  if cmd > 255 or v2 then
    local n = data and #data or 0
    local d = { ADDR_FC, ADDR_RADIO, 0x50 + seq % 16, 0, cmd % 256, math.floor(cmd / 256), n % 256, math.floor(n / 256) }
    for _, b in ipairs(data or {}) do d[#d + 1] = b end
    return d
  end
  return { ADDR_FC, ADDR_RADIO, 0x30 + seq % 16, 0, cmd }
end

-- One chunk of an MSP reply into rx (state per link): returns cmd and the whole
-- payload once the last chunk is in, else nil. The first chunk carries the
-- size (MSPv1 one byte, 0xFF plus 16 bits for a jumbo reply; MSPv2 16 bits),
-- later chunks only a status byte with the next sequence number; a gap, an
-- error or another sender drops the reply.
function M.mspChunk(rx, data)
  if type(data) ~= "table" or data[1] ~= ADDR_RADIO or data[2] ~= ADDR_FC then return nil end
  local status = data[3] or 0
  local seq, first = status % 16, nil
  if status >= 128 then rx.cmd = nil; return nil end
  if math.floor(status / 16) % 2 == 1 then
    local version = math.floor(status / 32) % 4
    if version == 1 then
      rx.cmd, rx.size, first = data[5], data[4] or 0, 6
      if rx.size == 255 then rx.size, first = (data[6] or 0) + (data[7] or 0) * 256, 8 end
    elseif version == 2 then
      rx.cmd, rx.size, first = (data[5] or 0) + (data[6] or 0) * 256, (data[7] or 0) + (data[8] or 0) * 256, 9
    else
      rx.cmd = nil
      return nil
    end
    rx.p = {}
  elseif rx.cmd and seq == (rx.seq + 1) % 16 then
    first = 4
  else
    rx.cmd = nil
    return nil
  end
  rx.seq = seq
  local p = rx.p
  for i = first, #data do
    if #p >= rx.size then break end
    p[#p + 1] = data[i]
  end
  if #p < rx.size then return nil end
  local cmd = rx.cmd
  rx.cmd = nil
  return cmd, p
end

-- A single-chunk reply: cmd and payload, nil for anything else.
function M.mspReply(data)
  return M.mspChunk({}, data)
end

local function u32(p, i)
  if not p[i + 3] then return nil end
  return p[i] + p[i + 1] * 256 + p[i + 2] * 65536 + p[i + 3] * 16777216
end
local function ascii(p, i, n)
  local t = {}
  for k = i, i + n - 1 do
    local b = p[k]
    if not b then break end
    if b >= 32 and b < 127 then t[#t + 1] = string.char(b) end
  end
  return table.concat(t)
end

-- Arming reasons from a status reply as "A, B" (nil when none or unreadable):
-- Betaflight MSP_STATUS_EX, INAV MSP2_INAV_STATUS.
function M.armingReasons(cmd, p)
  local names = {}
  if cmd == M.MSP_STATUS_EX then
    local n = p[16]
    if not n then return nil end
    local count, flags = p[17 + n] or 32, u32(p, 18 + n)
    if not flags then return nil end
    for bit = 0, count - 1 do
      if math.floor(flags / 2 ^ bit) % 2 == 1 then
        names[#names + 1] = (bit == count - 1) and "ARM_SWITCH" or BF_ARMING[bit + 1] or ("FLAG " .. bit)
      end
    end
  elseif cmd == M.MSP2_INAV_STATUS then
    local flags = u32(p, 10)
    if not flags then return nil end
    for bit = 6, 31 do
      if math.floor(flags / 2 ^ bit) % 2 == 1 and INAV_ARMING[bit] then names[#names + 1] = INAV_ARMING[bit] end
    end
  else
    return nil
  end
  if #names == 0 then return nil end
  return table.concat(names, ", ")
end

-- What the failsafe does when it does not fly home ("drop", ...); nil when it
-- does, or when the procedure is unknown.
function M.failsafeName(variant, procedure)
  local names = FS_NAMES[variant]
  return names and names[procedure]
end

-- Modes for the switch page from MSP_MODE_RANGES (4 bytes per slot: permanent
-- mode id, AUX index from 0, start and end step; step x 25 + 900 us, start =
-- end is an empty slot) and the names: per page the MSP_BOXIDS bytes and the
-- MSP_BOXNAMES text ("ARM;ANGLE;..."), same order. Returns { { name, aux, lo,
-- hi } } with aux from 1 and lo/hi in us; an id without a name as "MODE <id>".
function M.modeRanges(ranges, ids, names)
  local byId = {}
  for pg, idList in pairs(ids or {}) do
    local nm = {}
    for n in string.gmatch(names and names[pg] or "", "[^;]+") do nm[#nm + 1] = n end
    for i, id in ipairs(idList) do byId[id] = nm[i] end
  end
  local out = {}
  for i = 1, #ranges - 3, 4 do
    local id, aux, s, e = ranges[i], ranges[i + 1], ranges[i + 2], ranges[i + 3]
    if s < e then
      out[#out + 1] = { name = byId[id] or ("MODE " .. id), aux = aux + 1, lo = 900 + 25 * s, hi = 900 + 25 * e }
    end
  end
  return out
end

-- Takes one popped frame; true when it was (a chunk of) the awaited MSP reply.
mspFrame = function(w, cmd, data)
  local m = w.msp
  if not m or not m.waiting or cmd ~= MSP_RESP then return false end
  m.rx = m.rx or {}
  local rcmd, p = M.mspChunk(m.rx, data)
  if not rcmd then
    if m.rx.cmd == m.waiting then m.sentAt = getTime() end   -- a long reply is coming in
    return false
  end
  if rcmd ~= m.waiting then return false end
  m.waiting, m.answered = nil, true
  if rcmd == M.MSP_MODE_RANGES or rcmd == M.MSP_BOXIDS or rcmd == M.MSP_BOXNAMES then m.modeLost = 0 end
  local md = m.modes
  if rcmd == M.MSP_MODE_RANGES then md.ranges = p; return true end
  if rcmd == M.MSP_BOXIDS then md.ids[md.page] = p; return true end
  if rcmd == M.MSP_BOXNAMES then md.names[md.page] = ascii(p, 1, #p); return true end
  if rcmd == M.MSP_FAILSAFE_CONFIG then m.fsProc, m.fsDone, m.rescueLost = p[8], true, 0; return true end
  if rcmd == M.MSP_GPS_RESCUE then m.rescueMin, m.rescueDone, m.rescueLost = p[16], true, 0; return true end
  if rcmd == M.MSP_FC_VARIANT then
    m.variant = ascii(p, 1, 4)
  elseif rcmd == M.MSP_FC_VERSION then
    local len = p[4]
    if len and len > 0 and p[4 + len] then
      m.version = ascii(p, 5, len)   -- newer Betaflight: version text
    elseif p[3] then
      m.version = string.format("%d.%d.%d", p[1], p[2], p[3])
    else
      m.version = ""
    end
  elseif rcmd == M.MSP_BOARD_INFO then
    local len = p[9]
    m.board = (len and len > 0 and p[9 + len]) and ascii(p, 10, len) or ascii(p, 1, 4)
  else
    m.reason = M.armingReasons(rcmd, p)
    m.reasonAt = getTime()
  end
  return true
end

-- FM text from the FC on this link, not a stale one from before the loss.
local function fmCurrent()
  if getSourceValue then
    local v, current = getSourceValue("FM")
    return v ~= nil and current == true
  end
  local fm = getValue("FM")
  return type(fm) == "string" and fm ~= ""
end

-- Filename of the active model, nil when unknown; second the model image's
-- file name from the model settings (nil without one).
local function activeModel()
  local ok, info = pcall(model.getInfo)
  if not ok or type(info) ~= "table" then return nil end
  local img = info.bitmap
  if type(img) ~= "string" or img == "" then img = nil end
  return info.filename, img
end

-- Switch page: the modes the FC sent, stored per model in the config
-- (modes[filename] = { fw, version, date, ranges }); written only when they
-- differ from the stored ones (the date alone does not count).
local function sameModes(a, b)
  if not a or not b or a.fw ~= b.fw or a.version ~= b.version then return false end
  local ra, rb = a.ranges or {}, b.ranges or {}
  if #ra ~= #rb then return false end
  for i, r in ipairs(ra) do
    local s = rb[i]
    if r.name ~= s.name or r.aux ~= s.aux or r.lo ~= s.lo or r.hi ~= s.hi then return false end
  end
  return true
end
local function today()
  local d = getDateTime and getDateTime()
  return (d and d.year) and string.format("%04d-%02d-%02d", d.year, d.mon, d.day) or nil
end
-- Read-modify-write of the config: starts serializing it with the entry in (w.modesJob),
-- stepModes finishes over the next ticks. The whole config in one call would pass
-- EdgeTX's instruction limit from a handful of stored models on.
-- file: the model the read started on (default the active one).
local function storeModes(w, entry, file)
  local cfg
  file, cfg = file or activeModel(), M.loadConfig()
  if not file or not cfg then return end   -- a damaged config stays untouched
  if sameModes(cfg.modes[file], entry) then return end
  entry.date = today()
  cfg.modes[file] = entry
  local baseGen = cfg.generation   -- the job raises it
  w.modesJob = { entry = entry, file = file, baseGen = baseGen, serial = M.newSaveJob(cfg) }
end

-- One step of the running save per tick, the write in a tick of its own.
local SAVE_STEP_VALUES = 60
local function stepModes(w)
  local job = w.modesJob
  if not M.stepSaveJob(job.serial, SAVE_STEP_VALUES) then return end
  if not job.ready then job.ready = true; return end
  w.modesJob = nil
  local cur = M.loadConfig()
  if not cur then return end
  if cur.generation ~= job.baseGen then return storeModes(w, job.entry, job.file) end   -- the tool saved meanwhile: again on its version
  -- The read may have started on another model: shown only while it is active.
  if M.writeSaveJob(job.serial) and job.file == activeModel() then w.modesEntry = job.entry end
end

-- Next request of the mode read (ranges, then ids and names page by page;
-- Betaflight pages hold 32 modes), nil when all are in.
local function modesRequest(m)
  local md = m.modes
  if not md.ranges then return M.MSP_MODE_RANGES end
  local data = (m.variant == "BTFL") and { md.page } or nil
  if not md.ids[md.page] then return M.MSP_BOXIDS, data end
  if not md.names[md.page] then return M.MSP_BOXNAMES, data end
  if data and #md.ids[md.page] >= BOX_PAGE and md.page < 3 then
    md.page = md.page + 1
    return modesRequest(m)
  end
  return nil
end
local MODES_CMD = { [M.MSP_MODE_RANGES] = true, [M.MSP_BOXIDS] = true, [M.MSP_BOXNAMES] = true }
local MODES_TRIES = 3   -- mode requests lost in a row before the read gives up for this link
local RESCUE_CMD = { [M.MSP_FAILSAFE_CONFIG] = true, [M.MSP_GPS_RESCUE] = true }
local RESCUE_TRIES = 3  -- failsafe requests lost in a row before the check gives up for this link

-- Next request of the failsafe check, nil when done. Rescue's minimum only from
-- Betaflight with Rescue as the procedure (a build without Rescue answers an error).
local function rescueRequest(m)
  if m.variant ~= "BTFL" and m.variant ~= "INAV" then return nil end
  if not m.fsDone then return M.MSP_FAILSAFE_CONFIG end
  if m.variant == "BTFL" and m.fsProc == FLY_HOME and not m.rescueDone then return M.MSP_GPS_RESCUE end
  return nil
end

-- One MSP step per tick: drop a request after its timeout, then send the next
-- when the CRSF module takes one. Asks only after the FC's first FM text (a
-- receiver without FC is never asked); without any reply 10 s later it gives up
-- until the next link; with the switch page on and an ArduPilot FM text it
-- stores that the modes cannot be read. Results: w.fcInfo, w.armReason, the
-- failsafe settings in w.msp, the stored modes (switch page on).
local function pollMsp(w, now, armed, on)
  if not w.linkUp or armed or not crossfireTelemetryPush then return end
  w.msp = w.msp or { seq = 0 }
  local m = w.msp
  if not m.fmAt and fmCurrent() then m.fmAt = now end
  if not m.fmAt then return end
  if m.waiting and now - m.sentAt >= MSP_TIMEOUT then
    -- An FC that never answers a mode request: give up for this link, store nothing.
    if MODES_CMD[m.waiting] then
      m.modeLost = (m.modeLost or 0) + 1
      if m.modeLost >= MODES_TRIES then m.modesDone, m.modes = true, nil end
    end
    if RESCUE_CMD[m.waiting] then
      m.rescueLost = (m.rescueLost or 0) + 1
      if m.rescueLost >= RESCUE_TRIES then m.fsDone, m.rescueDone = true, true end
    end
    m.waiting = nil
  end
  if not w.armBlocked then m.reason, m.reasonAt = nil, nil end
  -- A mode reply takes several chunks; the GPS core's next PDOP request (every
  -- second on the ground) would cut it off at the FC, so it is paused meanwhile.
  local g, gm = w.gps, w.mods.gps
  if m.waiting and MODES_CMD[m.waiting] and g and gm and gm.mspPause then gm.mspPause(g, (now + MSP_TIMEOUT) * 10) end
  if m.waiting then return end
  if not m.answered and now - m.fmAt >= MSP_GIVE_UP_T then
    if w.switchPage and (w.fcGuess == "AP" or (g and g.fcKind == "AP")) and not m.apStored then
      m.apStored = true
      storeModes(w, { fw = "AP" })
    end
    return
  end
  -- The GPS core asks for its PDOP every second on the ground: send only while
  -- its request is answered and its next one is at least 0.5 s away.
  if g and gm and gm.mspFree and not gm.mspFree(g, now * 10) then return end
  local cmd, data
  if not m.variant then cmd = M.MSP_FC_VARIANT
  elseif not m.version then cmd = M.MSP_FC_VERSION
  elseif not m.board then cmd = M.MSP_BOARD_INFO
  elseif on.gps ~= false and w.mods.gps and rescueRequest(m) then cmd = rescueRequest(m)
  elseif w.armBlocked and (not m.reasonAt or now - m.reasonAt >= REASON_EVERY) then
    if m.variant == "BTFL" then cmd = M.MSP_STATUS_EX elseif m.variant == "INAV" then cmd = M.MSP2_INAV_STATUS end
  end
  if not cmd and w.switchPage and not m.modesDone and (m.variant == "BTFL" or m.variant == "INAV") then
    m.modes = m.modes or { ids = {}, names = {}, page = 0, file = activeModel() }
    cmd, data = modesRequest(m)
    if not cmd then
      m.modesDone = true
      storeModes(w, { fw = m.variant, version = m.version,
                      ranges = M.modeRanges(m.modes.ranges, m.modes.ids, m.modes.names) }, m.modes.file)
      m.modes = nil
    end
  end
  if not cmd or not crossfireTelemetryPush() then return end   -- false: buffer busy
  crossfireTelemetryPush(MSP_REQ, M.mspRequest(m.seq, cmd, MODES_CMD[cmd], data))
  m.seq, m.waiting, m.sentAt = (m.seq + 1) % 16, cmd, now
  if cmd == M.MSP_STATUS_EX or cmd == M.MSP2_INAV_STATUS then m.reasonAt = now end
end

-- FC info line ("BTFL 4.5.1, SPEEDYBEEF405") once the variant is known.
local function fcInfoText(m)
  if not m or not m.variant or m.variant == "" then return nil end
  local t = m.variant
  if m.version and m.version ~= "" then t = t .. " " .. m.version end
  if m.board and m.board ~= "" then t = t .. ", " .. m.board end
  return t
end

-- Armed works without any sibling core (own armedFromFM). The phase comes from
-- flightPhase on its own state w.fs (w.phase is the page and may be overridden
-- below: calculating, setup error); w.preReady is the last tick's GO.
-- Armed ends a search with resting cores only after this long without a break
-- (getTime units): right after a new link EdgeTX still reads the last FM text from
-- before the loss, so a stale "ACRO" turns into the fresh disarmed text meanwhile.
local SEARCH_ARM_T = 300

local function updatePhase(w, now, on)
  local up = linkUp()
  local fm = getValue("FM")
  -- Link up before AND after the read: a link that drops in between returns
  -- FM 0, which reads as disarmed.
  up = up and linkUp()
  w.linkUp = up   -- packets arriving right now (no grace), e.g. for a heartbeat
  w.rssi = getRSSI()   -- 0..99, meaning differs per radio system (CRSF: LQ %, FrSky: dB)
  -- Search with the cores at rest: no phase, no MSP. ENDED_HOLD_T after the
  -- flight's end the armed proof from before the loss lapses, as on "over".
  if w.paused and not w.pauseOver and now * 10 - (w.fs.endedAt or 0) >= ENDED_HOLD_T then
    w.fm.disarmSeen, w.pauseOver = nil, true
  end
  local armed, known = false, false
  if up then armed, known = armedFromFM(w.fm, fm) end
  if w.paused then
    if known and not armed then w.fs.armedBeforeLoss = false end   -- seen disarmed: gestures free again without link (sticksFree)
    if armed then w.pauseArmedAt = w.pauseArmedAt or now else w.pauseArmedAt = nil end
    w.armed = false
    if not armed or now - w.pauseArmedAt < SEARCH_ARM_T then return end
    if w.pauseOver then
      w.searching = nil   -- armed anew after the 30 s: a new flight, the tick starts afresh
      return
    end
    w.paused, w.searchRead, w.pauseArmedAt = nil, nil, nil   -- within the 30 s: the same flight goes on
  end
  if up then
    w.mode = M.modeText(fm)
    -- Failsafe, rescue or landing from the mode text ("FS", "RTH", "LAND").
    local alertFromFM = w.mods.gps and w.mods.gps.alertFromFM
    w.alert = alertFromFM and alertFromFM(fm) or nil
    w.armBlocked = not armed and M.armBlockedFM(fm)
    local fcFromFM = w.mods.gps and w.mods.gps.fcFromFM
    w.fcGuess = (fcFromFM and fcFromFM(fm)) or w.fcGuess   -- firmware from the FM text (switch page)
    pollMsp(w, now, armed, on)
    w.fcInfo = fcInfoText(w.msp)
    w.armReason = w.armBlocked and w.msp and w.msp.reason or nil
  end
  local phase, event = flightPhase(w.fs, up, armed, w.preReady, now * 10)
  if event == "end" or event == "lost" then
    w.mode, w.alert, w.armBlocked = nil, nil, nil
    w.msp, w.fcInfo, w.armReason, w.fcGuess = nil, nil, nil, nil   -- a new link may be another FC
  end
  -- Lost while armed (dropout at range): the FC stays armed and its text has no
  -- marker on the way back, so the proof is kept for the resumed flight.
  if event == "lost" or event == "over" or (event == "end" and not w.fs.linkFailure) then
    w.fm.disarmSeen = nil
  end
  if event == "resume" then w.resumed = true end
  w.phase = phase
  w.connected = phase == M.PRE or phase == M.FLIGHT   -- link up, short gaps included
  -- A short dropout keeps the last armed state like every other value: no false
  -- disarm (that would open the search page far out before the end page).
  if up or not w.connected then w.armed = armed end
end

-- Preflight page: status line per column ({ text, level }, level 0 ok, 1
-- warning, 2 critical), DOP stage, ready field "GO" / "CHECK" and the line next
-- to it. p = { batt, gps, link, armBlocked, armReason }; a module that is off is
-- nil and does not count. batt.packs set = selection open (no status line).
-- p.rescueMin: satellites GPS Rescue asks for; fewer give CHECK and the numbers
-- in the line. p.failsafe (the failsafe does not fly home) and then p.logHint
-- (log sensors missing) take the line when nothing above does; they do not
-- change GO / CHECK. s.lineWarn: the line is a warning.
-- The checks come from the cores (mods = w.mods: preflight of each, lqLevel of
-- the link core for the LQ value).
function M.preflightStatus(p, mods)
  mods = mods or {}
  local s, check = {}, p.armBlocked or false
  local b, g, l = p.batt, p.gps, p.link
  local sats
  if g and p.rescueMin and g.sats and g.sats < p.rescueMin then
    sats = string.format("%d of %d sats", math.floor(g.sats), p.rescueMin)
    check = true
  end
  if b and b.packs then
    check = true
  elseif b and mods.lipo then
    s.batt = mods.lipo.preflight(b.pct, b.warn, b.crit)
    check = check or s.batt.level > 0
  end
  if g and mods.gps then
    s.gps = mods.gps.preflight(g.state, g.dop, g.dopKind)
    s.dopStage = s.gps.dopStage
    check = check or s.gps.level > 0 or s.dopStage > 0
  end
  if l and mods.link then
    s.link = mods.link.preflight(l.stage, l.sensLimit)
    if mods.link.lqLevel and l.lq then s.lqLevel = mods.link.lqLevel(l.lq) end
    check = check or s.link.level > 0
  end
  s.ready = check and "CHECK" or "GO"
  if p.armBlocked then
    local reason = p.armReason
    if reason and sats then reason = string.gsub(reason, "%f[%w_]GPS%f[^%w_]", "GPS " .. sats) end
    s.line = reason and ("Arming blocked: " .. reason) or "Arming blocked"
    s.lineWarn = true
  elseif sats then
    s.line, s.lineWarn = "GPS Rescue: " .. sats, true
  elseif p.failsafe then
    s.line, s.lineWarn = "Failsafe: " .. p.failsafe, true
  elseif p.logHint then
    s.line, s.lineWarn = p.logHint, true
  elseif not check then
    s.line = "All modules ready"
  end
  return s
end

-- ---------------------------------------------------------------------------
-- Page data from the cores (without demo): preflight, flight, search and
-- post-flight views, alerts with their flight time. Only display values; all
-- judgement stays in the cores.
-- ---------------------------------------------------------------------------

-- Pack label "Tattu 4s LiPo 1500mAh #3" (parallel "#1+2") and, for an automatic
-- name, the same without the manufacturer ("4s LiPo 1500mAh #3") for a title that
-- is too narrow for the full one (nil when there is no shorter form).
local function packLabel(profile, instances)
  if not profile then return nil end
  local name = profile.name or "--"
  local short
  local mfr = profile.manufacturer
  if profile.nameAuto ~= false and type(mfr) == "string" and mfr ~= ""
     and string.sub(name, 1, #mfr + 1) == mfr .. " " then
    short = string.sub(name, #mfr + 2)
  end
  if type(instances) == "table" and #instances > 0 then
    local nums = {}
    for _, inst in ipairs(instances) do nums[#nums + 1] = tostring(inst.pos or "?") end
    local num = " #" .. table.concat(nums, "+")
    name, short = name .. num, short and short .. num
  end
  return name, short
end
M.packLabel = packLabel

local function lipoOn(w, on) return on.lipo ~= false and w.mods.lipo and w.lipo end
local function linkRes(w, on) return on.link ~= false and w.linkRes end
local function gpsRes(w, on) return on.gps ~= false and w.gpsRes end

-- mAh left in the pack (capacity minus used, incl. the start offset).
local function leftMah(L, core)
  local cap = core.effectiveCapacityMah(L)
  local used = (L.capacity and L.startOffsetMah) and L.capacity + L.startOffsetMah or nil
  return cap, (cap and used) and math.max(0, cap - used) or nil
end

-- Sticks, read once per tick: w.ail, w.ele raw, w.stick, w.stickEle -1..1 for
-- the stick hint's knob. The knob and the gestures wait until the aileron
-- stayed in the centre for STICK_SEEN once (w.stickSeen: an untouched simulator
-- stick reads 0 on the first tick, then full left).
local CLOSE_AIL, CLOSE_DEAD, CLOSE_HOLD, CLOSE_SHOW = 922, 200, 100, 10   -- stick units (922: 90 %), getTime units
local STICK_SEEN = 50   -- getTime units
local THR_LOW = -922    -- throttle stick in its lowest 5 %
local function unit(v) return math.max(-1, math.min(1, v / 1024)) end
local function readStick(w, now)
  w.ail, w.ele, w.thr = getValue("ail") or 0, getValue("ele") or 0, getValue("thr") or 0
  if math.abs(w.ail) < CLOSE_DEAD then
    w.centreSince = w.centreSince or now
    if now - w.centreSince >= STICK_SEEN then w.stickSeen = true end
  else
    w.centreSince = nil
  end
  w.stick, w.stickEle = 0, 0
  if w.stickSeen then w.stick, w.stickEle = unit(w.ail), unit(w.ele) end
end

-- Gestures only on the ground. Without the link the sticks steer nothing, except on the
-- search page after an armed loss: perhaps only the telemetry is gone. With a known
-- armed state (a disarmed FM text seen on this link) only while disarmed. Armed at the
-- loss, or no known state (no FC or no FM sensor): only with the throttle at the bottom.
local function sticksFree(w)
  if w.intro then return false end   -- the widget's start animation hides the menu
  if w.paused and w.pauseArmedAt then return false end   -- armed, not yet confirmed (search)
  local linked = w.connected or (w.paused and w.linkUp)
  if not linked and not (w.searching and w.fs.armedBeforeLoss) then return true end
  if linked and w.fm.disarmSeen then return not w.armed end
  return (w.thr or 0) <= THR_LOW
end

-- Chosen pack as the preflight and flight pages show it; also the capacity.
local function battView(L, core)
  local warn, crit = core.getThresholds(L)
  local cap, left = leftMah(L, core)
  local name, short = packLabel(L.selectedProfile, L.selectedInstances)
  return { name = name, nameShort = short, pct = core.calculateRestPct(L),
           warn = warn, crit = crit, volt = L.voltage,
           cell = (L.voltage and L.cells and L.cells > 0) and L.voltage / L.cells or nil,
           left = left, chem = L.selectedProfile.chemistry }, cap
end

-- Battery for the preflight page: the pack selection while it is open (with
-- the sticks for the hint: stick aileron, ele elevator, -1..1, armed: a confirm
-- can start (the aileron was back in the centre, the elevator is centred),
-- eleArmed: the next cursor step can), else the chosen pack; nil before either.
local function preBattery(w, now)
  local L, core = w.lipo, w.mods.lipo
  if L.pendingSelection then
    local packs = {}
    for _, item in ipairs(core.activeSelectionList(L)) do
      packs[#packs + 1] = { name = packLabel(item.profile), pos = item.pos, cycles = item.cycles or 0 }
    end
    return { packs = packs, cursor = L.popupCursor or 1,
             hold = L.confirmSince and math.min(1, (now - L.confirmSince) / 100) or 0,
             stick = w.stick, ele = w.stickEle, eleArmed = L.stickArmed,
             armed = L.confirmArmed and math.abs(w.ele or 0) < CLOSE_DEAD }   -- the LiPo core's dead zone
  end
  if not L.selectedProfile then return nil end
  return (battView(L, core))
end

local function preGps(w, g)
  return { sats = g.sats, state = w.mods.gps.fixState(g), dop = g.dop, dopKind = g.dopKind, fix = g.fix,
           fixLost = g.fixLost, minSats = w.mods.gps.PARAMS.HOME_MIN_SATS }
end

local function linkView(w, r)
  local snap = r.snapshot or {}
  local dual = snap.rss2 ~= nil and snap.rss2 ~= 0
  return { modLine = (w.link and w.link.modLine) or "LINK", lq = snap.rqly, stage = r.stage or 0, sensLimit = r.sensLimit,
           mode = r.modeName, rssi = r.linkRssi, tpwr = snap.tpwr, range = r.rangePct,
           -- both antennas only from a dual-antenna receiver (2RSS 0: single antenna)
           rss1 = dual and snap.rss1 or nil, rss2 = dual and snap.rss2 or nil, rsnr = snap.rsnr,
           ant = snap.antNum,   -- active antenna, 1/2 like rss1/rss2
           -- "DYN" / "MAX" beside TX POWER, DYN: the range bar's lightened end in %
           pwrTag = r.pwrTag, reserve = r.pwrReservePct,
           warn = w.mods.link.warnPct(r.sensLimit),   -- stage 1 mark on the range bar, nil for an unknown mode
           lqCrit = w.mods.link.PARAMS.RQLY_THRESHOLD }  -- stage 2 mark on the preflight LQ bar
end

-- True when the model has an "SD Logs" special function (EdgeTX type 18) that is not disabled.
local FUNC_LOGS = 18
local function hasLogs()
  if not (model and model.getCustomFunction) then return false end
  for i = 0, 63 do
    local ok, cf = pcall(model.getCustomFunction, i)
    if ok and type(cf) == "table" and cf.func == FUNC_LOGS and (cf.switch or 0) ~= 0 and cf.active ~= 0 then return true end
  end
  return false
end

-- Log sensors of the switched-on cores (their LOG_SENSORS) while the model logs
-- to the SD card: found, total; nil without an SD Logs function. EdgeTX adds a
-- core's sensor only while "Discover new sensors" runs. Checked once a second.
function M.logSensors(w, on, now)
  if w.logsAt and now - w.logsAt < 100 then return w.logsFound, w.logsTotal end
  w.logsAt, w.logsFound, w.logsTotal = now, nil, nil
  if not hasLogs() then return nil end
  local found, total = 0, 0
  for _, k in ipairs(M.MODULES) do
    local mod = w.mods[k]
    if on[k] and mod and type(mod.LOG_SENSORS) == "table" then
      for _, n in ipairs(mod.LOG_SENSORS) do
        total = total + 1
        local ok, info = pcall(getFieldInfo, n)
        if ok and info then found = found + 1 end
      end
    end
  end
  w.logsFound, w.logsTotal = found, total
  return found, total
end

local function preView(w, on, now)
  local p = { armBlocked = w.armBlocked, armReason = w.armReason, fcInfo = w.fcInfo }
  local found, total = M.logSensors(w, on, now)
  if found and found < total then p.logHint = "Log sensors: " .. found .. " of " .. total .. " found" end
  if lipoOn(w, on) then p.batt = preBattery(w, now) end
  local g, r = gpsRes(w, on), linkRes(w, on)
  if g then
    p.gps = preGps(w, g)
    local m = w.msp
    if m then p.failsafe, p.rescueMin = M.failsafeName(m.variant, m.fsProc), m.rescueMin end
  end
  if r and r.status == "running" then p.link = linkView(w, r) end
  return p
end

local function flightView(w, on, now)
  local v = {}
  if lipoOn(w, on) and w.lipo.selectedProfile then
    local L = w.lipo
    local b, cap = battView(L, w.mods.lipo)
    b.used, b.cap, b.amps, b.timeLeft = L.capacity, cap, L.current, L.timeLeftStr   -- Lipo Nanny's estimate, every 2 s
    v.batt = b
  elseif lipoOn(w, on) and w.lipo.pendingSelection and not w.armed then
    v.packSel = preBattery(w, now)   -- disarmed again without a pack: the selection as on the preflight page
  elseif lipoOn(w, on) then
    v.noPack = true   -- armed without a chosen pack: no % and no battery warnings
  end
  local g, r = gpsRes(w, on), linkRes(w, on)
  if g then
    local P = w.mods.gps.PARAMS
    v.gps = { sats = g.sats, course = g.course, bearing = g.bearingToHome, rel = g.rel, dist = g.distanceM,
              atHome = g.atHome, gpsState = g.gpsState, noHome = g.noHome, sector = g.sector,
              courseValid = g.courseValid, estimated = g.noseEstimated, ahead = P.AHEAD_DEG, behind = P.BEHIND_DEG,
              alt = g.alt, altOver = g.altOver, distOver = g.distOver, fixLost = g.fixLost,
              pitch = g.pitch, roll = g.roll, gspd = g.gspd, vspd = g.vspd }   -- for the horizon
  end
  if r and r.status == "running" then v.link = linkView(w, r) end
  return v
end

-- Search view. Home (with its altitude) and track are taken from the GPS core
-- once, at the start of the search. Until the flight is booked the core runs and
-- gives position, course and satellites; then the cores rest (w.paused) and only
-- the GPS core's sensor read gives position, satellites and altitude, without
-- course (the model lies still). Altitude: GPS altitude minus the kept home's.
-- The source table lives as long as the search, so searchView converts the
-- track only once.
local function searchFromGps(w, now)
  local st, gm = w.gps, w.mods.gps
  if not st then return nil end
  local src = w.searchSrc
  if not src and st.homeLat and st.lastLat then
    src = { homeLat = st.homeLat, homeLon = st.homeLon, homeAlt = st.homeAlt, track = st.track }
    w.searchSrc = src
  end
  if not src then return nil end
  local lat, lon, sats, alt, course
  if w.paused then
    local snap = w.searchRead.gpsSnap or {}
    if snap.gps then lat, lon = snap.gps.lat, snap.gps.lon end
    sats, alt = snap.sats, snap.alt
  else
    local g = w.gpsRes or {}
    lat, lon, sats, alt, course = st.lastLat, st.lastLon, g.sats, st.lastAlt, g.course
  end
  if lat then src.lat, src.lon = lat, lon end
  if w.linkUp then
    src.course, src.sats = course, sats
    if alt and src.homeAlt then src.alt = alt - src.homeAlt else src.alt = nil end
  else
    src.course, src.sats, src.alt = nil, nil, nil
  end
  src.live = w.linkUp
  src.ageS = (not w.linkUp and w.lostAt) and math.floor((now - w.lostAt) / 100) or 0
  return M.searchView(gm, src)
end

-- The search lets the cores rest once they booked the flight: each switched-on
-- core past its flight (link lost) and Lipo Nanny's save written. From then on
-- no announcements and no new flight on a new link; the search reads only the
-- sensors (w.searchRead: own core states, so the resting ones stay untouched).
local function flightBooked(w, on)
  if w.connected then return false end
  local function over(s) return not s or (s.phase ~= "FLIGHT" and s.phase ~= "PRE") end
  if on.lipo and w.lipo and (not over(w.lipo) or w.lipo.saveJob) then return false end
  if on.link and not over(w.link) then return false end
  if on.gps and not over(w.gps) then return false end
  return true
end

-- Sensor reads for the resting search: GPS values and the finder's signal
-- (RSS of the stronger antenna, at 25 mW with TPWR). w.lostAt: since when the
-- link is gone (the position's age), kept here while the flight phase rests.
local function readSearch(w, on, now)
  local rd, m = w.searchRead, w.mods
  if w.linkUp then w.lostAt = nil elseif not w.lostAt then w.lostAt = now end
  rd.gpsSnap, rd.rss, rd.rssKind = nil, nil, nil
  if on.gps and m.gps then pcall(function() rd.gpsSnap = m.gps.readSnapshot(rd.gps, now * 10) end) end
  if on.link and m.link then
    pcall(function()
      local s = m.link.readSnapshot(rd.link, now * 10)
      if not s.rssiValid then return end
      local rss = (s.rss2 ~= nil and s.rss2 ~= 0) and math.max(s.rss1, s.rss2) or s.rss1
      local ref = m.link.rssiAtRef(rss, s.tpwr)
      rd.rss, rd.rssKind = ref or rss, ref and "ref" or "raw"
    end)
  end
end

-- After a search with resting cores: start as after power-on (wait page, then
-- the usual battery check). Last flight stays until a new link, as after a flight.
local function freshStart(w)
  newStates(w)
  w.paused, w.searchRead, w.searching, w.searchClosed, w.searchSrc, w.finder = nil, nil, nil, nil, nil, nil
  w.pauseOver, w.pauseArmedAt = nil, nil
  w.connected, w.armed, w.lastArmed, w.linked, w.lostAt, w.flown, w.farOut = false, false, nil, nil, nil, nil, nil
  w.alerts, w.alertSeen, w.armedSince, w.linkSince, w.lastTimerS, w.lastMode = nil, nil, nil, nil, nil, nil
  w.reviewAt, w.resumed, w.preReady, w.msp, w.fcInfo, w.armReason = nil, nil, false, nil, nil, nil
  w.fcGuess, w.mode, w.alert, w.armBlocked, w.linkRes, w.gpsRes = nil, nil, nil, nil, nil, nil
  if w.lipo then w.lipo.confirmArmed = false end   -- the closing hold must not confirm a pack
end

-- Time of an alert: seconds since the first arming on this link (before that,
-- since the link came up). Timer 1 may count down, so it is not used here.
local function alertTime(w, now)
  return math.floor((now - (w.armedSince or w.linkSince or now)) / 100)
end

local function addAlert(w, now, text, level)
  w.alerts[#w.alerts + 1] = { t = alertTime(w, now), text = text, level = level }
end

-- Alerts on rising edges of the cores' warnings while linked.
local function recordAlerts(w, on, now)
  local a = w.alertSeen
  local L = lipoOn(w, on)
  if L and L.selectedProfile then
    local warn, crit = w.mods.lipo.getThresholds(L)
    if a.warn == nil and L.warnPlayed then
      addAlert(w, now, "Battery not charged", 1)   -- already low when picked: no threshold was crossed
    else
      if L.warnPlayed and not a.warn then addAlert(w, now, "Battery " .. warn .. " %", 1) end
      if L.critPlayed and not a.crit then addAlert(w, now, "Battery " .. crit .. " %", 2) end
    end
    a.warn, a.crit = L.warnPlayed, L.critPlayed
  end
  local r = linkRes(w, on)
  local stage = r and r.status == "running" and r.stage or 0
  if stage > (a.stage or 0) then addAlert(w, now, (stage == 2) and "Link critical" or "Link warning", stage) end
  a.stage = stage
  local g = gpsRes(w, on)
  if g and g.fixLostEvent then addAlert(w, now, "GPS fix lost", 2) end
  if g and g.altEvent then addAlert(w, now, "Max altitude", 1) end
  if g and g.distEvent then addAlert(w, now, "Max distance", 1) end
  if w.alert ~= a.alert then
    if w.alert == "FS" then addAlert(w, now, "Failsafe", 2)
    elseif w.alert == "RTH" then addAlert(w, now, "Return to home", 1) end
    a.alert = w.alert
  end
end

-- Timer as mm:ss, a countdown below zero with a minus.
local function mmss(s)
  if not s then return nil end
  local a = math.abs(s)
  return string.format("%s%02d:%02d", (s < 0) and "-" or "", math.floor(a / 60), a % 60)
end

-- Post-flight summary, refreshed every tick while the page shows: a value a
-- core forgets later (its own end hold) keeps the last one seen.
local function postView(w, on)
  local v, old = { time = mmss(w.lastTimerS), timeS = w.lastTimerS, alerts = w.alerts }, w.postKeep or {}
  local L = lipoOn(w, on)
  if L and L.phase == "ENDED" and L.lastFlight then
    local lf, core = L.lastFlight, w.mods.lipo
    local cap, off = lf.effectiveCap, lf.startOffsetMah
    local warn, crit = core.getThresholds(L)
    local cycles = {}
    for _, inst in ipairs(lf.instances or {}) do cycles[#cycles + 1] = tostring(core.cyclesFor(L, inst.id)) end
    local name, short = packLabel(L.selectedProfile, lf.instances)
    v.batt = { name = name or lf.profileName, nameShort = short, used = lf.usedMah,
      start = (cap and cap > 0 and off) and math.floor(100 - off / cap * 100 + 0.5) or nil,
      left = (cap and cap > 0 and off) and math.max(0, math.floor((cap - lf.usedMah - off) / cap * 100 + 0.5)) or nil,
      cell = lf.lastVoltagePerCell, volt = (lf.lastVoltagePerCell and L.cells) and lf.lastVoltagePerCell * L.cells or nil,
      maxA = L.maxCurrent, cycles = (#cycles > 0) and table.concat(cycles, ", ") or nil, warn = warn, crit = crit,
      chem = L.selectedProfile and L.selectedProfile.chemistry }
  end
  local g = gpsRes(w, on)
  if g and g.flownM then
    v.gps = { flown = g.flownM, maxDist = g.maxDistM, maxAlt = g.maxAlt, maxSpd = g.maxGspd,
              lat = g.lastLat, lon = g.lastLon, altExceeded = g.altExceeded, distExceeded = g.distExceeded,
              coord = w.mods.gps.formatCoord or function(x) return string.format("%.5f", x) end }
  end
  local r = linkRes(w, on)
  if r and (r.minRqly or r.maxRangePct) then
    v.link = { modLine = (w.link and w.link.modLine) or "LINK", minLq = r.minRqly, maxRange = r.maxRangePct,
               maxTpwr = r.maxTpwr, mode = w.lastMode,
               rangeStage = r.maxStage or 0 }   -- highest warning stage of the flight (link core)
  end
  v.batt, v.gps, v.link = v.batt or old.batt, v.gps or old.gps, v.link or old.link
  return v
end

-- Stick hold: aileron held full to one side (sign 1 right, -1 left) for a
-- second, the other sticks free, armed again only after the aileron came
-- back to the centre. Returns the hold 0..1 and true once complete: the full
-- hold is returned at least once and kept CLOSE_SHOW before it completes, so
-- the bar is always seen full before the page changes. The gesture waits for
-- the stick seen in the centre (readStick) and is locked unless sticksFree.
local function pollHold(w, now, sign)
  if not sticksFree(w) then   -- in flight: drop a started hold, re-arm in the centre
    w.closeSince, w.closeFullAt, w.closeArmed = nil, nil, false
    return 0, false
  end
  local ail = w.ail or 0
  if math.abs(ail) < CLOSE_DEAD and w.stickSeen then w.closeArmed = true end
  if w.closeArmed and sign * ail > CLOSE_AIL then
    w.closeSince = w.closeSince or now
    if now - w.closeSince >= CLOSE_HOLD then
      if w.closeFullAt and now - w.closeFullAt >= CLOSE_SHOW then
        w.closeSince, w.closeFullAt, w.closeArmed = nil, nil, false
        return 0, true
      end
      w.closeFullAt = w.closeFullAt or now
      return 1, false
    end
  else
    w.closeSince, w.closeFullAt = nil, nil
  end
  return w.closeSince and math.min(1, (now - w.closeSince) / CLOSE_HOLD) or 0, false
end

-- The search page closes on the battery selection's confirm gesture (aileron
-- held right); aileron held left mutes or unmutes the finder beeps.
-- w.searchHold: hold -1..1, negative while held left.
local function pollSearchHold(w, now)
  local sign = (w.ail or 0) < 0 and -1 or 1
  local hold, done = pollHold(w, now, sign)
  w.searchHold = sign * hold
  if done and sign < 0 then
    w.finderMuted = not w.finderMuted
  elseif done then
    w.searching, w.searchClosed = nil, true   -- found: unplugging does not reopen it
    if w.lipo then w.lipo.confirmArmed = false end   -- the same hold must not confirm a pack
  end
end

-- A new search starts with the finder beeps on and takes home and track anew.
local function startSearch(w)
  if not w.searching then w.searchSrc = nil end
  w.searching, w.finderMuted = true, nil
end

-- Switch page data from /SCRIPTS/WINGMAN/switches.lua, loaded only while the
-- page is open. A widget call runs tick and drawing within 20,000 Lua
-- instructions, so the static part (switches, mixes, special functions) is
-- read once per opening, one step per call (ticks and the calls between them),
-- and the view is built again only when a switch, its channel or the stored
-- modes change. Meanwhile the page
-- shows only its frame (SWITCHES_LOADING). w.swPage: 1 the toggle switches,
-- 2 the buttons (customisable switches). Returns the view, or false when
-- switches.lua is missing (then w.swMissing: no switch gesture offered).
local SWITCHES_LOADING = { loading = true, rows = {} }
local function switchView(w)
  if w.swMod == nil then
    local chunk = loadScript("/SCRIPTS/WINGMAN/switches.lua")
    w.swMod = chunk and chunk() or false
    if not w.swMod then w.swMissing = true; return false end
    return SWITCHES_LOADING   -- loading the file is this tick's work
  end
  if not w.swMod then return false end
  if not w.swStatic then
    w.swBuild = w.swBuild or {}
    w.swStatic = w.swMod.buildStep(w.swBuild, getVersion and select(2, getVersion()))
    if not w.swStatic then return SWITCHES_LOADING end
    w.swBuild = nil
    return SWITCHES_LOADING   -- the view on the next tick
  end
  local page = w.swPage or 1
  local key = w.swMod.stateKey(w.swStatic, page)
  if not w.swView or key ~= w.swKey or w.modesEntry ~= w.swModesOf or w.swView.page ~= page then
    w.swView, w.swKey, w.swModesOf = w.swMod.view(w.swStatic, w.modesEntry, w.swView, page), key, w.modesEntry
  end
  return w.swView
end

local function closeSwitches(w)
  w.switchOpen, w.sw, w.swMod, w.swStatic, w.swBuild, w.swView, w.swKey, w.swModesOf, w.swPage =
    nil, nil, nil, nil, nil, nil, nil, nil, nil
end

-- Channel page: the model's channels with mixes, number and name read once per
-- opening, the output values (-1024..1024, past that with limits over 100 %)
-- every tick.
local function channelView(w)
  local v = w.chView
  if not v then
    v = { rows = {} }
    local count = model and model.getMixesCount
    for i = 0, 31 do
      if count and (count(i) or 0) > 0 then
        local o = model.getOutput and model.getOutput(i)
        local name = o and o.name or ""
        v.rows[#v.rows + 1] = { n = i + 1, name = name, src = "ch" .. (i + 1) }
      end
    end
    w.chView = v
  end
  for _, r in ipairs(v.rows) do r.v = getValue(r.src) or 0 end
  return v
end

local function closeChannels(w)
  w.chOpen, w.ch, w.chView = nil, nil, nil
end

-- Pack rotation of the active model from the LiPo core (longest rested first):
-- rows { name, short, pos, cycles, last, days (nil: never flown), pick }, pick the
-- suggested rows' indexes (nil: no choice). Built again when the LiPo config,
-- the model, the parallel setting or the day changes. nil with pack suggestion
-- off, the lipo module off or no pack.
local function packsView(w, on)
  local L, core = w.lipo, w.mods.lipo
  if not (w.packSuggest and on.lipo and L and core) then return nil end
  local dt = getDateTime and getDateTime()
  local key = tostring(L.lastGeneration) .. "|" .. tostring(core.modelFilename()) .. "|"
              .. tostring(L.parallel) .. "|" .. tostring(dt and dt.day)
  if w.packsKey ~= key then
    local list, pick = core.packRotation(L)
    local rows = {}
    for i, p in ipairs(list) do
      local name, short = packLabel(p.profile)
      rows[i] = { name = name, short = short, pos = p.pos, cycles = p.cycles, last = p.last, days = p.days }
    end
    for _, i in ipairs(pick or {}) do rows[i].pick = true end
    w.packsKey, w.packsAll = key, #rows >= 1 and { rows = rows, pick = pick } or nil
  end
  return w.packsAll
end

local function closePacks(w)
  w.pkOpen, w.pkTop = nil, nil
end

-- Wait page menu, top to bottom: the last summary (while one is kept), the pack
-- list (pack suggestion on, one pack or more), the switch page (switch page
-- on), the channel page (channel page on); none with a setup error.
local function waitMenu(w)
  local items = {}
  if w.setupError then return items end
  if w.postKeep ~= nil then items[#items + 1] = "review" end
  if w.packs then items[#items + 1] = "packs" end
  if w.switchPage and not w.swMissing then items[#items + 1] = "switches" end
  if w.channelPage then items[#items + 1] = "channels" end
  return items
end

-- Elevator step for the menu and the pack list: -1 (up), 1 (down) or 0; one
-- per deflection, armed again in the centre, held it repeats like the pack
-- selection (after 0.5 s every 0.2 s); none while an aileron hold runs.
local MENU_REPEAT_DELAY, MENU_REPEAT_EVERY = 50, 20   -- getTime units, as in the LiPo core
local function eleStep(w)
  if not sticksFree(w) or w.closeSince then
    w.eleArmed, w.menuRepeatAt = false, nil
    return 0
  end
  local ele = w.ele or 0
  if math.abs(ele) < CLOSE_DEAD then
    if w.stickSeen then w.eleArmed = true end
    w.menuRepeatAt = nil
  elseif math.abs(ele) <= CLOSE_AIL then
    w.menuRepeatAt = nil   -- eased off: the next step needs the centre again
  else
    local now = getTime()
    if w.eleArmed or (w.menuRepeatAt and now >= w.menuRepeatAt) then
      w.menuRepeatAt = now + (w.eleArmed and MENU_REPEAT_DELAY or MENU_REPEAT_EVERY)
      w.eleArmed = false
      return ele > 0 and -1 or 1
    end
  end
  return 0
end

-- The menu selection by elevator (up: towards the top); w.waitSel keeps the
-- entry by name. Returns its index.
local function pollMenu(w, items)
  local idx = 1
  for i, k in ipairs(items) do
    if k == w.waitSel then idx = i end
  end
  idx = math.max(1, math.min(#items, idx + eleStep(w)))
  w.waitSel = items[idx]
  return idx
end

-- Wait page gestures: elevator picks a menu entry, aileron held right a second
-- opens it. The last summary stays for ENDED_HOLD_T; on the switch, channel and
-- pack page aileron held left a second goes back (on the pack page the elevator
-- scrolls, w.pkTop the first row shown, w.pkPer the rows the widget fits), on the switch page with buttons
-- aileron held right turns to the other page. w.waitHold -1..1 (negative while
-- held left) for the hint bar, w.waitHint the menu ({ items, sel }).
local function waitGestures(w, now)
  if w.switchOpen or w.chOpen or w.pkOpen then
    local turn = w.switchOpen and w.swStatic and w.swStatic.buttons and (w.ail or 0) > 0
    local sign = turn and 1 or -1
    local hold, done = pollHold(w, now, sign)
    w.waitHold = sign * hold
    if turn and done then
      w.swPage = (w.swPage == 2) and 1 or 2
      done = false
    end
    if w.pkOpen then
      if done or not w.packs or w.setupError then closePacks(w)
      else
        local last = math.max(1, #w.packs.rows - (w.pkPer or 1) + 1)
        w.pkTop = math.max(1, math.min(last, (w.pkTop or 1) + eleStep(w)))
        w.pk = w.packs
        return
      end
    elseif w.switchOpen then
      if done or not w.switchPage or w.setupError then closeSwitches(w)
      else
        w.sw = switchView(w)
        if w.sw then return end
        closeSwitches(w)
      end
    elseif done or not w.channelPage or w.setupError then
      closeChannels(w)
    else
      w.ch = channelView(w)
      return
    end
    w.waitHold = 0
  end
  if w.reviewAt and now * 10 - w.reviewAt < ENDED_HOLD_T then
    w.phase, w.post = M.ENDED, w.postKeep
    return
  end
  w.reviewAt = nil
  local items = waitMenu(w)
  if #items == 0 then return end
  local idx = pollMenu(w, items)
  w.waitHint = { items = items, sel = idx }
  local hold, done = pollHold(w, now, 1)
  w.waitHold = hold
  if not done then return end
  local pick = items[idx]
  if pick == "review" then
    w.reviewAt, w.phase, w.post = now * 10, M.ENDED, w.postKeep
  elseif pick == "packs" then
    w.pkOpen, w.pkTop, w.pk = true, 1, w.packs
  elseif pick == "switches" then
    w.switchOpen, w.sw = true, SWITCHES_LOADING   -- the reading starts on the next call
  else
    w.chOpen, w.ch = true, channelView(w)
  end
end

-- Pages from the cores. connected: link up (before the waiting overrides).
-- The search page is sticky (w.searching): it starts when the model comes to
-- rest far from home after a flight (disarmed far out, or the link lost with
-- the last position far out) and ends only on the close gesture or on arming.
local function buildPages(w, on, now, connected)
  w.flight, w.pre, w.search, w.post = nil, nil, nil, nil
  w.waitTitle, w.waitSub, w.waitCalc, w.waitCalcT = nil, nil, nil, nil
  w.waitHold, w.waitHint, w.sw, w.ch, w.pk, w.preReady = nil, nil, nil, nil, nil, false
  if w.phase ~= M.WAITING or w.searching then closeSwitches(w); closeChannels(w); closePacks(w) end
  local disarmed = w.lastArmed and not w.armed   -- armed -> disarmed edge
  w.lastArmed = w.armed
  if connected then
    if not w.linked and w.resumed and w.phase == M.FLIGHT then   -- same flight after a dropout
      w.linked, w.lostAt = true, nil
    elseif not w.linked then   -- a new link (new pack): fresh alerts, no summary
      w.linked, w.linkSince, w.flown, w.lostAt, w.farOut = true, now, false, nil, nil
      w.alerts, w.alertSeen, w.postKeep, w.armedSince, w.reviewAt = {}, {}, nil, nil, nil
      w.lastTimerS, w.lastMode, w.searchClosed = nil, nil, nil   -- another model may run without Timer 1
      if not w.searching then w.searchSrc = nil end
    end
    w.resumed = nil
    recordAlerts(w, on, now)
    if w.timerS then w.lastTimerS = w.timerS end
    local r = linkRes(w, on)
    if r and r.modeName then w.lastMode = r.modeName end
    local g = gpsRes(w, on)
    if g and g.atHome ~= nil then w.farOut = not g.atHome end   -- the GPS core forgets it once the link is gone
    if disarmed and w.flown and w.farOut then startSearch(w) end   -- landed or crashed far out
  elseif w.linked then     -- link just lost: search when the last position is far out
    w.linked, w.lostAt = false, now
    if w.phase == M.ENDED and w.flown and w.farOut and not w.searchClosed then startSearch(w) end
  end

  if w.armed then
    w.armedSince = w.armedSince or now
    w.searching, w.searchClosed = nil, nil   -- armed again: the flight page
  end
  if w.searching then
    w.search = searchFromGps(w, now)
    if w.search then
      if w.phase == M.ENDED and not w.paused then w.postKeep = postView(w, on) end   -- Last flight, frozen at rest
      return
    end
    w.searching = nil   -- nothing to show without a position
  end
  if w.phase == M.FLIGHT then
    w.flown = true
    w.flight = flightView(w, on, now)
  elseif w.phase == M.PRE then
    local L = lipoOn(w, on)
    local core = w.mods.lipo
    if L and core.isActive(L) and not L.selectedProfile and not L.pendingSelection then
      w.phase = M.WAITING   -- no page jump back: wait until the battery core knows
      if core.isUsbConnected(L) then
        w.waitTitle, w.waitSub = "MODEL ON USB", "Connect a battery"
      else
        w.waitTitle, w.waitSub = "CHECKING BATTERY", "Calculating..."
        -- The mascot fills a battery once from connect until the reading
        -- (start tick and length; without the length it repeats).
        w.waitCalc, w.waitCalcT = L.connectedSinceTime or now, core.SETTLE_DELAY
      end
    else
      w.pre = preView(w, on, now)
      w.preStatus = M.preflightStatus(w.pre, w.mods)
      w.preReady  = w.preStatus.ready == "GO"   -- for flightPhase on the next tick
    end
  elseif w.phase == M.ENDED then
    w.post = postView(w, on)
    w.postKeep = w.post
  elseif w.phase == M.WAITING then
    w.packs = packsView(w, on)
    waitGestures(w, now)
  end
end

-- Search page data from a position source: home and model position (degrees),
-- track = { { lat, lon }, ... }, course (deg or nil), sats, alt (m), live
-- (position current) and ageS. n/e are metres north/east of home; the model's
-- from the GPS core's geometry, the track flat (degrees times metres per degree):
-- up to 50 points through haversine would break the widget's instruction limit,
-- and over a few km the two differ by far less than a pixel. The track stops
-- growing once the search starts (disarmed or no link), so its conversion is kept
-- on src until a new point arrives.
function M.searchView(gps, src)
  local tr = src.track or {}
  if not src.trackNE or src.trackLast ~= tr[#tr] then
    local kn = math.rad(6371000)   -- metres per degree on the GPS core's sphere
    local ke = kn * math.cos(math.rad(src.homeLat))
    local ne, max2 = {}, 0
    for i, p in ipairs(tr) do
      local n, e = (p[1] - src.homeLat) * kn, (p[2] - src.homeLon) * ke
      ne[i] = { n, e }
      if n * n + e * e > max2 then max2 = n * n + e * e end
    end
    src.trackNE, src.trackMaxM, src.trackLast = ne, math.sqrt(max2), tr[#tr]
  end
  local v = { lat = src.lat, lon = src.lon, course = src.course, sats = src.sats,
              alt = src.alt, live = src.live, ageS = src.ageS, track = src.trackNE }
  v.distM = gps.haversine(src.homeLat, src.homeLon, src.lat, src.lon)
  v.bearing = gps.bearingTo(src.homeLat, src.homeLon, src.lat, src.lon)
  local b = math.rad(v.bearing)
  v.n, v.e = v.distM * math.cos(b), v.distM * math.sin(b)
  v.sector = gps.sectorOf(v.bearing)
  v.url = gps.mapUrl(src.lat, src.lon)
  v.maxM = math.max(v.distM, src.trackMaxM)
  return v
end

-- QR code of the map link as dark runs (w.qr). A widget may run only 20,000
-- Lua instructions per call and a whole encode needs about 120,000, so the
-- encoder works in steps (see stepQr). One code per search, from the position
-- when the search starts: the model lies still, and GPS jitter would otherwise
-- start a new code on every change of the last digit.
local function updateQr(w, v)
  if not w.qrUrl then
    if w.qrMod == nil then
      local chunk = loadScript("/SCRIPTS/GPSHOMER/qr.lua")
      w.qrMod = chunk and chunk() or false
    end
    w.qrUrl = v.url
    w.qrJob = w.qrMod and w.qrMod.newJob(v.url) or nil
  end
  v.qr = w.qr
end

-- One encoder step (at most about 8,000 instructions), the runs in a call of
-- their own.
local function stepQr(w)
  if w.qrCode then
    w.qr = { size = w.qrCode.size, runs = w.qrMod.runs(w.qrCode) }
    w.qrCode = nil
  elseif w.qrJob then
    w.qrCode = w.qrMod.step(w.qrJob)
    if w.qrCode then w.qrJob = nil end
  end
end

-- Forget the QR code when a search ends, so the next search encodes its own.
local function clearQr(w)
  w.qr, w.qrUrl, w.qrJob, w.qrCode = nil, nil, nil, nil
end

-- Model finder on the search page while the link is up: the link core's RSS at
-- 25 mW (dynamic power steps removed), smoothed (each new value counts 20 %), as
-- a strength 0..1 over FINDER_MIN..FINDER_MAX dBm and beeps that rise in pitch
-- and come faster with it (Geiger style). rss nil: no link, the finder rests and
-- starts fresh; so does a change of kind (RSS at 25 mW or plain), the two scales
-- differ by the TX power; w.finderMuted keeps the beeps silent. Sets v.signal
-- (dBm, rounded), v.strength, v.beepAt (getTime of the last beep), v.beepGap
-- (getTime units to the next) and v.muted on the search view.
M.FINDER_MIN, M.FINDER_MAX = -110, -40              -- dBm
local FINDER_TONE = { 600, 1200 }                   -- Hz, weak .. strong
local FINDER_GAP  = { 120, 10 }                     -- getTime units between beeps, weak .. strong
local FINDER_BEEP = 30                              -- ms
function M.updateFinder(w, v, rss, now, kind)
  local f = w.finder
  if not rss then w.finder = nil; return end
  if not f or f.kind ~= kind then f = { avg = rss, kind = kind }; w.finder = f end
  f.avg = 0.8 * f.avg + 0.2 * rss
  local s = (f.avg - M.FINDER_MIN) / (M.FINDER_MAX - M.FINDER_MIN)
  s = math.max(0, math.min(1, s))
  local gap = FINDER_GAP[1] + (FINDER_GAP[2] - FINDER_GAP[1]) * s
  if not f.beepAt or now - f.beepAt >= gap then
    f.beepAt = now
    if playTone and not w.finderMuted then playTone(math.floor(FINDER_TONE[1] + (FINDER_TONE[2] - FINDER_TONE[1]) * s), FINDER_BEEP, 0) end
  end
  v.signal, v.strength, v.beepAt, v.beepGap, v.muted = math.floor(f.avg + 0.5), s, f.beepAt, gap, w.finderMuted
end

-- Timer 1 of the model in seconds, nil while it is switched off.
local function readTimer(w)
  w.timerS = nil
  local t = model.getTimer and model.getTimer(0)
  if t and t.mode ~= 0 then w.timerS = t.value end
end

-- Colour levels (0 ok, 1 warning, 2 critical) for every page, all from the
-- cores' level functions: the widget only maps level and size to a colour.
-- Runs on the cores' views and the demo's alike. FLIGHT TIME on the post-flight
-- page takes the level of the time it shows (timeS, Timer 1 in seconds).
-- Each level guarded on its own: a failing level function leaves only that
-- value without a level (neutral colour), the others are still set.
local function lv(f, ...)
  if not f then return nil end
  local ok, v = pcall(f, ...)
  if ok then return v end
end
function M.addLevels(w)
  local lipo, gps, link = w.mods.lipo or {}, w.mods.gps or {}, w.mods.link or {}
  w.timerLevel = lv(lipo.timerLevel, w.timerS)
  for _, v in ipairs({ w.pre or false, w.flight or false }) do
    local b, g, l = v and v.batt, v and v.gps, v and v.link
    if b and not b.packs then
      b.level = lv(lipo.restLevel, b.pct, b.warn, b.crit)
      b.vLevel = lv(lipo.cellLevel, b.chem, b.cell)
    end
    if g then
      g.satsLevel, g.satsBars = lv(gps.satsLevel, g.sats, g.fixLost), lv(gps.satsBars, g.sats)
      g.satsBarsMax = gps.SATS_BAR_MIN and #gps.SATS_BAR_MIN   -- bars to draw, one per threshold
      g.fixLevel = lv(gps.fixLevel, g.fix)
      g.altLevel, g.distLevel = lv(gps.limitLevel, g.altOver or false), lv(gps.limitLevel, g.distOver or false)
    end
    if l then l.rssiLevel, l.lqStage = lv(link.rssiLevel, l.stage), l.lq and lv(link.lqLevel, l.lq) or nil end
  end
  local p = w.post
  if p then
    local b, g, l = p.batt, p.gps, p.link
    p.timeLevel = lv(lipo.timerLevel, p.timeS) or 0
    if b then
      b.level = lv(lipo.restLevel, b.left, b.warn, b.crit)
      b.lastVLevel = lv(lipo.lastVoltageLevel, b.chem, b.cell)
    end
    if g then g.altLevel, g.distLevel = lv(gps.limitLevel, g.altExceeded), lv(gps.limitLevel, g.distExceeded) end
    if l then l.lqStage = l.minLq and lv(link.lqLevel, l.minLq) or nil end
  end
  if w.search then w.search.satsLevel = lv(gps.satsLevel, w.search.sats) end
end

-- Page data from the demo: ("flight", view), ("pre", preflight data), ("post", summary),
-- ("switches", switch page view, with "hint" the wait page's menu), ("channels", channel
-- page view) or ("search", position source).
local function updateDemo(w, now)
  w.search, w.flight, w.pre, w.post, w.sw, w.ch, w.waitHint, w.waitHold = nil, nil, nil, nil, nil, nil, nil, nil
  local kind, data
  -- DEMO may name the page ("flight", "search"); true takes the demo's default.
  if w.demo then kind, data = w.demo(w, now, M, type(M.DEMO) == "string" and M.DEMO or nil) end
  if kind == "flight" then w.flight = data end
  if kind == "switches" then
    w.sw, w.waitHint, w.waitHold = data.view, data.hint, data.hold
    w.stick, w.closeArmed = data.stick or 0, true
  end
  if kind == "channels" then
    w.ch, w.waitHold, w.stick, w.closeArmed = data.view, data.hold, 0, true
  end
  if kind == "post" then w.post = data end
  if kind == "pre" then
    w.pre = data
    w.preStatus = M.preflightStatus(data, w.mods)
  end
  if kind ~= "search" or not w.mods.gps then clearQr(w); w.finder = nil; return end
  local v = M.searchView(w.mods.gps, data)
  updateQr(w, v)
  M.updateFinder(w, v, data.live and data.refRssi or nil, now)
  w.search = v
end

-- ---------------------------------------------------------------------------
-- Settings: module switches per model, { models = { [filename] = { gps = false } } }.
-- Only switched-off modules are stored; a missing file means all on. Next to
-- models the switch page's modes per model (modes = { [filename] = ... },
-- written by the core after reading them from the FC). The path
-- is not written as `M.CONFIG_PATH = "..."` on purpose: the settings tool would
-- then ask to create the file.
-- ---------------------------------------------------------------------------
local CONFIG_PATH = "/SCRIPTS/WINGMAN/config.lua"
M.CONFIG_PATH = CONFIG_PATH
M.CONFIG_SCHEMA_VERSION = 1
M.MODULES = { "lipo", "link", "gps" }
local CONFIG_POLL = 500   -- getTime units: 5 s

M.MASCOTS = { "quad", "scout", "model" }   -- wait page character or the model image, first = default
M.FLIGHT_TIMES = { "timer", "timeleft" }   -- flight page time beside the battery %, first = default
M.GPS_VIEWS = { "compass", "horizon", "tiles" }   -- page style, first = default
M.BAR_STYLES = { "solid", "segments", "zones" }   -- battery, link and LQ bars, first = default

-- Languages of the settings tool's texts (/SCRIPTS/WINGMAN/lang/<code>.lua); the
-- widget and the announcements are English only.
M.LANGUAGES = { "en", "de" }
local function languageOr(v, fallback)
  for _, code in ipairs(M.LANGUAGES) do if v == code then return v end end
  return fallback
end

function M.defaultConfig()
  return { schemaVersion = M.CONFIG_SCHEMA_VERSION, generation = 0, models = {}, mascot = M.MASCOTS[1],
           flightTime = M.FLIGHT_TIMES[1], gpsView = M.GPS_VIEWS[1], barStyle = M.BAR_STYLES[1],
           switchPage = true, channelPage = true, packSuggest = true, language = M.LANGUAGES[1], modes = {} }
end

-- Returns the config, or nil plus "parse" | "schema" (and a detail text).
-- Text only ("tx"): a compiled copy with the same FAT timestamp would win.
function M.loadConfig()
  local ok, f = pcall(io.open, CONFIG_PATH, "r")
  if not ok or not f then return M.defaultConfig() end
  pcall(io.close, f)
  local cok, chunk, err = pcall(loadScript, CONFIG_PATH, "tx")
  if not cok or not chunk then return nil, "parse", tostring(err or chunk) end
  local pok, cfg = pcall(chunk)
  if not pok or type(cfg) ~= "table" then return nil, "parse", tostring(cfg) end
  if cfg.schemaVersion ~= M.CONFIG_SCHEMA_VERSION then return nil, "schema", tostring(cfg.schemaVersion) end
  if type(cfg.generation) ~= "number" then cfg.generation = 0 end
  if type(cfg.models) ~= "table" then cfg.models = {} end
  if cfg.mascot ~= M.MASCOTS[2] and cfg.mascot ~= M.MASCOTS[3] then cfg.mascot = M.MASCOTS[1] end
  if cfg.flightTime ~= M.FLIGHT_TIMES[2] then cfg.flightTime = M.FLIGHT_TIMES[1] end
  if cfg.gpsView ~= M.GPS_VIEWS[2] and cfg.gpsView ~= M.GPS_VIEWS[3] then cfg.gpsView = M.GPS_VIEWS[1] end
  if cfg.barStyle ~= M.BAR_STYLES[2] and cfg.barStyle ~= M.BAR_STYLES[3] then cfg.barStyle = M.BAR_STYLES[1] end
  cfg.switchPage = cfg.switchPage ~= false
  cfg.channelPage = cfg.channelPage ~= false
  cfg.packSuggest = cfg.packSuggest ~= false
  cfg.language = languageOr(cfg.language, M.LANGUAGES[1])
  if type(cfg.modes) ~= "table" then cfg.modes = {} end   -- switch page: FC modes by model file
  return cfg
end

-- One open table of a running serialization: its sorted keys and the parts so far;
-- prefix is the text before it in its parent.
local function serialFrame(t, indent, prefix)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  return { t = t, keys = keys, i = 0, indent = indent, prefix = prefix, parts = {} }
end
local function scalar(v) return type(v) == "string" and string.format("%q", v) or tostring(v) end

-- Saving in steps, so a widget call stays within its instruction limit: a job with the
-- config's raised generation, stepSaveJob serializes up to `budget` values (true once
-- all are in), writeSaveJob writes the file (true on success).
function M.newSaveJob(cfg)
  cfg.schemaVersion = M.CONFIG_SCHEMA_VERSION
  cfg.generation = (cfg.generation or 0) + 1
  return { stack = { serialFrame(cfg, "", "") } }
end

function M.stepSaveJob(job, budget)
  local stack = job.stack
  while not job.text and budget > 0 do
    local f = stack[#stack]
    f.i = f.i + 1
    local k = f.keys[f.i]
    if k == nil then
      local s = f.prefix .. "{\n" .. table.concat(f.parts) .. f.indent .. "}"
      stack[#stack] = nil
      local parent = stack[#stack]
      if parent then parent.parts[#parent.parts + 1] = s .. ",\n" else job.text = s end
    else
      local inner, v = f.indent .. "  ", f.t[k]
      local prefix = inner .. "[" .. scalar(k) .. "] = "
      if type(v) == "table" then stack[#stack + 1] = serialFrame(v, inner, prefix)
      else f.parts[#f.parts + 1] = prefix .. scalar(v) .. ",\n" end
    end
    budget = budget - 1
  end
  return job.text ~= nil
end

-- io.open "w" does not truncate on some builds: a shorter text is padded with newlines.
-- io.write reports a full card by returning nil and an error, then the old
-- content goes back.
function M.writeSaveJob(job)
  local text = "-- Wingman configuration (auto-generated).\nreturn " .. job.text .. "\n"
  local old
  local ok, f = pcall(io.open, CONFIG_PATH, "r")
  if ok and f then
    local rok, content = pcall(io.read, f, 65536)
    pcall(io.close, f)
    if rok then old = content end
    if old and #old > #text then text = text .. string.rep("\n", #old - #text) end
  end
  ok, f = pcall(io.open, CONFIG_PATH, "w")
  if not ok or not f then return false end
  local wok, res, err = pcall(io.write, f, text)
  pcall(io.close, f)
  if wok and (res or not err) then return true end
  if old then
    ok, f = pcall(io.open, CONFIG_PATH, "w")
    if ok and f then
      pcall(io.write, f, old)
      pcall(io.close, f)
    end
  end
  return false
end

-- Writes the config with a raised generation in one go (settings tool: no
-- instruction limit there). True on success.
function M.saveConfig(cfg)
  local job = M.newSaveJob(cfg)
  M.stepSaveJob(job, math.huge)
  return M.writeSaveJob(job)
end

-- Module switches of a model: { lipo = bool, link = bool, gps = bool }.
function M.modules(cfg, filename)
  local m = cfg and filename and cfg.models[filename] or {}
  local on = {}
  for _, k in ipairs(M.MODULES) do on[k] = m[k] ~= false end
  return on
end

-- Stores a model's switches; its other entries (own display settings) stay. A model
-- with nothing left (all on, no setting of its own) is removed from the file.
local MODULE_KEY = {}
for _, k in ipairs(M.MODULES) do MODULE_KEY[k] = true end
function M.setModules(cfg, filename, on)
  local m
  for k, v in pairs(cfg.models[filename] or {}) do
    if not MODULE_KEY[k] then m = m or {}; m[k] = v end
  end
  for _, k in ipairs(M.MODULES) do
    if on[k] == false then m = m or {}; m[k] = false end
  end
  cfg.models[filename] = m
end

-- Display settings a model may have of its own (else the one for all models
-- applies), stored by the same key in its model entry.
M.MODEL_SETTINGS = { "gpsView", "barStyle" }
local MODEL_CHOICES = { gpsView = M.GPS_VIEWS, barStyle = M.BAR_STYLES }

-- A model's own value of such a setting, or nil when it uses the one for all models.
function M.modelSetting(cfg, filename, key)
  local m = cfg and filename and cfg.models[filename]
  local v = type(m) == "table" and m[key] or nil
  for _, c in ipairs(MODEL_CHOICES[key] or {}) do if v == c then return v end end
  return nil
end

-- Stores a model's own value (nil: the one for all models); a model with
-- nothing left is removed from the file.
function M.setModelSetting(cfg, filename, key, value)
  local m = cfg.models[filename] or {}
  m[key] = value
  cfg.models[filename] = next(m) ~= nil and m or nil
end

-- Resets of the settings tool. The shared flight time and language stay in both.
-- Display settings back to the defaults; module switches and FC modes stay.
-- False without a readable config, so a damaged file is never overwritten.
function M.resetSettings()
  local cfg = M.loadConfig()
  if not cfg then return false end
  local d = M.defaultConfig()
  cfg.mascot, cfg.gpsView, cfg.barStyle, cfg.switchPage = d.mascot, d.gpsView, d.barStyle, d.switchPage
  cfg.channelPage, cfg.packSuggest = d.channelPage, d.packSuggest
  return M.saveConfig(cfg)
end

-- Everything back to the defaults: module switches, FC modes and display settings.
function M.factoryReset()
  local cfg, fresh = M.loadConfig(), M.defaultConfig()
  if cfg then fresh.flightTime, fresh.language, fresh.generation = cfg.flightTime, cfg.language, cfg.generation end
  return M.saveConfig(fresh)
end

-- Size and time of a file as text, nil when missing or unknown (no fstat).
local function fileStamp(path)
  if not fstat then return nil end
  local ok, st = pcall(fstat, path)
  local t = ok and type(st) == "table" and st.time
  if type(t) ~= "table" then return nil end
  return table.concat({ st.size, t.year, t.mon, t.day, t.hour, t.min, t.sec }, " ")
end

-- The config as last read (w.cfg). The file is only read when its stamp changed, and once
-- more on the next check: FAT times have 2 s steps, a second save in the same step looks
-- the same. Without a stamp or after a failed read it is read on every check.
local function currentConfig(w)
  local stamp = fileStamp(CONFIG_PATH)
  if not (stamp and w.cfgSettled and stamp == w.cfgStamp) then
    w.cfg = M.loadConfig()
    w.cfgSettled, w.cfgStamp = w.cfg ~= nil and stamp == w.cfgStamp, stamp
  end
  return w.cfg
end

-- Switches of the active model, the mascot (and the model image's file name), the flight
-- time, page style and bar style (the model's own or the one for all models), checked every
-- 5 s (a change in the settings tool or a model switch applies without a reload). A damaged
-- file: all on, default mascot, flight time, page style and bar style. The stored modes keep
-- their table while unchanged, so the switch page is not built again on every read.
local function pollModules(w, now)
  if w.on and w.onAt and now - w.onAt < CONFIG_POLL then return w.on end
  w.onAt = now
  local cfg, file, img = currentConfig(w), activeModel()
  w.on = M.modules(cfg, file)
  w.mascot = cfg and cfg.mascot
  w.modelImage = img
  w.flightTime = cfg and cfg.flightTime
  w.gpsView = cfg and (M.modelSetting(cfg, file, "gpsView") or cfg.gpsView)   -- the model's own first
  w.barStyle = cfg and (M.modelSetting(cfg, file, "barStyle") or cfg.barStyle)
  w.switchPage = not cfg or cfg.switchPage
  w.channelPage = not cfg or cfg.channelPage
  w.packSuggest = not cfg or cfg.packSuggest
  local modes = cfg and file and cfg.modes[file] or nil
  if not (sameModes(w.modesEntry, modes) and w.modesEntry.date == modes.date) then w.modesEntry = modes end
  return w.on
end

-- Wingman's own setup problems: cores of switched-on modules that are missing,
-- too old or too new, as { id = ..., app = name } for the settings tool. An id
-- never changes once released. Without w (the tool) the cores are loaded once
-- to find out, with the active model's switches.
local CORE_NAMES = { { "lipo", "Lipo Nanny" }, { "link", "Link Sentinel" }, { "gps", "GPS Homer" } }
local CORE_ERR   = { missing = "coreMissing", version = "coreOld", newer = "coreNew" }
function M.setupIssues(w, on)
  on = on or M.modules(M.loadConfig(), activeModel())
  if not w then
    w = { err = {} }
    for name, c in pairs(M.CORES) do
      local _, e = loadCore(c)
      w.err[name] = e
    end
  end
  local out = {}
  for _, c in ipairs(CORE_NAMES) do
    local e = w.err[c[1]]
    if e and on[c[1]] ~= false then out[#out + 1] = { id = CORE_ERR[e] or e, app = c[2] } end
  end
  return out
end

-- Texts of one language: T(area, id [, part [, key]]) gives the text, or nil. A
-- text missing in that language comes from English, loaded when first needed.
local LANG_DIR = "/SCRIPTS/WINGMAN/lang/"
local langEn
local function loadLang(code)
  local chunk = loadScript(LANG_DIR .. code .. ".lua")
  local ok, t = false, nil
  if chunk then ok, t = pcall(chunk) end
  return ok and type(t) == "table" and t or {}
end
local function dig(t, a, b, c, d)
  for _, k in ipairs({ a, b, c, d }) do
    if type(t) ~= "table" then return nil end
    t = t[k]
  end
  return t
end
function M.texts(code)
  code = languageOr(code, "en")
  local own = code ~= "en" and loadLang(code) or nil
  return function(a, b, c, d)
    local v = own and dig(own, a, b, c, d)
    if v == nil then
      langEn = langEn or loadLang("en")
      v = dig(langEn, a, b, c, d)
    end
    return v
  end
end

-- A text with its {name} placeholders filled from `values`.
function M.fillText(s, values)
  return (string.gsub(s, "{(%w+)}", function(k)
    local v = values and values[k]
    if v ~= nil then return tostring(v) end
  end))
end

-- The setup problems as English sentences (the widgets show these); the texts
-- are only loaded while there is a problem.
function M.setupErrors(w, on)
  local issues, out = M.setupIssues(w, on), {}
  if #issues > 0 then
    local T = M.texts("en")
    for i, e in ipairs(issues) do out[i] = M.fillText(T("setup", e.id) or e.id, e) end
  end
  return out
end

-- True when a switched-on module's own core reports a setup error (its
-- details are in that app's popup in the settings tool).
local function appSetupError(w, on)
  local m = w.mods
  if on.lipo ~= false and m.lipo then
    m.lipo.pollConfig(w.lipo)   -- throttled in the core; Wingman may not tick it
    if #m.lipo.setupIssues(w.lipo) > 0 then return true end
  end
  -- by id: no texts are built or loaded for the count
  if on.link ~= false and m.link and #m.link.setupIssues(w.link) > 0 then return true end
  if on.gps ~= false and m.gps and #m.gps.setupIssues(w.gps) > 0 then return true end
  return false
end

-- Throttled cycle, safe to call from refresh and background. on = { lipo, link,
-- gps } (module switches; nil: the active model's settings). Results: w.phase, w.linkUp, w.rssi, w.mode, w.alert, w.armBlocked, w.timerS,
-- w.flight, w.pre with w.preStatus, w.search, w.setupError (any setup error, also an app's) with
-- w.setupErrors (Wingman's own texts), w.linkRes, w.gpsRes (nil while off or failing); the battery
-- values live on w.lipo.
function M.tick(w, on)
  local now = getTime()
  if w.lastTick ~= 0 and now - w.lastTick < TICK then
    -- Calls between ticks carry the QR encoding, so it never shares a call's
    -- instruction budget with the tick.
    if (w.qrJob or w.qrCode) and not pcall(stepQr, w) then w.qrJob, w.qrCode = nil, nil end
    -- They also read the switch page while it loads (the next tick closes it if due).
    if w.switchOpen and w.sw and w.sw.loading then
      local ok, v = pcall(switchView, w)
      if ok and v then w.sw = v end
    end
    return
  end
  w.lastTick = now
  on = on or pollModules(w, now)
  if not w.demo then pcall(readStick, w, now) end

  -- Save of the FC's modes: rests in flight, the write to the SD card blocks the radio.
  if w.modesJob and not w.armed and not pcall(stepModes, w) then w.modesJob = nil end
  pcall(pollFrames, w, on)
  pcall(updatePhase, w, now, on)
  if w.paused and not w.searching then freshStart(w) end   -- armed anew after the 30 s
  if not pcall(readTimer, w) then w.timerS = nil end

  -- With demo data the cores rest (no announcements from the simulator's sensors).
  if w.searching and not w.paused and not w.demo and flightBooked(w, on) then
    w.paused, w.pauseOver, w.pauseArmedAt = true, nil, nil
    w.searchRead = { gps = w.mods.gps and w.mods.gps.newState(), link = w.mods.link and w.mods.link.newState() }
  end
  if w.paused then readSearch(w, on, now) end
  local drive = not w.demo and not w.paused
  w.lipoOn = drive and on.lipo and w.lipo ~= nil and pcall(w.mods.lipo.tick, w.lipo)
  -- Pack selection by stick (the LiPo core's gestures, locked in flight there
  -- too). Stick gestures rest while the last tick showed a setup error (page hidden).
  if w.lipoOn and sticksFree(w) and not w.searching and not w.setupError and w.lipo.pendingSelection
     and w.mods.lipo.pollSelectionSticks then
    pcall(w.mods.lipo.pollSelectionSticks, w.lipo)
  end
  local ok
  w.linkRes = nil
  if drive and on.link and w.link then
    ok, w.linkRes = pcall(w.mods.link.update, w.link)
    if not ok then w.linkRes = nil end
  end
  w.gpsRes = nil
  if drive and on.gps and w.gps then
    ok, w.gpsRes = pcall(w.mods.gps.update, w.gps)
    if not ok then w.gpsRes = nil end
  end

  if w.demo then
    if not pcall(updateDemo, w, now) then w.search, w.flight = nil, nil end
  else
    if not pcall(buildPages, w, on, now, w.connected) then
      w.flight, w.pre, w.search, w.post = nil, nil, nil, nil
    end
    if w.search and not w.setupError then
      pcall(pollSearchHold, w, now)
      if not w.searching then w.search = nil end   -- closed by the gesture just now
    end
    if w.paused and not w.searching then freshStart(w) end
    if w.search then
      if not pcall(updateQr, w, w.search) then clearQr(w) end
    else
      clearQr(w)
    end
  end
  pcall(M.addLevels, w)
  w.setupErrors = M.setupErrors(w, on)
  if not w.appErrAt or now - w.appErrAt >= 100 then   -- setup changes slowly: once a second
    local appOk, appErr = pcall(appSetupError, w, on)
    w.appErr, w.appErrAt = appOk and appErr, now
  end
  w.setupError = #w.setupErrors > 0 or w.appErr
  if w.setupError then
    w.phase, w.flight, w.pre, w.search, w.post, w.waitHint = M.WAITING, nil, nil, nil, nil, nil
    w.preReady = false   -- no GO while hidden: the 15 s rule waits
    closeSwitches(w)
    closeChannels(w)
    closePacks(w)
    clearQr(w)
  end
  -- Finder after the setup check, so a hidden search page stays silent. Input:
  -- RSS at 25 mW, the plain RSS without TPWR; 0 means no reading yet.
  if not w.demo then
    local r = w.search and w.search.live and linkRes(w, on)
    local rss = r and r.status == "running" and (r.refRssi or r.linkRssi) or nil
    local kind = r and r.refRssi and "ref" or "raw"
    if w.paused and w.search and w.search.live then rss, kind = w.searchRead.rss, w.searchRead.rssKind end
    if rss == 0 then rss = nil end
    if not w.search or not pcall(M.updateFinder, w, w.search, rss, now, kind) then w.finder = nil end
  end
end

return M
