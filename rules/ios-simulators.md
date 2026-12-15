## iOS Simulator devices for automated tests: simslim

`simslim` turns off the background services of one Simulator device that a test does not use
(Siri, Spotlight, iCloud, widgets, and others). A slim iOS 27 device uses about a third of the
memory and of the processes of a stock device. It changes nothing on the Mac.

Apply these rules only when automated work uses a Simulator (a UI test, an end-to-end test, a
script that drives the app). If the project has a script that runs its Simulator tests, use that
script, and follow its own simslim rules.

- **Check for the tool.** Run `command -v simslim`. If it is missing, use plain `xcrun simctl`
  and say nothing about it. Never install it yourself.
- **Slim only a device of the test.** Create a device for the test with `xcrun simctl create`.
  Never slim a device that the user uses by hand, for example the stock "iPhone 18 Pro".
- **A new device.** Run `simslim on <udid> --preserve-boot-state` before its first boot. The
  command boots the device one time and leaves it shut down.
- **A device that the work keeps across runs.** Boot it first, then run
  `simslim verify <udid>` (about 1 s). Run `simslim on <udid>` only if `verify` fails. `on` on a
  device that is off costs a full boot, also when the device is already slim.
- **Use the same options for each command.** Pass the same `--profile <file>`, or the same
  `--except` and `--keep`, to `on` and to `verify`. A project can commit a profile file.
- **Keep what the test uses.** Push through `simctl push` needs `--keep com.apple.apsd`.
  `simslim profiles` lists the categories, and `simslim doctor <udid> --requires <ids>` checks a
  feature.
- **A failed slim never fails the work.** If `simslim on` fails, print a warning and go on with
  the stock device.
- **Runtimes.** The profile stays with the device on iOS 18.5 and later. On an older runtime,
  skip simslim. `simctl erase` and a runtime update make the device stock again; `verify` finds
  that.
- **A test that fails only on a slim device.** Run it again on a stock device first. A slim device
  is faster, and it can show a race in the test: for example, a system prompt that opens after the
  test found its element. Fix the test for such a race. Change the profile only when a service
  that the test needs is off.
