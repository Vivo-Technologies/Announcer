# Vivo~Announcer 0.4.1.0

> Working on this project? Read [HANDOFF.md](HANDOFF.md) first.

A Q-SYS plugin for text-to-speech announcements. You type a message, pick a voice and press **Announce**. The plugin sends the text to a TTS engine, saves the audio in `media/Audio/Announce/` on the Core and plays it on an Audio Player.

## Properties

| Property | Choices | Default |
|---|---|---|
| Voice Engine | Natural Voice (On Core), Word Library (On Core), Piper (Local Server), Azure Speech, Google Cloud TTS, Amazon Polly | **Natural Voice**: free, offline, nothing installed on site |
| Audio Player | Built-in (embedded 1-track player wired to the **Audio Output** pin), Named Component | Built-in |
| Max Message Length | 50 to 2000 characters | 500 |
| Cached Messages | 2 to 200 | 50 |
| Debug Print | Yes / No | No |

Every message is cached by engine, voice, rate and text. A repeated message plays at once, even if the TTS engine is offline.

## Natural Voice (On Core): free, offline, nothing on site (default)

Hybrid unit selection over a corpus read by the Kokoro neural voice. The Core picks, for each word, the recording that fits its spot and joins best, so most of an announcement plays as long natural stretches. Build the library with `unitvoice/build_unitvoice.py` (or `unitvoice/run_mac.sh` on a Mac). Then upload `voice.wav` and `index.json` to `Audio/WordLib/<name>/` on the Core. See HANDOFF.md for details.

## Word Library (On Core): older, choppier

Words are recorded once at the office with Piper and packed into two files that live on the Core. The plugin joins the words of each message into one WAV and plays it. It sounds natural word by word but a little choppy overall, like a train-station announcement.

- **Numbers, times and symbols** are read as words: `10:30am`, `3rd`, `1,250`, `50%`, `3.75`, `&`.
- **Words not in the library** are spelled out letter by letter, and Status names them. Add them with `--extra` and rebuild.
- **Rate** changes the pauses between words, not the speed of each word.

**Build a library** (office PC, Python with `piper-tts wordfreq numpy`):

```
python wordlib\generate_wordlib.py --model voices\en_US-lessac-medium.onnx --name lessac --label "Lessac (US, female)" --words 6000 --out wordlib\out [--extra site_words.txt] [--rate 48000]
```

**Put it on the Core:** in Core Manager > Files > Audio, make the folders `WordLib\lessac` and upload `words.wav` and `index.json` there. Press **Rescan Libraries** in the plugin (or redeploy). One library becomes one Voice; add more voices by uploading more folders.

## Engine setup (on the Setup page)

| Engine | What you need | Cost |
|---|---|---|
| Word Library | Nothing: upload the library files once | Free |
| Piper | A PC, NUC or Pi on the control network running `piper-server\install.ps1` (Windows). Set **Piper Server IP** and **Port** (5050). | Free |
| Azure Speech | Speech resource **Key** and **Region** (for example `eastus`) | Free tier, then pay per character |
| Google Cloud TTS | An **API key** restricted to the Text-to-Speech API | Free tier, then pay per character |
| Amazon Polly | IAM **Access Key ID** and **Secret Key** with `polly:SynthesizeSpeech`, plus a **Region** | Pay per character. The Core clock must be right (NTP), because requests are signed with the time |

Cloud engines need the Core to reach the internet over HTTPS (DNS and a gateway on the Core's LAN).

## Piper server (Windows)

1. Install Python 3.9+ from python.org and tick "Add to PATH".
2. In an elevated PowerShell, from `piper-server\`, run `powershell -ExecutionPolicy Bypass -File .\install.ps1`.
3. The script installs to `C:\VivoAnnouncer`, downloads 6 voices, opens TCP 5050, starts at boot as a scheduled task, and writes `test.wav`.

More voices: browse https://huggingface.co/rhasspy/piper-voices and re-run with `-Voices en_US-lessac-medium,en_US-kristin-medium,...`. Then press **Refresh Voices** in the plugin.

On Linux or a Raspberry Pi:
- Run `python3 -m venv venv && venv/bin/pip install piper-tts numpy`.
- Copy `announce_server.py` and a `voices/` folder holding `.onnx` + `.onnx.json` pairs.
- Run it with `venv/bin/python announce_server.py`, or start it from a systemd unit.

## Files

- `Announcer.qplug`: the plugin
- `tests\Announcer_test.lua` (Piper + Built-in) and `tests\Announcer_named_test.lua` (Polly + Named): offline tests. Run with `py <qsys-kit>\tools\run_test.py tests\Announcer_test.lua tests\Announcer_named_test.lua`
- `piper-server\announce_server.py`, `piper-server\install.ps1`: the free local TTS server
