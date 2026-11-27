"""Wyoming text-to-speech server for Gradium's Phonon (the `ptts` package).

Speaks the Wyoming protocol so Home Assistant's Wyoming integration can use
Phonon as a TTS engine. One model is loaded at start-up and reused; requests
are synthesized one at a time (the model is not shared between threads).
"""

import argparse
import asyncio
import logging
import os
import signal
import sys
from functools import partial
from typing import Optional

import numpy as np
import ptts
from wyoming.audio import AudioChunk, AudioStart, AudioStop
from wyoming.event import Event
from wyoming.info import Attribution, Describe, Info, TtsProgram, TtsVoice
from wyoming.server import AsyncEventHandler, AsyncServer
from wyoming.tts import Synthesize

_LOGGER = logging.getLogger("phonon_wyoming")

# German voices of the Phonon voice catalog (gradium/phonon-voices) plus the
# model's own default voice. The catalog is checked at start-up; this list is
# only the fallback when it cannot be reached.
FALLBACK_VOICES = [
    "default", "Nele", "Jette", "Annika", "Jule", "Lotta", "Josefine", "Svea",
    "Anton", "Mirko", "Mats", "Henrik", "Leon", "Mika",
]

SAMPLES_PER_CHUNK = 2048
ATTRIBUTION = Attribution(name="Gradium", url="https://github.com/gradium-ai/xn-ptts")


def to_pcm16(audio: np.ndarray) -> bytes:
    """float32 [-1, 1] -> little-endian int16."""
    return (np.clip(audio, -1.0, 1.0) * 32767.0).astype("<i2").tobytes()


def catalog_voices(lang: str) -> list:
    """(name, description) of the catalog voices for `lang`, plus the default.

    Falls back to a built-in list when the catalog cannot be read.
    """
    try:
        found = sorted(
            (v["name"], v.get("description") or "")
            for v in ptts.catalog_voices() if v.get("language") == lang
        )
        if found:
            return [("default", "")] + found
    except Exception as err:  # offline, catalog format changed, ...
        _LOGGER.warning("Voice catalog unavailable (%s) - using built-in list", err)
    return [(name, "") for name in FALLBACK_VOICES]


class PhononHandler(AsyncEventHandler):
    def __init__(self, info: Info, tts: "ptts.TTS", lock: asyncio.Lock,
                 args: argparse.Namespace, *handler_args, **handler_kwargs) -> None:
        super().__init__(*handler_args, **handler_kwargs)
        self._info_event = info.event()
        self._tts = tts
        self._lock = lock
        self._args = args

    async def handle_event(self, event: Event) -> bool:
        if Describe.is_type(event.type):
            await self.write_event(self._info_event)
            return True

        if not Synthesize.is_type(event.type):
            _LOGGER.debug("Ignoring event %s", event.type)
            return True

        synthesize = Synthesize.from_event(event)
        text = synthesize.text.strip()
        voice = self._args.voice
        if synthesize.voice and synthesize.voice.name:
            voice = synthesize.voice.name
        _LOGGER.info("Synthesize voice=%s chars=%d", voice, len(text))

        if not text:
            await self.write_event(AudioStart(rate=self._tts.sample_rate, width=2, channels=1).event())
            await self.write_event(AudioStop().event())
            return True

        loop = asyncio.get_running_loop()
        async with self._lock:
            audio = await loop.run_in_executor(None, partial(self._synth, text, voice))

        pcm = to_pcm16(audio)
        rate = self._tts.sample_rate
        await self.write_event(AudioStart(rate=rate, width=2, channels=1).event())
        step = SAMPLES_PER_CHUNK * 2
        for i in range(0, len(pcm), step):
            await self.write_event(
                AudioChunk(rate=rate, width=2, channels=1, audio=pcm[i:i + step]).event())
        await self.write_event(AudioStop().event())
        _LOGGER.info("Sent %.2fs of audio", len(audio) / rate)
        return True

    def _synth(self, text: str, voice: str) -> np.ndarray:
        kwargs = {}
        if voice and voice != "default":
            kwargs["voice"] = voice
        if self._args.duration_delta:
            kwargs["conditions"] = {"duration_delta": self._args.duration_delta}
        try:
            return self._tts.synth(text, **kwargs)
        except Exception:
            if "voice" not in kwargs:
                raise
            # Unknown / undownloadable voice: fall back to the default one.
            _LOGGER.exception("Voice %r failed - using the default voice", voice)
            kwargs.pop("voice")
            return self._tts.synth(text, **kwargs)


async def main() -> None:
    parser = argparse.ArgumentParser(description="Wyoming server for Gradium Phonon")
    parser.add_argument("--uri", default="tcp://127.0.0.1:10210")
    parser.add_argument("--model", required=True,
                        help="hf://owner/name[@revision] or a local checkpoint folder")
    parser.add_argument("--lang", default="de", help="text normalisation language")
    parser.add_argument("--voice", default="default", help="default voice name")
    parser.add_argument("--duration-delta", type=float, default=0.0,
                        help="speaking rate: negative = faster, positive = slower")
    parser.add_argument("--prepare", action="store_true",
                        help="only load (and, if needed, download) the model, then exit")
    parser.add_argument("--debug", action="store_true")
    args = parser.parse_args()

    logging.basicConfig(level=logging.DEBUG if args.debug else logging.INFO,
                        format="%(asctime)s %(levelname)s %(name)s: %(message)s")

    _LOGGER.info("Loading model %s", args.model)
    tts = ptts.TTS(args.model, lang=args.lang)
    _LOGGER.info("Model loaded: sample rate %d Hz, languages %s", tts.sample_rate, tts.languages)
    if args.prepare:
        return

    language = {"de": "de_DE"}.get(args.lang, args.lang)
    voices = [
        TtsVoice(
            name=name,
            description=(text[:200] or ("Phonon default voice" if name == "default" else f"Phonon voice {name}")),
            attribution=ATTRIBUTION,
            installed=True,
            version=None,
            languages=[language],
        )
        for name, text in catalog_voices(args.lang)
    ]
    info = Info(tts=[TtsProgram(
        name="phonon",
        description="Phonon on-device neural text to speech (model: CC BY-NC 4.0)",
        attribution=ATTRIBUTION,
        installed=True,
        voices=voices,
        version=getattr(ptts, "__version__", None),
        supports_synthesize_streaming=False,
    )])

    server = AsyncServer.from_uri(args.uri)
    lock = asyncio.Lock()

    _LOGGER.info("Ready on %s (%d voices)", args.uri, len(voices))
    run = asyncio.create_task(server.run(partial(PhononHandler, info, tts, lock, args)))

    # SIGTERM is handled by wyoming's AsyncServer.run itself (it registers its own
    # loop signal handler and closes the server, which ends `run`). Registering our
    # own SIGTERM handler here would be replaced by that one, and waiting on an event
    # of ours would then block forever (process lingered with its port closed).
    # Only Ctrl-C (SIGINT) is ours.
    asyncio.get_running_loop().add_signal_handler(signal.SIGINT, run.cancel)
    try:
        await run
    except asyncio.CancelledError:
        pass
    _LOGGER.info("Stopped")


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
    sys.exit(0)
