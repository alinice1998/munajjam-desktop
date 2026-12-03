"""Resolve public Marqoom codes (Terminology v0.1 + Audio Data v0.1) to bundled assets."""

import hashlib


def legacy_riwaya(value: str) -> str:
    aliases = {
        "hafsh": "hafsh", "hafs": "hafsh", "hafs_an_asim": "hafsh",
        "warsh": "warsh", "warsh_an_nafi": "warsh",
    }
    try:
        return aliases[value]
    except KeyError:
        raise ValueError(f"Unsupported riwayah: {value}") from None


def compute_file_sha256(file_path: str) -> str:
    """Compute lowercase SHA-256 fingerprint of an audio file by streaming chunks."""
    digest = hashlib.sha256()
    with open(file_path, "rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    return digest.hexdigest()


def describe_riwayah(
    value: str,
    *,
    audio_sha256: str | None = None,
    made_by: str = "munajjam",
    method: str = "tool",
) -> dict:
    legacy = legacy_riwaya(value)
    meta = {
        "riwayah": "warsh_an_nafi" if legacy == "warsh" else "hafs_an_asim",
        "ayah_numbering_system": "madani_last" if legacy == "warsh" else "kufi",
        "time_unit": "second",
        "time_origin": "start_of_audio_file",
        "made_by": made_by,
        "method": method,
        "word_segmentation": "Aligned spoken segments, possibly repeated or multiword; array indexes are not Quran word positions.",
    }
    if audio_sha256:
        meta["audio_sha256"] = audio_sha256
    return meta
