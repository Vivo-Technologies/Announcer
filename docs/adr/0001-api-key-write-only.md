# 0001: The voice service API key is write-only

- Date: 2026-12-02   Status: accepted

## Context
The Setup page showed the API key in a plain text box. The key was saved with the design (.qsys), in plain text in `settings.json` on the Core, and copied back into the visible box at every start. The Q-SYS plugin SDK has no masked or password text style (Text styles: Normal / Meter / NoBackground, plus IsReadOnly). Google keys need billing, so a leaked key can cost money. Staff will use the plugin from a UCI.

## Decision
Typing a key stores it and clears the box at once. A read-only Key State line shows "Key set (ends ...1234)", and a Clear Key button removes it. The key lives only in a Lua global and in `settings.json` on the Core. It is never written back to a control, never printed, and never shown in Status: all Status and print text passes through a masking function. The Google key moves from the URL query string to the `X-Goog-Api-Key` header. The Azure region is accepted only if it matches `^[a-z0-9]+$`.

## Rejected options
- Masked box kept in the design: the SDK has no masking.
- Keeping the key in the design so a new Core has it: anyone with the .qsys can read it.
- Encrypting `settings.json` with Crypto: the cipher key would have to be in the plugin source, so it only hides the key.

## Consequences
A new Core, or a Core whose media is wiped, needs the key typed again on site. Type the key live (Emulate also writes `settings.json`, to a local folder that may sync to OneDrive). A key typed in Designer offline still lands in the .qsys, so the README says to type it live. A design saved by 1.2 still carries the key in its APIKey control. On start, 1.3 moves it into `settings.json` and clears the control on the running Core. The design file keeps the key until someone clears the box in Designer offline and saves, because a run-time change does not alter the design file. The README says this, and the plugin logs it.
