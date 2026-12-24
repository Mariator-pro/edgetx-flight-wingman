# Flight Bag

**Flight Bag** is the settings tool shared by [Flight Wingman](https://github.com/Mariator-pro/edgetx-flight-wingman),
[Lipo Nanny](https://github.com/Mariator-pro/edgetx-lipo-nanny), [Link Sentinel](https://github.com/Mariator-pro/elrs-link-sentinel)
and [GPS Homer](https://github.com/Mariator-pro/edgetx-gps-homer). Every one of these projects ships it, so it is on
your SD card as soon as one of them is. Open it on the radio under **SYS → Tools → Apps → Flight Bag**.

Flight Bag writes one `config.lua` per project (in `/SCRIPTS/LIPONY/`, `/SCRIPTS/SNTNL/`, `/SCRIPTS/GPSHOMER/`,
`/SCRIPTS/WINGMAN/`). The widgets and function scripts read it at runtime and pick up saved changes within a few
seconds, so no restart is needed. You never have to edit files on the PC.

All screenshots show a TX16S MK3 with all four projects installed. With fewer projects you see fewer pages and rows.

- [Start page](#start-page)
- [Project popup and resets](#project-popup-and-resets)
- [Warnings](#warnings)
- [Alerts](#alerts)
- [Batteries](#batteries) (Lipo Nanny)
- [Models](#models) (Lipo Nanny, Flight Wingman)
- [Last flights](#last-flights) (GPS Homer)
- [Display](#display)
- [Units](#units)

---

## Start page

The start page lists the topic pages on top and the installed projects as icons below, plus **Exit**.

<p align="center">
  <img src="img/flightbag-start.png" width="480" alt="Flight Bag start page">
</p>

| Page | What it does | Shown with |
|---|---|---|
| **Warnings** | Thresholds of the warnings, one block per project. | Lipo Nanny, Link Sentinel, GPS Homer |
| **Alerts** | Sounds and vibration (shared by all projects), the sound per warning with a **Play** test. | Lipo Nanny, Link Sentinel, GPS Homer |
| **Batteries** | Your battery *profiles* (a type of battery) and their physical *packs*. | Lipo Nanny |
| **Models** | Per model: cell count, single or parallel packs, assigned batteries, sensors, what Wingman shows. | Lipo Nanny, Flight Wingman |
| **Last flights** | Where the model was when the telemetry ended, for the last three flights, with a QR code. | GPS Homer |
| **Display** | What the widgets show (flight time, mascot, page style, bar style, switch page) and the language of Flight Bag. | all |

Navigation: the rotary wheel moves the cursor, **Enter** opens a page (`>`) or edits a field, **Exit/RTN** goes
back. On touch radios you can also tap the pages and icons of the start page. The line with the **i** at the
bottom explains the selected row.

The pages with settings (Warnings, Alerts, Display) end with **Back** and **Save**. **Save** writes the settings
of every project on the page; **Back** asks before discarding changes.

> **Text entry** (battery name and manufacturer): the wheel walks the character slots; **Enter** on a slot opens
> the character ring (the wheel picks the character, the **MDL** key switches the ring group **ABC** → **abc** →
> **123#**). At the right of the row sit two buttons: **Done** commits, **Clear** (rightmost) empties the field.
> **RTN** discards the edit.

---

## Project popup and resets

Tapping a project icon (or Enter on it) opens a popup with its version, the project link and its buttons:

<p align="center">
  <img src="img/flightbag-popup.png" width="480" alt="Lipo Nanny popup in Flight Bag">
</p>

- **Files**: the paths of the project on the SD card.
- **Create**: shown while the project has no settings file yet (a fresh install). It writes the defaults. The
  settings pages (Warnings, Alerts, Display) offer the same button in the project's block.
- **Recreate**: shown instead of the resets when the settings file is damaged. It replaces the file with the defaults.
- **Close**.

A **warning sign** on an icon means something needs attention: no settings file yet, a damaged file, a missing
sensor, or a setup step still open (for example no battery assigned to the active model). The popup names it in
the warning colour.

A **grey icon** means the active model does not use the app: its widget is on none of the model's screens, none of
its function scripts is switched on, and Wingman does not use it either (Wingman is not on the model, or the app's part
is switched off in **Models → Show in Wingman**). An example is GPS Homer on a model without GPS. Missing sensors or a model not set up
then count as no problem, and the popup names the reason: **Off for this model in Wingman** or **Not used on this
model**. Its settings stay open, since they apply to all models. EdgeTX saves a new widget to the SD card a few
seconds later, so right after adding one the icon may still be grey for a moment.

The resets ask for confirmation first. The name says what goes: **Reset settings** only resets settings and keeps
data, **Clear ...** erases one kind of data, **Erase everything** erases all data of the app. **Sounds**,
**Vibration**, **Strength**, **Flight time** and **Language** are shared rows, so no reset changes them.

| Project | Button | What it does |
|---|---|---|
| Lipo Nanny | **Reset settings** | Thresholds and warning sounds back to the defaults. Batteries, models and statistics stay. |
| Lipo Nanny | **Clear statistics** | Zeroes every pack's cycle count and statistics (Life mAh, Vmin, Last used) and empties the archive. Batteries and models stay. |
| Lipo Nanny | **Erase everything** | Erases all batteries, models, statistics and the archive, and resets the settings. |
| Link Sentinel | **Reset settings** | All Link Sentinel settings back to the defaults. |
| GPS Homer | **Reset settings** | All GPS Homer settings back to the defaults. Last flights stay. |
| GPS Homer | **Clear last flights** | Empties the list on the Last flights page. Settings stay. |
| Flight Wingman | **Reset settings** | Mascot, page style and bar style (for all models), switch page, channel page and pack suggestion back to the defaults. Show in Wingman (with a model's own styles) and the FC modes stay. |
| Flight Wingman | **Erase everything** | Also turns all modules back on and sets page and bar style back to `Global` for every model (Show in Wingman), and clears the stored FC modes. |

A missing settings file shows **Create**, a damaged one **Recreate**: it replaces the file with a new one.

> **Updating from an older version?** Flight Bag replaces the old Tools entries "Lipo Nanny", "Link Sentinel" and
> "GPS Homer" and removes them on first start. If one still shows up, delete `/SCRIPTS/TOOLS/LIPONY.lua`,
> `SNTNL.lua` or `GPSHOMER.lua` by hand.

---

## Warnings

One block per project with its thresholds.

<p align="center">
  <img src="img/flightbag-warnings.png" width="480" alt="Warnings page">
</p>

**GPS Homer**

| Row | Notes |
|---|---|
| **Minimum satellites** | How many satellites a valid GPS fix needs. **4-20** (default 6). With fewer there is no "Ready to fly", and arming sets no home. Higher gives a more accurate home but takes a little longer to reach. |
| **Max altitude** | `Off` (default) or **10-500** in steps of 10, in the unit of your altitude sensor. Above this height over home the radio says "Maximum altitude" once, and again only after the model has dropped more than 5 below the limit. With the default ELRS telemetry ratio the altitude arrives only every few seconds, so the warning can come a little late. While above, ALT on the widget turns red. |
| **Max distance** | `Off` (default) or **100-5000** in steps of 100, in m or ft (the radio's units). Farther than this from home the radio says "Maximum distance" once, and again only after the model has come more than 50 closer than the limit. While farther, DIST on the widget turns red. |

**Lipo Nanny**

| Row | Notes |
|---|---|
| **Battery low** | The first warning, default **30 %** remaining (**1-99 %**). |
| **Battery critical** | The second warning, default **20 %** (**1-99 %**). Saving is blocked unless Battery low is above Battery critical. |

A battery profile can override both values (see [Batteries](#batteries)); the profile's values then win.

**Link Sentinel**

| Row | Notes |
|---|---|
| **Link quality low** (Stage 1) | How early the first warning comes, as a margin above the RF mode's sensitivity limit. **10-30 dB** (default 10). Higher warns earlier. |
| **Link quality critical** (Stage 2) | The link quality (RQly) below which the warning turns critical. **30-70 %** (default 42). Higher warns earlier. |

---

## Alerts

The shared rows on top apply to all projects at once, then one block of sound rows per project.

<p align="center">
  <img src="img/flightbag-alerts.png" width="480" alt="Alerts page">
</p>

| Row | Notes |
|---|---|
| **Sounds** | `On` (default) / `Off`. **Off** silences every announcement of every project at once; vibration stays. The sound rows are then greyed out. |
| **Vibration** | `On` / `Off` (default **Off**). When on, the radio buzzes with each warning, independent of the sound. Has no effect on radios without a vibration motor. |
| **Strength** | `Soft` / `Normal` (default) / `Strong`, the pulse length. Greyed out while Vibration is off. |

If the projects were set differently before, a shared row shows **Mixed** until you choose a value.

**Sound rows.** Dive into a row to reach the sound and the **Play** button. A sound is **Off**, **Default** (the
bundled WAV) or any `*.wav` you put into the project's sound folder, picked from a list. A selected file that
later goes missing falls back to the default. **Off** silences only that sound; with vibration on, the buzz still
fires. **Play** plays the selected sound (and, with vibration on, its buzz), so you can check that the file is
found and the volume is up. The sound folders always sit under `/SOUNDS/en/`, whatever language the radio uses.

| Project | Sound folder | Rows |
|---|---|---|
| GPS Homer | `/SOUNDS/en/SCRIPTS/GPSHOMER/` | **Ready to fly**, **Home set**, **GPS lost**, **GPS recovered**, **Max altitude**, **Max distance**. Vibration: two pulses for GPS lost, Max altitude and Max distance, one for every other event. These three warnings also switch a dimmed display back on. |
| Lipo Nanny | `/SOUNDS/en/SCRIPTS/LIPONY/` | **Battery low**, **Battery critical** (at the thresholds of the same name), **Battery not charged** (once, when a pack is already below Battery low as it is picked), **No battery selected** (once, when armed without a chosen pack). Vibration: one pulse for Battery low, Battery not charged and No battery selected, two for Battery critical. |
| Link Sentinel | `/SOUNDS/en/SCRIPTS/SNTNL/` | **Link quality low** (Stage 1), **Link quality critical** (Stage 2), plus three that are `Off` by default: **Link lost** (once when the link is gone for 1.5 s during a flight, not after a disarm; `Default` says "Radio link lost", `telelost.wav` says "Radio link telemetry lost"; without `FM` from the flight controller it also plays when you unplug the battery after landing), **Link connected** (once when the link comes up for a new flight), **Link recovered** (once when the link comes back after it was lost during an armed flight). Vibration: one pulse for Stage 1, two for Stage 2. |

---

## Batteries

Lipo Nanny only. The list shows your battery **profiles**; **[+] Add new** creates one. A profile describes a
*type* of battery; each profile owns one or more physical **packs** that you actually fly and that collect cycles.

<p align="center">
  <img src="img/flightbag-battery.png" width="480" alt="Battery profile">
</p>

| Field | Notes |
|---|---|
| **Name** | Generated as `<Manufacturer> <S>s <Chemistry> <mAh>mAh` (tagged `(auto)`). Editing it switches to your own name (up to 30 characters); the **Reset name** button brings the generated one back, and so does saving an empty name. |
| **Manufacturer** | Free text, up to **10 characters** (used in the generated name). **Required**: the profile won't save while it is empty. |
| **Chemistry** | `LiPo`, `LiPoHV` or `LiIon`. Selects the resting voltage to charge curve. |
| **Capacity** | Nominal capacity in mAh (**10-50000**). The **MDL** key cycles the step size 10 → 100 → 1000. |
| **Cells** | Cell count (S), **1-30**. Must match the model's cell count to be assignable. |
| **Packs** | Opens the Packs page (see below). |
| **Statistics** | Opens the read-only Statistics page (see below). |
| **Battery low** / **Battery critical** | Per-profile override of the [warnings](#warnings) (**1-99 %**). Shows `… % (default)` until you set one. The two are overridden **as a pair**: once you change one, the other is pinned at its current global value too, so later changes on the Warnings page no longer affect this profile. Dialing both back onto the global values clears the pair. Saving is blocked unless Battery low is above Battery critical. |

Buttons: **Back**, **Save**, **Delete** (existing profiles only) and **Reset name** (only while the name is your own).

### Packs

<p align="center">
  <img src="img/flightbag-packs.png" width="480" alt="Packs page">
</p>

Each row is one physical pack: **ID** (`#1`, `#2`, …), **Cycles**, **Wear**, **Bought** and **Delete**. Select a
row and dive in to edit:

- **Cycles**: the cycle count (**0-9999**). The widget counts it up by itself; edit it here for corrections.
- **Wear**: **0-50 %**. Lowers the pack's *effective* capacity, so an aged pack reaches the warnings **earlier**
  without re-tuning the thresholds.
- **Bought**: an optional purchase month (`YYYY-MM`), shown as `-` until set. The wheel steps one month at a
  time, starting at the current month. Only for your information, to track battery age.
- **Delete** (`X`): archives the pack (its history stays in the statistics). The last pack can't be removed
  (delete the whole profile instead), and a profile used by a parallel model keeps at least two packs.

**[+] Add pack** adds another pack to the profile.

### Statistics

<p align="center">
  <img src="img/flightbag-statistics.png" width="480" alt="Statistics page">
</p>

A read-only table, one row per pack, that the widget fills in as you fly:

| Column | Meaning |
|---|---|
| **ID** | The pack label (`#1`, `#2`, …). |
| **Cycles** | The same cycle count as on the Packs page. |
| **Life mAh** | Total consumed mAh over the pack's whole life. |
| **Vmin** | The lowest cell voltage ever seen under load, `-` if never flown. |
| **Last used** | Date of the most recent flight that counted as a cycle (`YYYY-MM-DD`), or `-`. |

**Clear statistics** in the Lipo Nanny popup clears them (together with the cycle counts).

---

## Models

The list shows every configured model; the model loaded on the radio is tagged `[active]`. If it isn't
configured yet, **[+] Add current model** appears in the bottom bar.

<p align="center">
  <img src="img/flightbag-model.png" width="480" alt="Model settings">
</p>

| Field | Notes |
|---|---|
| **Battery** | Only with Lipo Nanny. Cell count and number of assigned profiles, for example `6S, 1 battery`. Opens the battery page (see below). |
| **Show in Wingman** | Only with Flight Wingman. The modules shown, and the model's own page and bar style in brackets (for example `Battery, Link, GPS (Horizon, Zones)`). Opens the module switches and the styles (see below). |
| **SD logs** | `Off`, or the trigger and interval of the model's log function (for example `SF↓, 0.5 s`, with `, disabled` when it is switched off in the model), or `No trigger` for an SD Logs function without a switch. Opens the SD logs page (see below). Only for the active model. |

Buttons: **Back**, **Save** and **Delete** (existing model settings only). **Save** also stores what you changed on the
battery page and in **Show in Wingman**; **SD logs** changes the model right away.

### Battery

<p align="center">
  <img src="img/flightbag-model-battery.png" width="480" alt="Battery page of a model">
</p>

| Field | Notes |
|---|---|
| **Cells** | The model's cell count (S). Only profiles with the same cell count can be assigned. |
| **Parallel packs** | `Yes` if you fly two packs in parallel (shown as `#1+2`), otherwise `No`. Needs at least one assigned profile with **two or more packs**. Switching to `Yes` with single-pack profiles assigned asks to unassign them. At flight time the second pack is always from the same profile as the first. |
| **Batteries** | Opens the list where you tick the profiles that fit this model. Profiles with the wrong cell count (and, in parallel mode, those with fewer than two packs) are greyed out. |
| **Sensors** | `default` or `custom`. Opens the sensor mapping (see below). |

**Back** returns to the model; the changes are stored with the model's **Save**.

### Sensors

<p align="center">
  <img src="img/flightbag-sensors.png" width="480" alt="Sensor mapping">
</p>

Only needed if you don't use ELRS/CRSF. Lipo Nanny reads three telemetry sensors, plus the unit of the capacity
sensor:

| Sensor | Default | Used for |
|---|---|---|
| **Voltage** | `RxBt` | Resting voltage (charge at plug-in) and the pack and cell voltage. |
| **Current** | `Curr` | Live current draw. |
| **Capacity** | `Capa` | Consumed mAh, the main source of the remaining %. |
| **Capacity unit** | `mAh used` | Set to `% remaining` only if your flight controller sends the remaining percent instead of the consumed mAh. |

Pick each sensor from the list of sensors the radio knows; with the model powered and linked, run **Discover new**
on the model's telemetry page first. Sensors can only be edited for the active model. **Reset to CRSF defaults**
(shown only while a custom mapping is set) restores the default names. The mapping is saved with the model.

> **% remaining:** Lipo Nanny converts the percent into consumed mAh with the capacity of the selected battery
> profile. This is only correct if the battery capacity set in the flight controller is **exactly** the profile's
> capacity (for parallel packs: the sum of both).

### Show in Wingman

<p align="center">
  <img src="img/flightbag-show-in-wingman.png" width="480" alt="Show in Wingman">
</p>

Switches **Battery**, **Link** and **GPS** on or off for this model (default all on). A switched-off column stays
empty in Flight Wingman, is left out of the ready check and frees its space for the others. Switching it off also
stops that project's announcements on this model.

**Page style** and **Bar style** pick the look for this model: `Global` (default) uses the choice under **Display**,
which applies to every model set to `Global`; any other value applies to this model only (for example `Horizon` for
one model while the others keep `Compass`). **Reset settings** keeps a model's own styles, **Erase everything** sets
every model back to `Global`.

### SD logs

<p align="center">
  <img src="img/flightbag-sd-logs.png" width="480" alt="SD logs page">
</p>

EdgeTX writes telemetry to the SD card (`/LOGS/`) only while the model has the special function **SD Logs**. This
page sets it up in the active model, so every flight can be viewed later on a computer (for example with EdgeTX
Wingman Viewer).

| Field | Notes |
|---|---|
| **Log** | `Armed` (one log file per flight, while the arm switch is on) or `Always on` (logs from power-on to power-off). |
| **Arm switch** | Only with `Armed`. The switch position that arms the model, or any defined logical switch. A switch set in EdgeTX that the list does not offer (for example an inverted switch or a flight mode) heads the list, so Enter keeps it. While the model has no switch set, Flight Wingman's stored FC modes preselect the position that arms the model, if exactly one does; it is written only with **Set up** or **Apply**. |
| **Interval** | Time between two log lines, 0.1 to 5.0 s, default 0.5 s (about 4 MB per hour of flying). A longer interval set by hand in the model stays until you change it. |

**Set up** adds the function to a free special function slot, **Apply** changes an existing one, **Remove** deletes
it. Unlike the model's **Save**, these change the model on the radio right away; EdgeTX stores it after a few
seconds. Any SD Logs function in the model counts, also one set up by hand. If it is switched off in the model's
special functions, the row ends in `disabled` and **Apply** switches it on again. An SD Logs function without a
switch never logs; the page shows `No trigger in the model`, and **Apply** gives that function the chosen arm switch
or `Always on` instead of adding a second one. **Set up** only takes an unused slot.

Lipo Nanny, Link Sentinel and GPS Homer add their warnings to the log as telemetry sensors (`LNst`, `LNpk`,
`LSst`, `GHst`). EdgeTX only adds a new sensor while **Discover new sensors** runs on the model's telemetry page. As
long as one is missing, this page shows `Log sensors: 2 of 4 found` (counting the installed projects that are
switched on for the model and new enough to write log sensors), and Flight Wingman shows the same line on its
preflight page. Open **Model > Telemetry**, press **Discover new sensors** while Flight Wingman (or the project's
widget) runs with a linked model, then stop the search.

---

## Last flights

GPS Homer only. The last GPS position the radio received before the telemetry ended, for the last three flights.
After a normal landing this is usually the landing spot. After a crash or a lost link it is only the last known
spot, so the model can be further away.

<p align="center">
  <img src="img/flightbag-flights.png" width="480" alt="Last flights page">
</p>

Each entry shows the date and time the telemetry ended, the model name and the coordinates under `LAST POSITION`,
plus a **QR code**: scan it with a phone and the map app opens on that spot. The wheel steps through the flights (older / newer). **Clear last flights** in the GPS Homer popup
empties the list.

---

## Display

What the widgets show, and the language of Flight Bag. The shared rows on top apply to several projects at once, then the Flight Wingman block.

<p align="center">
  <img src="img/flightbag-display.png" width="480" alt="Display page">
</p>

| Row | Notes |
|---|---|
| **Flight time** | The small value beside the battery percentage in flight, in Flight Wingman and in the Lipo Nanny widget: `EdgeTX Timer 1` (default, the model's Timer 1, shown as **TIMER**; nothing while Timer 1 is off) or `Remaining Timer` (Lipo Nanny's estimate of the remaining flight time, shown as **TIME LEFT**, `calc..` for the first 30 s of flying). If the two projects were set differently before, the row shows **Mixed** until you choose a value. |
| **Language** | The language of Flight Bag: `English` (default) or `Deutsch`. It applies to every page of Flight Bag and is stored in every installed project. The widgets and the announcements stay English. If the projects differ (for example after one was installed again), the row shows **Mixed** and Flight Bag is English until you choose again. |

**Flight Wingman**

| Row | Notes |
|---|---|
| **Mascot** | The character on the waiting page, `Quad` (default) or `Scout`; `Model image` shows the model's own image from the EdgeTX model settings instead (the Quad if the model has none). |
| **Page style** | The look of the flight page for every model set to `Global` (a model can have its own under **Models → Show in Wingman**): `Compass` (default), `Horizon` (large artificial horizon from the flight controller's pitch and roll) or `Tiles` (three large tiles for a quick glance, also on the preflight page: battery, home arrow and range fill up and turn yellow or red). The horizon follows the model smoothly only with **Telem Ratio** 1:4 or faster in the ExpressLRS Lua script (with `Std` it moves only every few seconds). |
| **Bar style** | For every model set to `Global` (a model can have its own under **Models → Show in Wingman**): how the battery, link and LQ bars (with `Tiles`: the fill of the tiles) look on the flight and preflight pages: `Solid` (default, one bar with marks at the thresholds), `Segments` (20 blocks, empty blocks in a warning range tinted yellow or red) or `Zones` (a thinner bar with a strip below it showing the warning ranges and a pointer at the current value). |
| **Switch page** | `On` (default): on the waiting page, pick `Switches` in the menu with the elevator and hold the aileron stick right for a second to see every switch of the radio with its channel, the flight modes it switches on in Betaflight or INAV (read from the flight controller at each connection and kept per model) and the special functions on each position; hold it left to go back. `Off` hides the page and skips the reading. |
| **Channel page** | `On` (default): `Channels` in the waiting page menu shows the output of every channel with mixes. `Off` hides it. |
| **Pack suggestion** | `On` (default): with two or more packs the waiting page suggests the pack that rested longest (for parallel models a pair), and already with one pack `Packs` in its menu lists all packs of the model by rest, cycles and last flight. `Off` hides both. |

The preflight page, which only `Tiles` changes:

| <img src="img/widget-preflight.png" width="400" alt="Preflight page with Compass or Horizon: battery, GPS and link columns with their values, below a green GO field with the countdown"> | <img src="img/widget-preflight-tiles.png" width="400" alt="Preflight page with tiles: battery, GPS and link filled green, below a green GO field with the countdown"> |
|:---:|:---:|
| `Compass`, `Horizon` | `Tiles` |

The three page styles on the flight page:

| <img src="img/widget-flight.png" width="260" alt="Flight page with compass: battery column on the left, compass with the home arrow in the middle, link column on the right"> | <img src="img/widget-flight-horizon.png" width="260" alt="Flight page with horizon: a large artificial horizon in the middle between the battery and the link column"> | <img src="img/widget-flight-tiles.png" width="260" alt="Flight page with tiles: battery at 63 %, an arrow pointing home, RANGELIMIT at 32 %"> |
|:---:|:---:|:---:|
| `Compass` | `Horizon` | `Tiles` |

The two mascots on the waiting page:

| `Quad` | `Scout` |
|---|---|
| <img src="img/mascot-quad.png" width="300" alt="Quad: a green mini quadcopter with big eyes on its camera and a radio antenna"> | <img src="img/mascot-scout.png" width="300" alt="Scout: a green rounded robot head with big eyes, ears and a radio antenna"> |

The three bar styles on the flight page, battery on the left and link on the right:

| Bar style | Flight page |
|---|---|
| `Solid` | <img src="img/bar-style-solid.png" width="400" alt="Solid bars: one bar each, red and yellow marks at the battery thresholds, a yellow mark on the link bar"> |
| `Segments` | <img src="img/bar-style-segments.png" width="400" alt="Segment bars: 20 blocks each, the empty blocks in the link's warning range tinted yellow"> |
| `Zones` | <img src="img/bar-style-zones.png" width="400" alt="Zone bars: thinner bars with a red and yellow strip below the battery bar, a yellow strip below the link bar and a pointer at each value"> |

---

## Units

Flight Bag has no unit setting: units follow the radio (**SYS → Radio setup → Units**). Metric shows m, km and
km/h, imperial ft, mi and mph. Altitude, speed and vertical speed are shown as their sensors deliver them, so with
imperial also set the units of the altitude, speed and `VSpd` sensors on the radio (ft, mph, ft/s); distances are
converted.
