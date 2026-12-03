# Strike-Urbana audio assets

The game samples are excerpts from user-supplied MP3s. They were resampled to 12 kHz mono, edited for playback as unsigned 8-bit PCM, and stored together in `bowling_audio.mem`. The FPGA reads the PCM from block ROM and plays it through the Urbana board's PWM audio output.

| Cue | Source | Source start | Stored duration |
| --- | --- | ---: | ---: |
| Roll | [025442 rolling wood ball field recording, Freesound Community on Pixabay](https://pixabay.com/sound-effects/film-special-effects-025442-rolling-wood-ball-field-recording-with-tascam-dr-70d-amp-rode-ntg4-79403/) | 30.190 s | 1.280 s |
| Strike | [Bowling Strike, SieuAmThanh on Freesound, via Pixabay](https://pixabay.com/sound-effects/film-special-effects-bowling-strike-40456/) | 0.165 s | 0.960 s |
| Pin hit | [Single bowling pin knock, Rvgerxini on Freesound, via Pixabay](https://pixabay.com/sound-effects/film-special-effects-single-bowling-pin-knock-97302/) | 3.588 s | 0.700 s |
| Gutter | [Error / Mistake Sound Effect, Lesiakower on Pixabay](https://pixabay.com/sound-effects/film-special-effects-error-mistake-sound-effect-incorrect-answer-437420/) | 0 s | 0.960 s |

Source pages identify the [Pixabay Content License](https://pixabay.com/service/license-summary/). The rolling loop uses an additional 15 ms for its crossfade.

- Background music: "Wave of Summer" from Bensound (user-supplied bensound-waveofsummer.mp3). Rev3 packs a 12.288-second crossfaded mono excerpt into BRAM at 8 kHz. Retain the license and copy its exact artist/credit wording into the report before distributing the build.
