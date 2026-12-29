# Zone Alert — native iPhone app

A small SwiftUI + CoreBluetooth app that connects to a standard Bluetooth heart-rate
strap (e.g. **Polar H9**, service `0x180D`) and **alerts you when you drop below your
target training zone — in the background, with the screen locked**.

This is the thing a web app *can't* do on iPhone: it keeps reading your strap while you
work/do other things, and fires a notification (sound + banner) the moment your heart
rate falls out of zone.

## Today
**Today** is the workout sheet. Tap a day or use the date picker to move between weeks.
Change the workout name, set count, rep goal, target load and cardio minutes right on
the page. Use the arrows to reorder, the info icon for the exercise guide, or add a
built-in or custom exercise below the list. Changes apply to the date. Tap **Repeat**
to copy the current targets to that weekday in future weeks. Logged sessions are kept.

Each set has its own weight in pounds and rep counter. Tap **+** once per rep, or
tap the number to use the target. Tap the circle to finish the set. Checking a row at
zero logs its target. Correct a checked row in place, or uncheck it to keep the
values as a draft. **Clear set** removes an unchecked draft. Exercises with logged
sets or partial reps are protected from removal until their rows are cleared.
If today's first set is logged manually the guide treats the warm-up as complete.

**Start workout** offers a timed warm-up and guidance one set at a time. Targets and
completed sets remain editable on that screen. Rest defaults to 90 seconds. Partial
rep counts and weights survive a switch between exercises or closing the guide.
**Progress** lets you correct strength rows and saved cardio sessions where they
appear. Strength changes save immediately. Cardio edits have inline Save and Cancel
controls. The strength log is local and outside the cardio backup and Apple Health.

### Wednesday home workout

Wednesday defaults to **Home glutes** every week. Existing logs, changes and weekly overrides are preserved.
**Start intervals** gives five seconds to get ready, then follows getfitbyivana’s
[16:16 workout](https://www.youtube.com/watch?v=Ca0vcRmKToc) with 13 minutes of movement and 1:50 of rests
and side changes. Spoken cues can be muted. The timer works offline, logs each completed
set and pauses when you leave. Edit the saved seconds in Today. The 3 bridge rows run back to back.
**Play video** streams the creator’s matching beeps-only edition. **YouTube** opens the supplied original.
Watching alone doesn’t mark any sets complete. Use the checks to log what you did.
Choose **Preset → Home glutes** on another day to swap an untouched session.
If you change the order, duration or set count, the regular workout guide follows those edits.

Week one of the gym program uses one set per exercise. Repeat a week as needed. Starting in week two,
the plan adds sets except on light days and for hip abduction. After week four the
training load stays at week four while menus cycle. Suggested cardio starts at 15
minutes and rises by five minutes per week up to 30. Cardio opened from Today lets
you choose equipment before setting the timer goal. Confirm your own profile in
**Settings** before relying on estimates. Use **Tests → Walk Test** for guided
pace checks or **Tests → Advanced** for the other assessments.

**Meals & groceries** includes a four-week example menu with portions and a shopping
checklist. Change portions and ingredients for your needs. Hide it in the week menu
to focus on training.

## Cardio dashboard
**All zones** shows the original five color bars, the current zone and time spent
in each zone. **Zone 2** shows the current uninterrupted stretch alongside total
time in that zone this workout. Pausing, leaving Zone 2 or losing fresh heart-rate
data resets Active. Total retains the existing short-gap interpolation. These bars
use the standard percentage-of-maximum zones, even when an alert is customized.
The scrolling heart-rate graph is still available below the dashboard.

A Polar-style live dashboard shows:
- **Heart rate**, **live HR-zone graph**, and **time-in-zone** breakdown — from the strap.
- **Distance** and **Pace** — from the iPhone's GPS (a chest strap has no GPS).
- **Calories (estimates)** — gross figure from heart rate (Keytel 2005, uses age/sex/weight),
  an active figure with estimated resting expenditure (Mifflin–St Jeor, needs height) subtracted,
  and on the treadmill a second estimate from speed, incline, weight and time (ACSM equations)
  shown side by side. The Progress tab checks the estimates against your logged weight trend.
- **Duration** — workout timer with Start/Pause/Reset.

Set your age, sex, weight and target zone in **Settings (gear icon)**.

## Walk Test
Open **Tests → Walk Test** and optionally connect a Bluetooth heart-rate strap. Tap **Begin walk**.
Set the treadmill yourself, then tap **Start 5 minutes** for each step. Walk at 2.0 mph
on the flat to warm up, then at 2.5 mph at 0%, 1%, 2% and 3% incline. Finish at
2.0 mph on the flat. Allow extra time for setup and check-ins. The app pauses the timer
when you leave it. It never operates the treadmill.

In each final minute, say the sentence on screen. At the end, choose how it felt and
rate effort from 1 to 10. A few words at a time or an effort of 5 or more leads directly
to the cool-down. Use **Too hard? Cool down** sooner if needed. Stop the treadmill
if you feel unwell. **End** discards the walk. Turn on voice in Settings for spoken cues.

The first middle step with a full sentence, quicker breathing and effort 3–4 is a
starting suggestion. Repeat on three separate days to see whether one setting felt
comfortable each day. The test keeps up to three daily results locally, separate from
workouts. If a strap supplies readings in at least 30 distinct seconds of the final
minute, the report includes their average (one reading per second). The talk check
estimates conversational effort only. It cannot determine FatMax or change zone alerts.

## How it works
- `bluetooth-central` background mode + CoreBluetooth **state restoration** keep the BLE
  connection alive while backgrounded and across relaunches.
- When BPM drops below your target zone's lower bound, it posts a **local notification**
  (re-fires every ~25 s while you stay below). Zones use the % of Max HR method (`220 − age`).

## Build it for free (no Mac, no $99 Apple fee)

The Swift is compiled **free in the cloud** by GitHub Actions, then **signed + installed
free** on your phone with AltStore using your ordinary Apple ID.

### 1. Get the `.ipa` (cloud build)
- Every push to `main` that touches `ios/` runs the **“Build iOS app (.ipa)”** workflow
  (`.github/workflows/ios-build.yml`). You can also run it manually from the **Actions** tab.
- Open the finished run → **Artifacts** → download **`ZoneAlert-unsigned-ipa`** and unzip
  it to get `ZoneAlert-unsigned.ipa`.

### 2. Install with AltStore (free Apple ID, auto-refreshes every 7 days)
1. Install **AltServer** on a Mac or **Windows PC**: <https://altstore.io>
2. Plug your iPhone in once; in AltServer choose **Install AltStore** to your device
   (sign in with your free Apple ID).
3. On the iPhone, open **AltStore → My Apps → ➕ → ZoneAlert-unsigned.ipa**.
4. AltStore signs it with your Apple ID and installs it. It **auto-re-signs every 7 days**
   while AltServer is reachable on the same Wi-Fi, so it keeps working.
   - Free Apple ID limits: 3 sideloaded apps, 7-day signing (AltStore renews automatically).

> Prefer a one-shot install? **Sideloadly** (<https://sideloadly.io>) installs the same
> `.ipa` with a free Apple ID, but you refresh manually every 7 days.

### One-tap updates over Wi-Fi (AltStore Source) ⭐
Every push to `main` auto-builds a new `.ipa`, publishes it to the repo's rolling
**`latest`** GitHub Release, and updates an AltStore **source feed**. Add the source once
and future updates are a single tap in AltStore — no cable:

1. In **AltStore** on your iPhone → **Browse** tab → **+** (top-left) → paste:
   `https://github.com/Pimpcats/zone-2-calculator/releases/download/latest/apps.json`
2. Open **Zone Alert** from that source and install it (replaces a Sideloadly copy as long
   as you use the **same Apple ID**; otherwise delete the old copy first).
3. After that, whenever a new build ships, AltStore shows an **Update** button — tap it.
   (Your PC running AltServer must be reachable on Wi-Fi for the 7-day re-sign, as usual.)

### Alternative paths
- **Have a Mac?** Run `xcodegen generate` in `ios/`, open `ZoneAlert.xcodeproj`, set your
  free Apple ID team, and run on your device (7-day signing).
- **Willing to pay $99/yr?** The same project can ship to **TestFlight** (tap-to-install,
  no PC, no 7-day refresh) — ask and a TestFlight CI workflow can be added.

## First-run on the phone
1. Open **Zone Alert**, allow **Bluetooth** and **Notifications** when asked.
2. Set your **age** and **target zone**.
3. Wake your Polar H9 (moisten the electrodes, strap on), tap **Connect strap**.
4. Lock your phone and go — you'll get a sound/banner alert whenever you fall below zone.
   Tap **Test alert** first to confirm notifications come through.

*Training aid, not a medical device.*


### Private TestFlight releases

Main iOS changes run the signed TestFlight workflow. Keep marketing version 1.1.14 fixed for
this testing cycle. Build numbers use the signing workflow run and attempt. When changing
marketing versions update the signing workflow and the distributor version together.
The separate **Distribute TestFlight beta** workflow checks successful main uploads after
signing and every 30 minutes. It only targets the private Zone Alert Beta group. It leaves
an existing review intact and waits to request the next one. Approval is controlled by Apple.
If review is rejected, inspect the feedback in App Store Connect and address it in a new build.
For an immediate recheck, run the distribution workflow on main. It does not re-upload a binary.
See the last workflow step for live results. Local distribution tests use Node 22 or later
and run with `node --test .github/testflight/distribute.test.mjs`.
