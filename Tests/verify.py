"""End-to-end checks with synthetic local media. FFmpeg is only a test dependency."""

import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tempfile


def run(*args):
    return subprocess.check_output([str(x) for x in args], text=True, timeout=90)


def generate(output, *args):
    run("ffmpeg", "-v", "error", "-nostdin", "-y", *args, output)


def info(path):
    return json.loads(run("ffprobe", "-v", "error", "-show_streams", "-show_format", "-of", "json", path))


def packets(path, stream):
    data = json.loads(run("ffprobe", "-v", "error", "-select_streams", stream, "-show_packets",
                          "-show_entries", "packet=data_hash", "-show_data_hash", "sha256", "-of", "json", path))
    return [p["data_hash"] for p in data["packets"]]


def file_hash(path):
    return hashlib.sha256(path.read_bytes()).digest()


def verify_output(output, video, audio, copy_audio=True):
    media = info(output)
    assert output.suffix == ".mp4" and media["format"]["tags"]["major_brand"] in ("isom", "mp41", "mp42")
    assert sorted(s["codec_type"] for s in media["streams"]) == ["audio", "video"]
    for kind, source in [("video", video), ("audio", audio)]:
        src = next(s for s in info(source)["streams"] if s["codec_type"] == kind)
        dst = next(s for s in media["streams"] if s["codec_type"] == kind)
        assert abs(float(dst["start_time"])) <= 0.002, (kind, dst["start_time"])
        assert abs(float(src["duration"]) - float(dst["duration"])) <= 0.002, (kind, src["duration"], dst["duration"])
        if kind == "video" or copy_audio:
            assert src["codec_name"] == dst["codec_name"]
            reference = packets(source, kind[0])
            assert reference and packets(output, kind[0]) == reference, (source, output, kind)
        else:
            assert src["codec_name"] != "aac" and dst["codec_name"] == "aac"


def check(directory, tools):
    native = platform.machine()
    driver = tools / ("check-" + native)

    def invoke(*args, executable=driver):
        return json.loads(run(executable, *args))

    video, audio, legacy = (directory / n for n in ("Экран.mp4", "Диктор.mp4", "Голос.mp4"))
    generate(video, "-f", "lavfi", "-i", "testsrc2=size=160x90:rate=25:duration=1.2",
             "-f", "lavfi", "-i", "sine=frequency=220:duration=1.2", "-c:v", "libx264",
             "-threads", "1", "-pix_fmt", "yuv420p", "-c:a", "aac")
    generate(audio, "-f", "lavfi", "-i", "sine=frequency=770:sample_rate=48000:duration=2", "-c:a", "aac")
    # An MP4-branded input carrying a legacy QuickTime audio sample entry.
    generate(legacy, "-f", "lavfi", "-i", "sine=frequency=510:sample_rate=44100:duration=0.74",
             "-c:a", "pcm_mulaw", "-f", "mov", "-brand", "mp42")
    assert info(legacy)["format"]["tags"]["major_brand"] == "mp42"
    originals = {p: file_hash(p) for p in (video, audio, legacy)}
    out = Path(invoke("simple", video, audio)["outputs"][0])
    assert out.name == "Экран-with-audio.mp4"
    verify_output(out, video, audio)
    print("PASS: MP4 container, bit-exact H.264 and replacement AAC, longer audio.", flush=True)

    shorter = Path(invoke("simple", video, legacy)["outputs"][0])
    assert shorter.name == "Экран-with-audio_v2.mp4"
    verify_output(shorter, video, legacy, copy_audio=False)
    reused = Path(invoke("simple", video, shorter)["outputs"][0])
    verify_output(reused, video, shorter)
    print("PASS: real AAC conversion, bit-exact video, shorter audio, version suffix.", flush=True)

    late_video, late_audio = directory / "Сдвиг видео.mp4", directory / "Сдвиг звука.mp4"
    generate(late_video, "-itsoffset", "0.4", "-i", video, "-map", "0:v", "-c", "copy")
    generate(late_audio, "-itsoffset", "0.25", "-i", audio, "-map", "0:a", "-c", "copy")
    assert float(info(late_video)["streams"][0]["start_time"]) > 0.3
    assert float(info(late_audio)["streams"][0]["start_time"]) > 0.2
    verify_output(Path(invoke("simple", late_video, late_audio)["outputs"][0]), late_video, late_audio)
    print("PASS: two different source offsets rebased to zero.", flush=True)

    course = directory / "Видео"
    good = ["Тема 1/Подтема 2", "Тема 1/Подтема 10", "Тема 2/Вступление", "Тема 10/Финал"]
    for lesson in good:
        leaf = course / lesson
        leaf.mkdir(parents=True)
        shutil.copyfile(video, leaf / "Запись.MP4")
        shutil.copyfile(audio, leaf / "Аудио.mp4")
        (leaf / ".DS_Store").touch()
    bad = {"Один": [video], "Три": [video, audio, audio], "Готовые": [video, video],
           "Два звука": [audio, audio], "Чужой формат": [video, audio]}
    for name, sources in bad.items():
        leaf = course / "Пропуски" / name
        leaf.mkdir(parents=True)
        for i, src in enumerate(sources):
            ext = ".txt" if name == "Чужой формат" and i == 1 else ".mp4"
            shutil.copyfile(src, leaf / (str(i) + ext))
    scan = invoke("scan", course)
    assert scan["pairs"] == good, scan
    assert {k.split("/")[-1]: v for k, v in scan["notices"]} == {
        "Один":"skip.count", "Три":"skip.count", "Готовые":"skip.combined",
        "Два звука":"skip.roles", "Чужой формат":"skip.mp4"}
    assert len(invoke("scan", course / good[0])["pairs"]) == 1
    batch = [Path(x) for x in invoke("batch", course)["outputs"]]
    expected = [(course / leaf).with_suffix(".mp4") for leaf in good]
    assert [p.resolve() for p in batch] == [p.resolve() for p in expected], (batch, expected)
    assert invoke("scan", course)["pairs"] == good
    first_hash = file_hash(batch[0])
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as executor:
        jobs = [executor.submit(invoke, "batch", course / good[0]) for _ in range(2)]
        names = {Path(job.result()["outputs"][0]).name for job in jobs}
    assert names == {"Подтема 2_v2.mp4", "Подтема 2_v3.mp4"} and file_hash(batch[0]) == first_hash
    print("PASS: natural order, leaf selection, Cyrillic, exclusions, counter and concurrent versions.", flush=True)
    broken = directory / "Испорчен.mp4"
    broken.write_bytes(b"not a movie")
    failure = subprocess.run([str(driver), "simple", str(video), str(broken)], capture_output=True, timeout=20)
    assert failure.returncode != 0 and not list(directory.rglob(".svam-work-*"))
    assert originals == {p: file_hash(p) for p in originals}
    if native == "arm64":
        x64 = tools / "check-x86_64"
        verify_output(Path(invoke("simple", video, audio, executable=x64)["outputs"][0]), video, audio)
        verify_output(Path(invoke("simple", video, legacy, executable=x64)["outputs"][0]), video, legacy, copy_audio=False)
        print("PASS: x86_64 export through Rosetta, passthrough and AAC.", flush=True)
    app = tools / "WindowCheck.app/Contents/MacOS/SVAM"
    preview = os.getenv("SVAM_PREVIEW_DIR")
    args = [app, video, audio, course]
    if preview:
        Path(preview).mkdir(parents=True, exist_ok=True)
        args.append(preview)
    print(run(*args).strip(), flush=True)
    print(run(app, "--expect-language", "ru").strip(), flush=True)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="svam-test-") as folder:
        check(Path(folder), Path(sys.argv[1]).resolve())
