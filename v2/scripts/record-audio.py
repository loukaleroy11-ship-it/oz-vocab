"""Crée les enregistrements de content/recordings.json qui manquent dans public/audio/.

Voix de synthèse Kokoro-82M (licence Apache 2.0), sans aucun service payant.
Installation (Python 3.12) et utilisation : voir content/README.md.
"""

import json
import re
import subprocess
import sys
from pathlib import Path

import numpy as np
from faster_whisper import WhisperModel
from kokoro_onnx import Kokoro
from misaki import en, espeak
from scipy.signal import resample_poly

ROOT = Path(__file__).resolve().parent.parent
VOICES = {"en-GB": "bf_emma", "en-US": "af_heart"}
# Quand aucune vitesse ne suffit : autres voix, et ponctuation finale qui change l'intonation.
BACKUP_VOICES = {"en-GB": ["bf_isabella", "bf_alice", "bf_lily"], "en-US": ["af_bella"]}
SPEEDS = [0.9, 0.8, 1.0, 0.85, 0.95, 0.75, 1.1]
VOWELS = "aeiouæɑɒɔəɜɛɪʊʌAIQWYO"

# Le contexte manque à ces mots isolés : la prononciation est donnée ici.
VERB_FORMS = {"read, read, read": {"en-GB": "ɹˈiːd, ɹˈɛd, ɹˈɛd", "en-US": "ɹˈid, ɹˈɛd, ɹˈɛd"}}


def from_dictionary(ipa: str, accent: str) -> str:
    """Écrit la prononciation du dictionnaire, affichée sur la fiche, dans l'alphabet de Kokoro."""
    pairs = [("eɪ", "A"), ("aɪ", "I"), ("aʊ", "W"), ("ɔɪ", "Y"), ("əʊ", "Q"), ("oʊ", "O"),
             ("dʒ", "ʤ"), ("tʃ", "ʧ"), ("r", "ɹ"), ("eə", "ɛː")]
    for source, target in pairs:
        ipa = ipa.replace(source, target)
    ipa = re.sub(r"e", "ɛ", ipa)
    if accent == "en-GB":
        ipa = ipa.replace("æ", "a")
    else:
        ipa = ipa.replace("ː", "")
    # Kokoro attend l'accent juste avant la voyelle, et un accent même sur une seule syllabe.
    ipa = re.sub(rf"([ˈˌ])([^{VOWELS}ˈˌ ]+)", r"\2\1", ipa)
    if "ˈ" not in ipa and ipa not in ("ðə", "ə"):
        ipa = re.sub(rf"([{VOWELS}])", r"ˈ\1", ipa, count=1)
    return ipa


def level(samples: np.ndarray, rate: int) -> np.ndarray:
    """Même volume pour tous, avec un court silence pour les enceintes qui coupent le début."""
    loud = samples[np.abs(samples) > 0.02]
    gain = 0.13 / max(float(np.sqrt(np.mean(loud**2))), 1e-4)
    samples = samples * min(gain, 0.95 / float(np.abs(samples).max()))
    return np.concatenate([np.zeros(int(rate * 0.12)), samples, np.zeros(int(rate * 0.15))])


class Listener:
    """Reconnaissance vocale : vérifie qu'un enregistrement se comprend."""

    def __init__(self, kokoro: Kokoro, speller, british: bool):
        self.model = WhisperModel("small.en", device="cpu", compute_type="int8", cpu_threads=1)
        self.speller = speller
        # Un mot seul se reconnaît mal : on le fait précéder d'un début de phrase.
        self.intro = self.prepare(*kokoro.create(speller("The next word is,")[0], voice=VOICES["en-GB" if british else "en-US"], is_phonemes=True))

    @staticmethod
    def prepare(samples: np.ndarray, rate: int) -> np.ndarray:
        return resample_poly(level(samples, rate), 2, 3).astype(np.float32)

    def sounds(self, text: str) -> str:
        """Compare des sons, pas des lettres : « write » et « right » sont la même réponse."""
        return re.sub(r"[^\w]|[ˈˌː]", "", self.speller(text)[0]).replace("ɜɹ", "əɹ")

    def understands(self, samples: np.ndarray, rate: int, text: str, expected: str) -> bool:
        audio = self.prepare(samples, rate)
        is_sentence = text[-1] in ".?!"
        if not is_sentence:
            audio = np.concatenate([self.intro, audio])
        segments, _ = self.model.transcribe(audio, language="en", beam_size=3, condition_on_previous_text=False)
        heard = " ".join(segment.text for segment in segments)
        if not is_sentence:
            heard = re.split(r"\bis\b[\W]*(?:a\b\W+)?", heard, maxsplit=1)[-1]
        wanted = {self.sounds(text), re.sub(r"[^\w]|[ˈˌː]", "", expected).replace("ɜɹ", "əɹ")}
        return bool(heard.strip()) and self.sounds(heard) in wanted


def main(model: str, voices: str, part: str = "1/1") -> None:
    """« part » partage le travail entre plusieurs processus : 1/4, 2/4, etc."""
    index, total = map(int, part.split("/"))
    texts = json.loads((ROOT / "content/recordings.json").read_text())
    kokoro = Kokoro(model, voices)
    for accent, voice in VOICES.items():
        british = accent == "en-GB"
        speller = en.G2P(trf=False, british=british, fallback=espeak.EspeakFallback(british=british))
        folder = ROOT / "public/audio" / accent
        folder.mkdir(parents=True, exist_ok=True)
        for extra in {file.stem for file in folder.glob("*.mp3")} - texts.keys():
            (folder / f"{extra}.mp3").unlink(missing_ok=True)
        listener = None
        for key, item in list(texts.items())[index - 1 :: total]:
            target = folder / f"{key}.mp3"
            if target.exists():
                continue
            text, ipa = item["text"], item.get(accent)
            if text in VERB_FORMS:
                phonemes = VERB_FORMS[text][accent]
            elif ipa and " " not in text:
                phonemes = from_dictionary(ipa, accent)
            else:
                phonemes = speller(text)[0]
            listener = listener or Listener(kokoro, speller, british)
            # Le résultat change avec la vitesse et la voix : on garde la première version bien comprise.
            versions = []
            attempts = [(voice, "", speed) for speed in SPEEDS] + [
                (name, ending, speed)
                for ending in ("", "…", ".") for speed in (0.9, 0.75) for name in [voice, *BACKUP_VOICES[accent]]
            ]
            for name, ending, speed in attempts:
                versions.append(kokoro.create(phonemes + ending, voice=name, is_phonemes=True, speed=speed))
                if listener.understands(*versions[-1], text, phonemes):
                    status = f"compris, essai {len(versions)}"
                    break
            else:
                versions, status = versions[:1], "À ÉCOUTER"
            samples, rate = versions[-1]
            subprocess.run(
                ["ffmpeg", "-loglevel", "error", "-y", "-f", "f32le", "-ar", str(rate), "-ac", "1", "-i", "-",
                 "-b:a", "48k", str(target)],
                input=level(samples, rate).astype(np.float32).tobytes(), check=True,
            )
            print(accent, text, phonemes, status, sep=" | ", flush=True)


if __name__ == "__main__":
    main(*sys.argv[1:4])
