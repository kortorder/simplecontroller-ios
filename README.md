# Simple Controller for iPhone

Build a controller around the movements you find comfortable. Put buttons within reach, move and jump with one finger, or steer and brake without lifting. Start in **Practice** on your iPhone. You can build and test a layout without a console, receiver or account.

**iPhone source version 1.0.19 (build 58)** · iOS 17 or later. The [US App Store listing](https://apps.apple.com/us/app/simple-controller/id6834564165) shows the version Apple currently offers. The source here may be newer.

[Beginner video • 3:30](https://github.com/kortorder/simplecontroller-ios/raw/refs/heads/main/videos/Simple-Controller-Beginner-Guide.mp4) · [30-second preview](https://github.com/kortorder/simplecontroller-ios/raw/refs/heads/main/videos/Simple-Controller-App-Store-Preview.mp4) · [Setup FAQ](FAQ.txt) · [Downloads](https://github.com/kortorder/simplecontroller-ios/releases) · [Android app](https://github.com/kortorder/simplecontroller-android)

## Try a controller in a minute

1. Open **Profiles → Game starters**. Choose **Shooter** to aim and fire, **Racing** to steer and accelerate, **Sports** to pass and shoot, or **Open World** to switch between walking and driving. Each selection makes an editable copy. Every starter has a **Menus** page with a D-pad, A, B, Menu and View.
2. In **Practice**, touch a button and lift. Try a stick, then tap **Center** to bring it back. **Stop** releases all phone actions, including holds, repeating buttons and macros. Physical switches and the chair joystick work independently.
3. Tap **Edit**. Drag controls to your comfortable side of the screen. Hold a control to change its size, name, actions or behavior. Use **Add** for a new control. Tap **Done** in the control editor and **Save** on the controller. **Cancel** restores the last saved layout.
4. Try your controls in the game’s input test before playing. Games assign different actions to the same buttons. You can change each assignment without moving the button.

The first launch includes an illustrated guide. Reopen it from **Bridge → Support → Learn** or **Tools → All controls → Support**. The **PC** and **Console** tabs explain connections. [More practice profiles](profiles/README.md) are available to import.

## Choose a connection

| Where you play | What to use | What to enter on the iPhone |
| --- | --- | --- |
| Windows | [Free receiver](https://github.com/kortorder/simplecontroller-ios/raw/refs/heads/main/PC-Receiver.zip) and the virtual controller driver | **Windows PC • free receiver**, computer IPv4 address and port **42734** |
| Mac | [Same free receiver](https://github.com/kortorder/simplecontroller-ios/raw/refs/heads/main/PC-Receiver.zip) for keyboard and mouse games | **Mac • keyboard and mouse**, computer IPv4 address and port **42734** |
| Xbox | [Phone Pico W bridge](https://github.com/kortorder/simplecontroller-pico-wifi-bridge) and Xbox Adaptive Controller | **SCX2**, phone Pico on port **42736** |
| Xbox with a Permobil Omni2 joystick | Add the [chair Pico W](https://github.com/kortorder/omni2-pico-xbox-joystick) in the right USB port | Same phone Pico settings. The two Picos communicate separately. |

Open **Bridge → Bridge settings**, select the protocol, enter the address and port, and tap **Save and connect**. Allow Local Network access. Keep devices on the same trusted home network. Guest Wi-Fi or a VPN can block them. The computer can use Ethernet on that network.

### Windows and Mac

Extract the entire **PC-Receiver.zip** on the gaming computer. Follow the [receiver setup guide](receiver/README.md) and leave the receiver window open. It shows the IPv4 address and port to type into your phone. Both routes work without a Pico or console hardware.

- **Windows** uses a virtual Xbox gamepad, keyboard and mouse. It supports analog sticks and trigger pressure. Use 64-bit Intel/AMD Windows and 64-bit Python 3.10 or later. Follow the guide for the archived ViGEmBus 1.22.0 driver. Run **Setup-Windows-Receiver.bat** once and **Start-Windows-Receiver.bat** when playing. Windows ARM is unsupported.
- **Mac** uses macOS 13 or later and Python 3.10 or later. Run **Start-Mac-Receiver.command** and follow the guide’s Accessibility permission steps. The left stick sends WASD, the right stick moves the mouse, LT right-clicks and RT left-clicks. Use **Configure-Mac-Receiver.command** to change assignments. Games must accept keyboard and mouse input. This route has no native virtual gamepad, analog steering or partial trigger pressure.
- Neither route sends the Xbox logo or Share button. Test your game’s bindings and release behavior. A lost connection expires iPhone inputs at the receiver after 500 ms.

### Xbox and an optional chair joystick

Use a **Raspberry Pi Pico W or Pico WH with the RP2040 chip**, a micro-USB data cable and an Xbox Adaptive Controller (XAC) with a compatible rear DC supply for the side USB ports. A blank Pico needs its own firmware. Follow the [phone Pico setup guide](https://github.com/kortorder/simplecontroller-pico-wifi-bridge) to configure the board privately for 2.4 GHz Wi-Fi. Keep the configured firmware and network details private.

1. Plug the programmed phone Pico into the XAC’s **left** USB port. On iPhone choose **SCX2** and port **42736**. For manual setup, enter the **phone Pico’s current IPv4 address**. Use the bridge guide’s discovery helper or your router’s device list to find it.
2. For ordinary triggers, choose **LT and RT output → USB buttons (full press)**. In Xbox Accessories assign **X1 → Left Trigger** and **X2 → Right Trigger** in an editable XAC profile. Save and activate its slot. Check whether other switches already use X1 or X2. The mapping applies to them too.
3. Test a button, movement, each trigger, both triggers together and **Stop** in Xbox Accessories. Any positive trigger pressure sends a full press in USB buttons mode. Practice still displays the saved pressure. Choose **Off** if you do not need triggers.
4. For an Omni2, use a **second** board with the [chair firmware](https://github.com/kortorder/omni2-pico-xbox-joystick) in the XAC’s **right** USB port. Pair it with the parked chair’s **Bluetooth → Mouse 2**. The Mac nudge editor can turn unwanted shortcuts off.

With both side ports occupied, install the optional [shared right-stick firmware on both boards](docs/CHAIR_RIGHT_STICK_RELAY.md) to aim from either device. A phone drag takes priority. Center the phone stick to return control to the chair. If A and the left stick work but the phone camera does not, check this second connection.

**Other hardware.** Partial trigger pressure through an XAC requires the additional [analog circuit](https://github.com/kortorder/simplecontroller-pico-wifi-bridge/blob/main/docs/ANALOG_TRIGGER_HARDWARE.md). **USB adjustable (Cronus Zen)** requires separate XInput firmware. [Zen and Controller Assist](https://github.com/kortorder/simplecontroller-pico-wifi-bridge/blob/main/docs/CRONUS_ZEN.md) are experimental and still need hardware verification. The XAC firmware cannot plug directly into a PS5 or Sony Access controller. Read the [PlayStation section of the FAQ](FAQ.txt) before buying hardware.

## If the bridge address changes

**Manual setup.** Check that the phone Pico has power and is on your home Wi-Fi. Open **Bridge → Bridge settings**, update its Wi-Fi address and tap **Save and connect**. A router address reservation can keep the address stable. A computer receiver uses the address printed by that computer.

**Automatic discovery** can follow your phone Pico when the router gives it a new address. Use [phone bridge 0.25.1 built with `--app-discovery`](https://github.com/kortorder/simplecontroller-pico-wifi-bridge#connect-an-iphone).

1. Find the **phone Pico’s Wi-Fi MAC address** in your router’s device list. This is the board plugged into the left port. On a Mac, the 12 characters after `SCX2-` in its Bonjour service name also identify that board.
2. On iPhone, go to **Bridge → Bridge settings**. Select **SCX2**, enter port **42736** and turn on **Find my Pico automatically**.
3. Enter that address in **Phone Pico Wi-Fi ID**. You can use 12 hexadecimal characters or six pairs separated by colons or hyphens. Tap **Save and connect**. You can leave the IPv4 address out.

If discovery fails, allow local multicast and direct communication between devices or turn off automatic discovery to enter the current IPv4 address manually. The optional [chair discovery](docs/CHAIR_RIGHT_STICK_RELAY.md) is a separate setup between the two Picos.

**Reconnecting.** Changing profiles or pages, opening settings and tapping **Stop** clear earlier actions and prepare the bridge again. Lift your finger and touch again after connection. Leaving the app releases inputs. Reopening it can reconnect to the saved destination, even after five minutes. A connection always starts with controls released. **Disconnect** pauses retries for this visit. Select **Practice on this iPhone** to stay offline across launches.

## Set up one-finger controls

Tap **Edit**, then hold a button or stick to change it. These are examples you can add to any suitable layout. The game decides what each action does.

### Tap, lock or repeat

- **Tap to toggle** holds an ordinary button on the first tap and releases it on the next. This works well for a stick click you want to keep pressed.
- **Tap to repeat → Triple tap** lets one or two taps work normally. Three quick taps start repeat. Choose **Double tap** if you want it to start sooner. Lift within 250 ms each time and start the next tap within 300 ms. Tap once to stop.
- To get both repeat and a steady hold on the same button, enable **Hold to toggle** alongside **Tap to repeat**. For example, choose **1000 ms** for the hold and **100 ms** for the repeat interval. A one-second hold locks a steady press. A triple tap repeats 10 times a second. One tap stops either mode.
- Use **Toggle Auto-Tap** if a single tap should start repeating. This is a separate option.

### Aim and fire

Turn on **Button Aim**. Under **Aim movement settings**, select **Right stick**. For the examples below, select **When touched**, enable **Custom payload** and type the command shown.

| What you want | Payload | How to use it |
| --- | --- | --- |
| Aim | `LT:1.0` | Touch to aim and drag to move the camera. |
| Aim with repeated shots | `LT:1.0,RT:1.0(R100)(U50)` | Hold aim and tap RT for 50 ms every 100 ms. |
| Aim with continuous fire | `LT:1.0,RT:1.0` | Keep both triggers down while dragging. |
| Aim with Focus | `LT:1.0,X360LS,X360RS` | Enable **Hold to keep aiming**. Hold to lock aim and click both sticks. |
| Aim with a scope | `LT:1.0,X360RS(D200)(U200)` | Enable **Hold to keep aiming**. Hold to lock and click RS after a short delay. |

With **Hold to keep aiming** off and no other hold mode selected, lift to release. With it on, aiming starts on touch for these LT controls. Hold to lock and start the remaining actions, then lift to use another button. Drag the locked pad to adjust aim. With the Focus or scope examples, one tap toggles Focus while aim stays locked. Double-tap without dragging to exit.

For a standalone **Focus** button, name an ordinary button **Focus**, assign only `X360LS,X360RS` and turn on **Tap to toggle**. Each tap clicks both sticks together for 150 ms. Lift, then tap another button such as Y. Tap Focus again to send the exit click. The indicator shows the last request. The game can end Focus independently.

If tiny drags do too little, raise **Bridge → Bridge settings → Aim start boost** a little. Lower it if the camera jumps. The setting runs from 0% (off) to 20% for LT aim pads and right-stick aim rings. It saves immediately for this profile on this phone. A normal stick and steering keep their own sensitivity.

**Touch Aim** uses contact measurements that vary by device. You can tune each stage’s sensitivity and entry time. If two comfortable touches give the same reading, use separate buttons or a floating ring. A ring can combine movement, fine aim and extra actions at different distances. **Finish** can require a direct tap.

### Drive, steer and brake on one pad

Create a new button, enable **Button Aim** and choose **Aim movement settings → Aim output → Left stick**. Tap **Use Drive + Brake**. This replaces that button’s action, so keep any separate pedals you still use.

- Touch to accelerate. Slide left or right to steer while accelerating.
- Slide up to brake and steer left, or down to brake and steer right. Move sideways again to accelerate. Lift to release.
- Choose **Double-tap for nitro** and assign the input your game uses. Tap twice in the same spot. You can keep the second touch down to steer.
- For a separate steering pad, use **Stick movement → Up/down for steering** or **Reverse left/right** under Aim movement settings.

### Move, run and jump with Stick+

Edit a stick, choose **Stick+** and try **Apply forward example**. Up to halfway, moving the stick just moves. Above halfway it adds a left-stick click. Beyond 95% it replaces that click with A. Adjust the directions, thresholds and actions to match your game. **Repeat Stick+ buttons** can repeat an assigned button without turning on global Turbo.

For a one-shot action such as `X360A(U100)`, turn on **Deliberate edge reactivation**. Move inward before triggering the edge again. You can also put `AUTO_CENTER_TOGGLE`, `AUTO_CENTER_ON` or `AUTO_CENTER_OFF` alone in a stage.

**Edit → Add → Auto-center toggle** creates a button that switches sticks and stick-style aim pads between returning to center and staying where you left them. Turning it on clears retained movement. The override lasts across pages and Stop until a profile reload. **Center** brings the sticks back without changing the setting.

### Timed combinations

**Macro Mode** runs the whole sequence after one tap. Each command defaults to **200 ms**. Try `X360A(U100),X360A(D500)(U100),X360B(D800)(U100)`. It taps A immediately, A again at 500 ms, then B at 800 ms. **D** measures time from the initial activation. **U** sets how long each press lasts. Equal delays start together. Leave gaps between separate presses of the same button.

Holding the button or tapping it again during the run does not restart it. **Stop**, interruptions and page changes cancel it. Ordinary controls can use U with early release on lift. `LT:0.5(HRD200)` asks for a half press continuing for 200 ms after release. USB buttons mode still sends full pressure.

## Fit the screen to your reach

Drag controls to the edges in Edit. Rounded corners and the camera cutout can hide part of a control. The compact top menu stays fixed while open. Tap **Hide** to turn it into a movable circle with three lines. Tap the circle to restore the menu.

Drag the actions toolbar by its **four-way arrow**. Tap **… → Vertical toolbar** to stack the buttons, choose an edge or reset positions. The **minus** button hides the toolbar behind a movable sliders circle. Tap the circle to bring it back. Both menus can be hidden independently. Positions are remembered separately in portrait and landscape. Moving a toolbar releases phone actions and preserves the layout.

**Camera** controls Camera Follow in Practice and computer modes. **Tools → All controls** includes camera strength, profiles, pages, Support and connection status.

## Backups and compatibility

Choose **Profiles → Export all profiles** to back up your iPhone before changing devices. Keep that file private. Each iPhone profile supports up to 128 controls.

### Bring over an Android controller

1. On Android, open **All controls → Profiles**. Hold the profile name and choose **Export to file**, or use **Export all profiles** to include your saved presets. Save the JSON file to a place you can reach in Files on your iPhone.
2. On iPhone, open **Profiles → Import Android profiles**. Choose the file and check the preview. The preview shows how many profiles, controls and presets will be added and lists any settings that can only stay in the original.
3. Confirm the import. Select the new copy and try it in **Practice**. Importing leaves your existing profiles and active selection in place. Review button sizes, steering and aim sensitivity before connecting.

To try it without an Android device, save the [One-finger demo JSON](https://github.com/kortorder/simplecontroller-android/releases/download/v0.25.0-preview11/One-finger-demo.simplecontroller-profile.json) in Files and start at step 2. On Walk, try a quick tap, hold to lock, or tap three times to repeat. Tap once to stop. On Drive, touch Drive + Brake, move sideways to steer, then move vertically to brake and steer. Double-tap for the assigned nitro input.

Build 58 reads Android profile format 18 from Android build 33. It supports immediate or delayed Hold Toggle, tap toggles, double and triple tap repeat, aim locking, centering before a pickup, steering transforms, nitro, live auto-center, Stick+ rearm distance and compatible saved presets. Aim start boost is stored for each imported copy on this phone. Android touch calibration stays with the original device.

**Sending edits back** — Open the **…** menu beside an imported profile and choose **Export Android copy with edits**. Review the result before sharing it. You can also export the preserved original unchanged. Older Android templates have fewer options. Keep a native backup for iPhone-only settings. Some new settings require iPhone library format 30. Android build 33 reads native iPhone backups through format 29, so use the Android export for those transfers.

## Build on a Mac

1. Clone this repository or extract the [source ZIP](https://github.com/kortorder/simplecontroller-ios/archive/refs/heads/main.zip). Open `SimpleController.xcodeproj` in Xcode.
2. Select the **SimpleController** scheme and an iPhone simulator. Run to try Practice without signing.
3. To run on a physical iPhone, choose the phone as your destination, choose your Apple team under **Signing & Capabilities** and use a bundle identifier available to that team. A separately signed build can have its own data, so export your profiles first.

The project includes its local Swift package. Run `swift test --package-path Packages/ControllerCore` for package tests and `bash scripts/check.sh` for app-model checks.

[Support](docs/SUPPORT.md) · [Privacy](docs/PRIVACY.md) · [Report a problem](https://github.com/kortorder/simplecontroller-ios/issues)
