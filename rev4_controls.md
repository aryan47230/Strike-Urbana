# Rev4 swing controls

1. Select the match mode, then press C.
2. Use joystick X to position the ball and press C.
3. Use joystick X to aim and press C.
4. Hold the Nunchuk still with Z released until HOLD Z AND SWING appears.
5. Hold Z, swing, then release Z during the follow-through to throw.

The calibration needs 16 stable gameplay samples, approximately 0.27 seconds.
The estimator updates at the display frame rate, independently of the 5 Hz HEX display.
Power is a 0-60 gameplay value derived from the filtered acceleration peak across all axes.
Sideways acceleration chooses left/right hook with three strength bands.
Hold the controller upright, with joystick up and cable down; X-negative means left hook.
This mapping is a heuristic and requires physical controller testing for direction and sensitivity.
A quiet release, a swing older than about 0.3 seconds, or a grip longer than 3 seconds does not launch.
Release Z and grip again to retry. A disconnect cancels the grip and restarts calibration.
The physical spin selection stage is bypassed. The CPU still generates its own shots.
HEX diagnostics retain raw decimal accelerometer counts and the existing 5 Hz display update.

## Verification

Xvlog compiled the new estimator, reader, game integration, renderer, and swing testbench.
The independent arithmetic reference passed noise rejection, monotonic power, hook signs and
strength bands, quiet-release expiry, grip timeout, and extreme-count saturation checks.
XSim could not run its snapshot because its bundled GCC failed before simulation execution.
Use sim/nunchuk_swing_tb.sv to run the RTL integration tests after the local simulator is repaired.
The initial hardware sensitivity and axis direction remain to be checked on the actual Nunchuk.

AI-assisted RTL and testbench work must be attributed under the course policy.
