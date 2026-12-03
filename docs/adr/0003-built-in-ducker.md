# 0003 Built-in ducker pass-through

Date: 2026-12-02. Status: accepted. Extends 0002.

## Context
0002 kept one output and an Announcing pin for an outside ducker. On site that still needs a mixer or ducker block
between the music and the amp. The programmer wants to wire music straight through the Announcer instead.

## Decision
- A `Ducker` property: None (default, the 1.3 behaviour), Mono, Stereo, Multi-channel (3 to 16).
- An embedded `mixer` ("Duck"): inputs 1..N are the program, input N+1 is the built-in player; outputs 1..N go
  to Program Out. Lua sets straight-through routing at start.
- Lua ducks the program input gains from the Announcing state (0.4 s attack, 1 s release), not from audio
  detection. The timing then matches the chime lead and tail exactly, and speech pauses never release the duck.
- Control names (`input.N.gain`, `input.N.output.M.gain/mute`, `output.N.gain/mute`) are the same ones Vivo~Dereverb
  drives on its embedded mixers.

## Consequences
- Audio passes only as the script last left the mixer. A faulted script can leave the program ducked until restart.
- With a Named player the message is not in this block's signal path; only the ducking applies.
- Not yet tested on a Core.
