# 0002: One output; chime and Announce Now share the single player

- Date: 2026-12-02   Status: accepted

## Context
Pierce wants a chime before messages, a ducking pin, schedule extras and an Announce Now box. Zones were considered.

## Decision
- Keep one Audio Output and one player track. Zoning is done by the design's own mixer or router.
- The chime plays as a separate file just before the message, timed by its known length. It is either a built-in 2/3/4-tone chime generated on the Core in small chunks, or a WAV uploaded to the Announcements folder. Chime is on or off per message, with a global default.
- `Announcing` is an output pin, true from just before the chime until just after the message, for ducking.
- Announce Now keeps one reusable one-off clip, never a bank slot.
- Schedules go from 5 to 10, with a shared skip-dates list, a Plays (1-3) setting and a TEST button on each.

## Rejected options
- Per-message zone pins and multiple player tracks: more Core load and complexity, and nobody needs them yet.
- Baking the chime into each message WAV: doubles storage, and changing the chime would mean remaking every message.
- Saving one-offs into the bank: they would fill the 50 slots.

## Consequences
Only one sound plays at a time. Chime-then-message sequencing relies on clip-length timing, since the player's `playing` flag never reads true on the home Core.
