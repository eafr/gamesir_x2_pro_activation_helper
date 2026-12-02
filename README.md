# Activate GameSir X2 Pro on Linux

This project documents a way to activate GameSir/V-Touch from a Linux PC over
wireless ADB. I created it to solve an issue with my GameSir X2 Pro: the
temporary **Wireless debugging** code expired while I was pairing manually, and
GameSir kept asking me to choose an activation method.

The PC tool I found for this process was designed for Windows. Instead of
depending on it, this script uses Android's standard `adb` tools on Linux to
run the activator installed on the phone by GameSir. That let me activate the
controller and use it again. I'm sharing it in case it helps someone with the
same issue.

> **Status:** The wireless PC workflow is the method verified on my device.
> Android app attempts did not activate the controller and have been removed
> from this project.

## What the script does

`activar-gamesir-wifi.sh`:

1. Starts ADB on the PC and asks for the phone's two `IP:port` endpoints.
2. Uses ADB's mDNS service list to identify the pairing and connection ports,
   then tries to connect.
3. If the phone is not already connected and a temporary code is entered, pairs
   the PC with `adb pair` and then connects with `adb connect`.
4. Checks that GameSir installed its script on the phone and runs it:

   ```sh
   sh /sdcard/Android/data/com.xiaoji.xtouch.google/files/xiaoji.bash pc pc 1.2.3
   ```

5. Checks the GameSir log for the success message
   `xiaoji server start success`.

The temporary code is entered in the terminal and is not shown on screen. The
script does not install an APK or require root access.

## Requirements

- A Linux PC with Bash and `adb` (Android SDK Platform-Tools) installed.
- The phone and PC on the same Wi-Fi network, with **Wireless debugging**
  enabled on Android.
- The GameSir/V-Touch app installed on the phone.
- The controller connected to the phone during activation.

If `adb` is missing or not in `PATH`, the scripts stop and report that Android
SDK Platform-Tools is required. They do not install it automatically.

## Usage

1. On the phone, open **Developer options → Wireless debugging**. For a first
   pairing, also open **Pair device with pairing code** and keep the current
   code visible.
2. From the project folder, run:

   ```sh
   bash activar-gamesir-wifi.sh
   ```

3. Enter the phone's two `IP:port` values in either order:
   - The **pairing port** appears on the screen with the temporary code.
   - The **connection port** appears on the main Wireless debugging screen,
     next to the IP address.
   - Both must use the same IP and different ports. Android may change the
     ports, so use the values currently shown on the phone.
4. Enter the temporary code when prompted. If the PC is already paired, leave
   the field blank and press Enter.
5. Wait for the success message, then test the controller in GameSir.

The script identifies the ports and accepts them in either order. If pairing
fails, reopen the pairing screen to get a current code and port. Do not publish
or share the temporary code.

## Windows (experimental)

`activar-gamesir-wifi.ps1` is a PowerShell port of the ADB workflow. It requires
Windows PowerShell 5.1 or later and `adb` available in `PATH`. From PowerShell
in the project folder, run:

```powershell
.\activar-gamesir-wifi.ps1
```

It first tries to connect using an existing pairing and only asks for the
temporary code if it needs to pair the PC.

This script has **not been tested on Windows** because I do not have a Windows
PC. If you want to try it, you are welcome to tinker with it, test it, and
contribute fixes. It is not presented as a verified Windows version.

## Scope and notes

- Tested with a **Motorola Edge 30 Pro running Android 14** and a **GameSir X2
  Pro**, using the ADB workflow from Linux.
- The PowerShell port is experimental and has not been tested on Windows.
- I cannot guarantee it will work with every phone model, Android version, or
  network. Some Wi-Fi networks block mDNS discovery or isolate connected
  devices.
- ADB authorizes this PC to debug the phone. Use a trusted PC and network, and
  turn off Wireless debugging when you no longer need it.
- If you restart the phone, run the script again to start the GameSir service.

This method solved my synchronization issue. I hope it helps someone else too.
