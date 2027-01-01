# Aim from the phone or an Omni2 chair joystick

The Xbox Adaptive Controller (XAC) takes each side’s primary stick from its own USB port. When both ports are occupied, the secondary stick from the left port can disappear. The optional Wi-Fi relay copies phone right-stick movement to the chair Pico, which supplies the Xbox right stick. See [Microsoft’s XAC input specification, pages 15–16](https://assets.xboxservices.com/assets/b8/05/b8055a56-827c-48f8-b8ec-2c7aa66ef069.pdf).

## Which board goes where?

| Board | XAC port | What it does |
| --- | --- | --- |
| [Phone Pico W](https://github.com/kortorder/simplecontroller-pico-wifi-bridge) | Left | Receives app inputs over Wi-Fi, sends left stick, buttons and triggers to Xbox, and forwards right-stick motion to the chair Pico. |
| [Chair Pico W](https://github.com/kortorder/omni2-pico-xbox-joystick) | Right | Receives the Omni2’s Bluetooth Mouse 2 motion and the phone’s Wi-Fi right-stick motion. Supplies the right stick to Xbox. |

Use one RP2040 Pico W or WH for each side and a micro-USB data cable for each. Check the XAC rear DC supply and power requirements in the board guides. The chair can also operate independently with the ordinary Bluetooth-only firmware. Both boards need the optional relay firmware to share the right stick. This setup uses the XAC USB firmware. The experimental Zen XInput mode is separate.

## Two different addresses can change

Your phone connects only to the **phone Pico**, on port **42736**. The phone Pico sends right-stick movement to the **chair Pico**, on port **42737**. Keep both boards on the same trusted 2.4 GHz home network. The phone needs access to that network. Guest network isolation, VPN filtering or disabled local broadcast or multicast can prevent discovery. Keep both ports off the public internet.

1. **Let the two boards find each other.** Build [chair firmware 0.1.7](https://github.com/kortorder/omni2-pico-xbox-joystick) with `-DOMNI_PHONE_RELAY=ON`, `-DOMNI_CHAIR_DISCOVERY=ON` and its private Wi-Fi configuration. In the [phone Pico build](https://github.com/kortorder/simplecontroller-pico-wifi-bridge/blob/main/bridge/firmware/README.md), set `--chair-mac` to the **chair Pico’s Wi-Fi MAC address**. Keep the board identifiers, Wi-Fi details and configured firmware private. For fixed-address builds, set `--chair-relay-address` and reserve that address on the router.
2. **Let an iPhone find its phone Pico.** Use [phone firmware 0.25.1](https://github.com/kortorder/simplecontroller-pico-wifi-bridge#connect-an-iphone) with `--app-discovery`. On iPhone 1.0.18 go to **Bridge → Bridge settings → SCX2**, port **42736**. Turn on **Find my Pico automatically**. Enter the **phone Pico’s Wi-Fi MAC address** in **Phone Pico Wi-Fi ID** and tap **Save and connect**. Allow Local Network access. Use the identifier from your router or the 12 hexadecimal characters after `SCX2-` in that board’s Bonjour service name.
3. **For manual setup or Android**, enter the current **phone Pico IPv4 address** and **42736**. Turn off automatic discovery on iPhone to see the address field. If you already have a working fixed address, you can keep it. Board-to-board discovery works independently of the app’s address setting.

The [full setup, test steps and relay protocol](https://github.com/kortorder/simplecontroller-pico-wifi-bridge/blob/main/docs/CHAIR_RIGHT_STICK_RELAY.md) live with the firmware. Use that project for the latest board builds.

## Test both sources

1. Park the chair and select **Bluetooth → Mouse 2**. Open Xbox Accessories’ controller test. Connect the app while both sticks are at rest.
2. Keep the chair joystick centered. Move the phone’s right stick in four directions. The Xbox right stick should follow. Release or tap **Center**.
3. Keep the phone stick centered. Gently move the chair joystick in each direction. Release after each move and verify a return to center.
4. Try phone aim again. A nonzero phone movement takes priority. Centering the phone hands control back to the current chair movement. If a phone stick is set to stay where you left it, use **Center** to hand control back.
5. Test **Stop** on the phone with the chair at rest. Stop clears phone actions. The chair and physical switches remain independent.

## If phone aim stops moving

- **No phone buttons work.** Check the phone Pico’s power, connection settings and Wi-Fi first. If needed, disconnect the app and run the [bridge discovery helper](https://github.com/kortorder/simplecontroller-pico-wifi-bridge/blob/main/bridge/tools/discover.py) from the phone bridge project.
- **A works, the chair moves the camera, but phone aim does nothing.** The app can confirm the phone Pico’s own USB transfer even when the chair connection has failed. Check the two relay builds, the chair Pico’s Wi-Fi identifier or fixed address, and local network access between the boards. Center the phone stick and let go briefly before moving it again.
- **Chair motion does nothing.** Center the phone stick, then check the Mouse 2 connection. Unwanted nudge actions can be set to **Off** with the chair project’s Mac editor.

A lost radio link can take time to clear. The phone Pico’s input timeout is one second and the chair’s relay timeout is 250 ms. If the stop message is lost, the two timeouts can add to about 1.25 seconds plus device and USB processing. Always verify release and centering on your own equipment.
