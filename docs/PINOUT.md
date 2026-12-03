# Strike-Urbana pinout

Copied from the existing XDC. Preserve the currently wired signals.

| Signal | Package pin | Existing connection |
|---|---|---|
| Clk | N15 | 100 MHz oscillator |
| reset_rtl_0 | J2 | Board reset/button 0 |
| bowl_button[0] | J1 | Button 1 |
| bowl_button[1] | G2 | Button 2 |
| bowl_button[2] | H2 | Button 3 |
| accel_debug | G1 | Switch 0 |
| nunchuk_sda | H14 | Pmod A S3, blue wire |
| nunchuk_scl | H13 | Pmod A S2, yellow wire |
| spkl | B13 | Analog audio left |
| spkr | B14 | Analog audio right |
| uart_rtl_0_rxd | B16 | USB UART receive |
| uart_rtl_0_txd | A16 | USB UART transmit |

Power uses the existing 3.3 V/GND connection. Confirm the adapter's external pull-up
presence and resistance physically. The I2C logic drives low and releases for high.
Full HDMI, USB and HEX assignments remain in the baseline master XDC. Audio uses
LVCMOS33; onboard controls preserve their existing LVCMOS25 constraints.
