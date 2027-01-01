# Installation

Needs no admin rights and no server changes. Do the [hardware setup](HARDWARE_SETUP.md) first.

## Vehicle

1. Leave the engine **off**.
2. On the tank's Advanced Computer, type:

   ```
   wget run https://raw.githubusercontent.com/StarTraveler24/military-program/main/MCNet_Vehicle_OS/install_vehicle.lua
   ```

3. Follow the setup. It asks before you need to start the engine.
4. Write down the pairing code. Vehicle OS starts when setup ends.

## Headquarters

1. Place an Advanced Computer with an Ender Modem. An Advanced Monitor is optional.
2. Type:

   ```
   wget run https://raw.githubusercontent.com/StarTraveler24/military-program/main/MCNet_Vehicle_OS/install_vehicle_command.lua
   ```

3. Open **Fleet**, choose **Add vehicle** and type the pairing code.
4. Open **Missions** and choose **Set home** while the tank is parked at base.

Repeat step 3 for each vehicle. The base must stay loaded: if the headquarters computer unloads, vehicles pause.

## Scout turtle (optional)

Use an Advanced Turtle with a Geo Scanner on one side and an Ender Modem on the other. Type:

```
wget run https://raw.githubusercontent.com/StarTraveler24/military-program/main/MCNet_Vehicle_OS/install_scout.lua
```

Add its pairing code at headquarters, then choose **Survey an area**. Stay near it, because turtles stop in unloaded chunks.

## Private GPS (optional)

Gives the tank automatic calibration and a backup position. See [Private GPS](PRIVATE_GPS.md).

## If downloads are blocked

1. Open the computer's screen.
2. Drag the right file from the `offline` folder onto the game window: `offline_vehicle.lua`, `offline_vehicle_command.lua`, `offline_scout.lua` or `offline_gps_host.lua`.
3. Type its name without `.lua`, for example `offline_vehicle`.

## First drive

Do this in an open, flat place.

1. At headquarters open **Drive** and choose **Take control**.
2. Tap W. The tank should creep forward and stop when you let go.
3. Test the emergency stop with Space, then clear it.
4. Hold Ctrl+T on the tank's computer, type `vehicle_calibration` and run step 7. It measures speed and braking.
5. Type `reboot`, then try a waypoint about 30 blocks away.

## Changing or updating

- Change one setup step: hold Ctrl+T on the tank, type `vehicle_calibration`, pick the step.
- Update: run the same install command again.
- Remove: `delete /mcnet`, then `delete startup.lua`.
