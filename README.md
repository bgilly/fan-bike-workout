# Fan Bike Workout

An iPhone app that runs one interval workout on any fan bike that shows RPM. Warm up, ride as fast as you can hold for 4 minutes, pedal easy, repeat 1 to 4 times. With a Bluetooth heart rate monitor, it shows whether you are getting fitter.

[Get it free on the App Store](https://apps.apple.com/us/app/fan-bike-workout/id6845366673)

<img src="docs/1-hard.png" width="220" alt="A hard interval"> <img src="docs/2-home.png" width="220" alt="Choosing a workout"> <img src="docs/4-progress.png" width="220" alt="Progress over time">

## Build it

You need Xcode (last built with 27.2) and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```
xcodegen
open EchoBike.xcodeproj
```

Pick an iPhone simulator and run. After you add or remove a file, or change `project.yml`, run `xcodegen` again.

### On your own iPhone

1. Copy `Config/Local.example.xcconfig` to `Config/Local.xcconfig`.
2. Put in your Apple team ID and a bundle ID of your own.
3. Run `xcodegen` again, then run the app on your phone.

This builds the app without iCloud copies, because iCloud needs a paid Apple developer account. It installs next to the App Store version and does not share its rides.

## Test it

```
swift test --package-path EchoCore
```

The tests in `EchoBikeUITests` ride the app in a simulator. The ones that save to Apple Health need iOS 26.5 or another version whose simulator answers the Health permission question.

## Where things are

- `EchoCore/`: the workout, the ride clock and every reading, with tests. No screens.
- `EchoBike/`: the app. `HeartRate.swift` is the Bluetooth code, `RideSession.swift` runs a ride, and `RideViews.swift` draws it.
- `Config/`: the app's identity and signing.

## Send a change

Open a pull request that says what it changes and how you tested it. For anything that touches a bike or a monitor, name the model you tried it on. Read [AGENTS.md](AGENTS.md) first: it lists the choices the app is built around.

By sending a pull request, you agree that Wawwo may use your change in the app, including the App Store version, under any terms.

## License

The code is shared under the PolyForm Noncommercial License 1.0.0, in [LICENSE.md](LICENSE.md). You can use it, change it and share it for anything noncommercial. You can't sell it or use it to make money.

The name Fan Bike Workout and the app icon aren't covered by that license.
