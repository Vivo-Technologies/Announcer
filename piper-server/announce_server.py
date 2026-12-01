"""Vivo Announcer - Piper text-to-speech server for the Q-SYS Vivo~Announcer plugin.

Free, offline neural TTS. Runs on any always-on PC / NUC / Raspberry Pi on the control network.

  GET  /health          -> {"ok": true, "voices": N}
  GET  /voices          -> [{"id": "en_US-lessac-medium", "label": "Lessac (US, medium)"}, ...]
  POST /tts             {"text": "...", "voice": "en_US-lessac-medium", "rate": 100}
                        -> audio/wav, 48 kHz 16-bit mono (what the Q-SYS Audio Player wants)

Voices are the *.onnx + *.onnx.json pairs in the voices folder (install.ps1 downloads them).

    python announce_server.py [--port 5050] [--voices <folder>] [--bind 0.0.0.0]

Version 0.1.0.0  Vivo Technologies
"""
import argparse
import io
import json
import os
import re
import sys
import threading
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

import numpy as np

__version__ = "0.1.0.0"
OUT_RATE = 48000
MAX_TEXT = 2000
PEAK_DBFS = -3.0
REGION = {"US": "US", "GB": "UK", "AU": "AU", "IE": "IE", "MX": "MX", "ES": "ES"}


def label_for(voice_id):
    """en_US-lessac-medium -> 'Lessac (US, medium)'"""
    m = re.match(r"^([a-z]{2})_([A-Z]{2})-(.+)-(x_low|low|medium|high)$", voice_id)
    if not m:
        return voice_id
    lang, country, name, quality = m.groups()
    where = REGION.get(country, country)
    if lang != "en":
        where = lang + "-" + where
    return "%s (%s, %s)" % (name.replace("_", " ").title(), where, quality.replace("_", " "))


def resample(samples, src_rate, dst_rate=OUT_RATE):
    """int16 mono numpy array -> int16 at dst_rate (linear interpolation; fine for speech)"""
    if src_rate == dst_rate or len(samples) == 0:
        return samples
    n_out = int(round(len(samples) * dst_rate / src_rate))
    x_old = np.arange(len(samples), dtype=np.float64)
    x_new = np.linspace(0, len(samples) - 1, n_out)
    out = np.interp(x_new, x_old, samples.astype(np.float64))
    return np.clip(np.round(out), -32768, 32767).astype(np.int16)


def to_wav(samples, rate):
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(samples.tobytes())
    return buf.getvalue()


def set_peak(samples, peak_dbfs=PEAK_DBFS):
    """scale so the loudest sample sits at peak_dbfs (Piper output peaks at full scale = clipping risk)"""
    if len(samples) == 0:
        return samples
    peak = float(np.abs(samples.astype(np.int32)).max())
    if peak == 0:
        return samples
    target = 32767.0 * (10 ** (peak_dbfs / 20.0))
    return np.clip(np.round(samples.astype(np.float64) * (target / peak)), -32768, 32767).astype(np.int16)


def add_padding(samples, rate, lead=0.15, tail=0.35):
    """a little silence front and back so amps / paging do not clip the first word"""
    return np.concatenate([np.zeros(int(lead * rate), np.int16), samples, np.zeros(int(tail * rate), np.int16)])


class Voices:
    """Loads Piper voices on first use; works with piper-tts 1.2 (synthesize) and 1.3+ (synthesize_wav)."""

    def __init__(self, folder):
        self.folder = folder
        self.loaded = {}
        self.lock = threading.Lock()

    def ids(self):
        if not os.path.isdir(self.folder):
            return []
        out = []
        for f in sorted(os.listdir(self.folder)):
            if f.endswith(".onnx") and os.path.exists(os.path.join(self.folder, f + ".json")):
                out.append(f[:-5])
        return out

    def get(self, voice_id):
        from piper import PiperVoice  # imported here so --help works without piper installed
        if voice_id not in self.loaded:
            self.loaded[voice_id] = PiperVoice.load(os.path.join(self.folder, voice_id + ".onnx"))
        return self.loaded[voice_id]

    def preload(self):
        """load every voice up front (first load takes seconds; the first announcement should not)"""
        for v in self.ids():
            try:
                with self.lock:
                    self.get(v)
                print("loaded voice " + v)
            except Exception as e:  # a broken voice must not stop the server
                print("could not load voice %s: %s" % (v, e))
            sys.stdout.flush()

    def synthesize(self, voice_id, text, rate):
        """-> (int16 numpy samples, sample rate)"""
        length_scale = 100.0 / max(50, min(200, rate))
        with self.lock:
            voice = self.get(voice_id)
            buf = io.BytesIO()
            with wave.open(buf, "wb") as w:
                if hasattr(voice, "synthesize_wav"):
                    from piper import SynthesisConfig
                    voice.synthesize_wav(text, w, syn_config=SynthesisConfig(length_scale=length_scale))
                else:
                    voice.synthesize(text, w, length_scale=length_scale)
        buf.seek(0)
        with wave.open(buf, "rb") as r:
            rate_in = r.getframerate()
            frames = r.readframes(r.getnframes())
            channels = r.getnchannels()
        samples = np.frombuffer(frames, dtype=np.int16)
        if channels > 1:
            samples = samples.reshape(-1, channels).mean(axis=1).astype(np.int16)
        return samples, rate_in


def make_handler(voices):
    class Handler(BaseHTTPRequestHandler):
        server_version = "VivoAnnouncer/" + __version__

        def send(self, code, body, ctype="application/json"):
            if isinstance(body, (dict, list)):
                body = json.dumps(body).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", ctype)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def do_GET(self):
            if self.path.startswith("/voices"):
                self.send(200, [{"id": v, "label": label_for(v)} for v in voices.ids()])
            elif self.path.startswith("/health") or self.path == "/":
                self.send(200, {"ok": True, "version": __version__, "voices": len(voices.ids())})
            else:
                self.send(404, {"error": "not found"})

        def do_POST(self):
            if not self.path.startswith("/tts"):
                self.send(404, {"error": "not found"})
                return
            try:
                n = int(self.headers.get("Content-Length", "0"))
                req = json.loads(self.rfile.read(n).decode("utf-8") or "{}")
            except (ValueError, UnicodeDecodeError):
                self.send(400, {"error": "bad JSON"})
                return
            text = str(req.get("text", "")).strip()[:MAX_TEXT]
            ids = voices.ids()
            voice = str(req.get("voice", "")) or (ids[0] if ids else "")
            try:
                rate = int(req.get("rate", 100))
            except (TypeError, ValueError):
                rate = 100
            if not text:
                self.send(400, {"error": "no text"})
                return
            if voice not in ids:
                self.send(404, {"error": "voice not installed: " + voice})
                return
            try:
                samples, rate_in = voices.synthesize(voice, text, rate)
                wav = to_wav(add_padding(set_peak(resample(samples, rate_in)), OUT_RATE), OUT_RATE)
            except Exception as e:  # report any synth failure to the plugin's Status
                self.send(500, {"error": "synthesis failed: %s" % e})
                return
            self.send(200, wav, "audio/wav")
            self.log_message("tts %s rate=%d %d chars -> %d bytes", voice, rate, len(text), len(wav))

    return Handler


def main(argv=None):
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser(description="Vivo Announcer Piper TTS server")
    ap.add_argument("--port", type=int, default=5050)
    ap.add_argument("--bind", default="0.0.0.0")
    ap.add_argument("--voices", default=os.path.join(here, "voices"))
    a = ap.parse_args(argv)
    voices = Voices(a.voices)
    print("Vivo Announcer server %s on %s:%d, %d voices in %s" % (__version__, a.bind, a.port, len(voices.ids()), a.voices))
    sys.stdout.flush()
    threading.Thread(target=voices.preload, daemon=True).start()
    ThreadingHTTPServer((a.bind, a.port), make_handler(voices)).serve_forever()


if __name__ == "__main__":
    main()
