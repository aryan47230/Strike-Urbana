# Rev10 notes

## Fixes and features
- **CPU Hard no longer hangs in THINK.** A headless dry run could finish (`ph_done`) with physics substeps still queued, and the THINK loop waited for `steps_left == 0` forever. Queued steps are now dropped when a run finishes. All 9 candidates take about 146k clocks (~6 ms). The THINK pause for every level is now 40 frames (~0.7 s); it was 75. Regression: `sim/cpu_think_tb.sv`.
- **Texture mapping.** The lane and approach sample a 64×256 wood-grain bitmap (`assets/wood_texture.mem`) at (board accumulator U, row world Y), so the texture is perspective-correct. Far rows use a flat colour to avoid aliasing.
- **Bowler.** A shaded, rounded humanoid (4 poses, 16 levels, `assets/make_bowler_sprite.py`) is drawn as a texture-mapped perspective billboard with an anti-aliased translucent edge. The setup camera moved from 144 in to 192 in behind the foul line, so the whole body is in view.
- **UI.** STRIKE, SPARE, GUTTER, SPLIT and the other result banners now use 4× gradient lettering with a drop shadow on a translucent ribbon that wipes open. The scoreboard is a score card: navy header, gold tab for the bowler who is up, white frame boxes, and a highlighted current frame. The menu title and GAME OVER also use the 4× layer.

## Resources (routed, xc7s50)
| | rev9 | rev10 | Change |
|---|---|---|---|
| Slice LUTs | 28,715 (88.1%) | 28,372 (87.0%) | −343 |
| Slice registers | 22,156 | 22,136 | −20 |
| BRAM tiles | 51 | 51 | 0, now including the 192 Kbit of new textures |
| DSP48 | 21 | 25 | +4 (multipliers moved out of LUTs) |
| Setup WNS | +1.614 ns | +0.854 ns | timing still met |

How the savings were made, with no gameplay change:
- **Effect ROM packed** (`assets/pack_audio.py`). The clips sit back to back in 32K + 14K ROMs instead of four padded 16K slots: 12 RAMB36 instead of 16. `sim/audio_equiv_tb.sv` shows 0 PWM and 0 sample mismatches against rev9.
- **HUD.** The 2× and 4× text layers share one glyph-ROM port. All frames rendered pixel-identical before and after.
- **Synthesis strategy.** `AreaOptimized_high` with `opt_design -directive ExploreArea`.

Reports are in `reports/` (`baseline_rev9_*` and `rev10_*`).
