# Private GPS and automatic calibration

Your own GPS hosts tell your vehicles where they are. The vehicle uses them to measure its own position settings, and as a backup when the lodestone fails.

## Build the hosts

You need **four or more** computers, each with an **Ender Modem**. Ordinary computers are enough.

- Spread them 50 blocks or more apart.
- Put at least one of them 4 blocks or more higher or lower than the others.
- Keep them loaded.
- A fifth host is worth it: the vehicle can then find and ignore one host with wrong coordinates.

On each computer type:

```
wget run https://raw.githubusercontent.com/StarTraveler24/military-program/main/MCNet_Vehicle_OS/install_gps_host.lua
```

1. On the first host press Enter to make a GPS code. On the others type that code.
2. Type the coordinates of the **computer**, not the modem (F3, "Targeted Block").

![GPS host](images/gps_host.png)

Hosts measure the distance to each other. A wrong coordinate shows in red. Continue when every host says **Network ready**.

## Calibrate the vehicle

Do setup steps 1 to 4 first. Then choose **4** in setup step 5, or **A** in `vehicle_calibration`.

1. Park on **level** ground, clear for 25 blocks all around. A vehicle that cannot turn on the spot needs 40 blocks, and asks first.
2. Type the GPS code. If a lodestone compass is fitted, also type the lodestone's Y if asked.
3. Start the engine and answer `y`. It drives a few blocks, then turns both ways in small steps. This takes about 2 minutes. **Any key stops it.**
4. Check the result and save. Nothing changes before you save.

![Result](images/auto_calibration.png)

| Measured | Not measured |
|---|---|
| Modem position | Wheel to relay pairs (step 3 does this) |
| Navigation Table position and lodestone X and Z, if a lodestone compass is fitted | Lodestone Y |
| Table height above the ground | Optical Sensor positions (step 6) |
| Steering that is reversed on all wheels | Steering reversed on one wheel (step 4) |

Then run step 7 for speed and braking. It works with the private GPS too.

The table height assumes the last setting, or the down sensors, are right to within half a block.

**Not certain** in the result means that the vehicle slid while turning. Compare the table or modem position with the real vehicle before saving.

## While driving

- The lodestone is used first and the GPS when it fails. With no compass, the GPS is used alone.
- If both work but differ by more than 3 blocks, the vehicle shows an alarm. The lodestone was moved, or a host is wrong.
- With a GPS code set, public GPS hosts are ignored. To go back, type `none` as the code in step 5.

## How private it is

- Beacons are encrypted and signed. Without the code nobody can read where your hosts are or send false positions, and recorded beacons are rejected.
- The vehicle only listens to the GPS. It does still transmit to headquarters.
- Others can see *that* something is transmitting, and can measure the distance to a transmitting host.
- Anyone who can open a host or the vehicle's computer can read the code. Lock them in.
- Use a GPS code of its own, not a vehicle's pairing code.
