# Rev5 forward swing and telemetry

Program Strike-Urbana-rev5.bit.

## Calibrate and play

1. Select a match with SW0 OFF, press C, position using joystick X, press C,
   aim using joystick X, then press C.
2. Hold still with C and Z released for the HOLD STILL Z UP prompt.
3. At C PUSH FORWARD, hold C while stationary, make one gentle forward push
   toward the pins without a backswing, then release C when RELEASE C appears.
   This learns an axis and its sign. Return to your starting pose and hold still.
4. At HOLD Z AND SWING, hold Z, perform a forward swing, and release Z while
   RELEASE Z NOW is displayed. A backswing before the forward stroke is allowed.
5. After a rejected release, release Z fully and grip again. C in the swing stage
   repeats direction calibration. Direction is retained between throws and is
   cleared by reset or a controller disconnect.

Power is a gameplay value from 0 to 60. It combines the peak and short accumulated
forward acceleration after qualification. Spin is left/right hook, based on a
four-frame trailing lateral average. These are acceleration-based gesture features.
They do not measure physical ball speed or wrist rotation.

A grip is limited to three seconds. A forward stroke needs three qualifying frames
and signed accumulated forward motion. Release is accepted for nine frames after the
last qualifying surge, provided accumulated motion is still forward. Integration
overflow, stale packets, and disconnects invalidate the throw.

## Record your controller

SW0 ON selects telemetry on the existing board USB-UART TX and also enables the
existing HEX debug mode. Select the match before enabling SW0. Joystick and C/Z
controls still work with SW0 ON.

Close PuTTY, Vitis Terminal, or any other program using the serial port.
Open Windows PowerShell and run:

    powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\aryan\ECE385Final\capture_swing.ps1 -ListPorts

Then record, substituting your FPGA's actual port:

    powershell -NoProfile -ExecutionPolicy Bypass -File C:\Users\aryan\ECE385Final\capture_swing.ps1 -Port COM4 -Seconds 180 -Label tuning

The script saves a timestamped swing-*.csv beside itself and prints the path.
It needs no Python packages. If exactly one port exists, -Port can be omitted.
COM4 was the only enumerated port during development; its identity needs hardware confirmation.

Record three stationary Z releases, three backward-only releases, three gentle
forward throws, three stronger forward throws, and then left/right sweeps.
Wait for the swing prompt before each trial. For accepted shots, advance the
result and set the next shot normally. Include direction calibration in the log.
Send the CSV and describe the grip, any rejected forward throws, any accepted
backward-only releases, and whether left/right hooks feel reversed.

## CSV fields

Raw X/Y/Z are decimal ten-bit ADC counts. forward_accel is the signed, filtered,
gravity-subtracted count on the learned forward axis. forward_velocity is a bounded
sum of those counts per game tick, not a velocity in meters per second.
forward_axis 0/1/2 means X/Y/Z; forward_negative 1 reverses its sign.
spin 0/3/4 means straight/left/right; strength is 0 through 3.
phase 0 is resting calibration, 1 is forward calibration, 2 is ready,
3 is backswing, 4 is waiting for forward qualification, 5 is release eligible,
6 is expired, and 7 is release C to finish learning.
stage is the game FSM state. z/c/z_armed/shot_ok/ready/valid are Boolean.
Telemetry uses 115200 baud, 8N1, 60 snapshots per second. A row is sixteen
four-digit hex words on the wire; the supplied logger converts them to decimal CSV.

## Verification

The source and targeted testbenches compile in xvlog.
Independent arithmetic reference checks cover quiet grip, balanced backward motion
and braking, backward-then-forward motion, power ordering, recent spin, release expiry,
integration saturation invalidation, and grip timeout.
XSim cannot execute its snapshot because the installed bundled GCC fails before
simulation starts. Physical gesture classification and axis mapping require testing
with the actual controller. This is AI-assisted RTL and must be attributed.
