# Rules for changing this app

For people and coding agents. The README covers building and testing.

## The workout

- An 8-minute warm-up (35 rising to 50 RPM over 3 minutes, then 5 minutes at 50), 1 to 4 hard intervals of 4 minutes, 3 easy minutes at 35 RPM between them, and a 3-minute cool-down at 35 RPM.
- 50 is the steady pace. The person can set it from 30 to 70. Easy riding is 15 slower.
- Hard intervals have no RPM target. The person rides the fastest pace they can hold, and sees what they held last time.
- One number at a time: RPM only, never a range.

## During a ride

- No questions. The one entry is the RPM held, on the cool-down screen, and it can be left alone.
- No voice and no sound, and never touch the audio session: people play their own music or podcast.
- Each part of the workout fills the screen with its own color, readable at arm's length.

## Elsewhere

- No goals, streaks or badges. No account, no ads, no tracking, no data sent to anyone.
- People without a heart rate monitor see no heart rate at all, not blanks. The same should be true of anything a bike could send.
- The app says so when rides are not being copied to iCloud. It never fails silently.

## Data

- Heart rate, and every number worked out from it, never goes to iCloud. Apple's guideline 5.1.3 does not allow it. `RideFile.withoutHeartRate` is what gets copied.
- When you add a field to `Ride`, add it to `RideFile` too, or a new phone loses it. Older files must still open.
- `Readings.swift` defines the tracked numbers. Changing a definition breaks everyone's trend. Raw samples are kept with each ride so numbers can be worked out again.
- The SwiftData store must keep `cloudKitDatabase: .none`, or the app crashes at launch.
- Never call Apple Health on the main thread. A slow Health service froze the screen at the end of a ride.

## Simulator shortcuts

- Sample screens: `-demo YES -screen <home|start|ride|pause|done|progress|rides|detail|live|sources|mark>`, with `-program hard-1` to `hard-4`, `-elapsed <seconds>` and `-demoDays <days>`.
- A real ride in minutes: `-setupDone YES -bpm <number> -skipTo <seconds>`.
- `-cloudTestFolder <name>` uses a folder in place of iCloud.

## Connecting to a bike

Not built yet. The app does not talk to the bike today.

- Many bikes send RPM through the standard Bluetooth Fitness Machine Service (0x1826), in Indoor Bike Data (0x2AD2).
- An Assault AirBike Elite scanned by its owner in 2022 did not list that service. It listed Wahoo's own: `A026EE01`, `A026EE03` and `A026EE07`, all ending `-0A7D-4AB3-97FA-F1500F9FEB8B` ([scan](https://forums.trainerday.com/t/connecting-to-assault-airbike-elite/6833)). Other Assault models may differ, so scan yours first.
- The app QZ connects to some Assault bikes, but its license is GPL. Do not copy its code here.
